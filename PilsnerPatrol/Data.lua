-- Data: the list itself. Pure logic: no WoW API in this file, so the tests run it as it is.
--
-- A store (one per own guild) is three plain tables:
--   players[key]  key = the full name in lower case ("first last")
--     name, note, addedBy, addedAt, modBy, modAt, status ("active" | "removed" | "expired"),
--     guid, class, level, guild,                       what was read off the unit
--     seenAt, seenZone, seenSub, seenBy,               last seen (merges by its own time)
--     votes[memberKey] = { name, at, on }              one vote per guild member
--   guilds[key]   name, note, addedBy, addedAt, modBy, modAt, status
--   kills[memberKey] = { name, total, victims[victimKey] = { name, guild, count, lastAt, zone } }
-- Unknown values are "" or 0, never nil. Times are server time (seconds).
--
-- Merging (everything converges whatever the order of messages):
--   * the entry itself (note, status, added by): the higher modAt wins; a tie goes to a
--     removal, then to the larger text;
--   * last seen: the higher seenAt wins, apart from the entry, so a sighting never fights
--     with a note edit;
--   * a vote: the higher `at` wins, per voter;
--   * a kill counter: the higher count wins, so nobody can lower one.
-- A removed or expired entry stays as a tombstone for TOMBSTONE seconds (it can be restored
-- in that time), then it is dropped.
local _, ns = ...
local Data = {}
ns.Data = Data

