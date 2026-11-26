-- Test harness: runs the addon's own Lua under plain lua5.1 with a mocked WoW API, and
-- simulates SEVERAL clients at once. Each client loads the addon's files into its own
-- environment (its own globals, saved variables, units, zone, guild); a World holds what
-- they share: the server's clock, timers, and a tiny guild addon channel with the client's
-- rules (255 bytes a message; 10 messages per sender, one more every second; a message
-- reaches every member of the sender's guild, the sender included).
local H = {}
local ADDON = "PilsnerPatrol"
H.SECRET = setmetatable({}, { __tostring = function() return "<secret>" end })

local function tocFiles(dir)
  local files = {}
  for line in io.lines(dir .. "/" .. ADDON .. ".toc") do
    line = line:gsub("%s+$", "")
    if line:match("%.lua$") and not line:match("^#") then files[#files + 1] = line end
  end
  return files
end

-- Any widget: remembers scripts, text, visibility; every other method is a no-op that
-- returns another widget, which is all the drawing code needs.
local function widget(client, kind, name)
  local f = { events = {}, scripts = {}, kind = kind, name = name, vis = kind ~= "Frame" and kind ~= "Button" and kind ~= "EditBox" or true }
  function f:RegisterEvent(e) self.events[e] = true end
  function f:SetScript(k, fn) self.scripts[k] = fn end
  function f:GetScript(k) return self.scripts[k] end
  function f:HookScript(k, fn) self.scripts[k] = fn end
  function f:Show() self.vis = true end
  function f:Hide() self.vis = false end
  function f:SetShown(on) self.vis = on and true or false end
  function f:IsShown() return self.vis end
  function f:SetText(t)
    self.text = t
    if self.scripts.OnTextChanged then self.scripts.OnTextChanged(self) end
  end
  function f:GetText() return self.text or "" end
  function f:GetPoint() return "CENTER", nil, "CENTER", 0, 0 end
  function f:GetLeft() return rawget(self, "left") or 100 end
  function f:GetTop() return rawget(self, "top") or 500 end
  function f:SetHeight(h) self.height = h end
  function f:SetFocus() client.focus = self end
  function f:ClearFocus() if client.focus == self then client.focus = nil end end
  return setmetatable(f, { __index = function() return function() return widget(client, "Region") end end })
end

local World = {}
World.__index = World

function H.world(opts)
  opts = opts or {}
  return setmetatable({
    clock = opts.clock or 1794300000, clients = {}, timers = {}, tickers = {}, pending = {}, log = {},
    maxLen = 0, seq = 0, senderFormat = opts.senderFormat or function(name) return name end,
    rosterFormat = opts.rosterFormat or function(name) return name end,
    dir = opts.dir or (os.getenv("PP_ADDON_DIR") or "PilsnerPatrol"),
  }, World)
end

-- What a client's SendAddonMessage does. Returns the client's result code.
function World:send(client, prefix, text, channel)
  assert(type(text) == "string" and #text <= 255, "addon message over 255 bytes: " .. #tostring(text))
  assert(#prefix <= 16, "prefix over 16 characters")
  if channel ~= "GUILD" or not client.guild then return 9 end
  if client.sendFails then return client.sendFails end
  local t = client.throttle
  t.tokens = math.min(10, t.tokens + (self.clock - t.at))
  t.at = self.clock
  if t.tokens < 1 then
    client.throttled = client.throttled + 1
    return 3 -- AddonMessageThrottle
  end
  t.tokens = t.tokens - 1
  if #text > self.maxLen then self.maxLen = #text end
  self.log[#self.log + 1] = { from = client.name, text = text, at = self.clock }
  self.pending[#self.pending + 1] = { guild = client.guild, sender = self.senderFormat(client.name), prefix = prefix, text = text }
  return 0
end

-- A message from someone who is not one of the clients (a forgery, a flood).
function World:inject(guild, sender, text)
  self.pending[#self.pending + 1] = { guild = guild, sender = sender, prefix = ADDON, text = text }
end

function World:deliver()
  local batch = self.pending
  self.pending = {}
  for _, m in ipairs(batch) do
    for _, c in ipairs(self.clients) do
      if c.online and c.guild == m.guild then c:fire("CHAT_MSG_ADDON", m.prefix, m.text, "GUILD", m.sender) end
    end
  end
end

function World:advance(seconds)
  local steps = math.floor(seconds / 0.25 + 0.5)
  for _ = 1, steps do
    self.clock = self.clock + 0.25
    self:deliver()
    local due = {}
    for i = #self.timers, 1, -1 do
      if self.timers[i].at <= self.clock then due[#due + 1] = table.remove(self.timers, i) end
    end
    table.sort(due, function(a, b)
      if a.at ~= b.at then return a.at < b.at end
      return a.seq < b.seq
    end)
    for _, t in ipairs(due) do
      if t.client.online then t.fn() end
    end
    for _, t in ipairs(self.tickers) do
      if t.client.online and t.next <= self.clock then
        t.next = self.clock + t.every
        t.fn()
      end
    end
  end
end

-- Jump the clock without running the steps in between (days later).
function World:jump(seconds)
  self.clock = self.clock + seconds
  for _, c in ipairs(self.clients) do c.throttle.at = self.clock end
end

function World:count(pattern, from)
  local n = 0
  for i = (from or 0) + 1, #self.log do
    if self.log[i].text:find(pattern) then n = n + 1 end
  end
  return n
end

function World:roster(guild)
  local names = {}
  for _, c in ipairs(self.clients) do
    if c.guild == guild then names[#names + 1] = self.rosterFormat(c.name) end
  end
  return names
end

local Client = {}
Client.__index = Client

function Client:fire(event, ...)
  for _, f in ipairs(self.frames) do
    if f.events[event] and f.scripts.OnEvent then f.scripts.OnEvent(f, event, ...) end
  end
end

-- An enemy player unit as the client would show it.
function Client:unit(token, u)
  if u then
    u.guid = u.guid or ("Player-1-" .. u.name:gsub("%W", ""))
    if u.enemy == nil then u.enemy = true end
    if u.player == nil then u.player = true end
    u.class, u.level, u.guild = u.class or "ROGUE", u.level or 30, u.guild or ""
  end
  self.units[token] = u
  return u
end

function Client:see(token, u)
  self:unit(token, u)
  if token == "target" then self:fire("PLAYER_TARGET_CHANGED")
  elseif token == "mouseover" then self:fire("UPDATE_MOUSEOVER_UNIT")
  else self:fire("NAME_PLATE_UNIT_ADDED", token) end
end

-- Combat lockdown starts after the "disabled" event's handlers and is over before the
-- "enabled" event's, as on the client.
function Client:enterCombat()
  self:fire("PLAYER_REGEN_DISABLED")
  self.combat = true
end
function Client:leaveCombat()
  self.combat = false
  self:fire("PLAYER_REGEN_ENABLED")
end

-- The player's mouse click on a secure button: what SecureActionButtonTemplate does with a
-- "macro" button. /cleartarget and /targetexact (with [noexists]) are understood; the target
-- is whichever unit the test put under that exact name in self.reachable.
function Client:click(frame)
  assert(frame and frame.secure, "not a secure button")
  if not frame:IsShown() then return false end
  local kind = frame.attrs.type1 or frame.attrs.type
  if kind ~= "macro" then return false end
  self.clicks[#self.clicks + 1] = frame.attrs.macrotext
  for line in (frame.attrs.macrotext or ""):gmatch("[^\n]+") do
    if line == "/cleartarget" then
      self.targeted = nil
    else
      local cond, name = line:match("^/targetexact%s+(%[[^%]]*%])%s*(.+)$")
      if not cond then name = line:match("^/targetexact%s+(.+)$") end
      if name and not (cond == "[noexists]" and self.targeted) then
        if self.reachable[name] then self.targeted = name end
      end
    end
  end
  return true
end

function Client:slash(text) self.env.SlashCmdList.PILSNERPATROL(text) end
function Client:hash() return (self.ns.Data.Hashes(self.ns.store)) end
function Client:player(name) return self.ns.store.players[self.ns.Data.Key(name)] end
function Client:said(pattern)
  for _, line in ipairs(self.printed) do
    if line:find(pattern) then return line end
  end
  return nil
end
function Client:logout()
  self.online = false
  return self.env.PilsnerPatrolDB
end

function World:client(name, opts)
  opts = opts or {}
  local world = self
  local c = setmetatable({
    name = name, world = world, guild = opts.guild == nil and "Homeguild" or (opts.guild or nil), frames = {}, named = {},
    units = {}, printed = {}, sounds = {}, notices = {}, errors = {}, menus = {}, cvars = { nameplateShowEnemies = true },
    zone = opts.zone or "Stranglethorn Vale", sub = opts.sub or "", instance = false, combat = false, lockdown = false,
    throttle = { tokens = 10, at = world.clock }, throttled = 0, online = true, recap = nil,
    guid = "Player-1-" .. name:gsub("%W", ""), seed = 0, roster = opts.roster,
    secureOps = {}, blocked = {}, clicks = {}, reachable = {}, selfTargets = {},
  }, Client)
  for i = 1, #name do c.seed = (c.seed * 31 + name:byte(i)) % 2147483647 end
  local function random(a, b)
    c.seed = (c.seed * 1103515245 + 12345) % 2147483648
    local r = c.seed / 2147483648
    if not a then return r end
    if not b then a, b = 1, a end
    return a + math.floor(r * (b - a + 1))
  end
  local mathlib = setmetatable({ random = random }, { __index = math })

  local env = {}
  env._G = env
  env.math = mathlib
  env.PilsnerPatrolDB = opts.db
  env.time = function() return math.floor(world.clock) end
  env.GetServerTime = env.time
  env.GetTime = function() return world.clock end
  env.date = function(f, t) return os.date("!" .. f, t or math.floor(world.clock)) end
  env.print = function(...)
    local parts = {}
    for i = 1, select("#", ...) do parts[i] = tostring((select(i, ...))) end
    c.printed[#c.printed + 1] = table.concat(parts, " ")
  end
  env.issecretvalue = function(v) return v == H.SECRET end
  env.CreateFrame = function(kind, frameName, _, template)
    local f = widget(c, kind, frameName)
    if type(template) == "string" and template:find("Secure") then
      -- A secure frame: every change is recorded, and one made in combat lockdown is
      -- refused as the client refuses it (c.blocked; a test asserts it stays empty). The
      -- addon must never click it itself (c.selfTargets).
      f.secure, f.attrs, f.vis = true, {}, true
      local function guard(op, apply)
        f[op] = function(self, ...)
          local call = { frame = frameName, op = op, args = { ... } }
          if c.combat then
            c.blocked[#c.blocked + 1] = call
            return
          end
          c.secureOps[#c.secureOps + 1] = call
          return apply(self, ...)
        end
      end
      guard("SetAttribute", function(self, k, v) self.attrs[k] = v end)
      guard("Show", function(self) self.vis = true end)
      guard("Hide", function(self) self.vis = false end)
      guard("SetPoint", function(self, ...) self.point = { ... } end)
      guard("ClearAllPoints", function(self) self.point = nil end)
      guard("SetSize", function() end)
      function f:GetAttribute(k) return self.attrs[k] end
      function f:Click() c.selfTargets[#c.selfTargets + 1] = "Click " .. tostring(frameName) end
    end
    c.frames[#c.frames + 1] = f
    if frameName then c.named[frameName] = f end
    return f
  end
  env.UIParent = widget(c, "Frame")
  env.UISpecialFrames = {}
  env.SlashCmdList = {}
  env.UNKNOWNOBJECT = "Unknown"
  env.C_Timer = {
    After = function(seconds, fn)
      world.seq = world.seq + 1
      world.timers[#world.timers + 1] = { at = world.clock + seconds, fn = fn, client = c, seq = world.seq }
    end,
    NewTicker = function(seconds, fn)
      world.tickers[#world.tickers + 1] = { every = seconds, next = world.clock + seconds, fn = fn, client = c }
      return { Cancel = function() end }
    end,
  }
  env.Enum = { SendAddonMessageResult = { Success = 0, AddonMessageThrottle = 3 }, TooltipDataType = { Unit = 2 } }
  env.C_ChatInfo = {
    RegisterAddonMessagePrefix = function() return true end,
    SendAddonMessage = function(prefix, text, channel) return world:send(c, prefix, text, channel) end,
    InChatMessagingLockdown = function() return c.lockdown end,
  }
  env.C_GuildInfo = { GuildRoster = function() end }
  env.IsInGuild = function() return c.guild ~= nil end
  env.GetGuildInfo = function(unit)
    if unit == "player" then return c.guild end
    local u = c.units[unit]
    if u and u.secret then return H.SECRET end
    return u and u.guild ~= "" and u.guild or nil
  end
  env.GetNumGuildMembers = function() return #(c.roster or world:roster(c.guild)) end
  env.GetGuildRosterInfo = function(i) return (c.roster or world:roster(c.guild))[i] end
  env.GetNumGroupMembers = function() return 0 end
  -- Forever: a player's own name comes joined, another player's as first name, surname.
  env.UnitName = function(unit)
    if unit == "player" then return c.name end
    local u = c.units[unit]
    if not u then return nil end
    if u.secret then return H.SECRET end
    local first, last = u.name:match("^(%S+)%s+(.+)$")
    if first then return first, last end
    return u.name
  end
  env.GetNormalizedRealmName = function() return "TestRealm" end
  local function flag(field, default)
    return function(a, b)
      local u = c.units[b or a]
      if not u then return default end
      if u.secret then return H.SECRET end
      return u[field]
    end
  end
  env.UnitExists = function(unit) return unit == "player" or c.units[unit] ~= nil end
  env.UnitIsPlayer = flag("player", false)
  env.UnitIsEnemy = flag("enemy", false)
  env.UnitIsDeadOrGhost = function(unit) local u = c.units[unit] return u and u.dead or false end
  env.UnitGUID = function(unit)
    if unit == "player" then return c.guid end
    local u = c.units[unit]
    if u and u.secret then return H.SECRET end
    return u and u.guid or nil
  end
  env.UnitClass = function(unit) local u = c.units[unit] if u then return u.class, u.class end end
  env.UnitLevel = function(unit) local u = c.units[unit] return u and u.level or 0 end
  env.UnitAffectingCombat = function() return c.combat end
  env.InCombatLockdown = function() return c.combat end
  env.IsInInstance = function() return c.instance and true or false, c.instance or "none" end
  env.GetRealZoneText = function() return c.zone end
  env.GetSubZoneText = function() return c.sub end
  env.GetCVarBool = function(name) return c.cvars[name] end
  env.GetCVar = function(name) return c.cvars[name] end
  env.SOUNDKIT = { RAID_WARNING = 8959, ALARM_CLOCK_WARNING_3 = 12889 }
  env.PlaySound = function(id) c.sounds[#c.sounds + 1] = id end
  env.RaidWarningFrame = {}
  env.ChatTypeInfo = { RAID_WARNING = {} }
  env.RaidNotice_AddMessage = function(_, text) c.notices[#c.notices + 1] = text end
  env.GameTooltip = { lines = {} }
  function env.GameTooltip:AddLine(text) self.lines[#self.lines + 1] = text end
  function env.GameTooltip:GetUnit() return "x", c.tooltipUnit or "mouseover" end
  function env.GameTooltip:Show() end
  env.TooltipDataProcessor = { AddTooltipPostCall = function(_, fn) c.tooltipHook = fn end }
  env.Menu = { ModifyMenu = function(tag, fn) c.menus[tag] = fn end }
  env.C_DeathRecap = { GetRecapEvents = function() return c.recap end }
  env.StartDuel = function() end
  -- Protected: an addon calling these by itself would be blocked; the tests assert never.
  for _, fn in ipairs({ "TargetUnit", "TargetByName", "TargetNearestEnemy", "AssistUnit", "FocusUnit", "RunMacroText" }) do
    env[fn] = function(...) c.selfTargets[#c.selfTargets + 1] = fn .. " " .. tostring((...)) end
  end
  env.hooksecurefunc = function(fnName, hook)
    local original = env[fnName]
    env[fnName] = function(...)
      original(...)
      hook(...)
    end
  end
  setmetatable(env, { __index = _G })
  c.env = env

  local ns = {}
  c.ns = ns
  for _, file in ipairs(tocFiles(world.dir)) do
    local chunk = assert(loadfile(world.dir .. "/" .. file))
    setfenv(chunk, env)
    chunk(ADDON, ns)
  end
  world.clients[#world.clients + 1] = c
  c:fire("ADDON_LOADED", ADDON)
  c:fire("PLAYER_LOGIN")
  return c
end

-- ---- a very small test runner ----
local tests, failures, checks = {}, {}, 0
function H.test(name, fn) tests[#tests + 1] = { name = name, fn = fn } end
function H.ok(value, message)
  checks = checks + 1
  if not value then error(message or "expected a true value", 2) end
end
function H.eq(got, want, message)
  checks = checks + 1
  if got ~= want then
    error(("%s: expected %s, got %s"):format(message or "values differ", tostring(want), tostring(got)), 2)
  end
end
function H.run()
  for _, t in ipairs(tests) do
    local ok, err = xpcall(t.fn, function(e) return debug.traceback(tostring(e), 2) end)
    if not ok then
      failures[#failures + 1] = t.name
      io.stderr:write("FAIL " .. t.name .. "\n  " .. tostring(err):gsub("\n", "\n  ") .. "\n")
    end
  end
  print(("%d tests, %d checks, %d failed"):format(#tests, checks, #failures))
  return #failures == 0
end

-- Every client's recorded errors, so a test can say none happened.
function H.noErrors(world)
  for _, c in ipairs(world.clients) do
    local errors = c.env.PilsnerPatrolDB and c.env.PilsnerPatrolDB.errors or {}
    if #errors > 0 then error(c.name .. " recorded an error: " .. tostring(errors[1][2]) .. ": " .. tostring(errors[1][3]), 2) end
  end
end

return H
