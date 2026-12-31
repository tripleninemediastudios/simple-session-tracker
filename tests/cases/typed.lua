-- what the player types and reads: commands typed a little off, new settings, and a long evening with everything on
local test = T.test
local function Tip(key) W.Script(Row(key), "OnEnter"); return Plain(table.concat(GameTooltip._lines, "\n")) end
local function Listed(text)
    for _, b in ipairs(SimpleSessionTrackerRuns.items) do if b:IsShown() and Plain(b.l:GetText() or ""):find(text, 1, true) then return true end end
    return false
end
local function Raw(text) W.Run(SlashCmdList.SIMPLESESSIONTRACKER, text, {}) end -- as the game hands it over, spaces and all

test("farm goal: typed in lower case before you ever looted the item", function()
    Login()
    Slash("/sst farm 3 thorium ore")
    W.items["Thorium Ore"] = { id = 10620, sell = 250 }
    LootItem("Thorium Ore", 2); Advance(1); ClearChat()
    Slash("/sst farm"); check("counted", Said("2/3"), true)
    LootItem("Thorium Ore"); check("reached", Said("farm goal reached: 3 Thorium Ore"), true)
end)

test("farm goal: 40x works like 40", function()
    Login(); Slash("/sst farm 40x Thorium Ore"); local g = (db.farmGoals or {})[1]
    check("how many", g and g.n, 40); check("of what", g and g.item, "Thorium Ore")
end)

