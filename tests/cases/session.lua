-- the session: counting, pausing, resetting, /reload, logging out, and the day it all belongs to
local test = T.test

test("XP, kills and a level up", function()
    W.xp, W.xpMax = 100, 1000
    Login()
    Kill("Young Wolf", 50); Kill("Young Wolf", 60); Kill("Test Boar", 40)
    check("xp", db.session.xp, 150); check("kills", db.session.kills, 3); check("kill xp", db.session.killXP, 150)
    check("by mob", db.session.src.xp["Young Wolf"], 110); check("mob kills", db.session.src.kills["Young Wolf"], 2)
    W.level, W.xp, W.xpMax = 31, 30, 1200
    Fire("PLAYER_LEVEL_UP", 31); Fire("PLAYER_XP_UPDATE")
    check("over the level", db.session.xp, 150 + 750 + 30); check("levels", db.session.levels, 1)
end)

test("quests: XP, gold and reward items", function()
    W.items["Test Relic"] = { id = 7075, sell = 40, q = 2 }
    Login()
    Fire("QUEST_COMPLETE"); Fire("QUEST_TURNED_IN", 5, 800, 0); Fire("QUEST_FINISHED")
    Fire("CHAT_MSG_LOOT", "You receive item: " .. W.Link("Test Relic") .. ".")
    check("quests", db.session.quests, 1); check("xp", db.session.questXP, 800)
    check("item", db.session.qItemN["Test Relic"], 1); check("value", db.session.loot, 40)
    Fire("QUEST_ACCEPTED", 6)
    Fire("CHAT_MSG_LOOT", "You receive item: " .. W.Link("Test Relic") .. ".")
    check("the next quest's items aren't rewards", db.session.qItemN["Test Relic"], 1)
end)

test("loot: counts, value and best drops", function()
    W.items["Linen Cloth"], W.items["Test Relic"] = { id = 2589, sell = 13 }, { id = 7075, sell = 999, q = 2 }
    Login()
    LootItem("Linen Cloth", 4); LootItem("Test Relic")
    check("items", db.session.items, 5); check("value", db.session.loot, 4 * 13 + 999)
    check("best first", db.session.best[1].v, 999); check("by quality", db.session.qn[2], 1)
end)

test("skill-ups, reputation, deaths and combat", function()
    Login()
    Fire("CHAT_MSG_SKILL", "Your skill in Mining has increased to 75."); Fire("CHAT_MSG_SKILL", "Your skill in Mining has increased to 76.")
    check("from", db.session.skills.Mining.from, 74); check("to", db.session.skills.Mining.to, 76)
    Fire("CHAT_MSG_COMBAT_FACTION_CHANGE", "Your reputation with Stormwind has increased by 25.")
    Fire("CHAT_MSG_COMBAT_FACTION_CHANGE", "Your reputation with Stormwind has decreased by 10.")
    check("reputation", db.session.rep.Stormwind, 15)
    Fire("PLAYER_DEAD"); check("deaths", db.session.deaths, 1)
    Fire("PLAYER_REGEN_DISABLED"); Advance(12); Fire("PLAYER_REGEN_ENABLED")
    check("fights", db.session.fights, 1); near("combat time", db.session.combat, 12, 0.01)
end)

test("honorable kills, killing blows and honor", function()
    W.level = 60
    Login()
    W.target = { name = "Test Raider", player = true, hostile = true }
    W.kbStat, W.hk, W.honor = W.kbStat + 1, W.hk + 1, W.honor + 12
    Fire("PLAYER_PVP_KILLS_CHANGED"); Fire("CURRENCY_DISPLAY_UPDATE"); Advance(6)
    check("hk", db.session.hk, 1); check("kb", db.session.kb, 1); check("no honor", db.session.nhk, 0); check("honor", db.session.honor, 12)
    W.kbStat = W.kbStat + 1; Advance(6)
    check("gray kb", db.session.kb, 2); check("gray, no honor", db.session.nhk, 1)
    W.honor = W.honor - 60; Fire("CURRENCY_DISPLAY_UPDATE")
    check("spending honor", db.session.honor, 12)
end)

