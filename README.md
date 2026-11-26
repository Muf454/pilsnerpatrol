# PilsnerPatrol

A kill-on-sight list for World of Warcraft: Forever that your whole guild shares. Put an enemy player or an enemy guild on the list, and every guild member with the addon gets an alert when one of them comes into view, sees where they were last seen, and can add a vote. Version 0.1.2, Interface 16001.

Everyone in the guild may add, change and remove entries. Each guild has its own list; an alt in another guild keeps a separate one. Nothing leaves the game: the list is shared through the guild's addon channel only.

## What it does

- **The list.** Enemy players (by full name: Forever names can be "First Last") and enemy guilds, each with a note, who added it and who changed it last.
- **Alerts.** When a listed player, or a member of a listed guild, shows up on a nameplate, as your target or under your mouse: a sound, a raid-warning style line ("KoS (Marked, 1 vote): Name <Guild>: note (added by X)") and a line in chat. At most once per player per minute.
- **Heat.** Adding someone who is already listed adds your vote. The number of members behind an entry is its heat: 1 Marked, 3 Wanted, 10 Hunted, 20 Most wanted (the thresholds are `Data.TIERS` in `Data.lua`). Hunted and above get a second sound and a large banner. You can take your vote back.
- **Last seen.** Zone, subzone, time and who saw them, shared with the guild and shown in the list, the tooltip and the entry's details. `/pp here` and the top line of the window list the targets seen in your zone in the last 30 minutes.
- **Sightings.** When you spot a listed player the guild sees "Name spotted in Booty Bay, Stranglethorn Vale by You, just now" (at most once per player per two minutes for the whole guild).
- **Tooltip.** "Kill on sight (Hunted, 12 votes): note (by X)" and "Last seen: ..." on a listed player; "KoS guild" on a member of a listed guild.
- **Killed by a player.** After a death in the open world a small prompt offers to add whoever killed you. It never adds by itself, and it goes away after 30 seconds or when you release.
- **Kills.** Your kills of listed players are counted and shared as a guild leaderboard (see "How reliable is the kill count").
- **Target box.** A small window that lists the listed players detected around you right now (nameplate, target, mouseover), newest first, at most five, each name in its heat colour with how long ago it was seen. **Click a name to target that player.** A name goes a minute after it was last seen (it stays while their nameplate shows). It opens by itself when a listed player is detected and hides when nobody is near; drag it by its title. In combat the list is frozen: the names stay clickable, a player who shows up in combat waits grey ("after combat"), one who left stays grey ("gone") while a click would still target them, and everything is put in order when combat ends.
- **Expiry.** A player entry that nobody has renewed for 30 days (seen, voted for, changed or added again) expires. Guild entries stay. A removed or expired entry can be restored for 60 days.

## Using it

Open the window with `/pp` (or `/kos`, or the key binding "Open the kill-on-sight list").

- **Add:** the "Add..." button, the key binding "Add target to kill on sight" (Options > Keybindings > AddOns), or right-click an enemy player > "Add to kill on sight". The dialog is filled in from your target; type a note (it shows how many characters are left: the note has to fit one message) and press Add.
- **Tabs:** Players (click the Name, Heat or Last seen heading to sort), Guilds, Sightings (this session; the ones in your zone are highlighted), Kills (the leaderboard) and Removed.
- **A row's details:** click the row. Buttons: Remove, Edit note, Add vote / Withdraw vote, or Restore.

### Commands

| Command | What it does |
| --- | --- |
| `/pp` | Open or close the window |
| `/pp add` | Open the Add dialog (filled in from your target) |
| `/pp add <note>` | Add your target, an enemy player, with a note |
| `/pp add <name>: <note>` | Add by name (the colon ends the name; `/pp add <name>` works without a target) |
| `/pp guild` / `/pp guild <guild>: <note>` | Add your target's guild, or a guild by name |
| `/pp remove <name>`, `/pp removeguild <guild>` | Remove an entry |
| `/pp restore <name>` | Bring back a removed or expired entry (within 60 days) |
| `/pp note <name>: <note>` | Change a note |
| `/pp vote <name>`, `/pp unvote <name>` | Your vote |
| `/pp box` | Open or close the target box (also a key binding) |
| `/pp box auto on\|off` | Open the target box by itself when a listed player is detected (default on) |
| `/pp box pin`, `/pp box unpin` | Keep the target box on screen also when empty |
| `/pp box lock`, `/pp box unlock`, `/pp box reset` | Lock its place, or put it back where it started |
| `/pp killer [note]` | Add whoever killed you last |
| `/pp here` | Targets seen in your zone in the last 30 minutes |
| `/pp list`, `/pp kills` | Print the list or the leaderboard |
| `/pp sync` | Compare lists with the guild now |
| `/pp sound on\|off` | The alert sound |
| `/pp spotted on\|off` | Chat lines for members' sightings and kills |
| `/pp prompt on\|off` | The prompt after being killed by a player |
| `/pp mute <member>`, `/pp unmute <member>` | Ignore a member's changes on your computer |
| `/pp debug` | What the sync and the kill counter last did |

## What you need to know

- **Turn enemy nameplates on** (the "Show Enemy Name Plates" key, V by default). With them off the addon only notices players you target or mouse over; it tells you once per session and does not change the setting for you.
- **Range is about 40 yards**, the reach of nameplates. Enemies further away or out of sight are not noticed.
- **Nothing happens in dungeons, raids, battlegrounds and arenas.** The client hides players' identities there. Duel opponents are ignored too.
- The addon never targets anyone by itself: only a click on a name in the target box does, one target per click, through a secure button (a "/targetexact" macro). It never changes a secure frame in combat, never writes in chat for you and never changes a setting. It only listens, shows and, on your click or command, changes the list.

