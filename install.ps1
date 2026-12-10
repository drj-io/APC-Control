<#
install.ps1 - install controller scripts (APC mini mk2, Push 2, ...) on an Akai MPC (Windows).

  *** UNTESTED: nobody has run this on Windows yet. It mirrors install.sh (which is
  tested on macOS) using the OpenSSH client built into Windows 10/11. Please report
  how it goes. ***

Easiest: double-click install.bat. Or, from PowerShell in this folder:

  powershell -ExecutionPolicy Bypass -File .\install.ps1 [options] [mpc-address]

  mpc-address   the MPC's network name or IP, e.g. mpc-xl.local, mpc-live-iii.local
                or 192.168.1.50. Asked for if not given.
  -Device ID[,ID...]
                which device(s) to install (or, with -Uninstall, to remove). Without
                it you are asked, unless there is only one choice. See -List for the IDs.
  -All          every device (with -Uninstall: every device that is on the MPC)
  -List         list the devices this installer knows, and exit
  -Takeover MODE
                APC mini mk2 only: the fader takeover, i.e. what a fader does while it
                isn't where the MPC's value is. Asked for if not given. MODE is one of
                  pickup  nothing, until the fader passes the value (no jump)
                  scaled  moves the value at once, catching up with the fader
                          gradually (no jump)
                  jump    snaps the value to the fader's position
                Given without -Device, it means -Device apc-mini-mk2.
  -Theme NAME   Push 2 only: the look of its lights and display. NAME is one of
                  studio (the default), arc, vintage, neon, neondark, terminal, darknet, redroom,
                  pulsar, refinement, paper, aurora, slowops, brutalism, retrofuture, afrofuture,
                  swisspunk, technoindustrial, zine, renaissance, artificer
                (pictures: controllers\push-2\README.md). The Setup button on the Push
                steps through the same themes.
  -PlayColour VALUE
                Push 2 only: the colour a pad pulses to while its clip plays. One of
                  theme   the theme's own (the default; white in studio)
                  white, green
                  clip    none: the clip's own colour, pulsing dim to bright
                  RRGGBB  any colour, as six hex digits, e.g. FF8800
                Without -Theme / -PlayColour the Push 2's settings on the MPC are left
                as they are. Given without -Device, they mean -Device push-2.
  -Uninstall    remove device scripts from the MPC instead of installing them
  -Restart      restart the MPC software afterwards without asking
                (UNSAVED WORK ON THE MPC IS LOST - save first)
  -NoRestart    don't restart and don't ask
  -Yes          don't ask anything that has a safe answer: go ahead on an untested OS
                version, go ahead with an uninstall, keep the MPC's current fader
                takeover (pickup on a first install). With no -Device it then updates
                the devices that are already on the MPC.

The MPC must have Developer SSH access turned on (see README.md). For each device the
script copies two files to /nvme/MPC Documents/Devices/<device folder>/ on the MPC (for
the APC mini mk2 also a small settings.txt holding the fader takeover; for the Push 2
its settings.txt, if -Theme or -PlayColour is given). The MPC loads them the next time
its software starts.

The Push 2 also gets its display helper: a program and the script that runs it, copied
into the same folder and started at once as a service (in memory only; the MPC software
is not touched, and the Push 2 script starts it again whenever the MPC is switched on).
Nothing else on the MPC is changed.

Needs the "OpenSSH Client" (Settings > System > Optional features; installed by
default on current Windows 10/11).
#>
[CmdletBinding()]
param(
  [Parameter(Position = 0)][string]$MpcHost = '',
  [string[]]$Device = @(),
  [switch]$All,
  [switch]$List,
  [string]$Takeover = '',
  [string]$Theme = '',
  [Alias('PlayColor')][string]$PlayColour = '',
  [switch]$Uninstall,
  [switch]$Restart,
  [switch]$NoRestart,
  [switch]$Yes
)
$ErrorActionPreference = 'Stop'

# ---- settings ---------------------------------------------------------------------
# Remote commands below use only single quotes: Windows PowerShell 5.1 mangles double
# quotes inside arguments passed to native programs like ssh.
$Controllers = Join-Path $PSScriptRoot 'controllers'   # one folder per device
$DevicesDir = '/nvme/MPC Documents/Devices'            # where the MPC looks for scripts
$Stage = '/tmp/mpc-devices-install'
$TestedVersions = @('3.10.1.12')
$TestedModels = @('MPC XL', 'MPC Live III')
$Takeovers = @('pickup', 'scaled', 'jump')
$DefaultTakeover = 'pickup'                 # fader takeover on a first install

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