test("a mob killed at max level counts once", function()
    W.level = 60
    Login()
    W.target = { name = "Test Monk", dead = true, hostile = true }
    W.kbStat = W.kbStat + 1; Advance(6)
    check("kills", db.session.kills, 1); check("named", db.session.src.kills["Test Monk"], 1); check("not PvP", db.session.kb, 0)
end)

test("pause and resume", function()
    Login(); Advance(9)
    local t, day = db.session.elapsed, db.days["2026-12-18"]
    Slash("/sst pause"); Advance(300)
    check("paused", db.session.elapsed, t); near("today too", day.elapsed, t, 0.01)
    Kill("Young Wolf", 50); check("XP still counts", db.session.xp, 50)
    Slash("/sst pause"); Advance(10); near("resumed", db.session.elapsed, t + 10, 0.01)
end)

test("AFK pauses, coming back resumes; a pause you made stays", function()
    Login()
    W.afk = true; Fire("PLAYER_FLAGS_CHANGED", "player")
    local t = db.session.elapsed
    check("paused", db.session.paused, true); Advance(60); check("no time", db.session.elapsed, t); near("AFK time", db.session.afk, 60, 1)
    W.afk = false; Fire("PLAYER_FLAGS_CHANGED", "player"); check("back", db.session.paused, false)
    Slash("/sst pause"); W.afk = true; Fire("PLAYER_FLAGS_CHANGED", "player"); W.afk = false; Fire("PLAYER_FLAGS_CHANGED", "player")
    check("your own pause stays", db.session.paused, true)
end)

