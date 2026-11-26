-- Box: the target box. A small movable window that lists the listed players detected around
-- you right now (what Detect reads: nameplates, target, mouseover), newest first, at most
-- Box.SLOTS of them, each with the name in its heat tier's colour and how long ago it was
-- seen. A row goes Box.TIMEOUT seconds after the last sighting; while the player's nameplate
-- is up the row stays. Open world only: nothing in instances, battlegrounds or arenas.
--
-- A click on a name targets that player (2026-11-26). Targeting is protected, so the
-- click lands on a secure button (SecureActionButtonTemplate, type "macro") whose macro is
-- "/cleartarget", "/targetexact First Last" (and, for a name with a space, a second
-- "/targetexact [noexists] First-Last", in case this client wants the two names joined as it
-- does in its duel event). The form is the one ForeverDungeonJournal and RXPGuides use on this
-- client; the code is ours. One click, one target; nothing here targets by itself.
--
-- Two layers, because a secure frame can't be changed in combat:
--   * the box and its text rows are ordinary frames: they change at any time;
--   * Box.SLOTS secure buttons (children of UIParent, never of the box, so the box stays an
--     ordinary frame) lie over the rows. Their macro, position and visibility are changed
--     ONLY outside combat lockdown (syncSecure is the one place); in combat they stay as
--     they were.
-- So in combat the list is frozen: a row that was there keeps its slot and its click; a player
-- first detected in combat waits: a free row shows them grey "after combat" (its button stays
-- hidden), and with no free row the title counts them; a player who left keeps a grey "gone"
-- row for as long as that slot's button still points at them, so what a click does is always
-- what the row says. The box is not shown, hidden or moved by us in combat either. When combat
-- ends (PLAYER_REGEN_ENABLED) everything is put in order.
local _, ns = ...
local Data = ns.Data
local Box = { TIMEOUT = 60, SLOTS = 5, ROW_H = 18, HEAD = 20, WIDTH = 210 }
ns.Box = Box
table.insert(ns.modules, Box)
local fmt = ns.fmt
local color = fmt.color

local people = {}  -- player key -> { key, name, class, level, guild, guid, at, seq, kind, heat }
local plates = {}  -- nameplate unit -> player key, while that nameplate shows that player
local slots = {}   -- slot -> player key: what the box shows in that row
local armed = {}   -- slot -> { macro, name }: what that slot's secure button does (nil: hidden)
local secure = {}  -- slot -> the secure button
local shown, placedAt = {}, {} -- slot -> whether that button is shown, and where it was put
local box, texts = nil, {}
local seq, secureFailed = 0, false
local dismissed = 0  -- the newest seq when the player closed the box: auto shows only for newer
local open = false   -- the box is on screen (what draw last decided outside combat)
local pending = nil  -- a /pp box toggle asked for in combat, applied when combat ends
Box.waiting = 0      -- detected in combat with no free row

local function settings() return ns.db.settings.box end
local function lockdown() return ns.plain(ns.try(InCombatLockdown)) == true end

-- The macro a click runs, or nil for a name that is not safe in one (a ";" or "[" would be
-- read as macro syntax, a line break as a second command).
function Box.Macro(name)
  if type(name) ~= "string" or name == "" or #name > 60 then return nil end
  if name:find("[%c;/%[%]|#\\]") or name:find("^%s") or name:find("%s$") or name:find("%s%s") then return nil end
  local text = "/cleartarget\n/targetexact " .. name
  if name:find(" ", 1, true) then text = text .. "\n/targetexact [noexists] " .. name:gsub(" ", "-") end
  return text
end

-- What the list says of them now; false when they are no longer on it.
local function refresh(p)
  local entry = Data.FindPlayer(ns.store, p.name, p.guid)
  if entry then
    p.kind, p.heat = "player", Data.Heat(entry)
    return true
  end
  if Data.FindGuild(ns.store, p.guild) then
    p.kind, p.heat = "guild", 0
    return true
  end
  return false
end

