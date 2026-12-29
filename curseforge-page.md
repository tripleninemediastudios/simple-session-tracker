# CurseForge listing: Simple Session Tracker

**Name:** Simple Session Tracker
**Summary (one line):** A small, clean window for your session: time, XP, loot, net gold, dungeon runs, auction house and daily graphs.
**Category:** Data Export (secondary: Combat)
**Game versions:** Classic / WoW Forever (Interface 16001)
**License:** MIT

---

## Description (paste into the project page)

**Simple Session Tracker** shows how your play session is going in one small window that stays on screen. It looks like a damage meter, with one bar for each stat. Made for WoW Forever and Classic.

### Rows

Four rows are on by default. Turn the others on in settings.

| Row | Shows |
|---|---|
| **Time** | How long the session has run. Click it to see the split: in combat, dead, flight paths, professions (click it for the time in each profession, crafting and gathering, like fishing and disenchanting), mounted, sleeping bag, campfire, eating and drinking, AFK, in town, out and about. Hover it for the time to level 60 at your recent, session, lifetime and goal pace |
| **XP** | XP gained, XP per hour, time to next level (hover for the time at your last 10 minutes' pace, and to 60) and a "rested" tag. Hidden by itself at max level (tick it in settings to keep it). Click it for XP by mob (with kill counts) and quest XP |
| **Loot (vendor)** | Gold looted (from mobs, chests, group shares and quest rewards) plus the vendor value of looted items. Click it for gold by source and items with counts |
| **Net gold** | Your real gold change: everything gained minus everything spent. Click it for Gained and Spent by type. Auction sales and Mail from players are separate lines; gold mailed between your own characters is a transfer and isn't counted unless you turn that on (gold to and from other players counts). Click Mail from players for gold by sender (your characters marked alt), items received, COD paid, gold sent and postage |
| Loot (auction) *(extra)* | Gold looted plus what your loot is worth at the auction house, from TSM, Forever Profiteer or Auctionator (pick which in settings, TSM by default). Turn it on next to Loot (vendor) to see both |
| Quests *(extra)* | Quests turned in, with their XP and gold |
| Expenses *(extra)* | Repairs, vendors, training, flights, auction deposits and buys, postage, gold mailed, COD, talent resets, bank and stable slots |
| Zones *(extra)* | Time in each zone with XP and gold per hour there, to find the best place to level or farm (time inside an inn or town hall counts toward its zone) |
| Auction house *(extra)* | Net auction house gold. Click it for items sold and bought (gold and count), deposits and fees, and failed auctions (expired or canceled) per item |
| Professions *(extra)* | One line per profession, gathering and crafting together: what you gathered and what it's worth, and for crafting the time spent, what the mats cost vs. what you made is worth, and the profit. Uses auction prices from TSM, Forever Profiteer or Auctionator if you have one, otherwise vendor prices |
| Skill-ups *(extra)* | Skill points gained per profession and weapon skill |
| Reputation *(extra)* | Reputation gained per faction |
| Combat *(extra)* | Share of time in combat, number of fights, average fight |
| PvP *(extra)* | Pick any of honorable kills, honor, killing blows, deaths, wins and losses, rank |

Hover a line in an opened row for more: items show the game's own item tooltip, and mobs and other sources show what they gave you (kills, XP, XP per kill, gold, gold per kill, value per kill).

Hover any row for details, like XP per kill, kills to level, best drops and loot by quality.

### Dungeon runs, history and graphs
- **Dungeon runs:** each dungeon or raid run is tracked on its own, and the session keeps counting too. The run timer starts with your first kill, not when you zone in. Inside, the window shows the run. Leave and walk back in (corpse run, hearth to town, a quick repair) and the run pauses, then carries on where it was. It ends and is saved when every boss is down (see Bosses), when you reset the dungeon, when you enter a different dungeon, after 90 minutes outside, or with `/sst endrun`.
- **Bosses:** a Bosses row in dungeon and raid runs shows bosses killed out of the total ("4/20"). Click it for each boss: a green check for one that's down, with the run time at the kill, or a gray dot for one still to go; the final boss is tagged. Rare, summoned, event and one-faction bosses show when killed but don't count, and in dungeons with wings (Scarlet Monastery, Dire Maul, Blackrock Spire, Stratholme) only the wings you've killed a boss in count. With every boss down the run is cleared: it ends and is saved right away (leftover trash starts no new run; walking out and back in does). Killed the final boss before the others? The run keeps going, and ends when you walk out (walking in again starts a new run).
- **Battlegrounds:** each battleground or arena is saved like a run, with win or loss.
- **Zone visits:** each time you enter a zone it's recorded on its own, from the first kill, XP or looted gold there, while the session keeps counting. Open any visit from the list under the window title to see what that zone gave you. A quick trip out (under 5 minutes) doesn't end it, and visits under a minute aren't kept.
- **Levels:** when you level up, the level you finished is saved as one entry ("Level 23") with its time, XP, gold, loot and kills across all your sessions. Open it from the list under the window title.
- **Your dungeon averages:** hover a run to see your other runs of that dungeon (average time, XP and loot per hour) and how this one compares. Inside, the XP tooltip shows about how many more runs it takes to level. When a run ends you can post a one-line summary to your group (off by default).
- **History:** pressing reset keeps the old session. Click the window title to switch between the current session, past sessions, dungeon runs, zone visits, finished levels and single days. The last 300 sessions, 1,000 runs, 500 zone visits and 2 years of days are kept.
- **Graph:** a resizable window with numbers and gridlines. Days, weeks or months over the last 7, 14, 30 or 90, or all time, for this character, another one or all of them (split into one line per character if you like). Pick from 16 stats, including XP, gold, net gold, income, expenses, auction house, time, kills, quests, deaths, levels and honor. Show it as a line or as bars, per hour or as a running total, with average and goal lines. Compare with the previous period or a second stat. Switch to **This session** to see the current session minute by minute. Hover anywhere for that point; click a day to open it in the main window.
- **Flight timer:** while you're on a flight path, a bar under the Time row counts down the time left to your destination (or a separate bar you can move, if you like). Flight times are built in, so it's right the first time; any route you fly is timed and used from then on. It keeps going across a logout or /reload.
- **Sleeping bag and campfire timers:** in a sleeping bag, a bar counts down until your Well-Rested stacks are full. At a campfire, it counts down the minute until your camp buffs start.
- **Eating & drinking timer:** while you eat or drink, a bar counts down the meal and shows your health and mana. It turns green with "you can get up" once there's nothing more to gain: you're full, and any Well Fed buff from buff food has landed. Getting attacked or standing up just ends it.
- **AFK timer:** the moment you go AFK, a bar under the Time row counts up how long you've been away.
- **Auction profit:** SST remembers what you paid for items: auction buys, COD, vendor buys, and crafted items at what their mats cost you (account-wide). When an item sells, the Auction house row shows its real profit after the cut and what it cost, for the session, today, the last 7 days and all your characters, plus what you hold that's not sold yet, your bags at market and your best flips.
- **Flip and crafting calculators:** item tooltips show what you paid, the break-even price after the 5% auction cut, a target price for your margin and the profit at the market price. Recipe tooltips show what the mats cost and the profit per craft (and for the number you asked to make). At the auction house, other items show their usual price (from your own sales first) and what to buy under.
- **Reminders** (each optional, off by default): gathering tracking is off, or (while leveling) the sleeping bag buff or Well Fed is missing or about to run out. A quiet line at the bottom of the window, plus a chat line if you want one; never in a fight, in town, dead, on a flight or AFK.
- **Auction house undercut:** when you place an item to sell, or click a listing, the price filled in goes 1 copper under it, so you're the cheapest. A listing that's only yours and prices you type are left alone. On by default.
- **Crafting timer:** while you craft, a bar shows how many are done of how many you asked for (12/30 with Create All) and the time left for the whole batch.
- **Boats and zeppelins:** near a dock, the same kind of bar counts down until the next one arrives, says where it goes, and then shows when it leaves. With more docks close by, click it to list them all. It works without having ridden it first (marked ~ as an estimate); one ride sets it exactly. On board, it counts down to the next dock.
- **Timer bars anywhere:** the flight, boat, sleeping bag, campfire, eating and crafting bars show under the Time row, also in dungeon runs. Each can be turned off, and they can also be shown as their own small bars you drag anywhere.
- **Lifetime totals (optional):** a running total for this character and one for your whole account that never resets and keeps counting while the session is paused. You're asked once; change it any time in settings.
- **Weekly summary:** the first time you log in on a new week, a one-line recap of last week in your chat (only you see it).
- **Sources window:** bars showing which mobs give you the most XP or gold.
- **Drop rates:** hover an item in an opened row to see how often it dropped from each source ("1 per 3.2 kills", "1.6 per node").
- **Farm goals:** `/sst farm 40 Thorium Ore` tracks what you loot toward a target, with items per hour and the time left. A new session starts the count over.
- **Your characters:** every character's level, gold, rested XP and when you last played it, in one list (bottom of the window title's list).
- **Compare with your group (optional):** party members who also run SST and turn this on see each other's XP and net gold per hour, in the row tooltips or with `/sst group`. Off by default; it sends only your level, those two rates and your session time, only to your party.
- **Best clears:** your fastest full clear of each dungeon, with "new best clear" when you beat it.

