-- Slash: /pp and /kos, and the key bindings. Shortcuts for what the window does.
local _, ns = ...
local Data = ns.Data
local Slash = {}
ns.Slash = Slash
local printf = ns.printf

local HELP = {
  "/pp: open or close the window. /pp add opens the Add dialog for your target.",
  "/pp add <note>: add your target (an enemy player) with a note. /pp add <name>: <note> adds by name (the colon ends the name). Without a target, /pp add <name> adds by name.",
  "/pp guild [<guild name>[: <note>]]: add a guild (no name: your target's guild).",
  "/pp remove <name>, /pp removeguild <name>, /pp restore <name> (within 60 days).",
  "/pp note <name>: <note> changes a note. /pp vote <name> and /pp unvote <name>: your vote.",
  "/pp bounty <name> <gold>: put your bounty on a listed player (whole gold; 0 withdraws it; without gold: show it). /pp bounties lists them.",
  "/pp nearby: the Nearby box on or off. /pp nearby lock, unlock, always, auto, reset.",
  "/pp killer [note]: add whoever killed you last. /pp here: who was seen in your zone.",
  "/pp list, /pp kills, /pp sync, /pp sound on|off, /pp spotted on|off, /pp prompt on|off|reset.",
  "/pp mute <member>, /pp unmute <member>: ignore a member's changes on this computer. /pp debug: sync and kill checks.",
}

-- "First Last: the note" -> name, note. Without a colon everything is the name.
local function split(rest)
  local quoted, after = rest:match('^"([^"]+)"%s*:?%s*(.*)$')
  if quoted then return quoted, after end
  local name, note = rest:match("^(.-)%s*:%s*(.*)$")
  if name and name ~= "" then return name, note end
  return rest, ""
end
Slash.Split = split

local function say(ok, text) if text then printf(text) end end

local function target()
  if ns.InInstance() then return nil end
  local info = ns.ReadUnit("target")
  if info and ns.Detect.Duelling(info.name) then return nil end
  if info then info.seen = true end
  return info
end

local function toggle(setting, word, rest)
  local s = ns.db.settings
  if rest == "on" then s[setting] = true elseif rest == "off" then s[setting] = false end
  printf(word .. " is " .. (s[setting] and "on" or "off") .. ".")
  if ns.UI.Refresh then ns.UI.Refresh() end
end

local commands = {}
function commands.add(rest)
  if rest == "" then return ns.Dialog.Open({ mode = "add" }) end
  -- "Name: note" (or a quoted name) is always by name; anything else is a note for the
  -- target when there is one, else a name.
  local info = not rest:find('^"') and not rest:find(":", 1, true) and target() or nil
  if info then return say(ns.List.AddPlayer(info, rest)) end
  local name, note = split(rest)
  say(ns.List.AddPlayer({ name = name }, note))
end
function commands.guild(rest)
  if rest == "" then
    local info = target()
    if not info or info.guild == "" then return printf("target an enemy player in a guild, or give the guild's name: /pp guild <name>") end
    return say(ns.List.AddGuild(info.guild, ""))
  end
  local name, note = split(rest)
  say(ns.List.AddGuild(name, note))
end
function commands.remove(rest) say(ns.List.Remove("p", rest)) end
function commands.removeguild(rest) say(ns.List.Remove("g", rest)) end
function commands.restore(rest)
  local ok, text = ns.List.Restore("p", rest)
  if not ok then
    local ok2, text2 = ns.List.Restore("g", rest)
    if ok2 then ok, text = ok2, text2 end
  end
  say(ok, text)
end
function commands.note(rest)
  local name, note = split(rest)
  local ok, text = ns.List.SetNote("p", name, note)
  if not ok then
    local ok2, text2 = ns.List.SetNote("g", name, note)
    if ok2 then ok, text = ok2, text2 end
  end
  say(ok, text)
end
function commands.vote(rest) say(ns.List.Vote(rest, true)) end
function commands.unvote(rest) say(ns.List.Vote(rest, false)) end
-- "First Last 25", "First Last: 25g", "First Last" (show). Names hold no digits.
function commands.bounty(rest)
  local name, gold = rest:match("^(.-)%s*[:%s]%s*(%d+)%s*[gG]?$")
  if not name or name == "" then
    name = rest:gsub("%s*:%s*$", "")
    if name == "" then return printf("/pp bounty <name> <gold> puts your bounty on a listed player; 0 withdraws it.") end
    local entry = ns.store and Data.FindPlayer(ns.store, name)
    if not entry then return printf("'" .. name .. "' is not on the list.") end
    return printf(entry.name .. ": " .. (Data.BountyText(entry) or "no bounty."))
  end
  say(ns.List.Bounty(name:gsub('^"(.*)"$', "%1"), tonumber(gold)))
