-- Detection, alerts, the tooltip, sightings and last seen.
local H = require("harness")
local test, eq, ok = H.test, H.eq, H.ok

local function pair()
  local w = H.world()
  local a, b = w:client("Måns"), w:client("Olga Stark")
  w:advance(60)
  a:slash("add Bad Guy: ganked me")
  a:slash("guild Evil Inc: all of them")
  w:advance(5)
  return w, a, b
end

test("detect: a listed player on a nameplate, as target or under the mouse raises one alert per 60 s", function()
  local w, a = pair()
  a:see("nameplate3", { name = "Bad Guy", guild = "Some Guild" })
  eq(#a.notices, 1)
  eq(a.notices[1], "KoS (Marked, 1 vote): Bad Guy <Some Guild>: ganked me (added by Måns)")
  eq(a.sounds[1], 8959)
  a:see("target", { name = "Bad Guy" })
  a:see("mouseover", { name = "Bad Guy" })
  w:advance(30)
  a:see("nameplate5", { name = "Bad Guy" })
  eq(#a.notices, 1, "still within the minute")
  w:advance(31)
  a:see("target", { name = "Bad Guy" })
  eq(#a.notices, 2, "after a minute again")
  -- Somebody not on the list, a friendly player and a creature raise nothing.
  a:see("nameplate1", { name = "Nice Person" })
  a:see("nameplate2", { name = "Bad Guy Too", enemy = false })
  a:see("nameplate4", { name = "Bad Guy", player = false })
  eq(#a.notices, 2)
  H.noErrors(w)
end)

test("detect: names with spaces match whole; a listed guild matches its members", function()
  local w, a = pair()
  a:see("nameplate1", { name = "Bad", guild = "" })
  a:see("nameplate2", { name = "Bad Guyson" })
  eq(#a.notices, 0, "'Bad' and 'Bad Guyson' are other people")
  a:see("nameplate3", { name = "Some Member", guild = "Evil Inc" })
  eq(a.notices[1], "KoS guild: Some Member <Evil Inc>: all of them (added by Måns)")
  a:see("nameplate4", { name = "Other Member", guild = "Evil Inc" })
  eq(#a.notices, 2, "each member has their own minute")
  -- Renamed, but the same character: the GUID still matches.
  a:see("target", { name = "Bad Guy", guid = "Player-1-AAAA" })
  w:advance(61)
  a:see("target", { name = "New Name", guid = "Player-1-AAAA" })
  eq(#a.notices, 4)
end)

test("detect: nothing inside an instance or battleground, and secret values are left alone", function()
  local w, a = pair()
  for _, kind in ipairs({ "party", "raid", "pvp", "arena" }) do
    a.instance = kind
    a:see("nameplate1", { name = "Bad Guy" })
    a:see("target", { name = "Bad Guy" })
  end
  eq(#a.notices, 0)
  eq(a:player("Bad Guy").seenAt, 0)
  a.instance = false
  a:see("target", { name = "Bad Guy", secret = true })
  eq(#a.notices, 0, "a secret identity is not read")
  a.env.IsInInstance = function() error("blocked") end
  a:see("target", { name = "Bad Guy" })
  eq(#a.notices, 0, "an unreadable answer counts as inside")
  H.noErrors(w)
end)

test("detect: a duel opponent is not an enemy sighting", function()
  local w, a = pair()
  a:fire("DUEL_REQUESTED", "Bad-Guy") -- the client joins the two names with a hyphen here
  a:see("target", { name = "Bad Guy" })
  eq(#a.notices, 0)
  a:fire("DUEL_FINISHED")
  w:advance(6)
  a:see("target", { name = "Bad Guy" })
  eq(#a.notices, 1, "after the duel they are an enemy again")
  -- A duel you started yourself.
  w:advance(61)
  a:unit("target", { name = "Bad Guy" })
  a.env.StartDuel("target")
  a:see("mouseover", { name = "Bad Guy" })
  eq(#a.notices, 1)
end)

test("detect: with enemy nameplates off it says so once, and changes nothing", function()
  local w = H.world()
  local a = w:client("Måns")
  a.cvars.nameplateShowEnemies = false
  w:advance(60)
  local n = 0
  for _, line in ipairs(a.printed) do
    if line:find("enemy nameplates are off") then n = n + 1 end
  end
  eq(n, 1)
  eq(a.cvars.nameplateShowEnemies, false)
  local b = w:client("Olga Stark")
  w:advance(60)
  eq(b:said("nameplates are off"), nil)
end)

test("detect: strong tiers get a second sound and their name in the alert", function()
  local w, a = pair()
  local e = a:player("Bad Guy")
  for i = 1, 11 do e.votes["voter " .. i] = { name = "Voter " .. i, at = 1, on = true } end
  a:see("target", { name = "Bad Guy" })
  eq(a.notices[1], "KoS (Hunted, 12 votes): Bad Guy: ganked me (added by Måns)")
  eq(#a.sounds, 2)
  eq(a.sounds[2], 12889)
  -- Sound off: no sound, the alert still shows.
  a:slash("sound off")
  w:advance(61)
  a:see("target", { name = "Bad Guy" })
  eq(#a.sounds, 2)
  eq(#a.notices, 2)
  -- Without the raid warning frame it falls back.
  a.env.RaidNotice_AddMessage = nil
  local errors = {}
  a.env.UIErrorsFrame = { AddMessage = function(_, text) errors[#errors + 1] = text end }
  w:advance(61)
  a:see("target", { name = "Bad Guy" })
  eq(#errors, 1)
  H.noErrors(w)
end)

test("tooltip: a listed player and a member of a listed guild", function()
  local w, a = pair()
  a:see("mouseover", { name = "Bad Guy", guild = "Some Guild" })
  w:advance(120)
  a.sub = "Booty Bay"
  a.env.GameTooltip.lines = {}
  a.tooltipHook(a.env.GameTooltip, {})
  eq(a.env.GameTooltip.lines[1], "Kill on sight (Marked, 1 vote): ganked me (by Måns)")
  eq(a.env.GameTooltip.lines[2], "Last seen: Stranglethorn Vale, 2 min ago, by Måns")
  a.env.GameTooltip.lines = {}
  a:unit("mouseover", { name = "Some Member", guild = "Evil Inc" })
  a.tooltipHook(a.env.GameTooltip, {})
  eq(a.env.GameTooltip.lines[1], "KoS guild: all of them (by Måns)")
  a.env.GameTooltip.lines = {}
  a:unit("mouseover", { name = "Nice Person" })
  a.tooltipHook(a.env.GameTooltip, {})
  eq(#a.env.GameTooltip.lines, 0)
  a.instance = "party"
  a:unit("mouseover", { name = "Bad Guy" })
  a.tooltipHook(a.env.GameTooltip, {})
  eq(#a.env.GameTooltip.lines, 0, "nothing in an instance")
  H.noErrors(w)
end)

test("sightings: the guild is told, at most once per player per two minutes whoever saw them", function()
  local w, a, b = pair()
  local c = w:client("Tre")
  w:advance(60)
  a.sub = "Booty Bay"
  local before = #w.log
  a:see("nameplate1", { name = "Bad Guy", guild = "Some Guild", class = "ROGUE", level = 42 })
  w:advance(3)
  eq(w:count("^1%^S%^", before), 1)
  ok(b:said("Bad Guy <Some Guild> spotted in Booty Bay, Stranglethorn Vale by Måns, just now"), "members see the line")
  eq(b.ns.List.sightings[1].name, "Bad Guy")
  local e = b:player("Bad Guy")
  eq(e.seenSub, "Booty Bay")
  eq(e.seenBy, "Måns")
  eq(e.class, "ROGUE")
  eq(e.level, 42)
  eq(e.guild, "Some Guild")
  -- b sees him a minute later: alert for b, but no second message to the guild.
  w:advance(60)
  b:see("target", { name = "Bad Guy" })
  w:advance(3)
  eq(#b.notices, 1)
  eq(w:count("^1%^S%^", before), 1, "suppressed: a's sighting was heard in the window")
  ok(b:player("Bad Guy").seenBy == "Olga Stark", "b's own last seen is still updated")
  -- After the two minutes anyone may tell again.
  w:advance(61)
  c:see("target", { name = "Bad Guy" })
  w:advance(3)
  eq(w:count("^1%^S%^", before), 2)
  eq(a:player("Bad Guy").seenBy, "Tre")
  -- "spotted off" silences the chat line, not the list.
  a:slash("spotted off")
  w:advance(125)
  local lines = #a.printed
  b:see("target", { name = "Bad Guy" })
  w:advance(3)
  eq(#a.printed, lines)
  eq(a.ns.List.sightings[1].by, "Olga Stark")
  H.noErrors(w)
end)

test("sightings: only for what is on the list", function()
  local w, a, b = pair()
  local at = a.ns.Data.B36(w.clock)
  w:inject("Homeguild", "Olga Stark", ("1^S^Random Person^%s^Olga Stark^Zone^^ROGUE^10^^"):format(at))
  w:inject("Homeguild", "Olga Stark", ("1^S^Guild Member^%s^Olga Stark^Zone^^ROGUE^10^Evil Inc^"):format(at))
  w:advance(3)
  eq(#a.ns.List.sightings, 1)
  eq(a.ns.List.sightings[1].name, "Guild Member")
end)

test("last seen: the newest time wins across three clients and reaches a late joiner", function()
  local w, a, b = pair()
  local c = w:client("Tre")
  w:advance(60)
  a.zone, a.sub = "Duskwood", "Darkshire"
  a:see("target", { name = "Bad Guy" })
  w:advance(30)
  b.zone, b.sub = "Stranglethorn Vale", "Booty Bay"
  b:see("target", { name = "Bad Guy" }) -- not told (within two minutes), kept locally
  w:advance(5)
  eq(a:player("Bad Guy").seenSub, "Darkshire")
  eq(b:player("Bad Guy").seenSub, "Booty Bay")
  -- A note edit at the same moment as a sighting elsewhere: both survive everywhere.
  w:advance(120)
  c.zone, c.sub = "Westfall", "Sentinel Hill"
  c:see("target", { name = "Bad Guy" })
  a:slash("note Bad Guy: edited while he was seen")
  w:advance(10)
  for _, x in ipairs({ a, b, c }) do
    local e = x:player("Bad Guy")
    eq(e.seenSub, "Sentinel Hill", x.name)
    eq(e.seenBy, "Tre", x.name)
    eq(e.note, "edited while he was seen", x.name)
  end
  ok(H.same(w))
  -- Someone who was offline gets it through the list sync.
  local late = w:client("Sent Sven")
  w:advance(90)
  local e = late:player("Bad Guy")
  eq(e.seenSub, "Sentinel Hill")
  eq(e.seenZone, "Westfall")
  eq(e.seenBy, "Tre")
  ok(H.same(w))
  -- b's unsent, newer-than-a's sighting did not get lost either: a full sync carries it,
  -- and the newest of all still wins.
  eq(late.ns.List.LastSeen(e), "Sentinel Hill, Westfall, " .. late.ns.fmt.ago(w.clock - e.seenAt) .. ", by Tre")
  H.noErrors(w)
end)

test("last seen: /pp here lists who was seen in your zone in the last 30 minutes", function()
  local w, a, b = pair()
  a:slash("add Other One: x")
  a:slash("add Third One: x")
  w:advance(5)
  b.zone, b.sub = "Stranglethorn Vale", "Booty Bay"
  b:see("target", { name = "Bad Guy" })
  w:advance(200)
  b.zone, b.sub = "Duskwood", ""
  b:see("target", { name = "Other One" })
  w:advance(10)
  a.zone = "Stranglethorn Vale"
  local list = a.ns.List.Here()
  eq(#list, 1)
  eq(list[1].entry.name, "Bad Guy")
  a:slash("here")
  ok(a:said("Seen in Stranglethorn Vale: Bad Guy %(Booty Bay, 4 min ago%)"), a.printed[#a.printed])
  w:advance(31 * 60)
  eq(#a.ns.List.Here(), 0)
  a:slash("here")
  ok(a:said("Nobody on the list was seen in Stranglethorn Vale"))
  -- The Sightings view marks the ones in your zone.
  local rows = a.ns.UI.Rows("sightings")
  ok(rows[1].cells[2]:find("Other One") and not rows[1].near)
  ok(rows[2].cells[2]:find("Bad Guy") and rows[2].near, "newest first; the one in this zone is marked")
end)
