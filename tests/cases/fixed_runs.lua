-- dungeon run, battleground and saved history bugs that were fixed: each test failed before its fix
local test = T.test

local STOCKADE, WARSONG = { kind = "party", id = 34 }, { kind = "pvp", id = 489 }
local function Go(zone, instance) -- through a loading screen
    W.zone, W.instance = zone, instance
    Fire("PLAYER_ENTERING_WORLD", false, false); Zone(zone, instance)
end
local function Stockade() Go("The Stockade", STOCKADE) end
local function Warsong() Go("Warsong Gulch", WARSONG) end
local function Win() W.winner = 1; Fire("UPDATE_BATTLEFIELD_STATUS"); Fire("PVP_MATCH_COMPLETE", 1, 60) end

test("a lone boss, killed before anything else, is saved", function()
    Login(); Go("The Tainted Scar", { kind = "party", id = 2789 }); Advance(120)
    Fire("ENCOUNTER_END", 3026, "Lord Kazzak", 1, 5, 1); Fire("BOSS_KILL", 3026, "Lord Kazzak")
    check("saved", #db.history, 1); check("its name", db.history[1] and db.history[1].name, "The Tainted Scar")
end)

test("a battleground won while a dungeon run is paused counts once, not on the run", function()
    Login({ account = { lifetime = true } })
    Stockade(); Kill("Test Inmate", 50); Advance(60); Warsong(); Advance(60); Win()
    check("session", db.session.wins, 1); check("today", db.days["2026-12-18"].wins, 1); check("lifetime", db.life.wins, 1)
    check("the paused run", db.run.wins, 0)
    Reload(); Fire("UPDATE_BATTLEFIELD_STATUS"); check("not again after a /reload", db.session.wins, 1)
end)

test("battleground wins count with recording off, each once", function()
    Login()
    for _, dungeons in ipairs({ true, false }) do
        db.recordPvP, db.recordDungeons = false, dungeons
        local before = db.session.wins
        Warsong(); Win(); Win()
        check("counted", db.session.wins, before + 1)
        W.winner = nil; Go("Stormwind City")
    end
end)

test("reset on login: the old session and run end at logout", function()
    Login(); db.resetOnLogin = true
    Stockade(); Kill("Test Inmate", 50); Advance(100)
    local out = time()
    Relog(3 * 86400)
    near("session", db.sessions[1] and db.sessions[1].ended, out, 3); near("run", db.history[1] and db.history[1].ended, out, 3)
    Kill("Test Inmate", 50); Advance(100); Slash("/sst reset"); near("a later reset ends now", db.sessions[1].ended, time(), 2)
end)

test("a battleground you were disconnected from ends at logout", function()
    Login(); Warsong(); Advance(100)
    local out = time()
    Relog(86400, function() W.zone, W.instance = "Stormwind City", nil end)
    near("ended", db.history[1] and db.history[1].ended, out, 3)
end)

test("no zone time while a run waits for its first kill", function()
    Login(); Stockade(); Advance(60)
    local zones = db.run.zones
    near("waiting", zones["The Stockade"] and zones["The Stockade"].t or 0, 0, 1)
    Kill("Test Inmate", 50); Advance(100); near("then like its clock", db.run.zones["The Stockade"].t, db.run.elapsed, 1.5)
end)

test("the last seconds before midnight reach the account's days", function()
    Login()
    Skip(12 * 3600 - 21); Advance(5) -- 23:59:45
    local yesterday = db.days["2026-12-18"]
    Kill("Young Wolf", 70); Advance(130)
    check("a new day", db.days["2026-12-19"] ~= nil, true); check("the day itself", yesterday.xp, 70)
    local saved = acct.chars["Ann-Smith"].days["2026-12-18"]
    check("on the account", saved and saved.xp, 70)
end)

test("a new character's first login leaves the account's kills alone", function()
    Login({ account = { lifetime = true, life = { nhk = 4, kb = 9, kills = 20 } } })
    check("no honor", acct.life.nhk, 4); check("killing blows", acct.life.kb, 9); check("kills", acct.life.kills, 20)
end)

test("a character's old no-honor kills move only their own part of the account's", function()
    Login({ account = { lifetime = true } })
    db.pvpFix1 = nil
    db.life.nhk, db.life.kb, db.life.kills = 3, 3, 0
    acct.life.nhk, acct.life.kb, acct.life.kills = 5, 5, 0
    Relog()
    check("character", db.life.nhk, 0); check("character kills", db.life.kills, 3)
    check("account", acct.life.nhk, 2); check("account kills", acct.life.kills, 3)
end)

test("battleground: a win counts for the level you're on", function()
    Login(); Warsong(); Advance(60); Win()
    check("session", db.session.wins, 1); check("level", db.levelNow and db.levelNow.wins, 1)
end)

test("scoreboard killing blows aren't counted again after a /reload", function()
    W.kbStat = nil -- older clients: only the scoreboard has them
    Login(); Warsong()
    W.scores = { { name = UnitName("player"), kb = 4 } }; Fire("UPDATE_BATTLEFIELD_SCORE"); check("counted", db.session.kb, 4)
    Reload(); Fire("UPDATE_BATTLEFIELD_SCORE"); check("after a /reload", db.session.kb, 4)
    W.scores[1].kb = 5; Fire("UPDATE_BATTLEFIELD_SCORE"); check("the next one", db.session.kb, 5)
    Go("Stormwind City"); Warsong(); W.scores[1].kb = 2; Fire("UPDATE_BATTLEFIELD_SCORE"); check("the next battleground", db.session.kb, 7)
end)

test("straight from a finished battleground into the same one: two runs, two results", function()
    Login(); Warsong(); Advance(60); Win(); W.winner = nil
    Reload(); check("a /reload keeps the run", #db.history, 0)
    Warsong(); Advance(60); Win(); Go("Stormwind City")
    check("runs", #db.history, 2); check("wins", db.session.wins, 2)
end)

test("the last boss's XP, kill and loot count in the cleared run, trash after it doesn't", function()
    Login(); W.items["Boss Axe"] = { id = 9101, sell = 500 }; W.items["Linen Cloth"] = { id = 2589, sell = 13 }
    local S = { kind = "party", id = 34 }
    Zone("The Stockade", S); Kill("Test Inmate", 50); Advance(60)
    for id = 2756, 2760 do Fire("ENCOUNTER_END", id, "Boss " .. id, 1, 5, 1) end
    local run = db.history[1]; local time_ = run.elapsed
    check("saved", db.run, nil)
    Kill("Test Boss", 200); Advance(20)
    local function Loot(mob, item) W.target = { name = mob, dead = true }; Fire("LOOT_OPENED"); LootItem(item); Fire("LOOT_CLOSED"); Advance(3) end
    Reload(); Loot("Test Boss", "Boss Axe"); run = db.history[1]
    check("XP", run.xp, 250); check("kills", run.kills, 2); check("loot", run.loot, 500); check("time as it was", run.elapsed, time_)
    Kill("Test Inmate", 50); Loot("Test Inmate", "Linen Cloth")
    check("trash XP", run.xp, 250); check("trash loot", run.loot, 500)
    Loot("Test Boss", "Boss Axe"); check("the boss again: still counts", run.loot, 1000)
    check("session has it all", db.session.loot, 1013); check("lines agree", db.session.xp, 300)
    Zone("Stormwind City"); Advance(5); LootItem("Boss Axe"); check("not outside", run.loot, 1000)
    Zone("The Stockade", S); Loot("Test Boss", "Boss Axe"); check("not the next run's", run.loot, 1000)
end)

test("the last boss's coin counts in the cleared run's net gold too", function()
    Login(); Stockade(); Kill("Test Inmate", 50); Advance(60)
    for id = 2756, 2760 do Fire("ENCOUNTER_END", id, "Boss " .. id, 1, 5, 1) end
    local run = db.history[1]
    Kill("Test Boss", 200); W.target = { name = "Test Boss", dead = true }; Fire("LOOT_OPENED")
    Fire("CHAT_MSG_MONEY", "You loot 5 Silver"); SetMoney(500); Fire("LOOT_CLOSED"); Advance(3)
    check("looted", run.coin, 500); check("net gold", run.inc["Looted coin & other"], 500)
    check("session, once", db.session.inc["Looted coin & other"], 500)
    local Picking = spend.Picking; spend.Picking = function() return true end -- a pocket picked after the clear
    Fire("CHAT_MSG_MONEY", "You loot 2 Silver"); spend.Picking = Picking
    check("not the pocket", run.coin, 500); check("the session has it", db.session.coin, 700)
end)
