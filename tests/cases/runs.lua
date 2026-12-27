-- dungeon runs and battlegrounds: start, pause, carry on, end, and what gets saved
local test = T.test

local STOCKADE = { kind = "party", id = 34 }
local BOSSES = { 2756, 2757, 2758, 2759, 2760 } -- the last one is the final boss
local function Enter(copy) Zone("The Stockade", copy or STOCKADE) end
local function Out() Zone("Stormwind City") end
local function Boss(id, success) Fire("ENCOUNTER_END", id, "Boss " .. id, 1, 5, success or 1); Fire("BOSS_KILL", id, "Boss " .. id) end
local function Mob(copy) -- a hostile mob from this copy of the dungeon, targeted
    W.target = { name = "Test Inmate", hostile = true, guid = "Creature-0-10-34-" .. copy .. "-1706-0000000001" }
    Fire("PLAYER_TARGET_CHANGED")
end

test("starts on the first kill and counts apart from the session", function()
    Login(); Kill("Young Wolf", 5)
    Enter()
    check("shown", db.view, "run"); check("waits", db.run.waiting, true)
    Advance(60); check("clock waits", db.run.elapsed, 0)
    Kill("Test Inmate", 50); Advance(40)
    near("clock", db.run.elapsed, 40, 1); check("run XP", db.run.xp, 50); check("session XP", db.session.xp, 55)
end)

