-- boats and zeppelins: the countdown at a dock, and a ride that sets the clock right
local test = T.test
local WRAP = 4294967.296
local pos
local function At(x, y, map) pos = { x, y, 0, map } end
local function Ship(id) for _, r in ipairs(spend.ShipList()) do if r.id == id then return r end end end
local function Start(x, y, map) -- logged in, standing there
    At(x, y, map)
    UnitPosition = function() if pos then return unpack(pos) end end
    Login(); Advance(2)
end
local function Row_() return spend.flightRow and spend.flightRow:IsShown() and Plain(spend.flightRow.label:GetText() or "") or nil end
-- wait until the ship is `sec` seconds past its arrival at this dock (off: the real ship is behind the clock)
local function Until(r, st, sec, off)
    local phase = (time() % WRAP - (off or 0)) % r.period
    Advance((st.arrive + sec - phase) % r.period, 0.5)
end
-- ride out of the dock: 1 yard/s more every second
local function Leave(st, sec)
    local t0 = W.t
    for _ = 1, sec * 2 do
        local t = W.t + 0.5 - t0
        At(st.x + t * t / 2, st.y, st.map); Advance(0.5)
    end
end

test("boats: the countdown shows at a dock, and only there", function()
    Start(-3905 + 30, -586, 0)
    local r = Ship("menethil-theramore"); local st = r.stops[1]
    Until(r, st, 90)
    local _, left, known = spend.ShipAway()
    near("left", left, r.period - 90, 2); check("an estimate", known, false)
    check("in the window", Row_(), "Boat +1: Theramore Isle")
    W.Script(spend.flightRow, "OnEnter"); W.Script(spend.flightRow, "OnLeave")
    Until(r, st, 20); Advance(1); check("it's here", Row_(), "Boat leaves +1: Theramore Isle"); near("leaves in", select(2, spend.ShipAway()), 39, 1.6)
    W.Script(spend.flightRow, "OnEnter"); W.Script(spend.flightRow, "OnLeave")
    Until(r, st, 63); check("a moment after", select(2, spend.ShipAway()), 0)
    Advance(20); check("gone again", Row_(), "Boat +1: Theramore Isle")
    At(-3400, -586, 0); Advance(2); check("away from the dock", Row_(), nil)
    At(-3905, -586, 1); Advance(2); check("the same spot on another continent", Row_(), nil)
end)

test("boats: the other pier, a three-stop boat, two zeppelins at one tower", function()
    Start(-3709, -575, 0)
    local r = Ship("menethil-auberdine"); Until(r, r.stops[1], 100)
    check("the next stop only", Row_(), "Boat +1: Southshore")
    W.Script(spend.flightRow, "OnEnter")
    check("no bare 1:23 on hover", Plain(table.concat(GameTooltip._lines, "\n")):find("%d:%d%d"), nil)
    check("comes by", Plain(table.concat(GameTooltip._lines, "\n")):find("8m 06s", 1, true) ~= nil, true)
    check("the rest on hover", Plain(table.concat(GameTooltip._lines, "\n")):find("Then goes on to[^\n]*Auberdine") ~= nil, true)
    At(1318, -4658, 1); Advance(2); check("nearest", spend.ship.cur.r.id, "orgrimmar-undercity")
    At(1341, -4643, 1); Advance(2); check("about halfway: stays", spend.ship.cur.r.id, "orgrimmar-undercity")
    At(1361, -4631, 1); Advance(2); check("the other one", spend.ship.cur.r.id, "gromgol-orgrimmar")
    local z = Ship("gromgol-orgrimmar"); Until(z, z.stops[2], 100); W.Script(spend.flightRow, "OnEnter")
end)

test("boats: names in the game's language", function()
    C_Map = C_Map or {}
    local old = C_Map.GetAreaInfo
    C_Map.GetAreaInfo = function(id) return id == 513 and "Insel Theramore" or nil end
    Start(-3905, -586, 0); local r = Ship("menethil-theramore"); Until(r, r.stops[1], 90)
    check("translated", Row_(), "Boat +1: Insel Theramore")
    C_Map.GetAreaInfo = old
end)

