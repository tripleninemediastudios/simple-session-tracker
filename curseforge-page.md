# CurseForge listing: Simple Session Tracker

**Name:** Simple Session Tracker
**Summary (one line):** A small Details-style window for your session: time, XP, loot, net gold, dungeon runs, auction house and daily graphs.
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
| **Time** | How long the session has run. Click it to see the split: in combat, dead, flight paths, crafting, mounted, sleeping bag, campfire, eating and drinking, in town, out and about |
| **XP** | XP gained, XP per hour, time to next level (and to 60 when you hover) and a "rested" tag. Click it for XP by mob (with kill counts) and quest XP |
| **Loot value** | Gold looted (from mobs, chests, group shares and quest rewards) plus the vendor value of looted items. Click it for gold by source and items with counts |
| **Net gold** | Your real gold change: everything gained minus everything spent. Click it for Gained and Spent by type |
| Quests *(extra)* | Quests turned in, with their XP and gold |
| Expenses *(extra)* | Repairs, vendors, training, flights, auction deposits and buys, postage, gold mailed, COD, talent resets, bank and stable slots |
| Crafting *(extra)* | Time spent crafting per profession, how many you made (and per hour), and what you made |
| Zones *(extra)* | Time in each zone with XP and gold per hour there, to find the best place to level or farm |
| Auction house *(extra)* | Net auction house gold. Click it for items sold and bought (gold and count), deposits and fees, and failed auctions (expired or cancelled) per item |
| Gathering *(extra)* | What you got from mining, herbalism, skinning and fishing, with counts and vendor value |
| Skill-ups *(extra)* | Skill points gained per profession and weapon skill |
| Reputation *(extra)* | Reputation gained per faction |
| Combat *(extra)* | Share of time in combat, number of fights, average fight |
| PvP *(extra)* | Pick any of honorable kills, honor, killing blows, deaths, wins and losses, rank |

Hover any row for details, like XP per kill, kills to level, best drops and loot by quality.

### Dungeon runs, history and graphs
- **Dungeon runs:** each dungeon or raid run is tracked on its own, and the session keeps counting too. Inside, the window shows the run. When you leave, the run is saved. A corpse run keeps it open for 10 minutes.
- **Battlegrounds:** each battleground or arena is saved like a run, with win or loss.
- **History:** pressing reset keeps the old session. Click the window title to switch between the current session, past sessions, dungeon runs and single days. Everything is kept.
- **Graph:** a resizable window with numbers and gridlines. Days, weeks or months over the last 7, 14, 30 or 90, or all time, for this character, another one or all of them (split into one line per character if you like). Pick from 16 stats, including XP, gold, net gold, income, expenses, auction house, time, kills, quests, deaths, levels and honor. Show it as a line or as bars, per hour or as a running total, with average and goal lines. Compare with the previous period or a second stat. Switch to **This session** to see the current session minute by minute. Hover anywhere for that point, click a day to open it in the main window.
- **Flight timer:** while you're on a flight path, the Time row counts down the time left to your destination, with a progress line under it (or a separate bar if you like). Each route is learned the first time you fly it.
- **Lifetime totals (optional):** a running total for this character and one for your whole account that never resets. You're asked once; change it any time in settings.
- **Weekly summary:** the first time you log in on a new week, a one-line recap of last week in your chat (only you see it).
- **Sources window:** Details-style bars showing which mobs give you the most XP or gold.

### Buttons
**Title bar** (left to right)
- **Padlock**: lock or unlock the window (red = locked, yellow = unlocked)
- **Gear**: settings
- **II / play**: pause or resume the timer
- **R**: reset the session (asks first)
- **X**: hide the window (`/sst show` brings it back)
- Click the title for the history list. Double-click it to shrink the window to one line.

**Minimap button:** left-click to show or hide, right-click for settings, shift-click to reset, drag to move.

### Settings
Choose rows and what the PvP row shows. Also: per-hour rates, time to level, lock, minimap button, size and background opacity, recording dungeon runs and battlegrounds, pausing while AFK, resetting on login, and gold and XP per hour goals (the rate turns green when you beat them). **Restore defaults** puts everything back to the recommended set and keeps your data.

### Commands
| Command | Does |
|---|---|
| `/sst` | List the commands |
| `/sst reset` | Start a new session (the old one is kept) |
| `/sst defaults` | Put the settings back to the defaults |
| `/sst pause` | Pause or resume the timer |
| `/sst lock` | Lock the window in place (toggle) |
| `/sst hide` / `/sst show` | Hide or show the window |
| `/sst options` | Open settings |
| `/sst runs` | Open the history list |
| `/sst sources` | Show or hide the sources window |
| `/sst days` | Show or hide the graph |
| `/sst week` | Show last week's and this week's summary |
| `/sst goal gold 10` / `/sst goal xp 60000` / `/sst goal off` | Set per-hour goals |
| `/sst report` (`say`, `party`, `raid`, `guild`) | Post a one-line summary to chat |
| `/sst minimap` | Show or hide the minimap button |
| `/sst scale 1.2` | Resize (0.5 to 2) |

### Good to know
- The session never resets on its own, only when you press reset (or at login if you turn that on). Logging out pauses it, and it picks up where you left off.
- Each character keeps its own sessions. The graph can show all your characters together.
- Auction sales and expired auctions count when you take them from the mailbox.
- Works with Titan Panel, ElvUI, Bazooka and other data broker bars if you have one.
- Lightweight: no libraries, no dependencies, one Lua file.
- Read-only: it listens to normal game events and draws text. It automates nothing.

---

## Changelog
See CHANGELOG.md (the packager posts it with each release).
