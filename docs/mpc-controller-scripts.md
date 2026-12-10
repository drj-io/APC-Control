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
  them. Also absent: `coroutine`, `utf8`.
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
