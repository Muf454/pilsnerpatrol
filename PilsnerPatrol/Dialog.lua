-- Dialog: the small Add / Edit note / Bounty dialog, and the prompt after being killed by a player.
-- Same plain look as the window. What the dialog holds and does is in Dialog.Model, .Room,
-- .Fit, .Describe and .Submit, which the tests use without a frame.
local _, ns = ...
local Data = ns.Data
local Dialog = {}
ns.Dialog = Dialog
local UI, fmt = ns.UI, ns.fmt
local color = fmt.color

-- What the dialog starts with. opts: mode ("add" | "edit" | "bounty"), kind ("p" | "g"), name, note,
-- guid, class, level, guild, seen. An add without a name takes the current target when it
-- is an enemy player (never inside an instance).
function Dialog.Model(opts)
  opts = opts or {}
  local m = {
    mode = opts.mode or "add", kind = opts.kind or "p", name = Data.Clean(opts.name or ""), note = opts.note or "",
    guid = opts.guid or "", class = opts.class or "", level = opts.level or 0, guild = opts.guild or "", seen = opts.seen or false,
  }
  if m.mode == "add" and m.name == "" and not ns.InInstance() then
    local info = ns.ReadUnit("target")
    if info and not ns.Detect.Duelling(info.name) then
      m.name, m.guid, m.class, m.level, m.guild, m.seen = info.name, info.guid, info.class, info.level, info.guild, true
    end
  end
  m.unitName = m.name -- what was read off the unit belongs to this name only
  if m.kind == "g" and m.mode == "add" and opts.name == nil then m.name = m.guild end
  -- Already listed: the add is a vote, and the note can be changed.
  local entry = m.kind == "p" and ns.store and Data.FindPlayer(ns.store, m.name)
  if entry and m.mode == "add" and m.note == "" then m.note = entry.note end
  -- The gold box: this member's own pledge when the player is listed.
  local mine = entry and entry.bounties and entry.bounties[Data.Key(ns.me or "")]
  m.gold = (mine and mine.gold > 0) and tostring(mine.gold) or ""
  return m
end

-- What the gold box holds as a number: 0 when empty, nil when it is not 0 to 9999 whole gold.
function Dialog.Gold(text)
  text = (text or ""):gsub("%s", ""):gsub("[gG]$", "")
  if text == "" then return 0 end
  if not text:match("^%d+$") or #text > 4 then return nil end
  return tonumber(text)
end