test("boats: a ride sets the clock right, for days and after a relog", function()
    Start(-3905, -586, 0)
    local r = Ship("menethil-theramore"); local st = r.stops[1]
    Until(r, st, 60, 8) -- the real ship leaves 8 seconds behind the clock
    Leave(st, 8)
    local c = acct.ships and acct.ships[r.id]
    check("timed", c ~= nil, true); near("8 seconds", c and c.err or 0, 8, 1.6)
    At(st.x, st.y, 0); Advance(30)
    local _, left, known = spend.ShipAway()
    check("exact now", known, true)
    near("counts from the ride", left, (st.arrive - (time() % WRAP - 8)) % r.period, 2)
    Relog(3 * 86400); Advance(2)
    local _, l2, k2 = spend.ShipAway()
    if l2 then check("still exact", k2, true); near("three days on", l2, (st.arrive - (time() % WRAP - 8)) % r.period, 3) end
end)

test("boats: walking, running, riding off and flying never count as a ride", function()
    Start(-3905, -586, 0)
    for _, speed in ipairs({ 2.5, 7, 9.8, 14 }) do
        for i = 1, 8 do At(-3905 + i * speed, -586, 0); Advance(1) end
        At(-3905, -586, 0); Advance(5)
    end
    W.flying = true; Leave({ x = -3905, y = -586, map = 0 }, 8); W.flying = false
    check("nothing timed", acct.ships, nil)
end)

test("boats: one odd ride isn't believed, two that agree are", function()
    Start(-3905, -586, 0)
    local r = Ship("menethil-theramore"); local st = r.stops[1]
    Until(r, st, 60, 100); Leave(st, 8); check("not yet", acct.ships, nil)
    At(st.x, st.y, 0); Advance(5); Until(r, st, 60, 100); Leave(st, 8)
    near("now it is", acct.ships and acct.ships[r.id].err or 0, 100, 2)
end)

test("boats: two zeppelins at one tower: a ride never sets the other one's clock", function()
    Start(1318, -4658, 1)
    local a, z = Ship("orgrimmar-undercity"), Ship("gromgol-orgrimmar")
    local st, other
    for _, s in ipairs(a.stops) do if s.map == 1 then st = s end end
    for _, s in ipairs(z.stops) do if s.map == 1 then other = s end end
    Until(a, st, 60, 5); Leave(st, 8)
    near("its own", acct.ships and acct.ships[a.id] and acct.ships[a.id].err or 0, 5, 1.6); check("not the other", acct.ships and acct.ships[z.id], nil)
    acct.ships = nil
    At(other.x, other.y, 1); Advance(5) -- standing by the other one when this one leaves: 30 seconds off is no proof here
    Until(z, other, 60, 30); Leave(other, 8); check("a poor fit isn't believed", acct.ships, nil)
end)