# ---- the devices ------------------------------------------------------------------
# Each controllers\<id>\ with a device.conf (plain key=value lines) is a device.
function ReadConf([string]$path) {
  $conf = @{}
  foreach ($line in [IO.File]::ReadAllLines($path)) {
    if ($line -match '^([A-Za-z]+)=(.*)$' -and -not $conf.ContainsKey($Matches[1])) {
      $conf[$Matches[1]] = $Matches[2].TrimEnd()
    }
  }
  return $conf
}

$Devices = @()
foreach ($dir in (Get-ChildItem -LiteralPath $Controllers -Directory | Sort-Object Name)) {
  $confPath = Join-Path $dir.FullName 'device.conf'
  if (-not (Test-Path -LiteralPath $confPath)) { continue }
  $conf = ReadConf $confPath
  $id = $dir.Name
  $name = [string]$conf['name']; $folder = [string]$conf['folder']
  $script = [string]$conf['script']; $settings = [string]$conf['settings']
  # The folder name ends up in "rm -rf" on the MPC, and the script name in file names and
  # log searches: refuse anything but plain names.
  if ($id -cnotmatch '^[a-z0-9-]+$') { Fail "controllers\${id}: a device folder's name may only have a-z, 0-9 and -" }
  if ($folder -notmatch '^[A-Za-z0-9._-][A-Za-z0-9 ._-]*$' -or $folder -eq '.' -or $folder -eq '..') {
    Fail "${confPath}: folder= is missing, or has more than letters, digits, space, . _ and -"
  }
  if ($script -notmatch '^[A-Za-z_][A-Za-z0-9_]*$') { Fail "${confPath}: script= must be the script's name without .lua (letters, digits, _)" }
  if (-not $name) { Fail "${confPath}: name= is missing" }
  if ($settings -ne '' -and $settings -ne 'faderTakeover') { Fail "${confPath}: settings= knows only faderTakeover" }
  # A theme's name goes into a command on the MPC: plain words only.
  $themes = [string]$conf['themes']
  if ($themes -cnotmatch '^[a-z0-9 -]*$') { Fail "${confPath}: themes= may only have names of a-z, 0-9 and -, with spaces between" }
  # A helper program for the MPC: its name is a file name and a service name there. The
  # program itself is built, not written, so it may be missing from this copy of the project.
  $helper = [string]$conf['helper']
  if ($helper -cnotmatch '^([a-z0-9][a-z0-9-]*)?$') { Fail "${confPath}: helper= may only have a-z, 0-9 and -" }
  $helperBuilt = $false
  if ($helper -ne '') {
    if (-not (Test-Path -LiteralPath (Join-Path $dir.FullName "$helper.sh"))) { Fail "${confPath}: helper=$helper, but there is no $helper.sh beside it" }
    $helperBuilt = Test-Path -LiteralPath (Join-Path $dir.FullName $helper)
  }
  foreach ($d in $Devices) {
    if ($d.Folder -eq $folder) { Fail "${confPath}: folder '$folder' is also used by $($d.Id)" }
    if ($d.Script -eq $script) { Fail "${confPath}: script '$script' is also used by $($d.Id)" }
  }
  $lua = Join-Path $dir.FullName "$script.lua"
  $ini = Join-Path $dir.FullName "$script.ini"
  $ready = 'yes'
  if (-not (Test-Path -LiteralPath $lua)) { $ready = "no $script.lua" }
  elseif (-not (Test-Path -LiteralPath $ini)) { $ready = "not signed yet: no $script.ini" }
  elseif (-not (Select-String -LiteralPath $ini -Pattern '^checksum=' -Quiet)) { $ready = "not signed: $script.ini has no checksum= line" }
  $Devices += [pscustomobject]@{
    Id = $id; Name = $name; Folder = $folder; Script = $script; Hint = [string]$conf['hint']
    TakesTakeover = ($settings -eq 'faderTakeover'); Ready = $ready
    Themes = @($themes -split ' +' | Where-Object { $_ -ne '' })   # empty: the device has no themes
    Helper = $helper; HelperBuilt = $helperBuilt                   # Helper empty: the device has none
    # <helper>.so: the library the device's script loads to start the helper on the MPC by itself
    HelperLib = ($helper -ne '' -and (Test-Path -LiteralPath (Join-Path $dir.FullName "$helper.so")))
    Dir = $dir.FullName; Dest = "$DevicesDir/$folder"; Installed = $false; Selected = $false
  }
}
if ($Devices.Count -eq 0) { Fail "no devices found in $Controllers - run this from the project folder" }
$AllIds = ($Devices | ForEach-Object { $_.Id }) -join ' '

