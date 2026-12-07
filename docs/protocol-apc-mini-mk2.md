# APC mini mk2 — MIDI protocol reference

Byte-level reference for the Akai APC mini mk2 (2022 RGB model: 8×8 pads, 9 faders,
8 track + 8 scene buttons, Shift). This is what the controller script relies on.
All messages are on the APC's **Port 0 ("Control")** unless noted; channel 0 unless
noted. Source: Akai's APC mini mk2 communication/protocol document plus on-device
verification on an MPC XL.

## USB / enumeration

Class-compliant USB-MIDI (VID `0x09E8`, PID `0x004F`). Plugged into the MPC's USB-A
host port it appears as an ALSA card with **two** sequencer ports. Verified names on
the MPC XL (`/proc/asound/seq/clients`):

```
Client 20 : "APC mini mk2"
  Port 0 : "APC mini mk2 Control"    <- pads, buttons, faders, LED feedback (Session)
  Port 1 : "APC mini mk2 Notes"      <- used only in the APC's own Drum/Note modes
```

The clip launcher uses **only the Control port**. The `.ini` match string
`APC mini mk2` matches it (it's Port 0). The second `.ini` line's Windows/MME name
`MIDIIN2/MIDIOUT2 (APC mini mk2)` does not match the Linux name `APC mini mk2 Notes`
and is a harmless no-op on the MPC.

## Pads (the 8×8 grid)

- **Notes `0x00`–`0x3F`.** Note number = `col + row*8`, with **note 0 = bottom-left**,
  left→right then bottom→top; top-right = `0x3F`. Not velocity-sensitive.
- Press = note-on, release = note-off.

### Pad LED — note-on `9c nn vv`

The **channel** `c` selects the lighting *behaviour*, the **velocity** `vv` selects
the *colour* from a fixed 128-entry palette (`vv = 0` is off):

| Channel | Behaviour |
|---|---|
| 0–6 | solid, brightness 10 % … 100 % |
| 7–10 | pulse, 1/16 … 1/2 |
| 11–15 | blink, 1/24 … 1/2 |

The script's conventions (matching the factory `mpkMiniMkIV.lua`): solid = ch 6,
pulse = ch 9/10, blink = ch 12/13. The colour palette is fixed in the APC firmware;
the script maps each MPC clip colour to its **nearest** palette entry, so colours can
look slightly different from the MPC screen.

## Side / bottom buttons (single-colour LEDs)

| Button | Notes | LED |
|---|---|---|
| Track buttons 1–8 (bottom row) | `0x64`–`0x6B` | red |
| Scene buttons 1–8 (right column) | `0x70`–`0x77` | green |
| Shift | `0x7A` | no LED |

Single-LED control is **note-on `90 nn vv`**: `vv` = `00` off, `01`/`03`–`7F` on,
`02` blink.

Track buttons 5–8 double as the arrows ▲ ▼ ◀ ▶ (with Shift → move the 8×8 window).
Track buttons 1–4 are silkscreened Volume/Pan/Send/Device (with Shift → fader mode).
Scene buttons are silkscreened Clip Stop/Solo/Mute/Rec Arm/Select/Drum/Note/Stop All
(with Shift → track-button mode, or Drum/Note = the APC's own pad modes).

## Faders

- **Faders 1–9: CC `0x30`–`0x38`** (fader 9 = master), absolute position (0–127).

## Pad-mode SysEx (Drum/Note guard)

The APC can switch its pads between **Session** (clip launcher), **Note** and **Drum**
modes. In Note/Drum the pads leave the clip grid and the Session LED feedback stops.

- Set mode: `F0 47 7F 4F 62 00 01 <mode> F7`  (`<mode>` 0 Session, 1 Note, 2 Drum)

Shift + Scene 6/7 on the hardware triggers Note/Drum mode. A **mode guard** (Phase 2)
can listen for a non-zero `<mode>` and send `F0 47 7F 4F 62 00 01 00 F7` to force
Session back. That single outgoing SysEx contains none of the bytes the MPC's
script-SysEx path treats specially, so it is safe to send from the script.

## Clip State → LED mapping

State enum (from the MPC binary): `0 NoSlot, 1 Empty, 2 Ready, 3 WillPlay, 4 Playing,
5 WillStopPlaying, 6 WillRecord, 7 Recording, 8 WillStopRecording, 9–11 overdub`.

| State | APC pad |
|---|---|
| Empty / NoSlot | dark (dim white if selected) |
| Ready (2) | solid, clip's colour (white if none) |
| WillPlay (3) | blinking green |
| Playing (4) | pulsing green |
| WillStopPlaying (5) | fast-blinking green |
| WillRecord (6) / Recording (7) | blinking → solid red |
| overdub (9–11) | pulsing orange |
