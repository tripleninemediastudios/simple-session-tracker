# Changelog

## Unreleased

- Levels: each time you level up, the level you finished is saved to the list under the window title as "Level 23", with everything you did on it across all your sessions: time, XP, gold, loot, kills and more. Click it to see it in the window, or find it with the search box. The level you're on when you install this is marked "part", since its start wasn't tracked.
- Auction profit: SST now remembers what you paid for items (auction buys, COD, vendor buys, and crafted items at what their mats cost you), account-wide. Auction deposits and cancel fees add to it (a deposit is taken out again when the item sells, as it comes back with the gold); selling, vendoring or crafting with the items takes from it. Buying an item back from a vendor puts its cost back.
- Profit tracker: when an item sells at the auction house, its real profit (what you got after the cut, minus what it cost you) shows in the Auction house row: "Profit on sales" with the return on what they cost, today and the last 7 days, all your characters so far, what you hold that's not sold yet, your bags at market, and your best flips. Click the row for a Profit list per item.
- Flip calculator: an item you bought or crafted shows in its tooltip what you paid, the break-even price after the 5% auction cut, a target price (10% margin, change it under Settings > Auction house) and the profit at the market price now.
- Crafting calculator: a recipe's tooltip shows what its mats cost (what you paid, else the market or vendor price), the break-even price, and the profit per craft, also for the number you asked to make.
- At the auction house, other items show their usual price (from your own sales first, else the price addon, with how much history backs it) and what to buy under for your margin.
- What you paid is kept for up to 1,000 items; one untouched for 4 months is dropped. Vendor food, water and ammo aren't counted (they're used, not sold). A sale whose mail doesn't say how many sold is counted only for items that don't stack.
- Auction prices can now come from Forever Profiteer too (its usual price), next to TSM and Auctionator. Pick which one is asked first in the new "Prices from" drop-down (Settings > Extra rows); the others fill in items it doesn't know, and the list shows which ones you have. Restore defaults sets it back to TSM too.
- Drop rates: hover an item in an opened row (Loot, Professions) to see how often it came from each source: "1 per 3.2 kills" for mobs, "1.6 per node" for mining and herbs, per catch for fishing. A mob only gets a rate from kills that were counted, so gray mobs don't skew it.
- Farm goals: `/sst farm 40 Thorium Ore` (or shift-click the item) counts what you loot from then on, with items per hour and the time left. Progress shows when you hover the Loot rows or the item, and a chat line tells you when it's reached. `/sst farm` shows progress, `/sst farm off` clears them. A new session starts the count over.
- Your characters: hover "Your characters" at the bottom of the window title's list (or `/sst alts`) for each character's level, gold, rested XP (estimated while logged out) and when you last played it, plus your gold on all of them. Each character shows after its next login.
- Best clear: a dungeon run with every boss down that beats your fastest one (per wing, like Scarlet Monastery's; your saved runs count too) says "new best clear" in chat, and the run's hover shows your best time.
- XP tooltip: under Rested XP, where your rested XP runs out (the level and how far into it) and how big the pool is in levels.
- XP tooltip: the quests you have ready to turn in and how much XP they give, as a share of a level, or that it's enough to level up. Your Well-Rested bonus is counted.
- Time to level at the pace you're going right now: hover the XP or Time row for a line based on your last 10 minutes, next to the one based on the whole session.
- Zone visits: each time you enter a zone it's now recorded on its own, like a dungeon run, while your session keeps counting too. A visit starts with the first kill, XP or looted gold there. Click the window title to open the visit you're on or any past one, with all its rows and breakdowns. Leaving pauses a visit and coming back within 5 minutes carries it on; logging out for longer ends it. Visits under a minute aren't kept. Dungeons and battlegrounds stay runs of their own, and flying over a zone doesn't count. The last 500 visits are kept. Turn it off with "Record zone visits" in settings.
- Instance limits: hover the minimap button, or the Time row inside a dungeon, to see how many new dungeon and raid copies you entered in the last hour (on WoW Forever the limit is 5 per dungeon) and 24 hours, on all your characters, and when the next slot frees up. Walking back in, a corpse run or a /reload doesn't count again; battlegrounds don't count. A reset by your party leader is counted once a boss you already killed is up again, so the real number can be higher. `/sst limits` shows it any time, and "Show instance limits" in settings hides it.
- The list under the window title shows 10 runs, zone visits and sessions at a time (was 15), so it fits the screen.
- Reminders (each off by default, Settings > Reminders): gathering tracking is off, the sleeping bag's Well-Rested buff or Well Fed is missing or about to run out (these two only while leveling). A line at the bottom of the window for a minute, plus a chat line if you want one. No sounds, and nothing in a fight, in town, dead, on a flight or AFK.
- Compare with your group (off by default): party members who also run SST and turn this on see each other's XP and net gold per hour. Hover the XP or Net gold row, or type `/sst group` (`/sst group on` / `off`, or "Compare with your group" in settings). Only your level, those two rates and your session time are sent, only to your party, never in a raid or battleground. Where the game blocks addon messages (boss fights, some instances) it waits.
- Search your history: a box at the top of the list under the window title finds past runs, zone visits and sessions as you type, by zone, dungeon, boss, mob, looted item or date ("dec 24"). Every word has to match, and all saved history is searched. Escape brings the normal list back. `/sst find thorium ore` opens the list with the search done.
- Dungeon runs: hover a run (the Time row, or a run in the title list) to see your other runs of the same dungeon: how many, average time, XP and loot per hour, and how this run compares (+12% / -8%). In a dungeon with wings (Scarlet Monastery), only runs of the same wing.
- Runs to level: inside a dungeon, the XP tooltip shows about how many more runs like your average one there it takes to level.
- Gold to reach: a new goal under Goals in settings (or /sst goal reach 100), like saving up for a mount. Hover Net gold for how much is left and the time to get there at your net gold per hour; one chat line when you reach it.
- Post a summary to my group (Settings > Tracking, off by default): when a dungeon run ends, one line to your party with time, XP, loot and kills. Never in a raid or battleground, and after you've left the dungeon only while someone from that run is still in your group.
- Copy as text (in the title list, or /sst export): what the window shows as plain text, ready to copy into a chat, a forum post or a spreadsheet.
- Fix: after jumping off a boat and riding away, its countdown now stops.
- Fix: the goal boxes in settings give the keyboard back when a fight starts, and Restore defaults inside a dungeon starts recording it.
- Fix: the list stays right under the window's title while its length changes.
- Fix: the Feathermoon boat's two docks had their names swapped, so it said it was going to the dock you were standing at.
- Fix: the fight with the last boss counts in a cleared run's combat time, and fights are no longer lost on a reset, a /reload or at midnight.
- Fix: a kill by your group or pet no longer hides a later one of yours that gives no XP.
- Fix: walking on deck as a boat leaves no longer sets a wrong time for it.
- Fix: the crafting bar stays put between crafts made one at a time, and the flight hover shows seconds.
- Fix: a /reload in a battleground no longer counts your killing blows twice on Classic.
- Fix: the last boss's loot, XP and kill now count in a cleared dungeon run. The run was saved before you could loot it, so its gold per run and per hour was too low.
- Fix: failed auction buys and bids no longer count as bought, a buy right after posting is no longer called a deposit, and bids won days ago count when you collect them.
- Fix: lifetime gold sources keep your richest mobs, chests and group shares once there are many mobs.
- Fix: the window and your totals now survive a damaged saved entry, or the game hiding your name at login.
- Fix: trained skills no longer have "available" after their name in the Training list.
- Fix: the `/sst bug` window gives the keyboard back when a fight starts.
- Fix: a separate timer bar no longer keeps a boat's text while you're on a flight it doesn't know.
- Fix: saved drop lists stay small at max level.
- Fix: auction buys and bids count right when you buy out an item you also had a bid on, have several bids on the same item, or buy a stack.
- Fix: the sleeping bag timer now also works when the game isn't in English.
- Boats and zeppelins: while the ship is at the dock, the bar shows when it leaves. A boat with three stops shows the next one; hover it for where it goes after that. Times in the hover say m and s, like "1m 19s", and so does the session time on the minimap button.
- Boats and zeppelins: the time now shows from about 250 yards away, for the dock closest to you, so you can see it while you're still walking there. "+2" means there are two more close by, like at Auberdine: click the row to list them, soonest first, and click again to hide them.
- Boats and zeppelins: by a campfire, in a sleeping bag, while crafting or AFK, the boat's time now shows on its own line under that timer instead of disappearing.
- The settings window is shorter: "Other windows" moved to the left column, so it hardly shrinks on small screens.
- Fix: the summary of a session or lifetime total with many skill-ups no longer grows taller than the screen (the top 5, then how many more).
- Fix: making the windows bigger while the graph is open no longer pushes the graph past the edge of the screen.
- Fix: gold, loot, kills and dungeon runs still count right when the game hides a repair cost, an item's details, the killing blow total or the dungeon's name for a moment.

## 1.8.0

- Boats and zeppelins: at a dock, a bar like the flight timer counts down until the next one arrives and says where it goes. It hides while the ship is at the dock. On board, it counts down to the next dock, from a few seconds after the ship leaves. Times are worked out from the server's clock and marked ~ as an estimate; ride a ship once and it's set exactly. Turn it off under Settings > Timer bars.
- Fix: a dungeon run is no longer split in two when you walk out and back in, run back to your corpse or log in inside. SST tried to tell from the enemies you met whether the dungeon had been reset, but the game scrambles that information. Your own reset still ends the run at once. A reset by your party leader is noticed when a boss you already killed is up again; to start fresh sooner, type `/sst endrun` before you go back in. Once the final boss is down, walking out saves the run.
- Fix: bosses that are rare, summoned, often left alive or can't be fought by your faction (Lordaeron Captain, The Lost Dwarves, Lyn the Ignored, King Op, Avatar of Hakkar, Princess Moira Bronzebeard, Cho'Rush the Observer, Mana Wraith) no longer keep a dungeon from counting as cleared. They still show when you kill them.
- Fix: the Bosses list uses the names bosses have in the dungeon (The Baron, Magmatus, Arcanic Enigma, Overlord Mugg and others), and boss kills count on every dungeon difficulty.
- Boss lists for Hyjal Summit and The Barrow Deeps.
- Fix: auction sales no longer show up as Mail from players when the mailbox is still loading item names. Mail gold now goes to the right line in Net gold.
- Fix: an expired auction you can't take because your bags are full counts as one failed auction, not two, when you try again.
- Fix: a mail whose subject the game hides no longer causes an error when you take it.
- Fix: quest gold counts as Quest rewards every time. It could land under Looted coin (or Vendor sales, or Other mail), and the coin you looted next was then called quest gold.
- Fix: gold after a visit to the mailbox goes to the right line. SST could think the mailbox was still open until you visited a vendor or trainer, so looted coin showed as Other mail and other costs as Mail postage.
- Fix: bank slots show as Bank slots under Spent.
- Fix: after a trade at the mailbox or a vendor, gold from that window goes to the right line again.
- Fix: buying from a vendor after selling a damaged item no longer counts part of the price as repairs.
- Fix: repairing while your junk is being sold shows under Repairs. The game can take the repair cost out of the gold of a sale, and it was missing from both lines.
- Fix: on the auction house, a plain bid shows as bought only once you win it. A lost bid used to stay under Bought.
- Fix: a fight while the timer is paused, or the part of one from before a reset, no longer adds combat time the session never counted. Lifetime totals still count all of it.
- Fix: asking to land early on a flight path no longer saves the short flight as that route's time.
- Fix: a mob looted soon after a fishing cast that caught nothing no longer counts as fishing.
- Fix: when the game hides your level or XP for a moment, the window keeps updating and XP counts again once it shows.
- Fix: a level gained while the addon was off no longer shows its "Time on this level" as exact.
- Fix: loot, XP, skill-ups and reputation are read right in game languages that number or reorder the parts of those chat lines.
- Fix: a run with a boss kill is always saved. A lone boss (Lord Kazzak, Herod) could be dropped, with chat saying it was saved.
- Fix: battleground wins and losses count in your session, day and lifetime also when the battleground isn't recorded as a run (a dungeon run is paused, or recording is off).
- Fix: with "Reset session on login" on, the old session and run show when you logged out as their end, not when you logged back in. Same for a battleground you were disconnected from.
- Fix: around a daylight saving change, the weekly summary and the daily graph could count one day twice and skip another. The all-time graph no longer misses your first day before noon.
- Fix: the last minute before midnight reaches your account's daily records right away, so your other characters see the whole day.
- Fix: the first login of a new character no longer moves the account's lifetime "kills with no honor" into kills.
- Fix: time by zone matches the Time row: it fell behind at a low frame rate and after loading screens, and a dungeon run counted zone time before its first kill.
- Fix: hovering the Net gold, Expenses, Quests, Combat, Reputation and PvP rows shows their details again (they had gone missing).
- Fix: the title bar buttons (hide, reset, pause, settings, and the ones on the sources window) show their tooltips.
- Fix: percentages in the opened Loot (auction) row are shares of the auction value, and AFK's share under Time no longer goes over 100%.
- Fix: the graph no longer stops drawing with All characters, Split by character and Compare > Previous period on together.
- Fix: the graph stays marked as open when you hide the interface (Alt+Z), so it's back after a /reload. Its lists stay on screen, and a long running total of time no longer crowds the scale with numbers.
- Fix: the list under the window title shrinks to fit the screen when the window is set to a big size, and clicking the title right after dragging the window opens it on the first click.
- Fix: `/sst report` works on clients that moved the chat function, posts to the battleground's group in a battleground, and a mistyped channel posts nothing.
- Restore defaults also puts the auction price source back to TSM.
- Settings update right away when you use a command (size, minimap button, goals, sources) while they're open.
- Long text in a row is cut short in a narrow window instead of running over the row's name.
- Lighter: open lists, the all-characters graph, the separate timer bars and Open All at the mailbox do less work.

