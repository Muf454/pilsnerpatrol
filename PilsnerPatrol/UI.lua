-- UI: the PilsnerPatrol window (/pp). Plain dark look: a dark frame, flat strips, tables.
-- Display and clicks only; no secure frames. What it shows comes from UI.Columns, UI.Rows,
-- UI.Detail and UI.Status, which the tests check without a frame.
local _, ns = ...
local Data = ns.Data
local UI = { view = "players", sort = "heat", offset = 0 }
ns.UI = UI
table.insert(ns.modules, UI)
local fmt = ns.fmt
local color = fmt.color

UI.VIEWS = { { "players", "Players" }, { "guilds", "Guilds" }, { "sightings", "Sightings" }, { "kills", "Kills" }, { "removed", "Removed" } }
local COLUMNS = {
  players = { { "Name", 140, "name" }, { "Guild", 110 }, { "Lvl", 30 }, { "Heat", 110, "heat" }, { "Bounty", 56, "bounty" }, { "Killed", 44 }, { "Note", 130 }, { "Added by", 90 }, { "Last seen", 170, "seen" } },
  guilds = { { "Guild", 200 }, { "Note", 380 }, { "Added by", 130 }, { "Changed", 160 } },
  sightings = { { "", 50 }, { "Name", 170 }, { "Guild", 140 }, { "Where", 250 }, { "By", 140 }, { "When", 120 } },
  kills = { { "#", 30 }, { "Member", 200 }, { "KoS kills", 80 }, { "Targets", 80 }, { "Last kill", 480 } },
  removed = { { "", 60 }, { "Name", 190 }, { "Note", 260 }, { "By", 140 }, { "When", 120 }, { "Why", 100 } },
}
function UI.Columns(view) return COLUMNS[view or UI.view] end

local function ago(at) return at > 0 and fmt.ago(math.max(0, ns.Now() - at)) or "" end
local function day(at) return (at > 0 and date) and date("%Y-%m-%d", at) or "" end

function UI.HeatText(heat)
  local tier = Data.Tier(heat)
  return color(tier.hex, heat .. " " .. tier.name)
end

