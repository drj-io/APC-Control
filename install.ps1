<#
install.ps1 - install the APC mini mk2 controller script on an Akai MPC (Windows).

  *** UNTESTED: nobody has run this on Windows yet. It mirrors install.sh (which is
  tested on macOS) using the OpenSSH client built into Windows 10/11. Please report
  how it goes. ***

Easiest: double-click install.bat. Or, from PowerShell in this folder:

  powershell -ExecutionPolicy Bypass -File .\install.ps1 [options] [mpc-address]

  mpc-address   the MPC's network name or IP, e.g. mpc-xl.local, mpc-live-iii.local
                or 192.168.1.50. Asked for if not given.
  -Takeover MODE
                the fader takeover: what a fader does while it isn't where the
                MPC's value is. Asked for if not given. MODE is one of
                  pickup  nothing, until the fader passes the value (no jump)
                  scaled  moves the value at once, catching up with the fader
                          gradually (no jump)
                  jump    snaps the value to the fader's position
  -Uninstall    remove the script from the MPC instead of installing it
  -Restart      restart the MPC software afterwards without asking
                (UNSAVED WORK ON THE MPC IS LOST - save first)
  -NoRestart    don't restart and don't ask
  -Yes          answer "yes" to the other questions (untested OS version, uninstall)
                and don't ask about the fader takeover (keeps the MPC's current
                setting, or pickup on a first install)

The MPC must have Developer SSH access turned on (see README.md). The script copies
two files to /nvme/MPC Documents/Devices/APC mini mk2/ on the MPC, writes a small
settings.txt beside them (the fader takeover), and changes nothing else. The MPC
loads it the next time its software starts.

Needs the "OpenSSH Client" (Settings > System > Optional features; installed by
default on current Windows 10/11).
#>
[CmdletBinding()]
param(
  [Parameter(Position = 0)][string]$MpcHost = '',
  [string]$Takeover = '',
  [switch]$Uninstall,
  [switch]$Restart,
  [switch]$NoRestart,
  [switch]$Yes
)
$ErrorActionPreference = 'Stop'

# ---- settings ---------------------------------------------------------------------
# Remote commands below use only single quotes: Windows PowerShell 5.1 mangles double
# quotes inside arguments passed to native programs like ssh.
$Dest = '/nvme/MPC Documents/Devices/APC mini mk2'
$Stage = '/tmp/apc-control-install'
$TestedVersions = @('3.10.1.12')
$TestedModels = @('MPC XL', 'MPC Live III')
$Takeovers = @('pickup', 'scaled', 'jump')
$DefaultTakeover = 'pickup'                 # fader takeover on a first install
$SrcDir = Join-Path $PSScriptRoot 'controllers\apc-mini-mk2'
$Ini = Join-Path $SrcDir 'apcMiniMk2.ini'
$Lua = Join-Path $SrcDir 'apcMiniMk2.lua'

function Fail([string]$msg) { Write-Host "error: $msg" -ForegroundColor Red; exit 1 }
function Warn([string]$msg) { Write-Host "warning: $msg" -ForegroundColor Yellow }
function Ask([string]$question) {
  $reply = Read-Host "$question [y/N]"
  return ($reply -match '^(y|yes)$')
}
# Ask which fader takeover to use; Enter gives the default.
function ChooseTakeover([string]$default) {
  Write-Host ''
  Write-Host "Fader takeover: what should a fader do while it isn't where the MPC's value is?"
  Write-Host '  1) pickup  nothing, until the fader passes the value (no jump)'
  Write-Host '  2) scaled  move the value at once, catching up with the fader gradually (no jump)'
  Write-Host "  3) jump    snap the value to the fader's position"
  while ($true) {
    $reply = (Read-Host "Choose 1-3, or press Enter for $default").Trim().ToLower()
    switch ($reply) {
      ''       { return $default }
      '1'      { return 'pickup' }
      'pickup' { return 'pickup' }
      '2'      { return 'scaled' }
      'scaled' { return 'scaled' }
      '3'      { return 'jump' }
      'jump'   { return 'jump' }
      default  { Write-Host 'Please type 1, 2 or 3.' }
    }
  }
}

Write-Host 'Note: this Windows installer has not been tested yet - please report how it goes.' -ForegroundColor Yellow

if ($PSBoundParameters.ContainsKey('Takeover')) {
  $Takeover = $Takeover.ToLower()
  if ($Takeovers -notcontains $Takeover) { Fail "unknown fader takeover '$Takeover' (use pickup, scaled or jump)" }
}