### Buttons
**Title bar** (left to right)
- **Padlock**: lock or unlock the window (red = locked, yellow = unlocked)
- **Gear**: settings
- **II / play**: pause or resume the timer
- **R**: reset the session (asks first)
- **X**: hide the window (`/sst show` brings it back)
- Click the title for the history list. Double-click it to shrink the window to one line.

**Bottom-right corner:** drag it to make the whole window bigger or smaller.

**Minimap button:** left-click to show or hide, right-click for settings, shift-click to reset, drag to move.

### Settings
Choose rows, what the PvP row shows, and where auction prices come from (TSM, Forever Profiteer or Auctionator). Turn each timer bar on or off (flight, boats & zeppelins, sleeping bag, campfire, eating & drinking, crafting, AFK) and choose to also show them (all but AFK) as their own bars you can drag anywhere on screen. Also: per-hour rates, time to level, show copper on amounts of 1 gold or more, counting gold mailed between your characters, lock, minimap button, size, width and background opacity, recording dungeon runs, battlegrounds and zone visits, posting a run summary to your group, instance limits, reminders, profit in tooltips and its target margin, comparing with your group, pausing while AFK (the Time tooltip shows your AFK time either way), resetting on login, undercutting auction house prices, an amount of gold to reach, and gold and XP per hour goals: your rate turns green when you beat the goal and orange when you're under it. The XP goal rises as you level; set its pace with a slider from Relaxed to Top levelers, with a red Power farming end. It's on by default at the suggested pace. **Restore defaults** puts everything back to the recommended set and keeps your data.

