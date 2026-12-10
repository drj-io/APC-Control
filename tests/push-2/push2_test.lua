-- Push 2: loads the real push2.lua against the stubbed MPC (tests/lib/mpc_stub.lua).
-- Run from anywhere: lua tests/push-2/push2_test.lua   (or tests/run.sh push-2)
local root = (arg and arg[0] or ""):match("^(.*)/tests/") or ".";
local stub = dofile(root .. "/tests/lib/mpc_stub.lua");
local suite = stub.suite();
local test, check, equal = suite.test, suite.check, suite.equal;

local SCRIPT = root .. "/controllers/push-2/push2.lua";

-- Palette indices and channels the script uses (see push2.lua).
local OFF, GREY, WHITE, GREEN, GREEN_DIM, RED, RED_DIM, ORANGE, ORANGE_DIM, BLUE, BLUE_DIM, PLAY = 52, 53, 54, 55, 56, 57, 58, 59, 60, 61, 62, 63;
local DIM = 27;      -- an MPC colour's dim copy is this far above it in the palette
local PULSE, BLINK16, BLINK8 = 9, 12, 13;
local READY, WILL_PLAY, PLAYING, WILL_STOP, RECORDING = 2, 3, 4, 5, 7;
local CC = { swing = 15, scale = 58, lower = 20, stopClip = 29, setup = 30, layout = 31, scene = 36, left = 44, right = 45, select = 48, shift = 49,
             note = 50, session = 51, mute = 60, solo = 61, pageRight = 63, encoder = 71, master = 79,
             tempo = 14, play = 85, record = 86, upper = 102, undo = 119, metronome = 9, tapTempo = 3,
             automate = 89, browse = 111 };

-- A fake MPC with the script loaded, the Push "plugged in" and the settle timer fired.
local function start(options)
  local env = stub.new(options);
  local push2 = env:load(SCRIPT, "push2");
  push2.OnLoad();
  env:tick();
  return env, push2;
end