if ($List) {
  Write-Host 'Devices:'
  foreach ($d in $Devices) {
    if ($d.Ready -eq 'yes') { Write-Host ('  {0,-14} {1}' -f $d.Id, $d.Name) }
    else { Write-Host ('  {0,-14} {1}   ({2})' -f $d.Id, $d.Name, $d.Ready) }
    if ($d.Themes.Count -gt 0) { Write-Host ('  {0,-14}   themes: {1}' -f '', ($d.Themes -join ' ')) }
    if ($d.Helper -ne '' -and -not $d.HelperBuilt) {
      Write-Host ('  {0,-14}   (its helper program, {1}, is not built: it would be installed without)' -f '', $d.Helper)
    }
  }
  exit 0
}

# A tick list on the console. Lists the given devices; returns when Enter is pressed alone.
function ChooseDevices([string]$what, $choices) {
  while ($true) {
    Write-Host ''
    Write-Host "Which devices do you want to ${what}?"
    for ($i = 0; $i -lt $choices.Count; $i++) {
      $shown = $choices[$i].Name
      if ($what -eq 'install' -and $choices[$i].Installed) { $shown += '  (on the MPC now)' }
      $box = '[ ]'; if ($choices[$i].Selected) { $box = '[x]' }
      Write-Host ('  {0}) {1} {2}' -f ($i + 1), $box, $shown)
    }
    $reply = (Read-Host 'Type a number to tick or untick it (a = all), or press Enter to go on').Trim().ToLower()
    if ($reply -eq '') { return }
    foreach ($word in ($reply -split '[ ,]+')) {
      if ($word -eq 'a' -or $word -eq 'all') { foreach ($c in $choices) { $c.Selected = $true } }
      elseif ($word -match '^[0-9]+$' -and [int]$word -ge 1 -and [int]$word -le $choices.Count) {
        $choices[[int]$word - 1].Selected = -not $choices[[int]$word - 1].Selected
      }
      else { Write-Host 'Please type a number from the list.' }
    }
  }
}

Write-Host 'Note: this Windows installer has not been tested yet - please report how it goes.' -ForegroundColor Yellow

$TakeoverGiven = $PSBoundParameters.ContainsKey('Takeover')
if ($TakeoverGiven) {
  $Takeover = $Takeover.ToLower()
  if ($Takeovers -notcontains $Takeover) { Fail "unknown fader takeover '$Takeover' (use pickup, scaled or jump)" }
}

# -Theme and -PlayColour: checked here, written into the Push 2's settings.txt further down.
$PlayGiven = $PSBoundParameters.ContainsKey('PlayColour')
if ($PlayGiven) {
  $play = $PlayColour.Trim().ToLower() -replace '^#', ''
  if (@('theme', 'white', 'green', 'clip') -contains $play) { $PlayColour = $play }
  elseif ($play -match '^[0-9a-f]{6}$') { $PlayColour = $play.ToUpper() }
  else { Fail "unknown play colour '$PlayColour' (use theme, white, green, clip or six hex digits like FF8800)" }
}
$Theme = $Theme.Trim().ToLower()
if ($Theme -ne '' -and @($Devices | Where-Object { $_.Themes -contains $Theme }).Count -eq 0) {
  Fail "unknown theme '$Theme'. Themes: $((($Devices | ForEach-Object { $_.Themes }) | Where-Object { $_ }) -join ' ')"
}
$LookGiven = ($Theme -ne '') -or $PlayGiven
if ($LookGiven -and $Uninstall) { Fail "-Theme and -PlayColour can't be used with -Uninstall" }

# -Device: every ID must be a device; to install, it must also be signed. (Through
# install.bat, "a,b" arrives as one word, so split on commas here.)
$Explicit = $false
foreach ($id in (($Device -join ',') -split ',' | Where-Object { $_ -ne '' })) {
  $d = $Devices | Where-Object { $_.Id -eq $id.Trim() }
  if (-not $d) { Fail "unknown device '$id'. Devices: $AllIds" }
  if (-not $Uninstall -and $d.Ready -ne 'yes') { Fail "$id can't be installed from this copy of the project ($($d.Ready))" }
  $d.Selected = $true; $Explicit = $true
}
if ($Explicit -and $All) { Fail 'use -Device or -All, not both' }

