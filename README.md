# MPC-Control

Use other makers' controllers as hands-on control surfaces for a standalone **Akai MPC**
— no computer needed once they're installed. Each controller is a separate script, and
you install the ones you own.

| Controller | What it does on the MPC | Guide | Status |
|---|---|---|---|
| **Akai APC mini mk2** | Clip launcher, drum and note pads, faders for volume / pan / sends / Q-Links | [guide](controllers/apc-mini-mk2/README.md) | ✅ tested on the MPC XL |
| **Ableton Push 2** | Clip launcher, transport, encoders for volume / pan / sends / Q-Links, drum pads and keys in scales, the MPC's screens, plugins, presets and browser from the Push, its display in 21 themes | [guide](controllers/push-2/README.md) | 🟡 first hardware pass on the MPC XL; [details](docs/testing-push-2.md) |

## The controllers in short

### APC mini mk2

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

### Push 2

- The 8×8 pads launch and stop clips, in each clip's **colour**, and show whether it's
  **playing, queued or recording**. Scene buttons launch rows; the arrows, Page and
  Octave keys move the window around a bigger matrix.
- **Note** turns the pads into the MPC's 16 **drum pads**, or into **keys** in a root,
  scale and layout chosen on the Push (in key, chromatic or piano). The keys play the
  same whatever the MPC's Pad Perform is set to.
- The eight encoders control track **volume, pan, sends** or the **Q-Links**, and never
  jump. The buttons under the display select, mute, solo, stop or arm tracks. Play,
  record, metronome, tap tempo, tempo, swing, quantise, loop, automation and undo have
  their own keys.
- Other keys open the MPC's **screens** (Mix, Clip, Device, Browse, Master), add a
  track of a chosen type, choose a **plugin and its preset**, **browse files**, and
  make, copy or delete clips.
- The **display** shows the tracks and their values in one of 21 **themes**. A small
  helper program on the MPC draws it and plays the keys; it is installed with the
  script and starts by itself.

The Push 2 is the newer of the two: what has and hasn't been tried on an MPC is in
[`docs/testing-push-2.md`](docs/testing-push-2.md).

