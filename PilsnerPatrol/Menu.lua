-- Menu: "Add to kill on sight" / "Remove from kill on sight" in the right-click menu of an
-- enemy player, through Menu.ModifyMenu when the client has it. The menu is only touched
-- for an enemy player whose name can be read: on a secret unit (inside an instance) an
-- added entry would taint Blizzard's own layout code, and with the Gamepad UI on an added
-- entry freezes the menu (both found by the social_diary addon's author; the approach is
-- theirs, the code is ours).
local _, ns = ...
local Data = ns.Data

local TAGS = { "MENU_UNIT_ENEMY_PLAYER", "MENU_UNIT_TARGET", "MENU_UNIT_FOCUS", "MENU_UNIT_PLAYER" }

local function gamepad()
  local util = InputUtil
  if util and type(util.IsGamepadUIEnabled) == "function" then
    local ok, on = pcall(util.IsGamepadUIEnabled)
    if ok then return on and true or false end
  end
  local get = (C_CVar and C_CVar.GetCVar) or GetCVar
  local ok, style = pcall(get or error, "InputDeviceInterfaceStyle")
  return ok and style == "1"
end

local function onMenu(_, root, context)
  if not ns.store or not context or not root or ns.InInstance() or gamepad() then return end
  local unit = ns.str(context.unit)
  if not unit then return end
  if issecretvalue and issecretvalue(UnitGUID(unit)) then return end
  local info = ns.ReadUnit(unit)
  if not info then return end
  local entry = Data.FindPlayer(ns.store, info.name, info.guid)
  root:CreateDivider()
  if entry then
    root:CreateButton("Remove from kill on sight", ns.Safe("menu", function()
      local _, text = ns.List.Remove("p", entry.name)
      ns.printf(text)
    end))
    root:CreateButton("Set a bounty...", ns.Safe("menu", function() ns.Dialog.Open({ mode = "bounty", kind = "p", name = entry.name }) end))
  else
    info.seen = true
    root:CreateButton("Add to kill on sight", ns.Safe("menu", function()
      ns.Dialog.Open({ mode = "add", kind = "p", name = info.name, guid = info.guid, class = info.class, level = info.level, guild = info.guild, seen = true })
    end))
  end
end

if Menu and Menu.ModifyMenu then
  for _, tag in ipairs(TAGS) do
    pcall(Menu.ModifyMenu, tag, ns.Safe("menu", onMenu))
  end
end
