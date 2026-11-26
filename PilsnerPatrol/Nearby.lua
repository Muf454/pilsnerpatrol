-- Nearby: a small movable box that lists the listed players detected around you right now
-- (what Detect reads: nameplates, target, mouseover), hottest first, each with class colour,
-- level, heat, bounty and how long ago they were seen. A row goes 60 seconds after the last
-- sighting; while the player's nameplate is up the row stays.
--
-- A click on a row targets that player and puts the skull on them. Targeting is protected,
-- so the click is a secure button with a macro ("/cleartarget", "/targetexact Name",
-- "/tm 8": the form ForeverDungeonJournal and RXPGuides use on this client; the code is
-- ours). One click, one target, one mark; nothing here targets or marks by itself.
--
-- Two layers, because a secure frame can't be changed in combat:
--   * the box and its text rows are ordinary frames: they show, hide, move and change at
--     any time, also in combat;
--   * eight secure buttons (children of UIParent, never of the box, so the box stays free)
--     lie over the rows. Their macro, position and visibility are changed ONLY outside
--     combat lockdown (syncSecure is the one place); in combat they stay as they were.
-- So in combat: a row that was there before keeps its slot and its click; a player first
-- detected in combat gets a slot whose button is hidden, shown grey with "after combat"
-- (the click does nothing until then); a player who left keeps a grey "gone" row for as
-- long as that slot's button is still armed, so what a click would do is always what the
-- row says. When combat ends (PLAYER_REGEN_ENABLED) everything is put in order again.
local _, ns = ...
local Data = ns.Data
local Nearby = { TIMEOUT = 60, SLOTS = 8, ROW_H = 18, HEAD = 18, WIDTH = 260 }
ns.Nearby = Nearby
table.insert(ns.modules, Nearby)
local fmt = ns.fmt
local color = fmt.color

local people = {}  -- player key -> { key, name, class, level, guild, guid, at, seq, plates, kind, heat, bounty }
local plates = {}  -- nameplate unit -> player key, while that nameplate is up
local slots = {}   -- slot -> player key: what the box shows in that row
local armed = {}   -- slot -> { macro, name }: what that slot's secure button does (nil: hidden)
local secure = {}  -- slot -> the secure button
local shown, placedAt = {}, {} -- slot -> whether that button is shown, and where it was put
local box, texts = nil, {}
local seq, secureFailed = 0, false
Nearby.waiting = 0 -- detected in combat with no free row: shown when combat ends

local function lockdown() return ns.plain(ns.try(InCombatLockdown)) == true end

-- The macro a click runs, or nil for a name that is not safe in one (a ";" or "[" would be
-- read as macro syntax, a line break as a second command). A realm suffix ("Name-Realm")
-- is kept: that is how the client names a player of another realm.
function Nearby.Macro(name)
  if type(name) ~= "string" or name == "" or #name > 60 then return nil end
  if name:find("[%c;/%[%]|#]") or name:find("^%s") or name:find("%s$") then return nil end
  return "/cleartarget\n/targetexact " .. name .. "\n/tm 8"
end

local function release(unit)
  local p = plates[unit] and people[plates[unit]]
  plates[unit] = nil
  if p then p.plates, p.at = math.max(0, p.plates - 1), ns.Clock() end
end

-- What the list says of them now; false when they are no longer on it.
local function refresh(p)
  local entry = Data.FindPlayer(ns.store, p.name, p.guid)
  if entry then
    p.kind, p.heat, p.bounty = "player", Data.Heat(entry), (Data.Bounty(entry))
    return true
  end
  if Data.FindGuild(ns.store, p.guild) then
    p.kind, p.heat, p.bounty = "guild", 0, 0
    return true
  end
  return false
end