Each controller runs as a **device script**, a small Lua program the MPC itself loads
when the controller is plugged in. Nothing on the MPC is patched or replaced. (The
Push 2 adds a helper program beside its script: see [How it works](#how-it-works).)

## Compatibility

| | APC mini mk2 | Push 2 |
|---|---|---|
| **MPC XL**, MPC OS 3.10.1.12 | ✅ Tested end-to-end | 🟡 First hardware pass; [what has been checked](docs/testing-push-2.md) |
| **MPC Live III**, MPC OS 3.10.1.12 | 🟡 Should work, but untested | ❔ Untested |
| Other Gen2 MPCs (One+, Key 37/61, …) | ❔ Untested — probably works on 3.10.1.12; please report | ❔ Untested; please report |
| Other MPC OS versions | ❔ Untested — the MPC may refuse to load the script (see [Signing](#editing-the-script-and-signing)) | ❔ The same |

The installer is ✅ tested on **macOS**, and ❔ untested on **Linux** and **Windows**.

Needs the MPC's **clip workflow** (the Clip Matrix). If the controller lights every pad
red, your MPC doesn't have it enabled.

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
checks the MPC's model and OS version, and asks **which controllers** to install: a
list you tick, with the ones already on the MPC ticked for you. For each it copies two
files to its own folder under `/nvme/MPC Documents/Devices/` on the MPC and verifies
the copy. The **Push 2** also gets the program that draws on its display, in the same
folder, started at once (this doesn't touch the MPC software).

To skip the list, name them: `./install.sh --device push-2 mpc-xl.local`, several as
`--device apc-mini-mk2,push-2`, or `--all`. `./install.sh --list` shows the names.
(Windows: `install.bat -Device push-2`, `-All`, `-List`.)

Each controller has a choice or two of its own:

- **APC mini mk2: fader takeover**, which is what a fader does while it isn't where the
  MPC's value is, for example just after you switch fader mode. **pickup** (the
  default) does nothing until the fader passes the MPC's value, **scaled** moves the
  value at once from where it is and catches up gradually, **jump** snaps the value to
  the fader. The installer asks; to skip the question, pass the answer:
  `./install.sh --takeover scaled mpc-xl.local` (Windows: `install.bat -Takeover scaled`).
  Run the installer again to change it; the change applies when you unplug and replug
  the APC. More in its [guide](controllers/apc-mini-mk2/README.md#fader-takeover).
- **Push 2: theme and play colour.** One of 21 themes (the look of its lights and
  display) and the colour a playing clip pulses to:
  `./install.sh --theme neon --play-colour FF8800 mpc-xl.local` (Windows:
  `install.bat -Theme neon -PlayColour FF8800`). Without these options the installer
  leaves the Push 2's settings as they are; the Setup button on the Push changes the
  theme too. Pictures and the choices are in its
  [guide](controllers/push-2/README.md#themes-and-the-play-colour).

The first time you connect, SSH asks whether to trust the MPC (`Are you sure you want
to continue connecting?`): type `yes`.

### 4. Restart the MPC software and plug in the controller

The MPC loads device scripts when its software starts. **Save your project first**,
then either let the installer restart the MPC software (it asks), or power-cycle the
MPC. Plug the controller into the MPC's USB-A port: all pads flash white, then show the
clip matrix. (The Push 2 also needs its power supply, or its lights are very dim.)

The scripts stay installed through reboots and only need reinstalling if you change
them. The Push 2's display program starts by itself, also after a power-on: there is
nothing to run by hand. (The MPC keeps no start-up setting through a power-off, so the
Push 2 script starts the program each time it finds the Push, through a small library
of its own, `push2-helper.so`. Seen on the MPC XL;
[details](docs/push-2-display.md#starting-after-a-power-on).) If the display stays dark
all the same, run the installer again with `--no-restart` (Windows: `-NoRestart`): it
starts the display without touching the MPC software.

### Uninstall

`./install.sh --uninstall` (Windows: `install.bat -Uninstall`), then restart the MPC.
The Push 2's display program is stopped and removed with it.
With more than one controller installed it asks which to remove; or name it:
`./install.sh --uninstall --device push-2`.

### Installing by hand

Any SFTP client (Cyberduck, FileZilla, WinSCP…) works too. Connect to the MPC as
`root` with no password, create the controller's folder under
`/nvme/MPC Documents/Devices/` and copy its files into it. Use **binary** transfer
mode, since a client that converts line endings breaks the script.

| Controller | Folder | Files, from `controllers/` |
|---|---|---|
| APC mini mk2 | `APC mini mk2` | `apc-mini-mk2/apcMiniMk2.ini`, `apcMiniMk2.lua` |
| Push 2 | `Push 2` | `push-2/push2.ini`, `push2.lua`, and for the display and the keys `push2-helper`, `push2-helper.sh`, `push2-helper.so` |

A text file named `settings.txt` in the same folder holds the choices, and is optional.
APC mini mk2: the one line `faderTakeover = scaled` (or `jump`; without it, pickup).
Push 2: its theme and play colour (see its
[guide](controllers/push-2/README.md#themes-and-the-play-colour)).

## Using it

Each controller has a full guide (every button, the modes, what the lights mean, and
troubleshooting): [APC mini mk2](controllers/apc-mini-mk2/README.md),
[Push 2](controllers/push-2/README.md).

**APC mini mk2** quick reference:

| Control | Does | With Shift |
|---|---|---|
| Pads | Launch a clip (empty slot: stop that track) | Select a clip without launching |
| Scene buttons | Launch a row | Choose the track-button mode; **Drum** / **Note** pad layers; stop all |
| Track buttons | Stop that track's clips (default mode) | Fader mode (Volume / Pan / Send / Device); arrows move the window |
| Faders | Off until you pick a fader mode | |

**Push 2** quick reference:

| Control | Does | With Shift |
|---|---|---|
| Pads | **Session:** launch a clip (empty slot: stop that track); Select + pad selects without launching. **Note:** drum pads or keys | |
| Scene buttons | Launch a row | |
| Buttons under the display | Select a track; after Mute, Solo or Stop Clip: mute, solo or stop it | Record arm |
| Buttons above the display | What the encoders control: Volume / Pan / Sends 1–4 / Q-Links | |
| Encoders | The chosen value for the eight tracks in the window; master volume; tempo | Fine adjustment |
| Play, Record | Play / stop; record | Play from the start; overdub |
| Scale | The page for the keys' root, scale and layout | |
| Setup | Next theme | Previous theme |

## How it works

MPC OS 3.10.1 has a built-in **Lua controller-script layer**: it scans
`MPC Documents/Devices/<folder>/` for `.ini` + `.lua` pairs and runs them inside the
MPC app. A script listens to the MPC's properties (clip colour and state, scene state,
track mute and solo, transport…) to light its controller, and calls the MPC's own
actions (launch clip/row, stop track, volume…) when you press things. The MPC only
loads a script whose `.ini` carries a matching checksum. The `.ini` files in this repo
are already signed for MPC OS 3.10.1.12, so installing needs no signing. What you can
choose (the APC's fader takeover, the Push 2's theme and play colour) is kept in a
`settings.txt` beside the script, which the script reads when it loads and each time the
controller is plugged in.

Two things on the Push 2 are beyond a script: its display is a USB connection of its
own, and a script can't play a note of its choosing. So a small **helper program** runs
on the MPC beside the Push 2 script. It draws the display from what the script reports,
and plays the keys as a MIDI keyboard of its own, "Push 2 Keys". The script starts it
through a small library that the MPC software loads
([details](docs/push-2-display.md)).

More detail: [`docs/`](docs/).

## Editing the script and signing

The MPC loads a script (`apcMiniMk2.lua`, `push2.lua`) only if the `checksum=` in the
`.ini` beside it matches, so **any** edit to a `.lua` (even a comment) needs re-signing. A future MPC OS update
could also change what the checksum is computed with. Either way,
[`tools/sign_scripts.py`](tools/README.md) re-signs it using an MPC firmware image
**you** supply. Firmware images are never included in or committed to this repo.
Editing `.ini` fields such as port names needs no re-signing, and neither does
changing the fader takeover or the Push 2's theme: those live in `settings.txt` on the
MPC, not in the `.lua`.

Before installing an edited script, run [`tests/run.sh`](tests/README.md): it checks
each controller on its own, on your computer, including (given the firmware image)
that the signature still matches. The Push 2's helper is built with
`controllers/push-2/helper/build.sh` (needs Go and Zig); the built files are kept in
the repo, so this is only for changing the helper.

## Repository layout

```
install.sh / install.bat / install.ps1   installers (macOS+Linux / Windows)
controllers/<controller>/                one folder per controller: apc-mini-mk2, push-2
  <script>.lua     the controller script (apcMiniMk2.lua, push2.lua)
  <script>.ini     its signed descriptor (ports + script + checksum)
  device.ini       unsigned template, used only when re-signing
  device.conf      what the installer needs: name, folder on the MPC, script, settings
  push-2 only:
  push2-helper     the program that draws on the Push's display, built for the MPC
  push2-helper.sh  runs it on the MPC as a service
  push2-helper.so  the library the script loads to start it after a power-on, built for the MPC
  helper/          their source (Go, and one C file); build.sh builds both, deploy.sh is for
                   working on them. The built files are kept here, so installing needs no compiler
  README.md        user guide: controls, modes, lights, troubleshooting
tests/
  run.sh           check one controller, or all, on a computer (no MPC needed)
  lib/mpc_stub.lua a stand-in for the MPC's script environment
  <controller>/    that controller's tests
tools/
  sign_scripts.py  re-sign after editing a .lua (needs your own firmware image)
  mpc_midi.py      send MIDI to / record MIDI from a controller plugged into the MPC
docs/
  mpc-controller-scripts.md  the MPC's Lua controller API, as far as it's known
  protocol-apc-mini-mk2.md   APC mini mk2 MIDI reference
  protocol-push-2.md         Push 2 MIDI reference
  testing.md                 APC mini mk2: test checklist and on-device results
  testing-push-2.md          Push 2: the same
  push-2-display.md          Push 2: how the display is driven, and what is left to do
  images/push-2-themes/      Push 2: pictures of the 21 themes
```

## Ideas and known gaps

**APC mini mk2**

- Drum mode covers the MPC's current 16-pad bank; it could span all 64 pads (four
  banks) via `AddNoteToMpcPadQuadrant`.
- Clip colours use the APC's nearest palette colour; the lookup could be tuned.
- The APC's own Note mode has its own scale settings (hold Shift + Note); it can't
  follow the MPC's Pad Perform scale, because the MPC doesn't expose that to scripts.

**Push 2** (the full list is in its [guide](controllers/push-2/README.md#known-gaps))

- The newer keys (Browse, choosing a plugin and preset, New, Duplicate, Delete, Repeat,
  User) are only partly confirmed on an MPC.
- The keys cover C1 to D♯7, and held pads don't light. Drum mode covers the current
  16-pad bank.
- Fixed Length, Convert and Accent do nothing, and nothing puts an insert effect on a
  track.

Tried it on another MPC model, OS version, or on Linux/Windows? Please open an issue
with what happened, so the compatibility table can be updated.

## Disclaimer

This is an independent community project, **not affiliated with or endorsed by Akai
Professional, inMusic or Ableton**. "Akai", "MPC" and "APC" are trademarks of the
first two, "Ableton" and "Push" of Ableton. It uses the controller-script feature built
into MPC OS and changes nothing on the MPC beyond adding one folder of files per
controller. The Push 2's folder includes a helper program that runs on the MPC, and a
small library that the MPC software loads to start it. Turning on Developer SSH and
installing third-party scripts is **at your own risk**; the software comes with no
warranty (see [`LICENSE`](LICENSE)).

## Credits & licence

MIT — see [`LICENSE`](LICENSE).

- The **APC mini mk2** script and the signing tool started from **Dara Gallagher's**
  [`mpc_tools`](https://github.com/daragallagher/mpc_tools) (MIT) and were then
  extended here. The signer's seed method is from **Eurikon**'s open-mpc plugin manager
  (MIT). See [`THIRD_PARTY_LICENSES.md`](THIRD_PARTY_LICENSES.md).
- The **Push 2** script and its helper were written here. The built helper contains
  Go's `golang.org/x/image` and `golang.org/x/text` libraries (BSD licence, in
  [`THIRD_PARTY_LICENSES.md`](THIRD_PARTY_LICENSES.md)) and fonts under the SIL Open
  Font License ([list](controllers/push-2/helper/fonts/README.md)).
