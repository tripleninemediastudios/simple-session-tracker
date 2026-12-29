-- the settings window: every box and slider changes its setting, and it lasts through a /reload
local test = T.test

local function Open() Slash("/sst"); return SimpleSessionTrackerOptions end
local function Boxes(win)
    local list = {}
    for _, f in ipairs(W.frames) do if f._kind == "CheckButton" and f._parent == win then list[#list + 1] = f end end
    return list
end
local function Sliders(win)
    local list = {}
    for _, f in ipairs(W.frames) do if f._kind == "Slider" and f._parent == win then list[#list + 1] = f end end
    return list
end
-- everything a setting could change, as text (the parts that move on their own left out)
local SKIP = { session = true, days = true, lastSeen = true, goldLog = true, chars = true, life = true, pos = true, lvlTime = true, weekShown = true,
    zoneOpen = true, visits = true, levelNow = true }
local function Settings()
    local out = {}
    local function Walk(t, path)
        for k, v in pairs(t) do
            if not SKIP[k] then
                if type(v) == "table" then Walk(v, path .. tostring(k) .. ".") else out[path .. tostring(k)] = v end
            end
        end
    end
    Walk(db, ""); Walk({ lifetime = acct.lifetime }, "account.")
    return out
end
local function Changed(a, b)
    local n = 0
    for k, v in pairs(a) do if b[k] ~= v then n = n + 1 end end
    for k in pairs(b) do if a[k] == nil then n = n + 1 end end
    return n
end

test("every box: off and on, and it shows what's saved", function()
    Login()
    local win = Open()
    local boxes = Boxes(win)
    check("boxes found", #boxes > 35, true)
    for i, box in ipairs(boxes) do
        local name = box.label:GetText()
        if not name:find("^Prices:") then -- those two are one choice, below
            local was, before = box:GetChecked(), Settings()
            box:Click(); Advance(1)
            check(name .. ": changes a setting", Changed(before, Settings()) > 0, true)
            win:Hide(); win:Show()
            check(name .. ": shows it", box:GetChecked(), not was)
            box:Click(); Advance(1); win:Hide(); win:Show()
            check(name .. ": back", box:GetChecked(), was)
        end
        W.Script(box, "OnEnter"); W.Script(box, "OnLeave")
    end
end)

test("every box lasts through a /reload", function()
    Login()
    local saved = {}
    for _, box in ipairs(Boxes(Open())) do
        local name = box.label:GetText()
        if not name:find("^Prices:") then box:Click(); saved[#saved + 1] = { name, box:GetChecked() } end
    end
    Reload()
    local now, i = {}, 0
    for _, box in ipairs(Boxes(Open())) do
        local name = box.label:GetText()
        if not name:find("^Prices:") then i = i + 1; now[i] = { name, box:GetChecked() } end
    end
    for n, e in ipairs(saved) do check(e[1], now[n] and now[n][2], e[2]) end
end)

test("rows show and hide", function()
    Login(); Open()
    for _, row in ipairs({ { "Net gold", "net" }, { "Quests", "quests" }, { "Zones", "zones" }, { "Combat", "combat" }, { "XP", "xp" } }) do
        local box, key = Button(SimpleSessionTrackerOptions, row[1]), row[2]
        local was = Row(key):IsShown()
        box:Click(); check(row[1], Row(key):IsShown(), not was); box:Click(); check(row[1] .. " back", Row(key):IsShown(), was)
    end
end)

test("the XP row hides at max level unless you ask for it", function()
    W.level = 60; Login()
    check("hidden", Row("xp"):IsShown(), false)
    Open(); local box = Button(SimpleSessionTrackerOptions, "XP")
    check("box is off", box:GetChecked(), false)
    box:Click(); check("shown", Row("xp"):IsShown(), true)
    Slash("/sst defaults"); check("defaults hide it again", Row("xp"):IsShown(), false)
end)

test("every slider: both ends and back", function()
    Login()
    local win = Open()
    local list = Sliders(win)
    check("sliders found", #list >= 5, true)
    for i, sl in ipairs(list) do
        local lo, hi = sl:GetMinMaxValues()
        local before = Settings()
        sl:SetValue(lo); local low = Settings()
        sl:SetValue(hi); Advance(1); local high = Settings()
        check("slider " .. i .. " saves", Changed(low, high) > 0, true)
        win:Hide(); win:Show(); near("slider " .. i .. " shows it", sl:GetValue(), hi, 0.001)
    end
    check("size", db.scale, 2); check("width", SimpleSessionTrackerFrame:GetWidth(), 500); check("lines", db.subRows, 30); check("opacity", db.alpha, 1)
end)

test("opening settings changes nothing", function()
    Login({ char = { defaultsVersion = 5, scale = 1.33, alpha = 0.42, goals = { gold = 12, xp = 34567, xpAuto = false, xpPace = 1 } } })
    local before = Settings()
    local win = Open(); Advance(5); win:Hide(); win:Show(); win:Hide()
    local after = Settings()
    for k, v in pairs(after) do if before[k] ~= v then check(k, v, before[k]) end end
    check("changed", Changed(before, after), 0)
end)

test("the gold goal box", function()
    Login(); Open()
    local function Type(box, text) box:SetFocus(); box:SetText(text); W.Script(box, "OnEnterPressed") end
    local goal
    for _, f in ipairs(W.frames) do
        if f._kind == "EditBox" and f._parent == SimpleSessionTrackerOptions and not goal then
            local was = f:GetText()
            Type(f, "25")
            if db.goals.gold == 25 then goal = f else Type(f, was) end
        end
    end
    if not check("found", goal ~= nil, true) then return end
    goal:SetFocus(); goal:SetText(""); goal:ClearFocus(); check("emptied", db.goals.gold, 0)
end)

test("which price comes first is one choice", function()
    TSM_API = { GetCustomPriceValue = function() return 500 end }
    Auctionator = { API = { v1 = { GetAuctionPriceByItemID = function() return 900 end } } }
    W.items["Linen Cloth"] = { id = 2589, sell = 13 }
    Login()
    LootItem("Linen Cloth"); check("default", db.session.lootAH, 500); check("vendor value apart", db.session.loot, 13)
    db.ahSource = "auctionator"; LootItem("Linen Cloth"); check("other first", db.session.lootAH, 1400)
end)

test("restore defaults asks first and keeps your data", function()
    Login(); Kill("Young Wolf", 50); Open(); db.rows.net = false
    Button(SimpleSessionTrackerOptions, "Restore defaults"):Click(); check("not yet", db.rows.net, false)
    Accept("SIMPLESESSIONTRACKER_DEFAULTS"); check("restored", db.rows.net, true); check("data", db.session.xp, 50)
end)

test("copper shows under 1 gold, above it only when asked", function()
    Login()
    Fire("CHAT_MSG_MONEY", "You loot 34 Silver, 56 Copper"); Advance(1)
    check("under", RowText("value"):find("34s 56c", 1, true) ~= nil, true)
    Fire("CHAT_MSG_MONEY", "You loot 12 Gold"); Advance(1); check("over", RowText("value"):find("56c", 1, true), nil)
    db.showCopper = true; _SST.Render(); check("asked", RowText("value"):find("12g 34s 56c", 1, true) ~= nil, true)
end)

test("auction house undercut: 1 copper under a listing, unless it's off or yours", function()
    Login()
    local list = { SetSelectedEntry = function(self, row) self.row = row end, GetSelectedEntry = function(self) return self.row end }
    local price = { SetAmount = function(self, v) self.v = v end, GetAmount = function(self) return self.v end }
    local sell = CreateFrame("Frame"); sell.PriceInput, sell.SecondaryPriceInput = price, false
    AuctionHouseFrame = { CommoditiesSellFrame = sell, GetCommoditiesSellListFrames = function() return list end }
    Fire("AUCTION_HOUSE_SHOW")
    local function Pick(row) price.v = row.unitPrice; list:SetSelectedEntry(row); return price.v end
    check("theirs", Pick({ unitPrice = 500 }), 499); check("yours", Pick({ unitPrice = 500, containsOwnerItem = true, totalNumberOfOwners = 1 }), 500)
    check("shared", Pick({ unitPrice = 500, containsOwnerItem = true, totalNumberOfOwners = 2 }), 499); check("1 copper", Pick({ unitPrice = 1 }), 1)
    db.ahUndercut = false; check("off", Pick({ unitPrice = 500 }), 500)
end)

-- on a 768 px high screen
test("the settings window stays about as high as a small screen", function()
    Login(); Slash("/sst")
    check("at most 800 px, so it hardly shrinks", SimpleSessionTrackerOptions:GetHeight() <= 800, true)
end)

test("a bigger Size keeps an open graph on the screen", function()
    Login(); Slash("/sst days")
    SimpleSessionTrackerDaily:SetSize(1000, 600)
    Slash("/sst scale 2")
    local w = SimpleSessionTrackerDaily:GetWidth() * SimpleSessionTrackerDaily:GetScale()
    check("width", w <= 1366, true)
end)

test("the tooltip of a total with many skills fits the screen", function()
    Login(); Kill("Young Wolf", 50)
    for i = 1, 26 do Fire("CHAT_MSG_SKILL", "Your skill in Skill" .. i .. " has increased to 12.") end
    Advance(60); Slash("/sst reset"); Slash("/sst runs")
    local lines, more = 0, false
    for _, f in ipairs(W.frames) do
        if f._scripts.OnEnter and f:IsVisible() then
            GameTooltip:ClearLines(); W.Script(f, "OnEnter")
            local text = Plain(table.concat(GameTooltip._lines, "\n"))
            if text:find("Skill-ups", 1, true) then lines, more = #GameTooltip._lines, text:find("and 21 more", 1, true) ~= nil end
        end
    end
    check("found, and short", lines > 0 and lines < 40, true); check("says how many more", more, true)
end)

test("a price source this build doesn't know: TSM is ticked, and the choice is kept", function()
    Login({ char = { ahSource = "another", defaultsVersion = 5 } }); Slash("/sst")
    local on = {}
    for _, f in ipairs(W.frames) do
        if f._kind == "CheckButton" and (rawget(f, "key") == "tsm" or rawget(f, "key") == "auctionator") and f:GetChecked() then on[#on + 1] = f.key end
    end
    check("ticked", table.concat(on, ","), "tsm"); check("kept", db.ahSource, "another")
end)