-- ---- the secure buttons: changed here and nowhere else, never in combat lockdown ----
local function buildSecure()
  if #secure == Box.SLOTS then return true end
  if secureFailed or lockdown() then return false end
  local ok, err = pcall(function()
    for i = 1, Box.SLOTS do
      local b = CreateFrame("Button", "PilsnerPatrolBoxTarget" .. i, UIParent, "SecureActionButtonTemplate")
      b:SetSize(Box.WIDTH, Box.ROW_H)
      b:SetFrameStrata("MEDIUM")
      b:RegisterForClicks("AnyUp", "AnyDown")
      b:SetAttribute("type", "macro")
      b:SetAttribute("macrotext", "")
      b:Hide()
      local glow = b:CreateTexture(nil, "HIGHLIGHT")
      glow:SetAllPoints(b)
      glow:SetColorTexture(0.20, 0.24, 0.32, 0.35)
      secure[i] = b
    end
  end)
  if not ok then
    -- No clicks on this client; the box still lists.
    secureFailed, secure = true, {}
    ns.Error("Box", err)
  end
  return ok
end

local function syncSecure()
  if lockdown() or not box or not buildSecure() then return end
  local left, top = ns.plain(box:GetLeft()), ns.plain(box:GetTop())
  local placed = type(left) == "number" and type(top) == "number"
  local at = placed and (left .. ":" .. top) or nil
  for i = 1, Box.SLOTS do
    local b = secure[i]
    local p = slots[i] and people[slots[i]]
    local macro = p and placed and box:IsShown() and Box.Macro(p.name) or nil
    if macro then
      if placedAt[i] ~= at then
        b:ClearAllPoints()
        b:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", left, top - Box.HEAD - (i - 1) * Box.ROW_H)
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
-- One row per slot in use: { slot, key, name, state, left, right }. state: "ready" (a click
-- targets them), "wait" (detected in combat: the click works when combat ends), "gone" (they
-- left in combat; the slot's button still targets them), "noclick" (a name that can't go
-- into a macro, or no secure buttons on this client).
function Box.Rows()
  local out, clock, locked = {}, ns.Clock(), lockdown()
  for i = 1, Box.SLOTS do
    local p = slots[i] and people[slots[i]]
    if p then
      local macro = Box.Macro(p.name)
      local state = (not macro or secureFailed) and "noclick" or ((armed[i] and armed[i].macro == macro) and "ready" or "wait")
      local age = clock - p.at
      local when = age < 3 and "now" or (math.floor(age) .. "s")
      local extra = p.kind == "guild" and (" <" .. p.guild .. ">") or ""
      local row = { slot = i, key = p.key, name = p.name, state = state }
      if state == "wait" then
        row.left = color(fmt.MUTED, p.name .. extra)
        row.right = color(fmt.MUTED, locked and "after combat" or when)
      else
        row.left = color(Data.Tier(p.heat).hex, p.name) .. (extra ~= "" and color(fmt.MUTED, extra) or "")
        row.right = color(fmt.MUTED, when)
      end
      out[#out + 1] = row
    elseif armed[i] and locked then
      out[#out + 1] = { slot = i, name = armed[i].name, state = "gone", left = color(fmt.MUTED, armed[i].name), right = color(fmt.MUTED, "gone") }
    end
  end
  return out
end

-- The title line: what a click does, or who waits for the end of combat.
function Box.Title()
  local s = settings()
  local hint
  if Box.waiting > 0 then
    hint = "+" .. Box.waiting .. " after combat"
  elseif lockdown() then
    hint = "in combat"
  else
    hint = s.locked and "click: target" or "click: target, drag here"
  end
  return color(fmt.GOLD, "PilsnerPatrol") .. color(fmt.MUTED, "  " .. hint)
end

local function savePoint()
  local s = settings()
  local point, _, relativePoint, x, y = box:GetPoint(1)
  s.point, s.relativePoint, s.x, s.y = point, relativePoint, x, y
end

local function place()
  local s = settings()
  box:ClearAllPoints()
  box:SetPoint(s.point or "CENTER", UIParent, s.relativePoint or "CENTER", s.x or 320, s.y or 120)
end

local function buildBox()
  if box then return end
  box = ns.UI.Panel("PilsnerPatrolTargetBox", Box.WIDTH, Box.HEAD + Box.ROW_H + 4, "LOW")
  place()
  box:SetMovable(true)
  box:RegisterForDrag("LeftButton")
  -- Not in combat: the secure buttons could not follow until it ends.
  box:SetScript("OnDragStart", ns.Safe("box", function(self)
    if settings().locked or lockdown() then return end
    Box.moving = true
    self:StartMoving()
  end))
  box:SetScript("OnDragStop", ns.Safe("box", function(self)
    if not Box.moving then return end
    Box.moving = false
    self:StopMovingOrSizing()
    savePoint()
    Box.Update()
  end))
  local strip = box:CreateTexture(nil, "ARTWORK")
  strip:SetColorTexture(0.12, 0.13, 0.16, 1)
  strip:SetPoint("TOPLEFT", box, "TOPLEFT", 1, -1)
  strip:SetPoint("TOPRIGHT", box, "TOPRIGHT", -1, -1)
  strip:SetHeight(Box.HEAD - 2)
  box.title = ns.UI.Label(box)
  box.title:SetPoint("TOPLEFT", box, "TOPLEFT", 6, -4)
  box.title:SetWidth(Box.WIDTH - 12)
  box.title:SetWordWrap(false)
  for i = 1, Box.SLOTS do
    local left, right = ns.UI.Label(box), ns.UI.Label(box)
    left:SetPoint("TOPLEFT", box, "TOPLEFT", 6, -Box.HEAD - (i - 1) * Box.ROW_H - 3)
    left:SetWidth(Box.WIDTH - 70)
    left:SetWordWrap(false)
    right:SetPoint("TOPRIGHT", box, "TOPRIGHT", -6, -Box.HEAD - (i - 1) * Box.ROW_H - 3)
    right:SetJustifyH("RIGHT")
    texts[i] = { left = left, right = right }
  end
  box:Hide()
end

-- Whether the box should be on screen, outside combat: pinned, or (with auto on) someone
-- detected since the player last closed it. Never in an instance.
local function wanted(rows)
  local s = settings()
  if ns.InInstance() then return false end
  if s.pinned then return true end
  if #rows == 0 or not s.auto then return false end
  for _, row in ipairs(rows) do
    local p = row.key and people[row.key]
    if p and p.seq > dismissed then return true end
  end
  return false
end

local function draw()
  local rows = Box.Rows()
  if not lockdown() then open = wanted(rows) end
  -- In combat the box stays as it was: shown, it keeps its rows (frozen), hidden, it waits.
  if not open then
    if box and not lockdown() then box:Hide() end
    return
  end
  buildBox()
  local bySlot, last = {}, 1
  for _, row in ipairs(rows) do
    bySlot[row.slot] = row
    if row.slot > last then last = row.slot end
  end
  for i = 1, Box.SLOTS do
    local row = bySlot[i]
    texts[i].left:SetText(row and row.left or ((i == 1 and #rows == 0) and color(fmt.MUTED, "nobody on the list nearby") or ""))
    texts[i].right:SetText(row and row.right or "")
  end
  box.title:SetText(Box.Title())
  if not lockdown() then
    box:SetHeight(Box.HEAD + last * Box.ROW_H + 4)
    box:Show()
  end
end

-- Put everything in order: drop who is gone, give rows their slots, set the secure buttons
-- (outside combat only), draw. Called on every sighting, once a second, and when combat
-- starts or ends.
function Box.Update()
  if not ns.db then return end
  local clock, inside, locked = ns.Clock(), ns.InInstance(), lockdown()
  -- A nameplate still showing that player keeps the row; one that shows someone else (or
  -- nobody: the "removed" event may be missing) lets go.
  for unit, key in pairs(plates) do
    local info = not inside and ns.ReadUnit(unit) or nil
    if info and Data.Key(info.name) == key and not info.dead then
      if people[key] then people[key].at = clock end
    else
      plates[unit] = nil
    end
  end
  for key, p in pairs(people) do
    if not ns.store or inside or clock - p.at > Box.TIMEOUT or not refresh(p) then people[key] = nil end
  end
  if inside then plates = {} end
  local list = {}
  for _, p in pairs(people) do list[#list + 1] = p end
  table.sort(list, function(a, b)
    if a.seq ~= b.seq then return a.seq > b.seq end
    return a.key < b.key
  end)
  Box.waiting = 0
  if not locked then
    if pending ~= nil then
      Box.Show(pending)
      pending = nil
    end
    for i = 1, Box.SLOTS do slots[i] = list[i] and list[i].key or nil end
    draw()        -- first: the buttons go where the box is
    syncSecure()
    draw()
    return
  end
  -- In combat nothing moves: who has a row keeps it (also when gone: the row says so), who
  -- is new takes a row whose button is hidden (or already theirs), never one whose button
  -- would target someone else.
  local has = {}
  for i = 1, Box.SLOTS do
    local p = slots[i] and people[slots[i]]
    if p then has[p.key] = true else slots[i] = nil end
  end
  for _, p in ipairs(list) do
    if not has[p.key] then
      local macro, free = Box.Macro(p.name), nil
      for i = 1, Box.SLOTS do
        if not slots[i] then
          if armed[i] and armed[i].macro == macro then
            free = i
            break
          end
          if not armed[i] and not free then free = i end
        end
      end
      if free and open then slots[free] = p.key else Box.waiting = Box.waiting + 1 end
    end
  end
  draw()
end

-- Called by Detect for every listed player it reads alive, in the open world.
function Box.Seen(info, match, unit)
  if not ns.db or ns.InInstance() then return end
  local key = Data.Key(info.name)
  local p = people[key]
  if not p then
    seq = seq + 1
    p = { key = key, seq = seq, class = "", level = 0, guild = "", guid = "", kind = match.kind, heat = match.heat }
    people[key] = p
  end
  p.name, p.at = info.name, ns.Clock()
  if info.class ~= "" then p.class = info.class end
  if info.level > 0 then p.level = info.level end
  if info.guild ~= "" then p.guild = info.guild end
  if info.guid ~= "" then p.guid = info.guid end
  if type(unit) == "string" and unit:find("^nameplate") then plates[unit] = key end
  Box.Update()
end

-- Show (true) or close (false) the box; the player's toggle. Closing unpins it and keeps it
-- closed until someone new is detected (with auto on). In combat it waits for the end.
function Box.Show(on)
  local s = settings()
  if lockdown() then
    pending = on
    return false
  end
  if on then
    s.pinned = true
  else
    s.pinned = false
    dismissed = seq
  end
  return true
end

function Box.IsOpen() return open end

-- /pp box [show|hide|auto on|off|pin|unpin|lock|unlock|reset]. Returns what to say.
function Box.Command(rest)
  local s = settings()
  local word, arg = (rest or ""):lower():match("^(%S*)%s*(%S*)")
  local said
  if word == "" or word == "show" or word == "hide" then
    local on
    if word == "" then on = not open else on = word == "show" end
    if not Box.Show(on) then
      Box.Update()
      return "you are in combat: the target box " .. (on and "opens" or "closes") .. " when combat ends."
    end
    said = on and "the target box is open and stays on screen (/pp box closes it)." or
      ("the target box is closed" .. (s.auto and "; it opens again when a listed player is detected." or "."))
  elseif word == "auto" then
    if arg == "on" then s.auto = true elseif arg == "off" then s.auto = false else s.auto = not s.auto end
    said = s.auto and "the target box opens by itself when a listed player is detected." or "the target box opens only with /pp box."
  elseif word == "pin" or word == "unpin" then
    s.pinned = word == "pin"
    said = s.pinned and "the target box stays on screen, also when empty." or "the target box hides when nobody is near."
  elseif word == "lock" or word == "unlock" then
    s.locked = word == "lock"
    said = s.locked and "the target box is locked in place." or "the target box can be dragged by its title (not in combat)."
  elseif word == "reset" then
    if lockdown() then return "you are in combat: try again after." end
    s.point, s.relativePoint, s.x, s.y = nil, nil, nil, nil
    if box then place() end
    said = "the target box is back at its first place."
  else
    return "/pp box opens or closes the target box; /pp box auto on|off (open by itself), pin, unpin (stay when empty), lock, unlock, reset (position)."
  end
  Box.Update()
  if lockdown() then said = said .. " You are in combat: it follows when combat ends." end
  return said
end

function Box.OnLogin()
  ns.Every(1, Box.Update)
  -- The buttons are made early, outside combat, so they are there when a fight starts.
  ns.After(2, function()
    if lockdown() then return end
    buildBox()
    buildSecure()
    Box.Update()
  end)
end

ns.On("NAME_PLATE_UNIT_REMOVED", function(unit)
  unit = ns.str(unit)
  if not unit or not plates[unit] then return end
  plates[unit] = nil
end)
ns.On("PLAYER_REGEN_ENABLED", function() Box.Update() end)
ns.On("PLAYER_REGEN_DISABLED", function() Box.Update() end)
ns.On("ZONE_CHANGED_NEW_AREA", function() Box.Update() end)
ns.On("PLAYER_ENTERING_WORLD", function() Box.Update() end)
