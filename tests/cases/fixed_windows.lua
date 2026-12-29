-- window, tooltip, graph and command bugs that were fixed: each test failed before its fix
local test = T.test

-- what the tooltip says after hovering f
local function Tip(f)
    GameTooltip._lines, GameTooltip._text = {}, ""
    W.Script(f, "OnEnter")
    return Plain(tostring(GameTooltip._text) .. "\n" .. table.concat(GameTooltip._lines, "\n"))
end
local function Has(name, text, part)
    if not check(name .. " says " .. part, text:find(part, 1, true) ~= nil, true) then check(name .. " in full", text, part) end
end
-- the lines under the opened row
local function Line(name)
    for _, f in ipairs(W.frames) do
        local label = rawget(f, "entry") and f:IsVisible() and rawget(f, "label")
        if label and Plain(label:GetText()):find(name, 1, true) then return Plain(f.value:GetText()) end
    end
end
local function TitleButton(win, text)
    for _, f in ipairs(W.frames) do
        local label = f._kind == "Button" and rawget(f, "text")
        if type(label) == "table" and label:GetText() == text and f._parent._parent == win then return f end
    end
end

------------------------------------------------------------------------
-- tooltips
------------------------------------------------------------------------
test("hovering a row shows its details", function()
    W.level = 60
    Login()
    for k in pairs(db.rows) do db.rows[k] = true end
    local ses = db.session
    ses.inc["Vendor sales"], ses.exp.Repairs = 50000, 20000
    ses.quests, ses.questXP, ses.xp = 4, 2000, 8000
    ses.elapsed, ses.combat, ses.fights = 3600, 600, 1
    ses.rep.Stormwind = 75
    ses.hk, ses.nhk, ses.wins, ses.losses = 9, 2, 3, 1
    _SST.Render()
    for key, parts in pairs({
        net = { "Vendor sales = 5g 0s", "Repairs = 2g 0s" }, exp = { "Total = 2g 0s", "Repairs = 2g 0s" },
        quests = { "Turned in = 4", "XP per quest = 500" }, combat = { "In combat = 10m", "Average fight = 10m" },
        rep = { "Stormwind = +75" }, pvp = { "Honorable kills = 9", "Kills with no honor = 2", "3 / 1" },
    }) do
        local text = Tip(Row(key))
        for _, part in ipairs(parts) do Has(key, text, part) end
    end
    Has("one fight", RowText("combat"), "(1 fight)")
end)

test("the title bar buttons have tooltips", function()
    Login(); Slash("/sst sources")
    for text, says in pairs({ X = "Hide window", R = "Reset session", II = "Pause / resume" }) do Has(text, Tip(TitleButton(SimpleSessionTrackerFrame, text)), says) end
    for text, says in pairs({ X = "Hide sources", G = "Gold sources", XP = "XP sources" }) do Has("sources " .. text, Tip(TitleButton(SimpleSessionTrackerSources, text)), says) end
end)

test("the Time tooltip names a real command", function()
    Login()
    Zone("The Stockade", { kind = "party", id = 34 }); Kill("Test Inmate", 5); Advance(2)
    Has("dungeon", Tip(Row("time")), "/sst endrun")
end)

test("the Time tooltip doesn't call a battleground a dungeon run", function()
    Login(); Zone("Warsong Gulch", { kind = "pvp", id = 489 }); Advance(2)
    local text = Tip(Row("time"))
    Has("battleground", text, "battleground"); check("no dungeon", text:find("dungeon run", 1, true), nil)
end)

------------------------------------------------------------------------
-- shares
------------------------------------------------------------------------
test("shares in Loot (auction) are of the auction value", function()
    Login(); db.rows.lootah = true
    db.session.coin, db.session.loot, db.session.lootAH = 100, 100, 900
    db.expanded = "lootah"; _SST.Render()
    Has("looted gold", Line("Gold looted") or "", "10%")
end)