end
function commands.bounties()
  if not ns.store then return printf("the guild's list is not loaded yet.") end
  local list = {}
  for _, e in pairs(ns.store.players) do
    if e.status == "active" and Data.Bounty(e) > 0 then list[#list + 1] = e end
  end
  if #list == 0 then return printf("no bounties. /pp bounty <name> <gold> puts one on a listed player.") end
  table.sort(list, function(a, b)
    local ta, tb = Data.Bounty(a), Data.Bounty(b)
    if ta ~= tb then return ta > tb end
    return a.name < b.name
  end)
  printf(#list .. (#list == 1 and " bounty" or " bounties") .. (#list > 15 and " (the 15 highest):" or ":"))
  for i = 1, math.min(#list, 15) do print("  " .. list[i].name .. ": " .. Data.BountyText(list[i])) end
end
function commands.nearby(rest) printf(ns.Nearby.Command(rest:lower())) end
function commands.killer(rest)
  local killer = ns.Death.last
  if not killer then return printf("no player is known to have killed you this session.") end
  local first = (ns.me or ""):match("^(%S+)") or "me"
  say(ns.List.AddPlayer({ name = killer.name, guid = killer.guid, class = killer.class, level = killer.level, guild = killer.guild }, rest ~= "" and rest or ("Killed " .. first)))
end
function commands.here() printf(ns.List.HereLine() or "your zone is not known.") end
function commands.list()
  if not ns.store then return printf("the guild's list is not loaded yet.") end
  local rows = ns.UI.Rows("players")
  printf(#rows .. " players on the list" .. (#rows > 15 and " (the first 15):" or ":"))
  for i = 1, math.min(#rows, 15) do
    local e = ns.store.players[rows[i].key]
    local seen = ns.List.LastSeen(e, true)
    print(("  %s%s  %s  %s%s"):format(e.name, e.guild ~= "" and (" <" .. e.guild .. ">") or "", ns.UI.HeatText(Data.Heat(e)), e.note, seen and ("  (seen " .. seen .. ")") or ""))
  end
  local guilds = ns.UI.Rows("guilds")
  if #guilds > 0 then
    local names = {}
    for _, row in ipairs(guilds) do names[#names + 1] = "<" .. ns.store.guilds[row.key].name .. ">" end
    printf("guilds: " .. table.concat(names, ", "))
  end
end
function commands.kills()
  if not ns.store then return end
  local board = Data.Leaderboard(ns.store)
  if #board == 0 then return printf("no kills of listed players counted yet.") end
  for i = 1, math.min(#board, 10) do printf(("%d. %s: %d"):format(i, board[i].name, board[i].total)) end
end
function commands.sync() say(ns.Comm.SyncNow()) end
function commands.sound(rest) toggle("sound", "the alert sound", rest) end
function commands.spotted(rest) toggle("spotted", "chat lines for sightings and kills", rest) end
function commands.prompt(rest)
  if type(rest) == "string" and rest:lower():match("^%s*reset") then
    if ns.Prompt and ns.Prompt.Reset then ns.Prompt.Reset() end
    ns.printf("the prompt is back in its place under the release box. Drag it to move it.")
    return
  end
  toggle("prompt", "the prompt after being killed by a player", rest)
end
function commands.mute(rest)
  local muted = ns.db.settings.muted
  if rest == "" then
    local names = {}
    for _, name in pairs(muted) do names[#names + 1] = name end
    table.sort(names)
    return printf(#names > 0 and ("muted: " .. table.concat(names, ", ")) or "nobody is muted. /pp mute <member> ignores that member's changes here.")
  end
  muted[Data.Key(rest)] = Data.Clean(rest)
  printf(Data.Clean(rest) .. "'s changes are ignored on this computer from now on (what they changed before stays).")
end
function commands.unmute(rest)
  ns.db.settings.muted[Data.Key(rest)] = nil
  printf(Data.Clean(rest) .. " is no longer muted.")
end
function commands.debug()
  local d, stats = ns.db.debug, ns.Comm.stats
  local function row(t) return t and (t[2] .. " (" .. tostring(t[3]) .. ")") or "not tried yet" end
  printf(("debug: you are [%s] in guild [%s]; sent %d, received %d, dropped %d, queue %d."):format(tostring(ns.me), tostring(ns.guild), stats.sent, stats.received, stats.dropped, ns.Comm.QueueLength()))
  printf("debug: result of the last send: " .. tostring(stats.lastResult) .. "; a send in combat: " .. row(d.combatSend) .. "; a send in an instance: " .. row(d.instanceSend) .. ".")
  printf("debug: the next addon message received (your own too: try /pp sync) will be printed with its sender and the roster names it is compared with.")
  ns.Comm.probe = true
  if #ns.Kills.log == 0 then
    printf("debug: no kill decisions yet.")
  else
    for _, line in ipairs(ns.Kills.log) do printf("debug kill: " .. line) end
  end
  if #ns.db.errors > 0 then
    local last = ns.db.errors[#ns.db.errors]
    printf(("debug: %d errors recorded; the last: %s: %s"):format(#ns.db.errors, tostring(last[2]), tostring(last[3])))
  end
end
function commands.help() for _, line in ipairs(HELP) do printf(line) end end

function Slash.Run(msg)
  if not ns.db then return end
  local command, rest = (msg or ""):match("^%s*(%S+)%s*(.-)%s*$")
  if not command then return ns.UI.Toggle() end
  local fn = commands[command:lower()]
  if not fn then return printf("unknown command '" .. command .. "'. /pp help lists them.") end
  fn(rest)
end

SLASH_PILSNERPATROL1, SLASH_PILSNERPATROL2 = "/pp", "/kos"
SlashCmdList.PILSNERPATROL = ns.Safe("slash", Slash.Run)

-- Key bindings (Bindings.xml).
BINDING_HEADER_PILSNERPATROL = "PilsnerPatrol"
BINDING_NAME_PILSNERPATROL_ADDTARGET = "Add target to kill on sight"
BINDING_NAME_PILSNERPATROL_WINDOW = "Open the kill-on-sight list"
PilsnerPatrol_AddTarget = ns.Safe("binding", function() ns.Dialog.Open({ mode = "add" }) end)
PilsnerPatrol_Toggle = ns.Safe("binding", function() ns.UI.Toggle() end)