-- The read-only line under the name: what is known, and whether they are listed already.
function Dialog.Describe(m, name, kind)
  name, kind = name or m.name, kind or m.kind
  local parts = {}
  if kind == "p" then
    local same = Data.Key(name) == Data.Key(m.unitName or "")
    if same and m.level > 0 then parts[#parts + 1] = "Level " .. m.level end
    if same and m.class ~= "" then parts[#parts + 1] = m.class:sub(1, 1) .. m.class:sub(2):lower() end
    if same and m.guild ~= "" then parts[#parts + 1] = "<" .. m.guild .. ">" end
    local entry = ns.store and Data.FindPlayer(ns.store, name)
    if entry and m.mode == "add" then
      parts[#parts + 1] = ns.List.ListedBy(entry) .. (Data.HasVote(entry, ns.me) and "" or ": add your vote")
      local seen = ns.List.LastSeen(entry)
      if seen then parts[#parts + 1] = "Last seen: " .. seen end
    end
    if m.mode == "bounty" then
      if not entry then return "Not on the list: add them first." end
      return (Data.BountyText(entry) or "No bounty yet.") .. "  Yours: whole gold, 1 to " .. Data.GOLD_MAX .. "; 0 or empty withdraws it. A pledge only: you pay it by hand."
    end
  else
    local entry = ns.store and Data.FindGuild(ns.store, name)
    if entry and m.mode == "add" then parts[#parts + 1] = "Already listed by " .. entry.addedBy end
  end
  return table.concat(parts, "  ")
end

-- How many bytes of note fit one message for this entry.
function Dialog.Room(m, name, kind)
  name, kind = name or m.name, kind or m.kind
  local bag = ns.store and (kind == "g" and ns.store.guilds or ns.store.players)
  local entry = bag and bag[Data.Key(name)]
  return Data.NoteRoom(kind, name, entry and entry.addedBy or ns.me, entry and entry.class or m.class)
end

-- The note as it will be kept, and how many bytes are left.
function Dialog.Fit(m, text, name, kind) return Data.Fit(text or "", Dialog.Room(m, name, kind)) end

-- `gold`: the gold box's text. In an add it is optional and only for a player.
function Dialog.Submit(m, name, note, kind, gold)
  name, kind = Data.Clean(name or m.name), kind or m.kind
  local amount = Dialog.Gold(gold or m.gold or "")
  if m.mode == "bounty" then
    if not amount then return false, "a bounty is 1 to " .. Data.GOLD_MAX .. " gold, whole gold only." end
    return ns.List.Bounty(name, amount)
  end
  note = Dialog.Fit(m, note or m.note, name, kind)
  if m.mode == "edit" then return ns.List.SetNote(kind, name, note) end
  if kind == "g" then return ns.List.AddGuild(name, note) end
  if not amount then return false, "a bounty is 1 to " .. Data.GOLD_MAX .. " gold, whole gold only (leave the box empty for none)." end
  local info = { name = name }
  if Data.Key(name) == Data.Key(m.unitName or "") then
    info.guid, info.class, info.level, info.guild, info.seen = m.guid, m.class, m.level, m.guild, m.seen
  end
  local ok, text, what = ns.List.AddPlayer(info, note)
  if ok and amount > 0 then
    -- Added (or voted for) and pledged in one go. An empty box leaves an old pledge alone.
    local _, more, pledged = ns.List.Bounty(name, amount)
    if pledged then text = text .. " " .. more:sub(1, 1):upper() .. more:sub(2) end
  end
  return ok, text, what
end

-- ---- the frame ----
local frame, model, kind

local function update()
  local name = frame.name:GetText() or ""
  local raw = frame.note:GetText() or ""
  local fitted, left = Dialog.Fit(model, raw, name, kind)
  if #Data.Escape(Data.Clean(raw, 400)) > Dialog.Room(model, name, kind) and fitted ~= raw then
    frame.note:SetText(fitted) -- over the limit: cut to what fits
  end
  frame.left:SetText(color(left <= 5 and fmt.BAD or fmt.MUTED, left .. " left"))
  frame.info:SetText(color(fmt.MUTED, Dialog.Describe(model, name, kind)))
  frame.player.bg:SetColorTexture(kind == "p" and 0.26 or 0.16, kind == "p" and 0.3 or 0.18, kind == "p" and 0.38 or 0.22, 1)
  frame.guild.bg:SetColorTexture(kind == "g" and 0.26 or 0.16, kind == "g" and 0.3 or 0.18, kind == "g" and 0.38 or 0.22, 1)
  local listed = model.mode == "add" and kind == "p" and ns.store and Data.FindPlayer(ns.store, name)
  frame.ok:SetLabel(model.mode == "edit" and "Save" or (model.mode == "bounty" and "Set bounty" or (listed and "Add vote" or "Add")))
  local bounty = model.mode == "bounty"
  frame.note:SetShown(not bounty)
  frame.noteLabel:SetShown(not bounty)
  frame.left:SetShown(not bounty)
  local gold = bounty or (model.mode == "add" and kind == "p")
  frame.gold:SetShown(gold)
  frame.goldLabel:SetShown(gold)
  frame.goldLabel:SetText(color(fmt.MUTED, bounty and "Your bounty (gold)" or "Bounty (gold, optional)"))
end

local function submit()
  local ok, text = Dialog.Submit(model, frame.name:GetText(), frame.note:GetText(), kind, frame.gold:GetText())
  if text then ns.printf(text) end
  if ok then frame:Hide() end
end

local function setKind(k)
  if model.mode ~= "add" then return end
  if k == "g" and kind ~= "g" and model.guild ~= "" then frame.name:SetText(model.guild) end
  if k == "p" and kind ~= "p" and model.unitName ~= "" then frame.name:SetText(model.unitName) end
  kind = k
  update()
end

local function build()
  frame = UI.Panel("PilsnerPatrolDialog", 380, 292, "DIALOG")
  frame:SetPoint("CENTER", UIParent, "CENTER", 0, 80)
  frame:SetMovable(true)
  frame:RegisterForDrag("LeftButton")
  frame:SetScript("OnDragStart", function(self) self:StartMoving() end)
  frame:SetScript("OnDragStop", function(self) self:StopMovingOrSizing() end)
  if UISpecialFrames then table.insert(UISpecialFrames, "PilsnerPatrolDialog") end
  frame.title = UI.Label(frame, "", "GameFontNormal")
  frame.title:SetPoint("TOPLEFT", frame, "TOPLEFT", 12, -10)

  local label = UI.Label(frame, color(fmt.MUTED, "Name"))
  label:SetPoint("TOPLEFT", frame, "TOPLEFT", 12, -36)
  frame.name = UI.Edit(frame, 220, 22)
  frame.name:SetPoint("TOPLEFT", frame, "TOPLEFT", 12, -50)
  frame.name.onEscape = function() frame:Hide() end
  frame.name:SetScript("OnEnterPressed", function() frame.note:SetFocus() end)
  frame.name:SetScript("OnTextChanged", ns.Safe("dialog", function() update() end))
  frame.player = UI.Button(frame, "Player", 64, function() setKind("p") end)
  frame.player:SetPoint("LEFT", frame.name, "RIGHT", 8, 0)
  frame.player:SetScript("OnEnter", nil)
  frame.player:SetScript("OnLeave", nil)
  frame.guild = UI.Button(frame, "Guild", 58, function() setKind("g") end)
  frame.guild:SetPoint("LEFT", frame.player, "RIGHT", 4, 0)
  frame.guild:SetScript("OnEnter", nil)
  frame.guild:SetScript("OnLeave", nil)

  frame.info = UI.Label(frame)
  frame.info:SetPoint("TOPLEFT", frame, "TOPLEFT", 12, -78)
  frame.info:SetWidth(356)
  frame.info:SetHeight(28)

  local noteLabel = UI.Label(frame, color(fmt.MUTED, "Note (everyone in the guild sees it and may change it)"))
  noteLabel:SetPoint("TOPLEFT", frame, "TOPLEFT", 12, -112)
  frame.noteLabel = noteLabel
  frame.note = UI.Edit(frame, 356, 84, true)
  frame.note:SetPoint("TOPLEFT", frame, "TOPLEFT", 12, -126)
  frame.note.onEscape = function() frame:Hide() end
  frame.note:SetScript("OnTextChanged", ns.Safe("dialog", function() update() end))
  frame.left = UI.Label(frame)
  frame.left:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -12, -214)
  -- The bounty: a pledge in whole gold. Under the note in an add, alone in the bounty mode.
  frame.goldLabel = UI.Label(frame)
  frame.goldLabel:SetPoint("TOPLEFT", frame, "TOPLEFT", 12, -232)
  frame.gold = UI.Edit(frame, 60, 22)
  frame.gold:SetPoint("TOPLEFT", frame, "TOPLEFT", 150, -227)
  frame.gold.onEscape = function() frame:Hide() end
  frame.gold:SetScript("OnEnterPressed", ns.Safe("dialog", function() submit() end))
  if frame.gold.SetNumeric then frame.gold:SetNumeric(true) end
  if frame.gold.SetMaxLetters then frame.gold:SetMaxLetters(4) end

  frame.ok = UI.Button(frame, "Add", 90, submit)
  frame.ok:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", 12, 12)
  local cancel = UI.Button(frame, "Cancel", 90, function() frame:Hide() end)
  cancel:SetPoint("LEFT", frame.ok, "RIGHT", 8, 0)
end

function Dialog.Open(opts)
  if not ns.db then return end
  if not ns.store then return ns.printf("the guild's list is not loaded yet. Try again in a moment.") end
  local ok, err = pcall(function()
    if not frame then build() end
    model = Dialog.Model(opts)
    kind = model.kind
    frame.title:SetText(color(fmt.GOLD, model.mode == "edit" and "Edit note" or (model.mode == "bounty" and "Bounty" or "Add to kill on sight")))
    frame.name:SetText(model.name)
    frame.name:SetEnabled(model.mode == "add")
    frame.note:SetText(model.note)
    frame.gold:SetText(model.gold)
    frame.player:SetShown(model.mode == "add")
    frame.guild:SetShown(model.mode == "add")
    frame:Show()
    update()
    if model.mode == "bounty" then frame.gold:SetFocus() elseif model.name == "" then frame.name:SetFocus() else frame.note:SetFocus() end
  end)
  if not ok then
    ns.Error("Dialog", err)
    if frame then frame:Hide() end
  end
end

-- ---- the death prompt ----
-- A small strip near the top of the screen. It takes no keys and blocks nothing; it goes
-- away after 30 seconds, on release or resurrection, or on Dismiss.
local Prompt = {}
ns.Prompt = Prompt
local strip

function Prompt.Hide()
  Prompt.model = nil
  if strip then strip:Hide() end
end

-- Where the prompt sits: where he dragged it to (an offset from the middle of the screen), else below the
-- game's death box.
Prompt.DEFAULT = { "TOP", 0, -340 }
function Prompt.Place(f)
  f = f or strip
  if not f then return end
  local at = ns.db and ns.db.settings and ns.db.settings.promptAt
  f:ClearAllPoints()
  if type(at) == "table" and type(at[1]) == "number" and type(at[2]) == "number" then
    f:SetPoint("CENTER", UIParent, "CENTER", at[1], at[2])
  else
    f:SetPoint(Prompt.DEFAULT[1], UIParent, Prompt.DEFAULT[1], Prompt.DEFAULT[2], Prompt.DEFAULT[3])
  end
end
function Prompt.Reset()
  if ns.db and ns.db.settings then ns.db.settings.promptAt = nil end
  Prompt.Place()
end

function Prompt.Show(m)
  Prompt.model = m
  local shown = ns.Clock()
  Prompt.shownAt = shown
  ns.After(ns.Death.PROMPT_SECONDS, function() if Prompt.shownAt == shown then Prompt.Hide() end end)
  local ok, err = pcall(function()
    if not strip then
      strip = UI.Panel("PilsnerPatrolPrompt", 460, 62, "HIGH")
      -- Under the game's own "Release Spirit" box, which sits near the top and covered it (seen 2026-11-19);
      -- he can drag it, and where he leaves it is kept (/pp prompt reset puts it back).
      Prompt.Place(strip)
      strip:SetMovable(true)
      strip:EnableMouse(true)
      strip:SetClampedToScreen(true)
      strip:RegisterForDrag("LeftButton")
      strip:SetScript("OnDragStart", function(self) self:StartMoving() end)
      strip:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        local ok, x, y = pcall(function() return self:GetCenter() end)
        local okP, px, py = pcall(function() return UIParent:GetCenter() end)
        if ok and okP and type(x) == "number" and type(px) == "number" then
          ns.db.settings.promptAt = { math.floor(x - px + 0.5), math.floor(y - py + 0.5) }
        end
      end)
      strip.text = UI.Label(strip)
      strip.text:SetPoint("TOPLEFT", strip, "TOPLEFT", 12, -10)
      strip.text:SetWidth(436)
      strip.action = UI.Button(strip, "Add", 100, function() Prompt.Act() end)
      strip.action:SetPoint("BOTTOMLEFT", strip, "BOTTOMLEFT", 12, 8)
      local dismiss = UI.Button(strip, "Dismiss", 100, function() Prompt.Hide() end)
      dismiss:SetPoint("LEFT", strip.action, "RIGHT", 8, 0)
    end
    strip.text:SetText(m.text)
    strip.action:SetLabel(m.action)
    strip:Show()
  end)
  if not ok then ns.Error("Prompt", err) end
end

-- The prompt's first button: open the dialog, filled in. The add is the player's click there.
function Prompt.Act()
  local m = Prompt.model
  Prompt.Hide()
  if m then Dialog.Open(m.open) end
end
