-- history search, the list under the title and the copy-as-text window
local test = T.test

local function Lines()
    local out = {}
    for _, b in ipairs(SimpleSessionTrackerRuns.items) do if b:IsShown() then out[#out + 1] = Plain(b.l:GetText()) end end
    return out
end
local function Line(text)
    for _, b in ipairs(SimpleSessionTrackerRuns.items) do
        if b:IsShown() and Plain(b.l:GetText()):find(text, 1, true) then return b end
    end
end
local function Find(text) Slash("/sst find " .. text); return Lines()[1] end
local function Box()
    for _, c in ipairs(SimpleSessionTrackerRuns._children) do if c._kind == "EditBox" then return c end end
end
local function At(y, m, d) return time({ year = y, month = m, day = d, hour = 12 }) end
local function Visit(name, at, items)
    local e = {}
    for k, v in pairs(db.session) do if type(v) == "number" then e[k] = 0 elseif type(v) == "table" then e[k] = {} end end
    e.src = { kills = {}, xp = {}, coin = {}, loot = {} }
    e.name, e.visit, e.started, e.ended, e.elapsed, e.itemN, e.zones = name, true, at, at + 600, 600, items or {}, { [name] = 600 }
    return e
end

test("search: a date typed as month/day is that day only", function()
    Login()
    db.visits = { Visit("Westfall", At(2026, 11, 25)), Visit("Duskwood", At(2026, 1, 2)), Visit("Wetlands", At(2026, 12, 2)), Visit("Badlands", At(2026, 12, 20)) }
    check("1/2", Find("1/2"), "Found 1"); check("the right one", Line("Duskwood") ~= nil, true)
    check("12/2", Find("12/2"), "Found 1"); check("not the 20th", Line("Badlands"), nil)
    check("12/02", Find("12/02"), "Found 1"); check("12/02/2026", Find("12/02/2026"), "Found 1")
    check("2026-12", Find("2026-12"), "Found 2"); check("dec 2", Find("dec 2"), "Found 1"); check("month still typing", Find("12/"), "Found 2")
end)

test("search: a date with a comma", function()
    Login()
    db.visits = { Visit("Westfall", At(2026, 12, 28)), Visit("Duskwood", At(2026, 12, 2)) }
    check("Dec 28, 2026", Find("Dec 28, 2026"), "Found 1"); check("still typing", Find("westfall,"), "Found 1")
end)

test("search: odd text", function()
    Login()
    db.visits = { Visit("Zul'Gurub (50%)", At(2026, 3, 4), { ["Slot [Bag] a-b"] = 1 }), Visit("Forêt d'Élwynn", At(2026, 3, 5)), Visit("Чёрная гора", At(2026, 3, 6)) }
    for _, t in ipairs({ "%)", "(50", "[bag", "a-b", "50%", "FORÊT", "élwynn", "ЧЁРНАЯ", "|cff0070dd|Hitem:1:0|h[Slot [Bag] a-b]|h|r" }) do
        check(t, Find(t), "Found 1")
    end
    for _, t in ipairs({ "%", "[", "(", "-", "^", "$", ".", "%f", "%b", "|", "||", "|H", "\\", string.rep("x", 5000), string.rep("a ", 3000), "\195", "\255" }) do Find(t) end
    check("nothing", Find("^.*$"), "Nothing found")
    check("no saved errors", #(db.errors or {}), 0)
end)

test("search: empty, broken and very large histories", function()
    Login()
    check("empty", Find("x"), "No history to search yet")
    db.visits = { {}, { name = 5, started = "x", ended = -1, src = 3, itemN = 2, zones = "z", bosses = 1 }, { started = 1e300 }, { name = "Westfall" } }
    check("broken", Find("westfall"), "Found 1")
    db.history, db.visits = {}, {}
    for i = 1, 1000 do db.history[i] = Visit("Run " .. i, At(2026, 1, 1) + i * 3600, { ["Linen Cloth"] = i }) end
    for i = 1, 500 do db.visits[i] = Visit("Zone " .. i, At(2026, 1, 1) + i * 3600) end
    check("large", Find("linen"), "Found 1000"); check("ten at a time", #Lines(), 13)
    for _ = 1, 99 do W.Script(Line("Older runs"), "OnClick") end
    check("the last page", Line("Run 1000") ~= nil and Line("Older runs") == nil, true)
    W.Script(Line("Run 1000"), "OnClick"); check("opened", db.view, "h:1000")
end)

test("search: the keyboard goes back to the game", function()
    Login()
    db.visits = { Visit("Westfall", At(2026, 3, 4)) }
    Slash("/sst find"); local box = Box()
    box:SetFocus(); check("typing", box:HasFocus(), true)
    Fire("PLAYER_REGEN_DISABLED"); check("a fight starts", box:HasFocus(), false)
    W.combat = true; box:SetFocus(); check("in a fight", box:HasFocus(), false); W.combat = false
    box:SetFocus(); Fire("GLOBAL_MOUSE_DOWN"); check("a click elsewhere", box:HasFocus(), false)
    box:SetFocus(); box:SetText("westfall"); check("filtered", Lines()[1], "Found 1")
    W.Script(box, "OnEscapePressed"); check("Escape", box:HasFocus(), false); check("normal list", Line("Current session") ~= nil, true)
    box:SetFocus(); Slash("/sst hide"); check("hidden", box:HasFocus(), false)
    Slash("/sst find westfall"); check("again", Lines()[1], "Found 1"); check("the command leaves the keyboard alone", Box():HasFocus(), false)
end)

test("the list opens the entry that was clicked, also when one was saved meanwhile", function()
    Login()
    db.visits = { Visit("Westfall", At(2026, 3, 4)), Visit("Duskwood", At(2026, 3, 3)) }
    Slash("/sst runs"); local line = Line("Westfall")
    table.insert(db.visits, 1, Visit("Wetlands", At(2026, 3, 5)))
    W.Script(line, "OnClick"); check("the clicked one", db.view, "v:2")
end)

test("copy as text: a fight gets the keyboard back", function()
    Login()
    Slash("/sst export"); local e = spend.exportFrame.edit
    check("selected to copy", e:HasFocus(), true)
    Fire("PLAYER_REGEN_DISABLED"); check("a fight starts", e:HasFocus(), false); check("still open", spend.exportFrame:IsShown(), true)
    W.combat = true
    Slash("/sst export"); check("opened in a fight", e:HasFocus(), false)
    W.Script(spend.exportFrame, "OnMouseDown"); check("clicked in a fight", e:HasFocus(), false)
    W.combat = false
    W.Script(spend.exportFrame, "OnMouseDown"); check("after it", e:HasFocus(), true)
    W.Script(e, "OnEscapePressed"); check("Escape", spend.exportFrame:IsShown(), false)
    Slash("/sst runs"); W.Script(Line("Copy as text"), "OnClick"); check("from the list", spend.exportFrame:IsShown() and not SimpleSessionTrackerRuns:IsShown(), true)
end)

test("copy as text: every kind of entry", function()
    Login()
    db.visits = { Visit("Westfall", At(2026, 3, 4)) }
    db.history = { Visit("Deadmines", At(2026, 3, 4)) }; db.history[1].id, db.history[1].visit = 36, nil
    db.sessions = { Visit("x", At(2026, 3, 4)) }
    for _, name in ipairs({ "Current session", "Westfall", "Deadmines", "Session Mar 04" }) do
        Slash("/sst runs"); W.Script(Line(name), "OnClick"); Slash("/sst export")
        check(name, spend.exportFrame.edit:GetText() == spend.ExportText() and #spend.ExportText() > 20, true)
        check(name .. " has no color codes", spend.ExportText():find("|", 1, true), nil)
    end
end)
test("copy as text: closing it gives the keyboard back", function()
    Login(); Slash("/sst export")
    local f = SimpleSessionTrackerExport
    check("typing", f.edit:HasFocus(), true); f.edit:GetScript("OnEscapePressed")(f.edit)
    check("closed", f:IsShown(), false); check("let go", f.edit:HasFocus(), false)
end)
test("bug report window: a fight gets the keyboard back", function()
    Login(); Slash("/sst bug")
    local win = SimpleSessionTrackerReportBug
    check("open", win and win:IsShown(), true); check("typing", win.url:HasFocus(), true)
    W.combat = true; Fire("PLAYER_REGEN_DISABLED"); check("let go", win.url:HasFocus(), false)
    win.url:SetFocus(); check("not in a fight", win.url:HasFocus(), false)
    W.combat = false
end)

test("search: a full date without leading zeros", function()
    Login()
    db.visits = { Visit("Westfall", At(2026, 11, 2)), Visit("Duskwood", At(2026, 1, 2)), Visit("Wetlands", At(2025, 1, 2)) }
    check("1/2/2026", Find("1/2/2026"), "Found 1"); check("not 11/2", Line("Duskwood") ~= nil, true)
    check("11/2/2026", Find("11/2/2026"), "Found 1"); check("01/02/2026", Find("01/02/2026"), "Found 1")
    check("still typing", Find("1/2/"), "Found 2"); check("half a year", Find("1/2/20"), "Found 2")
end)

test("search: a number is found on its own, not inside a longer one", function()
    Login()
    db.visits = { Visit("Westfall", At(2026, 3, 4), { ["Token 121 of 12"] = 1 }), Visit("Duskwood", At(2026, 3, 5), { ["Token 121"] = 1, ["Mark 312"] = 1 }), Visit("Wetlands", At(2026, 11, 12)) }
    check("12", Find("12"), "Found 2"); check("not in 121 or 312", Line("Duskwood"), nil)
    check("three digits: any place", Find("121"), "Found 2"); check("1/2 isn't in 11/12", Find("1/12"), "Nothing found")
    check("a year being typed", Find("11/12/2"), "Found 1"); check("not from inside a month", Find("1/12/2"), "Nothing found")
end)

test("the opened XP list is kept while nothing changes, and stays right", function()
    Login()
    for i = 1, 80 do Kill("Boar " .. i, 100 + i) end
    GainXP(150); Advance(1) -- not from a kill
    db.expanded = "xp"; _SST.Render()
    local function Order()
        local last, n = math.huge, 0
        for _, f in ipairs(W.frames) do
            local e = rawget(f, "entry")
            if e and f:IsShown() then check("biggest first", e.v <= last, true); last = e.v; n = n + 1 end
        end
        return n
    end
    check("lines", Order() > 5, true)
    collectgarbage("collect"); collectgarbage("stop")
    local at = collectgarbage("count")
    for _ = 1, 50 do _SST.Render() end
    local each = (collectgarbage("count") - at) / 50
    collectgarbage("restart")
    check("little to clean up each second", each < 6, true)
    Kill("Boar 3", 5000); Advance(1)
    local top
    for _, f in ipairs(W.frames) do local e = rawget(f, "entry"); if e and f:IsShown() and not (top and top.v >= e.v) then top = e end end
    check("a new kill moves up", top.name, "Boar 3"); check("its total", top.v, 5103); Order()
end)
