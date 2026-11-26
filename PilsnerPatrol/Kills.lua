-- Kills: counts this member's kills of listed players and of members of listed guilds.
-- The combat log is blocked on Forever, so a kill is taken from what the client still says:
--   1. PARTY_KILL (attacker GUID, victim GUID): a killing blow by you counts at once; one by
--      a member of your group counts when you were fighting that enemy yourself.
--   2. A listed enemy seen dead (target or nameplate) while you were in combat with it as
--      your target in the last few seconds: for kills where someone outside your group
--      landed the blow.
--   3. The honor line in chat, if this client has one that names the victim.
-- One kill per victim per 60 seconds, and after a kill the victim has to be seen alive
-- again before signal 2 counts another, so a corpse can't be counted twice. Never in an
-- instance or battleground, never in a duel. Every decision is kept for /pp debug.
local _, ns = ...
local Data = ns.Data
local Kills = { GUARD = 60, ENGAGED = 10 }
ns.Kills = Kills
table.insert(ns.modules, Kills)

local engaged, counted, alive = {}, {}, {}
Kills.log = {}

local function say(text)
  table.insert(Kills.log, 1, date and (date("%H:%M:%S") .. " " .. text) or text)
  while #Kills.log > 8 do table.remove(Kills.log) end
end

local function inCombat() return ns.plain(ns.try(UnitAffectingCombat, "player")) == true end

-- Called for every listed enemy unit Detect reads.
function Kills.Observe(unit, info)
  local key = Data.Key(info.name)
  if not info.dead then
    alive[key] = true
  elseif unit == "target" or (type(unit) == "string" and unit:find("^nameplate")) then
    Kills.Try(info, "seen dead", false)
  end
end

-- You are fighting your target right now.
local function engage()
  if not ns.store or ns.InInstance() or not inCombat() then return end
  local info = ns.ReadUnit("target")
  if not info or info.dead or not ns.Detect.Match(info) then return end
  engaged[Data.Key(info.name)] = ns.Clock()
  alive[Data.Key(info.name)] = true
end

-- Count a kill if the rules allow. `direct`: the client itself says you (or the honor
-- system) killed them; otherwise your own fight with them has to be recent.
function Kills.Try(info, signal, direct)
  if not ns.store then return false end
  local name = info.name
  if ns.InInstance() then say(name .. ": not counted (" .. signal .. "): in an instance") return false end
  if ns.Detect.Duelling(name) then say(name .. ": not counted (" .. signal .. "): a duel") return false end
  local match = ns.Detect.Match(info)
  if not match then return false end
  local key, clock = Data.Key(name), ns.Clock()
  if counted[key] and clock - counted[key] < Kills.GUARD then
    say(("%s: not counted (%s): already counted %d s ago"):format(name, signal, clock - counted[key]))
    return false
  end
  if not direct then
    if not engaged[key] or clock - engaged[key] > Kills.ENGAGED then
      say(name .. ": not counted (" .. signal .. "): you were not fighting them in the last " .. Kills.ENGAGED .. " s")
      return false
    end
    if not alive[key] then
      say(name .. ": not counted (" .. signal .. "): not seen alive since the last kill")
      return false
    end
  end
  counted[key], alive[key], engaged[key] = clock, nil, nil
  local now, zone = ns.Now(), ns.Zone()
  local victim, id = Data.AddKill(ns.store, ns.me, { name = name, guild = info.guild }, zone, now)
  if not victim then return false end
  say(("%s: counted (%s), your kill number %d of them"):format(name, signal, victim.count))
  ns.Comm.Changed(id)
  Kills.Heard(ns.me, victim, match.heat)
  return true
end

-- A kill, yours or a member's: into the Sightings view and, with "spotted" on, into chat.
function Kills.Heard(member, victim, heat)
  local entry = ns.store and Data.FindPlayer(ns.store, victim.name)
  if heat == nil then heat = entry and Data.Heat(entry) or nil end
  -- Said only: who pays whom is the members' own business.
  local bounty = entry and Data.BountyText(entry, true)
  local tier = heat and heat > 0 and Data.Tier(heat).name or nil
  ns.List.Note({ kind = "kill", name = victim.name, guild = victim.guild, zone = victim.zone, sub = "", by = member, at = victim.lastAt, tier = tier })
  if ns.db.settings.spotted then
    ns.printf(("%s killed %s%s%s%s%s."):format(member, victim.name, victim.guild ~= "" and (" <" .. victim.guild .. ">") or "",
      tier and (" (" .. tier .. ")") or "", victim.zone ~= "" and (" in " .. victim.zone) or "", bounty and (": " .. bounty) or ""))
  end
end

local function inMyGroup(guid)
  for i = 1, 4 do
    if ns.str(ns.try(UnitGUID, "party" .. i)) == guid then return true end
  end
  local n = ns.plain(ns.try(GetNumGroupMembers)) or 0
  if type(n) == "number" and n > 5 then
    for i = 1, math.min(n, 40) do
      if ns.str(ns.try(UnitGUID, "raid" .. i)) == guid then return true end
    end
  end
  return false
end

-- Who a GUID is: what Detect read of them, else the list's entry with that GUID.
local function fromGUID(guid)
  local known = ns.Detect.Known(guid)
  if known then return { name = known.name, guid = guid, guild = known.guild } end
  local entry = ns.store and Data.FindPlayer(ns.store, nil, guid)
  if entry then return { name = entry.name, guid = guid, guild = entry.guild } end
  return nil
end

ns.On("PARTY_KILL", function(attacker, victim)
  attacker, victim = ns.str(attacker), ns.str(victim)
  if not attacker or not victim or not victim:find("^Player") then return end
  local info = fromGUID(victim)
  if not info then
    say("a player died (PARTY_KILL) whose name was never read: not counted")
    return
  end
  if attacker == ns.myGUID then
    Kills.Try(info, "your killing blow", true)
  elseif inMyGroup(attacker) then
    Kills.Try(info, "your group's killing blow", false)
  end
end)

-- "%s dies, honorable kill Rank: %s ..." in the client's own language when it has the text.
local function honorName(text)
  local pattern
  if type(COMBATLOG_HONORGAIN) == "string" then
    pattern = "^" .. COMBATLOG_HONORGAIN:gsub("[%(%)%.%+%-%*%?%[%]%^]", "%%%0"):gsub("%%%d?%$?s", "(.-)"):gsub("%%%d?%$?d", "%%d+")
  end
  local name = pattern and text:match(pattern) or text:match("^(.-) dies, honorable kill")
  return name
end
Kills.HonorName = honorName
ns.On("CHAT_MSG_COMBAT_HONOR_GAIN", function(text)
  text = ns.str(text)
  local name = text and honorName(text)
  if not name or name == "" then return end
  local known = ns.Detect.Known(nil, name)
  Kills.Try({ name = known and known.name or name, guid = known and known.guid or "", guild = known and known.guild or "" }, "honor message", true)
end)

ns.On("UNIT_SPELLCAST_SUCCEEDED", function(unit) if unit == "player" then engage() end end)
local function onUnit(unit)
  unit = ns.str(unit)
  if not unit or not ns.store or ns.InInstance() then return end
  if unit == "target" then engage() end
  if unit ~= "target" and not unit:find("^nameplate") then return end
  local info = ns.ReadUnit(unit)
  if info and info.dead and ns.Detect.Match(info) then Kills.Try(info, "seen dead", false) end
end
ns.On("UNIT_HEALTH", onUnit)
ns.On("UNIT_COMBAT", onUnit)
