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
`timer.Stop()`. `timer.Now()` is the low 32 bits of the milliseconds since 1970 (MPC XL,
2026-12-10: it read 1647326409 when the clock's milliseconds were 1796943656137), so it
goes round every 49 days: take differences with `& 0xFFFFFFFF`.

**Q-Links.** `AddInfiniteCCToQLink(ch, cc, qlinkIndex)` expects a relative encoder that
sends 1-63 for clockwise and 64-127 for anticlockwise. `SetInfiniteCCMagnitude(n)` scales
how far each step moves, `SetQLinkFineAdjust(bool)` switches fine adjustment.
`mpc.controlSurface.qlinks.GetNumQLinks()` is 16 on the XL.

**Controls.** `mappings.controlSurface.AddCCToControl(ch, cc, "Tap Tempo")` (and
`AddNoteToControl`) map straight to one of the MPC's own controls by name.
`IsControlMapped(name)` tells a real name from a made-up one, once a CC is mapped to it:
it is `false` for every name before, `true` afterwards for a name the MPC knows, and
still `false` for one it doesn't (MPC XL, 2026-12-10, with a spare CC that was unmapped
again).
- **Names the MPC knows:** `Tap Tempo`, `Sixteen Level`, `Erase`, `Sounds`, `Browser`,
  `Track Mixer`, `Pad Mixer`, `Matrix`, `Track Edit`, `Step Seq`, `Next Seq`,
  `Track Mute`, `Pad Mute`, `Track +`, `Track -`, `Copy`, `Undo`, `Loop On`, `Metronome`,
  `Arp Latch`, `Chord`, `Global Automation`, `Sampler`, `Q-Links`, `Zoom`, `Tune`,
  `Stem`, `Chop`, `Save`, `Enter`, `-/+`.
- **Not names:** `Note Repeat`, `Full Level`, `16 Level`, `16 Levels`, `Main`, `Menu`,
  `Browse`, `Shift`, `Play`, `Stop`, `Rec`, `Overdub`, `Play Start`, `Locate`.

Only Tap Tempo has been seen to *work* so far; the Push 2 script maps User and (in Note
mode) Delete this way.

