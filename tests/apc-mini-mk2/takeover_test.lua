-- APC mini mk2: the fader takeover rules (pickup / scaled / jump).
-- Loads the real apcMiniMk2.lua against a small stubbed MPC and drives the fader CCs. Each
-- takeover is read from its own fixtures/<mode>/settings.txt, in the installer's format.
-- Run from anywhere: lua tests/apc-mini-mk2/takeover_test.lua   (or tests/run.sh apc-mini-mk2)
local root = (arg and arg[0] or ""):match("^(.*)/tests/") or ".";
local scriptPath = root .. "/controllers/apc-mini-mk2/apcMiniMk2.lua";
local src = assert(io.open(scriptPath, "r")):read("a");

local realPrint = print;
local totalFails = 0;

local function run(mode)
  local folder = root .. "/tests/apc-mini-mk2/fixtures/" .. mode;
  local logs = {};
  print = function(s) logs[#logs + 1] = tostring(s); end

  local function track() return { Volume = { value = 0 }, Pan = { value = 0.5 }, Send1 = { value = 0 }, Send2 = { value = 0 } }; end
  local tracks = { Count = { value = 8 } };
  for i = 0, 7 do tracks[i] = track(); end
  mpc = { tracks = { normalTracks = tracks, masterTracks = { [0] = track() } } };
  local origin = 0;
  apcMiniMk2 = {
    midiOut = { SendMIDINoteOn = function() end, SendMIDISysex = function() end },
    clipMatrixAperture = { ToGlobalColumn = function(c) return c + origin; end },
    mappings = { script = { AddCCToScript = function() end, RemoveCCToScript = function() end },
                 controlSurface = { qlinks = { AddAbsoluteCCToQLink = function() end, RemoveAbsoluteCCToQLink = function() end } } },
  };
  -- The chunk name is the path the script believes it was loaded from: it finds settings.txt there.
  assert(load(src, "@" .. folder .. "/apcMiniMk2.lua"))();

  local D = apcMiniMk2;
  local function shift(on) if on then D.HandleMIDINoteOn(0, 122, 127); end end
  local function faderMode(button) D.HandleMIDINoteOn(0, 100 + button, 127); end   -- with shift held
  local function fader(i, v) D.HandleMIDICC(0, 48 + i, v); end
  local fails = 0;
  local function check(what, got, want)
    local ok = math.abs(got - want) < 1e-6;
    if not ok then
      fails = fails + 1;
      realPrint(string.format("  FAIL %-58s got %.4f want %.4f", what, got, want));
    end
  end
  local function pos(v) return v / 127; end
  local function gain(v) return (v / 127) ^ 2; end

  shift(true);           -- stays held: fader handling doesn't depend on it, and it avoids repaints
  local t0, master = tracks[0], mpc.tracks.masterTracks[0];

  local expect = "fader takeover: " .. mode;
  local seen = false;
  for _, l in ipairs(logs) do if l:find(expect, 1, true) then seen = true; end end
  if not seen then fails = fails + 1; realPrint("  FAIL the script did not report " .. expect); end
  -- faders off: nothing is written, but the position is remembered
  t0.Volume.value = 0.25;                   -- = fader position 0.5
  fader(0, 20); check("off: no write", t0.Volume.value, 0.25);
  faderMode(0);                             -- Volume

  if mode == "jump" then
    fader(0, 30); check("jump: snaps to the fader", t0.Volume.value, gain(30));
    fader(0, 90); check("jump: follows", t0.Volume.value, gain(90));
    master.Volume.value = 0.04; fader(8, 100); check("jump: master snaps", master.Volume.value, gain(100));
  elseif mode == "pickup" then
    fader(0, 30); check("pickup: below the value, holds", t0.Volume.value, 0.25);
    fader(0, 60); check("pickup: still below, holds", t0.Volume.value, 0.25);
    fader(0, 70); check("pickup: passed the value, takes over", t0.Volume.value, gain(70));
    fader(0, 90); check("pickup: follows", t0.Volume.value, gain(90));
    fader(0, 127); check("pickup: follows to the top", t0.Volume.value, 1);
    t0.Volume.value = 0.01;                 -- changed on the MPC: position 0.1
    fader(0, 120); check("pickup: value changed elsewhere, holds", t0.Volume.value, 0.01);
    fader(0, 40); check("pickup: coming down, holds", t0.Volume.value, 0.01);
    fader(0, 10); check("pickup: passed it going down, takes over", t0.Volume.value, gain(10));
    -- a fader whose position isn't known yet (first move after plugging in)
    tracks[1].Volume.value = 0.25;
    fader(1, 100); check("pickup: first move, far from the value, holds", tracks[1].Volume.value, 0.25);
    fader(1, 60); check("pickup: second move passes it, takes over", tracks[1].Volume.value, gain(60));
    tracks[2].Volume.value = gain(64);
    fader(2, 65); check("pickup: first move lands on the value, takes over", tracks[2].Volume.value, gain(65));
    -- value at the very top / bottom can still be reached
    tracks[3].Volume.value = 1; fader(3, 50); fader(3, 127); check("pickup: reaches a value at the top", tracks[3].Volume.value, 1);
    fader(3, 100); check("pickup: then follows down", tracks[3].Volume.value, gain(100));
    tracks[4].Volume.value = 0; fader(4, 50); fader(4, 0); fader(4, 30); check("pickup: reaches a value at the bottom", tracks[4].Volume.value, gain(30));
    -- window moved: fader 0 now controls another track and must pick up again
    origin = 4; tracks[4].Volume.value = 0.81;     -- position 0.9; fader 0 is at 10
    fader(0, 20); check("pickup: after a window move, holds", tracks[4].Volume.value, 0.81);
    fader(0, 120); check("pickup: after a window move, takes over on passing", tracks[4].Volume.value, gain(120));
    origin = 0;
    -- pan and send use the position itself
    faderMode(1); t0.Pan.value = 0.5;
    fader(0, 100); check("pickup pan: holds", t0.Pan.value, 0.5);
    fader(0, 60); check("pickup pan: passed centre, takes over", t0.Pan.value, pos(60));
    faderMode(2); t0.Send1.value = 0.5;
    fader(0, 50); check("pickup send: holds", t0.Send1.value, 0.5);
    fader(0, 80); check("pickup send: passed it, takes over", t0.Send1.value, pos(80));
    -- master
    master.Volume.value = 0.25; fader(8, 10); fader(8, 20); check("pickup master: holds", master.Volume.value, 0.25);
    fader(8, 90); check("pickup master: takes over", master.Volume.value, gain(90));
    -- device mode: track faders are on Q-Links; leaving it forgets their positions
    faderMode(3); faderMode(0);             -- Device, then Volume
    t0.Volume.value = 0.25;
    fader(0, 100); check("pickup: after Device mode, first move holds", t0.Volume.value, 0.25);
  elseif mode == "scaled" then
    -- fader 0 is at 20 (0.157), value position 0.5
    fader(0, 30);
    check("scaled: moves at once, no snap", math.sqrt(t0.Volume.value), 0.5 + 0.5 * (pos(30) - pos(20)) / (1 - pos(20)));
    fader(0, 127); check("scaled: meets the fader at the top", t0.Volume.value, 1);
    fader(0, 100); check("scaled: in sync, follows exactly", t0.Volume.value, gain(100));
    t0.Volume.value = 0.01;                 -- changed on the MPC: position 0.1, fader at 100
    fader(0, 50); check("scaled: down by the same share", math.sqrt(t0.Volume.value), 0.1 * 50 / 100);
    fader(0, 0); check("scaled: meets the fader at the bottom", t0.Volume.value, 0);
    tracks[1].Volume.value = 0.25;
    fader(1, 100); check("scaled: first move only notes the position", tracks[1].Volume.value, 0.25);
    fader(1, 100); check("scaled: no movement, no change", tracks[1].Volume.value, 0.25);
    faderMode(1); t0.Pan.value = 0.5;       -- fader 0 is at 0
    fader(0, 64); check("scaled pan: up by the same share", t0.Pan.value, 0.5 + 0.5 * pos(64));
    master.Volume.value = 0.25; fader(8, 100); fader(8, 127); check("scaled master: meets at the top", master.Volume.value, 1);
  end

  for _, l in ipairs(logs) do
    if l:find("failed") then fails = fails + 1; realPrint("  FAIL the script logged: " .. l); end
  end
  print = realPrint;
  print(string.format("  %s takeover %s", fails == 0 and "ok  " or "FAIL", mode));
  totalFails = totalFails + fails;
end

for _, mode in ipairs({ "pickup", "scaled", "jump" }) do run(mode); end
os.exit(totalFails == 0 and 0 or 1);