## How the sync works

Every change is one small addon message on the guild channel, and every member who hears it merges it. An entry carries the time it was last changed and by whom; the newer change wins, and when two changes carry the same second a removal wins, then the larger text, so every client decides the same way. Last seen, each member's vote and each member's kill counters merge on their own (newest sighting, newest vote, highest count), so a sighting never undoes a note edit. A removed entry stays as a marker for 60 days, which is what lets a removal reach members who were offline, and lets anyone restore it. To catch up after being offline, a client announces a hash of its list 10 to 30 seconds after login (or on `/pp sync`); a member whose hash differs answers with 32 bucket hashes, and the two exchange only the buckets that differ, at about one or two messages a second so the client's throttle is never hit. Peers holding the same list give one answer between them. Members who are not in the guild roster are ignored, times in the future are clamped, a member who sends more than about 30 changes a minute outside such an exchange is cut off for the rest, and a vote or kill counter is only accepted from the member it belongs to (or relayed during an exchange, so offline members get them).

Limits worth knowing: bulk-adding more than about 30 entries in a minute leaves the rest for the next sync; a guild entry removed more than 60 days ago can come back if a member who was offline that whole time logs in with it; and since everyone may edit, a member can grief the list. Every entry shows who added and who last changed it, removals can be restored, and `/pp mute <member>` makes your client ignore that member.

## How reliable is the kill count

The combat log is blocked on Forever, so a kill is counted from three weaker signals, best first:

1. **`PARTY_KILL`** names the attacker and the victim. Your own killing blow counts at once. A killing blow by someone in your group counts when you had the victim targeted while in combat in the last 10 seconds. Another addon (social_diary) uses this event on Forever for the same purpose, so it is the signal we trust; it has not been tested by us in game yet.
2. **Seen dead.** A listed enemy who is dead on your target or a nameplate, while you were in combat with them as your target in the last 10 seconds. This is for kills where someone outside your group landed the blow. It can miss a kill (you switched target before they died) and can count a death you only helped with a little.
3. **The honor line in chat** ("Name dies, honorable kill ..."), if this client has one. Untested; it does nothing if the line does not exist.

At most one kill per victim per 60 seconds, and after signal 2 counted a kill the victim has to be seen alive again first, so a corpse is not counted twice. Never in instances, battlegrounds or duels. A victim you never saw (no nameplate, target or mouseover this session) cannot be named from a GUID and is not counted. Expect the count to be a little low rather than high. `/pp debug` prints the last decisions with the reason ("not counted (seen dead): you were not fighting them in the last 10 s").

## Data format

The addon saves one table, `PilsnerPatrolDB`, in `WTF/Account/<account>/SavedVariables/PilsnerPatrol.lua`. It is written at logout and `/reload`. Schema 1; the number changes only when a field changes meaning. All times are server time (Unix seconds). Unknown values are `""` or `0`, never missing.

```lua
PilsnerPatrolDB = {
  schema = 1,
  lists = {
    ["<own guild name>"] = {            -- "(no guild)" for a character without a guild
      players = {
        ["first last"] = {              -- key: the full name in lower case
          name = "First Last",
          note = "camps the crossroads",
          addedBy = "Måns", addedAt = 1794300000,
          modBy = "Olga Stark", modAt = 1794390000,   -- last change to note or status
          status = "active",            -- "active" | "removed" | "expired"
          guid = "Player-1234-0A1B2C3D", class = "ROGUE", level = 42, guild = "Evil Inc",
          seenAt = 1794391000, seenZone = "Stranglethorn Vale", seenSub = "Booty Bay", seenBy = "Tre",
          votes = { ["olga stark"] = { name = "Olga Stark", at = 1794380000, on = true } },
        },
      },
      guilds = {
        ["evil inc"] = { name = "Evil Inc", note = "", addedBy = "Måns", addedAt = 1794300000,
                         modBy = "Måns", modAt = 1794300000, status = "active" },
      },
      kills = {
        ["måns"] = {                  -- key: the member's name in lower case
          name = "Måns", total = 3,   -- total = the sum of the counts below
          victims = { ["first last"] = { name = "First Last", guild = "Evil Inc", count = 3,
                                         lastAt = 1794392000, zone = "Stranglethorn Vale" } },
        },
      },
    },
  },
  settings = { sound = true, spotted = true, prompt = true, muted = {}, window = {},
               box = { auto = true, pinned = false, locked = false } },   -- plus the box's position
  errors = { { 1794300000, "where", "message" } },   -- the last 20 errors the addon caught
  debug = {},                                        -- what /pp debug reports
}
```

Heat is not stored: it is the number of votes with `on = true`, plus one for `addedBy` when that member has no vote record. An entry with `status` other than `"active"` is a marker kept for 60 days after `modAt`. Kill counters are kept when the entry is removed.

## Development

```
./check.sh            # luac5.1 -p on every file, then the tests (needs lua5.1)
scripts/install.sh    # copy the addon into the game's AddOns folder
scripts/package.sh    # dist/PilsnerPatrol-<version>.zip
```

The tests run the addon's own Lua under `lua5.1` with a mocked WoW API and several simulated clients on a small in-memory guild channel (255 bytes a message, the client's throttle), so the sync is tested as messages between clients.

## Credits

Written for our guild. Ideas, not code, came from addons that showed what works on the Forever client: KillOnSight by milestorme (MIT) for detection through nameplates, target and mouseover and for the instance guard; social_diary for the right-click menu rules, the death recap, `PARTY_KILL` and duel handling. No code was copied from them.

## Licence

MIT, see [LICENSE](LICENSE).
