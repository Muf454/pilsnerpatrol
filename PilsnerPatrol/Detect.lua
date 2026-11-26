-- Detect: notices listed players. Open world only: a nameplate appearing, a new target, a
-- mouseover. Enemy players about 40 yards away at most (the reach of nameplates); with
-- enemy nameplates off only target and mouseover. Nothing inside an instance, battleground
-- or arena (identities are secret there), and never a duel opponent (who reads as an enemy).
local _, ns = ...
local Data = ns.Data
local Detect = { ALERT_GAP = 60 }
ns.Detect = Detect
table.insert(ns.modules, Detect)

local lastAlert = {} -- player key -> clock of the last alert
local cache, cached = {}, 0 -- enemy players read this session, by GUID and by "n:" .. key
local duel           -- { name or false, at, ended }

-- What was last read of an enemy player, for a death recap or a kill that only gives a GUID.
local function remember(info)
  if cached > 400 then cache, cached = {}, 0 end
  local key = "n:" .. Data.Key(info.name)
  if not cache[key] then cached = cached + 1 end
  cache[key] = info
  if info.guid ~= "" then cache[info.guid] = info end
end
function Detect.Known(guid, name)
  return (guid and guid ~= "" and cache[guid]) or (name and cache["n:" .. Data.Key(name)]) or nil
end

-- ---- duels ----
local function duelOn()
  if not duel then return false end
  local clock = ns.Clock()
  if clock - duel.at > 900 or (duel.ended and clock - duel.ended > 5) then
    duel = nil
    return false
  end
  return true
end
-- A duel is on or was a moment ago (with anyone, or with this name).
function Detect.Duelling(name)
  if not duelOn() then return false end
  if not name or not duel.name then return true end
  return Data.SameMember(duel.name, name)
end
ns.On("DUEL_REQUESTED", function(name) duel = { name = ns.str(name) or false, at = ns.Clock() } end)
ns.On("DUEL_FINISHED", function() if duel then duel.ended = ns.Clock() end end)
if hooksecurefunc and type(StartDuel) == "function" then
  pcall(hooksecurefunc, "StartDuel", ns.Safe("StartDuel", function(unit)
    unit = ns.str(unit)
    local name = unit and (ns.UnitFullName(unit) or unit) or false
    duel = { name = name, at = ns.Clock() }
  end))
end

-- ---- matching ----
-- The list's answer for what was read off a unit: the player entry, else the guild entry.
function Detect.Match(info)
  if not ns.store or not info then return nil end
  local entry, key = Data.FindPlayer(ns.store, info.name, info.guid)
  if entry then return { kind = "player", entry = entry, key = key, heat = Data.Heat(entry) } end
  local guild = Data.FindGuild(ns.store, info.guild)
  if guild then return { kind = "guild", entry = guild, key = Data.Key(info.name), heat = 0 } end
  return nil
end

function Detect.Check(unit)
  if not ns.store or ns.InInstance() then return end
  local info = ns.ReadUnit(unit)
  if not info then return end
  remember(info)
  if Detect.Duelling(info.name) then return end
  local match = Detect.Match(info)
  if not match then return end
  if ns.Kills then ns.Kills.Observe(unit, info) end
  if info.dead then return end
  if ns.Nearby then ns.Nearby.Seen(info, match, unit) end
  local clock, now = ns.Clock(), ns.Now()
  local zone, sub = ns.Zone(), ns.str(ns.try(GetSubZoneText)) or ""
  -- Last seen is kept up to date here whether or not the guild is told this time.
  if match.kind == "player" then
    Data.Seen(ns.store, match.key, { at = now, zone = zone, sub = sub, by = ns.me, guid = info.guid, class = info.class, level = info.level, guild = info.guild })
  end
  if lastAlert[match.key] and clock - lastAlert[match.key] < Detect.ALERT_GAP then return end
  lastAlert[match.key] = clock
  ns.Alert.Fire(info, match)
  ns.List.Note({ kind = "seen", name = info.name, guild = info.guild, zone = zone, sub = sub, by = ns.me, at = now })
  ns.Comm.Sighting(info, zone, sub, now)
end

ns.On("NAME_PLATE_UNIT_ADDED", function(unit) Detect.Check(ns.str(unit)) end)
ns.On("PLAYER_TARGET_CHANGED", function() Detect.Check("target") end)
ns.On("UPDATE_MOUSEOVER_UNIT", function() Detect.Check("mouseover") end)

-- Said once per session; the setting itself is the player's to change.
function Detect.NameplatesOff()
  local get = (C_CVar and C_CVar.GetCVarBool) or GetCVarBool
  if not get then return false end
  local ok, on = pcall(get, "nameplateShowEnemies")
  return ok and ns.plain(on) == false
end
function Detect.OnLogin()
  ns.After(8, function()
    if Detect.NameplatesOff() then
      ns.printf("enemy nameplates are off, so listed players are only noticed when you target or mouse over them. Turn them on with the 'Show Enemy Name Plates' key (V by default) or under Options > Interface > Nameplates.")
    end
  end)
end
