# PilsnerPatrol

PilsnerPatrol is a World of Warcraft: Forever addon that gives your guild **one shared kill-on-sight list** of enemy players and enemy guilds.

Put an enemy player, or an entire enemy guild, on the list. From then on, every guild member who runs PilsnerPatrol gets a sound and an on-screen warning the moment that enemy comes into view. The warning shows your note on them, where they were last seen and how many of your guildmates voted for them. The list syncs automatically between guild members over the game's hidden guild addon channel.

It's made for PvP realms. There's nothing to set up and no website or account: install it, and it finds your guildmates by itself.

---

## Why PilsnerPatrol?

- **One list for the whole guild, kept in sync automatically.** Anyone in the guild can add, edit or remove entries, and the change reaches everyone online within seconds. Members who were offline catch up when they log in.
- **Enemy guilds, not just players.** List a whole guild and every one of its members triggers the alert, including alts you have never seen before.
- **Heat.** The more guildmates vote for a target, the hotter it gets: *Marked*, *Wanted*, *Hunted*, *Most wanted*. The worst offenders get a big banner and a louder warning.
- **Last seen.** See where and when a target was last spotted, and by whom. The guild is told when someone spots a listed enemy.
- **Kill leaderboard.** Kills on listed players are counted and shared, so the guild can see who is doing the hunting.
- **Got ganked? One click.** After a death in the open world, a small prompt offers to add the player who killed you.

---

## Getting started

1. Install PilsnerPatrol. Your guildmates need it too: the list is only shared with guild members who have the addon.
2. **Turn on enemy nameplates** (default key: **V**). Without them, the addon only notices enemies you target or mouse over.
3. Type **`/pp`** to open the window.

### Adding someone to the list

Pick whichever suits you:

- **Right-click** an enemy player's portrait and choose **Add to kill on sight**.
- Target them and press the **Add...** button in the window, or use the key binding (*Options → Keybindings → AddOns → Add target to kill on sight*).
- Type **`/pp add camps the flight master`** with them targeted, or **`/pp add First Last: note`** to add someone by name.
- After a player kills you, click **Add** on the prompt that appears.

Adding someone who is already on the list adds your vote to them instead.

### The window

| Tab | What it shows |
| --- | --- |
| **Players** | Every listed player with heat, note and last seen. Click a heading to sort, click a row for details. |
| **Guilds** | Listed enemy guilds. |
| **Sightings** | Who has been spotted this session. Sightings in your current zone are highlighted. |
| **Kills** | The guild's leaderboard. |
| **Removed** | Removed or expired entries, which you can restore within 60 days. |

Click a row to **edit the note**, **add or withdraw your vote**, **remove** it or **restore** it.

---

## What happens when a target shows up

When a listed player, or a member of a listed guild, appears on a nameplate, as your target or under your mouse:

- a warning sound plays,
- a raid-warning style line appears: *KoS (Wanted, 4 votes): Name &lt;Guild&gt; – camps the flight master (added by X)*,
- a line is added to chat,
- and your guild is told: *Name spotted in Booty Bay, Stranglethorn Vale by You*.

Their tooltip also shows the kill-on-sight note and when they were last seen.

Heat levels: **Marked** (1 vote), **Wanted** (3), **Hunted** (10), **Most wanted** (20). *Hunted* and *Most wanted* get the large banner and an extra sound.

---

## Commands

| Command | What it does |
| --- | --- |
| `/pp` (or `/kos`) | Open or close the window |
| `/pp add` | Open the Add dialog for your target |
| `/pp add <note>` | Add your target with a note |
| `/pp add <name>: <note>` | Add a player by name |
| `/pp guild` | Add your target's guild |
| `/pp guild <guild>: <note>` | Add a guild by name |
| `/pp remove <name>` / `/pp removeguild <guild>` | Remove an entry |
| `/pp restore <name>` | Bring back a removed or expired entry |
| `/pp note <name>: <note>` | Change a note |
| `/pp vote <name>` / `/pp unvote <name>` | Add or withdraw your vote |
| `/pp killer [note]` | Add whoever killed you last |
| `/pp here` | Targets seen in your zone in the last 30 minutes |
| `/pp list` / `/pp kills` | Print the list or the leaderboard in chat |
| `/pp sync` | Compare lists with the guild right now |
| `/pp sound on\|off` | Alert sound |
| `/pp spotted on\|off` | Chat lines about guildmates' sightings and kills |
| `/pp prompt on\|off\|reset` | The prompt after being killed (reset puts it back in its default place) |
| `/pp mute <member>` / `/pp unmute <member>` | Ignore one member's changes on your computer |
| `/pp debug` | What the sync and the kill counter last did (useful for bug reports) |

---

## Good to know

- **Range is about 40 yards**, the same as nameplates. Enemies further away aren't noticed.
- **Open world only.** The game hides player identities in dungeons, raids, battlegrounds and arenas, so the addon is quiet there. Duel opponents are ignored.
- **Every guild has its own list.** An alt in a different guild has a separate list. Nothing is ever shared outside your guild.
- **Player entries expire** after 30 days if nobody has seen, voted for or edited them. Guild entries never expire. Expired and removed entries can be restored for 60 days.
- **The kill count is a best effort.** The combat log isn't available to addons on Forever, so kills are worked out from other signals. Expect the count to be a little low rather than too high. `/pp debug` explains why a kill did or didn't count.
- **It never acts for you.** PilsnerPatrol doesn't target anyone, doesn't write in chat for you and doesn't change your settings. It listens, shows, and changes the list only when you click or type a command.

---

## Sharing and trust

Everyone in the guild can edit the list. Every entry shows who added it and who last changed it. Removals can be undone. If someone keeps messing with the list, `/pp mute <member>` makes your client ignore their changes.

The list travels only over your guild's hidden addon channel, in small messages paced to stay under the game's limits. Nothing is sent outside the game.

---

## Feedback and bugs

Found a bug or have an idea? Leave a comment here. For sync or kill-count problems, include the output of `/pp debug`.

*Open source under the MIT licence.*
