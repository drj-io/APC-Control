# Testing the two-way bridge

How to verify the APC mini mk2 ⇄ MPC clip-matrix integration end-to-end, and the
results from the first on-device validation.

## Setup

1. Plug the APC into the MPC's USB-A host port.
2. **Save your project**, then install and load the script:
   `./install.sh --restart <mpc-address>` (see the [main README](../README.md#install)).
3. Confirm it loaded — the installer prints the log lines, or:
   `ssh root@<mpc-address> 'journalctl -u acvs | grep apcMiniMk2'` →
   `script file loaded` / `ready`, no Lua errors.
4. Have a **scratch** project (never your live work) with a few clips in different
   tracks, each given a distinct clip colour (Clip → long-press → Settings → Color).

## Two-way checklist

| # | Test | Expect |
|---|---|---|
| 1 | MPC → APC colour | Recolour a clip on the MPC; the matching APC pad changes colour |
| 2 | MPC → APC state | Launch a clip from the MPC screen; its APC pad goes blinking→pulsing green; stop it → back to solid clip colour; record → red treatment |
| 3 | APC → MPC launch | Press an APC pad; that clip queues/plays on the MPC |
| 4 | APC → MPC stop | Press an empty pad in a column; that track stops |
| 5 | Scene launch | Press an APC scene button; the whole row launches |
| 6 | Faders | Move fader *n*; track *n*'s volume follows on the MPC mixer; master fader → master track |
| 7 | Banking | Shift + ◀/▶ (or ▲/▼); the 8×8 window moves across a matrix larger than 8×8; LEDs refresh |
| 8 | Robustness | Reboot the MPC; the script auto-loads (files persist on `/nvme`). Trip Drum/Note mode (Shift + Scene 6/7) and recover (press again) |

Notes:
- **Banking needs a matrix bigger than 8×8** to show movement — add a 9th+ track
  (or 9th+ scene). With exactly 8×8 the window has nowhere to scroll.
- **Selection highlight:** a selected clip/track shows a highlight on the APC that
  masks its true colour (same reason a selected clip renders gray on the MPC screen).
  Deselect to see the real colour.

## First on-device validation — MPC XL, MPC OS 3.10.1.12 (Gen2), 2026-12-07

Run against a scratch `untitled` project with a Drum track, one clip coloured
Apricot, and (for banking) 9 Drum tracks. All with the **stock, unmodified** script.

| Test | Result |
|---|---|
| Script load (checksum valid, Control port bound) | ✅ `ready`, no errors |
| APC → MPC: press pad → clip launches | ✅ |
| APC → MPC: press empty pad → clip stops | ✅ |
| MPC → APC: clip colour (Apricot) | ✅ orange pad |
| MPC → APC: track colour (purple) | ✅ purple pad |
| MPC → APC: playing state | ✅ green pad |
| MPC → APC: stopped/Ready state | ✅ back to orange |
| Faders → track volume | ✅ on-screen fader follows |
| Scene launch | ✅ row launched |
| Shift + ▶/◀ banking (9 tracks) | ✅ window moved (deselect to see the revealed column's true colour) |

Grid orientation confirmed: **top-of-APC = top-of-matrix, column 1 = leftmost
track.** Conclusion: the architecture is fully validated on the XL; no code changes
were required for the chosen scope.

## Phase 2 customisations — validated on the XL, 2026-12-07

Two edits to `apcMiniMk2.lua`, re-signed from the user's firmware and deployed:

| Change | Test | Result |
|---|---|---|
| Bottom row defaults to **Clip-Stop** | Launch a clip; the column's bottom track button lights; a plain press of it stops the clip | ✅ lights + stops, no Shift |
| **Drum/Note mode guard** | Press Shift+Drum and Shift+Note | ✅ pads snap straight back to the clip launcher; no stuck Drum/Note mode, no flashing |

How the guard was derived: captured the APC's MIDI with
`arecordmidi -p 20:0,20:1 /tmp/x.mid` while pressing Shift+Drum/Note, which showed the
APC emits `F0 47 7F 4F 62 00 01 <mode> F7` on the Control port at each mode change
(see [`protocol-apc-mini-mk2.md`](protocol-apc-mini-mk2.md)). The guard reacts to that
rather than polling. The re-signed script loaded with `script file loaded` / `ready`
and no `failed:` lines (so `SetHandleSysex` was accepted).

> The snap-back guard was **superseded** the same day: once Drum/Note could be made
> useful, the same mode SysEx was repurposed to drive real drum and note modes (below)
> instead of bouncing out of them.

## Pad modes & faders — validated on the XL, 2026-12-07

Further edits to `apcMiniMk2.lua` (re-signed each time), driven by live testing:

| Change | Test | Result |
|---|---|---|
| **Drum mode** (Shift+Drum) | Select a kit, Shift+Drum, play the bottom-left 4×4 | ✅ pads play the kit and light in its pad colours; follows the selected track/bank; Shift+Drum again returns to clips |
| **Native Note mode** (Shift+Note) | Shift+Note, play an instrument track | ✅ APC shows its scale grid and plays the track — **after** two fixes (below) |
| Note mode first launched clips | — | ✅ fixed: tighten the `.ini` match to `APC mini mk2 Control`, and unmap the pad notes in note mode so they fall through to the track |
| **Device** faders (Shift+track 4) | Move faders onto plugin Q-Links | ✅ smooth and responsive via `AddAbsoluteCCToQLink` (was laggy with the Touch+Twist nudge) |
| **Volume** taper | Sweep a volume fader | ✅ gradual across the travel after squaring the position (was on/off — linear gain vs the MPC's square fader law) |
| **Faders off by default** | Faders at rest; Shift+mode to enable; Shift+active-mode to disable | ✅ no accidental volume bumps; Send steps 1→2→3→4→off; master live only while a mode is on |

Routing confirmed in **Preferences → MIDI/Sync**: `APC mini mk2 Notes` input has
**TRACK** enabled (and GLOBAL/CONTROL off), so native Note mode plays the current track.

## Installers — 2026-12-07

| Installer | Platform | Result |
|---|---|---|
| `install.sh` | macOS → MPC Live III (3.10.1.12) | ✅ install (hash verified), `--uninstall`, uninstall when absent, reinstall, unreachable-host error |
| `install.sh` | Linux | ❔ untested |
| `install.bat` / `install.ps1` | Windows 10/11 | ❔ untested |

## MPC Live III — in progress

Same MPC OS build as the XL (**3.10.1.12**, release) and the same `/nvme/MPC Documents`
layout, so the same signed `.ini` + `.lua` apply unchanged. Installed with
`install.sh`; the hands-on run of the two-way checklist above (with the APC plugged
into the Live III, confirming its ALSA port names match `APC mini mk2 Control`) is
still to do.