if (-not (Get-Command ssh -ErrorAction SilentlyContinue) -or -not (Get-Command scp -ErrorAction SilentlyContinue)) {
  Fail 'ssh/scp not found. Install "OpenSSH Client" (Settings > System > Optional features), then try again.'
}

if (-not $MpcHost) {
  $MpcHost = Read-Host 'MPC address (e.g. mpc-xl.local, mpc-live-iii.local or an IP)'
  if (-not $MpcHost) { Fail 'no MPC address given' }
}
$Target = "root@$MpcHost"
$SshOpts = @('-o', 'ConnectTimeout=10')

# ---- check the local files (install only) -----------------------------------------
if (-not $Uninstall) {
  foreach ($f in @($Ini, $Lua)) {
    if (-not (Test-Path -LiteralPath $f)) { Fail "missing $f - run this from the APC-Control folder" }
  }
  if (-not (Select-String -LiteralPath $Ini -Pattern '^checksum=' -Quiet)) {
    Fail "$Ini has no checksum= line (see tools\README.md)"
  }
  if ([IO.File]::ReadAllBytes($Lua) -contains 13) {
    Fail ("apcMiniMk2.lua has Windows (CRLF) line endings, so the MPC would refuse it.`n" +
          '       Download the project again (GitHub ZIP, or git clone) without converting line endings.')
  }
}

# ---- talk to the MPC --------------------------------------------------------------
Write-Host "Connecting to $Target ..."
$probeCmd = "printf 'version='; cat /usr/share/Akai/SME0/VERSION 2>/dev/null; echo; " +
            "printf 'model='; tr -d '\000' < /sys/firmware/devicetree/base/model 2>/dev/null; echo; " +
            "if [ -d '/nvme/MPC Documents' ]; then echo docs=yes; else echo docs=no; fi; " +
            "if [ -d '$Dest' ]; then echo installed=yes; else echo installed=no; fi; " +
            "printf 'takeover='; grep -i -o -E '^ *faderTakeover *= *.?(pickup|scaled|jump)' '$Dest/settings.txt' 2>/dev/null | " +
            "grep -i -o -E '(pickup|scaled|jump)`$' | head -n 1; echo"
$probe = & ssh @SshOpts $Target $probeCmd
if ($LASTEXITCODE -ne 0) {
  Fail ("couldn't connect to $Target. Check the address, that the MPC is on the same`n" +
        '       network, and that Developer SSH is on (see README.md).')
}
function Field([string]$name) {
  foreach ($line in $probe) { if ($line -like "$name=*") { return $line.Substring($name.Length + 1).Trim() } }
  return ''
}
$Version = Field 'version'
$Model = Field 'model'
Write-Host "Found: $Model, MPC OS $Version"
if (-not $Version) { Fail "$MpcHost doesn't look like an Akai MPC (no MPC OS version found)." }
if ((Field 'docs') -ne 'yes') {
  Fail "no '/nvme/MPC Documents' on this MPC. Only Gen2 MPCs (e.g. MPC XL, Live III) are supported so far."
}

# ---- uninstall --------------------------------------------------------------------
if ($Uninstall) {
  if ((Field 'installed') -ne 'yes') { Write-Host "Nothing to remove: '$Dest' isn't there."; exit 0 }
  if (-not $Yes -and -not (Ask "Remove '$Dest' from the MPC?")) { Write-Host 'Cancelled.'; exit 1 }
  & ssh @SshOpts $Target "rm -rf '$Dest' && sync"
  if ($LASTEXITCODE -ne 0) { Fail "couldn't remove '$Dest'" }
  Write-Host 'Removed. The APC stops working with the MPC after the MPC software restarts.'
}

