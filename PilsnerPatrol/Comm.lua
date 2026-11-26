-- Comm: sharing the list over the guild's addon channel. Addon messages only, never chat.
--
-- Messages (fields joined with "^", "~" escapes it; field 1 is the protocol version, field
-- 2 the type; unknown types are ignored and later versions may add fields at the end):
--   E G V K O one item each: a player, a guild, a vote, a kill counter, a bounty pledge
--                 (formats in Data.lua)
--   H  hello      addonVersion nonce listHash flag [bountyHash]   flag "l" = first hello after login
--   B  buckets    helloNonce bucketNonce hashes [bountyHashes]    hashes = 32 buckets x 5 hex digits
--   D  differ     bucketNonce buckets [bountyBuckets]             buckets = one base-36 digit each
--
-- Mixed versions (0.2.0 added O and the bracketed fields): a 0.1.0 client ignores a type it
-- does not know and fields after the ones it reads, and the list hash covers exactly what
-- 0.1.0 hashes, so the two agree on the list. Pledges have a hash of their own, in the
-- added fields (8 buckets x 5 hex digits); a client that does not send it is not asked.
--   S  sighting   name seenAt by zone sub class level guild guid
--   P  present    addonVersion                         answer to a login hello
--
-- How a sync runs:
--   1. An edit is one item message, sent at once. Everyone who hears it merges it.
--   2. 10 to 30 s after login (and on /pp sync) a client says H with a hash of its list.
--   3. A peer whose hash differs waits a random 1 to 6 s and answers B with its bucket
--      hashes; a peer that hears a B equal to what it would have said stays quiet, so
--      peers in the same state give one answer between them.
--   4. The client that said H sends its items in the buckets that differ, then D.
--   5. The peer that said B answers D with its items in those buckets, leaving out what it
--      has just heard in the same form.
--   6. Whoever hears an item older than its own sends its own after a random wait, unless
--      someone else does first.
-- Everything goes through one queue at about 2 messages a second. A refused send (throttle,
-- chat lockdown) stays in the queue and is tried again later; inside an instance a refused
-- send stops the queue until the instance is left.
--
-- What is not accepted: a sender that is not in the guild roster, a muted member's edits, a
-- time in the future (clamped to now), more than about 30 items a minute from one sender
-- outside a sync, and a vote, kill counter or pledge that belongs to someone other than its sender
-- (outside a sync, where members relay each other's so that members who were offline get
-- them).
local _, ns = ...
local Data = ns.Data
local Comm = {}
ns.Comm = Comm
table.insert(ns.modules, Comm)

Comm.PREFIX = "PilsnerPatrol"
Comm.RATE, Comm.RATE_PER_SECOND = 30, 0.5
Comm.SIGHTING_GAP = 120
local SYNC_WINDOW = 300

local queue, queued = {}, {}
local echo = {}             -- what was sent and has not come back yet: text -> count
local peers = {}            -- members heard with the addon this session
local rate = {}             -- per sender: tokens and when they were counted
local exempt = {}           -- per sender: until when it is taking part in a sync
local helloFrom = {}        -- hello nonce -> sender
local bucketsFrom = {}      -- bucket nonce -> sender
local myHello, myBuckets = nil, {}
local pending = {}          -- hello nonce -> answer waiting for its back-off
local heard = {}            -- item id -> { digest, at }: what others sent in this form
local correcting = {}       -- item id -> true while a correction waits
local sightingAt = {}       -- player key -> when a sighting was last sent or heard
local nextTry, backoff, blockedInInstance = 0, 1, false
-- Our own count of what the client's throttle allows (10 at once, one more a second), so a
-- long sync settles at the rate the client takes instead of being refused every other time.
local allowance = { tokens = 10, at = 0 }
local rosterDirty, rosterAt, rosterNames, rosterCache = true, -100, {}, {}
local toldNewer = false
Comm.stats = { sent = 0, received = 0, dropped = 0, lastSync = 0, lastResult = "none yet" }
Comm.peers = peers

