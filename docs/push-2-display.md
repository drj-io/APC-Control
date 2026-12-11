# Push 2 display on the MPC: is it feasible?

**It works.** A helper program on the MPC ([`controllers/push-2/helper/`](../controllers/push-2/helper/))
draws on the Push's display from what the Push 2 script reports. The installer puts it on
the MPC and starts it; what is not yet confirmed is in [Status](#status-2026-12-09). The
sections after that are the feasibility study as written before the first frame, with the
outcomes noted.

Where the facts come from:

- **MPC**: checked on the MPC XL (MPC OS 3.10.1.12) with the Push 2 connected, 2026-12-09.
- **Push 2**: Ableton's "MIDI and Display Interface Manual", revision 1.1
  (<https://github.com/Ableton/push-interface>), display section read in full.

## Status, 2026-12-09

| Part | Standing |
|---|---|
| Sending frames | ✅ From the MPC, through the kernel's usbfs (no libusb), about 13 ms a frame, with MIDI carrying on beside it. Test pattern confirmed on the Push: geometry and colour order are right |
| Backlight | ✅ The display is black until its backlight is switched on by MIDI (sysex `08`, brightness 0–255). The script does that at load and switches it off at unload |
| State from the script | ✅ Through the MPC software's log: the script prints `push2: @display <part> <json>` for each changed part (status, tracks, values), at most every 40 ms, and the helper follows `journalctl -u acvs`. A file would be cleaner, but a controller script can't write one (`mpc.filesystem` has only `Help` there) |
| The screen | ✅ Encoder modes along the top, each encoder's value in the middle (or the Q-Link's name and value), track names along the bottom. The first, plain version was seen on the Push |
| Themes | 🟡 Twenty-one looks ([pictures](images/push-2-themes/all.png)), chosen by the script's `theme` (the Setup button, or `settings.txt`). Drawn and checked as pictures; not yet looked at on the Push |
| Saving a theme | 🟡 The script can't write `settings.txt`, so on Setup it logs `push2: @display save theme=<id>` and the helper rewrites that one line of the file. Seen on the MPC XL (2026-12-09): after Setup was used, `settings.txt` held `theme = arc`. Whether the Push then comes back in that theme is not reported |
| A menu | 🟡 While the script offers a choice (Add Track's track types) the screen shows it instead: each choice over the upper button that takes it, the title and how to leave across the middle. The script names everything (`"page":"menu"`, `"menu":{"title":…,"hint":…,"items":[…]}`), so a new menu needs no change to the helper. Drawn and checked as pictures (`testdata/menu.json`); not yet looked at on the Push |
| A list | 🟡 A menu may carry a list, which is drawn in the middle with a margin each side (`testdata/presets.json`, `testdata/plugins.json`). Either the script gives the names (`"list":{"rows":[…],"at":2}`: a plugin's presets, the chosen one marked), or it names a list on the MPC's own screen (`"mirror":"plugins"`, or `"files"` for the Browser's) and the helper shows that part of the MPC's screen: see [The MPC's screen on the Push](#the-mpcs-screen-on-the-push). Drawn and checked as pictures, the second from a picture of the MPC XL's screen; not yet looked at on the Push |
| The scale page | 🟡 While the script's scale page is open the screen shows it instead ([pictures](images/push-2-themes/all-scale.png)): the twelve roots by their buttons, the scale and its notes, the layout and row spacing, the neighbouring scales. The key is saved as the theme is (`save root=`, `scale=`, `layout=`, `rows=`). Drawn and checked as pictures; not yet looked at on the Push |
| Building | ✅ Go, cross-compiled on the Mac (`GOOS=linux GOARCH=arm64 CGO_ENABLED=0 go build`): one static file, nothing needed from the MPC |
| Installing | ✅ `install.sh` copies the built program (`push2-helper`) and `push2-helper.sh` beside the script, checks both copies byte for byte, and starts the helper as a service in place of any that is running; `--uninstall` stops and removes it. Run from macOS on the MPC XL (2026-12-10), also with an older helper still running from `/tmp`: that one was stopped first; `--uninstall` run there too. The script's library, `push2-helper.so`, is copied and checked the same way. `install.ps1` does the same and has not been run |
| Running | ✅ A transient systemd service, `push2-helper` (see [Running as a service](#running-as-a-service)). Seen on the MPC XL: active, drawing, about 8 MB of memory, its log in `journalctl -u push2-helper` |
| Starting at boot | ✅ The Push 2 script starts the helper through a library of its own, `push2-helper.so`. Seen on the MPC XL (2026-12-10): the display came up by itself after a power-on. See [Starting after a power-on](#starting-after-a-power-on) for this and for what does not work |
| MPC software crash | 🟡 The helper now also reads what systemd logs about the MPC software (`acvs.service: Main process exited`, `Stopped`, `Started InMusic MPC Application`) and shows nothing from then until the script reports again. Tested with those lines as text; no crash was provoked on the MPC |

**Safety.** Ableton's manual warns that sending the display interface anything but the
documented frame header and pixel data can leave the Push unusable. The helper has one
function that sends, and it sends exactly those.

### The MPC's screen on the Push

The MPC gives a script no list of its plugins: the names exist on the MPC's own screen
only, and so do the Browser's files. So while the script works the MPC's list of
plugins (the script's "Choosing a plugin") or its Browser ("Browse"), the helper reads the
MPC's screen and shows the chosen row, with the row above and below, in the middle of the
Push's display (`mirror.go`, `screen_linux.go`).

- **How it is read.** From the kernel's display driver (DRM, `/dev/dri/card0`): which
  picture the screen's plane shows now, and that picture's memory, mapped read-only for
  the moment of the copy. `/dev/fb0` is there but empty. Seen on the MPC XL
  (2026-12-10) with a test program, while the MPC software ran on undisturbed: one plane
  shows a picture of 800 × 1280, four bytes a pixel (blue, green, red, unused), which is
  the upright 1280 × 800 screen turned a quarter turn clockwise.
- **It only reads.** Nothing is drawn on the MPC's screen and no display setting is
  touched. The MPC software stays the display's master; should the helper ever be the
  first to open the display, it gives the master's place straight back.
- **When.** Only while the script's state says `"mirror"`, about eight times a second.
  Each look reads one column of the picture in eight (under 1 ms on the MPC XL); the
  whole band is read (about 10 ms) and scaled (about 12 ms) only when those have changed,
  and only then is the Push's display redrawn.
- **Where the list is** is written down in the helper (`screenLists`): the rows of the
  MPC's "New Plugin" window as MPC OS 3.10.1 draws them on the XL (x 211 to 1157, 70
  pixels a row, the chosen row light on dark), and the Browser's list of files (x 426 to
  1268, y 301 to 737, 65 pixels a row). Both were read from the MPC XL's screen with
  `push2-helper mirror` and came out upright, with the chosen row in the middle. The chosen row is found by its colour
  differing from the list's ground. A screen with another layout is refused, not
  misread, and the page then says "The list is on the MPC's screen".

## The helper

`controllers/push-2/helper/` is one Go program, built for the MPC as a single static file.

| Command | Does |
|---|---|
| `push2-helper run [-theme NAME] [-settings FILE]` | On the MPC: follows the script's state and draws it, until stopped, and is the keys' MIDI keyboard meanwhile (see [The helper as a MIDI keyboard](#the-helper-as-a-midi-keyboard)). `-theme` forces a look whatever the script says |
| `push2-helper render -png OUT -state FILE [-theme NAME] [-banner] [-glitch N]` | On any computer: draws a state file (`testdata/*.json`) into a picture |
| `push2-helper themes -out DIR -state FILE` | One picture per theme and `all.png` with all of them (`<theme>-scale.png` and `all-scale.png` for a state with the scale page open). `docs/images/push-2-themes/` is made with `testdata/volume.json` and `testdata/scale.json` |
| `push2-helper testpattern` | On the MPC: colour bars, to check the display itself |
| `push2-helper mirror -png OUT` | On the MPC: reads the MPC's screen once and writes the part a list page would show (see [The MPC's screen on the Push](#the-mpcs-screen-on-the-push)), to check that it can be read |

```
controllers/push-2/helper/build.sh                               # build it for the MPC
controllers/push-2/helper/deploy.sh mpc-xl.local                 # build, copy, (re)start
controllers/push-2/helper/deploy.sh --theme neon mpc-xl.local    # the same, forcing a theme
```

`build.sh` writes the two built files the installers copy, each with a hash of the
sources it was built from (`.from`): `controllers/push-2/push2-helper`, the program
(needs Go), and `push2-helper.so`, the library the script loads to start it (needs Zig
as a C compiler for the MPC; without Zig the library is left as it is). **Both built
files are kept in the repository**, so installing needs neither Go nor Zig; rebuild and
commit them with any change to the helper's sources. `tests/run.sh` fails if either is
older than its sources. `deploy.sh` is the shortcut while working on the helper. Neither
touches the MPC software.

### Running as a service

`push2-helper.sh`, beside the script on the MPC, runs the helper:

| Command (on the MPC, in the Push 2's folder) | Does |
|---|---|
| `sh push2-helper.sh start` | Starts the helper unless it is running. This is what brings the display back after the MPC has been switched on |
| `sh push2-helper.sh restart [-theme NAME]` | Stops it and starts the copy beside the file. The installer runs this after copying |
| `sh push2-helper.sh stop` / `status` | Stops it (the display goes dark) / says whether it is running |

The helper is a **transient systemd service**: `systemd-run --unit=push2-helper`, restarted
if it fails, at a low priority. That keeps it apart from the MPC software (its own log,
`journalctl -u push2-helper`; it carries on through an MPC software restart) and writes
nothing to the MPC's system: the unit exists in memory only. The program runs from a copy
in `/run` (memory), not from the script's folder, so the drive that folder is on is never
kept busy and the file there can be replaced while the helper runs. Before starting, any
helper that was started some other way is stopped, so two never draw at once; the display
interface can only be claimed by one in any case.

Because the unit exists in memory only, it is gone after a power-off. Through an MPC
software restart it carries on.

### Starting after a power-on

After a power-on something has to run `sh push2-helper.sh start`. What can:

| Who | How | Seen |
|---|---|---|
| The Push 2 script, with its own library | A script can't run a program, but it can load a library: `package.loadlib(<its folder> .. "push2-helper.so", "push2_start")`, then call the function, at each plug-in of the Push. The library ([`starter.c`](../controllers/push-2/helper/starter/starter.c), 5 KB, C library only) runs `sh <its folder>/push2-helper.sh start` and nothing else: it never touches the Lua state, keeps nothing in memory, and starts the shell with `posix_spawn` in a session of its own, with none of the MPC software's open files or `LD_PRELOAD`. The journal says `push2: display: helper asked for, through push2-helper.so`, or why not. Deleting the file switches it off | ✅ after an MPC software restart on the MPC XL (2026-12-10), helper stopped first: `push2: display: helper asked for, through push2-helper.so`, and the helper was started and drew. The MPC software then ended cleanly at its next restart with the library loaded (`acvs.service: Deactivated successfully`, no core dump), and the helper carried on through that restart. **After a power-on** the display came up by itself (reported by the user); the journal of that boot: `helper asked for, through push2-helper.so`, `Started Push 2 display helper` in the same second, the display claimed two seconds later. Before that, a test program with 8 threads and 20 open files loaded it as Lua does (`dlopen`, `dlsym`, call): the helper started from a folder with a space in its name; the shell had only `PATH`, `HOME` and `LANG`, no file of the test program's, its own session, and left no zombie, also with `SIGCHLD` ignored. |
| You, on the MPC's screen | The MPC's own autorun: with developer mode on, the MPC software offers to run an `autorun.sh` in the root of a drive when the drive is added ("The drive … contains an autorun script. Do you want to run it now?", then `systemd-run --wait --unit autorun-sh --collect --setenv AZ0X_SCRIPT_SRCDIR=<drive> sh "<drive>/autorun.sh"`, read from `/usr/bin/MPC`) | ❌ after a power-on (2026-12-10): with such a file in the root of the internal drive (`/nvme`) and of a FAT32 USB stick that was in at power-on, the MPC asked nothing and its log has no line about either. A stick plugged in while the MPC runs was not tried. The file, run by hand with that command, did start the helper; it is not part of this project |
| You, on the MPC's screen | Menu > Developer has a shell: `sh "/nvme/MPC Documents/Devices/Push 2/push2-helper.sh" start` there would do it | ❔ not tried |
| A computer | `./install.sh --device push-2 --no-restart <mpc>` | ✅ |
| The MPC's system, unasked | Nothing. The root filesystem, `/etc` and root's home are read-only, systemd's writable unit folders are all in memory, no per-user systemd is started, there is no cron, and no unit, device rule or system script runs anything from a drive that persists (each was read, 2026-12-10) | ❌ |
| The Push 2 script, with Lua's own libraries | Not on MPC OS 3.10.1. A script has no `os` or `io`, and they are not in `package.loaded` either, though the MPC program contains both. The script still looks there first, so an MPC OS that offers `os.execute` or `io.popen` would need no library | ❌ seen after an MPC software restart: `package.loaded has: OrderedTable base debug json json-ordered math package string table` |


**Following the log.** The helper first reads the last 5000 lines of the journal to find
the current state, noting where they end (`journalctl --show-cursor`), then follows from
exactly there (`--after-cursor`). Only a `save` line read in the second step is acted on,
so starting the helper never replays an old choice of theme into `settings.txt`.

**Saving.** The helper saves only what it knows: `theme`, `root`, `scale`, `layout` and
`rows`, each with a value from a fixed list (a scale: any plain word, so that a scale
added to the script needs no change here). It writes them as `key = "value"`, replacing
that key's line and keeping every other line of the file. Requests are collected and
written together once two seconds have passed without a new one (the Swing encoder asks
for a save at every click), and when the helper is stopped.

**The scale page.** The script's status says which page is open and all there is to
show: `"page":"scale"`, `"root"` (0 to 11), `"layout"`, `"rows"`, `"keyBase"` (the note
of the bottom-left pad) and `"scale":{"name","notes","prev","next"}`, so the helper has
no list of scales of its own. It spells the notes itself: sharps or flats by the key
(D major has F♯ and C♯; the D♭ button with a minor scale is C♯ minor). The flat and
sharp signs are drawn as shapes, because hardly any of the fonts has them. On the
usual page the top-right corner names the key ("D Dorian") in the keys layout.

**Themes.** A theme has two halves under one name: the display's (`theme.go`: colours,
fonts, and the style of the tabs, bars and track names) and the lights' (`THEMES` in
`push2.lua`: the RGB of the script's fixed palette entries). Where things are on the
screen is the same in every theme. To add one, add it in both, add its name to `themes=`
in `controllers/push-2/device.conf`, and re-sign the script; a test fails if the three
lists differ.

**Motifs.** What makes some themes what they are is in `motifs.go`, and a theme asks for
it by name: a backdrop (stars, the great circles of a star chart, halftone dots, a screen
full of figures), grain, a band along the bottom edge (chevrons, triangles, hazard
stripes), registration marks, boxes with a border and a hard shadow or cut out by hand,
type set hard left, a small marking over each value (`CH.01`, `UNIT-01`, `FIG.01`, a
Roman numeral), and ways to draw a value that take the place of the number and bar: a
meter with a needle, a graduated dial, a rule, a barcode, printed dots, a stack of
ridgelines. A theme's ground (everything behind the text) is drawn once and kept.

**The picture that moves.** In the refinement theme the numbers do not hold still: each
figure drifts a pixel or two, in its own time. The helper then draws a new picture every
90 ms, and never spends more than an eighth of the time drawing (on a slow machine the
pictures come less often). Still whole frames only.

**The glitch.** The terminal and darknet themes' pictures glitch for a moment (0.1 to 0.4 s) every 7
to 25 seconds: bands of it slip sideways, a line of noise, sometimes the whole picture a
line or two down (`glitch.go`); in darknet the colours come apart as well, red one way and
blue the other. The red room theme has a glitch of its own: for that moment the whole
picture is shown left to right, under a light that flickers. It is done to the finished picture, so the display is
still only ever sent whole frames. `push2-helper render -glitch N` draws one into a
picture.

**Fonts.** Thirteen open-licensed families (Chakra Petch in three weights) are built into the program
([`helper/fonts/`](../controllers/push-2/helper/fonts/README.md), SIL Open Font License,
licence texts beside them). The neon theme uses a second font for its figures, because
its display font strikes through the zero; neon dark is set in that second font's lighter
weights throughout.

**16-bit colour.** The display has 32 levels of red and blue, so a slow gradient would
show as bands. Background gradients are dithered to the display's own levels.

## Why the script can't do it

The display is not a MIDI device. The Push 2 has three USB interfaces:

| Interface | Class | Endpoints | Driver on the MPC |
|---|---|---|---|
| 0 | vendor-specific (`ff`) | bulk OUT `0x01`, bulk IN `0x81` | **none** |
| 1 | audio control | – | `snd-usb-audio` |
| 2 | MIDI streaming | bulk OUT `0x02`, bulk IN `0x82` | `snd-usb-audio` |

Interface 0 is the display. A device script can only send notes, CCs and sysex to the
MIDI ports named in its `.ini`; it has no file, socket or USB access (`io` and `os` are
absent).

## Drawing on the display: looks straightforward

- **Nothing on the MPC has claimed the display interface**, so a program can open it
  without unbinding a driver or disturbing MIDI.
- **`libusb-1.0` is on the MPC** (`/usr/lib/libusb-1.0.so.0`), the device node is there
  (`/dev/bus/usb/006/…`), and SSH logs in as root. Ableton's example uses libusb:
  open `2982:1967`, claim interface 0, bulk-write to endpoint `0x01`.
- **The picture format is published and simple:**

  | | |
  |---|---|
  | Size | 960 × 160 pixels, 16 bits each |
  | Pixel | 5 bits blue, 6 green, 5 red (blue in the top bits), low byte first |
  | Frame | a 16-byte header (`FF CC AA 88`, then twelve `00`) as its own transfer, then 160 lines |
  | Line | 2048 bytes: 1920 of pixels, 128 of filler |
  | Scrambling | each line XORed with the repeating bytes `E7 F3 E7 FF` |
  | Total | 327,680 bytes of lines per frame |
  | Timeout | the display goes black if no frame arrives for 2 seconds |

  So the helper must keep sending, at least once every 2 seconds. Ten frames a second is
  about 3 MB/s, well within USB 2.

Not yet tried: actually sending a frame from the MPC, and whether MIDI carries on
undisturbed while a program holds interface 0. There is no reason to expect trouble.

## Getting the MPC's state to the helper: the open question

The helper needs track names, parameter values and the current mode. Only the script can
read those, and it can only pass on what the MPC's script API exposes: track names,
volumes, tempo and transport are there, and so are Q-Link names and values (`TargetName`,
`ValueString`). A browser or a waveform is not.

| Way | Standing |
|---|---|
| **The journal.** The script prints lines; the helper follows `journalctl -u acvs`. | **Chosen, in use.** Works today: this is how the `push2:` lines are read now. One-way and crude: every update is a log line in a journal the MPC keeps in memory (8.5 MB at the time of checking), so fast-changing values would have to be thinned out. How many lines a second it tolerates is unmeasured. |
| **A MIDI port of the helper's own**, named on a second `output=` line in the script's `.ini`; the script sends its text there as sysex. | **Untried, plausible.** The MPC software does connect to MIDI ports that belong to another program (its own `DeviceControlServer` has four, listed as `JUCE Virtual MIDI …`). Unknown: whether a device script's `output=` line can bind a port that isn't on the controller, and what happens when the helper isn't running. |
| **A file** the script writes. | **Ruled out.** The MPC program has an `mpc.filesystem.Write`, but controller scripts aren't given it. |
| **Listening in** on what the MPC software sends to the Push. | **Ruled out.** Tried with `arecordmidi -p 129:13`: `Operation not permitted`. The MPC software's ports don't accept subscribers. |
| **The MPC's remote add-in** (port 6720), bypassing the script. | Possible, but it is lost on every reboot and is a separate project to depend on. |

## What else stands in the way

1. **Building the helper.** The MPC has no compiler, Python or Lua. The helper has to be
   built for `aarch64` Linux on another machine (C or Rust) and bring its own text
   drawing and a font. This Mac has no cross-compiler installed yet.
2. **Starting it and keeping it running.** The MPC's root filesystem is read-only, so a
   normal system service can't be installed; `/nvme` is writable and survives reboots.
   The helper would have to be started over SSH after each boot, or hooked in the way the
   remote add-in is, which doesn't survive a reboot today either. It also has to cope
   with the Push being unplugged and replugged.
3. **It is a different kind of install.** The scripts today are two text files the MPC
   itself chooses to load. A helper is a root program this project copies onto the MPC:
   more to trust, more to break on an MPC OS update, and more for the installer and the
   uninstall path to handle.

## The helper as a MIDI keyboard

The Push's pads send fixed notes, and the script can neither change them nor play notes
itself. It first made octaves, scales and layouts by choosing which of the MPC's 64
virtual pads each Push pad plays. That holds only in one setting of the MPC's Pad
Perform (Chromatic, Continuous, from C1); in any other the keys play wrong notes, and a
script can't read or change that setting
([`mpc-controller-scripts.md`](mpc-controller-scripts.md), "Pads").

So the helper plays the keys (`helper/keys.go`, `seq_linux.go`), since 2026-12-10:

- It is a client of the kernel's MIDI sequencer called "Push 2", with a readable port
  "Keys". The MPC software takes that as a MIDI input, "Push 2 Keys", by itself.
- A second, hidden port is connected to the Push's own port ("Live Port"), which the MPC
  software reads too: the sequencer gives a port's messages to every listener. Only
  notes are asked for.
- The script's state names the note of each pad while the keys are up
  (`"play":{"notes":[64 notes, -1 for none]}`), and keeps all 64 pads mapped to
  itself, so the MPC software plays nothing for them. For each pad the helper sends the
  note named, at the velocity the pad was hit with, and ends it as the note it began
  whatever changed meanwhile.
- Every two seconds, while it is listening to the Push, the helper writes the time to
  `/tmp/push2-keys.lua` (`return <milliseconds, low 32 bits>`). The script reads that with
  `loadfile` whenever it sets up the keys: a time less than six seconds old means the
  keyboard plays, anything else means the MPC's virtual pads do, as before. A pad press
  more than three seconds after the last look checks again, so keys don't stay silent if
  the helper stops.
- The helper as a whole runs at low priority. The one thread that passes notes on runs
  in the lowest real-time class instead (`SCHED_FIFO` 1), so a note doesn't wait behind
  ordinary work; it sleeps until a pad is touched.

Seen on the MPC XL (2026-12-10): the MPC software connected to "Push 2 Keys" at once, the
helper's port was connected to the Push's beside the MPC's, and the time file was
written. **Not yet heard:** the notes themselves, played from the Push. The state changes
travel through the log, so a change of scale reaches the helper a moment (tens of
milliseconds) after the script. The keyboard could play below C1 and above D♯7 and the
script could light held pads now; neither is done yet.

## What to try first

Each step can end the idea early.

1. **One frame.** Cross-compile a short C program that claims interface 0 and sends a
   test pattern; run it from `/tmp` over SSH while the script is active. Proves display
   access and the frame format, and that MIDI keeps working alongside. Needs a
   cross-compiler on the Mac; no script change and no MPC restart.
2. **The state channel.** One probe build of the script, so one MPC restart, answers
   both remaining questions:
   - *Second output:* add an `output=` line that matches a port of a running
     `arecordmidi` (it creates one), send a sysex to it, and see whether it is recorded.
   - *Journal rate:* print a burst of lines and see whether any are dropped or the MPC's
     screen stutters.

If step 1 passes and either half of step 2 does, the rest is ordinary work: a text
renderer, the messages between script and helper, start-up, and installer support. A
realistic first screen is eight track names with the values of the current encoder
parameter, plus tempo and mode. Mirroring the MPC's own screen is not realistic.

## Recommendation

Worth pursuing, as its own phase after the Push 2 checklist is finished. Start with
step 1: it settles the part everything else depends on and needs no restart.