**The MPC's buttons as objects.** `mpc.controlSurface.<id>` is a table for each of the
MPC's own buttons, with `Hold()` ("Keeps the button held down until release is called.
Make sure to call release!"), `Release()`, `Press()` and `DoublePress()` (listed for
`noteRepeat` and `main` on the MPC XL, 2026-12-10). `dataDial` also has `Twist`;
`touchStrip` has `Hold`, `Move`, `Release`; `pads` has `Press`, `Release`, `Tap` and
`…Virtual` forms of each. `mpc.tui` has `MouseDown`, `MouseDrag` and `MouseUp`. On the MPC XL the ids are, among others: `main`, `menu`, `browser`,
`trackMixer`, `padMixer`, `matrix`, `grid`, `programEdit`, `sampler`, `sampleEdit`,
`stepSeq`, `nextSeq`, `trackMute`, `padMute`, `noteRepeat`, `fullLevel`, `sixteenLevel`,
`erase`, `copy`, `undo`, `shift`, `play`, `playStart`, `stop`, `record`, `overdub`,
`locate`, `barBack`, `barForward`, `bank1`…`bank4`, `cursorUp/Down/Left/Right`,
`dataDial`, `inc`, `dec`, `enter`, `plusMinus`, `fKey1`…`fKey6`, `keypad1`…, `sounds`,
`loopOn`, `metronome`, `arp`, `arpLatch`, `chord`, `trackInc`, `trackDec`, `tapTempo`,
`save`, `window`, `zoom`, `tune`. The Push 2 script holds `noteRepeat` while Repeat is
down, because it has no control name (not yet tried by hand; `fullLevel` could be held
the same way, and was for the Accent key until that was taken out). `Press()` and `dataDial.Twist()` do work from a device script: see
[Working the MPC's own screen](#working-the-mpcs-own-screen-mpc-xl-2026-12-10).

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

**Virtual pad *n* is note 36 + *n* only in one setting of the MPC's Pad Perform.** Pad
Perform (the NOTES button) decides what the MPC's pads play on a plugin or keygroup
track, and the virtual pads follow it. It has no "off": its types are Chromatic, Notes,
Chords, Chromatic Chords, Progressions and Custom, each with a root, an octave and a
"Banks" choice (Continuous, or each bank starting again on the root, the 2nd, 3rd, 4th or
5th). On 2026-12-10 it was set to Notes, C Major, "Start on root note" in a new project
(bank C's pads read C4, D4, E4… in its window), and the Push 2's keys, built on 36 + *n*,
played wrong and repeated notes. Even on Chromatic, "Start on root note" repeats notes
from bank to bank (bank C then read C2, C#2, D2…). Nothing in the script API reads or sets
any of it: there is no `mpc.padPerform`, `mpc.controlSurface.padPerform` is only the
button, and a pad object has nothing but its colour. The one trace is
`pads.LightRGBColor(n)`: with Notes, C Major it read `{ff0000}` for pads 1, 8, 15 and 17
(the roots; the second bank starts on one again) and `{ffff00}` for the rest. `pads.virtual`
has 128 entries (0 to 127), `CurrentPopup` reads `Pad Perform` while its window is open.

**So a script that wants its own notes needs a keyboard, and a program on the MPC can be
one.** The MPC software finds its MIDI devices in the kernel's sequencer (ALSA,
`/dev/snd/seq`; `/proc/asound/seq/clients` lists them), and takes every readable port
there as a MIDI input, whoever made it: a client "Push 2" with a port "Keys" was
connected to within a second and a half and named "Push 2 Keys", with no window on the
MPC's screen (MPC XL, 2026-12-10). A port may also have several listeners, so a program
can hear a controller's port beside the MPC software. The Push 2's display helper does
both to play the Push's keys: see
[`push-2-display.md`](push-2-display.md#the-helper-as-a-midi-keyboard).

**A script can read a file anywhere with `loadfile`**, not only beside itself:
`loadfile("/tmp/push2-keys.lua", "t", {})` read a file in the MPC's memory-only `/tmp`,
and a missing file gives `nil` (MPC XL, 2026-12-10). The Push 2 script learns that way
whether the helper's keyboard is running.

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

### There, not yet tried

Read from the help text on the MPC XL (3.10.1.12), 2026-12-10, for the Push 2's keys, and
then looked for from the Push 2 script (a probe that listed each table's members). What
is said to exist below was listed there; what a function *does* is still the help text's
word until the Push 2 checklist rows 38 to 45 have been run. Akai's scripts use none of it.
The help text also names things a script does **not** get: those are marked.

- **Screens.** `mpc.engineMode` has `RequestModeChange(modeName)` ("may fail if the
  specified mode does not exist, or it is not permitted to enter said mode given the
  current state of the application"), `CurrentMode` and `CurrentPopup` (properties) and
  `GetCurrentMode()`, `GetCurrentPopup()`. On the Main screen `CurrentMode` read
  `Main Mode` and `CurrentPopup` read `No Popup`, so the names are the ones shown to the
  user, with spaces. **Not there:** `GetAvailableModes` and `SetCurrentMode`, so a script
  can't ask for the list. Names in the program next to `Main Mode`: `Track View`,
  `Next Sequence`, `Q-Link Edit`, `Step Sequencer`, `List Edit`, `MIDI Control`,
  `Looper`, `Clip Matrix`, `Clip Editor`, `Grid View`; elsewhere `Browser`,
  `Channel Mixer`, `Pad Mixer`, `Track Edit`, `Sample Edit`. The Push 2 script tries a
  screen's likely names in turn and keeps the one after which `CurrentMode` reads it.
- **Clips.** `mpc.clipMatrix`: `CreateClip` ("Create a clip in an empty slot"), `HasClip`,
  `DeleteClip`, `EditClip`, `CopyClip(fromColumn, fromRow, toColumn, toRow)`,
  `GetSelectedClipColumn()`, `GetSelectedClipRow()`. Coordinates are the whole matrix's,
  not the window's: the aperture's `ToGlobalColumn(localIndex)` and `ToGlobalRow` convert,
  and `GetGlobalRows()` is the matrix's height.
- **Rows and tracks.** `InsertRows(numRows)`, `InsertRowAndCapture` ("Inserts a row
  capturing the contents of the previous row"; no parameter names given), `ClearRow`,
  `DeleteRow`, `CopyRow`, `SelectRow(rowIndex)`; `CreateDrumTrack`, `CreateAudioTrack`,
  `CreatePluginTrack`, `CreateKeygroupTrack`, `CreateMidiTrack`, `DeleteTrack`,
  `CopyTrack(fromIndex, toIndex)`.
- **Recording.** `mpc.sequencer.quantiser` has `GetSwing()` / `SetSwing()`,
  `GetTimeDivision()` / `SetTimeDivision(text)`, `GetStrength`, `GetWindow`, `GetShift`
  and their setters beside `Enabled`. `mpc.sequencer` has `JumpToBeginning`, `JumpToEnd`,
  `JumpByBar(deltaBars)`, `JumpByBeat`, `BarBack`, `BarForward`, `Locate`,
  `GetCountInEnable()` / `SetCountInEnable()`, `PlayheadPosition`.
  `mpc.sequencer.recorderProperties` has only `EnablePunchIn`, `SetPunchInStartBBP` and
  `SetPunchInEndBBP`. **Not there:** `FixedLengthRecording` and the rest of the "sequence
  recorder properties" the help text lists (`RecordTo`, `RecordAtLoopStart`…), and the
  quantiser's `SwingLevel` property.
- **Popups.** `mpc.ui.popups.GetButtons()` ("the names of the available buttons to
  press"), `PushButton(buttonName)`, `ShowInfoPopup(title, content)`,
  `CloseCurrentPopup()`.
- **Files and sounds.** `mpc.project` has `Load(filepath)` ("Loads a file at the given
  path"), `LoadTrack(filepath, loadClips, loadArrange)` for an `.xtk` track file,
  `LoadSequence`, `New`, `Save`, `SaveTrack`. `mpc.samples` is the sample pool
  (`AddSample(filePath)`, `GetSampleNames`…). `mpc.tracks.currentTrack` has
  `PluginPresetName`, `PluginPresetIndex` (and `SetPluginPresetIndex`),
  `NextPluginPreset()`, `PrevPluginPreset()`, `GetPluginPresetNamePreview(index)`, and
  `Next()` / `Previous()` for the current track itself; `mpc.tracks` has `CreateTrack`,
  `Remove` and getters and setters by track name. (`mpc.engine` has `Quit`: not for a
  controller script.) Nothing was found that lists the MPC's files,
  plugins or sounds, and nothing that puts a plugin or an effect on a track: `mpc.tracks`
  and the track objects were listed in full. The next section is the way round that.

### Working the MPC's own screen (MPC XL, 2026-12-10)

Tried one call at a time from a console in the Push 2 script (a file of Lua beside the
script, read by the script's timer and run inside the MPC software; in the probe build
only), with screenshots between the calls.

- **Touches.** `mpc.tui.MouseDown(x, y)` then `MouseUp(x, y)` is a tap on the
  touchscreen, in pixels of the upright 1280 × 800 screen. A tap at (340, 484) on the
  Main screen puts the focus on the PLUGIN field of a plugin track. The Main screen was
  seen laid out two ways that day (the track's fields in a column on the left, with PRESET
  at about (340, 584); and across the lower half, with PLUGIN from about (302, 420) to
  (886, 510)): that point is inside the PLUGIN field in both.
- **Buttons.** `mpc.controlSurface.<id>.Press()` presses that button, and
  `dataDial.Twist(n)` turns the dial `n` clicks. Both take effect a moment *after* the
  call returns, so what they changed can't be read back in the same call.
- **A button is whatever the screen makes it.** `fKey5` is SELECT in the plugin list and
  MUTE on the Main screen (found by muting a track by mistake). A script that presses
  buttons must check what the MPC shows first, every time.
- **What is open.** `mpc.engineMode.CurrentPopup` reads `No Popup`, `New Plugin` (the
  list of plugins) or, for instance, `Insert Effect Parameter Edit`. `CurrentMode`
  changes at once on `RequestModeChange`.
- **The list of plugins.** With the PLUGIN field in focus, `dataDial.Press()` opens the
  MPC's list (`CurrentPopup` = `New Plugin`), `dataDial.Twist` moves through it,
  `fKey5.Press()` is SELECT and `fKey4.Press()` is CLOSE. The whole opening (make the
  track, `RequestModeChange("Main Mode")`, the tap, the dial press) can be sent in one
  call. `mpc.ui.popups.GetButtons()` is empty for this window, so `PushButton` is no use
  there.
- **The Browser.** `RequestModeChange("Browser")` shows it. There `dataDial.Twist` moves
  through the files and folders (the first click chooses the first row; a folder just
  opened has no row chosen), `fKey6.Press()` is OPEN on a folder (LOAD on a file: by its
  label, not tried), `cursorLeft.Press()` goes up a folder and `cursorRight.Press()`
  opens one. `fKey3` (AUDITION) opens a small panel of audition settings, which
  `CurrentPopup` does not report (it still reads `No Popup`) and which a second F3 does
  not close; a tap elsewhere does. F1 is SAMPLE ASSIGN and F2 plays the chosen file (by
  their labels, not tried).
- **Making tracks.** `mpc.clipMatrix.CreatePluginTrack()` made "Plugin 001" with the
  plugin Fabric and made it the current track, in the same call.
- **Presets.** Only `mpc.tracks.currentTrack` has them (`normalTracks[i]` does not).
  `PluginPresetIndex` counts from 0, `PluginPresetName` is its name, and
  `GetPluginPresetNamePreview(i)` names any preset without loading it: `0: Awakening`,
  `1: Melancholy Octaves`… A number past either end gives the nearest name, so the last
  name repeats; there is no count. On a track that isn't a plugin track the index is 0
  and the name empty. `NextPluginPreset()` loads the next preset (seen from the
  Push 2 script: nine steps, the index and the names following each); `PrevPluginPreset()`
  has not been called yet.
- **Nothing answers for itself.** Every `Help()` returned nil and printed nothing.
- **The names in the list** are nowhere in the API. They can be read off the screen from
  outside the MPC software, through the display driver:
  [push-2-display.md](push-2-display.md#the-mpcs-screen-on-the-push).
- **Third-party plugins** (not Akai's own) are also named in
  `/data/Settings/MPC/MPC.settings`, under `pluginList-arm-64bit`, with their maker and
  whether each is an instrument. The built-in ones are not in that file, and a script
  can't read it anyway.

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