test("farm goal: two spaces after /sst", function()
    Login(); W.items["Thorium Ore"] = { id = 10620, sell = 250 }
    Raw(" farm 40 Thorium Ore")
    check("set", #(db.farmGoals or {}), 1)
end)

test("farm goal: clearing one that isn't there says so", function()
    Login(); W.items["Thorium Ore"] = { id = 10620, sell = 250 }
    Slash("/sst farm 40 Thorium Ore"); ClearChat()
    Slash("/sst farm off Copper Ore")
    check("not claimed", Said("farm goal cleared: Copper Ore"), false); check("kept", #db.farmGoals, 1)
    Slash("/sst farm off thorium ore"); check("cleared", #db.farmGoals, 0)
end)

test("/sst alts after a search shows the line it talks about", function()
    Login(); Slash("/sst find nothing like this"); Slash("/sst alts")
    check("there", Listed("Your characters"), true)
end)

test("bad input to the new commands changes nothing", function()
    Login()
    for _, t in ipairs({ "0 Ore", "-5 Ore", "40", "Ore", "1e9 Ore", "99999999999 Ore", "off nothing", "|", "%" }) do Slash("/sst farm " .. t) end
    check("no goals", #db.farmGoals, 0)
    for _, t in ipairs({ "reach", "reach lots", "reach nan", "reach 99999999", "reach inf" }) do
        ClearChat(); Slash("/sst goal " .. t); check(t, db.goals.reach or 0, 0); check("usage " .. t, Said("/sst goal reach 100"), true)
    end
    for _, t in ipairs({ "find %", "find [", "find |", "find |Hitem:", "limits 5", "alts x" }) do Slash("/sst " .. t); Advance(1) end
end)

test("a 1.8.0 save gets the new settings at the defaults the change log names", function()
    Login({ char = { defaultsVersion = 5, rows = { time = true, xp = true, net = true }, goals = { gold = 5, xp = 0, xpAuto = true, xpPace = 1 }, ahSource = "auctionator" } })
    local want = { recordZones = true, showLimits = true, shipsOpen = false, ahSource = "auctionator" }
    for k, v in pairs(want) do check(k, db[k], v) end
    for k, v in pairs(want) do if type(v) == "boolean" then db[k] = not v end end
    Reload(); check("switch kept", db.showLimits, false)
    Slash("/sst defaults"); want.ahSource = "tsm"
    for k, v in pairs(want) do check(k .. " restored", db[k], v) end
end)

test("number boxes: odd input never sticks", function()
    Login(); Slash("/sst")
    for _, f in ipairs(W.frames) do
        if f._kind == "EditBox" and f._parent == SimpleSessionTrackerOptions then
            for _, t in ipairs({ "-5", "abc", "1e400", "nan", "", "99999999999", "7" }) do f:SetFocus(); f:SetText(t); W.Script(f, "OnEnterPressed"); Advance(1) end
        end
    end
    check("reach", db.goals.reach, 7); check("gold", db.goals.gold, 7)
end)

test("a long evening with everything on", function()
    C_UnitAuras = { GetBuffDataByIndex = function() end }
    local names = { party1 = "Bob" }
    local exists, name = UnitExists, UnitName
    UnitExists = function(u) return names[u] ~= nil or exists(u) end
    UnitName = function(u) return names[u] or name(u) end
    C_ChatInfo = { RegisterAddonMessagePrefix = function() return 0 end, SendAddonMessage = function() return 0 end }
    W.items["Linen Cloth"] = { id = 2589, sell = 13 }; W.items["Fancy Sword"] = { id = 9001, sell = 100, stack = 1 }
    W.auctions = { [9001] = { name = "Fancy Sword", buyout = 50000 } }
    W.level, W.xp, W.xpMax, W.rested = 23, 0, 5000, 1000
    TSM_API = { GetCustomPriceValue = function() return 500 end }
    local spot; UnitPosition = function() if spot then return unpack(spot) end end
    Login({ account = { lifetime = true } })
    for k in pairs(db.rows) do db.rows[k] = true end
    for _, k in ipairs({ "recordZones", "showLimits", "shipsOpen", "flightBar", "showCopper", "countAltMail", "afkPause" }) do db[k] = true end
    W.group = "party"; Fire("GROUP_ROSTER_UPDATE")
    Slash("/sst goal reach 200"); Slash("/sst farm 10 linen cloth"); Slash("/sst days"); Slash("/sst sources")
    local function Hover()
        for k in pairs(db.rows) do local r = Row(k); W.Script(r, "OnEnter"); W.Script(r, "OnLeave"); r:Click(); W.Script(r, "OnMouseUp", "LeftButton"); Advance(1) end
        spend.LimitTip(); spend.AltsTip();
        Slash("/sst runs"); for _, b in ipairs(SimpleSessionTrackerRuns.items) do if b:IsShown() then W.Script(b, "OnEnter") end end; Slash("/sst runs")
    end
    local xp, kills = 0, 0
    local function Fight(n) for _ = 1, n do Kill("Young Wolf", 50); LootItem("Linen Cloth", 2); Fire("CHAT_MSG_MONEY", "You loot 1 Silver"); SetMoney(100); xp, kills = xp + 50, kills + 1; Advance(20) end end
    Fight(20); W.quests[7] = "A Quest"; Fire("QUEST_TURNED_IN", 7, 300, 500); GainXP(300); SetMoney(500); xp = xp + 300; Advance(5); Hover()
    Zone("Westfall"); Fight(10); Hover()
    Zone("The Stockade", { kind = "party", id = 34 }); Fight(10); Hover(); Slash("/sst endrun"); Advance(5)
    check("nothing posted", #W.chat, 0)
    Zone("Stormwind City"); W.resting = true
    C_AuctionHouse.PlaceBid(9001, 50000); Advance(0.3); SetMoney(-50000); Advance(6); Hover()
    W.inbox = { { sender = "Auction House", subject = "Auction successful: Fancy Sword", money = 76000, invoice = "Fancy Sword", cut = 4000 } }
    Fire("MAIL_SHOW"); Fire("MAIL_INBOX_UPDATE"); Advance(0.3); TakeInboxMoney(1); Advance(0.2); SetMoney(76000)
    W.inbox = {}; Fire("MAIL_INBOX_UPDATE"); Advance(3); Fire("MAIL_CLOSED"); Advance(3)
    check("the auction row", Tip("ah"):find("Sold", 1, true) ~= nil, true)
    W.resting = false; W.flying = true; Advance(120); W.flying = false
    Zone("Menethil Harbor"); spot = { -3875, -586, 0, 0 }; Fight(5); check("the boat bar", spend.ShipAway() ~= nil, true); Hover(); spot = nil
    W.level, W.xp, W.xpMax = 24, 0, 6000; Fire("PLAYER_LEVEL_UP", 24); Fire("PLAYER_XP_UPDATE"); Advance(2)
    xp = db.session.xp; Fight(5); Hover()
    local ses = db.session
    check("session kills", ses.kills, kills); check("lifetime kills", db.life.kills, kills); check("account kills", acct.life.kills, kills)
    check("day XP", db.days[date("%Y-%m-%d")].xp, ses.xp); check("lifetime XP", db.life.xp, ses.xp)
    local lx, lk, lt = db.levelLog[1].xp + db.levelNow.xp, db.levelLog[1].kills + db.levelNow.kills, db.levelLog[1].elapsed + db.levelNow.elapsed
    check("levels XP", lx, ses.xp); check("levels kills", lk, kills); near("levels time", lt, ses.elapsed, 2)
    Relog(3600); local vk, vx, vc = 0, 0, 0
    for _, l in ipairs({ db.visits, db.history }) do for _, v in ipairs(l) do vk, vx, vc = vk + v.kills, vx + v.xp, vc + v.coin end end
    check("visits and runs kills", vk, kills); check("visits and runs XP", vx, db.session.xp); check("visits and runs gold", vc, db.session.coin)
    local all = acct.chars[spend.MyKey()]; check("your gold", all.gold, W.money)
    Hover(); Reload(); Hover()
    C_UnitAuras, C_ChatInfo, TSM_API = nil, nil, nil
end)

test("goals and farm goals: 100g, 1,000 and off", function()
    Login()
    for _, c in ipairs({ { "100g", 100 }, { "1,000", 1000 }, { "2,500g", 2500 }, { "5k", 5000 }, { "off", 0 }, { "0", 0 } }) do
        Slash("/sst goal reach 7"); Slash("/sst goal reach " .. c[1]); check("reach " .. c[1], db.goals.reach, c[2])
    end
    Slash("/sst goal gold 10g"); check("10g per hour", db.goals.gold, 10)
    Slash("/sst goal xp 60,000"); check("XP", db.goals.xp, 60000); Slash("/sst goal xp off"); check("XP off", db.goals.xp, 0)
    Slash("/sst goal reach 7"); for _, bad in ipairs({ "g", "abc", "1e9", "" }) do Slash("/sst goal reach " .. bad); check("not a number: " .. bad, db.goals.reach, 7) end
    Slash("/sst farm 1,000 Linen Cloth"); check("farm", (db.farmGoals or {})[1] and db.farmGoals[1].n, 1000)
end)
