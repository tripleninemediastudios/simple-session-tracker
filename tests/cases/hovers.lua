-- hover texts, and small paths nothing else goes through
local test = T.test
local S = { kind = "party", id = 34 }
local function SetView(v) _SST.SetView(v) end
local BOSSES = { 2756, 2757, 2758, 2759, 2760 }

local function Text() return Plain(tostring(GameTooltip._text) .. "\n" .. table.concat(GameTooltip._lines, "\n")) end
local function Tip(fn, ...) GameTooltip:ClearLines(); GameTooltip._text = ""; fn(...); return Text() end
local function Hover(f) return Tip(W.Script, f, "OnEnter") end
local function has(name, text, want) if not text:find(want, 1, true) then check(name, text, want) else check(name, true, true) end end
local function Clear(way)
    Zone("The Stockade", S); Kill("Test Inmate", 100); Advance(way)
    for _, id in ipairs(BOSSES) do Fire("ENCOUNTER_END", id, "Boss " .. id, 1, 5, 1) end
    Advance(5); Zone("Stormwind City"); Advance(20)
end

test("hover: a run next to your other runs there, with the best clear", function()
    Login(); Clear(600); Clear(300)
    SetView("h:1"); local t = Hover(Row("time"))
    has("others", t, "Your other runs here: 1"); has("average", t, "Average time = 10m"); has("this run: twice the XP per hour", t, "+100%")
    has("list: best", Tip(spend.BestClearLine, db.history[1]), "5m"); has("list: this run", Tip(spend.BestClearLine, db.history[1]), "this run")
    check("list: not the slow one", Tip(spend.BestClearLine, db.history[2]):find("this run", 1, true), nil)
    db.bestRuns = nil; has("worked out again from the saved runs", Tip(spend.BestClearLine, db.history[1]), "5m")
end)

test("hover: an item shows its drop rate and farm goal", function()
    Login(); W.items["Linen Cloth"] = { id = 2589, sell = 13 }; Slash("/sst farm 5 Linen Cloth")
    for i = 1, 4 do
        Kill("Young Wolf", 20)
        if i < 3 then W.target = { name = "Young Wolf", dead = true }; Fire("LOOT_OPENED"); LootItem("Linen Cloth"); Fire("LOOT_CLOSED") end
        Advance(20)
    end
    local t = Tip(spend.SubTip, { entry = { item = "Linen Cloth" }, SetPoint = function() end, GetCenter = function() return 1 end }, db.session)
    has("rate", t, "1 per 2 kills"); has("goal", t, "2/5")
end)

test("the game's too many instances message is noted, until the next new copy", function()
    TRANSFER_ABORT_TOO_MANY_INSTANCES = "You have entered too many instances recently."
    Login(); Zone("The Stockade", S); Advance(5)
    Fire("UI_ERROR_MESSAGE", 5, "Something else"); Slash("/sst limits"); check("another message", Said("too many instances"), false)
    Fire("UI_ERROR_MESSAGE", 5, TRANSFER_ABORT_TOO_MANY_INSTANCES); Advance(120); ClearChat(); Slash("/sst limits")
    check("said", Said("2m ago, with 1 counted in the hour and 1 in the day") and true, true)
    has("hover", Tip(spend.LimitTip), "too many instances")
    Zone("Deadmines", { kind = "party", id = 36 }); check("then a new copy", Tip(spend.LimitTip):find("too many", 1, true), nil)
end)

test("search: by boss, by wing, and while the history is read ahead", function()
    Login(); Clear(100); Zone("Scarlet Monastery", { kind = "party", id = 189 }); Kill("Test Monk", 5); Advance(100)
    for _, id in ipairs({ 444, 2779 }) do Fire("ENCOUNTER_END", id, "Boss " .. id, 1, 5, 1) end
    Advance(5); Zone("Stormwind City"); Advance(20)
    Slash("/sst runs")
    local box
    for _, c in ipairs(SimpleSessionTrackerRuns._children) do if c._kind == "EditBox" then box = c end end
    W.Script(box, "OnEditFocusGained"); Advance(3)
    local function Found(q) Slash("/sst find " .. q); return Plain(SimpleSessionTrackerRuns.items[1].l:GetText()) end
    check("boss", Found("boss 2756"), "Found 1"); check("wing", Found("graveyard"), "Found 1"); check("neither", Found("cathedral"), "Nothing found")
end)

test("hover: the flight says where its time comes from, also after a /reload", function()
    for _, c in ipairs({ { "known", "takes about 3m 20s" }, { "old", "Timed before an update" }, { "like", "between the same places" },
        { "sum", "flights between its stops" }, { "rev", "the other way" }, { "x", "length on the flight map" } }) do
        if not db then Login() end
        has(c[1], spend.FlightTipText({ len = 200, [c[1]] = true }), c[2])
    end
    W.taxi = { { name = "Ironforge, Dun Morogh", type = "CURRENT" }, { name = "Stormwind, Elwynn", type = "REACHABLE" }, { name = "Lakeshire, Redridge", type = "REACHABLE", way = { 2, 3 } } }
    TakeTaxiNode(3); Advance(2); W.flying = true; Advance(60); Reload()
    local f = spend.flight.cur
    near("still counting", f and GetTime() - f.start or 0, 60, 3); check("still an estimate", f and f.sum, true)
    W.flying = false; Advance(2); check("half a flight isn't saved", db.myFlights, nil)
end)

test("hover: the Time row in a zone visit, a past one, a level and lifetime", function()
    Login({ account = { lifetime = true } }); Advance(3); SetView("zone"); has("waiting", Hover(Row("time")), "Waiting for the first kill, XP or looted gold")
    Kill("Young Wolf", 50); Advance(100); check("started", Hover(Row("time")):find("Waiting", 1, true), nil)
    Zone("Westfall"); Advance(400); SetView("v:1"); has("past", Hover(Row("time")), "A past visit to this zone")
    SetView("life"); has("lifetime", Hover(Row("time")), "All your playing time")
end)
