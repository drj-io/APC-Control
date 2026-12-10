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
| 9 | Fader takeover: pickup | With a fader away from its track's value, move it: the value holds until the fader passes it, then follows, also in fast sweeps. Repeat for Pan, Send and the master fader |
| 10 | Fader takeover: scaled | `./install.sh --takeover scaled --no-restart`, replug the APC. The value moves at once without a snap and reaches the top/bottom with the fader |
| 11 | Fader takeover: jump | `./install.sh --takeover jump --no-restart`, replug the APC. The value snaps to the fader position |
| 12 | Takeover after a change | In pickup or scaled: switch fader mode, move the window (Shift + arrows), or change the value on the MPC; the next fader move must not jump |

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

## Fader takeover — MPC XL, MPC OS 3.10.1.12, 2026-12-09

New in the script: pickup / scaled / jump, chosen at install and kept in
`settings.txt` beside the script (see
[`mpc-controller-scripts.md`](mpc-controller-scripts.md#the-lua-environment)).
Re-signed and deployed with `install.sh`.

| Test | How | Result |
|---|---|---|
| Script reads `settings.txt` on the MPC | journal after restart | ✅ `script file loaded`, `fader takeover: pickup`, `ready`; no `failed:` lines during the whole session |
| A changed setting applies on replug | change with `--takeover … --no-restart`, replug the APC, journal | ✅ `fader takeover: scaled` then `ready`; same for `jump` |
| **Pickup**, Volume | hands-on | ✅ holds until the fader passes the value, then follows, including quick sweeps |
| **Pickup**, Pan and master fader | hands-on | ✅ reported the same (the journal confirms Pan was selected) |
| **Scaled**, Volume | hands-on, after a replug | ✅ moves at once, no snap, reaches the top with the fader |
| **Jump**, Volume | hands-on, after a replug | ✅ snaps to the fader |
| Pickup / scaled in **Send** mode | hands-on | ❔ not confirmed: the journal shows Send mode (`fader mode: send 1`) was never selected during these runs |
| No jump after a fader-mode switch, a window move, or a change on the MPC | local harness only | ❔ not tried by hand on the MPC |
| Device mode unchanged | — | ❔ not re-tested (its code path is untouched apart from forgetting fader positions on exit) |

The takeover rules were also run on a computer, loading the real `apcMiniMk2.lua`
against a stubbed MPC (plain Lua 5.5; the MPC runs Lua 5.4): all three takeovers in
Volume, Pan, Send and on the master fader; pickup after a window move, after Device
mode and after an outside change; values at the top and bottom of the range; and
`settings.txt` in the installer's format, quoted, without spaces, with capitals and
CRLF, with an unknown value, empty, and not valid Lua (the last three give the default).
All passed.

## Installers — 2026-12-07

| Installer | Platform | Result |
|---|---|---|
| `install.sh` | macOS → MPC Live III (3.10.1.12) | ✅ install (hash verified), `--uninstall`, uninstall when absent, reinstall, unreachable-host error |
| `install.sh` | macOS → MPC XL (3.10.1.12), 2026-12-09 | ✅ `--takeover` (and bad values rejected before connecting), the question (1-3, a name, Enter for the current choice, a wrong answer asked again), `--yes` keeps the MPC's current choice, first install without `settings.txt` gives pickup, `--uninstall` removes `settings.txt` with the folder |
| `install.sh`, multi-device | macOS → MPC XL (3.10.1.12), 2026-12-09 | ✅ `--list`; `--device` (one, two); `--yes` with no device updates what is on the MPC; `--takeover` alone still means the APC; the tick list on a terminal; `--uninstall --device push-2`, also when it isn't there; one restart with a verdict per device. A reinstall of the APC left all three of its files byte-identical |
| `install.sh`, the Push 2's display helper | macOS → MPC XL (3.10.1.12), 2026-12-10 | ✅ `--device push-2 --no-restart`: the program, `push2-helper.sh` and `push2-helper.so` copied and verified, the helper started as the service `push2-helper` and drawing; a helper left running from `/tmp` by the old `deploy.sh` was stopped first (after a fix: the MPC's `pgrep -x` finds nothing, `pidof` does); a second install replaced the running one. `--uninstall --device push-2 --yes --no-restart`: the helper stopped (`Deactivated successfully`), no `push2-helper` process, service or `/run/push2-helper` left, the device's folder gone, the other device's folder and the MPC software untouched; a second `--uninstall` says there is nothing to remove; an install straight after brought the helper back. The folder's `settings.txt` goes with it (it was saved and put back by hand) |
| `install.sh` | Linux | ❔ untested |
| `install.bat` / `install.ps1` | Windows 10/11 | ❔ untested, including the `-Takeover` option and question and the Push 2's display helper |

## MPC Live III — in progress

Same MPC OS build as the XL (**3.10.1.12**, release) and the same `/nvme/MPC Documents`
layout, so the same signed `.ini` + `.lua` apply unchanged. Installed with
`install.sh`; the hands-on run of the two-way checklist above (with the APC plugged
into the Live III, confirming its ALSA port names match `APC mini mk2 Control`) is
still to do.