local function noFailures(env)
  local failures = env:failures();
  check(#failures == 0, "the script logged: " .. table.concat(failures, " | "));
  check(#env.routeErrors == 0, "routing: " .. table.concat(env.routeErrors, " | "));
end

test("loads without io/os, creates no globals, reports itself", function()
  local env = stub.new();
  env:load(SCRIPT, "push2");
  equal(#env.globals, 0, "globals created (" .. table.concat(env.globals, ",") .. ")");
  check(env.logs[1] == "push2: script file loaded", "first log line: " .. tostring(env.logs[1]));
  equal(env.logs[2], "push2: settings: theme studio, play colour theme, keys C Major, chromatic (no settings.txt)", "second log line");
  equal(env:countRoutes(), 0, "routes before a Push is attached");
end);

test("OnLoad routes the surface; OnUnload and a second OnLoad leave nothing behind", function()
  local env, push2 = start();
  noFailures(env);
  -- 64 pads + 12 touch notes on the script; tap tempo on the MPC's control
  local notes = 0;
  for key, route in pairs(env.routes) do if key:find("^note:") and route.target == "script" then notes = notes + 1; end end
  equal(notes, 76, "notes routed to the script");
  equal(env.routes["cc:0:3"].target, "control", "tap tempo target");
  equal(env.routes["cc:0:3"].control, "Tap Tempo", "tap tempo control name");
  check(env.routes["cc:0:64"] == nil and env.routes["cc:0:69"] == nil, "the pedal CCs must stay unmapped");
  local routes, listeners = env:countRoutes(), env.listenerCount;
  check(listeners > 128, "clip listeners registered");

  push2.OnLoad(); env:tick();           -- plugged in again without an unload
  equal(env:countRoutes(), routes, "routes after a second OnLoad");
  equal(env.listenerCount, listeners, "listeners after a second OnLoad");
  noFailures(env);

  push2.OnUnload();
  equal(env:countRoutes(), 0, "routes after OnUnload");
  equal(env.listenerCount, 0, "listeners after OnUnload");
  equal(env.timerMs, nil, "timer after OnUnload");
  noFailures(env);
end);

test("no clip workflow: red pads, nothing routed, input ignored", function()
  local env, push2 = start({ clipWorkflow = false });
  equal(env:countRoutes(), 0, "routes");
  local _, colour = env:lastSent("note", 36);
  equal(colour, 127, "pad colour (the Push's default red)");
  push2.HandleMIDINoteOn(0, 36, 100);
  push2.HandleMIDICC(0, CC.play, 127);
  equal(#env.calls, 0, "MPC calls");
  push2.OnUnload();
end);

test("palette: 66 entries, 8-bit values split 7+1, then reapplied before the first paint", function()
  local env = stub.new();
  local push2 = env:load(SCRIPT, "push2");
  push2.OnLoad();
  env:clearSent();
  env:tick();
  local header = string.char(0x00, 0x21, 0x1D, 0x01, 0x01);
  local entries, reapplyAt, firstLedAt = {}, nil, nil;
  for i, m in ipairs(env.sent) do
    if m.kind == "sysex" then
      equal(m.bytes:sub(1, 5), header, "sysex header");
      if m.bytes:byte(6) == 0x03 then equal(#m.bytes, 15, "palette message length"); entries[m.bytes:byte(7)] = m.bytes;
      elseif m.bytes:byte(6) == 0x05 then reapplyAt = i; end
    elseif not firstLedAt then firstLedAt = i; end
  end
  local count = 0;
  for index in pairs(entries) do
    count = count + 1;
    check(index >= 52 and index <= 117, "palette index " .. index .. " outside the script's range");
  end
  equal(count, 66, "palette entries (12 fixed colours + 27 MPC colours, full and dim)");
  equal(entries[PLAY]:sub(8), string.char(0x7F, 1, 0x7F, 1, 0x7F, 1, 0x7F, 1), "the play colour is white by default");
  check(reapplyAt and firstLedAt and reapplyAt < firstLedAt, "reapply must come before the LEDs");
  -- white = FF FF FF, white FF: each FF is sent as 7F 01
  equal(entries[WHITE]:sub(8), string.char(0x7F, 1, 0x7F, 1, 0x7F, 1, 0x7F, 1), "white entry");
  -- the first MPC colour's dim copy is 27 above it
  check(entries[64] and entries[64 + 27], "MPC colour entries");
end);

test("pads map to the clip window: top-left pad is clip (0,0); Select selects only", function()
  local env = start();
  env:note(92, 100);                    -- top row, first column
  env:note(36, 100);                    -- bottom-left
  env:note(99, 100);                    -- top-right
  local got = table.concat(env.calls, "; ");
  check(got:find("aperture.SelectClip 0 0; aperture.TriggerClip 0 0", 1, true), got);
  check(got:find("aperture.SelectClip 0 7; aperture.TriggerClip 0 7", 1, true), got);
  check(got:find("aperture.SelectClip 7 0; aperture.TriggerClip 7 0", 1, true), got);
  env.calls = {};
  env:cc(CC.select, 127); env:note(37, 100); env:cc(CC.select, 0);
  equal(table.concat(env.calls, "; "), "aperture.SelectClip 1 7", "with Select held");
  env.calls = {};
  env:note(37, 0);                      -- a release does nothing
  equal(#env.calls, 0, "calls on pad release");
end);

test("clip LEDs follow state and colour; unchanged state sends nothing", function()
  local env = start();
  local c = env.aperture.clipProperties[2][7];     -- column 2, bottom row = note 38
  env:clearSent();
  c.Colour.value = 0xFF00FF00;          -- the MPC's second colour -> palette 65
  equal(#env.sent, 0, "an empty slot's colour alone changes nothing");
  c.State.value = READY;
  local channel, colour = env:lastSent("note", 38);
  equal(channel, 0, "ready: channel"); equal(colour, 65, "ready: colour");
  equal(#env.sent, 1, "ready: one message");

  env:clearSent();
  c.State.value = PLAYING;              -- the clip's colour on channel 0, then the pulse to the play colour
  equal(#env.sent, 2, "playing: two messages");
  equal(env.sent[1].channel, 0, "playing: first channel"); equal(env.sent[1].value, 65, "playing: from the clip's colour");
  equal(env.sent[2].channel, PULSE, "playing: animation"); equal(env.sent[2].value, PLAY, "playing: to the play colour");

  env:clearSent();
  c.State.value = WILL_PLAY;            -- queued: blinks between the two
  equal(env.sent[1].value, 65, "queued: from the clip's colour");
  equal(env.sent[2].channel, BLINK8, "queued: animation"); equal(env.sent[2].value, PLAY, "queued: to the play colour");

  c.State.value = WILL_STOP;
  channel, colour = env:lastSent("note", 38);
  equal(channel, BLINK16, "stopping: animation"); equal(colour, PLAY, "stopping: colour");
  c.State.value = RECORDING;
  channel, colour = env:lastSent("note", 38);
  equal(channel, PULSE, "recording: animation"); equal(colour, RED, "recording: colour");

  env:clearSent();
  c.State.value = READY;                -- back to a static colour: a channel-0 message
  equal(#env.sent, 1, "back to ready: one message"); equal(env.sent[1].channel, 0, "back to ready: channel");
  env:clearSent();
  c.Colour.value = 0xFF123456;          -- not an MPC colour: nearest one, and it is logged once
  channel, colour = env:lastSent("note", 38);
  check(colour >= 64 and colour <= 90, "unknown colour maps into the MPC colours, got " .. tostring(colour));
  c.State.value = READY;
  equal(#env.sent, 1, "no resend for an unchanged LED");
  c.Colour.value = 0;                   -- a ready clip with no colour is white, never dark
  channel, colour = env:lastSent("note", 38);
  equal(colour, WHITE, "ready clip without a colour");
end);

test("pad note 36 and scene CC 36 keep separate LED state", function()
  local env = start();
  env:clearSent();
  env.aperture.sceneProperties[7].State.value = PLAYING;     -- bottom scene button = CC 36
  local _, sceneColour = env:lastSent("cc", 36);
  equal(sceneColour, PLAY, "scene button");
  local c = env.aperture.clipProperties[0][7];               -- bottom-left pad = note 36
  c.State.value = READY;
  local _, padColour = env:lastSent("note", 36);
  equal(padColour, WHITE, "pad");
  env:clearSent();
  env.aperture.sceneProperties[7].State.value = WILL_PLAY;
  equal(env.sent[#env.sent].kind, "cc", "the scene change is a CC");
  equal(env.sent[#env.sent].channel, BLINK8, "queued scene blinks");
end);

test("scene buttons launch rows: CC 43 is the top row", function()
  local env = start();
  env.calls = {};
  env:press(43); env:press(36);
  equal(table.concat(env.calls, "; "), "aperture.TriggerRow 0; aperture.TriggerRow 7", "rows");
end);

test("Play: press acts, release doesn't, Shift plays from the start; LED follows the MPC", function()
  local env = start();
  env.calls = {};
  env:cc(CC.play, 127);
  equal(table.concat(env.calls, "; "), "TogglePlay", "press");
  local _, colour = env:lastSent("cc", CC.play);
  equal(colour, GREEN, "LED while playing");
  env:cc(CC.play, 0);
  equal(#env.calls, 1, "release");
  env.mpc.sequencer.Playing.value = false;      -- stopped on the MPC itself
  _, colour = env:lastSent("cc", CC.play);
  equal(colour, GREY, "LED when stopped");
  env:cc(CC.shift, 127); env:press(CC.play); env:cc(CC.shift, 0);
  equal(env.calls[2], "TogglePlayStart", "Shift + Play");
  noFailures(env);
end);

test("Record, Overdub, Metronome, Undo/Redo, Automate", function()
  local env = start();
  env.calls = {};
  env:press(CC.record);
  local channel, colour = env:lastSent("cc", CC.record);
  equal(channel, BLINK8, "primed record blinks"); equal(colour, RED, "record colour");
  env.mpc.sequencer.RecordState.value = 2;
  channel, colour = env:lastSent("cc", CC.record);
  equal(channel, 0, "recording is steady"); equal(colour, RED, "recording colour");
  env.mpc.sequencer.RecordState.value = 0;
  env:cc(CC.shift, 127); env:press(CC.record); env:press(CC.undo); env:cc(CC.shift, 0);
  env:press(CC.undo);
  equal(table.concat(env.calls, "; "), "Record; Overdub; Redo; Undo", "calls");
  _, colour = env:lastSent("cc", CC.record);
  equal(colour, ORANGE, "overdub colour");

  env:press(CC.metronome);
  equal(env.mpc.sequencer.MetronomeEnabled.value, true, "metronome on");
  _, colour = env:lastSent("cc", CC.metronome);
  equal(colour, WHITE, "metronome LED");
  env:press(CC.automate);
  _, colour = env:lastSent("cc", CC.automate);
  equal(colour, GREEN, "automation Read");
  env:press(CC.automate);
  _, colour = env:lastSent("cc", CC.automate);
  equal(colour, RED, "automation Write");
  noFailures(env);
end);

test("tempo encoder: 1 BPM a click, 0.1 with Shift, clamped", function()
  local env = start();
  local bpm = env.mpc.project.BPM;
  env:cc(CC.tempo, 1); equal(bpm.value, 121, "one click up");
  env:cc(CC.tempo, 127); env:cc(CC.tempo, 127); equal(bpm.value, 119, "two clicks down");
  env:cc(CC.tempo, 124); equal(bpm.value, 115, "four at once down");
  env:cc(CC.shift, 127); env:cc(CC.tempo, 3); env:cc(CC.shift, 0);
  check(math.abs(bpm.value - 115.3) < 1e-9, "Shift = tenths, got " .. bpm.value);
  bpm.value = 299.5; env:cc(CC.tempo, 5); equal(bpm.value, 300, "upper limit");
  bpm.value = 31; env:cc(CC.tempo, 120); equal(bpm.value, 30, "lower limit");
  noFailures(env);
end);

test("encoders: volume by default (square law), pan, sends, master, empty columns", function()
  local env = start({ tracks = 3 });
  local t0 = env.tracks[0];
  t0.Volume.value = 0.25;               -- position 0.5
  env:cc(CC.encoder, 10);               -- 10 steps of 1/200
  check(math.abs(t0.Volume.value - 0.55 ^ 2) < 1e-9, "volume up, got " .. t0.Volume.value);
  env:cc(CC.encoder, 118);              -- 10 steps back
  check(math.abs(t0.Volume.value - 0.25) < 1e-9, "volume back, got " .. t0.Volume.value);
  env:cc(CC.shift, 127); env:cc(CC.encoder, 10); env:cc(CC.shift, 0);
  check(math.abs(t0.Volume.value - 0.51 ^ 2) < 1e-9, "Shift = fine, got " .. t0.Volume.value);
  t0.Volume.value = 0.999; env:cc(CC.encoder, 63); equal(t0.Volume.value, 1.0, "stops at the top");
  t0.Volume.value = 0; env:cc(CC.encoder, 65); equal(t0.Volume.value, 0, "stops at the bottom");

  equal(env:cc(CC.encoder + 5, 10), "script", "encoder over an empty column is still taken");
  local master = env.mpc.tracks.masterTracks[0];
  master.Volume.value = 0.25; env:cc(CC.master, 20);
  check(math.abs(master.Volume.value - 0.6 ^ 2) < 1e-9, "master, got " .. master.Volume.value);

  env:press(CC.upper + 1);              -- Pan
  local _, colour = env:lastSent("cc", CC.upper + 1);
  equal(colour, WHITE, "Pan button lit");
  _, colour = env:lastSent("cc", CC.upper);
  equal(colour, GREY, "Volume button dim");
  env:cc(CC.encoder + 1, 20);
  check(math.abs(env.tracks[1].Pan.value - 0.6) < 1e-9, "pan is linear, got " .. env.tracks[1].Pan.value);
  env:press(CC.upper + 4);              -- Send 3
  env:cc(CC.encoder + 2, 40);
  check(math.abs(env.tracks[2].Send3.value - 0.2) < 1e-9, "send 3, got " .. env.tracks[2].Send3.value);
  noFailures(env);
end);

test("Q-Link mode moves the encoder CCs onto Q-Links and back, also on unload", function()
  local env, push2 = start();
  env:press(CC.upper + 6);
  for i = 0, 7 do
    local route = env.routes["cc:0:" .. (CC.encoder + i)];
    equal(route and route.target, "qlink", "encoder " .. i .. " target");
    equal(route.qlink, i, "encoder " .. i .. " Q-Link");
  end
  equal(env:cc(CC.encoder, 5), "qlink", "an encoder turn goes to the MPC, not the script");
  env:cc(CC.shift, 127); equal(env.qlinkFine, true, "Shift = fine adjust");
  env:cc(CC.shift, 0); equal(env.qlinkFine, false, "fine adjust off");
  env:press(CC.upper);                  -- back to Volume
  equal(env.routes["cc:0:71"].target, "script", "back on the script");
  env:press(CC.upper + 6);
  push2.OnUnload();
  equal(env:countRoutes(), 0, "routes after unloading in Q-Link mode");
  noFailures(env);
end);

test("lower row: select, then mute / solo / stop modes, Shift = record arm", function()
  local env = start({ tracks = 4 });
  env.tracks[1].Colour.value = 0xFF00FF00;
  local _, colour = env:lastSent("cc", CC.lower);
  equal(colour, WHITE, "current track (0) is white");
  _, colour = env:lastSent("cc", CC.lower + 1);
  equal(colour, 65 + 27, "another track shows its colour, dim");
  _, colour = env:lastSent("cc", CC.lower + 6);
  equal(colour, OFF, "no track: dark");

  env.calls = {};
  env:press(CC.lower + 2);
  equal(env.calls[1], "aperture.SelectTrack 2", "select");
  env.mpc.tracks.currentTrack.Index.value = 2;      -- the MPC reports the new current track
  _, colour = env:lastSent("cc", CC.lower + 2);
  equal(colour, WHITE, "new current track is white");

  env:press(CC.mute);
  _, colour = env:lastSent("cc", CC.mute);
  equal(colour, ORANGE, "Mute button lit");
  env:press(CC.lower + 1);
  equal(env.tracks[1].Mute.value, true, "track 1 muted");
  _, colour = env:lastSent("cc", CC.lower + 1);
  equal(colour, ORANGE, "muted track is orange");
  env.tracks[3].Mute.value = true;                  -- muted on the MPC itself
  _, colour = env:lastSent("cc", CC.lower + 3);
  equal(colour, ORANGE, "follows a mute made on the MPC");

  env:press(CC.solo); env:press(CC.lower);
  equal(env.tracks[0].Solo.value, true, "track 0 soloed");
  _, colour = env:lastSent("cc", CC.lower);
  equal(colour, BLUE, "soloed track is blue");

  env:press(CC.stopClip);
  env.calls = {};
  env.aperture.clipProperties[1][3].State.value = PLAYING;
  _, colour = env:lastSent("cc", CC.lower + 1);
  equal(colour, RED, "a track with a playing clip is red in stop mode");
  env:press(CC.lower + 1);
  equal(env.calls[1], "aperture.StopClipsOnTrack 1", "stop");
  env:press(CC.stopClip);                           -- the active mode again: back to select
  _, colour = env:lastSent("cc", CC.stopClip);
  equal(colour, RED_DIM, "Stop Clip button dim again");

  env:cc(CC.shift, 127);
  _, colour = env:lastSent("cc", CC.lower + 1);
  equal(colour, RED_DIM, "Shift shows record arm");
  env:press(CC.lower + 1);
  equal(env.tracks[1].RecArm.value, true, "armed");
  env.calls = {};
  env:press(CC.stopClip);
  equal(env.calls[1], "StopAllClips", "Shift + Stop Clip");
  env:cc(CC.shift, 0);
  _, colour = env:lastSent("cc", CC.lower + 1);
  equal(colour, 65 + 27, "back to the track colour on release");
  noFailures(env);
end);

test("tracks that appear after OnLoad (MPC start-up) are picked up", function()
  local env = stub.new({ tracks = 4 });
  local push2 = env:load(SCRIPT, "push2");
  env.tracks.Count.value = 0;           -- as the MPC reports it while the project is still loading
  push2.OnLoad(); env:tick();
  local _, colour = env:lastSent("cc", CC.lower + 1);
  equal(colour, OFF, "no tracks yet: dark");
  env.tracks.Count.value = 4;           -- the project has loaded
  _, colour = env:lastSent("cc", CC.lower);
  equal(colour, WHITE, "current track shown once the tracks are there");
  env:press(CC.mute);
  env.tracks[1].Mute.value = true;      -- a mute made on the MPC must reach the lower row
  _, colour = env:lastSent("cc", CC.lower + 1);
  equal(colour, ORANGE, "listeners were bound to the new tracks");
  push2.OnUnload();
  equal(env.listenerCount, 0, "listeners after OnUnload");
  noFailures(env);
end);

test("moving the window re-binds the track listeners and repaints", function()
  local env = start({ tracks = 12 });
  local listeners = env.listenerCount;
  env:press(CC.right);
  equal(env.aperture.OriginX.value, 1, "window moved by one");
  equal(env.listenerCount, listeners, "same number of listeners after the move");
  env.tracks[8].Mute.value = true;      -- track 8 is now under column 7
  env:press(CC.mute);
  local _, colour = env:lastSent("cc", CC.lower + 7);
  equal(colour, ORANGE, "column 7 shows track 8");
  env:clearSent();
  env.tracks[0].Mute.value = true;      -- track 0 left the window: no repaint
  equal(#env.sent, 0, "a track outside the window sends nothing");
  env:press(CC.pageRight);
  equal(env.aperture.OriginX.value, 8, "Page moves a whole window (and stops at the edge)");
  noFailures(env);
end);

test("Page and Octave move by up to a window, in single steps", function()
  local env = start({ tracks = 12, matrixColumns = 12, matrixRows = 20 });
  local OCTAVE_DOWN, OCTAVE_UP, PAGE_LEFT = 54, 55, 62;
  env:press(CC.pageRight);
  equal(env.aperture.OriginX.value, 4, "Page right stops at the last column (12 columns)");
  env:press(OCTAVE_DOWN);
  equal(env.aperture.OriginY.value, 8, "Octave down moves eight rows");
  env:press(OCTAVE_DOWN);
  equal(env.aperture.OriginY.value, 12, "then stops at the last row (20 rows)");
  env.calls = {};
  env:press(OCTAVE_UP);
  equal(env.aperture.OriginY.value, 4, "Octave up moves eight rows back");
  env:clearSent();
  env:press(OCTAVE_DOWN);               -- already at the last row but four
  env:press(OCTAVE_DOWN);               -- at the edge: nothing moves, so nothing is sent
  equal(#env.sent > 0, true, "the move to the edge repaints");
  env:clearSent();
  env:press(OCTAVE_DOWN);
  equal(#env.sent, 0, "a press at the edge sends nothing");
  env:press(OCTAVE_UP);
  env:press(PAGE_LEFT);
  equal(env.aperture.OriginX.value, 0, "Page left returns to the first column");
  for _, call in ipairs(env.calls) do
    check(not tostring(call[1]):find("Bank", 1, true), "the MPC's Bank calls are not used");
  end
  noFailures(env);
end);

test("arrows, Page and Octave are lit only where the window can move", function()
  local env = start({ tracks = 12, matrixColumns = 12, matrixRows = 8 });
  local UP, DOWN, OCTAVE_DOWN, OCTAVE_UP, PAGE_LEFT = 46, 47, 54, 55, 62;
  local function lit(cc) local _, colour = env:lastSent("cc", cc); return colour; end
  equal(lit(CC.right), GREY, "right: there are more columns");
  equal(lit(CC.pageRight), GREY, "Page right likewise");
  equal(lit(CC.left), OFF, "left: already at the first column");
  equal(lit(PAGE_LEFT), OFF, "Page left likewise");
  equal(lit(UP), OFF, "up: at the first row");
  equal(lit(DOWN), OFF, "down: only eight rows");
  equal(lit(OCTAVE_UP), OFF, "Octave up likewise");
  equal(lit(OCTAVE_DOWN), OFF, "Octave down likewise");
  env:press(CC.pageRight);
  equal(lit(CC.right), OFF, "right goes dark at the last column");
  equal(lit(CC.left), GREY, "left lights up");
  equal(lit(PAGE_LEFT), GREY, "Page left lights up");
  noFailures(env);
end);

test("Note mode, keys: rows a fourth apart on the MPC's virtual pads; Octave moves them", function()
  local env, push2 = start({ matrixRows = 20 });
  local OCTAVE_DOWN, OCTAVE_UP = 54, 55;
  local function lit(kind, number) local _, colour = env:lastSent(kind, number); return colour; end
  local function pad(note) local r = env.routes["note:0:" .. note]; return r and r.target, r and r.pad; end
  env:press(CC.note);                   -- current track is a Plugin track -> keys
  local target, index = pad(36);
  equal(target, "virtualPad", "bottom-left pad plays an MPC virtual pad"); equal(index, 0, "C1");
  target, index = pad(37);
  equal(index, 1, "one semitone per pad along a row");
  target, index = pad(44);
  equal(index, 5, "the next row starts a fourth up");
  target, index = pad(99);
  equal(index, 42, "top-right pad: 42 semitones above the first");
  equal(env:countRoutes("virtualPad"), 64, "all 64 pads have a note at the lowest octave");
  equal(env:note(5, 100), "script", "encoder touches are still swallowed");
  equal(lit("note", 36), WHITE, "C is bright");
  equal(lit("note", 37), OFF, "C# is dark");
  equal(lit("note", 38), GREY, "D is dim");
  equal(lit("note", 44), GREY, "F, first pad of the second row, is dim");
  equal(lit("cc", OCTAVE_UP), GREY, "Octave up is lit");
  equal(lit("cc", OCTAVE_DOWN), OFF, "Octave down is dark at the lowest octave");

  env:press(OCTAVE_UP);
  target, index = pad(36);
  equal(index, 12, "Octave up: the first pad is C2");
  equal(lit("cc", OCTAVE_DOWN), GREY, "Octave down lights up");
  env:press(OCTAVE_UP);
  equal(select(2, pad(36)), 24, "again: C3");
  equal(lit("cc", OCTAVE_UP), OFF, "Octave up goes dark at the highest octave");
  target, index = pad(99);
  equal(target, "script", "a pad above D#7 goes back to the script (silent)");
  equal(lit("note", 99), OFF, "and is dark");
  equal(select(2, pad(96)), 63, "the last pad in range is D#7");
  equal(env:countRoutes("virtualPad"), 61, "three pads are out of range");
  env:press(OCTAVE_UP);
  equal(select(2, pad(36)), 24, "no further");
  equal(env.aperture.OriginY.value, 0, "the clip window did not move");
  equal(env.mpc.controlSurface.pads.CurrentBank.value, 0, "nor did the pad bank");

  env:press(CC.session);
  equal(env:countRoutes("virtualPad"), 0, "Session: no virtual pad mappings left");
  equal(env:countRoutes("script") >= 64, true, "pads back on the script");
  env:press(OCTAVE_DOWN);
  equal(env.aperture.OriginY.value, 8, "Session mode: Octave moves the clip window");
  env:press(CC.note);
  equal(select(2, pad(36)), 24, "the octave is remembered");
  push2.OnUnload();
  equal(env:countRoutes(), 0, "nothing left after unloading from the keys layout");
  noFailures(env);
end);

test("Note mode, drum pads: Octave steps the MPC's pad bank", function()
  local env = start();
  local OCTAVE_DOWN, OCTAVE_UP = 54, 55;
  local bank = env.mpc.controlSurface.pads.CurrentBank;
  env.mpc.tracks.currentTrack.Type.value = "Drum";
  env:press(CC.note);
  local _, colour = env:lastSent("cc", OCTAVE_UP);
  equal(colour, GREY, "Octave up is lit");
  env:press(OCTAVE_UP);
  env:press(OCTAVE_UP);
  equal(bank.value, 2, "two presses up: bank C");
  env:press(OCTAVE_DOWN);
  equal(bank.value, 1, "one down: bank B");
  env:press(OCTAVE_DOWN);
  env:press(OCTAVE_DOWN);
  equal(bank.value, 0, "stops at bank A");
  equal(env.aperture.OriginY.value, 0, "the clip window did not move");
  noFailures(env);
end);

test("Note mode: layout follows the track type, Layout switches keys and drum pads, Session returns", function()
  local env, push2 = start();
  env:press(CC.note);                   -- Plugin track -> keys
  equal(env.routes["note:0:36"].target, "virtualPad", "plugin track -> keys");

  env:press(CC.layout);                 -- drum pads
  local route = env.routes["note:0:36"];
  equal(route.target, "pad", "drum: bottom-left pad plays an MPC pad"); equal(route.pad, 0, "pad 1");
  route = env.routes["note:0:63"];      -- 36 + 3 + 3*8: top-right of the 4x4
  equal(route.target, "pad", "drum: 4x4 corner"); equal(route.pad, 15, "pad 16");
  equal(env.routes["note:0:40"].target, "script", "drum: pads outside the 4x4 stay on the script");
  equal(env:countRoutes("virtualPad"), 0, "drum: no virtual pad mappings left");
  env.calls = {};
  env:note(40, 100);
  equal(#env.calls, 0, "drum: other pads do nothing");
  env.mpc.controlSurface.pads[5].Colour.value = 0xFFFF0000;
  local _, colour = env:lastSent("note", 36 + 1 + 8);
  equal(colour, 66, "drum pad shows the MPC pad's colour");

  env:press(CC.layout);
  equal(env.routes["note:0:36"].target, "virtualPad", "Layout again: back to keys");
  equal(env:countRoutes("pad"), 0, "keys: no MPC pad mappings left");

  env.mpc.tracks.currentTrack.Type.value = "Drum";
  env.mpc.tracks.currentTrack.Index.value = 1;      -- track change: the layout follows the type
  equal(env.routes["note:0:36"].target, "pad", "drum track -> drum pads");
  env.mpc.tracks.currentTrack.Type.value = "Keygroup";
  env.mpc.tracks.currentTrack.Index.value = 2;
  equal(env.routes["note:0:36"].target, "virtualPad", "keygroup track -> keys");

  env:press(CC.session);
  equal(env.routes["note:0:36"].target, "script", "Session: pads back on the script");
  equal(env:countRoutes("pad"), 0, "no MPC pad mappings left");
  equal(env:countRoutes("virtualPad"), 0, "no virtual pad mappings left");
  env.calls = {};
  env:note(36, 100);
  check(table.concat(env.calls, "; "):find("TriggerClip 0 7", 1, true), "Session: pads launch clips again");

  env:press(CC.note); env:press(CC.layout);         -- unload from drum mode
  push2.OnUnload();
  equal(env:countRoutes(), 0, "routes after unloading in drum mode");
  equal(env.listenerCount, 0, "listeners after unloading in drum mode");
  noFailures(env);
end);

local function has(text, piece, what)
  check(type(text) == "string" and text:find(piece, 1, true), what .. ": no " .. piece .. " in " .. tostring(text));
end

-- Keys: which notes a Push pad plays (through the MPC's virtual pads, 0 = C1 = note 36), as
-- text: "38", or "-" for a pad that plays nothing.
local function plays(env, pad)
  local route = env.routes["note:0:" .. pad];
  if not route or route.target ~= "virtualPad" then return "-"; end
  return tostring(36 + route.pad);
end
-- The notes of a row of pads (row 0 = bottom), as text.
local function rowPlays(env, row)
  local out = {};
  for col = 0, 7 do out[#out + 1] = plays(env, 36 + col + row * 8); end
  return table.concat(out, ",");
end
local function light(env, kind, number) local _, colour = env:lastSent(kind, number); return colour; end
local RED_TRACK, RED_PAD = 0xFFFF0000, 66;        -- an MPC colour and its palette index

test("keys in key: only the scale's notes, rows a fourth, a third or a whole row apart", function()
  local env = start({ settings = "root = D\nscale = dorian\nlayout = inkey\n" });
  env.mpc.tracks.currentTrack.Colour.value = RED_TRACK;
  env:press(CC.note);
  equal(rowPlays(env, 0), "38,40,41,43,45,47,48,50", "bottom row: D E F G A B C D, from D1");
  equal(plays(env, 44), "43", "second row starts three scale steps up, on G");
  equal(plays(env, 99), "86", "top-right pad: 28 steps up, D5");
  equal(env:countRoutes("virtualPad"), 64, "every pad has a note");
  equal(light(env, "note", 36), RED_PAD, "the root is in the track's colour");
  equal(light(env, "note", 43), RED_PAD, "and so is the root an octave up");
  equal(light(env, "note", 37), WHITE, "the scale's other notes are white");

  env = start({ settings = "root = D\nscale = dorian\nlayout = inkey\nrows = thirds\n" });
  env:press(CC.note);
  equal(plays(env, 44), "41", "thirds: the second row starts two scale steps up, on F");
  env = start({ settings = "root = D\nscale = dorian\nlayout = inkey\nrows = sequential\n" });
  env:press(CC.note);
  equal(plays(env, 44), "52", "sequential: the second row carries on, from E2");
  equal(plays(env, 99), "-", "sequential: the top rows run past D#7 and are silent");
  equal(light(env, "note", 99), OFF, "and dark");

  env = start({ settings = "scale = minorpentatonic\nlayout = inkey\n" });
  env:press(CC.note);
  equal(rowPlays(env, 0), "36,39,41,43,46,48,51,53", "a five-note scale: C Eb F G Bb, then the next octave");
  noFailures(env);
end);

test("keys chromatic: every semitone, the scale shown in the lights; sequential is all 64 notes", function()
  local env = start({ settings = "root = D\nscale = dorian\n" });
  env.mpc.tracks.currentTrack.Colour.value = RED_TRACK;
  env:press(CC.note);
  equal(rowPlays(env, 0), "38,39,40,41,42,43,44,45", "bottom row: semitones from D1");
  equal(plays(env, 44), "43", "second row a fourth up");
  equal(light(env, "note", 36), RED_PAD, "D: root");
  equal(light(env, "note", 37), OFF, "D#: not in D dorian, dark");
  equal(light(env, "note", 38), WHITE, "E: in the scale");
  equal(light(env, "note", 39), WHITE, "F: in the scale");
  equal(light(env, "note", 40), OFF, "F#: dark");

  env = start({ settings = "rows = thirds\n" });
  env:press(CC.note);
  equal(plays(env, 44), "40", "thirds: the second row starts four semitones up");
  env = start({ settings = "rows = sequential\n" });
  env:press(CC.note);
  for pad = 36, 99 do equal(plays(env, pad), tostring(pad), "sequential from C1: pad " .. pad .. " plays its own note"); end

  env = start({ settings = "scale = chromatic\n" });
  env:press(CC.note);
  equal(light(env, "note", 37), GREY, "the chromatic scale lights every pad");
  noFailures(env);
end);

test("keys piano: white keys with the black keys above them; root and scale only change the lights", function()
  local env = start({ settings = "root = D\nscale = dorian\nlayout = piano\n" });
  env.mpc.tracks.currentTrack.Colour.value = RED_TRACK;
  env:press(CC.note);
  equal(rowPlays(env, 0), "36,38,40,41,43,45,47,48", "white keys: C to C");
  equal(rowPlays(env, 1), "-,37,39,-,42,44,46,-", "black keys in their gaps");
  equal(rowPlays(env, 2), "48,50,52,53,55,57,59,60", "the next octave on the next pair of rows");
  equal(plays(env, 99), "-", "nothing right of the top row's last black key");
  equal(light(env, "note", 37), RED_PAD, "D is the root");
  equal(light(env, "note", 36), WHITE, "C is in D dorian");
  equal(light(env, "note", 36 + 8 + 1), GREY, "C# is not: dim, so the keyboard still shows");
  equal(light(env, "note", 36 + 8), OFF, "a gap is dark");
  equal(env.routes["note:0:44"].target, "script", "and inert");
  noFailures(env);
end);

test("Octave keeps the root bottom-left; how low it goes depends on the root", function()
  local OCTAVE_DOWN, OCTAVE_UP = 54, 55;
  local env = start({ settings = "root = B\n" });
  env:press(CC.note);
  equal(plays(env, 36), "47", "B: the lowest B in range, B1");
  equal(light(env, "cc", OCTAVE_DOWN), GREY, "one step lower is offered");
  env:press(OCTAVE_DOWN);
  equal(plays(env, 36), "-", "then the first pad would be B0: silent");
  equal(light(env, "note", 36), OFF, "and dark");
  equal(plays(env, 37), "36", "the next pad is C1");
  equal(light(env, "cc", OCTAVE_DOWN), OFF, "no lower");
  env:press(OCTAVE_DOWN);
  equal(plays(env, 37), "36", "a further press does nothing");
  env:press(OCTAVE_UP); env:press(OCTAVE_UP); env:press(OCTAVE_UP);
  equal(plays(env, 36), "71", "three up: B3");
  equal(light(env, "cc", OCTAVE_UP), OFF, "no higher");
  -- Changing to a layout or root where that octave isn't allowed brings it back in.
  env:press(CC.scale);
  env:press(CC.upper + 6);              -- layout: chromatic -> piano, which always starts on C
  equal(plays(env, 36), "60", "piano from C3, the highest it goes");
  noFailures(env);
end);

test("scale page: the display rows choose root, layout, rows and scale; Swing scrolls the scales", function()
  local env = start({ filesystem = false });
  env.mpc.tracks.currentTrack.Colour.value = RED_TRACK;
  env:press(CC.note);
  equal(light(env, "cc", CC.scale), GREY, "Scale is lit as a button that works");
  equal(light(env, "cc", CC.upper + 7), OFF, "the eighth upper button is dark outside the page");
  env.calls = {};
  env:press(CC.scale);
  equal(light(env, "cc", CC.scale), WHITE, "Scale is bright while the page is open");
  equal(light(env, "cc", CC.upper), WHITE, "C, the root, is bright");
  equal(light(env, "cc", CC.upper + 2), GREY, "D is dim");
  equal(light(env, "cc", CC.lower), GREY, "F is dim");
  equal(light(env, "cc", CC.upper + 7), GREY, "previous scale is lit");
  equal(light(env, "cc", CC.lower + 7), GREY, "next scale is lit");

  local function saved(line) return table.concat(env.logs, "\n"):find("push2: @display save " .. line, 1, true) ~= nil; end
  env.calls = {};
  env:press(CC.upper + 2);              -- D
  equal(plays(env, 36), "38", "root D: the pads move at once");
  equal(light(env, "cc", CC.upper + 2), WHITE, "D is bright"); equal(light(env, "cc", CC.upper), GREY, "C is dim");
  check(saved("root=D"), "the root is saved");
  check(table.concat(env.calls, "; "):find("ShowTUIFeedback Push 2: D Major, chromatic", 1, true), "named on the MPC's screen: " .. table.concat(env.calls, "; "));
  check(not table.concat(env.calls, "; "):find("SelectTrack", 1, true), "a lower-row press on the page selects no track");
  env:press(CC.lower + 1);              -- Bb
  equal(plays(env, 36), "46", "root Bb");
  check(saved("root=Bb"), "saved as Bb");
  env:press(CC.upper + 2);

  env:press(CC.lower + 7);              -- next scale: minor
  env:press(CC.lower + 7);              -- dorian
  check(saved("scale=dorian"), "the scale is saved");
  equal(light(env, "note", 37), OFF, "D dorian, chromatic: D# is dark");
  env:press(CC.upper + 7);              -- back to minor
  check(saved("scale=minor"), "previous scale");
  equal(light(env, "note", 48), OFF, "D minor: B is dark");
  env:cc(CC.swing, 1);                  -- one click clockwise
  equal(light(env, "note", 48), WHITE, "Swing forward: dorian again, B is lit");
  env:cc(CC.swing, 127); env:cc(CC.swing, 127);
  equal(light(env, "note", 40), WHITE, "two clicks back: D major, F# is lit");
  env:cc(CC.swing, 127);
  check(saved("scale=chromatic"), "the list goes round");
  env:cc(CC.swing, 1); env:cc(CC.swing, 1); env:cc(CC.swing, 1);     -- dorian

  env:press(CC.upper + 6);              -- layout: chromatic -> piano
  check(saved("layout=piano"), "the layout is saved");
  equal(light(env, "cc", CC.lower + 6), OFF, "rows does nothing for the piano: dark");
  env.logs = {};
  env:press(CC.lower + 6);
  check(not saved("rows="), "and pressing it changes nothing");
  env:press(CC.upper + 6);              -- in key
  check(saved("layout=inkey"), "round to in key");
  equal(rowPlays(env, 0), "38,40,41,43,45,47,48,50", "D dorian in key");
  env:press(CC.lower + 6);              -- rows: thirds
  check(saved("rows=thirds"), "rows are saved");
  equal(plays(env, 44), "41", "thirds");

  env:tick();
  local status;
  for _, line in ipairs(env.logs) do if line:find("@display status", 1, true) then status = line; end end
  has(status, '"page":"scale"', "the display is told the page");
  has(status, '"root":2,"layout":"inkey","rows":"thirds"', "and the choices");
  has(status, '"scale":{"name":"Dorian","notes":[0,2,3,5,7,9,10],"prev":"Minor","next":"Phrygian"}', "and the scale");
  has(status, '"keyBase":38', "and the lowest note");

  env.calls = {};
  env:press(CC.scale);                  -- close
  equal(light(env, "cc", CC.scale), GREY, "Scale goes dim");
  equal(light(env, "cc", CC.upper), WHITE, "the upper row shows the encoder mode again (Volume)");
  equal(light(env, "cc", CC.upper + 7), OFF, "its eighth button is dark again");
  equal(light(env, "cc", CC.lower), WHITE, "the lower row shows tracks again (the current one)");
  env:press(CC.lower + 1);
  check(table.concat(env.calls, "; "):find("SelectTrack 1", 1, true), "and selects them");
  env:cc(CC.swing, 1);
  equal(rowPlays(env, 0), "38,40,41,43,45,47,48,50", "Swing does nothing with the page closed");
  noFailures(env);
end);

test("scale page in Session mode changes the settings without touching the clip pads", function()
  local env = start();
  env:press(CC.scale);
  env:press(CC.upper + 1);              -- G
  equal(env:countRoutes("virtualPad"), 0, "no pad is mapped in Session mode");
  env:press(CC.scale);
  env:press(CC.note);
  equal(plays(env, 36), "43", "Note mode then starts on G");
  noFailures(env);
end);

test("keys: the root follows the track's colour; a white or colourless track leaves white and dim", function()
  local env = start();
  env:press(CC.note);
  equal(light(env, "note", 36), WHITE, "no track colour: root white");
  equal(light(env, "note", 38), GREY, "scale notes dim");
  equal(light(env, "note", 37), OFF, "the rest dark");
  env.mpc.tracks.currentTrack.Colour.value = RED_TRACK;
  equal(light(env, "note", 36), RED_PAD, "the track is coloured: the root follows");
  equal(light(env, "note", 38), WHITE, "and the scale notes are white");
  env.mpc.tracks.currentTrack.Colour.value = 0xFF00FF00;
  env.mpc.tracks.currentTrack.Index.value = 1;      -- another track
  equal(light(env, "note", 36), 65, "another track: its colour");
  env.mpc.tracks.currentTrack.Colour.value = 0xFFFFFFFF;
  equal(light(env, "note", 36), WHITE, "a white track: root white"); equal(light(env, "note", 38), GREY, "scale dim");
  noFailures(env);
end);

test("settings.txt: root, scale, layout and rows; a bad value keeps the default and is named", function()
  for text, want in pairs({ ['root = Bb'] = "46", ['root = "F#"'] = "42", ['root = gb'] = "42", ['root = 7'] = "43",
                            ['root = "c#"'] = "37", ['ROOT = D'] = "36" }) do
    local env = start({ settings = text });
    env:press(CC.note);
    equal(plays(env, 36), want, text);
    noFailures(env);
  end
  local env = start({ settings = 'scale = "Lydian"\nlayout = InKey\nrows = Sequential\n' });
  env:press(CC.note);
  equal(rowPlays(env, 0), "36,38,40,42,43,45,47,48", "names are read without regard to capitals");
  equal(plays(env, 44), "50", "sequential");
  check(table.concat(env.logs, "\n"):find("push2: settings: theme studio, play colour theme, keys C Lydian, in key, sequential", 1, true), "the journal names the keys");

  for text, why in pairs({ ["root = H"] = "root must be C, Db, D", ["root = 12"] = "root must be", ["scale = disco"] = "scale must be",
                           ["layout = wide"] = "layout must be inkey, chromatic, piano",
                           ["layout = chords"] = "layout must be inkey, chromatic, piano",   -- tried, and taken out
                           ["rows = fifths"] = "rows must be fourths, thirds, sequential" }) do
    env = start({ settings = text .. "\ntheme = neon\n" });
    env:press(CC.note);
    equal(rowPlays(env, 0), "36,37,38,39,40,41,42,43", text .. ": the default keys");
    local said = false;
    for _, line in ipairs(env.logs) do
      if line:find("push2: settings: theme neon, play colour theme, keys C Major, chromatic (", 1, true) and line:find(why, 1, true) then said = true; end
    end
    check(said, text .. ": the journal should say '" .. why .. "', got " .. table.concat(env.logs, " | "));
    noFailures(env);
  end
end);

local STATE = "/tmp/push2-display.json";
local BACKLIGHT_ON = string.char(0x00, 0x21, 0x1D, 0x01, 0x01, 0x08, 0x7F, 0x01);
local BACKLIGHT_OFF = string.char(0x00, 0x21, 0x1D, 0x01, 0x01, 0x08, 0x00, 0x00);
local function sentSysex(env, bytes)
  for _, m in ipairs(env.sent) do
    if m.kind == "sysex" and m.bytes == bytes then return true; end
  end
  return false;
end

test("display: the state is written to /tmp as JSON, and the backlight is switched on", function()
  local env, push2 = start({ tracks = 3 });
  local text = env.files[STATE];
  has(text, '{"v":1,"alive":true,', "snapshot");
  has(text, '"theme":"studio","page":"mix","pads":"clip","row":"select","encoders":"volume","keyBase":36,"root":0,"layout":"chromatic","rows":"fourths",', "status");
  has(text, '"scale":{"name":"Major","notes":[0,2,4,5,7,9,11],"prev":"Chromatic","next":"Minor"},"bpm":120.0000,"playing":false', "scale and transport");
  has(text, '{"index":0,"name":"track0","colour":"FF0000","current":true,"mute":false,"solo":false,"arm":false}', "first track");
  has(text, '{"index":2,"name":"track2"', "third track");
  has(text, ',null,null,null,null,null]', "five empty columns");
  has(text, '"values":[0.7071,0.7071,0.7071,null,null,null,null,null]', "volumes as knob positions");
  check(sentSysex(env, BACKLIGHT_ON), "backlight on after the port has settled");
  equal(next(env.files, next(env.files)), nil, "one file only, and none beside the script");

  push2.OnUnload();
  equal(env.files[STATE], '{"v":1,"alive":false}', "unload says so");
  check(sentSysex(env, BACKLIGHT_OFF), "and switches the backlight off");
  noFailures(env);
end);

test("display: changes are written once, a moment later; nothing is written when nothing changed", function()
  local env = start({ tracks = 3 });
  local writes = env.fileWrites;
  env.tracks[1].Name.value = 'Bass "A"';
  env.tracks[1].Mute.value = true;
  env.tracks[0].Volume.value = 1;
  equal(env.fileWrites, writes, "nothing is written straight away");
  env:tick();
  equal(env.fileWrites, writes + 1, "one write for the three changes");
  has(env.files[STATE], '"name":"Bass \\u0022A\\u0022"', "name, with its quotes escaped");
  has(env.files[STATE], '"mute":true', "mute");
  has(env.files[STATE], '"values":[1.0000,0.7071,', "volume");
  env.tracks[2].Pan.value = 0.1;        -- not on the display: the encoders are on Volume
  env:tick();
  equal(env.fileWrites, writes + 1, "a parameter that isn't shown costs nothing");

  env:press(CC.upper + 1);              -- encoders to Pan
  env:tick();
  has(env.files[STATE], '"encoders":"pan"', "encoder mode");
  has(env.files[STATE], '"values":[0.5000,0.5000,0.1000,', "pans");
  env.tracks[2].Pan.value = 0.9;
  env:tick();
  has(env.files[STATE], '0.9000,null', "a pan change made on the MPC arrives now");

  env:press(CC.upper + 6);              -- Q-Links
  env.mpc.controlSurface.qlinks[0].TargetName.value = "Cutoff";
  env.mpc.controlSurface.qlinks[0].ValueString.value = "52%";
  env:tick();
  has(env.files[STATE], '"values":[{"name":"Cutoff","text":"52%"},{"name":"Q2","text":"0%"}', "Q-Link names and values");

  env:press(CC.play);
  env.mpc.project.BPM.value = 93.5;
  env:press(CC.note);
  env:tick();
  has(env.files[STATE], '"pads":"keys"', "pad mode");
  has(env.files[STATE], '"bpm":93.5000,"playing":true', "tempo and transport");
  noFailures(env);
end);

test("display: a relative path into /tmp if the absolute one is refused; the log if no file can be written", function()
  local env = start({ filesystem = "relative" });
  equal(env.files[STATE], nil, "absolute path refused");
  has(env.files["../../../../tmp/push2-display.json"], '"alive":true', "relative path used");

  local push2;
  env, push2 = start({ filesystem = false, tracks = 2 });
  equal(next(env.files), nil, "no file");
  check(sentSysex(env, BACKLIGHT_ON), "backlight on all the same");
  local function said(piece)
    local n = 0;
    for _, line in ipairs(env.logs) do
      if line:find(piece, 1, true) then n = n + 1; end
    end
    return n;
  end
  equal(said("push2: display: state goes to the log"), 1, "the log says where the state goes");
  equal(said('push2: @display status "theme":"studio","page":"mix","pads":"clip"'), 1, "status line");
  equal(said('push2: @display tracks [{"index":0,"name":"track0"'), 1, "tracks line");
  equal(said('push2: @display values [0.7071,0.7071,null'), 1, "values line");
  env.tracks[0].Volume.value = 1;
  env:tick();
  equal(said("@display values"), 2, "a volume change sends the values again");
  equal(said("@display tracks"), 1, "and only the values");
  env:tick();
  equal(said("@display values"), 2, "nothing is repeated when nothing changed");
  push2.OnUnload();
  equal(said("push2: @display off"), 1, "unload says so");
  check(sentSysex(env, BACKLIGHT_OFF), "and switches the backlight off");
  noFailures(env);
end);

-- The RGB a palette entry was last set to, from the sysex the script sent.
local function paletteRGB(env, index)
  local found;
  for _, m in ipairs(env.sent) do
    if m.kind == "sysex" and m.bytes:byte(6) == 0x03 and m.bytes:byte(7) == index then
      local b = function(i) return m.bytes:byte(i) | (m.bytes:byte(i + 1) << 7); end
      found = string.format("%02X%02X%02X", b(8), b(10), b(12));
    end
  end
  return found;
end
-- What a pad shows while its clip plays: the colour it starts from and the one it goes to.
local function playing(env, argb)
  local c = env.aperture.clipProperties[0][7];             -- bottom-left pad = note 36
  c.Colour.value = argb;
  c.State.value = READY;
  env:clearSent();
  c.State.value = PLAYING;
  return env.sent[1].value, env.sent[2].value, env.sent[2].channel;
end

test("display helper: asked for at every plug-in, through os.execute, io.popen or the script's own library", function()
  local function said(env, text)
    local n = 0;
    for _, line in ipairs(env.logs) do if line:find(text, 1, true) then n = n + 1; end end
    return n;
  end
  -- The start script is beside the script, under the name device.conf gives the helper.
  local conf = assert(io.open(root .. "/controllers/push-2/device.conf")):read("a");
  equal(conf:match("\nhelper=([^\n]*)"), "push2-helper", "device.conf names the helper");
  check(io.open(root .. "/controllers/push-2/push2-helper.sh"), "push2-helper.sh is beside the script");
  local want = "sh '" .. root .. "/controllers/push-2/push2-helper.sh' start >/dev/null 2>&1 &";

  -- os.execute, as on the MPC XL: found in package.loaded although the script has no os.
  local ran = {};
  local env, push2 = start({ libraries = { os = { execute = function(command) ran[#ran + 1] = command; return true, "exit", 0; end } } });
  equal(#ran, 1, "run once at OnLoad");
  equal(ran[1], want, "the command: the start script by its full path, quoted, not waited for");
  equal(said(env, "push2: display: helper asked for, through os.execute"), 1, "the journal says how");
  push2.OnLoad(); env:tick();                                  -- the Push is plugged in again
  equal(#ran, 2, "asked for again at a replug (the start script does nothing if it is running)");
  equal(said(env, "push2: display: helper"), 1, "the same outcome is logged once");
  noFailures(env);

  -- io.popen where there is no os.execute; the pipe is closed.
  ran = {};
  local closed = 0;
  env = start({ libraries = { os = {}, io = { popen = function(command)
    ran[#ran + 1] = command;
    return { close = function() closed = closed + 1; end };
  end } } });
  equal(ran[1], want, "the same command through io.popen");
  equal(closed, 1, "the pipe is closed");
  equal(said(env, "push2: display: helper asked for, through io.popen"), 1, "the journal says how");
  noFailures(env);

  -- Neither: the script carries on, and the journal says what there is.
  env = start({ libraries = { string = string, math = math } });
  equal(said(env, "push2: display: helper not started: this MPC gives a script no way to run a program (package.loaded has: math string; push2-helper.so: "), 1, "no way to run a program");
  equal(said(env, "). The installer starts it"), 1, "and who starts it then");
  equal(said(env, "push2: ready"), 1, "the script is ready all the same");
  noFailures(env);
  env = start();
  equal(said(env, "(package.loaded has: nothing; push2-helper.so: "), 1, "an empty package.loaded");

  -- The library, as on the MPC XL, which has neither: loaded once from beside the script, and
  -- its function called with nothing at every plug-in.
  check(io.open(root .. "/controllers/push-2/helper/starter/starter.c"), "the library's source is in the helper's folder");
  local loads, calls = {}, {};
  local function loadlib(path, name)
    loads[#loads + 1] = path .. " " .. name;
    return function(...) calls[#calls + 1] = select("#", ...); end;
  end
  env, push2 = start({ libraries = { string = string }, loadlib = loadlib });
  equal(#loads, 1, "loaded once");
  equal(loads[1], root .. "/controllers/push-2/push2-helper.so push2_start", "the library beside the script, by its full path, and its one function");
  equal(#calls, 1, "called once at OnLoad");
  equal(calls[1], 0, "with no arguments");
  equal(said(env, "push2: display: helper asked for, through push2-helper.so"), 1, "the journal says how");
  push2.OnLoad(); env:tick();
  equal(#loads, 1, "not loaded again at a replug");
  equal(#calls, 2, "but asked for again");
  equal(said(env, "push2: display: helper"), 1, "the same outcome is logged once");
  noFailures(env);

  -- os.execute is used before the library where an MPC has it.
  loads, ran = {}, {};
  env = start({ libraries = { os = { execute = function(command) ran[#ran + 1] = command; return true; end } }, loadlib = loadlib });
  equal(#ran, 1, "os.execute where there is one");
  equal(#loads, 0, "and then no library is loaded");

  -- No library file (Lua's loadlib then returns nil and the reason), and one that raises.
  env = start({ loadlib = function(path) return nil, path .. ": cannot open shared object file", "open"; end });
  equal(said(env, "push2-helper.so: " .. root .. "/controllers/push-2/push2-helper.so: cannot open shared object file). The installer starts it"), 1, "no library: the reason is logged");
  equal(said(env, "push2: ready"), 1, "ready without the library");
  noFailures(env);
  env = start({ loadlib = function() return function() error("it broke"); end; end });
  equal(said(env, "push2: display: helper not started: push2-helper.so failed:"), 1, "the library's function raising");
  equal(said(env, "push2: ready"), 1, "ready after the library raised");

  -- A function that raises, and a package that can't be read: logged, nothing else changes.
  env = start({ libraries = { os = { execute = function() error("not allowed"); end } } });
  equal(said(env, "push2: display: helper not started: os.execute failed:"), 1, "os.execute raising");
  equal(said(env, "push2: ready"), 1, "ready after os.execute raised");
  env = stub.new();
  env.package = setmetatable({}, { __index = function() error("no package"); end });
  push2 = env:load(SCRIPT, "push2");
  push2.OnLoad(); env:tick();
  equal(said(env, "push2: display: helper not started: this MPC gives a script no way"), 1, "package.loaded raising");
  equal(said(env, "push2: ready"), 1, "ready without package.loaded");
end);

test("play colour: a clip like the play colour, and one without a colour, pulse from dim", function()
  local env = start();
  local from, to = playing(env, 0xFFFFFFFF);                -- a white clip (palette 64), white play colour
  equal(from, 64 + DIM, "white clip: from its dim colour"); equal(to, PLAY, "white clip: to the play colour");
  from, to = playing(env, 0);                               -- no colour: shown white when ready
  equal(from, GREY, "clip without a colour: from grey"); equal(to, PLAY, "clip without a colour: to the play colour");
  from, to = playing(env, 0xFFFF0000);                      -- red (palette 66) is nothing like white
  equal(from, 66, "red clip: from its own colour"); equal(to, PLAY, "red clip: to the play colour");
end);

test("settings.txt: playColour green, clip, a hex colour; unknown values keep the default", function()
  local env = start({ settings = "playColour = green\n" });
  equal(paletteRGB(env, PLAY), "00FF00", "green");
  local from, to = playing(env, 0xFF00FF00);                -- a green clip (65) with a green play colour
  equal(from, 65 + DIM, "green on green: from dim"); equal(to, PLAY, "green on green: to the play colour");
  from = playing(env, 0xFFFF0000);
  equal(from, 66, "red clip with a green play colour: from its own colour");

  env = start({ settings = "theme = neon\nplayColour = clip\n" });
  equal(paletteRGB(env, PLAY), "00E5FF", "clip: the scene buttons use the theme's play colour");
  local channel;
  from, to, channel = playing(env, 0xFFFF0000);             -- the clip's own colour, dim to bright
  equal(from, 66 + DIM, "clip: from dim"); equal(to, 66, "clip: to bright"); equal(channel, PULSE, "clip: pulses");
  from, to = playing(env, 0);
  equal(from, GREY, "clip, no colour: from grey"); equal(to, WHITE, "clip, no colour: to white");

  for text, want in pairs({ ['playColour = "ff8800"'] = "FF8800", ['playColour = "#0080FF"'] = "0080FF",
                            ["playColour = FF8800"] = "FF8800", ["playColor = white\ntheme = terminal"] = "FFFFFF",
                            ["playColour = theme\ntheme = Terminal"] = "00FF40" }) do
    env = start({ settings = text });
    equal(paletteRGB(env, PLAY), want, text);
    noFailures(env);
  end

  -- Nothing here is a setting: the defaults stay, and the journal says why.
  for text, why in pairs({ ["playColour = purple"] = "playColour must be", ["playColour = 123456"] = "playColour must be",
                           ["theme = disco"] = "theme must be one of studio, arc, vintage, neon, neondark, terminal, darknet, redroom, pulsar, refinement, paper, aurora, slowops, brutalism, retrofuture, afrofuture, swisspunk, technoindustrial, zine, renaissance, artificer",
                           ["theme = "] = "settings.txt not understood", ["error('x')"] = "settings.txt not understood" }) do
    env = start({ settings = text });
    equal(paletteRGB(env, PLAY), "FFFFFF", text .. ": play colour");
    equal(paletteRGB(env, GREEN), "00FF00", text .. ": theme");
    local said = false;
    for _, line in ipairs(env.logs) do if line:find("push2: settings: theme studio, play colour theme, keys C Major, chromatic (", 1, true) and line:find(why, 1, true) then said = true; end end
    check(said, text .. ": the journal should say '" .. why .. "', got " .. table.concat(env.logs, " | "));
    noFailures(env);
  end
  -- One good setting is kept when the other is not.
  env = start({ settings = "theme = aurora\nplayColour = purple\n" });
  equal(paletteRGB(env, PLAY), "40FFB0", "aurora with a bad play colour: the theme's own");
end);

test("settings.txt is read from the script's folder, at load and again at every plug-in", function()
  local env = stub.new();
  local push2 = env:load(SCRIPT, "push2");
  equal(env.loadfilePaths[1], root .. "/controllers/push-2/settings.txt", "the file asked for");
  local lines = #env.logs;
  push2.OnLoad(); env:tick();
  equal(#env.loadfilePaths, 2, "read again at OnLoad");
  for i = lines + 1, #env.logs do check(not env.logs[i]:find("settings:", 1, true), "the same outcome is logged once"); end
  equal(paletteRGB(env, RED), "FF0000", "default theme");
  env.settings = "theme = vintage";                           -- edited, then the Push plugged in again
  push2.OnLoad(); env:tick();
  equal(paletteRGB(env, RED), "FF1400", "the edit applies");
  equal(paletteRGB(env, PLAY), "FF8C00", "and brings the theme's play colour");
  check(table.concat(env.logs, "\n"):find("push2: settings: theme vintage, play colour theme", 1, true), "the new outcome is logged");
  noFailures(env);
end);

test("Setup steps through the themes, Shift+Setup back: lights, display state and a save line", function()
  local env = start({ filesystem = false });               -- the state goes to the log, as on the MPC
  local _, colour = env:lastSent("cc", CC.setup);
  equal(colour, GREY, "Setup is lit as a button that works");
  local order = { "arc", "vintage", "neon", "neondark", "terminal", "darknet", "redroom", "pulsar", "refinement", "paper", "aurora",
                  "slowops", "brutalism", "retrofuture", "afrofuture", "swisspunk", "technoindustrial", "zine", "renaissance",
                  "artificer", "studio" };
  for _, id in ipairs(order) do
    env:clearSent(); env.logs = {}; env.calls = {};
    equal(env:press(CC.setup), "script", "Setup goes to the script");
    local said = table.concat(env.logs, "\n");
    check(said:find("push2: @display save theme=" .. id, 1, true), id .. ": save line, got " .. said);
    check(table.concat(env.calls, "; "):find("ShowTUIFeedback Push 2: theme", 1, true), id .. ": shown on the MPC's screen");
    -- only the 12 fixed entries are rewritten, then applied, then every light is sent again
    local entries, reapplied, leds = 0, false, 0;
    for _, m in ipairs(env.sent) do
      if m.kind == "sysex" and m.bytes:byte(6) == 0x03 then
        entries = entries + 1;
        check(m.bytes:byte(7) <= PLAY, id .. ": an MPC colour entry was rewritten");
        check(not reapplied, id .. ": entries must come before the reapply");
      elseif m.kind == "sysex" and m.bytes:byte(6) == 0x05 then reapplied = true;
      elseif m.kind ~= "sysex" then leds = leds + 1; check(reapplied, id .. ": lights before the palette"); end
    end
    equal(entries, 12, id .. ": palette entries");
    check(leds > 64, id .. ": lights are sent again");
    env:tick();
    check(table.concat(env.logs, "\n"):find('@display status "theme":"' .. id .. '"', 1, true), id .. ": theme in the display state");
  end
  env:clearSent();
  env:cc(CC.shift, 127); env:press(CC.setup); env:cc(CC.shift, 0);
  equal(paletteRGB(env, PLAY), "FF5A18", "Shift+Setup from studio goes back to artificer, the last");
  noFailures(env);
end);

test("every theme: twenty-one of them, distinct lights, mute / solo / record / play told apart", function()
  local env = start();
  local seen, count, key = {}, 0, nil;
  repeat
    env:clearSent();
    env:press(CC.setup);
    key = "";
    local rgb = {};
    for index = GREY, PLAY do rgb[index] = paletteRGB(env, index); key = key .. rgb[index]; end
    check(not seen[key], "two themes have the same lights");
    seen[key] = true; count = count + 1;
    for _, pair in ipairs({ { ORANGE, BLUE }, { ORANGE, RED }, { BLUE, RED }, { GREEN, RED }, { GREEN, ORANGE } }) do
      check(rgb[pair[1]] ~= rgb[pair[2]], "colours " .. pair[1] .. " and " .. pair[2] .. " are the same");
    end
    equal(paletteRGB(env, OFF), "000000", "off must stay black");
  until paletteRGB(env, GREEN) == "00FF00" and paletteRGB(env, RED) == "FF0000" or count > 40;   -- back at studio
  equal(count, 21, "themes");
end);

test("unused buttons are taken by the script, dark, and do nothing", function()
  local env = start();
  env.calls = {};
  equal(env:press(CC.browse), "script", "Browse goes to the script");
  equal(#env.calls, 0, "and does nothing");
  local _, colour = env:lastSent("cc", CC.browse);
  equal(colour, OFF, "its light is off");
  equal(env:cc(64, 127), "through", "the sustain pedal passes through");
end);

suite.finish();