-- ---- the secure buttons: changed here and nowhere else, never in combat lockdown ----
local function buildSecure()
  if #secure == Nearby.SLOTS then return true end
  if secureFailed or lockdown() then return false end
  local ok, err = pcall(function()
    for i = 1, Nearby.SLOTS do
      local b = CreateFrame("Button", "PilsnerPatrolNearby" .. i, UIParent, "SecureActionButtonTemplate")
      b:SetSize(Nearby.WIDTH, Nearby.ROW_H)
      b:SetFrameStrata("MEDIUM")
      b:RegisterForClicks("AnyUp", "AnyDown")
      b:SetAttribute("type1", "macro")
      b:SetAttribute("macrotext", "")
      b:Hide()
      local glow = b:CreateTexture(nil, "HIGHLIGHT")
      glow:SetAllPoints(b)
      glow:SetColorTexture(0.4, 0.5, 0.7, 0.25)
      secure[i] = b
    end
  end)
  if not ok then
    -- No clicks on this client; the box still lists.
    secureFailed, secure = true, {}
    ns.Error("Nearby", err)
  end
  return ok
end

local function syncSecure()
  if lockdown() or not box or not buildSecure() then return end
  local left, top = ns.plain(box:GetLeft()), ns.plain(box:GetTop())
  local placed = type(left) == "number" and type(top) == "number"
  local at = placed and (left .. ":" .. top) or nil
  for i = 1, Nearby.SLOTS do
    local b = secure[i]
    local p = slots[i] and people[slots[i]]
    local macro = p and placed and box:IsShown() and Nearby.Macro(p.name) or nil
    if macro then
      if placedAt[i] ~= at then
        b:ClearAllPoints()
        b:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", left, top - Nearby.HEAD - (i - 1) * Nearby.ROW_H)
        placedAt[i] = at
      end
      if not armed[i] or armed[i].macro ~= macro then
        b:SetAttribute("macrotext", macro)
        armed[i] = { macro = macro, name = p.name }
      end
      if not shown[i] then
        b:Show()
        shown[i] = true
      end
    elseif armed[i] or shown[i] then
      b:SetAttribute("macrotext", "")
      b:Hide()
      armed[i], shown[i] = nil, false
    end
  end
end

