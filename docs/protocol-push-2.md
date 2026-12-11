# Ableton Push 2: MIDI reference

What the Push 2 script relies on. The authority is Ableton's own document,
**"Ableton Push 2 MIDI and Display Interface Manual"**
(<https://github.com/Ableton/push-interface>); this page is the subset in use, with what
was seen on the MPC XL. All messages are on MIDI channel 1 unless a channel is given.

## Ports

USB ID `2982:1967`. On the MPC XL the Push shows up as ALSA client `Ableton Push 2`
with two ports, which the MPC software names:

| Port | Used for |
|---|---|
| `Ableton Push 2 Live Port` | Everything, in the Push's default (Live) mode. **The script binds this one.** |
| `Ableton Push 2 User Port` | Only used after a host switches the Push to User mode by sysex. The script never does. |

The **User** button does not switch modes by itself; it only sends CC 59.

## Pads

Notes **36–99**: `note = 36 + column + row × 8`, row 0 at the **bottom**, column 0 at the
left. Note-on velocity is how hard the pad was hit. Pressure after the hit is channel
pressure by default. Pad notes are fixed: the Push has no scale or octave setting of its
own.

Other notes the Push sends: **0–10** when an encoder is touched and **12** when the touch
strip is touched. The script takes these and ignores them, otherwise they would play the
current track. The touch strip's position is pitch bend.

## Buttons

Each button is a CC: **127 when pressed, 0 when released**.

| CC | Button | CC | Button |
|---|---|---|---|
| 3 | Tap Tempo | 9 | Metronome |
| 20–27 | Lower display row, left to right | 102–109 | Upper display row |
| 28 | Master | 29 | Stop Clip |
| 30 | Setup | 31 | Layout |
| 35 | Convert | 36–43 | Scene buttons, **bottom to top** (43 is the top one) |
| 44 / 45 / 46 / 47 | Left / Right / Up / Down | 48 / 49 | Select / Shift |
| 50 / 51 | Note / Session | 52 / 53 | Add Device / Add Track |
| 54 / 55 | Octave Down / Up | 56 / 57 / 58 | Repeat / Accent / Scale |
| 59 | User | 60 / 61 | Mute / Solo |
| 62 / 63 | Page Left / Right | 85 / 86 | Play / Record |
| 87 / 88 | New / Duplicate | 89 / 90 | Automate / Fixed Length |
| 110 / 111 / 112 / 113 | Device / Browse / Mix / Clip | 116 / 117 | Quantize / Double Loop |
| 118 / 119 | Delete / Undo | 64, 69 | Foot pedals (left unmapped) |

## Encoders

Relative: each message is how far the encoder turned since the last one, as 7-bit two's
complement. **1–63** = clockwise, **127 down to 65** = anticlockwise (127 is one step
back). This is the format the MPC's `AddInfiniteCCToQLink` expects, and Q-Link mode
worked on the XL with it.

| CC | Encoder |
|---|---|
| 14 | Tempo (the one with detents) |
| 15 | Swing (with detents too). The script uses it for the MPC's swing, and to scroll the scales while its scale page is open |
| 71–78 | The eight above the display |
| 79 | Master |

## Lights

- **Pad:** note-on with the pad's note; **velocity = palette index**.
- **Button:** CC with the button's number; **value = palette index**.
- **Channel = animation.** Channel 1 (index 0) is a steady colour. To animate, send the
  colour to start from on channel 1, then the colour to go to on the animation's channel:

  | Channel index | Animation |
  |---|---|
  | 0 | none |
  | 9 | pulse, a quarter note |
  | 12 | blink, a 16th |
  | 13 | blink, an 8th |

  The Push times these from MIDI clock when it gets one. Seen on the MPC XL
  (2026-12-09): playing clips pulse.

- **Single-colour (white) buttons** show only an entry's *white* value. The arrows are
  white (checked on the hardware); by Ableton's document so are Page, Octave, Shift,
  Select and most of the labelled keys, while the two display rows, the scene buttons,
  Play, Record, Automate, Mute, Solo and Stop Clip are RGB. Every entry the script
  writes has both an RGB colour and a white value, so either kind of button lights.

### The palette

A palette index stands for a colour (red, green, blue, each 0–255) **and** a white value
(0–255). Entries can be rewritten by sysex, so the script defines its own instead of
relying on the Push's defaults:

| Index | Colour |
|---|---|
| 52 | black (used instead of 0, so that "dark" is never a velocity-0 note-on) |
| 53 / 54 | idle grey / white |
| 55–62 | green, red, orange, blue: each bright, then dim |
| 63 | the play colour: what a playing or queued clip's pad goes to, and a playing scene's button |
| 64–90 | the MPC's 27 track and clip colours |
| 91–117 | the same 27, dimmed to a sixth |

Entries 53–63 are the **theme's**: the script has 21 themes, each with its own RGB
values for them (the `THEMES` table in `push2.lua`), and 63 can also be set by the user
(`playColour` in `settings.txt`). The dim entries are a sixth of the bright ones. The
logic never changes with the theme: "mute" is always index 59, whatever colour that is.
Entries 64–117 are the same in every theme.

A playing clip's pad is sent as two messages: its own colour (64–90) on channel 1, then
index 63 on the pulsing channel, so it goes back and forth between the two. If the two
colours are close (by squared component differences weighted 2:4:3, under 16000), or
`playColour = clip`, it goes from the clip's dim entry to its bright one instead.

White values: 255 for the bright entries, **96 (38%) for the idle ones**. Lower values
are hard to see on the white buttons (tried on the hardware: 12%, 38% and 100% were all
visible; 38% was chosen as the idle level).

The Push's own palette, used only for the start-up flash before the script's entries are
written: 122 = white, 127 = red (0 = black).

Sysex, shown without the `F0`/`F7` the MPC adds:

| Bytes | Meaning |
|---|---|
| `00 21 1D 01 01 03 <index> <r> <g> <b> <w>` | Set a palette entry. Each of r, g, b, w is **two** bytes: the low 7 bits, then the top bit (so 255 is `7F 01`). |
| `00 21 1D 01 01 05` | Reapply the palette, so LEDs already lit take the new entries. |

The script writes its 66 entries and reapplies once, a second after the Push is plugged
in (the first messages after a USB port opens can be lost). A change of theme (the Setup
button) rewrites entries 52–63, reapplies, and sends every light again. The entries are
not saved by the Push: switching it off restores its own palette.

## Trying messages by hand

[`tools/mpc_midi.py`](../tools/README.md#mpc_midipy) sends to and records from a
controller plugged into the MPC, without touching the script:

```
python3 tools/mpc_midi.py send mpc-xl.local "Push 2 Live" "B0 2C 36"    # Left arrow, white
python3 tools/mpc_midi.py capture mpc-xl.local "Push 2 Live" 10         # what the Push sends
```
