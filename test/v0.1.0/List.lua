-- List: what the player does to the list. Each action changes the store through Data and
-- hands the changed item to Comm, which sends one message for it. Also the session's
-- sightings (in memory only; the entry's last-seen field is what is saved).
local _, ns = ...
local Data = ns.Data
local List = {}
ns.List = List
table.insert(ns.modules, List)

local fmt = ns.fmt

local function changed(id)
  if ns.Comm then ns.Comm.Changed(id) end
  if ns.UI and ns.UI.Refresh then ns.UI.Refresh() end
end

local function ready()
  if not ns.store then return false, "the guild's list is not loaded yet. Try again in a moment." end
  return true
end

-- "Booty Bay, 12 min ago, by Måns", or nil when never seen.
function List.LastSeen(entry, short)
  if not entry or (entry.seenAt or 0) <= 0 then return nil end
  local place = Data.Place(entry.seenZone, short and "" or entry.seenSub)
  if short and entry.seenSub ~= "" then place = entry.seenSub end
  local text = (place ~= "" and (place .. ", ") or "") .. fmt.ago(ns.Now() - entry.seenAt)
  if entry.seenBy ~= "" then text = text .. ", by " .. entry.seenBy end
  return text
end

-- "Already listed by X and 3 others", for the dialog and the chat line.
function List.ListedBy(entry)
  local voters = Data.Voters(entry)
  local first = voters[1] or entry.addedBy
  if first == "" then first = "someone" end
  local others = #voters - 1
  if others <= 0 then return "Already listed by " .. first end
  return ("Already listed by %s and %d %s"):format(first, others, others == 1 and "other" or "others")
end

-- A guild member, or yourself: never listed.
local function friendly(name)
  if Data.SameMember(name, ns.me or "") and Data.Key(name) == Data.Key(ns.me or "") then return "that is you." end
  if ns.Comm and ns.Comm.RosterHasExact(name) then return name .. " is in your guild." end
  return nil
end

-- Add a player (info = { name, guid, class, level, guild, seen = true when read off a unit }).
-- Already listed: the add is this member's vote, and a note given replaces the note.
function List.AddPlayer(info, note)
  local ok, why = ready()
  if not ok then return false, why end
  local name = Data.Clean(info.name or "")
  if name == "" then return false, "no name given." end
  local no = friendly(name)
  if no then return false, no end
  local now, me = ns.Now(), ns.me
  note = Data.Fit(note or "", Data.NoteRoom("p", name, me, info.class))
  local entry, what = Data.AddPlayer(ns.store, info, note, me, now)
  if not entry then return false, "that name can't be used." end
  local key = Data.Key(name)
  local messages = {}
  if what == "listed" then
    local said = List.ListedBy(entry)
    if Data.Vote(ns.store, key, me, true, now) then
      messages[#messages + 1] = "v:" .. key .. "\t" .. Data.Key(me)
      said = said .. ": your vote is added (heat " .. Data.Heat(entry) .. ")"
    else
      said = said .. ", you included"
    end
    if note ~= "" and Data.SetNote(ns.store, "p", key, note, me, now) then
      table.insert(messages, 1, "p:" .. key)
      said = said .. "; note changed"
    end
    local seen = List.LastSeen(entry)
    why = name .. ": " .. said .. "." .. (seen and (" Last seen: " .. seen .. ".") or "")
  else
    messages[1] = "p:" .. key
    why = name .. (what == "readded" and " is back on the kill-on-sight list." or " added to the kill-on-sight list.")
  end
  if info.seen then
    local zone, sub = ns.Zone(), ns.str(ns.try(GetSubZoneText)) or ""
    if Data.Seen(ns.store, key, { at = now, zone = zone, sub = sub, by = me, guid = info.guid, class = info.class, level = info.level, guild = info.guild }) then
      if messages[1] ~= "p:" .. key then table.insert(messages, 1, "p:" .. key) end
    end
  end
  for _, id in ipairs(messages) do changed(id) end
  if #messages == 0 and ns.UI and ns.UI.Refresh then ns.UI.Refresh() end
  return true, why, what
end

function List.AddGuild(name, note)
  local ok, why = ready()
  if not ok then return false, why end
  name = Data.Clean(name or "")
  if name == "" then return false, "no guild name given." end
  if ns.guild and Data.Key(ns.guild) == Data.Key(name) then return false, "that is your own guild." end
  local now, me = ns.Now(), ns.me
  note = Data.Fit(note or "", Data.NoteRoom("g", name, me))
  local entry, what = Data.AddGuild(ns.store, name, note, me, now)
  if not entry then return false, "that name can't be used." end
  local key = Data.Key(name)
  if what == "listed" then
    if note ~= "" and Data.SetNote(ns.store, "g", key, note, me, now) then
      changed("g:" .. key)
      return true, "<" .. name .. "> is already listed (by " .. entry.addedBy .. "); note changed.", what
    end
    return true, "<" .. name .. "> is already listed (by " .. entry.addedBy .. ").", what
  end
  changed("g:" .. key)
  return true, "guild <" .. name .. "> added to the kill-on-sight list.", what
end

local function label(kind, entry) return kind == "g" and ("guild <" .. entry.name .. ">") or entry.name end

function List.Remove(kind, name)
  local ok, why = ready()
  if not ok then return false, why end
  local key = Data.Key(name or "")
  local entry = Data.Remove(ns.store, kind, key, ns.me, ns.Now())
  if not entry then return false, "'" .. tostring(name) .. "' is not on the list." end
  changed(kind .. ":" .. key)
  return true, label(kind, entry) .. " removed. /pp restore " .. entry.name .. " brings it back within 60 days."
end

function List.Restore(kind, name)
  local ok, why = ready()
  if not ok then return false, why end
  local key = Data.Key(name or "")
  local entry = Data.Restore(ns.store, kind, key, ns.me, ns.Now())
  if not entry then return false, "'" .. tostring(name) .. "' is not among the removed entries." end
  changed(kind .. ":" .. key)
  return true, label(kind, entry) .. " restored."
end

function List.SetNote(kind, name, note)
  local ok, why = ready()
  if not ok then return false, why end
  local key = Data.Key(name or "")
  local bag = kind == "g" and ns.store.guilds or ns.store.players
  local entry = bag[key]
  if not entry or entry.status ~= "active" then return false, "'" .. tostring(name) .. "' is not on the list." end
  note = Data.Fit(note or "", Data.NoteRoom(kind, entry.name, entry.addedBy, entry.class))
  if not Data.SetNote(ns.store, kind, key, note, ns.me, ns.Now()) then return true, "note unchanged." end
  changed(kind .. ":" .. key)
  return true, "note for " .. label(kind, entry) .. " changed."
end

-- This member's vote, on or off.
function List.Vote(name, on)
  local ok, why = ready()
  if not ok then return false, why end
  local key = Data.Key(name or "")
  local entry = ns.store.players[key]
  if not entry or entry.status ~= "active" then return false, "'" .. tostring(name) .. "' is not on the list." end
  if not Data.Vote(ns.store, key, ns.me, on, ns.Now()) then
    return true, on and "your vote was already there." or "you had no vote there."
  end
  changed("v:" .. key .. "\t" .. Data.Key(ns.me))
  return true, (on and "vote added for " or "vote withdrawn for ") .. entry.name .. " (heat " .. Data.Heat(entry) .. ")."
end

-- ---- sightings (this session) ----
-- { kind = "seen" | "kill", name, guild, zone, sub, by, at, tier }, newest first.
List.sightings = {}
function List.Note(row)
  table.insert(List.sightings, 1, row)
  while #List.sightings > 100 do table.remove(List.sightings) end
  if ns.UI and ns.UI.Refresh then ns.UI.Refresh() end
end

-- The last few sightings of one player this session.
function List.SightingsOf(name, max)
  local out, key = {}, Data.Key(name)
  for _, row in ipairs(List.sightings) do
    if Data.Key(row.name) == key then
      out[#out + 1] = row
      if #out >= (max or 3) then break end
    end
  end
  return out
end

-- KoS targets last seen in the zone the player is in, within 30 minutes.
List.HERE_WINDOW = 30 * 60
function List.Here()
  if not ns.store then return {}, "" end
  local zone = ns.Zone()
  return Data.SeenHere(ns.store, zone, ns.Now(), List.HERE_WINDOW), zone
end

function List.HereLine()
  local list, zone = List.Here()
  if zone == "" then return nil end
  if #list == 0 then return "Nobody on the list was seen in " .. zone .. " in the last 30 minutes." end
  local parts = {}
  for i, row in ipairs(list) do
    if i > 4 then
      parts[#parts + 1] = ("and %d more"):format(#list - 4)
      break
    end
    local e = row.entry
    parts[#parts + 1] = ("%s (%s%s)"):format(e.name, e.seenSub ~= "" and (e.seenSub .. ", ") or "", fmt.ago(ns.Now() - e.seenAt))
  end
  return "Seen in " .. zone .. ": " .. table.concat(parts, "; ")
end

function List.OnStore()
  if ns.store then Data.Sweep(ns.store, ns.Now()) end
end