## 1.7.0

- Fix: a mail error from the inbox (bags full) while a gold send was waiting no longer drops the send, so gold mailed to an alt isn't booked as postage.
- New "Report a bug" button in settings (or `/sst bug`): a small window with the link to report a bug or ask for a feature, and a line with your version, game build and last saved errors, each ready to copy.
- Fix: killing a dungeon's final boss before the others (like Bazil Thredd before the rest of the Stockade) no longer ends the run. It keeps going, so the bosses after it still count, and it ends and is saved once every boss is down, or 2 minutes after you walk out (step out and back in sooner and it carries on). Dying after the final boss and coming back to life outside ends it the same way. With every boss down it still ends right at the last kill, as before.
- Bosses drop-down: a green check marks each boss that's down (with the run time at the kill) and a gray dot each one still to go; the final boss is tagged "final". The row says "cleared" only when every boss is down, and "final boss" when the final one is down with others skipped.
- The XP row now hides by itself at max level, since there's no XP left to gain. To keep it anyway, tick "XP" in settings on that character.
- Fix: the `/sst help` line showed "partyaid" for the report channels (the game read "|r" as a color code); it now reads say/party/raid/guild.
- `/sst week` leaves out XP for a week with none (at max level), and `/sst scale` says the scale it set.
- Fix: time and gold inside a building in town (an inn, a town hall) count toward its zone. The game names the building there, so "Darkshire Town Hall" or "Lakeshire Inn" showed up as zones of their own in the Zones row and in repairs by zone.