test("boats: turned off, hidden values, no position, other game versions", function()
    Start(-3905, -586, 0); local r = Ship("menethil-theramore"); Until(r, r.stops[1], 90)
    check("on", Row_() ~= nil, true)
    db.shipTimer = false; Advance(2); check("off", Row_(), nil); db.shipTimer = true
    UnitPosition = function() return W.Hide(-3905), W.Hide(-586), 0, W.Hide(0) end
    Advance(3); check("hidden", Row_(), nil)
    UnitPosition = function() end; Advance(3); check("none", Row_(), nil)
    UnitPosition = nil; Advance(3); check("missing", Row_(), nil)
    local real = GetBuildInfo
    GetBuildInfo = function() return "1.15.8", "1", "x", 11508 end
    spend.ship.list = nil; check("Classic has other boats", #spend.ShipList(), 0)
    GetBuildInfo = function() return "1.60.2", "1", "x", 16002 end
    spend.ship.list = nil; check("same number of boats", #spend.ShipList(), 12)
    check("the newer path", Ship("stormwind-auberdine").since, 16002); check("the rest stays", Ship("menethil-theramore").since, 16001)
    GetBuildInfo = real
end)

test("boats: the separate bar, and a flight takes over", function()
    At(-3905, -586, 0); UnitPosition = function() return unpack(pos) end
    Login(); db.flightBar = true; Advance(2)
    local r = Ship("menethil-theramore"); Until(r, r.stops[1], 90)
    local b = spend.flightBar
    check("shown", b ~= nil and b:IsShown(), true); check("says where to", Plain(b.text:GetText()), "Boat: Theramore Isle")
    W.Script(b, "OnEnter"); W.Script(b, "OnLeave")
    Until(r, r.stops[1], 10); Advance(1); check("it's here", Plain(b.text:GetText()), "Boat leaves: Theramore Isle")
    Advance(60); check("back", Plain(b.text:GetText()), "Boat: Theramore Isle")
    At(0, 0, 0); Advance(2); check("left the dock", b:IsShown(), false)
end)

test("boats: a ride still counts after the server's clock starts over, not after the route changed", function()
    Start(-3905, -586, 0)
    local r = Ship("menethil-theramore"); local st = r.stops[1]
    Until(r, st, 60, 5); Leave(st, 8); At(st.x, st.y, 0)
    local err = acct.ships[r.id].err
    Skip(WRAP - time() % WRAP + 600); Until(r, st, 90); Advance(2)
    local _, left, known = spend.ShipAway()
    check("still exact", known, true); near("same few seconds", left, (st.arrive - (time() % WRAP - err)) % r.period, 2)
    acct.ships[r.id].period = r.period + 0.001; Advance(2)
    _, left, known = spend.ShipAway()
    check("timed on another loop", known, false); near("the worked-out time", left, (st.arrive - time() % WRAP) % r.period, 2)
end)

test("boats: the built-in times fit departures timed in game", function()
    Login()
    for id, seen in pairs({ ["menethil-theramore"] = { 3059942.78, 2 }, ["stormwind-auberdine"] = { 3091790.33, 2 } }) do -- when, dock
        local r = Ship(id); local st = r.stops[seen[2]]
        near(id, (seen[1] - st.arrive - st.stay + r.period / 2) % r.period - r.period / 2, 0, 1.5)
    end
end)

test("boats: loop lengths known from the classic game", function()
    Login()
    for id, ms in pairs({ ["menethil-theramore"] = 329315, feathermoon = 317044, ["ratchet-bootybay"] = 350822, ["orgrimmar-undercity"] = 356287,
        ["gromgol-orgrimmar"] = 303466, ["gromgol-undercity"] = 335297 }) do near(id, Ship(id).period * 1000, ms, 0.01) end
end)

test("boats: Feathermoon Stronghold is the dock on the island, west of The Forgotten Coast", function()
    Login()
    local y = {}
    for _, st in ipairs(Ship("feathermoon").stops) do y[st.area] = st.y; y[st.name] = st.y end -- a higher y is further west
    check("by name", y["Feathermoon Stronghold"] > y["The Forgotten Coast"], true)
    check("by area", y[1116] > y[1108], true)
end)

test("boats: every loop adds up", function()
    Login()
    for _, s in ipairs(SimpleSessionTrackerShips) do
        local stay = 0
        for i, st in ipairs(s.stops) do
            stay = stay + st.stay
            check(s.id .. " in the loop", st.arrive >= 0 and st.arrive < s.period, true)
            local nxt = s.stops[i % #s.stops + 1]
            check(s.id .. " sails", (nxt.arrive - st.arrive - st.stay) % s.period > 50, true)
        end
        check(s.id .. " length", s.period > stay + 100 and s.period < 600, true)
    end
end)

-- the whole trip: out of one dock and on until `sec` seconds after leaving (walk: moving around on deck meanwhile)
local function Sail(st, sec, walk)
    local t0 = W.t
    while W.t - t0 < sec do
        local t = W.t + 0.5 - t0
        local d = t < 30 and t * t / 2 or 450 + (t - 30) * 30
        At(st.x + d + (walk and math.floor(t) % 4 < 2 and 6 or 0), st.y, st.map); Advance(0.5)
    end
end
local function Trip(r, i) local a, b = r.stops[i], r.stops[i % #r.stops + 1]; return (b.arrive - a.arrive - a.stay) % r.period, b end

test("boats: on board, the time to the next dock", function()
    Start(-3905, -586, 0)
    local r = Ship("menethil-theramore"); local st = r.stops[1]
    local len, to = Trip(r, 1)
    Until(r, st, 60, 8); Sail(st, 6)
    local cur, left = spend.ShipAway()
    check("on it", cur and cur.len ~= nil, true); near("soon after it leaves", left, len - 6, 1.6)
    check("in the window", Row_(), "Boat arrives: Theramore Isle"); W.Script(spend.flightRow, "OnEnter"); W.Script(spend.flightRow, "OnLeave")
    Sail({ x = st.x + 600, y = st.y, map = 0 }, 40)
    pos = nil; Advance(10) -- the loading screen between the continents
    At(to.x - 1800, to.y, to.map); Advance(1)
    near("across the sea", select(2, spend.ShipAway()), len - 57, 2)
    for i = 1, 60 do At(to.x - 1800 + i * 30, to.y, to.map); Advance(1) end
    At(to.x, to.y, to.map); Advance(len - 117 + 2)
    check("it's there", spend.ship.ride, nil); check("docked: when it goes back", Row_(), "Boat leaves: Menethil Harbor")
end)

test("boats: on board, also when you walk around on deck; the next stop only", function()
    Start(-3709, -575, 0)
    local r = Ship("menethil-auberdine"); Until(r, r.stops[1], 60, 3); Sail(r.stops[1], 26, true)
    local cur, left, known = spend.ShipAway()
    check("noticed", cur and cur.len ~= nil, true); near("time", left, (Trip(r, 1)) - 26, 5); check("an estimate", known, false)
    check("next stop", Row_(), "Boat arrives: Southshore")
end)

test("boats: jumping off, a hearthstone, a flight or a dungeon ends the ride", function()
    Start(-3905, -586, 0)
    local r = Ship("menethil-theramore"); local st = r.stops[1]
    local function Board() At(st.x, st.y, 0); Advance(5); Until(r, st, 60, 2); Sail(st, 20); check("on it", spend.ship.ride ~= nil, true) end
    Board(); Advance(5); check("in the water", spend.ship.ride, nil)
    Board(); At(-8800, 600, 0); Advance(6); check("hearthstone", spend.ship.ride, nil)
    Board(); W.flying = true; Advance(2); W.flying = false; check("flight", spend.ship.ride, nil)
    Board(); local real = IsInInstance; IsInInstance = function() return true, "party" end; Advance(2); IsInInstance = real; check("dungeon", spend.ship.ride, nil)
    Board(); db.shipTimer = false; Advance(2); check("turned off", Row_(), nil)
end)

test("boats: jumping off and riding away on a mount ends the ride", function()
    Start(-3905, -586, 0)
    local r = Ship("menethil-theramore"); local st = r.stops[1]
    for _, speed in ipairs({ 11.2, 14 }) do
        At(st.x, st.y, 0); Advance(5); Until(r, st, 60, 0); Leave(st, 6); check("on it", spend.ship.ride ~= nil, true)
        local x = pos[1]
        for i = 1, 40 do At(x - i * speed, st.y, 0); Advance(1) end
        check("not on it at " .. speed, spend.ship.ride, nil)
    end
end)

test("boats: on board, the right one of two zeppelins at a tower", function()
    Start(1361, -4631, 1)
    local a, z = Ship("orgrimmar-undercity"), Ship("gromgol-orgrimmar")
    local i for k, s in ipairs(a.stops) do if s.map == 1 then i = k end end
    Until(a, a.stops[i], 60, 1); Leave({ x = 1361, y = -4631, map = 1 }, 8) -- closer to the other one's place
    check("the one that was due", spend.ship.ride and spend.ship.ride.r.id, a.id)
end)

test("boats: a mount never counts as being on board, the separate bar shows the ride", function()
    Start(-3905, -586, 0); db.flightBar = true
    for i = 1, 20 do At(-3905 + i * 14, -586, 0); Advance(1) end
    check("mount", spend.ship.ride, nil)
    local r = Ship("menethil-theramore"); local st = r.stops[1]
    At(st.x, st.y, 0); Advance(5); Until(r, st, 60); Sail(st, 25)
    local b = spend.flightBar
    check("bar", b and b:IsShown(), true); check("text", Plain(b.text:GetText()), "Boat arrives: Theramore Isle"); W.Script(b, "OnEnter"); W.Script(b, "OnLeave")
end)

test("boats: the separate bar never keeps the boat's text on a flight with the flight timer off", function()
    Start(-12406.9, 211.8, 0) -- the zeppelin tower here is close to the flight master
    db.flightBar = true; db.flightTimer = false
    local z = Ship("gromgol-undercity"); Until(z, z.stops[1], 90)
    local b = spend.flightBar
    check("waiting", b ~= nil and b:IsShown(), true)
    W.flying = true; Advance(3)
    check("hidden on the flight", b:IsShown(), false)
    W.flying = false; Advance(3); check("back at the dock", b:IsShown(), true)
end)
test("boats: an unknown flight doesn't show the boat's text", function()
    Start(-12406.9, 211.8, 0)
    db.flightBar = true
    local z = Ship("gromgol-undercity"); Until(z, z.stops[1], 90)
    W.flying = true; Advance(3)
    check("hidden", spend.flightBar:IsShown(), false)
end)

test("your characters: rested XP while logged out", function()
    W.level, W.xpMax, W.rested, W.resting = 37, 76100, 166, true
    Login()
    local me = acct.chars[spend.MyKey()]
    local function In(days, over)
        local c = {}
        for k, v in pairs(me) do c[k] = v end
        for k, v in pairs(over or {}) do c[k] = v end
        c.seen = time() - days * 86400
        return spend.AltRested(c)
    end
    near("no perk known: 5% per 8 hours", In(2), 166 / 76100 + 0.30, 0.001)
    -- in the inn: 9.6 XP a minute, the Legacy perk's 20% more
    local from = W.rested
    for i = 1, 30 do W.rested = from + math.floor(i * 9.61); Fire("UPDATE_EXHAUSTION"); Advance(60) end
    near("20% more", In(2), W.rested / 76100 + 0.36, 0.001)
    near("a higher cap", In(60), 1.8, 0.001)
    near("outside", In(2, { resting = false }), W.rested / 76100 + 0.09, 0.001)
    local before = W.rested
    Relog(3600, function() W.level, W.xpMax, W.rested, W.resting = 37, 76100, before + 577, true end)
    me = acct.chars[spend.MyKey()]
    near("remembered", In(2), W.rested / 76100 + 0.36, 0.001)
end)
test("your characters: a short or broken rest sets no rate, a normal one sets normal", function()
    W.level, W.xpMax, W.rested, W.resting = 37, 76100, 500, true
    Login()
    local me = acct.chars[spend.MyKey()]
    local function Rest(min, perMin) for _ = 1, min do W.rested = W.rested + perMin; Fire("UPDATE_EXHAUSTION"); Advance(60) end end
    Rest(15, 10); W.rested = W.rested - 100; Fire("UPDATE_EXHAUSTION"); Rest(15, 10)
    check("broken off by a kill", me.restRate, nil)
    W.resting = false; Fire("PLAYER_UPDATE_RESTING"); Advance(600); W.resting = true; Fire("PLAYER_UPDATE_RESTING"); Rest(15, 10)
    check("left the inn", me.restRate, nil)
    W.resting = false; Fire("PLAYER_UPDATE_RESTING"); W.resting = true; Fire("PLAYER_UPDATE_RESTING"); Rest(30, 8)
    check("normal", me.restRate, 1)
end)

-- the lines listed under the boat's row
local function Listed()
    local out = {}
    for _, fr in ipairs(spend.shipRows) do if fr:IsShown() then out[#out + 1] = Plain(fr.label:GetText() or "") end end
    return out
end
local function Click() W.Script(spend.flightRow, "OnMouseDown", "LeftButton"); W.Script(spend.flightRow, "OnMouseUp", "LeftButton"); Advance(1) end
test("nearby boats: the closest from 250 yards, the others with a click", function()
    Start(6548, 942 + 240, 1)
    check("in sight of the dock", spend.ship.cur and spend.ship.cur.r.id, "stormwind-auberdine")
    check("two more", Row_():find("+2", 1, true) ~= nil, true); check("not listed yet", #Listed(), 0)
    local h = SimpleSessionTrackerFrame:GetHeight()
    Click(); check("listed", #Listed(), 2); check("no count now", Row_():find("+", 1, true), nil)
    check("taller", SimpleSessionTrackerFrame:GetHeight() > h, true)
    for _ = 1, 40 do -- through whole loops: soonest first
        Advance(17); local last = -1
        for i, fr in ipairs(spend.shipRows) do
            if fr:IsShown() then
                local _, left, _, here = spend.ShipAt(fr.at); left = here and 0 or left
                check("order", left >= last, true); last = left
                W.Script(fr, "OnEnter"); W.Script(fr, "OnLeave")
            end
        end
    end
    Reload(); At(6548, 942, 1); Advance(3); check("remembered", #Listed(), 2)
    W.Script(spend.shipRows[1], "OnMouseUp", "LeftButton"); Advance(1); check("a click on a line hides them", #Listed(), 0)
    check("as tall as before", SimpleSessionTrackerFrame:GetHeight(), h)
    Click(); At(6548, 942 + 300, 1); Advance(2); check("too far", Row_(), nil); check("lines gone too", #Listed(), 0)
end)
test("nearby boats: a dock on its own, a drag, a right click", function()
    Start(-1005, -3841, 1); check("alone", Row_():find("+", 1, true), nil)
    Click(); check("nothing to open", db.shipsOpen, false)
    At(6548, 942, 1); Advance(2)
    W.Script(spend.flightRow, "OnMouseDown", "LeftButton"); W.Script(spend.flightRow, "OnDragStart"); W.Script(spend.flightRow, "OnDragStop"); W.Script(spend.flightRow, "OnMouseUp", "LeftButton")
    check("a drag isn't a click", db.shipsOpen, false)
    W.Script(spend.flightRow, "OnMouseUp", "RightButton"); check("right", db.shipsOpen, false)
end)
test("nearby boats: walking between docks never flips back and forth", function()
    Start(6548, 942, 1)
    local flips, was = 0, spend.ship.cur.r.id
    for i = 0, 60 do -- to the next dock, two steps on and one back
        for _, k in ipairs({ i, i - 1 }) do
            local f = math.max(0, k) / 60
            At(6548 + (6594 - 6548) * f, 942 + (760 - 942) * f, 1); Advance(1)
            if spend.ship.cur.r.id ~= was then flips, was = flips + 1, spend.ship.cur.r.id end
        end
    end
    check("changed once", flips, 1); check("to the other", was, "ruttheran-auberdine")
end)
test("nearby boats: open, with a flight, a fight, no Time row, a small window, hidden values, on board", function()
    Start(6548, 942, 1); db.flightBar = true; Click(); check("open", #Listed(), 2)
    W.flying = true; Advance(3); check("flight", #Listed(), 0); W.flying = false; Advance(3); check("back", #Listed(), 2)
    db.rows.time = false; Advance(3); check("no Time row", #Listed(), 0); db.rows.time = true; Advance(3); check("Time row again", #Listed(), 2)
    db.collapsed = true; spend.Layout = nil; Slash("/sst hide"); Slash("/sst show"); Advance(2); db.collapsed = false; Advance(2)
    local real = UnitPosition
    UnitPosition = function() return W.Hide(6548), W.Hide(942), 0, W.Hide(1) end
    Advance(3); check("hidden", #Listed(), 0); UnitPosition = real; Advance(3)
    local r = Ship("stormwind-auberdine"); Until(r, r.stops[1], 60, 1); Sail(r.stops[1], 6); check("on board: only the trip", #Listed(), 0)
    check("the trip", Row_():find("arrives", 1, true) ~= nil, true)
end)
test("nearby boats: a campfire, sleeping bag or crafting doesn't hide the boat", function()
    Start(6548, 942, 1)
    local camp, craft
    local campCur, craftNow, craftText = spend.CampCur, spend.CraftNow, spend.CraftText
    spend.CampCur = function() return camp end
    spend.CraftNow = function() return craft end
    spend.CraftText = function() return "Crafting", "0:10", 0.5 end
    local boat = Row_(); check("+2", boat:find("+2", 1, true) ~= nil, true); check("one bar", #Listed(), 0)
    local function Set(fire, make) camp, craft = fire and { fire = true, start = GetTime(), len = 60 } or nil, make and {} or nil; Advance(2) end
    for _, w in ipairs({ { "By the campfire", true }, { "Crafting", false, true } }) do
        Set(w[2], w[3])
        check(w[1], Row_():find(w[1], 1, true), 1); check("the boat under it", #Listed(), 1)
        check("with +2", Listed()[1]:find("^Boat[^:]*%+2:") ~= nil, true)
        W.Script(spend.shipRows[1], "OnEnter"); check("its tooltip", Plain(table.concat(GameTooltip._lines, "\n")):find("Boat to", 1, true) ~= nil, true)
        Click(); check("a click on the timer does nothing", db.shipsOpen, false)
        local function Line() W.Script(spend.shipRows[1], "OnMouseDown", "LeftButton"); W.Script(spend.shipRows[1], "OnMouseUp", "LeftButton"); Advance(1) end
        Line(); check("opened: boat and two more", #Listed(), 3); check("no +2", Listed()[1]:find("+2", 1, true), nil)
        Set(); check("timer done: back to the bar", Row_():find("^Boat") ~= nil, true); check("two more", #Listed(), 2)
        Set(w[2], w[3]); check("again", #Listed(), 3); Line(); check("closed", #Listed(), 1)
        W.flying = true; Advance(3); check("not on a flight", #Listed(), 0); W.flying = false; Advance(3)
        db.shipTimer = false; Advance(2); check("boats off", #Listed(), 0); db.shipTimer = true; Advance(2)
        Set(); check("all as before", #Listed(), 0); check("the bar", Row_():find("+2", 1, true) ~= nil, true)
    end
    spend.CampCur, spend.CraftNow, spend.CraftText = campCur, craftNow, craftText
    W.afk = true; Fire("PLAYER_FLAGS_CHANGED", "player"); Advance(2); check("AFK", Row_():find("AFK", 1, true), 1); check("boat under it", #Listed(), 1)
    W.afk = false; Fire("PLAYER_FLAGS_CHANGED", "player"); Advance(2); check("back", Row_():find("^Boat") ~= nil, true)
end)
test("nearby boats: a ride is only timed from the dock itself", function()
    Start(6548 + 120, 942, 1) -- in sight, not on the pier
    local r = Ship("stormwind-auberdine"); Until(r, r.stops[1], 60, 4)
    Leave({ x = 6548 + 120, y = 942, map = 1 }, 8)
    check("nothing timed", acct.ships, nil); check("not on board", spend.ship.ride, nil)
end)
test("nearby zeppelins: two at each tower, the same way", function()
    for _, t in ipairs({ { 1318 + 150, -4658, 1 }, { 2062, 293 + 150, 0 }, { -12464 - 150, 231, 0 } }) do
        Start(t[1], t[2], t[3])
        check("one more", Row_():find("Zeppelin", 1, true) == 1 and Row_():find("+1", 1, true) ~= nil, true)
        Click(); check("listed", #Listed(), 1); check("a zeppelin", Listed()[1]:find("Zeppelin", 1, true), 1); Click(); check("hidden", #Listed(), 0)
        local cur = spend.ship.cur; Until(cur.r, cur.stop, 20); Advance(1); check("leaves", Row_():find("Zeppelin leaves +1:", 1, true), 1)
    end
end)
test("boats: walking along the deck as it leaves never sets a wrong time", function()
    Start(-3905, -586, 0)
    local r = Ship("menethil-theramore"); local st = r.stops[1]
    local function Walk(from, to, dir) -- walks from second `from` to `to` after it leaves (off: 0)
        acct.ships, spend.ship.ride = nil, nil
        At(st.x, st.y, 0); Advance(5); Until(r, st, 60)
        local t0, w = W.t, 0
        while W.t - t0 < 14 do
            local t = W.t + 0.5 - t0
            if t > from and t <= to then w = w + 3.5 * dir end
            At(st.x + t * t / 2 + w, st.y, 0); Advance(0.5)
        end
        local c = acct.ships and acct.ships[r.id]
        near("off by nothing, " .. from .. " to " .. to, c and c.err or 0, 0, 1.6)
        return c
    end
    Walk(0, 5, 1); Walk(1, 6, 1); Walk(-1, 4, 1); Walk(7, 12, -1); Walk(3, 8, -1)
    check("stood still again: timed", Walk(0, 3, 1) ~= nil, true)
    check("stood still all the time: timed", Walk(0, 0, 1) ~= nil, true)
end)
test("nearby boats: crafting one at a time doesn't make the boat jump between two places", function()
    Start(6548, 942, 1)
    local cast
    local real = UnitCastingInfo
    UnitCastingInfo = function() if cast and GetTime() < cast + 2 then return "Linen Bandage", nil, nil, cast * 1000, (cast + 2) * 1000 end end
    for i = 1, 3 do
        spend.CraftQueue("Linen Bandage", 1); cast = GetTime(); Advance(2)
        check("crafting " .. i, Row_():find("Crafting", 1, true), 1); check("the boat under it " .. i, #Listed(), 1)
        spend.CraftQueueDone("Linen Bandage"); Advance(1)
        check("still there " .. i, Row_():find("Crafting", 1, true), 1); check("finished " .. i, Plain(spend.flightRow.value:GetText()), "0:00")
        spend.CraftQueue("Linen Bandage", 1); Advance(0.5); check("asked for the next " .. i, #Listed(), 1)
    end
    Advance(3); check("done: the boat's own bar", Row_():find("^Boat") ~= nil, true); check("no line", #Listed(), 0)
    spend.CraftQueue("Linen Bandage", 1); Advance(1); check("no mats: never shown", Row_():find("^Boat") ~= nil, true)
    UnitCastingInfo = real
end)