if (-not (Get-Command ssh -ErrorAction SilentlyContinue) -or -not (Get-Command scp -ErrorAction SilentlyContinue)) {
  Fail 'ssh/scp not found. Install "OpenSSH Client" (Settings > System > Optional features), then try again.'
}

if (-not $MpcHost) {
  $MpcHost = Read-Host 'MPC address (e.g. mpc-xl.local, mpc-live-iii.local or an IP)'
  if (-not $MpcHost) { Fail 'no MPC address given' }
}
$Target = "root@$MpcHost"
$SshOpts = @('-o', 'ConnectTimeout=10')

# ---- talk to the MPC --------------------------------------------------------------
# One connection asks everything: the MPC's version and model, which devices are on it,
# and the APC's current fader takeover.
Write-Host "Connecting to $Target ..."
$probeCmd = "printf 'version='; cat /usr/share/Akai/SME0/VERSION 2>/dev/null; echo; " +
            "printf 'model='; tr -d '\000' < /sys/firmware/devicetree/base/model 2>/dev/null; echo; " +
            "if [ -d '/nvme/MPC Documents' ]; then echo docs=yes; else echo docs=no; fi; "
foreach ($d in $Devices) {
  $probeCmd += "if [ -d '$($d.Dest)' ]; then echo 'installed.$($d.Id)=yes'; else echo 'installed.$($d.Id)=no'; fi; "
  if ($d.TakesTakeover) {
    $probeCmd += "printf 'takeover.$($d.Id)='; grep -i -o -E '^ *faderTakeover *= *.?(pickup|scaled|jump)' '$($d.Dest)/settings.txt' 2>/dev/null | " +
                 "grep -i -o -E '(pickup|scaled|jump)`$' | head -n 1; echo; "
  }
}
$probe = & ssh @SshOpts $Target $probeCmd
if ($LASTEXITCODE -ne 0) {
  Fail ("couldn't connect to $Target. Check the address, that the MPC is on the same`n" +
        '       network, and that Developer SSH is on (see README.md).')
}
function Field($lines, [string]$name) {
  foreach ($line in $lines) { if ("$line" -like "$name=*") { return "$line".Substring($name.Length + 1).Trim() } }
  return ''
}
$Version = Field $probe 'version'
$Model = Field $probe 'model'
Write-Host "Found: $Model, MPC OS $Version"
if (-not $Version) { Fail "$MpcHost doesn't look like an Akai MPC (no MPC OS version found)." }
if ((Field $probe 'docs') -ne 'yes') {
  Fail "no '/nvme/MPC Documents' on this MPC. Only Gen2 MPCs (e.g. MPC XL, Live III) are supported so far."
}
foreach ($d in $Devices) { $d.Installed = ((Field $probe "installed.$($d.Id)") -eq 'yes') }
$OnMpc = @($Devices | Where-Object { $_.Installed })
$Signed = @($Devices | Where-Object { $_.Ready -eq 'yes' })

# ---- which devices ----------------------------------------------------------------
if ($Uninstall) {
  if ($Explicit) { }
  elseif ($OnMpc.Count -eq 0) { Write-Host 'Nothing to remove: none of these devices is on the MPC.'; exit 0 }
  elseif ($All -or $OnMpc.Count -eq 1) { foreach ($d in $OnMpc) { $d.Selected = $true } }
  elseif (-not $Yes) { ChooseDevices 'remove' $OnMpc }
  else { Fail "more than one device is on the MPC: say which to remove with -Device (or -All). Devices: $AllIds" }
}
else {
  if ($Signed.Count -eq 0) { Fail 'none of the devices in this copy of the project is signed (see tools\README.md)' }
  if ($Explicit) { }
  elseif ($All -or $Signed.Count -eq 1) { foreach ($d in $Signed) { $d.Selected = $true } }
  elseif ($TakeoverGiven -or $LookGiven) {
    # -Takeover alone means the device that has a fader takeover; -Theme and -PlayColour
    # alone, the device that has themes.
    foreach ($d in $Signed) {
      if ($TakeoverGiven -and $d.TakesTakeover) { $d.Selected = $true }
      if ($LookGiven -and $d.Themes.Count -gt 0) { $d.Selected = $true }
    }
  }
  elseif (-not $Yes) {
    foreach ($d in $Signed) { $d.Selected = $d.Installed }
    ChooseDevices 'install' $Signed
  }
  else {
    # Nobody to ask: update what is already there.
    foreach ($d in $Signed) { if ($d.Installed) { $d.Selected = $true } }
    if (@($Devices | Where-Object { $_.Selected }).Count -eq 0) {
      Fail "no device chosen, and none is on the MPC yet: say which with -Device (or -All). Devices: $AllIds"
    }
  }
}
$Chosen = @($Devices | Where-Object { $_.Selected })
if ($Chosen.Count -eq 0) { Write-Host 'Nothing chosen.'; exit 1 }
$TakeoverDevice = $null
$LookDevice = $null