## 1.6.0

- `/sst` on its own now opens settings; `/sst help` lists the commands (as `/sst` did before).
- Settings: a long setting name wraps onto a second line instead of running into the next column, clicking or hovering a setting's name works like its box, and the auction house setting has its own section.
- Auction house undercut (on by default): when you place an item to sell on the default auction house, the price it fills in (the cheapest listing) is set 1 copper lower, and so is the price of any listing you click. A listing that's only yours keeps its price (shared with others at that price, it's still undercut), a price you type is never changed, and nothing is added to the auction house window. Turn it off with "Auto undercut auction house prices (1c)" under Auction house in settings.
- Steadier: each job SST runs every second is now guarded on its own, so one error can't stop the others or freeze the window; a hidden loot count no longer causes an error.
- Smaller saved data: past sessions keep a lighter graph (180 points, enough to draw it), and data an older version left behind is removed. Long sessions used to add ~130 KB each to the saved file. History now has generous limits so the file can't grow forever: the last 300 past sessions, the last 1,000 dungeon and battleground runs, and the last 2 years of daily records. Lifetime totals are kept separately and never shrink.
- Copper is now left out of amounts of 1 gold or more (12g 34s), and always shown under 1 gold. Turn on "Show copper" (Settings > Window) to see it everywhere. This replaces the "Hide copper" setting.
- Fix: battleground wins and losses now count in lifetime totals too (from now on).
- Fix: two identical COD mails paid within a few seconds are both counted as COD payments (the second could land under postage).
- Fix: tooltips and the graph's hover details no longer pop up when the window is under another one, like your bags. Scrolling over a window on top no longer scrolls the list under it.
- New Pickpocketing line in Loot (vendor), Loot (auction) and Net gold > Gained. In Loot it opens to the gold and each item you picked; in Net gold it opens to the gold per mob. It shows once you've picked a pocket, and that gold and loot no longer mix with what you loot from kills. Picking a pocket also no longer starts a dungeon run's timer. A body looted right after a resisted pick counts as normal loot, not as a pocket.
- Fix: PvP on WoW Forever. Honorable kills now count (world PvP and battlegrounds), read from the game's own kill counter instead of chat lines this client no longer gives addons. Honor is read from your Honor currency, so kills, objectives and bonus honor all count, and spending honor doesn't take any away. The Rank stat and its tooltip show your Forever rank and progress to the next one (they said "no rank" before). Killing blows now count in world PvP too (from the game's Total Killing Blows statistic), and wins/losses use the newer match-result call.
- New PvP stat: Kills with no honor (players you killed that gave no honor, like ones too low level or killed too often). On by default; shown in the PvP row once you have one, and always in its tooltip.
- Kills now count at max level and for gray mobs (they used to come only from XP). The game's killing blow total also counts mobs, so a killing blow only counts as PvP in a battleground, with an honorable kill, or with a hostile player targeted.
- Net gold: the lines under Gained and Spent now open with a click (+) to show what's in them: items sold and bought at vendors (with counts, buybacks marked), skills trained, flight routes, quests that paid gold, repairs by zone, auction sales, purchases, deposits and cancel fees per item, COD payments, gold mailed per person, and looted coin by source. Gold no detail covers shows as "Not itemized". Item lines show the item's tooltip on hover.
- New Net gold line: Trades (gold given or received in a trade, by player). It used to land in "Other"; what's left in "Other" now opens by zone.
- Fix: auction sales collected with Open All were counted twice in the Auction house row.
- Fix: gold you mail is seen again (it was counted as postage), COD payments are counted once, and "Gold from" in the Mail list now fills in, by sender. Mail gold SST can't place shows as "Other mail" (it used to say Auction sales).
- Fix: two of your characters with the same first name keep their own records.
- Flight timer: the druid-only flights out of Moonglade (Nighthaven to Rut'theran Village or Thunder Bluff) are now tracked. They start from a talk option, not the flight map, so the timer used to show nothing. Until you've flown one, it counts down from the flight-map route between the same places (about 3:54 to Rut'theran Village, 9:06 to Thunder Bluff, marked ~). The first flight is timed, then later ones are exact. Any other flight a talk option starts is learned the same way: where it goes is saved when you land.
- Net gold: gold paid at the transmogrifier now has its own "Transmog" line under Spent (it used to land in "Other").
- Flight times: 13 more routes updated or added from real timed flights.
- New Bosses row for dungeon and raid runs (on by default; Settings > Extra rows). It shows bosses killed out of the total, like "4/20". Click it to see each boss: killed (green, with the run time at the kill) or still to go. Rare, summoned and event bosses show when you kill them but don't count. In dungeons with wings (Scarlet Monastery, Dire Maul, Blackrock Spire, Stratholme) only the wings you've killed a boss in count. When the last boss is down the run is cleared: it ends and is saved right away. Leftover trash in that copy starts no new run; your own reset, a boss kill (a reset copy or a wing you haven't done) or 90 minutes outside does. Saved runs keep their boss times. Boss lists come from the game's own encounter list.
- Dungeon runs: after you clear a dungeon, reset it and go straight back in, the new run now starts with the first mob of the new copy (it used to wait for the first boss if the reset message was missed). The reset message is also matched without regard to case.
- Dungeon runs: a reset by your party leader is now noticed too. SST reads which copy of the dungeon each enemy belongs to (a reset makes a new copy), so the first enemy you see in a new copy saves the old run (ended when you left) and starts a new one. Only enemies of that dungeon count, never pets, friendly NPCs or units from another map. Before, only your own reset was noticed, and a leader's reset kept the old run going for up to 90 minutes.

## 1.5.15

- Flight times: 6 routes updated from real timed flights.
- Fix: standing up in a sleeping bag (a jump, a step or the sit/stand key) without moving off it no longer keeps the sleeping bag timer counting. The bar shows "Stood up" and starts over when you lie back down (stacks only build lying down).
- Fix: the sleeping bag timer counts the Well-Rested stacks you already have. With 1 stack it now shows 2 minutes (a minute per stack still needed) instead of a 1-minute "refresh", and the bar shows your real stacks (1/3, 2/3). Only with all 3 stacks is it a 1-minute refresh.
- Fix: the window title's tooltip goes away when you click it and stays away while the session list is open.

## 1.5.14

- New Crafting timer bar (under the Time row, like the sleeping bag bar): while you craft it shows what you're making, how many are done of how many you asked for (12/30 with Create All) and the time left for the whole batch. Moving, an interrupt or running out of mats ends it. Turn it off under Timer bars in settings; it can also be its own movable bar.

- Net gold: "Mail & auction sales" is now Auction sales, Mail from players and Outbid refunds (gold back from a bid you lost, which evens out its cost). Mail gold is labeled by the mail it actually left (the inbox is checked after each change), and your cancelled auctions no longer show up as items from players. Gold mailed to or from your own characters (any that have logged in with Simple Session Tracker) is a transfer, so it no longer counts in Net gold or gold per hour; turn on "Count gold mailed between my characters" under Net gold in settings to count it. Gold to and from other players counts. Click Mail from players to see gold by sender (your characters marked alt), items received with their value (for reference, never counted as loot), COD paid per item, gold sent per person and postage. Auction sales, COD and postage always count.

- New setting "Hide copper" (Settings > Window): money shows gold and silver only (12g 34s instead of 12g 34s 56c). Amounts under 1 silver still show their copper. Off by default.

- AFK chat line now says "timer paused while you're AFK", to match "timer resumed" (XP and loot keep counting while paused).

- Locking the window (or the graph) now hides its resize corner too; unlock to get it back.

- Dungeon runs pause when you leave (walk out, hearth, release after dying) and carry on when you walk back in, instead of ending at the door. While a run is paused the window shows your session, and the run again when you walk back in. A run ends and is saved when you reset the dungeon, when you enter a different dungeon, after 90 minutes outside (counted from logout if you log in outside), or with the new `/sst endrun` (use it after a reset by the party leader, which isn't always noticed). Battlegrounds still end when you leave; a battleground during a dungeon run (even one whose queue pops inside) pauses the dungeon run and isn't recorded as a run of its own (it still counts in your session).

- Hover a line in an opened row for more: items (loot, quest rewards, gathering, crafting, mail, auctions) show the game's own item tooltip; mobs and other sources (XP and Gold looted lists) show what they gave you: kills, XP and XP per kill, gold and items, gold per kill and value per kill (gold + items).

## 1.5.13

- New logo: a golden pocket watch over four row bars, now also the addon icon (AddOns list, minimap button, data broker).

## 1.5.12

- Lifetime totals keep counting time while the session is paused (also while paused for AFK). Pausing stops only the current session, today and the dungeon run. AFK time is still tracked and shown in the Time tooltip.
- Time row: AFK is its own line in the split, instead of being counted as "In town" or "Out and about". It shows the moment you go AFK, marked "(now)", and includes AFK time the paused timer did not count.
- AFK bar: the moment you go AFK, a bar under the Time row counts up how long you've been away (it says "timer paused" when the AFK pause is on). Turn it off under Timer bars in settings.

## 1.5.11

- Flight times: 2 routes updated from real timed flights (Lakeshire > Stormwind, Talonbranch Glade > Auberdine).
- Any screen size or UI scale: the settings window shrinks to fit when it would run off screen, the graph is cut down to the screen, and section lines stay crisp.
- Settings: section headers are clearer (a larger title with a thin line under it).
- Settings: "Also as separate bars" is now "Also show independently (movable)", with a clearer tooltip: the timers always show in the main window, and this adds a bar for each one that you can drag anywhere.

## 1.5.10

- Fix: the data broker icon (Titan Panel, ChocolateBar and similar) now shows the addon's icon.
- Times of a day or more show in days everywhere (e.g. 2d 4h instead of 52h 00m), including time to level 60 in the XP tooltip.
- "Time to level 60" in the Time row tooltip: played time left at your pace, at this session's pace, at your lifetime pace and at your goal pace (the suggested pace with no goal), your XP per hour (and its % of the suggested pace), and the XP left. Your pace (last 7 days, or lifetime) is compared with the suggested pace at the levels you earned it, then carried through every level still to go, so it speeds up as you level like real XP per hour does. The XP tooltip's "Time to 60" now uses the same estimate.
- /sst goal: 60k works (60,000), and anything that isn't a number shows the usage line instead of clearing your goal.
- Professions: disenchanting counts (its time in the Time row, its dust and essences in the Professions row). Quick gathering casts are never missed, a Create with no materials adds no time, crafted items get their vendor price even right after login, and Herbalism, Smelting and Disenchanting show in your game's language.
- Fix: crafting was never counted on the WoW Forever client (it uses the modern profession window). Crafting time, items made, mats cost and profit now record for every profession, including First Aid and Cooking. Only the recipe you clicked counts (casting something else with the window open does not), and a Create All keeps counting if you close the window.
- Time row: a "Professions" section with your crafting and gathering time; click it for each profession (Cooking, First Aid, Smelting, Tailoring, Fishing, Mining, Herbalism, Skinning...). Gathering counts while you cast or fish, plus a few seconds to loot and recast; walking between nodes stays "Out and about". Crafting time already saved splits too.
- XP goal is now a pace slider under Goals: from Relaxed to Top levelers (150%), with a red Power farming end up to 200%, with the suggested pace (100%) marked in gold and the slider snapping onto it. The goal rises as you level: at 100% about 13,000 XP/hr at 12, 27,500 at 31, 38,000 at 45 and 48,500 at 59 (about 118 hours played from 1 to 60); under the slider it shows your goal now and the hours from 1 to 60 at that pace. On by default at the suggested pace (anyone with their own XP goal keeps it); far left = off. /sst goal xp auto or /sst goal xp 120% also set it; /sst goal xp 60000 still sets a fixed number (shown as Custom). Gold stays a typed box. Hovering XP or Time colors your rate and pace the same way (green beating the goal, orange under).
- Eating & drinking bar: when the food ends and the drink goes on, the bar keeps the whole meal instead of jumping back. Buff food turns it green on non-English clients too. No more one-frame flash of the meal row when switching to Today or Week.

## 1.5.9

- Lighter on performance, nothing changes in what it shows: it only listens to your own buffs and casts (not every player and mob around you, which adds up in groups and dungeons), works out only the rows you have turned on, and does less work on every frame and event.
- Settings: every timer bar now has its own switch (Flight, Sleeping bag, Campfire, Eating & drinking; all on by default), plus "Also as separate bars". The settings window is reorganized into three columns: rows, timer bars & window, and tracking.
- Eating & drinking bar: while you eat or drink, a bar under the Time row counts down the Food / Drink buff and shows your health and mana. It turns green when there's nothing more to gain: full, and not before any Well Fed buff lands. Where the game hides your health from addons, it turns green when Well Fed lands or refreshes (about 10 seconds into buff food). Drinking after eating keeps the same bar going; getting attacked or standing up ends it. On by default (settings: Timer bars, "Eating & drinking"); also as its own bar if "Also as separate bars" is on.
- Turning on a timer bar or "Also as separate bars" in the middle of a flight, sleep, campfire or meal now shows it right away.

## 1.5.8

- No more Lua error windows from this addon: any error it still hits (in a menu, tooltip or command) shows as one short line in chat instead, with a brief description (like "line 1234: attempt to index a nil value"), and is saved for a bug report. Other addons' errors are untouched.

## 1.5.7

- New Loot (auction) row, off by default: gold looted plus what your loot is worth at the auction house, with vendor price for items no price addon knows. Turn it on in settings to see it next to the vendor row. Click it for gold and items by auction value. Loot from before this update counts at vendor price.
- New setting under Loot (auction): "Auction prices: TSM / Auctionator", pick one (TSM by default). The other addon only fills in items the chosen one doesn't know. Also used for profession values.
- The Loot value row is now called Loot (vendor). It works the same as before.

## 1.5.6

- Sleeping bag and campfire timer bars now also show while the window shows a dungeon run, not only the session.
- They also work inside dungeons, where the game hides buff names from addons: the addon remembers each buff by its spell ID when it sees it outside and recognizes it inside too.

## 1.5.5

- Fewer errors when the game hides values from addons: your status (dead, combat, taxi, mounted, resting), the zone name, XP, rested XP and money are now checked before use, like the AFK fix in 1.5.2.
- Safety net: if something unexpected still fails, the addon skips that one step and keeps running instead of repeating the same error. It notes it once in chat and saves it for a bug report.

## 1.5.4

- Fixed "Simple Session Tracker has been blocked from an action" when entering a dungeon (since 1.5.2). The dungeon timer no longer reads the combat log, which this client blocks for addons. It now starts the run on the kill XP message, when your target or mouseover dies, or when you open loot.

## 1.5.3

- Fixed an error ("attempt to index a secret string value") when the game hides an event's details, such as a profession skill-up line. Any game event that arrives with hidden details is now skipped instead of causing an error, so nothing is counted from that one event.

## 1.5.2

- Dungeon runs: the run timer now starts on the first mob killed after you enter (by you, your pet or your group), not when you zone in. Buffing up and waiting for the group no longer count. The Time tooltip says when it is still waiting. Battlegrounds still start right away.

- Fixed an error ("boolean test on a secret boolean value") from the AFK check when the game hides whether you are AFK. The timer keeps its last AFK state until the game shows it again.
- Hidden-value checks now run before anything else touches the value, also for targets and loot sources.

## 1.5.1

- Fixed an error ("cannot be indexed with secret keys") when targeting or mousing over units the game hides details for.

## 1.5.0

- Flight timer: knows about the Frequent Flier Legacy perk (flights 20% faster), and works out each character's speed over a few flights. Each character keeps its own flight times, so the countdown is right whatever its speed.
- Flight timer: exact times for every flight path built in, Alliance and Horde, so the countdown is right the first time you fly a route. Your own timed flights still take over; the map estimate is only for routes not in the list.
- Flight timer keeps going across a logout or /reload: log back in still on the flight and the countdown picks up where it was.
- AFK time: the Time tooltip shows how long you were AFK and what share of your logged-in time that was, for sessions, days, runs and lifetime. It is kept apart from your totals and never changes per-hour rates. The Lifetime views also get their own Time tooltip text.
- Campfire timer: sitting at a campfire pops up a bar (orange) counting down the Welcoming Campfire minute until your camp buffs start, like the flight and sleeping bag bars. Moving away just ends it. Same setting as the sleeping bag timer
- Main window: drag the bottom-right corner to make the whole window bigger or smaller (same as the Size setting). New settings: Width, and Lines under an opened row (5 to 30)
- Flight timer: routes you haven't flown yet now count down too, with an estimate (~1:20) from the route's length on the flight map. The estimate gets better with every flight you take, and once you've flown a route its time is exact. Time spent flying still counts in the Time row
- Professions row: Gathering and Crafting are now one row, one line per profession (your old Gathering or Crafting choice carries over). Gathering shows what you gathered and what it's worth; crafting shows time, how many you made, mats used vs what you made is worth, profit, profit per hour and vendor value. Click a profession to open it. Prices come from TSM, or Auctionator if TSM doesn't know the item (marked AH), otherwise vendor prices
- Sleeping bag timer: while you're in a sleeping bag, a bar under the Time row counts down until your Well-Rested stacks are full (3 minutes from nothing, 1 minute if you already have Well-Rested) and turns green when you can get up. Getting up early just ends it. Turn it off in settings; "Timers: separate bar too" gives it its own draggable bar like the flight timer

## 1.4.0

- Graph: drag it from anywhere (the chart or the toolbar), not just the title bar
- Graph: its own padlock in its title bar, separate from the main window's. Both start unlocked
- Crafting: time spent making things with your professions (Create or Create All) is a new Crafting line in the Time breakdown, and a new optional Crafting row shows the time and how many you made per profession, per hour too. Hover it for what you made
- Time on mount and camping: the Time row's breakdown now has Mounted, Sleeping bag and At a campfire lines
- Eating & drinking time works again on WoW Forever (it now reads the Food, Drink and Refreshment buffs the new way)
- XP row hover: time played on your current level (exact after a level-up or once you type /played)
- Loot value: quest rewards (gold and items) get their own group in the breakdown, shown once you've had one, so Gold looted and Vendor value only count what you looted. The row's total is unchanged
- Flight timer: while you're on a flight path, a bar under the Time row shows "Flying to Ironforge" and the time left, filling up as you go. Each route is learned the first time you fly it and remembered for all your characters. Want it on its own too? Turn on "Flight timer: separate bar too" in settings for a small bar you can drag anywhere
- Lifetime totals (opt-in): a running total for this character and one for your whole account that never resets, opened from the list under the window title. You're asked once; turn it on or off any time in settings (Tracking > Lifetime totals). The first time, it's filled in from the days already saved. Lists of items, mobs and zones keep the top 100

## 1.3.1

- Turning off "Pause while AFK" while the timer is paused for being AFK resumes it right away

## 1.3.0

- Graph window rebuilt: resize it from the bottom-right corner (size is remembered), numbers down the side with light gridlines
- Graph: pick the range (last 7, 14, 30 or 90 days, weeks or months, or all time)
- Graph: dashed average line, plus your gold or XP per hour goal line when per hour is on (in Options)
- Graph: "This session" view: XP, gold, net gold, kills and more minute by minute through the current session; with per hour on it shows your rate over the last 10 minutes
- Graph: Compare draws a second line: the previous period, or another stat on its own scale (numbers on the right)
- Graph: with All characters, Split shows one line per character (or stacked bars), colored by class, with a legend
- Graph: hover anywhere on the plot for a guide line and a marker on the nearest point
- Time to 60: hover the XP row to see the XP left to max level and about how long it will take at your last 7 days' XP per hour
- New optional Zones row: time in each zone with XP and gold per hour there
- Weekly summary: the first time you log in on a new week, a one-line recap of last week goes in your chat window (only you see it). Turn it off in settings; `/sst week` shows it any time
- Data broker feed for info bars: XP and gold per hour, hover for more, click to show or hide (only if you use one)
- Graph toolbar is one clean row: stat, Compare, time range (This session, last 7 to 90, all time, by day/week/month), character and Options (per hour, running total, average and goal lines, split, line or bars)
- Graph: axis numbers in whole units (5s, 1g 50s), and days you didn't play are gaps instead of zeros
- The graph and settings windows can overlap either way: the one you click or open last is on top
- The timer resumes by itself whenever you're not AFK (even after logging out or a /reload), unless you paused it yourself with the pause button or /sst pause. The Time row shows an orange AFK while it's paused for being AFK

## 1.2.0

- The resume (play) button is now a solid triangle matching the pause button
- /sst defaults: put the rows and options back to the defaults (same as the Restore defaults button, which now also resets the graph choices)
- Graph: pick from 16 things to graph (XP, gold, gold looted, vendor value, net gold, income, expenses, auction house, time played, time in combat, kills, quests, deaths, levels, honorable kills, honor) from the menu in the title bar
- Graph: line graphs that read left to right. Auto style uses a line for gold, XP and honor trends, per-hour rates and running totals, and bars for counts and time; click the style button to force Line or Bars
- Graph: Running total button (R) adds each day, week or month to the ones before it, so you can watch gold or XP build up; with per hour on it shows your average rate so far
- Graph: hover shows more (income and expenses, auction house, deaths, levels, honor) and the graphed value; the window is a little wider
- Auction house row (off by default, turn it on in settings): net gold from the auction house, with click-to-open lists of what you sold and bought per item (gold and count), deposits and fees per item, and failed auctions (expired or cancelled) per item. Hover for the auction house cut, auctions posted, outbid count and bids still waiting. Sales and expired auctions count when you take the mail

## 1.1.0

- Net gold opens into two parts like Loot value: Gained (income by source) and Spent (expenses by type), each clickable
- Time row opens on click: how the time was spent, each with time and % of the session: In combat (fights), Dead (deaths), Flight paths, Eating & drinking, In town / inn, Out and about
- Quest rewards now count: reward gold in Gold looted, reward items in Vendor value, and quest XP shows as its own "Quest rewards" line in the XP list and sources (was lumped into "Quests, exploring & other")

- Dungeon runs (setting, on by default): each dungeon or raid run is tracked on its own while the session keeps counting. The window switches to the run (titled with the dungeon name) while you are inside, and back to the session when you leave. Runs are saved when you leave (a corpse run keeps the run open for 10 minutes)
- Session history: resetting keeps the old session. Click the window title to switch between the current session, past sessions and dungeon runs; hover one for a full summary
- Sources: click the XP, Coin, Loot or Total row to list which mobs and sources it came from, or turn on the sources window for XP and gold bars
- XP row: time to next level, and a "rested" tag while you have rested XP
- Hover any row for details: XP per hour, kills and XP per kill, kills to level, quest vs kill XP, loot by quality, best drops
- Hover explanations on every button and setting
- Double-click the title to shrink the window to one line
- Pause while AFK (setting, on by default)
- Reset session on login (setting, off by default)
- /sst report [say|party|raid|guild]: post a one-line summary to chat
- Skill-ups row (off by default): skill points gained in each profession and weapon skill (Engineering 210 > 225 = +15); levels gained show in the XP hover
- Gathering row (off by default): what you got from mining, herbalism, skinning and fishing, with counts per item and vendor value
- Daily stats: every day is recorded on its own and kept. The graph window shows 14 days, weeks or months at a time (page back with < >), for this character, any other character, or all of them together of XP, gold or time played (optionally per hour); hover a bar for that day, click it to show the day in the main window
- PvP row (off by default): choose any of honorable kills, estimated honor, killing blows, deaths, wins-losses and rank; the hover shows them all
- Record battlegrounds (setting, on by default): each battleground or arena is tracked and saved like a dungeon run, with win or loss
- Reputation row (off by default): reputation gained per faction, with current standing on hover
- All history is kept (runs, past sessions, days); the title list shows 15 at a time with older/newer links
- Settings window is now two columns: rows and window on the left, tracking, PvP and reputation on the right
- Net gold row (on by default): your real gold change from all income and expenses, with per hour
- Expenses row (off by default): repairs, vendor purchases, training, flight paths, auction deposits, auction purchases, mail postage, gold mailed, COD payments, talent resets, bank and stable slots
- Quests row (off by default): quests turned in, quest XP and quest gold
- Combat row (off by default): share of time in combat, fights, average fight and downtime
- Goals: set a gold-per-hour and XP-per-hour target; the rates turn green when you beat them (/sst goal)
- Graph: XP, gold, net gold or time; days, weeks or months; Me, another character, or All
- Settings reorganized (main rows, extra rows, window, tracking, PvP, goals) with Restore defaults
- Fixed: hiding the window stopped the timer
- Fixed: "blocked from an action only available to the Blizzard UI" (the addon no longer adds its windows to the game's Esc list, which tainted Esc / clear target). Close buttons are now a small X matching the other title buttons

## 1.0.0

First release.

- Small window showing your session: time, XP gained, coin looted, and the vendor value of looted items
- Optional per-hour rates and a Total row (coin + loot value)
- Session keeps counting across logins and only resets when you press Reset; time pauses while you're logged out
- Pause button, plus a confirm dialog before resetting
- Padlock button to lock the window in place (red = locked, yellow = unlocked)
- Remembers its position, stays pixel-steady anywhere on screen
- Settings window: choose rows, per-hour rates, lock, minimap button, size and background opacity
- Minimap button: left-click to show/hide, right-click for settings, shift-click to reset
- Slash commands: /sst (show/hide), /sst reset, /sst config, /sst lock
