-- profit, instance limits, reminders, group compare and history search
local test = T.test
local function While(name, fn, body)
    local real = _G[name]
    _G[name] = fn; body(); _G[name] = real
end
local function Tip(key)
    W.Script(Row(key), "OnEnter")
    return Plain(table.concat(GameTooltip._lines, "\n"))
end
local function EverythingOn()
    for k in pairs(db.rows) do db.rows[k] = true end
    db.remindGather, db.remindRest, db.remindFed, db.remindChat, db.groupShare = true, true, true, true, true
    spend.GroupApply()
end
local function Reminded(what)
    for _, line in ipairs(W.printed) do if line:find("reminder:", 1, true) and line:find(what, 1, true) then return true end end
    return false
end

-- Well-Rested only gives XP, so at max level there's nothing to remind you of
test("sleeping bag reminder: while leveling, not at max level", function()
    C_UnitAuras = { GetBuffDataByIndex = function() end }
    Login(); db.remindRest, db.remindChat = true, true
    Advance(40); check("leveling", Reminded("Well-Rested is missing"), true)
    ClearChat(); db.remindSaid = nil; W.level = 60
    Advance(2000); check("max level", Reminded("Well-Rested"), false); check("no line", spend.remind.laid, 0)
    C_UnitAuras = nil
end)

-- "Resting" has another name in other languages: found by its spell
test("sleeping bag reminder: quiet while you lie in the bag, in any language", function()
    C_UnitAuras = { GetBuffDataByIndex = function(_, i) if i == 1 then return { name = "Ausruhen", spellId = 1331671, applications = 0, duration = 0, expirationTime = 0 } end end }
    Login(); db.remindRest, db.remindChat = true, true
    Advance(40); check("silent", Reminded("Well-Rested"), false); check("the timer runs", spend.camp.cur ~= nil and spend.camp.cur.len, 180)
    C_UnitAuras = nil
end)

-- 1 November 2026 has 25 hours in the US: a day back from its last hour is still the same day
test("profit of the last 7 days counts each day once when the clocks change", function()
    Login()
    W.items["Copper Bar"] = { id = 2840, sell = 10 }
    acct.prSales = { [2840] = { n = 1, sum = 950, p = 450, kn = 1, t = time(), name = "Copper Bar" } }
    db.days["2026-11-01"] = { prIn = { ["Copper Bar"] = 950 }, prCost = { ["Copper Bar"] = 450 } }
    local realTime, realDate, back = time, date, 1793512800 -- 06:00 UTC: 2 AM becomes 1 AM
    local function Off(t) return t < back and -4 * 3600 or -5 * 3600 end
    local now = back + 22.5 * 3600 -- 11:30 PM
    time = function(t) if not t then return now end local u = realTime(t) + 5 * 3600; return Off(u - 3600) == -4 * 3600 and u - 3600 or u end
    date = function(f, t)
        t = t or now; t = t + Off(t)
        if f == "*t" then return { year = tonumber(realDate("%Y", t)), month = tonumber(realDate("%m", t)), day = tonumber(realDate("%d", t)) } end
        return realDate(f, t)
    end
    check("the day", date("%Y-%m-%d %H:%M"), "2026-11-01 23:30")
    GameTooltip:SetOwner(UIParent); spend.PrRowTip(db.session)
    time, date = realTime, realDate
    local text = Plain(table.concat(GameTooltip._lines, "\n"))
    check("today and week", text:match("last 7 days = ([^\n]+)"), "+5s 0c  ·  +5s 0c")
end)

-- one of these can't be read: everything on, every row hovered, every command typed
for _, api in ipairs({ "GetUnitName", "UnitLevel", "IsInGroup", "IsInRaid", "IsResting", "UnitOnTaxi", "UnitIsDeadOrGhost", "InCombatLockdown",
    "IsEncounterInProgress", "GetItemInfoInstant", "UnitGUID", "UnitCanAttack", "UnitPlayerControlled" }) do
    test("the extras without " .. api, function()
        W.group = "party"; Login(); EverythingOn()
        W.items["Copper Bar"] = { id = 2840, sell = 10 }; W.bags["0:1"] = { name = "Copper Bar", n = 5 }
        Zone("The Stockade", { kind = "party", id = 34 })
        W.target = { name = "Test Inmate", hostile = true, guid = "Creature-0-10-34-111-1706-0000000001" }
        Kill("Test Inmate", 50); Advance(70)
        While(api, function() return W.Hide("x"), W.Hide("y"), W.Hide(0), W.Hide(""), 5, 0, false, W.Hide(34) end, function()
            Fire("PLAYER_ENTERING_WORLD", false, false); Fire("GROUP_ROSTER_UPDATE"); Fire("PLAYER_TARGET_CHANGED")
            Fire("CHAT_MSG_ADDON", "SSTGroup", "1:H:30:1000:-500:12", "PARTY", "Bob Jones")
            Fire("CHAT_MSG_ADDON", W.Hide("SSTGroup"), W.Hide("x"), W.Hide("PARTY"), W.Hide("Bob"))
            Fire("UI_ERROR_MESSAGE", 5, W.Hide("x")); Fire("UI_INFO_MESSAGE", 5, W.Hide("x"))
            Advance(80)
            for k in pairs(db.rows) do W.Script(Row(k), "OnEnter") end
            Slash("/sst limits"); Slash("/sst group"); Slash("/sst find stockade"); Slash("/sst find")
        end)
        Advance(5)
    end)