# ---- uninstall --------------------------------------------------------------------
if ($Uninstall) {
  $toRemove = @()
  foreach ($d in $Chosen) {
    if ($d.Installed) { $toRemove += $d }
    else { Write-Host "$($d.Name): nothing to remove, '$($d.Dest)' isn't there." }
  }
  if ($toRemove.Count -eq 0) { exit 0 }
  Write-Host 'To remove from the MPC:'
  foreach ($d in $toRemove) { Write-Host "  $($d.Name): '$($d.Dest)'" }
  if (-not $Yes -and -not (Ask 'Remove?')) { Write-Host 'Cancelled.'; exit 1 }
  # A helper program is stopped first (its own script knows how; else the service by name),
  # and the copy it ran from is taken away.
  $removeCmd = 'set -e; '
  foreach ($d in $toRemove) {
    if ($d.Helper -ne '') {
      $removeCmd += "{ sh '$($d.Dest)/$($d.Helper).sh' stop || systemctl stop '$($d.Helper)'; } >/dev/null 2>&1 || true; rm -f '/run/$($d.Helper)'; "
    }
    $removeCmd += "rm -rf '$($d.Dest)'; "
  }
  $removeCmd += 'sync'
  & ssh @SshOpts $Target $removeCmd
  if ($LASTEXITCODE -ne 0) { Fail "couldn't remove the device folder(s)" }
  Write-Host 'Removed. A removed device stops working with the MPC after the MPC software restarts.'
}

