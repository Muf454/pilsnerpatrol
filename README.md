# PilsnerPatrol

A kill-on-sight list for World of Warcraft: Forever that your whole guild shares. Put an enemy player or an enemy guild on the list, and every guild member with the addon gets an alert when one of them comes into view, sees where they were last seen, and can add a vote or put a bounty on them. Version 0.2.0, Interface 16001.

Everyone in the guild may add, change and remove entries. Each guild has its own list; an alt in another guild keeps a separate one. Nothing leaves the game: the list is shared through the guild's addon channel only.

## What it does

- **The list.** Enemy players (by full name: Forever names can be "First Last") and enemy guilds, each with a note, who added it and who changed it last.
- **Alerts.** When a listed player, or a member of a listed guild, shows up on a nameplate, as your target or under your mouse: a sound, a raid-warning style line ("KoS (Marked, 1 vote): Name <Guild>: note (added by X)") and a line in chat. At most once per player per minute.
- **Heat.** Adding someone who is already listed adds your vote. The number of members behind an entry is its heat: 1 Marked, 3 Wanted, 10 Hunted, 20 Most wanted (the thresholds are `Data.TIERS` in `Data.lua`). Hunted and above get a second sound and a large banner. You can take your vote back.
- **Bounties.** Any member can put a bounty on a listed player: an amount in whole gold (1 to 9999). Several members' bounties add up, and the guild sees who set what: "Bounty 40g: Anna 25g, Bob 15g" in the list, the entry's details, the tooltip, the alert and the line that tells the guild of a kill. You can change or withdraw your own. **A bounty is a pledge and nothing more:** the addon holds no gold, pays nothing and keeps no record of who earned or paid what. Paying is between the members who set it and whoever made the kill (see "What a bounty is not").
- **Nearby.** A small box that shows the listed players detected around you right now, hottest first, with class colour, level, heat, bounty and how long ago they were seen. A click on a row targets that player and puts the skull on them (see "The Nearby box").
- **Last seen.** Zone, subzone, time and who saw them, shared with the guild and shown in the list, the tooltip and the entry's details. `/pp here` and the top line of the window list the targets seen in your zone in the last 30 minutes.
- **Sightings.** When you spot a listed player the guild sees "Name spotted in Booty Bay, Stranglethorn Vale by You, just now" (at most once per player per two minutes for the whole guild).
- **Tooltip.** "Kill on sight (Hunted, 12 votes): note (by X)" and "Last seen: ..." on a listed player; "KoS guild" on a member of a listed guild.
- **Killed by a player.** After a death in the open world a small prompt offers to add whoever killed you. It never adds by itself, and it goes away after 30 seconds or when you release.
- **Kills.** Your kills of listed players are counted and shared as a guild leaderboard (see "How reliable is the kill count").
- **Expiry.** A player entry that nobody has renewed for 30 days (seen, voted for, changed or added again) expires. Guild entries stay. A removed or expired entry can be restored for 60 days.

## Using it

Open the window with `/pp` (or `/kos`, or the key binding "Open the kill-on-sight list").

- **Add:** the "Add..." button, the key binding "Add target to kill on sight" (Options > Keybindings > AddOns), or right-click an enemy player > "Add to kill on sight". The dialog is filled in from your target; type a note (it shows how many characters are left: the note has to fit one message) and press Add.
- **Bounty:** click a player's row, then "Bounty...", or right-click a listed enemy > "Set a bounty...", or type the gold into the Add dialog's bounty box when adding. Your own amount can be changed any time; 0 or an empty box withdraws it. Setting a bounty also adds your vote if you had none.
- **Tabs:** Players (click the Name, Heat, Bounty or Last seen heading to sort), Guilds, Sightings (this session; the ones in your zone are highlighted), Kills (the leaderboard) and Removed.
- **A row's details:** click the row. Buttons: Remove, Edit note, Add vote / Withdraw vote, Bounty..., or Restore.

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
| `/pp bounty <name> <gold>` | Put your bounty on a listed player, or change it (`/pp bounty Bad Guy 25`); `0` withdraws it; without gold it shows the bounty |
| `/pp bounties` | Print the bounties, highest first |
| `/pp nearby` | The Nearby box on or off; `/pp nearby lock`, `unlock`, `always` (stay on screen), `auto` (hide when empty), `reset` (position) |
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
- The addon never acts by itself, never writes in chat for you and never changes a setting. It listens, shows and, on your click or command, changes the list. One thing acts in the game, and only on your click: a row of the Nearby box targets that player and marks them with the skull.
- It never touches gold: no mail, no trade. A bounty is a number the guild sees.

## The Nearby box

It appears when a listed player (or a member of a listed guild) is detected near you and hides when nobody is left; `/pp nearby always` keeps it on screen. A row stays while that player's nameplate is up and for 60 seconds after the last sighting. Order: heat, then bounty, then the newest. Drag it by its title; the place is saved; `/pp nearby lock` fixes it, `/pp nearby` turns it off.

**A click on a row targets that player and sets the skull raid icon on them**: one click, one target, one mark. It works like a macro (`/cleartarget`, `/targetexact Name`, `/tm 8`), so it finds the player only when the game itself can target them (in range, not stealthed); if it can't, you are left with no target rather than a wrong one.

