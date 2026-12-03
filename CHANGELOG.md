# Changelog

## Unreleased

- Dungeon runs (setting, off by default): each dungeon or raid run is tracked on its own while the session keeps counting. The window switches to the run (titled with the dungeon name) while you are inside, and back to the session when you leave. Runs are saved when you leave (a corpse run keeps the run open for 10 minutes)
- Session history: resetting keeps the old session. Click the window title to switch between the current session, past sessions and dungeon runs; hover one for a full summary
- Sources: click the XP, Coin, Loot or Total row to list which mobs and sources it came from, or turn on the sources window for Details-style XP and gold bars
- XP row: time to next level, and a "rested" tag while you have rested XP
- Hover any row for details: XP per hour, kills and XP per kill, kills to level, quest vs kill XP, loot by quality, best drops
- Hover explanations on every button and setting
- Double-click the title to shrink the window to one line
- Pause while AFK (setting, on by default)
- Reset session on login (setting, off by default)
- /sst report [say|party|raid|guild]: post a one-line summary to chat
- Skill-ups row (off by default): skill points gained in each profession and weapon skill (Engineering 210 > 225 = +15); levels gained show in the XP hover
- Gathering row (off by default): what you got from mining, herbalism, skinning and fishing, with counts per item and vendor value
- Fixed: hiding the window stopped the timer

## 1.0.0

First release.

- Small Details-style window showing your session: time, XP gained, coin looted, and the vendor value of looted items
- Optional per-hour rates and a Total row (coin + loot value)
- Session keeps counting across logins and only resets when you press Reset; time pauses while you're logged out
- Pause button, plus a confirm dialog before resetting
- Padlock button to lock the window in place (red = locked, yellow = unlocked)
- Remembers its position, stays pixel-steady anywhere on screen
- Settings window: choose rows, per-hour rates, lock, minimap button, size and background opacity
- Minimap button: left-click to show/hide, right-click for settings, shift-click to reset
- Slash commands: /sst (show/hide), /sst reset, /sst config, /sst lock
