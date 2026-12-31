-- timer, XP, chat line and calendar bugs that were fixed: each test failed before its fix
local test = T.test

------------------------------------------------------------------------
-- combat and zone time
------------------------------------------------------------------------
local function Fight(body) Fire("PLAYER_REGEN_DISABLED"); body(); Fire("PLAYER_REGEN_ENABLED") end

test("a fight while paused adds no combat time to the session, all of it to lifetime", function()
    Login({ account = { lifetime = true } })
    Slash("/sst pause"); Fight(function() Advance(30) end)
    check("session", db.session.combat, 0); check("lifetime", db.life.combat, 30); check("fights", db.session.fights, 1)
    Slash("/sst pause")
    Fight(function() Advance(10); Slash("/sst pause"); Advance(20); Slash("/sst pause"); Advance(5) end)
    near("paused in the middle", db.session.combat, 15, 0.6)
end)

test("a reset in the middle of a fight: only the rest of it counts", function()
    Login()
    Fight(function() Advance(100); Slash("/sst reset"); Advance(5) end)
    check("combat", db.session.combat, 5); check("fits the clock", db.session.combat <= db.session.elapsed, true)
end)

test("time by zone keeps up with the clock at a low frame rate", function()
    Login(); Advance(3)
    local zone, clock = db.session.zones["Elwynn Forest"].t, db.session.elapsed
    Advance(200, 0.35)
    near("zone", db.session.zones["Elwynn Forest"].t - zone, db.session.elapsed - clock, 2)
end)

------------------------------------------------------------------------
-- flights and gathering
------------------------------------------------------------------------
local ROUTE = "Stormwind > Ironforge"
local function Fly(sec, body)
    W.taxi = { { name = "Stormwind, Elwynn", type = "CURRENT" }, { name = "Ironforge, Dun Morogh", type = "REACHABLE" } }
    TakeTaxiNode(2); Advance(2); W.flying = true; Advance(sec)
    if body then body() end
    W.flying = false; Advance(2)
end

test("a flight landed early isn't learned, the next full one is", function()
    TaxiRequestEarlyLanding = function() end
    Login()
    Fly(120, function() TaxiRequestEarlyLanding(); Advance(5) end)
    check("early", db.myFlights and db.myFlights[ROUTE], nil)
    Fly(200); near("full", db.myFlights and db.myFlights[ROUTE], 200, 2)
end)

test("a hidden flying state starts no flight and ends none", function()
    Login()
    local real = UnitOnTaxi
    local function Hidden() return W.Hide(true) end
    UnitOnTaxi = Hidden; Advance(3); check("none started", spend.flight.cur, nil); UnitOnTaxi = real
    Fly(20, function()
        local began = spend.flight.cur.start
        UnitOnTaxi = Hidden; Advance(3); UnitOnTaxi = real; Advance(3)
        check("same flight", spend.flight.cur and spend.flight.cur.start, began)
    end)
end)

test("a mob looted after a fishing cast that caught nothing isn't fishing", function()
    W.items["Wolf Meat"], W.items["Raw Fish"] = { id = 10, sell = 5 }, { id = 11, sell = 4 }
    Login()
    local function CastAndLoot(guid, item)
        Fire("UNIT_SPELLCAST_CHANNEL_START", "player", "cast", 7620); Advance(8)
        W.loot = { { guid = guid, kind = 1 } }
        Fire("LOOT_OPENED"); LootItem(item); Fire("LOOT_CLOSED"); Advance(4)
    end
    CastAndLoot("Creature-0-1-0-1-69-0000000001", "Wolf Meat"); check("mob", db.session.gather.Fishing, nil)
    CastAndLoot("GameObject-0-1-0-1-35591-0000000001", "Raw Fish"); check("fish", db.session.gather.Fishing and db.session.gather.Fishing.n, 1)
end)

------------------------------------------------------------------------
-- XP and level
------------------------------------------------------------------------
test("XP hidden at a reset counts again once it shows", function()
    Login()
    local xp, max = UnitXP, UnitXPMax
    UnitXP = function() return W.Hide(W.xp) end; UnitXPMax = UnitXP
    Slash("/sst reset"); Fire("PLAYER_XP_UPDATE"); Advance(3)
    UnitXP, UnitXPMax = xp, max
    Fire("PLAYER_XP_UPDATE"); GainXP(60); check("counts", db.session.xp, 60)
end)

test("a hidden level keeps the time on this level", function()
    Login(); Advance(10)
    local real = UnitLevel
    UnitLevel = function() return W.Hide(W.level) end
    Advance(5); check("level", db.lvlTime.level, 30); near("time goes on", db.lvlTime.t, 15, 2)
    Fire("TIME_PLAYED_MSG", 1000, 500); check("level after /played", db.lvlTime.level, 30)
    UnitLevel = real
end)

test("a level gained while the addon was off isn't exact", function()
    W.level = 31
    Login({ char = { lvlTime = { level = 30, t = 500, exact = true } } })
    check("level", db.lvlTime.level, 31); check("exact", db.lvlTime.exact, false)
    W.level = 32; Advance(3); check("one seen happening is", db.lvlTime.exact, true)
end)

