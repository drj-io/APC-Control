# MPC controller scripts (MPC OS 3.10.1)

MPC OS 3.10.1 has a built-in **Lua controller-script layer** for control surfaces.
A script is an `.ini` + `.lua` pair in a `Devices/<folder>/`. The MPC app loads it at
start and, when a matching MIDI device is connected, runs it inside the app — so a
control surface can both drive the MPC and show its state on LEDs, with no computer
in the signal path. This is the mechanism the APC mini mk2 script uses.

## Where scripts live

The app scans two locations:

- **Factory:** `/usr/share/Akai/SME0/Devices/Akai/` (e.g. `mpkMiniMkIV.lua`, a good
  second reference for the API — a full working clip-launch script).
- **User:** `<MPC Documents>/Devices/<folder>/`. On **Gen2** hardware (MPC XL, Live
  III, One+ …) MPC Documents is on **`/nvme`**, so the path is
  **`/nvme/MPC Documents/Devices/<folder>/`**. (`/storage/...`, seen in some community
  docs, is a different model's layout and is an empty, unused directory on the XL.)

Files on `/nvme` **persist across reboots**, so the controller survives power cycles —
unlike the `remote` add-in, whose preload lives on `/run` (tmpfs) and is lost on
reboot. You only need to restart the MPC app after you *change* a script file.

## The `.ini` descriptor

```ini
[info]
device=APC mini mk2
manufacturer=Akai
input=<name the script uses>,<match substring>
output=<name the script uses>,<match substring>
script=apcMiniMk2.lua
scriptVersion=1.0
checksum=<sha256(lua bytes + firmware seed)>
```

- `input=`/`output=` bind the script's logical port names to real MIDI ports whose
  ALSA name *contains* the match substring. Multiple lines = multiple ports.
- `checksum=` is an integrity field: the MPC loads the script only if it equals
  `sha256(<lua bytes> + <36-byte seed>)`, where the seed is a constant baked
  (obfuscated) into the MPC firmware. **It covers only the `.lua`** — editing `.ini`
  fields (port names etc.) needs no re-sign; editing the `.lua` does. See
  [`../tools/README.md`](../tools/README.md).

## The Lua environment

Probed on the MPC XL, MPC OS 3.10.1.12, on 2026-12-09 by logging from a signed test
copy of the script:

- **Lua 5.4.**
- **No `io` and no `os`**: both are `nil`, so a script can't open or write files with
  them. Also absent: `coroutine`, `utf8`. The MPC program does contain both libraries
  (their function names, `popen`, `execute`, `tmpname`, are in `/usr/bin/MPC`, Lua 5.4.7),
  but they are never opened: `package.loaded` holds only `OrderedTable`, `base`, `debug`,
  `json`, `json-ordered`, `math`, `package`, `string` and `table` (MPC XL, 2026-12-10,
  logged by the Push 2 script, which looks there for a way to start its display helper).
  **So by itself a script cannot run a program or start a process.** What is left is
  `package.loadlib`, which loads a native library into the MPC software itself. No Lua
  library is installed on the MPC to link against, so such a library can't use Lua's API;
  a function that ignores the Lua state and returns 0 needs none. The Push 2 script
  starts its display helper that way (seen on the MPC XL, 2026-12-10): see
  [push-2-display.md](push-2-display.md#starting-after-a-power-on).
  The MPC's own way to run a program is outside the script layer: with developer mode on,
  the MPC software offers to run an `autorun.sh` found in the root of a drive (as root,
  through a transient `autorun-sh.service`). It did not offer it after a power-on for
  drives that were already in.
- **Present:** `string`, `table`, `math`, `debug`, `package`, `require`, `load`,
  **`loadfile`**, `dofile`, `pcall`/`xpcall`, `print` (goes to the journal), plus the
  MPC's own `JSON`, `GetScript`, `console` and the `property_*` / `signal_*`
  constructors.
- `debug.getinfo(1, "S").source` is the path the MPC loaded the script from, e.g.
  `@/nvme/MPC Documents/Devices/APC mini mk2/apcMiniMk2.lua`, so a script can find its
  own folder.
- The device table (`apcMiniMk2`) holds the script's own entry points plus
  `clipMatrixAperture`, `mappings`, `midiOut`, `timer`, `Help` and `ResetControls`.
- Other files in the device folder are ignored by the MPC's scan; they don't stop the
  script loading.
- **`OnLoad` runs every time the device is plugged in**, not only at MPC start:
  unplugging and replugging the APC logged `ready` again each time. The `.lua` itself
  is only read when the MPC software starts.

### Settings without re-signing

Because the checksum covers every byte of the `.lua`, an install-time choice can't be
written into the script. The only way a script can read a file is `loadfile`, so the
APC script keeps its settings in a **`settings.txt` beside the script, read as Lua**:

```
faderTakeover = pickup
```

`loadSettings` in the script loads it with `loadfile(path, "t", env)`: text only, and
in an environment table of its own, so the file can't reach `mpc`, the device table or
the script's state. The environment's `__index` returns the name it is asked for, which
makes a bare word stand for itself, so values need no quotes (`"pickup"` works too).
A missing file, a file that isn't valid Lua, or an unknown value leaves the default,
and the reason is logged. The script reads it when the file is loaded and again in
`OnLoad`, so an edited `settings.txt` applies on the next replug of the APC.

## The clip-matrix API (what the script talks to)

The MPC app exposes a `clipMatrixAperture` object — an 8×8-ish movable window onto the
clip matrix (the matrix itself can be up to 16×16). Key members observed in the MPC
binary and the factory script:

**Window / setup**
- `SetColumns(n)`, `SetRows(n)` — window size (≤ 16×16).
- `SetFollowsTUI(bool)` — whether the window tracks the on-screen view (the APC script
  drives its own window, so it sets this false and moves the window itself).
- `MoveToColumn(...)`, `Bank*` / move helpers — scroll the window (Shift + arrows).

**Actions**
- `TriggerClip(col, row)` — launch/stop a clip (respecting launch quantize/mode).
- `TriggerRow(row)` — launch a scene (whole row).
- `StopClipsOnTrack(col)` — stop a track's clips.
- `SelectClip(col, row)` / `SelectTrack(col)` — move selection.

**Listenable properties (free to read; drive the LEDs)**
- `clipProperties[col][row].Colour` — the clip's colour.
- `clipProperties[col][row].State` — the state enum (see
  [`protocol-apc-mini-mk2.md`](protocol-apc-mini-mk2.md)).
- `clipProperties[col][row].Selected` — selection flag.
- `sceneProperties[row].State` — scene state (for the scene-button LEDs).

Property reads are free; the script repaints a pad from a property listener rather
than polling.

**MIDI in/out.** The script's `mappings.script` routes input to handlers:
`AddNoteToScript(ch, note)` / `AddCCToScript(ch, cc)` send matching notes/CCs to
`HandleMIDINoteOn` / `HandleMIDINoteOff` / `HandleMIDICC`. For SysEx there is no
per-message mapping: `SetHandleSysex(true)` makes incoming SysEx go to
`HandleMIDISysex(sysexChars)` (and be consumed; `false` lets it pass through).
`sysexChars` is the inner bytes **without** the `F0`/`F7` framing. Output is
`midiOut.SendMIDINoteOn(channel, note, velocity, portIndex)` and
`midiOut.SendMIDISysex(bytes, portIndex)` — `bytes` likewise without `F0`/`F7`. The
APC mini mk2 pad-mode handling uses exactly this (see
[`protocol-apc-mini-mk2.md`](protocol-apc-mini-mk2.md)).

A note maps to **one** target — the script, an MPC pad, or a Q-Link — never several,
so switching a control's job means removing the old mapping and adding the new one.
And a note the script does **not** map falls through to the MPC's normal input routing
(e.g. to the current track), which is how note mode plays the instrument.

**Playing the MPC's pads (drum mode).** `mappings.pads.AddNoteToMpcPad(ch, note,
padIndex)` routes an incoming note to MPC pad `padIndex` (0–15 = the current pad bank),
so hitting it is like hitting that pad on the MPC — it plays the current program (a kit,
or a melodic program in Pad Perform). `RemoveNoteToMpcPad(ch, note)` undoes it. The pad
colours are read from `mpc.controlSurface.pads[i].Colour` (listenable). There is **no**
`IsPressed` property on those pad objects in 3.10.1.12 (indexing it returns nil), so a
script can't flash a pad on hit. (There is also
`AddNoteToMpcPadQuadrant` for an 8×8 of all four banks, not yet used here.)

**Faders → Q-Links (device mode).**
`mappings.controlSurface.qlinks.AddAbsoluteCCToQLink(ch, cc, qlinkIndex)` maps a CC
directly to a Q-Link, setting it to the normalised CC value (smooth);
`RemoveAbsoluteCCToQLink(ch, cc)` undoes it. (`AddInfiniteCCToQLink` is the relative /
endless-encoder variant the factory MPK uses for its knobs.)

**Track volume** is a **linear gain** written to `track.Volume.value` (0..1); the
read-only `track.VolumeDB` documents the MPC's "square with boost" fader law, so the
script squares the fader position for a natural feel (see
[`protocol-apc-mini-mk2.md`](protocol-apc-mini-mk2.md)).

## Finding out what the API offers

The MPC program carries its own description of the script API: each function and
property name sits next to its parameter names and a sentence of help text. On the MPC:

```
strings -n 3 /usr/bin/MPC > /tmp/s.txt
grep -n -B2 -A4 '^SendMIDICC$' /tmp/s.txt      # then read around that line number
```

Not all of it is reachable from a device script (parts belong to Akai's own test
automation), so a call found this way still needs trying on the MPC.

What follows comes from that help text. On 2026-12-09 a probe in the Push 2 script
confirmed, on the MPC XL (3.10.1.12), that the functions named here exist and read back
the property values quoted. How the functions *behave* is the help text's word until the
Push 2 hardware checklist ([`testing-push-2.md`](testing-push-2.md)) has exercised them.

**MIDI out.** `midiOut.SendMIDINoteOn`, `SendMIDINoteOff` and `SendMIDICC` all take
`(channel, number, value, outputIndex)`; `outputIndex` counts the `output=` lines of the
`.ini` from 0. The stock scripts never send a CC, but it is there (the Push 2 needs it
for its button lights).

**Handlers.** Only notes, CCs and sysex can reach a script. There is no handler for pitch
bend, channel pressure or polyphonic aftertouch: those always carry on to the MPC's
normal input routing (the current track).

**The timer** repeats: after `timer.Start(ms)`, `HandleTimer` is called every `ms` until
`timer.Stop()`. `timer.Now()` is milliseconds since 1970.

**Q-Links.** `AddInfiniteCCToQLink(ch, cc, qlinkIndex)` expects a relative encoder that
sends 1-63 for clockwise and 64-127 for anticlockwise. `SetInfiniteCCMagnitude(n)` scales
how far each step moves, `SetQLinkFineAdjust(bool)` switches fine adjustment.
`mpc.controlSurface.qlinks.GetNumQLinks()` is 16 on the XL.

**Controls.** `mappings.controlSurface.AddCCToControl(ch, cc, "Tap Tempo")` (and
`AddNoteToControl`) map straight to one of the MPC's own controls by name.
`IsControlMapped(name)` does **not** tell you whether a name exists: it is `false` for an
unknown name and for a real one that isn't mapped. "Tap Tempo" is the only name
confirmed so far.

**Pads.** `mpc.controlSurface.pads.CurrentBank` is the pad bank, 0 for bank A. Writing
it changes the bank on the MPC (confirmed on the MPC XL, 2026-12-09); the highest value
it took was 3, and a write past that left it at 3 with no error. `pads.NumBanks` reads
`nil`. `pads.LightRGBColor(n)` (n from 1 to 64) returns text like `{ff0000}`, and
`pads.IsPadVisible(n)` a boolean: pad 17 was not visible with bank 3 current, so these
"virtual pads" look like the pads of banks A to D counted straight through.
`mappings.pads.AddNoteToVirtualPad(ch, note, index)` takes indices 0 to 63. On a plugin
track, with every Push pad mapped to the virtual pad of the same position, the pads
sounded the same notes as unmapped (36 to 99), so virtual pad *n* plays note 36 + *n*
there, whatever the current bank. This is the only way found for a script to decide
which note a pad plays: there is no function to change a note or to send one to a track.
Several controller pads may be mapped to one virtual pad (confirmed). The Push 2 script
builds its scales and layouts on this. The other way round doesn't work: calling
`AddNoteToVirtualPad` three times for one controller pad, with three indices, raises no
error, but the pad does not then play the three together (MPC XL, 2026-12-09; reported as
"chords don't work", what a pad did sound was not noted). So a script can't make a chord
pad.
`mappings.pads.AddNoteToMpcPadQuadrant(ch, note, quadrantIndex)` exists (untried).

**Files.** The MPC program contains help text for an `mpc.filesystem` with `Write`,
`Read`, `Remove` and `FileSizeMB`, but a controller script doesn't get them: there,
`mpc.filesystem` is a table whose only member is `Help` (logged on the MPC XL,
2026-12-09). `loadfile` remains the only way to read a file and there is no way to write
one, so a script's only outputs are MIDI and `print`.

**Tracks.** A track object (`mpc.tracks.normalTracks[i]`, `masterTracks[0]`) has
`Type` (a word: `Drum`, `Plugin`, `Keygroup`, `Clip`, `MIDI`, `CV`, `Audio`), `Name`,
`Colour`, `Volume`, `Pan`, `Send1`…`Send4` (numbers), `Mute`, `Solo`, `RecArm`
(booleans) and the functions `SetMute`, `SetSolo`, `SetRecArm`. Straight after the MPC
software starts, `normalTracks.Count` read **0** although track 0 could already be read:
the project isn't loaded yet when `OnLoad` runs at start-up, so a script must not assume
the track list is complete then.

**The window.** Besides the members above, the aperture has `CanMoveLeft/Right/Up/Down`
and `OriginX/OriginY` (properties), `BankLeft/Right/Up/Down()` and `trackProperties[col]`
(`Colour`, `Name`, `Selected`, `State`, and a `Type` that reads like `1:1:0`, not a word).
By the help text the `Bank` calls move by a whole window. On the MPC XL, Push 2 buttons
calling them were reported to do nothing, and no error was logged; how big the matrix was
at the time wasn't recorded, so this may be "not enough room for a whole window" and not
"never works". The Push 2 script now takes single steps with `MoveLeft(1)` and the like,
which stop at the edge.

**Transport and project.** `mpc.sequencer`: `Playing`, `Loop`, `MetronomeEnabled`,
`quantiser.Enabled` (booleans), `RecordState` and `OverdubState` (0 off, 1 primed,
2 running), and `TogglePlay()`, `TogglePlayStart()`, `Stop()`, `Record()`, `Overdub()`.
`mpc.project.BPM` can be written. `mpc.project.GlobalAutomationFilterType` is `Off`,
`Read` or `Write`; `AdvanceGlobalAutomationFilterType()` steps it.
`mpc.commandManager.Undo()` / `Redo()`. `mpc.ui.ShowTUIFeedback(text)` shows a short
message on the MPC's screen.

## Performance budget

Each native call costs roughly one audio block (~2.9 ms); issuing more than ~32 per
tick can stall the screen. The script batches LED refreshes to stay under budget;
property reads are free. Keep this in mind for any Phase 2 customisation.

## Confirmed on the MPC XL (2026-12-07)

- Model MPC XL, MPC OS **3.10.1.12**, aarch64 (Gen2).
- `defaultUseClipWorkflow = 1.0` → clip workflow active (real clip colours).
- User docs on `/nvme/MPC Documents`; `Devices/` created by the deploy step.
- The stock script loaded (`script file loaded` / `ready`), bound the Control port,
  and drove the APC correctly — see [`testing.md`](testing.md).
