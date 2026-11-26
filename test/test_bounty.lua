-- Bounties: a member's pledge of gold on a listed player. Who set it and how much, synced;
-- nothing else (no claims, no payments).
local H = require("harness")
local test, eq, ok = H.test, H.eq, H.ok
local DAY = 86400

local function trio()
  local w = H.world()
  local a, b, c = w:client("Måns"), w:client("Olga Stark"), w:client("Tre")
  w:advance(60)
  a:slash("add Bad Guy: ganked me")
  w:advance(5)
  return w, a, b, c
end
local function total(c, name) return (c.ns.Data.Bounty(c:player(name))) end
local function text(c, name) return c.ns.Data.BountyText(c:player(name)) end
local function sameBounty(w)
  local first
  for _, c in ipairs(w.clients) do
    if c.online and c.ns.Data.BountyHashes then
      local h = c.ns.Data.BountyHashes(c.ns.store)
      first = first or h
      if h ~= first then return false end
    end
  end
  return true
end

test("bounty: a pledge is one message and reaches every member", function()
  local w, a, b, c = trio()
  local before = #w.log
  a:slash("bounty Bad Guy 25")
  ok(a:said("your bounty on Bad Guy is 25g"), a.printed[#a.printed])
  w:advance(5)
  eq(#w.log - before, 1, "one message (Måns added the entry, so his vote is there)")
  ok(w.log[#w.log].text:find("^1%^O%^Bad Guy%^Måns%^%w+%^25$"), w.log[#w.log].text)
  for _, x in ipairs({ a, b, c }) do
    eq(total(x, "Bad Guy"), 25, x.name)
    eq(text(x, "Bad Guy"), "Bounty 25g: Måns 25g")
  end
  ok(b:said("Måns put a bounty of 25g on Bad Guy"), "the others are told")
  ok(H.same(w) and sameBounty(w))
  ok(w.maxLen <= 240)
  H.noErrors(w)
end)

test("bounty: several members' pledges add up; raise, lower and withdraw", function()
  local w, a, b, c = trio()
  a:slash("bounty Bad Guy 25")
  w:advance(5)
  b:slash("bounty Bad Guy: 15g")
  ok(b:said("your bounty on Bad Guy is 15g %(40g with the others'%); your vote is added"), b.printed[#b.printed])
  w:advance(5)
  for _, x in ipairs({ a, b, c }) do
    eq(total(x, "Bad Guy"), 40, x.name)
    eq(text(x, "Bad Guy"), "Bounty 40g: Måns 25g, Olga Stark 15g")
  end
  eq(c.ns.Data.Heat(c:player("Bad Guy")), 2, "a pledge brings the pledger's vote")
  -- Raise.
  b:slash("bounty Bad Guy 60")
  w:advance(5)
  eq(text(c, "Bad Guy"), "Bounty 85g: Olga Stark 60g, Måns 25g")
  ok(c:said("Olga Stark changed a bounty to 60g on Bad Guy %(85g in all%)"))
  -- Lower.
  b:slash("bounty Bad Guy 5")
  w:advance(5)
  eq(total(a, "Bad Guy"), 30)
  -- The same amount again sends nothing.
  local before = #w.log
  b:slash("bounty Bad Guy 5")
  w:advance(5)
  eq(#w.log - before, 0)
  -- Withdraw: a marker stays, the total drops everywhere.
  a:slash("bounty Bad Guy 0")
  ok(a:said("your bounty on Bad Guy is withdrawn %(5g left from others%)"))
  w:advance(5)
  for _, x in ipairs({ a, b, c }) do eq(text(x, "Bad Guy"), "Bounty 5g: Olga Stark 5g", x.name) end
  eq(c:player("Bad Guy").bounties["måns"].gold, 0, "kept as a marker")
  eq(c.ns.Data.Heat(c:player("Bad Guy")), 2, "the vote is its own thing")
  b:slash("bounty Bad Guy 0")
  w:advance(5)
  eq(text(c, "Bad Guy"), nil)
  a:slash("bounty Bad Guy 0")
  ok(a:said("you have no bounty on Bad Guy"))
  ok(H.same(w) and sameBounty(w))
  H.noErrors(w)
end)

test("bounty: bounds, and only on a listed player", function()
  local w, a = trio()
  a:slash("bounty Nobody Here 10")
  ok(a:said("'Nobody Here' is not on the list"))
  a:slash("guild Evil Inc")
  a:slash("bounty Evil Inc 10")
  ok(a:said("'Evil Inc' is not on the list"), "not on guild entries")
  local before = #w.log
  a:slash("bounty Bad Guy 10000")
  ok(a:said("a bounty is 1 to 9999 gold"))
  eq(total(a, "Bad Guy"), 0)
  a:slash("bounty Bad Guy 9999")
  eq(total(a, "Bad Guy"), 9999)
  a:slash("bounty Bad Guy")
  ok(a:said("Bad Guy: Bounty 9999g: Måns 9999g"))
  a:slash("bounties")
  ok(a:said("1 bounty:"))
  local D = a.ns.Data
  for _, bad in ipairs({ "1^O^Bad Guy^Tre^" .. D.B36(w.clock) .. "^10000", "1^O^Bad Guy^Tre^" .. D.B36(w.clock) .. "^-5",
    "1^O^Bad Guy^Tre^" .. D.B36(w.clock) .. "^2.5", "1^O^Bad Guy^Tre^" .. D.B36(w.clock) .. "^", "1^O^^Tre^1^5", "1^O^Bad Guy^^1^5" }) do
    eq(D.Decode(D.Split(bad)), nil, bad)
  end
  H.noErrors(w)
end)

test("bounty: a pledge sent for someone else is dropped", function()
  local w, a, b, c = trio()
  local at = a.ns.Data.B36(w.clock)
  -- Tre's client claims a pledge by Olga.
  w:inject("Homeguild", "Tre", "1^O^Bad Guy^Olga Stark^" .. at .. "^500")
  w:advance(3)
  for _, x in ipairs({ a, b }) do eq(total(x, "Bad Guy"), 0, x.name) end
  ok(a.ns.Comm.stats.dropped >= 1)
  -- From its owner it is taken; a stranger to the guild is not heard at all.
  w:inject("Homeguild", "Olga Stark", "1^O^Bad Guy^Olga Stark^" .. at .. "^7")
  w:inject("Homeguild", "Some Stranger", "1^O^Bad Guy^Some Stranger^" .. at .. "^900")
  w:advance(3)
  eq(total(a, "Bad Guy"), 7)
  eq(total(c, "Bad Guy"), 7)
  H.noErrors(w)
end)

test("bounty: two changes of one pledge converge whatever the order", function()
  local w = H.world()
  local a = w:client("Måns")
  local D = a.ns.Data
  local function fresh()
    local s = { players = {}, guilds = {}, kills = {} }
    D.AddPlayer(s, { name = "Bad Guy" }, "", "Måns", 1000)
    return s
  end
  local function item(at, gold) return D.Decode(D.Split(("1^O^Bad Guy^Tre^%s^%d"):format(D.B36(at), gold))) end
  local changes = { { 2000, 10 }, { 2000, 0 }, { 2000, 30 }, { 1500, 99 }, { 2500, 4 }, { 2500, 4 } }
  local x, y = fresh(), fresh()
  for i = 1, #changes do D.Merge(x, item(changes[i][1], changes[i][2]), 5000) end
  for i = #changes, 1, -1 do D.Merge(y, item(changes[i][1], changes[i][2]), 5000) end
  eq(x.players["bad guy"].bounties["tre"].gold, 4)
  eq(D.BountyHashes(x), D.BountyHashes(y))
  -- The same second: the withdrawal wins, then the larger amount.
  x, y = fresh(), fresh()
  D.Merge(x, item(2000, 10), 5000) D.Merge(x, item(2000, 0), 5000) D.Merge(x, item(2000, 30), 5000)
  D.Merge(y, item(2000, 30), 5000) D.Merge(y, item(2000, 0), 5000) D.Merge(y, item(2000, 10), 5000)
  eq(x.players["bad guy"].bounties["tre"].gold, 0)
  eq(y.players["bad guy"].bounties["tre"].gold, 0)
  -- A time in the future is clamped; a pledge for an entry not held is not taken.
  D.Merge(x, item(999999, 50), 5000)
  eq(x.players["bad guy"].bounties["tre"].at, 5000)
  local empty = { players = {}, guilds = {}, kills = {} }
  eq(D.Merge(empty, item(2000, 10), 5000), false)
  -- The list's own hash does not see pledges (that is what 0.1.0 works out).
  local p, q = fresh(), fresh()
  D.Merge(p, item(2000, 10), 5000)
  eq(D.Hashes(p), D.Hashes(q))
  ok(D.BountyHashes(p) ~= D.BountyHashes(q))
end)

test("bounty: a member who was offline catches up, pledges and withdrawals", function()
  local w, a, b, c = trio()
  local db = c:logout()
  a:slash("bounty Bad Guy 25")
  b:slash("bounty Bad Guy 15")
  b:slash("add Other One: also bad")
  b:slash("bounty Other One 3")
  w:advance(10)
  w:jump(DAY)
  c = w:client("Tre", { db = db })
  w:advance(120)
  eq(text(c, "Bad Guy"), "Bounty 40g: Måns 25g, Olga Stark 15g")
  eq(total(c, "Other One"), 3)
  ok(H.same(w) and sameBounty(w))
  -- Only pledges differ: the exchange carries pledges and no entries.
  db = c:logout()
  a:slash("bounty Bad Guy 0")
  w:advance(10)
  local from = #w.log
  c = w:client("Tre", { db = db })
  w:advance(120)
  eq(text(c, "Bad Guy"), "Bounty 15g: Olga Stark 15g")
  ok(w:count("^1%^O%^", from) >= 1, "a relayed pledge")
  eq(w:count("^1%^E%^", from), 0, "no entry was sent")
  ok(H.same(w) and sameBounty(w))
  -- Everything equal: a hello gets no answer.
  from = #w.log
  w:advance(40)
  a:slash("sync")
  w:advance(60)
  eq(w:count("^1%^B%^", from), 0)
  ok(w.maxLen <= 240, "longest message " .. w.maxLen)
  H.noErrors(w)
end)

test("bounty: pledges go with a removed or expired entry and come back with it", function()
  local w, a, b, c = trio()
  a:slash("bounty Bad Guy 25")
  b:slash("bounty Bad Guy 15")
  w:advance(5)
  c:slash("remove Bad Guy")
  w:advance(5)
  for _, x in ipairs({ a, b, c }) do eq(x.ns.Data.FindPlayer(x.ns.store, "Bad Guy"), nil, x.name) end
  a:slash("bounties")
  ok(a:said("no bounties"))
  a:slash("bounty Bad Guy 30")
  ok(a:said("'Bad Guy' is not on the list"), "no pledge on a removed entry")
  b:slash("restore Bad Guy")
  w:advance(5)
  for _, x in ipairs({ a, b, c }) do eq(text(x, "Bad Guy"), "Bounty 40g: Måns 25g, Olga Stark 15g", x.name) end
  -- Expiry: 30 days unseen. A pledge does not keep an entry alive by itself.
  w:jump(31 * DAY)
  for _, x in ipairs({ a, b, c }) do x.ns.Data.Sweep(x.ns.store, x.ns.Now()) end
  eq(a:player("Bad Guy").status, "expired")
  eq(#a.ns.UI.Rows("players"), 0)
  a:slash("restore Bad Guy")
  w:advance(5)
  eq(text(c, "Bad Guy"), "Bounty 40g: Måns 25g, Olga Stark 15g")
  ok(H.same(w) and sameBounty(w))
  H.noErrors(w)
end)

test("bounty: shown on the row, in the details, the tooltip, the alert and the kill line", function()
  local w, a, b, c = trio()
  a:slash("bounty Bad Guy 25")
  b:slash("bounty Bad Guy 15")
  a:slash("add Poor One")
  w:advance(5)
  local UI = c.ns.UI
  eq(UI.Columns("players")[5][1], "Bounty")
  UI.sort = "bounty"
  local rows = UI.Rows("players")
  ok(rows[1].cells[1]:find("Bad Guy") and rows[1].cells[5]:find("40g"), rows[1].cells[5])
  eq(rows[2].cells[5], "")
  local lines, buttons = UI.Detail(rows[1])
  ok(table.concat(lines, "\n"):find("Bounty 40g: Måns 25g, Olga Stark 15g", 1, true))
  eq(buttons[4][1], "Bounty...")
  local info = { name = "Bad Guy", guid = "", class = "ROGUE", level = 30, guild = "" }
  local tip = c.ns.Alert.TooltipLines(info)
  ok(tip[1][1]:find("^Kill on sight %(Marked, 2 votes%) \194\183 bounty 40g: ganked me"), tip[1][1])
  eq(tip[2][1], "Bounty 40g: Måns 25g, Olga Stark 15g")
  c:see("target", { name = "Bad Guy" })
  ok(c.ns.Alert.last:find("^KoS %(Marked, 2 votes, bounty 40g%): Bad Guy"), c.ns.Alert.last)
  -- Without a bounty the lines are as they were.
  ok(c.ns.Alert.TooltipLines({ name = "Poor One", guid = "", class = "", level = 0, guild = "" })[1][1]:find("^Kill on sight %(Marked, 1 vote%) %(by"))
  -- A kill is said with the bounty; nothing is recorded about it.
  c.combat = true
  c:fire("UNIT_SPELLCAST_SUCCEEDED", "player")
  c:fire("PARTY_KILL", c.guid, c.units.target.guid)
  ok(c:said("Tre killed Bad Guy %(Marked%) in Stranglethorn Vale: bounty 40g set by Måns, Olga Stark%."), c.printed[#c.printed])
  w:advance(5)
  ok(a:said("Tre killed Bad Guy.-: bounty 40g set by Måns, Olga Stark%."))
  eq(total(a, "Bad Guy"), 40, "a kill changes no pledge")
  H.noErrors(w)
end)

test("bounty: the dialog sets, changes and withdraws; an add can carry one", function()
  local w, a, b = trio()
  local Dialog = a.ns.Dialog
  eq(Dialog.Gold(""), 0)
  eq(Dialog.Gold("25"), 25)
  eq(Dialog.Gold(" 25g "), 25)
  eq(Dialog.Gold("12345"), nil)
  eq(Dialog.Gold("2.5"), nil)
  eq(Dialog.Gold("abc"), nil)
  -- An add with gold in the box: added and pledged.
  local m = Dialog.Model({ mode = "add", name = "New Foe" })
  local good, said = Dialog.Submit(m, "New Foe", "camps the bridge", "p", "12")
  ok(good and said:find("New Foe added") and said:find("Your bounty on New Foe is 12g"), said)
  local _, refused = Dialog.Submit(m, "Other Foe", "", "p", "lots")
  ok(refused:find("whole gold only"))
  eq(a:player("Other Foe"), nil)
  w:advance(5)
  eq(total(b, "New Foe"), 12)
  -- The bounty mode: opened from the details, filled in with this member's pledge.
  a.ns.Dialog.Open({ mode = "bounty", kind = "p", name = "New Foe" })
  local frame = a.named.PilsnerPatrolDialog
  ok(frame:IsShown())
  eq(frame.gold:GetText(), "12")
  ok(not frame.note:IsShown() and frame.gold:IsShown())
  frame.gold:SetText("40")
  frame.ok.scripts.OnClick(frame.ok)
  ok(not frame:IsShown())
  eq(total(a, "New Foe"), 40)
  a.ns.Dialog.Open({ mode = "bounty", kind = "p", name = "New Foe" })
  frame.gold:SetText("")
  frame.ok.scripts.OnClick(frame.ok)
  eq(total(a, "New Foe"), 0, "an empty box withdraws")
  -- An add without gold leaves pledges alone, and the gold box is not offered for a guild.
  a:slash("bounty Bad Guy 9")
  good = Dialog.Submit(Dialog.Model({ mode = "add", name = "Bad Guy" }), "Bad Guy", "", "p", "")
  eq(total(a, "Bad Guy"), 9)
  a.ns.Dialog.Open({ mode = "add", kind = "g", name = "Evil Inc" })
  ok(not frame.gold:IsShown())
  w:advance(5)
  ok(H.same(w) and sameBounty(w))
  H.noErrors(w)
end)

-- ---- mixed versions: a real 0.1.0 client (test/v0.1.0 is the released code) ----
local OLD = "test/v0.1.0"

test("mixed versions: a 0.1.0 client ignores pledges, the list still converges, no errors", function()
  local w = H.world()
  local a, b = w:client("Måns"), w:client("Olga Stark")
  local old = w:client("Gammal", { dir = OLD })
  eq(old.ns.VERSION, "0.1.0")
  eq(a.ns.VERSION, "0.2.0")
  w:advance(60)
  a:slash("add Bad Guy: ganked me")
  old:slash("add Old Foe: from the old client")
  w:advance(5)
  ok(old:player("Bad Guy") and a:player("Old Foe") and b:player("Old Foe"), "entries go both ways")
  local received = old.ns.Comm.stats.received
  a:slash("bounty Bad Guy 25")
  b:slash("bounty Old Foe 5")
  w:advance(5)
  ok(old.ns.Comm.stats.received >= received + 2, "it heard them")
  eq(old.ns.Comm.stats.dropped, 0, "and neither counted them as bad nor against the sender")
  eq(old:player("Bad Guy").bounties, nil, "nothing stored")
  eq(total(b, "Bad Guy"), 25)
  -- b's pledge brought b's vote: a plain vote, which 0.1.0 knows.
  eq(old.ns.Data.Heat(old:player("Old Foe")), 2)
  -- The list hash is the same on all three although two of them hold pledges.
  ok(H.same(w), "one list hash across versions")
  -- So a hello, from either side, starts no exchange.
  local from = #w.log
  w:advance(40)
  old:slash("sync")
  w:advance(40)
  a:slash("sync")
  w:advance(60)
  eq(w:count("^1%^B%^", from), 0, "no bucket answer")
  eq(w:count("^1%^[EGVKO]%^", from), 0, "nothing resent")
  ok(old:said("a newer version %(0.2.0%) is in use in your guild"))
  H.noErrors(w)
end)

test("mixed versions: catching up after being offline, old and new clients together", function()
  local w = H.world()
  local a, b = w:client("Måns"), w:client("Olga Stark")
  local old = w:client("Gammal", { dir = OLD })
  w:advance(60)
  a:slash("add Bad Guy: ganked me")
  w:advance(5)
  local dbOld, dbB = old:logout(), b:logout()
  -- While they are away: entries, a removal, pledges.
  for i = 1, 6 do a:slash("add Foe " .. i .. ": note " .. i) end
  a:slash("bounty Bad Guy 25")
  a:slash("bounty Foe 3 10")
  w:advance(20)
  w:jump(DAY)
  old = w:client("Gammal", { db = dbOld, dir = OLD })
  w:advance(120)
  ok(old:player("Foe 6"), "the old client caught up on the list through the bucket exchange")
  ok(H.same(w))
  -- The old client changes things while holding no pledges; then a new client logs in.
  old:slash("note Bad Guy: still at it")
  old:slash("remove Foe 2")
  w:advance(5)
  b = w:client("Olga Stark", { db = dbB })
  w:advance(180)
  ok(H.same(w), "one list on all three")
  eq(b:player("Bad Guy").note, "still at it")
  eq(b:player("Foe 2").status, "removed")
  eq(total(b, "Bad Guy"), 25, "the new client got the pledges from the other new client")
  eq(total(b, "Foe 3"), 10)
  ok(sameBounty(w), "the 0.2.0 clients agree on the pledges")
  eq(old:player("Foe 3").bounties, nil)
  -- An old client's bucket answer carries no pledge hashes; a new client still answers
  -- for the pledges. Settled now: nothing more is exchanged.
  local from = #w.log
  w:advance(40)
  b:slash("sync")
  w:advance(60)
  eq(w:count("^1%^B%^", from), 0)
  ok(w.maxLen <= 240, "longest message " .. w.maxLen)
  H.noErrors(w)
end)

test("mixed versions: the hello, bucket and differ messages keep the 0.1.0 fields in place", function()
  local w = H.world()
  local a, b = w:client("Måns"), w:client("Olga Stark")
  w:advance(60)
  a:slash("add Bad Guy")
  w:advance(5)
  local db = b:logout()
  a:slash("bounty Bad Guy 25")
  w:advance(5)
  local from = #w.log
  b = w:client("Olga Stark", { db = db })
  w:advance(120)
  local D = a.ns.Data
  local hello, buckets, differ
  for i = from + 1, #w.log do
    local f = D.Split(w.log[i].text)
    if f[2] == "H" and w.log[i].from == "Olga Stark" then hello = f end
    if f[2] == "B" then buckets = f end
    if f[2] == "D" then differ = f end
  end
  ok(hello and buckets and differ, "a pledge-only difference runs the exchange")
  eq(hello[3], "0.2.0")
  eq(#hello[5], 8, "the list hash where 0.1.0 reads it")
  eq(hello[6], "l", "the login flag where 0.1.0 reads it")
  eq(#hello[7], 8, "the pledge hash after them")
  eq(#buckets[5], 32 * 5, "32 list buckets where 0.1.0 reads them")
  eq(#buckets[6], 8 * 5, "8 pledge buckets after them")
  eq(differ[4], "", "no list bucket differs")
  eq(#differ[5], 1, "one pledge bucket does")
  eq(total(b, "Bad Guy"), 25)
  H.noErrors(w)
end)