### Commands
| Command | Does |
|---|---|
| `/sst` | Open settings |
| `/sst help` | List the commands |
| `/sst reset` | Start a new session (the old one is kept) |
| `/sst defaults` | Put the settings back to the defaults |
| `/sst pause` | Pause or resume the timer |
| `/sst endrun` | End and save the dungeon run now |
| `/sst lock` | Lock the window in place (toggle) |
| `/sst hide` / `/sst show` | Hide or show the window |
| `/sst options` | Open settings |
| `/sst runs` | Open the history list |
| `/sst find thorium ore` | Search the history (zone, dungeon, boss, mob, item or date) |
| `/sst sources` | Show or hide the sources window |
| `/sst days` | Show or hide the graph |
| `/sst week` | Show last week's and this week's summary |
| `/sst goal gold 10` / `/sst goal xp 60000` / `/sst goal xp auto` / `/sst goal xp 120%` / `/sst goal off` | Set per-hour goals (auto or 120% = an XP goal that rises as you level, at that pace) |
| `/sst bug` | Report a bug: the link, plus your version and last errors to copy |
| `/sst farm 40 Thorium Ore` / `/sst farm` / `/sst farm off` | Set a farm goal (or shift-click an item), see progress, clear goals |
| `/sst alts` | Open the list to see your characters |
| `/sst limits` | New dungeon and raid copies entered in the last hour and 24 hours |
| `/sst group` / `/sst group on` / `/sst group off` | Your party's XP and net gold per hour (members who have it on too), or turn it on or off |
| `/sst goal reach 100` | Gold to reach on this character, with the time to get there (hover Net gold); `reach 0` turns it off |
| `/sst export` | What the window shows, as text to copy |
| `/sst report` (`say`, `party`, `raid`, `guild`) | Post a one-line summary to chat (your group if you don't name a channel) |
| `/sst minimap` | Show or hide the minimap button |
| `/sst scale 1.2` | Resize (0.5 to 2) |

### Good to know
- The session never resets on its own, only when you press reset (or at login if you turn that on). Logging out pauses it, and it picks up where you left off.
- Each character keeps its own sessions. The graph can show all your characters together.
- Auction sales and expired auctions count when you take them from the mailbox.
- Shows XP and gold per hour on data broker info bars if you use one.
- Lightweight: no libraries and no dependencies. It only listens to your own buffs and casts, and only works out the rows you have turned on.
- Never gets in your way: if something goes wrong, it skips that step and keeps going. No error popups, at most one short line in chat.
- Read-only: it listens to normal game events and draws text. The one exception is the auction house undercut: it only changes the price in the box when you pick a listing (turn it off in settings). It never posts or buys anything. It writes in chat to others only when you ask: `/sst report`, or one line to your group after a dungeon run if you turn that on. With Compare with your group on (off by default), it also sends your level, rates and session time to your party.

### Feedback

Found a bug, want a feature, or have an idea? Leave a comment here or open an issue on the Issues link. In game, **Report a bug** in settings (or `/sst bug`) gives you the link plus your version and last errors to paste in. Every report is read.

---

## Changelog
See CHANGELOG.md (the packager posts it with each release).
