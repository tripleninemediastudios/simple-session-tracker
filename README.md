# Simple Session Tracker

A small Details!-style World of Warcraft addon (Classic / WoW Forever) that tracks your play session in one window:

- **Time**: session timer (pause for AFK)
- **XP**: XP gained, plus XP per hour
- **Gold looted**: coin you actually looted (group shares count) and quest reward gold, plus per hour
- **Loot (vendor)**: vendor value of looted items
- **Total**: coin + loot, plus per hour

Title bar: padlock (lock), gear (settings), pause, reset, hide. Minimap button: left-click show/hide, shift-click reset, right-click settings, drag to move. Commands: `/sst`.

Read-only: it listens to game events and draws text. No automation, no libraries.

## Install
Download from CurseForge, or copy `SimpleSessionTracker.toc`, `SimpleSessionTracker.lua` and `icon.tga` into `World of Warcraft\_forever_\Interface\AddOns\SimpleSessionTracker\`, then restart the game.

## Development
- Work on a feature branch (for example `feature/tweaks`). Every push builds a test zip (Actions, "Test build"), and nothing is uploaded.
- `dev-install.ps1` copies the working copy into the game's AddOns folder; then `/reload` in game.
- Merge to `main` when it's ready.

## Releasing
Tag `main` with a version and push the tag:

```
git checkout main && git pull
git tag v1.0.1
git push origin v1.0.1
```

The "Package and release" workflow ([BigWigs packager](https://github.com/BigWigsMods/packager)) builds the zip, fills in the version, creates a GitHub release and uploads to CurseForge.

One-time setup for the CurseForge upload:
1. Add the line `## X-Curse-Project-ID: <id>` to `SimpleSessionTracker.toc` (the id is on the CurseForge project page).
2. Create an API token at https://legacy.curseforge.com/account/api-tokens and save it as the repository secret `CF_API_KEY` (GitHub: Settings > Secrets and variables > Actions).

Without those two, a tag still makes a GitHub release, just no CurseForge upload.
