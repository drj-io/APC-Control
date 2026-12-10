-----------------------------------------------------------------------------------------------
-- apcMiniMk2.lua: Akai APC mini mk2 as an 8x8 clip launcher for the MPC clip matrix.
--
-- LEDs are driven by MPC state (property listeners) not by button presses.
-- A press calls the MPC; the MPC changes clip state; the listener repaints the pad.
--
-- The 8x8 pads are a WINDOW onto the MPC clip matrix, which can be larger in both dimensions.
-- Shift + the four arrow buttons (track buttons 5-8) move that window around the whole matrix.
--
-- Surface (MIDI layout from Akai's protocol doc):
--   grid 8x8          notes 0-63, note = col + row*8, row 0 = BOTTOM  -> launch clip in window
--   scene buttons     notes 112-119, top to bottom                    -> launch scene (window row)
--   track buttons 1-8 notes 100-107, under columns 1-8                -> select that track; the
--                     current track's button is lit
--   shift             note 122
--     shift + track 1-4 (Volume/Pan/Send/Device)                      -> fader mode; the active
--                                                                        one again = faders off
--                                                                        (Send steps 1-4 then off)
--     shift + track 5-8 (the arrows)                                  -> move the window by 1
--     shift + scene 1-5 (Clip Stop/Solo/Mute/Rec Arm/Select)          -> track-button mode: the 8
--                                                                        bottom buttons then do
--                                                                        stop-clips/solo/mute/arm/
--                                                                        select per track (default
--                                                                        Select); mode LED shown on
--                                                                        the scene column while Shift
--     shift + scene 8 (stop all clips)                                -> stop all clips
--     shift + pad                                                     -> select clip, no launch
--   faders 0-7       CC 48-55                                         -> the fader mode's parameter
--                    for the track in that column (volume/pan/send/device); OFF by default
--   master fader 9   CC 56                                            -> master track volume (while
--                                                                        any fader mode is on)
--   Fader takeover (pickup / scaled / jump) is read from settings.txt beside this file; see
--   faderTakeover below.
-----------------------------------------------------------------------------------------------

local deviceName = "apcMiniMk2"; -- must match the file name; the MPC exposes the table apcMiniMk2
local controlPortIndex = 0;      -- order of output= lines in apcMiniMk2.ini

local cols, rows = 8, 8;
local trackButtonBase, sceneButtonBase, shiftNote = 100, 112, 122;
local faderCCBase = 48;          -- faders 0-7 = CC 48-55
local masterFaderCC = 56;        -- the 9th fader (master) = CC 56 -> master track volume
local SCENE_STOP_ALL = 7;

-- With Shift, the four arrow buttons move the window. Keys are the track-button index (0-7, i.e.
-- note - trackButtonBase); the value is the direction. Notes 104-107 sit under columns 5-8 and
-- are printed up, down, left, right (checked on the hardware).
local CURSOR = { [4] = "up", [5] = "down", [6] = "left", [7] = "right" };

-- Lighting behaviour = MIDI channel of the pad note on.
local L = { solid = 6, pulse4th = 9, blink16th = 12, blink8th = 13 };
local BTN_OFF, BTN_ON, BTN_BLINK = 0, 1, 2;

-- Clip states (order confirmed by the stock MPK script and mpc-3-ce's Gen1 enum).
local S = { NoSlot = 0, Empty = 1, Ready = 2, WillPlay = 3, Playing = 4, WillStopPlaying = 5,
            WillRecord = 6, Recording = 7, WillStopRecording = 8,
            WillOverdub = 9, Overdubbing = 10, WillStopOverdubbing = 11 };

-- Palette indices (Akai's velocity-to-colour chart) for the fixed state colours.
local P = { black = 0, white = 3, red = 5, orange = 9, green = 21 };

-- The MPC's 27 track/clip colours -> palette index. Taken from Akai's own mpkMiniMkIV.lua
-- (velocityForColour), whose MPK mini IV uses the same 128-colour palette as the APC mini mk2:
-- Akai's hand-picked LED match for each MPC colour. Colours outside this set get the nearest
-- palette colour (nearestPaletteVelocity).
local mpcColourVelocity = {
  [0xFFFFFF] = 2,  [0x00FF00] = 87, [0xFF0000] = 5,  [0xFF6D17] = 96, [0xFF4400] = 60,
  [0xFF8800] = 84, [0xECEC24] = 12, [0xFFD500] = 13, [0xE6FF00] = 109, [0xA2FF00] = 73,
  [0x55FF00] = 75, [0x11FF00] = 88, [0x00FF33] = 29, [0x00FF80] = 33, [0x00FFC4] = 32,
  [0x00F7FF] = 90, [0x00AAFF] = 78, [0x0066FF] = 91, [0xA2A9AD] = 3,  [0x0022FF] = 41,
  [0x5200FF] = 45, [0x6F00FF] = 49, [0xB200FF] = 48, [0xFF00FF] = 53, [0xFF00BB] = 56,
  [0xFF0077] = 57, [0x29B574] = 77 };
local unknownColoursLogged = {};

-- The APC's palette: velocity -> RGB (Akai's protocol doc).
local palette = { [0] =
  0x000000, 0x1E1E1E, 0x7F7F7F, 0xFFFFFF, 0xFF4C4C, 0xFF0000, 0x590000, 0x190000,  -- 0-7
  0xFFBD6C, 0xFF5400, 0x591D00, 0x271B00, 0xFFFF4C, 0xFFFF00, 0x595900, 0x191900,  -- 8-15
  0x88FF4C, 0x54FF00, 0x1D5900, 0x142B00, 0x4CFF4C, 0x00FF00, 0x005900, 0x001900,  -- 16-23
  0x4CFF5E, 0x00FF19, 0x00590D, 0x001902, 0x4CFF88, 0x00FF55, 0x00591D, 0x001F12,  -- 24-31
  0x4CFFB7, 0x00FF99, 0x005935, 0x001912, 0x4CC3FF, 0x00A9FF, 0x004152, 0x001019,  -- 32-39
  0x4C88FF, 0x0055FF, 0x001D59, 0x000819, 0x4C4CFF, 0x0000FF, 0x000059, 0x000019,  -- 40-47
  0x874CFF, 0x5400FF, 0x190064, 0x0F0030, 0xFF4CFF, 0xFF00FF, 0x590059, 0x190019,  -- 48-55
  0xFF4C87, 0xFF0054, 0x59001D, 0x220013, 0xFF1500, 0x993500, 0x795100, 0x436400,  -- 56-63
  0x033900, 0x005735, 0x00547F, 0x0000FF, 0x00454F, 0x2500CC, 0x7F7F7F, 0x202020,  -- 64-71
  0xFF0000, 0xBDFF2D, 0xAFED06, 0x64FF09, 0x108B00, 0x00FF87, 0x00A9FF, 0x002AFF,  -- 72-79
  0x3F00FF, 0x7A00FF, 0xB21A7D, 0x402100, 0xFF4A00, 0x88E106, 0x72FF15, 0x00FF00,  -- 80-87
  0x3BFF26, 0x59FF71, 0x38FFCC, 0x5B8AFF, 0x3151C6, 0x877FE9, 0xD31DFF, 0xFF005D,  -- 88-95
  0xFF7F00, 0xB9B000, 0x90FF00, 0x835D07, 0x392B00, 0x144C10, 0x0D5038, 0x15152A,  -- 96-103
  0x16205A, 0x693C1C, 0xA8000A, 0xDE513D, 0xD86A1C, 0xFFE126, 0x9EE12F, 0x67B50F,  -- 104-111
  0x1E1E30, 0xDCFF6B, 0x80FFBD, 0x9A99FF, 0x8E66FF, 0x404040, 0x757575, 0xE0FFFF,  -- 112-119
  0xA00000, 0x350000, 0x1AD000, 0x074200, 0xB9B000, 0x3F3100, 0xB35F00, 0x4B1502,  -- 120-127
};
local nearestCache = {};

-- The palette colour closest in hue to an RGB colour (not 0). The colour is first scaled up so
-- its brightest component is FF: brightness isn't easily discernable on the pads, so dark palette
-- entries (brightest component below 0x50) are skipped.
-- Distance: squared component differences, weighted 2:4:3 for R:G:B.
local function nearestPaletteVelocity(rgb)
  if nearestCache[rgb] then return nearestCache[rgb]; end
  local r, g, b = (rgb >> 16) & 0xFF, (rgb >> 8) & 0xFF, rgb & 0xFF;
  local top = math.max(r, g, b);
  r, g, b = r * 255 // top, g * 255 // top, b * 255 // top;
  local best, bestDistance = 3, nil;   -- white, if nothing qualifies
  for velocity = 1, 127 do
    local p = palette[velocity];
    local pr, pg, pb = (p >> 16) & 0xFF, (p >> 8) & 0xFF, p & 0xFF;
    if math.max(pr, pg, pb) >= 0x50 then
      local d = 2 * (r - pr) ^ 2 + 4 * (g - pg) ^ 2 + 3 * (b - pb) ^ 2;
      if bestDistance == nil or d < bestDistance then best, bestDistance = velocity, d; end
    end
  end
  nearestCache[rgb] = best;
  return best;
end

local sysexHeader = string.char(0x47, 0x7F, 0x4F);   -- Akai, device 7F, APC mini mk2
local introductionSysex = sysexHeader .. string.char(0x60, 0x00, 0x04, 0x00, 0x00, 0x02, 0x00);

-- Pad-mode sysex: 62 00 01 <mode> (0 Session, 1 Note, 2 Drum), inner bytes (no F0/F7). The APC
-- SENDS this on the Control port when the user switches mode (Shift+Drum/Note). HandleMIDISysex
-- watches for the return to Session (mode 0) so the clip grid can be repainted cleanly.
local padModePrefix = sysexHeader .. string.char(0x62, 0x00, 0x01);
local sessionModeSysex = padModePrefix .. string.char(0x00);

local shiftHeld = false;
local loaded = false;    -- from a completed OnLoad set-up until teardown: listeners, mappings, Show

-- Fader mode (like Ableton's Volume/Pan/Send/Device): Shift + track buttons 1-4 choose what the 8
-- faders control. Faders start OFF so a stray bump can't change anything; Shift + a mode turns that
-- mode on, and Shift + the active mode again turns the faders back off. Shift+Send steps
-- Send 1->2->3->4->off. The master fader is live only while a mode is on. The mode is shown on the
-- track-button LEDs only while Shift is held (so the normal view keeps current-track).
local faderMode = "off";      -- "off" | "volume" | "pan" | "send" | "device"
local sendIndex = 1;          -- which send (1-4) in send mode
local FADER_MODES = { [0] = "volume", [1] = "pan", [2] = "send", [3] = "device" };
local FADER_MODE_COLUMN = { volume = 0, pan = 1, send = 2, device = 3 };

-- Fader takeover: what a fader does while its position differs from the value it controls (after
-- a fader-mode change, a window move, or a change made on the MPC itself).
--   "pickup"  nothing changes until the fader passes the current value (no jump)
--   "scaled"  the value moves as soon as the fader does, from where it is, and meets the fader at
--             the ends of its travel (no jump)
--   "jump"    the value snaps to the fader's position
-- The installer writes the choice to the settings file (loadSettings); without one the default
-- applies. Device mode is always "jump": its faders are mapped straight to Q-Links and never
-- reach the script.
local TAKEOVERS = { pickup = true, scaled = true, jump = true };
local DEFAULT_TAKEOVER = "pickup";
local faderTakeover = DEFAULT_TAKEOVER;
local SETTINGS_NAME = "settings.txt"; -- in the same folder as this script
local TAKEOVER_TOLERANCE = 2 / 127;   -- within two fader steps counts as "on the value"
local masterFader = 8;                -- the 9th fader's index (faders 0-7 are the track faders)
local faderPosition = {};             -- fader 0-8 -> its last known physical position, 0..1

-- Track-button mode (like Ableton's APC mini): Shift + a scene button chooses what the 8 bottom
-- buttons do to each track. Default "clipStop" = a plain bottom-button press stops that track's
-- clips (preferred default here; "select" is the stock default). The mode persists; it is shown
-- on the scene-button LEDs only while Shift is held.
local trackMode = "clipStop"; -- "select" | "clipStop" | "solo" | "mute" | "recArm"
-- Scene row (Shift + scene) -> mode, matching the APC mini mk2 right-column silkscreen,
-- top to bottom: Clip Stop, Solo, Mute, Rec Arm, Select. Row 7 stays Stop All Clips.
local SCENE_MODE = { [0] = "clipStop", [1] = "solo", [2] = "mute", [3] = "recArm", [4] = "select" };

-- Pad mode: the 8x8 grid is either the clip launcher ("clip", default) or a drum player ("drum").
-- Shift + the APC's "Drum" button toggles drum mode (see HandleMIDISysex). In drum mode the
-- bottom-left 4x4 pads play the MPC's current 16-pad bank (via AddNoteToMpcPad) and light up in the
-- kit's pad colours; the other pads are dark. Side buttons and faders keep their meaning. You
-- switch the A/B/C/D bank on the MPC and the 4x4 follows it.
local padMode = "clip";       -- "clip" | "drum" | "note"
local DRUM_PADS = 16;         -- the MPC's current pad bank (a 4x4 quadrant)
local DRUM_CHANNEL = 0;       -- the APC's session-mode pads send on MIDI channel 1 (index 0)
-- MPC pad i (0..15): row = i//4 counting from the bottom, col = i%4 -> the APC's bottom-left 4x4.
local function drumPadNote(i) return (i % 4) + (i // 4) * cols; end
local drumNoteSet = {};
for i = 0, DRUM_PADS - 1 do drumNoteSet[drumPadNote(i)] = true; end
local DRUM_KEY = deviceName .. "/drum";

local ledCache = {};     -- note -> last LED command sent (a string key); only changes are sent

-----------------------------------------------------------------------------------------------
-- Utilities
-----------------------------------------------------------------------------------------------

-- On MPC hardware, print goes to the journal: journalctl -u acvs (timestamped there).
local function log(msg)
  pcall(function() print(deviceName .. ": " .. tostring(msg)); end);
end

-- pcall(fn), with a failure logged the first time only for each label. A call that doesn't work
-- on this MPC (e.g. one marked UNVERIFIED) then shows up once in the journal, and is otherwise
-- ignored. Returns what pcall returns.
local failuresLogged = {};
local function report(label, ok, ...)
  if not ok and not failuresLogged[label] then
    failuresLogged[label] = true;
    log(label .. " failed: " .. tostring((...)));
  end
  return ok, ...;
end
local function try(label, fn) return report(label, pcall(fn)); end

-- The folder the MPC loaded this script from, with its trailing slash; the installer's folder if
-- the MPC doesn't say.
local function scriptFolder()
  local ok, source = pcall(function() return debug.getinfo(1, "S").source; end);
  local folder = ok and type(source) == "string" and source:match("^@(.*/)[^/]*$");
  return folder or "/nvme/MPC Documents/Devices/APC mini mk2/";
end

-- Read settings.txt from the script's folder (the installer writes it; it can be edited by hand).
-- It holds lines like
--     faderTakeover = pickup
-- The MPC gives scripts no way to read a file except loadfile, so the file is read as Lua, in an
-- environment of its own: it can't reach the MPC or this script, and a bare word stands for
-- itself, so the value needs no quotes. No file, a file that doesn't parse or an unknown value
-- leave the default. Each distinct outcome is logged once.
local settingsReported;
local function loadSettings()
  faderTakeover = DEFAULT_TAKEOVER;
  local note;   -- why the default is in use, if it is
  local settings = setmetatable({}, { __index = function(_, name) return name; end });
  -- loadfile returns the file as a function, or nil and a message (no file, or not valid Lua).
  local ok, chunk, err = pcall(loadfile, scriptFolder() .. SETTINGS_NAME, "t", settings);
  if not ok then
    note = "can't read " .. SETTINGS_NAME .. ": " .. tostring(chunk);
  elseif not chunk then
    if tostring(err):find("cannot open", 1, true) then note = "no " .. SETTINGS_NAME;
    else note = SETTINGS_NAME .. " not understood: " .. tostring(err); end
  else
    local ran, runError = pcall(chunk);
    local takeover = rawget(settings, "faderTakeover");
    if type(takeover) == "string" then takeover = takeover:lower(); end
    if not ran then note = SETTINGS_NAME .. " not understood: " .. tostring(runError);
    elseif TAKEOVERS[takeover] then faderTakeover = takeover;
    else note = SETTINGS_NAME .. " needs faderTakeover = pickup, scaled or jump"; end
  end
  local line = "fader takeover: " .. faderTakeover .. (note and (" (default: " .. note .. ")") or "");
  if line ~= settingsReported then settingsReported = line; log(line); end
end

-- Palette LED: behaviour (channel) + palette colour (velocity). Also used for buttons (ch 0).
local function sendLed(note, channel, velocity)
  local key = channel .. ":" .. velocity;
  if ledCache[note] == key then return; end
  ledCache[note] = key;
  apcMiniMk2.midiOut.SendMIDINoteOn(channel, note, velocity, controlPortIndex);
end

-- Pad note <-> window position. APC rows count from the bottom; aperture rows from the top.
local function padNote(col, apertureRow) return col + (rows - 1 - apertureRow) * cols; end
local function padPosition(note) return note % cols, rows - 1 - note // cols; end

local function aperture() return apcMiniMk2.clipMatrixAperture; end

-- Every note and CC the script handles, on channel 0 (MIDI channel 1): OnLoad routes them to the
-- script, teardown routes them back.
local surfaceNotes, surfaceCCs = {}, {};
for note = 0, cols * rows - 1 do surfaceNotes[#surfaceNotes + 1] = note; end
for col = 0, cols - 1 do surfaceNotes[#surfaceNotes + 1] = trackButtonBase + col; end
for row = 0, rows - 1 do surfaceNotes[#surfaceNotes + 1] = sceneButtonBase + row; end
surfaceNotes[#surfaceNotes + 1] = shiftNote;
for fader = 0, cols - 1 do surfaceCCs[#surfaceCCs + 1] = faderCCBase + fader; end
surfaceCCs[#surfaceCCs + 1] = masterFaderCC;

local function routeSurface(toScript)
  local script = apcMiniMk2.mappings.script;
  for _, note in ipairs(surfaceNotes) do
    if toScript then script.AddNoteToScript(0, note); else script.RemoveNoteToScript(0, note); end
  end
  for _, cc in ipairs(surfaceCCs) do
    if toScript then script.AddCCToScript(0, cc); else script.RemoveCCToScript(0, cc); end
  end
end
local function clip(col, row) return aperture().clipProperties[col][row]; end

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

-----------------------------------------------------------------------------------------------
-- State -> LED
-----------------------------------------------------------------------------------------------

-- Returns channel (behaviour), velocity (palette colour) for one clip slot. Selection is not
-- shown: the MPC screen shows it but I found brightness levels to be too subtle to mark it on
-- the APC.
local function clipLed(state, argb)
  if state == S.NoSlot or state == S.Empty then
    return L.solid, P.black;
  elseif state == S.Ready then
    -- A ready clip must never look empty: with no colour (0) it shows white.
    local rgb = (argb or 0) & 0xFFFFFF;
    if rgb == 0 then return L.solid, P.white; end
    local velocity = mpcColourVelocity[rgb];
    if velocity then return L.solid, velocity; end
    velocity = nearestPaletteVelocity(rgb);
    if not unknownColoursLogged[rgb] then
      unknownColoursLogged[rgb] = true;
      log(string.format("clip colour %08X not in the MPC colour table: palette %d", argb, velocity));
    end
    return L.solid, velocity;
  elseif state == S.WillPlay then            return L.blink8th, P.green;
  elseif state == S.Playing then             return L.pulse4th, P.green;
  elseif state == S.WillStopPlaying then     return L.blink16th, P.green;
  elseif state == S.WillRecord then          return L.blink8th, P.red;
  elseif state == S.Recording then           return L.pulse4th, P.red;
  elseif state == S.WillStopRecording then   return L.blink16th, P.red;
  elseif state == S.WillOverdub then         return L.blink8th, P.orange;
  elseif state == S.Overdubbing then         return L.pulse4th, P.orange;
  elseif state == S.WillStopOverdubbing then return L.blink16th, P.orange;
  end
  return L.solid, P.black; -- unknown state: dark rather than wrong
end

local function updatePad(col, row)
  local c = clip(col, row);
  local channel, velocity = clipLed(c.State.value, c.Colour.value);
  sendLed(padNote(col, row), channel, velocity);
end

-- Drum mode: paint pad i (0..15) from the MPC pad's colour. (There's no hit flash: MPC OS
-- 3.10.1 exposes no listenable press state on mpc.controlSurface.pads[i].)
local function updateDrumPad(i)
  local note = drumPadNote(i);
  local ok, argb = try("pad.Colour", function() return mpc.controlSurface.pads[i].Colour.value; end);
  local rgb = ok and ((argb or 0) & 0xFFFFFF) or 0;
  if rgb == 0 then
    sendLed(note, L.solid, P.black);      -- no sample / no colour -> dark
  else
    sendLed(note, L.solid, mpcColourVelocity[rgb] or nearestPaletteVelocity(rgb));
  end
end

-- The window column of the MPC's current track, or nil when the current track is outside the
-- window or isn't a normal track. currentTrack.Index counts normal tracks first, then master
-- tracks (as the stock MPK script reads it); normal track i is clip-matrix column i.
local function currentTrackColumn()
  local ok, col = try("currentTrack.Index", function()
    local index = mpc.tracks.currentTrack.Index.value;
    if index >= mpc.tracks.normalTracks.Count.value then return nil; end
    return aperture().ToLocalColumn(index);
  end);
  if ok and col and col >= 0 then return col; end
  return nil;
end

-- Track button LEDs. Normally the current track's button is on, the others off. While Shift is
-- held the row becomes the fader-mode layer: buttons 1-4 show Volume/Pan/Send/Device with the
-- active mode lit (buttons 5-8 are the window arrows, momentary, left dark).
-- Any clip in window column `col` playing, recording or queued (so it can be stopped)?
local function columnActive(col)
  for row = 0, rows - 1 do
    local s = clip(col, row).State.value;
    if s and s >= S.WillPlay then return true; end
  end
  return false;
end

-- Is window column `col`'s button lit in the active track-button mode?
local function trackButtonLit(col, current)
  if trackMode == "select" then return col == current; end
  if trackMode == "clipStop" then return columnActive(col); end
  local _, t = windowTrack(col);
  if not t then return false; end
  if trackMode == "mute" then return trackFlag(t, "Mute"); end
  if trackMode == "solo" then return trackFlag(t, "Solo"); end
  if trackMode == "recArm" then return trackFlag(t, "RecArm"); end
  return false;
end

-- Track button LEDs. While Shift is held the row is the fader-mode layer (Volume/Pan/Send/Device,
-- active lit; 5-8 arrows left dark). Otherwise each button shows its track's state in the active
-- track-button mode: select = current track, mute/solo/recArm = flagged tracks, clipStop = tracks
-- with an active clip. The APC's side buttons are single-colour, so the mode says what "lit" means.
local function updateTrackButtons()
  if shiftHeld then
    local activeCol = FADER_MODE_COLUMN[faderMode];
    for col = 0, cols - 1 do
      sendLed(trackButtonBase + col, 0, col == activeCol and BTN_ON or BTN_OFF);
    end
    return;
  end
  local current = currentTrackColumn();
  for col = 0, cols - 1 do
    sendLed(trackButtonBase + col, 0, trackButtonLit(col, current) and BTN_ON or BTN_OFF);
  end
end

-- Scene button LED. sceneProperties[row].State uses the clip-state enum, and covers the whole
-- scene, including tracks outside the 8-column window.
local function updateSceneButton(row)
  if shiftHeld then
    -- Shift layer: the scene column is the track-button mode selector, the active mode lit.
    sendLed(sceneButtonBase + row, 0, (SCENE_MODE[row] == trackMode) and BTN_ON or BTN_OFF);
    return;
  end
  local ok, s = try("sceneProperties.State", function() return aperture().sceneProperties[row].State.value; end);
  local led = BTN_OFF;
  if ok and s then
    if s == S.WillPlay or s == S.WillStopPlaying then led = BTN_BLINK;
    elseif s == S.Playing then led = BTN_ON; end
  end
  sendLed(sceneButtonBase + row, 0, led);
end

local function updateSceneButtons()
  for row = 0, rows - 1 do updateSceneButton(row); end
end

-- Paint the pad grid for the current pad mode: the clip window, or the drum pads (rest dark).
local function refreshPads()
  if padMode == "note" then return; end   -- the APC self-lights its Note-mode scale; leave it
  if padMode == "drum" then
    for note = 0, cols * rows - 1 do
      if not drumNoteSet[note] then sendLed(note, L.solid, P.black); end
    end
    for i = 0, DRUM_PADS - 1 do updateDrumPad(i); end
  else
    for col = 0, cols - 1 do
      for row = 0, rows - 1 do updatePad(col, row); end
    end
  end
end

local function refreshAll()
  refreshPads();
  updateTrackButtons();
  for row = 0, rows - 1 do updateSceneButton(row); end
end

-- Forget what the APC is believed to show and send every LED again.
local function repaintAll()
  ledCache = {};
  refreshAll();
end

-- Every pad one solid colour and every button the same: the start-up flash (white, or red with
-- no clip workflow) and the dark at unload.
local function fillAll(padColour, buttonLed)
  local out = apcMiniMk2.midiOut;
  for note = 0, cols * rows - 1 do out.SendMIDINoteOn(L.solid, note, padColour, controlPortIndex); end
  for col = 0, cols - 1 do out.SendMIDINoteOn(0, trackButtonBase + col, buttonLed, controlPortIndex); end
  for row = 0, rows - 1 do out.SendMIDINoteOn(0, sceneButtonBase + row, buttonLed, controlPortIndex); end
  ledCache = {};
end

-- Mute/Solo/RecArm listeners on the eight tracks under the window, so the track-button LEDs follow
-- changes made on the MPC itself. Those tracks are global, so these listeners are re-registered
-- whenever the window moves (unlike the clip listeners, which sit on fixed window-local slots).
local mixerListened = {};
local MIX_KEY = deviceName .. "/mix";
local function clearMixerListeners()
  for _, t in ipairs(mixerListened) do
    try("mix:stopListening", function()
      t.Mute:stopListening(MIX_KEY); t.Solo:stopListening(MIX_KEY); t.RecArm:stopListening(MIX_KEY);
    end);
  end
  mixerListened = {};
end
local function registerMixerListeners()
  clearMixerListeners();
  for col = 0, cols - 1 do
    local _, t = windowTrack(col);
    if t then
      local function changed() if not shiftHeld then updateTrackButtons(); end end
      if (try("mix:listen", function()
        t.Mute:listen(changed, MIX_KEY); t.Solo:listen(changed, MIX_KEY); t.RecArm:listen(changed, MIX_KEY);
      end)) then mixerListened[#mixerListened + 1] = t; end
    end
  end
end

-- The window moved: the eight window tracks changed, so re-bind the mixer listeners, then repaint.
local function windowMoved()
  registerMixerListeners();
  refreshAll();
end

-----------------------------------------------------------------------------------------------
-- Listeners: one per clip property and scene state. Re-registered on load only; moving the
-- aperture changes which global clips the same local properties refer to.
-----------------------------------------------------------------------------------------------

local function registerListeners()
  for col = 0, cols - 1 do
    for row = 0, rows - 1 do
      local c = clip(col, row);
      local function changed()
        if padMode == "clip" then updatePad(col, row); end
        if not shiftHeld and trackMode == "clipStop" then updateTrackButtons(); end
      end
      c.State:listen(changed, deviceName);
      c.Colour:listen(changed, deviceName);
    end
  end
  for row = 0, rows - 1 do
    try("sceneProperties.State:listen", function()
      aperture().sceneProperties[row].State:listen(function() updateSceneButton(row); end, deviceName);
    end);
  end
  -- UNVERIFIED: currentTrack.Index as a listenable property. The stock MPK script listens to
  -- Name instead, which also changes with the current track (unless two tracks share a name).
  try("currentTrack.Index:listen", function() mpc.tracks.currentTrack.Index:listen(updateTrackButtons, deviceName); end);
  try("currentTrack.Name:listen", function() mpc.tracks.currentTrack.Name:listen(updateTrackButtons, deviceName); end);
  -- UNVERIFIED: OriginX/OriginY as listenable properties. The refresh after each move in page()
  -- covers the case where they are not listenable.
  try("OriginX:listen", function() aperture().OriginX:listen(windowMoved, deviceName); end);
  try("OriginY:listen", function() aperture().OriginY:listen(windowMoved, deviceName); end);
end

local function clearListeners()
  for col = 0, cols - 1 do
    for row = 0, rows - 1 do
      local c = clip(col, row);
      c.State:stopListening(deviceName);
      c.Colour:stopListening(deviceName);
    end
  end
  for row = 0, rows - 1 do
    try("sceneProperties.State:stopListening", function() aperture().sceneProperties[row].State:stopListening(deviceName); end);
  end
  try("currentTrack.Index:stopListening", function() mpc.tracks.currentTrack.Index:stopListening(deviceName); end);
  try("currentTrack.Name:stopListening", function() mpc.tracks.currentTrack.Name:stopListening(deviceName); end);
  try("OriginX:stopListening", function() aperture().OriginX:stopListening(deviceName); end);
  try("OriginY:stopListening", function() aperture().OriginY:stopListening(deviceName); end);
end

-----------------------------------------------------------------------------------------------
-- Faders -> track volume / pan / send, master volume
-----------------------------------------------------------------------------------------------

-- The normal-track list is indexed like clip-matrix columns while ActiveMatrix is "Normal"
-- (the stock MPK script relies on the same correspondence). Returns nil past the last track.
local function trackForFader(fader)
  local global = aperture().ToGlobalColumn(fader);
  if global == nil or global < 0 or global >= mpc.tracks.normalTracks.Count.value then return nil; end
  return mpc.tracks.normalTracks[global];
end

-- Device fader mode maps the 8 fader CCs straight to the current track's Q-Links (plugin params):
-- the MPC sets each Q-Link to the fader's value directly (smooth), instead of nudging the on-screen
-- knob. Entering Device mode swaps the fader CCs off the script and onto the Q-Links; leaving swaps
-- them back. A CC maps to the script OR a Q-Link, never both, so each side removes the other.
local function applyFaderRouting(toQlink)
  local q = apcMiniMk2.mappings.controlSurface and apcMiniMk2.mappings.controlSurface.qlinks;
  if not q then return; end    -- no Q-Link mapping API: leave the faders on the script
  local script = apcMiniMk2.mappings.script;
  for fader = 0, cols - 1 do
    local cc = faderCCBase + fader;
    if toQlink then
      try("RemoveCCToScript(dev)", function() script.RemoveCCToScript(0, cc); end);
      try("AddAbsoluteCCToQLink", function() q.AddAbsoluteCCToQLink(0, cc, fader); end);
    else
      try("RemoveAbsoluteCCToQLink", function() q.RemoveAbsoluteCCToQLink(0, cc); end);
      try("AddCCToScript(dev)", function() script.AddCCToScript(0, cc); end);
      faderPosition[fader] = nil;   -- the script didn't see it move while it was on a Q-Link
    end
  end
end

-- The track and property name a fader controls in the current fader mode. The 9th fader is always
-- the master track's volume, like Ableton's master fader (masterTracks[0] is the main master, the
-- same object shape as a normal track). Nothing in Device mode: those faders are on the Q-Links.
local function faderTarget(fader)
  if fader == masterFader then
    local masters = mpc.tracks.masterTracks;
    return masters and masters[0], "Volume";
  end
  if faderMode == "volume" then return trackForFader(fader), "Volume";
  elseif faderMode == "pan" then return trackForFader(fader), "Pan";
  elseif faderMode == "send" then return trackForFader(fader), "Send" .. sendIndex;
  end
end

local function clamp01(x) return math.max(0, math.min(1, x)); end

-- A property's value as a fader position, 0..1, and back. MPC track Volume is a LINEAR gain in
-- 0..1, but its on-screen faders use a 'square' law (the read-only VolumeDB property documents
-- this), so a linear write feels on/off - the whole top of the travel sits within a few dB of
-- unity. A volume is therefore the fader position squared; pan and sends are the position itself.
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

-- The fader-takeover rule. A fader moved from `prev` (nil when its position isn't known yet) to
-- `p` while the value it controls sits at `cur`, all as fader positions 0..1. Returns the
-- position to write, or nil to leave the value alone.
local function takeoverPosition(p, prev, cur)
  if faderTakeover == "jump" then return p; end
  if faderTakeover == "scaled" then
    -- Move the value by the same share of its remaining range as the fader moved of its
    -- remaining travel, so both reach the end together. In sync, this is just p.
    if prev == nil or p == prev then return nil; end
    if p > prev then return cur + (1 - cur) * (p - prev) / (1 - prev); end
    return cur * p / prev;
  end
  -- pickup: follow the fader once it is on the value, or passes it.
  if math.abs(p - cur) <= TAKEOVER_TOLERANCE then return p; end                       -- landed on it
  if prev == nil then return nil; end
  if math.abs(prev - cur) <= TAKEOVER_TOLERANCE then return p; end                    -- was on it
  if (prev - cur) * (p - cur) <= 0 then return p; end                                 -- passed it
  return nil;
end

-- A fader moved (fader 0-7, or masterFader; value 0-127). Its position is noted even when it
-- controls nothing, so that takeover knows where the fader is once it does.
local function handleFader(fader, value)
  local p, prev = value / 127, faderPosition[fader];
  faderPosition[fader] = p;
  if faderMode == "off" then return; end      -- faders (and the master) are live only in a mode
  local track, name = faderTarget(fader);
  if not track then return; end               -- Device mode, or no track in that column
  local label = (fader == masterFader and "master " or "fader ") .. name;
  try(label, function()
    local property, isVolume = track[name], name == "Volume";
    local position = p;
    if faderTakeover ~= "jump" then
      -- A value that can't be read can't be picked up: fall back to jump for that parameter.
      local ok, cur = report(label .. " read", pcall(readPosition, property, isVolume));
      if ok then position = takeoverPosition(p, prev, cur); end
    end
    if position then writePosition(property, isVolume, position); end
  end);
end

-----------------------------------------------------------------------------------------------
-- Actions
-----------------------------------------------------------------------------------------------

-- Move the window by one row or column.  At the edge of the matrix they do nothing.
local function page(dir)
  local a = aperture();
  if dir == "left" then a.MoveLeft(1); elseif dir == "right" then a.MoveRight(1);
  elseif dir == "up" then a.MoveUp(1); elseif dir == "down" then a.MoveDown(1); end
  windowMoved();
end

local function handlePad(note)
  if padMode ~= "clip" then return; end   -- drum pads are inert; note-mode pad notes are unmapped
  local col, row = padPosition(note);
  local a = aperture();
  a.SelectClip(col, row);         -- always, as the stock MPK script does, so edit views follow
  if not shiftHeld then a.TriggerClip(col, row); end   -- shift + pad: select only
end

-- Shift + Volume/Pan/Send/Device (track buttons 1-4) selects the fader mode. Pressing Send again
-- (while already in send mode) cycles Send 1->2->3->4.
local function setFaderMode(idx)
  local mode = FADER_MODES[idx];
  if not mode then return; end
  local wasDevice = (faderMode == "device");
  if mode == "send" then
    -- Send steps 1->2->3->4->off; coming from any other state it starts at Send 1.
    if faderMode == "send" then
      if sendIndex >= 4 then faderMode = "off"; else sendIndex = sendIndex + 1; end
    else
      faderMode, sendIndex = "send", 1;
    end
  else
    -- Volume/Pan/Device toggle: selecting the active mode again turns the faders off.
    faderMode = (faderMode == mode) and "off" or mode;
  end
  if faderMode == "device" and not wasDevice then applyFaderRouting(true);
  elseif wasDevice and faderMode ~= "device" then applyFaderRouting(false); end
  log("fader mode: " .. faderMode .. (faderMode == "send" and (" " .. sendIndex) or ""));
  updateTrackButtons();
end

-- A plain press of a bottom button applies the active track-button mode to that track's column.
local function applyTrackButton(col)
  if trackMode == "select" then
    aperture().SelectTrack(col);                 -- make it the MPC's current track (unchanged)
  elseif trackMode == "clipStop" then
    try("StopClipsOnTrack", function() aperture().StopClipsOnTrack(col); end);  -- best-effort
  else
    local _, t = windowTrack(col);
    if not t then return; end
    if trackMode == "mute" then
      try("SetMute", function() t.SetMute(not trackFlag(t, "Mute")); end);
    elseif trackMode == "solo" then
      try("SetSolo", function() t.SetSolo(not trackFlag(t, "Solo")); end);
    elseif trackMode == "recArm" then
      try("SetRecArm", function() t.SetRecArm(not trackFlag(t, "RecArm")); end);
    end
  end
  if not shiftHeld then updateTrackButtons(); end
end

local function handleTrackButton(idx)      -- idx 0-7 within the 8 track buttons
  if not shiftHeld then
    applyTrackButton(idx);                 -- plain: apply the active track-button mode
  elseif idx <= 3 then
    setFaderMode(idx);                     -- shift + Volume/Pan/Send/Device: pick the fader mode
  elseif CURSOR[idx] then
    page(CURSOR[idx]);                     -- shift + arrow (buttons 5-8): move the window by 1
  end
end

local function handleSceneButton(row)
  if shiftHeld then
    if row == SCENE_STOP_ALL then
      mpc.clipMatrix.StopAllClips();
    elseif SCENE_MODE[row] then
      trackMode = SCENE_MODE[row];          -- shift + Clip Stop/Solo/Mute/Rec Arm/Select
      log("track mode: " .. trackMode);
      updateTrackButtons();
      updateSceneButtons();                 -- reflect the new mode on the scene LEDs (shift held)
    end
  else
    aperture().TriggerRow(row);
  end
end

-----------------------------------------------------------------------------------------------
-- Drum mode: the pads play the MPC's current pad bank
-----------------------------------------------------------------------------------------------

-- Listen to each of the 16 MPC pads' colour so the drum pads track the loaded kit. Registered on
-- entering drum mode, cleared on leaving.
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

-- Route the 16 drum pads to the MPC's current pad bank (play the kit), or back to the script (clip
-- launcher). A note maps to the script OR to a pad, never both, so each side removes the other.
local function enterDrumMode()
  local m = apcMiniMk2.mappings;
  for i = 0, DRUM_PADS - 1 do
    local note = drumPadNote(i);
    try("RemoveNoteToScript(drum)", function() m.script.RemoveNoteToScript(DRUM_CHANNEL, note); end);
    try("AddNoteToMpcPad", function() m.pads.AddNoteToMpcPad(DRUM_CHANNEL, note, i); end);
  end
  padMode = "drum";
  registerDrumListeners();
  log("pad mode: drum");
end

local function exitDrumMode()
  clearDrumListeners();
  local m = apcMiniMk2.mappings;
  for i = 0, DRUM_PADS - 1 do
    local note = drumPadNote(i);
    try("RemoveNoteToMpcPad", function() m.pads.RemoveNoteToMpcPad(DRUM_CHANNEL, note); end);
    try("AddNoteToScript(drum)", function() m.script.AddNoteToScript(DRUM_CHANNEL, note); end);
  end
  padMode = "clip";
  log("pad mode: clip");
end

-- Native Note mode: the APC plays a scale layout and self-lights it, sending melodic notes on its
-- "Notes" port. The MPC claims BOTH APC ports for this script (the .ini port match can't stop that),
-- so those notes hit our clip-launch mapping (they fall in the 0-63 pad range) and would launch
-- clips. To let them PLAY the current track instead, unmap all 64 pad notes while in Note mode:
-- an unmapped note is not consumed, so it falls through to the MPC's normal routing (Notes port ->
-- TRACK -> the track's instrument), the same way the factory MPK's keybed notes reach the track.
-- Re-map them on the way back to Session. The side buttons/faders stay mapped and keep working.
local function enterNoteMode()
  local m = apcMiniMk2.mappings;
  for note = 0, cols * rows - 1 do
    try("RemoveNoteToScript(note)", function() m.script.RemoveNoteToScript(0, note); end);
  end
  padMode = "note";
  log("pad mode: note (native)");
end

local function exitNoteMode()
  local m = apcMiniMk2.mappings;
  for note = 0, cols * rows - 1 do
    try("AddNoteToScript(note)", function() m.script.AddNoteToScript(0, note); end);
  end
  padMode = "clip";
  log("pad mode: clip");
end

local function leavePadMode()   -- back to the plain clip launcher from drum or note mode
  if padMode == "drum" then exitDrumMode();
  elseif padMode == "note" then exitNoteMode(); end
end

-----------------------------------------------------------------------------------------------
-- MPC entry points
-----------------------------------------------------------------------------------------------

function apcMiniMk2.HandleMIDINoteOn(channel, note, velocity)
  if velocity == 0 then return apcMiniMk2.HandleMIDINoteOff(channel, note, velocity); end
  if note == shiftNote then shiftHeld = true; updateTrackButtons(); updateSceneButtons();
  elseif note < cols * rows then handlePad(note);
  elseif note >= trackButtonBase and note < trackButtonBase + cols then handleTrackButton(note - trackButtonBase);
  elseif note >= sceneButtonBase and note < sceneButtonBase + rows then handleSceneButton(note - sceneButtonBase);
  end
end

-- Shift + Drum/Note make the APC emit a pad-mode sysex (see HandleMIDISysex) that drives the
-- drum-mode toggle; the note-off here just ends the Shift layer.
function apcMiniMk2.HandleMIDINoteOff(channel, note, velocity)
  if note == shiftNote then
    shiftHeld = false;
    repaintAll();
  end
end

function apcMiniMk2.HandleMIDICC(channel, cc, value)
  if cc >= faderCCBase and cc < faderCCBase + cols then handleFader(cc - faderCCBase, value);
  elseif cc == masterFaderCC then handleFader(masterFader, value);
  end
end

-- Pad-mode handler. The APC announces its own pad-mode changes as sysex 47 7F 4F 62 00 01 <mode>
-- (no F0/F7, mode 1 Note / 2 Drum) on the Control port when the user presses Shift+Note/Drum.
--   Drum (2): the APC's native Drum mode is useless (dark pads, fixed notes), so we snap it back to
--             Session to keep LED control and toggle OUR drum pad mode instead.
--   Note (1): the APC's native Note mode is good on its own (it self-lights a scale grid and plays
--             melodic notes on the "Notes" port, routed to the current MPC track), so we let it
--             stick; we only make sure our drum mode is off, and leave the APC's scale LEDs alone.
--   Session (0): the user left Note/Drum (or our own forced-Session echo) -> repaint the clip grid.
-- Needs SetHandleSysex(true) (OnLoad).
function apcMiniMk2.HandleMIDISysex(sysexChars)
  if not loaded then return; end
  if #sysexChars == #sessionModeSysex and sysexChars:sub(1, #padModePrefix) == padModePrefix then
    local mode = sysexChars:byte(#sysexChars);
    if mode == 2 then
      -- Shift+Drum: snap the APC back to Session (keep LED control) and toggle OUR drum pad mode.
      apcMiniMk2.midiOut.SendMIDISysex(sessionModeSysex, controlPortIndex);
      if padMode == "drum" then exitDrumMode(); else leavePadMode(); enterDrumMode(); end
      repaintAll();
    elseif mode == 1 then
      -- Shift+Note: let the APC run its own Note mode; unmap the pads so the notes play the track.
      leavePadMode();
      enterNoteMode();
    else
      -- mode 0 = Session. Meaningful only when the user left the APC's native Note mode; while in
      -- drum mode a mode-0 is just our own forced-Session echo, so keep drum mode untouched.
      if padMode == "note" then exitNoteMode(); repaintAll();
      elseif padMode == "clip" then repaintAll(); end
    end
  end
end

-- One-shot, shortly after load: the first messages after a USB MIDI port opens can be lost, so
-- introduce and repaint again once the port has settled.
local settleDelayMs = 1000;  -- also how long the start-up flash stays visible

local function stopTimer() try("timer.Stop", function() apcMiniMk2.timer.Stop(); end); end

-- The introduction goes first. If a listener sent an LED note just before this, the two could be
-- packed together and the APC would ignore this copy; the one sent at OnLoad still stands.
function apcMiniMk2.HandleTimer()
  stopTimer();
  apcMiniMk2.midiOut.SendMIDISysex(introductionSysex, controlPortIndex);
  repaintAll();
end

-- Undo what OnLoad set up after the clip-workflow check. Only runs if that set-up happened:
-- without the clip workflow, the clip properties may not exist at all.
local function teardown()
  if not loaded then return; end
  loaded = false;
  clearListeners();
  clearMixerListeners();
  leavePadMode();   -- restore the pads' script mappings (drum or native-note) before unrouting
  if faderMode == "device" then applyFaderRouting(false); end   -- faders back on the script
  routeSurface(false);
  try("SetHandleSysex off", function() apcMiniMk2.mappings.script.SetHandleSysex(false); end);
  try("clipMatrixAperture.Hide", function() aperture().Hide(); end);
end

function apcMiniMk2.OnLoad()
  -- Loading again without an unload in between starts from scratch.
  stopTimer();
  teardown();

  -- Introduction first.
  apcMiniMk2.midiOut.SendMIDISysex(introductionSysex, controlPortIndex);
  -- Start-up signal: all pads white for settleDelayMs, then the real clip state (HandleTimer).
  fillAll(P.white, BTN_ON);

  local ok, clipWorkflow = try("mpc.features.UseClipWorkflow", function() return mpc.features.UseClipWorkflow.value; end);
  if not ok or not clipWorkflow then
    fillAll(P.red, BTN_ON);   -- red pads = loaded, but no clip matrix to show
    if ok then log("clip workflow not available on this MPC"); end
    return;
  end

  shiftHeld = false;
  loaded = true;
  loadSettings();        -- again, so an edited settings.txt applies when the APC is replugged
  faderPosition = {};    -- the faders may have moved while the APC was away

  local a = aperture();
  a.SetColumns(cols);
  a.SetRows(rows);
  a.SetFollowsTUI(false);
  a.SetFollowsTUIActiveMatrix(false);
  a.ActiveMatrix.value = "Normal";
  a.SetLabel("APC mini mk2");
  a.MoveToColumn(0);
  a.MoveToRow(0);
  try("clipMatrixAperture.Show", function() a.Show(); end);

  routeSurface(true);
  try("SetHandleSysex", function() apcMiniMk2.mappings.script.SetHandleSysex(true); end);

  registerListeners();
  registerMixerListeners();
  -- The first real paint happens in HandleTimer, after the white flash. If the timer cannot be
  -- started, paint now instead so the pads still show the clip state.
  if not try("timer.Start", function() apcMiniMk2.timer.Start(settleDelayMs); end) then repaintAll(); end
  log("ready");
end

function apcMiniMk2.OnUnload()
  stopTimer();
  teardown();      -- listeners first, so nothing repaints after the LEDs go dark
  fillAll(P.black, BTN_OFF);
end

-- Runs when the MPC reads this file, before any APC is attached: proves the file was found and
-- accepted (folder location and checksum are right), independently of the port-name match. The
-- settings are read here too, so the log shows the fader takeover in use without an APC attached.
log("script file loaded");
loadSettings();
