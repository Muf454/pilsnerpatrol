-- Several simulated clients exchanging addon messages over the mocked guild channel.
local H = require("harness")
local test, eq, ok = H.test, H.eq, H.ok
local DAY = 86400

local function same(world, guild)
  local first
  for _, c in ipairs(world.clients) do
    if c.online and c.guild == (guild or "Homeguild") then
      first = first or c:hash()
      if c:hash() ~= first then return false end
    end
  end
  return true
end
H.same = same

test("sync: an edit is one message and reaches every member", function()
  local w = H.world()
  local a, b, c = w:client("Måns"), w:client("Olga Stark"), w:client("Tre")
  w:advance(60)
  local before = #w.log
  a:slash("add Bad Guy: ganked me at the dock")
  w:advance(3)
  eq(#w.log - before, 1, "one message")
  for _, x in ipairs({ b, c }) do
    local e = x:player("Bad Guy")
    ok(e, x.name .. " has the entry")
    eq(e.note, "ganked me at the dock")
    eq(e.addedBy, "Måns")
  end
  ok(same(w))
  H.noErrors(w)
end)

test("sync: two clients with different lists converge after login", function()
  local w = H.world()
  local a = w:client("Måns", { guild = false })
  local b = w:client("Olga Stark", { guild = false })
  -- Built apart (not in a guild yet, so nothing was sent), then both join.
  for i = 1, 20 do a:slash("add Enemy A" .. i .. ": from a " .. i) end
  for i = 1, 15 do b:slash("add Enemy B" .. i .. ": from b " .. i) end
  b:slash("guild Evil Inc: all of them")
  local dbA, dbB = a:logout(), b:logout()
  dbA.lists["Homeguild"], dbB.lists["Homeguild"] = dbA.lists["(no guild)"], dbB.lists["(no guild)"]
  a, b = w:client("Måns", { db = dbA }), w:client("Olga Stark", { db = dbB })
  ok(a:hash() ~= b:hash())
  w:advance(120)
  ok(same(w), "hashes equal")
  local n = 0
  for _ in pairs(a.ns.store.players) do n = n + 1 end
  eq(n, 35)
  ok(a.ns.store.guilds["evil inc"])
  ok(w:count("^1%^B%^") >= 1 and w:count("^1%^D%^") >= 1, "through the bucket exchange")
  ok(w.maxLen <= 240, "longest message " .. w.maxLen)
  H.noErrors(w)
end)

local function seeded(w, name, n, tag)
  local c = w:client(name, { guild = false })
  for i = 1, n do c:slash(("add %s %d: note %d"):format(tag, i, i)) end
  local db = c:logout()
  db.lists["Homeguild"] = db.lists["(no guild)"]
  return db
end

test("sync: three clients with different lists converge", function()
  local w = H.world()
  local dbs = { seeded(w, "Måns", 12, "Alpha"), seeded(w, "Olga Stark", 9, "Beta"), seeded(w, "Tre", 17, "Gamma") }
  local a, b, c = w:client("Måns", { db = dbs[1] }), w:client("Olga Stark", { db = dbs[2] }), w:client("Tre", { db = dbs[3] })
  w:advance(240)
  ok(same(w), "hashes equal")
  for _, x in ipairs({ a, b, c }) do
    local n = 0
    for _ in pairs(x.ns.store.players) do n = n + 1 end
    eq(n, 38, x.name)
  end
  H.noErrors(w)
end)

test("sync: a late joiner catches up through the bucket diff, and only one peer answers", function()
  local w = H.world()
  local a, b, c = w:client("Måns"), w:client("Olga Stark"), w:client("Tre")
  w:advance(60)
  for i = 1, 40 do a:slash("add Target " .. i .. ": reason " .. i) end
  a:slash("guild Evil Inc")
  a:slash("remove Target 7")
  w:advance(60)
  ok(same(w))
  local before = #w.log
  local late = w:client("Sent Sven")
  w:advance(90)
  ok(same(w), "the late joiner has the same list")
  eq(late:player("Target 7").status, "removed", "tombstones come along")
  eq(late:player("Target 33").note, "reason 33")
  eq(w:count("^1%^B%^", before), 1, "peers in the same state give one answer between them")
  eq(w:count("^1%^D%^", before), 1)
  -- A second late joiner who already has almost everything gets only the buckets that differ.
  local db = late:logout()
  a:slash("add One More: new")
  w:advance(10)
  before = #w.log
  late = w:client("Sent Sven", { db = db })
  w:advance(90)
  ok(same(w))
  ok(w:count("^1%^E%^", before) <= 8, "only the differing bucket was sent: " .. w:count("^1%^E%^", before))
  H.noErrors(w)
end)

test("sync: the queue respects the client's throttle and loses nothing", function()
  local w = H.world()
  local a, b = w:client("Måns"), w:client("Olga Stark")
  w:advance(60)
  for i = 1, 28 do a:slash("add Burst " .. i) end
  w:advance(8)
  ok(not same(w), "not all sent yet")
  w:advance(60)
  ok(same(w))
  eq(b:player("Burst 28").name, "Burst 28")
  local sent = w:count("^1%^E%^")
  eq(sent, 28, "each sent once")
  eq(a.throttled, 0, "the client never had to refuse one")
  -- About two a second: never more than 12 in any 5 seconds after the first burst.
  local times = {}
  for _, m in ipairs(w.log) do
    if m.text:find("^1%^E%^") then times[#times + 1] = m.at end
  end
  for i = 13, #times do ok(times[i] - times[i - 12] >= 5, "rate at message " .. i) end
  H.noErrors(w)
end)

test("sync: chat lockdown and a refused send in an instance are waited out", function()
  local w = H.world()
  local a, b = w:client("Måns"), w:client("Olga Stark")
  w:advance(60)
  a.lockdown = true
  a:slash("add Bad Guy: during lockdown")
  w:advance(20)
  eq(b:player("Bad Guy"), nil)
  a.lockdown = false
  w:advance(5)
  ok(b:player("Bad Guy"), "sent after the lockdown")
  -- In an instance where sending fails: one try, then nothing until the instance is left.
  a.instance, a.sendFails = "party", 7
  a:slash("add Other Guy: in a dungeon")
  w:advance(60)
  eq(b:player("Other Guy"), nil)
  eq(a.env.PilsnerPatrolDB.debug.instanceSend[2], "refused")
  a.instance, a.sendFails = false, nil
  w:advance(10)
  ok(b:player("Other Guy"), "sent after leaving")
  ok(same(w))
  H.noErrors(w)
end)

test("sync: a sender that is not in the roster is dropped", function()
  local w = H.world()
  local a, b = w:client("Måns"), w:client("Olga Stark")
  w:advance(60)
  w:inject("Homeguild", "Spy Guy", "1^E^Innocent One^toa2qo^Spy Guy^0^toa2qo^Spy Guy^0^^^^^0^^^forged")
  w:inject("Homeguild", "Spy Guy", "1^G^Friendly Guild^toa2qo^Spy Guy^0^toa2qo^Spy Guy^forged")
  w:advance(5)
  eq(a:player("Innocent One"), nil)
  eq(a.ns.store.guilds["friendly guild"], nil)
  ok(a.ns.Comm.stats.dropped >= 2)
  -- The same message from a member is taken.
  w:inject("Homeguild", "Olga Stark", "1^E^Innocent One^toa2qo^Olga Stark^0^toa2qo^Olga Stark^0^^^^^0^^^real")
  w:advance(5)
  ok(a:player("Innocent One"))
  H.noErrors(w)
end)

test("sync: the sender's name may be written in any of the likely ways", function()
  for _, format in ipairs({
    function(n) return n end,
    function(n) return (n:gsub(" ", "-")) end,
    function(n) return n .. "-TestRealm" end,
    function(n) return (n:match("^(%S+)")) .. "-TestRealm" end,
  }) do
    local w = H.world({ senderFormat = format })
    local a, b = w:client("Måns"), w:client("Olga Stark")
    w:advance(60)
    b:slash("add Bad Guy: x")
    w:advance(5)
    a:slash("add Bad Guy")
    w:advance(10)
    ok(a:player("Bad Guy"), "entry arrives with sender " .. format("Olga Stark"))
    eq(b.ns.Data.Heat(b:player("Bad Guy")), 2, "the vote is accepted as the sender's own: " .. format("Måns"))
    eq(b.ns.Comm.PeerCount(), 1)
    H.noErrors(w)
  end
  -- And the roster may carry a realm.
  local w = H.world({ rosterFormat = function(n) return n .. "-TestRealm" end })
  local a, b = w:client("Måns"), w:client("Olga Stark")
  w:advance(60)
  b:slash("add Bad Guy: x")
  w:advance(10)
  ok(a:player("Bad Guy"))
end)

test("sync: future timestamps from a peer are clamped", function()
  local w = H.world()
  local a, b = w:client("Måns"), w:client("Olga Stark")
  w:advance(60)
  local future = a.ns.Data.B36(w.clock + 400 * DAY)
  w:inject("Homeguild", "Olga Stark", ("1^E^Forever Guy^%s^Olga Stark^0^%s^Olga Stark^%s^Olga Stark^Zone^^^0^^^pinned"):format(future, future, future))
  w:advance(3)
  local e = a:player("Forever Guy")
  ok(e.modAt <= w.clock and e.seenAt <= w.clock and e.addedAt <= w.clock, "clamped")
  -- So it can still be changed, and it still expires.
  a:slash("remove Forever Guy")
  eq(a:player("Forever Guy").status, "removed")
  H.noErrors(w)
end)

test("sync: a flood from one sender is rate-limited", function()
  local w = H.world()
  local a, b = w:client("Måns"), w:client("Olga Stark")
  w:advance(60)
  local at = a.ns.Data.B36(w.clock)
  for i = 1, 200 do
    w:inject("Homeguild", "Olga Stark", ("1^E^Flood %d^%s^Olga Stark^0^%s^Olga Stark^0^^^^^0^^^x"):format(i, at, at))
  end
  w:advance(2)
  local n = 0
  for _ in pairs(a.ns.store.players) do n = n + 1 end
  ok(n >= 30 and n <= 32, "about 30 taken: " .. n)
  -- A minute later the sender may speak again.
  w:advance(60)
  w:inject("Homeguild", "Olga Stark", ("1^E^After The Flood^%s^Olga Stark^0^%s^Olga Stark^0^^^^^0^^^x"):format(at, at))
  w:advance(2)
  ok(a:player("After The Flood"))
  H.noErrors(w)
end)

test("sync: a sync that was asked for is not rate-limited", function()
  local w = H.world()
  local db = seeded(w, "Olga Stark", 90, "Big")
  local a = w:client("Måns")
  w:advance(40)
  local b = w:client("Olga Stark", { db = db })
  w:advance(200)
  ok(same(w))
  eq(a.ns.Comm.stats.dropped, 0)
  ok(a:player("Big 90"))
end)

test("sync: removal propagates, wins over an older edit elsewhere, loses to a newer re-add", function()
  local w = H.world()
  local a, b, c = w:client("Måns"), w:client("Olga Stark"), w:client("Tre")
  w:advance(60)
  a:slash("add Bad Guy: v1")
  w:advance(5)
  -- c goes offline, edits the note (older), then b removes (newer).
  local dbC = c:logout()
  c = nil
  w:advance(10)
  local offline = w:client("Tre", { db = dbC, guild = false }) -- same data, not connected
  offline.ns.store = dbC.lists["Homeguild"]
  offline.ns.List.SetNote("p", "Bad Guy", "edited offline")
  offline:logout()
  w:advance(30)
  b:slash("remove Bad Guy")
  w:advance(5)
  eq(a:player("Bad Guy").status, "removed")
  c = w:client("Tre", { db = dbC })
  w:advance(90)
  ok(same(w))
  eq(c:player("Bad Guy").status, "removed", "the removal beats the older edit")
  -- A newer re-add wins everywhere.
  c:slash("add Bad Guy: he is back")
  w:advance(5)
  for _, x in ipairs({ a, b, c }) do
    eq(x:player("Bad Guy").status, "active", x.name)
    eq(x:player("Bad Guy").note, "he is back")
  end
  -- And it can be restored by anyone after a removal.
  a:slash("remove Bad Guy")
  w:advance(3)
  b:slash("restore Bad Guy")
  w:advance(3)
  eq(c:player("Bad Guy").status, "active")
  eq(c:player("Bad Guy").modBy, "Olga Stark")
  ok(same(w))
  H.noErrors(w)
end)

test("sync: someone who sends an old version is corrected by one peer", function()
  local w = H.world()
  local a, b, c = w:client("Måns"), w:client("Olga Stark"), w:client("Tre")
  w:advance(60)
  a:slash("add Bad Guy: v1")
  w:advance(5)
  a:slash("note Bad Guy: v2")
  w:advance(5)
  local before = #w.log
  local old = a.ns.Data.B36(a:player("Bad Guy").addedAt)
  w:inject("Homeguild", "Olga Stark", ("1^E^Bad Guy^%s^Måns^0^%s^Måns^0^^^^^0^^^v1"):format(old, old))
  w:advance(15)
  eq(w:count("^1%^E%^Bad Guy", before), 1, "one correction, not one from each peer")
  eq(c:player("Bad Guy").note, "v2")
end)

test("sync: expired entries and old tombstones agree without traffic", function()
  local w = H.world()
  local a, b = w:client("Måns"), w:client("Olga Stark")
  w:advance(60)
  a:slash("add Old One: x")
  a:slash("add Gone One: x")
  a:slash("guild Evil Inc")
  w:advance(5)
  a:slash("remove Gone One")
  w:advance(5)
  local dbA, dbB = a:logout(), b:logout()
  w:jump(31 * DAY)
  a, b = w:client("Måns", { db = dbA }), w:client("Olga Stark", { db = dbB })
  local before = #w.log
  w:advance(60)
  eq(a:player("Old One").status, "expired")
  eq(b:player("Old One").status, "expired")
  ok(same(w))
  eq(w:count("^1%^[EB]%^", before), 0, "nothing had to be sent")
  ok(a.ns.store.guilds["evil inc"].status == "active", "guilds stay")
  -- 60 days after the removal the tombstone is gone on both.
  dbA, dbB = a:logout(), b:logout()
  w:jump(35 * DAY)
  a, b = w:client("Måns", { db = dbA }), w:client("Olga Stark", { db = dbB })
  w:advance(60)
  eq(a:player("Gone One"), nil)
  eq(b:player("Gone One"), nil)
  ok(a:player("Old One"), "the expired one is still restorable")
  ok(same(w))
  H.noErrors(w)
end)

test("sync: a muted member's changes are ignored here and nowhere else", function()
  local w = H.world()
  local a, b, c = w:client("Måns"), w:client("Olga Stark"), w:client("Tre")
  w:advance(60)
  a:slash("add Bad Guy: v1")
  w:advance(5)
  a:slash("mute Olga Stark")
  b:slash("remove Bad Guy")
  b:slash("add Wrong One: grief")
  w:advance(5)
  eq(a:player("Bad Guy").status, "active")
  eq(a:player("Wrong One"), nil)
  eq(c:player("Bad Guy").status, "removed")
  -- Relayed by someone else in a sync, it is still ignored.
  a:slash("sync")
  w:advance(60)
  eq(a:player("Wrong One"), nil)
  a:slash("unmute Olga Stark")
  w:advance(31)
  a:slash("sync")
  w:advance(60)
  ok(a:player("Wrong One"))
  ok(same(w))
end)

test("sync: lists are per guild, and without a guild nothing is sent", function()
  local w = H.world()
  local a, b = w:client("Måns"), w:client("Olga Stark")
  local x = w:client("Annan", { guild = "Other Guild" })
  local lone = w:client("Ensam", { guild = false })
  w:advance(60)
  a:slash("add Bad Guy: x")
  x:slash("add Their Enemy: y")
  lone:slash("add My Own: z")
  w:advance(10)
  ok(b:player("Bad Guy") and not b:player("Their Enemy") and not b:player("My Own"))
  ok(x:player("Their Enemy") and not x:player("Bad Guy"))
  ok(lone:player("My Own"))
  for _, m in ipairs(w.log) do ok(m.from ~= "Ensam", "no guild, no messages") end
  -- An alt in another guild keeps a separate list in the same saved file.
  local db = a:logout()
  local alt = w:client("Måns", { db = db, guild = "Other Guild" })
  eq(alt:player("Bad Guy"), nil)
  ok(db.lists["Homeguild"].players["bad guy"])
end)

test("sync: a later protocol version with extra fields and new message types is still read", function()
  local w = H.world()
  local a, b = w:client("Måns"), w:client("Olga Stark")
  w:advance(60)
  local at = a.ns.Data.B36(w.clock)
  w:inject("Homeguild", "Olga Stark", ("2^E^New Style^%s^Olga Stark^0^%s^Olga Stark^0^^^^^0^^^note^extra^fields"):format(at, at))
  w:inject("Homeguild", "Olga Stark", "2^Z^something new")
  w:inject("Homeguild", "Olga Stark", "garbage")
  w:inject("Homeguild", "Olga Stark", "2^H^0.9.0^abcd^00000000^")
  w:advance(3)
  eq(a:player("New Style").note, "note")
  ok(a:said("newer version %(0%.9%.0%)"))
  H.noErrors(w)
end)
