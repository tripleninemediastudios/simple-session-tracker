# CurseForge listing: Simple Session Tracker

**Name:** Simple Session Tracker
**Summary (one line):** A small Details-style window that tracks your session: time, XP, coin looted and loot vendor value, with one-click reset.
**Category:** Data Export (secondary: Combat)
**Game versions:** Classic / WoW Forever (Interface 16001)
**License:** (Jack to choose; MIT suggested)

---

## Description (paste into the project page)

**Simple Session Tracker** shows how your play session is going, in one small window that stays on screen. It's styled like a damage meter, with one bar for each stat.

| Row | Shows |
|---|---|
| **Time** | How long the session has run (pause it when you go AFK) |
| **XP** | XP gained this session, plus XP per hour |
| **Coin looted** | Coin you actually looted (your share in groups counts), plus per hour. Vendor sales, AH sales and repairs are not counted |
| **Loot (vendor)** | Vendor value of the items you looted, plus how many items |
| **Total** | Coin + loot value, plus per hour |

**Buttons in the title bar**
- **Padlock**: lock or unlock the window (gold = locked)
- **Gear**: open settings
- **II**: pause or resume the timer
- **R**: reset the session
- **x**: hide the window (`/sst show` brings it back)

**Minimap button**
- Left-click: show or hide the window
- Shift-click: reset the session
- Right-click: settings
- Drag: move it around the minimap

**Settings**
- Choose which rows to show
- Per-hour rates on or off
- Lock the window
- Size and background opacity sliders
- Minimap button on or off

**Commands**
| Command | Does |
|---|---|
| `/sst` | List the commands |
| `/sst reset` | Start a new session |
| `/sst pause` | Pause or resume the timer |
| `/sst lock` | Lock the window in place (toggle) |
| `/sst hide` / `/sst show` | Hide or show the window |
| `/sst options` | Open settings |
| `/sst minimap` | Show or hide the minimap button |
| `/sst scale 1.2` | Resize (0.5 to 2) |

**Good to know**
- Your session never resets on its own: it only resets when you press reset. Logging out pauses it, and it picks up where you left off next time you log in.
- Each character keeps its own session.
- It's lightweight: no libraries, no dependencies, one small Lua file.
- Read-only: it listens to normal game events and draws text. It automates nothing.

---

## Changelog
**1.0.0**: first release.