# ---- install ----------------------------------------------------------------------
if (-not $Uninstall) {
  if ($TestedVersions -notcontains $Version) {
    Warn ("these scripts have only been tested on MPC OS $($TestedVersions -join ', ').`n" +
          "         The MPC checks a signature tied to its OS version, so on $Version it may`n" +
          "         silently refuse to load them (nothing breaks; the device just won't respond).")
    if (-not $Yes -and -not (Ask 'Install anyway?')) { Write-Host 'Cancelled.'; exit 1 }
  }
  if ($TestedModels -notcontains ($Model -replace '^Akai Professional ', '')) {
    Write-Host "Note: $Model hasn't been tested yet (tested: $($TestedModels -join ', '))."
  }

  # Check the local files of each chosen device.
  foreach ($d in $Chosen) {
    if ([IO.File]::ReadAllBytes((Join-Path $d.Dir "$($d.Script).lua")) -contains 13) {
      Fail ("$($d.Script).lua has Windows (CRLF) line endings, so the MPC would refuse it.`n" +
            '       Download the project again (GitHub ZIP, or git clone) without converting line endings.')
    }
    if ($d.Helper -ne '' -and [IO.File]::ReadAllBytes((Join-Path $d.Dir "$($d.Helper).sh")) -contains 13) {
      Fail ("$($d.Helper).sh has Windows (CRLF) line endings, so the MPC couldn't run it.`n" +
            '       Download the project again (GitHub ZIP, or git clone) without converting line endings.')
    }
    if ($d.Helper -ne '' -and -not $d.HelperBuilt) {
      Warn ("$($d.Name): its helper program ($($d.Helper)) is not built, so it is installed without.`n" +
            "         Build it with controllers/$($d.Id)/helper/build.sh (needs Go, and a shell) and run this again.")
    }
    if ($d.TakesTakeover -and -not $TakeoverDevice) { $TakeoverDevice = $d }
    if ($d.Themes.Count -gt 0 -and -not $LookDevice) { $LookDevice = $d }
  }

  # Theme and play colour: only written when asked for, into the settings the MPC has.
  if ($LookGiven) {
    if (-not $LookDevice) { Fail '-Theme and -PlayColour are for a device with themes: none of the chosen devices has any' }
    if ($Theme -ne '' -and $LookDevice.Themes -notcontains $Theme) {
      Fail "$($LookDevice.Id) has no theme '$Theme'. Themes: $($LookDevice.Themes -join ' ')"
    }
  }

  # Fader takeover: -Takeover, else ask, offering what the MPC has now (or the default).
  if (-not $TakeoverDevice) {
    if ($TakeoverGiven) { Warn '-Takeover ignored: none of the chosen devices has faders' }
  }
  elseif (-not $Takeover) {
    $current = (Field $probe "takeover.$($TakeoverDevice.Id)").ToLower()
    if ($Takeovers -notcontains $current) { $current = $DefaultTakeover }
    if ($Yes) { $Takeover = $current } else { $Takeover = ChooseTakeover $current }
  }

  Write-Host 'Copying files ...'
  $stageCmd = "rm -rf $Stage" + (($Chosen | ForEach-Object { " && mkdir -p $Stage/$($_.Id)" }) -join '')
  & ssh @SshOpts $Target $stageCmd
  if ($LASTEXITCODE -ne 0) { Fail "couldn't prepare $Stage on the MPC" }
  foreach ($d in $Chosen) {
    # Copy from inside the folder with plain file names: avoids scp reading "C:" as a host.
    Push-Location -LiteralPath $d.Dir
    $files = @("$($d.Script).ini", "$($d.Script).lua")
    if ($d.Helper -ne '') {
      $files += "$($d.Helper).sh"
      if ($d.HelperBuilt) { $files += $d.Helper }
      if ($d.HelperLib) { $files += "$($d.Helper).so" }
    }
    try { & scp -q @SshOpts @files "${Target}:$Stage/$($d.Id)/" } finally { Pop-Location }
    if ($LASTEXITCODE -ne 0) { Fail "copying $($d.Name) to the MPC failed" }
  }
  $installCmd = 'set -e; '
  foreach ($d in $Chosen) {
    $installCmd += "mkdir -p '$($d.Dest)'; cp $Stage/$($d.Id)/$($d.Script).ini $Stage/$($d.Id)/$($d.Script).lua '$($d.Dest)/'; "
    if ($d.Helper -ne '') {
      $installCmd += "cp $Stage/$($d.Id)/$($d.Helper).sh '$($d.Dest)/'; "
      if ($d.HelperBuilt) { $installCmd += "cp $Stage/$($d.Id)/$($d.Helper) '$($d.Dest)/'; " }
      if ($d.HelperLib) { $installCmd += "cp $Stage/$($d.Id)/$($d.Helper).so '$($d.Dest)/'; " }
    }
    if ($d.TakesTakeover) {
      $installCmd += "printf '%s\n' '-- $($d.Folder) settings, written by the installer (see the README).' " +
                     "'-- faderTakeover: pickup, scaled or jump' 'faderTakeover = $Takeover' > '$($d.Dest)/settings.txt'; "
    }
    if ($LookGiven -and $d -eq $LookDevice) {
      # Take out the lines that set what is being changed, keep every other line, add the new
      # ones. (No file yet: start one with a line saying what it is.) \042 is printf's way to
      # write a double quote, which a remote command here can't contain.
      $file = "'$($d.Dest)/settings.txt'"
      $new = "'$($d.Dest)/settings.txt.new'"
      $drop = @(); $add = ''
      if ($Theme -ne '') { $drop += 'theme'; $add += "printf 'theme = %s\n' '$Theme'; " }
      if ($PlayGiven) { $drop += 'playColou?r'; $add += "printf 'playColour = \042%s\042\n' '$PlayColour'; " }
      $installCmd += "[ -f $file ] || printf '%s\n' '-- $($d.Folder) settings (see the README). The installer and the display helper write this file.' > $file; " +
                     "{ grep -v -E '^[[:space:]]*($($drop -join '|'))[[:space:]]*=' $file || true; $add} > $new; mv $new $file; "
    }
  }
  $installCmd += "rm -rf $Stage; sync; "
  foreach ($d in $Chosen) {
    foreach ($ext in @('lua', 'ini')) {
      # prints e.g.  sum.push-2.lua=<sha256>
      $installCmd += "printf 'sum.$($d.Id).$ext='; sha256sum '$($d.Dest)/$($d.Script).$ext' | cut -d' ' -f1; "
    }
    if ($d.Helper -ne '') {
      # prints e.g.  sum.push-2.helper.sh=<sha256>  and, for the program,  sum.push-2.helper=<sha256>
      $installCmd += "printf 'sum.$($d.Id).helper.sh='; sha256sum '$($d.Dest)/$($d.Helper).sh' | cut -d' ' -f1; "
      if ($d.HelperBuilt) { $installCmd += "printf 'sum.$($d.Id).helper='; sha256sum '$($d.Dest)/$($d.Helper)' | cut -d' ' -f1; " }
      if ($d.HelperLib) { $installCmd += "printf 'sum.$($d.Id).helper.so='; sha256sum '$($d.Dest)/$($d.Helper).so' | cut -d' ' -f1; " }
    }
  }
  $sums = & ssh @SshOpts $Target $installCmd
  if ($LASTEXITCODE -ne 0) { Fail "couldn't install into '$DevicesDir'" }

  # The MPC's copies must be byte-for-byte the local files.
  foreach ($d in $Chosen) {
    foreach ($ext in @('lua', 'ini')) {
      $want = (Get-FileHash -LiteralPath (Join-Path $d.Dir "$($d.Script).$ext") -Algorithm SHA256).Hash.ToLower()
      $got = (Field $sums "sum.$($d.Id).$ext").ToLower()
      if ($got -ne $want) { Fail "$($d.Script).$ext on the MPC doesn't match (local $want, MPC $got)" }
    }
    if ($d.Helper -ne '') {
      foreach ($ext in @('.sh', '', '.so')) {
        if ($ext -eq '' -and -not $d.HelperBuilt) { continue }
        if ($ext -eq '.so' -and -not $d.HelperLib) { continue }
        $want = (Get-FileHash -LiteralPath (Join-Path $d.Dir "$($d.Helper)$ext") -Algorithm SHA256).Hash.ToLower()
        $got = (Field $sums "sum.$($d.Id).helper$ext").ToLower()
        if ($got -ne $want) { Fail "$($d.Helper)$ext on the MPC doesn't match (local $want, MPC $got)" }
      }
    }
    if ($d.TakesTakeover) { Write-Host "$($d.Name): installed to '$($d.Dest)' (verified). Fader takeover: $Takeover." }
    elseif ($LookGiven -and $d -eq $LookDevice) {
      $look = ''
      if ($Theme -ne '') { $look += " Theme: $Theme." }
      if ($PlayGiven) { $look += " Play colour: $PlayColour." }
      Write-Host "$($d.Name): installed to '$($d.Dest)' (verified).$look"
    }
    else { Write-Host "$($d.Name): installed to '$($d.Dest)' (verified)." }
  }

  # Helper programs: start the copy just installed, in place of the one running. This is not
  # the MPC software, and nothing of the MPC's own is restarted. Without a new program (it
  # isn't built here) one that is already on the MPC is started, if it isn't running.
  foreach ($d in $Chosen) {
    if ($d.Helper -eq '') { continue }
    $verb = 'start'
    if ($d.HelperBuilt) { $verb = 'restart' }
    $helperSh = "'$($d.Dest)/$($d.Helper).sh'"
    & ssh @SshOpts $Target "sh $helperSh $verb && sleep 2 && sh $helperSh status >/dev/null"
    if ($LASTEXITCODE -eq 0) {
      if ($d.HelperLib) {
        Write-Host "$($d.Name): its helper program ($($d.Helper)) is running. After a power-on its script starts it."
      } else {
        Write-Host "$($d.Name): its helper program ($($d.Helper)) is running. Without $($d.Helper).so (not built) the MPC"
        Write-Host "  can't start it: after the MPC has been switched off and on, run this again with -NoRestart."
      }
    }
    elseif ($d.HelperBuilt) {
      Warn "$($d.Name): its helper program ($($d.Helper)) did not start. See:  ssh $Target 'journalctl -u $($d.Helper) -n 20 --no-pager'"
    }
    else { Write-Host "$($d.Name): no helper program ($($d.Helper)) is running on the MPC." }
  }
}