test("AFK's share of the time stays under 100%", function()
    Login()
    db.session.elapsed, db.session.afk, db.session.afkOff = 3600, 7200, 7200 -- 2 hours away on top of the hour that counted
    db.expanded = "time"; _SST.Render()
    Has("AFK", Line("AFK") or "", "67%")
end)

------------------------------------------------------------------------
-- the graph
------------------------------------------------------------------------
local function Graph(set)
    for k, v in pairs(set or {}) do db.graph[k] = v end
    if not SimpleSessionTrackerDaily then Slash("/sst days") else W.Script(SimpleSessionTrackerDaily, "OnSizeChanged") end
    return SimpleSessionTrackerDaily
end

test("the graph draws all characters, split, with Previous period on", function()
    local day = { elapsed = 7200, xp = 500, coin = 100, loot = 50, inc = {}, exp = {}, kills = 3 }
    Login({ account = { chars = { ["Ben-Smith"] = { name = "Ben", second = "Smith", class = "MAGE", days = { ["2026-12-16"] = day } } } } })
    Kill("Young Wolf", 70)
    local g = Graph({ char = "all", split = true, compare = "prev", metric = "xp", view = "history" })
    check("drawn", g.pool.label.n > 0, true) -- (an error the addon saved fails the test)
end)

test("the graph stays marked as open when the whole interface is hidden", function()
    Login(); Graph()
    UIParent:Hide(); check("hidden with the rest", db.graph.show, true); UIParent:Show()
    Slash("/sst days"); check("closed", db.graph.show, false)
end)

test("the graph's lists stay on the screen", function()
    Login(); check("kept on screen", Graph().pick:IsClampedToScreen(), true)
end)

test("a long running total of time has a readable scale", function()
    Login(); db.session.elapsed = 200 * 86400
    for _, d in pairs(db.days) do d.elapsed = 200 * 86400 end
    local g = Graph({ metric = "time", running = true, range = 14 })
    check("drawn", g.pool.label.n > 0, true); check("at most 12 numbers besides the days", g.pool.label.n <= 14 + 12, true)
end)

------------------------------------------------------------------------
-- the session list
------------------------------------------------------------------------
local function ManySessions()
    local char = { defaultsVersion = 5, session = {}, sessions = {}, history = {} }
    for i = 1, 40 do char.sessions[i], char.history[i] = { elapsed = 100, started = 1797000000 - i * 9000 }, { name = "Run " .. i, elapsed = 100, started = 1797000000 - i * 9000 } end
    Login({ char = char })
end

test("the session list fits the screen with a big window", function()
    ManySessions()
    Slash("/sst scale 2"); Slash("/sst runs")
    local list = SimpleSessionTrackerRuns
    check("open", list:IsVisible(), true); check("fits", list:GetHeight() * list:GetEffectiveScale() <= UIParent:GetHeight(), true)
end)

test("the first click on the title after dragging the window works", function()
    Login()
    local title
    for _, f in ipairs(W.frames) do if f._scripts.OnDoubleClick then title = f end end
    for _, script in ipairs({ "OnMouseDown", "OnDragStart", "OnDragStop", "OnMouseDown", "OnClick" }) do W.Script(title, script, "LeftButton") end -- a drag ends without a click
    Advance(1); check("list", SimpleSessionTrackerRuns ~= nil and SimpleSessionTrackerRuns:IsShown(), true)
end)