test("nothing killed: nothing saved", function()
    Login(); Enter(); Advance(120); Out()
    check("run", db.run, nil); check("saved", #db.history, 0); check("view", db.view, "session")
end)

test("walking out pauses, walking in carries on", function()
    Login(); Enter(); Kill("Test Inmate", 50); Advance(60)
    Out()
    check("paused", db.run.outsideSince ~= nil, true); check("session shown", db.view, "session")
    local t = db.run.elapsed
    Kill("Young Wolf", 5); Advance(100); check("no time", db.run.elapsed, t); check("no XP", db.run.xp, 50)
    Enter(); Kill("Test Inmate", 50); check("same run", db.run.xp, 100); check("shown again", db.view, "run"); check("not saved", #db.history, 0)
end)

test("ends 90 minutes after you left, at the time you left", function()
    Login(); Enter(); Kill("Test Inmate", 50); Advance(60); Out()
    local left = db.run.outsideSince
    Skip(5390); Advance(5); check("still open", db.run ~= nil, true)
    Advance(20); check("ended", db.run, nil); check("saved", #db.history, 1); check("its end", db.history[1].ended, left)
end)

test("a reset ends it, someone else's dungeon doesn't", function()
    Login(); Enter(); Kill("Test Inmate", 50); Advance(60); Out()
    Fire("CHAT_MSG_SYSTEM", "Deadmines has been reset."); check("another dungeon", db.run ~= nil, true)
    Fire("CHAT_MSG_SYSTEM", "The Stockade has been reset."); check("ended", db.run, nil); check("saved", db.history[1].name, "The Stockade")
end)

test("a different dungeon ends it and starts its own", function()
    Login(); Enter(); Kill("Test Inmate", 50); Advance(60); Out()
    Zone("Deadmines", { kind = "party", id = 36 })
    check("saved", db.history[1].name, "The Stockade"); check("new", db.run.name, "Deadmines"); check("XP", db.run.xp, 0)
end)

test("a mob from a new copy starts a new run", function()
    Login(); Enter(); Mob(111); Kill("Test Inmate", 50); Advance(60); Mob(111)
    check("same copy", #db.history, 0)
    Out(); Advance(30); Enter(); Mob(222)
    check("saved", #db.history, 1); check("ended when you left", db.history[1].ended < time() - 25, true); check("fresh", db.run.xp, 0)
end)

test("bosses: a wipe doesn't count, a kill counts once", function()
    Login(); Enter(); Kill("Test Inmate", 5); Advance(30)
    Fire("ENCOUNTER_END", 2756, "Boss", 1, 5, 0); check("wipe", spend.BossCount(db.run), 0)
    Boss(2756); check("kill", spend.BossCount(db.run), 1); near("time", db.run.bosses[2756], 30, 1)
end)

test("every boss down: saved right away, leftover trash starts nothing", function()
    Login(); Enter(); Mob(111); Kill("Test Inmate", 5); Advance(40)
    for _, id in ipairs(BOSSES) do Boss(id); Advance(1) end
    check("ended", db.run, nil); check("saved", #db.history, 1); check("cleared", db.history[1].cleared, true)
    Kill("Test Inmate", 5); Advance(5); check("no new run", db.run, nil)
    W.dead = true; Fire("PLAYER_DEAD"); Out(); Enter(); W.dead = false; Fire("PLAYER_ALIVE"); Kill("Test Inmate", 5)
    check("nor after a corpse run", db.run, nil)
    Out(); Advance(5); Enter() -- no reset message: the party leader did it
    check("out and back in: a new run", db.run and db.run.waiting, true); check("still one saved", #db.history, 1)
    Kill("Test Inmate", 7); check("counts from zero", db.run.xp, 7)
end)

test("final boss first: goes on, ends when you leave, and walking back in is a new run", function()
    Login(); Enter(); Kill("Test Inmate", 5); Advance(40)
    Boss(2760); check("goes on", db.run ~= nil, true); Boss(2756); check("counts the next", spend.BossCount(db.run), 2)
    Out(); check("saved", #db.history, 1); check("closed", db.run, nil); near("when you left", db.history[1].ended, time(), 1)
    Advance(30); Enter(); Kill("Test Inmate", 7); Boss(2756)
    check("fresh XP", db.run.xp, 7); check("fresh bosses", spend.BossCount(db.run), 1); check("shown", db.view, "run")
end)

test("died after the final boss: a corpse run carries on, reviving outside ends it", function()
    Login(); Enter(); Kill("Test Inmate", 5); Advance(40); Boss(2760)
    W.dead = true; Fire("PLAYER_DEAD"); Out(); Enter(); W.dead = false; Fire("PLAYER_ALIVE")
    check("carries on", db.run ~= nil, true); check("none saved", #db.history, 0)
    W.dead = true; Fire("PLAYER_DEAD"); Out(); W.dead = false; Fire("PLAYER_UNGHOST")
    check("ended", db.run, nil); check("saved", #db.history, 1)
end)

test("reset by someone else mid-run: a boss that's up again starts a new run", function()
    Login(); Enter(); Kill("Test Inmate", 50); Advance(60); Boss(2756); Advance(20)
    Fire("ENCOUNTER_START", 2756, "Boss", 1, 5); check("never left: same run", #db.history, 0)
    Out(); local left = time(); Advance(30); Enter(); Advance(20)
    Fire("ENCOUNTER_START", 2757, "Boss", 1, 5); Boss(2757); check("another boss: same run", #db.history, 0)
    Boss(2757); check("both events, one kill", #db.history, 0)
    Fire("ENCOUNTER_START", 2756, "Boss", 1, 5)
    check("saved", #db.history, 1); near("ended when you left", db.history[1].ended, left, 1); check("clock runs", db.run.waiting, nil)
    Boss(2756); check("one boss", spend.BossCount(db.run), 1); check("still one saved", #db.history, 1)
end)

test("a rare or one-faction boss isn't needed to clear", function()
    Login(); Zone("Ruins of Lordaeron", { kind = "party", id = 2999 }); Kill("Test Inmate", 5); Advance(40)
    for _, id in ipairs({ 3353, 3357, 3355, 3411, 3412, 3354 }) do check("open", db.run ~= nil, true); Boss(id); Advance(1) end
    check("cleared", db.run, nil); check("saved", #db.history, 1)
end)

test("dying keeps the run open until you're back", function()
    Login(); Enter(); Kill("Test Inmate", 50); Advance(60)
    W.dead = true; Fire("PLAYER_DEAD"); Out()
    check("open", db.run ~= nil, true); check("still shown", db.view, "run"); check("death counted", db.run.deaths, 1)
    Enter(); W.dead = false; Fire("PLAYER_ALIVE"); Kill("Test Inmate", 5); check("carries on", db.run.xp, 55)
end)

test("a /reload inside keeps the run", function()
    Login(); Enter(); Mob(111); Kill("Test Inmate", 50); Advance(60); Boss(2756)
    Reload(); Mob(111); Kill("Test Inmate", 5)
    check("run", db.run and db.run.xp, 55); check("view", db.view, "run"); check("boss", spend.BossCount(db.run), 1); check("none saved", #db.history, 0)
end)

test("logged out inside, back in outside: the pause began at logout", function()
    Login(); Enter(); Kill("Test Inmate", 50); Advance(70)
    local out = time()
    Relog(1800, function() W.zone, W.instance = "Stormwind City", nil end)
    near("paused at logout", db.run.outsideSince, out, 1)
    Relog(5400); Advance(5); check("over 90 minutes: ended", db.run, nil); near("at logout", db.history[1].ended, out, 1)
end)

test("a short run isn't saved", function()
    Login(); Enter(); Kill("Test Inmate", 50); Advance(10); Slash("/sst endrun"); check("saved", #db.history, 0)
end)

test("battleground: runs from the start, win counted once, ends when you leave", function()
    Login(); Zone("Warsong Gulch", { kind = "pvp", id = 489 })
    check("no waiting", db.run.waiting, nil); Advance(60)
    W.hk = W.hk + 1; Fire("PLAYER_PVP_KILLS_CHANGED")
    W.winner = 1; Fire("UPDATE_BATTLEFIELD_STATUS"); Fire("PVP_MATCH_COMPLETE", 1)
    Out()
    check("saved", db.history[1].result, "Win"); check("wins", db.session.wins, 1); check("losses", db.session.losses, 0); check("hk", db.history[1].hk, 1)
end)

test("battleground: a winner the game gives before the match is over isn't a result", function()
    for _, record in ipairs({ true, false }) do
        W.done, GetBattlefieldWinner = false, nil
        C_PvP = { IsMatchComplete = function() return W.done end, GetActiveMatchWinner = function() return W.done and 1 or 0 end }
        Login(); db.recordPvP = record
        Zone("Warsong Gulch", { kind = "pvp", id = 489 }); Fire("UPDATE_BATTLEFIELD_STATUS"); Advance(60)
        check("not over", db.session.losses, 0)
        W.done = true; Fire("UPDATE_BATTLEFIELD_STATUS"); Fire("PVP_MATCH_COMPLETE", 1); Out()
        check("wins", db.session.wins, 1); check("losses", db.session.losses, 0)
    end
end)

test("a battleground during a dungeon run pauses it", function()
    Login(); Enter(); Kill("Test Inmate", 50); Advance(60)
    Zone("Warsong Gulch", { kind = "pvp", id = 489 }); check("paused", db.run.outsideSince ~= nil, true); Advance(60)
    Enter(); check("carries on", db.run.xp, 50); check("no battleground saved", #db.history, 0)
end)

test("recording turned off", function()
    Login(); db.recordDungeons, db.recordPvP = false, false
    Enter(); check("dungeon", db.run, nil); Zone("Warsong Gulch", { kind = "pvp", id = 489 }); check("battleground", db.run, nil)
end)

test("saved runs and sessions open from the list, and can be deleted", function()
    Login(); Enter(); Kill("Test Inmate", 50); Advance(60); Slash("/sst endrun"); Out()
    Kill("Young Wolf", 5); Advance(60); Slash("/sst reset"); Slash("/sst runs")
    for _, v in ipairs({ "h:1", "p:1", "d:2026-12-18" }) do _SST.SetView(v); check("view " .. v, db.view, v); Advance(1) end
    W.Run(StaticPopupDialogs.SIMPLESESSIONTRACKER_CLEARRUNS.OnAccept)
    check("runs", #db.history, 0); check("sessions", #db.sessions, 0)
end)