------------------------------------------------------------------------
-- languages that number the parts of a chat line, some the other way round (made-up lines)
------------------------------------------------------------------------
test("chat lines with numbered and swapped parts", function()
    LOOT_ITEM_SELF, LOOT_ITEM_SELF_MULTIPLE = "Got: %1$s.", "Got: %1$sx%2$d."
    SKILL_RANK_UP = "%2$d is now the value of %1$s."
    FACTION_STANDING_INCREASED, FACTION_STANDING_DECREASED = "Standing with %1$s up by %2$d.", "%2$d standing with %1$s lost."
    COMBATLOG_XPGAIN_FIRSTPERSON = "%1$s is dead, %2$d experience."
    YOU_LOOT_MONEY, LOOT_MONEY_SPLIT = "%1$s looted", "%s is your share."
    W.items["Linen Cloth"] = { id = 2589, sell = 13 }
    Login()
    local ses, link = db.session, W.Link("Linen Cloth")
    Fire("CHAT_MSG_LOOT", "Got: " .. link .. "x3."); check("three", ses.itemN["Linen Cloth"], 3)
    Fire("CHAT_MSG_LOOT", "Got: " .. link .. "."); check("one more", ses.itemN["Linen Cloth"], 4)
    Fire("CHAT_MSG_SKILL", "215 is now the value of Cooking."); check("skill", ses.skills.Cooking and ses.skills.Cooking.to, 215)
    Fire("CHAT_MSG_COMBAT_FACTION_CHANGE", "Standing with Stormwind up by 25."); check("up", ses.rep.Stormwind, 25)
    Fire("CHAT_MSG_COMBAT_FACTION_CHANGE", "10 standing with Stormwind lost."); check("down", ses.rep.Stormwind, 15)
    Fire("CHAT_MSG_COMBAT_XP_GAIN", "Test Boar is dead, 45 experience. (+10 bonus)")
    check("kill XP", ses.killXP, 45); check("mob", ses.src.kills["Test Boar"], 1)
    Fire("CHAT_MSG_MONEY", "5 Copper looted"); check("your own coin", ses.src.coin["Group loot shares"], nil)
    Fire("CHAT_MSG_MONEY", "7 Copper is your share."); check("your share", ses.src.coin["Group loot shares"], 7)
    check("coin", ses.coin, 12)
end)

------------------------------------------------------------------------
-- days around a clock change
------------------------------------------------------------------------
-- log in at this local time in New York (the fake client lives in UTC, which has no clock changes)
local function NewYork(y, mo, d, h, mi, saved)
    local utc, utcDate = time, date
    local HOUR = 3600
    -- summer time, as UTC: 2nd Sunday in March 7:00 to 1st Sunday in November 6:00
    local SUMMER = { { utc({ year = 2026, month = 3, day = 8, hour = 7 }), utc({ year = 2026, month = 11, day = 1, hour = 6 }) },
        { utc({ year = 2027, month = 3, day = 14, hour = 7 }), utc({ year = 2027, month = 11, day = 7, hour = 6 }) } }
    local function Behind(t)
        for _, s in ipairs(SUMMER) do if t >= s[1] and t < s[2] then return 4 * HOUR end end
        return 5 * HOUR
    end
    time = function(t)
        if not t then return utc() end
        local wall = utc(t)
        return Behind(wall + 4 * HOUR) == 4 * HOUR and wall + 4 * HOUR or wall + 5 * HOUR
    end
    date = function(fmt, t) t = t or utc(); return utcDate(fmt, t - Behind(t)) end
    W.epoch = time({ year = y, month = mo, day = d, hour = h, min = mi }) - W.t
    Login(saved)
end

for _, w in ipairs({
    { "after clocks go forward, Monday 00:30", { 2027, 3, 15, 0, 30 }, 1, "2027-03-08", "2027-03-14" },
    { "after clocks go back, Monday 23:30", { 2026, 11, 2, 23, 30 }, 1, "2026-10-26", "2026-11-01" },
    { "on the day clocks go back, 23:30", { 2026, 11, 1, 23, 30 }, 0, "2026-10-26", "2026-11-01" },
}) do
    test("the week is Monday to Sunday " .. w[1], function()
        NewYork(unpack(w[2]))
        local keys = spend.WeekKeys(w[3])
        check("Monday", keys[1], w[4]); check("Sunday", keys[7], w[5])
    end)
end

local function GraphDays(group, range)
    db.graph.group, db.graph.range = group, range
    if not SimpleSessionTrackerDaily then Slash("/sst days") else W.Script(SimpleSessionTrackerDaily, "OnSizeChanged") end
    local seen, n = {}, 0
    for _, keys in ipairs(SimpleSessionTrackerDaily.data.keys) do
        for _, k in ipairs(keys) do
            check(group .. ": " .. k .. " twice", seen[k], nil)
            seen[k], n = true, n + 1
        end
    end
    return seen, n
end

