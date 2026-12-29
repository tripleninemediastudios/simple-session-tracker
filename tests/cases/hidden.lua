-- this client can hide any value from addons: nothing may error, and the count goes on once it can be read again
local test = T.test
local function Hide(v) return W.Hide(v) end
local function While(name, fn, body) -- the API function answers hidden values during body
    local real = _G[name]
    _G[name] = fn; body(); _G[name] = real
end

test("every event with its details hidden", function()
    Login()
    local before = db.session.xp
    for _, e in ipairs({ "CHAT_MSG_COMBAT_XP_GAIN", "CHAT_MSG_MONEY", "CHAT_MSG_LOOT", "CHAT_MSG_SKILL", "CHAT_MSG_COMBAT_FACTION_CHANGE", "CHAT_MSG_SYSTEM",
        "CHAT_MSG_COMBAT_HONOR_GAIN", "UNIT_AURA", "NAME_PLATE_UNIT_ADDED", "PLAYER_FLAGS_CHANGED" }) do Fire(e, Hide("text")) end
    Fire("QUEST_TURNED_IN", Hide(5), Hide(100), Hide(100)); Fire("UNIT_SPELLCAST_SUCCEEDED", "player", Hide("x"), Hide(921))
    Fire("PLAYER_LEVEL_UP", Hide(31)); Fire("TIME_PLAYED_MSG", Hide(1), Hide(2)); Fire("PVP_MATCH_COMPLETE", Hide(1))
    Fire("ENCOUNTER_END", Hide(2756), Hide("Boss"), 1, 5, 1); Fire("BOSS_KILL", Hide(2756), Hide("Boss"))
    Advance(2); check("nothing counted", db.session.xp, before); check("no quest", db.session.quests, 0)
end)

test("your gold", function()
    Login()
    While("GetMoney", function() return Hide(W.money) end, function() SetMoney(-100); Advance(1) end)
    SetMoney(-20); check("both counted once it shows", db.session.exp.Other, 120)
end)

test("your gold at login", function()
    local real = GetMoney
    GetMoney = function() return Hide(W.money) end
    Login(); GetMoney = real
    SetMoney(0); SetMoney(-20); check("counts from the first one it can read", db.session.exp.Other, 20)
end)

test("your XP", function()
    Login()
    While("UnitXP", function() return Hide(W.xp) end, function() GainXP(50); Advance(2) end)
    GainXP(5); check("both", db.session.xp, 55)
end)

-- the window drawn and every row hovered while one of these can't be read
for _, api in ipairs({ "UnitLevel", "UnitXP", "UnitXPMax", "GetXPExhaustion", "UnitHealth", "UnitHealthMax", "UnitPower", "UnitPowerMax" }) do
    local title, body = "every row, open and hovered, without " .. api, function()
        Login()
        for k in pairs(db.rows) do db.rows[k] = true end
        Kill("Young Wolf", 50); Advance(70)
        While(api, function() return Hide(5) end, function()
            Advance(2)
            for k in pairs(db.rows) do W.Script(Row(k), "OnEnter") end
        end)
    end
    test(title, body)
end

test("AFK, combat, dead, flying, mounted, resting", function()
    Login()
    local t = db.session.elapsed
    for _, name in ipairs({ "UnitIsAFK", "UnitAffectingCombat", "UnitIsDeadOrGhost", "UnitOnTaxi", "IsMounted", "IsResting" }) do
        While(name, function() return Hide(true) end, function() Fire("PLAYER_FLAGS_CHANGED", "player"); Advance(3) end)
    end
    near("the clock goes on", db.session.elapsed, t + 18, 0.01); check("not paused", db.session.paused, false)
end)

test("the zone", function()
    Login()
    While("GetRealZoneText", function() return Hide("Westfall") end, function() Advance(5); SetMoney(-5) end)
    check("counts as unknown", db.session.det.Other.Unknown, 5); near("time too", db.session.zones.Unknown.t, 5, 1)
end)