Data.PROTOCOL = 1
Data.EXPIRY = 30 * 86400    -- a player entry not renewed for this long expires
Data.TOMBSTONE = 60 * 86400 -- how long a removed entry is kept
Data.SKEW = 300             -- a time further ahead than this is clamped to now
Data.NOTE_MAX = 100         -- bytes; the dialog shows what really fits (Data.NoteRoom)
Data.MAX_MSG = 240          -- bytes per addon message (the client's limit is 255)
Data.BUCKETS = 32

-- Heat: how many members have voted for a player. Highest threshold first.
Data.TIERS = {
  { min = 20, name = "Most wanted", hex = "ff2020", strong = true },
  { min = 10, name = "Hunted", hex = "ff6a00", strong = true },
  { min = 3, name = "Wanted", hex = "e8b64c" },
  { min = 1, name = "Marked", hex = "d8d8d8" },
  { min = 0, name = "Listed", hex = "8b93a3" },
}
function Data.Tier(heat)
  for _, tier in ipairs(Data.TIERS) do
    if heat >= tier.min then return tier end
  end
  return Data.TIERS[#Data.TIERS]
end

-- ---- text ----
-- Cut to at most `max` bytes without splitting a UTF-8 character.
local function cut(s, max)
  if #s <= max then return s end
  local n = max
  while n > 0 do
    local b = s:byte(n + 1)
    if b and b >= 128 and b < 192 then n = n - 1 else break end
  end
  return s:sub(1, n)
end
Data.Cut = cut
-- The same for a field of a message: no space left at the end, as the receiver stores it.
local function trim(s, max) return (cut(s, max):gsub(" +$", "")) end

-- Text as it is stored and sent: no control characters, no "|" (the client's escape
-- character: it could put links or colours into another member's chat), single spaces.
function Data.Clean(text, max)
  if type(text) ~= "string" then return "" end
  text = text:gsub("[%z\1-\31\127]", " ")
  text = text:gsub("|", "/")
  text = text:gsub("%s+", " ")
  text = text:gsub("^ ", "")
  text = cut(text, max or 48)
  text = text:gsub(" $", "")
  return text
end
local clean = Data.Clean

function Data.Key(name) return clean(name, 48):lower() end
local key = Data.Key

-- Whether two spellings name the same guild member. How the client writes a sender is not
-- confirmed ("First Last", "First-Last", "First Last-Realm" or "First-Realm"), so both
-- sides are compared without spaces and hyphens, and without whatever follows a hyphen.
local function squash(s) return (s:lower():gsub("[%s%-]", "")) end
local function head(s) return s:match("^([^%-]+)") or s end
function Data.SameMember(a, b)
  if type(a) ~= "string" or type(b) ~= "string" or a == "" or b == "" then return false end
  local sa, sb = squash(a), squash(b)
  if sa == sb then return true end
  local ha, hb = squash(head(a)), squash(head(b))
  if ha == sb or sa == hb or (ha == hb and ha ~= "") then return true end
  -- One side gives the first name only.
  local wa, wb = head(a):lower():match("^(%S+)"), head(b):lower():match("^(%S+)")
  local singleA, singleB = not head(a):find("%s"), not head(b):find("%s")
  return (singleA or singleB) and wa ~= nil and wa == wb
end

-- ---- wire helpers ----
local SEP = "^"
local function esc(s) return (s:gsub("~", "~0"):gsub("%^", "~1")) end
local function unesc(s) return (s:gsub("~([01])", function(c) return c == "0" and "~" or "^" end)) end
Data.Escape, Data.Unescape = esc, unesc

local DIGITS = "0123456789abcdefghijklmnopqrstuvwxyz"
local function b36(n)
  n = math.floor(tonumber(n) or 0)
  if n <= 0 then return "0" end
  local out = ""
  while n > 0 do
    local d = n % 36
    out = DIGITS:sub(d + 1, d + 1) .. out
    n = (n - d) / 36
  end
  return out
end
local function un36(s)
  if type(s) ~= "string" or s == "" or s:find("[^0-9a-z]") or #s > 9 then return nil end
  return tonumber(s, 36)
end
Data.B36, Data.Un36 = b36, un36

function Data.Split(text)
  local fields = {}
  for field in (text .. SEP):gmatch("([^%^]*)%^") do fields[#fields + 1] = field end
  return fields
end

local function hash(s)
  local a, b = 5381, 0
  for i = 1, #s do
    local c = s:byte(i)
    a = (a * 33 + c) % 4294967296
    b = (b * 131 + c + 7) % 4294967291
  end
  -- Two more rounds carry a change in the last character up into the high bits.
  local h = (a + b * 3) % 4294967296
  h = (h * 69069 + 1) % 4294967296
  h = (h * 69069 + 1) % 4294967296
  return h
end
Data.Hash = hash

local STATUS_CODE = { active = "0", removed = "1", expired = "2" }
local STATUS_NAME = { ["0"] = "active", ["1"] = "removed", ["2"] = "expired" }

-- ---- entries ----
local function newPlayer(name)
  return {
    name = name, note = "", addedBy = "", addedAt = 0, modBy = "", modAt = 0, status = "active",
    guid = "", class = "", level = 0, guild = "",
    seenAt = 0, seenZone = "", seenSub = "", seenBy = "", votes = {},
  }
end
local function newGuild(name)
  return { name = name, note = "", addedBy = "", addedAt = 0, modBy = "", modAt = 0, status = "active" }
end

-- Bump on every change, so indexes built from a store know when to rebuild.
Data.rev = 0
local function touched() Data.rev = Data.rev + 1 end

-- Distinct members behind an entry: whoever added it plus everyone whose vote is on.
-- The adder's own vote record, once there is one, decides for the adder.
function Data.Heat(entry)
  local n, votes = 0, entry.votes or {}
  for _, vote in pairs(votes) do
    if vote.on then n = n + 1 end
  end
  if entry.addedBy ~= "" and not votes[key(entry.addedBy)] then n = n + 1 end
  return n
end

function Data.Voters(entry)
  local names, votes = {}, entry.votes or {}
  if entry.addedBy ~= "" and not votes[key(entry.addedBy)] then names[#names + 1] = entry.addedBy end
  local rest = {}
  for _, vote in pairs(votes) do
    if vote.on then rest[#rest + 1] = vote.name end
  end
  table.sort(rest)
  for _, name in ipairs(rest) do names[#names + 1] = name end
  return names
end

function Data.HasVote(entry, member)
  local vote = (entry.votes or {})[key(member)]
  if vote then return vote.on end
  return key(entry.addedBy) == key(member)
end

-- The last time a player entry was renewed: added, changed, seen or voted for.
function Data.Renewed(entry)
  local at = math.max(entry.modAt, entry.seenAt or 0)
  for _, vote in pairs(entry.votes or {}) do
    if vote.on and vote.at > at then at = vote.at end
  end
  return at
end

-- "Booty Bay, Stranglethorn Vale"
function Data.Place(zone, sub)
  if sub and sub ~= "" and sub ~= zone then
    return zone ~= "" and (sub .. ", " .. zone) or sub
  end
  return zone or ""
end

-- ---- encoding ----
-- One item per message. Fields are joined with "^" ("~" escapes it); the first field is the
-- protocol version, the second the type. Later versions may add fields at the end.
--   E  player   name modAt modBy status addedAt addedBy seenAt seenBy zone sub class level guild guid note
--   G  guild    name modAt modBy status addedAt addedBy note
--   V  vote     player voter at on
--   K  kills    member victim count lastAt zone victimGuild
local function join(...) return table.concat({ ... }, SEP) end

local function playerWire(e, by, zone, sub, guild, guid, note)
  return join(Data.PROTOCOL, "E", esc(e.name), b36(e.modAt), esc(trim(e.modBy, by)), STATUS_CODE[e.status] or "0",
    b36(e.addedAt), esc(trim(e.addedBy, by)), b36(e.seenAt), esc(trim(e.seenBy, by)), esc(trim(e.seenZone, zone)),
    esc(trim(e.seenSub, sub)), e.class, tostring(e.level), esc(trim(e.guild, guild)), guid, esc(note))
end

-- Under the limit the note goes last: the unit's GUID, then the subzone, then long zone,
-- guild and member names give way first.
local STEPS = {
  { 48, 40, 40, 48, true }, { 48, 40, 40, 48, false }, { 48, 40, 0, 48, false },
  { 48, 12, 0, 12, false }, { 26, 12, 0, 12, false },
}
local function encodePlayer(e)
  local text
  for _, s in ipairs(STEPS) do
    text = playerWire(e, s[1], s[2], s[3], s[4], s[5] and e.guid or "", e.note)
    if #text <= Data.MAX_MSG then return text end
  end
  local note = e.note
  while #text > Data.MAX_MSG and #note > 0 do
    note = trim(note, math.max(0, #note - (#text - Data.MAX_MSG)))
    text = playerWire(e, 26, 12, 0, 12, "", note)
  end
  if #text <= Data.MAX_MSG then return text end
  return nil
end

local function encodeGuild(e)
  local note = e.note
  local function build() return join(Data.PROTOCOL, "G", esc(e.name), b36(e.modAt), esc(e.modBy), STATUS_CODE[e.status] or "0", b36(e.addedAt), esc(e.addedBy), esc(note)) end
  local text = build()
  while #text > Data.MAX_MSG and #note > 0 do
    note = trim(note, math.max(0, #note - (#text - Data.MAX_MSG)))
    text = build()
  end
  if #text <= Data.MAX_MSG then return text end
  return nil
end

-- How many bytes of note fit one message for this entry, whatever is seen of the player
-- later: worked out with long member names and a zone in place.
function Data.NoteRoom(kind, name, addedBy, class)
  local long = ("x"):rep(26)
  local probe
  if kind == "g" then
    probe = encodeGuild({ name = clean(name), note = "", modAt = 2147483647, modBy = long, status = "active", addedAt = 2147483647, addedBy = long })
  else
    local e = newPlayer(clean(name))
    e.modAt, e.addedAt, e.seenAt, e.level = 2147483647, 2147483647, 2147483647, 60
    e.modBy, e.seenBy = long, long
    e.addedBy = #clean(addedBy) > 12 and clean(addedBy) or long:sub(1, 12)
    e.seenZone, e.guild, e.class = long:sub(1, 12), long:sub(1, 12), (class and class ~= "") and class or "WARRIOR"
    probe = playerWire(e, 26, 12, 0, 12, "", "")
  end
  local room = Data.MAX_MSG - #(probe or "")
  -- A "^" or "~" in a note takes two bytes; the dialog counts with Data.Fit.
  return math.max(0, math.min(Data.NOTE_MAX, room))
end

-- A note cut to `room` bytes as it will be sent; returns the note and the bytes left.
function Data.Fit(text, room)
  local note = clean(text, Data.NOTE_MAX)
  while #esc(note) > room and #note > 0 do note = cut(note, #note - 1) end
  note = note:gsub(" $", "")
  return note, room - #esc(note)
end

-- Item ids: "p:<key>", "g:<key>", "v:<player key>\t<voter key>", "k:<member key>\t<victim key>".
function Data.Wire(store, id)
  local kind, rest = id:sub(1, 1), id:sub(3)
  if kind == "p" then
    local e = store.players[rest]
    return e and encodePlayer(e)
  elseif kind == "g" then
    local e = store.guilds[rest]
    return e and encodeGuild(e)
  elseif kind == "v" then
    local pk, vk = rest:match("^(.-)\t(.*)$")
    local e = pk and store.players[pk]
    local vote = e and e.votes and e.votes[vk]
    return vote and join(Data.PROTOCOL, "V", esc(e.name), esc(vote.name), b36(vote.at), vote.on and "1" or "0")
  elseif kind == "k" then
    local mk, vk = rest:match("^(.-)\t(.*)$")
    local member = mk and store.kills[mk]
    local v = member and member.victims[vk]
    return v and join(Data.PROTOCOL, "K", esc(member.name), esc(v.name), tostring(v.count), b36(v.lastAt), esc(trim(v.zone, 40)), esc(v.guild))
  end
  return nil
end

local function text(fields, i, max)
  local v = fields[i]
  if type(v) ~= "string" then return "" end
  return clean(unesc(v), max)
end

-- A received item message as a table, or nil when it is not a well-formed one.
-- item = { type, id, owner (the member an item belongs to, for V and K), ... }
function Data.Decode(fields)
  local kind = fields[2]
  if kind == "E" then
    local name = text(fields, 3)
    local modAt, addedAt, seenAt = un36(fields[4]), un36(fields[7]), un36(fields[9])
    local status = STATUS_NAME[fields[6] or ""]
    if name == "" or not modAt or not addedAt or not seenAt or not status then return nil end
    local e = newPlayer(name)
    e.modAt, e.modBy, e.status, e.addedAt, e.addedBy = modAt, text(fields, 5), status, addedAt, text(fields, 8)
    e.seenAt, e.seenBy, e.seenZone, e.seenSub = seenAt, text(fields, 10), text(fields, 11, 40), text(fields, 12, 40)
    e.class = (fields[13] or ""):upper():gsub("[^A-Z]", ""):sub(1, 20)
    local level = tonumber(fields[14] or "") or 0
    e.level = (level >= 0 and level <= 255) and math.floor(level) or 0
    e.guild, e.guid, e.note = text(fields, 15), text(fields, 16, 40), text(fields, 17, Data.NOTE_MAX)
    e.votes = nil
    return { type = "E", id = "p:" .. key(name), key = key(name), entry = e, by = e.modBy }
  elseif kind == "G" then
    local name = text(fields, 3)
    local modAt, addedAt = un36(fields[4]), un36(fields[7])
    local status = STATUS_NAME[fields[6] or ""]
    if name == "" or not modAt or not addedAt or not status or status == "expired" then return nil end
    local e = newGuild(name)
    e.modAt, e.modBy, e.status, e.addedAt, e.addedBy, e.note = modAt, text(fields, 5), status, addedAt, text(fields, 8), text(fields, 9, Data.NOTE_MAX)
    return { type = "G", id = "g:" .. key(name), key = key(name), entry = e, by = e.modBy }
  elseif kind == "V" then
    local player, voter, at = text(fields, 3), text(fields, 4), un36(fields[5])
    if player == "" or voter == "" or not at or (fields[6] ~= "0" and fields[6] ~= "1") then return nil end
    return { type = "V", id = "v:" .. key(player) .. "\t" .. key(voter), key = key(player), owner = voter, by = voter,
      vote = { name = voter, at = at, on = fields[6] == "1" } }
  elseif kind == "K" then
    local member, victim, count, lastAt = text(fields, 3), text(fields, 4), tonumber(fields[5] or ""), un36(fields[6])
    if member == "" or victim == "" or not count or count < 1 or count > 100000 or count ~= math.floor(count) or not lastAt then return nil end
    return { type = "K", id = "k:" .. key(member) .. "\t" .. key(victim), owner = member, by = member,
      member = member, victim = { name = victim, guild = text(fields, 8), count = count, lastAt = lastAt, zone = text(fields, 7, 40) } }
  end
  return nil
end

-- ---- merging ----
local function versionText(e) return table.concat({ e.name, e.modBy, e.addedAt, e.addedBy, e.note }, "\1") end
-- Whether version a beats version b.
local function newer(a, b)
  if a.modAt ~= b.modAt then return a.modAt > b.modAt end
  local da, db = a.status ~= "active", b.status ~= "active"
  if da ~= db then return da end
  if a.status ~= b.status then return a.status > b.status end
  return versionText(a) > versionText(b)
end
local function seenText(e) return table.concat({ e.seenBy, e.seenZone, e.seenSub, e.class, e.level, e.guild, e.guid }, "\1") end
local function seenNewer(a, b)
  if a.seenAt ~= b.seenAt then return a.seenAt > b.seenAt end
  return seenText(a) > seenText(b)
end
local function voteNewer(a, b)
  if a.at ~= b.at then return a.at > b.at end
  if a.on ~= b.on then return not a.on end
  return a.name > b.name
end
local function killNewer(a, b)
  if a.count ~= b.count then return a.count > b.count end
  if a.lastAt ~= b.lastAt then return a.lastAt > b.lastAt end
  return (a.zone .. "\1" .. a.guild .. "\1" .. a.name) > (b.zone .. "\1" .. b.guild .. "\1" .. b.name)
end

local VERSION_FIELDS = { "name", "note", "addedBy", "addedAt", "modBy", "modAt", "status" }
local SEEN_FIELDS = { "seenAt", "seenBy", "seenZone", "seenSub", "class", "level", "guild", "guid" }
local function copy(to, from, names)
  for _, name in ipairs(names) do to[name] = from[name] end
end

-- A player entry after any change: expire it when its last renewal is too old, and bring
-- an expired one back when a sighting or vote shows the expiry was decided without it.
-- The expiry gets the time it fell due, not the time it was noticed, so every client
-- makes the same tombstone and nothing has to be sent.
local function settle(e, now)
  if e.status == "expired" then
    local renewed = e.seenAt
    for _, vote in pairs(e.votes or {}) do
      if vote.on and vote.at > renewed then renewed = vote.at end
    end
    if renewed + Data.EXPIRY > e.modAt then
      e.status, e.modAt = "active", math.max(now, e.modAt + 1)
    end
  end
  if e.status == "active" then
    local due = Data.Renewed(e) + Data.EXPIRY
    if due <= now then e.status, e.modAt = "expired", due end
  end
end

local function recount(member)
  local total = 0
  for _, v in pairs(member.victims) do total = total + v.count end
  member.total = total
end

-- Take a decoded item into the store. Returns changed, stale: `stale` says the store holds
-- something newer than what came in (the sender is behind).
function Data.Merge(store, item, now)
  local limit = now + Data.SKEW
  if item.type == "E" or item.type == "G" then
    local e = item.entry
    if e.modAt > limit then e.modAt = now end
    if e.addedAt > e.modAt then e.addedAt = e.modAt end
    if e.seenAt and e.seenAt > limit then e.seenAt = now end
    if e.status ~= "active" and e.modAt + Data.TOMBSTONE <= now then return false, false end
    local bag = item.type == "E" and store.players or store.guilds
    local mine = bag[item.key]
    if not mine then
      mine = item.type == "E" and newPlayer(e.name) or newGuild(e.name)
      mine.modAt = -1
      bag[item.key] = mine
    end
    local changed, stale = false, false
    if newer(e, mine) then
      copy(mine, e, VERSION_FIELDS)
      changed = true
    elseif newer(mine, e) then
      stale = true
    end
    if item.type == "E" then
      if seenNewer(e, mine) then
        copy(mine, e, SEEN_FIELDS)
        changed = true
      elseif seenNewer(mine, e) then
        stale = true
      end
      local status, modAt = mine.status, mine.modAt
      settle(mine, now)
      if mine.status ~= status or mine.modAt ~= modAt then changed = true end
    end
    if changed then touched() end
    return changed, stale
  elseif item.type == "V" then
    local e = store.players[item.key]
    if not e then return false, false end -- the entry comes first; the next sync repairs it
    local vote = item.vote
    if vote.at > limit then vote.at = now end
    e.votes = e.votes or {}
    local vk = key(vote.name)
    local mine = e.votes[vk]
    if not mine or voteNewer(vote, mine) then
      e.votes[vk] = { name = vote.name, at = vote.at, on = vote.on }
      settle(e, now)
      touched()
      return true, false
    end
    return false, voteNewer(mine, vote)
  elseif item.type == "K" then
    local v = item.victim
    if v.lastAt > limit then v.lastAt = now end
    local mk = key(item.member)
    local member = store.kills[mk]
    if not member then
      member = { name = item.member, total = 0, victims = {} }
      store.kills[mk] = member
    end
    local vk = key(v.name)
    local mine = member.victims[vk]
    if not mine or killNewer(v, mine) then
      item.grew = v.count - (mine and mine.count or 0)
      member.victims[vk] = { name = v.name, guild = v.guild, count = v.count, lastAt = v.lastAt, zone = v.zone }
      recount(member)
      touched()
      return true, false
    end
    return false, killNewer(mine, v)
  end
  return false, false
end

-- Expire and drop what is due. Run before hashing and at login.
function Data.Sweep(store, now)
  local changed = 0
  for k, e in pairs(store.players) do
    local status = e.status
    settle(e, now)
    if e.status ~= status then changed = changed + 1 end
    if e.status ~= "active" and e.modAt + Data.TOMBSTONE <= now then
      store.players[k] = nil
      changed = changed + 1
    end
  end
  for k, e in pairs(store.guilds) do
    if e.status ~= "active" and e.modAt + Data.TOMBSTONE <= now then
      store.guilds[k] = nil
      changed = changed + 1
    end
  end
  if changed > 0 then touched() end
  return changed
end

-- ---- hashes ----
-- The high bits: they depend on every character of the id.
local function bucketOf(id) return math.floor(hash(id) / 134217728) % Data.BUCKETS end

-- Every item id with the bucket it is in. A vote sits in its player's bucket, after the
-- player, so an entry always arrives before its votes.
function Data.Items(store)
  local items = {}
  for k in pairs(store.players) do items[#items + 1] = { id = "p:" .. k, bucket = bucketOf("p:" .. k), order = 1 } end
  for k in pairs(store.guilds) do items[#items + 1] = { id = "g:" .. k, bucket = bucketOf("g:" .. k), order = 1 } end
  for k, e in pairs(store.players) do
    for vk in pairs(e.votes or {}) do
      items[#items + 1] = { id = "v:" .. k .. "\t" .. vk, bucket = bucketOf("p:" .. k), order = 2 }
    end
  end
  for mk, member in pairs(store.kills) do
    for vk in pairs(member.victims) do
      local id = "k:" .. mk .. "\t" .. vk
      items[#items + 1] = { id = id, bucket = bucketOf(id), order = 3 }
    end
  end
  table.sort(items, function(a, b)
    if a.order ~= b.order then return a.order < b.order end
    return a.id < b.id
  end)
  return items
end

function Data.Digest(store, id)
  local wire = Data.Wire(store, id)
  return wire and hash(wire) or 0
end

-- Returns the list's hash (8 hex digits) and its buckets as one string of 5 hex digits each.
function Data.Hashes(store)
  local sums = {}
  for i = 0, Data.BUCKETS - 1 do sums[i] = 0 end
  for _, item in ipairs(Data.Items(store)) do
    sums[item.bucket] = (sums[item.bucket] + Data.Digest(store, item.id)) % 4294967296
  end
  local parts, full = {}, {}
  for i = 0, Data.BUCKETS - 1 do
    parts[#parts + 1] = ("%05x"):format(sums[i] % 1048576)
    full[#full + 1] = ("%08x"):format(sums[i])
  end
  return ("%08x"):format(hash(table.concat(full))), table.concat(parts)
end

-- The ids in the buckets named (a set of bucket numbers), entries before votes.
function Data.BucketItems(store, buckets)
  local ids = {}
  for _, item in ipairs(Data.Items(store)) do
    if buckets[item.bucket] then ids[#ids + 1] = item.id end
  end
  return ids
end

-- ---- changes made here ----
local function stamp(e, me, now)
  e.modAt, e.modBy = math.max(now, e.modAt + 1), me
end

-- Add a player, or bring a removed one back. `info` is { name, guid, class, level, guild }.
-- Returns the entry and what happened: "added", "readded" or "listed" (already there).
function Data.AddPlayer(store, info, note, me, now)
  local name = clean(info.name)
  local k = key(name)
  if k == "" then return nil end
  local e = store.players[k]
  local what
  if e and e.status == "active" then return e, "listed" end
  if e then
    what = "readded"
    stamp(e, me, now)
    e.status, e.addedBy, e.addedAt = "active", me, e.modAt
    if note ~= "" then e.note = note end
    -- The new adder votes by adding; an old vote record of theirs must not say otherwise.
    local vote = e.votes and e.votes[key(me)]
    if vote and not vote.on then vote.on, vote.at = true, math.max(now, vote.at + 1) end
  else
    what = "added"
    e = newPlayer(name)
    e.note, e.addedBy, e.addedAt, e.modBy, e.modAt = note, me, now, me, now
    store.players[k] = e
  end
  for _, field in ipairs({ "guid", "class", "guild" }) do
    if info[field] and info[field] ~= "" then e[field] = clean(info[field]) end
  end
  if info.level and info.level > 0 then e.level = info.level end
  touched()
  return e, what
end

function Data.AddGuild(store, name, note, me, now)
  name = clean(name)
  local k = key(name)
  if k == "" then return nil end
  local e = store.guilds[k]
  if e and e.status == "active" then return e, "listed" end
  local what = e and "readded" or "added"
  if not e then
    e = newGuild(name)
    e.modAt = now - 1
    store.guilds[k] = e
  end
  stamp(e, me, now)
  e.status, e.addedBy, e.addedAt = "active", me, e.modAt
  if note ~= "" or what == "added" then e.note = note end
  touched()
  return e, what
end

local function bag(store, kind) return kind == "g" and store.guilds or store.players end

function Data.Remove(store, kind, k, me, now)
  local e = bag(store, kind)[k]
  if not e or e.status ~= "active" then return nil end
  stamp(e, me, now)
  e.status = "removed"
  touched()
  return e
end

function Data.Restore(store, kind, k, me, now)
  local e = bag(store, kind)[k]
  if not e or e.status == "active" then return nil end
  stamp(e, me, now)
  e.status = "active"
  touched()
  return e
end

function Data.SetNote(store, kind, k, note, me, now)
  local e = bag(store, kind)[k]
  if not e or e.status ~= "active" or e.note == note then return nil end
  stamp(e, me, now)
  e.note = note
  touched()
  return e
end

-- A member's own vote. Returns the entry when the vote changed.
function Data.Vote(store, k, me, on, now)
  local e = store.players[k]
  if not e or e.status ~= "active" then return nil end
  if Data.HasVote(e, me) == on then return nil end
  e.votes = e.votes or {}
  local old = e.votes[key(me)]
  e.votes[key(me)] = { name = me, at = math.max(now, old and old.at + 1 or 0), on = on }
  touched()
  return e
end

-- A sighting: { at, zone, sub, by, guid, class, level, guild }. What the new sighting does
-- not know (a level shown as "??") is kept from the one before.
function Data.Seen(store, k, seen)
  local e = store.players[k]
  if not e or e.status ~= "active" then return nil end
  local new = {
    seenAt = seen.at, seenBy = clean(seen.by), seenZone = clean(seen.zone, 40), seenSub = clean(seen.sub, 40),
    class = (seen.class and seen.class ~= "") and seen.class or e.class,
    level = (seen.level and seen.level > 0) and seen.level or e.level,
    guild = (seen.guild and seen.guild ~= "") and clean(seen.guild) or e.guild,
    guid = (seen.guid and seen.guid ~= "") and clean(seen.guid, 40) or e.guid,
  }
  if not seenNewer(new, e) then return nil end
  copy(e, new, SEEN_FIELDS)
  touched()
  return e
end

function Data.AddKill(store, me, victim, zone, now)
  local mk, vk = key(me), key(victim.name)
  if vk == "" then return nil end
  local member = store.kills[mk]
  if not member then
    member = { name = me, total = 0, victims = {} }
    store.kills[mk] = member
  end
  local v = member.victims[vk]
  if not v then
    v = { name = clean(victim.name), guild = "", count = 0, lastAt = 0, zone = "" }
    member.victims[vk] = v
  end
  v.count, v.lastAt, v.zone = v.count + 1, math.max(now, v.lastAt), clean(zone, 40)
  if victim.guild and victim.guild ~= "" then v.guild = clean(victim.guild) end
  recount(member)
  touched()
  return v, "k:" .. mk .. "\t" .. vk
end

-- ---- reading ----
local guidIndex = { rev = -1 }
-- The live entry for a name or, failing that, a GUID.
function Data.FindPlayer(store, name, guid)
  local e = name and store.players[key(name)]
  if e and e.status == "active" then return e, key(name) end
  if guid and guid ~= "" then
    if guidIndex.rev ~= Data.rev or guidIndex.store ~= store then
      guidIndex = { rev = Data.rev, store = store, map = {} }
      for k, p in pairs(store.players) do
        if p.status == "active" and p.guid ~= "" then guidIndex.map[p.guid] = k end
      end
    end
    local k = guidIndex.map[guid]
    if k then return store.players[k], k end
  end
  return nil
end

function Data.FindGuild(store, name)
  if not name or name == "" then return nil end
  local e = store.guilds[key(name)]
  if e and e.status == "active" then return e, key(name) end
  return nil
end

function Data.Counts(store)
  local c = { players = 0, guilds = 0, removed = 0 }
  for _, e in pairs(store.players) do
    if e.status == "active" then c.players = c.players + 1 else c.removed = c.removed + 1 end
  end
  for _, e in pairs(store.guilds) do
    if e.status == "active" then c.guilds = c.guilds + 1 else c.removed = c.removed + 1 end
  end
  return c
end

-- Who has killed this victim: { { name, count, lastAt } ... } most first, and the total.
function Data.KillersOf(store, victimKey)
  local list, total = {}, 0
  for _, member in pairs(store.kills) do
    local v = member.victims[victimKey]
    if v then
      list[#list + 1] = { name = member.name, count = v.count, lastAt = v.lastAt }
      total = total + v.count
    end
  end
  table.sort(list, function(a, b)
    if a.count ~= b.count then return a.count > b.count end
    return a.name < b.name
  end)
  return list, total
end

-- The guild's leaderboard: { { name, total, lastAt, lastVictim, victims } ... } most kills first.
function Data.Leaderboard(store)
  local list = {}
  for _, member in pairs(store.kills) do
    local row = { name = member.name, total = member.total, lastAt = 0, lastVictim = "", victims = 0 }
    for _, v in pairs(member.victims) do
      row.victims = row.victims + 1
      if v.lastAt > row.lastAt or (v.lastAt == row.lastAt and v.name > row.lastVictim) then row.lastAt, row.lastVictim = v.lastAt, v.name end
    end
    if row.total > 0 then list[#list + 1] = row end
  end
  table.sort(list, function(a, b)
    if a.total ~= b.total then return a.total > b.total end
    if a.lastAt ~= b.lastAt then return a.lastAt > b.lastAt end
    return a.name < b.name
  end)
  return list
end

-- Live players last seen in `zone` within `window` seconds, newest first.
function Data.SeenHere(store, zone, now, window)
  local list = {}
  if not zone or zone == "" then return list end
  for k, e in pairs(store.players) do
    if e.status == "active" and e.seenAt > 0 and e.seenZone == zone and now - e.seenAt <= window then
      list[#list + 1] = { key = k, entry = e }
    end
  end
  table.sort(list, function(a, b)
    if a.entry.seenAt ~= b.entry.seenAt then return a.entry.seenAt > b.entry.seenAt end
    return a.key < b.key
  end)
  return list
end
