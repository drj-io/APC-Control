# Testing the Push 2

Two layers: checks that run on a computer with no MPC, and a hands-on checklist on the
MPC. (The APC mini mk2's are in [`testing.md`](testing.md).)

## On a computer

```
tests/run.sh push-2
```

Checks that `push2.lua` is valid Lua, that its signed `.ini` is there, and runs
`tests/push-2/push2_test.lua`: the real script against a stand-in for the MPC
([`tests/lib/mpc_stub.lua`](../tests/lib/mpc_stub.lua)). It covers loading and unloading
(no mappings or listeners left behind), the pad-to-clip mapping, every clip state's
light, the palette messages, transport keys and their lights, the tempo and track
encoders, Q-Link mode, the lower row's modes, window moves, the Note-mode layouts, the
display state, `settings.txt`, the play colour, the themes and the MPC keys (screens,
clips, Add Track's choice of track type, choosing a plugin and a preset, the Browser, the MPC's own
buttons, Delete, swing, and an MPC that offers none of them). With Go installed it also
tests the display helper (`controllers/push-2/helper`): every theme draws every kind of
state, the frame format, saving a theme, and that the theme names in the script, the
helper and `device.conf` are the same.
More in [`tests/README.md`](../tests/README.md).

The stand-in only knows what the MPC was seen to offer, so it can't prove a call works on
the MPC. That is what the checklist is for.

## On the MPC

1. Plug the Push into the MPC's USB-A port, with its power supply.
2. **Save your project**, then `./install.sh --device push-2 --restart <mpc-address>`.
3. The installer prints the log lines; or
   `ssh root@<mpc-address> 'journalctl -u acvs | grep "push2: "'` →
   `script file loaded` and `ready`, and no line containing `failed`.
4. Use a **scratch** project with a few tracks (one drum, one plugin) and coloured clips.

| # | Test | Expect |
|---|---|---|
| 1 | Start-up | Pads flash white for a second, then show the clip matrix |
| 2 | Clip colours | Each clip's pad is close to its colour on the MPC; recolour one and the pad follows |
| 3 | Launch / stop | A pad launches its clip; the pad blinks, then pulses, between the clip's colour and white; an empty slot stops the track |
| 4 | Select + pad | Selects the clip on the MPC without launching it |
| 5 | Scenes | A scene button launches the row and turns white (the play colour) |
| 6 | Window | Arrows move by one, Page / Octave by up to eight (needs more than 8 tracks or scenes). Each is lit only while the window can move that way |
| 7 | Lower row | Current track white; pressing another selects it. Lit straight after an MPC restart, without moving the window |
| 8 | Mute / Solo / Stop Clip | Each mode acts on the track pressed; lights follow changes made on the MPC |
| 9 | Shift + lower row | Arms / disarms the track; Shift + Stop Clip stops everything |
| 10 | Play / Record | Drive the MPC; lights follow when started and stopped from the MPC |
| 11 | Metronome, Quantize, Double Loop, Automate, Undo | Each toggles its MPC setting and its light follows |
| 12 | Tap Tempo, tempo encoder | Tempo changes; Shift + tempo encoder moves by 0.1 |
| 13 | Encoders | Volume moves the right way at a usable speed; Pan and Sends 1–4; master encoder; Shift = fine |
| 14 | Q-Links | Upper-row button 7, then the encoders move the MPC's Q-Links |
| 15 | Note mode, drum track | Bottom-left 4×4 plays the kit, in the pads' colours |
| 16 | Note mode, plugin track | All pads play notes; touch strip bends; Layout switches keys ↔ drum pads; changing track picks the layout |
| 17 | Stray input | Touching an encoder, or pressing a pad hard in Session mode, makes no sound |
| 18 | Idle buttons | Shift, Select, Undo, Tap Tempo visibly lit, and the arrows, Page and Octave where the window can move; Convert dark |
| 19 | With an APC mini mk2 | Both plugged in: each works, and neither changes the other's lights |
| 20 | Unplug / replug | Comes back by itself, lights correct |
| 21 | Octave in Note mode | In the 4×4 layout, Octave ▲ ▼ step the MPC's pad bank (the MPC shows it) and the pads follow |
| 22 | Keys layout and Octave | Rows a fourth apart from C1; Octave ▲ ▼ move it to C2 and C3 and back, lit only where there is somewhere to go; the same pitch sounds from every pad that shows it; velocity feels right |
| 23 | Display | With the helper running (`controllers/push-2/helper/deploy.sh <mpc-address>`): encoder modes along the top, values in the middle, track names along the bottom, all following the MPC |
| 24 | Playing clips | A playing clip's pad pulses between its own colour and white, a queued one blinks between them; a white clip pulses dim to bright white; the clip can still be told by its colour |
| 25 | Setup | Setup steps through the 21 themes, Shift + Setup back: the lights and the display change together, the display names the theme, and mute, solo, record and play stay easy to tell apart in each |
| 26 | Theme is kept | After choosing a theme with Setup: unplug and replug the Push, and restart the MPC software; it comes back in that theme (helper running) |
| 27 | Installer settings | `./install.sh --theme neon --play-colour FF8800 --no-restart <mpc-address>`, replug: neon, and playing clips pulse to orange. A plain `./install.sh --device push-2 --no-restart` afterwards changes neither |
| 28 | Chords trial (done: failed, and the Chords layout was removed) | A fourth layout mapped each pad to three virtual pads, for a triad |
| 29 | Scale page | Scale lights up and the display shows the page. Each root button, layout (upper 7), rows (lower 7), scale (upper / lower 8) and the Swing encoder changes what the pads play at once; the display and the MPC's screen name it. Scale again: both rows are tracks and encoder modes as before |
| 30 | In key | D Dorian, in key: the bottom row plays D E F G A B C D, the next row starts on G; no pad anywhere plays a note outside the scale. Thirds: the next row starts on F. Sequential: it carries on from E |
| 31 | Chromatic and Piano | Chromatic: every pad plays, a semitone apart along a row; scale notes lit, others dark. Piano: white keys on rows 1, 3, 5, 7, black keys above them in their gaps, the gaps dark and silent |
| 32 | Lights | Root pads in the current track's colour, the scale's other notes white; changing track, or the track's colour, changes the roots. A white track: roots white, scale notes dim |
| 33 | Octave with scales | Octave ▲ ▼ in each layout keep the root bottom-left; pads past either end of C1–D♯7 are dark and silent; each button is lit only where it can go. No note hangs after changing the scale with no pad held |
| 35 | The display after a power-on | After an install, the display works without anything else being run. Switch the MPC off and on (Push connected): the display comes on by itself. Journal: `push2: display: helper asked for, through push2-helper.so`, and the MPC software's exit at the next restart is a clean one (`acvs.service: Deactivated successfully`, no `SEGV`). With `push2-helper.so` deleted from the Push 2's folder: the display stays dark, the journal says why, and `./install.sh --device push-2 --no-restart <mpc>` brings it on |
| 36 | The display after a late plug-in | With the helper running and the Push unplugged, plug the Push in: the display comes on |
| 37 | The display and the MPC software | With the helper running, restart the MPC software: the display goes dark while it is down and comes back with the script, with nothing run from the computer. `./install.sh --uninstall --device push-2`: the display goes dark and `systemctl status push2-helper` on the MPC finds no such service |
| 38 | Screens | Mix, Clip, Device and Master each show their MPC screen (Channel Mixer, Clip Matrix, Track Edit, Main; Browse: row 49); Shift + Mix the Pad Mixer, Shift + Clip the Grid. The key of the screen shown is bright, also when the screen is changed on the MPC |
| 39 | Repeat, User, Accent | Repeat held with a drum pad held repeats it, and stops on release; Repeat is bright while held. User switches 16 Level, as the MPC's own button does. Accent is dark and does nothing |
| 40 | New and Duplicate | Select an empty slot (Select + pad): New makes a clip there. Select a clip: Duplicate copies it to the next empty slot below. Shift + New adds a scene holding what is playing. Undo takes each back |
| 41 | Delete | Session: Delete held (red) and a pad removes that pad's clip without launching it, also with the window moved; an empty slot does nothing; without Delete the pad launches as before. Note mode: Delete held with a pad while playing erases that pad's notes, as the MPC's Erase does |
| 42 | Add Track | Add Track is bright and the display names six track types over the six left upper buttons, which are lit; the lower row is dark. Each makes its kind of track and the display goes back (Plugin goes on: row 46). Add Track again, or Scale, leaves without making one |
| 43 | Fixed Length | Dark, and does nothing (MPC OS 3.10.1 has no function for it) |
| 44 | Swing encoder | Changes the MPC's swing, a step a click, and the MPC's screen names the value; on the scale page it scrolls the scales and leaves the swing alone |
| 45 | Convert, and the rest | Convert is dark and does nothing. Rows 1 to 34 still hold. Unplug the Push while Repeat is held: the MPC's Note Repeat does not stay on |
| 46 | A plugin for a new track | Add Track, then Plugin: a plugin track is made, the MPC shows its Main screen and opens its list of plugins, and the Push's display shows the chosen row of that list with a row above and below, as the MPC draws them. The Swing encoder, the eight encoders and Up / Down move through the list on both screens together. Type and Maker sort the list as the MPC's buttons of those names do. Select closes the MPC's list, and the track has that plugin |
| 47 | The preset | After Select the display lists presets, the current one marked in the middle and nothing listed past either end. The encoders, the arrows, Previous and Next step through them and each is heard when played. Plugin goes back to the MPC's list; Done leaves, and the upper row is the encoder modes again |
| 48 | Add Device, and leaving | On a plugin track Add Device opens the MPC's list (row 46) and is bright; Shift + Add Device goes straight to the presets. Close, Add Device again and Scale each leave and close the MPC's list, and the track's plugin is unchanged. With another window open on the MPC, Add Device says so on the MPC's screen and offers the presets only. On a track that isn't a plugin track it opens the MPC's Sounds. Nothing else on the MPC changes at any point (no mute, no other field) |
| 34 | The key is kept | Choose a key, wait three seconds: `settings.txt` on the MPC has `root`, `scale`, `layout` and `rows` lines. Unplug and replug the Push, and restart the MPC software: it comes back in that key (helper running) |
| 49 | Browse | Browse shows the MPC's Browser and is bright; the Push's display shows the chosen row of its list with a row above and below (the first rows, in a folder just opened). The Swing encoder, the eight encoders and Up / Down move through the list on both screens together. Open / Load opens a folder and loads a file (a sample appears in the project); Folder up and the Left arrow go back up; Play plays the chosen sample. Close and Browse again leave and the MPC shows the screen it showed before; another screen chosen on the MPC closes the page. With a window open on the MPC the Push's buttons do nothing |
| 50 | The keys through the helper's keyboard | The journal says `push2: keys: played by the helper's keyboard (Push 2 Keys)` on Note, and the MPC lists "Push 2 Keys" among its MIDI inputs. Each pad plays the note its light stands for, in every layout and scale, once, at the velocity it was hit with, and the MPC records it. Set the MPC's Pad Perform (NOTES) to Notes or Chords: the Push's keys play the same notes as before. No note hangs after a change of scale or octave with pads held, after Session with pads held, or after unplugging the Push |
| 51 | The keys without the helper | Stop the helper (`systemctl stop push2-helper` on the MPC) while in Note mode: within a few seconds and a pad press or two the keys sound again, through the MPC's pads, and the journal says so. They are right only with Pad Perform on Chromatic, Continuous. Start the helper again (the installer with `--no-restart`), change the scale: the keyboard plays again |

## Results: MPC XL, MPC OS 3.10.1.12, 2026-12-09

Installed with `install.sh --device push-2`. The MPC loaded the script beside the APC
mini mk2's (both logged `script file loaded`), and it logged `ready` with the Push
connected and no `failed` lines.

| # | Result |
|---|---|
| 1 | ❔ not reported |
| 2 | ✅ pad, scene and track-row lights reported as looking right; a recolour not tried |
| 3 | ✅ playing clips pulse |
| 4 | ✅ Select + pad selects without launching |
| 5 | ✅ scene buttons look right; launching a row not reported |
| 6 | ✅ after a fix. Page and Octave did nothing at first, with nothing logged. They called the MPC's `BankLeft/Right/Up/Down`; made of single steps instead, as the arrows are, they were reported working. Whether the `Bank` calls never work or only lacked room for a whole window wasn't established |
| 7 | ✅ lit by itself after an MPC restart |
| 8 | ✅ Mute, Solo and Stop Clip modes |
| 9 | ✅ Shift + lower row arms a track; Shift + Stop Clip not reported |
| 10 | ✅ Play and Record correct |
| 11 | ✅ all five, lights following the MPC |
| 12 | ✅ tempo encoder, with Shift, and Tap Tempo |
| 13, 14 | ✅ encoders work, including Q-Links |
| 15 | ✅ drum track plays from the 4×4 |
| 16 | ✅ plugin track plays from the pads; touch strip and Layout not reported |
| 17 | ✅ no stray sound |
| 18 | ✅ after a fix. Page and Octave were dark at first: the idle white level (9%) was too low. Trying levels by hand (`tools/mpc_midi.py`) showed 12%, 38% and 100% all visible; 38% built in and confirmed lit under the script |
| 19 | ✅ both controllers together |
| 20 | ✅ unplug and replug |
| 21 | ✅ on a drum track Octave ▲ ▼ change the pad bank and the 4×4 follows. In the keys layout the bank changes too (journal) but, as expected, the notes don't |
| 22 | ✅ reported working: rows a fourth apart, Octave ▲ ▼ shifting by octaves, with no errors in the journal. Several Push pads mapped to one MPC virtual pad is accepted. Built on a trial that showed virtual pad *n* plays note 36 + *n* on a plugin track whatever the pad bank |

The journal shows Note mode used in this session, in both the keys and the drum layout,
with no `failed` lines; what was heard wasn't reported. A drum pad coloured `FFFF00`
(not one of the MPC's 27 colours) was shown as the nearest of them, `E6FF00`.

## Themes and the play colour: 2026-12-09

Built after the results above; rows 23 to 27 are theirs.

| # | Result |
|---|---|
| 23 | ✅ first, plain layout seen on the Push and reported as looking great. The themed layouts are not reported yet |
| 24, 25 | ❔ not reported |
| 26 | 🟡 a theme chosen with Setup (arc) was saved to `settings.txt` by the helper, and after an MPC software restart the journal shows `settings: theme arc`. What the Push showed, and a replug, are not reported |
| 27 | 🟡 the installer's part is checked on the MPC: `--theme` and `--play-colour` write `settings.txt` as described, one option alone keeps the other's line, and a plain reinstall leaves the file alone. What the Push then shows is not checked |

The lights' colours of the themes were chosen on a screen, not on a Push, where
colours come out differently (greens stronger, dim colours darker). Expect some to need
adjusting after row 25.

The ten themes added on 2026-12-09 (pulsar, refinement, brutalism, retrofuture,
afrofuture, swisspunk, technoindustrial, zine, renaissance, artificer) are drawn and
checked as pictures only: neither their lights nor their display have been looked at on
the Push, and how smoothly refinement's moving numbers run on the MPC is not measured.

## Scales: 2026-12-09

Built after the results above; rows 28 to 34 are theirs. The build loaded on
the MPC XL after a restart: `script file loaded`, `settings: theme arc, play colour theme,
keys C Major, chromatic`, `ready`, no `failed` lines, and the status line carries the new
`page`, `root`, `layout`, `rows` and `scale` fields.

| # | Result |
|---|---|
| 28 | ❌ chords don't work. The journal shows the Chords layout chosen three times with no `failed` line: the MPC accepts several virtual pads for one pad, but doesn't play them together. The layout was removed |
| 29 | 🟡 the journal shows the scale page opened and closed, and roots, scales, row spacings and layouts chosen from it, each followed by its `save` line, with no `failed` lines. What was heard and seen is not reported |
| 30 to 33 | ❔ not reported |
| 34 | 🟡 after the session `settings.txt` held `root = "A"`, `scale = "lydian"`, `rows = "fourths"`, `layout = "inkey"` and the theme, written by the helper. After the next MPC software restart (the build without Chords) the journal's `settings:` line named the saved theme and key. A replug is not reported |

## The display helper as a service: 2026-12-10

Built after the results above; rows 35 to 37 are theirs.

| # | Result |
|---|---|
| 35 | ✅ **Install:** after `./install.sh --device push-2 --no-restart` the helper ran as the service `push2-helper` and its log showed it drawing (`display: /dev/bus/usb/…`). **Start by the script, with an MPC software restart standing in for a power-on:** the helper was stopped and the MPC software restarted; the journal said `push2: display: helper asked for, through push2-helper.so`, then `push2: ready`, systemd logged `Started Push 2 display helper` in the same second, the helper claimed the display, the library was mapped into the MPC software and no shell was left behind. **Exit with the library loaded:** at the next restart the MPC software ended with `acvs.service: Deactivated successfully`, no `SEGV` and no core dump; the new one logged `helper asked for, through push2-helper.so` again and the helper already running (same process) carried on. **Power-on:** the user switched the MPC off and on and the display came up by itself; the journal of that boot has `helper asked for, through push2-helper.so`, `push2: ready` and `Started Push 2 display helper` in one second, and the helper's `display: /dev/bus/usb/…` two seconds later. With `push2-helper.so` deleted: not tried. **What did not work, before the library:** Lua's own libraries (`helper not started: this MPC gives a script no way to run a program (package.loaded has: OrderedTable base debug json json-ordered math package string table)`), and the MPC's autorun (after a power-on with an `autorun.sh` in the root of the internal drive and of a FAT32 stick, the MPC asked nothing and the display stayed dark; reported by the user) |
| 36 | ❔ not run |
| 37 | 🟡 the restart half, from the journal: the helper ran on through an MPC software restart (same process before and after) and logged `display: /dev/bus/usb/…` again once the script was ready. What the display showed during the restart is not reported. `./install.sh --uninstall --device push-2`: the helper stopped and afterwards `systemctl status push2-helper` said `Unit push2-helper.service could not be found` |

## The MPC keys, and choosing a plugin and a preset: 2026-12-10

Rows 38 to 48, on the MPC XL (MPC OS 3.10.1.12). What is marked "from the journal" was
read from the script's log while the Push was being used; what the Push's display and the
MPC's screen showed at the time is not reported unless it says so.

| # | Result |
|---|---|
| 38 | 🟡 Browse, Master, Mix and Device changed the MPC's screen (from the journal: `Browser`, `Main Mode`, `Track Mixer`, `Track Edit`). Clip, Shift + Clip and Shift + Mix ❔ not reported |
| 39 to 41 | ❔ not reported |
| 42 | 🟡 the choice of track type made tracks (a plugin and an audio track were seen on the MPC). The display's menu page ❔ not reported |
| 43 | ✅ dark: the journal names Fixed Length as without a function |
| 44, 45 | ❔ not reported |
| 46 | 🟡 from the journal and a screenshot: Add Track, then Plugin made "Plugin 001", the MPC opened its list within the first look, the script showed the plugin page, and after Select the track's plugin was another one (Nacht in place of Fabric). The helper logged no failure to read the MPC's screen and used no measurable processor time. What the Push's display showed, and Type and Maker, ❔ not reported |
| 47 | 🟡 from the journal: the preset list followed the new plugin (its first preset, nothing listed above it) and stepped forward one preset at a time through nine presets; the MPC's screen then named the same preset as the list. Previous, Plugin, Done and the sound ❔ not reported |
| 48 | ❔ not reported |
| 49 | ❔ not reported (the helper read the Browser's list from the MPC's screen when asked to by hand) |
| 22, 30 to 33 | ❌ reported the same day: in D minor and other scales, neighbouring pads played the same note or wrong ones. Cause: the MPC's Pad Perform was on Notes, C Major, and the keys were made from the MPC's pads, which follow it. The keys were then moved to a MIDI keyboard of the helper's (rows 50, 51) |
| 50 | 🟡 from the MPC, before the script that uses it was loaded: the MPC software connected to "Push 2 Keys" at once, the helper's port was connected to the Push's beside the MPC's, and the time file was written every two seconds. The notes ❔ not yet heard |
| 51 | ❔ not tried |
