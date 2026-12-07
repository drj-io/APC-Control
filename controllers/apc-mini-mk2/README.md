# APC mini mk2 clip launcher for MPC

Use an **Akai APC mini mk2** as an 8×8 clip launcher for the clip matrix on a
standalone **Akai MPC**. The pads launch clips and light up to show what each clip
is doing, the scene buttons launch rows, the track buttons select/stop/solo/mute/arm
tracks, and the faders set track volumes (and optionally pan/send/device).

It's a **device script**: a small Lua file the MPC loads by itself when the APC is
plugged in. Nothing on the MPC is patched or modified, and no computer is in the
signal path at run time.

> **Status:** verified end-to-end on an **MPC XL, MPC OS 3.10.1.12 (Gen2)** on
> 2026-12-07 — colour sync, play/queue/stop state, clip launch/stop, scene launch,
> faders→volume and Shift+arrow banking all working. Two local customisations are
> also in and tested: the **bottom row defaults to Clip-Stop**, and a **Drum/Note
> mode guard** snaps the pads back to the clip launcher automatically. See
> [`../../docs/testing.md`](../../docs/testing.md).

## Requirements

- An MPC running **MPC OS 3.10.1** with the **clip workflow** (the clip matrix)
  enabled — it needs the **MPC 3 Pro Pack**. (Check: the matrix shows real clip
  colours, not all-red pads.)
- An **APC mini mk2** (not the original APC mini), plugged into the MPC's USB-A host
  port. It is class-compliant USB-MIDI and enumerates on its own; no add-in needed.
- A computer with `ssh`/`scp` on the same network, to deploy the files once.

## Files

- `apcMiniMk2.lua` — the controller script. **Do not edit it**: the MPC won't load a
  script whose bytes don't match the checksum in the `.ini` (see
  [`../../tools/README.md`](../../tools/README.md) to re-sign after an edit).
- `apcMiniMk2.ini` — the signed descriptor the MPC reads (ports + script + checksum).
  This is the file you deploy alongside the `.lua`.
- `device.ini` — unsigned template (no checksum); only used to re-sign after editing
  the `.lua`.

## Install

1. Turn on the MPC's **Developer** SSH (Menu → Preferences → Enhancements: enable
   Enhancements, then Developer; then hold **SHIFT + MENU** → Developer). Login is
   `root`, no password — only do this on a network you trust, and turn it off when
   done.
2. From the repo root, deploy:
   ```
   tools/deploy.sh mpc-xl.local
   ```
   This copies both files to **`/nvme/MPC Documents/Devices/APC mini mk2/`** (the
   correct path for Gen2 hardware — *not* `/storage/...`, which other models use).
3. **Save your project**, then **restart the MPC app** so it loads the script.
4. Plug in (or replug) the APC. All pads flash white for ~1s, then show the matrix.

Check it loaded: `ssh root@mpc-xl.local 'journalctl -u acvs | grep apcMiniMk2'` —
a normal start shows `script file loaded` and `ready`.

## Controls

The 8×8 pads are a window onto the clip matrix, which can be larger; move the 8×8
window with Shift + the arrow buttons. Each pad is one clip slot, each row one
scene, each column one track. **Grid orientation on the MPC:** top row of the APC =
top row of the on-screen matrix; left column of the APC = leftmost track.

| Control | Press | With Shift held |
|---|---|---|
| Pad | Select and launch that clip. On an empty slot: stop that track | Select the clip without launching it |
| Scene buttons (right) | Launch that row (scene) | Buttons 1–5 (*clip stop / solo / mute / rec arm / select*): pick the **track-button mode**. Bottom button (*stop all clips*): stop all clips |
| Track buttons (bottom) | Apply the current **track-button mode** to that track (default here *Clip Stop*: stops that column's clips) | Buttons 1–4 (*volume / pan / send / device*): pick the **fader mode**. Buttons 5–8 (▲ ▼ ◀ ▶): move the window |
| Faders 1–8 | The **fader mode**'s parameter for the track in that column (volume by default) | |
| Master fader (9) | Master track volume (always) | |

### Fader modes

**Shift + track buttons 1–4** choose what the 8 faders control: **Volume**, **Pan**,
**Send** or **Device** (the plugin's Q-Links). Shift + *Send* again cycles Send 1→4.
While Shift is held, the active mode lights on the track-button row. The default is
Volume. The master fader always sets the master track's volume.

### Track-button modes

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

| Pad | Meaning |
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
  screen). Select another clip/track to see the real colour. *(Candidate for Phase 2
  tuning — see the top-level README roadmap.)*
- **Scene buttons** light while a scene plays, blink while queued/stopping. **Track
  buttons** light per the active track-button mode (or, with Shift held, show the
  fader mode).

## Troubleshooting

- **Nothing lights up.** Check both files are in
  `/nvme/MPC Documents/Devices/APC mini mk2/`, unedited, and that the MPC was
  restarted after copying. Check the log (above).
- **All pads red.** Script runs but the clip workflow isn't available — it needs the
  MPC 3 Pro Pack.
- **Pads went dark and don't launch.** Shift + *Drum* or Shift + *Note* (scene
  buttons 6/7) switch the APC into its own Drum/Note mode. This build's **mode guard**
  catches that (the APC announces the mode change by SysEx) and snaps the pads back to
  the clip launcher automatically, so you shouldn't get stuck. If you ever do, press
  the same combo again to return to Session mode.

## Uninstall

```
ssh root@mpc-xl.local 'rm -r "/nvme/MPC Documents/Devices/APC mini mk2"'
```
then restart the MPC.

## Licence

`apcMiniMk2.lua` and `apcMiniMk2.ini` are vendored from **Dara Gallagher's**
`mpc_tools` (<https://github.com/daragallagher/mpc_tools>, MIT) and then customised
here (Clip-Stop default + Drum/Note mode guard). See `../../THIRD_PARTY_LICENSES.md`.
