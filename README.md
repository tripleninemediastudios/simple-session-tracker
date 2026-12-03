# Simple Session Tracker

A small Details!-style World of Warcraft addon (Classic / WoW Forever) that tracks your play session in one window:

- **Time**: session timer (pause for AFK)
- **XP**: XP gained, plus XP per hour
- **Coin looted**: coin you actually looted (group shares count), plus per hour
- **Loot (vendor)**: vendor value of looted items
- **Total**: coin + loot, plus per hour

Title bar: padlock (lock), gear (settings), pause, reset, hide. Minimap button: left-click show/hide, shift-click reset, right-click settings, drag to move. Commands: `/sst`.

Read-only: it listens to game events and draws text. No automation, no libraries.

## Install
Copy the `SimpleSessionTracker` folder into `World of Warcraft\_forever_\Interface\AddOns\`, then restart the game.

## Release
Zip the `SimpleSessionTracker` folder (the folder itself, not its contents) and upload to CurseForge. Listing text: `curseforge-page.md`.
