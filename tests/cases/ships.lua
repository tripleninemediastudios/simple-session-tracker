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
    check("in the window", Row_(), "Boat: Theramore Isle")
    W.Script(spend.flightRow, "OnEnter"); W.Script(spend.flightRow, "OnLeave")
    Until(r, st, 20); Advance(1); check("it's here: nothing", spend.ShipAway(), nil); check("no row", Row_(), nil)
    Advance(60); check("gone again", Row_(), "Boat: Theramore Isle")
    At(-3400, -586, 0); Advance(2); check("away from the dock", Row_(), nil)
    At(-3905, -586, 1); Advance(2); check("the same spot on another continent", Row_(), nil)
end)

test("boats: the other pier, a three-stop boat, two zeppelins at one tower", function()
    Start(-3709, -575, 0)
    local r = Ship("menethil-auberdine"); Until(r, r.stops[1], 100)
    check("both stops", Row_(), "Boat: Southshore, Auberdine")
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
    check("translated", Row_(), "Boat: Insel Theramore")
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
    Until(r, r.stops[1], 10); Advance(1); check("hidden while it's here", b:IsShown(), false)
    Advance(60); check("back", b:IsShown(), true)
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
