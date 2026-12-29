-- finished levels: one history entry per level, saved when you level up
local test = T.test

local function LevelUp(to, xp)
    W.level, W.xp, W.xpMax = to, xp or 0, W.xpMax + 100
    Fire("PLAYER_LEVEL_UP", to); Fire("PLAYER_XP_UPDATE")
    Advance(2)
end
local function MenuText()
    if not (SimpleSessionTrackerRuns and SimpleSessionTrackerRuns:IsShown()) then Slash("/sst find") end
    spend.FindReset(); spend.MenuFill()
    local out = {}
    for _, b in ipairs(SimpleSessionTrackerRuns.items) do if b:IsShown() then out[#out + 1] = b.l:GetText() end end
    return table.concat(out, "\n")
end

test("levels: saved on a level up, with what was done on it", function()
    W.level, W.xp, W.xpMax = 23, 0, 1000
    Login(); check("nothing yet", #db.levelLog, 0)
    Advance(90); Kill("Young Wolf", 400)
    db.levelNow.coin = 77
    Kill("Test Boar", 0); W.xp = 990; Fire("PLAYER_XP_UPDATE")
    LevelUp(24, 30)
    local l = db.levelLog[1]
    check("one", #db.levelLog, 1); check("name", l.name, "Level 23"); check("whole", l.part, nil)
    check("the kill that leveled you counts", l.xp, 1030); check("kills", l.kills, 2); check("coin", l.coin, 77)
    near("time", l.elapsed, 92, 3); near("played", l.played, 92, 3); check("ended", type(l.ended), "number")
    check("next", db.levelNow.name, "Level 24"); check("from zero", db.levelNow.xp, 0); check("whole too", db.levelNow.part, nil)
    check("the last second's zone XP stays with it", l.zones and next(l.zones) ~= nil, true)
    check("the session goes on", db.session.xp, 1030)
end)

test("levels: across sessions, resets and relogs; pausing stops the time but not the played time", function()
    W.level, W.xp, W.xpMax = 23, 0, 1000
    Login(); Advance(70); GainXP(100)
    Slash("/sst reset"); GainXP(100); Reload(); GainXP(100); Relog(3600); GainXP(100)
    Slash("/sst pause"); Advance(60); Slash("/sst pause"); Advance(5)
    W.xp = 0; LevelUp(24)
    local l = db.levelLog[1]
    check("all of it", l.xp, 1000); check("whole", l.part, nil)
    check("pause left out", l.played - l.elapsed > 50, true); check("offline left out", l.played < 300, true)
    Reload(); check("saved", db.levelLog[1].name, "Level 23"); check("counting", db.levelNow.level, 24)
end)

test("levels: a level that wasn't fully seen says so", function()
    W.level, W.xp, W.xpMax = 23, 500, 1000
    Login(); check("came in halfway", db.levelNow.part, true)
    Advance(90); LevelUp(24); check("part", db.levelLog[1].part, true); check("then whole", db.levelNow.part, nil)
    Advance(90); GainXP(50); Relog(3600, function() W.level, W.xp = 26, 10 end)
    check("leveled with the addon off", db.levelLog[1].name, "Level 24"); check("part", db.levelLog[1].part, true)
    check("no made-up level", #db.levelLog, 2); check("26 is part", db.levelNow.name == "Level 26" and db.levelNow.part, true)
end)

test("levels: two at once, a hidden level, and the last one", function()
    W.level, W.xp, W.xpMax = 57, 0, 1000
    Login(); Advance(90)
    local real = UnitLevel
    UnitLevel = function() return W.Hide(W.level) end
    Advance(10); check("hidden: stays", db.levelNow.level, 57); check("nothing saved", #db.levelLog, 0)
    UnitLevel = real; Advance(2); check("same level", db.levelNow.level, 57)
    LevelUp(59); check("two at once: one entry", #db.levelLog, 1); check("whole", db.levelLog[1].part, nil)
    Advance(90); LevelUp(60); Advance(90)
    check("59 saved", db.levelLog[1].name, "Level 59"); check("nothing counts at 60", db.levelNow, nil)
end)

test("levels: the list, the window, search and delete", function()
    W.level, W.xp, W.xpMax = 10, 0, 1000
    Login()
    for l = 11, 18 do Advance(61); Kill("Young Wolf", 20); LevelUp(l) end
    check("eight", #db.levelLog, 8)
    local text = MenuText()
    check("newest", text:find("Level 17", 1, true) ~= nil, true); check("five at a time", text:find("Level 12", 1, true), nil)
    check("older", text:find("Older levels", 1, true) ~= nil, true); check("not the one you're on", text:find("Level 18", 1, true), nil)
    local api = _SST.api
    if api then api.SetView("l:1") else db.view = "l:1" end
    Advance(2); check("shown", db.view, "l:1")
    W.Script(Row("time"), "OnEnter"); W.Script(Row("xp"), "OnEnter")
    check("copy as text", spend.ExportText():find("Level 17", 1, true), 1)
    Advance(61); LevelUp(19); check("the view stays on its level", db.view, "l:2")
    Slash("/sst find level 12")
    local found
    for _, b in ipairs(SimpleSessionTrackerRuns.items) do if b:IsShown() and (b.l:GetText() or ""):find("Level 12", 1, true) then found = b end end
    check("found", found ~= nil, true)
    if found then W.Script(found, "OnEnter"); W.Script(found, "OnClick"); check("opened", db.view, "l:7") end
    StaticPopupDialogs.SIMPLESESSIONTRACKER_CLEARRUNS.OnAccept(); Advance(2)
    check("deleted", #db.levelLog, 0); check("the level you're on goes on", db.levelNow.level, 19)
end)

test("levels: a quest that levels you is filed with its XP when the turn-in is reported late", function()
    W.level, W.xp, W.xpMax = 21, 0, 1000
    Login(); Advance(90); GainXP(900)
    -- the XP and the new level first, the turn-in up to a second later
    W.level, W.xp, W.xpMax = 22, 200, 1100
    Fire("PLAYER_XP_UPDATE"); Fire("PLAYER_LEVEL_UP", 22)
    Advance(1); Fire("QUEST_TURNED_IN", 7, 300, 0); Advance(2)
    local l, n = db.levelLog[1], db.levelNow
    check("saved once", #db.levelLog, 1); check("total", l.xp, 1200); check("its quest XP", l.questXP, 300); check("whole", l.part, nil)
    near("played", l.played, 91, 3)
    check("next", n.level, 22); check("no XP", n.xp, 0); check("no quest XP either", n.questXP, 0); check("whole too", n.part, nil)
    GainXP(50); check("then it counts", n.xp, 50); check("the session has it all", db.session.xp, 1250)
end)

test("levels: XP earned with the addon off makes it part of a level", function()
    W.level, W.xp, W.xpMax = 23, 0, 1000
    Login(); Advance(90); GainXP(100); Reload(); Advance(2); GainXP(50); Reload(); Relog(3600); Advance(2)
    check("nothing missed", db.levelNow.part, nil)
    Relog(3600, function() W.xp = W.xp + 500 end); Advance(2)
    check("missed 500", db.levelNow.part, true)
end)
