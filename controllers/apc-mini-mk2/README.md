# APC mini mk2 for the MPC clip matrix

Use an **Akai APC mini mk2** as a control surface for a standalone **Akai MPC**. The
8×8 pads are a clip launcher for the clip matrix — they launch clips and light up to
show what each clip is doing — and they can also switch to a **drum pad** layer or the
APC's own **note** layer to play the current track. The scene buttons launch rows, the
track buttons select/stop/solo/mute/arm tracks, and the faders (off by default) set
track volume, pan, send or the plugin's Q-Links.

It's a **device script**: a small Lua file the MPC loads by itself when the APC is
plugged in. Nothing on the MPC is patched or modified, and no computer is in the
signal path at run time.

> **Status:** tested end-to-end on an **MPC XL, MPC OS 3.10.1.12**; installs
> cleanly on an **MPC Live III** (same OS). See the compatibility table in the
> [main README](../../README.md#compatibility) and the results in
> [`../../docs/testing.md`](../../docs/testing.md).

## Requirements

- A Gen2 MPC (tested: MPC XL; Live III in progress) on **MPC OS 3.10.1.12**, with the
  **clip workflow** (the Clip Matrix) available. (Check: the APC shows real clip
  colours, not all-red pads.)
- An **APC mini mk2** (not the original APC mini), plugged into the MPC's USB-A host
  port. It's a standard USB-MIDI device; no drivers or add-ins needed.

## Files

- `apcMiniMk2.lua` — the controller script. **Editing it means re-signing**: the MPC
  won't load a script whose bytes don't match the checksum in the `.ini` (see
  [`../../tools/README.md`](../../tools/README.md)).
- `apcMiniMk2.ini` — the signed descriptor the MPC reads (ports + script + checksum).
  Installed alongside the `.lua`.
- `device.ini` — unsigned template (no checksum); only used to re-sign after editing
  the `.lua`. It also documents the port-match strings (see Troubleshooting → Note mode).
- `settings.txt` — not in this repo: the installer writes it on the MPC, beside the two
  installed files. It holds the [fader takeover](#fader-takeover) and can be changed
  without re-signing.

## Install

Run the installer from the project folder — `./install.sh` on macOS/Linux, or
double-click `install.bat` on Windows — as described in the
[main README](../../README.md#install). It asks which
[fader takeover](#fader-takeover) you want and copies both files to
**`/nvme/MPC Documents/Devices/APC mini mk2/`** on the MPC. Then save your project,
restart the MPC software (the installer offers to), and plug in the APC: all pads
flash white for ~1 s, then show the matrix.

Check it loaded: `ssh root@<mpc-address> 'journalctl -u acvs | grep apcMiniMk2'` — a
normal start shows `script file loaded`, the `fader takeover:` in use, then `ready`
once the APC is connected.

## Controls

The 8×8 pads are a window onto the clip matrix, which can be larger; move the 8×8
window with Shift + the arrow buttons. Each pad is one clip slot, each row one
scene, each column one track. **Grid orientation on the MPC:** top row of the APC =
top row of the on-screen matrix; left column of the APC = leftmost track.

| Control | Press | With Shift held |
|---|---|---|
| Pad (clip mode) | Select and launch that clip. On an empty slot: stop that track | Select the clip without launching it |
| Scene buttons (right) | Launch that row (scene) | Buttons 1–5 (*clip stop / solo / mute / rec arm / select*): pick the **track-button mode**. **Drum** / **Note** (6/7): switch the pads to drum / note layer. Bottom (*stop all clips*): stop all clips |
| Track buttons (bottom) | Apply the current **track-button mode** (default *Clip Stop*: stops that column's clips) | Buttons 1–4 (*volume / pan / send / device*): pick/toggle the **fader mode**. Buttons 5–8 (▲ ▼ ◀ ▶): move the window |
| Faders 1–8 | The active **fader mode**'s parameter for the track in that column (**off by default**) | |
| Master fader (9) | Master track volume — only while a fader mode is on | |

## Pad modes

The 8×8 grid has three modes. **Shift + the scene buttons silkscreened Drum / Note**
switch between them, exactly as they're labelled:

- **Clip** (default) — the clip launcher described above.
- **Drum** — **Shift + Drum** toggles it. The bottom-left **4×4** plays the MPC's
  **current 16-pad bank** (via the MPC's own pad engine), lit in the kit's pad
  colours, so it follows whatever the selected track/program is — a drum kit, or a
  melodic program in the MPC's **Pad Perform** (Notes / Chords / Progressions) scale.
  Switch the A/B/C/D bank on the MPC and the 4×4 follows. The other 48 pads are dark
  and inert. **Shift + Drum** again returns to the clip launcher. (The APC's pads
  aren't velocity-sensitive, so hits are fixed-velocity.)
- **Note** — **Shift + Note** hands the pads to the APC's *own* native Note mode: it
  self-lights a musical scale grid and plays melodic notes into the MPC's **current
  track**. The scale, root note, octave and row layout are set **on the APC**, not the
  MPC: per Akai's APC guide, **hold Shift + Note** to show its settings page (16
  scales including Chromatic, a show/hide non-scale-notes toggle, rows in 3rds to
  octaves). Press **Shift + Note** (or return to Session on the APC) to come back to
  the clip launcher.

Which of Drum vs Note gives you MPC-driven scales/chords: **Drum mode** mirrors the
MPC's pads, so it follows the MPC's Pad Perform scale/chord mode. **Note mode** uses
the APC's own scale layout. Both play the currently selected track.

## Fader modes

The 8 faders are **off by default**, so a stray bump can't change anything while you
play. **Shift + track buttons 1–4** turn a mode on:

- **Volume**, **Pan**, **Send**, **Device** (the plugin's Q-Links).
- **Toggle off:** Shift + the mode that's already active turns the faders back off.
- **Send** steps **1 → 2 → 3 → 4 → off** on repeated Shift + Send.
- **Device** maps each fader straight to a Q-Link, so it tracks the knob smoothly.
- Volume uses the MPC's **square fader law**, so the fader feels like the on-screen
  one across its whole travel (not on/off).

While Shift is held, the active mode lights on the track-button row; if the faders are
off, none of buttons 1–4 are lit. The **master fader** (9) sets the master track's
volume, but only while some fader mode is on.

## Fader takeover

A fader is often not where the MPC's value is: you just switched fader mode, moved
the 8×8 window to other tracks, or changed the value on the MPC itself. The **fader
takeover** decides what happens when you then move that fader. You choose it when you
install.

| Takeover | Moving the fader… | Ableton calls it |
|---|---|---|
| **pickup** (default) | does nothing until the fader passes the MPC's value (or lands within two steps of it); from then on the value follows the fader | Pickup |
| **scaled** | moves the value at once, from where it is, in the direction you move; the value uses up its remaining range over the fader's remaining travel, so both reach the top or the bottom together | Value Scaling |
| **jump** | sets the value to the fader's position | None |

- With **scaled**, the less travel the fader has left, the faster the value moves. A
  fader near the top that controls a low value takes it to full in that short distance.
- It applies to the **Volume, Pan and Send** modes and to the **master fader**.
  **Device** mode always jumps: there the MPC maps the faders straight to the Q-Links
  and the script never sees them move.
- The script learns where a fader is the first time you move it, so with pickup or
  scaled the very first touch of a fader after start-up may do nothing.

**Changing it:** run the installer again, e.g. `./install.sh --takeover scaled`
(Windows: `install.bat -Takeover scaled`), or edit `settings.txt` in the device folder
on the MPC. It holds one line:

```
faderTakeover = pickup
```

The new choice applies the next time the APC is plugged in, so unplugging and
replugging it is enough; no MPC restart is needed for this.
The log shows what is in use: `fader takeover: pickup`. If `settings.txt` is missing
or the value isn't one of the three, the script uses pickup and the log says why.

## Track-button modes

**Shift + a scene button** (top to bottom: *Clip Stop / Solo / Mute / Rec Arm /
Select*) chooses what a plain press of the 8 track buttons does. Default here is
**Clip Stop** (a plain press stops that track's clips; the button lights while its
column has a playing/queued clip). The stock default was *Select*. While Shift is
held, the scene column shows the active mode lit.

| Mode | A track button… | Its light is on when |
|---|---|---|
| Select | makes that track the current track | it's the current track |
| Clip Stop | stops the clips on that track | that column has a clip playing or queued |
| Solo | toggles solo on that track | the track is soloed |
| Mute | toggles mute on that track | the track is muted |
| Rec Arm | toggles record-arm on that track | the track is armed |

You can also stop a track by pressing an **empty pad** in its column.

## Lights

| Pad (clip mode) | Meaning |
|---|---|
| Dark | Empty slot |
| Solid, in the clip's colour | Clip ready (white if it has no colour) |
| Blinking green | Queued to play |
| Pulsing green | Playing |
| Fast-blinking green | Queued to stop |
| Blinking → solid red | Recording (queued, then running) |
| Pulsing orange | Overdubbing |

- Clip colours are shown with the APC's nearest palette colour, so some look
  slightly different from the MPC's screen.
- **Selection highlight:** a selected clip/track shows a highlight that masks its
  true colour on the APC (the same reason a selected clip renders gray on the MPC
  screen). Select another clip/track to see the real colour.
- **Drum mode** lights the 4×4 in the MPC pad colours (no flash on hit: the MPC
  doesn't report pad presses to scripts). **Note mode** LEDs are drawn by the APC itself.
- **Scene buttons** light while a scene plays, blink while queued/stopping. **Track
  buttons** light per the active track-button mode (or, with Shift held, show the
  fader mode).

## Troubleshooting

- **A fader does nothing.** The faders are off until you pick a fader mode (Shift +
  track buttons 1–4). With the default **pickup** takeover a fader also does nothing
  until it passes the MPC's current value: sweep it through its travel once. See
  [Fader takeover](#fader-takeover).
- **Nothing lights up.** Check both files are in
  `/nvme/MPC Documents/Devices/APC mini mk2/`, unedited, and that the MPC was
  restarted after copying. Check the log (above).
- **All pads red.** Script runs but the clip workflow isn't available — it needs the
  MPC 3 Pro Pack.
- **Pads stopped launching clips / changed layout.** You're in **Drum** or **Note**
  mode (Shift + Drum/Note). Press the same combo again to return to the clip launcher.
- **Note mode plays clips instead of the instrument.** The pad notes must reach the
  track, not the script. Two things make that work and are already set here: the
  script binds **only** the APC's *Control* port (the `.ini` match is the full
  `APC mini mk2 Control`, not the shorter `APC mini mk2`, which would also grab the
  Notes port), and in note mode the script unmaps the pad notes so they fall through
  to the MPC. Also check **Preferences → MIDI/Sync**: the **APC mini mk2 Notes** input
  should have **TRACK** enabled.
- **Drum pads silent or wrong.** The pads play the **current track's** program — make
  sure the track with your kit (or a melodic program) is selected, and the right
  A/B/C/D pad bank is up on the MPC.

## Uninstall

`./install.sh --uninstall` (Windows: `install.bat -Uninstall`) from the project
folder, then restart the MPC. By hand:
`ssh root@<mpc-address> 'rm -r "/nvme/MPC Documents/Devices/APC mini mk2"'`.

## Licence

`apcMiniMk2.lua` and `apcMiniMk2.ini` are vendored from **Dara Gallagher's**
`mpc_tools` (<https://github.com/daragallagher/mpc_tools>, MIT) and then customised
here (Clip-Stop default; script drum mode; native note-mode routing; direct-mapped
Device faders; volume taper; faders off by default; fader takeover). See
`../../THIRD_PARTY_LICENSES.md`.