**In combat the game does not let an addon change such buttons.** That has three consequences, and the box shows each of them:

- A row that was there before the fight keeps working.
- A player first detected during a fight is listed at once, in grey with "after combat": the click works as soon as combat ends. Until then use your own targeting.
- Rows don't reorder during a fight, the box can't be dragged, and a player who left stays as a grey "gone" row while that row's click still points at them.

A name with a character that means something in a macro (`;`, `[`, `]`, `/`, `#`) is listed without a click. Like everything else, the box shows nothing inside dungeons, raids, battlegrounds and arenas.

## What a bounty is not

- **Not a payment.** An addon can't hold or move gold and this one never tries. Whoever set a bounty pays it by mail or trade themselves, to whoever the guild agrees made the kill.
- **Not verified.** Nothing checks that a kill happened, who made it, or that anything was paid. The addon keeps no claims and no debts; it only says the bounty in the kill line ("Tre killed Bad Guy: bounty 40g set by Anna, Bob").
- **Not enforced.** A member can withdraw a bounty a second after the kill, or simply not pay. The amount and the name next to it are what the guild sees; the rest is between members.
- **Only as honest as the rest of the list.** A bounty can only be set or changed by the member it belongs to: a message that sets someone else's is dropped. But, as with votes and kill counts, a member who changes the addon's code can send what they like, including during the catch-up sync, where members pass each other's bounties on.
- A bounty belongs to its entry: when the entry is removed or expires the bounties on it are hidden, and they are back when it is restored (within 60 days). A bounty does not keep an entry from expiring; being seen, voted for or changed does.

## How the sync works

Every change is one small addon message on the guild channel, and every member who hears it merges it. An entry carries the time it was last changed and by whom; the newer change wins, and when two changes carry the same second a removal wins, then the larger text, so every client decides the same way. Last seen, each member's vote, each member's bounty and each member's kill counters merge on their own (newest sighting, newest vote, newest bounty where a withdrawal wins a tie, highest count), so a sighting never undoes a note edit. A removed entry stays as a marker for 60 days, which is what lets a removal reach members who were offline, and lets anyone restore it. To catch up after being offline, a client announces a hash of its list 10 to 30 seconds after login (or on `/pp sync`); a member whose hash differs answers with 32 bucket hashes, and the two exchange only the buckets that differ, at about one or two messages a second so the client's throttle is never hit. Peers holding the same list give one answer between them. Members who are not in the guild roster are ignored, times in the future are clamped, a member who sends more than about 30 changes a minute outside such an exchange is cut off for the rest, and a vote, bounty or kill counter is only accepted from the member it belongs to (or relayed during an exchange, so offline members get them).

**0.1.0 and 0.2.0 in one guild.** Bounties are a new kind of message, which 0.1.0 ignores; the hash that says "our lists are equal" covers exactly what 0.1.0 knows, and bounties are compared with a hash of their own that only 0.2.0 sends. So members on 0.1.0 keep sharing the list, votes, sightings and kills with everyone and simply see no bounties (and no Nearby box) until they update; they get one line saying a newer version is in use.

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
          bounties = { ["olga stark"] = { name = "Olga Stark", gold = 25, at = 1794380000 } },  -- since 0.2.0; may be missing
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
               nearby = { on = true, always = false, locked = false } },   -- plus point, relativePoint, x, y once moved
  errors = { { 1794300000, "where", "message" } },   -- the last 20 errors the addon caught
  debug = {},                                        -- what /pp debug reports
}
```

A bounty with `gold = 0` was withdrawn (the marker is what tells members who were offline). The bounty on an entry is the sum of its `gold` values, and counts only while `status` is `"active"`. An entry saved by 0.1.0 has no `bounties` table. Heat is not stored: it is the number of votes with `on = true`, plus one for `addedBy` when that member has no vote record. An entry with `status` other than `"active"` is a marker kept for 60 days after `modAt`. Kill counters are kept when the entry is removed.

## Development

```
./check.sh            # luac5.1 -p on every file, then the tests (needs lua5.1)
scripts/install.sh    # copy the addon into the game's AddOns folder
scripts/package.sh    # dist/PilsnerPatrol-<version>.zip
```

The tests run the addon's own Lua under `lua5.1` with a mocked WoW API and several simulated clients on a small in-memory guild channel (255 bytes a message, the client's throttle), so the sync is tested as messages between clients. `test/v0.1.0/` is the 0.1.0 addon as released, kept so that a real 0.1.0 client can sit in the simulated guild next to the current one. The harness also refuses and records any change to a secure frame made in combat, which is how the Nearby box's rule is tested.

## Credits

Written for our guild. Ideas, not code, came from addons that showed what works on the Forever client: KillOnSight by milestorme (MIT) for detection through nameplates, target and mouseover and for the instance guard; social_diary for the right-click menu rules, the death recap, `PARTY_KILL` and duel handling; ForeverDungeonJournal and RXPGuides for the macro form that targets by name and sets a raid icon from a secure button on this client. No code was copied from them.

## Licence

MIT, see [LICENSE](LICENSE).
