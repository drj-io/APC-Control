-----------------------------------------------------------------------------------------------
-- push2.lua: Ableton Push 2 as a control surface for the MPC (clip matrix, transport, mixer).
--
-- LEDs are driven by MPC state (property listeners), not by button presses: a press calls the
-- MPC, the MPC changes state, the listener repaints. The Push 2's display is a USB device of its
-- own that a script cannot reach: a helper program on the MPC draws it (see the Display section).
--
-- settings.txt beside this file (optional) chooses the theme and the colour of a playing clip:
--     theme = studio            studio, arc, vintage, neon, neondark, terminal, darknet, redroom, pulsar,
--                               refinement, paper, aurora, slowops, brutalism, retrofuture,
--                               afrofuture, swisspunk, technoindustrial, zine, renaissance or
--                               artificer
--     playColour = white        white, green, clip, theme or "RRGGBB"
--     root = D                  C, Db, D, Eb, E, F, Gb, G, Ab, A, Bb or B
--     scale = dorian            a scale's id (see SCALES)
--     layout = inkey            inkey, chromatic or piano
--     rows = fourths            fourths, thirds or sequential
--
-- Surface (MIDI layout from Ableton's Push 2 MIDI interface document; everything on channel 1):
--   pads 8x8            notes 36-99, note = 36 + col + row*8, row 0 = BOTTOM
--     Session mode      launch the clip in the window (Select held: select it only)
--     Note mode         drum layout (bottom-left 4x4 = the MPC's current pad bank) on a drum
--                       track, otherwise keys in the chosen root, scale and layout (played
--                       by the display helper's MIDI keyboard, "Push 2 Keys"; through the
--                       MPC's virtual pads without it); Layout switches between the two
--   scene buttons       CC 43 (top) ... 36 (bottom)   launch that row
--   lower display row   CC 20-27    per track: select (default), or mute / solo / stop clips
--                                   after pressing Mute / Solo / Stop Clip. Shift = record arm
--   upper display row   CC 102-108  what the 8 encoders control: Volume, Pan, Send 1-4, Q-Links
--   encoders            CC 71-78    that parameter for the 8 tracks in the window (Shift = fine)
--   master encoder      CC 79       master volume
--   tempo encoder       CC 14       tempo, 1 BPM a click (Shift = 0.1)
--   arrows              CC 44-47    move the window by 1;  Page </> and Octave ^/v by 8
--                                   (Note mode: Octave = pad bank for drums, octave for keys)
--   Play 85 (Shift = from start), Record 86 (Shift = overdub), Metronome 9, Tap Tempo 3,
--   Quantize 116, Double Loop 117 (= loop on/off), Automate 89, Undo 119 (Shift = redo),
--   Session 51 / Note 50 / Layout 31 (pad mode), Shift 49, Select 48
--   Setup 30            next theme (Shift = previous): the lights' colours and the display's look
--   Scale 58            the scale page: while it is open the two display rows choose the root
--                       (upper C G D A E B, lower F Bb Eb Ab Db Gb), button 7 the layout (upper)
--                       and the row spacing (lower), button 8 the scale (upper = previous,
--                       lower = next), and the Swing encoder (CC 15) scrolls the scales
--   Mix 112 (Shift = pad mixer), Clip 113 (Shift = grid), Device 110, Master 28
--                       the MPC's screens: channel mixer, clip matrix, track edit, main
--   Browse 111          the MPC's Browser, worked from the Push: the display shows the files
--                       around the chosen one, the Swing encoder and the arrows move through
--                       them, the upper display row opens, loads and plays (see "Browse")
--   Add Track 53        opens a choice of track type on the upper display row (Drum, Keygroup,
--                       Plugin, MIDI, Audio, CV): one press makes that track. After Plugin: the
--                       MPC's list of plugins, then the plugin's presets (see "Choosing a plugin")
--   Add Device 52       on a plugin track: the list of plugins, then the presets (Shift = the
--                       presets straight away). On any other track: the MPC's Sounds button
--   New 87              a clip in the selected empty slot (Shift = a new scene that captures what
--                       is playing)
--   Duplicate 88        the selected clip, copied to the next empty slot below it
--   Delete 118          Session: while it is held, a pad deletes its clip. Note mode: the MPC's
--                       Erase button
--   Fixed Length 90     fixed-length recording on / off
--   Repeat 56, User 59  the MPC's own Note Repeat and 16 Level buttons
--   Swing encoder 15    the MPC's swing (outside the scale page)
--   A key is lit when it does something. Convert 35 and Accent 57 have nothing behind them,
--   and a key above whose function this MPC doesn't offer has nothing either: taken by the
--   script, light off (see "MPC keys").
-----------------------------------------------------------------------------------------------

local deviceName = "push2";   -- must match the file name; the MPC exposes the table push2
local port = 0;               -- order of output= lines in push2.ini

local cols, rows = 8, 8;
local PAD_BASE = 36;          -- pads are notes 36-99
local PADS = cols * rows;

-- Notes the Push sends that are not pads: encoder touches (0-10) and the touch strip (12).
-- They are routed to the script and ignored, so that they don't play the current track.
local TOUCH_NOTES = { 0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 12 };

local CC = {
  tapTempo = 3, metronome = 9, tempo = 14, swing = 15,
  lower = 20,            -- 20-27, under the display, left to right
  master = 28, stopClip = 29, setup = 30, layout = 31, convert = 35,
  scene = 36,            -- 36-43, beside the pads; 43 is the TOP one
  left = 44, right = 45, up = 46, down = 47, select = 48, shift = 49, note = 50, session = 51,
  addDevice = 52, addTrack = 53, octaveDown = 54, octaveUp = 55, repeatKey = 56, accent = 57,
  scale = 58, user = 59, mute = 60, solo = 61, pageLeft = 62, pageRight = 63,
  encoder = 71,          -- 71-78, above the display
  masterEncoder = 79,
  play = 85, record = 86, new = 87, duplicate = 88, automate = 89, fixedLength = 90,
  upper = 102,           -- 102-109, above the display buttons row
  device = 110, browse = 111, mix = 112, clip = 113,
  quantize = 116, doubleLoop = 117, delete = 118, undo = 119,
};

-- Clip states (order confirmed by the stock MPK script).
local S = { NoSlot = 0, Empty = 1, Ready = 2, WillPlay = 3, Playing = 4, WillStopPlaying = 5,
            WillRecord = 6, Recording = 7, WillStopRecording = 8,
            WillOverdub = 9, Overdubbing = 10, WillStopOverdubbing = 11 };

-- LED animation = the MIDI channel of the message (Ableton's table). An animated LED is sent
-- twice: the colour it starts from on channel 0, then the colour it goes to on the animation's
-- channel. The Push times animations from MIDI clock if it gets one.
local A = { none = 0, pulse4th = 9, blink16th = 12, blink8th = 13 };

-----------------------------------------------------------------------------------------------
-- Colours. The Push 2 shows colours by palette index, and the palette can be redefined, so the
-- script writes its own entries (indices 52-117) and uses only those: the 27 MPC track/clip
-- colours at full and low brightness, and a few fixed colours. Each entry also has a "white"
-- value, which is what a single-colour button shows for that index.
--
-- The fixed colours are named for what they mean, and a theme says what each looks like:
--   white   the current track, the chosen mode      grey    a button that works but isn't active
--   green   playing (transport), automation read    red     record, record arm, stop clips
--   orange  mute, overdub                           blue    solo
--   play    a playing or queued clip: the pad pulses or blinks between the clip's own colour
--           and this one (see clipLed)
-----------------------------------------------------------------------------------------------

local C = { off = 52, grey = 53, white = 54, green = 55, greenDim = 56, red = 57, redDim = 58,
            orange = 59, orangeDim = 60, blue = 61, blueDim = 62, play = 63 };
-- A single-colour button shows only the white value: FULL for lit, IDLE for a button that works
-- but isn't active (38%: lower than that is hard to see on the Push's white buttons).
local FULL, IDLE = 0xFF, 0x60;

-- The themes, in the order the Setup button steps through them; the first is the default. Each
-- is also a look of the display, under the same id: the list is repeated in helper/theme.go and
-- in device.conf (themes=), and helper/themes_test.go checks that the three agree.
local THEMES = {
  { id = "studio",   label = "Studio",   play = 0xFFFFFF, white = 0xFFFFFF, grey = 0x161616,
    green = 0x00FF00, red = 0xFF0000, orange = 0xFF5000, blue = 0x0030FF },
  { id = "arc",      label = "Arc",      play = 0xFFFFFF, white = 0xFFFFFF, grey = 0x10141A,
    green = 0x30FFA0, red = 0xFF2848, orange = 0xFF9020, blue = 0x2878FF },
  { id = "vintage",  label = "Vintage",  play = 0xFF8C00, white = 0xFFC070, grey = 0x1A1206,
    green = 0xA0FF00, red = 0xFF1400, orange = 0xFF4800, blue = 0x00A8B8 },
  { id = "neon",     label = "Neon",     play = 0x00E5FF, white = 0xE8D0FF, grey = 0x120822,
    green = 0x00FFC0, red = 0xFF0060, orange = 0xFFC800, blue = 0x8000FF },
  { id = "neondark", label = "Neon Dark", play = 0x00E5FF, white = 0xD8B8FF, grey = 0x0A0416,
    green = 0x00FFB0, red = 0xFF0050, orange = 0xFFD000, blue = 0x7000FF },
  { id = "terminal", label = "Terminal", play = 0x00FF40, white = 0x90FF90, grey = 0x041804,
    green = 0x00FF00, red = 0xFF2000, orange = 0xFFA000, blue = 0x00C0FF },
  { id = "darknet",  label = "Darknet",  play = 0xFFFFFF, white = 0xFFFFFF, grey = 0x121212,
    green = 0x20FF40, red = 0xFF0008, orange = 0xFF6A00, blue = 0x1040FF },
  { id = "redroom",  label = "Red Room", play = 0xFFE0B0, white = 0xFFE8C8, grey = 0x160A04,
    green = 0x40FF60, red = 0xFF0010, orange = 0xFF8000, blue = 0x3060FF },
  { id = "pulsar",   label = "Pulsar",   play = 0xFFFFFF, white = 0xE0E0E0, grey = 0x0E0E0E,
    green = 0x30FF50, red = 0xFF0020, orange = 0xFF7800, blue = 0x2848FF },
  { id = "refinement", label = "Refinement", play = 0x80E0FF, white = 0xC8F0FF, grey = 0x04101A,
    green = 0x30FFA0, red = 0xFF3030, orange = 0xFFA020, blue = 0x3070FF },
  { id = "paper",    label = "Paper",    play = 0xFFFFFF, white = 0xFFF0D8, grey = 0x181410,
    green = 0x00E040, red = 0xFF2810, orange = 0xFF7000, blue = 0x1040FF },
  { id = "aurora",   label = "Aurora",   play = 0x40FFB0, white = 0xD8FFF0, grey = 0x04161A,
    green = 0x00FF80, red = 0xFF2060, orange = 0xFFB020, blue = 0x8040FF },
  { id = "slowops",  label = "slow.ops", play = 0x00D5E8, white = 0xF0FAFF, grey = 0x101416,
    green = 0x00FF90, red = 0xFF2040, orange = 0xFF9A00, blue = 0x2080FF },
  { id = "brutalism", label = "Neo-Brutalism", play = 0xC8FF30, white = 0xFFFFFF, grey = 0x141414,
    green = 0x60FF00, red = 0xFF0060, orange = 0xFF8000, blue = 0x3050FF },
  { id = "retrofuture", label = "Analog Retrofuturism", play = 0xFFD9A0, white = 0xFFE2B8, grey = 0x161008,
    green = 0x70FF30, red = 0xFF2800, orange = 0xFF7A00, blue = 0x20A0C0 },
  { id = "afrofuture", label = "Afrofuturism", play = 0x00D8C0, white = 0xFFE8C0, grey = 0x0C0818,
    green = 0x00FF70, red = 0xFF3018, orange = 0xFFB000, blue = 0x7030FF },
  { id = "swisspunk", label = "Swiss Punk", play = 0xFFFFFF, white = 0xFFFFFF, grey = 0x181818,
    green = 0x30FF30, red = 0xFF0A0A, orange = 0xFF6000, blue = 0x2050FF },
  { id = "technoindustrial", label = "Japanese Techno-Industrial", play = 0xFFD800, white = 0xE8E8E8, grey = 0x121212,
    green = 0x40FF40, red = 0xFF1818, orange = 0xFF5000, blue = 0x3070FF },
  { id = "zine",     label = "Underground Zine", play = 0xFF6A20, white = 0xFFF0D8, grey = 0x161410,
    green = 0x30FF20, red = 0xFF0018, orange = 0xFFD000, blue = 0x2060FF },
  { id = "renaissance", label = "Neo-Renaissance Surrealism", play = 0xFFE0B0, white = 0xFFE6C4, grey = 0x14100A,
    green = 0x60E040, red = 0xE02810, orange = 0xFF9000, blue = 0x4060E0 },
  { id = "artificer", label = "Artificer Punk", play = 0xFF5A18, white = 0xFFF0DC, grey = 0x151512,
    green = 0x50FF30, red = 0xFF0A0A, orange = 0xFFC000, blue = 0x3080FF },
};
local themeIndex = {};                   -- id -> place in THEMES
for i, t in ipairs(THEMES) do themeIndex[t.id] = i; end
local theme = THEMES[1];

-- The play colour: "theme" (the theme's own), "clip" (no colour of its own: the pad pulses
-- between the clip's colour dim and bright), or an RGB value. playRGB is what that comes to.
local playSetting = "theme";
local playRGB = theme.play;
-- Colours the Push has before the script's palette is written (its power-on palette), for the
-- start-up flash: white, and red for "no clip matrix".
local DEFAULT_WHITE, DEFAULT_RED = 122, 127;

-- The MPC's 27 track/clip colours (the set in Akai's own mpkMiniMkIV.lua).
local MPC_COLOURS = {
  0xFFFFFF, 0x00FF00, 0xFF0000, 0xFF6D17, 0xFF4400, 0xFF8800, 0xECEC24, 0xFFD500, 0xE6FF00,
  0xA2FF00, 0x55FF00, 0x11FF00, 0x00FF33, 0x00FF80, 0x00FFC4, 0x00F7FF, 0x00AAFF, 0x0066FF,
  0xA2A9AD, 0x0022FF, 0x5200FF, 0x6F00FF, 0xB200FF, 0xFF00FF, 0xFF00BB, 0xFF0077, 0x29B574 };
local COLOUR_BASE = 64;                  -- full brightness: 64-90
local DIM_OFFSET = #MPC_COLOURS;         -- low brightness: 91-117
local colourIndex = {};                  -- RGB -> palette index (full brightness)
for i, rgb in ipairs(MPC_COLOURS) do colourIndex[rgb] = COLOUR_BASE + i - 1; end

local function components(rgb) return (rgb >> 16) & 0xFF, (rgb >> 8) & 0xFF, rgb & 0xFF; end
local function dimmed(rgb)
  local r, g, b = components(rgb);
  return ((r // 6) << 16) | ((g // 6) << 8) | (b // 6);
end
-- How far apart two colours look: squared component differences weighted 2:4:3 for R:G:B.
local function colourDistance(a, b)
  local ar, ag, ab = components(a);
  local br, bg, bb = components(b);
  return 2 * (ar - br) ^ 2 + 4 * (ag - bg) ^ 2 + 3 * (ab - bb) ^ 2;
end

-- The fixed palette entries for the theme and play colour in use: index, RGB, white.
local function fixedPalette()
  local t = theme;
  return {
    { C.off, 0x000000, 0 },        { C.grey, t.grey, IDLE },             { C.white, t.white, FULL },
    { C.green, t.green, FULL },    { C.greenDim, dimmed(t.green), IDLE },
    { C.red, t.red, FULL },        { C.redDim, dimmed(t.red), IDLE },
    { C.orange, t.orange, FULL },  { C.orangeDim, dimmed(t.orange), IDLE },
    { C.blue, t.blue, FULL },      { C.blueDim, dimmed(t.blue), IDLE },
    { C.play, playRGB, FULL },
  };
end

-- A pad that pulses between two colours that look alike seems not to pulse at all. These say
-- which colours are that close to the play colour: the MPC colours by palette index, and the
-- theme's white (what a clip without a colour shows).
local NEAR = 16000;
local nearPlay, whiteNearPlay = {}, true;
local function resolveColours()
  playRGB = type(playSetting) == "number" and playSetting or theme.play;
  nearPlay = {};
  for i, rgb in ipairs(MPC_COLOURS) do
    nearPlay[COLOUR_BASE + i - 1] = colourDistance(rgb, playRGB) < NEAR;
  end
  whiteNearPlay = colourDistance(theme.white, playRGB) < NEAR;
end
resolveColours();

-- The palette index for an MPC colour (ARGB or RGB); nil for no colour (0). A colour outside
-- the MPC's set gets the nearest of the 27 in hue: it is first scaled so that its brightest
-- component is FF, then compared by squared component differences weighted 2:4:3 for R:G:B.
local nearestCache = {};
local unknownColoursLogged = {};
local log;   -- defined below
local function paletteIndex(argb, dim)
  local rgb = (argb or 0) & 0xFFFFFF;
  if rgb == 0 then return nil; end
  local index = colourIndex[rgb] or nearestCache[rgb];
  if not index then
    local r, g, b = components(rgb);
    local top = math.max(r, g, b);
    r, g, b = r * 255 // top, g * 255 // top, b * 255 // top;
    local bestDistance;
    for i, candidate in ipairs(MPC_COLOURS) do
      local cr, cg, cb = components(candidate);
      local d = 2 * (r - cr) ^ 2 + 4 * (g - cg) ^ 2 + 3 * (b - cb) ^ 2;
      if bestDistance == nil or d < bestDistance then index, bestDistance = COLOUR_BASE + i - 1, d; end
    end
    nearestCache[rgb] = index;
    if not unknownColoursLogged[rgb] then
      unknownColoursLogged[rgb] = true;
      log(string.format("colour %06X not in the MPC colour table: using %06X", rgb, MPC_COLOURS[index - COLOUR_BASE + 1]));
    end
  end
  return dim and index + DIM_OFFSET or index;
end

-- Push 2 sysex (inner bytes, no F0/F7): Ableton's header, then the command.
local SYSEX_HEADER = string.char(0x00, 0x21, 0x1D, 0x01, 0x01);
-- Set palette entry: 03 <index> then red, green, blue, white, each as 7 low bits + 1 high bit.
local function paletteSysex(index, rgb, white)
  local r, g, b = components(rgb);
  return SYSEX_HEADER .. string.char(0x03, index, r & 0x7F, r >> 7, g & 0x7F, g >> 7,
                                     b & 0x7F, b >> 7, white & 0x7F, white >> 7);
end
local REAPPLY_PALETTE = SYSEX_HEADER .. string.char(0x05);   -- makes lit LEDs take new entries

-----------------------------------------------------------------------------------------------
-- State
-----------------------------------------------------------------------------------------------

local shiftHeld, selectHeld = false, false;
local loaded = false;         -- from a completed OnLoad set-up until teardown
local actions = { held = false };   -- the keys with an MPC action (see "MPC keys"); held = Delete is down

-- Pad mode: "clip" (Session button), or one of the Note-mode layouts: "drum" and "keys".
-- In Note mode the layout follows the current track's type (drum or keys); the Layout button
-- switches to the other one, and its choice lasts until the current track changes.
local padMode = "clip";
local layoutOverride = nil;
local LAYOUT_NEXT = { keys = "drum", drum = "keys" };

-- Keys. The Push's pads send fixed notes and a script can't change a note. A layout is a table
-- from pad to note (see "Keys and scales"), and the notes are played one of two ways:
--   the helper's keyboard  the display helper is also a MIDI keyboard on the MPC ("Push 2
--            Keys", helper/keys.go). It hears the Push's pads itself and plays each pad's note
--            from the table the script gives it with the display state; the script keeps the
--            pads to itself so that the MPC plays nothing of its own. This is the way used
--            whenever the helper says it is there (keys.keyboard).
--   the MPC's pads  without the helper: each pad is mapped to one of the MPC's 64 "virtual
--            pads". Those play the notes 36-99 (C1-D#7), one each, only while the MPC's Pad
--            Perform is Chromatic and Continuous from C1: in any other setting the keys play
--            wrong notes.
-- Pads whose note is outside 36-99 are dark and silent either way.
local POOL_LOW, POOL_HIGH = 36, 99;
local DRUM_PADS = 16;
local function drumPadNote(i) return PAD_BASE + (i % 4) + (i // 4) * cols; end   -- bottom-left 4x4
local drumNoteSet = {};
for i = 0, DRUM_PADS - 1 do drumNoteSet[drumPadNote(i)] = true; end

-- What the lower display row does to each track.
local trackMode = "select";   -- "select" | "mute" | "solo" | "stop"

-- The display (see the Display section): the file the state is written to, or nil when there is
-- no way to write one, and the function that says a part of what is shown has changed.
local displayFile = nil;
local markDisplay = function() end;

-- What the 8 encoders control; chosen with the upper display row (button index = list index).
local ENCODER_MODES = { [0] = "volume", "pan", "send1", "send2", "send3", "send4", "qlink" };
local ENCODER_LABEL = { volume = "Volume", pan = "Pan", send1 = "Send 1", send2 = "Send 2",
                        send3 = "Send 3", send4 = "Send 4", qlink = "Q-Links" };
local ENCODER_PROPERTY = { volume = "Volume", pan = "Pan", send1 = "Send1", send2 = "Send2",
                           send3 = "Send3", send4 = "Send4" };
local encoderMode = "volume";
-- One full encoder turn is about 200 steps: a turn covers a parameter's whole range.
local ENCODER_STEP, ENCODER_FINE = 1 / 200, 1 / 1000;
local BPM_MIN, BPM_MAX = 30, 300;

local padCache, ccCache = {}, {};   -- note / CC -> last LED command sent; only changes are sent
local paletteSent = false;          -- the Push has the script's palette (this session)

-----------------------------------------------------------------------------------------------
-- Utilities
-----------------------------------------------------------------------------------------------

-- On MPC hardware, print goes to the journal: journalctl -u acvs (timestamped there).
log = function(msg)
  pcall(function() print(deviceName .. ": " .. tostring(msg)); end);
end

-- pcall(fn), with a failure logged the first time only for each label. A call that doesn't work
-- on this MPC then shows up once in the journal, and is otherwise ignored.
local failuresLogged = {};
local function report(label, ok, ...)
  if not ok and not failuresLogged[label] then
    failuresLogged[label] = true;
    log(label .. " failed: " .. tostring((...)));
  end
  return ok, ...;
end
local function try(label, fn) return report(label, pcall(fn)); end

-- A short message on the MPC's screen: the Push's own display is dark, so mode changes are
-- shown there.
local function feedback(text)
  try("ShowTUIFeedback", function() mpc.ui.ShowTUIFeedback("Push 2: " .. text); end);
end

local function aperture() return push2.clipMatrixAperture; end
local function clip(col, row) return aperture().clipProperties[col][row]; end

-- Pad note <-> window position. Push rows count from the bottom; aperture rows from the top.
local function padNote(col, apertureRow) return PAD_BASE + col + (rows - 1 - apertureRow) * cols; end
local function padPosition(note)
  local n = note - PAD_BASE;
  return n % cols, rows - 1 - n // cols;
end

-- LEDs. `colour` is a palette index; `animation` is A.none or an animation channel, in which
-- case `from` is the colour the animation starts from.
local function led(cache, send, number, colour, animation, from)
  animation = animation or A.none;
  local key = animation == A.none and colour or (from .. ">" .. animation .. ":" .. colour);
  if cache[number] == key then return; end
  cache[number] = key;
  if animation ~= A.none then send(0, number, from, port); end
  send(animation, number, colour, port);
end
local function padLed(note, colour, animation, from)
  led(padCache, push2.midiOut.SendMIDINoteOn, note, colour, animation, from);
end
local function buttonLed(cc, colour, animation, from)
  led(ccCache, push2.midiOut.SendMIDICC, cc, colour, animation, from);
end

-- The global track index and object under window column 0-7, or nil past the last track.
local function windowTrack(col)
  local global = aperture().ToGlobalColumn(col);
  if global == nil or global < 0 or global >= mpc.tracks.normalTracks.Count.value then return nil; end
  return global, mpc.tracks.normalTracks[global];
end

-- Boolean view of a track flag (Mute/Solo/RecArm). MPC state properties can be numbers where 0
-- means off, and Lua treats 0 as true, so the raw value must never be tested directly.
local function trackFlag(track, name)
  local p = track and track[name];
  if p == nil then return false; end
  local ok, v = pcall(function() return p.value; end);
  if not ok or v == nil or v == false or v == 0 then return false; end
  return true;
end

local function truthy(v) return not (v == nil or v == false or v == 0); end

-- Every note and CC the script takes, on channel 0 (MIDI channel 1): OnLoad routes them to the
-- script, teardown routes them back. Tap Tempo is not here: it is mapped straight to the MPC's
-- own Tap Tempo control. Nor are Repeat, User and Delete: `actions` routes those,
-- straight to one of the MPC's controls where it can.
local surfaceNotes, surfaceCCs = {}, {};
for note = PAD_BASE, PAD_BASE + PADS - 1 do surfaceNotes[#surfaceNotes + 1] = note; end
for _, note in ipairs(TOUCH_NOTES) do surfaceNotes[#surfaceNotes + 1] = note; end
for i = 0, 7 do
  surfaceCCs[#surfaceCCs + 1] = CC.lower + i;
  surfaceCCs[#surfaceCCs + 1] = CC.scene + i;
  surfaceCCs[#surfaceCCs + 1] = CC.encoder + i;
  surfaceCCs[#surfaceCCs + 1] = CC.upper + i;
end
for _, cc in ipairs({ CC.metronome, CC.tempo, CC.swing, CC.stopClip, CC.setup, CC.scale, CC.layout, CC.left, CC.right,
                      CC.up, CC.down, CC.select, CC.shift, CC.note, CC.session, CC.octaveDown,
                      CC.octaveUp, CC.mute, CC.solo, CC.pageLeft, CC.pageRight, CC.masterEncoder,
                      CC.play, CC.record, CC.automate, CC.quantize, CC.doubleLoop, CC.undo,
                      -- the MPC keys (see that section), and Convert and Accent, which do nothing
                      CC.master, CC.convert, CC.accent, CC.addDevice, CC.addTrack, CC.new, CC.duplicate,
                      CC.fixedLength, CC.device, CC.browse, CC.mix, CC.clip }) do
  surfaceCCs[#surfaceCCs + 1] = cc;
end

local TAP_TEMPO_CONTROL = "Tap Tempo";   -- the MPC's name for its control (as in mpkMiniMkIV.lua)

local function routeSurface(toScript)
  local script = push2.mappings.script;
  for _, note in ipairs(surfaceNotes) do
    if toScript then script.AddNoteToScript(0, note); else script.RemoveNoteToScript(0, note); end
  end
  for _, cc in ipairs(surfaceCCs) do
    if toScript then script.AddCCToScript(0, cc); else script.RemoveCCToScript(0, cc); end
  end
  try("Tap Tempo mapping", function()
    local surface = push2.mappings.controlSurface;
    if toScript then surface.AddCCToControl(0, CC.tapTempo, TAP_TEMPO_CONTROL);
    else surface.RemoveCCToControl(0, CC.tapTempo); end
  end);
  actions.route(toScript);
end

-----------------------------------------------------------------------------------------------
-- State -> LED
-----------------------------------------------------------------------------------------------

-- A playing or queued clip: the pad goes between the clip's own colour and the play colour, so
-- that it still says which clip it is. Where the two look alike, and when the play colour is
-- set to "clip", it goes between the clip's colour dim and bright instead.
local function playLed(argb, animation)
  local own = paletteIndex(argb);
  local dim = own and own + DIM_OFFSET or C.grey;
  if playSetting == "clip" then return own or C.white, animation, dim; end
  local alike = whiteNearPlay;
  if own then alike = nearPlay[own]; end
  return C.play, animation, alike and dim or (own or C.white);
end

-- Returns colour, animation, from for one clip slot. Selection is not shown.
local function clipLed(state, argb)
  if state == S.NoSlot or state == S.Empty then
    return C.off;
  elseif state == S.Ready then
    return paletteIndex(argb) or C.white;    -- a ready clip must never look empty
  elseif state == S.WillPlay then            return playLed(argb, A.blink8th);
  elseif state == S.Playing then             return playLed(argb, A.pulse4th);
  elseif state == S.WillStopPlaying then     return playLed(argb, A.blink16th);
  elseif state == S.WillRecord then          return C.red, A.blink8th, C.off;
  elseif state == S.Recording then           return C.red, A.pulse4th, C.redDim;
  elseif state == S.WillStopRecording then   return C.red, A.blink16th, C.off;
  elseif state == S.WillOverdub then         return C.orange, A.blink8th, C.off;
  elseif state == S.Overdubbing then         return C.orange, A.pulse4th, C.orangeDim;
  elseif state == S.WillStopOverdubbing then return C.orange, A.blink16th, C.off;
  end
  return C.off;   -- unknown state: dark rather than wrong
end

local function updatePad(col, row)
  local c = clip(col, row);
  padLed(padNote(col, row), clipLed(c.State.value, c.Colour.value));
end

-- Drum layout: pad i (0..15) shows the MPC pad's colour. (There's no hit flash: MPC OS 3.10.1
-- exposes no listenable press state on mpc.controlSurface.pads[i].)
local function updateDrumPad(i)
  local ok, argb = try("pad.Colour", function() return mpc.controlSurface.pads[i].Colour.value; end);
  padLed(drumPadNote(i), ok and paletteIndex(argb) or C.off);
end

-----------------------------------------------------------------------------------------------
-- Keys and scales
-----------------------------------------------------------------------------------------------

-- What the pads play in the keys layout: a root note, a scale, and a layout of the 64 pads.
--   layout  inkey      only the scale's notes
--           chromatic  every semitone (the scale shows in the lights)
--           piano      rows in pairs: white keys, and above them the black keys in their gaps.
--                      Always from C: the root and scale only change the lights
-- (A pad can't play a chord: mapping one pad to several virtual pads is accepted by the MPC
-- without an error, but tried on an MPC XL it did not sound them together.)
--   rows    how far each row is above the one below: fourths, thirds or sequential (a row
--           carries on from the end of the one below). Not used by piano
-- The bottom-left pad is the root, at keys.base(); Octave moves it by octaves.
--
-- Everything is a field of the one table, because a Lua function can hold only 200 local
-- variables and this file is one function. The actions (keys.apply and after) are added further
-- down, once what they call is defined.
local keys = { root = 0, scale = 1, layout = "chromatic", rows = "fourths", octave = 0,
               page = false };   -- page: the scale page is open on the two display rows
do
  -- id, the name shown, and the semitones above the root.
  local SCALES = {
    { id = "major", label = "Major", 0, 2, 4, 5, 7, 9, 11 },
    { id = "minor", label = "Minor", 0, 2, 3, 5, 7, 8, 10 },
    { id = "dorian", label = "Dorian", 0, 2, 3, 5, 7, 9, 10 },
    { id = "phrygian", label = "Phrygian", 0, 1, 3, 5, 7, 8, 10 },
    { id = "lydian", label = "Lydian", 0, 2, 4, 6, 7, 9, 11 },
    { id = "mixolydian", label = "Mixolydian", 0, 2, 4, 5, 7, 9, 10 },
    { id = "locrian", label = "Locrian", 0, 1, 3, 5, 6, 8, 10 },
    { id = "harmonicminor", label = "Harmonic Minor", 0, 2, 3, 5, 7, 8, 11 },
    { id = "melodicminor", label = "Melodic Minor", 0, 2, 3, 5, 7, 9, 11 },
    { id = "majorpentatonic", label = "Major Pentatonic", 0, 2, 4, 7, 9 },
    { id = "minorpentatonic", label = "Minor Pentatonic", 0, 3, 5, 7, 10 },
    { id = "blues", label = "Blues", 0, 3, 5, 6, 7, 10 },
    { id = "wholetone", label = "Whole Tone", 0, 2, 4, 6, 8, 10 },
    { id = "diminished", label = "Diminished", 0, 2, 3, 5, 6, 8, 9, 11 },
    { id = "halfwhole", label = "Half-Whole Dim.", 0, 1, 3, 4, 6, 7, 9, 10 },
    { id = "phrygiandominant", label = "Phrygian Dominant", 0, 1, 4, 5, 7, 8, 10 },
    { id = "lydiandominant", label = "Lydian Dominant", 0, 2, 4, 6, 7, 9, 10 },
    { id = "altered", label = "Altered", 0, 1, 3, 4, 6, 8, 10 },
    { id = "hungarianminor", label = "Hungarian Minor", 0, 2, 3, 6, 7, 8, 11 },
    { id = "doubleharmonic", label = "Double Harmonic", 0, 1, 4, 5, 7, 8, 11 },
    { id = "hirajoshi", label = "Hirajoshi", 0, 2, 3, 7, 8 },
    { id = "insen", label = "In-Sen", 0, 1, 5, 7, 10 },
    { id = "spanish", label = "Spanish 8-Tone", 0, 1, 3, 4, 5, 6, 8, 10 },
    { id = "chromatic", label = "Chromatic", 0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11 },
  };
  local ROOT_NAMES = { [0] = "C", "Db", "D", "Eb", "E", "F", "Gb", "G", "Ab", "A", "Bb", "B" };
  local ROOT_BY_NAME = { ["c#"] = 1, ["d#"] = 3, ["f#"] = 6, ["g#"] = 8, ["a#"] = 10 };
  for number = 0, 11 do ROOT_BY_NAME[ROOT_NAMES[number]:lower()] = number; end
  local LAYOUTS = { "inkey", "chromatic", "piano" };
  local LAYOUT_LABEL = { inkey = "in key", chromatic = "chromatic", piano = "piano" };
  local ROWS = { "fourths", "thirds", "sequential" };
  -- Rows apart: in semitones for the chromatic layout, in scale steps for the others.
  local ROW_STEP = { chromatic = { fourths = 5, thirds = 4, sequential = 8 },
                     scale = { fourths = 3, thirds = 2, sequential = 8 } };
  -- Piano: semitones above C for each column of a white-key row and of a black-key row.
  local PIANO_WHITE = { [0] = 0, 2, 4, 5, 7, 9, 11, 12 };
  local PIANO_BLACK = { [1] = 1, [2] = 3, [4] = 6, [5] = 8, [6] = 10 };
  -- The lowest note may be this far below and above C1: one step below the first root that is
  -- in range, where part of the bottom row is then silent, up to three octaves above C1.
  local BASE_MIN, BASE_MAX = POOL_LOW - 11, POOL_LOW + 35;
  -- The scale page's root buttons, left to right, in fifths as on a Push with Live.
  keys.BUTTONS = { upper = { 0, 7, 2, 9, 4, 11 }, lower = { 5, 10, 3, 8, 1, 6 } };
  keys.HELP = { root = "C, Db, D, Eb, E, F, Gb, G, Ab, A, Bb or B", scale = "a scale's name, such as dorian",
                layout = table.concat(LAYOUTS, ", "), rows = table.concat(ROWS, ", ") };

  local function indexOf(list, value)
    for i, v in ipairs(list) do if v == value then return i; end end
    return nil;
  end

  -- The note of the bottom-left pad. The piano layout doesn't move with the root.
  function keys.base()
    return POOL_LOW + 12 * keys.octave + (keys.layout == "piano" and 0 or keys.root);
  end
  function keys.canShift(delta)
    local base = keys.base() + 12 * delta;
    return base >= BASE_MIN and base <= BASE_MAX;
  end
  -- After a change of root or layout: bring the octave back to where the layout is allowed.
  function keys.clamp()
    while keys.base() < BASE_MIN do keys.octave = keys.octave + 1; end
    while keys.base() > BASE_MAX do keys.octave = keys.octave - 1; end
  end

  -- The note `steps` scale steps above the bottom-left pad.
  local function scaleNote(steps)
    local scale = SCALES[keys.scale];
    return keys.base() + 12 * (steps // #scale) + scale[steps % #scale + 1];
  end

  -- The note pad i plays (i = 0 at the bottom left, counting along the rows). nil if the pad
  -- has no note, or its note is outside what the MPC's virtual pads can play.
  function keys.note(i)
    local col, row = i % cols, i // cols;
    local note;
    if keys.layout == "piano" then
      local offset = (row % 2 == 0 and PIANO_WHITE or PIANO_BLACK)[col];
      if not offset then return nil; end
      note = keys.base() + 12 * (row // 2) + offset;
    elseif keys.layout == "chromatic" then
      note = keys.base() + col + row * ROW_STEP.chromatic[keys.rows];
    else
      note = scaleNote(col + row * ROW_STEP.scale[keys.rows]);
    end
    if note < POOL_LOW or note > POOL_HIGH then return nil; end
    return note;
  end

  -- Pad i's light: the root in the current track's colour, the scale's other notes white, the
  -- rest dark (in the piano layout dim, so that the keyboard can still be seen). A track that
  -- is white itself, or has no colour, leaves white for the root and dim for the scale.
  function keys.colour(i)
    local note = keys.note(i);
    if not note then return C.off; end
    local ok, argb = pcall(function() return mpc.tracks.currentTrack.Colour.value; end);
    local rootColour = ok and paletteIndex(argb) or C.white;
    local plain = rootColour == C.white or rootColour == colourIndex[0xFFFFFF];
    local interval = (note - keys.root) % 12;
    if interval == 0 then return plain and C.white or rootColour; end
    if indexOf(SCALES[keys.scale], interval) then return plain and C.grey or C.white; end
    return (keys.layout == "piano" and not plain) and C.grey or C.off;
  end

  -- "D Dorian, in key, thirds": for the journal and the MPC's screen.
  function keys.label()
    local text = ROOT_NAMES[keys.root] .. " " .. SCALES[keys.scale].label .. ", " .. LAYOUT_LABEL[keys.layout];
    if keys.layout ~= "piano" and keys.rows ~= "fourths" then text = text .. ", " .. keys.rows; end
    return text;
  end
  -- The name of a note, as "D1" (C1 = 36).
  function keys.noteName(note) return ROOT_NAMES[note % 12] .. (note // 12 - 2); end

  -- Set one of root, scale, layout or rows from a settings value. False if it isn't one.
  function keys.set(what, value)
    if type(value) == "string" then value = value:lower(); end
    if what == "root" then
      local number = ROOT_BY_NAME[value] or (math.type(value) == "integer" and value >= 0 and value <= 11 and value);
      if not number then return false; end
      keys.root = number;
    elseif what == "scale" then
      local found;
      for i, scale in ipairs(SCALES) do if scale.id == value then found = i; end end
      if not found then return false; end
      keys.scale = found;
    elseif what == "layout" then
      if not indexOf(LAYOUTS, value) then return false; end
      keys.layout = value;
    elseif what == "rows" then
      if not indexOf(ROWS, value) then return false; end
      keys.rows = value;
    else
      return false;
    end
    keys.clamp();
    return true;
  end
  -- A setting as it is written in settings.txt.
  function keys.saved(what)
    if what == "root" then return ROOT_NAMES[keys.root]; end
    if what == "scale" then return SCALES[keys.scale].id; end
    return keys[what];
  end
  function keys.reset()
    keys.root, keys.scale, keys.layout, keys.rows, keys.octave = 0, 1, "chromatic", "fourths", 0;
  end

  -- Steps for the scale page's buttons: the next layout, the next row spacing, a scale `delta`
  -- along the list (which goes round).
  function keys.nextLayout() keys.layout = LAYOUTS[indexOf(LAYOUTS, keys.layout) % #LAYOUTS + 1]; end
  function keys.nextRows() keys.rows = ROWS[indexOf(ROWS, keys.rows) % #ROWS + 1]; end
  function keys.stepScale(delta) keys.scale = (keys.scale - 1 + delta) % #SCALES + 1; end

  -- For the display: the scale's name, its notes as semitones above the root, and the names of
  -- the scales before and after it in the list.
  function keys.scaleInfo()
    local scale = SCALES[keys.scale];
    return scale.label, table.concat(scale, ","),
           SCALES[(keys.scale - 2) % #SCALES + 1].label, SCALES[keys.scale % #SCALES + 1].label;
  end

  -- Whether the helper's keyboard is there to play the keys. While it listens to the Push, the
  -- helper writes the time into a file in the MPC's memory-only /tmp every two seconds, as Lua,
  -- because loadfile is the one way a script can read a file. The time is timer.Now()'s: the
  -- low 32 bits of the milliseconds since 1970.
  local KEYBOARD_FILE, KEYBOARD_FRESH_MS = "/tmp/push2-keys.lua", 6000;
  keys.KEYBOARD_CHECK_MS = 3000;
  function keys.clock()
    local ok, now = pcall(function() return math.tointeger(push2.timer.Now()); end);
    return ok and now or nil;
  end
  function keys.keyboard()
    local ok, chunk = pcall(loadfile, KEYBOARD_FILE, "t", {});
    if not ok or type(chunk) ~= "function" then return false; end
    local read, stamp = pcall(chunk);
    stamp = read and math.tointeger(stamp) or nil;
    local now = keys.clock();
    if not (stamp and now) then return false; end
    return (now - stamp) & 0xFFFFFFFF < KEYBOARD_FRESH_MS;
  end
end

local function refreshPads()
  if padMode == "keys" then
    for i = 0, PADS - 1 do padLed(PAD_BASE + i, keys.colour(i)); end
  elseif padMode == "drum" then
    for note = PAD_BASE, PAD_BASE + PADS - 1 do
      if not drumNoteSet[note] then padLed(note, C.off); end
    end
    for i = 0, DRUM_PADS - 1 do updateDrumPad(i); end
  else
    for col = 0, cols - 1 do
      for row = 0, rows - 1 do updatePad(col, row); end
    end
  end
end

-- The window column of the MPC's current track, or nil when it is outside the window or isn't a
-- normal track. currentTrack.Index counts normal tracks first, then master tracks.
local function currentTrackColumn()
  local ok, col = try("currentTrack.Index", function()
    local index = mpc.tracks.currentTrack.Index.value;
    if index >= mpc.tracks.normalTracks.Count.value then return nil; end
    return aperture().ToLocalColumn(index);
  end);
  if ok and col and col >= 0 then return col; end
  return nil;
end

-- Any clip in window column `col` playing, recording or queued (so it can be stopped)?
local function columnActive(col)
  for row = 0, rows - 1 do
    local s = clip(col, row).State.value;
    if s and s >= S.WillPlay then return true; end
  end
  return false;
end

-- Lower display row: one button per window track.
--   Shift held  record arm: armed red, others dim red
--   select      the track's colour, dim; the current track white
--   mute        muted orange, others dim orange
--   solo        soloed blue, others dim blue
--   stop        tracks with a playing or queued clip red, others grey
-- A column past the last track is dark.
local function trackButtonColour(col, current)
  local _, t = windowTrack(col);
  if not t then return C.off; end
  if shiftHeld then return trackFlag(t, "RecArm") and C.red or C.redDim; end
  if trackMode == "mute" then return trackFlag(t, "Mute") and C.orange or C.orangeDim; end
  if trackMode == "solo" then return trackFlag(t, "Solo") and C.blue or C.blueDim; end
  if trackMode == "stop" then return columnActive(col) and C.red or C.grey; end
  if col == current then return C.white; end
  local ok, argb = pcall(function() return t.Colour.value; end);
  return ok and paletteIndex(argb, true) or C.grey;
end

-- A scale-page button's light (row "upper" or "lower", col 0-7): the chosen root bright, every
-- other button that does something dim. The lower button 7 (rows) does nothing for the piano.
local function scaleButtonColour(row, col)
  local root = keys.BUTTONS[row][col + 1];
  if root then return root == keys.root and C.white or C.grey; end
  if row == "lower" and col == 6 and keys.layout == "piano" then return C.off; end
  return C.grey;
end

local function updateTrackButtons()
  markDisplay("tracks");
  if actions.menu then             -- a menu takes both rows; its choices are on the upper one
    for col = 0, cols - 1 do buttonLed(CC.lower + col, C.off); end
    return;
  end
  if keys.page then
    for col = 0, cols - 1 do buttonLed(CC.lower + col, scaleButtonColour("lower", col)); end
    return;
  end
  local current = currentTrackColumn();
  for col = 0, cols - 1 do buttonLed(CC.lower + col, trackButtonColour(col, current)); end
end

-- Scene button LED. sceneProperties[row].State uses the clip-state enum and covers the whole
-- scene, including tracks outside the window. Row 0 is the top button, CC 43.
local function sceneCC(row) return CC.scene + rows - 1 - row; end
local function updateSceneButton(row)
  local ok, s = try("sceneProperties.State", function() return aperture().sceneProperties[row].State.value; end);
  if ok and s == S.Playing then buttonLed(sceneCC(row), C.play);
  elseif ok and (s == S.WillPlay or s == S.WillStopPlaying) then buttonLed(sceneCC(row), C.play, A.blink8th, C.off);
  else buttonLed(sceneCC(row), C.grey); end
end

local function updateSceneButtons()
  for row = 0, rows - 1 do updateSceneButton(row); end
end

-- Upper display row: the encoder target, the active one bright (the eighth button has no
-- target). With the scale page open, its buttons.
local function updateEncoderButtons()
  markDisplay("status");
  if actions.menu then
    for col = 0, cols - 1 do buttonLed(CC.upper + col, actions.menu.items[col + 1] and C.grey or C.off); end
    return;
  end
  if keys.page then
    for col = 0, cols - 1 do buttonLed(CC.upper + col, scaleButtonColour("upper", col)); end
    return;
  end
  for i = 0, 6 do
    buttonLed(CC.upper + i, ENCODER_MODES[i] == encoderMode and C.white or C.grey);
  end
  buttonLed(CC.upper + 7, C.off);
end

local function updateModeButtons()
  markDisplay("status");
  buttonLed(CC.mute, trackMode == "mute" and C.orange or C.orangeDim);
  buttonLed(CC.solo, trackMode == "solo" and C.blue or C.blueDim);
  buttonLed(CC.stopClip, trackMode == "stop" and C.red or C.redDim);
  buttonLed(CC.session, padMode == "clip" and C.white or C.grey);
  buttonLed(CC.note, padMode ~= "clip" and C.white or C.grey);
  buttonLed(CC.layout, padMode ~= "clip" and C.grey or C.off);
  buttonLed(CC.scale, keys.page and C.white or C.grey);
end

-- Transport and global buttons follow the MPC.
local function read(label, fn)
  local ok, v = try(label, fn);
  if ok then return v; end
  return nil;
end

local function updatePlay()
  markDisplay("status");
  buttonLed(CC.play, truthy(read("Playing", function() return mpc.sequencer.Playing.value; end)) and C.green or C.grey);
end

-- RecordState / OverdubState: 0 off, 1 primed, 2 running.
local function updateRecord()
  markDisplay("status");
  local rec = read("RecordState", function() return mpc.sequencer.RecordState.value; end) or 0;
  local dub = read("OverdubState", function() return mpc.sequencer.OverdubState.value; end) or 0;
  if rec == 2 then buttonLed(CC.record, C.red);
  elseif rec == 1 then buttonLed(CC.record, C.red, A.blink8th, C.redDim);
  elseif dub == 2 then buttonLed(CC.record, C.orange);
  elseif dub == 1 then buttonLed(CC.record, C.orange, A.blink8th, C.orangeDim);
  else buttonLed(CC.record, C.redDim); end
end

local function updateMetronome()
  buttonLed(CC.metronome, truthy(read("MetronomeEnabled", function() return mpc.sequencer.MetronomeEnabled.value; end)) and C.white or C.grey);
end
local function updateQuantize()
  buttonLed(CC.quantize, truthy(read("quantiser.Enabled", function() return mpc.sequencer.quantiser.Enabled.value; end)) and C.white or C.grey);
end
local function updateLoop()
  buttonLed(CC.doubleLoop, truthy(read("Loop", function() return mpc.sequencer.Loop.value; end)) and C.white or C.grey);
end
-- Global automation: "Read" green, "Write" red, "Off" grey.
local function updateAutomate()
  local mode = read("GlobalAutomationFilterType", function() return mpc.project.GlobalAutomationFilterType.value; end);
  buttonLed(CC.automate, mode == "Write" and C.red or (mode == "Read" and C.green or C.grey));
end

local STATIC_GREY = { CC.tapTempo, CC.undo, CC.shift, CC.select, CC.setup };

-- The arrows, and Page / Octave beside them, are lit only while the window can move that way.
-- If the MPC won't say, they stay lit.
local NAVIGATION = {
  { can = "CanMoveLeft", step = CC.left, window = CC.pageLeft },
  { can = "CanMoveRight", step = CC.right, window = CC.pageRight },
  { can = "CanMoveUp", step = CC.up, window = CC.octaveUp, octave = true },
  { can = "CanMoveDown", step = CC.down, window = CC.octaveDown, octave = true },
};
-- In Note mode the Octave buttons belong to the layout: the pad bank for drum pads (always lit),
-- the octave for keys (lit while there is another octave that way).
local function octaveColour(up)
  if padMode == "drum" then return C.grey; end
  return keys.canShift(up and 1 or -1) and C.grey or C.off;
end
local function updateNavigation()
  markDisplay("status");
  local a = aperture();
  for _, n in ipairs(NAVIGATION) do
    local can = read(n.can, function() return a[n.can].value; end);
    local colour = can == false and C.off or C.grey;
    buttonLed(n.step, colour);
    if n.octave and padMode ~= "clip" then colour = octaveColour(n.window == CC.octaveUp); end
    buttonLed(n.window, colour);
  end
end

local function refreshButtons()
  updateTrackButtons();
  updateSceneButtons();
  updateEncoderButtons();
  updateModeButtons();
  updatePlay(); updateRecord(); updateMetronome(); updateQuantize(); updateLoop(); updateAutomate();
  updateNavigation();
  for _, cc in ipairs(STATIC_GREY) do buttonLed(cc, C.grey); end
  actions.refresh();
end

local function refreshAll()
  refreshPads();
  refreshButtons();
end

-- Forget what the Push is believed to show and send every LED again.
local function repaintAll()
  padCache, ccCache = {}, {};
  refreshAll();
end

-- Write the script's palette entries, then have the Push apply them to its LEDs. A change of
-- theme only changes the fixed ones.
local function sendPalette(fixedOnly)
  local out = push2.midiOut;
  for _, entry in ipairs(fixedPalette()) do out.SendMIDISysex(paletteSysex(entry[1], entry[2], entry[3]), port); end
  if not fixedOnly then
    for i, rgb in ipairs(MPC_COLOURS) do
      local index = COLOUR_BASE + i - 1;
      out.SendMIDISysex(paletteSysex(index, rgb, FULL), port);
      out.SendMIDISysex(paletteSysex(index + DIM_OFFSET, dimmed(rgb), IDLE), port);
    end
    paletteSent = true;
  end
  out.SendMIDISysex(REAPPLY_PALETTE, port);
end

-- Every pad one colour: the start-up flash, and dark at unload.
local function fillPads(colour)
  local out = push2.midiOut;
  for note = PAD_BASE, PAD_BASE + PADS - 1 do out.SendMIDINoteOn(0, note, colour, port); end
  padCache = {};
end

-----------------------------------------------------------------------------------------------
-- Listeners
-----------------------------------------------------------------------------------------------

-- listen("label", function returning the property, callback): failures are logged once, and
-- every property listened to is remembered so that teardown can stop them all.
local listened = {};
local function listen(label, property, fn)
  try(label .. ":listen", function()
    local p = property();
    p:listen(fn, deviceName);
    listened[#listened + 1] = p;
  end);
end
local function clearListeners()
  for _, p in ipairs(listened) do
    try("stopListening", function() p:stopListening(deviceName); end);
  end
  listened = {};
end

-- Mute/Solo/RecArm/Colour listeners on the eight tracks under the window, so the lower row
-- follows changes made on the MPC. Those tracks are global, so these are re-registered whenever
-- the window moves (the clip listeners sit on fixed window-local slots and are not).
local mixerListened = {};
local MIX_KEY = deviceName .. "/mix";
local MIX_PROPERTIES = { "Mute", "Solo", "RecArm", "Colour" };
local function listenMix(label, property, fn)
  try("mix:listen " .. label, function()
    local p = property();
    p:listen(fn, MIX_KEY);
    mixerListened[#mixerListened + 1] = p;
  end);
end
local function tracksShownChanged() markDisplay("tracks"); end
local function valuesShownChanged() markDisplay("values"); end
local function clearMixerListeners()
  for _, p in ipairs(mixerListened) do
    try("mix:stopListening", function() p:stopListening(MIX_KEY); end);
  end
  mixerListened = {};
end
local function registerMixerListeners()
  clearMixerListeners();
  for col = 0, cols - 1 do
    local _, t = windowTrack(col);
    if t then
      for _, name in ipairs(MIX_PROPERTIES) do
        listenMix(name, function() return t[name]; end, updateTrackButtons);
      end
      -- For the display only: the track's name, and the parameter the encoders are on.
      if displayFile then
        listenMix("Name", function() return t.Name; end, tracksShownChanged);
        local shown = ENCODER_PROPERTY[encoderMode];
        if shown then listenMix(shown, function() return t[shown]; end, valuesShownChanged); end
      end
    end
  end
  if displayFile and encoderMode == "qlink" then
    for i = 0, cols - 1 do
      listenMix("qlink.TargetName", function() return mpc.controlSurface.qlinks[i].TargetName; end, valuesShownChanged);
      listenMix("qlink.ValueString", function() return mpc.controlSurface.qlinks[i].ValueString; end, valuesShownChanged);
    end
  end
  markDisplay("tracks");
  markDisplay("values");
end

-- Where the window is, as text ("?" if the MPC won't say).
local function origin()
  local a = aperture();
  local ok, x, y = pcall(function() return a.OriginX.value, a.OriginY.value; end);
  if ok then return tostring(x) .. "," .. tostring(y); end
  return "?";
end

-- The window moved: the eight window tracks changed, so re-bind the mixer listeners, then repaint.
-- Held back while page() is still stepping, and skipped when the window is where it was last
-- time, so that a move of eight (eight notices from the MPC) does this once.
local stepping = false;
local shownOrigin;
local function windowMoved()
  if stepping then return; end
  local now = origin();
  if now ~= "?" and now == shownOrigin then return; end
  shownOrigin = now;
  registerMixerListeners();
  refreshPads();
  updateTrackButtons();
  updateSceneButtons();
  updateNavigation();
end

local setPadMode, noteLayout;   -- defined below

-- The number of tracks changed. This also covers start-up: when OnLoad runs as the MPC software
-- starts, the project isn't loaded yet and the track list reads as empty, so the listeners on
-- the window's tracks can only be bound once the tracks appear.
local function trackCountChanged()
  registerMixerListeners();
  updateTrackButtons();
  updateNavigation();
end

-- The MPC's current track changed: the lower row marks it, and Note mode follows its type.
local function currentTrackChanged()
  if #mixerListened == 0 then registerMixerListeners(); end   -- in case the count gave no notice
  updateTrackButtons();
  if padMode ~= "clip" then
    layoutOverride = nil;
    setPadMode(noteLayout());
  end
  if padMode == "keys" then refreshPads(); end   -- the root pads are in the track's colour
end

local function registerListeners()
  for col = 0, cols - 1 do
    for row = 0, rows - 1 do
      local function changed()
        if padMode == "clip" then updatePad(col, row); end
        if trackMode == "stop" and not shiftHeld then updateTrackButtons(); end
      end
      listen("clip.State", function() return clip(col, row).State; end, changed);
      listen("clip.Colour", function() return clip(col, row).Colour; end, changed);
    end
  end
  for row = 0, rows - 1 do
    listen("sceneProperties.State", function() return aperture().sceneProperties[row].State; end,
           function() updateSceneButton(row); end);
  end
  -- Index and Name both change with the current track (Name is what the stock MPK script uses).
  listen("currentTrack.Index", function() return mpc.tracks.currentTrack.Index; end, currentTrackChanged);
  listen("currentTrack.Name", function() return mpc.tracks.currentTrack.Name; end, currentTrackChanged);
  listen("currentTrack.Colour", function() return mpc.tracks.currentTrack.Colour; end,
         function() if padMode == "keys" then refreshPads(); end end);
  listen("normalTracks.Count", function() return mpc.tracks.normalTracks.Count; end, trackCountChanged);
  listen("OriginX", function() return aperture().OriginX; end, windowMoved);
  listen("OriginY", function() return aperture().OriginY; end, windowMoved);
  for _, n in ipairs(NAVIGATION) do
    listen(n.can, function() return aperture()[n.can]; end, updateNavigation);
  end

  listen("BPM", function() return mpc.project.BPM; end, function() markDisplay("status"); end);
  listen("Playing", function() return mpc.sequencer.Playing; end, updatePlay);
  listen("RecordState", function() return mpc.sequencer.RecordState; end, updateRecord);
  listen("OverdubState", function() return mpc.sequencer.OverdubState; end, updateRecord);
  listen("MetronomeEnabled", function() return mpc.sequencer.MetronomeEnabled; end, updateMetronome);
  listen("quantiser.Enabled", function() return mpc.sequencer.quantiser.Enabled; end, updateQuantize);
  listen("Loop", function() return mpc.sequencer.Loop; end, updateLoop);
  listen("GlobalAutomationFilterType", function() return mpc.project.GlobalAutomationFilterType; end, updateAutomate);
  actions.listen();
end

-----------------------------------------------------------------------------------------------
-- Encoders
-----------------------------------------------------------------------------------------------

-- An encoder sends how far it turned since the last message, as 7-bit two's complement:
-- 1..63 clockwise, 127..65 anticlockwise (127 = one step back).
local function encoderDelta(value)
  if value < 64 then return value; end
  return value - 128;
end

local function clamp01(x) return math.max(0, math.min(1, x)); end

-- A property's value as a knob position, 0..1, and back. MPC track Volume is a LINEAR gain in
-- 0..1 but its on-screen faders use a 'square' law, so a volume is the position squared; pan
-- and sends are the position itself.
local function readPosition(property, isVolume)
  local v = property.value;
  if type(v) ~= "number" then error("value is a " .. type(v)); end
  if isVolume then v = math.sqrt(math.max(0, v)); end
  return clamp01(v);
end
local function writePosition(property, isVolume, position)
  position = clamp01(position);
  property.value = isVolume and position * position or position;
end

-- Move a track parameter by `steps` encoder steps from wherever it is: an encoder has no
-- position of its own, so there is nothing to pick up.
local function nudge(label, track, name, steps)
  try(label, function()
    local property, isVolume = track[name], name == "Volume";
    local position = readPosition(property, isVolume) + steps * (shiftHeld and ENCODER_FINE or ENCODER_STEP);
    writePosition(property, isVolume, position);
  end);
end

local function handleEncoder(i, steps)
  if steps == 0 then return; end
  local name = ENCODER_PROPERTY[encoderMode];
  if not name then return; end      -- Q-Link mode: the encoders are mapped straight to Q-Links
  local _, track = windowTrack(i);
  if track then nudge("encoder " .. name, track, name, steps); end
end

local function handleMasterEncoder(steps)
  if steps == 0 then return; end
  local masters = mpc.tracks.masterTracks;
  if masters and masters[0] then nudge("master Volume", masters[0], "Volume", steps); end
end

-- Tempo: 1 BPM a click, 0.1 with Shift. The value is kept to one decimal.
local function handleTempo(steps)
  if steps == 0 then return; end
  try("BPM", function()
    local bpm = mpc.project.BPM.value + steps * (shiftHeld and 0.1 or 1);
    bpm = math.floor(bpm * 10 + 0.5) / 10;
    mpc.project.BPM.value = math.max(BPM_MIN, math.min(BPM_MAX, bpm));
  end);
end

-- Q-Link mode maps the 8 encoder CCs straight to the MPC's Q-Links ("infinite" CCs: 1-63
-- clockwise, 64-127 anticlockwise, which is what the Push sends). A CC maps to the script OR a
-- Q-Link, never both, so each side removes the other.
local function routeEncoders(toQlink)
  local q = push2.mappings.controlSurface and push2.mappings.controlSurface.qlinks;
  if not q then return; end
  local script = push2.mappings.script;
  for i = 0, cols - 1 do
    local cc = CC.encoder + i;
    if toQlink then
      try("RemoveCCToScript(qlink)", function() script.RemoveCCToScript(0, cc); end);
      try("AddInfiniteCCToQLink", function() q.AddInfiniteCCToQLink(0, cc, i); end);
    else
      try("RemoveInfiniteCCToQLink", function() q.RemoveInfiniteCCToQLink(0, cc); end);
      try("AddCCToScript(qlink)", function() script.AddCCToScript(0, cc); end);
    end
  end
end

local function setQLinkFine(fine)
  try("SetQLinkFineAdjust", function() push2.mappings.controlSurface.qlinks.SetQLinkFineAdjust(fine); end);
end

local function setEncoderMode(mode)
  if not mode or mode == encoderMode then return; end
  if mode == "qlink" then routeEncoders(true); setQLinkFine(shiftHeld);
  elseif encoderMode == "qlink" then setQLinkFine(false); routeEncoders(false); end
  encoderMode = mode;
  if displayFile then registerMixerListeners(); end   -- the display follows another parameter now
  log("encoders: " .. encoderMode);
  feedback("encoders " .. ENCODER_LABEL[encoderMode]);
  updateEncoderButtons();
end

-----------------------------------------------------------------------------------------------
-- Pad modes
-----------------------------------------------------------------------------------------------

local DRUM_KEY = deviceName .. "/drum";
local function registerDrumListeners()
  for i = 0, DRUM_PADS - 1 do
    try("pad.Colour:listen", function()
      mpc.controlSurface.pads[i].Colour:listen(function()
        if padMode == "drum" then updateDrumPad(i); end
      end, DRUM_KEY);
    end);
  end
end
local function clearDrumListeners()
  for i = 0, DRUM_PADS - 1 do
    try("pad.Colour:stopListening", function() mpc.controlSurface.pads[i].Colour:stopListening(DRUM_KEY); end);
  end
end

-- Route the pads for a mode. A note maps to the script OR an MPC pad OR nothing, so each mode
-- undoes the one before it.
--   clip  all 64 pads -> the script
--   drum  the bottom-left 16 -> the MPC's current pad bank; the rest stay on the script (inert)
--   keys  with the helper's keyboard: all 64 stay on the script (inert), and the helper
--         plays them (keys.route is "keyboard"). Without it ("pads"): each pad -> the MPC
--         virtual pad of its note (several pads can share a virtual pad, but a pad plays only
--         one); pads without a note in range stay on the script. Must be undone with the same
--         root, scale, layout, rows and octave.
local function routePads(mode, on)
  local m = push2.mappings;
  if mode == "drum" then
    for i = 0, DRUM_PADS - 1 do
      local note = drumPadNote(i);
      if on then
        try("RemoveNoteToScript(drum)", function() m.script.RemoveNoteToScript(0, note); end);
        try("AddNoteToMpcPad", function() m.pads.AddNoteToMpcPad(0, note, i); end);
      else
        try("RemoveNoteToMpcPad", function() m.pads.RemoveNoteToMpcPad(0, note); end);
        try("AddNoteToScript(drum)", function() m.script.AddNoteToScript(0, note); end);
      end
    end
  elseif mode == "keys" then
    if on then
      keys.route, keys.checked = keys.keyboard() and "keyboard" or "pads", keys.clock() or 0;
      if keys.route ~= keys.routeSaid then
        keys.routeSaid = keys.route;
        log(keys.route == "keyboard" and "keys: played by the helper's keyboard (Push 2 Keys)"
            or "keys: played through the MPC's pads, because the helper's keyboard isn't there; "
               .. "they are right only while the MPC's Pad Perform is Chromatic, Continuous, from C1");
      end
    end
    local route = keys.route;
    if not on then keys.route = nil; end
    markDisplay("status");         -- the helper is told what to play, or to stop
    for i = 0, PADS - 1 do
      local pad, note = PAD_BASE + i, keys.note(i);
      if note and route == "pads" then
        if on then
          try("RemoveNoteToScript(keys)", function() m.script.RemoveNoteToScript(0, pad); end);
          -- If the MPC refuses, take the pad back: unmapped, it would sound its own fixed note.
          if not try("AddNoteToVirtualPad", function() m.pads.AddNoteToVirtualPad(0, pad, note - POOL_LOW); end) then
            pcall(function() m.script.AddNoteToScript(0, pad); end);
          end
        else
          try("RemoveNoteToVirtualPad", function() m.pads.RemoveNoteToVirtualPad(0, pad); end);
          try("AddNoteToScript(keys)", function() m.script.AddNoteToScript(0, pad); end);
        end
      end
    end
  end
end

-- Leave the current pad mode's routing without painting or reporting (used by teardown too).
local function leavePadMode()
  if padMode == "drum" then clearDrumListeners(); end
  routePads(padMode, false);
  padMode = "clip";
end

local function padModeLabel(mode)
  if mode == "keys" then return keys.label(); end
  return ({ clip = "clips", drum = "drum pads" })[mode];
end
setPadMode = function(mode)
  if mode == padMode then return; end
  leavePadMode();
  routePads(mode, true);
  padMode = mode;
  actions.padModeChanged();      -- Delete is the script's in Session, the MPC's Erase in Note mode
  if mode == "drum" then registerDrumListeners(); end
  log("pad mode: " .. mode);
  feedback(padModeLabel(mode));
  refreshPads();
  updateModeButtons();
  updateNavigation();
end

-- The Note-mode layout for the MPC's current track: drum pads for a pad-based track (Drum, and
-- Clip programs), keys for everything else. The Layout button's choice wins until the current
-- track changes.
noteLayout = function()
  if layoutOverride then return layoutOverride; end
  local kind = read("currentTrack.Type", function() return mpc.tracks.currentTrack.Type.value; end);
  kind = type(kind) == "string" and kind:lower() or "";
  if kind:find("drum", 1, true) or kind == "clip" then return "drum"; end
  return "keys";
end

-----------------------------------------------------------------------------------------------
-- Actions
-----------------------------------------------------------------------------------------------

-- Move the window: by one, or by up to a whole window. A whole window is made of single steps,
-- which the MPC ignores at the edge of the matrix, so it stops there. (Buttons calling the MPC's
-- own BankLeft/Right/Up/Down were reported to do nothing on the MPC XL, 2026-12-09, with no
-- error logged.)
local MOVE = { left = "MoveLeft", right = "MoveRight", up = "MoveUp", down = "MoveDown" };
local function page(dir, whole)
  local a = aperture();
  local steps = 1;
  if whole then steps = (dir == "left" or dir == "right") and cols or rows; end
  local from = origin();
  stepping = true;
  try("move " .. dir, function()
    for _ = 1, steps do a[MOVE[dir]](1); end
  end);
  stepping = false;
  if whole then log("window " .. dir .. ": " .. from .. " -> " .. origin()); end
  windowMoved();
end

-- Change what the keys play: `change` alters root, scale, layout, rows or octave. The pads are
-- unmapped by the old table and mapped by the new one. `what` names the setting, if it is one
-- that is kept: the display helper is asked to save it, as a theme is.
function keys.apply(change, what)
  local mapped = padMode == "keys";
  if mapped then routePads("keys", false); end
  change();
  keys.clamp();
  if mapped then
    routePads("keys", true);
    refreshPads();
  end
  updateNavigation();
  if keys.page then updateTrackButtons(); updateEncoderButtons(); end
  log("keys: " .. keys.label() .. ", from " .. keys.noteName(keys.base()));
  if what then log("@display save " .. what .. "=" .. keys.saved(what)); end
  feedback(what and keys.label() or ("keys from " .. keys.noteName(keys.base())));
end

-- A pad was pressed while the helper's keyboard plays the keys. Now and then, see that the
-- keyboard is still there: if the helper has stopped, the pads go to the MPC's pads instead,
-- which is better than silence.
function keys.pressed()
  if keys.route ~= "keyboard" then return; end
  local now = keys.clock() or 0;
  if (now - keys.checked) & 0xFFFFFFFF < keys.KEYBOARD_CHECK_MS then return; end
  keys.checked = now;
  if keys.keyboard() then return; end
  routePads("keys", false);
  routePads("keys", true);
end

-- Octave up or down, where the layout can go.
function keys.shift(delta)
  if not keys.canShift(delta) then return; end
  keys.apply(function() keys.octave = keys.octave + delta; end);
end

-- Open or close the scale page: the two display rows become its buttons.
function keys.setPage(open)
  keys.page = open;
  log("scale page: " .. (open and "open" or "closed"));
  if open then feedback(keys.label()); end
  updateModeButtons();
  updateTrackButtons();
  updateEncoderButtons();
end

-- A press on the scale page: row "upper" or "lower", col 0-7.
function keys.press(row, col)
  local root = keys.BUTTONS[row][col + 1];
  if root then
    if root ~= keys.root then keys.apply(function() keys.root = root; end, "root"); end
  elseif col == 6 and row == "upper" then
    keys.apply(keys.nextLayout, "layout");
  elseif col == 6 then
    if keys.layout ~= "piano" then keys.apply(keys.nextRows, "rows"); end
  else
    keys.apply(function() keys.stepScale(row == "upper" and -1 or 1); end, "scale");
  end
end

-- Drum layout: step the MPC's pad bank (0 = bank A), which the 4x4 plays.
local function changeBank(delta)
  try("CurrentBank", function()
    local bank = mpc.controlSurface.pads.CurrentBank;
    local from = bank.value;
    local to = math.max(0, from + delta);
    if to ~= from then bank.value = to; end
    local now = bank.value;
    log("pad bank: " .. tostring(from) .. " -> " .. tostring(now));
    local n = math.tointeger(now);
    if n and n >= 0 and n < 26 then feedback("pad bank " .. string.char(65 + n)); end
  end);
end

local function handlePad(note)
  if padMode == "keys" then keys.pressed(); return; end   -- the helper's keyboard plays it, not the script
  if padMode ~= "clip" then return; end   -- drum pads: a pad that still reaches the script is inert
  local col, row = padPosition(note);
  if actions.held then actions.deleteClip(col, row); return; end   -- Delete + pad: not a launch
  local a = aperture();
  a.SelectClip(col, row);          -- always, as the stock MPK script does, so edit views follow
  if not selectHeld then a.TriggerClip(col, row); end
end

-- A lower-row press: Shift = record arm, otherwise the active track mode.
local function handleTrackButton(col)
  local _, t = windowTrack(col);
  if shiftHeld then
    if t then try("SetRecArm", function() t.SetRecArm(not trackFlag(t, "RecArm")); end); end
  elseif trackMode == "select" then
    if t then aperture().SelectTrack(col); end
  elseif trackMode == "stop" then
    try("StopClipsOnTrack", function() aperture().StopClipsOnTrack(col); end);
  elseif t and trackMode == "mute" then
    try("SetMute", function() t.SetMute(not trackFlag(t, "Mute")); end);
  elseif t and trackMode == "solo" then
    try("SetSolo", function() t.SetSolo(not trackFlag(t, "Solo")); end);
  end
  updateTrackButtons();
end

-- Mute / Solo / Stop Clip choose what the lower row does; pressing the active one again goes
-- back to select.
local TRACK_MODE_LABEL = { select = "select", mute = "mute", solo = "solo", stop = "stop clips" };
local function toggleTrackMode(mode)
  trackMode = (trackMode == mode) and "select" or mode;
  log("track buttons: " .. trackMode);
  feedback("track buttons " .. TRACK_MODE_LABEL[trackMode]);
  updateModeButtons();
  updateTrackButtons();
end

local function setShift(held)
  if held == shiftHeld then return; end
  shiftHeld = held;
  if encoderMode == "qlink" then setQLinkFine(held); end
  updateTrackButtons();          -- the lower row shows record arm while Shift is held
end

local function toggle(label, property)
  try(label, function()
    local p = property();
    p.value = not truthy(p.value);
  end);
end

-----------------------------------------------------------------------------------------------
-- Settings and themes
-----------------------------------------------------------------------------------------------

-- (In a block of its own, as the Display section is: a Lua function can hold 200 local variables,
-- and this file is one function. Only these names are used outside.)
local loadSettings, stepTheme, scriptFolder;
do
  -- The folder the MPC loaded this script from, with its trailing slash; the installer's folder if
  -- the MPC doesn't say.
  function scriptFolder()
    local ok, source = pcall(function() return debug.getinfo(1, "S").source; end);
    local folder = ok and type(source) == "string" and source:match("^@(.*/)[^/]*$");
    return folder or "/nvme/MPC Documents/Devices/Push 2/";
  end

  local SETTINGS_NAME = "settings.txt";
  local PLAY_NAMED = { white = 0xFFFFFF, green = 0x00FF00 };
  local PLAY_HELP = 'white, green, clip, theme or "RRGGBB"';

  -- A playColour value as playSetting holds it, or nil if it isn't one.
  local function parsePlayColour(value)
    if type(value) ~= "string" then return nil; end
    local word = value:lower();
    if word == "theme" or word == "clip" then return word; end
    if PLAY_NAMED[word] then return PLAY_NAMED[word]; end
    local hex = value:match("^#?(%x%x%x%x%x%x)$");
    return hex and tonumber(hex, 16) or nil;
  end

  local function themeList()
    local ids = {};
    for i, t in ipairs(THEMES) do ids[i] = t.id; end
    return table.concat(ids, ", ");
  end

  -- Read settings.txt from the script's folder (the installer and the display helper write it; it
  -- can be edited by hand). It holds lines like
  --     theme = neon
  --     playColour = "FF8800"
  -- The MPC gives scripts no way to read a file except loadfile, so the file is read as Lua, in an
  -- environment of its own: it can't reach the MPC or this script, and a bare word stands for
  -- itself, so a name needs no quotes (a colour does when it starts with a digit). No file, a
  -- file that doesn't parse or a value that isn't known leave the default for that setting. Each
  -- distinct outcome is logged once.
  local settingsReported;
  function loadSettings()
    theme, playSetting = THEMES[1], "theme";
    keys.reset();
    local notes = {};
    local settings = setmetatable({}, { __index = function(_, name) return name; end });
    -- loadfile returns the file as a function, or nil and a message (no file, or not valid Lua).
    local ok, chunk, err = pcall(loadfile, scriptFolder() .. SETTINGS_NAME, "t", settings);
    if not ok then
      notes[1] = "can't read " .. SETTINGS_NAME .. ": " .. tostring(chunk);
    elseif not chunk then
      if tostring(err):find("cannot open", 1, true) then notes[1] = "no " .. SETTINGS_NAME;
      else notes[1] = SETTINGS_NAME .. " not understood: " .. tostring(err); end
    else
      local ran, runError = pcall(chunk);
      if not ran then
        notes[1] = SETTINGS_NAME .. " not understood: " .. tostring(runError);
      else
        local wanted = rawget(settings, "theme");
        if wanted ~= nil then
          local i = type(wanted) == "string" and themeIndex[wanted:lower()];
          if i then theme = THEMES[i]; else notes[#notes + 1] = "theme must be one of " .. themeList(); end
        end
        local play = rawget(settings, "playColour");
        if play == nil then play = rawget(settings, "playColor"); end
        if play ~= nil then
          local parsed = parsePlayColour(play);
          if parsed then playSetting = parsed; else notes[#notes + 1] = "playColour must be " .. PLAY_HELP; end
        end
        for _, what in ipairs({ "root", "scale", "layout", "rows" }) do
          local value = rawget(settings, what);
          if value ~= nil and not keys.set(what, value) then
            notes[#notes + 1] = what .. " must be " .. keys.HELP[what];
          end
        end
      end
    end
    resolveColours();
    local play = type(playSetting) == "number" and string.format("%06X", playSetting) or playSetting;
    local line = "settings: theme " .. theme.id .. ", play colour " .. play .. ", keys " .. keys.label() ..
                 (#notes > 0 and (" (" .. table.concat(notes, "; ") .. ")") or "");
    if line ~= settingsReported then settingsReported = line; log(line); end
  end

  -- Setup steps through the themes. The lights change at once (only the fixed palette entries
  -- differ) and the display follows through its state. The script can't write settings.txt, so
  -- it asks the display helper to: without the helper the choice lasts until the Push is
  -- plugged in again.
  function stepTheme(delta)
    theme = THEMES[(themeIndex[theme.id] - 1 + delta) % #THEMES + 1];
    resolveColours();
    sendPalette(true);
    repaintAll();
    markDisplay("status");
    log("theme: " .. theme.id);
    log("@display save theme=" .. theme.id);
    feedback("theme " .. theme.label);
  end
end

-- What a button press does (CC -> function). Releases are ignored, except Shift, Select,
-- Delete and the keys that hold one of the MPC's buttons. The MPC keys add theirs below.
local PRESS = {
  [CC.setup] = function() stepTheme(shiftHeld and -1 or 1); end,
  [CC.scale] = function() actions.setMenu(nil); keys.setPage(not keys.page); end,
  [CC.play] = function()
    try("play", function()
      if shiftHeld then mpc.sequencer.TogglePlayStart(); else mpc.sequencer.TogglePlay(); end
    end);
  end,
  [CC.record] = function()
    try("record", function()
      if shiftHeld then mpc.sequencer.Overdub(); else mpc.sequencer.Record(); end
    end);
  end,
  [CC.metronome] = function() toggle("metronome", function() return mpc.sequencer.MetronomeEnabled; end); end,
  [CC.quantize] = function() toggle("quantize", function() return mpc.sequencer.quantiser.Enabled; end); end,
  [CC.doubleLoop] = function() toggle("loop", function() return mpc.sequencer.Loop; end); end,
  [CC.automate] = function()
    try("automation", function() mpc.project.AdvanceGlobalAutomationFilterType(); end);
  end,
  [CC.undo] = function()
    try("undo", function()
      if shiftHeld then mpc.commandManager.Redo(); else mpc.commandManager.Undo(); end
    end);
  end,
  [CC.left] = function() page("left"); end,
  [CC.right] = function() page("right"); end,
  [CC.up] = function() page("up"); end,
  [CC.down] = function() page("down"); end,
  [CC.pageLeft] = function() page("left", true); end,
  [CC.pageRight] = function() page("right", true); end,
  [CC.octaveUp] = function()
    if padMode == "clip" then page("up", true);
    elseif padMode == "drum" then changeBank(1);
    elseif padMode == "keys" then keys.shift(1); end
  end,
  [CC.octaveDown] = function()
    if padMode == "clip" then page("down", true);
    elseif padMode == "drum" then changeBank(-1);
    elseif padMode == "keys" then keys.shift(-1); end
  end,
  [CC.mute] = function() toggleTrackMode("mute"); end,
  [CC.solo] = function() toggleTrackMode("solo"); end,
  [CC.stopClip] = function()
    if shiftHeld then try("StopAllClips", function() mpc.clipMatrix.StopAllClips(); end);
    else toggleTrackMode("stop"); end
  end,
  [CC.session] = function() layoutOverride = nil; setPadMode("clip"); end,
  [CC.note] = function() layoutOverride = nil; setPadMode(noteLayout()); end,
  [CC.layout] = function()
    if padMode == "clip" then return; end
    layoutOverride = LAYOUT_NEXT[padMode];
    setPadMode(layoutOverride);
  end,
};

-----------------------------------------------------------------------------------------------
-- MPC keys: keys that stand for something of the MPC's (a screen, a clip, a track, a button)
-----------------------------------------------------------------------------------------------

-- What these keys call is named in the MPC program's own help text, but Akai's scripts don't use
-- it and an MPC OS may not offer all of it. So everything is looked for each time the Push is
-- found: a key whose function is there is lit, a key without one stays dark, and the journal
-- says which ("push2: buttons: ...").
-- (A function of its own, run once, and everything it makes a field of `actions`: to Lua the
-- rest of this file is one function, which may have 200 local variables, and this section has
-- some thirty. Lua 5.4, which the MPC runs, counts them more strictly than Lua 5.5 does.)
local function defineActions()
  local said = {};      -- what was last logged under each heading, so a replug logs nothing new
  local function note(heading, text)
    if said[heading] ~= text then said[heading] = text; log("buttons: " .. heading .. " " .. text); end
  end

  -- mpc.a.b.c, or nil where a step is missing or raises.
  local function lookup(...)
    local names = { ... };
    local ok, value = pcall(function()
      local v = mpc;
      for _, name in ipairs(names) do
        v = v[name];
        if v == nil then return nil; end
      end
      return v;
    end);
    if ok then return value; end
    return nil;
  end
  local function fn(...)
    local f = lookup(...);
    return type(f) == "function" and f or nil;
  end

  -- The MPC's screens. RequestModeChange takes the MPC's own name for a screen, which is also
  -- what CurrentMode reads ("Main Mode"). The MPC gives a script no list of the names, so each
  -- screen has the names it might go by, likeliest first: a press asks for each in turn until
  -- the MPC shows it, and the name that worked is the only one asked for from then on.
  -- (MPC XL, OS 3.10.1: "Browser", "Main Mode", "Track Mixer" and "Track Edit" were taken;
  -- "Channel Mixer" was not.)
  local MODES = {
    browser = { "Browser" },
    mixer = { "Track Mixer", "Channel Mixer", "Mixer" },
    padMixer = { "Pad Mixer", "PadMixer" },
    matrix = { "Clip Matrix", "Matrix", "ClipMatrix" },
    grid = { "Grid View", "Grid" },
    trackEdit = { "Track Edit", "Program Edit" },
    main = { "Main Mode" },
  };
  local modeNames = {};   -- "mixer" -> the name the MPC was seen to show for it
  local function plain(s) return (tostring(s):lower():gsub("[^%w]", "")); end
  -- The name of the screen the MPC shows now, or nil if it doesn't say.
  local function currentMode()
    local ok, v = pcall(function() return mpc.engineMode.CurrentMode.value; end);
    if ok and v ~= nil then return tostring(v); end
    return nil;
  end
  -- Is `current` (a name from the MPC) this screen? If so, that is its name from now on.
  local function isMode(mode, current)
    if current == nil then return false; end
    for _, candidate in ipairs(MODES[mode]) do
      if plain(candidate) == plain(current) then modeNames[mode] = current; return true; end
    end
    return false;
  end
  local function showMode(mode, keyName)
    local request = fn("engineMode", "RequestModeChange");
    if not request then return; end
    for _, candidate in ipairs(modeNames[mode] and { modeNames[mode] } or MODES[mode]) do
      local ok, err = pcall(request, candidate);
      local now = currentMode();
      note(keyName .. ': asked for "' .. candidate .. '":',
           (ok and "" or "raised " .. tostring(err) .. "; ") .. "the MPC shows " .. tostring(now));
      if ok and isMode(mode, now) then return; end
    end
  end
  local function modeKey(cc, name, mode, shiftMode)
    return {
      cc = cc, name = name,
      ready = function() return fn("engineMode", "RequestModeChange") ~= nil; end,
      press = function()
        actions.setMenu(nil);            -- a menu belongs to the screen it was opened on
        showMode((shiftHeld and shiftMode) or mode, name);
      end,
      lit = function(current)
        return isMode(mode, current) or (shiftMode ~= nil and isMode(shiftMode, current));
      end,
    };
  end

  -- The clip slot selected on the MPC (matrix column and row), or nil.
  local function selectedSlot()
    local col, row = mpc.clipMatrix.GetSelectedClipColumn(), mpc.clipMatrix.GetSelectedClipRow();
    if type(col) ~= "number" or type(row) ~= "number" or col < 0 or row < 0 then return nil; end
    return col, row;
  end
  local function hasClip(col, row) return truthy(mpc.clipMatrix.HasClip(col, row)); end
  local function slotFunctions()
    return fn("clipMatrix", "GetSelectedClipColumn") and fn("clipMatrix", "GetSelectedClipRow")
       and fn("clipMatrix", "HasClip") and true or false;
  end

  -- A menu: a choice on the upper buttons, named on the display, while both rows of buttons are
  -- its own. actions.menu = { title =, hint =, items = { [1..8] = { label =, run = } } }, or nil.
  -- An item with stay = true leaves the menu open. A menu may also have:
  --   turn(steps)   the Swing encoder, the Up and Down arrows and the eight encoders step through
  --                 something of its own
  --   mirror        the display shows that part of the MPC's own screen (the helper knows where
  --                 it is by this name)
  --   list()        the display shows these names as a list: returns them, and which is chosen
  --   side          lines for the display's right margin
  --   quiet         nothing is said on the MPC's screen when it opens
  --   back()        the Left arrow
  --   left()        called when the menu closes or another takes its place
  local SMOOTH = 8;       -- steps of one of the eight encoders (they have no clicks) to one step
  local turned = 0;       -- what those encoders have turned towards the next step
  function actions.setMenu(menu)
    local old = actions.menu;
    if menu == old then return; end
    if menu and keys.page then keys.setPage(false); end
    actions.menu, turned = menu, 0;
    if old and old.left then old.left(); end
    if menu and not menu.quiet then feedback(menu.title .. ": the buttons above the display"); end
    updateTrackButtons();
    updateEncoderButtons();
    actions.refresh();
  end
  function actions.choose(i)
    local item = actions.menu and actions.menu.items[i];
    if not item then return; end
    if not item.stay then actions.setMenu(nil); end
    item.run();
  end
  -- An encoder or an arrow, while a menu with something to step through is open. `smooth`: one
  -- of the eight encoders. False if no such menu is open (the encoder then does what it does).
  function actions.turn(steps, smooth)
    local menu = actions.menu;
    if not (menu and menu.turn) then return false; end
    if smooth then
      turned = turned + steps;
      steps = turned >= 0 and turned // SMOOTH or -((-turned) // SMOOTH);
      turned = turned - steps * SMOOTH;
    end
    if steps ~= 0 then menu.turn(steps); end
    return true;
  end

  -- Choosing a plugin, then a preset. The MPC gives a script no list of its plugins and no way
  -- to set a track's plugin. What a script can do is work the MPC's own list, as a hand would
  -- (seen on the MPC XL, OS 3.10.1, 2026-12-10):
  --   1. show the Main screen, touch the PLUGIN field of the current (plugin) track, and press
  --      the data dial: the MPC opens its list, and CurrentPopup reads "New Plugin" a moment
  --      later
  --   2. turn the data dial to move through the list; F5 is SELECT, F4 is CLOSE, F1 and F2 are
  --      TYPE and MANUFACTURER
  -- The names are on the MPC's screen only, so the display helper shows that part of the screen
  -- on the Push (menu.mirror). The presets of the track's plugin, on the other hand, the MPC
  -- does give by number, so those are a list of the script's own.
  -- Each of the MPC's buttons means something else on another screen (F5 is MUTE on the Main
  -- screen), so nothing is pressed or turned unless the MPC says its list is the one open.
  local POPUP, NO_POPUP = "New Plugin", "No Popup";
  local PLUGIN_FIELD_X, PLUGIN_FIELD_Y = 340, 484;   -- on the Main screen, of 1280 x 800
  local POLL_MS, PRESET_POLL_MS, OPEN_WAIT_MS = 150, 300, 2500;
  local PRESET_ROWS = 2;                             -- presets shown above and below the chosen one
  local chooser = nil;   -- { key =, step = "opening" | "plugin" | "preset", menu =, since =, cancelled =, shown = }

  local function popupName()
    local ok, v = pcall(function() return mpc.engineMode.CurrentPopup.value; end);
    if ok and v ~= nil then return tostring(v); end
    return nil;
  end
  -- One of the MPC's buttons, only while its list of plugins is open.
  local function listButton(id)
    if popupName() ~= POPUP then return; end
    try("the MPC's " .. id, function() mpc.controlSurface[id].Press(); end);
  end
  -- The current track, if it is a plugin track.
  local function pluginTrack()
    local ok, track = pcall(function()
      local t = mpc.tracks.currentTrack;
      return tostring(t.Type.value) == "Plugin" and t or nil;
    end);
    return ok and track or nil;
  end
  local function trackName()
    local ok, name = pcall(function() return mpc.tracks.currentTrack.Name.value; end);
    return ok and type(name) == "string" and name or "";
  end

  -- The names around the chosen preset, PRESET_ROWS each side, "" where the list has no more.
  -- The MPC doesn't say how many presets there are: asked for a number past the end, it gives
  -- the last name again.
  local function presetRows()
    local track = pluginTrack();
    if not track then return nil; end
    local ok, rows = pcall(function()
      local index = math.tointeger(track.PluginPresetIndex.value);
      if not index then return nil; end
      local last = track.GetPluginPresetNamePreview(1000000);
      local out, ended = {}, false;
      for i = index - PRESET_ROWS, index + PRESET_ROWS do
        local name = "";
        if i >= 0 and not ended then
          name = tostring(track.GetPluginPresetNamePreview(i) or "");
          if i > index and name == last and out[#out] == last then name, ended = "", true; end
        end
        out[#out + 1] = name;
      end
      return out;
    end);
    return ok and rows or nil;
  end
  local function stepPreset(steps)
    local track = pluginTrack();
    if not track or steps == 0 then return; end
    try("preset", function()
      local step = steps > 0 and track.NextPluginPreset or track.PrevPluginPreset;
      for _ = 1, math.min(math.abs(steps), 4) do step(); end
    end);
    markDisplay("status");
  end

  local function endChooser()
    chooser = nil;
    actions.setMenu(nil);
  end
  -- Show a page of the chooser. Leaving it any other way than by its own buttons (Scale, the
  -- key again) closes the MPC's list too, if that is open.
  local function chooserPage(step, menu)
    menu.quiet = true;
    menu.left = function()
      local c = chooser;
      if not c or c.menu ~= menu then return; end
      chooser = nil;
      if c.step ~= "preset" then listButton("fKey4"); end
    end;
    chooser.step, chooser.menu = step, menu;
    actions.setMenu(menu);
  end

  local openPlugins;
  local function showPresets()
    local items = {
      [1] = { label = "Previous", stay = true, run = function() stepPreset(-1); end },
      [2] = { label = "Next", stay = true, run = function() stepPreset(1); end },
      [8] = { label = "Done", run = function() end },
    };
    if actions.canChoose then
      items[7] = { label = "Plugin", stay = true, run = function() openPlugins(); end };
    end
    chooser.shown = nil;
    chooserPage("preset", { title = "Preset", hint = trackName(), side = { "Swing knob", "or arrows" },
      turn = stepPreset, items = items,
      list = function() return presetRows(), PRESET_ROWS; end });
  end
  -- Ask the MPC for its list of plugins, for the current track. False if it can't be asked.
  openPlugins = function()
    local key = chooser.key;
    if not actions.canChoose then return false; end
    if popupName() ~= NO_POPUP then
      feedback(key .. ": close the window on the MPC first");
      return false;
    end
    showMode("main", key);
    if not isMode("main", currentMode()) then return false; end
    local asked = try(key, function()
      mpc.tui.MouseDown(PLUGIN_FIELD_X, PLUGIN_FIELD_Y);
      mpc.tui.MouseUp(PLUGIN_FIELD_X, PLUGIN_FIELD_Y);
      mpc.controlSurface.dataDial.Press();
    end);
    if not asked then return false; end
    chooser.since, chooser.cancelled = push2.timer.Now(), false;
    chooserPage("opening", { title = "Plugin", hint = trackName(), side = { "opening the", "MPC's list" }, items = {},
                             turn = function() end });   -- nothing to turn yet, and not the swing either
    return true;
  end
  local function showPlugins()
    chooserPage("plugin", { title = "Plugin", hint = trackName(), side = { "Swing knob", "or arrows" },
      mirror = "plugins",
      turn = function(steps)
        if popupName() ~= POPUP then return; end
        try("dataDial.Twist", function() mpc.controlSurface.dataDial.Twist(steps); end);
      end,
      items = {
        [1] = { label = "Type", stay = true, run = function() listButton("fKey1"); end },
        [2] = { label = "Maker", stay = true, run = function() listButton("fKey2"); end },
        [7] = { label = "Close", stay = true, run = function() chooser.cancelled = true; listButton("fKey4"); end },
        [8] = { label = "Select", stay = true, run = function() listButton("fKey5"); end },
      } });
  end
  -- For the current track: its plugin, then the preset (presetsOnly: the preset straight away).
  local function startChooser(key, presetsOnly)
    if not pluginTrack() then feedback(key .. ": not a plugin track"); return; end
    chooser = { key = key };
    if presetsOnly or not openPlugins() then showPresets(); end
  end
  -- From HandleTimer while the chooser is open: follows what the MPC shows. Returns how soon to
  -- look again, or nil.
  local function chooserTick()
    local c = chooser;
    if not c then return nil; end
    if c.step == "preset" then
      local rows = presetRows();
      if not rows then endChooser(); return nil; end
      local shown = table.concat(rows, "\n");
      if shown ~= c.shown then c.shown = shown; markDisplay("status"); end
      return PRESET_POLL_MS;
    end
    local now = popupName();
    if c.step == "opening" then
      if now == POPUP then showPlugins();
      elseif push2.timer.Now() - c.since >= OPEN_WAIT_MS then
        note("the list of plugins:", "the MPC didn't open it (it shows " .. tostring(now) .. ")");
        showPresets();
      end
    elseif now ~= POPUP then            -- the list has closed: something was selected, or not
      if c.cancelled then endChooser(); else showPresets(); end
    end
    return chooser and POLL_MS or nil;
  end
  -- Browse: the MPC's Browser, worked in the same way, with its list of files on the display
  -- (menu.mirror = "files"). In the Browser (MPC XL, OS 3.10.1, 2026-12-10) the data dial moves
  -- through the files, F6 is OPEN on a folder and LOAD on a file, F2 plays the chosen file,
  -- cursor left goes up a folder and cursor right opens one. Again nothing is pressed unless
  -- the MPC says the Browser is what it shows, with no window over it.
  local browsing = nil;   -- { menu =, from = the screen the MPC showed before, if not the Browser }
  local function inBrowser() return isMode("browser", currentMode()) and popupName() == NO_POPUP; end
  local function browserButton(id)
    if not inBrowser() then return; end
    try("the MPC's " .. id, function() mpc.controlSurface[id].Press(); end);
  end
  -- By Close or the Browse key: the MPC goes back to the screen it showed before.
  local function leaveBrowser()
    local b = browsing;
    actions.setMenu(nil);
    if b and b.from and isMode("browser", currentMode()) then pcall(mpc.engineMode.RequestModeChange, b.from); end
  end
  local function showBrowser()
    local from = currentMode();
    if isMode("browser", from) then from = nil; end
    showMode("browser", "Browse");
    if not (actions.canBrowse and isMode("browser", currentMode())) then return; end
    local menu;
    menu = { title = "Browser", hint = "", quiet = true, mirror = "files", side = { "Swing knob", "or arrows" },
      turn = function(steps)
        if inBrowser() then try("dataDial.Twist", function() mpc.controlSurface.dataDial.Twist(steps); end); end
      end,
      back = function() browserButton("cursorLeft"); end,         -- the Left arrow
      items = {
        [1] = { label = "Folder up", stay = true, run = function() browserButton("cursorLeft"); end },
        [2] = { label = "Play", stay = true, run = function() browserButton("fKey2"); end },
        [7] = { label = "Close", stay = true, run = leaveBrowser },
        [8] = { label = "Open / Load", stay = true, run = function() browserButton("fKey6"); end },
      },
      left = function() if browsing and browsing.menu == menu then browsing = nil; end end };
    browsing = { menu = menu, from = from };
    actions.setMenu(menu);
  end
  -- From HandleTimer while the page is open: it closes when the MPC shows another screen.
  local function browserTick()
    if not browsing then return nil; end
    if not isMode("browser", currentMode()) then actions.setMenu(nil); return nil; end
    return PRESET_POLL_MS;
  end

  function actions.reset()
    chooser, browsing, actions.menu, turned = nil, nil, nil, 0;
  end

  -- Add Track: the kinds of track this MPC can make, in the MPC's own order.
  local TRACK_TYPES = { { "Drum", "CreateDrumTrack" }, { "Keygroup", "CreateKeygroupTrack" },
                        { "Plugin", "CreatePluginTrack" }, { "MIDI", "CreateMidiTrack" },
                        { "Audio", "CreateAudioTrack" }, { "CV", "CreateCVTrack" } };
  local function trackMenu()
    local items, any = {}, false;
    for i, kind in ipairs(TRACK_TYPES) do
      local create = fn("clipMatrix", kind[2]);
      if create then
        any = true;
        items[i] = { label = kind[1], run = function()
          if not try("Add Track", function() create(); end) then return; end
          -- A plugin track: on to its plugin and preset (nothing over the MPC's screen first).
          if kind[1] == "Plugin" and pluginTrack() then startChooser("Add Track");
          else feedback("new " .. kind[1] .. " track"); end
        end };
      end
    end
    return any and { title = "Add track", hint = "Add Track again to leave", items = items } or nil;
  end

  local KEYS = {
    { cc = CC.browse, name = "Browse",
      ready = function() return fn("engineMode", "RequestModeChange") ~= nil; end,
      press = function()
        if browsing then leaveBrowser();
        elseif actions.menu then actions.setMenu(nil);   -- another page first (and the MPC's list with it)
        else showBrowser(); end
      end,
      lit = function(current) return isMode("browser", current); end },
    modeKey(CC.mix, "Mix", "mixer", "padMixer"),
    modeKey(CC.clip, "Clip", "matrix", "grid"),
    modeKey(CC.device, "Device", "trackEdit"),
    modeKey(CC.master, "Master", "main"),
    { cc = CC.addTrack, name = "Add Track",
      ready = function() actions.trackMenu = trackMenu(); return actions.trackMenu ~= nil; end,
      press = function() actions.setMenu(actions.menu == nil and actions.trackMenu or nil); end,
      lit = function()
        return actions.menu ~= nil and (actions.menu == actions.trackMenu or (chooser ~= nil and chooser.key == "Add Track"));
      end },
    { cc = CC.addDevice, name = "Add Device",
      ready = function() return actions.canChoose or fn("controlSurface", "sounds", "Press") ~= nil; end,
      press = function()
        if actions.menu then actions.setMenu(nil);
        elseif pluginTrack() then startChooser("Add Device", shiftHeld);
        else
          local sounds = fn("controlSurface", "sounds", "Press");
          if sounds then try("Add Device", sounds); else feedback("Add Device: not a plugin track"); end
        end
      end,
      lit = function() return chooser ~= nil and chooser.key == "Add Device"; end },
    { cc = CC.new, name = "New",
      ready = function() return slotFunctions() and fn("clipMatrix", "CreateClip") ~= nil; end,
      press = function()
        try("New", function()
          local col, row = selectedSlot();
          if shiftHeld then
            -- A scene that captures what is playing. The help text names no parameters; if the
            -- MPC wants a row, it gets the selected one.
            local insert = fn("clipMatrix", "InsertRowAndCapture");
            if insert and not pcall(insert) then insert(row or 0); end
            return;
          end
          if not col then feedback("New: select an empty slot first"); return; end
          if hasClip(col, row) then feedback("New: that slot has a clip"); return; end
          mpc.clipMatrix.CreateClip(col, row);
        end);
      end },
    { cc = CC.duplicate, name = "Duplicate",
      ready = function() return slotFunctions() and fn("clipMatrix", "CopyClip") ~= nil; end,
      press = function()
        try("Duplicate", function()
          local col, row = selectedSlot();
          if not col or not hasClip(col, row) then feedback("Duplicate: select a clip first"); return; end
          -- To the first empty slot below, in the same track.
          local ok, total = pcall(function() return aperture().GetGlobalRows(); end);
          local last = (ok and type(total) == "number") and total - 1 or row + 1;
          for to = row + 1, last do
            if not hasClip(col, to) then mpc.clipMatrix.CopyClip(col, row, col, to); return; end
          end
          feedback("Duplicate: no empty slot below");
        end);
      end },
    { cc = CC.fixedLength, name = "Fixed Length",
      ready = function() return actions.fixed ~= nil; end,
      press = function() toggle("Fixed Length", function() return actions.fixed; end); end,
      lit = function() return truthy(actions.fixed.value); end },
  };

  -- Keys that are one of the MPC's own buttons. Two ways, the first that this MPC has:
  --   a control name   the CC is mapped straight to the MPC's control of that name, as Tap Tempo
  --                    is. The MPC then handles the key itself, held or tapped, and the script
  --                    never sees it. (IsControlMapped is true for a name the MPC knows once a
  --                    CC is mapped to it, false for a name it doesn't know.)
  --   a button object  mpc.controlSurface.<id>, with Hold() and Release(). The key stays the
  --                    script's, which holds the MPC's button for as long as the key is down.
  local CONTROLS = {
    { cc = CC.repeatKey, name = "Repeat", button = "noteRepeat", controls = {} },
    { cc = CC.user, name = "User", button = "sixteenLevel", controls = { "Sixteen Level" } },
    -- Delete is the MPC's Erase in Note mode only. In Session it is the script's (setHeld).
    { cc = CC.delete, name = "Delete in Note mode", button = "erase", controls = { "Erase" } },
  };
  local DELETE = CONTROLS[#CONTROLS];
  local byCC = {};
  actions.ccs = {};                      -- the CCs routed here, for OnUnload
  for _, k in ipairs(CONTROLS) do byCC[k.cc] = k; actions.ccs[#actions.ccs + 1] = k.cc; end

  local routed = {};   -- CC -> "script" | "control"
  local function unroute(cc)
    if routed[cc] == "control" then
      try("RemoveCCToControl", function() push2.mappings.controlSurface.RemoveCCToControl(0, cc); end);
    elseif routed[cc] == "script" then
      push2.mappings.script.RemoveCCToScript(0, cc);
    end
    routed[cc] = nil;
  end
  local function toScript(cc)
    push2.mappings.script.AddCCToScript(0, cc);
    routed[cc] = "script";
  end
  -- Maps the CC to the first of the names that the MPC then reports as mapped; returns it, or nil.
  local function toControl(cc, candidates)
    local surface = push2.mappings.controlSurface;
    for _, name in ipairs(candidates) do
      if pcall(surface.AddCCToControl, 0, cc, name) then
        local asked, mapped = pcall(function() return surface.IsControlMapped(name); end);
        if asked and truthy(mapped) then routed[cc] = "control"; return name; end
        pcall(surface.RemoveCCToControl, 0, cc);
      end
    end
    return nil;
  end

  local function letGo(k)
    if k.down then k.down = false; try(k.name, k.object.release); end
  end
  local function unassign(k)
    letGo(k);
    unroute(k.cc);
    k.how, k.object = nil, nil;
  end
  -- Hand the key to the MPC: k.how is "control" or "object", or nil for a key that stays dark.
  local function assign(k)
    unassign(k);
    local name = toControl(k.cc, k.controls);
    if name then
      k.how = "control";
      note(k.name, "is the MPC's " .. name .. " (the MPC handles the key)");
      return;
    end
    toScript(k.cc);                      -- the script's, so that it can't reach a track
    local hold, release = fn("controlSurface", k.button, "Hold"), fn("controlSurface", k.button, "Release");
    if hold and release then
      k.how, k.object = "object", { hold = hold, release = release };
      note(k.name, "is the MPC's " .. k.button .. " button (the script holds it)");
    else
      note(k.name, "stays dark: this MPC has no control and no button for it");
    end
  end
  local function keyLed(k)
    buttonLed(k.cc, (k.down and C.white) or (k.how and C.grey) or C.off);
  end
  local function deleteLed()
    if padMode ~= "clip" then keyLed(DELETE);
    elseif actions.canDelete then buttonLed(CC.delete, actions.held and C.red or C.grey);
    else buttonLed(CC.delete, C.off); end
  end
  -- Delete: in Session the script's (hold it and press a pad); in Note mode the MPC's Erase.
  local function routeDelete()
    actions.held = false;
    if padMode == "clip" then unassign(DELETE); toScript(CC.delete);
    else assign(DELETE); end
  end

  -- What this MPC offers. Before the keys are routed and lit.
  function actions.resolve()
    actions.fixed = lookup("sequencer", "recorderProperties", "FixedLengthRecording");
    actions.getSwing = fn("sequencer", "quantiser", "GetSwing");
    actions.setSwing = fn("sequencer", "quantiser", "SetSwing");
    actions.canDelete = fn("clipMatrix", "DeleteClip") ~= nil;
    -- Everything the list of plugins is worked with (see "Choosing a plugin").
    actions.canChoose = (fn("tui", "MouseDown") and fn("tui", "MouseUp") and fn("engineMode", "RequestModeChange")
      and fn("controlSurface", "dataDial", "Press") and fn("controlSurface", "dataDial", "Twist")
      and fn("controlSurface", "fKey4", "Press") and fn("controlSurface", "fKey5", "Press")
      and lookup("engineMode", "CurrentPopup") ~= nil) and true or false;
    actions.canBrowse = (fn("controlSurface", "dataDial", "Twist") and fn("controlSurface", "fKey2", "Press")
      and fn("controlSurface", "fKey6", "Press") and fn("controlSurface", "cursorLeft", "Press")
      and lookup("engineMode", "CurrentPopup") ~= nil) and true or false;
    local dark = {};
    for _, k in ipairs(KEYS) do
      k.ok = k.ready() and true or false;
      if not k.ok then dark[#dark + 1] = k.name; end
    end
    if not actions.canDelete then dark[#dark + 1] = "Delete"; end
    if not (actions.getSwing and actions.setSwing) then dark[#dark + 1] = "the Swing encoder"; end
    note("without a function on this MPC:", #dark > 0 and table.concat(dark, ", ") or "none");
  end

  function actions.route(on)
    for _, k in ipairs(CONTROLS) do
      if not on then unassign(k);
      elseif k == DELETE then routeDelete();
      else assign(k); end
    end
    if not on then actions.held = false; end
  end

  function actions.padModeChanged()
    if not loaded then return; end
    routeDelete();
    deleteLed();
  end

  function actions.refresh()
    local current = currentMode();
    for _, k in ipairs(KEYS) do
      local colour = C.off;
      if k.ok then
        local ok, on = true, false;
        if k.lit then ok, on = pcall(k.lit, current); end
        colour = (ok and on == true) and C.white or C.grey;
      end
      buttonLed(k.cc, colour);
    end
    for _, k in ipairs(CONTROLS) do if k ~= DELETE then keyLed(k); end end
    deleteLed();
    buttonLed(CC.convert, C.off);
    buttonLed(CC.accent, C.off);
  end

  function actions.listen()
    if lookup("engineMode", "CurrentMode") ~= nil then
      listen("CurrentMode", function() return mpc.engineMode.CurrentMode; end, function()
        browserTick();                   -- the Browse page goes with the MPC's Browser
        actions.refresh();
      end);
    end
    if actions.fixed ~= nil then
      listen("FixedLengthRecording", function() return actions.fixed; end, actions.refresh);
    end
  end

  -- A key that holds one of the MPC's buttons went down or up. False if the CC isn't one.
  function actions.button(cc, down)
    local k = byCC[cc];
    if not k or k.how ~= "object" then return false; end
    if not down then letGo(k);
    elseif not k.down then k.down = true; try(k.name, k.object.hold); end
    keyLed(k);
    return true;
  end

  -- Delete held (Session): the next pad deletes its clip instead of launching it.
  function actions.setHeld(on)
    actions.held = (on and padMode == "clip" and actions.canDelete) and true or false;
    deleteLed();
  end
  function actions.deleteClip(col, row)
    try("Delete", function()
      local a = aperture();
      local globalCol = a.ToGlobalColumn(col);
      local ok, globalRow = pcall(function() return a.ToGlobalRow(row); end);
      if not ok or type(globalRow) ~= "number" then globalRow = a.OriginY.value + row; end
      local has = fn("clipMatrix", "HasClip");
      if has and not truthy(has(globalCol, globalRow)) then return; end
      mpc.clipMatrix.DeleteClip(globalCol, globalRow);
    end);
  end

  -- The Swing encoder, outside the scale page: the MPC's swing, a step a click. The MPC shows
  -- swing as 50-75 %; if the value turns out to be a share of 1, a step is a hundredth.
  function actions.swing(steps)
    local get, set = actions.getSwing, actions.setSwing;
    if not (get and set) or steps == 0 then return; end
    try("Swing", function()
      local v = get();
      if type(v) ~= "number" then return; end
      local percent = v > 1;
      v = v + (steps > 0 and 1 or -1) * (percent and 1 or 0.01);
      if percent then v = math.max(50, math.min(75, v)); else v = math.max(0, math.min(1, v)); end
      set(v);
      v = get();
      feedback(percent and string.format("swing %d%%", math.floor(v + 0.5)) or string.format("swing %.2f", v));
    end);
  end

  for _, k in ipairs(KEYS) do
    PRESS[k.cc] = function() if k.ok then k.press(); end end
  end

  -- For the journal ("push2: probe:"), in this build only: what the MPC says when Convert is
  -- pressed (probeSlot), and a way in for experiments (the console). Both are to be removed once
  -- what they find is in docs/mpc-controller-scripts.md.
  local function say(text) log("probe: " .. text); end
  local function value(label, get)
    local ok, v = pcall(get);
    local text = tostring(v);
    if ok and (type(v) == "table" or type(v) == "userdata") then
      local parts = {};
      pcall(function() for k, x in pairs(v) do parts[#parts + 1] = tostring(k) .. "=" .. tostring(x); end end);
      table.sort(parts);
      text = type(v) .. " { " .. table.concat(parts, ", ") .. " }";
    end
    say(label .. " -> " .. (ok and text or "raises: " .. text):sub(1, 6000));
  end
  -- What the MPC says about the selected slot and the window, now.
  function actions.probeSlot()
    value("engineMode.CurrentMode", function() return mpc.engineMode.CurrentMode.value; end);
    value("engineMode.CurrentPopup", function() return mpc.engineMode.CurrentPopup.value; end);
    value("clipMatrix.GetSelectedClipColumn()", function() return mpc.clipMatrix.GetSelectedClipColumn(); end);
    value("clipMatrix.GetSelectedClipRow()", function() return mpc.clipMatrix.GetSelectedClipRow(); end);
    value("clipMatrix.HasClip(selected)", function()
      return mpc.clipMatrix.HasClip(mpc.clipMatrix.GetSelectedClipColumn(), mpc.clipMatrix.GetSelectedClipRow());
    end);
    value("quantiser.GetSwing()", function() return mpc.sequencer.quantiser.GetSwing(); end);
    value("ui.popups.GetButtons()", function() return mpc.ui.popups.GetButtons(); end);
    value("currentTrack.Type, Name", function()
      return tostring(mpc.tracks.currentTrack.Type.value) .. ", " .. tostring(mpc.tracks.currentTrack.Name.value);
    end);
    value("currentTrack.PluginPresetName", function() return mpc.tracks.currentTrack.PluginPresetName.value; end);
    value("currentTrack.PluginPresetIndex", function() return mpc.tracks.currentTrack.PluginPresetIndex.value; end);
    for _, at in ipairs({ "tracks", "currentTrack" }) do
      value(at .. ".GetPluginPresetNamePreview(0), (1)", function()
        local t = at == "tracks" and mpc.tracks or mpc.tracks.currentTrack;
        return tostring(t.GetPluginPresetNamePreview(0)) .. ", " .. tostring(t.GetPluginPresetNamePreview(1));
      end);
    end
    value("sequencer.GetCountInEnable()", function() return mpc.sequencer.GetCountInEnable(); end);
    value("aperture.GetGlobalRows()", function() return aperture().GetGlobalRows(); end);
    value("aperture.ToGlobalColumn(0)", function() return aperture().ToGlobalColumn(0); end);
    value("aperture.ToGlobalRow(0)", function() return aperture().ToGlobalRow(0); end);
    value("aperture.OriginX, OriginY", function() return aperture().OriginX.value .. ", " .. aperture().OriginY.value; end);
  end
  PRESS[CC.convert] = function() actions.probeSlot(); end

  -- A way in for experiments, in this probe build only. If a file probe.lua is beside the script
  -- when the Push is found, it is read about once a second from then on. The file is Lua that
  -- returns an id and a function: the function is run once each time the id changes, with
  -- mpc, push2 and log to hand, and what it returns (or raises) goes to the journal as
  -- "push2: probe: #<id> -> ...". Without the file nothing is read and no timer runs.
  local PROBE_FILE, PROBE_EVERY_MS = "probe.lua", 1000;
  local probeId, probeRead = nil, 0;
  local function probeChunk()
    local env = setmetatable({ mpc = mpc, push2 = push2, log = log, actions = actions, aperture = aperture },
                             { __index = _ENV });
    local ok, chunk = pcall(loadfile, scriptFolder() .. PROBE_FILE, "t", env);
    if ok and type(chunk) == "function" then return chunk; end
    return nil;
  end
  function actions.consoleStart()
    actions.console = probeChunk() ~= nil;
    if actions.console then log("probe: console on (" .. PROBE_FILE .. " is beside the script)"); end
  end
  -- From HandleTimer, last. Returns the interval to run the timer at next, or nil for none.
  function actions.consoleTick()
    if not actions.console then return nil; end
    local now = push2.timer.Now();
    if now - probeRead >= PROBE_EVERY_MS - 50 then
      probeRead = now;
      local chunk = probeChunk();
      local ok, id, run = pcall(function() return chunk(); end);
      if chunk and not ok then
        if probeId ~= tostring(id) then probeId = tostring(id); say("console: the file raised " .. tostring(id)); end
      elseif chunk and id ~= nil and id ~= probeId and type(run) == "function" then
        probeId = id;
        value("#" .. tostring(id), run);
      end
    end
    return PROBE_EVERY_MS;
  end
  -- From HandleTimer: what is waiting on the timer here. Returns how soon to run again, or nil.
  function actions.tick()
    local soonest = nil;
    for _, ms in pairs({ chooserTick(), browserTick(), actions.consoleTick() }) do
      soonest = soonest and math.min(soonest, ms) or ms;
    end
    return soonest;
  end
end
defineActions();

-----------------------------------------------------------------------------------------------
-- MPC entry points
-----------------------------------------------------------------------------------------------

function push2.HandleMIDINoteOn(channel, note, velocity)
  if not loaded or velocity == 0 then return; end
  if note >= PAD_BASE and note < PAD_BASE + PADS then handlePad(note); end
  -- encoder and touch-strip touches (notes 0-10, 12): nothing
end

function push2.HandleMIDINoteOff(channel, note, velocity)
end

function push2.HandleMIDICC(channel, cc, value)
  if not loaded then return; end
  if cc >= CC.encoder and cc < CC.encoder + cols then
    local steps = encoderDelta(value);
    if not actions.turn(steps, true) then handleEncoder(cc - CC.encoder, steps); end
  elseif cc == CC.masterEncoder then handleMasterEncoder(encoderDelta(value));
  elseif cc == CC.tempo then handleTempo(encoderDelta(value));
  elseif cc == CC.swing then
    -- The Swing encoder clicks, which suits a list: with the scale page open, a click is a scale.
    -- So does a menu's own list (a plugin, a preset). Otherwise it is the MPC's swing.
    local steps = encoderDelta(value);
    if actions.turn(steps) then
    elseif not keys.page then actions.swing(steps);
    elseif steps ~= 0 then
      keys.apply(function() keys.stepScale(steps > 0 and 1 or -1); end, "scale");
    end
  elseif cc == CC.shift then setShift(value > 0);
  elseif cc == CC.select then selectHeld = value > 0;
  elseif actions.button(cc, value > 0) then   -- a key that holds one of the MPC's buttons
  elseif cc == CC.delete then actions.setHeld(value > 0);
  elseif value == 0 then return;             -- a button release
  elseif actions.menu and cc >= CC.lower and cc < CC.lower + cols then   -- nothing: see updateTrackButtons
  elseif actions.menu and cc >= CC.upper and cc < CC.upper + cols then actions.choose(cc - CC.upper + 1);
  elseif (cc == CC.up or cc == CC.down) and actions.turn(cc == CC.down and 1 or -1) then   -- its list
  elseif cc == CC.left and actions.menu and actions.menu.back then actions.menu.back();
  elseif keys.page and cc >= CC.lower and cc < CC.lower + cols then keys.press("lower", cc - CC.lower);
  elseif keys.page and cc >= CC.upper and cc < CC.upper + cols then keys.press("upper", cc - CC.upper);
  elseif cc >= CC.lower and cc < CC.lower + cols then handleTrackButton(cc - CC.lower);
  elseif cc >= CC.scene and cc < CC.scene + rows then aperture().TriggerRow(rows - 1 - (cc - CC.scene));
  elseif cc >= CC.upper and cc < CC.upper + 7 then setEncoderMode(ENCODER_MODES[cc - CC.upper]);
  elseif PRESS[cc] then PRESS[cc]();
  end
end

-- Shortly after load: the first messages after a USB MIDI port opens can be lost, so the palette
-- and the real state are sent once the port has settled (the start-up flash shows until then).
-- The one timer a script has also paces the display: whichever of the two is waiting runs when
-- it fires.
local settleDelayMs = 1000;
local settlePending, timerArmed = false, false;

local function stopTimer()
  timerArmed = false;
  try("timer.Stop", function() push2.timer.Stop(); end);
end

-----------------------------------------------------------------------------------------------
-- Display
-----------------------------------------------------------------------------------------------

-- The Push's display is a USB device of its own, which a script can't reach. A helper program
-- on the MPC draws on it (controllers/push-2/helper). The script's part is to say what there is
-- to show, as JSON in three parts (tracks, values, status), a moment after anything changes.
-- Without the helper nobody reads it.
--
-- It goes out one of two ways, chosen at load:
--   a file   in the MPC's memory-only /tmp, holding the whole state, if mpc.filesystem can
--            write one. That object resolves names from the script's folder, which is on the
--            MPC's drive, so the file is addressed in /tmp both ways a path can leave that
--            folder. Nothing is ever written beside the script: that would wear the drive.
--   the log  otherwise: each changed part as a line "push2: @display <part> <json>", which
--            the helper follows in the journal.
--
-- The helper runs as a service of its own, started by push2-helper.sh beside this file. Nothing
-- on the MPC starts it when the MPC is switched on, so the script asks for it each time it
-- finds the Push (startHelper); the start script does nothing if the helper is running.
local backlight, flushDisplay, openDisplay, closeDisplay, startHelper;
do
  -- (Starting the helper has a block of its own, for the limit of 200 local variables again.)
  do
  local HELPER_START = "push2-helper.sh";
  local HELPER_LIB = "push2-helper.so";
  local helperSaid;                -- what was last logged about starting the helper
  local starter;                   -- the library's function, once it is loaded

  -- A script is given no os and no io library. The only other place they could be is
  -- package.loaded, the list of what the MPC software has loaded. On MPC OS 3.10.1 they are
  -- not there (seen on the MPC XL), so by itself a script can't run a program. An MPC OS that
  -- does offer them would be used as it is.
  local function loadedLibrary(name)
    local ok, lib = pcall(function() return package.loaded[name]; end);
    return ok and type(lib) == "table" and lib or nil;
  end
  local function shellQuote(s) return "'" .. tostring(s):gsub("'", "'\\''") .. "'"; end

  -- What a script can do is load a library. push2-helper.so, beside this file, is ours
  -- (helper/starter/starter.c): its one function runs the start script beside it and does
  -- nothing else. It is loaded into the MPC software, once. Without the file (delete it to
  -- switch this off) the helper is started from a computer: the installer does that.
  -- Returns the function, or nil and why not.
  local function loadStarter()
    if starter then return starter; end
    local ok, fn, err = pcall(function() return package.loadlib(scriptFolder() .. HELPER_LIB, "push2_start"); end);
    if ok and type(fn) == "function" then starter = fn; return fn; end
    return nil, tostring(ok and err or fn);
  end

  -- Ask for the helper. The command returns at once (the "&"): the MPC software never waits
  -- for it, and what it starts is a service of systemd's, not a child of the MPC software.
  function startHelper()
    local command = "sh " .. shellQuote(scriptFolder() .. HELPER_START) .. " start >/dev/null 2>&1 &";
    local osLib, ioLib = loadedLibrary("os"), loadedLibrary("io");
    local said;
    if osLib and type(osLib.execute) == "function" then
      local ok, err = pcall(osLib.execute, command);
      said = ok and "asked for, through os.execute" or "not started: os.execute failed: " .. tostring(err);
    elseif ioLib and type(ioLib.popen) == "function" then
      local ok, pipe = pcall(ioLib.popen, command);
      if ok and pipe then pcall(function() pipe:close(); end); end
      said = (ok and pipe) and "asked for, through io.popen" or "not started: io.popen failed: " .. tostring(pipe);
    else
      local start, why = loadStarter();
      if start then
        local ok, err = pcall(start);
        said = ok and "asked for, through " .. HELPER_LIB or "not started: " .. HELPER_LIB .. " failed: " .. tostring(err);
      else
        local names = {};
        pcall(function() for k in pairs(package.loaded) do names[#names + 1] = tostring(k); end end);
        table.sort(names);
        said = "not started: this MPC gives a script no way to run a program (package.loaded has: " ..
          (#names > 0 and table.concat(names, " ") or "nothing") .. "; " .. HELPER_LIB .. ": " .. why ..
          "). The installer starts it";
      end
    end
    if said ~= helperSaid then helperSaid = said; log("display: helper " .. said); end
  end
  end

  local DISPLAY_FILES = { "/tmp/push2-display.json", "../../../../tmp/push2-display.json" };
  local DISPLAY_LOG = "the log";
  local DISPLAY_WRITERS = { "Write", "write", "WriteFile", "writeFile" };
  local DISPLAY_DELAY_MS = 40;
  local DISPLAY_OFF = '{"v":1,"alive":false}';
  local DISPLAY_PARTS = { "status", "tracks", "values" };
  local displayDirty = { tracks = true, values = true, status = true };
  local displayPart = {};          -- part -> its JSON as last built
  local displaySaid = {};          -- part -> its JSON as last sent to the log
  local displayWritten;            -- the file's contents as last written
  local displayWriter;             -- mpc.filesystem's write function, if it has one

  local function jsonString(s)
    s = tostring(s):gsub('[%c"\\]', function(c) return string.format("\\u%04x", c:byte()); end);
    return '"' .. s .. '"';
  end
  local function jsonNumber(x)
    if type(x) ~= "number" or x ~= x then return "null"; end
    return string.format("%.4f", x);
  end
  local function jsonBool(b) return b and "true" or "false"; end

  local function writeDisplayFile(path, text)
    local ok, result = pcall(displayWriter, path, text, "w");
    if not ok then return false, tostring(result); end
    if result == false then return false, "refused"; end
    return true;
  end

  -- What mpc.filesystem is on this MPC, for the journal: it exists, but on MPC OS 3.10.1 it has
  -- no member called Write, so this lists what it does have.
  local function describeFilesystem()
    local say = function(text) log("display: mpc.filesystem " .. text); end
    local ok, fs = pcall(function() return mpc.filesystem; end);
    if not ok then say("can't be read: " .. tostring(fs)); return; end
    say("is a " .. type(fs) .. ": " .. tostring(fs));
    local function list(label, t)
      if type(t) ~= "table" then return; end
      local names = {};
      pcall(function() for k, v in pairs(t) do names[#names + 1] = tostring(k) .. "=" .. type(v); end end);
      table.sort(names);
      say(label .. ": " .. (#names > 0 and table.concat(names, " ") or "(nothing)"));
    end
    list("members", fs);
    local _, meta = pcall(getmetatable, fs);
    list("metatable", meta);
    if type(meta) == "table" then list("metatable.__index", rawget(meta, "__index")); end
    local found = {};
    for _, name in ipairs({ "Write", "write", "WriteFile", "Read", "read", "Remove", "FileSizeMB", "Help", "help", "GetState" }) do
      local got, value = pcall(function() return fs[name]; end);
      found[#found + 1] = name .. "=" .. (got and type(value) or "(raises)");
    end
    say("by name: " .. table.concat(found, " "));
  end

  -- The Push keeps the display's backlight off until told: brightness 0-255 as 7 bits + 1 bit.
  function backlight(on)
    local level = on and 255 or 0;
    try("backlight", function()
      push2.midiOut.SendMIDISysex(string.char(0x00, 0x21, 0x1D, 0x01, 0x01, 0x08, level & 0x7F, level >> 7), port);
    end);
  end

  local function displayTracks()
    local current = currentTrackColumn();
    local out = {};
    for col = 0, cols - 1 do
      local ok, global, t = pcall(windowTrack, col);
      if ok and t then
        local _, name = pcall(function() return t.Name.value; end);
        local _, colour = pcall(function() return math.tointeger(t.Colour.value); end);
        out[#out + 1] = string.format('{"index":%d,"name":%s,"colour":"%06X","current":%s,"mute":%s,"solo":%s,"arm":%s}',
          global, jsonString(type(name) == "string" and name or ""), (math.type(colour) == "integer" and colour or 0) & 0xFFFFFF,
          jsonBool(col == current), jsonBool(trackFlag(t, "Mute")), jsonBool(trackFlag(t, "Solo")), jsonBool(trackFlag(t, "RecArm")));
      else
        out[#out + 1] = "null";
      end
    end
    return "[" .. table.concat(out, ",") .. "]";
  end

  -- What the eight encoders are on: knob positions 0-1 for a track parameter, or the Q-Links'
  -- own names and value texts.
  local function displayValues()
    local out = {};
    local shown = ENCODER_PROPERTY[encoderMode];
    for col = 0, cols - 1 do
      local item = "null";
      if shown then
        local ok, _, t = pcall(windowTrack, col);
        if ok and t then
          local read, position = pcall(readPosition, t[shown], shown == "Volume");
          if read then item = jsonNumber(position); end
        end
      else
        local ok, name, text = pcall(function()
          local q = mpc.controlSurface.qlinks[col];
          return q.TargetName.value, q.ValueString.value;
        end);
        if ok then item = '{"name":' .. jsonString(name or "") .. ',"text":' .. jsonString(text or "") .. "}"; end
      end
      out[#out + 1] = item;
    end
    return "[" .. table.concat(out, ",") .. "]";
  end

  -- The open menu, for the end of the status: what each upper button chooses.
  local function displayMenu()
    local menu = actions.menu;
    if not menu then return ""; end
    local items = {};
    for i = 1, cols do items[i] = menu.items[i] and jsonString(menu.items[i].label) or "null"; end
    local function strings(list)
      local out = {};
      for i, text in ipairs(list) do out[i] = jsonString(text); end
      return "[" .. table.concat(out, ",") .. "]";
    end
    local more = "";
    if menu.mirror then more = more .. ',"mirror":' .. jsonString(menu.mirror); end
    if menu.side then more = more .. ',"side":' .. strings(menu.side); end
    if menu.list then
      local ok, rows, at = pcall(menu.list);
      if ok and rows then more = more .. ',"list":{"rows":' .. strings(rows) .. ',"at":' .. math.tointeger(at) .. "}"; end
    end
    return ',"menu":{"title":' .. jsonString(menu.title) .. ',"hint":' .. jsonString(menu.hint)
        .. ',"items":[' .. table.concat(items, ",") .. "]" .. more .. "}";
  end
  local function displayStatus()
    local function get(fn) local ok, v = pcall(fn); if ok then return v; end return nil; end
    local scale, notes, before, after = keys.scaleInfo();
    -- For the helper's keyboard: the note of each pad from the bottom left (-1: none).
    local play = "";
    if padMode == "keys" and keys.route == "keyboard" then
      local list = {};
      for i = 0, PADS - 1 do list[i + 1] = keys.note(i) or -1; end
      play = ',"play":{"notes":[' .. table.concat(list, ",") .. "]}";
    end
    return string.format('"theme":"%s","page":"%s","pads":"%s","row":"%s","encoders":"%s","keyBase":%d,"root":%d,' ..
                         '"layout":"%s","rows":"%s","scale":{"name":%s,"notes":[%s],"prev":%s,"next":%s},' ..
                         '"bpm":%s,"playing":%s,"recording":%s,"overdub":%s',
      theme.id, (actions.menu and "menu") or (keys.page and "scale") or "mix", padMode, trackMode,
      encoderMode, keys.base(), keys.root,
      keys.layout, keys.rows, jsonString(scale), notes, jsonString(before), jsonString(after),
      jsonNumber(get(function() return mpc.project.BPM.value; end)),
      jsonBool(truthy(get(function() return mpc.sequencer.Playing.value; end))),
      jsonBool(truthy(get(function() return mpc.sequencer.RecordState.value; end))),
      jsonBool(truthy(get(function() return mpc.sequencer.OverdubState.value; end)))) .. play .. displayMenu();
  end

  local DISPLAY_BUILD = { tracks = displayTracks, values = displayValues, status = displayStatus };
  function flushDisplay()
    if not (displayFile and loaded) then return; end
    for _, part in ipairs(DISPLAY_PARTS) do
      if displayDirty[part] or not displayPart[part] then
        displayDirty[part] = false;
        local ok, text = try("display " .. part, DISPLAY_BUILD[part]);
        if ok then displayPart[part] = text; end
      end
    end
    if displayFile == DISPLAY_LOG then
      for _, part in ipairs(DISPLAY_PARTS) do
        local text = displayPart[part];
        if text and text ~= displaySaid[part] then
          displaySaid[part] = text;
          log("@display " .. part .. " " .. text);
        end
      end
      return;
    end
    local text = '{"v":1,"alive":true,' .. (displayPart.status or "") .. ',"tracks":' .. (displayPart.tracks or "[]") ..
                 ',"values":' .. (displayPart.values or "[]") .. "}";
    if text == displayWritten then return; end
    local ok, why = writeDisplayFile(displayFile, text);
    report("display write", ok, why);
    if ok then displayWritten = text; end
  end

  -- Something on the display changed: write it out shortly, so that a burst of changes (a window
  -- move, an encoder being turned) costs one write.
  markDisplay = function(part)
    if not displayFile then return; end
    displayDirty[part] = true;
    if timerArmed or not loaded then return; end
    if try("timer.Start", function() push2.timer.Start(DISPLAY_DELAY_MS); end) then timerArmed = true; end
  end

  -- At load: choose how the state goes out.
  function openDisplay()
    displayFile, displayWritten, displayWriter = nil, nil, nil;
    displayPart, displaySaid = {}, {};
    displayDirty = { tracks = true, values = true, status = true };
    local why = "mpc.filesystem has no write function";
    for _, name in ipairs(DISPLAY_WRITERS) do
      local ok, writer = pcall(function() return mpc.filesystem[name]; end);
      if ok and writer ~= nil then displayWriter = writer; break; end
    end
    if displayWriter then
      for _, path in ipairs(DISPLAY_FILES) do
        local ok, reason = writeDisplayFile(path, DISPLAY_OFF);
        if ok then displayFile = path; break; end
        why = reason;
      end
    end
    if displayFile then
      log("display: state goes to " .. displayFile);
    else
      displayFile = DISPLAY_LOG;
      log("display: state goes to the log (" .. why .. ")");
      describeFilesystem();
    end
  end

  function closeDisplay()
    if not displayFile then return; end
    if displayFile == DISPLAY_LOG then log("@display off");
    else writeDisplayFile(displayFile, DISPLAY_OFF); end
    backlight(false);
    displayFile, displayWritten = nil, nil;
  end
end

function push2.HandleTimer()
  stopTimer();
  if not loaded then return; end
  if settlePending then
    settlePending = false;
    sendPalette();
    if displayFile then backlight(true); end
    repaintAll();
  end
  local again = actions.tick();      -- before the display: what it changes is drawn at once
  flushDisplay();
  if again and not timerArmed then try("timer.Start", function() push2.timer.Start(again); end); end
end

-- Undo what OnLoad set up after the clip-workflow check. Only runs if that set-up happened.
local function teardown()
  if not loaded then return; end
  closeDisplay();
  loaded = false;
  shownOrigin = nil;
  clearListeners();
  clearMixerListeners();
  leavePadMode();                                      -- pads back on the script before unrouting
  if encoderMode == "qlink" then setQLinkFine(false); routeEncoders(false); end
  routeSurface(false);
  try("clipMatrixAperture.Hide", function() aperture().Hide(); end);
end

function push2.OnLoad()
  -- Loading again without an unload in between starts from scratch.
  stopTimer();
  teardown();

  -- Start-up signal: all pads white for settleDelayMs, then the real state (HandleTimer).
  fillPads(DEFAULT_WHITE);

  local ok, clipWorkflow = try("mpc.features.UseClipWorkflow", function() return mpc.features.UseClipWorkflow.value; end);
  if not ok or not clipWorkflow then
    fillPads(DEFAULT_RED);   -- red pads = loaded, but no clip matrix to show
    if ok then log("clip workflow not available on this MPC"); end
    return;
  end

  shiftHeld, selectHeld = false, false;
  padMode, layoutOverride, trackMode, encoderMode = "clip", nil, "select", "volume";
  keys.page = false;
  actions.reset();
  keys.route, keys.routeSaid = nil, nil;
  loadSettings();   -- again at every plug-in: an edited settings.txt applies without a restart
  loaded = true;

  local a = aperture();
  a.SetColumns(cols);
  a.SetRows(rows);
  a.SetFollowsTUI(false);
  a.SetFollowsTUIActiveMatrix(false);
  a.ActiveMatrix.value = "Normal";
  a.SetLabel("Push 2");
  a.MoveToColumn(0);
  a.MoveToRow(0);
  try("clipMatrixAperture.Show", function() a.Show(); end);

  actions.resolve();
  actions.consoleStart();
  routeSurface(true);
  openDisplay();
  startHelper();
  registerListeners();
  registerMixerListeners();
  -- The first real paint happens in HandleTimer. If the timer cannot be started, paint now.
  settlePending = true;
  if try("timer.Start", function() push2.timer.Start(settleDelayMs); end) then
    timerArmed = true;
  else
    settlePending = false;
    sendPalette();
    if displayFile then backlight(true); end
    repaintAll();
    flushDisplay();
  end
  log("ready");
end

function push2.OnUnload()
  stopTimer();
  local wasLoaded = loaded;
  teardown();      -- listeners first, so nothing repaints after the LEDs go dark
  -- Dark: the script's own black once its palette is on the Push, else palette entry 0.
  local black = paletteSent and C.off or 0;
  fillPads(black);
  if wasLoaded then
    ccCache = {};
    for _, cc in ipairs(surfaceCCs) do push2.midiOut.SendMIDICC(0, cc, black, port); end
    for _, cc in ipairs(actions.ccs) do push2.midiOut.SendMIDICC(0, cc, black, port); end
    push2.midiOut.SendMIDICC(0, CC.tapTempo, black, port);
  end
end

-- Runs when the MPC reads this file, before any Push is attached: proves the file was found and
-- accepted (folder location and checksum are right), independently of the port-name match.
log("script file loaded");
loadSettings();
