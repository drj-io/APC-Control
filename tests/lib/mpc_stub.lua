-- mpc_stub.lua: a stand-in for the MPC's device-script environment, so a controller script can
-- be loaded and exercised on a computer.
--
--   local stub = dofile(root .. "/tests/lib/mpc_stub.lua");
--   local env = stub.new();                       -- a fresh fake MPC
--   local device = env:load(path, "push2");       -- runs the script; returns its device table
--   device.OnLoad(); env:tick();                  -- plug in; let the script's timer fire
--   env:cc(85, 127);                              -- the device sends CC 85 value 127
--   env.sent                                      -- every MIDI message the script sent
--
-- It models what the scripts rely on: MIDI out, input routing (one target per note or CC), the
-- property objects (listen / stopListening / .value), the clip-matrix aperture, tracks, the
-- sequencer, the timer. Anything a script asks for that the stub doesn't have raises an error
-- naming it, so a typo or an untested API call fails the test instead of passing silently.
-- The names and shapes follow what MPC OS 3.10.1.12 exposes (docs/mpc-controller-scripts.md).
local M = {};

-- A table that raises on a missing member instead of returning nil.
local function strict(name, t)
  return setmetatable(t, { __index = function(_, k)
    error(name .. "." .. tostring(k) .. " does not exist in the stub", 2);
  end });
end

