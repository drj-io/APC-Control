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
  Port 1 : "APC mini mk2 Notes"      <- the APC's native Note mode sends melodic notes here
```

The controller script drives **only the Control port** (pads/buttons/faders/LEDs).
Two things about the ports matter in practice:

- **The `.ini` match must be the full `APC mini mk2 Control`, not `APC mini mk2`.** The
  short form is a substring of *both* port names, so it also pulls the Notes port into
  the script. That breaks the APC's native Note mode: those notes (48–60, see below)
  fall in the script's 0–63 pad range and launch clips instead of playing.
- **The MPC routes the Notes port to the current track.** In **Preferences →
  MIDI/Sync** the `APC mini mk2 Notes` input has **TRACK** enabled, so when the APC is
  in its own Note mode its notes play the selected track's instrument. (The Windows/MME
  name on the second `.ini` line, `MIDIIN2/MIDIOUT2 (APC mini mk2)`, does not match on
  Linux, so that line stays a deliberate no-op — the port is left free for this
  routing, not claimed by the script.)

Note: even with the tightened match, the MPC appears to hand the whole USB device to
the script, so Note-mode notes still reach it. The script therefore **unmaps the pad
notes while in Note mode** so they fall through to the track routing (see the script's
`enterNoteMode`).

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
- **Volume taper.** The MPC's writable `Volume` is a **linear gain** in 0..1, but its
  on-screen faders use a **"square" fader law** (the read-only `VolumeDB` property
  documents this). Writing the fader position linearly therefore feels on/off — the
  whole top of the travel sits within a few dB of unity. The script squares the
  position (`gain = p²`) so the fader feels like the on-screen one.
- **Takeover.** A fader only ever sends its absolute position, and only while it
  moves, so the script learns where a fader is the first time it moves. It remembers
  each fader's last position and compares it with the MPC value the fader controls,
  read back as a fader position (for volume, `sqrt(gain)`). That gives the three
  takeover behaviours (pickup / scaled / jump) described in the
  [user guide](../controllers/apc-mini-mk2/README.md#fader-takeover).
- **Device mode** doesn't process fader CCs in the script. It maps each fader CC
  straight to a Q-Link with `mappings.controlSurface.qlinks.AddAbsoluteCCToQLink`,
  which sets the Q-Link to the fader value directly (smooth), and removes the mapping
  on exit. (The earlier Touch+Twist "nudge" approach was laggy and is gone.)

## Pad-mode SysEx (drives the drum/note modes) — confirmed by capture

The APC switches its pads between **Session** (clip launcher), **Note** and **Drum**
modes (Shift + Scene 6/7 on the hardware). Pad-mode message, **confirmed** by an
`arecordmidi` capture on 2026-12-07:

```
F0 47 7F 4F 62 00 01 <mode> F7     mode: 0 Session, 1 Note, 2 Drum
```

Key finding: the APC **sends this message on the Control port whenever the mode
changes** (not only accepts it). Observed exactly:

```
Shift+Drum  ->  F0 47 7F 4F 62 00 01 02 F7   (APC -> host)
Shift+Note  ->  F0 47 7F 4F 62 00 01 01 F7
back        ->  F0 47 7F 4F 62 00 01 00 F7
```

The script enables incoming SysEx with `mappings.script.SetHandleSysex(true)` and
receives the message in `HandleMIDISysex(sysexChars)` (inner bytes, no F0/F7). It uses
the three modes differently, because the APC's own Drum mode is useless but its Note
mode is good:

- **Drum (2)** — the APC's native Drum mode leaves the pads dark and sends fixed notes
  we can't light, so the script **forces the APC back to Session** (sends
  `47 7F 4F 62 00 01 00`) to keep LED control, and toggles its **own** drum layer
  instead (see [`mpc-controller-scripts.md`](mpc-controller-scripts.md), `AddNoteToMpcPad`).
- **Note (1)** — the APC's native Note mode self-lights a scale grid and plays melodic
  notes on the Notes port, so the script **lets it stick** and just unmaps the pad
  notes so they reach the track (see the enumeration section above). Pressing a mode
  button again returns the APC to Session.
- **Session (0)** — the user left Note mode (or it's the forced-Session echo from the
  Drum branch, which is harmless): the script repaints the clip grid.

This reuse of the device's own mode SysEx mirrors the factory `mpkMiniMkIV.lua`, which
watches the MPK's analogous "device changed mode" SysEx.

Pad notes **inside** Drum/Note mode (also captured), for reference:
- **Drum mode:** pads send on the **Control port**, MIDI channel 10 (ch index 9),
  notes 64, 65, 66, 67… (The script doesn't use these — its drum layer runs in Session
  mode and routes pads to MPC pads via `AddNoteToMpcPad`.)
- **Note mode:** pads send on the **Notes port** (`APC mini mk2 Notes`), channel 1
  (ch index 0), a note-grid layout (48, 50, 52, 53, 55, 57, 59, 60… — a C-major scale).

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
