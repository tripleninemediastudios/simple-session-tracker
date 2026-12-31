-- totals that didn't agree with each other: a fight still going when something ended, wins, XP and kills
local test = T.test
local STOCKADE = { kind = "party", id = 34 }
local function Start() W.combat = true; Fire("PLAYER_REGEN_DISABLED") end
local function Stop() W.combat = false; Fire("PLAYER_REGEN_ENABLED") end

test("the fight with the last boss counts in the cleared run", function()
    Login(); Zone("The Stockade", STOCKADE); Kill("Test Inmate", 50); Advance(60)
    for id = 2756, 2759 do Fire("ENCOUNTER_END", id, "Boss " .. id, 1, 5, 1) end
    Start(); Advance(90); Fire("ENCOUNTER_END", 2760, "Boss 2760", 1, 5, 1); Advance(2); Stop()
    local run = db.history[1]
    check("saved", run ~= nil, true); near("combat", run.combat, 90, 1); check("fights", run.fights, 1)
    near("session", db.session.combat, 92, 1); check("once", db.session.fights, 1)
end)

test("a fight outside doesn't count in a paused run that ends meanwhile", function()
    Login(); Zone("The Stockade", STOCKADE); Kill("Test Inmate", 50); Advance(60); Zone("Stormwind City")
    Start(); Advance(20); Slash("/sst endrun"); Stop()
    check("combat", db.history[1].combat, 0); check("fights", db.history[1].fights, 0)
end)

test("a reset or a level up in a fight: the old one keeps its part", function()
    W.level, W.xp, W.xpMax = 23, 0, 1000
    Login(); Advance(60)
    Start(); Advance(30); Slash("/sst reset"); Advance(10)
    W.level, W.xp, W.xpMax = 24, 10, 1100
    Fire("PLAYER_XP_UPDATE"); Fire("PLAYER_LEVEL_UP", 24); Advance(20); Stop()
    near("old session", db.sessions[1].combat, 30, 1); near("new session", db.session.combat, 30, 1)
    local old, new = db.levelLog[1], db.levelNow
    near("old level", old.combat, 41, 2); near("both levels", old.combat + new.combat, 60, 1)
end)

test("a /reload in a fight loses none of it", function()
    Login({ account = { lifetime = true } }); Advance(30)
    Start(); Advance(20); Reload(); Advance(20); Stop()
    near("session", db.session.combat, 40, 2); near("lifetime", db.life.combat, 40, 2); check("one fight", db.session.fights, 1)
end)

test("a battleground win counts for the level too", function()
    Login(); Zone("Warsong Gulch", { kind = "pvp", id = 489 }); Advance(60)
    W.winner = 1; Fire("PVP_MATCH_COMPLETE", 1); Fire("UPDATE_BATTLEFIELD_STATUS")
    check("level", db.levelNow.wins, 1); check("session", db.session.wins, 1); check("run", db.run.wins, 1)
end)

test("a level up that leaves you with more XP than before counts all of it", function()
    W.level, W.xp, W.xpMax = 3, 100, 1000
    Login(); W.level, W.xp, W.xpMax = 4, 300, 1100
    Fire("PLAYER_XP_UPDATE"); Fire("PLAYER_XP_UPDATE"); check("XP", db.session.xp, 1200)
end)

test("kills by your group or pet don't hide your own later ones that give no XP", function()
    Login(); Advance(2)
    for _ = 1, 3 do Kill("Test Boar", 20); Advance(20) end -- no killing blow of yours
    Kill("Test Boar", 20); W.kbStat = W.kbStat + 1; Advance(2); W.kbStat = W.kbStat + 2; Advance(8)
    check("kills", db.session.kills, 6)
end)

test("a reset in the first minute doesn't say the session was saved", function()
    Login(); Advance(5); ClearChat(); Slash("/sst reset")
    check("none saved", #db.sessions, 0); check("says so", Said("is in the list"), false)
    Advance(70); ClearChat(); Slash("/sst reset"); check("saved", #db.sessions, 1); check("says that", Said("is in the list"), true)
end)

test("a fight over midnight counts on both days", function()
    W.epoch = W.epoch + 12 * 3600 - 90; Login(); Advance(49) -- 23:59:20
    local day = date("%Y-%m-%d")
    Start(); Advance(60); Stop()
    check("next day", date("%Y-%m-%d") ~= day, true)
    near("before", db.days[day].combat, 40, 1); near("after", db.days[date("%Y-%m-%d")].combat, 20, 1)
    check("one fight", db.days[day].fights + db.days[date("%Y-%m-%d")].fights, 1)
end)

test("a damaged farm goal or best clear is dropped, the good ones stay", function()
    Login({ char = { farmGoals = { 5, { item = "Thorium Ore" }, { item = "Thorium Ore", n = 2 } }, bestRuns = { [34] = 7, [36] = { t = 900 } } } })
    W.items["Thorium Ore"] = { id = 10620, sell = 250 }
    check("goals", #db.farmGoals, 1); check("best clear", db.bestRuns[34], nil); check("the good one", db.bestRuns[36] and db.bestRuns[36].t, 900)
    LootItem("Thorium Ore", 2); check("reached", Said("farm goal reached: 2 Thorium Ore"), true)
    Login({ char = { farmGoals = 5, bestRuns = "x" } }); Slash("/sst farm"); check("says none", Said("no farm goals"), true)
end)