test("your target", function()
    Login()
    W.target = { name = "Test Thug", hostile = true, dead = true }
    for _, name in ipairs({ "UnitName", "UnitGUID", "UnitIsDead", "UnitExists", "UnitIsPlayer", "UnitCanAttack" }) do
        local real = _G[name]
        While(name, function(u, v) if u == "target" or v == "target" then return Hide("x") end return real(u, v) end, function()
            Fire("PLAYER_TARGET_CHANGED"); W.kbStat = W.kbStat + 1; Advance(6)
            Fire("LOOT_OPENED"); Fire("CHAT_MSG_MONEY", "You loot 5 Copper"); Fire("LOOT_CLOSED")
            Fire("UNIT_SPELLCAST_SUCCEEDED", "player", "x", 921); Advance(4)
        end)
    end
    check("coin", db.session.coin, 30)
end)

test("a mob in a dungeon", function()
    Login(); Zone("The Stockade", { kind = "party", id = 34 }); Kill("Test Inmate", 5); Advance(40)
    W.target = { name = "Test Inmate", hostile = true, guid = "Creature-0-10-34-111-1706-0000000001" }
    Fire("PLAYER_TARGET_CHANGED")
    While("UnitGUID", function() return Hide("Creature-0-10-34-222-1706-0000000001") end, function() Fire("PLAYER_TARGET_CHANGED") end)
    check("same run", #db.history, 0)
end)

test("the mailbox", function()
    Login()
    W.inbox = { { sender = "Cara Jones", subject = "hi", money = 500, items = { { name = "Test", n = 1 } } } }
    While("GetInboxHeaderInfo", function() return nil, nil, Hide("a"), Hide("b"), Hide(500), Hide(0), Hide(3), Hide(1) end, function()
        Fire("MAIL_SHOW"); Fire("MAIL_INBOX_UPDATE"); TakeInboxMoney(1); AutoLootMailItem(1); TakeInboxItem(1, 1); Advance(0.3)
        SetMoney(500); W.inbox = {}; Fire("MAIL_INBOX_UPDATE"); Advance(2); Fire("MAIL_CLOSED")
    end)
    check("still counted", db.session.inc["Other mail"], 500)
end)

test("vendor, trainer, quest and trade names", function()
    Login()
    Fire("MERCHANT_SHOW")
    While("GetMerchantItemInfo", function() return Hide("a"), 1, Hide(5), Hide(1) end, function() BuyMerchantItem(1, 1); SetMoney(-5) end)
    Fire("MERCHANT_CLOSED"); Fire("TRAINER_SHOW")
    While("GetTrainerServiceInfo", function() return Hide("a"), Hide("b") end, function() BuyTrainerService(1); SetMoney(-6) end)
    Fire("TRAINER_CLOSED")
    local real = UnitName
    While("UnitName", function(u) if u == "NPC" then return Hide("a") end return real(u) end, function() Fire("TRADE_SHOW"); SetMoney(-7); Fire("TRADE_CLOSED") end)
    check("vendor", db.session.exp["Vendor purchases"], 5); check("training", db.session.exp.Training, 6); check("trade", db.session.exp.Trades, 7)
end)

test("item info while looting", function()
    Login(); W.items["Linen Cloth"] = { id = 2589, sell = 13 }
    local link = W.Link("Linen Cloth")
    W.items = {} -- the game doesn't know it yet
    Fire("CHAT_MSG_LOOT", "You receive loot: " .. link .. "x2."); check("counted", db.session.items, 2); check("by its link name", db.session.itemN["Linen Cloth"], 2)
end)

test("PvP counters", function()
    Login()
    While("GetPVPLifetimeStats", function() return Hide(1) end, function() W.hk = W.hk + 1; Fire("PLAYER_PVP_KILLS_CHANGED"); Advance(2) end)
    While("GetAchievementCriteriaInfo", function() return "x", 0, false, Hide(1) end, function() Advance(6) end)
    local real = C_CurrencyInfo.GetCurrencyInfo
    C_CurrencyInfo.GetCurrencyInfo = function() return { quantity = Hide(5) } end
    Fire("CURRENCY_DISPLAY_UPDATE"); C_CurrencyInfo.GetCurrencyInfo = real
    Fire("PLAYER_PVP_KILLS_CHANGED"); check("counted once it shows", db.session.hk, 1)
end)

test("buffs", function()
    Login()
    C_UnitAuras = { GetBuffDataByIndex = function(_, i)
        if i == 1 then return { name = Hide("Food"), spellId = Hide(433), applications = Hide(1), duration = Hide(30), expirationTime = Hide(9) } end
        if i == 2 then error("hidden in combat") end
    end }
    Fire("UNIT_AURA", "player"); Advance(3); Slash("/sst show")
    check("the clock goes on", db.session.elapsed > 3, true)
end)

test("the repair cost", function()
    Login()
    W.repair = 500; Fire("MERCHANT_SHOW")
    While("GetRepairAllCost", function() return Hide(500), Hide(true) end, function() SetMoney(-40); SetMoney(15) end)
    SetMoney(-7); Fire("MERCHANT_CLOSED")
    local out = 0
    for _, v in pairs(db.session.exp) do out = out + v end
    check("all of it counted", out, 47); check("no repair", db.session.exp.Repairs, nil); check("sale", db.session.inc["Vendor sales"], 15)
end)

test("an item's name, quality and price while looting", function()
    Login(); W.items["Linen Cloth"] = { id = 2589, sell = 13 }
    local link = W.Link("Linen Cloth")
    While("GetItemInfo", function() return Hide("Linen Cloth"), Hide(link), Hide(1), 1, 1, "", "", 20, "", 1, Hide(13) end, function()
        Fire("CHAT_MSG_LOOT", "You receive loot: " .. link .. "x3.")
        Slash("/sst farm 40 Linen Cloth")
    end)
    check("counted", db.session.items, 3); check("by its link name", db.session.itemN["Linen Cloth"], 3)
end)

test("the dungeon's name and ID", function()
    Login()
    While("GetInstanceInfo", function() return Hide("The Stockade"), "party", 0, "", 5, 0, false, Hide(34) end, function()
        Zone("The Stockade", { kind = "party", id = 34 }); Kill("Test Inmate", 5); Advance(40)
    end)
    check("a run anyway", db.run and db.run.name, "Dungeon")
    Reload(); Slash("/sst runs"); Kill("Test Inmate", 5)
end)

test("the settings window without your level", function()
    Login()
    While("UnitLevel", function() return Hide(30) end, function() Slash("/sst") end)
    check("open", SimpleSessionTrackerOptions:IsShown(), true)
end)

test("XP kills count once when the killing blow total is hidden for a while", function()
    Login()
    Kill("Young Wolf", 5); W.kbStat = W.kbStat + 1; Advance(8); check("one kill", db.session.kills, 1)
    While("GetAchievementCriteriaInfo", function() return "x", 0, false, Hide(1) end, function()
        for _ = 1, 3 do Kill("Young Wolf", 5); W.kbStat = W.kbStat + 1; Advance(20) end
    end)
    Advance(8); check("four kills", db.session.kills, 4)
end)

test("flight master names", function()
    Login(); W.taxi = { { name = "Stormwind, Elwynn", type = "CURRENT" }, { name = "Sentinel Hill, Westfall", type = "REACHABLE" } }
    Fire("TAXIMAP_OPENED")
    While("TaxiNodeName", function() return Hide("Stormwind, Elwynn") end, function() TakeTaxiNode(2); SetMoney(-90) end)
    check("fare", db.session.exp["Flight paths"], 90)
end)

test("your name and class", function()
    for _, api in ipairs({ "GetUnitName", "UnitName", "UnitClass" }) do
        local real = _G[api]
        _G[api] = function(u, x) if u == "player" then return Hide("x"), Hide("x") end return real(u, x) end
        Login(); Kill("Young Wolf", 5); Advance(70)
        check(api .. " at login: window", Row("time") ~= nil, true)
        _G[api] = real; Advance(61)
        _G[api] = function(u, x) if u == "player" then return Hide("x"), Hide("x") end return real(u, x) end
        Advance(61); Fire("PLAYER_LOGOUT"); _G[api] = real
        local n = 0
        for _ in pairs(acct.chars) do n = n + 1 end
        check(api .. ": one record", n, 1)
        local me = acct.chars["Ann-Smith"]
        check(api .. ": name", me.name, "Ann"); check(api .. ": class", me.class, "MAGE")
        near(api .. ": the day is in it", me.days["2026-12-18"].elapsed, db.days["2026-12-18"].elapsed, 1)
        Relog(60)
    end
end)

test("another addon's error with a hidden message still reaches the game", function()
    local got = 0
    local real = geterrorhandler()
    seterrorhandler(function() got = got + 1 end)
    Login()
    local ok = pcall(geterrorhandler(), Hide("message"))
    seterrorhandler(real)
    check("no error", ok, true); check("passed on", got, 1)
end)
