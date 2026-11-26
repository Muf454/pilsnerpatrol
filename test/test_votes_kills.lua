-- Heat (votes) and the kill tracker.
local H = require("harness")
local test, eq, ok = H.test, H.eq, H.ok

local function trio()
  local w = H.world()
  local a, b, c = w:client("Måns"), w:client("Olga Stark"), w:client("Tre")
  w:advance(60)
  a:slash("add Bad Guy: ganked me")
  w:advance(5)
  return w, a, b, c
end
local function heat(c, name) return c.ns.Data.Heat(c:player(name)) end

test("votes: adding someone already listed is a vote; two members make heat 2", function()
  local w, a, b, c = trio()
  eq(heat(a, "Bad Guy"), 1)
  local before = #w.log
  b:slash("add Bad Guy")
  ok(b:said("Already listed by Måns: your vote is added %(heat 2%)"), b.printed[#b.printed])
  w:advance(5)
  eq(#w.log - before, 1, "one small message")
  ok(w.log[#w.log].text:find("^1%^V%^Bad Guy%^Olga Stark%^"))
  for _, x in ipairs({ a, b, c }) do eq(heat(x, "Bad Guy"), 2, x.name) end
  eq(a:player("Bad Guy").addedBy, "Måns", "the entry is still Måns's")
  -- Voting twice changes nothing.
  before = #w.log
  b:slash("add Bad Guy")
  b:slash("vote Bad Guy")
  w:advance(5)
  eq(#w.log - before, 0)
  eq(heat(c, "Bad Guy"), 2)
  ok(H.same(w))
  H.noErrors(w)
end)

test("votes: a vote can be withdrawn, also by the member who added the entry", function()
  local w, a, b, c = trio()
  b:slash("vote Bad Guy")
  c:slash("vote Bad Guy")
  w:advance(5)
  eq(heat(a, "Bad Guy"), 3)
  eq(a.ns.Data.Tier(heat(a, "Bad Guy")).name, "Wanted")
  b:slash("unvote Bad Guy")
  w:advance(5)
  for _, x in ipairs({ a, b, c }) do eq(heat(x, "Bad Guy"), 2, x.name) end
  a:slash("unvote Bad Guy")
  w:advance(5)
  for _, x in ipairs({ a, b, c }) do eq(heat(x, "Bad Guy"), 1, x.name) end
  eq(c:player("Bad Guy").status, "active", "the entry stays")
  a:slash("vote Bad Guy")
  w:advance(5)
  eq(heat(c, "Bad Guy"), 2)
  eq(table.concat(c.ns.Data.Voters(c:player("Bad Guy")), ","), "Måns,Tre")
  ok(H.same(w))
end)

test("votes: a vote sent for someone else is dropped", function()
  local w, a, b, c = trio()
  local at = a.ns.Data.B36(w.clock)
  w:inject("Homeguild", "Olga Stark", ("1^V^Bad Guy^Tre^%s^1"):format(at))
  w:inject("Homeguild", "Olga Stark", ("1^V^Bad Guy^Måns^%s^0"):format(at))
  w:advance(5)
  eq(heat(a, "Bad Guy"), 1)
  eq(heat(c, "Bad Guy"), 1)
  ok(a.ns.Comm.stats.dropped >= 2)
  -- Her own is taken.
  w:inject("Homeguild", "Olga Stark", ("1^V^Bad Guy^Olga Stark^%s^1"):format(at))
  w:advance(5)
  eq(heat(a, "Bad Guy"), 2)
end)

test("votes: they go with a removed entry and come back on restore", function()
  local w, a, b, c = trio()
  b:slash("vote Bad Guy")
  c:slash("vote Bad Guy")
  w:advance(5)
  c:slash("remove Bad Guy")
  w:advance(5)
  eq(a:player("Bad Guy").status, "removed")
  eq(#a.ns.UI.Rows("players"), 0)
  a:slash("restore Bad Guy")
  w:advance(5)
  for _, x in ipairs({ a, b, c }) do
    eq(x:player("Bad Guy").status, "active", x.name)
    eq(heat(x, "Bad Guy"), 3, x.name)
  end
  ok(H.same(w))
end)

test("votes: a new vote renews the 30 days", function()
  local w, a, b = trio()
  local DAY = 86400
  local dbA, dbB = a:logout(), b:logout()
  w.clients[3]:logout()
  w:jump(20 * DAY)
  a, b = w:client("Måns", { db = dbA }), w:client("Olga Stark", { db = dbB })
  w:advance(40)
  b:slash("vote Bad Guy")
  w:advance(5)
  dbA, dbB = a:logout(), b:logout()
  w:jump(20 * DAY)
  a, b = w:client("Måns", { db = dbA }), w:client("Olga Stark", { db = dbB })
  w:advance(40)
  eq(a:player("Bad Guy").status, "active", "40 days after the add, 20 after the vote")
  dbA = a:logout()
  w:jump(11 * DAY)
  a = w:client("Måns", { db = dbA })
  eq(a:player("Bad Guy").status, "expired")
end)

test("votes: three clients that voted apart converge, a late joiner included", function()
  local w, a, b, c = trio()
  for i = 1, 6 do a:slash("add Target " .. i .. ": x") end
  w:advance(15)
  local dbC = c:logout()
  b:slash("vote Target 1")
  b:slash("vote Target 2")
  a:slash("unvote Target 3")
  w:advance(10)
  -- c votes while cut off, then comes back.
  local off = w:client("Tre", { db = dbC, guild = false })
  off.ns.store = dbC.lists["Homeguild"]
  off.ns.List.Vote("Target 1", true)
  off.ns.List.Vote("Target 4", true)
  off:logout()
  c = w:client("Tre", { db = dbC })
  local late = w:client("Sent Sven")
  w:advance(150)
  ok(H.same(w), "hashes equal")
  for _, x in ipairs({ a, b, c, late }) do
    eq(heat(x, "Target 1"), 3, x.name)
    eq(heat(x, "Target 2"), 2, x.name)
    eq(heat(x, "Target 3"), 0, x.name)
    eq(heat(x, "Target 4"), 2, x.name)
  end
  eq(a.ns.Comm.stats.dropped, 0, "votes relayed inside a sync are taken")
  H.noErrors(w)
end)

-- ---- kills ----
local function fight(c, name, opts)
  opts = opts or {}
  c.combat = true
  c:see("target", { name = name, guild = opts.guild })
  c:fire("UNIT_SPELLCAST_SUCCEEDED", "player")
end
local function kills(c, member, victim)
  local m = c.ns.store.kills[c.ns.Data.Key(member)]
  local v = m and m.victims[c.ns.Data.Key(victim)]
  return v and v.count or 0
end

test("kills: your killing blow on a listed player counts, and the guild hears it", function()
  local w, a, b = trio()
  fight(a, "Bad Guy", { guild = "Some Guild" })
  local guid = a.units.target.guid
  a:fire("PARTY_KILL", a.guid, guid)
  eq(kills(a, "Måns", "Bad Guy"), 1)
  w:advance(5)
  eq(kills(b, "Måns", "Bad Guy"), 1)
  ok(b:said("Måns killed Bad Guy <Some Guild> %(Marked%) in Stranglethorn Vale"), "chat line")
  eq(b.ns.List.sightings[1].kind, "kill")
  eq(b.ns.store.kills["måns"].total, 1)
  ok(a.ns.Kills.log[1]:find("counted %(your killing blow%)"))
  -- Somebody else's kill, or a kill of someone not listed, is not yours.
  a:see("nameplate1", { name = "Nice Person" })
  a:fire("PARTY_KILL", a.guid, a.units.nameplate1.guid)
  a:fire("PARTY_KILL", "Player-1-Stranger", guid)
  a:fire("PARTY_KILL", a.guid, "Creature-0-1-2-3")
  eq(a.ns.store.kills["måns"].total, 1)
  H.noErrors(w)
end)

test("kills: one per victim per 60 s, and again after they are back", function()
  local w, a = trio()
  fight(a, "Bad Guy")
  local guid = a.units.target.guid
  a:fire("PARTY_KILL", a.guid, guid)
  a:fire("PARTY_KILL", a.guid, guid)
  w:advance(30)
  a:fire("PARTY_KILL", a.guid, guid)
  eq(kills(a, "Måns", "Bad Guy"), 1)
  ok(a.ns.Kills.log[1]:find("already counted 30 s ago"), a.ns.Kills.log[1])
  w:advance(31)
  a:fire("PARTY_KILL", a.guid, guid)
  eq(kills(a, "Måns", "Bad Guy"), 2)
end)

test("kills: a listed enemy dying as your target while you fight them counts once", function()
  local w, a = trio()
  fight(a, "Bad Guy")
  w:advance(3)
  a.units.target.dead = true
  a:fire("UNIT_HEALTH", "target")
  eq(kills(a, "Måns", "Bad Guy"), 1)
  ok(a.ns.Kills.log[1]:find("counted %(seen dead%)"))
  -- Looking at the corpse again a minute later is not another kill.
  w:advance(70)
  a:fire("UNIT_HEALTH", "target")
  a:see("target", a.units.target)
  eq(kills(a, "Måns", "Bad Guy"), 1)
  ok(a.ns.Kills.log[1]:find("not counted"), a.ns.Kills.log[1])
  -- They come back, you fight again: a second kill.
  a.units.target.dead = false
  fight(a, "Bad Guy")
  a.units.target.dead = true
  a:fire("UNIT_HEALTH", "target")
  eq(kills(a, "Måns", "Bad Guy"), 2)
  -- Dead without you having fought them: not yours.
  a:slash("add Other One: x")
  a.combat = false
  a:see("target", { name = "Other One" })
  w:advance(20)
  a.units.target.dead = true
  a:fire("UNIT_HEALTH", "target")
  eq(kills(a, "Måns", "Other One"), 0)
  ok(a.ns.Kills.log[1]:find("you were not fighting them"), a.ns.Kills.log[1])
  H.noErrors(w)
end)

test("kills: your group's killing blow counts only when you fought them too", function()
  local w, a = trio()
  a.units.party1 = { guid = "Player-1-Friend", name = "Friend", player = true, enemy = false }
  a:see("nameplate1", { name = "Bad Guy" })
  a:fire("PARTY_KILL", "Player-1-Friend", a.units.nameplate1.guid)
  eq(kills(a, "Måns", "Bad Guy"), 0)
  fight(a, "Bad Guy")
  a:fire("PARTY_KILL", "Player-1-Friend", a.units.target.guid)
  eq(kills(a, "Måns", "Bad Guy"), 1)
end)

test("kills: the honor line names the victim; members of a listed guild count", function()
  local w, a, b = trio()
  a:slash("guild Evil Inc")
  a:fire("CHAT_MSG_COMBAT_HONOR_GAIN", "Bad Guy dies, honorable kill Rank: Scout (Estimated Honor Points: 12)")
  eq(kills(a, "Måns", "Bad Guy"), 1)
  a.env.COMBATLOG_HONORGAIN = "%s dies, honorable kill Rank: %s (Estimated Honor Points: %d)"
  eq(a.ns.Kills.HonorName("Some Member dies, honorable kill Rank: Scout (Estimated Honor Points: 12)"), "Some Member")
  a:see("nameplate2", { name = "Some Member", guild = "Evil Inc" })
  a:fire("CHAT_MSG_COMBAT_HONOR_GAIN", "Some Member dies, honorable kill Rank: Scout (Estimated Honor Points: 12)")
  eq(kills(a, "Måns", "Some Member"), 1)
  a:fire("CHAT_MSG_COMBAT_HONOR_GAIN", "Nice Person dies, honorable kill Rank: Scout (Estimated Honor Points: 12)")
  eq(a.ns.store.kills["måns"].total, 2)
  w:advance(5)
  eq(b.ns.store.kills["måns"].victims["some member"].guild, "Evil Inc")
end)

test("kills: never in an instance or battleground, never in a duel", function()
  local w, a = trio()
  fight(a, "Bad Guy")
  local guid = a.units.target.guid
  a.instance = "pvp"
  a:fire("PARTY_KILL", a.guid, guid)
  a:fire("CHAT_MSG_COMBAT_HONOR_GAIN", "Bad Guy dies, honorable kill Rank: Scout (Estimated Honor Points: 12)")
  a.units.target.dead = true
  a:fire("UNIT_HEALTH", "target")
  eq(kills(a, "Måns", "Bad Guy"), 0)
  ok(a.ns.Kills.log[1]:find("in an instance"), a.ns.Kills.log[1])
  a.instance = false
  a.units.target.dead = false
  a:fire("DUEL_REQUESTED", "Bad-Guy")
  fight(a, "Bad Guy")
  a:fire("PARTY_KILL", a.guid, guid)
  eq(kills(a, "Måns", "Bad Guy"), 0)
  ok(a.ns.Kills.log[1]:find("a duel"), a.ns.Kills.log[1])
  a:slash("debug")
  ok(a:said("debug kill: .*not counted %(your killing blow%): a duel"))
end)

test("kills: a counter sent for another member is dropped; counters merge by the highest", function()
  local w, a, b, c = trio()
  local at = a.ns.Data.B36(w.clock)
  w:inject("Homeguild", "Olga Stark", ("1^K^Tre^Bad Guy^50^%s^Zone^"):format(at))
  w:advance(5)
  eq(kills(a, "Tre", "Bad Guy"), 0, "forged for Tre")
  w:inject("Homeguild", "Olga Stark", ("1^K^Olga Stark^Bad Guy^3^%s^Zone^"):format(at))
  w:advance(5)
  eq(kills(a, "Olga Stark", "Bad Guy"), 3)
  -- A lower count never lowers it; a higher one raises it.
  w:inject("Homeguild", "Olga Stark", ("1^K^Olga Stark^Bad Guy^1^%s^Zone^"):format(at))
  w:advance(5)
  eq(kills(a, "Olga Stark", "Bad Guy"), 3)
  w:inject("Homeguild", "Olga Stark", ("1^K^Olga Stark^Bad Guy^4^%s^Zone^"):format(at))
  w:advance(5)
  eq(kills(a, "Olga Stark", "Bad Guy"), 4)
  eq(a.ns.store.kills["olga stark"].total, 4)
  -- Counters outlive the entry and reach a late joiner.
  a:slash("remove Bad Guy")
  w:advance(5)
  local late = w:client("Sent Sven")
  w:advance(90)
  eq(kills(late, "Olga Stark", "Bad Guy"), 4)
  ok(H.same(w))
end)

test("kills: the leaderboard is ordered by kills, then by the latest kill", function()
  local w, a, b, c = trio()
  a:slash("add Other One: x")
  w:advance(5)
  local function kill(x, name)
    fight(x, name)
    x:fire("PARTY_KILL", x.guid, x.units.target.guid)
    w:advance(61)
  end
  kill(a, "Bad Guy")
  kill(b, "Bad Guy")
  kill(b, "Other One")
  kill(c, "Other One")
  kill(b, "Bad Guy")
  w:advance(10)
  for _, x in ipairs({ a, b, c }) do
    local board = x.ns.Data.Leaderboard(x.ns.store)
    eq(#board, 3, x.name)
    eq(board[1].name, "Olga Stark")
    eq(board[1].total, 3)
    eq(board[1].victims, 2)
    eq(board[1].lastVictim, "Bad Guy")
    eq(board[2].name, "Tre", "same count as Måns, killed later")
    eq(board[3].name, "Måns")
  end
  local killers, total = a.ns.Data.KillersOf(a.ns.store, "bad guy")
  eq(total, 3)
  eq(killers[1].name, "Olga Stark")
  eq(killers[1].count, 2)
  local rows = a.ns.UI.Rows("kills")
  eq(rows[1].cells[2], "Olga Stark")
  eq(rows[1].cells[3], "3")
  eq(a.ns.UI.Rows("players")[1].cells[5], "3", "the entry's row shows how often the guild killed them")
  -- Each saw the targets at times the others were not told of; a sync evens that out.
  a:slash("sync")
  w:advance(90)
  ok(H.same(w))
  H.noErrors(w)
end)