test("the graph has every day once across a clock change", function()
    NewYork(2026, 11, 10, 23, 30)
    local seen, n = GraphDays("day", 14)
    check("days", n, 14); check("the day of the change", seen["2026-11-01"], true); check("today", seen["2026-11-10"], true); check("first", seen["2026-10-28"], true)
    seen, n = GraphDays("week", 3)
    check("days in weeks", n, 21); check("the day of the change", seen["2026-11-01"], true); check("Monday", seen["2026-10-26"], true)
end)

test("the all-time graph has the first day, also in the morning", function()
    W.epoch = W.epoch - 4 * 3600 -- 08:00
    Login({ char = { days = { ["2026-12-01"] = { xp = 10, elapsed = 90 } } } })
    check("first day", GraphDays("day", 0)["2026-12-01"], true)
end)
test("flight tooltip: the route's time has its seconds", function()
    check("1:55 isn't about 1m", (function() Login(); return spend.FlightTipText({ known = true, len = 115 }) end)(), "This route takes about 1m 55s.")
end)

-- two ways from Ironforge to Lakeshire: over Stormwind, or past the Burning Steppes with its flight points known
local function Lakeshire(sec, way)
    W.taxi = { { name = "Ironforge, Dun Morogh", type = "CURRENT" }, { name = "Stormwind, Elwynn", type = "REACHABLE" },
        { name = "Thorium Point, Searing Gorge", type = "REACHABLE" }, { name = "Morgan's Vigil, Burning Steppes", type = "REACHABLE" },
        { name = "Lakeshire, Redridge", type = "REACHABLE", way = way } }
    TakeTaxiNode(5); Advance(2); W.flying = true; Advance(2)
    local f = spend.flight.cur
    Advance(sec - 2); W.flying = false; Advance(2)
    return f
end
local STORMWIND, STEPPES = { 2, 5 }, { 3, 4, 5 }

test("flights: another way to the same place has its own time", function()
    Login({ account = { flights2 = { ["Ironforge > Lakeshire"] = 201 } } })
    local f = Lakeshire(309, STORMWIND)
    near("over Stormwind: its legs", f.len, 309, 10); check("an estimate", f.known, nil)
    near("timed", Lakeshire(309, STORMWIND).len, 309, 2)
    f = Lakeshire(200, STEPPES); check("past the Steppes: the saved one", f.len, 201); check("known", f.known, true)
    near("both kept", Lakeshire(309, STORMWIND).len, 309, 2); near("and this", Lakeshire(200, STEPPES).len, 200, 2)
end)

test("flights: a time saved for the other way is left alone", function()
    Login({ account = { flights2 = { ["Ironforge > Lakeshire"] = 309 } } })
    check("the built-in one", Lakeshire(200, STEPPES).len, 198)
end)

test("flights: a longer way never gets into the flight log for the shorter one", function()
    Login({ char = { flightScale = { list = { "N", "N", "N" } } } }); Lakeshire(309, STORMWIND)
    local key = "Alliance|Ironforge, Dun Morogh > Lakeshire, Redridge"
    check("not over Stormwind", acct.flightLog and acct.flightLog[key], nil)
    near("shared with your others", acct.flights2 and acct.flights2["Ironforge > Lakeshire via Stormwind"] or 0, 309, 2)
    Lakeshire(200, STEPPES); near("the usual way", acct.flightLog and acct.flightLog[key] or 0, 200, 2)
end)

test("flights: one that ended at a stop on the way isn't the whole flight's time", function()
    local ROUTE_ = "Booty Bay > Ironforge"
    Login({ char = { myFlights = { [ROUTE_] = 220 } }, account = { flights2 = { [ROUTE_] = 220 } } }) -- saved like that before
    local function Fly2(sec)
        W.taxi = { { name = "Booty Bay, Stranglethorn", type = "CURRENT" }, { name = "Stormwind, Elwynn", type = "REACHABLE" }, { name = "Ironforge, Dun Morogh", type = "REACHABLE", way = { 2, 3 } } }
        TakeTaxiNode(3); Advance(2); W.flying = true; Advance(2); local f = spend.flight.cur; Advance(sec - 2); W.flying = false; Advance(2)
        return f
    end
    near("its legs, not the 220", Fly2(220).len, 471, 5); check("ended in Stormwind: not saved", db.myFlights[ROUTE_ .. " via Stormwind"], nil)
    Fly2(220); check("nor the second time", db.myFlights[ROUTE_ .. " via Stormwind"], nil)
    Fly2(450); near("a whole one is", db.myFlights[ROUTE_ .. " via Stormwind"] or 0, 450, 2)
end)

test("flights: far off the built-in time is believed the second time", function()
    Login(); Fly(120); check("once", db.myFlights and db.myFlights[ROUTE], nil)
    Fly(121); near("twice", db.myFlights and db.myFlights[ROUTE] or 0, 121, 2)
end)

test("flights: Moonglade's built-in times are found by the name the game uses", function()
    Login()
    W.taxi = { { name = "Everlook, Winterspring", type = "CURRENT" }, { name = "Moonglade", type = "REACHABLE" } }
    TakeTaxiNode(2); Advance(2); W.flying = true; Advance(2)
    local f = spend.flight.cur
    check("known", f.known, true); check("its time", f.len, 121)
end)
