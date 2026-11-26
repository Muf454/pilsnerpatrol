-- The target box: listed players detected around you, and the secure buttons that target
-- them on a click. The harness refuses and records any change to a secure frame made in
-- combat (c.blocked) and any targeting the addon does by itself (c.selfTargets).
local H = require("harness")
local test, eq, ok = H.test, H.eq, H.ok

local function setup()
  local w = H.world()
  local a, b = w:client("Måns"), w:client("Olga Stark")
  w:advance(60)
  a:slash("add Bad Guy: ganked me")
  a:slash("add Hot One")
  a:slash("add Solo")
  a:slash("guild Evil Inc")
  w:advance(5)
  b:slash("vote Hot One")
  w:advance(5)
  return w, a, b
end
local function plain(s) return (s:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")) end
local function names(c)
  local out = {}
  for _, row in ipairs(c.ns.Box.Rows()) do out[#out + 1] = row.name .. ":" .. row.state end
  return table.concat(out, ", ")
end
local function button(c, i) return c.named["PilsnerPatrolBoxTarget" .. i] end
local function macro(c, i) return button(c, i).attrs.macrotext end
local function box(c) return c.named.PilsnerPatrolTargetBox end
local function clean(c)
  eq(#c.blocked, 0, "no secure change in combat")
  eq(#c.selfTargets, 0, "nothing targeted by itself")
end

test("box: the macro targets the exact name; unsafe names get none", function()
  local _, a = setup()
  local M = a.ns.Box.Macro
  eq(M("Bad Guy"), "/cleartarget\n/targetexact Bad Guy\n/targetexact [noexists] Bad-Guy")
  eq(M("Måns"), "/cleartarget\n/targetexact Måns")
  eq(M("O'Neil Mc Coy"), "/cleartarget\n/targetexact O'Neil Mc Coy\n/targetexact [noexists] O'Neil-Mc-Coy")
  for _, bad in ipairs({ "", "Bad;Guy", "[harm] Guy", "Bad\nGuy\n/quit", "Bad/Guy", "Bad|Guy", "#show", " Lead", "Trail ", "Two  Spaces", "Back\\slash", ("x"):rep(61) }) do
    eq(M(bad), nil, bad)
  end
  eq(M(nil), nil)
end)

test("box: rows appear when detected, newest first, at most five, and go after the timeout", function()
  local w, a = setup()
  w:advance(5)
  ok(not box(a) or not box(a):IsShown(), "hidden while empty")
  ok(button(a, 1) and not button(a, 1):IsShown(), "the buttons are made early, hidden")
  a:see("target", { name = "Bad Guy", class = "MAGE", level = 33 })
  ok(box(a):IsShown(), "shown when someone is detected")
  eq(names(a), "Bad Guy:ready")
  local row = a.ns.Box.Rows()[1]
  eq(plain(row.left), "Bad Guy")
  ok(row.left:find("|cffd8d8d8Bad Guy"), "the heat tier's colour (Marked)")
  eq(plain(row.right), "now")
  eq(button(a, 1).attrs.type, "macro")
  eq(macro(a, 1), "/cleartarget\n/targetexact Bad Guy\n/targetexact [noexists] Bad-Guy")
  ok(button(a, 1):IsShown() and not button(a, 2):IsShown())
  w:advance(10)
  a:see("mouseover", { name = "Hot One", level = 60 })
  a:see("mouseover", { name = "Guild Man", guild = "Evil Inc" })
  a:see("mouseover", { name = "Not Listed" })
  eq(names(a), "Guild Man:ready, Hot One:ready, Bad Guy:ready")
  local rows = a.ns.Box.Rows()
  eq(plain(rows[1].left), "Guild Man <Evil Inc>")
  ok(rows[2].left:find("|cffd8d8d8Hot One"), rows[2].left)
  ok(rows[1].left:find("|cff8b93a3Guild Man"), "a guild member: Listed")
  eq(plain(rows[3].right), "10s")
  eq(macro(a, 2), "/cleartarget\n/targetexact Hot One\n/targetexact [noexists] Hot-One")
  -- Seen again: the row stays where it is (newest first is by first detection) and its age resets.
  a:see("target", { name = "Bad Guy" })
  eq(names(a), "Guild Man:ready, Hot One:ready, Bad Guy:ready")
  eq(plain(a.ns.Box.Rows()[3].right), "now")
  -- More than five: the five newest.
  for i = 1, 4 do
    a:slash("add Extra " .. string.char(64 + i) .. ":")
    a:see("mouseover", { name = "Extra " .. string.char(64 + i) })
  end
  eq(#a.ns.Box.Rows(), 5)
  eq(a.ns.Box.Rows()[1].name, "Extra D")
  eq(a.ns.Box.Rows()[5].name, "Guild Man")
  -- The timeout: nobody seen again goes after Box.TIMEOUT seconds.
  eq(a.ns.Box.TIMEOUT, 60)
  w:advance(50)
  a:see("mouseover", { name = "Hot One" })
  w:advance(12)
  eq(names(a), "Hot One:ready")
  eq(macro(a, 1), "/cleartarget\n/targetexact Hot One\n/targetexact [noexists] Hot-One")
  ok(not button(a, 2):IsShown())
  eq(macro(a, 2), "")
  w:advance(60)
  eq(names(a), "")
  ok(not box(a):IsShown(), "hidden again when empty")
  ok(not button(a, 1):IsShown())
  clean(a)
  H.noErrors(w)
end)

test("box: a click targets that player, one click one target; nothing targets without a click", function()
  local w, a = setup()
  a.reachable["Bad Guy"] = true
  a:see("nameplate2", { name = "Bad Guy" })
  w:advance(30)
  eq(a.targeted, nil, "detected, not targeted")
  eq(#a.clicks, 0)
  clean(a)
  ok(a:click(button(a, 1)))
  eq(a.targeted, "Bad Guy")
  eq(#a.clicks, 1)
  -- If the client wants the two names joined, the second line finds them.
  a.reachable = { ["Hot-One"] = true }
  a:see("mouseover", { name = "Hot One" })
  ok(a:click(button(a, 1)))
  eq(a.targeted, "Hot-One")
  -- Not reachable: the target is cleared, nobody else is taken.
  a.reachable = {}
  ok(a:click(button(a, 2)))
  eq(a.targeted, nil)
  -- A hidden button can't be clicked.
  eq(a:click(button(a, 3)), false)
  w:advance(120)
  clean(a)
  H.noErrors(w)
end)

test("box: a nameplate keeps the row; removal from the list, death and instances drop it", function()
  local w, a = setup()
  a:see("nameplate3", { name = "Bad Guy" })
  w:advance(200)
  eq(names(a), "Bad Guy:ready")
  eq(plain(a.ns.Box.Rows()[1].right), "now")
  a:unit("nameplate3", nil)
  a:fire("NAME_PLATE_UNIT_REMOVED", "nameplate3")
  w:advance(30)
  eq(plain(a.ns.Box.Rows()[1].right), "30s")
  w:advance(31)
  eq(names(a), "")
  -- The "removed" event missing: a nameplate that now shows someone else lets go too.
  a:see("nameplate1", { name = "Hot One" })
  a:unit("nameplate1", { name = "Somebody Else" })
  w:advance(62)
  eq(names(a), "")
  -- Taken off the list while near: the row goes.
  a:see("target", { name = "Bad Guy" })
  eq(names(a), "Bad Guy:ready")
  a:slash("remove Bad Guy")
  w:advance(2)
  eq(names(a), "")
  -- A dead player is not listed.
  a:see("mouseover", { name = "Hot One", dead = true })
  eq(names(a), "")
  -- Inside an instance: nothing, and the box is hidden and emptied.
  a:see("mouseover", { name = "Hot One" })
  ok(box(a):IsShown())
  for _, kind in ipairs({ "party", "raid", "pvp", "arena" }) do
    a.instance = kind
    a:fire("ZONE_CHANGED_NEW_AREA")
    eq(names(a), "", kind)
    ok(not box(a):IsShown(), kind)
    ok(not button(a, 1):IsShown(), kind)
    a:see("mouseover", { name = "Hot One" })
    a:see("nameplate2", { name = "Solo" })
    eq(names(a), "", kind)
    a:slash("box show")
    w:advance(2)
    ok(not box(a):IsShown(), "not even pinned: " .. kind)
    a:slash("box unpin")
  end
  a.instance = false
  -- A secret identity is never read.
  a:see("target", { name = "Bad Guy", secret = true })
  eq(names(a), "")
  clean(a)
  H.noErrors(w)
end)

test("box: in combat the list is frozen and nothing secure changes; it is put in order after", function()
  local w, a = setup()
  a:see("mouseover", { name = "Bad Guy" })
  a:see("mouseover", { name = "Hot One" })
  eq(names(a), "Hot One:ready, Bad Guy:ready")
  local ops = #a.secureOps
  a:enterCombat()
  -- Someone new: waits, grey, in a free row whose button stays hidden.
  a:see("mouseover", { name = "Solo" })
  eq(names(a), "Hot One:ready, Bad Guy:ready, Solo:wait")
  eq(plain(a.ns.Box.Rows()[3].right), "after combat")
  ok(not button(a, 3):IsShown())
  -- Who has a row keeps it, also when they leave: the button still points at them.
  w:advance(70)
  a:see("mouseover", { name = "Solo" })
  eq(names(a), "Hot One:gone, Bad Guy:gone, Solo:wait", "rows keep their places")
  eq(macro(a, 1), "/cleartarget\n/targetexact Hot One\n/targetexact [noexists] Hot-One", "the slot's button is untouched")
  a.reachable["Hot One"] = true
  ok(a:click(button(a, 1)), "the names stay clickable in combat")
  eq(a.targeted, "Hot One")
  -- Commands in combat wait too.
  ok(a:slash("box lock") == nil)
  a:slash("box reset")
  ok(a:said("in combat"), "told")
  a:slash("box hide")
  ok(box(a):IsShown(), "closing waits for the end of combat")
  eq(#a.secureOps, ops, "no secure change in combat")
  eq(#a.blocked, 0)
  a:leaveCombat()
  ok(not box(a):IsShown(), "the close asked for in combat is applied")
  ok(not button(a, 1):IsShown() and not button(a, 2):IsShown())
  a:slash("box show")
  eq(names(a), "Solo:ready")
  eq(macro(a, 1), "/cleartarget\n/targetexact Solo")
  ok(button(a, 1):IsShown() and not button(a, 2):IsShown())
  clean(a)
  H.noErrors(w)
end)

test("box: a box hidden when combat starts stays hidden; who waits is counted and shown after", function()
  local w, a = setup()
  a:enterCombat()
  a:see("nameplate1", { name = "Bad Guy" })
  ok(not box(a):IsShown(), "not shown in combat")
  eq(a.ns.Box.waiting, 1)
  ok(plain(a.ns.Box.Title()):find("%+1 after combat"))
  w:advance(5)
  a:leaveCombat()
  ok(box(a):IsShown(), "shown after combat")
  eq(names(a), "Bad Guy:ready")
  eq(a.ns.Box.waiting, 0)
  -- The box itself never moves in combat.
  a:enterCombat()
  box(a).scripts.OnDragStart(box(a))
  ok(not a.ns.Box.moving)
  a:leaveCombat()
  clean(a)
  H.noErrors(w)
end)

test("box: /pp box opens and closes, auto, pin, lock and the position are kept", function()
  local w, a = setup()
  local s = a.ns.db.settings.box
  eq(s.auto, true)
  eq(s.pinned, false)
  a:slash("box")
  ok(box(a):IsShown(), "opened by hand, empty")
  eq(s.pinned, true)
  a:slash("box")
  ok(not box(a):IsShown(), "closed")
  -- Closed: it opens again for someone new, not for who was already there.
  a:see("mouseover", { name = "Bad Guy" })
  ok(box(a):IsShown())
  a:slash("box")
  ok(not box(a):IsShown())
  a:see("mouseover", { name = "Bad Guy" })
  ok(not box(a):IsShown(), "the same player does not reopen it")
  a:see("mouseover", { name = "Hot One" })
  ok(box(a):IsShown(), "someone new does")
  -- Auto off: only by hand.
  w:advance(70)
  a:slash("box auto off")
  eq(s.auto, false)
  a:see("mouseover", { name = "Solo" })
  ok(not box(a):IsShown())
  a:slash("box show")
  eq(names(a), "Solo:ready")
  ok(box(a):IsShown())
  -- Lock: no dragging.
  a:slash("box lock")
  box(a).scripts.OnDragStart(box(a))
  ok(not a.ns.Box.moving)
  a:slash("box unlock")
  box(a).scripts.OnDragStart(box(a))
  ok(a.ns.Box.moving)
  box(a).scripts.OnDragStop(box(a))
  eq(s.point, "CENTER", "the place is saved")
  a:slash("box reset")
  eq(s.point, nil)
  a:slash("box nonsense")
  ok(a:said("/pp box opens or closes"))
  -- The key binding.
  a.env.PilsnerPatrol_Box()
  ok(not box(a):IsShown())
  clean(a)
  H.noErrors(w)
end)