local function reset()
  queue, queued, echo, rate, exempt, helloFrom, bucketsFrom = {}, {}, {}, {}, {}, {}, {}
  myHello, myBuckets, pending, heard, correcting, sightingAt = nil, {}, {}, {}, {}, {}
  for k in pairs(peers) do peers[k] = nil end
  nextTry, backoff, blockedInInstance = 0, 1, false
end

-- ---- roster ----
local function loadRoster()
  rosterDirty, rosterAt, rosterNames, rosterCache = false, ns.Clock(), {}, {}
  local n = ns.plain(ns.try(GetNumGuildMembers)) or 0
  if type(n) ~= "number" then return end
  for i = 1, n do
    local name = ns.str((ns.try(GetGuildRosterInfo, i)))
    if name then rosterNames[#rosterNames + 1] = name end
  end
end

-- Whether a sender is in the guild. An empty roster (not loaded yet) accepts: the guild
-- channel itself only carries members.
function Comm.InRoster(sender)
  if rosterDirty then loadRoster() end
  if #rosterNames == 0 then return true end
  local known = rosterCache[sender]
  if known ~= nil then return known end
  local function find()
    for _, name in ipairs(rosterNames) do
      if Data.SameMember(sender, name) then return true end
    end
    return false
  end
  local found = find()
  if not found and ns.Clock() - rosterAt > 10 then
    -- Perhaps a member who joined since the roster was read: read it again, and ask the
    -- server for a fresh one for next time.
    loadRoster()
    if #rosterNames == 0 then return true end
    found = find()
    if not found and C_GuildInfo and C_GuildInfo.GuildRoster then pcall(C_GuildInfo.GuildRoster) end
    if not found then return false end -- not remembered: the fresh roster may know them
  end
  rosterCache[sender] = found
  return found
end

function Comm.RosterHasExact(name)
  if rosterDirty then loadRoster() end
  local key = Data.Key(name)
  for _, member in ipairs(rosterNames) do
    if Data.Key(member) == key then return true end
  end
  return false
end

function Comm.RosterSample(sender)
  if rosterDirty then loadRoster() end
  local out = {}
  for _, name in ipairs(rosterNames) do
    if Data.SameMember(sender, name) then table.insert(out, 1, name) elseif #out < 5 then out[#out + 1] = name end
  end
  while #out > 5 do table.remove(out) end
  return out, #rosterNames
end

function Comm.Muted(name)
  for _, muted in pairs(ns.db.settings.muted) do
    if Data.SameMember(name, muted) then return true end
  end
  return false
end

-- ---- sending ----
local function lockdown()
  local fn = C_ChatInfo and C_ChatInfo.InChatMessagingLockdown
  if not fn then return false end
  local ok, locked = pcall(fn)
  return ok and ns.plain(locked) == true
end

-- Returns whether the client took the message, and its answer as text.
local function transmit(text)
  local fn = C_ChatInfo and C_ChatInfo.SendAddonMessage
  if not fn then return false, "no SendAddonMessage" end
  local ok, result = pcall(fn, Comm.PREFIX, text, "GUILD")
  if not ok then return false, "error: " .. tostring(result) end
  local success = Enum and Enum.SendAddonMessageResult and Enum.SendAddonMessageResult.Success or 0
  if result == nil or result == true or result == success then return true, tostring(result) end
  return false, tostring(result)
end

local function push(item, front)
  if #queue >= 800 then return end
  if item.id then
    if queued[item.id] then return end
    queued[item.id] = true
  end
  if front then table.insert(queue, 1, item) else queue[#queue + 1] = item end
end

local function pushRaw(...) push({ text = table.concat({ Data.PROTOCOL, ... }, "^") }) end

function Comm.QueueLength() return #queue end

local function tick()
  if #queue == 0 or not ns.store or not ns.guild then return end
  local clock = ns.Clock()
  if clock < nextTry then return end
  local inside = ns.InInstance()
  if blockedInInstance then
    if inside then return end
    blockedInInstance = false
  end
  if lockdown() then
    nextTry = clock + 2
    return
  end
  allowance.tokens = math.min(10, allowance.tokens + math.max(0, clock - allowance.at))
  allowance.at = clock
  if allowance.tokens < 2 then return end -- one is left spare
  local item = queue[1]
  local text = item.text or Data.Wire(ns.store, item.id)
  if not text or #text > 255 then
    table.remove(queue, 1)
    if item.id then queued[item.id] = nil end
    return
  end
  allowance.tokens = allowance.tokens - 1
  local ok, result = transmit(text)
  Comm.stats.lastResult = result
  local debug = ns.db.debug
  debug.lastSend = { ns.Now(), result, inside and "instance" or "world" }
  if ns.plain(ns.try(InCombatLockdown)) == true then debug.combatSend = { ns.Now(), ok and "sent" or "refused", result } end
  if inside then debug.instanceSend = { ns.Now(), ok and "sent" or "refused", result } end
  if ok then
    table.remove(queue, 1)
    if item.id then queued[item.id] = nil end
    echo[text] = (echo[text] or 0) + 1
    Comm.stats.sent = Comm.stats.sent + 1
    backoff = 1
  else
    if inside then blockedInInstance = true end
    nextTry = clock + backoff
    backoff = math.min(backoff * 2, 8)
  end
end
Comm.Tick = tick

-- An item changed here: send it (once, however often it changes before its turn).
function Comm.Changed(id)
  if not ns.guild then return end
  push({ id = id })
end

local function nonce() return Data.B36(math.random(1, 1679615)) end

function Comm.Hello(flag)
  if not ns.store or not ns.guild then return false end
  Data.Sweep(ns.store, ns.Now())
  local hash = Data.Hashes(ns.store)
  myHello = { nonce = nonce(), at = ns.Clock() }
  pushRaw("H", ns.VERSION, myHello.nonce, hash, flag or "", (Data.BountyHashes(ns.store)))
  return true
end

-- ---- sightings ----
-- Tell the guild, at most once per player per SIGHTING_GAP whoever saw them.
function Comm.Sighting(info, zone, sub, now)
  local key = Data.Key(info.name)
  local clock = ns.Clock()
  if sightingAt[key] and clock - sightingAt[key] < Comm.SIGHTING_GAP then return false end
  if not ns.guild then return false end
  sightingAt[key] = clock
  local esc = Data.Escape
  pushRaw("S", esc(info.name), Data.B36(now), esc(ns.me), esc(Data.Cut(zone, 40)), esc(Data.Cut(sub, 40)), info.class or "", tostring(info.level or 0), esc(info.guild or ""), info.guid or "")
  return true
end

-- ---- receiving ----
local function allowed(sender)
  local clock = ns.Clock()
  if (exempt[sender] or 0) > clock then
    -- A long sync keeps its leave for as long as it keeps coming.
    exempt[sender] = math.max(exempt[sender], clock + 30)
    return true
  end
  local r = rate[sender]
  if not r then
    r = { tokens = Comm.RATE, at = clock }
    rate[sender] = r
  end
  r.tokens = math.min(Comm.RATE, r.tokens + (clock - r.at) * Comm.RATE_PER_SECOND)
  r.at = clock
  if r.tokens < 1 then return false end
  r.tokens = r.tokens - 1
  return true
end

local function inSync(sender) return (exempt[sender] or 0) > ns.Clock() end

-- Someone is behind on this item: send ours after a random wait, unless it is heard first.
local function correct(id)
  if correcting[id] or queued[id] then return end
  correcting[id] = true
  local since = ns.Clock()
  ns.After(ns.Random(2, 10), function()
    correcting[id] = nil
    if not ns.store then return end
    local h = heard[id]
    if h and h.digest == Data.Digest(ns.store, id) and h.at > since then return end
    push({ id = id })
  end)
end

local function onItem(fields, sender)
  local item = Data.Decode(fields)
  if not item then
    Comm.stats.dropped = Comm.stats.dropped + 1
    return
  end
  if Comm.Muted(sender) or Comm.Muted(item.by) then return end
  local live = item.owner and Data.SameMember(sender, item.owner)
  if item.owner and not live and not inSync(sender) then
    Comm.stats.dropped = Comm.stats.dropped + 1 -- a vote, counter or pledge that is not the sender's own
    return
  end
  if not allowed(sender) then
    Comm.stats.dropped = Comm.stats.dropped + 1
    return
  end
  local now = ns.Now()
  local changed, stale = Data.Merge(ns.store, item, now)
  heard[item.id] = { digest = Data.Hash(table.concat(fields, "^")), at = ns.Clock() }
  if stale then correct(item.id) end
  if changed then
    Comm.stats.lastSync = now
    if item.type == "K" and live and (item.grew or 0) > 0 and now - item.victim.lastAt < 300 and ns.Kills then
      ns.Kills.Heard(item.member, item.victim)
    end
    if item.type == "O" and live and now - item.pledge.at < 300 then ns.List.BountyHeard(item) end
    if ns.UI and ns.UI.Refresh then ns.UI.Refresh() end
  end
end

local function onHello(fields, sender)
  local version, hn, theirs, flag = fields[3] or "", fields[4] or "", fields[5] or "", fields[6] or ""
  local theirBounty = fields[7] or "" -- empty from 0.1.0, which has no pledges to compare
  if hn == "" then return end
  helloFrom[hn] = sender
  peers[sender].version = version
  if not toldNewer and Comm.VersionNewer(version, ns.VERSION) then
    toldNewer = true
    ns.printf("a newer version (" .. Data.Clean(version, 12) .. ") is in use in your guild.")
  end
  if flag:find("l", 1, true) then
    ns.After(ns.Random(2, 20), function() pushRaw("P", ns.VERSION) end)
  end
  Data.Sweep(ns.store, ns.Now())
  local bountyDiffers = theirBounty ~= "" and theirBounty ~= Data.BountyHashes(ns.store)
  if Data.Hashes(ns.store) == theirs and not bountyDiffers then return end
  pending[hn] = { bounty = bountyDiffers }
  ns.After(ns.Random(1, 6), function()
    if not pending[hn] or not ns.store then return end
    pending[hn] = nil
    local _, buckets = Data.Hashes(ns.store)
    local _, bounty = Data.BountyHashes(ns.store)
    local bn = nonce()
    myBuckets[bn] = ns.Clock()
    exempt[sender] = ns.Clock() + SYNC_WINDOW -- we ask them for their side
    pushRaw("B", hn, bn, buckets, bounty)
  end)
end

local function onBuckets(fields, sender)
  local hn, bn, theirs, theirBounty = fields[3] or "", fields[4] or "", fields[5] or "", fields[6] or ""
  if #theirs ~= Data.BUCKETS * 5 or bn == "" then return end
  if #theirBounty ~= Data.BOUNTY_BUCKETS * 5 then theirBounty = "" end
  bucketsFrom[bn] = sender
  local clock = ns.Clock()
  if helloFrom[hn] then exempt[helloFrom[hn]] = clock + SYNC_WINDOW end
  local _, mine = Data.Hashes(ns.store)
  local _, mineBounty = Data.BountyHashes(ns.store)
  -- They said what we would have (an answer without pledges only when ours are not asked for).
  if pending[hn] and mine == theirs and (theirBounty == mineBounty or (theirBounty == "" and not pending[hn].bounty)) then pending[hn] = nil end
  if not myHello or myHello.nonce ~= hn or clock - myHello.at > SYNC_WINDOW then return end
  local differ, list = {}, {}
  for i = 0, Data.BUCKETS - 1 do
    if mine:sub(i * 5 + 1, i * 5 + 5) ~= theirs:sub(i * 5 + 1, i * 5 + 5) then
      differ[i] = true
      list[#list + 1] = Data.B36(i)
    end
  end
  local differBounty, listBounty = {}, {}
  if theirBounty ~= "" then
    for i = 0, Data.BOUNTY_BUCKETS - 1 do
      if mineBounty:sub(i * 5 + 1, i * 5 + 5) ~= theirBounty:sub(i * 5 + 1, i * 5 + 5) then
        differBounty[i] = true
        listBounty[#listBounty + 1] = Data.B36(i)
      end
    end
  end
  if #list == 0 and #listBounty == 0 then return end
  exempt[sender] = clock + SYNC_WINDOW -- our D asks them for their side
  -- Entries first: a pledge is only taken for an entry the receiver has.
  for _, id in ipairs(Data.BucketItems(ns.store, differ)) do push({ id = id }) end
  for _, id in ipairs(Data.BountyBucketItems(ns.store, differBounty)) do push({ id = id }) end
  if #listBounty > 0 then
    pushRaw("D", bn, table.concat(list), table.concat(listBounty))
  else
    pushRaw("D", bn, table.concat(list)) -- as 0.1.0 writes it
  end
end

local function onDiffer(fields)
  local bn, list = fields[3] or "", fields[4] or ""
  local clock = ns.Clock()
  if bucketsFrom[bn] then exempt[bucketsFrom[bn]] = clock + SYNC_WINDOW end
  if not myBuckets[bn] or clock - myBuckets[bn] > SYNC_WINDOW then return end
  local differ = {}
  for c in list:gmatch(".") do
    local i = Data.Un36(c)
    if i and i < Data.BUCKETS then differ[i] = true end
  end
  local differBounty = {}
  for c in (fields[5] or ""):gmatch(".") do
    local i = Data.Un36(c)
    if i and i < Data.BOUNTY_BUCKETS then differBounty[i] = true end
  end
  local function answer(ids)
    for _, id in ipairs(ids) do
      local h = heard[id]
      -- Left out: what was heard in exactly our form since our B (they have it already).
      if not (h and h.at >= myBuckets[bn] and h.digest == Data.Digest(ns.store, id)) then push({ id = id }) end
    end
  end
  answer(Data.BucketItems(ns.store, differ))
  answer(Data.BountyBucketItems(ns.store, differBounty))
  Comm.stats.lastSync = ns.Now()
end

local function onSighting(fields, sender)
  local un = Data.Unescape
  local name = Data.Clean(un(fields[3] or ""))
  local at = Data.Un36(fields[4])
  if name == "" or not at then return end
  if Comm.Muted(sender) or not allowed(sender) then return end
  local now = ns.Now()
  if at > now + Data.SKEW then at = now end
  local seen = {
    at = at, by = Data.Clean(un(fields[5] or "")), zone = Data.Clean(un(fields[6] or ""), 40), sub = Data.Clean(un(fields[7] or ""), 40),
    class = (fields[8] or ""):upper():gsub("[^A-Z]", ""):sub(1, 20), level = tonumber(fields[9] or "") or 0,
    guild = Data.Clean(un(fields[10] or "")), guid = Data.Clean(fields[11] or "", 40),
  }
  local key = Data.Key(name)
  local entry = Data.FindPlayer(ns.store, name)
  local guild = Data.FindGuild(ns.store, seen.guild)
  if not entry and not guild then return end -- only for what is on the list
  sightingAt[key] = ns.Clock()
  if entry then Data.Seen(ns.store, key, seen) end
  if now - at > 600 then return end
  ns.List.Note({ kind = "seen", name = name, guild = seen.guild, zone = seen.zone, sub = seen.sub, by = seen.by, at = at })
  if ns.db.settings.spotted then
    ns.printf(("%s%s spotted in %s by %s, %s."):format(name, seen.guild ~= "" and (" <" .. seen.guild .. ">") or "", Data.Place(seen.zone, seen.sub), seen.by, ns.fmt.ago(now - at)))
  end
end

function Comm.VersionNewer(a, b)
  local function parts(v)
    local x, y, z = tostring(v):match("^(%d+)%.(%d+)%.(%d+)")
    return tonumber(x) or 0, tonumber(y) or 0, tonumber(z) or 0
  end
  local a1, a2, a3 = parts(a)
  local b1, b2, b3 = parts(b)
  if a1 ~= b1 then return a1 > b1 end
  if a2 ~= b2 then return a2 > b2 end
  return a3 > b3
end

-- /pp debug: what the next message looks like, for the points not confirmed in game.
local function probe(text, sender)
  Comm.probe = nil
  local sample, total = Comm.RosterSample(sender)
  local lines = {
    ("debug: sender as the client gives it: [%s]; you are [%s]; same member: %s"):format(tostring(sender), tostring(ns.me), tostring(Data.SameMember(sender, ns.me))),
    ("debug: in roster: %s (%d names read); compared against: [%s]"):format(tostring(Comm.InRoster(sender)), total, table.concat(sample, "] [")),
    ("debug: message (%d bytes): %s"):format(#text, text:sub(1, 60)),
  }
  ns.db.debug.probe = { ns.Now(), tostring(sender), ns.me, table.concat(sample, " | ") }
  for _, line in ipairs(lines) do ns.printf(line) end
end

function Comm.OnMessage(prefix, text, channel, sender)
  if prefix ~= Comm.PREFIX or channel ~= "GUILD" or not ns.store then return end
  text, sender = ns.str(text), ns.str(sender)
  if not text or not sender then return end
  if Comm.probe then probe(text, sender) end
  if echo[text] then -- our own message coming back
    echo[text] = echo[text] > 1 and echo[text] - 1 or nil
    return
  end
  if Data.Key(sender) == Data.Key(ns.me) then return end
  if not Comm.InRoster(sender) then
    Comm.stats.dropped = Comm.stats.dropped + 1
    return
  end
  local fields = Data.Split(text)
  local version, kind = tonumber(fields[1]), fields[2]
  if not version or version < 1 or not kind then return end
  Comm.stats.received = Comm.stats.received + 1
  peers[sender] = peers[sender] or { name = sender }
  peers[sender].at = ns.Now()
  if kind == "E" or kind == "G" or kind == "V" or kind == "K" or kind == "O" then
    onItem(fields, sender)
  elseif kind == "H" then
    onHello(fields, sender)
  elseif kind == "B" then
    onBuckets(fields, sender)
  elseif kind == "D" then
    onDiffer(fields)
  elseif kind == "S" then
    onSighting(fields, sender)
  elseif kind == "P" then
    peers[sender].version = fields[3]
  end
end

function Comm.PeerCount()
  local n = 0
  for _ in pairs(peers) do n = n + 1 end
  return n
end

-- ---- wiring ----
local lastManual = -100
function Comm.SyncNow()
  if not ns.guild then return false, "you are not in a guild: the list stays on this character." end
  if ns.Clock() - lastManual < 30 then return false, "a sync was asked for a moment ago." end
  lastManual = ns.Clock()
  Comm.Hello("")
  return true, "asking the guild to compare lists."
end

function Comm.OnStore()
  reset()
  if not ns.guild then return end
  ns.After(ns.Random(10, 30), function() Comm.Hello("l") end)
end

function Comm.OnLogin()
  if C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix then pcall(C_ChatInfo.RegisterAddonMessagePrefix, Comm.PREFIX) end
  ns.Every(0.5, tick)
end

ns.On("CHAT_MSG_ADDON", function(prefix, text, channel, sender) Comm.OnMessage(prefix, text, channel, sender) end)
ns.On("GUILD_ROSTER_UPDATE", function() rosterDirty = true end)