------------------------------------------------------------------------
-- commands and settings
------------------------------------------------------------------------
test("/sst report: a typo posts nothing, a space at the end is fine", function()
    Login(); W.group = "party"
    ClearChat(); Slash("/sst report gulid"); check("typo", #W.chat, 0); check("help", Said("/sst report [say/party/raid/guild]"), true)
    ClearChat(); SlashCmdList.SIMPLESESSIONTRACKER("report say "); check("space", W.chat[1] and W.chat[1].chan, "SAY")
end)

test("/sst report in a battleground goes to its own group", function()
    LE_PARTY_CATEGORY_INSTANCE = 2
    Login(); Zone("Warsong Gulch", { kind = "pvp", id = 489 }); W.group = "raid"
    ClearChat(); Slash("/sst report"); check("channel", W.chat[1] and W.chat[1].chan, "INSTANCE_CHAT")
end)

test("/sst report on a client that moved the chat function", function()
    Login()
    C_ChatInfo, SendChatMessage = { SendChatMessage = SendChatMessage }, nil
    ClearChat(); SlashCmdList.SIMPLESESSIONTRACKER("report say"); check("posted", W.chat[1] and W.chat[1].chan, "SAY")
end)

test("restore defaults puts the price source back", function()
    Login(); db.ahSource = "auctionator"; Slash("/sst defaults"); check("source", db.ahSource, "tsm")
end)

test("open settings follow the commands", function()
    Login(); Slash("/sst")
    local win = SimpleSessionTrackerOptions
    local function Box(label) return Button(win, label):GetChecked() end
    Slash("/sst minimap"); check("minimap", Box("Show minimap button"), false)
    Slash("/sst sources"); check("sources", Box("Show sources window"), true)
    TitleButton(SimpleSessionTrackerSources, "X"):Click(); check("sources closed with X", Box("Show sources window"), false)
    Slash("/sst scale 1.5")
    local shown = false
    for _, f in ipairs(W.frames) do
        if f._kind == "Slider" and f._parent == win and f:GetValue() == 1.5 then shown = true end
    end
    check("size", shown, true); check("still open", win:IsShown(), true)
end)

------------------------------------------------------------------------
-- keyboard, recording and layout
------------------------------------------------------------------------
test("the goal boxes give the keyboard back when a fight starts", function()
    Login(); Slash("/sst")
    local n = 0
    for _, f in ipairs(W.frames) do
        if f._kind == "EditBox" and f._parent == SimpleSessionTrackerOptions then
            n = n + 1
            f:SetFocus(); f:SetText("25")
            W.combat = true; Fire("PLAYER_REGEN_DISABLED"); check("let go", f:HasFocus(), false)
            f:SetFocus(); check("not in a fight", f:HasFocus(), false)
            W.combat = false; Fire("PLAYER_REGEN_ENABLED")
            f:SetFocus(); check("after it", f:HasFocus(), true); f:ClearFocus()
        end
    end
    check("boxes", n >= 2, true); check("what was typed is kept", db.goals.gold, 25); check("in both", db.goals.reach, 25)
end)

test("restore defaults inside a dungeon starts recording it", function()
    Login(); db.recordDungeons = false
    Zone("The Stockade", { kind = "party", id = 34 }); check("off: no run", db.run, nil)
    Slash("/sst defaults"); check("on: a run", db.run and db.run.name, "The Stockade")
    Kill("Test Inmate", 5); Advance(40); Slash("/sst defaults"); check("the open run stays", db.run and db.run.xp, 5); check("not saved early", #db.history, 0)
end)

test("the list stays right under the title while its length changes", function()
    ManySessions(); Slash("/sst scale 2"); Slash("/sst runs")
    local list = SimpleSessionTrackerRuns
    local small, at = list:GetScale(), nil
    list.SetPoint = function(_, _, _, _, _, y) at = y end
    Slash("/sst find nothing like this")
    check("bigger now", list:GetScale() > small, true)
    near("20 under the top", (at or 0) * list:GetScale(), -20, 0.01)
end)

test("the opacity slider reaches an open graph too", function()
    Login(); Slash("/sst days"); Slash("/sst")
    local got
    SimpleSessionTrackerDaily.bg.SetColorTexture = function(_, _, _, _, a) got = a end
    for _, f in ipairs(W.frames) do
        if f._kind == "Slider" and f._parent == SimpleSessionTrackerOptions and select(2, f:GetMinMaxValues()) == 1 then f:SetValue(0.9) end
    end
    near("opacity", got, 0.9, 0.001)
end)