-- ---- what the box shows ----
-- One row per slot in use: { slot, name, state, left, right }. state: "ready" (a click
-- targets them), "wait" (detected in combat: the click works when combat ends), "gone"
-- (they left in combat, the slot's button still targets them), "noclick" (a name that
-- can't go into a macro, or no secure buttons on this client).
function Nearby.Rows()
  local out, clock, locked = {}, ns.Clock(), lockdown()
  for i = 1, Nearby.SLOTS do
    local p = slots[i] and people[slots[i]]
    if p then
      local macro = Nearby.Macro(p.name)
      local state = (not macro or secureFailed) and "noclick" or ((armed[i] and armed[i].macro == macro) and "ready" or "wait")
      local age = clock - p.at
      local when = (p.plates > 0 or age < 3) and "now" or (math.floor(age) .. "s")
      local tier = Data.Tier(p.heat)
      local marks = p.kind == "guild" and color(fmt.MUTED, "KoS guild") or color(tier.hex, tier.name)
      if p.bounty > 0 then marks = marks .. " " .. color(fmt.GOLD, p.bounty .. "g") end
      local name = p.name .. (p.level > 0 and (" " .. p.level) or "")
      local row = { slot = i, key = p.key, name = p.name, state = state }
      if state == "wait" then
        row.left, row.right = color(fmt.MUTED, name), color(fmt.MUTED, locked and "after combat" or when)
      else
        row.left = fmt.class(p.class, p.name) .. (p.level > 0 and color(fmt.MUTED, " " .. p.level) or "")
        row.right = marks .. "  " .. color(fmt.MUTED, when)
      end
      out[#out + 1] = row
    elseif armed[i] and locked then
      out[#out + 1] = { slot = i, name = armed[i].name, state = "gone", left = color(fmt.MUTED, armed[i].name), right = color(fmt.MUTED, "gone") }
    end
  end
  return out
end

local function savePoint()
  local s = ns.db.settings.nearby
  local point, _, relativePoint, x, y = box:GetPoint(1)
  s.point, s.relativePoint, s.x, s.y = point, relativePoint, x, y
end

local function place()
  local s = ns.db.settings.nearby
  box:ClearAllPoints()
  box:SetPoint(s.point or "CENTER", UIParent, s.relativePoint or "CENTER", s.x or 320, s.y or 120)
end

local function buildBox()
  if box then return end
  box = ns.UI.Panel("PilsnerPatrolNearbyBox", Nearby.WIDTH, Nearby.HEAD + Nearby.ROW_H + 4, "LOW")
  place()
  box:SetMovable(true)
  box:RegisterForDrag("LeftButton")
  -- Not in combat: the secure buttons could not follow until it ends.
  box:SetScript("OnDragStart", ns.Safe("nearby", function(self)
    if ns.db.settings.nearby.locked or lockdown() then return end
    Nearby.moving = true
    self:StartMoving()
  end))
  box:SetScript("OnDragStop", ns.Safe("nearby", function(self)
    if not Nearby.moving then return end
    Nearby.moving = false
    self:StopMovingOrSizing()
    savePoint()
    Nearby.Update()
  end))
  box.title = ns.UI.Label(box)
  box.title:SetPoint("TOPLEFT", box, "TOPLEFT", 6, -4)
  for i = 1, Nearby.SLOTS do
    local left, right = ns.UI.Label(box), ns.UI.Label(box)
    left:SetPoint("TOPLEFT", box, "TOPLEFT", 6, -Nearby.HEAD - (i - 1) * Nearby.ROW_H - 3)
    left:SetWidth(Nearby.WIDTH - 120)
    left:SetWordWrap(false)
    right:SetPoint("TOPRIGHT", box, "TOPRIGHT", -6, -Nearby.HEAD - (i - 1) * Nearby.ROW_H - 3)
    right:SetJustifyH("RIGHT")
    texts[i] = { left = left, right = right }
  end
  box:Hide()
end

local function draw()
  local s = ns.db.settings.nearby
  local rows = Nearby.Rows()
  local show = #rows > 0 or (s.on and s.always)
  if not show then
    if box then box:Hide() end
    return
  end
  buildBox()
  local bySlot, last = {}, 1
  for _, row in ipairs(rows) do
    bySlot[row.slot] = row
    if row.slot > last then last = row.slot end
  end
  for i = 1, Nearby.SLOTS do
    local row = bySlot[i]
    texts[i].left:SetText(row and row.left or ((i == 1 and #rows == 0) and color(fmt.MUTED, "nobody on the list nearby") or ""))
    texts[i].right:SetText(row and row.right or "")
  end
  box.title:SetText(color(fmt.GOLD, "Nearby") .. color(fmt.MUTED, Nearby.waiting > 0 and ("  +" .. Nearby.waiting .. " after combat") or (s.locked and "" or "  click: target + skull")))
  box:SetHeight(Nearby.HEAD + last * Nearby.ROW_H + 4)
  box:Show()
end

-- Put everything in order: drop who is gone, give rows their slots, set the secure buttons
-- (outside combat only), draw. Called on every sighting, once a second, and when combat
-- starts or ends.
function Nearby.Update()
  if not ns.db then return end
  local s = ns.db.settings.nearby
  local clock, inside = ns.Clock(), ns.InInstance()
  -- A nameplate that no longer shows that player (the "removed" event may be missing).
  for unit, key in pairs(plates) do
    local info = not inside and ns.ReadUnit(unit) or nil
    if not info or Data.Key(info.name) ~= key then release(unit) end
  end
  for key, p in pairs(people) do
    if not s.on or not ns.store or inside or (p.plates == 0 and clock - p.at > Nearby.TIMEOUT) or not refresh(p) then people[key] = nil end
  end
  local wanted = {}
  for _, p in pairs(people) do wanted[#wanted + 1] = p end
  table.sort(wanted, function(a, b)
    if a.heat ~= b.heat then return a.heat > b.heat end
    if a.bounty ~= b.bounty then return a.bounty > b.bounty end
    if a.seq ~= b.seq then return a.seq > b.seq end
    return a.key < b.key
  end)
  Nearby.waiting = 0
  if not lockdown() then
    for i = 1, Nearby.SLOTS do slots[i] = wanted[i] and wanted[i].key or nil end
    draw()        -- first: the buttons go where the box is
    syncSecure()
    draw()
    return
  end
  -- In combat nothing moves: who has a row keeps it, who is new takes a row whose button
  -- is hidden (or already theirs), never one whose button would target someone else.
  local has = {}
  for i = 1, Nearby.SLOTS do
    local p = slots[i] and people[slots[i]]
    if p then has[p.key] = true else slots[i] = nil end
  end
  for _, p in ipairs(wanted) do
    if not has[p.key] then
      local macro, free = Nearby.Macro(p.name), nil
      for i = 1, Nearby.SLOTS do
        if not slots[i] then
          if armed[i] and armed[i].macro == macro then
            free = i
            break
          end
          if not armed[i] and not free then free = i end
        end
      end
      if free then slots[free] = p.key else Nearby.waiting = Nearby.waiting + 1 end
    end
  end
  draw()
end

-- Called by Detect for every listed player it reads alive.
function Nearby.Seen(info, match, unit)
  if not ns.db or not ns.db.settings.nearby.on then return end
  local key = Data.Key(info.name)
  local p = people[key]
  if not p then
    seq = seq + 1
    p = { key = key, seq = seq, plates = 0, class = "", level = 0, guild = "", guid = "", kind = match.kind, heat = match.heat, bounty = 0 }
    people[key] = p
  end
  p.name, p.at = info.name, ns.Clock()
  if info.class ~= "" then p.class = info.class end
  if info.level > 0 then p.level = info.level end
  if info.guild ~= "" then p.guild = info.guild end
  if info.guid ~= "" then p.guid = info.guid end
  if type(unit) == "string" and unit:find("^nameplate") and plates[unit] ~= key then
    release(unit)
    plates[unit] = key
    p.plates = p.plates + 1
  end
  Nearby.Update()
end

-- /pp nearby [on|off|lock|unlock|always|auto|reset]. Returns what to say.
function Nearby.Command(word)
  local s = ns.db.settings.nearby
  local said
  if word == "" or word == "on" or word == "off" then
    if word == "" then s.on = not s.on else s.on = word == "on" end
    said = s.on and "the Nearby box is on: it shows when a listed player is detected near you." or "the Nearby box is off."
    if not s.on then plates = {} end
  elseif word == "lock" or word == "unlock" then
    s.locked = word == "lock"
    said = s.locked and "the Nearby box is locked in place." or "the Nearby box can be dragged by its title (not in combat)."
  elseif word == "always" or word == "auto" then
    s.always = word == "always"
    said = s.always and "the Nearby box stays on screen, also when empty." or "the Nearby box hides when nobody is near."
  elseif word == "reset" then
    s.point, s.relativePoint, s.x, s.y = nil, nil, nil, nil
    if box then place() end
    said = "the Nearby box is back at its first place."
  else
    return "/pp nearby turns the box on or off; /pp nearby lock, unlock, always (stay on screen), auto (hide when empty), reset (position)."
  end
  Nearby.Update()
  if lockdown() then said = said .. " You are in combat: its click buttons follow when combat ends." end
  return said
end

function Nearby.OnLogin()
  ns.Every(1, Nearby.Update)
  -- The buttons are made early, outside combat, so they are there when a fight starts.
  ns.After(2, function()
    buildBox()
    Nearby.Update()
  end)
end

ns.On("NAME_PLATE_UNIT_REMOVED", function(unit)
  unit = ns.str(unit)
  if not unit or not plates[unit] then return end
  release(unit)
  Nearby.Update()
end)
ns.On("PLAYER_REGEN_ENABLED", function() Nearby.Update() end)
ns.On("PLAYER_REGEN_DISABLED", function() Nearby.Update() end)
