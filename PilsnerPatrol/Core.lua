-- PilsnerPatrol: shared setup. Each feature file adds itself to `ns.modules`.
--
-- Safety rules every file follows:
--   * every event handler, timer and click runs under pcall (ns.Safe); an error is written
--     to PilsnerPatrolDB.errors (capped) and never reaches the player;
--   * every value read from the game goes through ns.plain (Forever marks identities
--     "secret" inside instances; a secret value is treated as missing);
--   * the addon never targets by itself (only the target box's secure buttons do, on the
--     player's click), never changes a secure frame in combat, never sends chat by itself
--     (addon messages only) and never changes a setting of the game.
local ADDON, ns = ...
ns.ADDON = ADDON
ns.VERSION = "0.1.2"
ns.modules = {}
ns.NO_GUILD = "(no guild)"

local function printf(text) print("|cffe8b64cPilsnerPatrol:|r " .. tostring(text)) end
ns.printf = printf

-- ---- text helpers ----
local fmt = { GOLD = "e8b64c", MUTED = "8b93a3", GOOD = "6cc38a", BAD = "e57373", RED = "ff3030", ACCENT = "6aa9ff", WHITE = "e6e6e6" }
ns.fmt = fmt
function fmt.color(hex, text) return "|cff" .. hex .. tostring(text) .. "|r" end

-- "just now", "5 min ago", "3 h ago", "12 days ago"
function fmt.ago(seconds)
  if seconds < 90 then return "just now" end
  if seconds < 3600 then return math.floor(seconds / 60 + 0.5) .. " min ago" end
  if seconds < 48 * 3600 then return math.floor(seconds / 3600 + 0.5) .. " h ago" end
  return math.floor(seconds / 86400 + 0.5) .. " days ago"
end

local CLASS_HEX = {
  WARRIOR = "c79c6e", PALADIN = "f58cba", HUNTER = "abd473", ROGUE = "fff569", PRIEST = "ffffff",
  SHAMAN = "0070de", MAGE = "69ccf0", WARLOCK = "9482c9", DRUID = "ff7d0a",
}
function fmt.class(class, text)
  local hex = CLASS_HEX[class or ""]
  return hex and fmt.color(hex, text) or text
end

-- ---- values from the game ----
-- Forever marks some values "secret"; a secret value is never stored, compared or shown.
local function plain(v, fallback)
  if v == nil or (issecretvalue and issecretvalue(v)) then return fallback end
  return v
end
ns.plain = plain

-- Call an API that may be missing or may fail; nil when it does.
local function try(fn, ...)
  if type(fn) ~= "function" then return nil end
  local ok, a, b, c, d, e, f, g = pcall(fn, ...)
  if ok then return a, b, c, d, e, f, g end
  return nil
end
ns.try = try

local function str(v)
  v = plain(v)
  if type(v) == "string" and v ~= "" then return v end
  return nil
end
ns.str = str

-- ---- errors ----
function ns.Error(where, err)
  local db = ns.db
  if not db then return end
  db.errors = db.errors or {}
  local errors = db.errors
  errors[#errors + 1] = { (GetServerTime and GetServerTime()) or time(), tostring(where), tostring(err) }
  while #errors > 20 do table.remove(errors, 1) end
end

-- Wrap a function so that an error in it is recorded and swallowed.
function ns.Safe(where, fn)
  return function(...)
    local ok, a, b, c = pcall(fn, ...)
    if ok then return a, b, c end
    ns.Error(where, a)
    return nil
  end
end

function ns.Call(where, fn, ...)
  if not fn then return nil end
  local ok, a, b, c = pcall(fn, ...)
  if ok then return a, b, c end
  ns.Error(where, a)
  return nil
end

-- ---- time ----
-- Everything saved or sent uses the server's time, so members' clocks agree.
function ns.Now() return (GetServerTime and GetServerTime()) or time() end
-- A local clock with fractions, for intervals only.
function ns.Clock() return (GetTime and GetTime()) or time() end
function ns.After(seconds, fn)
  if C_Timer and C_Timer.After then C_Timer.After(seconds, ns.Safe("timer", fn)) end
end
function ns.Every(seconds, fn)
  if C_Timer and C_Timer.NewTicker then return C_Timer.NewTicker(seconds, ns.Safe("ticker", fn)) end
end
function ns.Random(lo, hi) return lo + math.random() * (hi - lo) end

-- ---- where and who ----
-- True in any instance, battleground or arena, and when the answer can't be read: there
-- the client keeps identities secret, so the addon does nothing.
function ns.InInstance()
  if not IsInInstance then return false end
  local ok, inside, kind = pcall(IsInInstance)
  if not ok then return true end
  if issecretvalue and (issecretvalue(inside) or issecretvalue(kind)) then return true end
  if inside then return true end
  return kind ~= nil and kind ~= "none"
end

function ns.Zone() return str(try(GetRealZoneText)) or "" end

-- A unit's full name. UnitName gives a second value that on Forever is the surname (names
-- are "First Last"; a space is not a realm separator); on a client where it is the realm,
-- it is dropped.
local function sameText(a, b) return a:lower():gsub("[%s%-']", "") == b:lower():gsub("[%s%-']", "") end
function ns.UnitFullName(unit)
  local first, second = try(UnitName, unit)
  first, second = str(first), str(second)
  if not first or first == (UNKNOWNOBJECT or "Unknown") then return nil end
  if second then
    local realm = str(try(GetNormalizedRealmName)) or str(try(GetRealmName))
    if realm and sameText(realm, second) then second = nil end
  end
  if second and not first:find(" ", 1, true) then return first .. " " .. second end
  return first
end

-- What can be read off an enemy player unit, or nil when it is not one (or is secret).
-- Returns a table of plain values: name, guid, class, level, guild, dead.
function ns.ReadUnit(unit, anyPlayer)
  if type(unit) ~= "string" then return nil end
  if plain(try(UnitExists, unit)) ~= true then return nil end
  if plain(try(UnitIsPlayer, unit)) ~= true then return nil end
  if not anyPlayer and plain(try(UnitIsEnemy, "player", unit)) ~= true then return nil end
  local name = ns.UnitFullName(unit)
  if not name then return nil end
  local _, class = try(UnitClass, unit)
  local level = plain(try(UnitLevel, unit))
  local dead = plain(try(UnitIsDeadOrGhost, unit))
  return {
    name = name,
    guid = str(try(UnitGUID, unit)) or "",
    class = str(class) or "",
    level = (type(level) == "number" and level > 0) and level or 0,
    guild = str((try(GetGuildInfo, unit))) or "",
    dead = dead == true,
  }
end

-- ---- the guild's list ----
-- Lists are kept per own guild, so an alt in another guild has a separate one.
local function openStore(name)
  local lists = ns.db.lists
  lists[name] = lists[name] or {}
  local store = lists[name]
  store.players = store.players or {}
  store.guilds = store.guilds or {}
  store.kills = store.kills or {}
  return store
end

function ns.RefreshGuild()
  if not ns.db then return end
  local inGuild = plain(try(IsInGuild)) and true or false
  local name = inGuild and str((try(GetGuildInfo, "player"))) or nil
  if inGuild and not name then return end -- the guild's name is not loaded yet
  local key = name or ns.NO_GUILD
  if ns.store and ns.storeName == key then return end
  ns.guild, ns.storeName, ns.store = name, key, openStore(key)
  for _, module in ipairs(ns.modules) do
    if module.OnStore then ns.Call("OnStore", module.OnStore) end
  end
end

-- ---- events ----
local handlers = {}
local frame = CreateFrame("Frame")
function ns.On(event, fn)
  if not handlers[event] then
    handlers[event] = {}
    pcall(frame.RegisterEvent, frame, event) -- an event this client lacks is skipped
  end
  table.insert(handlers[event], ns.Safe(event, fn))
end
frame:SetScript("OnEvent", function(_, event, ...)
  local list = handlers[event]
  if not list then return end
  for i = 1, #list do list[i](...) end
end)
ns.Fire = function(event, ...) frame:GetScript("OnEvent")(frame, event, ...) end

ns.On("ADDON_LOADED", function(name)
  if name ~= ADDON then return end
  PilsnerPatrolDB = type(PilsnerPatrolDB) == "table" and PilsnerPatrolDB or {}
  local db = PilsnerPatrolDB
  db.schema = 1
  db.lists = db.lists or {}
  db.errors = db.errors or {}
  db.debug = db.debug or {}
  db.settings = db.settings or {}
  local s = db.settings
  if s.sound == nil then s.sound = true end
  if s.spotted == nil then s.spotted = true end
  if s.prompt == nil then s.prompt = true end
  s.muted = s.muted or {}
  s.window = s.window or {}
  s.box = s.box or {}
  if s.box.auto == nil then s.box.auto = true end
  if s.box.pinned == nil then s.box.pinned = false end
  if s.box.locked == nil then s.box.locked = false end
  ns.db = db
end)

ns.On("PLAYER_LOGIN", function()
  if not ns.db then return end
  ns.me = ns.UnitFullName("player") or str(try(UnitName, "player")) or "Unknown"
  ns.myGUID = str(try(UnitGUID, "player")) or ""
  for _, module in ipairs(ns.modules) do
    if module.OnLogin then ns.Call("OnLogin", module.OnLogin) end
  end
  ns.RefreshGuild()
  -- The guild's name can arrive after login; ask again in case no event says so.
  for _, delay in ipairs({ 3, 10, 30 }) do ns.After(delay, ns.RefreshGuild) end
  if C_GuildInfo and C_GuildInfo.GuildRoster then pcall(C_GuildInfo.GuildRoster) elseif GuildRoster then pcall(GuildRoster) end
end)
ns.On("PLAYER_GUILD_UPDATE", function() ns.RefreshGuild() end)
ns.On("GUILD_ROSTER_UPDATE", function() ns.RefreshGuild() end)
