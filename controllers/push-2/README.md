# Ableton Push 2 on the MPC

Use an **Ableton Push 2** as a control surface for a standalone Akai MPC: launch clips,
run the transport, mix with the encoders and play drums or notes on the pads, in any key
and scale. Install it
with the installer in the project root (see the [main README](../../README.md#install)),
choosing **Ableton Push 2**.

> **Status:** first hardware pass on an MPC XL (MPC OS 3.10.1.12), 2026-12-09. What has
> and hasn't been checked is in [`docs/testing-push-2.md`](../../docs/testing-push-2.md).

## Before you start

- **Use the Push's power supply.** On USB power alone the Push limits its lights to a
  very low brightness.
- **The Push's display is drawn by a helper program** on the MPC. The installer copies
  it beside the script and starts it, and the script asks for it again each time it finds
  the Push, also after a power-on, so there is nothing to do by hand (how:
  [Known gaps](#known-gaps)). Without it the display stays dark and everything else works.
  When you change a mode on the Push, the MPC's own screen shows a short message as
  well, for example "Push 2: encoders Pan".
- Needs the MPC's **clip workflow** (the Clip Matrix). If every pad turns red when you
  plug the Push in, your MPC doesn't have it enabled.

Plug the Push into the MPC's USB-A port: all pads flash white for a second, then show
the clip matrix.

## The pads

**Session** (the default) and **Note** choose what the 8×8 pads do. The active one is lit.

### Session: the clip launcher

The pads are a window onto the MPC's clip matrix: columns are tracks, rows are scenes,
top-left pad = top-left clip.

| Pad shows | Means |
|---|---|
| Dark | Empty slot |
| The clip's colour | A clip, stopped |
| Blinking between its colour and white | About to play (or, blinking fast, about to stop) |
| Pulsing between its colour and white | Playing |
| Red, blinking or pulsing | About to record / recording |
| Orange, blinking or pulsing | About to overdub / overdubbing |

White here is the **play colour**, which you can change, as you can the rest of the
colours: see [Themes and the play colour](#themes-and-the-play-colour). A clip that is
itself white (or has no colour) pulses between dim and bright white.

- **Press a pad** to launch that clip. Pressing an empty slot stops the track, as on
  the MPC.
- **Select + pad** selects the clip without launching it.
- The **scene buttons** (right of the pads) each launch a whole row. A playing scene's
  button is in the play colour.
- The **arrow keys** move the window by one track or scene; **Page ◀ ▶** and
  **Octave ▲ ▼** move it by up to a whole window (8). Each of these is lit only while
  there is somewhere to go in its direction: with no more than 8 tracks and 8 scenes
  they are all dark.

### Note: play the current track

Press **Note**. The layout follows the current track's type:

- **Drum tracks** (and clip programs): the bottom-left 4×4 pads are the MPC's 16 pads,
  in the same positions and colours. They play the current pad bank; change bank with
  **Octave ▲ ▼** or on the MPC. The other pads do nothing.
- **Everything else**: keys, in the root, scale and layout you choose on the
  [scale page](#keys-and-scales). The touch strip is pitch bend.

The keys reach the MPC as a MIDI keyboard of their own, **Push 2 Keys**, which you will
see among the MPC's MIDI inputs. The program that draws the Push's display also plays
it: it hears the pads and sends the MPC the note each one stands for. So the keys play
the current track as any keyboard does, and the MPC's own **Pad Perform** setting (which
changes what the MPC's pads play) makes no difference to them.

**Layout** switches between keys and drum pads by hand. The choice lasts until you
change track.

### Keys and scales

Out of the box the keys are C major in the chromatic layout: one semitone per pad along
a row, each row a fourth above the one below, C1 in the bottom-left corner.

**The lights** show the scale: root notes in the **current track's colour**, the
scale's other notes white, notes outside the scale dark. (On a track that is white or
has no colour: roots white, the other scale notes dim.)

**Scale** opens the scale page, and closes it again; it is bright while the page is
open. On the page the two rows of buttons by the display choose the key, and the display
labels them:

![The scale page on the Push 2's display, in each theme](../../docs/images/push-2-themes/all-scale.png)

| Buttons, from the left | Do |
|---|---|
| Upper row 1–6 | Root **C, G, D, A, E, B** |
| Lower row 1–6 | Root **F, B♭, E♭, A♭, D♭, G♭** |
| Upper 7 | Next **layout**: In key → Chromatic → Piano |
| Lower 7 | Next **row spacing**: Fourths → Thirds → Sequential |
| Upper 8 / Lower 8 | Previous / next **scale** |
| **Swing** encoder (it clicks) | Scrolls through the scales, one a click |

The chosen root's button is bright. Every change takes effect at once, and the MPC's
screen names it ("Push 2: D Dorian, in key"), so the page works without the display. The
pads keep playing while the page is open; the two rows go back to tracks and encoder
modes when you close it.

| Layout | The pads |
|---|---|
| **In key** | Only the scale's notes, so there are no wrong ones. Each row starts three scale steps above the one below (Thirds: two; Sequential: the rows follow on from each other) |
| **Chromatic** | Every semitone, the scale shown by the lights. Each row starts five semitones above the one below (Thirds: four; Sequential: eight, so the 64 pads are 64 semitones in order) |
| **Piano** | Rows in pairs: white keys below, black keys above them in their gaps, an octave to each pair. The root and scale only change the lights (notes outside the scale are dim, so the keyboard still shows) |

**The scales (24):** Major, Minor, Dorian, Phrygian, Lydian, Mixolydian, Locrian,
Harmonic Minor, Melodic Minor, Major Pentatonic, Minor Pentatonic, Blues, Whole Tone,
Diminished, Half-Whole Diminished, Phrygian Dominant, Lydian Dominant, Altered,
Hungarian Minor, Double Harmonic, Hirajoshi, In-Sen, Spanish 8-Tone, Chromatic.

**Octave ▲ ▼** move the pads by an octave. The bottom-left pad is always the root (C in
the Piano layout); each is lit only while there is somewhere to go.

**The key is remembered** in `settings.txt` (see
[Themes and the play colour](#themes-and-the-play-colour)), saved by the display helper
a couple of seconds after your last change. It is one setting for the whole Push, not
one per track or project: the MPC gives a script nowhere to keep those. The octave is
not remembered. Without the helper running the key lasts until the Push is unplugged.

Two limits, both from how a script has to play notes (through the MPC's own 64 pads):

- **The notes are C1 to D♯7.** A pad whose note would be outside that is dark and
  silent.
- **A pad doesn't light up while you hold it**, and the same note on other pads doesn't
  either: once a pad plays the track, the MPC no longer tells the script about it.

Don't press Octave or change the key while holding a pad, or that note can hang until
you play it again.

## The two rows of buttons by the display

**Lower row: one button per track in the window.**

| Mode | Chosen with | Pressing a track's button | Lights |
|---|---|---|---|
| Select (default) | – | Makes it the current track | Current track white, others their own colour, dim |
| Mute | **Mute** | Mutes / unmutes it | Muted tracks orange |
| Solo | **Solo** | Solos / unsolos it | Soloed tracks blue |
| Stop clips | **Stop Clip** | Stops its clips | Tracks with a playing or queued clip red |

Press Mute, Solo or Stop Clip again to go back to Select. While **Shift** is held, the
row is **record arm**: armed tracks are bright red.

**Shift + Stop Clip** stops every clip.

**Upper row: what the eight encoders control.** From the left: **Volume** (default),
**Pan**, **Send 1**, **Send 2**, **Send 3**, **Send 4**, **Q-Links**. The active one is
bright. The eighth button is unused.

While the [scale page](#keys-and-scales) is open (the **Scale** button), both rows
choose the key instead.

## Encoders

| Encoder | Controls |
|---|---|
| The eight above the display | The chosen parameter for the eight tracks in the window. In **Q-Links** mode, the MPC's Q-Links 1–8 (the current track's plugin or program parameters) |
| Master (far right) | Master volume |
| Tempo (far left, with clicks) | Tempo, 1 BPM a click |

Hold **Shift** for fine adjustment (tempo: 0.1 BPM a click). The encoders are endless,
so they always start from the parameter's current value: nothing jumps.

## Transport and other keys

| Key | Does | With Shift |
|---|---|---|
| **Play** | Play / stop. Green while playing | Play from the start |
| **Record** | Record. Blinks when primed, red while recording | Overdub (orange) |
| **Metronome** | Metronome on / off | |
| **Tap Tempo** | Tap the tempo | |
| **Quantize** | The MPC's quantise (TC) on / off | |
| **Double Loop** | Loop on / off for the current sequence | |
| **Automate** | Global automation: off → read (green) → write (red) | |
| **Undo** | Undo | Redo |
| **Setup** | Next theme | Previous theme |
| **Scale** | Opens / closes the [scale page](#keys-and-scales) | |

## The MPC's screens, clips and buttons

| Key | Does | With Shift |
|---|---|---|
| **Browse** | [The MPC's Browser, worked from the Push](#browsing-files): move through files and folders, play one, load one. Browse again goes back to the screen the MPC showed before | |
| **Mix** | Channel Mixer | Pad Mixer |
| **Clip** | Clip Matrix | Grid (the clip's notes) |
| **Device** | Track Edit (the track's instrument) | |
| **Master** | The Main screen | |
| **Add Track** | Opens a choice of track type on the six left buttons above the display, named on the display: **Drum, Keygroup, Plugin, MIDI, Audio, CV**. One press makes that track. Add Track again leaves without making one. **Plugin** goes on to [the plugin and its preset](#choosing-a-plugin-and-a-preset) | |
| **Add Device** | On a plugin track: [choose its plugin, then the preset](#choosing-a-plugin-and-a-preset). On any other track: the MPC's **Sounds** button | On a plugin track: the presets straight away |
| **New** | A new clip in the selected slot, if it is empty | A new scene that captures what is playing |
| **Duplicate** | Copies the selected clip to the next empty slot below it | |
| **Delete** | *Session:* hold it and press a pad to delete that pad's clip; the key is red while held. *Note mode:* the MPC's **Erase** | |
| **Repeat** | The MPC's **Note Repeat**, for as long as it is held | |
| **User** | The MPC's **16 Level** | |
| **Swing** encoder | The MPC's swing, 1% a click. (On the [scale page](#keys-and-scales) it scrolls the scales) | |

A screen key is bright while the MPC shows its screen. The "selected" slot is the one
you last pressed, or chose with **Select** + pad or on the MPC. **Undo** takes back a
new, copied or deleted clip.

Repeat and User, and Delete in Note mode, are the MPC's own buttons: holding the
key holds the MPC's button. They have no Shift layer.

### Choosing a plugin and a preset

**Add Track → Plugin** makes a plugin track and goes straight on; **Add Device** does the
same for the plugin track you are on.

1. **The plugin.** The MPC opens its own list of plugins on its screen, and the Push's
   display shows the part of that list around the chosen row (it is the MPC's picture, so
   it looks like the MPC, not like the theme). Turn the **Swing** encoder, any of the eight
   encoders, or press the **Up / Down** arrows to move through it. The buttons above the
   display are **Type** and **Maker** (the MPC's two ways of sorting the list), **Close**
   (leave the track's plugin as it is) and **Select**.
2. **The preset.** After Select the display lists the plugin's presets, the current one in
   the middle. The same encoders and arrows step through them, and so do **Previous** and
   **Next**; each one is loaded as you reach it, so you can play it at once. **Plugin**
   goes back to the list of plugins, **Done** leaves.

Add Track or Add Device again, Scale, or one of the screen keys leaves at any point (and
closes the MPC's list).
The script works the MPC's list the way a hand would (it touches the PLUGIN field on the
MPC's Main screen and turns the MPC's data dial), so the MPC's screen changes to Main
while you choose, and it will not start while another window is open on the MPC.

### Browsing files

**Browse** shows the MPC's Browser on the MPC and, on the Push's display, the part of its
list around the chosen file or folder, as the MPC draws it (names and dates).

| On the Push | Does |
|---|---|
| **Swing** encoder, the eight encoders, **Up / Down** | Move through the list |
| **Open / Load** (upper button 8) | Opens the chosen folder, or loads the chosen file, as the MPC's OPEN / LOAD button does |
| **Folder up** (upper button 1), **Left** arrow | Back to the folder above |
| **Play** (upper button 2) | Plays the chosen sample |
| **Close** (upper button 7), **Browse** again | Leaves, and the MPC goes back to the screen it showed before |

Which place the Browser looks in (Places, Content, Expansions, the numbered shortcuts),
the search and the file-type filters are chosen on the MPC's screen: the Push moves
through whatever list is showing. If the MPC asks something when a file is loaded (a
project, for instance), answer on the MPC: the Push presses nothing while a window is
open there.

**A dark key is an unused key.** Convert, Accent and Fixed Length have nothing behind
them (MPC OS 3.10.1 gives a script no way to switch fixed-length recording; Accent was
full velocity for a while and has been taken out for now). A key whose function
your MPC OS doesn't offer is dark too, and the MPC's log names it (`push2: buttons:`).

## Themes and the play colour

A theme is a look for the whole Push: the display's colours, type and bar style, and the
colours of the lights. There are 21. **Setup** steps to the next one, **Shift + Setup**
to the previous one; the display names the theme for a moment.

![The 21 themes on the Push 2's display](../../docs/images/push-2-themes/all.png)

| Theme | Display | Lights: play colour; record / mute / solo |
|---|---|---|
| **studio** (default) | Charcoal, white type, the chosen tab outlined, rounded bars in each track's colour | white; red / orange / blue |
| **arc** | Black, small capitals, values as thin knob arcs in track colours | white; cooler red / amber / blue |
| **vintage** | Near-black brown and cream, amber level meters, condensed capitals | amber; red / orange / teal |
| **neon** | Deep navy to purple, thin glowing cyan-to-magenta bars | cyan; pink / yellow / violet |
| **neondark** | Neon with the lights down: black, light capitals, hairline glowing bars and outlines | cyan; hot pink / yellow / violet |
| **terminal** | Green on black, block bars, scanlines, monospaced; the picture glitches for a moment every 7 to 25 seconds | green; red / amber / cyan |
| **darknet** | Black, white and one red: monospaced capitals, hairline levels with a red marker, a line in each track's colour that fades out from its middle; glitches as terminal does, with the colours coming apart | white; red / orange / blue |
| **redroom** | Red curtains over a chevron floor, cream serif capitals, levels as zigzag lines; now and then the picture runs backwards for a moment under a flickering light | warm white; red / orange / blue |
| **pulsar** | The plot of a pulsar's pulses: black, thin white capitals, each value a stack of white ridgelines that rise with it (for pan, the hills stand where the pan is) | white; red / orange / blue |
| **refinement** | A terminal where numbers are sorted by how they feel: pale blue on navy, figures all over the screen, levels as bordered boxes, and the values will not hold still | pale blue; red / amber / blue |
| **paper** | Light: off-white, ink, a vermilion accent, serif type | white; vermilion / orange / blue |
| **aurora** | Teal to indigo, pills, bars shading green to cyan to violet | mint; rose / gold / violet |
| **slowops** (shown as slow.ops) | After slowops.music: black lifting slightly towards the bottom, white small letters in a rounded face, tabs and bars shading cyan to blue | cyan; red / orange / blue |
| **brutalism** (Neo-Brutalism) | Light: flat off-white, heavy black capitals and oversized numbers, boxes with thick black borders and hard shadows, a lime tab, pink levels | lime; pink / orange / blue |
| **retrofuture** (Analog Retrofuturism) | The front panel of an old instrument: charcoal and cream, wide capitals, each value a meter with a needle and a red end, channel numbers, a little film grain | warm white; red / orange / teal |
| **afrofuture** (Afrofuturism) | A night sky in deep indigo with a ringed world on the horizon, values as gold orbits each with a small teal world, a band of gold, red and teal triangles along the bottom | teal; red / gold / violet |
| **swisspunk** (Swiss Punk) | Light: a grid and what breaks it. Small letters hard against the left of each column, big numbers, thick black rules, the chosen tab a red block out of line, a muted track's name struck through | white; red / orange / blue |
| **technoindustrial** (Japanese Techno-Industrial) | Machine labelling: near-black and grey, a warning-yellow tab, hazard stripes along the bottom, each level a barcode, unit numbers, registration marks, the current track held by corner brackets. No imitation lettering | yellow; red / orange / blue |
| **zine** (Underground Zine) | Light: photocopied paper with grain and halftone dots, typewriter type, boxes cut out by hand, levels as rows of printed dots, an orange tab | orange; red / yellow / blue |
| **renaissance** (Neo-Renaissance Surrealism) | A page from an old book of the heavens: near-black, parchment serif type, a great deal of room, each value on a graduated dial with a terracotta index, Roman numerals, faint great circles behind | warm white; terracotta / orange / blue |
| **artificer** (Artificer Punk) | A workshop drawing: heavy capitals, small annotations (`FIG.01`, the value as `0.71`), each level a rule with a brass pointer, orange registration marks | orange; red / yellow / blue |

In every theme mute, solo and record keep colours of their own, and a track's or clip's
own colour is never changed.

The **play colour** is what a pad pulses to while its clip plays, and the colour of a
playing scene's button. Each theme has one; you can set your own instead:

| `playColour` | A playing clip's pad |
|---|---|
| `theme` (default) | pulses between the clip's colour and the theme's play colour |
| `white`, `green` | pulses between the clip's colour and that colour |
| `"RRGGBB"` | the same with any colour, as six hex digits in quotes, e.g. `"FF8800"` |
| `clip` | pulses between the clip's own colour dim and bright |

Where a clip's colour is too close to the play colour to tell apart, its pad pulses from
the dim clip colour instead.

Both are kept in a small text file on the MPC, `settings.txt` in
`/nvme/MPC Documents/Devices/Push 2/`, together with the [key](#keys-and-scales):

```
theme = "neon"
playColour = "FF8800"
root = "D"
scale = "dorian"
layout = "inkey"
rows = "fourths"
```

| Line | May be |
|---|---|
| `root` | `C`, `Db`, `D`, `Eb`, `E`, `F`, `Gb`, `G`, `Ab`, `A`, `Bb`, `B` (or, in quotes, `"C#"`, `"F#"`…) |
| `scale` | a scale's name in small letters without spaces: `major`, `minor`, `dorian`, `harmonicminor`, `minorpentatonic`, `halfwhole`, `phrygiandominant`, `spanish`… |
| `layout` | `inkey`, `chromatic`, `piano` |
| `rows` | `fourths`, `thirds`, `sequential` |

A line that is left out, or that the script can't make sense of, gives the default (the
script's log names what it didn't understand).

Three ways to change it:

- **On the Push:** Setup for the theme, the scale page for the key. The display helper
  saves them to `settings.txt`. Without the helper running, the choice lasts until the
  Push is unplugged.
- **With the installer:** `./install.sh --theme neon --play-colour FF8800 mpc-xl.local`
  (Windows: `install.bat -Theme neon -PlayColour FF8800`). Either option can be given
  alone. Without them the installer leaves your settings alone, so reinstalling keeps
  your theme.
- **By hand:** edit the file.

A change made with the installer or by hand applies when you unplug and replug the Push;
the MPC doesn't need restarting.

## Troubleshooting

- **Nothing lights up.** Check the script is installed and the MPC software was
  restarted since: `ssh root@<mpc> 'journalctl -u acvs | grep "push2: "'` should show
  `script file loaded` and, with the Push connected, `ready`. No `script file loaded`
  means the MPC refused the script (wrong MPC OS version for the signature, or the files
  were changed in transit).
- **Lights are very dim.** Plug in the Push's power supply.
- **Colours look odd in Ableton Live afterwards.** The script replaces part of the
  Push's colour palette. Switch the Push off and on before using it with Live.
- **The keys play wrong notes: neighbouring pads the same, or a scale that isn't the one
  chosen.** The display helper isn't running, so its keyboard isn't there, and the keys
  are being played through the MPC's own pads instead. Those follow the MPC's **Pad
  Perform** setting (its NOTES button) and are right only with Pad Perform on
  **Chromatic**, Banks **Continuous**, starting from C1. Seen on the MPC XL (2026-12-10)
  with Pad Perform on Notes, C Major: the Push's D minor had repeated and wrong notes.
  Start the helper (run the installer again with `--no-restart`), then change the scale
  or press Session and Note. The journal says which way the keys are played:
  `push2: keys: played by the helper's keyboard` or `… through the MPC's pads`.
- **The keys are silent.** Look for **Push 2 Keys** among the MPC's MIDI inputs
  (Preferences, MIDI / Sync): it must be allowed to play tracks, and the track must take
  its MIDI from all inputs or from that one.
- **Clip pads don't blink or pulse.** The Push times these animations itself; they ran
  on the MPC XL as it was set up for testing. If yours stay steady, please report it
  with your MPC's Sync settings.

## Known gaps

- **The display** is driven over a separate USB connection, not MIDI, which the MPC's
  script layer can't reach. A helper program on the MPC (`push2-helper`, source in
  [`helper/`](helper/)) draws on it from what the script reports. **It starts by
  itself**, also after a power-on: there is nothing to run by hand.
  - **How:** the installer copies the helper beside the script and starts it as a
    service. The MPC keeps no start-up setting through a power-off, so at each plug-in
    of the Push the script starts it again, through a small library of ours,
    `push2-helper.so` (source: [`helper/starter/starter.c`](helper/starter/starter.c)),
    whose one function runs `push2-helper.sh start`. That puts a few lines of our compiled
    code inside the MPC software; delete `push2-helper.so` from the Push 2's folder on
    the MPC to switch it off. Seen on the MPC XL (2026-12-10): the display came up by
    itself after a power-on, and the MPC software ends cleanly with the library loaded.
  - **If the display stays dark all the same:** run the installer again from a computer
    with `--no-restart` (Windows: `-NoRestart`). It does not touch the MPC software.

  Everything else on the Push works without the display. See
  [`docs/push-2-display.md`](../../docs/push-2-display.md#starting-after-a-power-on).
- **The lights' theme colours have not all been compared on a Push yet**, and a theme
  chosen with Setup is only remembered while the display helper is running.
- **No chord pads.** A layout where each pad plays a triad was tried and taken out: it
  needs one Push pad to play three of the MPC's pads at once, and the MPC doesn't sound
  them together. (The MPC's own Pad Perform chords are still there on its pads.)
- **Nothing below C1 or above D♯7, and held pads don't light.** The keys are kept to
  the notes the MPC's 64 pads can play, so that they are the same notes when the helper's
  keyboard isn't there and the MPC's pads play them. The keyboard itself could go
  further.
- **The keys need the display helper.** A device script can't change a note or play one
  itself, so the helper does it, as the MIDI keyboard "Push 2 Keys". Without the helper
  the keys fall back on the MPC's pads and need the MPC's Pad Perform on Chromatic,
  Continuous (see Troubleshooting). Not yet tried on the keyboard: whether the MPC's Note
  Repeat (the Repeat key) repeats its notes as it does the pads'.
- **Drum layout uses 16 pads**, the current bank, not all four banks at once.
- **The MPC's screens, clips and buttons** (Browse, Mix, Clip, Device, Master, Add
  Track, New, Duplicate, Delete, Repeat, User, Add Device, the Swing encoder) are
  new and **only partly confirmed on an MPC**. Seen on the MPC XL (2026-12-10): Browse,
  Mix, Device and Master change the screen, and Add Track's choice makes tracks. The rest
  call functions that are there, but Akai's own scripts don't use them and nobody has
  pressed the keys yet. Nothing deletes more than one clip; there is no key for deleting
  a track or a scene.
- **Choosing a plugin and a preset is new.** Each step was tried on the MPC XL
  (2026-12-10) from a test console: making the track, opening the MPC's list, moving
  through it, Select and Close, reading the preset names, and reading the MPC's screen for
  the Push's display. Used once from the Push since (same day): a plugin track was
  made, another plugin selected and its presets stepped through, as the MPC's log and
  screen showed; what the Push's display looked like meanwhile has not been reported.
  The picture of the list is found by where the MPC XL draws it under MPC OS 3.10.1:
  on another MPC or OS the Push's display may say "The list is on the MPC's screen"
  instead, and everything else still works. **Type** and **Maker** are taken to be the
  MPC's F1 and F2, from where they are on its screen.
- **Browsing files is new**, and done as the plugin list is: the script works the MPC's
  own Browser and the display shows a part of the MPC's screen. Moving through the list,
  opening a folder, going up, and reading the list off the screen were each tried on the
  MPC XL (2026-12-10) from a test console. **Loading a file and Play have not been tried**,
  and nobody has used the page from the Push yet. The Browser's places, search and
  filters are not on the Push.
- **Add Device chooses the track's instrument plugin only.** Nothing was found that puts
  an insert effect on a track.
- **Fixed Length, Convert and Accent do nothing.**
- Only one clip window is drawn on the MPC's screen at a time. With an APC mini mk2
  connected as well, each has its own window, and the screen shows the one moved last.
