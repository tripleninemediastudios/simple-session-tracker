-- instance limits, farm goals, drop lists and history search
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
end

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
            Fire("UI_ERROR_MESSAGE", 5, W.Hide("x")); Fire("UI_INFO_MESSAGE", 5, W.Hide("x"))
            Advance(80)
            for k in pairs(db.rows) do W.Script(Row(k), "OnEnter") end
            Slash("/sst limits"); Slash("/sst find stockade"); Slash("/sst find")
        end)
        Advance(5)
    end)
end

test("the Loot tooltip: item qualities stay under the items, farm goals come after", function()
    Login(); W.items["Linen Cloth"] = { id = 2589, sell = 13 }
    Fire("CHAT_MSG_LOOT", "You receive loot: " .. W.Link("Linen Cloth") .. "x3."); Slash("/sst farm 40 Linen Cloth")
    local t = Tip("value")
    local goals = t:find("Farm goals", 1, true)
    local common = t:find("\n  [^\n]- x3 = ")
    check("both there", goals ~= nil and common ~= nil, true); check("order", common < goals, true)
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

test("lifetime drop lists stay small at max level, and a dropped mob's rate starts over", function()
    Login({ account = { lifetime = true } }); W.level = 60
    for i = 1, 150 do W.items["Test Item " .. i] = { id = 50000 + i, sell = 5 } end
    for m = 1, 300 do
        W.target = { name = "Test Mob " .. m, dead = true }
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