# ---- restart the MPC software -----------------------------------------------------
$Again = '-Device ' + (($Chosen | ForEach-Object { $_.Id }) -join ',')
$doRestart = $false
if ($Restart) { $doRestart = $true }
elseif (-not $NoRestart) {
  Write-Host ''
  Write-Host 'The MPC loads device scripts when its software starts. Restarting it now'
  Write-Host 'LOSES ANY UNSAVED WORK on the MPC. (Or skip this and power-cycle the MPC later.)'
  if ($TakeoverDevice) { Write-Host "If you only changed the fader takeover, answer no: unplugging and replugging the $($TakeoverDevice.Folder) applies it." }
  if ($LookGiven -and $LookDevice) { Write-Host "If you only changed the theme or the play colour, answer no: unplugging and replugging the $($LookDevice.Folder) applies it." }
  $doRestart = Ask 'Have you saved, and should I restart the MPC software now?'
}

if ($doRestart -and $Uninstall) {
  Write-Host 'Restarting the MPC software (takes ~20 s) ...'
  & ssh @SshOpts $Target 'systemctl restart acvs'
  if ($LASTEXITCODE -ne 0) { Fail 'restart failed - restart or power-cycle the MPC yourself' }
  Write-Host 'Done.'
}
elseif ($doRestart) {
  # Each script logs "<script>: script file loaded" when the MPC accepts it, and
  # "<script>: ready" when it finds its device. Wait for the first from every chosen
  # script, then a little longer for the second.
  $allLoaded = ($Chosen | ForEach-Object { "j | grep -qi '$($_.Script): script file loaded'" }) -join ' && '
  $allReady = ($Chosen | ForEach-Object { "j | grep -qi '$($_.Script): ready'" }) -join ' && '
  $restartCmd = 't=@$(date +%s); systemctl restart acvs || exit 1; ' +
                'j() { journalctl -u acvs --since $t --no-pager 2>/dev/null; }; ' +
                'i=0; while [ $i -lt 20 ]; do sleep 2; i=$((i + 1)); if ' + $allLoaded + '; then break; fi; done; ' +
                'i=0; while [ $i -lt 4 ]; do if ' + $allReady + '; then break; fi; sleep 2; i=$((i + 1)); done; '
  foreach ($d in $Chosen) {
    $restartCmd += "j | grep -i '$($d.Script): ' | tail -n 5 | sed 's/^/$($d.Script)|/'; " +
                   "if j | grep -i '$($d.Script): ' | grep -qi 'failed'; then echo 'status.$($d.Script)=failed'; " +
                   "elif j | grep -qi '$($d.Script): ready'; then echo 'status.$($d.Script)=ready'; " +
                   "elif j | grep -qi '$($d.Script): script file loaded'; then echo 'status.$($d.Script)=loaded'; " +
                   "else echo 'status.$($d.Script)=none'; fi; "
  }
  Write-Host 'Restarting the MPC software (takes ~20 s) ...'
  $log = & ssh @SshOpts $Target $restartCmd
  if ($LASTEXITCODE -ne 0) { Fail 'restart failed - restart or power-cycle the MPC yourself' }
  foreach ($d in $Chosen) {
    $prefix = "$($d.Script)|"
    $lines = @($log | Where-Object { "$_".StartsWith($prefix) } | ForEach-Object { "$_".Substring($prefix.Length) })
    foreach ($line in $lines) { Write-Host "  log: $line" }
    # The last few log lines are shown; the verdict comes from the whole log (status.*).
    $status = Field $log "status.$($d.Script)"
    if ($status -eq 'failed') {
      Warn "$($d.Name): the MPC reported a problem with the script. See:  ssh $Target 'journalctl -u acvs | grep -i $($d.Script):'"
    }
    elseif ($status -eq 'ready') { Write-Host "$($d.Name): done - the script is running and has found the device." }
    elseif ($status -eq 'loaded') { Write-Host "$($d.Name): done - the script is loaded. Plug it in (or replug it). $($d.Hint)" }
    else {
      Write-Host "$($d.Name): the MPC restarted, but hasn't logged the script yet. Plug the device in; if"
      Write-Host "  nothing happens, check with:  ssh $Target 'journalctl -u acvs | grep -i $($d.Script):'"
    }
  }
}
elseif (-not $Uninstall) {
  Write-Host ''
  Write-Host 'Next: save your work, then restart the MPC (power-cycle it, or run'
  Write-Host "  install.bat -Restart $Again $MpcHost"
  Write-Host 'again), and plug the device in.'
  foreach ($d in $Chosen) { if ($d.Hint) { Write-Host "  $($d.Name): $($d.Hint)" } }
  if ($TakeoverDevice) { Write-Host "(If you only changed the fader takeover, unplugging and replugging the $($TakeoverDevice.Folder) is enough.)" }
  if ($LookGiven -and $LookDevice) { Write-Host "(If you only changed the theme or the play colour, unplugging and replugging the $($LookDevice.Folder) is enough.)" }
}