-- The rows of a view: { cells = { text ... }, kind, key, near }.
function UI.Rows(view)
  view = view or UI.view
  local store, rows = ns.store, {}
  if not store then return rows end
  local now = ns.Now()
  if view == "players" then
    local list = {}
    for key, e in pairs(store.players) do
      if e.status == "active" then list[#list + 1] = { key = key, e = e, heat = Data.Heat(e), bounty = (Data.Bounty(e)) } end
    end
    local sort = UI.sort
    table.sort(list, function(a, b)
      if sort == "bounty" and a.bounty ~= b.bounty then return a.bounty > b.bounty end
      if (sort == "heat" or sort == "bounty") and a.heat ~= b.heat then return a.heat > b.heat end
      if sort ~= "name" and a.e.seenAt ~= b.e.seenAt then return a.e.seenAt > b.e.seenAt end
      return a.key < b.key
    end)
    for _, item in ipairs(list) do
      local e = item.e
      local _, killed = Data.KillersOf(store, item.key)
      rows[#rows + 1] = { kind = "p", key = item.key, cells = {
        fmt.class(e.class, e.name), e.guild, e.level > 0 and tostring(e.level) or "", UI.HeatText(item.heat),
        item.bounty > 0 and color(fmt.GOLD, item.bounty .. "g") or "", killed > 0 and tostring(killed) or "", e.note, e.addedBy, ns.List.LastSeen(e, true) or color(fmt.MUTED, "never"),
      } }
    end
  elseif view == "guilds" then
    local list = {}
    for key, e in pairs(store.guilds) do
      if e.status == "active" then list[#list + 1] = { key = key, e = e } end
    end
    table.sort(list, function(a, b) return a.key < b.key end)
    for _, item in ipairs(list) do
      local e = item.e
      rows[#rows + 1] = { kind = "g", key = item.key, cells = { e.name, e.note, e.addedBy, ago(e.modAt) .. (e.modBy ~= e.addedBy and (" by " .. e.modBy) or "") } }
    end
  elseif view == "sightings" then
    local zone = ns.Zone()
    for i, s in ipairs(ns.List.sightings) do
      local near = zone ~= "" and s.zone == zone
      local where = Data.Place(s.zone, s.sub)
      rows[#rows + 1] = { kind = "s", key = i, near = near, cells = {
        s.kind == "kill" and color(fmt.GOOD, "Kill") or "Seen", s.name .. (s.tier and (" (" .. s.tier .. ")") or ""), s.guild,
        near and color(fmt.GOLD, where .. " (here)") or where, s.by, ago(s.at),
      } }
    end
  elseif view == "kills" then
    for i, m in ipairs(Data.Leaderboard(store)) do
      rows[#rows + 1] = { kind = "k", key = Data.Key(m.name), cells = { tostring(i), m.name, tostring(m.total), tostring(m.victims), m.lastVictim .. ", " .. ago(m.lastAt) } }
    end
  elseif view == "removed" then
    local list = {}
    for key, e in pairs(store.players) do
      if e.status ~= "active" then list[#list + 1] = { kind = "p", key = key, e = e } end
    end
    for key, e in pairs(store.guilds) do
      if e.status ~= "active" then list[#list + 1] = { kind = "g", key = key, e = e } end
    end
    table.sort(list, function(a, b)
      if a.e.modAt ~= b.e.modAt then return a.e.modAt > b.e.modAt end
      return a.key < b.key
    end)
    for _, item in ipairs(list) do
      local e = item.e
      rows[#rows + 1] = { kind = item.kind, key = item.key, removed = true, cells = {
        item.kind == "g" and "Guild" or "Player", e.name, e.note, e.status == "expired" and "" or e.modBy, ago(e.modAt),
        e.status == "expired" and "expired" or "removed",
      } }
    end
  end
  return rows
end

-- The detail panel for a row: its lines and its buttons ({ label, fn }).
function UI.Detail(row)
  local store = ns.store
  if not row or not store then return { color(fmt.MUTED, "Click a row for details.") }, {} end
  local lines, buttons = {}, {}
  local function act(fn, ...)
    local args = { ... }
    return function()
      local _, text = fn(unpack(args))
      if text then ns.printf(text) end
    end
  end
  if row.kind == "p" or row.kind == "g" then
    local e = (row.kind == "g" and store.guilds or store.players)[row.key]
    if not e then return { color(fmt.MUTED, "This entry is gone.") }, {} end
    local head = row.kind == "g" and ("<" .. e.name .. ">") or fmt.class(e.class, e.name)
    if row.kind == "p" then
      if e.guild ~= "" then head = head .. " <" .. e.guild .. ">" end
      if e.level > 0 then head = head .. color(fmt.MUTED, "  level " .. e.level) end
      local voters = Data.Voters(e)
      head = head .. "   " .. UI.HeatText(#voters) .. color(fmt.MUTED, #voters > 0 and ("  (" .. table.concat(voters, ", ", 1, math.min(#voters, 6)) .. (#voters > 6 and ", ..." or "") .. ")") or "")
    end
    lines[#lines + 1] = head
    lines[#lines + 1] = color(fmt.MUTED, "Note: ") .. (e.note ~= "" and e.note or color(fmt.MUTED, "none"))
    local changed = ""
    if e.status ~= "active" then
      changed = e.status == "expired" and ("; expired " .. ago(e.modAt) .. " (not seen for 30 days)") or ("; removed by " .. e.modBy .. ", " .. ago(e.modAt))
    elseif e.modAt ~= e.addedAt then
      changed = "; note last changed by " .. e.modBy .. ", " .. ago(e.modAt)
    end
    lines[#lines + 1] = color(fmt.MUTED, "Added by " .. (e.addedBy ~= "" and e.addedBy or "?") .. " on " .. day(e.addedAt) .. changed)
    if row.kind == "p" then
      local seen = ns.List.LastSeen(e)
      local text = "Last seen: " .. (seen or "never")
      local recent = {}
      for _, s in ipairs(ns.List.SightingsOf(e.name, 3)) do
        recent[#recent + 1] = (s.kind == "kill" and "killed by " or "") .. (s.sub ~= "" and s.sub or s.zone) .. " " .. ago(s.at)
      end
      if #recent > 0 then text = text .. color(fmt.MUTED, "   this session: " .. table.concat(recent, "; ")) end
      lines[#lines + 1] = text
      local killers, total = Data.KillersOf(store, row.key)
      if total > 0 then
        local parts = {}
        for i = 1, math.min(#killers, 6) do parts[#parts + 1] = killers[i].name .. " " .. killers[i].count end
        lines[#lines + 1] = color(fmt.GOOD, "Killed " .. total .. (total == 1 and " time" or " times") .. " by the guild: ") .. table.concat(parts, ", ")
      end
      local bounty = e.status == "active" and Data.BountyText(e)
      if bounty then lines[#lines + 1] = color(fmt.GOLD, bounty) .. color(fmt.MUTED, "   (a pledge: paid by hand, by those who set it)") end
    end
    if e.status == "active" then
      buttons[#buttons + 1] = { "Remove", act(ns.List.Remove, row.kind, e.name) }
      buttons[#buttons + 1] = { "Edit note", function() ns.Dialog.Open({ mode = "edit", kind = row.kind, name = e.name, note = e.note }) end }
      if row.kind == "p" then
        local mine = Data.HasVote(e, ns.me)
        buttons[#buttons + 1] = { mine and "Withdraw vote" or "Add vote", act(ns.List.Vote, e.name, not mine) }
        buttons[#buttons + 1] = { "Bounty...", function() ns.Dialog.Open({ mode = "bounty", kind = "p", name = e.name }) end }
      end
    else
      buttons[#buttons + 1] = { "Restore", act(ns.List.Restore, row.kind, e.name) }
    end
  elseif row.kind == "k" then
    local member = store.kills[row.key]
    if member then
      lines[#lines + 1] = member.name .. color(fmt.MUTED, "  " .. member.total .. " kills of listed players")
      local list = {}
      for _, v in pairs(member.victims) do list[#list + 1] = v end
      table.sort(list, function(a, b)
        if a.count ~= b.count then return a.count > b.count end
        return a.name < b.name
      end)
      for i = 1, math.min(#list, 4) do
        local v = list[i]
        lines[#lines + 1] = ("%d x %s%s%s"):format(v.count, v.name, v.guild ~= "" and (" <" .. v.guild .. ">") or "", color(fmt.MUTED, "  last " .. ago(v.lastAt) .. (v.zone ~= "" and (" in " .. v.zone) or "")))
      end
    end
  elseif row.kind == "s" then
    local s = ns.List.sightings[row.key]
    if s then
      lines[#lines + 1] = ("%s%s %s by %s in %s, %s"):format(s.name, s.guild ~= "" and (" <" .. s.guild .. ">") or "", s.kind == "kill" and "killed" or "spotted", s.by, Data.Place(s.zone, s.sub), ago(s.at))
    end
  end
  return lines, buttons
end

function UI.Status()
  if not ns.store then return "The guild's list is not loaded yet." end
  local c = Data.Counts(ns.store)
  local where = ns.guild and ("<" .. ns.guild .. ">") or "No guild: this list stays on this character"
  local sync = ns.Comm.stats.lastSync > 0 and ("last change received " .. ago(ns.Comm.stats.lastSync)) or "nothing received yet"
  local queue = ns.Comm.QueueLength()
  return ("%s   %d players, %d guilds, %d removed   %d members with the addon heard this session   %s%s"):format(
    where, c.players, c.guilds, c.removed, ns.Comm.PeerCount(), sync, queue > 0 and ("   sending " .. queue) or "")
end

-- ---- widgets (shared with Dialog.lua) ----
local function fill(frame, r, g, b, a, layer)
  local t = frame:CreateTexture(nil, layer or "BACKGROUND")
  t:SetAllPoints(frame)
  t:SetColorTexture(r, g, b, a)
  return t
end
local function border(frame)
  for _, e in ipairs({ { "TOPLEFT", "TOPRIGHT", nil, 1 }, { "BOTTOMLEFT", "BOTTOMRIGHT", nil, 1 }, { "TOPLEFT", "BOTTOMLEFT", 1, nil }, { "TOPRIGHT", "BOTTOMRIGHT", 1, nil } }) do
    local t = frame:CreateTexture(nil, "BORDER")
    t:SetColorTexture(0.17, 0.19, 0.23, 1)
    t:SetPoint(e[1], frame, e[1])
    t:SetPoint(e[2], frame, e[2])
    if e[3] then t:SetWidth(e[3]) end
    if e[4] then t:SetHeight(e[4]) end
  end
end

function UI.Panel(name, width, height, strata)
  local f = CreateFrame("Frame", name, UIParent)
  f:SetSize(width, height)
  f:SetFrameStrata(strata or "MEDIUM")
  f:SetClampedToScreen(true)
  fill(f, 0.08, 0.09, 0.11, 0.94)
  border(f)
  f:EnableMouse(true)
  return f
end

function UI.Label(parent, text, font)
  local s = parent:CreateFontString(nil, "OVERLAY", font or "GameFontHighlightSmall")
  s:SetJustifyH("LEFT")
  if text then s:SetText(text) end
  return s
end

function UI.Button(parent, text, width, onClick)
  local b = CreateFrame("Button", nil, parent)
  b:SetSize(width, 20)
  b.bg = fill(b, 0.16, 0.18, 0.22, 1)
  border(b)
  b.label = UI.Label(b, text)
  b.label:SetPoint("CENTER")
  b:SetScript("OnEnter", function(self) self.bg:SetColorTexture(0.22, 0.25, 0.31, 1) end)
  b:SetScript("OnLeave", function(self) self.bg:SetColorTexture(0.16, 0.18, 0.22, 1) end)
  b:SetScript("OnClick", ns.Safe("click", function(self) onClick(self) end))
  function b:SetLabel(t) self.label:SetText(t) end
  return b
end

function UI.Edit(parent, width, height, multi)
  local e = CreateFrame("EditBox", nil, parent)
  e:SetSize(width, height)
  fill(e, 0.04, 0.05, 0.06, 1)
  border(e)
  e:SetAutoFocus(false)
  e:SetFontObject("ChatFontNormal")
  e:SetTextInsets(5, 5, 3, 3)
  if multi then e:SetMultiLine(true) end
  e:SetScript("OnEscapePressed", function(self)
    self:ClearFocus()
    if self.onEscape then self.onEscape() end
  end)
  return e
end

-- ---- the window ----
local ROWS, ROW_H, WIDTH, HEIGHT, PAD, COLS = 12, 18, 910, 490, 10, 9
local frame, tabs, headers, rowFrames, detailLines, detailButtons = nil, {}, {}, {}, {}, {}
local selected

local function draw()
  local rows = UI.Rows()
  local columns = UI.Columns()
  for _, tab in ipairs(tabs) do
    tab.bg:SetColorTexture(tab.view == UI.view and 0.26 or 0.16, tab.view == UI.view and 0.3 or 0.18, tab.view == UI.view and 0.38 or 0.22, 1)
  end
  local x = PAD
  for i = 1, COLS do
    local col = columns[i]
    local h = headers[i]
    if col then
      local title = col[1]
      if col[3] and UI.view == "players" then title = title .. (UI.sort == col[3] and " v" or "") end
      h.label:SetText(color(fmt.GOLD, title))
      h:SetPoint("TOPLEFT", frame, "TOPLEFT", x, -76)
      h:SetSize(col[2], 16)
      h.sort = UI.view == "players" and col[3] or nil
      h:Show()
      x = x + col[2]
    else
      h:Hide()
    end
  end
  UI.offset = math.max(0, math.min(UI.offset, math.max(0, #rows - ROWS)))
  local chosen
  for i = 1, ROWS do
    local row, rf = rows[i + UI.offset], rowFrames[i]
    if row then
      rf.row = row
      local isSelected = selected and selected.kind == row.kind and selected.key == row.key
      if isSelected then chosen = row end
      rf.bg:SetColorTexture(0.2, 0.24, 0.32, isSelected and 0.9 or (row.near and 0.35 or 0))
      local cx = 4
      for c = 1, COLS do
        local cell, col = rf.cells[c], columns[c]
        if col then
          cell:SetPoint("LEFT", rf, "LEFT", cx, 0)
          cell:SetWidth(col[2] - 6)
          cell:SetText(row.cells[c] or "")
          cell:Show()
          cx = cx + col[2]
        else
          cell:Hide()
        end
      end
      rf:Show()
    else
      rf.row = nil
      rf:Hide()
    end
  end
  if selected and not chosen then
    -- The selected row may have scrolled out of sight or changed view.
    for _, row in ipairs(rows) do
      if row.kind == selected.kind and row.key == selected.key then chosen = row break end
    end
  end
  local lines, buttons = UI.Detail(chosen)
  for i = 1, 6 do detailLines[i]:SetText(lines[i] or "") end
  for i = 1, 4 do
    local b, spec = detailButtons[i], buttons[i]
    if spec then
      b:SetLabel(spec[1])
      b.fn = spec[2]
      b:Show()
    else
      b:Hide()
    end
  end
  frame.here:SetText(color(fmt.GOLD, ns.List.HereLine() or ""))
  frame.prompt:SetLabel("Death prompt: " .. (ns.db.settings.prompt and "on" or "off"))
  local range = #rows > ROWS and ("   rows %d-%d of %d (scroll)"):format(UI.offset + 1, math.min(#rows, UI.offset + ROWS), #rows) or ""
  frame.status:SetText(color(fmt.MUTED, UI.Status() .. range))
end

local function fail(err)
  ns.Error("UI", err)
  if frame then frame:Hide() end
end

function UI.Refresh()
  if not frame or not frame:IsShown() then return end
  local ok, err = pcall(draw)
  if not ok then fail(err) end
end

function UI.Show(view)
  if view then UI.view, UI.offset, selected = view, 0, nil end
end

local function build()
  local saved = ns.db.settings.window
  frame = UI.Panel("PilsnerPatrolWindow", WIDTH, HEIGHT)
  frame:SetPoint(saved.point or "CENTER", UIParent, saved.relativePoint or "CENTER", saved.x or 0, saved.y or 0)
  frame:SetMovable(true)
  frame:RegisterForDrag("LeftButton")
  frame:SetScript("OnDragStart", function(self) self:StartMoving() end)
  frame:SetScript("OnDragStop", function(self)
    self:StopMovingOrSizing()
    local point, _, relativePoint, x, y = self:GetPoint(1)
    saved.point, saved.relativePoint, saved.x, saved.y = point, relativePoint, x, y
  end)
  if UISpecialFrames then table.insert(UISpecialFrames, "PilsnerPatrolWindow") end -- Escape closes

  local title = UI.Label(frame, color(fmt.GOLD, "PilsnerPatrol") .. color(fmt.MUTED, "  kill on sight"), "GameFontNormal")
  title:SetPoint("TOPLEFT", frame, "TOPLEFT", PAD, -8)
  local close = UI.Button(frame, "x", 20, function() frame:Hide() end)
  close:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -6, -5)
  frame.here = UI.Label(frame)
  frame.here:SetPoint("TOPLEFT", frame, "TOPLEFT", PAD, -28)

  local x = PAD
  for _, view in ipairs(UI.VIEWS) do
    local tab = UI.Button(frame, view[2], 84, function()
      UI.Show(view[1])
      UI.Refresh()
    end)
    tab.view = view[1]
    tab:SetScript("OnEnter", nil)
    tab:SetScript("OnLeave", nil)
    tab:SetPoint("TOPLEFT", frame, "TOPLEFT", x, -48)
    tabs[#tabs + 1] = tab
    x = x + 88
  end

  -- Adding: a name box and a button; both open the dialog.
  local add = UI.Button(frame, "Add...", 70, function() ns.Dialog.Open({ mode = "add", name = frame.name:GetText() ~= "" and frame.name:GetText() or nil }) end)
  add:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -PAD, -48)
  frame.name = UI.Edit(frame, 150, 20)
  frame.name:SetPoint("RIGHT", add, "LEFT", -6, 0)
  frame.name:SetScript("OnEnterPressed", ns.Safe("click", function(self)
    ns.Dialog.Open({ mode = "add", name = self:GetText() ~= "" and self:GetText() or nil })
    self:SetText("")
    self:ClearFocus()
  end))
  local hint = UI.Label(frame, color(fmt.MUTED, "Name (empty: your target)"))
  hint:SetPoint("RIGHT", frame.name, "LEFT", -6, 0)
  frame.prompt = UI.Button(frame, "", 130, function()
    ns.db.settings.prompt = not ns.db.settings.prompt
    UI.Refresh()
  end)
  frame.prompt:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -34, -5)

  for i = 1, COLS do
    local h = CreateFrame("Button", nil, frame)
    h.label = UI.Label(h)
    h.label:SetPoint("LEFT", h, "LEFT", 4, 0)
    h:SetScript("OnClick", ns.Safe("click", function(self)
      if self.sort then
        UI.sort = self.sort
        UI.Refresh()
      end
    end))
    headers[i] = h
  end
  for i = 1, ROWS do
    local rf = CreateFrame("Button", nil, frame)
    rf:SetSize(WIDTH - PAD * 2, ROW_H)
    rf:SetPoint("TOPLEFT", frame, "TOPLEFT", PAD, -94 - (i - 1) * ROW_H)
    rf.bg = fill(rf, 0.2, 0.24, 0.32, 0)
    rf.cells = {}
    for c = 1, COLS do
      rf.cells[c] = UI.Label(rf)
      rf.cells[c]:SetWordWrap(false)
    end
    rf:SetScript("OnClick", ns.Safe("click", function(self)
      selected = self.row and { kind = self.row.kind, key = self.row.key } or nil
      UI.Refresh()
    end))
    rowFrames[i] = rf
  end
  frame:EnableMouseWheel(true)
  frame:SetScript("OnMouseWheel", ns.Safe("scroll", function(_, delta)
    UI.offset = math.max(0, UI.offset - delta * 3)
    UI.Refresh()
  end))

  local top = -94 - ROWS * ROW_H - 8
  local strip = frame:CreateTexture(nil, "ARTWORK")
  strip:SetColorTexture(0.12, 0.13, 0.16, 1)
  strip:SetPoint("TOPLEFT", frame, "TOPLEFT", PAD, top)
  strip:SetSize(WIDTH - PAD * 2, 128)
  for i = 1, 6 do
    detailLines[i] = UI.Label(frame)
    detailLines[i]:SetPoint("TOPLEFT", frame, "TOPLEFT", PAD + 6, top - 6 - (i - 1) * 15)
    detailLines[i]:SetWidth(WIDTH - PAD * 2 - 12)
    detailLines[i]:SetWordWrap(false)
  end
  for i = 1, 4 do
    local b = UI.Button(frame, "", 110, function(self) if self.fn then self.fn() end UI.Refresh() end)
    b:SetPoint("TOPLEFT", frame, "TOPLEFT", PAD + 6 + (i - 1) * 116, top - 102)
    detailButtons[i] = b
  end
  frame.status = UI.Label(frame)
  frame.status:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", PAD, 8)
  frame.status:SetWidth(WIDTH - PAD * 2)
  frame.status:SetWordWrap(false)
  ns.Every(10, function() UI.Refresh() end)
  frame:Hide() -- a new frame is shown; UI.Toggle decides
end

function UI.Toggle(show, view)
  if not ns.db then return end
  if not frame then
    local ok, err = pcall(build)
    if not ok then return fail(err) end
  end
  if show == nil then show = not frame:IsShown() end
  if view then UI.Show(view) end
  if show then
    frame:Show()
    UI.Refresh()
  else
    frame:Hide()
  end
end
