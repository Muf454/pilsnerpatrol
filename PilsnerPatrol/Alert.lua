-- Alert: what the player sees and hears when a listed player comes into view, and the
-- line in a listed player's tooltip. Display and sound only.
local _, ns = ...
local Data = ns.Data
local Alert = {}
ns.Alert = Alert
table.insert(ns.modules, Alert)
local fmt = ns.fmt

local function votes(n) return n == 1 and "1 vote" or (n .. " votes") end

-- "KoS (Hunted, 12 votes, bounty 40g): Name <Guild>: note (added by X)"
function Alert.Text(info, match)
  local e = match.entry
  local who = info.name .. (info.guild ~= "" and (" <" .. info.guild .. ">") or "")
  local note = e.note ~= "" and (": " .. e.note) or ""
  local by = e.addedBy ~= "" and (" (added by " .. e.addedBy .. ")") or ""
  if match.kind == "guild" then return "KoS guild: " .. who .. note .. by end
  local tier = Data.Tier(match.heat)
  local bounty = Data.Bounty(e)
  return ("KoS (%s, %s%s): %s%s%s"):format(tier.name, votes(match.heat), bounty > 0 and (", bounty " .. bounty .. "g") or "", who, note, by)
end

local banner
local function showBanner(text, hex)
  if not banner then
    banner = CreateFrame("Frame", nil, UIParent)
    banner:SetSize(900, 40)
    banner:SetPoint("TOP", UIParent, "TOP", 0, -150)
    banner:SetFrameStrata("HIGH")
    banner.text = banner:CreateFontString(nil, "OVERLAY", "GameFontNormalHuge")
    banner.text:SetPoint("CENTER")
  end
  banner.text:SetText(fmt.color(hex, text))
  banner:Show()
  local shown = ns.Clock()
  banner.shown = shown
  ns.After(5, function() if banner.shown == shown then banner:Hide() end end)
end

local function sound(strong)
  if not ns.db.settings.sound or not PlaySound then return end
  local kit = SOUNDKIT or {}
  if not pcall(PlaySound, kit.RAID_WARNING or 8959, "Master") then pcall(PlaySound, 8959) end
  -- Hunted and above: a second, harsher sound on top.
  if strong then pcall(PlaySound, kit.ALARM_CLOCK_WARNING_3 or kit.READY_CHECK or 8960, "Master") end
end

function Alert.Fire(info, match)
  local text = Alert.Text(info, match)
  local tier = match.kind == "player" and Data.Tier(match.heat) or Data.Tier(1)
  sound(tier.strong)
  local shown = false
  if RaidNotice_AddMessage and RaidWarningFrame and ChatTypeInfo and ChatTypeInfo["RAID_WARNING"] then
    shown = pcall(RaidNotice_AddMessage, RaidWarningFrame, text, ChatTypeInfo["RAID_WARNING"])
  end
  if not shown and UIErrorsFrame and UIErrorsFrame.AddMessage then
    shown = pcall(UIErrorsFrame.AddMessage, UIErrorsFrame, text, 1, 0.1, 0.1)
  end
  if tier.strong then pcall(showBanner, tier.name:upper() .. ": " .. info.name, tier.hex) end
  ns.printf(fmt.color(tier.strong and tier.hex or fmt.RED, text))
  Alert.last = text
end

-- The tooltip's lines for what was read off a unit: { { text, r, g, b } ... } or nil.
function Alert.TooltipLines(info)
  local match = ns.Detect.Match(info)
  if not match then return nil end
  local e = match.entry
  local note = e.note ~= "" and (": " .. Data.Cut(e.note, 60) .. (#e.note > 60 and "..." or "")) or ""
  local by = e.addedBy ~= "" and (" (by " .. e.addedBy .. ")") or ""
  if match.kind == "guild" then
    return { { "KoS guild" .. note .. by, 1, 0.2, 0.2 } }
  end
  local tier = Data.Tier(match.heat)
  local bounty = Data.Bounty(e)
  local lines = { { ("Kill on sight (%s, %s)%s%s%s"):format(tier.name, votes(match.heat), bounty > 0 and (" \194\183 bounty " .. bounty .. "g") or "", note, by), 1, 0.2, 0.2 } }
  if bounty > 0 then lines[#lines + 1] = { Data.BountyText(e), 0.91, 0.71, 0.3 } end
  local seen = ns.List.LastSeen(e)
  if seen then lines[#lines + 1] = { "Last seen: " .. seen, 0.75, 0.75, 0.75 } end
  local _, killed = Data.KillersOf(ns.store, match.key)
  if killed > 0 then lines[#lines + 1] = { "Killed by your guild: " .. killed .. (killed == 1 and " time" or " times"), 0.75, 0.75, 0.75 } end
  return lines
end

local function onTooltip(tooltip)
  if not ns.store or ns.InInstance() then return end
  if tooltip ~= GameTooltip or not tooltip.AddLine then return end
  local unit
  if tooltip.GetUnit then
    local ok, _, token = pcall(tooltip.GetUnit, tooltip)
    if ok then unit = ns.str(token) end
  end
  local info = ns.ReadUnit(unit or "mouseover", true)
  local lines = info and Alert.TooltipLines(info)
  if not lines then return end
  for _, line in ipairs(lines) do tooltip:AddLine(line[1], line[2], line[3], line[4]) end
  if tooltip.Show then tooltip:Show() end
end

function Alert.OnLogin()
  local hook = ns.Safe("tooltip", onTooltip)
  if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and Enum and Enum.TooltipDataType and Enum.TooltipDataType.Unit then
    pcall(TooltipDataProcessor.AddTooltipPostCall, Enum.TooltipDataType.Unit, hook)
  elseif GameTooltip and GameTooltip.HookScript then
    pcall(GameTooltip.HookScript, GameTooltip, "OnTooltipSetUnit", hook)
  end
end
