-- Death: who killed you. After a death in the open world the client's death recap
-- (C_DeathRecap, readable once combat is over) names the last hits; when the last player
-- among them is an enemy player, a small prompt offers to add them. It never adds by itself.
-- Nothing in instances, battlegrounds or duels, and nothing when the killer can't be read.
local _, ns = ...
local Data = ns.Data
local Death = { PROMPT_SECONDS = 30 }
ns.Death = Death
table.insert(ns.modules, Death)

local lastStamp     -- the newest hit of the recap read last, to tell a new recap from the old
local waiting       -- { at, zone, sub, tries } while a death waits for its recap

local function field(t, name, kind)
  local v = ns.plain(t[name])
  if type(v) == kind then return v end
  return nil
end

-- The recap as { stamp = newest timestamp, killer = { name, guid } or nil }, or nil.
local function readRecap()
  local recap = C_DeathRecap
  if not (recap and recap.GetRecapEvents) then return nil end
  local ok, events = pcall(recap.GetRecapEvents)
  events = ok and ns.plain(events) or nil
  if type(events) ~= "table" then return nil end
  local stamp, killer, killerAt
  for i = 1, #events do
    local event = ns.plain(events[i])
    if type(event) == "table" then
      local at = field(event, "timestamp", "number") or 0
      if not stamp or at > stamp then stamp = at end
      local guid = field(event, "sourceGUID", "string")
      if guid and guid:find("^Player") and guid ~= ns.myGUID and (not killerAt or at > killerAt) then
        killer, killerAt = { guid = guid, name = field(event, "sourceName", "string") }, at
      end
    end
  end
  if not stamp then return nil end
  return { stamp = stamp, killer = killer }
end

-- The killer with everything known about them, or nil.
local function identify(killer)
  local known = ns.Detect.Known(killer.guid, killer.name)
  local entry = ns.store and Data.FindPlayer(ns.store, killer.name, killer.guid)
  local name = (known and known.name) or (entry and entry.name) or killer.name
  if not name or name == "" then return nil end
  return {
    name = Data.Clean(name), guid = killer.guid or "",
    class = known and known.class or (entry and entry.class) or "",
    level = known and known.level or (entry and entry.level) or 0,
    guild = known and known.guild or (entry and entry.guild) or "",
  }
end

-- What the prompt says and offers for a killer:
-- { text, listed, action = "Add" | "Add note", open = the dialog's options }.
function Death.Model(killer, where)
  local who = killer.name .. (killer.guild ~= "" and (" <" .. killer.guild .. ">") or "")
  local entry = Data.FindPlayer(ns.store, killer.name, killer.guid)
  local first = (ns.me or ""):match("^(%S+)") or "me"
  local note = "Killed " .. first .. (where ~= "" and (" in " .. where) or "")
  if entry then
    local tier = Data.Tier(Data.Heat(entry))
    return {
      listed = true, action = "Add note",
      text = ("Killed by %s, who is on the list (%s). Last seen renewed."):format(who, tier.name),
      open = { mode = "edit", kind = "p", name = entry.name, note = entry.note ~= "" and entry.note or note },
    }
  end
  return {
    listed = false, action = "Add",
    text = ("Killed by %s. Add to kill on sight?"):format(who),
    open = { mode = "add", kind = "p", name = killer.name, guid = killer.guid, class = killer.class, level = killer.level, guild = killer.guild, note = note },
  }
end

local function resolve()
  if not waiting or not ns.store then return end
  local death = waiting
  death.tries = death.tries + 1
  local recap = readRecap()
  -- This death's recap: not the one read before, and its last hit within half a minute of
  -- the death (the recap's times are server time).
  if not recap or recap.stamp == lastStamp or math.abs(recap.stamp - death.at) > 30 then
    if death.tries >= 6 then waiting = nil end -- no recap for this death: say nothing
    return
  end
  waiting, lastStamp = nil, recap.stamp
  if not recap.killer then return end -- not killed by a player
  local killer = identify(recap.killer)
  if not killer then return end
  Death.last = killer
  local model = Death.Model(killer, death.zone)
  if model.listed then
    -- Being killed by them is seeing them: renew last seen (and with it the expiry).
    local key = select(2, Data.FindPlayer(ns.store, killer.name, killer.guid))
    if Data.Seen(ns.store, key, { at = ns.Now(), zone = death.zone, sub = death.sub, by = ns.me, guid = killer.guid, class = killer.class, level = killer.level, guild = killer.guild }) then
      ns.Comm.Changed("p:" .. key)
    end
  end
  if ns.db.settings.prompt then
    if ns.Prompt then ns.Prompt.Show(model) end
  elseif not model.listed then
    ns.printf("killed by " .. killer.name .. ". /pp killer adds them to the kill-on-sight list.")
  end
  if ns.UI and ns.UI.Refresh then ns.UI.Refresh() end
end
Death.Resolve = resolve

ns.On("PLAYER_DEAD", function()
  -- Remember what the recap looked like before this death, in case login missed it.
  if ns.InInstance() or ns.Detect.Duelling() then
    waiting = nil
    local recap = readRecap()
    if recap then lastStamp = recap.stamp end
    return
  end
  waiting = { at = ns.Now(), zone = ns.Zone(), sub = ns.str(ns.try(GetSubZoneText)) or "", tries = 0 }
  for _, delay in ipairs({ 0.5, 2, 5, 10, 20 }) do ns.After(delay, resolve) end
end)
ns.On("PLAYER_REGEN_ENABLED", function() if waiting then resolve() end end)
local function gone() if ns.Prompt then ns.Prompt.Hide() end end
ns.On("PLAYER_ALIVE", gone)
ns.On("PLAYER_UNGHOST", gone)

function Death.OnLogin()
  local recap = readRecap()
  lastStamp = recap and recap.stamp or nil
end