-- An MPC property: p.value reads, p.value = x writes and tells the listeners,
-- p:listen(fn, key), p:stopListening(key). env.listenerCount counts live listeners.
local function newProperty(env, name, initial)
  local value, listeners = initial, {};
  local p = {};
  local methods = {
    listen = function(self, fn, key)
      assert(self == p, name .. ":listen called with '.' instead of ':'");
      assert(type(fn) == "function" and key ~= nil, name .. ":listen needs a function and a key");
      if not listeners[key] then env.listenerCount = env.listenerCount + 1; end
      listeners[key] = fn;
    end,
    stopListening = function(self, key)
      assert(self == p, name .. ":stopListening called with '.' instead of ':'");
      if listeners[key] then env.listenerCount = env.listenerCount - 1; end
      listeners[key] = nil;
    end,
  };
  return setmetatable(p, {
    __index = function(_, k)
      if k == "value" then return value; end
      if methods[k] then return methods[k]; end
      error(name .. "." .. tostring(k) .. " does not exist in the stub", 2);
    end,
    __newindex = function(_, k, v)
      if k ~= "value" then error(name .. "." .. tostring(k) .. " can't be set", 2); end
      local changed = value ~= v;
      value = v;
      if changed then
        local snapshot = {};
        for _, fn in pairs(listeners) do snapshot[#snapshot + 1] = fn; end
        for _, fn in ipairs(snapshot) do fn(v); end
      end
    end,
  });
end

local function newTrack(env, name, colour, kind)
  local t = {};
  local function prop(key, initial) t[key] = newProperty(env, name .. "." .. key, initial); end
  prop("Volume", 0.5); prop("Pan", 0.5);
  prop("Send1", 0); prop("Send2", 0); prop("Send3", 0); prop("Send4", 0);
  prop("Mute", false); prop("Solo", false); prop("RecArm", false);
  prop("Colour", colour or 0xFFFF0000); prop("Name", name); prop("Type", kind or "Plugin");
  t.SetMute = function(on) t.Mute.value = on; end
  t.SetSolo = function(on) t.Solo.value = on; end
  t.SetRecArm = function(on) t.RecArm.value = on; end
  return strict(name, t);
end

-- stub.new{ tracks = 8, clipWorkflow = true, matrixColumns = 16, matrixRows = 16 }
function M.new(options)
  options = options or {};
  local env = {
    sent = {},            -- { kind = "note"|"noteoff"|"cc"|"sysex", channel, number, value, port, bytes }
    calls = {},           -- names (with arguments) of the MPC functions the script called
    routes = {},          -- "note:<ch>:<n>" / "cc:<ch>:<n>" -> { target = "script"|"pad"|"qlink"|"control", ... }
    routeErrors = {},     -- double mappings and removals of mappings that weren't there
    logs = {},            -- what the script printed
    globals = {},         -- globals the script created (there should be none)
    listenerCount = 0,
    timerMs = nil,        -- the running timer's interval, or nil
    now = 1000,
    handleSysex = false,
  };
  local function called(name, ...)
    local parts = { name };
    for i = 1, select("#", ...) do parts[#parts + 1] = tostring((select(i, ...))); end
    env.calls[#env.calls + 1] = table.concat(parts, " ");
  end
  local function prop(name, initial) return newProperty(env, name, initial); end

  ---------------------------------------------------------------- routing
  local function addRoute(kind, target, extra)
    return function(channel, number, ...)
      local key = kind .. ":" .. channel .. ":" .. number;
      if env.routes[key] then
        env.routeErrors[#env.routeErrors + 1] = key .. " mapped to " .. target .. " while on " .. env.routes[key].target;
      end
      local route = { target = target };
      if extra then route[extra] = (...); end
      env.routes[key] = route;
    end
  end
  local function removeRoute(kind, target)
    return function(channel, number)
      local key = kind .. ":" .. channel .. ":" .. number;
      if env.routes[key] and env.routes[key].target == target then env.routes[key] = nil; end
      -- Removing a mapping that isn't there is harmless on the MPC, and scripts rely on it.
    end
  end

  ---------------------------------------------------------------- the device table
  local originX, originY = 0, 0;
  local matrixColumns, matrixRows = options.matrixColumns or 16, options.matrixRows or 16;
  local aperture = { OriginX = prop("OriginX", 0), OriginY = prop("OriginY", 0),
                     CanMoveLeft = prop("CanMoveLeft", false), CanMoveRight = prop("CanMoveRight", false),
                     CanMoveUp = prop("CanMoveUp", false), CanMoveDown = prop("CanMoveDown", false),
                     ActiveMatrix = prop("ActiveMatrix", "Normal"),
                     clipProperties = {}, sceneProperties = {}, trackProperties = {} };
  for col = 0, 15 do
    aperture.clipProperties[col] = {};
    for row = 0, 15 do
      local name = "clip[" .. col .. "][" .. row .. "]";
      aperture.clipProperties[col][row] = strict(name, {
        State = prop(name .. ".State", 1), Colour = prop(name .. ".Colour", 0),
        Selected = prop(name .. ".Selected", false), Name = prop(name .. ".Name", "") });
    end
    aperture.trackProperties[col] = strict("trackProperties[" .. col .. "]", {
      Colour = prop("trackProperties.Colour", 0), Name = prop("trackProperties.Name", ""),
      Type = prop("trackProperties.Type", "Plugin"), Selected = prop("trackProperties.Selected", false),
      State = prop("trackProperties.State", 0) });
    aperture.sceneProperties[col] = strict("sceneProperties[" .. col .. "]", {
      State = prop("scene.State", 1), Colour = prop("scene.Colour", 0), Name = prop("scene.Name", "") });
  end
  local width, height = 8, 8;
  local function moveTo(x, y)
    originX = math.max(0, math.min(matrixColumns - width, x));
    originY = math.max(0, math.min(matrixRows - height, y));
    aperture.OriginX.value = originX;
    aperture.OriginY.value = originY;
    aperture.CanMoveLeft.value = originX > 0;
    aperture.CanMoveRight.value = originX + width < matrixColumns;
    aperture.CanMoveUp.value = originY > 0;
    aperture.CanMoveDown.value = originY + height < matrixRows;
  end
  for _, name in ipairs({ "SetFollowsTUI", "SetFollowsTUIActiveMatrix", "SetLabel", "Show", "Hide",
                          "TriggerClip", "SelectClip", "TriggerRow", "StopClipsOnTrack", "SelectTrack" }) do
    aperture[name] = function(...) called("aperture." .. name, ...); end
  end
  aperture.SetColumns = function(n) width = n; moveTo(originX, originY); end
  aperture.SetRows = function(n) height = n; moveTo(originX, originY); end
  aperture.MoveToColumn = function(x) moveTo(x, originY); end
  aperture.MoveToRow = function(y) moveTo(originX, y); end
  aperture.MoveLeft = function(n) moveTo(originX - n, originY); end
  aperture.MoveRight = function(n) moveTo(originX + n, originY); end
  aperture.MoveUp = function(n) moveTo(originX, originY - n); end
  aperture.MoveDown = function(n) moveTo(originX, originY + n); end
  -- On the MPC XL (2026-12-09) these were reported to do nothing, with no error; the same here,
  -- so a script that relies on them fails its tests.
  for _, name in ipairs({ "BankLeft", "BankRight", "BankUp", "BankDown" }) do
    aperture[name] = function() called("aperture." .. name); end
  end
  aperture.ToGlobalColumn = function(col) return col + originX; end
  aperture.ToLocalColumn = function(global)
    local col = global - originX;
    if col < 0 or col >= width then return -1; end
    return col;
  end
  strict("clipMatrixAperture", aperture);

  local function send(kind)
    return function(channel, number, value, port)
      for _, v in ipairs({ channel, number, value, port }) do
        assert(math.type(v) == "integer", "midiOut." .. kind .. ": every argument must be an integer");
      end
      assert(number >= 0 and number <= 127 and value >= 0 and value <= 127 and channel >= 0 and channel <= 15,
             "midiOut." .. kind .. ": out of MIDI range");
      env.sent[#env.sent + 1] = { kind = kind, channel = channel, number = number, value = value, port = port };
    end
  end
  local device = strict("device", {
    clipMatrixAperture = aperture,
    midiOut = strict("midiOut", {
      SendMIDINoteOn = send("note"), SendMIDINoteOff = send("noteoff"), SendMIDICC = send("cc"),
      SendMIDISysex = function(bytes, port)
        assert(type(bytes) == "string" and math.type(port) == "integer", "midiOut.SendMIDISysex(bytes, port)");
        for i = 1, #bytes do assert(bytes:byte(i) < 0x80, "sysex data byte over 7F"); end
        env.sent[#env.sent + 1] = { kind = "sysex", bytes = bytes, port = port };
      end }),
    mappings = strict("mappings", {
      script = strict("mappings.script", {
        AddNoteToScript = addRoute("note", "script"), RemoveNoteToScript = removeRoute("note", "script"),
        AddCCToScript = addRoute("cc", "script"), RemoveCCToScript = removeRoute("cc", "script"),
        SetHandleSysex = function(on) env.handleSysex = on; end }),
      pads = strict("mappings.pads", {
        AddNoteToMpcPad = addRoute("note", "pad", "pad"), RemoveNoteToMpcPad = removeRoute("note", "pad"),
        AddNoteToVirtualPad = addRoute("note", "virtualPad", "pad"),
        RemoveNoteToVirtualPad = removeRoute("note", "virtualPad") }),
      controlSurface = strict("mappings.controlSurface", {
        AddCCToControl = addRoute("cc", "control", "control"), RemoveCCToControl = removeRoute("cc", "control"),
        qlinks = strict("mappings.controlSurface.qlinks", {
          AddAbsoluteCCToQLink = addRoute("cc", "qlink", "qlink"), RemoveAbsoluteCCToQLink = removeRoute("cc", "qlink"),
          AddInfiniteCCToQLink = addRoute("cc", "qlink", "qlink"), RemoveInfiniteCCToQLink = removeRoute("cc", "qlink"),
          SetQLinkFineAdjust = function(on) env.qlinkFine = on; end }) }) }),
    timer = strict("timer", {
      Start = function(ms) env.timerMs = ms; end,
      Stop = function() env.timerMs = nil; end,
      Now = function() return env.now; end }),
  });
  env.device = device;

  ---------------------------------------------------------------- the mpc table
  local tracks = { Count = prop("normalTracks.Count", options.tracks or 8) };
  for i = 0, (options.tracks or 8) - 1 do tracks[i] = newTrack(env, "track" .. i); end
  local sequencer = {
    Playing = prop("Playing", false), RecordState = prop("RecordState", 0), OverdubState = prop("OverdubState", 0),
    Loop = prop("Loop", true), MetronomeEnabled = prop("MetronomeEnabled", false),
    quantiser = strict("quantiser", { Enabled = prop("quantiser.Enabled", false) }),
  };
  sequencer.TogglePlay = function() called("TogglePlay"); sequencer.Playing.value = not sequencer.Playing.value; end
  sequencer.TogglePlayStart = function() called("TogglePlayStart"); sequencer.Playing.value = not sequencer.Playing.value; end
  sequencer.Stop = function() called("Stop"); sequencer.Playing.value = false; end
  sequencer.Record = function() called("Record"); sequencer.RecordState.value = 1; end
  sequencer.Overdub = function() called("Overdub"); sequencer.OverdubState.value = 1; end
  local project = { BPM = prop("BPM", 120), GlobalAutomationFilterType = prop("GlobalAutomationFilterType", "Off") };
  project.AdvanceGlobalAutomationFilterType = function()
    local nextType = { Off = "Read", Read = "Write", Write = "Off" };
    project.GlobalAutomationFilterType.value = nextType[project.GlobalAutomationFilterType.value];
  end
  local pads = {};
  for i = 0, 15 do pads[i] = strict("pads[" .. i .. "]", { Colour = prop("pad.Colour", 0) }); end
  pads.CurrentBank = prop("CurrentBank", 0);
  local qlinks = {};
  for i = 0, 15 do
    qlinks[i] = strict("qlinks[" .. i .. "]", { TargetName = prop("qlink.TargetName", "Q" .. (i + 1)),
                                                 ValueString = prop("qlink.ValueString", "0%") });
  end
  -- mpc.filesystem: options.filesystem = false leaves it out; "relative" refuses absolute paths
  -- (returns false, as a failed write does).
  env.files, env.fileWrites = {}, 0;
  local filesystem = strict("mpc.filesystem", {
    Write = function(path, data, mode)
      assert(type(path) == "string" and type(data) == "string" and type(mode) == "string", "filesystem.Write(path, data, mode)");
      if options.filesystem == "relative" and path:sub(1, 1) == "/" then return false; end
      env.files[path] = data;
      env.fileWrites = env.fileWrites + 1;
      return true;
    end });
  local mpc = strict("mpc", {
    features = strict("mpc.features", { UseClipWorkflow = prop("UseClipWorkflow", options.clipWorkflow ~= false) }),
    tracks = strict("mpc.tracks", {
      normalTracks = tracks,
      masterTracks = { [0] = newTrack(env, "master") },
      currentTrack = strict("currentTrack", { Index = prop("currentTrack.Index", 0), Name = prop("currentTrack.Name", "track0"),
                                              Type = prop("currentTrack.Type", "Plugin"), Colour = prop("currentTrack.Colour", 0) }) }),
    sequencer = strict("mpc.sequencer", sequencer),
    project = strict("mpc.project", project),
    commandManager = strict("mpc.commandManager", { Undo = function() called("Undo"); end, Redo = function() called("Redo"); end }),
    clipMatrix = strict("mpc.clipMatrix", { StopAllClips = function() called("StopAllClips"); end }),
    controlSurface = strict("mpc.controlSurface", { pads = pads, qlinks = qlinks }),
    filesystem = options.filesystem ~= false and filesystem or nil,
    ui = strict("mpc.ui", { ShowTUIFeedback = function(...) called("ShowTUIFeedback", ...); end }),
  });
  env.mpc = mpc;
  env.aperture = aperture;
  env.tracks = tracks;

  -- loadfile, the one way a script can read a file: scripts read a settings.txt from their own
  -- folder with it. env.settings (from options.settings; a test may change it) is that file's
  -- text, nil for no file. No other file exists. env.loadfilePaths lists what was asked for.
  env.settings, env.loadfilePaths = options.settings, {};
  local function fakeLoadfile(path, mode, chunkEnv)
    env.loadfilePaths[#env.loadfilePaths + 1] = tostring(path);
    if env.settings == nil or not tostring(path):find("/settings%.txt$") then
      return nil, "cannot open " .. tostring(path);
    end
    return load(env.settings, "@" .. tostring(path), mode, chunkEnv);
  end

  ---------------------------------------------------------------- driving it
  -- The libraries the MPC software has loaded, as a script finds them in package.loaded. A
  -- script is given no io and no os, but on the MPC XL package.loaded holds them all the same.
  -- options.libraries is that table (default: empty, so that a script under test can never run
  -- a program on this computer); env.commands lists what was run through a stand-in made with
  -- stub.execute or stub.popen.
  env.commands = {};
  env.package = { loaded = options.libraries or {}, loadlib = options.loadlib };

  -- Run a controller script the way the MPC does: no io, os, coroutine or utf8; print goes to
  -- env.logs; the device table is a global named after the script. Returns the device table.
  function env:load(path, name)
    local f = assert(io.open(path, "r"));
    local source = f:read("a");
    f:close();
    local hidden = { io = true, os = true, coroutine = true, utf8 = true };
    local sandbox = setmetatable({}, {
      __index = function(_, k)
        if k == "mpc" then return mpc; end
        if k == name then return device; end
        if k == "print" then return function(...) env.logs[#env.logs + 1] = table.concat({ ... }, "\t"); end end
        if hidden[k] then return nil; end
        if k == "loadfile" then return fakeLoadfile; end
        if k == "package" then return env.package; end
        if k == "require" then return function(name) error("module '" .. tostring(name) .. "' not found", 2); end end
        return _G[k];
      end,
      __newindex = function(t, k, v) env.globals[#env.globals + 1] = tostring(k); rawset(t, k, v); end,
    });
    assert(load(source, "@" .. path, "t", sandbox))();
    return device;
  end

  -- Messages from the device. They go where the routing sends them; the return value is the
  -- target ("script", "pad", "qlink", "control") or "through" for an unmapped message, which
  -- on the MPC carries on to the current track.
  local function incoming(kind, handler)
    return function(self, number, value, channel)
      channel = channel or 0;
      local route = env.routes[kind .. ":" .. channel .. ":" .. number];
      if not route then return "through"; end
      if route.target == "script" then rawget(device, handler(value))(channel, number, value); end
      return route.target, route;
    end
  end
  env.note = incoming("note", function(velocity) return velocity > 0 and "HandleMIDINoteOn" or "HandleMIDINoteOff"; end);
  env.cc = incoming("cc", function() return "HandleMIDICC"; end);
  -- A button: press and release.
  function env:press(cc) local target = self:cc(cc, 127); self:cc(cc, 0); return target; end

  -- Let the running timer fire once (the script may stop or restart it in HandleTimer).
  function env:tick()
    if self.timerMs then self.now = self.now + self.timerMs; rawget(device, "HandleTimer")(); return true; end
    return false;
  end

  function env:clearSent() self.sent = {}; end
  function env:countRoutes(target)
    local n = 0;
    for _, route in pairs(self.routes) do if not target or route.target == target then n = n + 1; end end
    return n;
  end
  -- The last LED message sent for a pad note or a button CC: channel, value (nil if none).
  function env:lastSent(kind, number)
    for i = #self.sent, 1, -1 do
      local m = self.sent[i];
      if m.kind == kind and m.number == number then return m.channel, m.value; end
    end
  end
  -- Did the script log a failed API call?
  function env:failures()
    local out = {};
    for _, line in ipairs(self.logs) do if line:find("failed", 1, true) then out[#out + 1] = line; end end
    return out;
  end

  return env;
end

-- A tiny test runner: stub.suite() -> test(name, fn), check(condition, message), equal(got, want,
-- message), finish(). A test that raises counts as failed.
function M.suite()
  local failures, current, count = 0, nil, 0;
  local s = {};
  function s.check(condition, message)
    if not condition then error(message or "check failed", 2); end
  end
  function s.equal(got, want, message)
    if got ~= want then
      error((message or "value") .. ": got " .. tostring(got) .. ", want " .. tostring(want), 2);
    end
  end
  function s.test(name, fn)
    count = count + 1;
    local ok, err = xpcall(fn, function(e) return debug.traceback(tostring(e), 2); end);
    if ok then print("  ok   " .. name);
    else failures = failures + 1; print("  FAIL " .. name .. "\n       " .. tostring(err):gsub("\n", "\n       ")); end
  end
  function s.finish()
    print(string.format("  %d test(s), %d failed", count, failures));
    os.exit(failures == 0 and 0 or 1);
  end
  return s;
end

return M;
