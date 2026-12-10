# APC-Control

Use an **Akai APC mini mk2** as a hands-on controller for the **clip matrix** on a
standalone **Akai MPC** — no computer needed once it's installed.

- The 8×8 pads launch and stop clips; their LEDs show each clip's **colour** and
  whether it's **playing, queued or recording**. Changes made on the MPC show up on
  the APC, and the other way round.
- Scene buttons launch rows; track buttons stop, solo, mute, arm or select tracks;
  Shift + arrows move the 8×8 window around a bigger matrix.
- The pads can switch to a **drum** layer (plays the MPC's current pad bank, including
  Pad Perform scales and chords) or the APC's own **note** layer (scales on the APC).
- The faders (off by default, so you can't bump anything by accident) control track
  **volume, pan, sends** or the plugin's **Q-Links**. You choose how a fader takes
  over a value it isn't sitting on: **pickup**, **scaled** or **jump**.

It runs as a **device script**, a small Lua program the MPC itself loads when the APC
is plugged in. Nothing on the MPC is patched or replaced.

## Compatibility

| | Status |
|---|---|
| **MPC XL**, MPC OS 3.10.1.12 | ✅ Tested end-to-end |
| **MPC Live III**, MPC OS 3.10.1.12 | 🟡 Should work, but untested |
| Other Gen2 MPCs (One+, Key 37/61, …) | ❔ Untested — probably works on 3.10.1.12; please report |
| Other MPC OS versions | ❔ Untested — the MPC may refuse to load the script (see [Signing](#editing-the-script-and-signing)) |
| Installer on **macOS** | ✅ Tested |
| Installer on **Linux** | ❔ Untested |
| Installer on **Windows** | ❔ Untested |

Needs the MPC's **clip workflow** (the Clip Matrix). If the APC lights every clip red,
your MPC doesn't have it enabled.

## Install

### 1. Turn on SSH access on the MPC

On the MPC: **Menu → Preferences → Enhancements**, enable Enhancements and
Developer, then hold **SHIFT + MENU** and turn on **Developer**. This lets your
computer copy files to the MPC (user `root`, no password).

> ⚠️ While it's on, anyone on your network can get full access to the MPC. Only use
> it on a network you trust, and turn it off again when you're done.

You'll need the MPC's network address: usually **`mpc-xl.local`** or
**`mpc-live-iii.local`**, otherwise its IP address (shown in the MPC's network /
Wi-Fi settings). The computer and MPC must be on the same network.

### 2. Get this project

Download it (**Code → Download ZIP** on GitHub, then unzip) or `git clone` it.

### 3. Run the installer

| Computer | Run | |
|---|---|---|
| **macOS** | In Terminal, in the project folder: `./install.sh` | tested |
| **Linux** | In a terminal, in the project folder: `./install.sh` | untested |
| **Windows 10/11** | Double-click **`install.bat`** | untested |

The installer asks for the MPC's address (or pass it: `./install.sh mpc-xl.local`),
checks the MPC's model and OS version, copies two files to
`/nvme/MPC Documents/Devices/APC mini mk2/` on the MPC, and verifies the copy.

It also asks which **fader takeover** you want: what a fader does while it isn't
where the MPC's value is, for example just after you switch fader mode.

| Takeover | What moving the fader does |
|---|---|
| **pickup** (default) | Nothing, until the fader passes the MPC's value; from then on the value follows. No jump. |
| **scaled** | Moves the value straight away, from where it is, catching up with the fader gradually. No jump. |
| **jump** | Snaps the value to the fader's position. |

To skip the question, pass the answer: `./install.sh --takeover scaled mpc-xl.local`
(Windows: `install.bat -Takeover scaled`). Run the installer again to change it; it
offers your current choice as the default, and the change applies when you unplug and
replug the APC (no MPC restart needed for that). More in the
[user guide](controllers/apc-mini-mk2/README.md#fader-takeover).

The first time you connect, SSH asks whether to trust the MPC (`Are you sure you want
to continue connecting?`): type `yes`.

### 4. Restart the MPC software and plug in the APC

The MPC loads device scripts when its software starts. **Save your project first**,
then either let the installer restart the MPC software (it asks), or power-cycle the
MPC. Plug the APC into the MPC's USB-A port: all pads flash white, then show the clip
matrix.

The script stays installed through reboots and only needs reinstalling if you change
it.

### Uninstall

`./install.sh --uninstall` (Windows: `install.bat -Uninstall`), then restart the MPC.

### Installing by hand

Any SFTP client (Cyberduck, FileZilla, WinSCP…) works too. Connect to the MPC as
`root` with no password, create the folder `/nvme/MPC Documents/Devices/APC mini mk2/`
and copy `controllers/apc-mini-mk2/apcMiniMk2.ini` and `apcMiniMk2.lua` into it. Use
**binary** transfer mode, since a client that converts line endings breaks the script.

For a fader takeover other than pickup, also put a text file named `settings.txt` in
that folder, holding the one line `faderTakeover = scaled` (or `jump`).

## Using it

The full guide (every button, the pad, fader and track-button modes, what the
lights mean, and troubleshooting) is in
[`controllers/apc-mini-mk2/README.md`](controllers/apc-mini-mk2/README.md).

Quick reference:

| Control | Does | With Shift |
|---|---|---|
| Pads | Launch a clip (empty slot: stop that track) | Select a clip without launching |
| Scene buttons | Launch a row | Choose the track-button mode; **Drum** / **Note** pad layers; stop all |
| Track buttons | Stop that track's clips (default mode) | Fader mode (Volume / Pan / Send / Device); arrows move the window |
| Faders | Off until you pick a fader mode | |

## How it works

MPC OS 3.10.1 has a built-in **Lua controller-script layer**: it scans
`MPC Documents/Devices/<folder>/` for `.ini` + `.lua` pairs and runs them inside the
MPC app. This script listens to the MPC's clip-matrix properties (clip colour, state,
selection, scene state) to light the APC, and calls the MPC's own actions (launch
clip/row, stop track, volume…) when you press things. The MPC only loads a script
whose `.ini` carries a matching checksum. The `.ini` in this repo is already signed
for MPC OS 3.10.1.12, so installing needs no signing. Your one install-time choice,
the fader takeover, is kept in a `settings.txt` beside the script, which the script
reads when it loads.

More detail: [`docs/`](docs/).

## Editing the script and signing

The MPC loads `apcMiniMk2.lua` only if `apcMiniMk2.ini`'s `checksum=` matches it, so
**any** edit to the `.lua` (even a comment) needs re-signing. A future MPC OS update
could also change what the checksum is computed with. Either way,
[`tools/sign_scripts.py`](tools/README.md) re-signs it using an MPC firmware image
**you** supply. Firmware images are never included in or committed to this repo.
Editing `.ini` fields such as port names needs no re-signing, and neither does
changing the fader takeover: that lives in `settings.txt` on the MPC, not in the `.lua`.

## Repository layout

```
install.sh / install.bat / install.ps1   installers (macOS+Linux / Windows)
controllers/apc-mini-mk2/
  apcMiniMk2.lua   the controller script
  apcMiniMk2.ini   its signed descriptor (ports + script + checksum)
  device.ini       unsigned template, used only when re-signing
  README.md        user guide: controls, modes, lights, troubleshooting
tools/
  sign_scripts.py  re-sign after editing the .lua (needs your own firmware image)
docs/
  protocol-apc-mini-mk2.md   APC mini mk2 MIDI reference
  mpc-controller-scripts.md  the MPC's Lua controller API, as far as it's known
  testing.md                 test checklist and on-device results
```

## Ideas and known gaps

- Drum mode covers the MPC's current 16-pad bank; it could span all 64 pads (four
  banks) via `AddNoteToMpcPadQuadrant`.
- Clip colours use the APC's nearest palette colour; the lookup could be tuned.
- The APC's own Note mode has its own scale settings (hold Shift + Note); it can't
  follow the MPC's Pad Perform scale, because the MPC doesn't expose that to scripts.

Tried it on another MPC model, OS version, or on Linux/Windows? Please open an issue
with what happened, so the compatibility table can be updated.

## Disclaimer

This is an independent community project, **not affiliated with or endorsed by Akai
Professional or inMusic**. "Akai", "MPC" and "APC" are their trademarks. It uses
the controller-script feature built into MPC OS and changes nothing on the MPC beyond
adding one folder of files. Turning on Developer SSH and installing
third-party scripts is **at your own risk**; the software comes with no warranty (see
[`LICENSE`](LICENSE)).

## Credits & licence

MIT — see [`LICENSE`](LICENSE). The controller script and signing tool started from
**Dara Gallagher's** [`mpc_tools`](https://github.com/daragallagher/mpc_tools) (MIT)
and were then extended here; the signer's seed method is from **Eurikon**'s open-mpc
plugin manager (MIT). See [`THIRD_PARTY_LICENSES.md`](THIRD_PARTY_LICENSES.md).