end

-- a party member's messages: at most one answer in 30 seconds, whatever they send, and nothing at all when it's off
test("group compare: floods and broken messages", function()
    local sent = {}
    C_ChatInfo = { RegisterAddonMessagePrefix = function() return 0 end, SendAddonMessage = function(_, text) sent[#sent + 1] = { t = W.t, text = text }; return 0 end }
    local name = UnitName
    UnitName = function(u) if u == "party1" then return "Bob", "Jones" end return name(u) end
    W.group = "party"; Login()
    local function Flood(sec)
        for _ = 1, sec do
            for _, text in ipairs({ "1:H:30:1000:-500:12", "1:H:30:99999999999999999999:0:1", "1:H:0:1:1:1", "1:U:30:-1:0:1", "1:H:30:1e5:0:1", "", ":::::", "|cffff0000x|r", ("1"):rep(255) }) do
                Fire("CHAT_MSG_ADDON", "SSTGroup", text, "PARTY", "Bob-Jones")
            end
            Fire("GROUP_ROSTER_UPDATE"); Advance(1)
        end
    end
    Flood(100); check("off: nothing sent", #sent, 0); check("off: nothing kept", next(spend.group.peers), nil)
    db.groupShare = true; spend.GroupApply(); Flood(300)
    check("some sent", #sent >= 5 and #sent <= 11, true)
    for i = 2, #sent do check("30 seconds apart", sent[i].t - sent[i - 1].t >= 30, true) end
    local n = 0; for _, p in pairs(spend.group.peers) do n = n + 1; check("the good one", p.gold, -500) end
    check("one member", n, 1)
    for _ = 1, 20 do db.groupShare = not db.groupShare; spend.GroupApply(); Advance(1) end -- off and on doesn't get around it
    for i = 2, #sent do check("still 30 seconds apart", sent[i].t - sent[i - 1].t >= 30, true) end
    db.groupShare = false; spend.GroupApply(); n = #sent; Flood(60); check("off again", #sent, n)
    UnitName, C_ChatInfo = name, nil
end)

test("profit: nothing, huge stacks and losses", function()
    Login()
    W.items["Copper Bar"] = { id = 2840, sell = 0 }
    spend.PrBuy(2840, 0, 100); spend.PrBuy(2840, 5, 0); spend.PrBuy(2840, -5, 10); spend.PrSold("Copper Bar", 1, 0, 0); spend.PrGone(2840, 5); spend.PrLost(2840)
    check("nothing bought", next(acct.prCost), nil); check("nothing sold", next(acct.prSales), nil)
    GameTooltip:SetOwner(UIParent); spend.PrRowTip(db.session); check("no lines", #GameTooltip._lines, 0)
    spend.PrBuy(2840, 1e9, 1e12); spend.PrSold("Copper Bar", 0, 1, 50); spend.PrSold("Copper Bar", 2e9, 95e10, 0)
    near("loss", db.session.prIn["Copper Bar"] - db.session.prCost["Copper Bar"], 95e10 * (1e9 - 1) / 2e9 - 1e12, 2); check("all gone", acct.prCost[2840], nil)
    spend.pr.ItemTip(GameTooltip, 2840); spend.PrRowTip(db.session); spend.PrRowList(db.session, {}, { prProfit = true })
    for _, line in ipairs(GameTooltip._lines) do check("a number", line:find("nan") or line:find("inf") or line:find("#IND"), nil) end
end)

test("the Loot tooltip: item qualities stay under the items, farm goals come after", function()
    Login(); W.items["Linen Cloth"] = { id = 2589, sell = 13 }
    Fire("CHAT_MSG_LOOT", "You receive loot: " .. W.Link("Linen Cloth") .. "x3."); Slash("/sst farm 40 Linen Cloth")
    local t = Tip("value")
    local goals = t:find("Farm goals", 1, true)
    local common = t:find("\n  [^\n]- x3 = ")
    check("both there", goals ~= nil and common ~= nil, true); check("order", common < goals, true)
end)
test("XP tooltip: quests ready to turn in", function()
    local log, xp, asked = {}, {}, {}
    C_QuestLog.GetNumQuestLogEntries = function() return #log, #log end
    C_QuestLog.GetInfo = function(i) return log[i] end
    C_QuestLog.IsComplete = function(id) return id < 10 end
    C_QuestLog.IsFailed = function(id) return id == 3 end
    C_QuestLog.GetNumQuestObjectives = function(id) return id >= 20 and 0 or 1 end
    C_QuestLog.GetRequiredMoney = function(id) return id == 21 and 1e9 or 0 end
    C_QuestLog.RequestLoadQuestByID = function(id) asked[#asked + 1] = id end
    GetQuestLogRewardXP = function(id) return xp[id] end
    local function Line() return Tip("xp"):match("Quests ready to turn in[^\n]*") end
    Login(); check("no quests", Line(), nil)
    log = { { isHeader = true, title = "Desolace", questID = 0 }, { questID = 1 }, { questID = 11 }, { questID = 3 }, { questID = 20 }, { questID = 21 } }
    xp = { [1] = 100, [3] = 5000, [11] = 5000, [20] = 50, [21] = 5000 } -- not done, failed or not enough gold: not counted
    local need = UnitXPMax("player") - UnitXP("player")
    check("two", Line():find("(2)", 1, true) ~= nil and Line():find("150", 1, true) ~= nil, true); check("not enough", Line():find("level up", 1, true), nil)
    xp[1] = need; check("enough", Line():find("level up", 1, true) ~= nil, true)
    xp[1] = 0; check("one not loaded yet", Line():find("50+", 1, true) ~= nil, true); check("asked for it", asked[1], 1)
    xp[20] = nil; check("none known", Line():find("loading", 1, true) ~= nil, true)
    xp[1] = W.Hide(500); check("hidden", Line():find("loading", 1, true) ~= nil, true)
    Advance(10); check("they give none: no line", Line(), nil); xp[20] = 50; check("no plus sign", Line():find("50 XP", 1, true) ~= nil, true); log[7] = { questID = 2 }; xp[2] = nil
    log[2] = W.Hide(log[2]); check("a hidden quest is left out", Line():find("(2)", 1, true) ~= nil, true)
    C_QuestLog.IsComplete = function() error("no") end; Tip("xp"); db.errors = nil
    GetQuestLogRewardXP = nil; check("a client without it", Line(), nil)
end)
test("XP of finished quests: Well-Rested is added once", function()
    Login()
    local xp, st = { 3900, 1350 }, { }
    C_QuestLog.GetNumQuestLogEntries = function() return #xp, #xp end
    C_QuestLog.GetInfo = function(i) return { questID = i } end
    C_QuestLog.IsComplete = function() return true end
    GetQuestLogRewardXP = function(id) return xp[id] end
    local n, sum, _, pct = spend.QuestsReady(); check("no buff", sum, 5250); check("none", pct, 0)
    local ends = GetTime() + 600
    C_UnitAuras = { GetBuffDataByIndex = function(_, i)
        if i == 1 and GetTime() < ends + 900 then return { name = "Well-Rested", spellId = 429959, applications = 3, duration = 3600, expirationTime = ends } end end }
    Fire("UNIT_AURA", "player"); Advance(2)
    n, sum, _, pct = spend.QuestsReady(); check("3 stacks: 4,017 + 1,390", sum, 5407); check("3%", pct, 3)
    check("said", Tip("xp"):find("with Well-Rested", 1, true) ~= nil, true)
    xp = { 4017, 1390 }; n, sum, _, pct = spend.QuestsReady(); check("already in it", sum, 5407); check("not twice", pct, 0)
    xp = { 3900, 1350 }; Advance(700); n, sum = spend.QuestsReady(); check("ran out", sum, 5250)
    C_UnitAuras = nil
end)
test("instance count: one per copy, a reset or a boss that's up again adds one", function()
    Login(); SimpleSessionTrackerAccountDB.limits = nil
    local S = { kind = "party", id = 34 }
    local function In() Zone("The Stockade", S) end
    local function Out() Zone("Stormwind City"); Advance(20) end
    local function N() return #SimpleSessionTrackerAccountDB.limits.log end
    In(); Kill("Test Inmate", 5); Advance(40); Fire("ENCOUNTER_END", 2756, "Boss", 1, 5, 1); Advance(5); check("first", N(), 1)
    Out(); In(); Reload(); check("back in, reloaded", N(), 1)
    Fire("ENCOUNTER_START", 2756, "Boss", 1, 5); check("the leader reset it", N(), 2); check("a new run", #db.history, 1)
    Kill("Test Inmate", 5); Advance(40); Out(); Fire("CHAT_MSG_SYSTEM", "The Stockade has been reset."); In(); check("your own reset", N(), 3)
end)
