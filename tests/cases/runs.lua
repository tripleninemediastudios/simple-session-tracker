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

local function Hide(v) return W.Hide(v) end
local function Cast(copy, map) -- your own spell, cast in this copy of the dungeon
    Fire("UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-3-10-" .. (map or 34) .. "-" .. copy .. "-133-0000000001", 133)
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

test("your own casts tell a new copy: reset by someone else mid-run", function()
    Login(); Enter(); Cast(111); Kill("Test Inmate", 50); Advance(60); Cast(111); check("copy known", db.run.copy, "10:111")
    Cast(222); check("never left: ignored", #db.history, 0)
    Out(); local left = time(); Cast(999, 0); Advance(30); Enter(); Cast(111); Kill("Test Inmate", 5); check("not reset", db.run.xp, 55)
    Out(); left = time(); Advance(30); Enter(); Cast(222)
    check("saved", #db.history, 1); check("its XP", db.history[1].xp, 55); near("ended when you left", db.history[1].ended, left, 1)
    check("fresh", db.run.xp, 0); check("shown", db.view, "run"); Kill("Test Inmate", 7); check("counts", db.run.xp, 7)
end)

test("a cast ID that's hidden, odd or from another map changes nothing", function()
    Login(); Enter(); Cast(111); Kill("Test Inmate", 50); Advance(60); Out(); Enter()
    for _, g in ipairs({ Hide("Cast-3-10-34-222-133-1"), "x", "", "Cast-3-10-0-222-133-1", "Cast-3-10-34-0-133-1", "Cast-3-10-34", 5 }) do
        Fire("UNIT_SPELLCAST_SUCCEEDED", "player", g, 133)
    end
    Fire("UNIT_SPELLCAST_SUCCEEDED", "player", nil, 133)
    check("same run", #db.history, 0); check("same copy", db.run.copy, "10:111")
end)

test("out after the final boss and back into the same copy: that run carries on", function()
    Login(); Enter(); Cast(111); Kill("Test Inmate", 50); Advance(40); Boss(2760); Out()
    check("saved", #db.history, 1); Advance(30); Enter(); check("a new one waits", db.run.waiting, true)
    Cast(111); check("back", db.run.xp, 50); check("not saved twice", #db.history, 0); check("no end", db.run.ended, nil); check("shown", db.view, "run")
    Boss(2756); check("bosses go on", spend.BossCount(db.run), 2)
    Out(); Advance(30); Enter(); Cast(222); Kill("Test Inmate", 7)
    check("reset: a new run", db.run.xp, 7); check("one saved", #db.history, 1)
end)

test("a run you ended yourself stays ended, also in the same copy", function()
    Login(); Enter(); Cast(111); Kill("Test Inmate", 50); Advance(60); Slash("/sst endrun"); check("saved", #db.history, 1)
    Cast(111); check("not back", #db.history, 1); check("a new one", db.run.xp, 0); Kill("Test Inmate", 7); check("counts apart", db.run.xp, 7)
    Advance(60); Out(); Slash("/sst endrun"); Reload(); Enter(); Cast(111); check("ended outside, after a reload", #db.history, 2)
end)

test("reset on login: the run from before doesn't come back in the same copy", function()
    Login(); db.resetOnLogin = true; Enter(); Cast(111); Kill("Test Inmate", 50); Advance(60); Relog(120)
    check("saved", #db.history, 1); Cast(111); check("still", #db.history, 1); check("fresh", db.run.xp, 0)
end)

test("recording turned off and on: the run from before doesn't come back", function()
    Login(); Enter(); Cast(111); Kill("Test Inmate", 50); Advance(60)
    db.recordDungeons = false; Reload(); check("saved", #db.history, 1)
    db.recordDungeons = true; Reload(); Cast(111); check("still", #db.history, 1)
end)

test("reading an older run when one carries on: it stays open", function()
    Login(); Zone("Deadmines", { kind = "party", id = 36 }); Kill("Defias Miner", 9); Advance(60); Slash("/sst endrun"); Out()
    Enter(); Cast(111); Kill("Test Inmate", 50); Advance(40); Boss(2760); Out(); Enter()
    check("the one to read", db.history[2].name, "Deadmines"); db.view = "h:2"
    Cast(111); check("still open", db.view, "h:1"); check("the same run", db.history[1].name, "Deadmines"); check("the other carries on", db.run.xp, 50)
end)

test("back into a copy that's all cleared: no run for its leftover trash", function()
    Login(); Enter(); Cast(111); Kill("Test Inmate", 5); Advance(40)
    for _, id in ipairs(BOSSES) do Boss(id); Advance(1) end
    Out(); Advance(5); Enter(); Cast(111); check("no run", db.run, nil); check("session shown", db.view, "session")
    Kill("Test Inmate", 5); check("still none", db.run, nil); check("one saved", #db.history, 1)
    Out(); Advance(5); Enter(); Cast(222); Kill("Test Inmate", 7); check("reset: a new run", db.run.xp, 7)
end)

test("the same boss under another difficulty's ID counts", function()
    Login(); Zone("Blackfathom Deeps", { kind = "party", id = 48 }); Kill("Murloc", 5); Advance(40)
    for _, id in ipairs({ 2761, 2762, 2763, 2764, 2765, 2766, 2767 }) do check("open", db.run ~= nil, true); Boss(id); Advance(1) end
    check("cleared", db.run, nil); check("saved", #db.history, 1)
end)

test("boss list: sound, and every dungeon can be cleared", function()
    Login()
    local seen = {}
    for map, list in pairs(SimpleSessionTrackerBosses) do
        local last = {}
        for _, b in ipairs(list) do
            check("ID once " .. b[1], seen[b[1]], nil); seen[b[1]] = true
            if b.last then check("final counts " .. b[1], b.opt, nil); last[b.wing or ""] = true end
        end
        for _, b in ipairs(list) do check("has a final boss " .. map, last[b.wing or ""], true) end
    end
    for other, id in pairs(SimpleSessionTrackerBossIDs) do check("points at a boss " .. other, seen[id], true); check("isn't one itself", seen[other], nil) end
end)

test("bosses are listed by the name they have in the dungeon", function()
    Login(); Zone("Ruins of Lordaeron", { kind = "party", id = 2999 }); Kill("Test Inmate", 5); Advance(40)
    local function Has(n) for _, l in ipairs(spend.BossLines(db.run)) do if l.name:find(n, 1, true) then return true end end return false end
    check("to go", Has("The Baron"), true)
    Fire("ENCOUNTER_END", 3355, "The Butcher", 1, 5, 1); check("killed", Has("The Baron"), true); check("not the other", Has("Butcher"), false)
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

-- made-up evenings of dungeon runs, with resets nobody tells you about: every copy of the dungeon must end up
-- as one run with exactly its own XP and bosses, however you walk, die, log out and reload in between
for seed = 1, 12 do
    test("random evening " .. seed .. ": one run per copy, nothing mixed", function()
        math.randomseed(seed)
        local R = math.random
        Login()
        local copy, copies = 100, {}
        local inside, died = false, false
        local function New() copy = copy + 1; copies[copy] = { xp = 0, down = {}, n = 0 } end
        local function Arrive() Enter(); inside = true; Cast(copy) end
        New(); Arrive()
        for _ = 1, 120 do
            local c, x = copies[copy], R()
            if inside then
                if x < 0.40 then
                    local xp = R(5, 90); Kill("Test Inmate", xp)
                    if c.n < #BOSSES then c.xp = c.xp + xp end -- all cleared: its leftover trash isn't recorded
                    Advance(R(5, 40))
                elseif x < 0.62 then
                    local id = BOSSES[R(#BOSSES)]
                    if not c.down[id] then
                        Fire("ENCOUNTER_START", id, "Boss", 1, 5); Advance(R(20, 60)); 
                        if R() < 0.2 then Fire("ENCOUNTER_END", id, "Boss " .. id, 1, 5, 0) else Boss(id); c.down[id] = true; c.n = c.n + 1 end
                    end
                elseif x < 0.70 then -- dies, runs back
                    W.dead = true; Fire("PLAYER_DEAD"); Advance(R(1, 20)); Out(); Advance(R(20, 90))
                    if R() < 0.7 then Enter(); W.dead = false; Fire("PLAYER_ALIVE"); Cast(copy)
                    else W.dead = false; Fire("PLAYER_UNGHOST"); inside = false end
                elseif x < 0.76 then Reload(); Cast(copy)
                elseif x < 0.80 then Relog(R(60, 900)); Cast(copy)
                elseif x < 0.95 then Out(); inside = false end
            else
                Advance(R(5, 200))
                if x < 0.5 then New() end -- the party leader resets it: no message for you
                if x < 0.55 then Relog(R(60, 600)) end
                Arrive()
            end
        end
        if db.run then Slash("/sst endrun") end
        local seen = {}
        for _, run in ipairs(db.history) do
            local n = tonumber(run.copy and run.copy:match(":(%d+)$"))
            check("copy known", n ~= nil, true); check("one run for copy " .. tostring(n), seen[n], nil)
            if n then
                seen[n] = true
                check("XP of copy " .. n, run.xp, copies[n].xp)
                local b = 0; for id in pairs(run.bosses or {}) do b = b + 1; check("boss of this copy", copies[n].down[id], true) end
                check("bosses of copy " .. n, b, copies[n].n)
            end
        end
        for n, c in pairs(copies) do if c.n > 0 then check("copy " .. n .. " saved", seen[n], true) end end
    end)
end
