# Simple Session Tracker

<img src="art/logo.png" alt="Simple Session Tracker logo" width="256">

A small World of Warcraft addon (Classic / WoW Forever) that tracks your play session in one window.

- **Rows:** time, XP (per hour, time to level), loot value, net gold. Optional rows: quests, expenses, auction house, professions (gathering and crafting), skill-ups, reputation, combat, PvP. Click a row for its breakdown, hover it for details.
- **Dungeon runs and battlegrounds** are tracked on their own while the session keeps counting.
- **Zone visits:** each time you enter a zone it's recorded on its own too, from the first kill, XP or looted gold.
- **Levels:** when you level up, everything you did on that level is saved as one entry.
- **History:** the last 300 sessions, 1,000 runs and 2 years of days are kept. Click the window title to switch between them, or search them by zone, dungeon, boss, mob, item or date.
- **Graph:** days, weeks or months, for one character or all of them. Pick from 16 stats and show them as a line or bars, per hour or as a running total.
- **Sources window:** which mobs give the most XP or gold.
- **Auction profit:** remembers what you paid for items (bought or crafted), shows the real profit when they sell, and puts break-even and profit in item and recipe tooltips.
- **Reminders** (optional): gathering tracking off, sleeping bag buff or Well Fed missing or running out.
- **Compare with your group** (off by default): party members who both turn it on see each other's XP and net gold per hour.
- **Auction house undercut** (on by default): a price filled in from a listing on the default auction house goes 1 copper under it. A listing that's only yours and typed prices are left alone.

Title bar: padlock (lock), gear (settings), pause/play, reset, hide. Minimap button: left-click show/hide, right-click settings, shift-click reset, drag to move. Commands: `/sst` opens settings, `/sst help` lists the rest (`/sst defaults` resets the settings).

Read-only: it listens to game events and draws text, no libraries. The one exception is the auction house undercut, which only changes the price in the box; it never posts or buys anything. It writes in chat to others only when you ask: `/sst report`, or one line to your party after a dungeon run if you turn that on. With "Compare with your group" on, it also sends your level, rates and session time to your party.

The full player-facing description is in `curseforge-page.md`. Changes are listed in `CHANGELOG.md`.

## Install
Download from CurseForge, or copy `SimpleSessionTracker.toc`, every `.lua` file and `icon.tga` into `World of Warcraft\_forever_\Interface\AddOns\SimpleSessionTracker\`, then restart the game.

## Development
- Work on the `dev` branch; it is merged to `main` for a release. Every push builds a test zip (Actions, "Test build"), and nothing is uploaded.
- `dev-install.cmd` (double-click it, or run it from a terminal) copies the working copy into the game's AddOns folder; then `/reload` in game. A change to the `.toc` needs a full game restart.
- Add a line under `## Unreleased` in `CHANGELOG.md` for anything players will notice.
- Merge to `main` when it's ready.
- The Lua file is close to Lua's limit of 200 local variables in one scope. Put new helpers inside a table or a `do ... end` block, not as new top-level locals.

## Tests
The tests in `tests/` run the addon without the game: real Lua 5.1 with a fake WoW client. They run on every push and pull request (Actions, "Tests"). To run them yourself you need Python 3.12 and, once, `lupa`:

```
py -m pip install --target tests\.lib -r tests\requirements.txt
py -I tests\run.py                  (everything; -k repair for some, -v for each one's name)
py -I tests\run.py --addon <path>   (another working copy)
```

The run compiles every Lua file, shows how close each is to Lua's limits (200 locals, 60 upvalues), checks that the `.toc`, `dev-install.cmd` and `.pkgmeta` agree on the files, then runs `tests/cases/*.lua`. It exits with 1 if anything fails. A bug that isn't fixed yet can have a test marked `T.known`: it's listed, but doesn't fail the run. Use made-up names and data in tests, never your own saved data.

## Branches
Feature branches go into `dev` by pull request. When a batch is ready for play testing, `dev` is merged into `rcqa` (release candidate) and that's what gets played. Once it checks out in game, `rcqa` goes into `main` and is tagged (below). Hotfixes branch from `main` and are merged back into `rcqa` and `dev`.

## Boat and zeppelin times
`ShipTimes.lua` is made by `tools\ship-times.py` from the game's `TaxiPathNode` table (how it works is explained at the top of the script). When a game update changes a route, export that table as CSV and run it again.

## Releasing
First, with WoW closed or after a `/reload`, merge your own timed flights into `FlightTimes.lua` (every release):

```
py -3 tools\merge-flights.py            (shows what would change)
py -3 tools\merge-flights.py --write    (updates FlightTimes.lua)
```

Then rename `## Unreleased` in `CHANGELOG.md` to the new version, merge to `main`, then tag and push the tag:

```
git checkout main && git pull
git tag v1.2.0
git push origin v1.2.0
```

The "Package and release" workflow ([BigWigs packager](https://github.com/BigWigsMods/packager)) builds the zip, fills in the version, creates a GitHub release and uploads to CurseForge with the changelog. The project page description doesn't update by itself: paste it from `curseforge-page.md` when it changes.

One-time setup (already done): `## X-Curse-Project-ID` in the `.toc`, and a CurseForge API token saved as the repository secret `CF_API_KEY`.