test("reset keeps the old session, unless it was under a minute", function()
    Login()
    Slash("/sst reset"); check("too short to keep", #db.sessions, 0)
    Kill("Young Wolf", 70); Advance(90)
    Slash("/sst reset")
    check("kept", #db.sessions, 1); check("its XP", db.sessions[1].xp, 70); check("its end", db.sessions[1].ended, time())
    check("new one", db.session.xp, 0); check("today goes on", db.days["2026-12-18"].xp, 70)
    Kill("Young Wolf", 5); check("counts", db.session.xp, 5); check("old one is closed", db.sessions[1].xp, 70)
end)

test("the reset question", function()
    Login(); Kill("Young Wolf", 70); Advance(70); Slash("/sst")
    Button(SimpleSessionTrackerOptions, "Reset session"):Click()
    check("not yet", db.session.xp, 70)
    Accept("SIMPLESESSIONTRACKER_RESET"); check("done", db.session.xp, 0)
end)

test("a /reload changes nothing", function()
    W.items["Linen Cloth"] = { id = 2589, sell = 13 }
    Login()
    Kill("Young Wolf", 70); LootItem("Linen Cloth", 2); SetMoney(-30); Slash("/sst scale 1.2"); Slash("/sst lock"); Advance(100)
    local before = db.session
    local elapsed, started = before.elapsed, before.started
    Reload()
    check("a real reload", db.session ~= before, true)
    near("time", db.session.elapsed, elapsed + 1, 0.01); check("start", db.session.started, started)
    check("xp", db.session.xp, 70); check("loot", db.session.loot, 26); check("spent", db.session.exp.Other, 30)
    check("scale", db.scale, 1.2); check("lock", db.locked, true); check("no past session", #db.sessions, 0)
    Kill("Young Wolf", 5); SetMoney(-1)
    check("still counts, once", db.session.xp, 75); check("gold too", db.session.exp.Other, 31)
end)

test("a /reload while paused stays paused", function()
    Login(); Slash("/sst pause"); Reload()
    local t = db.session.elapsed
    Advance(30); check("paused", db.session.paused, true); check("no time", db.session.elapsed, t)
end)

test("gold, XP and kills from while you were away don't count", function()
    Login(); Advance(60)
    Relog(3600, function() W.money, W.xp, W.hk, W.kbStat, W.honor = W.money + 5000, W.xp + 900, W.hk + 4, W.kbStat + 9, W.honor + 50 end)
    Fire("PLAYER_MONEY"); Fire("PLAYER_XP_UPDATE"); Fire("PLAYER_PVP_KILLS_CHANGED"); Fire("CURRENCY_DISPLAY_UPDATE"); Advance(6)
    check("gold", next(db.session.inc), nil); check("xp", db.session.xp, 0); check("hk", db.session.hk, 0)
    check("kills", db.session.kills, 0); check("honor", db.session.honor, 0)
    near("time away", db.session.elapsed, 68, 1)
end)

test("logging in goes on with the session, or starts a new one when that's on", function()
    Login(); Kill("Young Wolf", 70); Advance(100)
    Relog(); check("goes on", db.session.xp, 70)
    db.resetOnLogin = true
    Reload(); check("a reload never resets", db.session.xp, 70)
    Relog(); check("new", db.session.xp, 0); check("kept", db.sessions[1].xp, 70)
end)

test("midnight starts a new day, not a new session", function()
    Login({ account = { lifetime = true } })
    Kill("Young Wolf", 70)
    Skip(12 * 3600 - 30); Advance(60)
    Kill("Young Wolf", 5)
    check("yesterday", db.days["2026-12-18"].xp, 70); check("today", db.days["2026-12-19"].xp, 5)
    check("session", db.session.xp, 75); check("lifetime", db.life.xp, 75)
    Fire("PLAYER_LOGOUT"); check("account summary", acct.chars["Ann-Smith"].days["2026-12-19"].xp, 5)
end)

test("lifetime totals: asked once, filled from saved days, kept through a pause", function()
    Login(); Kill("Young Wolf", 70); Advance(60)
    acct.lifetime = nil; Relog()
    Advance(5); Accept("SIMPLESESSIONTRACKER_LIFETIME")
    check("on", acct.lifetime, true); check("filled in", db.life.xp, 70); check("account", acct.life.xp, 70)
    Slash("/sst pause"); local t = db.life.elapsed; Advance(20); near("never pauses", db.life.elapsed, t + 20, 0.01)
    W.popup = nil; Relog(); Advance(10); check("not asked again", W.popup, nil); check("still there", db.life.xp, 70)
end)

test("saved data from an old version loads", function()
    Login({ char = { defaultsVersion = 1, rows = { coin = true, crafting = true }, session = { coin = 500, xp = 40, elapsed = 100, started = 1797000000 },
        days = { ["2026-12-01"] = { xp = 10, elapsed = 90, coin = 3 } }, history = { { name = "Old Run", elapsed = 60, coin = 1 } }, sessions = {} } })
    check("session", db.session.xp, 40); check("coin", db.session.coin, 500); check("day", db.days["2026-12-01"].xp, 10); check("run", db.history[1].name, "Old Run")
    Kill("Young Wolf", 5); Advance(5); check("goes on", db.session.xp, 45)
end)

test("history limits", function()
    local char = { defaultsVersion = 5, session = { coin = 0 }, sessions = {}, history = {}, days = { ["2020-01-01"] = { xp = 1 }, ["2026-12-01"] = { xp = 2 } } }
    for i = 1, 305 do char.sessions[i] = { xp = i, elapsed = 100 } end
    for i = 1, 1005 do char.history[i] = { name = "Run " .. i, elapsed = 100 } end
    Login({ char = char })
    check("sessions", #db.sessions, 300); check("newest kept", db.sessions[1].xp, 1); check("runs", #db.history, 1000)
    check("old day", db.days["2020-01-01"], nil); check("recent day", db.days["2026-12-01"].xp, 2)
end)

test("time by zone", function()
    Login(); Kill("Young Wolf", 70); Advance(40)
    Zone("Westfall"); Kill("Test Boar", 30); Advance(20)
    check("first", db.session.zones["Elwynn Forest"].xp, 70); check("second", db.session.zones["Westfall"].xp, 30)
    near("time", db.session.zones["Westfall"].t, 20, 2)
end)

for what, saved in pairs({
    day = { char = { days = { ["2026-12-17"] = "x", ["2026-12-18"] = 5 } } },
    run = { char = { run = "x" } },
    lifetime = { char = { life = 5 }, account = { lifetime = true } },
}) do
    test("a damaged " .. what .. " in the saved data doesn't stop the window or the count", function()
        Login(saved); Kill("Young Wolf", 5); Advance(5)
        check("window", Row("time") ~= nil, true); check("counts", db.session.xp, 5); near("clock", db.session.elapsed, 6, 0.1)
    end)
end
