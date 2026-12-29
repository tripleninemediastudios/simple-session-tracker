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
do
    local BOSSES = { 2756, 2757, 2758, 2759, 2760 }
    local function In() Zone("The Stockade", { kind = "party", id = 34 }) end
    local function Out() Advance(10); Zone("Stormwind City"); Advance(20) end
    local function N() return #SimpleSessionTrackerAccountDB.limits.log end
    local function Down(id) Fire("ENCOUNTER_START", id, "Boss", 1, 5); Advance(20); Fire("ENCOUNTER_END", id, "Boss", 1, 5, 1); Fire("BOSS_KILL", id, "Boss") end
    test("instance count: full clears with the leader resetting in between", function()
        Login()
        for i = 1, 3 do
            In(); Kill("Test Inmate", 5); Advance(40)
            for _, id in ipairs(BOSSES) do Down(id) end
            check("copies", N(), i); check("runs", #db.history, i); Out()
        end
    end)
    test("instance count: the same with dungeon runs not recorded", function()
        Login(); db.recordDungeons = false
        for i = 1, 2 do In(); Down(2756); check("copies", N(), i); Out() end
        check("no run", db.run, nil)
    end)
    test("instance count: wipes, reloads, corpse runs and relogs add nothing", function()
        Login(); In(); Down(2756); Advance(5); Reload()
        Fire("ENCOUNTER_START", 2756, "Boss", 1, 5); check("a /reload isn't walking in", N(), 1)
        for _ = 1, 2 do Fire("ENCOUNTER_START", 2757, "Boss", 1, 5); Fire("ENCOUNTER_END", 2757, "Boss", 1, 5, 0) end
        W.dead = true; Fire("PLAYER_DEAD"); Out(); In(); W.dead = false; Fire("PLAYER_ALIVE"); Down(2757); check("corpse run", N(), 1)
        Relog(300); Down(2758); check("relog", N(), 1)
        Zone("Deadmines", { kind = "party", id = 36 }); check("another dungeon", N(), 2); In(); check("and back", N(), 2)
        Skip(3600); ClearChat(); Slash("/sst limits"); check("hour over", Said("last hour 0,"), true); check("day", Said("24 hours 2."), true)
        Skip(86400); ClearChat(); Slash("/sst limits"); check("day over", Said("24 hours 0."), true)
    end)
    test("instance count: the limit is per dungeon", function()
        Login()
        for i = 1, 3 do In(); Down(2756); Out() end
        Zone("Deadmines", { kind = "party", id = 36 })
        ClearChat(); Slash("/sst limits")
        check("in all", Said("last hour 4,"), true); check("each", Said("The Stockade 3 of 5") and Said("Deadmines 1 of 5"), true)
    end)
    test("best clear: a run only noticed at a boss isn't one", function()
        Login(); In(); Kill("Test Inmate", 5); Advance(600)
        for _, id in ipairs(BOSSES) do Down(id) end
        local best = db.bestRuns[34].t
        Out(); In(); Kill("Test Inmate", 5); Advance(60); Down(2756); Out(); In(); Kill("Test Inmate", 5); Advance(900)
        for _, id in ipairs(BOSSES) do Down(id) end
        check("cleared", db.history[1].cleared, true); check("the leader reset it", db.bestRuns[34].t, best)
        local SM = { kind = "party", id = 189 }
        Out(); Zone("Scarlet Monastery", SM); Kill("Test Monk", 5); Advance(300); Down(444); Down(2779)
        check("one wing", db.bestRuns["189:Graveyard"] ~= nil, true); Advance(400); Down(449); Advance(20); Down(450)
        check("second wing saved", spend.ClearKey(db.history[1]), "189:Cathedral"); check("without its trash", db.bestRuns["189:Cathedral"], nil)
    end)
    test("best clear: a run whose clock only started at the first boss isn't one", function()
        Login(); W.level = 60; In(); Advance(600) -- no kill XP at 60, and no dead target seen: the trash goes unnoticed
        for _, id in ipairs(BOSSES) do Down(id) end
        check("cleared", db.history[1].cleared, true); check("no best", db.bestRuns and db.bestRuns[34], nil)
    end)
    test("best clear: a boss killed while the timer was paused leaves time out", function()
        Login(); In(); Kill("Test Inmate", 5); Advance(300); Slash("/sst pause"); Advance(600); Down(2756); Slash("/sst pause")
        for i = 2, 5 do Down(BOSSES[i]) end
        check("cleared", db.history[1].cleared, true); check("no best", db.bestRuns and db.bestRuns[34], nil)
        Out(); In(); Kill("Test Inmate", 5); Advance(300); Slash("/sst pause"); Advance(600); Slash("/sst pause")
        for _, id in ipairs(BOSSES) do Down(id) end
        check("a break with no boss is fine", db.bestRuns[34] ~= nil, true)
    end)
    test("best clear: a run opened by logging in halfway isn't one", function()
        Login(); db.resetOnLogin = true; In(); Kill("Test Inmate", 5); Advance(900); Relog(60)
        Kill("Test Inmate", 5); Advance(60)
        for _, id in ipairs(BOSSES) do Down(id) end
        check("runs", #db.history, 2); check("cleared", db.history[1].cleared, true); check("no best", db.bestRuns and db.bestRuns[34], nil)
    end)
    test("best clear: the old and new times can be told apart", function()
        Login()
        for _, way in ipairs({ 650, 630 }) do
            In(); Kill("Test Inmate", 5); Advance(way); ClearChat()
            for _, id in ipairs(BOSSES) do Down(id) end
            Out()
        end
        local new, old
        for _, line in ipairs(W.printed) do new, old = line:match("new best clear for The Stockade: (.-) %(was (.-)%)"); if new then break end end
        check("said", new ~= nil, true); check("two times", new ~= old, true)
    end)
    test("other runs: the same dungeon when the game hid its name, not another one with the same name", function()
        Login()
        In(); Kill("Test Inmate", 5); Advance(100); Out(); Fire("CHAT_MSG_SYSTEM", "The Stockade has been reset.")
        W.zone = W.Hide("The Stockade"); W.instance = { kind = "party", id = 34 }; Fire("ZONE_CHANGED_NEW_AREA"); Kill("Test Inmate", 5); Advance(100)
        local st = spend.DungeonStats(db.run.name, db.run, db.run); check("by its ID", st and st.n, 1)
        Zone("The Stockade", { kind = "raid", id = 9999 }); Kill("Test Inmate", 5); Advance(100)
        check("another dungeon", spend.DungeonStats(db.run.name, db.run, db.run), nil)
    end)
end
test("farm goals: a typed name in any case counts, even for an item never seen before", function()
    Login(); Slash("/sst farm 3 thorium ore")
    W.items["Thorium Ore"] = { id = 10620, sell = 250 }
    LootItem("Thorium Ore", 2); check("counted", Tip("value"):find("Thorium Ore\t2/3", 1, true) ~= nil or Tip("value"):find("2/3", 1, true) ~= nil, true)
    ClearChat(); LootItem("Thorium Ore"); check("reached", Said("farm goal reached: 3 Thorium Ore"), true)
end)
test("farm goals: reached again in a new session says so again", function()
    Login(); W.items["Linen Cloth"] = { id = 2589, sell = 13 }
    Slash("/sst farm 2 Linen Cloth"); LootItem("Linen Cloth", 2); check("first", Said("farm goal reached"), true)
    Advance(120); Slash("/sst reset"); Advance(5); ClearChat()
    LootItem("Linen Cloth"); check("not yet", Said("farm goal reached"), false)
    LootItem("Linen Cloth"); check("again", Said("farm goal reached"), true)
end)
test("farm goals: a quest reward that completes one says so", function()
    Login(); W.items["Linen Cloth"] = { id = 2589, sell = 13 }
    Slash("/sst farm 2 Linen Cloth"); LootItem("Linen Cloth"); ClearChat()
    Fire("QUEST_TURNED_IN", 1, 100, 0); Fire("CHAT_MSG_LOOT", "You receive item: " .. W.Link("Linen Cloth") .. ".")
    check("shown as done", Tip("value"):find("2/2  done", 1, true) ~= nil, true); check("said", Said("farm goal reached: 2 Linen Cloth"), true)
end)
test("farm goals: clearing one that isn't there says so", function()
    Login(); Slash("/sst farm 40 Linen Cloth"); ClearChat()
    Slash("/sst farm off linen"); check("still there", #spend.FarmGoals(), 1); check("not called cleared", Said("cleared"), false); check("said", Said("no farm goal for linen"), true)
    Slash("/sst farm off linen cloth"); check("gone", #spend.FarmGoals(), 0); check("cleared", Said("farm goal cleared: linen cloth"), true)
end)
-- reminders: helpers. buffs: a list of { name, spellId, seconds left }
local function Buffs(list)
    local out = {}
    for i, b in ipairs(list) do out[i] = { name = b[1], spellId = b[2], applications = 1, duration = 3600, expirationTime = b[3] and GetTime() + b[3] or 0 } end
    C_UnitAuras = { GetBuffDataByIndex = function(_, i) return out[i] end }
    Fire("UNIT_AURA", "player")
end
local function Count(what)
    local n = 0
    for _, line in ipairs(W.printed) do if line:find("reminder:", 1, true) and line:find(what, 1, true) then n = n + 1 end end
    return n
end

-- the bag renews the buff: no "runs out" while you're already lying in it
test("sleeping bag reminder: no 'runs out' while you lie in the bag", function()
    Buffs({ { "Well-Rested", 429959, 150 }, { "Resting", 1331671 } })
    Login(); db.remindRest, db.remindChat = true, true
    Advance(60); check("silent", Count("Well-Rested"), 0)
    Buffs({ { "Well-Rested", 429959, 90 } })
    Advance(10); check("got up without renewing it", Count("Well-Rested runs out"), 1)
    C_UnitAuras = nil
end)
test("food reminder: no 'runs out' while you eat, and drinking doesn't count as eating", function()
    Buffs({ { "Well Fed", 1248406, 100 }, { "Food", 433, 30 } })
    Login(); db.remindFed, db.remindChat = true, true
    Advance(40); check("eating", Count("Well Fed"), 0)
    Buffs({ { "Drink", 430, 30 } })
    Advance(10); check("drinking", Count("Well Fed is missing"), 1); check("line", spend.remind.laid, 1)
    C_UnitAuras = nil
end)
-- the game may not have a spell's name yet right after a login
test("food reminder: another language, with the spell names loading late", function()
    local real = C_Spell.GetSpellName
    C_Spell.GetSpellName = function(id) if GetTime() < W.t0 + 10 then return nil end return id == 19705 and "Satt" or real(id) end
    W.t0 = GetTime()
    Buffs({ { "Satt", 1248406, 3000 } })
    Login(); db.remindFed, db.remindChat = true, true
    Advance(12); Fire("UNIT_AURA", "player")
    Advance(60); check("silent", Count("Well Fed"), 0)
    C_Spell.GetSpellName = real; C_UnitAuras = nil
end)
test("reminders: repeats, fights, town, minutes setting, reload", function()
    Buffs({}); Login(); db.remindFed, db.remindRest, db.remindChat = true, true, true
    Advance(120); check("once", Count("Well Fed is missing"), 1); check("line gone", spend.remind.laid, 0)
    W.combat = true; Advance(1000); check("fight", Count("Well Fed"), 1)
    W.combat = false; W.resting = true; Advance(100); check("town", Count("Well Fed"), 1)
    W.resting = false; Advance(30); check("again later", Count("Well Fed"), 2)
    db.remindSaid = nil; ClearChat()
    db.remindMin = 5; Buffs({ { "Well Fed", 1248406, 400 }, { "Well-Rested", 429959, 3000 } })
    Advance(90); check("not yet", Count("Well Fed"), 0)
    Advance(20); check("5 min", Count("Well Fed runs out in 5 min"), 1)
    Reload(); Advance(60); check("not again after a reload", Count("Well Fed"), 0)
    C_UnitAuras = nil
end)
test("gathering reminder: one of two on, off, hidden, unknown, none known", function()
    local known, active = { [2383] = true, [2580] = true }, { [2383] = true }
    IsPlayerSpell = function(id) return known[id] or false end
    C_Minimap = { GetNumTrackingTypes = function() return 2 end, GetTrackingInfo = function(i)
        local id = i == 1 and 2383 or 2580
        local a = active[id]; if a == nil then a = false end
        return { name = "x" .. id, spellID = id, active = a } end }
    Login(); db.remindGather, db.remindChat = true, true
    Advance(60); check("one on", Count("Gathering"), 0)
    active[2383] = W.Hide(true); Fire("MINIMAP_UPDATE_TRACKING"); Advance(60); check("hidden", Count("Gathering"), 0)
    active = {}; Fire("MINIMAP_UPDATE_TRACKING"); Advance(1000); check("off", Count("Gathering"), 2)
    known = {}; Fire("SPELLS_CHANGED"); Advance(1000); check("none known", Count("Gathering"), 2)
    IsPlayerSpell, C_Minimap = nil, nil
end)

test("lifetime drop lists stay small at max level, and a dropped mob's rate starts over", function()
    Login({ account = { lifetime = true } }); W.level = 60
    for i = 1, 150 do W.items["Test Item " .. i] = { id = 50000 + i, sell = 5 } end
    for m = 1, 300 do
        W.target = { name = "Test Mob " .. m, dead = true }; spend.mobXP[W.target.name] = GetTime()
        Fire("LOOT_OPENED"); LootItem("Test Item " .. (m % 150 + 1), m > 100 and 2 or 1); Fire("LOOT_CLOSED"); Advance(4)
        db.life.src.kills["Test Mob " .. m] = 7
    end
    Advance(61)
    local n = 0; for _ in pairs(db.life.srcItems) do n = n + 1 end
    check("mobs kept", n <= 120, true)
    check("dropped", db.life.srcItems["Test Mob 1"], nil); check("its kills so far don't count", (db.life.k0 or {})["Test Mob 1"], 7)
    for i = 1, 150 do db.life.srcItems["Test Mob 300"]["Test Item " .. i] = i end
    Advance(61); n = 0; for _ in pairs(db.life.srcItems["Test Mob 300"] or {}) do n = n + 1 end
    check("items kept", n > 0 and n <= 120, true)
end)
test("damaged saved lists: the bad entries go, the rest still loads", function()
    Login({ char = { session = { coin = 5, xp = 7 }, view = "session", visits = { true, {}, { name = "Westfall", elapsed = 90 } }, levelLog = { {}, 3 },
        zoneOpen = { Duskwood = true, Westfall = {} }, zoneNow = "Duskwood", levelNow = {}, history = { false, { name = "The Stockade" } } } })
    check("session kept", db.session.xp, 7); check("window", SimpleSessionTrackerFrame ~= nil, true)
    check("visits", #db.visits, 2); check("visit kept", db.visits[2].name, "Westfall"); check("levels", #db.levelLog, 1); check("runs", #db.history, 1)
    Slash("/sst runs"); Zone("Elwynn Forest"); Kill("Test Boar", 50); Advance(5)
    check("this level counts", db.levelNow.kills, 1)
end)

-- drop rates and characters, against numbers worked out by hand
local function LootFrom(mob, item, n)
    W.target = { name = mob, dead = true }
    Fire("LOOT_OPENED"); if item then LootItem(item, n) end; Fire("LOOT_CLOSED"); Advance(1)
end
local function Drops(seg, item)
    GameTooltip:ClearLines(); spend.DropLines(seg, item)
    return Plain(table.concat(GameTooltip._lines, "\n"))
end
local function Has(name, text, want) if not text:find(want, 1, true) then check(name, text, want) else check(name, true, true) end end
test("drop rates: loot from kills that gave no XP (gray mobs) doesn't raise the rate", function()
    Login(); W.items["Linen Cloth"] = { id = 2589, sell = 13 }
    for i = 1, 10 do Kill("Test Wolf", 20); LootFrom("Test Wolf", i <= 2 and "Linen Cloth" or nil) end
    Has("with XP", Drops(db.session, "Linen Cloth"), "Test Wolf  (2) = 1 per 5 kills")
    Advance(400)
    for _ = 1, 5 do LootFrom("Test Wolf", "Linen Cloth") end -- gray by now: no XP line, so no kill counted
    Has("gray", Drops(db.session, "Linen Cloth"), "Test Wolf  (2) = 1 per 5 kills")
    check("loot itself counted", db.session.itemN["Linen Cloth"], 7)
    Advance(20)
    W.target = { name = "Test Wolf", dead = true }; spend.pvp.xpk = 0; spend.MobKills(1) -- its killing blow was seen: a kill again
    LootFrom("Test Wolf", "Linen Cloth")
    Has("counted by killing blow", Drops(db.session, "Linen Cloth"), "Test Wolf  (3) = 1 per 3.7 kills")
end)
test("drop rates: disenchanting isn't per node, and fishing and skinning have their own words in any language", function()
    Login(); W.items["Strange Dust"] = { id = 10940, sell = 0 }
    local function Gather(id, item, n) Fire("UNIT_SPELLCAST_SUCCEEDED", "player", "x", id); Fire("LOOT_OPENED"); LootItem(item, n); Fire("LOOT_CLOSED"); Advance(1) end
    Gather(13262, "Strange Dust", 3); Gather(13262, "Strange Dust", 2)
    Has("disenchant", Drops(db.session, "Strange Dust"), "2.5 per disenchant")
    local real = C_Spell.GetSpellName
    Reload(); C_Spell.GetSpellName = function(id) return id == 7620 and "Angeln" or id == 8613 and "Kuerschnerei" or real(id) end
    W.items["Test Fish"] = { id = 6291, sell = 1 }; W.items["Test Hide"] = { id = 2318, sell = 1 }
    Gather(7620, "Test Fish"); Gather(8613, "Test Hide")
    Has("fishing", Drops(db.session, "Test Fish"), "1 per catch"); Has("skinning", Drops(db.session, "Test Hide"), "1 per skin")
end)
test("drop rates: a save from before them, a reset, a relog and lifetime totals add up", function()
    local old = { started = 1, coin = 0, src = { kills = { ["Test Wolf"] = 10 }, loot = { ["Test Wolf"] = 5 }, xp = { ["Test Wolf"] = 100 }, coin = {} }, kills = 10 }
    Login({ char = { session = old, days = { [date("%Y-%m-%d", time() - 3 * 86400)] = { started = 1, kills = 40, src = { kills = { ["Test Wolf"] = 40 }, loot = {}, xp = {}, coin = {} } } } }, account = { lifetime = true } })
    W.items["Linen Cloth"] = { id = 2589, sell = 13 }
    local function Round(k, n) for i = 1, k do Kill("Test Wolf", 20); LootFrom("Test Wolf", i <= n and "Linen Cloth" or nil) end end
    Round(5, 2); Has("session", Drops(db.session, "Linen Cloth"), "(2) = 1 per 2.5 kills"); Has("lifetime", Drops(db.life, "Linen Cloth"), "(2) = 1 per 2.5 kills")
    Advance(120); Relog(3600); Round(3, 2)
    Has("after a relog", Drops(db.session, "Linen Cloth"), "(4) = 1 per 2 kills")
    Slash("/sst reset"); Round(4, 1)
    Has("after a reset", Drops(db.session, "Linen Cloth"), "(1) = 1 per 4 kills"); Has("all of it", Drops(db.life, "Linen Cloth"), "(5) = 1 per 2.4 kills")
    Has("account", Drops(acct.life, "Linen Cloth"), "(5) = 1 per 2.4 kills"); check("every kill", acct.life.src.kills["Test Wolf"], 52)
end)
test("your characters: gold and rested XP after days away, two characters", function()
    W.money, W.xpMax, W.rested, W.resting = 50000, 1000, 100, true; Login(); SetMoney(12345)
    Relog(2 * 86400, function() W.first, W.full, W.money, W.rested, W.xpMax, W.resting = "Other", "Other Test", 700, nil, 400, false end)
    GameTooltip:ClearLines(); spend.AltsTip(); local t = Plain(table.concat(GameTooltip._lines, "\n"))
    Has("rested", t, "0.40 lvl rested"); Has("both", t, "Gold, all characters")
    local sum = 0; for _, c in pairs(acct.chars) do sum = sum + (c.gold or 0) end
    check("total", sum, 63045)
end)
test("gold to reach: said once, again for a new goal, and the time left", function()
    W.money = 900000; Login(); Slash("/sst goal reach 100"); ClearChat()
    Advance(1800); SetMoney(50000); check("not yet", Said("gold goal reached"), false)
    GameTooltip:ClearLines(); spend.ReachTip(db.session); local t = Plain(table.concat(GameTooltip._lines, "\n"))
    Has("left", t, "5g 0s to go"); Has("time", t, "~30m")
    SetMoney(50000); check("reached", Said("gold goal reached: 100g"), true)
    ClearChat(); SetMoney(-50000); SetMoney(60000); Reload(); SetMoney(1); check("once", Said("gold goal reached"), false)
    Slash("/sst goal reach 102"); ClearChat(); SetMoney(20000); check("new goal", Said("gold goal reached: 102g"), true)
end)
test("farm goals: progress and time left by hand, over a relog", function()
    Login(); W.items["Linen Cloth"] = { id = 2589, sell = 13 }; LootItem("Linen Cloth", 9); Advance(600)
    Slash("/sst farm 40 " .. W.Link("Linen Cloth")); Advance(900); LootItem("Linen Cloth", 5); Relog(7200); Advance(899); LootItem("Linen Cloth", 5)
    ClearChat(); Slash("/sst farm"); check("20 an hour", Said("Linen Cloth 10/40  20/hr, 1h 30m left") or Said("Linen Cloth 10/40  20/hr, 1h 29m left"), true)
end)
test("drop rates: at max level the loot taken before the kill is counted belongs to that kill", function()
    W.level = 60; W.items["Linen Cloth"] = { id = 2589, sell = 13 }
    Login()
    for i = 1, 3 do -- one now and then: each looted right away, its killing blow is sorted seconds later
        W.target = { name = "Test Ogre", dead = true, guid = "Creature-0-1-1-1-1-" .. i }; W.kbStat = W.kbStat + 1
        Advance(1); Fire("LOOT_OPENED"); LootItem("Linen Cloth", 2); Fire("LOOT_CLOSED"); Advance(400)
    end
    check("kills", db.session.src.kills["Test Ogre"], 3); check("drops", (db.session.srcItems["Test Ogre"] or {})["Linen Cloth"], 6)
    W.target = nil; W.loot = { { guid = "Creature-0-1-1-1-1-3", kind = 1 } } -- someone else's kill: no blow of yours, so not counted
    Fire("LOOT_OPENED"); LootItem("Linen Cloth", 2); Fire("LOOT_CLOSED"); Advance(20)
    check("not from a kill that isn't counted", db.session.srcItems["Test Ogre"]["Linen Cloth"], 6); check("looted", db.session.itemN["Linen Cloth"], 8)
end)
test("lifetime sources: trimming the mobs keeps what gave the most gold, also without XP", function()
    Login({ account = { lifetime = true } })
    Fire("CHAT_MSG_MONEY", "Your share of the loot is 5 Gold.")
    W.target = { name = "Test Ogre", dead = true }; Fire("LOOT_OPENED"); Fire("CHAT_MSG_MONEY", "You loot 9 Gold"); Fire("LOOT_CLOSED"); W.target = nil
    for m = 1, 130 do Kill("Test Mob " .. m, 10 + m) end
    Advance(61)
    local n = 0; for _ in pairs(db.life.src.xp) do n = n + 1 end
    check("trimmed", n <= 120, true); check("the richest mob", db.life.src.coin["Test Ogre"], 90000)
    local sum = 0; for _, v in pairs(db.life.src.coin) do sum = sum + v end
    check("nothing lost", sum, db.life.coin)
end)