# ---- install ----------------------------------------------------------------------
if (-not $Uninstall) {
  if ($TestedVersions -notcontains $Version) {
    Warn ("this script has only been tested on MPC OS $($TestedVersions -join ', ').`n" +
          "         The MPC checks a signature tied to its OS version, so on $Version it may`n" +
          "         silently refuse to load the script (nothing breaks; the APC just won't respond).")
    if (-not $Yes -and -not (Ask 'Install anyway?')) { Write-Host 'Cancelled.'; exit 1 }
  }
  if ($TestedModels -notcontains ($Model -replace '^Akai Professional ', '')) {
    Write-Host "Note: $Model hasn't been tested yet (tested: $($TestedModels -join ', '))."
  }

  # Fader takeover: -Takeover, else ask, offering what the MPC has now (or the default).
  if (-not $Takeover) {
    $current = (Field 'takeover').ToLower()
    if ($Takeovers -notcontains $current) { $current = $DefaultTakeover }
    if ($Yes) { $Takeover = $current } else { $Takeover = ChooseTakeover $current }
  }

  Write-Host 'Copying files ...'
  & ssh @SshOpts $Target "rm -rf $Stage && mkdir -p $Stage"
  if ($LASTEXITCODE -ne 0) { Fail "couldn't prepare $Stage on the MPC" }
  # Copy from inside the folder with plain file names: avoids scp reading "C:" as a host.
  Push-Location -LiteralPath $SrcDir
  try { & scp -q @SshOpts 'apcMiniMk2.ini' 'apcMiniMk2.lua' "${Target}:$Stage/" } finally { Pop-Location }
  if ($LASTEXITCODE -ne 0) { Fail 'copy to the MPC failed' }
  $installCmd = "set -e; mkdir -p '$Dest'; cp $Stage/apcMiniMk2.ini $Stage/apcMiniMk2.lua '$Dest/'; " +
                "printf '%s\n' '-- APC mini mk2 settings, written by the installer (see the README).' " +
                "'-- faderTakeover: pickup, scaled or jump' 'faderTakeover = $Takeover' > '$Dest/settings.txt'; " +
                "rm -rf $Stage; sync; sha256sum '$Dest/apcMiniMk2.lua'"
  $out = & ssh @SshOpts $Target $installCmd
  if ($LASTEXITCODE -ne 0) { Fail "couldn't install into '$Dest'" }
  $got = (("$out" -split '\s+')[0]).ToLower()
  $want = (Get-FileHash -LiteralPath $Lua -Algorithm SHA256).Hash.ToLower()
  if ($got -ne $want) { Fail "the copy on the MPC doesn't match (local $want, MPC $got)" }
  Write-Host "Installed to '$Dest' (verified). Fader takeover: $Takeover."
}

# ---- restart the MPC software -----------------------------------------------------
$doRestart = $false
if ($Restart) { $doRestart = $true }
elseif (-not $NoRestart) {
  Write-Host ''
  Write-Host 'The MPC loads device scripts when its software starts. Restarting it now'
  Write-Host 'LOSES ANY UNSAVED WORK on the MPC. (Or skip this and power-cycle the MPC later.)'
  if (-not $Uninstall) { Write-Host 'If you only changed the fader takeover, answer no: unplugging and replugging the APC applies it.' }
  $doRestart = Ask 'Have you saved, and should I restart the MPC software now?'
}

if ($doRestart) {
  Write-Host 'Restarting the MPC software (takes ~20 s) ...'
  $restartCmd = 't=@$(date +%s); systemctl restart acvs || exit 1; i=0; ' +
                'while [ $i -lt 20 ]; do sleep 2; i=$((i + 1)); ' +
                'journalctl -u acvs --since $t --no-pager 2>/dev/null | grep -qi apcminimk2.*ready && break; done; ' +
                'journalctl -u acvs --since $t --no-pager 2>/dev/null | grep -i apcminimk2 | tail -n 5'
  $log = & ssh @SshOpts $Target $restartCmd
  if ($LASTEXITCODE -ne 0) { Fail 'restart failed - restart or power-cycle the MPC yourself' }
  foreach ($line in $log) { Write-Host "  log: $line" }
  $all = "$log"
  if ($Uninstall) { Write-Host 'Done.' }
  elseif ($all -match 'failed') { Warn 'the MPC reported a problem loading the script (see the log lines above).' }
  elseif ($all -match 'ready') { Write-Host 'Done - the script is running and has found the APC.' }
  elseif ($all -match 'loaded') { Write-Host 'Done - the script is loaded. Plug in (or replug) the APC mini mk2.' }
  else {
    Write-Host "The MPC restarted, but hasn't logged the script yet. Plug in the APC; if it stays"
    Write-Host "dark, check with:  ssh $Target 'journalctl -u acvs | grep -i apcMiniMk2'"
  }
}
elseif (-not $Uninstall) {
  Write-Host ''
  Write-Host 'Next: save your work, then restart the MPC (power-cycle it, or run'
  Write-Host "  install.bat -Restart $MpcHost"
  Write-Host 'again), and plug in the APC mini mk2. All pads flash white, then show the clip matrix.'
  Write-Host '(If you only changed the fader takeover, unplugging and replugging the APC is enough.)'
}
