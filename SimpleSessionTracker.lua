-- Simple Session Tracker: a small window for time, XP, gold looted and loot vendor value.
-- Read-only: it only listens to game events and draws text. No automation (the one exception: the optional
-- auction house undercut changes the price the default auction house fills in; it never posts anything).
-- Minimap button: left-click show/hide, shift-click reset, right-click settings, drag to move.
-- Commands: /sst (settings)  help | reset | pause | lock | hide | show | runs | find | sources | report | minimap | scale 1.2

local ADDON_TITLE = "Simple Session Tracker"
local TAG = "|cff4da6ffSimple Session Tracker|r "
local ROW_H, WIDTH, TITLE_H = 18, 250, 20
local PAGE = 10               -- runs / sessions listed at a time (all are kept)
local SUB_ROWS = 30           -- most lines under a clicked row (the "Lines under an opened row" setting; scroll for more)
local SUB_MAX = 100           -- most lines kept in that list
local SUB_H = 14
local FINAL_OUT = 120         -- a run saved by an older version, left after its final boss: seconds outside before it ends
local RUN_GRACE = 5400        -- seconds a dungeon run stays paused outside before it ends (your own reset ends it at once; a party leader's reset: /sst endrun)
local MAX_BARS = 8            -- bars in the sources window
local OTHER_XP = "Exploring & other"
local SRC_QUEST = "Quest rewards"
local SRC_GROUP = "Group loot shares"
local SRC_OBJECT = "Chests, nodes & fishing"
local SRC_ITEM = "Opened containers"
local SRC_OTHER = "Other"

local DEFAULTS = {
    ahSource = "tsm", -- auction prices: which addon is asked first (spend.PRICE_ORDER)
    rows = { time = true, bosses = true, xp = true, value = true, lootah = false, net = true,
        skills = false, gather = false, pvp = false, rep = false, exp = false, ah = false, zones = false, quests = false, combat = false },
    goals = { gold = 0, xp = 0, xpAuto = true, xpPace = 1 }, -- XP goal on at the suggested pace (xpPace: the slider, 1 = 100%)
    lootOpen = { craftTime = false, coin = false, items = false, quest = false, pick = false, gain = false, spent = false, ahSold = false, ahBought = false, ahFees = false, ahFail = false },
    ahBids = {}, -- bids placed and not yet won or outbid
    pvpShow = { hk = true, nhk = true, honor = true, kb = true, deaths = false, wl = false, rank = false },
    perHour = true, locked = false, hidden = false, scale = 1, alpha = 0.75,
    minimap = { show = true, angle = 220 },
    resetOnLogin = false,
    weeklyRecap = true,
    recordDungeons = true,
    runSummary = false, -- post a one-line summary to your group when a dungeon run ends
    recordPvP = true,
    recordZones = true, -- each visit to a zone recorded on its own (visits = saved, zoneOpen = running or just left)
    showLimits = true, -- new instances entered in the last hour and day, in tooltips (Limits.lua; they're counted either way)
    visits = {}, zoneOpen = {},
    levelLog = {}, -- one entry per finished level (levelNow = the level you're on, see spend.LevelLogTick)
    history = {},
    sessions = {},
    view = "session",
    afkPause = true,
    showETA = true,
    showCopper = false, -- copper on amounts of 1 gold or more (under 1 gold it always shows)
    ahUndercut = true, -- default auction house: the price filled in from a listing (auto or clicked) is put 1 copper under it
    prTips = true, -- item and recipe tooltips: what you paid, break-even, profit at market (Profit.lua)
    prMargin = 10, -- target profit margin in percent, for the tooltip's target price
    remindGather = false, remindRest = false, remindFed = false, -- buff reminders (Reminders.lua), each off by default
    remindChat = false, -- reminders also as a chat line
    remindMin = 2, -- "about to run out": minutes left
    flightTimer = true,
    shipTimer = true, -- near a dock: time until the boat or zeppelin arrives
    shipsOpen = false, -- the other ships close by listed under it (a click on the row)
    flightBar = false,
    countAltMail = false, -- gold mailed between your own characters is a transfer: not in Net gold unless turned on
    campTimer = true, -- sleeping bag bar
    fireTimer = true, -- campfire bar
    foodTimer = true,
    craftTimer = true, -- crafting bar: made so far of how many, and the time left
    afkTimer = true, -- AFK bar under the Time row
    groupShare = false, -- share XP and net gold per hour with party members who have this on too (Group.lua)
    collapsed = false,
    sources = { show = false, mode = "xp" },
    days = {},
    locked = false, -- both windows start unlocked; each has its own padlock
    graph = { show = false, locked = false, metric = "gold", perHour = false, offset = 0, group = "day", char = "me", style = "auto", running = false,
        range = 14, view = "history", compare = "none", split = true, avg = true },
}

local db, s                    -- s = the segment the windows are showing
local lastXP, lastMaxXP
local frame, bg, rows, pauseBtn, titleText = nil, nil, {}, nil, nil
local minimapBtn, options, menu, srcFrame
local SnapFrame, SetView, Render, RenderSources, FinishRun, ToggleOptions, ToggleMenu, SetSourcesShown
local graphFrame, RenderGraph, SetGraphShown, SyncAccount, BuildMinimapButton
local GRAPH_DAYS = 14

------------------------------------------------------------------------
-- formatting
------------------------------------------------------------------------
local function Comma(n)
    n = math.floor(n + 0.5)
    local out = tostring(math.abs(n)):reverse():gsub("(%d%d%d)", "%1,"):reverse()
    if out:sub(1, 1) == "," then out = out:sub(2) end
    return (n < 0 and "-" or "") .. out
end

local function Short(n)
    if n >= 1000000 then return string.format("%.1fm", n / 1000000) end
    if n >= 10000 then return string.format("%.1fk", n / 1000) end
    return Comma(n)
end

local function Money(c, short)
    c = math.floor(math.max(0, c) + 0.5)
    local g, sv, cp = math.floor(c / 10000), math.floor(c / 100) % 100, c % 100
    local t = {}
    if g > 0 then t[#t + 1] = "|cffffd700" .. Comma(g) .. "g|r" end
    if g > 0 or sv > 0 then t[#t + 1] = "|cffc7c7cf" .. sv .. "s|r" end
    -- copper: always shown under 1 gold; from 1 gold up only in the long form with "Show copper" on
    local noCopper = g > 0 and (short or not (db and db.showCopper))
    if not noCopper then t[#t + 1] = "|cffeda55f" .. cp .. "c|r" end
    return table.concat(t, " ")
end

local function Clock(sec)
    sec = math.floor(sec)
    return string.format("%d:%02d:%02d", math.floor(sec / 3600), math.floor(sec / 60) % 60, sec % 60)
end

local function Dur(sec)
    sec = math.floor(sec or 0)
    if sec >= 86400 then return string.format("%dd %dh", math.floor(sec / 86400), math.floor(sec / 3600) % 24) end -- a day or more: 2d 4h
    if sec >= 3600 then return string.format("%dh %02dm", math.floor(sec / 3600), math.floor(sec / 60) % 60) end
    if sec >= 60 then return string.format("%dm", math.floor(sec / 60)) end
    return sec .. "s"
end

local function When(t)
    return t and date("%b %d  %H:%M", t) or "?"
end

local function PerHourOf(seg, v)
    local h = (seg.elapsed or 0) / 3600
    if h < 1 / 60 then return 0 end -- rates show after the first minute
    return v / h
end

local function PerHour(v) return PerHourOf(s, v) end

------------------------------------------------------------------------
-- chat parsing (built from the game's own strings, so it follows the client language)
------------------------------------------------------------------------
local function Pattern(fmt, open)
    -- some languages number the parts ("%2$d ... %1$s"). When the second one comes first, the pattern starts with
    -- "()": spend.Match sees it and hands the parts back in the usual order.
    local swap = fmt:match("%%(%d)%$") == "2"
    fmt = fmt:gsub("%%%d%$", "%%")
    local p = fmt:gsub("([%(%)%.%+%-%*%?%[%]%^%$])", "%%%1")
    p = p:gsub("%%s", "(.+)"):gsub("%%d", "(%%d+)")
    return (swap and "^()" or "^") .. p .. (open and "" or "$")
end
local LOOT_MULTI = Pattern(LOOT_ITEM_SELF_MULTIPLE or "You receive loot: %sx%d.")
local LOOT_ONE = Pattern(LOOT_ITEM_SELF or "You receive loot: %s.")
-- quest reward items: "You receive item: [x]." (only counted right after a quest turn-in)
local PUSH_MULTI = Pattern(LOOT_ITEM_PUSHED_SELF_MULTIPLE or "You receive item: %sx%d.")
local PUSH_ONE = Pattern(LOOT_ITEM_PUSHED_SELF or "You receive item: %s.")
-- "Boar dies, you gain 45 experience." (a rested bonus may follow, so only the start is matched)
-- "Your skill in Engineering has increased to 215."
-- honor: "Name dies, honorable kill Rank: Private (Estimated Honor Points: 12)" and bonus honor
local HONOR_KILL_P = COMBATLOG_HONORGAIN and Pattern(COMBATLOG_HONORGAIN)
local HONOR_KILL_NR_P = COMBATLOG_HONORGAIN_NO_RANK and Pattern(COMBATLOG_HONORGAIN_NO_RANK)
-- "Your reputation with Stormwind has increased by 25." (newer clients may add a bonus note, so only the start is matched)
local function RepPattern(fmt, fallback)
    fmt = fmt or fallback
    local head = fmt:match("^(.-%%%d?%$?d)")
    return Pattern(head and head:find("%%%d?%$?s") and head or fmt, true) -- number first: the whole line is needed
end
local REP_UP_P = RepPattern(FACTION_STANDING_INCREASED, "Your reputation with %s has increased by %d")
local REP_DOWN_P = RepPattern(FACTION_STANDING_DECREASED, "Your reputation with %s has decreased by %d")
local HONOR_AWARD_P = Pattern(COMBATLOG_HONORAWARD or "You have been awarded %d honor points.")
local SKILL_P = Pattern(SKILL_RANK_UP or "Your skill in %s has increased to %d.")
local KILL_P = RepPattern(COMBATLOG_XPGAIN_FIRSTPERSON, "%s dies, you gain %d")
-- your coin: matched by the words before the amount, or the whole line in a language that starts with the amount
local SPLIT_PREFIX, LOOT_PREFIX
do
    local function CoinLine(fmt)
        local head = fmt:match("^(.+%%%d?%$?s)")
        return Pattern(head or fmt, head ~= nil)
    end
    SPLIT_PREFIX = CoinLine(LOOT_MONEY_SPLIT or "Your share of the loot is %s.")
    LOOT_PREFIX = CoinLine(YOU_LOOT_MONEY or "You loot %s")
end

local function CoinPattern(fmt, fallback)
    return ((fmt or fallback):gsub("%%d", "(%%d+)"))
end
local GOLD_P = CoinPattern(GOLD_AMOUNT, "%d Gold")
local SILVER_P = CoinPattern(SILVER_AMOUNT, "%d Silver")
local COPPER_P = CoinPattern(COPPER_AMOUNT, "%d Copper")

local function CoinFromMessage(msg)
    -- plain words ("1 Gold, 2 Silver") or coin icons ("1|T...GoldIcon...|t")
    local g = tonumber(msg:match(GOLD_P)) or tonumber(msg:match("(%d+)%s*|T[^|]*[Gg]old")) or 0
    local sv = tonumber(msg:match(SILVER_P)) or tonumber(msg:match("(%d+)%s*|T[^|]*[Ss]ilver")) or 0
    local c = tonumber(msg:match(COPPER_P)) or tonumber(msg:match("(%d+)%s*|T[^|]*[Cc]opper")) or 0
    return g * 10000 + sv * 100 + c
end

local GetInfo = (C_Item and C_Item.GetItemInfo) or GetItemInfo

------------------------------------------------------------------------
-- segments: the whole session, the current dungeon run, and finished runs
------------------------------------------------------------------------
local function ApplyDefaults(dst, src)
    for k, v in pairs(src) do
        if type(v) == "table" then
            if type(dst[k]) ~= "table" then dst[k] = {} end
            ApplyDefaults(dst[k], v)
        elseif dst[k] == nil then
            dst[k] = v
        end
    end
end

local SEGMENT = {
    elapsed = 0, xp = 0, coin = 0, loot = 0, items = 0, kills = 0, killXP = 0,
    q = {}, qn = {}, best = {}, skills = {}, levels = 0, gather = {},
    hk = 0, nhk = 0, honor = 0, kb = 0, deaths = 0, wins = 0, losses = 0, rep = {},
    itemV = {}, itemN = {}, itemQ = {}, qItemV = {}, qItemN = {},
    ahSold = {}, ahSoldN = {}, ahBuy = {}, ahBuyN = {}, ahDep = {}, ahPost = {}, ahExp = {}, ahCan = {}, ahCut = 0, ahOutbid = 0,
    zones = {}, crafts = {},
    inc = {}, exp = {}, quests = 0, questXP = 0, questGold = 0, combat = 0, fights = 0, tm = {},
    src = { xp = {}, kills = {}, coin = {}, loot = {} },
}

local function Fill(seg)
    ApplyDefaults(seg, SEGMENT)
    seg.started = seg.started or time()
    return seg
end

local function NewSegment(name)
    return Fill({ name = name, started = time() })
end

local function NewSession()
    db.session = NewSegment("Session")
    db.session.paused = false
    lastXP, lastMaxXP = UnitXP("player"), UnitXPMax("player")
    if SetView then SetView(db.view) else s = db.session end
end

-- one segment per calendar day ("2026-12-02"); every day is kept
local function DayLabel(key, fmt)
    local y, m, d = key:match("^(%d+)-(%d+)-(%d+)$")
    if not y then return key end
    return date(fmt or "%a %b %d", time({ year = tonumber(y), month = tonumber(m), day = tonumber(d), hour = 12 }))
end

-- (runs every frame from the clock, so the date text is only worked out once a second, not every frame)
local Today
do
    local key, at = nil, -1
    Today = function()
        local now = time()
        if now ~= at then at, key = now, date("%Y-%m-%d") end
        local d = db.days[key]
        if not d then
            d = NewSegment(DayLabel(key))
            d.day = key
            db.days[key] = d
        end
        return d
    end
end

-- Everything that happens counts into the session, today, the dungeon run while you're inside it, the visit to
-- the zone you're in, and the level you're on.
local function Each(fn)
    fn(db.session)
    fn(Today())
    local run = db.run
    if run and not run.outsideSince then fn(run) end
    local visit = db.zoneNow and db.zoneOpen[db.zoneNow] -- the zone you're in (see spend.VisitTick)
    if visit then fn(visit) end
    if db.levelNow then fn(db.levelNow) end
    -- lifetime totals (opt-in, account-wide setting): this character and the whole account
    local acct = SimpleSessionTrackerAccountDB
    if acct and acct.lifetime == true and db.life and acct.life then fn(db.life); fn(acct.life) end
end

local function AddTo(tbl, key, v)
    tbl[key] = (tbl[key] or 0) + v
end

-- views: "session", "run" (the current dungeon run), "zone" (the visit to the zone you're in), "h:3" (a saved
-- run), "v:3" (a saved zone visit), "l:1" (a finished level), "p:2" (a past session)
local function ViewSeg(v)
    if v == "session" then return db.session end
    if v == "run" then return db.run end
    if v == "zone" then return db.zoneNow and db.zoneOpen[db.zoneNow] or nil end
    if v == "life" then return db.life end
    if v == "acct" then return SimpleSessionTrackerAccountDB and SimpleSessionTrackerAccountDB.life end
    if type(v) == "string" then
        if v:sub(1, 2) == "d:" then return db.days[v:sub(3)] end
        local kind, i = v:match("^(%a):(%d+)$")
        i = tonumber(i)
        if kind == "h" then return db.history[i] end
        if kind == "v" then return db.visits[i] end
        if kind == "l" then return db.levelLog[i] end
        if kind == "p" then return db.sessions[i] end
    end
end

local function IsLive()
    return db.view == "session" or db.view == "run" or db.view == "zone"
end

local function SegmentName(v)
    local seg = ViewSeg(v)
    if not seg or v == "session" then return "Session" end
    if v:sub(1, 2) == "p:" then return "Session " .. date("%b %d", seg.ended or seg.started) end
    if v:sub(1, 2) == "d:" then return DayLabel(v:sub(3)) end
    if v == "life" then return "Lifetime: " .. (UnitName("player") or "this character") end
    if v == "acct" then return "Lifetime: all characters" end
    return seg.name or "Dungeon"
end

-- after inserting at the front of a list, a view pointing into it moves down one
local function ShiftView(kind)
    local k, i = tostring(db.view):match("^(%a):(%d+)$")
    if k == kind then db.view = kind .. ":" .. (tonumber(i) + 1) end
end

local function MaxLevel()
    return (GetMaxPlayerLevel and GetMaxPlayerLevel()) or MAX_PLAYER_LEVEL or 60
end

-- skill-ups: name -> { from, to }
local function SkillTotal(seg)
    local total, n = 0, 0
    for _, v in pairs(seg.skills) do total = total + (v.to - v.from); n = n + 1 end
    return total, n
end

local function SkillList(seg)
    local list = {}
    for name, v in pairs(seg.skills) do
        list[#list + 1] = { name = name .. "  |cff999999" .. v.from .. " > " .. v.to .. "|r", v = v.to - v.from, skill = true }
    end
    table.sort(list, function(a, b) return a.v > b.v end)
    return list
end

local function PlainMoney(c)
    c = math.floor(math.max(0, c) + 0.5)
    local g, sv, cp = math.floor(c / 10000), math.floor(c / 100) % 100, c % 100
    if g > 0 then return g .. "g " .. sv .. "s" end
    if sv > 0 then return sv .. "s " .. cp .. "c" end
    return cp .. "c"
end

------------------------------------------------------------------------
-- where loot comes from (mob name, chest/node, container), remembered for a few seconds
------------------------------------------------------------------------
local guidNames, guidCount = {}, 0
local lootGather -- the gathering profession behind the open loot window, if any
local lootSource, lootSourceTime = nil, 0

local function RememberUnit(unit)
    local guid = UnitGUID(unit)
    -- the game can hand out hidden ("secret") GUIDs/names: they can't be table keys or parsed, so skip them
    if (issecretvalue and issecretvalue(guid)) or guid == nil then return end
    if not guidNames[guid] then
        local name = UnitName(unit)
        if issecretvalue and issecretvalue(name) then return end
        if guidCount > 300 then guidNames, guidCount = {}, 0 end
        guidNames[guid] = name
        guidCount = guidCount + 1
    end
end

local function SourceFromGUID(guid)
    if (issecretvalue and issecretvalue(guid)) or not guid then return nil end
    local kind = guid:match("^(%a+)")
    if kind == "GameObject" then return SRC_OBJECT end
    if kind == "Item" then return SRC_ITEM end
    if kind == "Creature" or kind == "Vehicle" or kind == "Pet" then return guidNames[guid] or "Unknown mob" end
    return nil
end

-- gathering: a Mining / Herb Gathering / Skinning / Fishing cast just before the loot window
local GATHER_SPELLS = { 2575, 2366, 8613, 7620, 13262 } -- Mining, Herb Gathering, Skinning, Fishing, Disenchant; names are read from the game, so any language works
local gatherNames, gatherProf, gatherTime = nil, nil, 0

-- newer clients moved GetSpellInfo into C_Spell
local function SpellName(id)
    if C_Spell and C_Spell.GetSpellName then return C_Spell.GetSpellName(id) end
    if C_Spell and C_Spell.GetSpellInfo then
        local info = C_Spell.GetSpellInfo(id)
        return info and info.name
    end
    if GetSpellInfo then return (GetSpellInfo(id)) end
end

-- what you're doing right now, for the Time breakdown (combat is timed from its own events)
local TIME_LABEL = { dead = "Dead", flight = "Flight paths", craft = "Professions", mount = "Mounted", sleep = "Sleeping bag", camp = "At a campfire", food = "Eating & drinking", afk = "AFK", town = "In town / inn", other = "Out and about" }
local TIME_ORDER = { "combat", "dead", "flight", "craft", "mount", "sleep", "camp", "food", "afk", "town", "other" }
-- your buff number i: name and spell ID (newer clients dropped UnitBuff for C_UnitAuras)
local function BuffAt(i)
    if C_UnitAuras and C_UnitAuras.GetBuffDataByIndex then
        -- this client hides auras from addons at times (in combat): treat that as "can't see", never an error
        local ok, a = pcall(C_UnitAuras.GetBuffDataByIndex, "player", i)
        if not ok then return false end -- hidden: skip it
        if a then
            local sec = issecretvalue
            local id, n, d, e = a.spellId, a.applications, a.duration, a.expirationTime
            if sec then -- any hidden part counts as unknown
                if sec(id) then id = nil end
                if sec(n) then n = nil end
                if sec(d) then d = nil end
                if sec(e) then e = nil end
                -- hidden name (e.g. in dungeons): "" so the scan can still tell the buff by its spell ID
                if sec(a.name) then return id and "" or false, id, n, d, e end
            end
            return a.name, id, n, d, e
        end
        return nil -- end of the list
    end
    if UnitBuff then
        local name, _, count, _, dur, expires, _, _, _, id = UnitBuff("player", i)
        local sec = issecretvalue -- older clients: the same "hidden counts as unknown" rule
        if sec then
            if sec(id) then id = nil end
            if sec(count) then count = nil end
            if sec(dur) then dur = nil end
            if sec(expires) then expires = nil end
            if sec(name) then return id and "" or false, id, count, dur, expires end
        end
        return name, id, count, dur, expires
    end
end

-- What your buffs say, read in one pass and only after they change (UNIT_AURA marks the list dirty),
-- never in combat (this client hides auras from addons then). Between changes the saved answer is used.
--   food: eating or drinking (the game's "Food", "Drink" and mage "Refreshment" buffs, and anything named like them)
--   resting: in a WoW Forever sleeping bag ("Resting"); fire: at a campfire ("Welcoming Campfire")
--   wrStacks / wrExp: the sleeping bag's Well-Rested stacks and when they run out
-- (one table rather than several locals: the main chunk is close to Lua's 200-local limit)
local aura = { state = {}, dirty = true, WELL_RESTED_ID = 429959, RESTING_ID = 1331671 }
function aura.Scan()
    local foodNames = aura.foodNames
    if not foodNames then
        foodNames = { "food", "drink", "refreshment" }
        for _, id in ipairs({ 433, 430 }) do
            local n = SpellName(id)
            if n then foodNames[#foodNames + 1] = n:lower() end
        end
        if #foodNames == 5 and SpellName(19705) then aura.foodNames = foodNames end -- a name not loaded yet: ask again next time
        aura.drinkName = (SpellName(430) or "drink"):lower()
        aura.fedName = (SpellName(19705) or "well fed"):lower() -- Well Fed (from buff food), in the game's language
    end
    local st = {}
    -- buffs seen by name are remembered by spell ID (account-wide), so they're still known where the game
    -- hides buff names from addons (dungeons): there the name comes back as "" and the ID finds it
    local acct = SimpleSessionTrackerAccountDB
    local ids = acct and acct.auraIds
    if acct and not ids then ids = {}; acct.auraIds = ids end
    for i = 1, 40 do
        local name, id, count, dur, expires = BuffAt(i)
        if issecretvalue then -- belt and braces: never compare a hidden time (that would stop the whole buff read)
            if dur ~= nil and issecretvalue(dur) then dur = nil end
            if expires ~= nil and issecretvalue(expires) then expires = nil end
        end
        if name == nil then break end
        local learned = false
        if name == "" then
            name = id and ids and ids[id] or false
            learned = name and true
        end
        if name then
            local n = name:lower()
            local canon -- what to remember this buff's ID as
            for _, f in ipairs(foodNames) do
                if n == f or n:find(f, 1, true) then
                    st.food = true
                    -- eating or drinking (mage Refreshment is both); and the buff's timer and spell, for the bar
                    local drink = n:find("drink", 1, true) or n == (aura.drinkName or "drink")
                    local both = n:find("refreshment", 1, true) or (n:find("food", 1, true) and n:find("drink", 1, true)) -- "Food & Drink"
                    if both then st.eat, st.drink = true, true; canon = "refreshment"
                    elseif drink then st.drink = true; canon = "drink"
                    else st.eat = true; canon = "food" end
                    -- food and drink each keep their own timer, so drinking after eating doesn't restart the bar
                    if st.eat and canon ~= "drink" and (not st.eatExp or (expires and expires > st.eatExp)) then st.eatDur, st.eatExp = dur, expires end
                    if st.drink and canon ~= "food" and (not st.drinkExp or (expires and expires > st.drinkExp)) then st.drinkDur, st.drinkExp = dur, expires end
                    if not st.foodExp or (expires and expires > st.foodExp) then
                        st.foodDur, st.foodExp, st.foodId = dur, expires, id
                    end
                    break
                end
            end
            if n == "resting" or id == aura.RESTING_ID then st.resting, st.restDur, st.restExp = true, dur, expires; canon = "resting" end
            if n == "frequent flier" or n == "frequent flyer" then st.flier = true end -- Legacy perk: flights 20% faster
            -- Well Fed (any buff food): only its end time is kept, so the eating bar can see it land or refresh
            if n == "well fed" or n == aura.fedName then -- the game's own name too, for other languages
                canon = "well fed"
                if expires and not (issecretvalue and issecretvalue(expires)) and (not st.fedExp or expires > st.fedExp) then st.fedExp = expires end
                st.fed = true
            end
            if n:find("campfire") then
                st.fire = true
                canon = canon or "campfire"
                -- "Welcoming Campfire": a one-minute countdown while you sit at a fire; stay put and you get
                -- the camp buffs for an hour (a longer campfire buff is the result, not the countdown)
                if n == "welcoming campfire" or (dur and dur > 0 and dur <= 120) then
                    st.fireT, st.fireDur, st.fireExp = true, dur, expires
                    canon = "welcoming campfire"
                end
            end
            -- a Legacy perk shares the Well-Rested name; the sleeping bag's buff is the one on a timer
            if id == aura.WELL_RESTED_ID or ((n == "well-rested" or n == "well rested") and (learned or (dur and dur > 0))) then
                st.wrStacks, st.wrExp = math.max(1, count or 1), expires
                canon = "well-rested"
            elseif (n == "well-rested" or n == "well rested") and dur == nil then st.hidden = true end -- timer hidden: can't tell which one
            if canon and id and ids and not learned and ids[id] ~= canon then ids[id] = canon end
        else
            st.hidden = true -- a buff the game doesn't let us tell apart (the reminders ask)
        end
    end
    return st
end
function aura.Get()
    local inCombat = UnitAffectingCombat("player")
    if issecretvalue and issecretvalue(inCombat) then return aura.state end -- hidden: keep the saved answer
    if aura.dirty and not (inCombat or (InCombatLockdown and InCombatLockdown())) then
        aura.dirty = false
        local ok, st = pcall(aura.Scan)
        if ok then aura.state = st else aura.dirty = true end
    end
    return aura.state
end

-- the game can hide ("secret") even your own status at times: a hidden answer counts as "no" here
local function Activity()
    local S = issecretvalue
    local function Yes(v) if v == nil or (S and S(v)) then return false end return v end
    if Yes(UnitIsDeadOrGhost("player")) then return "dead" end
    if UnitOnTaxi and Yes(UnitOnTaxi("player")) then return "flight" end
    if Yes(UnitAffectingCombat("player")) then return "combat" end
    local b = aura.Get()
    if b.food then return "food" end
    if IsMounted and Yes(IsMounted()) then return "mount" end
    if b.resting and not aura.standing then return "sleep" end -- stood up on the bag: not sleeping (set by the sleeping bag timer)
    if b.fire then return "camp" end
    if IsResting and Yes(IsResting()) then return "town" end
    return "other"
end
local function GatherName(spellID)
    -- built again until the game has every spell name loaded (at most every 30 s, so a missing one costs nothing)
    if not (gatherNames and (gatherNames.all or GetTime() - gatherNames.at < 30)) then
        gatherNames = { all = true, at = GetTime() }
        for _, id in ipairs(GATHER_SPELLS) do
            local n = SpellName(id)
            if n then gatherNames[n] = n else gatherNames.all = false end
        end
    end
    local n = spellID and SpellName(spellID)
    return n and gatherNames[n]
end

local function NoteGatherCast(spellID)
    local prof = GatherName(spellID)
    if prof then gatherProf, gatherTime = prof, GetTime() end
end

local spend = {} -- shared helpers live in this one table (the main chunk is close to Lua's 200-local limit)

-- the name and number in a game line, in that order whatever the language's own order (see Pattern)
function spend.Match(msg, p)
    local a, b, c = msg:match(p)
    if p:sub(1, 3) == "^()" then return c, b end
    return a, b
end

-- pickpocketing: a Pick Pocket cast just before the loot window. It gets its own line in Loot and Net gold.
spend.PICK = "Pickpocketing"
function spend.PickSeen(spellID)
    if spellID ~= 921 then
        local name = SpellName(921) -- by name too, in case this client has another spell ID for it
        if not (spend.Seen(name) and name ~= "" and SpellName(spellID) == name) then return end
    end
    spend.pickAt, spend.pickMob, spend.pickGUID = GetTime(), nil, nil
    local mob = UnitName("target")
    if spend.Seen(mob) then spend.pickMob = mob end
    local guid = UnitGUID and UnitGUID("target")
    if spend.Seen(guid) and type(guid) == "string" then spend.pickGUID = guid end
end
function spend.Picking() return spend.pickAt and GetTime() - spend.pickAt < 1.5 end
-- a loot window right after a pick that isn't the pocket: a body (the pick was resisted, then you looted a
-- corpse). A pocket comes from the living mob you picked, so a dead target, or loot from another mob, is no pocket.
function spend.NotPocket()
    local dead = UnitExists("target") and UnitIsDead("target")
    if spend.Seen(dead) and dead then return true end
    local n = GetNumLootItems and GetNumLootItems()
    if not (GetLootSourceInfo and spend.pickGUID and spend.Seen(n) and n > 0) then return false end
    local g = GetLootSourceInfo(1)
    return spend.Seen(g) and type(g) == "string" and g:match("^Creature") ~= nil and g ~= spend.pickGUID
end

-- does the pocket hold coin? Only a loot window with nothing but items says no (a group share landing next isn't
-- the pocket's gold then); slots already emptied by auto loot count as maybe.
function spend.PocketCoin()
    local n = GetNumLootItems and GetNumLootItems()
    if not (GetLootSlotType and spend.Seen(n) and n > 0) then return true end
    for slot = 1, n do
        local kind = GetLootSlotType(slot)
        if not spend.Seen(kind) or kind ~= 1 then return true end -- 1 = item
    end
    return false
end

local function FindLootSource()
    local src
    spend.lootNo = (spend.lootNo or 0) + 1 -- one body per loot window (MobKills)
    if spend.Picking() and spend.NotPocket() then spend.pickAt = nil end
    if spend.Picking() then
        local n = GetNumLootItems and GetNumLootItems()
        if GetLootSourceInfo and spend.Seen(n) and n > 0 then
            local mob = SourceFromGUID((GetLootSourceInfo(1)))
            if mob and mob ~= "Unknown mob" then spend.pickMob = mob end
        end
        spend.pickAt, spend.pickGold = nil, spend.PocketCoin()
        lootSource, lootSourceTime, lootGather, gatherProf = spend.PICK, GetTime(), nil, nil
        return
    end
    spend.pickGold = nil
    -- fishing loot can come up to ~25 s after the cast, the others right after
    if gatherProf and gatherProf == SpellName(7620) and GetLootSourceInfo then
        local g = GetLootSourceInfo(1)
        if spend.Seen(g) and type(g) == "string" and g:match("^Creature") then gatherProf = nil end -- a body looted after a cast that caught nothing
    end
    if gatherProf and GetTime() - gatherTime < 25 then
        lootSource, lootSourceTime, lootGather = gatherProf, GetTime(), gatherProf
        local prof = gatherProf
        gatherProf = nil
        Each(function(t) t.nodes = t.nodes or {}; AddTo(t.nodes, prof, 1) end) -- nodes and catches, for drop rates
        return
    end
    lootGather = nil
    local nLoot = GetLootSourceInfo and GetNumLootItems and GetNumLootItems()
    if spend.Seen(nLoot) and tonumber(nLoot) then
        for slot = 1, tonumber(nLoot) do
            src = SourceFromGUID((GetLootSourceInfo(slot)))
            if src then break end
        end
    end
    local dead = not src and UnitExists("target") and UnitIsDead("target")
    if not (issecretvalue and issecretvalue(dead)) and dead then
        local name = UnitName("target")
        if not (issecretvalue and issecretvalue(name)) then src = name end
    end
    lootSource, lootSourceTime = src or SRC_OTHER, GetTime()
end

local function CurrentLootSource()
    if spend.Picking() then return spend.PICK, nil end -- the loot line came before the loot window
    if lootSource and GetTime() - lootSourceTime < 3 then return lootSource, lootGather end
    return SRC_OTHER, nil
end

local function HasPvP(seg)
    return seg.hk + (seg.nhk or 0) + seg.honor + seg.kb + seg.deaths + seg.wins + seg.losses > 0
end

-- PvP rank: WoW Forever keeps it as a renown track (faction 2800); older clients use the Classic rank API.
-- Returns name, progress to the next rank (0-1, or nil), or nil when you have no rank.
-- (Helpers live inside: the main chunk is at Lua's 200-local limit.)
local function RankName()
    -- a game value addons may not read (hidden "secret" values on newer clients) counts as unknown
    local function PvPNum(v)
        if v == nil or (issecretvalue and issecretvalue(v)) then return nil end
        return tonumber(v)
    end
    local FOREVER_RANK_FACTION = 2800
    local mf = C_MajorFactions
    if mf and type(mf.GetMajorFactionProgressionInfo) == "function" then
        local ok, info = pcall(mf.GetMajorFactionProgressionInfo, FOREVER_RANK_FACTION)
        if ok and type(info) == "table" then
            local level = PvPNum(info.renownLevel)
            if level and level > 0 then
                local title
                local base = Enum and Enum.PvPRanks and PvPNum(Enum.PvPRanks.Rank_1)
                if base and type(GetText) == "function" then
                    local okF, faction = pcall(UnitFactionGroup, "player")
                    local okS, sex = pcall(UnitSex, "player")
                    local key = "PVP_RANK_" .. (base + level - 1) .. "_" .. ((okF and faction == "Alliance") and 1 or 0)
                    local okT, t = pcall(GetText, key, okS and PvPNum(sex) or 2)
                    if okT and type(t) == "string" and t ~= "" and t ~= key and not (issecretvalue and issecretvalue(t)) then title = t end
                end
                local earned, need = PvPNum(info.renownReputationEarned), PvPNum(info.renownLevelThreshold)
                local progress = (earned and need and need > 0) and math.max(0, math.min(1, earned / need)) or nil
                return (title and (title .. " (Rank " .. level .. ")") or ("Rank " .. level)), progress
            end
            if level then return nil end -- the Forever track exists and you have no rank yet
        end
    end
    local rank = UnitPVPRank and PvPNum(select(2, pcall(UnitPVPRank, "player"))) or 0
    if rank < 5 then return nil end -- ranks start at 5 in the Classic numbering
    local name = GetPVPRankInfo and GetPVPRankInfo(rank) or ("Rank " .. (rank - 4))
    local progress = GetPVPRankProgress and PvPNum(select(2, pcall(GetPVPRankProgress)))
    return name, progress
end

-- the PvP row, built from the stats ticked in settings
local function PvPText(seg, live)
    local o, parts = db.pvpShow, {}
    if o.hk then parts[#parts + 1] = seg.hk .. " HK" end
    if o.nhk and (seg.nhk or 0) > 0 then parts[#parts + 1] = seg.nhk .. " no-hon" end
    if o.honor then parts[#parts + 1] = Comma(seg.honor) .. " hon" end
    if o.kb then parts[#parts + 1] = seg.kb .. " KB" end
    if o.deaths then parts[#parts + 1] = seg.deaths .. " D" end
    if o.wl then parts[#parts + 1] = seg.wins .. "-" .. seg.losses end
    if o.rank and live then parts[#parts + 1] = "|cffffd100" .. (RankName() or "no rank") .. "|r" end
    if #parts == 0 then return "|cff888888pick stats in settings|r" end
    if not HasPvP(seg) and not (o.rank and live) then return "|cff888888none yet|r" end
    return table.concat(parts, "  ")
end

-- reputation: faction -> net change
local function RepList(seg)
    local list = {}
    for name, v in pairs(seg.rep) do
        if v ~= 0 then list[#list + 1] = { name = name, v = v, rep = true } end
    end
    table.sort(list, function(a, b) return math.abs(a.v) > math.abs(b.v) end)
    return list
end

local function Signed(v)
    return (v >= 0 and "+" or "") .. Comma(v)
end

-- current standing of a faction by name, if the client can tell us
local function FactionStanding(name)
    local count = GetNumFactions or (C_Reputation and C_Reputation.GetNumFactions)
    local num = count and count() or 0
    for i = 1, num do
        local fname, _, standing, bottom, top, value
        if GetFactionInfo then
            fname, _, standing, bottom, top, value = GetFactionInfo(i)
        elseif C_Reputation and C_Reputation.GetFactionDataByIndex then
            local d = C_Reputation.GetFactionDataByIndex(i)
            if d then fname, standing, bottom, top, value = d.name, d.reaction, d.currentReactionThreshold, d.nextReactionThreshold, d.currentStanding end
        end
        if fname == name then
            local label = standing and _G["FACTION_STANDING_LABEL" .. standing] or ""
            if bottom and top and value and top > bottom then
                return label .. string.format("  |cff999999%d / %d|r", value - bottom, top - bottom)
            end
            return label
        end
    end
end


------------------------------------------------------------------------
-- real gold in and out (from the game's money total), sorted by where you were
------------------------------------------------------------------------
local EXP_LABEL = { merchant = "Vendor purchases", trainer = "Training", taxi = "Flight paths", mail = "Mail postage", auction = "Auction house", transmog = "Transmog", trade = "Trades" }

-- exact spends: the game function that costs gold is watched (hooksecurefunc never taints),
-- and the next drop in gold is filed under it. amount = nil takes whatever is left.
spend.tags = {}

-- XP per hour goal. "Auto" picks a good pace for your level: 4,000 + 750 per level (rounded to 500),
-- so about 13k at 12, 27.5k at 31, 38k at 45 and 48.5k at 59. That's about 118 hours (5 days) /played from 1 to 60,
-- a steady experienced pace (from Classic grinding rates per level band; Forever keeps the Classic XP curve).
function spend.XpGoalFor(level)
    return math.floor((4000 + 750 * level) / 500 + 0.5) * 500
end
-- the goal pace slider: the suggested pace times your pace (1 = suggested, 0.5 = relaxed, 1.5 = top levelers, up to 2 = power farming)
function spend.XpGoalAt(level)
    local pace = db and db.goals and db.goals.xpPace or 1
    return math.floor(spend.XpGoalFor(level) * pace / 500 + 0.5) * 500
end
function spend.MyLevel()
    local lvl = UnitLevel("player")
    if (issecretvalue and issecretvalue(lvl)) or type(lvl) ~= "number" or lvl < 1 then return nil end
    return math.max(lvl, spend.newLvl or 0) -- right after a level-up the game can still say the old level
end
function spend.XpGoal()
    if not (db and db.goals) then return 0 end
    if not db.goals.xpAuto then return db.goals.xp or 0 end
    local lvl = spend.MyLevel()
    if not lvl or lvl >= MaxLevel() then return 0 end -- no XP to earn at max level
    return spend.XpGoalAt(lvl)
end
-- played hours from 1 to max level at a pace (1 = suggested: about 118)
function spend.HoursToMax(pace)
    local h = 0
    for l = 1, MaxLevel() - 1 do h = h + (spend.LEVEL_XP[l] or 0) / spend.XpGoalFor(l) end
    return h / (pace or 1)
end
-- PLAYER_LEVEL_UP: the goal follows your level by itself; an open settings window shows the new number now (no chat line:
-- the goal is on for everyone by default, so a line every level would be noise)
function spend.XpGoalLevelUp(newLvl)
    if (issecretvalue and issecretvalue(newLvl)) or type(newLvl) ~= "number" then return end
    spend.newLvl = newLvl
    if not (db and db.goals and db.goals.xpAuto) or newLvl >= MaxLevel() then return end
    if spend.xpSlider and spend.xpSlider:IsVisible() then pcall(spend.xpSlider.Refresh) end -- settings open: new number now
end
function spend.Tag(label, amount, onTake)
    spend.tags[#spend.tags + 1] = { label = label, amount = amount, untilT = GetTime() + 5, onTake = onTake }
end
function spend.Hook(name, fn)
    if type(_G[name]) == "function" then hooksecurefunc(name, fn) end
end
function spend.HookIn(tbl, name, fn)
    if type(tbl) == "table" and type(tbl[name]) == "function" then hooksecurefunc(tbl, name, fn) end
end

-- Net gold details: what's inside each Gained / Spent line (items sold and bought, skills trained,
-- flight routes, quests, repairs by zone, auction deposits). seg.det[line][name] = copper, seg.detN = how many.
-- Written only when the gold really moves (a tag's onTake, or a sale matched to the gold that came in).
function spend.Seen(v) return v ~= nil and not (issecretvalue and issecretvalue(v)) end
-- run fn; an error is saved quietly (spend.Oops) and never stops what called it
function spend.Try(where, fn, ...)
    local ok, err = pcall(fn, ...)
    if not ok and spend.Oops then pcall(spend.Oops, where, err) end
end
function spend.Det(line, name, v, n)
    if type(name) ~= "string" or name == "" or not spend.Seen(name) then return end
    v = tonumber(v) or 0
    if v <= 0 then return end
    Each(function(t)
        t.det, t.detN = t.det or {}, t.detN or {}
        t.det[line] = t.det[line] or {}
        AddTo(t.det[line], name, v)
        if n then t.detN[line] = t.detN[line] or {}; AddTo(t.detN[line], name, n) end
    end)
end
-- the last 300 gold changes, kept to check the Net gold lines against the game's own gold:
-- "time,change,window,line=amount;line=amount" (quest gold as Quest rewards)
function spend.Ledger(delta, ctx, q, parts, note)
    if not db then return end
    db.goldLog = db.goldLog or {}
    local out = {}
    if q and q > 0 then out[#out + 1] = "Quest rewards=" .. q end
    for _, p in ipairs(parts or {}) do out[#out + 1] = tostring(p[1]) .. "=" .. tostring(p[2]) end
    table.insert(db.goldLog, time() .. "," .. delta .. "," .. tostring(ctx or "-") .. "," .. table.concat(out, ";") .. (note and ("," .. note) or ""))
    while #db.goldLog > 300 do table.remove(db.goldLog, 1) end
end
-- gold that came in with no window open: from a pocket (each pick pays at most once), or looted
function spend.LootLabel(v)
    if CurrentLootSource() == spend.PICK and (spend.pickGold or spend.Picking()) then
        spend.pickGold = nil
        spend.Det(spend.PICK, spend.pickMob or "Unknown mob", v, 1)
        return spend.PICK
    end
    return "Looted coin & other"
end
-- gold that only the open window explains: trades by who you traded with; unknown gold by zone
function spend.CtxDet(ctx, v, spent)
    if ctx == "trade" then
        local who = spend.tradeWith
        spend.Det("Trades", (spend.Seen(who) and type(who) == "string" and who ~= "" and who) or "Unknown player", v, 1)
    elseif ctx == nil and spent then
        spend.Det("Other", spend.ZoneName(), v, 1)
    end
end
-- this character's key in the account data: "Name-Realm". This client has no realm name and gives characters
-- a second name instead ("Ann Smith", "Ann Jones"): then "Name-Second", so two characters with one
-- first name keep their own records. While the game hides your name: the key read before, or nil.
function spend.MyKey()
    local name, realm = UnitName("player"), GetRealmName and GetRealmName() or ""
    if name ~= nil and not spend.Seen(name) or not spend.Seen(realm) then return spend.myKey end
    name = name or "?"
    if (realm == "" or realm == nil) and GetUnitName then
        local full = GetUnitName("player", true)
        if full ~= nil and not spend.Seen(full) then return spend.myKey end
        if type(full) == "string" and full:sub(1, #name) == name then
            local second = full:sub(#name + 1):match("^[%s%-]+(.+)$")
            if second and second ~= "" then realm = second end
        end
    end
    local key = name .. "-" .. ((realm ~= "" and realm) or "?")
    -- saved before: "Name-" (no realm). Moved to the new key when it is this character's record.
    local acct = SimpleSessionTrackerAccountDB
    local old = acct and acct.chars and acct.chars[name .. "-"]
    if key ~= name .. "-" and old and not acct.chars[key] and (old.second == nil or old.second == realm) then
        acct.chars[key], acct.chars[name .. "-"] = old, nil
    end
    spend.myKey = key
    return key
end
-- the zone you're in. Inside a building (an inn, a town hall) the game names the building, so outside a
-- dungeon the map is walked up to its zone ("Darkshire Town Hall" counts as Duskwood). In a dungeon: its name.
function spend.ZoneName()
    local inside = IsInInstance and IsInInstance()
    if not inside and C_Map and C_Map.GetBestMapForUnit and C_Map.GetMapInfo then
        local ok, name = pcall(function()
            local id, below = C_Map.GetBestMapForUnit("player"), nil
            for _ = 1, 6 do -- a building's map, then its parent: never more than a few steps
                if not spend.Seen(id) or not id then return below end
                local info = C_Map.GetMapInfo(id)
                if type(info) ~= "table" then return below end
                local kind = info.mapType or 3
                if kind <= 2 then return below or info.name end -- reached a continent: the map below it names the place
                if (kind ~= 4 and kind ~= 5) or not info.parentMapID then return info.name end -- a zone (or an orphan map)
                below, id = info.name, info.parentMapID -- a building, cave or open-world dungeon map: its zone is the parent
            end
            return below
        end)
        if ok and spend.Seen(name) and type(name) == "string" and name ~= "" then return name end
    end
    local z = GetRealZoneText and GetRealZoneText()
    return (spend.Seen(z) and z ~= "" and z) or "Unknown"
end
-- buying from a vendor: the item and its cost, filed when the gold leaves
function spend.VendorBuy(index, qty)
    local name, price, stack
    if C_MerchantFrame and C_MerchantFrame.GetItemInfo then
        local info = C_MerchantFrame.GetItemInfo(index)
        if type(info) == "table" then name, price, stack = info.name, info.price, info.stackCount end
    end
    if not name and GetMerchantItemInfo then
        local r = { GetMerchantItemInfo(index) }
        name, price, stack = r[1], r[3], r[4]
    end
    if not (spend.Seen(name) and spend.Seen(price)) then return end
    price, stack, qty = tonumber(price) or 0, math.max(1, tonumber(stack) or 1), tonumber(qty)
    if price <= 0 then return end -- bought with tokens or items: no gold
    local n = qty or stack
    local cost = qty and math.floor(price / stack * qty + 0.5) or price
    local link = GetMerchantItemLink and GetMerchantItemLink(index)
    spend.Tag("Vendor purchases", cost, function(take)
        spend.Det("Vendor purchases", name, take, n)
        spend.ah.Pr("PrBuy", spend.Seen(link) and link or name, n, take, true)
    end)
end
function spend.VendorBuyback(index)
    if not GetBuybackItemInfo then return end
    local name, _, price, n = GetBuybackItemInfo(index)
    if not (spend.Seen(name) and spend.Seen(price)) or (tonumber(price) or 0) <= 0 then return end
    spend.Tag("Vendor purchases", tonumber(price), function(take)
        spend.Det("Vendor purchases", name .. "  (buyback)", take, tonumber(n) or 1)
        spend.ah.Pr("PrBack", name, n)
    end)
end
-- selling to a vendor: each item waits (10 s) for its gold to come in, then is filed under Vendor sales
spend.sales = {}
function spend.SaleQueue(bag, slot)
    local link, count
    if C_Container and C_Container.GetContainerItemInfo then
        local info = C_Container.GetContainerItemInfo(bag, slot)
        if type(info) == "table" then link, count = info.hyperlink, info.stackCount end
    elseif GetContainerItemInfo then
        local r = { GetContainerItemInfo(bag, slot) }
        count, link = r[2], r[7]
    end
    if not (spend.Seen(link) and link) then return end
    local name, _, _, _, _, _, _, _, _, _, sell = GetInfo(link)
    sell, count = tonumber(sell) or 0, tonumber(count) or 1
    if not name or sell <= 0 then return end
    local now, key = GetTime(), tostring(bag) .. ":" .. tostring(slot)
    for i = #spend.sales, 1, -1 do
        local e = spend.sales[i]
        if now - e.t > 10 then table.remove(spend.sales, i)
        elseif e.key == key and now - e.t < 1 then return end -- one click seen by two hooks
    end
    spend.sales[#spend.sales + 1] = { name = name, n = count, v = sell * count, t = now, key = key }
end
function spend.VendorSell(bag, slot)
    if MerchantFrame and MerchantFrame:IsShown() then spend.SaleQueue(bag, slot) end
end
function spend.SellJunk() -- the "sell all junk" button: every gray item in the bags
    if not (C_Container and C_Container.GetContainerNumSlots and C_Container.GetContainerItemInfo) then return end
    for bag = 0, (NUM_BAG_SLOTS or 4) do
        for slot = 1, (C_Container.GetContainerNumSlots(bag) or 0) do
            local info = C_Container.GetContainerItemInfo(bag, slot)
            if type(info) == "table" and info.quality == 0 and not info.hasNoValue then spend.SaleQueue(bag, slot) end
        end
    end
end
-- gold from a vendor: the waiting sales it pays for, oldest first
-- (an item whose price doesn't match is skipped, so one odd sale can't hold up the rest)
function spend.SaleIncome(gold)
    local now = GetTime()
    for i = #spend.sales, 1, -1 do if now - spend.sales[i].t > 10 then table.remove(spend.sales, i) end end
    for _, exact in ipairs({ true, false }) do
        local i = 1
        while spend.sales[i] and gold > 0 do
            local e = spend.sales[i]
            if (exact and e.v == gold) or (not exact and e.v <= gold) then
                table.remove(spend.sales, i)
                spend.Det("Vendor sales", e.name, e.v, e.n)
                spend.ah.Pr("PrGone", e.name, e.n)
                gold = gold - e.v
            else
                i = i + 1
            end
        end
    end
end
function spend.TrainerBuy(index)
    if not GetTrainerServiceInfo then return end
    local name, rank = GetTrainerServiceInfo(index)
    if not spend.Seen(name) or not name then return end
    -- WoW Forever has no rank here: the second value is already the status ("available")
    local status = { available = true, unavailable = true, used = true, header = true }
    if spend.Seen(rank) and type(rank) == "string" and rank ~= "" and not status[rank] then name = name .. "  |cff999999" .. rank .. "|r" end
    local cost = GetTrainerServiceCost and GetTrainerServiceCost(index)
    cost = spend.Seen(cost) and tonumber(cost) or nil
    if cost and cost <= 0 then return end
    spend.Tag("Training", cost, function(take) spend.Det("Training", name, take, 1) end)
end
function spend.FlightRoute(index)
    local from
    for i = 1, (NumTaxiNodes and NumTaxiNodes() or 0) do
        if TaxiNodeGetType(i) == "CURRENT" then from = spend.FlightName(i) end
    end
    local to = spend.FlightName(index)
    if spend.Seen(from) and spend.Seen(to) and from and to then return from .. " > " .. to end
end
function spend.QuestDet(questID, money)
    money = tonumber(money) or 0
    if money <= 0 then return end
    local title = C_QuestLog and C_QuestLog.GetTitleForQuestID and C_QuestLog.GetTitleForQuestID(questID)
    if not (spend.Seen(title) and type(title) == "string" and title ~= "") then title = GetTitleText and GetTitleText() end
    if not (spend.Seen(title) and type(title) == "string" and title ~= "") then title = "Quest " .. tostring(questID or "?") end
    spend.Det("Quest rewards", title, money, 1)
end
-- Undercut (on by default, turn off in settings under Auction house). On the default auction house, picking a
-- listing fills the price box with that listing's price: Blizzard's own pick of the cheapest when you place an item,
-- or a row you click. Either way the price goes 1 copper lower. A row that is only yours keeps its price, a typed price
-- is never changed, and nothing is added to the auction house window.
-- Both picks run through the list's SetSelectedEntry, which keeps the row: hooked per list, it checks that the
-- row was taken (it's the selected one) and the box still holds its price. Forever's auction house takes copper.
do
    local hooked = {}
    function spend.UndercutPrice(price)
        if type(price) ~= "number" or price <= 1 then return nil end
        return price - 1
    end
    local function Fix(f, list, row)
        if not (db and db.ahUndercut) or type(row) ~= "table" or not f.PriceInput or not f:IsShown() then return end
        if list.GetSelectedEntry and list:GetSelectedEntry() ~= row then return end -- not taken (e.g. a chat link click)
        -- a row that's only yours keeps its price; shared with others at that price (stacked goods), it's undercut too
        local others = (tonumber(row.totalNumberOfOwners) or 0) > 1
            or (tonumber(row.quantity) and tonumber(row.numOwnerItems) and row.quantity > row.numOwnerItems)
        if row.containsOwnerItem and not others then return end
        local price = row.unitPrice or row.buyoutAmount
        local new = spend.UndercutPrice(price)
        if not new or f.PriceInput:GetAmount() ~= price then return end
        f.PriceInput:SetAmount(new)
        -- a bid has to stay under the buyout
        local bid = f.SecondaryPriceInput
        if bid and bid:IsShown() and (bid:GetAmount() or 0) >= new then bid:SetAmount(0) end
    end
    function spend.UndercutHook()
        local ahf = AuctionHouseFrame
        if type(ahf) ~= "table" then return end
        for key, getter in pairs({ CommoditiesSellFrame = "GetCommoditiesSellListFrames", ItemSellFrame = "GetItemSellList" }) do
            local f = ahf[key]
            local list = type(ahf[getter]) == "function" and ahf[getter](ahf)
            if type(f) == "table" and type(list) == "table" and type(list.SetSelectedEntry) == "function"
                and f.PriceInput and not hooked[list] then
                hooked[list] = true
                hooksecurefunc(list, "SetSelectedEntry", function(self, row)
                    local ok, err = pcall(Fix, f, self, row)
                    if not ok then spend.Oops("undercut", err) end
                end)
            end
        end
    end
end

-- auction house row: sales (from the mailbox), buys, deposits, expired / cancelled auctions, per item
spend.ah = { seen = {} }
do
    local ah = spend.ah
    local function P(fmt, fallback) return Pattern(fmt or fallback) end
    ah.SOLD = P(AUCTION_SOLD_MAIL_SUBJECT, "Auction successful: %s")
    ah.EXPIRED = P(AUCTION_EXPIRED_MAIL_SUBJECT, "Auction expired: %s")
    ah.OUTBID = P(AUCTION_OUTBID_MAIL_SUBJECT, "Outbid on %s")
    ah.WON = P(AUCTION_WON_MAIL_SUBJECT, "Auction won: %s")
    ah.REMOVED = P(AUCTION_REMOVED_MAIL_SUBJECT, "Auction cancelled: %s") -- your cancelled auction, items back
    ah.PENDING = P(AUCTION_INVOICE_MAIL_SUBJECT, "Sale Pending: %s")
    local function Name(n)
        if type(n) ~= "string" or not spend.Seen(n) or n == "" then return "Unknown item" end
        return (n:gsub("%s*%(%d+%)$", ""))
    end
    local function Sum(tbl) local n = 0; for _, v in pairs(tbl or {}) do n = n + v end; return n end
    local function Add(field, name, v) Each(function(t) AddTo(t[field], name, v) end) end
    ah.Name = Name
    function ah.LocName(loc)
        local ok, n = pcall(function() return C_Item.GetItemName(loc) end)
        return ok and n or nil
    end
    function ah.IDName(id)
        local ok, n = pcall(function()
            local info = C_AuctionHouse.GetAuctionInfoByID(id)
            local key = info and info.itemKey
            local ki = key and C_AuctionHouse.GetItemKeyInfo(key)
            return ki and ki.itemName
        end)
        return ok and n or nil
    end
    -- each buy, deposit and sale also goes to the profit tracker (Profit.lua: what you paid, what it made)
    local function Pr(fn, ...) if spend[fn] then spend.Try("profit", spend[fn], ...) end end
    ah.Pr = Pr
    function ah.Posted(name, stacks)
        name = Name(name or (GetAuctionSellItemInfo and GetAuctionSellItemInfo()) or ah.sellName)
        Add("ahPost", name, math.max(1, tonumber(stacks) or 1))
        spend.Tag("Auction deposits", nil, function(amt) Add("ahDep", name, amt); spend.Det("Auction deposits", name, amt, 1); Pr("PrDeposit", name, amt) end)
    end
    function ah.IDItem(id) -- an auction's item ID
        local ok, v = pcall(function() local info = C_AuctionHouse.GetAuctionInfoByID(id); return info and info.itemKey and info.itemKey.itemID end)
        return ok and v or nil
    end
    -- counted once its gold leaves: a buy or bid that fails (somebody was faster) leaves nothing behind
    local function Paid(price, onTake)
        spend.Tag("Auction purchases", price and price > 0 and price or nil, onTake)
        spend.tags[#spend.tags].once = true -- raising your own bid can cost less than the price: nothing more follows
    end
    function ah.Bought(name, count, price, id)
        spend.NoteItem(name, id)
        name = Name(name)
        Paid(price, function(amt) Add("ahBuy", name, amt); Add("ahBuyN", name, tonumber(count) or 1); Pr("PrBuy", id or name, tonumber(count) or 1, amt) end)
    end
    -- bids are settled within 2 days on any auction length, and their mail waits up to 30 days; drop ones never counted
    function ah.PruneBids()
        local cut = time() - 33 * 86400
        for i = #db.ahBids, 1, -1 do
            if (db.ahBids[i].t or 0) < cut then table.remove(db.ahBids, i) end
        end
    end
    -- a buyout is a buy at once; a plain bid waits for the "won" or "outbid" mail
    function ah.Bid(list, index, bid)
        ah.PruneBids()
        local name, _, count, buyout
        if GetAuctionItemInfo then
            local r = { GetAuctionItemInfo(list, index) }
            name, count, buyout = r[1], r[3], r[10]
        end
        bid = tonumber(bid) or 0
        if buyout and buyout > 0 and bid >= buyout then return ah.Bought(name, count or 1, bid) end
        ah.BidPlaced(name, count, bid)
    end
    -- the newer auction house: a bid under the buyout price is a plain bid; anything SST can't tell counts as a buy
    function ah.BidByID(id, bid)
        local name = ah.IDName(id)
        spend.NoteItem(name, ah.IDItem(id)) -- the "won" mail comes with a name only
        local ok, info = pcall(function() return C_AuctionHouse.GetAuctionInfoByID(id) end)
        info = ok and type(info) == "table" and info or nil
        local buyout = info and spend.Num(info.buyoutAmount) or 0 -- 0: no buyout, bids only
        bid = spend.Num(bid)
        if name and info and bid and bid > 0 and (buyout <= 0 or bid < buyout) then
            ah.PruneBids()
            return ah.BidPlaced(name, spend.Num(info.quantity), bid)
        end
        ah.Bought(name, math.max(1, info and spend.Num(info.quantity) or 1), bid, ah.IDItem(id))
    end
    function ah.BidPlaced(name, count, bid)
        Paid(bid, function()
            table.insert(db.ahBids, { name = Name(name), amount = bid, count = count or 1, t = time() })
            for i = #db.ahBids, 51, -1 do table.remove(db.ahBids, 1) end
        end)
    end
    function ah.Cancelled(name)
        name = Name(name)
        Add("ahCan", name, 1)
        spend.Tag("Auction cancel fees", nil, function(amt) Add("ahDep", name, amt); spend.Det("Auction cancel fees", name, amt, 1); Pr("PrDeposit", name, amt, true) end)
        Pr("PrLost", name)
    end
    local function PopBid(name, amt) -- the bid of that amount, else the oldest
        for i, b in ipairs(db.ahBids) do
            if b.name == name and b.amount == amt then return table.remove(db.ahBids, i) end
        end
        for i, b in ipairs(db.ahBids) do
            if b.name == name then return table.remove(db.ahBids, i) end
        end
    end
    -- auction mail is counted when you take its gold or item
    function ah.Mail(i)
        if not GetInboxHeaderInfo or not db then return end
        local _, _, _, subject, money, _, daysLeft = GetInboxHeaderInfo(i)
        if type(subject) ~= "string" or not spend.Seen(subject) then return end
        -- the same mail seen twice (two hooks for one take) counts once; two identical mails (same item
        -- expiring together) are told apart by their place in the inbox, which is only reused after it updates
        -- (not by its gold: that can already read 0 on the second call)
        local key = i .. "|" .. subject .. "|" .. tostring(math.floor(tonumber(daysLeft) or 0))
        local now = GetTime()
        -- an expired or won auction can be tried again much later (bags full the first time): still that one mail
        if ah.seen[key] and now - ah.seen[key] < ((subject:match(ah.EXPIRED) or subject:match(ah.WON)) and 120 or 5) then return end
        ah.seen[key] = now
        local item = subject:match(ah.SOLD)
        if item then
            local itype, iname, dep, cut, cnt
            if GetInboxInvoiceInfo then
                local inv = { GetInboxInvoiceInfo(i) }
                itype, iname, dep, cut, cnt = inv[1], inv[2], inv[6], inv[7], inv[11]
            end
            local name = Name(itype == "seller" and iname or item)
            money = tonumber(money) or 0
            if money <= 0 then money = spend.SnapMoney(subject, i) or 0 end -- read after the take: the inbox seen before it
            Each(function(t)
                AddTo(t.ahSold, name, money)
                AddTo(t.ahSoldN, name, 1)
                t.ahCut = (t.ahCut or 0) + (tonumber(cut) or 0)
            end)
            Pr("PrSold", name, spend.Seen(cnt) and tonumber(cnt) or nil, money, spend.Seen(dep) and tonumber(dep) or 0)
            return
        end
        item = subject:match(ah.EXPIRED)
        if item then Pr("PrLost", Name(item)); return Add("ahExp", Name(item), 1) end
        item = subject:match(ah.OUTBID)
        if item then
            money = spend.Num(money) or 0
            PopBid(Name(item), money > 0 and money or spend.SnapMoney(subject, i))
            Each(function(t) t.ahOutbid = (t.ahOutbid or 0) + 1 end)
            return
        end
        item = subject:match(ah.REMOVED)
        if item then -- with gold: your bid back, the seller canceled (without: your own auction)
            money = spend.Num(money) or 0
            if money > 0 then PopBid(Name(item), money) end
            return
        end
        item = subject:match(ah.WON)
        if item then
            local kind, paid, buyout, _
            if GetInboxInvoiceInfo then kind, _, _, paid, buyout = GetInboxInvoiceInfo(i) end
            paid, buyout = spend.Num(paid), spend.Num(buyout)
            if not spend.Seen(kind) or kind ~= "buyer" then paid = nil end
            if paid and paid > 0 and paid == buyout then return end -- bought out: counted when you bought it
            local b = PopBid(Name(item), paid)
            if b then
                Add("ahBuy", b.name, b.amount)
                Add("ahBuyN", b.name, b.count)
                Pr("PrBuy", b.name, b.count, b.amount)
            end
        end
    end
    function ah.Totals(seg)
        return Sum(seg.ahSold), Sum(seg.ahBuy), Sum(seg.ahDep), Sum(seg.ahSoldN), Sum(seg.ahExp) + Sum(seg.ahCan)
    end
end

-- a mail's attachments when they're all one kind of item: its ID and how many (else nil)
function spend.MailOneItem(i)
    if not GetInboxItem then return nil end
    local id, n = nil, 0
    for a = 1, ATTACHMENTS_MAX_RECEIVE or 16 do
        local ok, _, aid, _, cnt = pcall(GetInboxItem, i, a)
        if ok and aid and spend.Seen(aid) then
            if id and aid ~= id then return nil end
            id, n = aid, n + (spend.Seen(cnt) and tonumber(cnt) or 1)
        end
    end
    if id then return id, math.max(1, n) end
end
function spend.Install()
    if spend.done then return end
    spend.done = true
    -- auction house: posting deposits vs buying
    -- (each also feeds the Auction house row: deposits, buys and cancels per item)
    local ah = spend.ah
    -- remember the item put in the auction slot (the slot can be empty again by the time the post goes through)
    spend.Hook("RepairAllItems", function(guild) spend.repairAt = GetTime(); spend.Try("net gold", spend.RepairAsked, guild) end)
    spend.Hook("TakeTaxiNode", function(index) spend.FlightTaken(index) end)
    -- flights a talk option starts, not the flight map (druids in Moonglade): see spend.GossipPicked
    -- an option ID and a place in the list are different numbers: kept apart ("o" / "i") so keys stay stable
    local function ByID(opt) pcall(spend.GossipPicked, opt, "o") end
    local function ByIndex(opt) pcall(spend.GossipPicked, opt, "i") end
    spend.Hook("SelectGossipOption", ByIndex)
    spend.HookIn(C_GossipInfo, "SelectOption", ByID)
    spend.HookIn(C_GossipInfo, "SelectOptionByIndex", ByIndex)
    -- who you're talking to, noted when the talk window opens (by the time an option is picked it may be closed)
    local talk = CreateFrame("Frame")
    pcall(talk.RegisterEvent, talk, "GOSSIP_SHOW")
    talk:SetScript("OnEvent", function() pcall(spend.GossipShown) end)
    -- the second argument is how many you asked for (Create All, or the number box); it feeds the crafting bar
    spend.Hook("DoTradeSkill", function(index, n) spend.CraftStart(GetTradeSkillInfo and (GetTradeSkillInfo(index)), "trade", index, n) end)
    spend.Hook("DoCraft", function(index) spend.CraftStart(GetCraftInfo and (GetCraftInfo(index)), "craft", index) end)
    -- the WoW Forever client crafts through C_TradeSkillUI (Create / Create All, enchanting an item)
    local function Recipe(recipeID, n)
        local ok, err = pcall(function() spend.CraftStart(recipeID and SpellName(recipeID), "recipe", recipeID, n) end)
        if not ok then spend.Oops("crafting", err) end
    end
    spend.HookIn(C_TradeSkillUI, "CraftRecipe", Recipe)
    spend.HookIn(C_TradeSkillUI, "CraftEnchant", function(recipeID) Recipe(recipeID) end) -- one enchant at a time
    spend.Hook("ClickAuctionSellItemButton", function()
        local name = GetAuctionSellItemInfo and GetAuctionSellItemInfo()
        if name then ah.sellName = name end
    end)
    spend.Hook("PostAuction", function(_, _, _, _, stacks) ah.Posted(nil, stacks) end)
    spend.Hook("StartAuction", function(_, _, _, _, stacks) ah.Posted(nil, stacks) end)
    spend.HookIn(C_AuctionHouse, "PostItem", function(loc) ah.Posted(ah.LocName(loc), 1) end)
    spend.HookIn(C_AuctionHouse, "PostCommodity", function(loc) ah.Posted(ah.LocName(loc), 1) end)
    spend.Hook("PlaceAuctionBid", function(list, index, bid) ah.Bid(list, index, bid) end)
    spend.HookIn(C_AuctionHouse, "PlaceBid", function(id, bid) ah.BidByID(id, bid) end)
    spend.HookIn(C_AuctionHouse, "ConfirmCommoditiesPurchase", function(itemID, qty)
        ah.Bought(GetItemInfo and GetItemInfo(itemID), qty, nil, itemID)
    end)
    spend.Hook("CancelAuction", function(index)
        ah.Cancelled(GetAuctionItemInfo and GetAuctionItemInfo("owner", index))
    end)
    spend.HookIn(C_AuctionHouse, "CancelAuction", function(id) ah.Cancelled(ah.IDName(id)) end)
    -- mail: postage, gold sent to someone, and paying for COD items
    spend.sendN = 0
    -- the gold put on a mail: the mailbox (or a mail addon) sets it just before sending, and after the send the game
    -- can already read 0, so the amount set is remembered too
    spend.Hook("SetSendMailMoney", function(c)
        if spend.Seen(c) then spend.sendMoney, spend.sendMoneyAt = tonumber(c), GetTime() end
    end)
    spend.Hook("SendMail", function(to)
        spend.sendN = spend.sendN + 1 -- each send's tags carry its number: a failure drops only its own
        -- "Bob " and "Bob" are the same character: trimmed once, so the alt check and "Gold sent to" agree
        if type(to) == "string" and not (issecretvalue and issecretvalue(to)) then to = (to:gsub("^%s+", ""):gsub("%s+$", "")) end
        local sent = GetSendMailMoney and GetSendMailMoney()
        sent = spend.Seen(sent) and tonumber(sent) or 0
        if sent <= 0 and spend.sendMoney and GetTime() - (spend.sendMoneyAt or 0) < 10 then sent = spend.sendMoney end
        spend.sendMoney = nil
        if sent > 0 then
            -- "Gold sent to" is written only when the gold really leaves your bags: a send that
            -- fails (wrong name, full mailbox) costs nothing and leaves no line behind
            -- to one of your own characters: a transfer (not counted unless you turn it on)
            local alt = spend.IsAlt(to)
            spend.Tag(alt and "Gold mailed to your characters" or "Gold mailed", sent, function(take) pcall(spend.MailSent, to, take) end)
            spend.tags[#spend.tags].send = spend.sendN
            spend.tags[#spend.tags].untilT = GetTime() + 15 -- a slow server still finds it
        end
        spend.Tag("Mail postage")
        spend.tags[#spend.tags].send = spend.sendN
        spend.sendOpen, spend.sendAt = spend.sendN, GetTime()
    end)
    -- a send that failed (wrong name, full mailbox): its tags go, so the next send's gold isn't booked to it
    do
        local f = CreateFrame("Frame")
        pcall(f.RegisterEvent, f, "MAIL_FAILED")
        pcall(f.RegisterEvent, f, "MAIL_SEND_SUCCESS")
        -- MAIL_FAILED also fires for inbox errors (bags full, item unique): those come with the item's ID, or
        -- right after you took something from the inbox while the send was already waiting. They leave the send alone.
        local function Drop(itemID)
            local open = spend.sendOpen
            if not open then return end
            if spend.Seen(itemID) and itemID then return end
            local took = spend.inboxTakeAt
            if took and took >= (spend.sendAt or 0) and GetTime() - took < 2 then return end
            spend.sendOpen = nil
            local keep = {}
            for _, t in ipairs(spend.tags) do if t.send ~= open then keep[#keep + 1] = t end end
            spend.tags = keep
        end
        -- a frame later: a failure the client spots itself can fire before the send's own tags are added
        f:SetScript("OnEvent", function(_, event, itemID)
            if event == "MAIL_SEND_SUCCESS" then spend.sendOpen = nil return end
            if C_Timer and C_Timer.After then C_Timer.After(0, function() Drop(itemID) end) else Drop(itemID) end
        end)
    end
    local function COD(i)
        if not GetInboxHeaderInfo then return end
        local _, _, sender, subject, _, cod = GetInboxHeaderInfo(i)
        cod = spend.Seen(cod) and tonumber(cod) or 0
        local snap = spend.mail.codAt and spend.mail.codAt[i]
        if cod <= 0 and snap then cod = snap.cod end -- already reads 0: the price the inbox showed before
        if cod > 0 then
            -- one payment seen by two hooks (Open All takes the item and the mail): tagged once
            local key = i .. "|" .. tostring(spend.Seen(subject) and subject or (snap and snap.subject))
            spend.codSeen = spend.codSeen or {}
            if spend.codSeen[key] and GetTime() - spend.codSeen[key] < 5 then return end
            spend.codSeen[key] = GetTime()
            -- written only when the gold really leaves your bags (a COD you can't afford is refused)
            local ok, what = pcall(spend.MailCODName, i)
            local codID, codN = spend.MailOneItem(i) -- what you paid for: only when it's one kind of item
            if spend.IsAlt(sender) then codID = nil end -- from your own character: what it cost is already known
            spend.Tag("COD payments", cod, function(take)
                pcall(spend.MailCOD, ok and what or "COD item", take)
                if codID then ah.Pr("PrBuy", codID, codN, take) end
            end)
        end
    end
    spend.Hook("TakeInboxItem", function(i, a) spend.inboxTakeAt = GetTime(); spend.Try("mail", COD, i); ah.Mail(i); pcall(spend.MailIn, i, a, false) end)
    spend.Hook("AutoLootMailItem", function(i) spend.inboxTakeAt = GetTime(); spend.Try("mail", COD, i); ah.Mail(i); pcall(spend.MailIn, i, nil, true) end)
    -- gold only: items still attached are counted when they are taken
    spend.Hook("TakeInboxMoney", function(i) spend.inboxTakeAt = GetTime(); ah.Mail(i); pcall(spend.MailIn, i, nil, true, true) end)
    -- a returned mail's gold leaves the inbox but never reaches you: the inbox check skips it
    spend.Hook("ReturnInboxItem", function(i) pcall(spend.MailReturned, i) end)
    -- flights, bank and stable slots
    spend.Hook("TakeTaxiNode", function(i)
        local ok, route = pcall(spend.FlightRoute, i)
        spend.Tag("Flight paths", nil, function(take) if ok and route then spend.Det("Flight paths", route, take, 1) end end)
    end)
    -- vendors and trainers: what each gold change bought or sold (Net gold details)
    spend.Hook("BuyMerchantItem", function(i, n) spend.Try("net gold", spend.VendorBuy, i, n) end)
    spend.Hook("BuybackItem", function(i) spend.Try("net gold", spend.VendorBuyback, i) end)
    spend.Hook("UseContainerItem", function(b, sl) spend.Try("net gold", spend.VendorSell, b, sl) end)
    spend.HookIn(C_Container, "UseContainerItem", function(b, sl) spend.Try("net gold", spend.VendorSell, b, sl) end)
    spend.HookIn(C_MerchantFrame, "SellAllJunkItems", function() pcall(spend.SellJunk) end)
    spend.Hook("BuyTrainerService", function(i) spend.Try("net gold", spend.TrainerBuy, i) end)
    spend.Hook("PurchaseSlot", function() spend.Tag("Bank slots") end)
    spend.HookIn(C_Bank, "PurchaseBankTab", function() spend.Tag("Bank slots") end)
    spend.Hook("BuyStableSlot", function() spend.Tag("Stable slots") end)
    spend.Hook("ConfirmTalentWipe", function() spend.Tag("Talent resets") end)
    spend.Hook("BuyGuildCharter", function() spend.Tag("Guild charter") end)
    spend.Hook("BuyPetition", function() spend.Tag("Guild charter") end)
end
-- Mail from players (and anything that isn't auction house mail), kept apart from auction
-- sales: gold by sender, items with count and value (for reference, never added to loot),
-- COD paid per item and gold sent per person. Shown by clicking it under Net gold > Gained.
spend.mail = { seen = {}, kind = nil, kindAt = 0, pending = {} }
-- one of your own characters (any that has logged in with SST, on this account): mail to and from
-- them is a transfer. "Name" means your realm; "Name-Realm" another one (spaces and case ignored).
function spend.IsAlt(who)
    if type(who) ~= "string" or who == "" or (issecretvalue and issecretvalue(who)) then return false end
    -- a name can come as "Dot", "Dot-Wrld" or "Dot Wrld" (this client gives characters a second name)
    local function Norm(r) return (r or ""):gsub("[%s%-']", ""):lower() end
    local name, second = who:match("^([^%-%s]+)[%-%s]+(.+)$")
    name = (name or who):lower()
    local acct = SimpleSessionTrackerAccountDB
    for key, c in pairs(acct and acct.chars or {}) do
        local n = (type(c) == "table" and c.name) or key:match("^[^%-]+")
        -- the second name, once that character has logged in with this version; before that, the first name alone
        local cs = type(c) == "table" and c.second
        -- no second name saved: on normal clients the key holds the realm ("Name-Realm"; yours when the name has
        -- none). A name with a space ("Dot Wrld", this client) has a second name, not a realm: first name alone.
        if not cs and not who:find("%s") then
            local kr = key:match("^[^%-]+%-(.+)$")
            if kr and kr ~= "" and kr ~= "?" then
                if Norm(kr) ~= Norm(second or GetRealmName()) then n = nil end
            end
        end
        if type(n) == "string" and n:lower() == name and (not second or not cs or Norm(cs) == Norm(second)) then return true end
    end
    return false
end
do
    local m = spend.mail
    local function Visible(v) return v ~= nil and not (issecretvalue and issecretvalue(v)) end
    local function Tbl(t, key) t[key] = t[key] or {}; return t[key] end
    -- auction house mail: an invoice, or a subject the auction house uses
    -- An auction mail's subject and invoice can load a moment after the inbox shows it (the item's name comes
    -- from the server), so a sender seen with an invoice is remembered: gold from them is the auction house's.
    m.ahWho = {}
    local function IsAH(i, subject, sender)
        if GetInboxInvoiceInfo and GetInboxInvoiceInfo(i) then
            if Visible(sender) then m.ahWho[sender] = true end
            return true
        end
        if Visible(sender) and m.ahWho[sender] then return true end
        if type(subject) ~= "string" then return false end
        local ah = spend.ah
        for _, p in ipairs({ ah.SOLD, ah.EXPIRED, ah.OUTBID, ah.WON, ah.REMOVED, ah.PENDING }) do
            if p and subject:match(p) then return true end
        end
        return false
    end
    function spend.MailKind(i, sender, subject, money)
        local ahMail = IsAH(i, subject, sender)
        local refund = ahMail and type(subject) == "string" and ((spend.ah.OUTBID and subject:match(spend.ah.OUTBID))
            or (spend.ah.REMOVED and subject:match(spend.ah.REMOVED) and (tonumber(money) or 0) > 0)) -- a bid back when the seller cancels
        return (refund and "refund") or (ahMail and "ah") or (spend.IsAlt(sender) and "alt" or "player")
    end
    -- The inbox itself says which mail's gold left: each MAIL_INBOX_UPDATE is compared with the last one,
    -- and a mail whose gold is gone (taken, by any addon or click) is put in m.left with its kind.
    m.left = {}
    function spend.MailSnap()
        if not (GetInboxNumItems and GetInboxHeaderInfo) then return end
        local cur, now = {}, GetTime()
        m.codAt = {} -- each place's COD price, in case it reads 0 once you pay it
        for i = 1, (GetInboxNumItems() or 0) do
            local _, _, sender, subject, money, cod = GetInboxHeaderInfo(i)
            if Visible(cod) and (tonumber(cod) or 0) > 0 then m.codAt[i] = { cod = tonumber(cod), subject = subject } end
            money = Visible(money) and tonumber(money) or 0
            if money > 0 and Visible(sender) and Visible(subject) then
                local sig = tostring(sender) .. "|" .. tostring(subject) .. "|" .. money
                local e = cur[sig] or { n = 0, v = money, kind = spend.MailKind(i, sender, subject, money), who = sender, subject = subject }
                e.n = e.n + 1
                e.at = e.at or {}; e.at[i] = true -- where it sits in the inbox
                cur[sig] = e
            end
        end
        for n = #m.left, 1, -1 do if now - m.left[n].t > 30 then table.remove(m.left, n) end end
        for _, list in ipairs({ m.booked, m.returned }) do
            for n = #list, 1, -1 do if now - list[n].t > 30 then table.remove(list, n) end end
        end
        local function Used(list, key, val) -- this gone mail is one we already know about: use that note up
            for n, x in ipairs(list) do if x[key] == val then table.remove(list, n) return true end end
        end
        -- a mail whose subject just loaded is the same mail under a new name, not one that left: for each gold
        -- amount, mails that weren't in the last look cancel out as many that are "gone"
        local fresh = {}
        for sig, e in pairs(cur) do
            local more = e.n - (m.snap and m.snap[sig] and m.snap[sig].n or 0)
            if more > 0 then fresh[e.v] = (fresh[e.v] or 0) + more end
        end
        for sig, e in pairs(m.snap or {}) do
            for _ = 1, e.n - (cur[sig] and cur[sig].n or 0) do
                if (fresh[e.v] or 0) > 0 then fresh[e.v] = fresh[e.v] - 1
                elseif not (Used(m.returned, "sig", sig) or Used(m.booked, "v", e.v)) then
                    local kind = e.kind -- what it was when you took it beats what an earlier look made of it
                    for _, p in ipairs(m.pending) do -- (not another mail from them with the same gold)
                        if p.v == e.v and p.who == e.who and not (p.subject ~= e.subject and m.snap[p.sig]) then kind = p.kind or kind break end
                    end
                    if kind == "player" and m.ahWho[e.who] then kind = "ah" end
                    m.left[#m.left + 1] = { v = e.v, kind = kind, t = now, who = e.who }
                end
            end
        end
        m.snap = cur
    end
    m.booked, m.returned = {}, {}
    function spend.MailReturned(i)
        local _, _, sender, subject, money = GetInboxHeaderInfo(i)
        money = Visible(money) and tonumber(money) or 0
        if money > 0 and Visible(sender) and Visible(subject) then
            m.returned[#m.returned + 1] = { sig = tostring(sender) .. "|" .. tostring(subject) .. "|" .. money, t = GetTime() }
        end
    end
    function spend.MailSnapReset() m.snap = nil end -- mailbox opened or closed: the next update is a fresh start
    -- a mail's gold as the inbox showed it before it was taken: by its subject and place, else its subject
    function spend.SnapMoney(subject, i)
        local any
        for _, e in pairs(m.snap or {}) do
            if e.subject == subject then
                if e.at and e.at[i] then return e.v end
                any = any or e.v
            end
        end
        return any
    end
    -- takeMoney: this call also takes the gold (TakeInboxMoney, or AutoLootMailItem taking everything).
    -- noItems: gold only (TakeInboxMoney), so items still attached aren't counted twice.
    function spend.MailIn(i, attach, takeMoney, noItems)
        if not GetInboxHeaderInfo or not db then return end
        local _, _, sender, subject, money, _, daysLeft, itemCount = GetInboxHeaderInfo(i)
        if not Visible(subject) or not Visible(money) then return end
        local ahMail = IsAH(i, subject, sender)
        m.kind, m.kindAt = spend.MailKind(i, sender, subject, money), GetTime() -- names the gold that lands next
        m.who = Visible(sender) and sender or nil
        if not ((tonumber(money) or 0) > 0) then m.kind = nil end -- a mail with no gold can't name any
        -- remember each mail's gold and kind: with Open All the next mail is taken before this gold
        -- lands, so the gold is matched by its amount, not by whichever mail was touched last
        local amount = tonumber(money) or 0
        if takeMoney and amount > 0 then
            local now, dup = GetTime(), false
            for n = #m.pending, 1, -1 do
                local p = m.pending[n]
                if now - p.t > 30 then table.remove(m.pending, n)
                elseif p.i == i and p.v == amount and now - p.t < 2 then dup = true end -- one take seen by two hooks
            end
            if not dup then m.pending[#m.pending + 1] = { v = amount, kind = m.kind, t = now, who = m.who, i = i,
                subject = subject, sig = tostring(m.who) .. "|" .. subject .. "|" .. amount } end
        end
        if ahMail then return end
        sender = Visible(sender) and sender or "Unknown"
        local key = i .. "|" .. tostring(sender) .. "|" .. subject .. "|" .. tostring(math.floor(tonumber(daysLeft) or 0)) .. "|" .. tostring(attach) .. "|" .. tostring(noItems)
        local now = GetTime()
        if m.seen[key] and now - m.seen[key] < 5 then return end
        for k, t in pairs(m.seen) do if now - t >= 5 then m.seen[k] = nil end end -- keep it small
        m.seen[key] = now
        money = tonumber(money) or 0
        local items = {}
        if GetInboxItem and not noItems and (tonumber(itemCount) or 0) > 0 then
            local first, last = attach or 1, attach or (ATTACHMENTS_MAX_RECEIVE or 16)
            for a = first, last do
                local name, _, _, count = GetInboxItem(i, a)
                if Visible(name) and name then
                    local link = GetInboxItemLink and GetInboxItemLink(i, a)
                    local p = link and spend.ItemValue(link) or 0
                    count = tonumber(count) or 1
                    items[#items + 1] = { name, count, (p or 0) * count }
                end
            end
        end
        Each(function(t)
            for _, it in ipairs(items) do
                AddTo(Tbl(t, "mailItemN"), it[1], it[2])
                AddTo(Tbl(t, "mailItemV"), it[1], it[3])
            end
        end)
    end
    function spend.MailCODName(i) -- read when you take it: the mail list can shift before the gold leaves
        local _, _, _, subject = GetInboxHeaderInfo(i)
        local name = GetInboxItem and GetInboxItem(i, 1)
        return (Visible(name) and name) or (Visible(subject) and subject) or "COD item"
    end
    function spend.MailCOD(what, cod)
        Each(function(t) AddTo(Tbl(t, "mailCOD"), what, cod) end)
    end
    function spend.MailSent(to, sent)
        to = (Visible(to) and type(to) == "string" and to ~= "") and to or "Someone"
        to = to:gsub("^%s+", ""):gsub("%s+$", ""):gsub("^%l", string.upper) -- "dot" and "Dot" are one line
        Each(function(t) AddTo(Tbl(t, "mailSent"), to, sent) end)
    end
    -- gold taken from the mailbox: the mail whose gold matches this amount, else the last mail
    -- touched (a player's within 5 seconds), else auction sales
    local function Label(kind)
        return (kind == "player" and "Mail from players") or (kind == "alt" and "Mail from your characters")
            or (kind == "refund" and "Outbid refunds") or (kind == "ah" and "Auction sales") -- a refund evens out the bid's cost
            or "Other mail" -- gold from a mail SST couldn't place
    end
    -- gold from a player's (or your own character's) mail, by sender: written once the gold has landed
    local function GoldIn(kind, who, v)
        if (kind == "player" or kind == "alt") and Visible(who) and type(who) == "string" and who ~= "" then
            Each(function(t) AddTo(Tbl(t, "mailGold"), who, v) end)
        elseif kind == nil then
            spend.Det("Other mail", (Visible(who) and type(who) == "string" and who ~= "" and who) or "Unknown sender", v, 1)
        end
    end
    -- the parts of one money change from the mailbox, as { label, amount } pairs: the mail whose gold
    -- matches it; or several mails whose gold adds up to it (Open All can land two at once); else the
    -- last mail touched (a player's within 5 seconds), else auction sales
    local function Drop(list, v) -- the same mail can be in both lists: once matched, out of both
        for n, p in ipairs(list) do if p.v == v then table.remove(list, n) return true end end
        -- matched from a take before the inbox showed it gone: when it does, it isn't new gold
        if list == m.left then m.booked[#m.booked + 1] = { v = v, t = GetTime() } end
    end
    local function Match(list, other, delta)
        for n, p in ipairs(list) do
            if p.v == delta then
                table.remove(list, n); Drop(other, p.v)
                GoldIn(p.kind, p.who, delta)
                return { { Label(p.kind), delta } }
            end
        end
        -- several mails' gold in one change (Open All): the set of waiting mails that adds up to it
        -- (any of them, not just the first few: one leftover can't block the rest; capped at 12 to stay cheap)
        local n = math.min(#list, 12)
        local base = #list - n -- the newest 12: older ones are likelier leftovers
        for mask = 1, 2 ^ n - 1 do
            local sum, bit, k = 0, mask, 1
            while bit > 0 and sum <= delta do -- too much already: on to the next set
                local odd = bit % 2
                if odd == 1 then sum = sum + list[base + k].v end
                bit, k = (bit - odd) / 2, k + 1
            end
            if bit == 0 and sum == delta then
                local pick = {} -- two or more: a single mail with this amount was matched above
                bit = mask
                for j = 1, n do
                    if bit % 2 == 1 then pick[#pick + 1] = base + j end
                    bit = math.floor(bit / 2)
                end
                local parts = {}
                for j = #pick, 1, -1 do
                    local p = table.remove(list, pick[j])
                    Drop(other, p.v)
                    GoldIn(p.kind, p.who, p.v)
                    table.insert(parts, 1, { Label(p.kind), p.v })
                end
                return parts
            end
        end
    end
    -- final: no more waiting for the inbox; the last mail touched (a player's within 5 seconds), else auction sales.
    -- Not final and nothing matched: nil, and the caller asks again once the inbox has updated.
    function spend.MailIncomeParts(delta, final, guessOnly)
        local now = GetTime()
        if guessOnly then -- no details written: the real answer comes a moment later
            if m.kind and now - m.kindAt < 5 then return { { Label(m.kind), delta } } end
            return { { "Other mail", delta } }
        end
        for n = #m.pending, 1, -1 do if now - m.pending[n].t > 30 then table.remove(m.pending, n) end end
        for n = #m.left, 1, -1 do if now - m.left[n].t > 30 then table.remove(m.left, n) end end
        local parts = Match(m.left, m.pending, delta) or Match(m.pending, m.left, delta)
        if parts then return parts end
        if not final and C_Timer and C_Timer.After then return nil end
        local kind = m.kind and now - m.kindAt < 5 and m.kind or nil
        GoldIn(kind, kind and m.who, delta)
        return { { Label(kind), delta } }
    end
end
local INC_LABEL = { merchant = "Vendor sales", auction = "Auction house", trade = "Trades" }
local lastMoney, lastRepairCost, questPending = nil, nil, 0
local moneyCtx, ctxOpen, ctxUntil = nil, false, 0
local combatStart
-- a fight that's still going when t is done (a cleared run, a level, a reset) or at a /reload: its time so far.
-- When the fight ends, only what's still counting gets it. open: the fight itself is counted later, when it ends
-- (after the /reload, on the next level or day)
function spend.FightPart(t, open)
    if not combatStart or t.outsideSince or t.waiting then return end
    local d = GetTime() - combatStart
    if not spend.IsLife(t) then d = math.max(0, d - (spend.fightOff or 0)) end
    t.combat = t.combat + math.min(d, math.max(0, t.elapsed - t.combat))
    if not open then t.fights = t.fights + 1 end
end

local function SumTbl(tbl)
    local n = 0
    for _, v in pairs(tbl) do n = n + v end
    return n
end

local function NetOf(seg)
    if seg.net then return seg.net end -- account summaries store it directly
    return SumTbl(seg.inc or {}) - SumTbl(seg.exp or {})
end

local function SignedMoney(c, short)
    if c < 0 then return "|cffff6666-|r" .. Money(-c, short) end
    return "|cff66ff66+|r" .. Money(c, short)
end

function spend.RepairCost() -- nil: the game hides it now
    local v = GetRepairAllCost()
    if issecretvalue and issecretvalue(v) then return nil end
    return v or 0
end
local function SetMoneyContext(ctx, open)
    if open then
        -- a trade while the mailbox or a vendor is open: that window is still there once the trade is done
        if ctx ~= "trade" then spend.ctxUnder = nil elseif ctxOpen and moneyCtx ~= "trade" then spend.ctxUnder = moneyCtx end
        moneyCtx, ctxOpen = ctx, true
        if ctx == "merchant" and GetRepairAllCost then lastRepairCost = spend.RepairCost() end
    elseif moneyCtx == ctx or (spend.ctxUnder == ctx and not ctxOpen and GetTime() >= ctxUntil) then
        if spend.ctxUnder == ctx then spend.ctxUnder, moneyCtx = nil, ctx end
        ctxOpen, ctxUntil = false, GetTime() + 2 -- the charge can land just after the window closes
    elseif spend.ctxUnder == ctx then
        spend.ctxUnder = nil
    end
end

-- XP from level i to i + 1 (Classic curve, which Forever keeps: 4,084,700 XP from 1 to 60)
spend.LEVEL_XP = { 400, 900, 1400, 2100, 2800, 3600, 4500, 5400, 6500, 7600, 8800, 10100, 11400, 12900, 14400, 16000,
    17700, 19400, 21300, 23200, 25200, 27300, 29400, 31700, 34000, 36400, 38900, 41400, 44300, 47400, 50800, 54500, 58600,
    62800, 67100, 71600, 76100, 80800, 85700, 90700, 95800, 101000, 106300, 111800, 117500, 123200, 129100, 135100, 141200,
    147500, 153900, 160400, 167100, 173900, 180800, 187900, 195000, 202300, 209800 } -- XP from level i to i + 1
-- Rested XP: where it runs out (the level and how far into it, even past this level, like the XP bar's blue
-- marker) and how big the pool is in levels.
function spend.RestedInfo(rested)
    local lvl, cur, max = UnitLevel("player"), UnitXP("player"), UnitXPMax("player")
    if not (lvl and cur and max and max > 0) then return end
    if issecretvalue and (issecretvalue(cur) or issecretvalue(max)) then return end
    local scale = spend.LEVEL_XP[lvl] and max / spend.LEVEL_XP[lvl] or 1 -- the game's level size vs the table
    local pos, size, top = cur + rested, max, MaxLevel()
    while pos >= size and lvl + 1 < top do
        pos, lvl = pos - size, lvl + 1
        size = (spend.LEVEL_XP[lvl] or size / scale) * scale
    end
    local pool = string.format("%.2f levels", rested / max)
    if pos >= size then return "level " .. top, pool end
    return "level " .. lvl .. ", " .. math.floor(pos / size * 100) .. "% in", pool
end
-- Time to max level, shared by the XP and Time tooltips. XP left = the rest of this level plus every level after
-- it (spend.LEVEL_XP, scaled if the game's number for your level differs). The suggested pace (spend.XpGoalFor)
-- rises with level; your speed = your XP vs the suggested pace at the levels you earned it, from the last 7 days
-- (2 hours or more), else lifetime or all saved days. Your time = the suggested time at your speed.
-- Returns nil at max level or when hidden; else left, suggested secs, and (after an hour of play) your secs,
-- your XP per hour, your speed (1 = the suggested pace) and where the pace came from.
-- With xpIn/secIn/srcIn (and minSec) it uses that pace instead (this session, lifetime).
function spend.ToMax(xpIn, secIn, srcIn, minSec)
    local lvl, cur, max, top = UnitLevel("player"), UnitXP("player"), UnitXPMax("player"), MaxLevel()
    local S = issecretvalue
    if S and (S(lvl) or S(cur) or S(max)) then return end
    if type(lvl) ~= "number" or lvl >= top or type(max) ~= "number" or max <= 0 then return end
    local T = spend.LEVEL_XP
    local scale = T[lvl] and max / T[lvl] or 1
    local function Need(l) return (T[l] or T[#T]) * scale end
    local Bench = spend.XpGoalFor
    cur = cur or 0
    local left, benchLeft = max - cur, (max - cur) / Bench(lvl)
    for l = lvl + 1, top - 1 do left, benchLeft = left + Need(l), benchLeft + Need(l) / Bench(l) end
    local xp, sec, src = 0, 0, "last 7 days"
    if xpIn then xp, sec, src = xpIn, secIn or 0, srcIn else
    for i = 0, 6 do
        local d = db.days and db.days[date("%Y-%m-%d", spend.Noon() - i * 86400)]
        if d then xp, sec = xp + (d.xp or 0), sec + (d.elapsed or 0) end
    end
    if sec < 7200 then
        xp, sec, src = 0, 0, "all saved days"
        local acct = SimpleSessionTrackerAccountDB
        if acct and acct.lifetime == true and db.life and (db.life.elapsed or 0) > 0 then
            xp, sec, src = db.life.xp or 0, db.life.elapsed, "lifetime"
        else
            for _, d in pairs(db.days or {}) do xp, sec = xp + (d.xp or 0), sec + (d.elapsed or 0) end
        end
    end
    end
    if sec < (minSec or 3600) or xp <= 0 then return left, benchLeft * 3600 end
    -- the suggested time for the XP you earned, counted back from now through the levels you earned it at
    local benchPast, rest, l = 0, xp, lvl
    local take = math.min(rest, cur)
    benchPast, rest = take / Bench(lvl), rest - take
    while rest > 0 and l > 1 do
        l = l - 1
        take = math.min(rest, Need(l))
        benchPast, rest = benchPast + take / Bench(l), rest - take
    end
    if rest > 0 then benchPast = benchPast + rest / Bench(1) end
    local speed = math.max(benchPast / sec * 3600, 0.01)
    return left, benchLeft * 3600, benchLeft / speed * 3600, xp / sec * 3600, speed, src
end

-- stats by zone: once a second, whatever the session gained goes to the zone you're in
-- (a dungeon run waiting for its first kill counts no time yet, same as its Time row)
function spend.ZoneTick(dt)
    local ses = db.session
    if not ses then return end
    local z = spend.ZoneName() -- a building in town counts as its zone; a hidden name counts as Unknown
    spend.zoneSeen = z -- for VisitTick, which runs right after
    local cur = { ses = ses, xp = ses.xp, gold = ses.coin + ses.loot, kills = ses.kills }
    local last = spend.zlast
    spend.zlast = cur
    if not last or last.ses ~= ses then return end
    local dxp, dgold, dkills = math.max(0, cur.xp - last.xp), math.max(0, cur.gold - last.gold), math.max(0, cur.kills - last.kills)
    local counting = not ses.paused
    if not counting and dxp + dgold + dkills == 0 and #spend.lifeList == 0 then return end
    Each(function(t)
        if t.visit and t.name ~= z then return end -- the second you cross a border
        t.zones = t.zones or {}
        local e = t.zones[z]
        if not e then e = { t = 0, xp = 0, gold = 0, kills = 0 }; t.zones[z] = e end
        if (counting and not t.waiting) or spend.IsLife(t) then e.t = e.t + dt end
        e.xp, e.gold, e.kills = e.xp + dxp, e.gold + dgold, e.kills + dkills
    end)
end

-- Zone visits: each time you enter a zone it's recorded on its own, like a dungeon run, while the session (and
-- everything else) keeps counting. A visit waits, clock stopped, for the first kill, XP or looted gold. Leaving
-- pauses it; back within ZONE_GRACE it carries on, else it's saved as ended when you left. Logging out counts as
-- leaving (seen = the last second you were there). Dungeons and battlegrounds are runs, not visits, and flight
-- paths only pass over. db.zoneOpen holds the open visits by zone name, db.zoneNow the one you're in.
spend.ZONE_GRACE = 300
function spend.VisitEnd(name)
    local v = db.zoneOpen[name]
    db.zoneOpen[name] = nil
    if db.zoneNow == name then db.zoneNow = nil end
    if not v or v.waiting or v.elapsed < 60 then return end -- nothing happened, or only passing through
    v.ended, v.seen = v.seen or time(), nil
    table.insert(db.visits, 1, v)
    ShiftView("v")
end
function spend.VisitNew(name)
    local v = NewSegment(name)
    v.visit, v.waiting = true, true
    db.zoneOpen[name] = v
    return v
end
function spend.VisitTick()
    local open, now, z, done = db.zoneOpen, time(), nil, nil
    for name, v in pairs(open) do
        if not db.recordZones or now - (v.seen or now) > spend.ZONE_GRACE then done = done or {}; done[#done + 1] = name end
    end
    if done then -- several at once (after a logout): the last one you left ends up on top
        table.sort(done, function(a, b) return (open[a].seen or 0) < (open[b].seen or 0) end)
        for _, name in ipairs(done) do spend.VisitEnd(name) end
    end
    if db.recordZones and not (IsInInstance and IsInInstance()) and not (UnitOnTaxi and UnitOnTaxi("player")) then
        z = spend.zoneSeen
        if z == "Unknown" then -- the name can't be read right now: stay as we are
            if open[db.zoneNow or ""] then open[db.zoneNow].seen = now end -- still there: it doesn't end
            return
        end
    end
    if db.zoneNow ~= z then
        local old = db.zoneNow and open[db.zoneNow]
        if old and old.waiting then open[db.zoneNow] = nil end
        db.zoneNow = z
    end
    local v = z and (open[z] or spend.VisitNew(z))
    if v then
        if v.waiting then
            if v.xp > 0 or v.kills > 0 or v.coin + v.loot > 0 or v.hk > 0 then
                v.waiting, v.started = nil, now
            elseif next(v.inc) or next(v.exp) or next(v.skills) then
                v = spend.VisitNew(z) -- shopping, training or mail before anything happened isn't part of the visit
            end
        end
        v.seen = now
    end
    -- the window follows you from zone to zone; where there's no visit it shows the run or session meanwhile
    if db.view == "zone" then
        if not v then
            db.zoneBack = true -- saved: also after a /reload in a dungeon or on a flight
            SetView(db.run and not db.run.outsideSince and "run" or "session")
        elseif s ~= v then SetView("zone") end
    elseif v and db.zoneBack and db.view == "session" then
        db.zoneBack = nil
        SetView("zone")
    end
end

-- Levels: everything you do on a level is kept together, across sessions, and saved to the history as "Level 23"
-- when you level up. Nothing shows while it's counting. The kill or quest that leveled you belongs to the level it
-- finished. part = not all of the level was seen (the addon was new, or off when it started, ended or gained XP).
-- Runs last in the once-a-second work, so that last second is still booked to the old level.
function spend.LevelEnd(seen)
    local v = db.levelNow
    db.levelNow = nil
    if not v or (v.elapsed < 60 and v.xp == 0) then return end
    spend.FightPart(v, true)
    v.ended, v.seen, v.off = v.seen or time(), nil, nil
    local lt = spend.lvlDone -- time played on it, pauses included
    if not seen then v.part = true
    elseif lt and lt.level == v.level then v.played, v.playedExact = lt.t, lt.exact end
    table.insert(db.levelLog, 1, v)
    ShiftView("l")
end
function spend.LevelLogTick()
    local lvl, v = UnitLevel("player"), db.levelNow
    if not spend.Seen(lvl) or type(lvl) ~= "number" or lvl < 1 then return end -- hidden: stay as we are
    if v and v.level ~= lvl then
        local seen = spend.levelOn == v.level and lvl > v.level
        -- one more second: the kill or quest itself can be reported just after its XP
        if seen and spend.levelUp ~= lvl then spend.levelUp = lvl; return end
        spend.levelUp = nil
        spend.LevelEnd(seen)
        v = nil
        spend.levelOn = seen and lvl or nil
    end
    if lvl >= MaxLevel() then return end -- no level left to finish
    if not v then
        local xp = UnitXP("player")
        v = NewSegment("Level " .. lvl)
        v.level = lvl
        if spend.levelOn ~= lvl and not (spend.Seen(xp) and xp == 0) then v.part = true end
        db.levelNow = v
    end
    -- your XP minus the XP counted stays the same all level: higher at login means some was earned with the addon off
    local xp = UnitXP("player")
    if spend.Seen(xp) and type(xp) == "number" then
        if spend.levelOn ~= lvl and v.off and xp - v.xp > v.off then v.part = true end
        v.off = xp - v.xp
    end
    spend.levelOn, v.seen = lvl, time()
end

-- your XP per hour over the last 10 minutes of the session (its once-a-minute samples); nil before that
function spend.PaceNow()
    local ses = db.session
    local tl = ses and ses.tl
    for i = tl and #tl or 0, 1, -1 do
        local p = tl[i]
        local dt = ses.elapsed - (p.t or 0)
        if dt >= 600 then return math.max(0, ses.xp - (p.xp or 0)) / dt * 3600 end
    end
end

-- zones of a segment, most time first: { name, t, xp, gold, kills }
function spend.ZoneList(seg)
    local list = {}
    for name, e in pairs(seg.zones or {}) do
        if e.t >= 30 or e.xp > 0 or e.gold > 0 then
            list[#list + 1] = { name = name, t = e.t, xp = e.xp, gold = e.gold, kills = e.kills }
        end
    end
    table.sort(list, function(a, b) return a.t > b.t end)
    return list
end

function spend.ZoneRates(e)
    if e.t < 60 then return "|cff888888under a minute|r" end
    return Short(e.xp / e.t * 3600) .. " XP  " .. Money(e.gold / e.t * 3600, true) .. "  |cff999999/hr|r"
end

-- crafting: time with a profession window open while making something, and what you made, per profession
spend.craft = {}
function spend.CraftOpen(kind)
    local c = spend.craft
    if kind == "trade" then
        -- the WoW Forever client uses the modern profession window (C_TradeSkillUI); older clients GetTradeSkillLine
        local ui = C_TradeSkillUI
        local ok, info = pcall(function() return ui and ui.GetBaseProfessionInfo and ui.GetBaseProfessionInfo() end)
        local n = ok and info and (info.parentProfessionName or info.professionName)
        if issecretvalue and issecretvalue(n) then n = nil end
        c.prof = (n ~= "" and n) or (GetTradeSkillLine and GetTradeSkillLine()) or nil
    elseif kind == "craft" then c.prof = (GetCraftDisplaySkillLine and GetCraftDisplaySkillLine()) or (GetCraftName and GetCraftName()) or nil
    else c.closedAt = GetTime() end -- window closed: the recipe is kept while a Create All still runs (see CraftAct)
    if kind then c.closedAt = nil end
    if c.prof == "UNKNOWN" or c.prof == "" then c.prof = nil end
end
-- What an item is worth, in copper each: the auction price from TSM, Forever Profiteer or Auctionator (all optional;
-- the "Prices from" setting picks which is asked first, TSM by default, the others fill gaps),
-- otherwise what a vendor pays. Second value: the vendor price; third: true if AH.
spend.priceFrom = {
    tsm = function(id)
        if not (TSM_API and TSM_API.GetCustomPriceValue) then return nil end
        local ok, v = pcall(TSM_API.GetCustomPriceValue, "dbmarket", "i:" .. id) -- TSM's market value
        if ok and type(v) == "number" and v > 0 then return v end
    end,
    auctionator = function(id)
        local api = Auctionator and Auctionator.API and Auctionator.API.v1
        if not (api and api.GetAuctionPriceByItemID) then return nil end
        local ok, v = pcall(api.GetAuctionPriceByItemID, "SimpleSessionTracker", id) -- last-scanned price
        if ok and type(v) == "number" and v > 0 then return v end
    end,
    -- Forever Profiteer has no public price API: its global table (ForeverProfiteer) is read gently, every step
    -- checked, so a change on its side just means no price from it. Its "usual price" (median of recent daily
    -- lows), else the lowest listing now.
    profiteer = function(id)
        local fp = ForeverProfiteer
        local m = type(fp) == "table" and type(fp.Market) == "table" and fp.Market
        if not m then return nil end
        for _, fn in ipairs({ m.Reference, m.Current }) do
            if type(fn) == "function" then
                local ok, v = pcall(fn, id)
                if ok and type(v) == "number" and v > 0 then return math.floor(v + 0.5) end
            end
        end
    end,
}
spend.PRICE_ORDER = { "tsm", "profiteer", "auctionator" } -- the chosen source first, then these fill gaps
spend.PRICE_NAMES = { tsm = "TSM", profiteer = "Forever Profiteer", auctionator = "Auctionator" }
spend.priceOn = { -- is that addon there?
    tsm = function() return type(TSM_API) == "table" and TSM_API.GetCustomPriceValue ~= nil end,
    profiteer = function() return type(ForeverProfiteer) == "table" end,
    auctionator = function() return type(Auctionator) == "table" and type(Auctionator.API) == "table" and Auctionator.API.v1 ~= nil end,
}
function spend.PriceFirst() return db and spend.priceFrom[db.ahSource or ""] and db.ahSource or "tsm" end
-- item name -> item ID, so a list line can show the real item tooltip (lists keep names only).
-- One small entry per item ever seen, account-wide: an item one character saw works for all of them.
function spend.ItemIDs()
    local acct = SimpleSessionTrackerAccountDB
    if type(acct) ~= "table" then return nil end
    acct.itemIDs = acct.itemIDs or {}
    if db and db.itemIDs then -- saved per character by a dev build: move them over once
        for k, v in pairs(db.itemIDs) do acct.itemIDs[k] = acct.itemIDs[k] or v end
        db.itemIDs = nil
    end
    return acct.itemIDs
end
function spend.NoteItem(name, id)
    if type(name) ~= "string" or type(id) ~= "number" or name == "" then return end
    if issecretvalue and (issecretvalue(name) or issecretvalue(id)) then return end
    local ids = spend.ItemIDs()
    if ids then ids[name] = id end
end

function spend.ItemValue(link)
    local id = link and tonumber(link:match("item:(%d+)"))
    if not id then return 0, 0, false end
    local iname, _, _, _, _, _, _, _, _, _, vend = GetInfo(link)
    vend = spend.Seen(vend) and vend or 0
    spend.NoteItem(iname, id)
    local first = spend.PriceFirst()
    local ah = spend.priceFrom[first](id)
    if not ah then
        for _, k in ipairs(spend.PRICE_ORDER) do
            if k ~= first then ah = spend.priceFrom[k](id) end
            if ah then break end
        end
    end
    return ah or vend, vend, ah ~= nil
end

-- the recipe you clicked (Create or Create All), so only that spell counts as a craft;
-- its mats and what it makes are noted now, while the profession window still shows them
function spend.CraftStart(name, kind, index, n)
    if not name then return end
    pcall(spend.CraftQueue, name, n)
    local c = spend.craft
    c.want, c.recipe = name, nil -- time starts when the craft cast is seen, so a Create with no mats adds nothing
    c.wantProf = nil -- set below once the profession is known
    if not index then return end
    pcall(function()
        local r = { mats = {} }
        local num, matInfo, matLink
        if kind == "recipe" then
            -- modern profession window (WoW Forever): index is the recipe's spell ID
            local had = c.prof; spend.CraftOpen("trade"); c.prof = c.prof or had -- every Create: switching professions without closing
            local s = C_TradeSkillUI.GetRecipeSchematic(index, false)
            for _, slot in ipairs(s and s.reagentSlotSchematics or {}) do
                local id = slot.reagents and slot.reagents[1] and slot.reagents[1].itemID
                if id and slot.quantityRequired and slot.required ~= false then
                    r.mats[#r.mats + 1] = { link = "item:" .. id, n = slot.quantityRequired }
                    if C_Item and C_Item.RequestLoadItemDataByID then C_Item.RequestLoadItemDataByID(id) end
                end
            end
            if s and s.outputItemID then
                r.out = "item:" .. s.outputItemID
                if C_Item and C_Item.RequestLoadItemDataByID then C_Item.RequestLoadItemDataByID(s.outputItemID) end
            end
            r.made = s and ((s.quantityMin or 1) + (s.quantityMax or s.quantityMin or 1)) / 2 or 1
        elseif kind == "trade" then
            num, matInfo, matLink = GetTradeSkillNumReagents, GetTradeSkillReagentInfo, GetTradeSkillReagentItemLink
            r.out = GetTradeSkillItemLink and GetTradeSkillItemLink(index)
            local lo, hi = 1, 1
            if GetTradeSkillNumMade then lo, hi = GetTradeSkillNumMade(index) end
            r.made = ((lo or 1) + (hi or lo or 1)) / 2
        else
            num, matInfo, matLink = GetCraftNumReagents, GetCraftReagentInfo, GetCraftReagentItemLink
        end
        for i = 1, (num and num(index) or 0) do
            local _, _, count = matInfo(index, i)
            local link = matLink and matLink(index, i)
            if link and count then r.mats[#r.mats + 1] = { link = link, n = count } end
        end
        c.recipe = r
    end)
    c.wantProf = c.prof -- this recipe's profession, even if another profession window opens mid Create All
end
function spend.CraftDone(spellID)
    local c = spend.craft
    local name = spellID and SpellName(spellID)
    if name then pcall(spend.CraftQueueDone, name) end
    local prof = c.wantProf or c.prof
    if not (prof and c.want and name and name == c.want) then return end
    c.last = GetTime()
    -- what this one craft cost in mats and what it made is worth (prices as of now)
    local cost, val, vend, ah = 0, 0, 0, false
    local r = c.recipe
    if r then
        for _, m in ipairs(r.mats) do
            local p, _, isAH = spend.ItemValue(m.link)
            cost = cost + p * m.n
            ah = ah or isAH
        end
        if r.out then
            local p, v, isAH = spend.ItemValue(r.out)
            val, vend = p * (r.made or 1), v * (r.made or 1)
            ah = ah or isAH
        end
    end
    if r then spend.ah.Pr("PrCraft", r) end -- the made item's cost = what its mats cost you
    Each(function(t)
        if t.waiting then return end -- a run or zone visit that hasn't started yet: same as its time
        t.crafts = t.crafts or {}
        local e = t.crafts[prof]
        if not e then e = { t = 0, n = 0, items = {} }; t.crafts[prof] = e end
        if e.cost == nil and e.n > 0 then e.unpriced = e.n end -- made before prices were tracked
        e.n = e.n + 1
        e.items[name] = (e.items[name] or 0) + 1
        e.cost, e.val, e.vend = (e.cost or 0) + cost, (e.val or 0) + val, (e.vend or 0) + vend
        if ah then e.ah = true end
    end)
end
-- what you're doing now: crafting or gathering wins over everything but dead, flying and combat.
-- Runs once a second. Gathering = casting Mining / Herb Gathering / Skinning, or fishing, plus a few
-- seconds between casts (looting, recasting); walking between nodes stays "Out and about".
spend.gath = {}
function spend.CraftAct(act)
    local g = spend.gath
    local c = spend.craft
    -- window closed and no craft for a few seconds: forget the recipe, so a spell with the same name later
    -- (Basic Campfire is a Cooking recipe and a spellbook spell) never counts as crafting
    if c.closedAt and GetTime() - c.closedAt > 4 and GetTime() - (c.last or 0) > 4 then
        local cast = (UnitCastingInfo and UnitCastingInfo("player")) or (CastingInfo and CastingInfo())
        if not c.want or (issecretvalue and issecretvalue(cast)) or cast ~= c.want then c.want, c.wantProf, c.prof, c.closedAt = nil, nil, nil, nil end
    end
    if act == "dead" or act == "flight" or act == "combat" then g.on = nil; return act end
    local casting = (UnitCastingInfo and UnitCastingInfo("player")) or (CastingInfo and CastingInfo())
    if issecretvalue and issecretvalue(casting) then casting = nil end
    if (c.wantProf or c.prof) and c.want and (casting == c.want or GetTime() - (c.last or 0) < 4) then g.on = nil; return "craft" end
    local name = casting or (UnitChannelInfo and UnitChannelInfo("player")) or (ChannelInfo and ChannelInfo())
    if issecretvalue and issecretvalue(name) then name = nil end
    if name then
        if not gatherNames then GatherName(GATHER_SPELLS[1]) end -- fills the list of gathering spell names
        if gatherNames[name] then g.prof, g.last = name, GetTime() end
    end
    g.on = g.prof and GetTime() - (g.last or 0) < 5
    return g.on and "craft" or act
end
function spend.CraftTick(dt, act)
    local ses = db.session
    if not (ses and act == "craft") then return end
    if ses.paused and #spend.lifeList == 0 then return end
    local g = spend.gath
    -- a dungeon run or zone visit that hasn't started doesn't count time yet (same as the Time row): t.waiting
    local paused = ses.paused -- paused: only lifetime totals count the time
    if g.on then
        Each(function(t)
            if t.waiting or (paused and not spend.IsLife(t)) then return end
            t.gtime = t.gtime or {} -- gathering time per spell name
            t.gtime[g.prof] = (t.gtime[g.prof] or 0) + dt
        end)
        return
    end
    local prof = spend.craft.wantProf or spend.craft.prof
    if not prof then return end
    Each(function(t)
        if t.waiting or (paused and not spend.IsLife(t)) then return end
        t.crafts = t.crafts or {}
        local e = t.crafts[prof]
        if not e then e = { t = 0, n = 0, items = {} }; t.crafts[prof] = e end
        e.t = e.t + dt
    end)
end
-- Time row: a "Professions" section with all crafting and gathering time; click it to open one line per
-- profession, longest first (names from spend.ProfLabel).
-- Time saved before the split stays as "Other".
-- display names in the game's language: the Herb Gathering spell shows as the Herbalism profession,
-- Mining's crafting window as Smelting, Disenchant as Disenchanting (English) or the spell's own name
function spend.ProfLabel(name, crafting)
    local L = spend.profLabels
    if not (L and (L.all or GetTime() - L.at < 30)) then -- tried again at most every 30 s until every name is known
        L = { craft = {}, gather = {}, at = GetTime() }
        local herb, mine, smelt, de = SpellName(2366), SpellName(2575), SpellName(2656), SpellName(13262)
        local ui = C_TradeSkillUI
        local ok, h = pcall(function() return ui and ui.GetTradeSkillDisplayName and ui.GetTradeSkillDisplayName(182) end)
        if herb then L.gather[herb] = (ok and type(h) == "string" and h ~= "" and h) or (herb == "Herb Gathering" and "Herbalism") or herb end
        if de == "Disenchant" then L.gather[de] = "Disenchanting" end
        L.craft[mine or "Mining"] = smelt or "Smelting"
        L.craft["Mining"] = smelt or "Smelting"
        L.all = (herb and mine and smelt and de) and true or false
        spend.profLabels = L
    end
    return (crafting and L.craft or L.gather)[name] or name
end
-- a gathering cast that just finished: counts even if it was too quick for the once-a-second check
function spend.GatherSeen(spellID)
    local n = GatherName(spellID)
    if n then spend.gath.prof, spend.gath.last = n, GetTime() end
end
function spend.CraftTimeLines(s, total, list)
    local open = db.lootOpen.craftTime
    list[#list + 1] = { name = (open and "- " or "+ ") .. "|cff7fd6c8Professions|r", v = total, time = true, header = "craftTime" }
    if not open then return end
    local rows = {}
    for prof, e in pairs(s.crafts or {}) do
        if (e.t or 0) >= 1 then rows[#rows + 1] = { name = spend.ProfLabel(prof, true), t = e.t } end
    end
    for spell, t in pairs(s.gtime or {}) do
        if t >= 1 then rows[#rows + 1] = { name = spend.ProfLabel(spell), t = t } end
    end
    table.sort(rows, function(a, b) return a.t > b.t end)
    for _, r in ipairs(rows) do
        list[#list + 1] = { name = "     " .. r.name, v = r.t, time = true, child = true }
        total = total - r.t
    end
    if total >= 1 then list[#list + 1] = { name = "     Other", v = total, time = true, child = true } end
end

-- noon today: whole days counted back from here land on the right date, also across a daylight saving change
function spend.Noon()
    local d = date("*t")
    return time({ year = d.year, month = d.month, day = d.day, hour = 12 })
end

-- weekly summary: last week (Monday to Sunday) once, the first time you log in on a new week
function spend.WeekKeys(back)
    local now = spend.Noon()
    local wd = tonumber(date("%w", now))
    local monday = now - ((wd + 6) % 7) * 86400 - back * 7 * 86400
    local keys = {}
    for i = 0, 6 do keys[#keys + 1] = date("%Y-%m-%d", monday + i * 86400) end
    return keys, monday
end

function spend.WeekLine(back, label)
    local keys, monday = spend.WeekKeys(back)
    local w = { t = 0, xp = 0, gold = 0, net = 0, kills = 0, quests = 0 }
    local best
    for _, k in ipairs(keys) do
        local d = db.days[k]
        if d and (d.elapsed or 0) >= 60 then
            w.t, w.xp, w.gold = w.t + d.elapsed, w.xp + d.xp, w.gold + d.coin + d.loot
            w.net, w.kills, w.quests = w.net + NetOf(d), w.kills + d.kills, w.quests + (d.quests or 0)
            local score = d.xp + (d.coin + d.loot) / 10
            if not best or score > best.score then best = { score = score, key = k, d = d } end
        end
    end
    local range = date("%b %d", monday) .. " - " .. date("%b %d", monday + 6 * 86400)
    if w.t < 60 then return TAG .. label .. " (" .. range .. "): nothing played." end
    -- no "0 XP" in a week with none (at max level)
    local line = TAG .. label .. " (" .. range .. "): " .. Dur(w.t) .. " played, " .. (w.xp > 0 and (Short(w.xp) .. " XP, ") or "")
        .. Money(w.gold, true) .. " looted, net " .. SignedMoney(w.net, true) .. ", " .. w.kills .. " kills, " .. w.quests .. " quests."
    if best then
        line = line .. " Best day: " .. DayLabel(best.key, "%A") .. " (" .. Dur(best.d.elapsed) .. ", " .. ((best.d.xp or 0) > 0 and (Short(best.d.xp) .. " XP, ") or "")
            .. Money(best.d.coin + best.d.loot, true) .. ")."
    end
    return line
end

function spend.WeeklyRecap(force)
    local _, monday = spend.WeekKeys(0)
    local key = date("%Y-%m-%d", monday)
    if not force then
        if not db.weeklyRecap or db.weekShown == key then return end
        db.weekShown = key
    end
    print(spend.WeekLine(1, "Last week"))
    if force then print(spend.WeekLine(0, "This week so far")) end
end

-- data broker feed for info bars: only when an info bar already loaded LibDataBroker
function spend.Broker()
    local ldb = LibStub and LibStub("LibDataBroker-1.1", true)
    if not ldb or spend.ldb then return end
    spend.ldb = ldb:NewDataObject("SimpleSessionTracker", {
        type = "data source", label = "Session", text = "-", icon = "Interface/AddOns/SimpleSessionTracker/icon",
        OnClick = function(_, button)
            if button == "RightButton" then SlashCmdList.SIMPLESESSIONTRACKER("options")
            else SlashCmdList.SIMPLESESSIONTRACKER(db.hidden and "show" or "hide") end
        end,
        OnTooltipShow = function(tip)
            local ses = db.session
            tip:AddLine("Simple Session Tracker")
            tip:AddDoubleLine("Time", Dur(ses.elapsed), 1, 1, 1, 1, 1, 1)
            tip:AddDoubleLine("XP", Comma(ses.xp) .. "  (" .. Short(PerHourOf(ses, ses.xp)) .. "/hr)", 1, 1, 1, 1, 1, 1)
            tip:AddDoubleLine("Loot (vendor)", Money(ses.coin + ses.loot, true) .. "  (" .. Money(PerHourOf(ses, ses.coin + ses.loot), true) .. "/hr)", 1, 1, 1, 1, 1, 1)
            if db.rows.lootah then
                local a = ses.coin + (ses.lootAH or ses.loot)
                tip:AddDoubleLine("Loot (auction)", Money(a, true) .. "  (" .. Money(PerHourOf(ses, a), true) .. "/hr)", 1, 1, 1, 1, 1, 1)
            end
            tip:AddDoubleLine("Net gold", SignedMoney(NetOf(ses), true), 1, 1, 1, 1, 1, 1)
            tip:AddLine("Click: show or hide.  Right-click: settings.", 0.6, 0.6, 0.6)
        end,
    })
end

function spend.BrokerText()
    local o, ses = spend.ldb, db.session
    if not (o and ses) then return end
    local lvl = (spend.MyLevel() or MaxLevel()) < MaxLevel() -- a hidden level counts as max: no XP shown
    o.text = (lvl and (Short(PerHourOf(ses, ses.xp)) .. " XP/hr  ") or "") .. Money(PerHourOf(ses, ses.coin + ses.loot), true) .. "/hr"
end

-- the pause button and /sst pause: a pause you make yourself stays until you press play
function spend.TogglePause()
    local ses = db.session
    ses.paused = not ses.paused
    ses.manual = ses.paused or nil
    ses.afkPaused = nil
    Render()
end

-- AFK pause: pause when you go AFK. Any pause you didn't make yourself ends the moment you're not AFK
-- (checked on the event and every second, so it also restarts after a logout or /reload)
-- AFK time: counted on its own (seg.afk), whether or not the timer pauses for it. seg.afkOff is the part
-- the timer didn't count (it was paused), so logged-in time = elapsed + afkOff. Never changes any rate.
function spend.AfkAdd(seg, dt, off)
    seg.afk = (seg.afk or 0) + dt
    seg.afkOff = (seg.afkOff or 0) + off
end
function spend.AddAfk(ses, dt)
    local off = ses.paused and dt or 0
    spend.AfkAdd(ses, dt, off)
    if db.run and not db.run.outsideSince and not db.run.waiting then spend.AfkAdd(db.run, dt, off) end
    local visit = ViewSeg("zone")
    if visit and not visit.waiting then spend.AfkAdd(visit, dt, off) end
    if db.levelNow then spend.AfkAdd(db.levelNow, dt, off) end
    spend.AfkAdd(Today(), dt, off)
    for _, seg in ipairs(spend.lifeList) do spend.AfkAdd(seg, dt, 0) end -- lifetime's timer never pauses
end

function spend.AfkCheck()
    local ses = db and db.session
    local afk = UnitIsAFK("player")
    -- the game can hide this as a "secret" value that can't even be tested: keep the last known state then
    if issecretvalue and issecretvalue(afk) then return end
    spend.isAfk = ses and afk or nil
    if spend.isAfk then spend.afkSince = spend.afkSince or GetTime() else spend.afkSince = nil end
    if not ses then return end
    if afk then
        if db.afkPause and not ses.paused then
            ses.paused, ses.afkPaused = true, true
            print(TAG .. "timer paused while you're AFK.")
            Render()
        end
    elseif ses.paused and not ses.manual then
        ses.paused, ses.afkPaused = false, nil
        print(TAG .. "welcome back: timer resumed.")
        Render()
    end
end

-- Lifetime totals: one never-reset segment for this character (db.life) and one for the whole account
-- (SimpleSessionTrackerAccountDB.life). Opt-in, asked once per account; the setting is account-wide.
spend.lifeList = {}
function spend.IsLife(t)
    for _, seg in ipairs(spend.lifeList) do if seg == t then return true end end
    return false
end
function spend.LifeOn()
    local a = SimpleSessionTrackerAccountDB
    return a and a.lifetime == true
end

-- add one segment into another (numbers add up; drops, skills and item quality merge their own way)
spend.LIFE_SKIP = { name = true, started = true, ended = true, day = true, paused = true, afkPaused = true, manual = true,
                    tl = true, result = true, outsideSince = true, pvp = true, rank = true, waiting = true, copy = true,
                    bosses = true, bossNames = true, cleared = true }
function spend.Merge(dst, src, top)
    if top then -- saved before auction values: their auction value is the vendor value
        if src.lootAH == nil and src.loot then src.lootAH = src.loot end
        if dst.lootAH == nil and dst.loot then dst.lootAH = dst.loot end
        if not src.srcItems and src.src and src.src.kills then -- from before drop rates: its kills don't count in them
            dst.k0 = dst.k0 or {}
            spend.Merge(dst.k0, src.src.kills, false)
        end
    end
    for k, v in pairs(src) do
        if top and (k == "gather" or k == "crafts") and type(v) == "table" then
            spend.MergeProf(dst, k, v)
        elseif not (top and spend.LIFE_SKIP[k]) then
            if type(v) == "number" then
                dst[k] = (type(dst[k]) == "number" and dst[k] or 0) + v
            elseif type(v) == "table" then
                if top and k == "best" then
                    for _, b in ipairs(v) do table.insert(dst.best, { link = b.link, v = b.v }) end
                    table.sort(dst.best, function(a, b) return a.v > b.v end)
                    while #dst.best > 3 do table.remove(dst.best) end
                elseif top and k == "skills" then
                    for n, e in pairs(v) do
                        local d = dst.skills[n]
                        if d then d.from, d.to = math.min(d.from, e.from), math.max(d.to, e.to)
                        else dst.skills[n] = { from = e.from, to = e.to } end
                    end
                elseif top and k == "itemQ" then
                    for n, q in pairs(v) do dst.itemQ[n] = dst.itemQ[n] or q end
                else
                    if type(dst[k]) ~= "table" then dst[k] = {} end
                    spend.Merge(dst[k], v, false)
                end
            end
        end
    end
    return dst
end

-- Professions entries saved before 1.5.0 have no auction value (gathering) or prices (crafts): merge them so the
-- older part still counts (vendor value) or is marked as not priced, and keep the AH tag
function spend.MergeProf(dst, k, src)
    dst[k] = type(dst[k]) == "table" and dst[k] or {}
    for prof, e in pairs(src) do
        local d = dst[k][prof]
        if not d then d = { t = 0, n = 0, v = 0, items = {} }; dst[k][prof] = d end
        if k == "gather" then
            local dav, sav = d.av or d.v or 0, e.av or e.v or 0
            spend.Merge(d, e, false)
            d.av = dav + sav
        else
            local function Unpriced(x) return x.unpriced or (x.cost == nil and (x.n or 0) > 0 and x.n) or 0 end
            local un = Unpriced(d) + Unpriced(e)
            spend.Merge(d, e, false)
            d.unpriced = un > 0 and un or nil
        end
        if e.ah then d.ah = true end
    end
end

-- keep lifetime lists to the top 100 items, mobs and zones so the saved file stays small
function spend.LifePrune(seg)
    local function Count(t) local n = 0; for _ in pairs(t) do n = n + 1 end; return n end
    local always = { SRC_QUEST, spend.PICK, SRC_GROUP, SRC_OBJECT, SRC_ITEM, SRC_OTHER }
    local function Trim(rank, ...)
        if Count(rank) <= 120 then return end
        local list = {}
        for k, v in pairs(rank) do list[#list + 1] = { k = k, v = type(v) == "table" and (v.t or 0) or v } end
        table.sort(list, function(a, b) return a.v > b.v end)
        local keep = {}
        for _, k in ipairs(always) do keep[k] = true end
        for i = 1, 100 do keep[list[i].k] = true end
        for _, t in ipairs({ ... }) do for k in pairs(t) do if not keep[k] then t[k] = nil end end end
    end
    Trim(seg.itemV, seg.itemV, seg.itemN, seg.itemQ)
    if Count(seg.src.xp) > 120 then -- the 100 that gave the most gold stay too: at max level they give no XP
        local gold, by = {}, {}
        for _, t in ipairs({ seg.src.coin, seg.src.loot }) do for k, v in pairs(t) do gold[k] = (gold[k] or 0) + v end end
        for k in pairs(gold) do by[#by + 1] = k end
        table.sort(by, function(a, b) return gold[a] > gold[b] end)
        for i = 1, math.min(100, #by) do always[#always + 1] = by[i] end
    end
    Trim(seg.src.xp, seg.src.xp, seg.src.kills, seg.src.coin, seg.src.loot, seg.k0 or {})
    for i = #always, 7, -1 do always[i] = nil end
    if seg.pItemV then Trim(seg.pItemV, seg.pItemV, seg.pItemN, seg.pItemAV) end
    Trim(seg.zones, seg.zones)
    if seg.prIn and Count(seg.prIn) > 120 then -- profit per item: the smallest are folded into one line, so the total stays right
        local list = {}
        for k, v in pairs(seg.prIn) do if k ~= "Other items" then list[#list + 1] = { k = k, v = v } end end
        table.sort(list, function(a, b) return a.v > b.v end)
        local pc, pn, OTHER = seg.prCost or {}, seg.prN or {}, "Other items"
        for i = 101, #list do
            local k = list[i].k
            seg.prIn[OTHER] = (seg.prIn[OTHER] or 0) + (seg.prIn[k] or 0)
            pc[OTHER] = (pc[OTHER] or 0) + (pc[k] or 0)
            pn[OTHER] = (pn[OTHER] or 0) + (pn[k] or 0)
            seg.prIn[k], pc[k], pn[k] = nil, nil, nil
        end
        seg.prCost, seg.prN = pc, pn
    end
    for line, t in pairs(seg.det or {}) do Trim(t, t, (seg.detN or {})[line] or {}) end
    for k in pairs(seg.srcItems or {}) do -- drop-rate lists follow the sources that are kept
        if not seg.src.loot[k] and not (seg.nodes and seg.nodes[k]) then seg.srcItems[k] = nil end
    end
    if seg.srcItems then -- at max level there's no XP to trim by: every new mob would stay, so keep the 100 with the most drops
        local size = {}
        for k, items in pairs(seg.srcItems) do
            Trim(items, items)
            size[k] = 0
            for _, n in pairs(items) do size[k] = size[k] + n end
        end
        Trim(size, seg.srcItems)
        for k in pairs(size) do -- looted again later: its rate starts over
            if not seg.srcItems[k] then
                seg.k0 = seg.k0 or {}
                seg.k0[k] = seg.src.kills[k]
                if seg.nodes then seg.nodes[k] = nil end
            end
        end
    end
end

spend.mobXP = {} -- mob -> when its last kill was counted
spend.unrated = {} -- loot not in the drop rates (yet): its mob has no counted kill
-- drop rates: records from before drops were kept per source remember the kills they already had (k0), so an
-- item's rate only counts kills whose loot was seen. Once per character; lifetime totals when they have no drops yet.
function spend.DropBase(life)
    local function Old(t)
        if type(t) ~= "table" or not t.src or t.srcItems then return end
        t.k0, t.srcItems = {}, {}
        for mob, n in pairs(t.src.kills or {}) do t.k0[mob] = n end
    end
    if life then
        Old(db.life); Old(SimpleSessionTrackerAccountDB.life)
    elseif not db.dropBase then
        db.dropBase = true
        Old(db.session); Old(db.run); Old(db.days[date("%Y-%m-%d")])
        for _, v in pairs(db.zoneOpen) do Old(v) end
    end
end
-- turn on / set up: the first time, fill the totals from the history that's already saved
function spend.LifeSetup()
    if not spend.MyKey() then return end -- your name is hidden: your own days would count as another character's
    spend.lifeList = {}
    if not spend.LifeOn() then return end
    local acct = SimpleSessionTrackerAccountDB
    local first = time()
    for _, d in pairs(db.days) do first = math.min(first, d.started or first) end
    if not db.life then
        db.life = NewSegment("Lifetime")
        db.life.started = first
        for _, d in pairs(db.days) do spend.Merge(db.life, d, true) end
    end
    Fill(db.life)
    if not acct.life then
        local seg = NewSegment("Lifetime (account)")
        for _, d in pairs(db.days) do spend.Merge(seg, d, true) end
        -- other characters only have day summaries here: their totals count, their item and mob lists can't
        local mine = spend.MyKey()
        local EARLIER = "Other characters (before lifetime)"
        for key, ch in pairs(acct.chars or {}) do
            if key ~= mine then
                for _, d in pairs(ch.days or {}) do
                    for _, k in ipairs({ "elapsed", "xp", "coin", "loot", "kills", "quests", "deaths", "levels", "hk", "honor", "combat", "fights", "items" }) do
                        seg[k] = (seg[k] or 0) + (d[k] or 0)
                    end
                    AddTo(seg.inc, EARLIER, d.inc or 0)
                    AddTo(seg.exp, EARLIER, d.exp or 0)
                    if (d.ah or 0) > 0 then AddTo(seg.ahSold, EARLIER, d.ah) elseif (d.ah or 0) < 0 then AddTo(seg.ahBuy, EARLIER, -d.ah) end
                end
            end
        end
        seg.started = first
        acct.life = seg
    end
    Fill(acct.life)
    spend.DropBase(true)
    spend.LifePrune(db.life); spend.LifePrune(acct.life)
    spend.lifeList = { db.life, acct.life }
end

function spend.SetLifetime(on)
    local acct = SimpleSessionTrackerAccountDB
    acct.lifetime = on and true or false
    spend.LifeSetup()
    if not on and (db.view == "life" or db.view == "acct") then SetView("session") end
    print(TAG .. (on and "lifetime totals are on: pick them from the list under the window title."
        or "lifetime totals are off (what's saved is kept; turn them on again in settings)."))
    Render()
end

StaticPopupDialogs["SIMPLESESSIONTRACKER_LIFETIME"] = {
    text = "Simple Session Tracker\n\nKeep lifetime totals?\n\nA running total for this character and one for your whole account (every character together) that never resets. Open them from the list under the window title.\n\nIt saves more data as you play, so the addon's saved file grows over time. You can change this any time in settings.",
    button1 = "Turn on",
    button2 = "Not now",
    OnAccept = function() spend.SetLifetime(true) end,
    OnCancel = function()
        SimpleSessionTrackerAccountDB.lifetime = false
        print(TAG .. "lifetime totals are off. You can turn them on any time in settings.")
    end,
    timeout = 0,
    whileDead = true,
    hideOnEscape = true,
    preferredIndex = 3,
}

-- asked once per account, a few seconds after the first login with this version
function spend.LifeAsk()
    local acct = SimpleSessionTrackerAccountDB
    if acct and acct.lifetime == nil and not InCombatLockdown() then StaticPopup_Show("SIMPLESESSIONTRACKER_LIFETIME") end
end

local function MoneyContext()
    if moneyCtx and (ctxOpen or GetTime() < ctxUntil) then return moneyCtx end
    return spend.ctxUnder -- a window still open from before a trade (nil: none)
end

-- Quest gold often lands just before the game says the quest was turned in. Each gain nothing else explains is
-- noted for a moment (which line it went to, in which totals); a turn-in for exactly that amount moves it to
-- Quest rewards. True = moved, so no more gold is waited for.
function spend.GainNote(v, label)
    local note = { v = v, label = label, t = GetTime(), tables = {} }
    Each(function(t) note.tables[#note.tables + 1] = t end)
    spend.gain = note
    return note
end
function spend.QuestPaid(money)
    local note = spend.gain
    if money <= 0 or not note or note.v ~= money or GetTime() - note.t > 3 then return false end
    spend.gain, note.moved = nil, true
    for _, t in ipairs(note.tables) do
        t.inc[note.label] = (t.inc[note.label] or 0) - money
        if t.inc[note.label] <= 0 then t.inc[note.label] = nil end
        AddTo(t.inc, "Quest rewards", money)
    end
    return true
end

-- "Repair all" was asked for. Its charge can land folded into the gold of a sale: then there's only a smaller gain
-- and no cost to see. A moment later, what wasn't booked of the repair goes to Repairs, and back to the sales.
function spend.RepairAsked(guild)
    local cost = GetRepairAllCost and spend.RepairCost() or 0 -- still the old cost: the answer isn't in yet
    if spend.repair or guild or not db or cost <= 0 then return end
    local r = { paid = 0, tables = {}, zone = spend.ZoneName() }
    Each(function(t) r.tables[#r.tables + 1] = t end)
    spend.repair = r
    C_Timer.After(3, function()
        spend.repair = nil
        local open = ctxOpen and moneyCtx == "merchant"
        local left = open and spend.RepairCost() or 0
        local missing = cost - left - r.paid
        if not (db and r.done and r.sold) or r.other or missing <= 0 then return end
        for _, t in ipairs(r.tables) do AddTo(t.inc, "Vendor sales", missing); AddTo(t.exp, "Repairs", missing) end
        spend.Try("net gold", spend.Det, "Repairs", r.zone, missing, r.paid > 0 and 0 or 1)
        spend.Try("net gold", spend.Ledger, 0, "merchant", 0, { { "Vendor sales", missing }, { "Repairs", missing } }, "repair")
        if open then lastRepairCost = left end -- paid: the next buy isn't a repair
        Render()
    end)
end

local function OnMoneyChanged()
    local now = GetMoney()
    if issecretvalue and issecretvalue(now) then return end -- hidden: the next change counts it
    if issecretvalue and issecretvalue(lastMoney) then lastMoney = now; return end
    local delta = now - (lastMoney or now)
    lastMoney = now
    if delta ~= 0 then local ok, err = pcall(spend.ReachCheck); if not ok then spend.Oops("gold goal", err) end end
    if delta == 0 or not db then return end
    local ctx = MoneyContext()
    -- quest gold that never came by itself (it landed together with a bigger cost) must not claim later loot
    if questPending > 0 and GetTime() - (spend.questAt or 0) > 10 then questPending = 0 end
    if delta > 0 then
        -- selling a damaged item lowers the repair cost: that's no repair, so the next buy isn't one either
        -- (not right after a repair was asked for: its gold is still on the way and is told by the old cost)
        if ctx == "merchant" and GetRepairAllCost and lastRepairCost and GetTime() - (spend.repairAt or -9) > 5 then lastRepairCost = spend.RepairCost() end
        local q = math.min(delta, questPending)
        questPending = questPending - q
        local rest = delta - q
        local function Book(q, parts)
            Each(function(t)
                if q > 0 then AddTo(t.inc, "Quest rewards", q) end
                -- gold from your own characters is a transfer: not counted unless you turn it on
                for _, p in ipairs(parts) do
                    if not (p[1] == "Mail from your characters" and not db.countAltMail) then AddTo(t.inc, p[1], p[2]) end
                end
            end)
        end
        local parts
        if rest > 0 and ctx == "mail" then
            local ok, r = pcall(spend.MailIncomeParts, rest)
            parts = ok and r or (not ok and { { "Auction sales", rest } }) or nil
            if not parts then
                -- the gold landed before the inbox showed which mail it came from: booked now under the best
                -- guess (so a /reload can't lose it), and moved to the right line once the inbox catches up
                local guess = spend.MailIncomeParts(rest, true, true)
                local note = spend.GainNote(rest, guess[1][1])
                local tables = note.tables
                if q > 0 or (note.label == "Mail from your characters" and not db.countAltMail) then spend.gain = nil end
                Book(q, guess)
                spend.Try("net gold", spend.Ledger, delta, ctx, q, guess, "guess")
                C_Timer.After(1.5, function()
                    if note.moved then return end -- it was quest gold
                    local ok2, r2 = pcall(spend.MailIncomeParts, rest)
                    if not (db and ok2 and r2) then return end
                    if spend.gain == note then spend.gain = nil end -- placed: a turn-in can't move it anymore
                    local function Counted(label) return not (label == "Mail from your characters" and not db.countAltMail) end
                    for _, t in ipairs(tables) do
                        for _, p in ipairs(guess) do
                            if Counted(p[1]) and t.inc[p[1]] then
                                t.inc[p[1]] = t.inc[p[1]] - p[2]
                                if t.inc[p[1]] <= 0 then t.inc[p[1]] = nil end
                            end
                        end
                        for _, p in ipairs(r2) do if Counted(p[1]) then AddTo(t.inc, p[1], p[2]) end end
                    end
                    Render()
                end)
                parts = nil
            end
        elseif rest > 0 then
            parts = { { INC_LABEL[ctx] or spend.LootLabel(rest), rest } }
            if ctx == "merchant" then
                spend.Try("net gold", spend.SaleIncome, rest)
                if spend.repair then spend.repair.sold = true end
            end
            spend.Try("net gold", spend.CtxDet, ctx, rest)
            if q == 0 and ctx ~= "trade" and parts[1][1] ~= spend.PICK then spend.GainNote(rest, parts[1][1]) end
        end
        if parts or rest == 0 then Book(q, parts or {}); spend.Try("net gold", spend.Ledger, delta, ctx, q, parts or {}) end
    else
        local cost, repair = -delta, 0
        if ctx == "merchant" and GetRepairAllCost then
            local rc = spend.RepairCost()
            if lastRepairCost and rc and rc < lastRepairCost then repair = math.min(cost, lastRepairCost - rc) end
            lastRepairCost = rc
        end
        local rest = cost - repair
        local asked = ctx == "merchant" and spend.repair
        if asked then
            asked.paid = asked.paid + repair
            if repair > 0 and rest == 0 then asked.sold = true end -- less than the repair cost: a sale is in it
        end
        local parts = {}
        if repair > 0 then
            parts[#parts + 1] = { "Repairs", repair }
            spend.Try("net gold", spend.Det, "Repairs", spend.ZoneName(), repair, 1)
        end
        local now, keep = GetTime(), {}
        -- a waiting tag for exactly this amount goes first, else the oldest that isn't for more (a buy that failed
        -- can't take the next one's gold)
        local first
        for n, tag in ipairs(spend.tags) do
            if now <= tag.untilT then
                if tag.amount == rest then first = n break end
                if not first and (tag.amount or 0) <= rest then first = n end
            end
        end
        if first then table.insert(spend.tags, 1, table.remove(spend.tags, first)) end
        for _, tag in ipairs(spend.tags) do
            if rest > 0 and now <= tag.untilT then
                local take = tag.amount and math.min(tag.amount, rest) or rest
                parts[#parts + 1] = { tag.label, take }
                if tag.onTake then tag.onTake(take) end
                rest = rest - take
                if tag.amount and tag.amount > take and not tag.once then tag.amount = tag.amount - take; keep[#keep + 1] = tag end
            elseif now <= tag.untilT then
                keep[#keep + 1] = tag
            end
        end
        spend.tags = keep
        if rest > 0 then
            parts[#parts + 1] = { EXP_LABEL[ctx] or "Other", rest }
            if asked then asked.other = true end -- a cost nothing explains: it may be the repair itself
            spend.Try("net gold", spend.CtxDet, ctx, rest, true)
        end
        spend.Try("net gold", spend.Ledger, delta, ctx, 0, parts)
        Each(function(t)
            for _, p in ipairs(parts) do
                -- gold you mail to your own characters is a transfer: not counted unless you turn it on
                if not (p[1] == "Gold mailed to your characters" and not db.countAltMail) then AddTo(t.exp, p[1], p[2]) end
            end
        end)
    end
end

local function CombatPct(seg)
    if (seg.elapsed or 0) <= 0 then return 0 end
    return math.min(100, (seg.combat or 0) / seg.elapsed * 100)
end

-- per-hour text, green when beating the goal and orange when under it
local function GoalRate(text, value, goal)
    if not db.perHour then return "" end
    if goal and goal > 0 then
        local c = value >= goal and "|cff66ff66" or "|cffffaa44"
        return "  " .. c .. text .. "/hr|r"
    end
    return "  |cff999999" .. text .. "/hr|r"
end

local function RankText()
    local name, progress = RankName()
    if not name then return "No rank yet" end
    return name .. (progress and string.format("  |cff999999(%d%% to next)|r", progress * 100) or "")
end

local function GatherTotals(seg)
    local n, v = 0, 0
    for _, g in pairs(seg.gather) do n = n + g.n; v = v + g.v end
    return n, v
end

-- gathered items, most first: { name = "Thorium Ore", v = 18 }
local function GatherItems(seg, prof)
    local list = {}
    for p, g in pairs(seg.gather) do
        if not prof or p == prof then
            for item, c in pairs(g.items) do list[#list + 1] = { name = item, v = c, gathered = true } end
        end
    end
    table.sort(list, function(a, b) return a.v > b.v end)
    return list
end

-- Professions row: gathering (what you gathered and its worth) and crafting (time, mats cost vs what you made
-- is worth, profit) together, one line per profession. Worth = auction price when known, else vendor.
function spend.ProfData(seg)
    local list, worth, gathered, made = {}, 0, 0, 0
    for prof, g in pairs(seg.gather or {}) do
        local v = g.av or g.v or 0
        list[#list + 1] = { prof = prof, gather = g, v = v }
        worth, gathered = worth + v, gathered + g.n
    end
    for prof, e in pairs(seg.crafts or {}) do
        if e.t >= 1 or e.n > 0 then
            -- value added: what you made minus what the mats were worth (enchants make no item: cost only)
            local profit = (e.val or 0) - (e.cost or 0)
            list[#list + 1] = { prof = prof, craft = e, v = profit }
            worth, made = worth + profit, made + e.n
        end
    end
    table.sort(list, function(a, b) return math.abs(a.v) > math.abs(b.v) end)
    return list, worth, gathered, made
end
function spend.ProfText(seg)
    local list, worth, gathered, made = spend.ProfData(seg)
    if #list == 0 then return "|cff888888none yet|r" end
    local parts = {}
    if gathered > 0 then parts[#parts + 1] = gathered .. " gathered" end
    if made > 0 then parts[#parts + 1] = made .. " made" end
    if #parts == 0 then return worth ~= 0 and SignedMoney(worth, true) or "|cff888888none yet|r" end
    return SignedMoney(worth, true) .. "  |cff999999(" .. table.concat(parts, ", ") .. ")|r"
end
function spend.ProfList(seg)
    local open, out = db.lootOpen, {}
    for _, d in ipairs(spend.ProfData(seg)) do
        -- gathering and crafting can share a name (Mining: mining nodes, and smelting), so keep them apart
        local key = (d.gather and "profg_" or "profc_") .. d.prof
        local sign = open[key] and "- " or "+ "
        if d.gather then
            local g = d.gather
            out[#out + 1] = { name = sign .. spend.ProfLabel(d.prof) .. "  |cff999999x" .. g.n .. "|r", v = math.abs(d.v), header = key,
                vtext = Money(d.v, true) .. (g.ah and "  |cff999999AH|r" or "") }
            if open[key] then
                local items = GatherItems(seg, d.prof)
                local top = items[1] and items[1].v or 1
                for i, it in ipairs(items) do
                    if i > SUB_MAX then break end
                    -- bars scaled to the profession's own bar: counts and copper don't share a scale
                    out[#out + 1] = { name = "     " .. it.name, v = math.abs(d.v) * it.v / math.max(1, top), vtext = "x" .. it.v, child = true, item = it.name }
                end
            end
        else
            local e = d.craft
            local label = spend.ProfLabel(d.prof, true) -- Mining's crafting window shows as Smelting
            if label == d.prof and seg.gather and seg.gather[d.prof] then label = d.prof .. " crafting" end
            out[#out + 1] = { name = sign .. label .. "  |cff999999" .. Dur(e.t) .. ", " .. e.n .. " made|r", v = math.abs(d.v), header = key,
                vtext = (e.val or e.cost) and SignedMoney(d.v, true) or "|cff999999" .. e.n .. " made|r" }
            if open[key] then
                local function Line(label, text) out[#out + 1] = { name = "     |cffbbbbbb" .. label .. "|r", v = 0, vtext = text, child = true } end
                if e.unpriced or not e.cost then
                    Line("Made before prices were tracked", "|cff999999" .. (e.unpriced or e.n) .. " (not in the profit)|r")
                end
                Line("Mats used", "|cffff6666-|r" .. Money(e.cost or 0, true))
                Line("What you made" .. (e.ah and " (AH)" or " (vendor)"), Money(e.val or 0, true))
                if e.ah then Line("Vendor value", Money(e.vend or 0, true)) end
                if e.t >= 60 then Line("Profit per hour", SignedMoney(d.v / e.t * 3600, true)) end
                local items = {}
                for name, c in pairs(e.items or {}) do items[#items + 1] = { name = name, c = c } end
                table.sort(items, function(a, b) return a.c > b.c end)
                local top = items[1] and items[1].c or 1
                for i = 1, math.min(#items, SUB_MAX) do
                    out[#out + 1] = { name = "     " .. items[i].name, v = math.abs(d.v) * items[i].c / math.max(1, top), vtext = "x" .. items[i].c, child = true, item = items[i].name }
                end
            end
        end
    end
    return out
end
------------------------------------------------------------------------
-- tooltips
------------------------------------------------------------------------
local function Anchor(owner)
    local x = owner:GetCenter()
    GameTooltip:SetOwner(owner, (x and x > UIParent:GetWidth() / 2) and "ANCHOR_LEFT" or "ANCHOR_RIGHT")
end

-- is the cursor really on this frame? IsMouseOver only compares positions, so it also says yes when
-- another window (bags, the map) covers the frame: the frame must be the one that gets the mouse too
function spend.Hovered(f)
    if not f:IsMouseOver() then return false end
    if f.IsMouseMotionFocus then
        local on = f:IsMouseMotionFocus()
        return spend.Seen(on) and on and true or false
    end
    if GetMouseFoci then
        for _, top in ipairs(GetMouseFoci() or {}) do if top == f then return true end end
        return false
    end
    if GetMouseFocus then return GetMouseFocus() == f end
    return true
end

local function TipTitle(text, desc)
    GameTooltip:AddLine(text, 1, 0.82, 0)
    if desc then GameTooltip:AddLine(desc, 0.8, 0.8, 0.8, true) end
end

local function TipLine(left, right)
    GameTooltip:AddDoubleLine(left, right, 0.7, 0.7, 0.7, 1, 1, 1)
end
function spend.AfkTip(s)
    local afk = s.afk or 0
    if afk < 60 then return end
    local total = (s.elapsed or 0) + (s.afkOff or 0)
    TipLine("AFK", Dur(afk) .. (total > 0 and string.format("  |cff999999(%d%%)|r", afk / total * 100) or ""))
    if (s.afkOff or 0) >= 60 then TipLine("Logged in  |cff999999(time + AFK)|r", Dur(total)) end
end

function spend.ProfTip(seg)
    TipTitle("Professions", "What you gathered and what it's worth, and what you crafted: time, mats used vs what you made is worth, and the profit. "
        .. "Prices are auction prices from TSM, Forever Profiteer or Auctionator (pick which in settings), marked AH, otherwise vendor prices. Click a profession to open it.")
    local list = spend.ProfData(seg)
    if #list == 0 then GameTooltip:AddLine("None yet.", 0.6, 0.6, 0.6) end
    for _, d in ipairs(list) do
        if d.gather then TipLine(d.prof, d.gather.n .. " gathered  " .. Money(d.v, true))
        else
            local label = (seg.gather and seg.gather[d.prof]) and (d.prof .. " crafting") or d.prof
            TipLine(label .. "  |cff999999" .. Dur(d.craft.t) .. "|r", d.craft.n .. " made  " .. SignedMoney(d.v, true))
        end
    end
end

-- One source (a mob, quests, chests...): what it gave you in the shown session.
function spend.SourceTip(seg, name)
    local src = seg.src or {}
    local xp, kills = (src.xp or {})[name] or 0, (src.kills or {})[name] or 0
    local coin, loot = (src.coin or {})[name] or 0, (src.loot or {})[name] or 0
    TipTitle(name)
    if name == SRC_QUEST and (seg.quests or 0) > 0 then TipLine("Quests turned in", tostring(seg.quests)) end
    if kills > 0 then TipLine("Kills", tostring(kills)) end
    if xp > 0 then
        TipLine("XP", Comma(xp) .. ((seg.xp or 0) > 0 and string.format("  |cff999999%d%% of all|r", xp / seg.xp * 100 + 0.5) or ""))
        if kills > 0 then TipLine("XP per kill", Comma(math.floor(xp / kills + 0.5))) end
    end
    if coin > 0 then TipLine("Gold looted", Money(coin, true)) end
    if loot > 0 then TipLine("Items (vendor value)", Money(loot, true)) end
    if kills > 0 and coin > 0 then TipLine("Gold per kill", Money(math.floor(coin / kills + 0.5), true)) end
    if kills > 0 and loot > 0 then TipLine("Value per kill  |cff999999(gold + items)|r", Money(math.floor((coin + loot) / kills + 0.5), true)) end
    if xp + coin + loot + kills == 0 then GameTooltip:AddLine("Nothing yet.", 0.6, 0.6, 0.6) end
end

-- pickpocketed so far: gold, items' vendor value, item count
function spend.PickTotals(seg)
    local src = seg.src or {}
    return (src.coin or {})[spend.PICK] or 0, (src.loot or {})[spend.PICK] or 0, seg.pickN or 0
end

-- Hovering a line in an opened row: the real item tooltip for items, a summary for sources.
function spend.SubTip(sr, seg)
    local e = sr.entry
    if not e or not seg then return end
    if e.item then
        local ids = spend.ItemIDs()
        local id = ids and ids[e.item]
        local link = not id and select(2, GetInfo(e.item))
        if not id and not link then return end
        Anchor(sr)
        if id then GameTooltip:SetItemByID(id) else GameTooltip:SetHyperlink(link) end
        pcall(spend.DropLines, seg, e.item)
        pcall(spend.FarmGoalLines, e.item)
        GameTooltip:Show()
    elseif e.src then
        Anchor(sr)
        spend.SourceTip(seg, e.src)
        GameTooltip:Show()
    end
end

-- Farm tools: drop rates, item farm goals, your characters (alts) and best dungeon clears.
do
    local function Rate(n, per, word, words) -- "1 per 3.2 kills" or "1.6 per node"
        if n <= 0 or per <= 0 then return nil end
        if n >= per then return (string.format("%.1f per %s", n / per, word):gsub("%.0 ", " ")) end
        return (string.format("1 per %.1f %s", per / n, words):gsub("%.0 ", " "))
    end
    -- Drop rates: how often an item came from each source in the shown session or run
    -- (per kill for mobs, per node or catch for gathering and fishing). Shown in the item's hover.
    function spend.DropLines(seg, item)
        local list = {}
        for src, items in pairs(seg.srcItems or {}) do
            local n = items[item]
            if n and n > 0 then
                -- only kills since drops are kept per source (k0 = the ones before, see spend.DropBase)
                local kills, nodes = ((seg.src.kills or {})[src] or 0) - ((seg.k0 or {})[src] or 0), (seg.nodes or {})[src] or 0
                -- the source is the game's own spell name, whatever the language
                local word = src == SpellName(7620) and "catch" or src == SpellName(8613) and "skin" or src == SpellName(13262) and "disenchant" or "node"
                local r = nodes > 0 and Rate(n, nodes, word, word == "catch" and "catches" or word .. "s")
                    or kills > 0 and Rate(n, kills, "kill", "kills")
                if r then list[#list + 1] = { src = src, n = n, r = r } end
            end
        end
        if #list == 0 then return end
        table.sort(list, function(a, b) return a.n > b.n end)
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine("Drop rate (" .. (seg == db.session and "this session" or "shown here") .. ")", 1, 0.82, 0)
        for i = 1, math.min(4, #list) do
            local d = list[i]
            GameTooltip:AddDoubleLine(d.src .. "  |cff999999(" .. d.n .. ")|r", d.r, 0.9, 0.9, 0.9, 1, 1, 1)
        end
    end

    -- Item farm goals: "/sst farm 40 Thorium Ore". Counts what you loot from the moment you set it
    -- (in this session), with items per hour and the time left; a quiet chat line when it's reached.
    local function Got(g)
        local ses = db.session
        if g.sess ~= ses.started then g.sess, g.base, g.el0, g.done = ses.started, 0, 0, nil end -- a new session: from 0
        return math.max(0, (ses.itemN[g.item] or 0) - (g.base or 0)), math.max(0, ses.elapsed - (g.el0 or 0))
    end
    local function Progress(g)
        local got, sec = Got(g)
        local txt = math.min(got, g.n) .. "/" .. g.n
        if got >= g.n then return txt .. "  |cff66ff66done|r", got end
        if got > 0 and sec >= 60 then
            local per = got / sec * 3600
            txt = txt .. "  |cff999999" .. math.floor(per + 0.5) .. "/hr, " .. Dur((g.n - got) / per * 3600) .. " left|r"
        end
        return txt, got
    end
    function spend.FarmGoals()
        db.farmGoals = db.farmGoals or {}
        return db.farmGoals
    end
    function spend.FarmGoalLines(item)
        for _, g in ipairs(spend.FarmGoals()) do
            if g.item == item then
                GameTooltip:AddLine(" ")
                GameTooltip:AddDoubleLine("Farm goal", (Progress(g)), 1, 0.82, 0, 1, 1, 1)
            end
        end
    end
    -- the farm goals in a tooltip (the Loot rows)
    function spend.FarmGoalsTip()
        local goals = spend.FarmGoals()
        if #goals == 0 then return end
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine("Farm goals", 1, 0.82, 0)
        for _, g in ipairs(goals) do GameTooltip:AddDoubleLine(g.item, (Progress(g)), 0.9, 0.9, 0.9, 1, 1, 1) end
    end
    function spend.FarmGoalCheck(item)
        for _, g in ipairs(spend.FarmGoals()) do
            -- typed before the game knew the item ("thorium ore"): take its real spelling, as loot is counted by it
            if g.item ~= item and g.item:lower() == item:lower() then g.item = item end
            if g.item == item then
                local got, sec = Got(g) -- first: a new session clears "done"
                if got >= g.n and not g.done then
                    g.done = true
                    print(TAG .. "farm goal reached: " .. g.n .. " " .. g.item .. " in " .. Dur(sec) .. ".")
                end
            end
        end
    end
    -- /sst farm 40 Thorium Ore (or a shift-clicked item link) | /sst farm | /sst farm off [item]
    function spend.FarmCmd(raw)
        local goals = spend.FarmGoals()
        raw = (raw or ""):gsub("^%s+", ""):gsub("%s+$", "")
        local function Name(t) return t:match("%[(.-)%]") or t end
        if raw == "" then
            if #goals == 0 then print(TAG .. "no farm goals. Set one: /sst farm 40 Thorium Ore (or shift-click an item)") end
            for _, g in ipairs(goals) do print(TAG .. "farm goal: " .. g.item .. " " .. (Progress(g)):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")) end
            return
        end
        local off, rest = raw:match("^([Oo][Ff][Ff])%s*(.*)$")
        if off then
            local name = Name(rest)
            local had = #goals
            for i = #goals, 1, -1 do if name == "" or goals[i].item:lower() == name:lower() then table.remove(goals, i) end end
            print(TAG .. (name == "" and "farm goals cleared." or ((#goals < had and "farm goal cleared: " or "no farm goal for ") .. name)))
            return
        end
        local n, what = raw:match("^(%d+)%s+(.+)$")
        n = tonumber(n)
        if not (n and n > 0 and n < 1e6) then print(TAG .. "/sst farm 40 Thorium Ore  |  /sst farm  (progress)  |  /sst farm off [item]"); return end
        local name = Name(what)
        local id = what:match("item:(%d+)")
        if id then spend.NoteItem(name, tonumber(id))
        else -- typed: use the item's real spelling ("thorium ore" -> "Thorium Ore"), as loot is counted by it
            local real = GetInfo(name)
            if spend.Seen(real) and type(real) == "string" then name = real
            else for k in pairs(spend.ItemIDs() or {}) do if k:lower() == name:lower() then name = k; break end end end
        end
        for i = #goals, 1, -1 do if goals[i].item:lower() == name:lower() then table.remove(goals, i) end end
        local ses = db.session
        goals[#goals + 1] = { item = name, n = math.floor(n), sess = ses.started, base = ses.itemN[name] or 0, el0 = ses.elapsed }
        print(TAG .. "farm goal: " .. math.floor(n) .. " " .. name .. ". Counts what you loot from now on; hover the Loot row for progress.")
    end

    -- Your characters: level, gold, rested XP and when each was last played (from what each saved at its last visit).
    -- Rested XP keeps building while logged out: estimated from the time since (5% of a level per 8 hours in an
    -- inn or city, a quarter of that elsewhere; at most 1.5 levels). A Legacy perk adds up to 20% to both: restRate
    -- is what this character was seen gaining in an inn (1 = normal).
    function spend.AltRested(c)
        if not (c.rested and c.restMax and c.restMax > 0) then return nil end
        local lv = c.rested / c.restMax
        if c.seen and (c.level or 0) < MaxLevel() then
            local hours = math.max(0, time() - c.seen) / 3600
            local rate = c.restRate or 1
            lv = math.max(lv, math.min(1.5 * rate, lv + hours / 8 * 0.05 * rate * (c.resting and 1 or 0.25)))
        end
        return lv
    end
    function spend.AltsTip()
        local acct = SimpleSessionTrackerAccountDB
        local list, me = {}, acct and acct.chars and acct.chars[spend.MyKey()]
        for _, c in pairs(acct and acct.chars or {}) do if c.level then list[#list + 1] = c end end
        table.sort(list, function(a, b) return (a.seen or 0) > (b.seen or 0) end)
        TipTitle("Your characters", "From each character's last visit with Simple Session Tracker.")
        local total = 0
        for _, c in ipairs(list) do
            local color = RAID_CLASS_COLORS and c.class and RAID_CLASS_COLORS[c.class]
            local name = (c.name or "?") .. (c.second and (" " .. c.second) or "")
            if color and color.colorStr then name = "|c" .. color.colorStr .. name .. "|r" end
            local r = spend.AltRested(c)
            local mine = c == me
            GameTooltip:AddDoubleLine(name .. "  |cff999999" .. c.level .. "|r", c.gold and Money(c.gold, true) or "|cff999999log in once|r", 1, 1, 1, 1, 1, 1)
            GameTooltip:AddDoubleLine("    |cff999999" .. (mine and "playing now" or (c.seen and ("last played " .. date("%b %d %H:%M", c.seen)) or "")) .. "|r",
                r and r > 0 and ("|cff4da6ff" .. string.format("%.2f", r) .. " lvl rested|r") or "", 1, 1, 1, 1, 1, 1)
            total = total + (c.gold or 0)
        end
        if #list > 1 then GameTooltip:AddLine(" "); TipLine("Gold, all characters", Money(total, true)) end
        if #list == 0 then GameTooltip:AddLine("Nothing saved yet: log in on each character once.", 0.6, 0.6, 0.6, true) end
    end
    -- 20 minutes or more of resting without a break, timed from one gain to another: normal speed or a perk rank (4% each)
    function spend.RestRate(me)
        local w, now = spend.restWatch, time()
        if not (w and me.resting and w.max == me.restMax and me.rested >= w.last) then
            spend.restWatch = me.resting and me.rested and { last = me.rested, max = me.restMax } or nil
            return
        end
        if me.rested == w.last then return end
        w.last = me.rested
        if not w.at then w.at, w.from = now, me.rested; return end
        local got = me.rested - w.from
        if now - w.at < 1200 or got < 50 then return end
        local rate = got / me.restMax / 0.05 * 8 * 3600 / (now - w.at)
        me.restRate = 1 + 0.04 * math.max(0, math.min(5, math.floor((rate - 1) / 0.04 + 0.5)))
    end
    function spend.AltSave(me)
        me.seen = time()
        if spend.leaving then return end -- logging out: the game already says 0 gold and 0 XP, so the last known stay
        local lvl = UnitLevel("player")
        if type(lvl) == "number" and not (issecretvalue and issecretvalue(lvl)) then me.level = lvl end
        local g = GetMoney and GetMoney()
        if type(g) == "number" and not (issecretvalue and issecretvalue(g)) then me.gold = g end
        local r, mx = GetXPExhaustion and GetXPExhaustion() or 0, UnitXPMax("player")
        if not (issecretvalue and (issecretvalue(r) or issecretvalue(mx))) and mx and mx > 0 then me.rested, me.restMax = r or 0, mx end
        local resting = IsResting and IsResting()
        if not (issecretvalue and issecretvalue(resting)) then me.resting = resting and true or nil end
        spend.RestRate(me)
    end
    -- gold, rested XP and being in an inn are saved as they change, so a logout right after isn't missed
    local w = CreateFrame("Frame")
    for _, e in ipairs({ "PLAYER_MONEY", "PLAYER_UPDATE_RESTING", "UPDATE_EXHAUSTION" }) do pcall(w.RegisterEvent, w, e) end
    w:SetScript("OnEvent", function()
        local acct = SimpleSessionTrackerAccountDB
        local me = db and acct and acct.chars and acct.chars[spend.MyKey()]
        if me then spend.Try("characters", spend.AltSave, me) end
    end)

    -- Best clear per dungeon (per wing where it has wings): when a cleared run (every boss down) beats your
    -- fastest one, "new best!". The final boss first with some skipped isn't a clear to compare; a run with every
    -- boss down ends at its last kill, so its time is the clear time. late: part of the way is missing from its time
    -- (only noticed at a boss, opened by logging in inside, or a boss died while the timer was paused).
    local function Clear(run)
        if type(run) ~= "table" or not run.cleared or run.demo or run.late or (run.elapsed or 0) < 30 then return nil end
        for _, at in pairs(run.bosses or {}) do if at == 0 then return nil end end -- the clock only started at that boss
        local key, wing = spend.ClearKey(run)
        local killed, total = spend.BossCount(run)
        if key and killed and killed >= total then return key, wing end
    end
    local function Best(key) -- the first time: from the runs already saved
        db.bestRuns = db.bestRuns or {}
        if not db.bestRuns[key] then
            for _, r in ipairs(db.history or {}) do
                local b = db.bestRuns[key]
                if Clear(r) == key and (not b or r.elapsed < b.t) then
                    db.bestRuns[key] = { t = math.floor(r.elapsed), at = r.ended, name = r.name }
                end
            end
        end
        return db.bestRuns[key]
    end
    function spend.Exact(t) -- with seconds: a best is often beaten by less than a minute, and boats run on them
        t = math.floor(t)
        if t < 60 then return t .. "s" end
        return (t >= 3600 and math.floor(t / 3600) .. "h " or "") .. math.floor(t / 60) % 60 .. "m" .. (t % 60 > 0 and string.format(" %02ds", t % 60) or "")
    end
    local Exact = spend.Exact
    function spend.BestClear(run)
        local key, wing = Clear(run)
        if not key then return end
        run.ended = run.ended or time()
        local b = Best(key)
        if b and run.elapsed >= b.t then return end
        if b then print(TAG .. "new best clear for " .. run.name .. (wing and (" (" .. wing .. ")") or "") .. ": " .. Exact(run.elapsed) .. " (was " .. Exact(b.t) .. ").") end
        db.bestRuns[key] = { t = math.floor(run.elapsed), at = run.ended, name = run.name }
    end
    function spend.BestClearLine(seg)
        if type(seg.id) ~= "number" or seg.pvp then return end
        local key = spend.ClearKey(seg)
        local b = key and Best(key)
        if not b then return end
        local mine = seg.ended and seg.ended == b.at and math.floor(seg.elapsed) == b.t
        TipLine("Best clear", Exact(b.t) .. (mine and "  |cff66ff66this run|r" or ""))
    end
end

-- biggest entries of a name -> value table
local function Top(tbl, n, extra)
    local list = {}
    for k, v in pairs(tbl) do if v > 0 then list[#list + 1] = { name = k, v = v } end end
    if extra and extra.v > 0 then list[#list + 1] = extra end
    table.sort(list, function(a, b) return a.v > b.v end)
    if n then for i = #list, n + 1, -1 do list[i] = nil end end
    return list
end
-- An open list is redrawn every second but rarely changes: its sorted entries (and the lines made from them) are
-- kept and used again while every name and amount is still the same. Don't change the entries it returns.
spend.kept = setmetatable({}, { __mode = "k" })
function spend.TopKept(tbl, max)
    local c = spend.kept[tbl]
    if c and c.max == max then
        local n = 0
        for k, v in pairs(tbl) do
            if c.v[k] ~= v then n = -1; break end
            n = n + 1
        end
        if n == c.n then return c.list end
    end
    c = { v = {}, n = 0, max = max, list = Top(tbl, max) }
    for k, v in pairs(tbl) do c.v[k] = v; c.n = c.n + 1 end
    spend.kept[tbl] = c
    return c.list
end

local function GoldBySource(seg)
    local t = {}
    for k, v in pairs(seg.src.coin) do AddTo(t, k, v) end
    for k, v in pairs(seg.src.loot) do AddTo(t, k, v) end
    return t
end

local function QuestXPInSources(seg)
    return (seg.src and seg.src.xp[SRC_QUEST]) or 0
end

local function OtherXP(seg)
    return { name = OTHER_XP, v = math.max(0, seg.xp - seg.killXP - QuestXPInSources(seg)), other = true }
end

local function QualityName(q)
    local name = _G["ITEM_QUALITY" .. q .. "_DESC"] or ("Quality " .. q)
    local c = ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[q]
    if c and c.hex then return c.hex .. name .. "|r" end
    return name
end

-- your saved runs of one dungeon: how many, average time, XP and loot per run and per hour
-- (skip: a run to leave out, so a saved run is compared with the others). Runs under a minute don't count.
-- like: a run whose wing counts too (Scarlet Monastery's Graveyard only next to other Graveyard runs)
function spend.DungeonStats(name, skip, like)
    if not (db and name) then return nil end
    local wing = like and like.id and spend.ClearKey(like)
    if type(wing) ~= "string" then wing = nil end -- no wings there, or none started yet
    local n, el, xp, gold = 0, 0, 0, 0
    for _, h in ipairs(db.history) do
        local same = h.name == name
        if like and like.id and h.id then same = h.id == like.id end -- the name can have been hidden, and two can share one
        if h ~= skip and same and not h.pvp and (h.elapsed or 0) >= 60 and (not wing or h.id and spend.ClearKey(h) == wing) then
            n, el = n + 1, el + h.elapsed
            xp, gold = xp + (h.xp or 0), gold + (h.coin or 0) + (h.loot or 0)
        end
    end
    if n == 0 then return nil end
    return { n = n, time = el / n, xp = xp / n, gold = gold / n, xpHr = xp / el * 3600, goldHr = gold / el * 3600 }
end
-- tooltip lines: this run next to your other runs of the same dungeon
function spend.DungeonStatsTip(seg)
    if not (seg and seg.id and not seg.pvp) then return end
    local st = spend.DungeonStats(seg.name, seg, seg)
    if not st then return end
    local function Vs(mine, avg) -- this run against the average: green when better
        if not (mine and avg and avg > 0 and (seg.elapsed or 0) >= 60) then return "" end
        local pct = math.floor((mine / avg - 1) * 100 + 0.5)
        return "  " .. (pct >= 0 and "|cff66ff66+" or "|cffffaa44") .. pct .. "%|r"
    end
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine("Your other runs here: " .. st.n, 1, 0.82, 0)
    TipLine("  Average time", Dur(st.time))
    TipLine("  XP per hour", Short(st.xpHr) .. Vs(PerHourOf(seg, seg.xp or 0), st.xpHr))
    TipLine("  Loot per hour", Money(st.goldHr, true) .. Vs(PerHourOf(seg, (seg.coin or 0) + (seg.loot or 0)), st.goldHr))
    if st.xp > 0 then TipLine("  XP per run", Comma(st.xp)) end
end

-- the summary shown when hovering a run in the history list
-- a finished level: time played on it (the Time row stops while paused, this doesn't), and if part of it is missing
function spend.LevelLines(seg)
    if not seg.level then return end
    if seg.played then TipLine("Played, pauses included", (seg.playedExact and "" or "~") .. Dur(seg.played)) end
    if seg.part then GameTooltip:AddLine("Only part of this level was tracked.", 1, 0.82, 0, true) end
end

local function SegmentTip(seg)
    TipTitle(seg.name or "Session")
    TipLine("Started", When(seg.started))
    if seg.ended then TipLine("Ended", When(seg.ended)) end
    TipLine("Time", Dur(seg.elapsed))
    spend.LevelLines(seg)
    pcall(spend.BestClearLine, seg)
    GameTooltip:AddLine(" ")
    TipLine("XP", Comma(seg.xp) .. "  |cff999999" .. Short(PerHourOf(seg, seg.xp)) .. "/hr|r")
    TipLine("Gold looted", Money(seg.coin))
    TipLine("Loot (vendor)", Money(seg.loot) .. "  |cff999999(" .. seg.items .. ")|r")
    TipLine("Total", Money(seg.coin + seg.loot) .. "  |cff999999" .. Money(PerHourOf(seg, seg.coin + seg.loot), true) .. "/hr|r")
    TipLine("Kills", Comma(seg.kills))
    if (seg.levels or 0) > 0 and not seg.level then TipLine("Levels gained", seg.levels) end
    local sk = SkillList(seg)
    if next(seg.inc) or next(seg.exp) then TipLine("Net gold", SignedMoney(NetOf(seg))) end
    if seg.quests > 0 then TipLine("Quests", seg.quests .. "  |cff999999(" .. Comma(seg.questXP) .. " XP)|r") end
    if seg.fights > 0 then TipLine("In combat", string.format("%d%%", CombatPct(seg))) end
    local okD, errD = pcall(spend.DungeonStatsTip, seg); if not okD then spend.Oops("tooltip", errD) end
    local reps = RepList(seg)
    if #reps > 0 then
        GameTooltip:AddLine(" "); GameTooltip:AddLine("Reputation", 0.35, 0.75, 0.95)
        for i = 1, math.min(5, #reps) do TipLine(reps[i].name, Signed(reps[i].v)) end
    end
    if HasPvP(seg) then
        GameTooltip:AddLine(" "); GameTooltip:AddLine("PvP", 0.9, 0.25, 0.25)
        TipLine("HK / honor", seg.hk .. " / " .. Comma(seg.honor))
        TipLine("Kills with no honor", seg.nhk or 0)
        TipLine("Killing blows / deaths", seg.kb .. " / " .. seg.deaths)
        if seg.result then TipLine("Result", seg.result) end
    end
    local gn, gv = GatherTotals(seg)
    if gn > 0 then
        GameTooltip:AddLine(" "); GameTooltip:AddLine("Gathering", 0.3, 0.8, 0.75)
        for prof, g in pairs(seg.gather) do TipLine(prof, g.n .. " items  " .. Money(g.v)) end
    end
    if #sk > 0 then
        GameTooltip:AddLine(" "); GameTooltip:AddLine("Skill-ups", 0.95, 0.55, 0.25)
        local show = #sk > 6 and 5 or #sk -- (lifetime totals have dozens: the tooltip would be taller than the screen)
        for i = 1, show do TipLine(sk[i].name, "+" .. sk[i].v) end
        if #sk > show then TipLine("|cff999999and " .. (#sk - show) .. " more|r", "") end
    end
    local xpTop = Top(seg.src.xp, 3)
    if #xpTop > 0 then
        GameTooltip:AddLine(" "); GameTooltip:AddLine("Most XP", 0.62, 0.45, 1)
        for _, e in ipairs(xpTop) do TipLine(e.name, Comma(e.v)) end
    end
    local goldTop = Top(GoldBySource(seg), 3)
    if #goldTop > 0 then
        GameTooltip:AddLine(" "); GameTooltip:AddLine("Most gold (coin + vendor value)", 1, 0.82, 0)
        for _, e in ipairs(goldTop) do TipLine(e.name, Money(e.v)) end
    end
end

-- rows that have no list to expand
local NO_EXPAND = { quests = true, combat = true, pvp = true }

-- a row is shown when it's on in settings; Bosses only while the window shows a dungeon run
-- the XP row hides by itself at max level (nothing left to gain), unless you tick it back on there
function spend.XpHiddenAtMax()
    local ok, lvl = pcall(UnitLevel, "player")
    return ok and spend.Seen(lvl) and type(lvl) == "number" and lvl >= MaxLevel() and not db.xpAtMax
end
function spend.RowOn(k)
    if not db.rows[k] then return false end
    if k == "bosses" then return spend.BossRowShown(s) end
    if k == "xp" and spend.XpHiddenAtMax() then return false end
    return true
end

-- Time row tooltip: a "Time to level 60" section (numbers from spend.ToMax)
-- green when beating the goal, orange when under it (same colors as the main window's rate)
function spend.GoalColor(value, goal)
    return (value >= goal) and "|cff66ff66" or "|cffffaa44"
end
-- XP waiting in your quest log: the quests that are ready to turn in. Returns how many, their XP, and how many of
-- them the game hasn't loaded the reward of yet (asked for, so the next look has it)
function spend.QuestsReady()
    local Q = C_QuestLog
    if not (Q and Q.GetInfo and Q.GetNumQuestLogEntries and Q.IsComplete and GetQuestLogRewardXP) then return 0, 0, 0 end
    local n, sum, unknown, list, odd = 0, 0, 0, {}, false
    for i = 1, spend.Num(Q.GetNumQuestLogEntries()) or 0 do
        local info = Q.GetInfo(i)
        local id = spend.Seen(info) and type(info) == "table" and spend.Num(info.questID) or 0
        if id > 0 and not info.isHeader and not info.isHidden then
            local function Yes(fn) local v = fn and fn(id); return spend.Seen(v) and v and true or false end
            local ready = Yes(Q.IsComplete) or Yes(Q.ReadyForTurnIn)
            if not ready and Q.GetNumQuestObjectives and spend.Num(Q.GetNumQuestObjectives(id)) == 0 and not info.startEvent then
                -- nothing to do but bring it (and the gold it asks for)
                ready = (spend.Num(GetMoney()) or 0) >= (Q.GetRequiredMoney and spend.Num(Q.GetRequiredMoney(id)) or 0)
            end
            if ready and not Yes(Q.IsFailed) then
                n = n + 1
                local xp = spend.Num(GetQuestLogRewardXP(id)) or 0
                if xp > 0 then
                    list[#list + 1] = xp
                    odd = odd or xp % (xp <= 100 and 5 or xp <= 500 and 10 or xp <= 1000 and 25 or 50) ~= 0
                else -- not loaded, or it gives none: still 0 a while after asking means none
                    local asked = spend.questAsked or {}
                    spend.questAsked = asked
                    if not asked[id] then
                        asked[id] = GetTime()
                        if Q.RequestLoadQuestByID then Q.RequestLoadQuestByID(id) end
                    end
                    if GetTime() - asked[id] < 5 then unknown = unknown + 1 end
                end
            end
        end
    end
    -- a quest gives a round number, plus 1% per Well-Rested stack (3,900 with 3 stacks: 4,017). If the log's numbers are
    -- all round, the bonus isn't in them yet, so it's added; an odd one shows it already is
    local st = aura.Get()
    local pct = not odd and spend.Num(st.wrStacks) or 0
    if pct > 0 and (spend.Num(st.wrExp) or 0) > 0 and st.wrExp <= GetTime() then pct = 0 end -- just ran out
    for _, xp in ipairs(list) do sum = sum + math.floor(xp * (100 + pct) / 100) end
    return n, sum, unknown, sum > 0 and pct or 0
end
function spend.QuestsReadyTip(need, max)
    local n, sum, unknown, pct = spend.QuestsReady()
    if sum == 0 and unknown == 0 then return end
    TipLine("Quests ready to turn in  |cff999999(" .. n .. ")|r", sum == 0 and "|cff999999loading, look again|r"
        or (Comma(sum) .. (unknown > 0 and "+" or "") .. " XP  " .. (sum >= need and "|cff66ff66enough to level up|r"
            or "|cff999999" .. math.floor(sum / max * 100 + 0.5) .. "% of a level|r")))
    if pct > 0 then TipLine("  |cff999999with Well-Rested|r", "|cff999999+" .. pct .. "%|r") end
end
-- XP and Time row tooltips: time to your next level at the pace you're going right now
function spend.LevelNowTip()
    local lvl, cur, max = UnitLevel("player"), UnitXP("player"), UnitXPMax("player")
    if not (spend.Seen(lvl) and spend.Seen(cur) and spend.Seen(max)) or lvl >= MaxLevel() or (max or 0) <= 0 then return end
    local rate = spend.PaceNow()
    TipLine("Time to level " .. (lvl + 1) .. "  |cff999999(last 10 min)|r",
        not rate and "|cff999999after 10 minutes|r" or rate <= 0 and "|cff999999no XP in that time|r"
        or ("~" .. Dur((max - cur) / rate * 3600) .. "  |cff999999" .. Short(rate) .. "/hr|r"))
end
function spend.ToMaxTip()
    local left, sugg, mine, rate, speed, src = spend.ToMax()
    if not left then return end
    local L = Dur
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine("Time to level " .. MaxLevel() .. "  |cff999999(played)|r", 1, 0.82, 0)
    TipLine("At your pace" .. (mine and ("  |cff999999(" .. src .. ")|r") or ""), mine and ("~" .. L(mine)) or "|cff999999after an hour of play|r")
    -- two more paces to compare: this session (after 10 minutes) and lifetime (or all saved days)
    local ses = db.session
    local _, _, sesT = spend.ToMax(ses and ses.xp or 0, ses and ses.elapsed or 0, "session", 600)
    TipLine("  This session's pace", sesT and ("~" .. L(sesT)) or "|cff999999after 10 minutes with XP|r")
    local acct, lx, ls, lsrc = SimpleSessionTrackerAccountDB, 0, 0, "Lifetime pace"
    if acct and acct.lifetime == true and db.life and (db.life.elapsed or 0) > 0 then lx, ls = db.life.xp or 0, db.life.elapsed
    else lsrc = "All saved days"; for _, d in pairs(db.days or {}) do lx, ls = lx + (d.xp or 0), ls + (d.elapsed or 0) end end
    if src ~= "lifetime" and src ~= "all saved days" then -- the main line is already lifetime otherwise
        local _, _, lifeT = spend.ToMax(lx, ls, "lifetime")
        TipLine("  " .. lsrc, lifeT and ("~" .. L(lifeT)) or "|cff999999after an hour of play|r")
    end
    -- the goal: your pace slider (100% = suggested), a typed XP goal as a flat rate, or the suggested pace with no goal
    local g, pace = db.goals, db.goals.xpPace or 1
    if g.xpAuto then
        TipLine("At goal pace  |cff999999(" .. (pace == 1 and "suggested" or (math.floor(pace * 100 + 0.5) .. "%")) .. ")|r", "~" .. L(sugg / pace))
    elseif (g.xp or 0) > 0 then
        TipLine("At your goal  |cff999999(" .. Comma(g.xp) .. "/hr)|r", "~" .. L(left / g.xp * 3600))
    else
        TipLine("At suggested pace", "~" .. L(sugg))
    end
    -- colored against your goal pace (the slider), or the suggested pace with no pace goal
    if mine then TipLine("Your pace  |cff999999(% of suggested)|r", spend.GoalColor(speed, db.goals.xpAuto and db.goals.xpPace or 1) .. Comma(rate) .. "/hr  " .. string.format("%d%%", speed * 100) .. "|r") end
    TipLine("XP left", Comma(left))
end

-- the gold goal: an amount of gold to reach (per character), with the time left at your net gold per hour
function spend.ReachTip(seg)
    local reach = db.goals.reach or 0
    if reach <= 0 or not IsLive() then return end
    local have = GetMoney()
    if issecretvalue and issecretvalue(have) then return end
    local target = reach * 10000
    GameTooltip:AddLine(" ")
    if have >= target then TipLine("Gold goal  |cff999999(" .. Comma(reach) .. "g)|r", "|cff66ff66reached|r") return end
    TipLine("Gold goal  |cff999999(" .. Comma(reach) .. "g)|r", Money(target - have, true) .. " to go")
    local rate = PerHourOf(seg, NetOf(seg))
    TipLine("  Time to reach it", rate > 0 and ("~" .. Dur((target - have) / rate * 3600)) or "|cff999999not gaining yet|r")
end
-- one chat line the first time you reach the gold goal (once per goal amount)
function spend.ReachCheck()
    local g = db and db.goals
    local reach = g and g.reach or 0
    if reach <= 0 or g.reachSaid == reach then return end
    local have = GetMoney()
    if issecretvalue and issecretvalue(have) then return end
    if have >= reach * 10000 then
        g.reachSaid = reach
        print(TAG .. "gold goal reached: " .. Comma(reach) .. "g.")
    end
end
function spend.SetReach(v)
    local g = db.goals
    g.reach = v
    local have = GetMoney()
    -- already there when you set it: no "reached" line for it
    g.reachSaid = (v > 0 and not (issecretvalue and issecretvalue(have)) and have >= v * 10000) and v or nil
end
-- Tooltips of the Net gold, Expenses, Quests, Combat, Reputation and PvP rows.
function spend.MoreTip(k)
    if k == "net" then
        TipTitle("Net gold", "Your real gold change: everything gained minus everything spent. Click it, then Gained or Spent, then a line (+), to see what's in it.")
        local inc, out = SumTbl(s.inc), SumTbl(s.exp)
        TipLine("Net", SignedMoney(NetOf(s)))
        TipLine("Per hour", SignedMoney(PerHour(NetOf(s)), true))
        GameTooltip:AddLine(" "); GameTooltip:AddDoubleLine("Gained", Money(inc), 0.4, 1, 0.4, 1, 1, 1)
        for _, e in ipairs(Top(s.inc, 12)) do TipLine("  " .. e.name, Money(e.v)) end
        GameTooltip:AddDoubleLine("Spent", Money(out), 1, 0.4, 0.4, 1, 1, 1)
        for _, e in ipairs(Top(s.exp, 12)) do TipLine("  " .. e.name, Money(e.v)) end
        spend.Try("tooltip", spend.ReachTip, s)
    elseif k == "exp" then
        TipTitle("Expenses", "Gold you spent, sorted by what it went to.")
        local out = SumTbl(s.exp)
        TipLine("Total", Money(out))
        TipLine("Per hour", Money(PerHour(out), true))
        if out > 0 then GameTooltip:AddLine(" ") end
        for _, e in ipairs(Top(s.exp, 15)) do TipLine(e.name, Money(e.v) .. string.format("  |cff999999%d%%|r", e.v / out * 100 + 0.5)) end
    elseif k == "quests" then
        TipTitle("Quests", "Quests you turned in and what they gave you.")
        TipLine("Turned in", Comma(s.quests))
        TipLine("Quest XP", Comma(s.questXP) .. (s.xp > 0 and string.format("  |cff999999%d%% of your XP|r", s.questXP / s.xp * 100 + 0.5) or ""))
        if s.quests > 0 then TipLine("XP per quest", Comma(s.questXP / s.quests)) end
        TipLine("Quest gold", Money(s.questGold))
        TipLine("Quests per hour", string.format("%.1f", PerHour(s.quests)))
    elseif k == "combat" then
        TipTitle("Combat", "How much of your time was spent fighting.")
        local out = math.max(0, s.elapsed - s.combat)
        TipLine("In combat", Dur(s.combat) .. string.format("  |cff999999%d%%|r", CombatPct(s)))
        TipLine("Out of combat", Dur(out))
        TipLine("Fights", Comma(s.fights))
        if s.fights > 0 then
            TipLine("Average fight", Dur(s.combat / s.fights))
            TipLine("Average time between fights", Dur(out / s.fights))
        end
    elseif k == "rep" then
        TipTitle("Reputation", "Reputation gained (or lost) with each faction.")
        local list = RepList(s)
        if #list == 0 then GameTooltip:AddLine("None yet.", 0.6, 0.6, 0.6) end
        for i = 1, math.min(#list, 15) do
            local ok, standing = pcall(FactionStanding, list[i].name) -- the game can hide it: then just the gain
            TipLine(list[i].name, Signed(list[i].v) .. (IsLive() and ok and standing and ("  " .. standing) or ""))
        end
    elseif k == "pvp" then
        TipTitle("PvP", "Everything PvP, also what the row leaves out. Pick what the row shows in settings.")
        TipLine("Honorable kills", Comma(s.hk))
        TipLine("Kills with no honor", Comma(s.nhk or 0))
        TipLine("Honor", Comma(s.honor))
        TipLine("Killing blows", Comma(s.kb))
        TipLine("Deaths", Comma(s.deaths))
        TipLine("Battlegrounds won / lost", s.wins .. " / " .. s.losses)
        if s.result then TipLine("Result", s.result) end
        if IsLive() then TipLine("Rank", RankText()) end
    end
end

local function RowTip(r)
    Anchor(r)
    local k = r.key
    if k == "time" then
        if db.view == "session" then
            TipTitle("Time", "How long this session has run. It only counts while you're logged in and stops while paused. "
                .. (db.resetOnLogin and "Starts over when you log in or click R." or "It keeps going until you click R."))
        elseif db.view == "run" and s.pvp then
            TipTitle("Time: " .. s.name, "Time spent in this battleground. It's saved to the run history when you leave.")
        elseif db.view == "run" then
            TipTitle("Time: " .. s.name, (s.waiting and "|cffffd100Waiting for the first kill: the timer starts then.|r " or "")
                .. "Time spent inside this dungeon run, from the first kill. Leaving pauses it (walk back in to carry on). It ends and is saved to the run history when every boss is down (see the Bosses row), when you leave after the final boss, on an instance reset, after 90 min outside, or with /sst endrun.")
        elseif db.view == "zone" then
            TipTitle("Time: " .. s.name, (s.waiting and "|cffffd100Waiting for the first kill, XP or looted gold: the timer starts then.|r " or "")
                .. "Time in this zone on this visit. It's saved to the zone visits when you've been gone 5 minutes; come back sooner and it carries on. The window follows you to the next zone.")
        elseif db.view == "life" or db.view == "acct" then
            TipTitle("Time: " .. SegmentName(db.view), "All your playing time from the first day saved, while logged in. Pausing the session doesn't stop it.")
        elseif db.view:sub(1, 2) == "p:" then
            TipTitle("Time: past session", "A session from before your last reset.")
        elseif db.view:sub(1, 2) == "l:" then
            TipTitle("Time: " .. s.name, "A finished level: everything you did on it, across all sessions. Time counts only while logged in and not paused.")
        else
            if db.view:sub(1, 2) == "d:" then
                TipTitle("Time: " .. SegmentName(db.view), "Everything you did on this day, across all sessions. Time counts only while logged in and not paused.")
            else
                TipTitle("Time: " .. s.name, s.visit and "A past visit to this zone." or s.pvp and "A finished battleground." or "A finished dungeon run.")
            end
        end
        TipLine("Started", When(s.started))
        if s.ended then TipLine("Ended", When(s.ended)) end
        spend.LevelLines(s)
        if IsLive() and db.session.paused then
            GameTooltip:AddLine(not db.session.manual and "Paused while you're AFK: it resumes where it left off when you're back."
                or "Paused: press > in the title bar to resume.", 1, 0.4, 0.4, true)
        end
        if s.fights > 0 then TipLine("In combat", string.format("%d%%  |cff999999(%d %s)|r", CombatPct(s), s.fights, s.fights == 1 and "fight" or "fights")) end
        spend.AfkTip(s)
        if db.view == "run" or db.view:sub(1, 2) == "h:" then -- a dungeon run: next to your other runs there
            local ok, err = pcall(spend.DungeonStatsTip, s); if not ok then spend.Oops("tooltip", err) end
        end
        if IsLive() then spend.Try("tooltip", spend.LevelNowTip) end
        if IsLive() then local ok, err = pcall(spend.ToMaxTip); if not ok then spend.Oops("tooltip", err) end end -- time to 60 (own character only)
        if spend.LimitTip and (db.view == "run" or db.view == "session") then spend.Try("tooltip", spend.LimitTip, true) end
        GameTooltip:AddLine("Double-click the title to shrink the window to one line.", 0.6, 0.6, 0.6, true)
    elseif k == "xp" then
        TipTitle("XP", "All XP gained: kills, quests, exploring and anything else.")
        local xg = spend.XpGoal()
        TipLine("Per hour", (xg > 0 and spend.GoalColor(PerHour(s.xp), xg) or "") .. Comma(PerHour(s.xp)) .. (xg > 0 and "|r" or ""))
        if xg > 0 then TipLine("Goal", Comma(xg) .. "/hr" .. (db.goals.xpAuto and ("  |cff999999" .. math.floor((db.goals.xpPace or 1) * 100 + 0.5) .. "% pace|r") or "") .. "  " .. spend.GoalColor(PerHour(s.xp), xg) .. string.format("%d%%", PerHour(s.xp) / xg * 100) .. "|r") end
        TipLine("From kills", Comma(s.killXP))
        TipLine("From quests", Comma(s.questXP or 0))
        TipLine("Exploring and other", Comma(math.max(0, s.xp - s.killXP - QuestXPInSources(s))))
        if s.kills > 0 then TipLine("Kills", Comma(s.kills) .. "  |cff999999(~" .. Comma(s.killXP / s.kills) .. " XP each)|r") end
        local lvl, xpNow, xpMax = UnitLevel("player"), UnitXP("player"), UnitXPMax("player")
        if IsLive() and spend.Seen(lvl) and spend.Seen(xpNow) and spend.Seen(xpMax) and lvl < MaxLevel() then
            local need = xpMax - xpNow
            GameTooltip:AddLine(" ")
            TipLine("To next level", Comma(need))
            if xpMax > 0 then spend.Try("tooltip", spend.QuestsReadyTip, need, xpMax) end
            local lt = db.lvlTime
            if lt and lt.level == lvl then
                TipLine("Time on this level", (lt.exact and "" or "~") .. Dur(lt.t)) -- ~ = counted since install; /played makes it exact
            end
            local rate = PerHour(s.xp)
            if rate > 0 then TipLine("Time to level", "~" .. Dur(need / rate * 3600)) end
            spend.Try("tooltip", spend.LevelNowTip)
            if s.kills > 0 and s.killXP > 0 then TipLine("Kills to level", "~" .. Comma(math.ceil(need / (s.killXP / s.kills)))) end
            -- in a dungeon: how many more runs like your average one here
            local run = db.run
            local st = run and not run.pvp and not run.outsideSince and spend.DungeonStats(run.name, nil, run)
            if st and st.xp > 0 then
                -- need is what's left on your bar, so this run's XP so far is already taken off
                TipLine("Runs to level  |cff999999(" .. run.name .. ")|r", "~" .. Comma(math.max(1, math.ceil(need / st.xp))))
            end
            local left, sugg, mine = spend.ToMax() -- same numbers as the Time row's "Time to level 60"
            if left then
                TipLine("XP to " .. MaxLevel(), Comma(left))
                TipLine("Time to " .. MaxLevel() .. "  |cff999999(" .. (mine and "your pace" or "suggested") .. ", played)|r", "~" .. Dur(mine or sugg))
            end
            local rested = GetXPExhaustion and GetXPExhaustion()
            if issecretvalue and issecretvalue(rested) then rested = nil end
            if rested and rested > 0 then
                TipLine("Rested XP", Comma(rested))
                local ok, upto, pool = pcall(spend.RestedInfo, rested)
                if ok and upto then
                    TipLine("  Lasts until", upto)
                    TipLine("  Rested pool", pool)
                end
            end
        end
        if (s.levels or 0) > 0 then TipLine("Levels gained", s.levels) end
    elseif k == "lootah" then
        local tsm = TSM_API and TSM_API.GetCustomPriceValue
        local atr = Auctionator and Auctionator.API and Auctionator.API.v1
        TipTitle("Loot (auction)", "Gold you looted plus what your looted items are worth at the auction house: " .. (db.ahSource == "auctionator" and "Auctionator's last scan" or db.ahSource == "profiteer" and "Forever Profiteer's usual price" or "TSM's market value") .. ", or another installed price addon (TSM, Forever Profiteer, Auctionator) if that one doesn't know the item" .. " (change it in settings). Items none of them knows count at vendor price. Quest reward items stay at vendor price. Prices are taken when you loot. Loot from before this row existed counts at vendor price.")
        if not (tsm or atr or type(ForeverProfiteer) == "table") then GameTooltip:AddLine("No price addon (TSM, Forever Profiteer or Auctionator) is loaded, so this matches the vendor value.", 1, 0.5, 0.3, true) end
        local t = s.coin + (s.lootAH or s.loot)
        TipLine("Per hour", Money(PerHour(t)))
        local qGold, qLoot = s.src.coin[SRC_QUEST] or 0, s.src.loot[SRC_QUEST] or 0
        GameTooltip:AddLine(" ")
        local pGold, pLoot, pN = spend.PickTotals(s)
        local pAH = s.pickAV or 0
        TipLine("|cffffd100Gold looted|r", Money(s.coin - qGold - pGold))
        TipLine("Items (auction value)", Money((s.lootAH or s.loot) - qLoot - pAH))
        TipLine("Items (vendor value)", Money(s.loot - qLoot - pLoot))
        if pGold + pAH + pN > 0 then TipLine("|cffcc99ffPickpocketing|r", Money(pGold + pAH) .. (pN > 0 and ("  |cff999999x" .. pN .. " items|r") or "")) end
        if qGold + qLoot > 0 then TipLine("|cffffe066Quest rewards|r", Money(qGold + qLoot)) end
        pcall(spend.FarmGoalsTip)
    elseif k == "value" then
        TipTitle("Loot (vendor)", "Gold you looted plus what your looted items sell for at a vendor, plus quest rewards (gold and items, shown on their own). Sales and mail aren't included (see Net gold). Auction prices aren't used here: turn on the Loot (auction) row for those.")
        TipLine("Per hour", Money(PerHour(s.coin + s.loot)))
        if db.goals.gold > 0 then TipLine("Goal", db.goals.gold .. "g/hr  " .. spend.GoalColor(PerHour(s.coin + s.loot), db.goals.gold * 10000) .. string.format("%d%%", PerHour(s.coin + s.loot) / (db.goals.gold * 10000) * 100) .. "|r") end
        GameTooltip:AddLine(" ")
        local qGold, qLoot = s.src.coin[SRC_QUEST] or 0, s.src.loot[SRC_QUEST] or 0
        local qN = SumTbl(s.qItemN or {})
        local pGold, pLoot, pN = spend.PickTotals(s)
        TipLine("|cffffd100Gold looted|r", Money(s.coin - qGold - pGold))
        TipLine("Items (vendor value)", Money(s.loot - qLoot - pLoot) .. "  |cff999999x" .. Comma(s.items - qN - pN) .. "|r")
        if pGold + pLoot + pN > 0 then TipLine("|cffcc99ffPickpocketing|r", Money(pGold + pLoot) .. (pN > 0 and ("  |cff999999x" .. pN .. " items|r") or "")) end
        if qGold + qLoot > 0 then TipLine("|cffffe066Quest rewards|r", Money(qGold + qLoot) .. (qN > 0 and ("  |cff999999x" .. qN .. " items|r") or "")) end
        for q = 0, 5 do
            if s.qn[q] then TipLine("  " .. QualityName(q) .. "  |cff999999x" .. s.qn[q] .. "|r", Money(s.q[q] or 0)) end
        end
        pcall(spend.FarmGoalsTip)
        if #s.best > 0 then
            GameTooltip:AddLine(" "); GameTooltip:AddLine("Best drops", 1, 0.82, 0)
            for _, bd in ipairs(s.best) do TipLine(bd.link, Money(bd.v)) end
        end
        local top = Top(GoldBySource(s), 3)
        if #top > 0 then
            GameTooltip:AddLine(" "); GameTooltip:AddLine("Most value from", 1, 0.82, 0)
            for _, e in ipairs(top) do TipLine(e.name, Money(e.v)) end
        end
    elseif k == "skills" then
        TipTitle("Skill-ups", "Skill points gained in professions, weapon skills and the like (Engineering 210 > 225 counts as +15).")
        local sk = SkillList(s)
        if #sk == 0 then GameTooltip:AddLine("None yet.", 0.6, 0.6, 0.6) end
        for _, e in ipairs(sk) do TipLine(e.name, "+" .. e.v) end
    elseif k == "gather" then
        spend.ProfTip(s)
    elseif k == "zones" then
        TipTitle("Zones", "Time spent in each zone, with XP and gold (loot) per hour there, to find the best place to level or farm.")
        local list = spend.ZoneList(s)
        if #list == 0 then GameTooltip:AddLine("None yet.", 0.6, 0.6, 0.6) end
        for i = 1, math.min(#list, 12) do
            local e = list[i]
            TipLine(e.name .. "  |cff999999" .. Dur(e.t) .. "|r", spend.ZoneRates(e))
        end
    elseif k == "bosses" then
        TipTitle("Bosses: " .. (s.name or "dungeon"), "Bosses killed in this run, with the run time at each kill. When every boss is down the run is cleared: "
            .. "it ends and is saved right away (leftover trash starts no new run; walking out and back in does). Killed the final boss before the others? The run keeps going until the rest are down or you leave. Rare, summoned and event bosses show when you kill them but don't count. "
            .. "In a dungeon with wings (Scarlet Monastery, Dire Maul, Blackrock Spire, Stratholme), only the wings you've killed a boss in count.")
        local killed, total, cleared = spend.BossCount(s)
        if killed and total > 0 then
            TipLine("Killed", killed .. " of " .. total .. (cleared and (killed >= total and "  |cff66ff66cleared|r" or "  |cff66ff66final boss down|r") or ""))
        elseif not next(s.bosses or {}) then
            GameTooltip:AddLine("No bosses killed yet.", 0.6, 0.6, 0.6)
        end
    elseif k == "ah" then
        TipTitle("Auction house", "Your auction house trading. Sales and expired auctions count when you take them from the mailbox; sales are after the auction house cut.")
        local sold, bought, dep, nSold, nFail = spend.ah.Totals(s)
        TipLine("Sold", "|cff66ff66+|r" .. Money(sold) .. "  |cff999999(" .. nSold .. ")|r")
        if (s.ahCut or 0) > 0 then TipLine("  Auction house cut", Money(s.ahCut)) end
        TipLine("Bought", "|cffff6666-|r" .. Money(bought) .. "  |cff999999(" .. SumTbl(s.ahBuyN) .. ")|r")
        TipLine("Deposits & fees", "|cffff6666-|r" .. Money(dep))
        TipLine("Net", SignedMoney(sold - bought - dep))
        GameTooltip:AddLine(" ")
        TipLine("Auctions posted", SumTbl(s.ahPost))
        TipLine("Expired", SumTbl(s.ahExp))
        TipLine("Canceled", SumTbl(s.ahCan))
        TipLine("Outbid", s.ahOutbid or 0)
        spend.ah.PruneBids()
        local sum, n = 0, 0
        for _, b in ipairs(db.ahBids) do -- older than 3 days: settled, its mail just isn't taken yet
            if (b.t or 0) > time() - 3 * 86400 then sum, n = sum + b.amount, n + 1 end
        end
        if IsLive() and n > 0 then
            TipLine("Bids waiting", n .. "  |cff999999(" .. Money(sum, true) .. ")|r")
        end
        if spend.PrRowTip then spend.Try("profit", spend.PrRowTip, s) end -- profit on flips and crafts (Profit.lua)
    else
        local ok, err = pcall(spend.MoreTip, k)
        if not ok then spend.Oops("tooltip", err) end
    end
    if (k == "xp" or k == "net") and spend.GroupTip then spend.Try("group", spend.GroupTip, k) end -- your party's rates (Group.lua)
    if not NO_EXPAND[k] then
        local open = k == "time" and "Click to see how the time was spent: combat, dead, flying, eating, in town."
            or k == "bosses" and "Click to see each boss: killed (with the run time) or still to go."
            or "Click to see where it came from."
        GameTooltip:AddLine(db.expanded == k and (k == "bosses" and "Click to close the boss list." or "Click to close the source list.") or open, 0.6, 0.6, 0.6, true) -- wraps: never widens the tooltip
    end
    GameTooltip:Show()
end

------------------------------------------------------------------------
-- main window: title bar with buttons, one bar per stat
------------------------------------------------------------------------
local ROWS = {
    { key = "time",   label = "Time",          color = { 0.30, 0.65, 1.00 } },
    { key = "bosses", label = "Bosses",        color = { 0.85, 0.45, 0.95 } }, -- dungeon runs only
    { key = "xp",     label = "XP",            color = { 0.62, 0.45, 1.00 } },
    { key = "quests", label = "Quests",        color = { 0.95, 0.90, 0.40 } },
    { key = "value",  label = "Loot (vendor)", color = { 1.00, 0.82, 0.00 } },
    { key = "lootah", label = "Loot (auction)", color = { 1.00, 0.65, 0.10 } },
    { key = "net",    label = "Net gold",      color = { 0.95, 0.75, 0.20 } },
    { key = "exp",    label = "Expenses",      color = { 0.85, 0.35, 0.35 } },
    { key = "ah",     label = "Auction house", color = { 0.90, 0.60, 0.25 } },
    { key = "zones",  label = "Zones",         color = { 0.45, 0.80, 0.55 } },
    { key = "gather", label = "Professions",   color = { 0.30, 0.80, 0.75 } }, -- gathering + crafting (key kept for saved settings)
    { key = "skills", label = "Skill-ups",     color = { 0.95, 0.55, 0.25 } },
    { key = "rep",    label = "Reputation",    color = { 0.35, 0.75, 0.95 } },
    { key = "pvp",    label = "PvP",           color = { 0.90, 0.25, 0.25 } },
    { key = "combat", label = "Combat",        color = { 0.75, 0.75, 0.75 } },
}

local function Rate(text)
    return db.perHour and ("  |cff999999" .. text .. "/hr|r") or ""
end

-- the source list under a clicked row
local subRows, laidOutSubs = {}, 0
local Layout

-- one Gained / Spent line under Net gold. With details (seg.det, or the auction, mail and loot lists that
-- already hold them) it opens on click: biggest first, and what no detail covers as "Not itemized".
spend.NET_ITEMS = { ["Vendor sales"] = true, ["Vendor purchases"] = true, ["Auction deposits"] = true,
    ["Auction cancel fees"] = true, ["Auction sales"] = true, ["Auction purchases"] = true, ["COD payments"] = true }
function spend.NetDetail(seg, line)
    if line == "Auction sales" then return seg.ahSold, seg.ahSoldN end
    if line == "Auction purchases" then return seg.ahBuy, seg.ahBuyN end
    if line == "COD payments" then return seg.mailCOD end
    if line == "Gold mailed" or line == "Gold mailed to your characters" then
        local t, alt = {}, line ~= "Gold mailed"
        for who, v in pairs(seg.mailSent or {}) do if spend.IsAlt(who) == alt then t[who] = v end end
        return t
    end
    if line == "Looted coin & other" then
        local t = {}
        for k, v in pairs(seg.src and seg.src.coin or {}) do if k ~= SRC_QUEST and k ~= spend.PICK then t[k] = v end end
        return t, nil, true
    end
    return (seg.det or {})[line], (seg.detN or {})[line]
end
function spend.NetLine(list, seg, e, sign, side)
    local tbl, nTbl, isSrc = spend.NetDetail(seg, e.name)
    if not (tbl and next(tbl)) then
        list[#list + 1] = { name = "     " .. e.name, v = e.v, sv = sign * e.v, signed = true, child = true }
        return
    end
    local key = side .. ":" .. e.name
    local open = db.lootOpen[key]
    local n = 0
    for _, c in pairs(nTbl or {}) do n = n + c end
    local count = n > 0 and ("  |cff999999(" .. n .. ")|r") or ""
    list[#list + 1] = { name = "     " .. (open and "- " or "+ ") .. e.name .. count, v = e.v, sv = sign * e.v, signed = true, child = true, header = key }
    if not open then return end
    local item = spend.NET_ITEMS[e.name]
    for _, x in ipairs((isSrc and Top or spend.TopKept)(tbl, SUB_MAX)) do -- (looted coin is a new table every time)
        local c = nTbl and nTbl[x.name]
        if not x.net or x.netN ~= c or x.net.sv ~= sign * x.v then -- (Trades has one list for both gained and spent)
            x.netN = c
            x.net = { name = "          " .. x.name .. ((c and c > 1) and ("  |cff999999x" .. c .. "|r") or ""),
                v = x.v, sv = sign * x.v, signed = true, child = true, item = item and x.name or nil, src = isSrc and x.name or nil }
        end
        list[#list + 1] = x.net
    end
    local rest = e.v - SumTbl(tbl)
    if rest > 0 then
        list[#list + 1] = { name = "          |cff999999Not itemized|r", v = rest, sv = sign * rest, signed = true, child = true }
    end
end

local function SubList()
    local k = db.expanded
    if db.collapsed or not k or not spend.RowOn(k) or not s then return {} end
    if k == "bosses" then return spend.BossLines(s) end
    if k == "xp" then
        local list, other = {}, OtherXP(s)
        for _, e in ipairs(spend.TopKept(s.src.xp, SUB_MAX)) do
            if other and other.v > e.v then list[#list + 1] = other; other = nil end
            e.src = e.name -- hover: what that source gave you
            list[#list + 1] = e
        end
        if other and other.v > 0 then list[#list + 1] = other end
        list[SUB_MAX + 1] = nil
        return list
    end
    if k == "time" then
        -- how the time was spent: combat, dead (with deaths), flying, eating, in town, the rest
        local tm, list, known = s.tm or {}, {}, s.combat or 0
        for _, key in pairs(TIME_ORDER) do
            if key ~= "combat" and key ~= "other" then known = known + (tm[key] or 0) end
        end
        -- AFK: all of it, also the part a paused timer didn't count (afkOff); shown the moment you go AFK
        local afkNow = spend.isAfk and (IsLive() or db.view == "life" or db.view == "acct" or s == Today())
        for _, key in ipairs(TIME_ORDER) do
            local v
            if key == "combat" then v = s.combat or 0
            elseif key == "other" then v = math.max(0, s.elapsed - known)
            elseif key == "afk" then v = (tm.afk or 0) + (s.afkOff or 0)
            else v = tm[key] or 0 end
            if v >= 1 or (key == "dead" and (s.deaths or 0) > 0) or (key == "afk" and afkNow) then
                local name = key == "combat" and ("In combat" .. ((s.fights or 0) > 0 and ("  |cff999999(" .. s.fights .. (s.fights == 1 and " fight)" or " fights)") .. "|r") or ""))
                    or key == "dead" and ("Dead" .. ((s.deaths or 0) > 0 and ("  |cff999999(" .. s.deaths .. (s.deaths == 1 and " death)" or " deaths)") .. "|r") or ""))
                    or key == "afk" and ("AFK" .. (afkNow and "  |cffffaa33(now)|r" or ""))
                    or TIME_LABEL[key]
                if key == "craft" then
                    spend.CraftTimeLines(s, v, list) -- a "Professions" section: click it for each profession
                else
                    list[#list + 1] = { name = name, v = v, time = true, of = key == "afk" and s.elapsed + (s.afkOff or 0) or nil } -- of: AFK can be time the timer did not count
                end
            end
        end
        return list
    end
    if k == "value" or k == "lootah" then
        -- up to four parts, each opens on click: gold looted (by source), vendor or auction value (by item),
        -- pickpocketing and quest rewards (gold + items, only once you've had one)
        local ah = k == "lootah"
        local open = db.lootOpen
        local qGold, qLoot = s.src.coin[SRC_QUEST] or 0, s.src.loot[SRC_QUEST] or 0
        local qN = SumTbl(s.qItemN or {})
        local pGold, pLoot, pN = spend.PickTotals(s)
        if ah then pLoot = s.pickAV or 0 end
        local pVals = (ah and s.pItemAV or s.pItemV) or {}
        local list
        -- src: item -> count; Num / Val: the count and value to show. The lines are kept while nothing in them
        -- changes, like spend.TopKept
        local function ItemLines(key, src, Num, Val)
            local m, n = spend.kept[key], 0
            for name, c in pairs(src) do
                if not m or m.n[name] ~= Num(name, c) or m.v[name] ~= Val(name) or m.q[name] ~= s.itemQ[name] then n = -1; break end
                n = n + 1
            end
            if not m or n ~= m.count then
                m = { n = {}, v = {}, q = {}, count = 0, lines = {} }
                spend.kept[key] = m
                for name, c in pairs(src) do
                    m.n[name], m.v[name], m.q[name] = Num(name, c), Val(name), s.itemQ[name]
                    m.count = m.count + 1
                end
                local items = {}
                for name in pairs(key == "items" and m.n or src) do
                    if m.n[name] > 0 then items[#items + 1] = { name = name, n = m.n[name], v = m.v[name] } end
                end
                table.sort(items, function(a, b) if a.v ~= b.v then return a.v > b.v end return a.n > b.n end)
                for i = 1, math.min(#items, SUB_MAX) do
                    local it = items[i]
                    local c = ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[s.itemQ[it.name] or 1]
                    local hex = c and c.hex or "|cffffffff"
                    m.lines[i] = { name = "     " .. hex .. it.name .. "|r  |cff999999x" .. it.n .. "|r", v = it.v, child = true, item = it.name }
                end
            end
            for _, l in ipairs(m.lines) do list[#list + 1] = l end
        end
        local function Same(_, n) return n end
        list = { { name = (open.coin and "- " or "+ ") .. "|cffffd100Gold looted|r", v = s.coin - qGold - pGold, header = "coin" } }
        if open.coin then
            local src = {}
            for k2, v in pairs(s.src.coin) do if k2 ~= SRC_QUEST and k2 ~= spend.PICK then src[k2] = v end end
            for _, e in ipairs(Top(src, SUB_MAX)) do e.src = e.name; e.name = "     " .. e.name; e.child = true; list[#list + 1] = e end
        end
        local looted = s.items - qN - pN
        list[#list + 1] = { name = (open.items and "- " or "+ ") .. (ah and "|cff4dd959Auction value|r" or "|cff4dd959Vendor value|r") .. "  |cff999999("
            .. looted .. (looted == 1 and " item)" or " items)") .. "|r", v = (ah and (s.lootAH or s.loot) or s.loot) - qLoot - pLoot, header = "items" }
        if open.items then
            local av, qItemN, pItemN, qItemV = s.itemAV or {}, s.qItemN or {}, s.pItemN or {}, s.qItemV or {}
            ItemLines("items", s.itemN,
                function(name, n) return n - (qItemN[name] or 0) - (pItemN[name] or 0) end,
                function(name) return ((ah and av[name]) or s.itemV[name] or 0) - (qItemV[name] or 0) - (pVals[name] or 0) end)
        end
        if pGold > 0 or pLoot > 0 or pN > 0 then
            list[#list + 1] = { name = (open.pick and "- " or "+ ") .. "|cffcc99ffPickpocketing|r"
                .. (pN > 0 and ("  |cff999999(" .. pN .. (pN == 1 and " item)" or " items)") .. "|r") or ""), v = pGold + pLoot, header = "pick" }
            if open.pick then
                if pGold > 0 then list[#list + 1] = { name = "     Gold", v = pGold, child = true } end
                ItemLines("pick", s.pItemN or {}, Same, function(name) return pVals[name] or 0 end)
            end
        end
        if qGold > 0 or qLoot > 0 or qN > 0 then
            list[#list + 1] = { name = (open.quest and "- " or "+ ") .. "|cffffe066Quest rewards|r  |cff999999("
                .. (s.quests or 0) .. (s.quests == 1 and " quest)" or " quests)") .. "|r", v = qGold + qLoot, header = "quest" }
            if open.quest then
                if qGold > 0 then list[#list + 1] = { name = "     Gold", v = qGold, child = true } end
                local vals = s.qItemV or {}
                ItemLines("quest", s.qItemN or {}, Same, function(name) return vals[name] or 0 end)
            end
        end
        return list
    end
    if k == "net" then
        -- two parts like Loot value, each opens on click: gold gained (income) and gold spent (expenses)
        local open = db.lootOpen
        local gain, spent = SumTbl(s.inc), SumTbl(s.exp)
        local list = { { name = (open.gain and "- " or "+ ") .. "|cff66ff66Gained|r", v = gain, sv = gain, signed = true, header = "gain" } }
        if open.gain then
            -- Mail from players opens on click: who sent what (items for reference only), COD paid, gold sent.
            -- counted = false: its gold is a transfer left out of the totals (shown in gray, for reference)
            local function MailBlock(v, counted)
                -- not counted: gold from your characters only; with none, just COD paid or gold sent (those count in Spent)
                local players, alts = (s.inc and s.inc["Mail from players"] or 0), (s.inc and s.inc["Mail from your characters"] or 0)
                local title = counted and ((players > 0 and alts > 0 and "Mail") or (alts > 0 and "Mail from your characters") or "Mail from players")
                    or (v > 0 and "Mail  |cff999999(your characters' gold not counted)|r" or "Mail")
                list[#list + 1] = counted
                    and { name = "     " .. (open.mail and "- " or "+ ") .. title, v = v, sv = v, signed = true, child = true, header = "mail" }
                    or { name = "     " .. (open.mail and "- " or "+ ") .. title, v = 0, vtext = v > 0 and ("|cff999999" .. Money(v, true) .. "|r") or "",
                        child = true, header = "mail" }
                if open.mail then
                    local function Lines(title, tbl, sign, nTbl, items, people)
                        if not tbl or not next(tbl) then return end
                        list[#list + 1] = { name = "          |cff999999" .. title .. "|r", v = 0, vtext = "", child = true }
                        for _, x in ipairs(spend.TopKept(tbl, SUB_MAX)) do
                            local n = nTbl and nTbl[x.name]
                            -- your own characters: marked, and gray while their gold isn't counted
                            local alt = people and spend.IsAlt(x.name)
                            local tag = alt and (db.countAltMail and "  |cff999999alt|r" or "  |cff999999alt, not counted|r") or ""
                            list[#list + 1] = { name = "            " .. x.name .. (n and ("  |cff999999x" .. n .. "|r") or "") .. tag,
                                v = x.v, sv = sign and sign * x.v or nil, signed = sign ~= nil, child = true, item = items and x.name or nil,
                                vtext = (alt and not db.countAltMail) and ("|cff999999" .. Money(x.v, true) .. "|r") or nil }
                        end
                    end
                    Lines("Gold from", s.mailGold, 1, nil, nil, true)
                    Lines("Items (value, not counted in loot)", s.mailItemV, nil, s.mailItemN, true)
                    Lines("COD paid", s.mailCOD, -1, nil, true)
                    Lines("Gold sent to", s.mailSent, -1, nil, nil, true)
                    local post = s.exp and s.exp["Mail postage"]
                    if post and post > 0 then
                        list[#list + 1] = { name = "          |cff999999Postage|r", v = post, sv = -post, signed = true, child = true }
                    end
                end
            end
            local mailShown = false
            for _, e in ipairs(Top(s.inc, SUB_MAX)) do
                if e.name == "Mail from players" or e.name == "Mail from your characters" then
                    -- one Mail block for both (your characters' gold is in it only while counted)
                    if not mailShown then
                        MailBlock((s.inc["Mail from players"] or 0) + (s.inc["Mail from your characters"] or 0), true)
                    end
                    mailShown = true
                else
                    spend.NetLine(list, s, e, 1, "g")
                end
            end
            local function Has(t) return t and next(t) ~= nil end
            if not mailShown and (Has(s.mailGold) or Has(s.mailItemV) or Has(s.mailCOD) or Has(s.mailSent)) then
                local altGold = 0
                for who, v in pairs(s.mailGold or {}) do if spend.IsAlt(who) then altGold = altGold + v end end
                MailBlock(not db.countAltMail and altGold or 0, false)
            end
        end
        list[#list + 1] = { name = (open.spent and "- " or "+ ") .. "|cffff6666Spent|r", v = spent, sv = -spent, signed = true, header = "spent" }
        if open.spent then
            for _, e in ipairs(Top(s.exp, SUB_MAX)) do spend.NetLine(list, s, e, -1, "s") end
        end
        return list
    end
    if k == "exp" then return Top(s.exp, SUB_MAX) end
    if k == "zones" then
        local list = {}
        for _, e in ipairs(spend.ZoneList(s)) do
            list[#list + 1] = { name = e.name .. "  |cff999999" .. Dur(e.t) .. "|r", v = e.t, vtext = spend.ZoneRates(e) }
        end
        return list
    end
    if k == "ah" then
        -- four parts, each opens on click: sold, bought, deposits & fees, failed auctions
        local open, list = db.lootOpen, {}
        local sold, bought, dep, nSold, nFail = spend.ah.Totals(s)
        local function Group(key, title, total, tbl, nTbl, sign)
            list[#list + 1] = { name = (open[key] and "- " or "+ ") .. title, v = total, sv = sign * total, signed = true, header = key }
            if open[key] then
                for _, e in ipairs(spend.TopKept(tbl, SUB_MAX)) do
                    local n = nTbl and nTbl[e.name]
                    if not e.ah or e.ahN ~= n then
                        e.ahN = n
                        e.ah = { name = "     " .. e.name .. (n and n > 0 and ("  |cff999999x" .. n .. "|r") or ""),
                            v = e.v, sv = sign * e.v, signed = true, child = true, item = e.name }
                    end
                    list[#list + 1] = e.ah
                end
            end
        end
        Group("ahSold", "|cff66ff66Sold|r  |cff999999(" .. nSold .. ")|r", sold, s.ahSold, s.ahSoldN, 1)
        Group("ahBought", "|cffff6666Bought|r  |cff999999(" .. SumTbl(s.ahBuyN) .. ")|r", bought, s.ahBuy, s.ahBuyN, -1)
        Group("ahFees", "|cffff6666Deposits & fees|r", dep, s.ahDep, s.ahPost, -1)
        list[#list + 1] = { name = (open.ahFail and "- " or "+ ") .. "|cffffaa44Failed auctions|r", v = 0, vtext = tostring(nFail), header = "ahFail" }
        if open.ahFail then
            local names = {}
            for n, c in pairs(s.ahExp) do names[n] = (names[n] or 0) + c end
            for n, c in pairs(s.ahCan) do names[n] = (names[n] or 0) + c end
            for _, e in ipairs(Top(names, SUB_MAX)) do
                local ex, ca = s.ahExp[e.name] or 0, s.ahCan[e.name] or 0
                local parts = {}
                if ex > 0 then parts[#parts + 1] = ex .. " expired" end
                if ca > 0 then parts[#parts + 1] = ca .. " canceled" end
                list[#list + 1] = { name = "     " .. e.name, v = 0, vtext = "|cff999999" .. table.concat(parts, ", ") .. "|r", child = true, item = e.name }
            end
        end
        if spend.PrRowList then spend.Try("profit", spend.PrRowList, s, list, open) end -- profit per item (Profit.lua)
        return list
    end
    if k == "rep" then
        local list = RepList(s)
        for i = #list, SUB_MAX + 1, -1 do list[i] = nil end
        return list
    end
    if k == "gather" then return spend.ProfList(s) end
    if k == "skills" then
        local list = SkillList(s)
        for i = #list, SUB_MAX + 1, -1 do list[i] = nil end
        return list
    end
    return {}
end

local function TimeToLevel()
    if not (IsLive() and db.showETA) then return nil end
    local lvl, xp, xpMax = UnitLevel("player"), UnitXP("player"), UnitXPMax("player")
    if not (spend.Seen(lvl) and spend.Seen(xp) and spend.Seen(xpMax)) or lvl >= MaxLevel() then return nil end -- hidden: no time shown
    local rate = PerHour(s.xp)
    if rate <= 0 then return nil end
    return (xpMax - xp) / rate * 3600
end

Render = function()
    if frame and s and frame:IsShown() then
        local paused = IsLive() and db.session.paused
        -- paused marker: an orange "AFK" when the AFK pause did it, a red II when you paused it yourself
        local mark = paused and (db.session.manual and " |cffff5555II|r" or " |cffffaa33AFK|r") or ""
        local total = s.coin + s.loot
        if titleText then
            local v = db.view
            if db.collapsed then
                titleText:SetText(Clock(s.elapsed) .. mark .. "   " .. Money(total, true)
                    .. (v ~= "session" and ("  |cff888888" .. SegmentName(v) .. "|r") or ""))
            elseif v == "session" then
                titleText:SetText(db.run and not db.run.outsideSince and ("Session  |cff66ccff(" .. db.run.name .. ")|r") or "Session")
            elseif v == "run" then titleText:SetText("|cff66ccff" .. s.name .. "|r" .. (s.outsideSince and "  |cffffaa33paused|r" or ""))
            else titleText:SetText("|cffbbbbbb" .. SegmentName(v) .. "  " .. Dur(s.elapsed) .. "|r") end
        end
        if not db.collapsed then
            local eta = TimeToLevel()
            local v = {
                time  = Clock(s.elapsed) .. mark,
                xp    = Comma(s.xp) .. GoalRate(Short(PerHour(s.xp)), PerHour(s.xp), spend.XpGoal()) .. (eta and ("  |cff999999lvl " .. Dur(eta) .. "|r") or ""),
                value = Money(total) .. GoalRate(Money(PerHour(total), true), PerHour(total), db.goals.gold * 10000),
                lootah = function()
                    local t = s.coin + (s.lootAH or s.loot)
                    return Money(t) .. GoalRate(Money(PerHour(t), true), PerHour(t), db.goals.gold * 10000)
                end,
                net = function()
                    local n = NetOf(s)
                    if next(s.inc) == nil and next(s.exp) == nil then return "|cff888888none yet|r" end
                    return SignedMoney(n) .. (db.perHour and ("  |cff999999" .. SignedMoney(PerHour(n), true) .. "/hr|r") or "")
                end,
                exp = function()
                    local e = SumTbl(s.exp)
                    if e == 0 then return "|cff888888none yet|r" end
                    return "|cffff6666-|r" .. Money(e) .. Rate(Money(PerHour(e), true))
                end,
                zones = function()
                    local list = spend.ZoneList(s)
                    if #list == 0 then return "|cff888888none yet|r" end
                    return list[1].name .. (#list > 1 and ("  |cff999999(" .. #list .. " zones)|r") or "")
                end,
                ah = function()
                    local sold, bought, dep, nSold, nFail = spend.ah.Totals(s)
                    if sold + bought + dep + nFail + (s.ahOutbid or 0) == 0 and next(s.ahPost) == nil then return "|cff888888none yet|r" end
                    return SignedMoney(sold - bought - dep, true) .. "  |cff999999(" .. nSold .. " sold"
                        .. (nFail > 0 and (", |cffffaa44" .. nFail .. " failed|r|cff999999") or "") .. ")|r"
                end,
                quests = s.quests == 0 and "|cff888888none yet|r"
                    or (s.quests .. " done  " .. Short(s.questXP) .. " XP  " .. Money(s.questGold, true)),
                combat = s.fights == 0 and "|cff888888none yet|r"
                    or (string.format("%d%%", CombatPct(s)) .. "  |cff999999(" .. s.fights .. (s.fights == 1 and " fight)|r" or " fights)|r")),
                pvp = function() return PvPText(s, IsLive()) end,
                bosses = function()
                    local killed, total, cleared = spend.BossCount(s)
                    if not killed then -- a dungeon the boss list doesn't know: just the kills
                        local n = 0
                        for _ in pairs(s.bosses or {}) do n = n + 1 end
                        return n > 0 and (n .. " killed") or "|cff888888none yet|r"
                    end
                    if total == 0 then return "|cff888888none yet|r" end
                    return killed .. "/" .. total .. (cleared and (killed >= total and "  |cff66ff66cleared|r" or "  |cff66ff66final boss|r") or "")
                end,
                rep = function()
                    local list = RepList(s)
                    if #list == 0 then return "|cff888888none yet|r" end
                    local total = 0
                    for _, e in ipairs(list) do total = total + e.v end
                    return Signed(total) .. "  |cff999999(" .. #list .. (#list == 1 and " faction)" or " factions)") .. "|r"
                end,
                gather = function() return spend.ProfText(s) end,
                skills = function()
                    local g, n = SkillTotal(s)
                    if n == 0 then return "|cff888888none yet|r" end
                    return "+" .. g .. "  |cff999999(" .. n .. (n == 1 and " skill)" or " skills)") .. "|r"
                end,
            }
            local rx = IsLive() and GetXPExhaustion and GetXPExhaustion()
            local rested = not (issecretvalue and issecretvalue(rx)) and rx and rx > 0
            for _, r in ipairs(rows) do
                -- only the rows you show are worked out (the busier ones are functions, run here when needed)
                if spend.RowOn(r.key) then
                    local val = v[r.key]
                    if type(val) == "function" then val = val() end
                    r.value:SetText(val)
                end
                if r.key == "xp" then r.label:SetText(rested and "XP |cff4da6ffrested|r" or "XP") end
            end

            if (db.rows.time and spend.SubTimerNow() ~= nil or false) ~= (spend.flightLaid or false) then Layout(); return end
            if spend.RemindDraw and spend.RemindDraw() then Layout(); return end -- a reminder line came or went (Reminders.lua)
            if spend.RowOn("bosses") ~= (spend.bossLaid or false) then Layout(); return end -- a dungeon run shown or not
            if spend.RowOn("xp") ~= (spend.xpLaid or false) then Layout(); return end -- reached max level: the XP row goes
            if (db.rows.time and #spend.MealLines() or 0) ~= spend.mealLaid then Layout(); return end
            local ships, own = spend.ShipLines()
            if #ships ~= spend.shipLaid or own ~= spend.shipOwn then Layout(); return end
            spend.SubTimerRow()
            spend.MealRows()
            local list = SubList()
            local want = db.expanded and spend.RowOn(db.expanded) and math.max(1, math.min(#list, db.subRows or 10, SUB_ROWS)) or 0
            if want ~= laidOutSubs then Layout(); return end
            local money = db.expanded ~= "xp" and db.expanded ~= "skills" and db.expanded ~= "gather" and db.expanded ~= "rep"
            local whole = (db.expanded == "xp" and s.xp) or (db.expanded == "time" and s.elapsed) or (db.expanded == "skills" and SkillTotal(s))
                or (db.expanded == "gather" and 0)
                or (db.expanded == "rep" and 0) or (db.expanded == "net" and 0) or (db.expanded == "ah" and 0) or (db.expanded == "zones" and 0)
                or (db.expanded == "exp" and SumTbl(s.exp)) or (db.expanded == "lootah" and s.coin + (s.lootAH or s.loot)) or total
            local top = 0
            for _, e in ipairs(list) do if e.v > top then top = e.v end end
            -- scrolling: more lines than fit -> mouse wheel moves through them, a thin bar shows where you are
            if subRows.key ~= db.expanded then subRows.key, subRows.offset = db.expanded, 0 end
            local maxOff = math.max(0, #list - laidOutSubs)
            local off = math.min(math.max(subRows.offset or 0, 0), maxOff)
            subRows.offset = off
            if maxOff > 0 and laidOutSubs > 0 then
                local h = laidOutSubs * (SUB_H + 1) - 1
                subRows.thumb:ClearAllPoints()
                subRows.thumb:SetPoint("TOPRIGHT", subRows[1], "TOPRIGHT", 0, -math.floor(h * off / #list))
                subRows.thumb:SetHeight(math.max(6, math.floor(h * laidOutSubs / #list)))
                subRows.thumb:Show()
            else
                subRows.thumb:Hide()
            end
            for i = 1, laidOutSubs do
                local sr, e = subRows[i], list[i + off]
                if e then
                    sr.label:SetText(e.name)
                    sr.entry = e
                    local of = e.of or whole
                    local pct = of > 0 and string.format("  |cff999999%d%%|r", math.floor(e.v / of * 100 + 0.5)) or ""
                    if e.vtext then sr.value:SetText(e.vtext)
                    elseif e.time then sr.value:SetText(Dur(e.v) .. pct)
                    elseif e.skill then sr.value:SetText("+" .. e.v)
                    elseif e.rep then sr.value:SetText(Signed(e.v))
                    elseif e.signed then sr.value:SetText(SignedMoney(e.sv, true))
                    elseif e.gathered then sr.value:SetText("x" .. e.v .. pct)
                    else
                        local k = db.expanded == "xp" and not e.other and s.src.kills[e.name]
                        sr.value:SetText((money and Money(e.v, true) or Short(e.v)) .. pct
                            .. (k and k > 0 and ("  |cff999999(" .. k .. ")|r") or ""))
                    end
                    sr.fill:SetWidth(math.max(1, (sr:GetWidth() or 200) * (top > 0 and e.v / top or 0)))
                    sr.fill:Show()
                else
                    sr.label:SetText("|cff888888Nothing yet|r"); sr.value:SetText(""); sr.fill:Hide()
                    sr.entry = nil
                end
            end
        end
        if pauseBtn then
            local paused = db.session.paused
            pauseBtn.text:SetText(paused and "" or "II")
            for _, t in ipairs(pauseBtn.play or {}) do t:SetShown(paused and true or false) end
        end
    end
    if RenderSources then RenderSources() end
    if RenderGraph then RenderGraph() end
end

SetView = function(v)
    if not ViewSeg(v) then v = "session" end
    db.view = v
    s = ViewSeg(v)
    Render()
end

-- Pixel snapping: thin 1-unit lines land on in-between screen pixels when the window sits at a
-- fractional position (or the UI scale isn't 1), and then they shift as it moves. Snap the windows,
-- and the drawn padlock, to whole screen pixels so the title bar never jitters.
local function Snap(v, region)
    if PixelUtil and PixelUtil.GetNearestPixelSize then
        return PixelUtil.GetNearestPixelSize(v, region:GetEffectiveScale())
    end
    return math.floor(v + 0.5)
end

local function PixelSize(region, w, h)
    if PixelUtil and PixelUtil.SetSize then PixelUtil.SetSize(region, w, h) else region:SetSize(w, h) end
end

local function PixelPoint(region, point, rel, relPoint, x, y)
    if PixelUtil and PixelUtil.SetPoint then PixelUtil.SetPoint(region, point, rel, relPoint, x, y)
    else region:SetPoint(point, rel, relPoint, x, y) end
end

-- Re-anchor a window by its top-left corner on a whole screen pixel, and return that spot.
local function SnapWindow(f)
    local l, t = f:GetLeft(), f:GetTop()
    if not (l and t) then return nil end
    l, t = Snap(l, f), Snap(t, f)
    f:ClearAllPoints()
    f:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", l, t)
    return { "TOPLEFT", "BOTTOMLEFT", l, t }
end

SnapFrame = function()
    if not frame then return end
    db.pos = SnapWindow(frame) or db.pos
    if srcFrame then db.sources.pos = SnapWindow(srcFrame) or db.sources.pos end
    if graphFrame then db.graph.pos = SnapWindow(graphFrame) or db.graph.pos end
end

-- size a window around its top-left corner, so it stays where it is on screen
local function ScaleWindow(f)
    local es, l, top = f:GetEffectiveScale(), f:GetLeft(), f:GetTop()
    f:SetScale(db.scale)
    if l and top then
        local ne = f:GetEffectiveScale()
        f:ClearAllPoints()
        f:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", l * es / ne, top * es / ne)
    end
end

Layout = function()
    if not frame then return end
    local y = TITLE_H + 1
    local subs = (db.expanded and spend.RowOn(db.expanded)) and math.max(1, math.min(#SubList(), db.subRows or 10, SUB_ROWS)) or 0
    laidOutSubs = 0
    spend.bossLaid = spend.RowOn("bosses")
    spend.xpLaid = spend.RowOn("xp")
    spend.flightLaid = false
    if spend.flightRow then spend.flightRow:Hide() end
    spend.mealLaid, spend.shipLaid, spend.shipOwn = 0, 0, false
    for _, mr in ipairs(spend.mealRows) do mr:Hide() end
    for _, sr in ipairs(spend.shipRows) do sr:Hide() end
    for _, sr in ipairs(subRows) do sr:Hide() end
    if subRows.thumb then subRows.thumb:Hide() end
    if db.collapsed then
        for _, r in ipairs(rows) do r:Hide() end
        y = TITLE_H
    else
        for _, r in ipairs(rows) do
            if spend.RowOn(r.key) then
                r:ClearAllPoints()
                r:SetPoint("TOPLEFT", 1, -y)
                r:SetPoint("TOPRIGHT", -1, -y)
                r:Show()
                y = y + ROW_H + 1
                if r.key == "time" and spend.SubTimerNow() then
                    -- on a flight path or in a sleeping bag: its own bar right under the Time row
                    local fr = spend.FlightRowFrame()
                    fr:ClearAllPoints()
                    fr:SetPoint("TOPLEFT", 10, -y)
                    fr:SetPoint("TOPRIGHT", -1, -y)
                    fr:Show()
                    spend.flightLaid = true
                    y = y + SUB_H + 1
                    local ships, own = spend.ShipLines()
                    spend.shipOwn = own
                    for i = 1, #ships do -- the boat under another timer, and the others close by when that's clicked open
                        local sr = spend.ShipLineFrame(i)
                        sr:ClearAllPoints()
                        sr:SetPoint("TOPLEFT", own and i == 1 and 10 or 18, -y)
                        sr:SetPoint("TOPRIGHT", -1, -y)
                        sr:Show()
                        spend.shipLaid = i
                        y = y + SUB_H + 1
                    end
                end
                if r.key == "time" then
                    -- eating / drinking: its own bar below that
                    for i = 1, #spend.MealLines() do
                        local mr = spend.MealRowFrame(i)
                        mr:ClearAllPoints()
                        mr:SetPoint("TOPLEFT", 10, -y)
                        mr:SetPoint("TOPRIGHT", -1, -y)
                        mr:Show()
                        spend.mealLaid = i
                        y = y + SUB_H + 1
                    end
                end
                if r.key == db.expanded then
                    for i = 1, subs do
                        local sr = subRows[i]
                        sr:ClearAllPoints()
                        sr:SetPoint("TOPLEFT", 10, -y)
                        sr:SetPoint("TOPRIGHT", -1, -y)
                        sr.fill:SetColorTexture(r.color[1], r.color[2], r.color[3], 0.25)
                        sr:Show()
                        y = y + SUB_H + 1
                    end
                    laidOutSubs = subs
                end
            else
                r:Hide()
            end
        end
    end
    if spend.RemindLay then y = spend.RemindLay(frame, y, db.collapsed) end -- reminder lines at the bottom (Reminders.lua)
    frame:SetHeight(y)
    ScaleWindow(frame)
    if srcFrame then ScaleWindow(srcFrame); srcFrame.bg:SetColorTexture(0.05, 0.05, 0.06, db.alpha) end
    if graphFrame then ScaleWindow(graphFrame); graphFrame.bg:SetColorTexture(0.05, 0.05, 0.06, math.max(db.alpha, 0.6)); if graphFrame:IsShown() then pcall(spend.FitSize, graphFrame) end end
    SnapFrame()
    bg:SetColorTexture(0.05, 0.05, 0.06, db.alpha)
    Render()
end

-- tip: a string, { title, description }, or a function returning both
local function TitleButton(parent, label, tip, onClick, xOff, texture)
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(18, 16)
    b:SetPoint("RIGHT", parent, "RIGHT", xOff, 0)
    if texture then
        local t = b:CreateTexture(nil, "ARTWORK")
        t:SetSize(14, 14); t:SetPoint("CENTER"); t:SetTexture(texture)
        b.icon = t
    end
    b.text = b:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    b.text:SetPoint("CENTER")
    b.text:SetText(label or "")
    local hl = b:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints(); hl:SetColorTexture(1, 1, 1, 0.15)
    b:SetScript("OnClick", onClick)
    b:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        if type(tip) == "function" then TipTitle(tip()) elseif type(tip) == "table" then TipTitle(tip[1], tip[2]) else TipTitle(tip) end
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)
    return b
end

local function SavePos(self)
    self:StopMovingOrSizing()
    -- keep the game's own layout cache out of it, so our saved spot is the only one used
    if self.SetUserPlaced then self:SetUserPlaced(false) end
    SnapFrame()
end

-- let a child (title, row, bar) drag its window when unlocked
-- (isLocked: the window's own lock, for the graph; the main window's lock otherwise)
local function Draggable(child, win, isLocked)
    child:EnableMouse(true)
    child:RegisterForDrag("LeftButton")
    child:SetScript("OnMouseDown", function(self) self.dragging = nil end) -- a new press: an earlier drag must not swallow this click
    child:SetScript("OnDragStart", function(self)
        local locked
        if isLocked then locked = isLocked() else locked = db.locked end
        if not locked then self.dragging = true; win:StartMoving() end
    end)
    child:SetScript("OnDragStop", function() SavePos(win) end)
end

local lockBtn, lockCheck

-- A small flat padlock drawn from plain rectangles, sized like the other title-bar buttons.
-- Locked: shackle closed, red. Unlocked: shackle lifted on the left, yellow.
local function MakeLockIcon(b)
    local parts = {}
    local function Rect(w, h)
        local t = b:CreateTexture(nil, "ARTWORK")
        PixelSize(t, w, h)
        if t.SetSnapToPixelGrid then t:SetSnapToPixelGrid(true); t:SetTexelSnappingBias(0) end
        parts[#parts + 1] = t
        return t
    end
    -- anchored to the button's bottom-left corner with whole-number offsets (button is 18x16)
    local body = Rect(8, 5)
    PixelPoint(body, "BOTTOMLEFT", b, "BOTTOMLEFT", 5, 3)
    local right = Rect(1, 4)
    PixelPoint(right, "BOTTOMRIGHT", body, "TOPRIGHT", -1, 0)
    local left = Rect(1, 4)
    local top = Rect(4, 1)
    top:SetPoint("TOPLEFT", left, "TOPLEFT")
    top:SetPoint("TOPRIGHT", right, "TOPRIGHT")
    b.lockParts = { body = body, left = left, right = right, all = parts }
end

function spend.PaintLock(b, locked)
    if b and b.lockParts then
        local p = b.lockParts
        -- locked: both legs sit on the body. unlocked: the right leg is taller and the left leg floats above the body.
        PixelSize(p.right, 1, locked and 4 or 6)
        p.left:ClearAllPoints()
        PixelPoint(p.left, "BOTTOMLEFT", p.body, "TOPLEFT", 1, locked and 0 or 2)
        local r, g, bl = 1, 0.82, 0              -- unlocked: yellow
        if locked then r, g, bl = 1, 0.25, 0.25 end -- locked: red
        for _, t in ipairs(p.all) do t:SetColorTexture(r, g, bl, 1) end
    end
end

local function RefreshLock()
    spend.PaintLock(lockBtn, db.locked)
    spend.PaintLock(spend.graphLock, db.graph and db.graph.locked)
    if lockCheck then lockCheck:SetChecked(db.locked) end
    -- a locked window can't be resized either, so its resize corner goes away
    if spend.mainGrip then spend.mainGrip:SetShown(not db.locked) end
    if spend.graphGrip then spend.graphGrip:SetShown(not (db.graph and db.graph.locked)) end
end

local function SetLocked(v)
    db.locked = v and true or false
    RefreshLock()
end

local function SetShown(show)
    db.hidden = not show
    if show then frame:Show(); Render() else frame:Hide(); if menu then menu:Hide() end end
end

-- keep the old session in the history list (if it ran at least a minute)
local function ArchiveSession()
    local ses = db.session
    if not ses or ses.elapsed < 60 then return end
    spend.FightPart(ses)
    ses.ended = spend.loggedOutAt or time() -- reset on login: it ended when you logged out
    ses.paused, ses.afkPaused, ses.manual = nil, nil, nil
    pcall(function() ses.tl = spend.Thin(ses.tl, spend.PAST_TL) end)
    table.insert(db.sessions, 1, ses)
    ShiftView("p")
    return true
end

local function Reset()
    local kept = ArchiveSession()
    NewSession()
    print(TAG .. "session reset. " .. (kept and "The old one is in the list under the window title." or "The old one was under a minute, so it isn't saved."))
end

-- Buttons ask first; typing /sst reset resets straight away.
StaticPopupDialogs["SIMPLESESSIONTRACKER_RESET"] = {
    text = "Reset your session?\nTime, XP, coin and loot go back to zero.\nThe old session and your dungeon runs stay in the history.",
    button1 = YES or "Yes",
    button2 = NO or "No",
    OnAccept = function() Reset() end,
    timeout = 0,
    whileDead = true,
    hideOnEscape = true,
    preferredIndex = 3,
}

StaticPopupDialogs["SIMPLESESSIONTRACKER_CLEARRUNS"] = {
    text = "Delete all saved dungeon runs, zone visits, levels and past sessions?\nYour current session isn't touched.",
    button1 = YES or "Yes",
    button2 = NO or "No",
    OnAccept = function()
        wipe(db.history)
        wipe(db.visits)
        wipe(db.levelLog)
        wipe(db.sessions)
        SetView(db.view)
        if menu and menu:IsShown() then spend.MenuFill() end -- the list was opened again meanwhile
        print(TAG .. "history cleared.")
    end,
    timeout = 0,
    whileDead = true,
    hideOnEscape = true,
    preferredIndex = 3,
}

-- the recommended set of rows and options (data, goals and positions are left alone)
local function RestoreDefaults()
    db.rows = {}
    for k, v in pairs(DEFAULTS.rows) do db.rows[k] = v end
    db.xpAtMax = nil -- the XP row hides at max level again
    db.pvpShow = {}
    for k, v in pairs(DEFAULTS.pvpShow) do db.pvpShow[k] = v end
    for _, k in ipairs({ "perHour", "showETA", "flightTimer", "shipTimer", "shipsOpen", "flightBar", "campTimer", "fireTimer", "foodTimer", "craftTimer", "afkTimer", "afkPause", "recordDungeons", "recordPvP", "recordZones", "showLimits", "resetOnLogin", "weeklyRecap", "scale", "alpha", "collapsed", "countAltMail", "showCopper", "ahSource", "ahUndercut", "prTips", "prMargin", "remindGather", "remindRest", "remindFed", "remindChat", "remindMin", "groupShare", "runSummary" }) do
        db[k] = DEFAULTS[k]
    end
    if spend.GroupApply then spend.Try("group", spend.GroupApply) end
    db.minimap.show = true
    db.expanded = nil
    db.width, db.subRows = nil, nil -- width and lines under an opened row back to the defaults
    if frame then frame:SetWidth(WIDTH) end
    -- graph choices too (its position and whether it's open are kept)
    for _, k in ipairs({ "metric", "perHour", "group", "char", "style", "running", "range", "view", "compare", "split", "avg" }) do db.graph[k] = DEFAULTS.graph[k] end
    db.graph.offset = 0
    if minimapBtn then minimapBtn:Show() end
    if SetSourcesShown then SetSourcesShown(false) end
    if Layout then Layout() end
    if spend.seenReady then spend.Try("run", spend.CheckZone) end -- recording is on again: also for where you are now
    if RenderGraph then RenderGraph(true) end
    if options and options:IsShown() then options:Hide(); options:Show() end
    -- separate bars that the defaults turn off go away now, not when the flight, sleep or meal ends
    if not db.flightBar then
        for _, b in ipairs({ spend.flightBar or false, spend.campBar or false, spend.mealBar or false, spend.craftBar or false }) do if b then b:Hide() end end
    end
end

-- settings open while something is changed elsewhere (a command, a window's X): show the new values
function spend.SyncOptions()
    if options and options:IsShown() then options:Hide(); options:Show() end
end

StaticPopupDialogs["SIMPLESESSIONTRACKER_DEFAULTS"] = {
    text = "Restore the recommended rows, options and graph choices?\nYour sessions, runs, days, goals and window positions are kept.",
    button1 = YES or "Yes",
    button2 = NO or "No",
    OnAccept = function() RestoreDefaults(); print(TAG .. "settings restored to the defaults.") end,
    timeout = 0,
    whileDead = true,
    hideOnEscape = true,
    preferredIndex = 3,
}

-- Report a bug: addons can't open web pages, so a small window holds the link and a line of details
-- (version, game build, the last saved errors), each ready to copy with Ctrl+C.
do
    local URL = "https://github.com/tripleninemediastudios/simple-session-tracker/issues"
    local win
    local function Details()
        local v = (C_AddOns and C_AddOns.GetAddOnMetadata and C_AddOns.GetAddOnMetadata("SimpleSessionTracker", "Version"))
            or (GetAddOnMetadata and GetAddOnMetadata("SimpleSessionTracker", "Version")) or "?"
        local gv, build = GetBuildInfo()
        local t = "Simple Session Tracker " .. v .. ", game " .. tostring(gv) .. " (" .. tostring(build) .. ")"
        local errs = db and db.errors or {}
        if #errs == 0 then return t .. ", no saved errors" end
        for i = 1, math.min(3, #errs) do
            local e = errs[i]
            local brief = tostring(e.msg):gsub("^.-%.lua:(%d+):%s*", "line %1: ")
            if #brief > 120 then brief = brief:sub(1, 117) .. "..." end
            t = t .. " | " .. tostring(e.when) .. " " .. tostring(e.where) .. ": " .. brief
        end
        return t
    end
    local function CopyBox(parent, y)
        local eb = CreateFrame("EditBox", nil, parent, "InputBoxTemplate")
        eb:SetPoint("TOPLEFT", 20, y); eb:SetPoint("TOPRIGHT", -16, y)
        eb:SetHeight(22)
        eb:SetAutoFocus(false)
        eb:SetScript("OnEscapePressed", function() parent:Hide() end)
        eb:SetScript("OnEditFocusGained", function(self) if InCombatLockdown() then self:ClearFocus() else self:HighlightText() end end) -- in a fight the keyboard stays with the game
        eb:RegisterEvent("PLAYER_REGEN_DISABLED"); eb:SetScript("OnEvent", function(self) self:ClearFocus() end)
        eb:SetScript("OnMouseUp", function(self) self:SetFocus(); self:HighlightText() end)
        eb:SetScript("OnTextChanged", function(self, user) if user then self:SetText(self.value or ""); self:HighlightText() end end) -- read-only
        return eb
    end
    function spend.ReportBug()
        if not win then
            win = CreateFrame("Frame", "SimpleSessionTrackerReportBug", UIParent)
            win:SetSize(460, 178)
            win:SetPoint("CENTER")
            win:SetFrameStrata("DIALOG")
            win:SetClampedToScreen(true)
            win:EnableMouse(true); win:SetMovable(true)
            win:RegisterForDrag("LeftButton")
            win:SetScript("OnDragStart", win.StartMoving)
            win:SetScript("OnDragStop", win.StopMovingOrSizing)
            local bg = win:CreateTexture(nil, "BACKGROUND")
            bg:SetAllPoints(); bg:SetColorTexture(0.05, 0.05, 0.06, 0.95)
            local title = win:CreateFontString(nil, "OVERLAY", "GameFontNormal")
            title:SetPoint("TOPLEFT", 14, -12); title:SetText("Report a bug")
            local close = CreateFrame("Button", nil, win, "UIPanelCloseButton")
            close:SetPoint("TOPRIGHT", 2, 2)
            local info = win:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            info:SetPoint("TOPLEFT", 14, -34); info:SetPoint("TOPRIGHT", -14, -34)
            info:SetJustifyH("LEFT")
            info:SetText("Click a box and press Ctrl+C to copy. Paste the link in your browser, then say what happened and paste the details too. Every report is read.")
            local l1 = win:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
            l1:SetPoint("TOPLEFT", 14, -68); l1:SetText("Link")
            win.url = CopyBox(win, -82)
            local l2 = win:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
            l2:SetPoint("TOPLEFT", 14, -112); l2:SetText("Details (version, game, last errors)")
            win.info = CopyBox(win, -126)
            tinsert(UISpecialFrames, "SimpleSessionTrackerReportBug") -- Escape closes it
        end
        win.url.value = URL; win.url:SetText(URL); win.url:SetCursorPosition(0)
        local d = Details()
        win.info.value = d; win.info:SetText(d); win.info:SetCursorPosition(0)
        win:Show()
        win.url:SetFocus()
    end
end

local function ConfirmReset()
    StaticPopup_Show("SIMPLESESSIONTRACKER_RESET")
end

-- Resize grip, bottom right of the main window: dragging it scales the whole window evenly (the Size setting,
-- shared with the other windows), around its top-left corner. Width on its own is a setting.
function spend.MainGrip()
    local grip = CreateFrame("Button", nil, frame)
    grip:SetSize(12, 12)
    grip:SetPoint("TOPLEFT", frame, "BOTTOMRIGHT", -4, 4) -- mostly outside the window, off the bottom row
    grip:SetFrameLevel(frame:GetFrameLevel() + 20)
    spend.mainGrip = grip
    grip:SetShown(not db.locked) -- hidden while the window is locked
    grip:SetNormalTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up")
    grip:SetHighlightTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Highlight")
    grip:SetPushedTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Down")
    -- where the drag started, in screen pixels, and the window's size there
    local sx, sy, sScale, sW, sH
    local function Drag()
        local x, y = GetCursorPosition()
        local r = db.collapsed and (sW + x - sx) / sW -- collapsed: one line high, so go by the width alone
            or ((sW + x - sx) / sW + (sH + sy - y) / sH) / 2 -- right and down both make it bigger
        local v = math.max(0.5, math.min(2, math.floor(sScale * r / 0.05 + 0.5) * 0.05))
        if v ~= db.scale then db.scale = v; ScaleWindow(frame) end
    end
    grip:SetScript("OnMouseDown", function()
        if db.locked then return end
        sx, sy = GetCursorPosition()
        sScale = db.scale
        local es = frame:GetEffectiveScale()
        sW, sH = math.max(1, frame:GetWidth() * es), math.max(1, frame:GetHeight() * es)
        grip:SetScript("OnUpdate", Drag)
    end)
    grip:SetScript("OnMouseUp", function()
        if not grip:GetScript("OnUpdate") then return end
        grip:SetScript("OnUpdate", nil)
        SnapFrame()
        Layout() -- the other windows follow the new size
        if options and options:IsShown() then options:Hide(); options:Show() end -- Size slider shows it
    end)
    grip:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine("Resize", 1, 0.82, 0)
        GameTooltip:Show()
    end)
    grip:SetScript("OnLeave", function() GameTooltip:Hide() end)
end

local function BuildFrame()
    frame = CreateFrame("Frame", "SimpleSessionTrackerFrame", UIParent)
    frame:SetWidth(db.width or WIDTH)
    frame:SetScale(db.scale) -- before placing it: the saved spot is stored at this size
    frame:SetFrameStrata("MEDIUM")
    frame:SetClampedToScreen(true)
    frame:SetMovable(true)
    Draggable(frame, frame)

    bg = frame:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()

    local title = CreateFrame("Frame", nil, frame)
    title:SetPoint("TOPLEFT"); title:SetPoint("TOPRIGHT"); title:SetHeight(TITLE_H)
    local tbg = title:CreateTexture(nil, "ARTWORK")
    tbg:SetAllPoints(); tbg:SetColorTexture(0.12, 0.12, 0.14, 0.95)
    Draggable(title, frame)

    TitleButton(title, "X", { "Hide window", "Bring it back with the minimap button or /sst show." }, function() SetShown(false) end, -2)
    TitleButton(title, "R", { "Reset session", "Sets the session's time, XP, coin and loot back to zero. Asks first. Dungeon runs are kept." }, ConfirmReset, -22)
    pauseBtn = TitleButton(title, "II", { "Pause / resume", "Stops the session timer (and a dungeon run's timer) while you're away. XP and loot still count." },
        function() spend.TogglePause() end, -42)
    -- the resume (play) icon: a solid triangle drawn from 1-pixel columns, in the same gold as the "II"
    pauseBtn.play = {}
    for i = 0, 4 do
        local t = pauseBtn:CreateTexture(nil, "ARTWORK")
        PixelSize(t, 1, 9 - 2 * i)
        PixelPoint(t, "BOTTOMLEFT", pauseBtn, "BOTTOMLEFT", 7 + i, 3 + i)
        if t.SetSnapToPixelGrid then t:SetSnapToPixelGrid(true); t:SetTexelSnappingBias(0) end
        t:SetColorTexture(1, 0.82, 0, 1)
        t:Hide()
        pauseBtn.play[#pauseBtn.play + 1] = t
    end
    TitleButton(title, nil, { "Settings", "Rows, per-hour rates, size, opacity, dungeon runs, the sources window and more." },
        function() ToggleOptions() end, -62, "Interface\\Buttons\\UI-OptionsButton")
    lockBtn = TitleButton(title, nil, function()
        if db.locked then return "Window locked", "Click to unlock, then drag the window to move it." end
        return "Window unlocked", "Drag to move it. Click to lock it in place."
    end, function() SetLocked(not db.locked) end, -82)
    MakeLockIcon(lockBtn)
    RefreshLock()

    -- the title text is a button: click it for the session / dungeon run list
    local tb = CreateFrame("Button", nil, title)
    tb:SetPoint("TOPLEFT"); tb:SetPoint("BOTTOMRIGHT", lockBtn, "BOTTOMLEFT", -2, 0)
    Draggable(tb, frame)
    titleText = tb:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    titleText:SetPoint("LEFT", 6, 0); titleText:SetPoint("RIGHT", -2, 0)
    titleText:SetJustifyH("LEFT"); titleText:SetWordWrap(false)
    -- one click: the session / run list. Double-click: shrink to one line and back.
    tb:SetScript("OnClick", function(self)
        if self.dragging then self.dragging = nil; return end
        -- a click hides the tooltip until the cursor leaves the title (the list it opens is in the way)
        self.noTip = true
        if GameTooltip:IsOwned(self) then GameTooltip:Hide() end
        if C_Timer and C_Timer.After then
            self.pending = true
            C_Timer.After(0.3, function()
                if self.pending then self.pending = nil; ToggleMenu() end
            end)
        else
            ToggleMenu()
        end
    end)
    tb:SetScript("OnDoubleClick", function(self)
        self.pending = nil
        if menu then menu:Hide() end
        db.collapsed = not db.collapsed
        Layout()
    end)
    -- the tooltip shows only while the cursor is over the title text itself, not the empty bar
    local function TitleTip(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        TipTitle("Showing: " .. SegmentName(db.view), "Click to switch between the whole session, past sessions, your dungeon runs, zone visits and finished levels."
            .. (db.recordDungeons and "" or " Turn on \"Record dungeon runs\" in settings to save runs."))
        GameTooltip:AddLine(db.collapsed and "Double-click to show all rows again." or "Double-click to shrink the window to one line.", 0.6, 0.6, 0.6, true)
        GameTooltip:Show()
    end
    tb:SetScript("OnUpdate", function(self)
        if not spend.Hovered(self) then return end -- not through a window on top of this one
        local left = titleText:GetLeft()
        local x = GetCursorPosition() / self:GetEffectiveScale()
        local over = left and x >= left - 2 and x <= left + titleText:GetStringWidth() + 2
        if self.noTip or (menu and menu:IsShown()) then over = false end -- no tooltip while the list is open
        if over and not GameTooltip:IsOwned(self) then TitleTip(self)
        elseif not over and GameTooltip:IsOwned(self) then GameTooltip:Hide() end
    end)
    tb:SetScript("OnLeave", function(self) self.noTip = nil; if GameTooltip:IsOwned(self) then GameTooltip:Hide() end end)

    for _, def in ipairs(ROWS) do
        local r = CreateFrame("Frame", nil, frame)
        r:SetHeight(ROW_H)
        local fill = r:CreateTexture(nil, "ARTWORK")
        fill:SetAllPoints(); fill:SetColorTexture(def.color[1], def.color[2], def.color[3], 0.22)
        local stripe = r:CreateTexture(nil, "OVERLAY")
        stripe:SetPoint("TOPLEFT"); stripe:SetPoint("BOTTOMLEFT"); stripe:SetWidth(3)
        stripe:SetColorTexture(def.color[1], def.color[2], def.color[3], 1)
        r.label = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        r.label:SetPoint("LEFT", 8, 0); r.label:SetText(def.label)
        r.value = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        r.value:SetPoint("RIGHT", -6, 0); r.value:SetJustifyH("RIGHT")
        r.value:SetPoint("LEFT", r.label, "RIGHT", 4, 0); r.value:SetWordWrap(false) -- too long for a narrow window: cut short, never over the label
        r.key = def.key
        r.color = def.color
        Draggable(r, frame)
        r:SetScript("OnEnter", RowTip)
        r:SetScript("OnLeave", function() GameTooltip:Hide() end)
        -- click a row (not Time) to list where that XP or gold came from
        r:SetScript("OnMouseUp", function(self, button)
            if self.dragging then self.dragging = nil; return end
            if button ~= "LeftButton" or NO_EXPAND[self.key] then return end
            db.expanded = (db.expanded ~= self.key) and self.key or nil
            Layout()
            if GameTooltip:IsOwned(self) then RowTip(self) end
        end)
        rows[#rows + 1] = r
    end

    subRows.thumb = frame:CreateTexture(nil, "OVERLAY")
    subRows.thumb:SetWidth(2)
    subRows.thumb:SetColorTexture(1, 1, 1, 0.45)
    subRows.thumb:Hide()
    for i = 1, SUB_ROWS do
        local sr = CreateFrame("Frame", nil, frame)
        sr:SetHeight(SUB_H)
        sr.fill = sr:CreateTexture(nil, "ARTWORK")
        sr.fill:SetPoint("TOPLEFT"); sr.fill:SetPoint("BOTTOMLEFT")
        sr.value = sr:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        sr.value:SetPoint("RIGHT", -6, 0); sr.value:SetJustifyH("RIGHT")
        sr.label = sr:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        sr.label:SetPoint("LEFT", 4, 0); sr.label:SetPoint("RIGHT", sr.value, "LEFT", -6, 0)
        sr.label:SetJustifyH("LEFT"); sr.label:SetWordWrap(false)
        sr.label:SetTextColor(0.85, 0.85, 0.85)
        Draggable(sr, frame)
        sr:SetScript("OnMouseUp", function(self, button)
            if self.dragging then self.dragging = nil; return end
            local e = self.entry
            if button == "LeftButton" and e and e.header then
                db.lootOpen[e.header] = not db.lootOpen[e.header]
                Render()
            end
        end)
        sr:EnableMouseWheel(true)
        -- hover: the item's own tooltip, or what a mob / source gave you
        local function SubTip(self)
            GameTooltip:Hide()
            local ok, err = pcall(spend.SubTip, self, s)
            if not ok then spend.Oops("tooltip", err) end
        end
        sr:SetScript("OnEnter", SubTip)
        sr:SetScript("OnLeave", function() GameTooltip:Hide() end)
        sr:SetScript("OnMouseWheel", function(self, delta)
            if not spend.Hovered(self) then return end -- scrolling over a window on top that doesn't use the wheel
            subRows.offset = (subRows.offset or 0) - delta
            Render()
            SubTip(self) -- the line under the mouse changed
        end)
        sr:Hide()
        subRows[i] = sr
    end
    spend.MainGrip()

    frame:ClearAllPoints()
    local p = db.pos
    if p then frame:SetPoint(p[1], UIParent, p[2] or p[1], p[3], p[4])
    else frame:SetPoint("RIGHT", UIParent, "RIGHT", -40, -120) end
    Layout()
    SetView(db.view)
    if db.hidden then frame:Hide() end
end

------------------------------------------------------------------------
-- session / dungeon run list (click the title)
------------------------------------------------------------------------
do -- own scope: keeps its helpers out of the file's 200-local limit
local function MenuItem(i)
    menu.items = menu.items or {}
    local b = menu.items[i]
    if not b then
        b = CreateFrame("Button", nil, menu)
        b:SetHeight(16)
        b.r = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        b.r:SetPoint("RIGHT", -6, 0); b.r:SetJustifyH("RIGHT")
        b.l = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        b.l:SetPoint("LEFT", 6, 0); b.l:SetPoint("RIGHT", b.r, "LEFT", -6, 0)
        b.l:SetJustifyH("LEFT"); b.l:SetWordWrap(false)
        local hl = b:CreateTexture(nil, "HIGHLIGHT")
        hl:SetAllPoints(); hl:SetColorTexture(1, 1, 1, 0.12)
        b:SetScript("OnEnter", function(self)
            if not (self.seg or self.tip) then return end
            GameTooltip:SetOwner(self, "ANCHOR_NONE")
            local x = menu:GetCenter()
            if x and x > UIParent:GetWidth() / 2 then GameTooltip:SetPoint("TOPRIGHT", menu, "TOPLEFT", -4, 0)
            else GameTooltip:SetPoint("TOPLEFT", menu, "TOPRIGHT", 4, 0) end
            if self.tip then pcall(self.tip); GameTooltip:Show(); return end
            SegmentTip(self.seg)
            GameTooltip:AddLine(" "); GameTooltip:AddLine("Click to show it in the window.", 0.6, 0.6, 0.6)
            GameTooltip:Show()
        end)
        b:SetScript("OnLeave", function() GameTooltip:Hide() end)
        menu.items[i] = b
    end
    return b
end

local function BuildMenu()
    menu = CreateFrame("Frame", "SimpleSessionTrackerRuns", frame)
    menu:SetFrameStrata("DIALOG")
    menu:SetClampedToScreen(true)
    menu:EnableMouse(true)
    local mbg = menu:CreateTexture(nil, "BACKGROUND")
    mbg:SetAllPoints(); mbg:SetColorTexture(0.06, 0.06, 0.07, 0.97)
    menu:Hide()
end

local function NormalList(Add, Mark)
    Add({ text = Mark("session") .. "Current session", right = Dur(db.session.elapsed), view = "session", seg = db.session })
    if spend.LifeOn() then
        local acctLife = SimpleSessionTrackerAccountDB.life
        Add({ text = Mark("life") .. "|cffffe08aLifetime: " .. (UnitName("player") or "this character") .. "|r", right = Dur(db.life.elapsed), view = "life", seg = db.life })
        Add({ text = Mark("acct") .. "|cffffe08aLifetime: all characters|r", right = Dur(acctLife.elapsed), view = "acct", seg = acctLife })
    end
    if db.run then
        Add({ text = Mark("run") .. "|cff66ccffNow: " .. db.run.name .. "|r", right = Dur(db.run.elapsed), view = "run", seg = db.run })
    end
    local visit = ViewSeg("zone")
    if visit then
        Add({ text = Mark("zone") .. "|cff73cc8cZone: " .. visit.name .. "|r", right = visit.waiting and "|cff888888not started|r" or Dur(visit.elapsed), view = "zone", seg = visit })
    end
    if not db.recordDungeons then
        Add({ text = "|cff888888Dungeon runs are off (settings)|r" })
    end
    menu.runPage = math.min(menu.runPage or 0, math.max(0, math.ceil(#db.history / PAGE) - 1))
    menu.zonePage = math.min(menu.zonePage or 0, math.max(0, math.ceil(#db.visits / PAGE) - 1))
    menu.lvlPage = math.min(menu.lvlPage or 0, math.max(0, math.ceil(#db.levelLog / 5) - 1))
    menu.sesPage = math.min(menu.sesPage or 0, math.max(0, math.ceil(#db.sessions / PAGE) - 1))
    local function Pager(count, key, what, size)
        local page = menu[key]
        size = size or PAGE
        local first, last = page * size + 1, math.min(count, (page + 1) * size)
        return first, last, function()
            if page > 0 then
                Add({ text = "|cff66ccff^ Newer " .. what .. "|r", page = { key, -1 } })
            end
            if last < count then
                Add({ text = "|cff66ccffv Older " .. what .. "|r", right = "|cff888888" .. (count - last) .. " more|r", page = { key, 1 } })
            end
        end
    end
    if #db.history > 0 then
        Add({ text = "|cffffd100Dungeon & battleground runs|r  |cff888888" .. #db.history .. "|r" })
        local first, last, more = Pager(#db.history, "runPage", "runs")
        for i = first, last do
            local h = db.history[i]
            local v = "h:" .. i
            local tag = (h.result == "Win" and "  |cff66ff66W|r") or (h.result == "Loss" and "  |cffff6666L|r") or ""
            Add({ text = Mark(v) .. h.name .. tag, right = Dur(h.elapsed) .. "  |cff888888" .. date("%b %d", h.ended or h.started) .. "|r", view = v, seg = h })
        end
        more()
    elseif db.recordDungeons and not db.run then
        Add({ text = "|cff888888No runs yet: enter a dungeon|r" })
    end
    if #db.visits > 0 then
        Add({ text = "|cffffd100Zone visits|r  |cff888888" .. #db.visits .. "|r" })
        local first, last, more = Pager(#db.visits, "zonePage", "visits")
        for i = first, last do
            local z = db.visits[i]
            local v = "v:" .. i
            Add({ text = Mark(v) .. z.name, right = Dur(z.elapsed) .. "  |cff888888" .. date("%b %d", z.ended or z.started) .. "|r", view = v, seg = z })
        end
        more()
    end
    if #db.levelLog > 0 then
        Add({ text = "|cffffd100Levels|r  |cff888888" .. #db.levelLog .. "|r" })
        local first, last, more = Pager(#db.levelLog, "lvlPage", "levels", 5) -- fewer: the list is long already
        for i = first, last do
            local l = db.levelLog[i]
            local v = "l:" .. i
            Add({ text = Mark(v) .. l.name .. (l.part and "  |cff888888part|r" or ""), right = Dur(l.elapsed) .. "  |cff888888" .. date("%b %d", l.ended or l.started) .. "|r", view = v, seg = l })
        end
        more()
    end
    if #db.sessions > 0 then
        Add({ text = "|cffffd100Past sessions|r  |cff888888" .. #db.sessions .. "|r" })
        local first, last, more = Pager(#db.sessions, "sesPage", "sessions")
        for i = first, last do
            local p = db.sessions[i]
            local v = "p:" .. i
            Add({ text = Mark(v) .. "Session " .. date("%b %d  %H:%M", p.started), right = Dur(p.elapsed), view = v, seg = p })
        end
        more()
    end
    Add({ text = "|cffffd100Daily graph...|r", action = function() SetGraphShown(true) end })
    Add({ text = "|cffffd100Your characters|r", right = "|cff888888hover|r", tip = spend.AltsTip })
    Add({ text = "|cffffd100Copy as text...|r", action = function() spend.Try("copy as text", spend.ShowExport) end })
    if #db.history > 0 or #db.visits > 0 or #db.levelLog > 0 or #db.sessions > 0 then
        Add({ text = "|cffff6666Delete history|r", clear = true })
    end
end

local function FillMenu()
    local list = {}
    local function Add(e) list[#list + 1] = e end
    local function Mark(v) return db.view == v and "|cffffd100> |r" or "" end
    if not (spend.FindList and spend.FindList(Add, Mark)) then NormalList(Add, Mark) end -- matches while searching (Search.lua)

    local y = -4 - (spend.FindBox and spend.FindBox(menu) or 0) -- the search box is on top
    for i, e in ipairs(list) do
        local b = MenuItem(i)
        b:ClearAllPoints()
        b:SetPoint("TOPLEFT", 2, y); b:SetPoint("TOPRIGHT", -2, y)
        b.l:SetText(e.text); b.r:SetText(e.right or "")
        b.seg, b.tip = e.seg, e.tip
        local clickable = e.view or e.clear or e.action or e.page or e.turn or e.tip
        b:EnableMouse(clickable and true or false)
        b:SetScript("OnClick", function()
            if e.page then -- older / newer: stay open
                menu[e.page[1]] = math.max(0, (menu[e.page[1]] or 0) + e.page[2])
                FillMenu()
                return
            end
            if e.turn then e.turn(); FillMenu(); return end -- the same for search matches
            if e.tip then return end -- hover-only line
            menu:Hide()
            if e.clear then StaticPopup_Show("SIMPLESESSIONTRACKER_CLEARRUNS")
            elseif e.action then e.action()
            else
                db.zoneBack = nil -- your own pick stays
                local v, kind, i = e.view, e.view:match("^(%a:)(%d+)$")
                i = tonumber(i)
                while i and ViewSeg(v) and ViewSeg(v) ~= e.seg do i = i + 1; v = kind .. i end -- one saved since the list was drawn moved it down
                SetView(v)
            end
        end)
        b:Show()
        y = y - 16
    end
    for i = #list + 1, #(menu.items or {}) do menu.items[i]:Hide() end
    menu:SetSize(WIDTH, -y + 4)
    -- a long list in a big window: shrink it to the screen (its own scale comes on top of the window's)
    menu:SetScale(math.min(1, (UIParent:GetHeight() - 20) * UIParent:GetEffectiveScale() / ((-y + 4) * frame:GetEffectiveScale())))
    menu:ClearAllPoints() -- the offset goes by the list's scale, which changes with its length (paging, searching)
    menu:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, -TITLE_H / menu:GetScale())
end
spend.MenuFill = FillMenu

ToggleMenu = function()
    if not menu then BuildMenu() end
    if menu:IsShown() then menu:Hide(); return end
    if spend.FindReset then spend.FindReset() end
    FillMenu()
    menu:Show()
end
end -- session / dungeon run list

------------------------------------------------------------------------
-- sources window: bars of which mobs give the most XP or gold
------------------------------------------------------------------------
do -- own scope: keeps its helpers out of the file's 200-local limit
local MODES = {
    xp = { label = "XP sources", color = { 0.62, 0.45, 1.00 } },
    gold = { label = "Gold sources", color = { 1.00, 0.82, 0.00 } },
}

local function SourceList()
    if db.sources.mode == "gold" then return Top(GoldBySource(s), MAX_BARS) end
    return Top(s.src.xp, MAX_BARS, OtherXP(s))
end

local function BarTip(bar)
    local e = bar.entry
    if not e then return end
    Anchor(bar)
    local gold = db.sources.mode == "gold"
    local total = gold and (s.coin + s.loot) or s.xp
    TipTitle(e.name)
    if gold then
        TipLine("Total", Money(e.v))
        TipLine("Gold", Money(s.src.coin[e.name] or 0))
        TipLine("Items (vendor)", Money(s.src.loot[e.name] or 0))
    else
        TipLine("XP", Comma(e.v))
    end
    if total > 0 then TipLine("Share", string.format("%.1f%%", e.v / total * 100)) end
    local kills = s.src.kills[e.name]
    if kills and kills > 0 then
        TipLine("Kills", Comma(kills))
        TipLine(gold and "Per kill" or "XP per kill", gold and Money(e.v / kills) or Comma(e.v / kills))
    end
    if e.name == SRC_QUEST then
        GameTooltip:AddLine("Quest turn-ins: their XP, reward gold and the vendor value of reward items.", 0.8, 0.8, 0.8, true)
    elseif e.other then
        GameTooltip:AddLine("XP that didn't come from a kill or a quest: discovering places and the like.", 0.8, 0.8, 0.8, true)
    elseif e.name == SRC_GROUP then
        GameTooltip:AddLine("Your share of coin another group member looted.", 0.8, 0.8, 0.8, true)
    elseif e.name == SRC_OBJECT then
        GameTooltip:AddLine("Chests, mining and herb nodes, fishing and other world objects.", 0.8, 0.8, 0.8, true)
    elseif e.name == SRC_ITEM then
        GameTooltip:AddLine("Things you opened from your bags, like clams and lockboxes.", 0.8, 0.8, 0.8, true)
    elseif e.name == spend.PICK then
        GameTooltip:AddLine("Gold and items from pockets you picked. Lockboxes you open later count as opened containers.", 0.8, 0.8, 0.8, true)
    elseif e.name == SRC_OTHER then
        GameTooltip:AddLine("Loot whose source couldn't be told.", 0.8, 0.8, 0.8, true)
    end
    GameTooltip:Show()
end

local function BuildSources()
    local f = CreateFrame("Frame", "SimpleSessionTrackerSources", UIParent)
    srcFrame = f
    f:SetWidth(WIDTH)
    f:SetScale(db.scale)
    f:SetFrameStrata("MEDIUM")
    f:SetClampedToScreen(true)
    f:SetMovable(true)
    Draggable(f, f)
    f.bg = f:CreateTexture(nil, "BACKGROUND")
    f.bg:SetAllPoints(); f.bg:SetColorTexture(0.05, 0.05, 0.06, db.alpha)

    local title = CreateFrame("Frame", nil, f)
    title:SetPoint("TOPLEFT"); title:SetPoint("TOPRIGHT"); title:SetHeight(TITLE_H)
    local tbg = title:CreateTexture(nil, "ARTWORK")
    tbg:SetAllPoints(); tbg:SetColorTexture(0.12, 0.12, 0.14, 0.95)
    Draggable(title, f)
    f.title = title:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    f.title:SetPoint("LEFT", 6, 0); f.title:SetPoint("RIGHT", -64, 0)
    f.title:SetJustifyH("LEFT"); f.title:SetWordWrap(false)
    title:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        TipTitle("Sources", "Which mobs and places gave you the most XP or gold, for whatever the main window is showing (whole session or a dungeon run). Switch with XP / G.")
        GameTooltip:Show()
    end)
    title:SetScript("OnLeave", function() GameTooltip:Hide() end)

    TitleButton(title, "X", { "Hide sources", "Turn it back on in settings or with /sst sources." }, function() SetSourcesShown(false); spend.SyncOptions() end, -2)
    f.goldBtn = TitleButton(title, "G", { "Gold sources", "Gold looted plus the vendor value of items, by mob or source." },
        function() db.sources.mode = "gold"; RenderSources() end, -22)
    f.xpBtn = TitleButton(title, "XP", { "XP sources", "XP by the mob you killed. Quests and exploring are grouped together." },
        function() db.sources.mode = "xp"; RenderSources() end, -42)

    f.bars = {}
    for i = 1, MAX_BARS do
        local b = CreateFrame("Frame", nil, f)
        b:SetHeight(ROW_H)
        b:SetPoint("TOPLEFT", 1, -(TITLE_H + 1 + (i - 1) * (ROW_H + 1)))
        b:SetPoint("TOPRIGHT", -1, -(TITLE_H + 1 + (i - 1) * (ROW_H + 1)))
        local back = b:CreateTexture(nil, "BACKGROUND")
        back:SetAllPoints(); back:SetColorTexture(1, 1, 1, 0.04)
        b.fill = b:CreateTexture(nil, "ARTWORK")
        b.fill:SetPoint("TOPLEFT"); b.fill:SetPoint("BOTTOMLEFT")
        b.value = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        b.value:SetPoint("RIGHT", -6, 0); b.value:SetJustifyH("RIGHT")
        b.label = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        b.label:SetPoint("LEFT", 6, 0); b.label:SetPoint("RIGHT", b.value, "LEFT", -6, 0)
        b.label:SetJustifyH("LEFT"); b.label:SetWordWrap(false)
        Draggable(b, f)
        b:SetScript("OnEnter", BarTip)
        b:SetScript("OnLeave", function() GameTooltip:Hide() end)
        f.bars[i] = b
    end

    f:ClearAllPoints()
    local p = db.sources.pos
    if p then f:SetPoint(p[1], UIParent, p[2] or p[1], p[3], p[4])
    else f:SetPoint("TOPLEFT", frame, "BOTTOMLEFT", 0, -6) end
    db.sources.pos = SnapWindow(f) or db.sources.pos
end

RenderSources = function()
    local f = srcFrame
    if not (f and f:IsShown() and s) then return end
    local mode = MODES[db.sources.mode] and db.sources.mode or "xp"
    local m = MODES[mode]
    f.title:SetText(m.label .. "  |cff999999" .. SegmentName(db.view) .. "|r")
    f.xpBtn.text:SetTextColor(mode == "xp" and 1 or 0.5, mode == "xp" and 0.82 or 0.5, mode == "xp" and 0 or 0.5)
    f.goldBtn.text:SetTextColor(mode == "gold" and 1 or 0.5, mode == "gold" and 0.82 or 0.5, mode == "gold" and 0 or 0.5)

    local list = SourceList()
    local total = mode == "gold" and (s.coin + s.loot) or s.xp
    local top = list[1] and list[1].v or 0
    local width = f:GetWidth() - 2
    local shown = math.max(1, #list)
    for i, b in ipairs(f.bars) do
        local e = list[i]
        b.entry = e
        if e then
            b.label:SetText(i .. ". " .. e.name)
            local pct = total > 0 and string.format("  |cff999999%d%%|r", math.floor(e.v / total * 100 + 0.5)) or ""
            local k = not e.other and s.src.kills[e.name]
            b.value:SetText((mode == "gold" and Money(e.v, true) or Short(e.v)) .. pct
                .. (k and k > 0 and ("  |cff999999(" .. k .. ")|r") or ""))
            b.fill:SetWidth(math.max(1, width * (top > 0 and e.v / top or 0)))
            b.fill:SetColorTexture(m.color[1], m.color[2], m.color[3], e.other and 0.15 or 0.35)
            b.fill:Show(); b:Show()
        elseif i == 1 then
            b.label:SetText("|cff888888Nothing yet: kill or loot something|r"); b.value:SetText("")
            b.fill:Hide(); b:Show()
        else
            b:Hide()
        end
    end
    f:SetHeight(TITLE_H + 1 + shown * (ROW_H + 1))
end

SetSourcesShown = function(show)
    db.sources.show = show and true or false
    if show then
        if not srcFrame then BuildSources() end
        srcFrame:Show(); RenderSources()
    elseif srcFrame then
        srcFrame:Hide()
    end
end
end -- sources window

------------------------------------------------------------------------
-- dungeon runs: recorded alongside the session while you're inside a dungeon or raid
------------------------------------------------------------------------
-- A new dungeon run waits (clock stopped) until the first mob dies. This client doesn't let addons read the
-- combat log (registering for it is blocked), so a kill is noticed from: the kill XP message, your target
-- or mouseover dying (checked every second), or opening loot.
function spend.KillCheck()
    local run = db and db.run
    if not (run and run.waiting and not run.outsideSince) then return end
    for _, u in ipairs({ "target", "mouseover" }) do
        local ok, dead = pcall(function()
            if not UnitExists(u) then return false end
            local d, friend = UnitIsDead(u), UnitIsFriend("player", u)
            if issecretvalue and (issecretvalue(d) or issecretvalue(friend)) then return false end
            return d and not friend and not UnitIsPlayer(u)
        end)
        if ok and dead then spend.RunStart(); return end
    end
end
function spend.RunStart()
    local run = db and db.run
    if run and run.waiting and not run.outsideSince then
        run.waiting = nil
        run.started = time()
        print(TAG .. "first kill: " .. run.name .. " timer started.")
        if Render then Render() end
    end
end

FinishRun = function()
    local run = db.run
    if not run then return end
    db.run = nil
    local leftAt = run.outsideSince
    spend.FightPart(run)
    run.ended = run.outsideSince or spend.loggedOutAt or time() -- a paused run ended when you left, not when the pause ran out
    run.outsideSince, run.resumedFrom, run.viewBack, run.finalOut, run.backAt, run.copy = nil, nil, nil, nil, nil, nil
    local saved = run.elapsed >= 30 or next(run.bosses or {}) ~= nil -- a boss kill is always kept (a lone boss is the first kill: no time yet)
    if saved then
        local ok, err = pcall(spend.BestClear, run)
        if not ok then spend.Oops("best clear", err) end
        table.insert(db.history, 1, run)
        print(TAG .. "saved " .. (run.pvp and "battleground" or "dungeon run") .. ": " .. run.name .. (run.result and (" (" .. run.result .. ", ") or " (") .. Dur(run.elapsed) .. "). Click the window title to see it.")
        -- only for a run that ends while you're inside or soon after you left (not the 90-minute limit or a login)
        if db.runSummary and not run.pvp and spend.seenReady and (not leftAt or time() - leftAt < 600) then
            local ok, err = pcall(spend.PostRunSummary, run, leftAt); if not ok then spend.Oops("run summary", err) end
        end
    end
    if db.view == "run" then
        db.view = "session" -- back to the whole session; the run is in the list
    elseif saved then
        ShiftView("h")
    end
    SetView(db.view)
end

local function CheckZone()
    if not (db.recordDungeons or db.recordPvP) then spend.loggedOutAt = nil return end
    local inInstance, kind = IsInInstance()
    if not (inInstance and (kind == "pvp" or kind == "arena")) then spend.bgSkip = nil end -- out of that battleground
    local run = db.run
    local pvpZone = kind == "pvp" or kind == "arena"
    if inInstance and ((db.recordDungeons and (kind == "party" or kind == "raid")) or (db.recordPvP and pvpZone)) then
        local name, _, _, _, _, _, _, id = GetInstanceInfo()
        if not spend.Seen(name) then name = nil end
        if not spend.Seen(id) then id = run and run.id end -- hidden: taken as the dungeon the open run is in
        if pvpZone and ((run and not run.pvp) or spend.bgSkip) then
            -- a battleground during a dungeon run (queue popped inside, or joined while it's paused): the run
            -- pauses and waits for you, and this battleground isn't recorded as a run (even if the run ends meanwhile)
            spend.bgSkip = true
            if run and not run.outsideSince then
                run.outsideSince = time()
                if db.view == "run" then db.view = "session"; run.viewBack = true end
                print(TAG .. "battleground: " .. run.name .. " run paused. Walk back in to carry on.")
            end
            SetView(db.view)
            spend.loggedOutAt = nil
            return
        end
        if run and run.id == id and not run.finalOut then
            -- logged back in inside: if a boss shows this is a new copy, the old run ended at logout
            if not run.outsideSince and spend.loggedOutAt then run.resumedFrom = spend.loggedOutAt end
            if run.outsideSince and not UnitIsDeadOrGhost("player") then
                print(TAG .. "back in " .. run.name .. ": run resumed.")
            end
            -- kept in case a boss that's up again shows it was reset meanwhile: the old run ended when you left
            if run.outsideSince or spend.loggedOutAt then run.backAt = math.floor(run.elapsed or 0) end -- kills after this are in the copy you're in now
            if run.outsideSince then run.resumedFrom = run.outsideSince end
            run.outsideSince = nil -- back in: from outside, a corpse run, or logged back in inside
            run.finalOut = nil
            if run.viewBack and db.view == "session" then db.view = "run"; SetView(db.view) end -- the window goes back to the run
            run.viewBack = nil
        elseif not run and db.cleared and db.cleared.id == id and time() - (db.cleared.at or 0) < RUN_GRACE then
            -- still in a dungeon you've cleared (or ran back to your corpse in): no new run for its leftover
            -- trash. Walking out and back in, a reset or a boss kill starts one.
        else
            if run then
                run.outsideSince = run.outsideSince or spend.loggedOutAt -- ended when you left or logged out
                FinishRun()
            end
            db.cleared = nil
            db.run = NewSegment(name or "Dungeon")
            db.run.id = id
            db.run.pvp = pvpZone or nil
            db.run.waiting = not pvpZone or nil -- dungeon clock starts on the first kill
            db.run.late = not pvpZone and spend.loggedOutAt and true or nil -- logged in inside: not from the start
            print(TAG .. "recording " .. (pvpZone and "battleground: " or "dungeon run: ") .. db.run.name
                .. (pvpZone and "" or " (timer starts on the first kill)") .. ". Your whole session keeps counting too.")
            if db.view == "session" then db.view = "run" end -- show the run while you're in it
        end
    elseif run and not run.outsideSince then
        if run.pvp or (run.waiting and not UnitIsDeadOrGhost("player")) then
            FinishRun() -- a battleground is over once you leave; a run with no kill yet has nothing to keep
        elseif run.cleared and not UnitIsDeadOrGhost("player") then
            -- walked out after the final boss (with some bosses skipped): the run is done, and walking in
            -- again is the next one. Most resets are the party leader's, which the game doesn't tell you
            -- about, so waiting to see if you come back would mix two runs. Logged out inside: it ended then.
            run.outsideSince = spend.loggedOutAt or time()
            FinishRun()
        else
            -- left the dungeon (walked out, hearthed, released after dying): the run pauses and carries
            -- on when you walk back in. It ends on an instance reset, a different dungeon, /sst endrun,
            -- or after RUN_GRACE outside (a reset is noticed sooner: the reset message, or a boss that's up again).
            -- Logging in outside: the pause counts from when you logged out.
            run.outsideSince = spend.loggedOutAt or time()
            -- the window shows your session while the run is paused (and goes back to the run when you return)
            if db.view == "run" and not UnitIsDeadOrGhost("player") then db.view = "session"; run.viewBack = true; SetView(db.view) end
            if not UnitIsDeadOrGhost("player") then
                print(TAG .. "left " .. run.name .. ": run paused. Walk back in to carry on; it ends after "
                    .. math.floor(RUN_GRACE / 60) .. " min outside, on an instance reset, or with /sst endrun.")
            end
        end
    end
    if not inInstance and not UnitIsDeadOrGhost("player") then db.cleared = nil end -- out of the cleared dungeon: the next time in is a new run
    spend.loggedOutAt = nil
    SetView(db.view)
end
spend.CheckZone = CheckZone -- for RestoreDefaults, which is above it

-- died inside, released and came back to life outside: the window shows your session while the run is paused
do
    local f = CreateFrame("Frame")
    f:RegisterEvent("PLAYER_ALIVE")
    f:RegisterEvent("PLAYER_UNGHOST")
    f:SetScript("OnEvent", function()
        local ok, err = pcall(function()
            local run = db and db.run
            local out = db and not UnitIsDeadOrGhost("player") and not IsInInstance()
            if out then db.cleared = nil end
            if out and run and run.outsideSince and run.cleared and not run.pvp then
                FinishRun() -- died after the final boss and came back to life outside: it ends like walking out
                return
            end
            if run and run.outsideSince and db.view == "run" and not UnitIsDeadOrGhost("player") and not IsInInstance() then
                db.view = "session"; run.viewBack = true; SetView(db.view)
            end
        end)
        if not ok then spend.Oops("back to life", err) end
    end)
end

-- Bosses: which ones a dungeon run has killed (with the run time) and which are left.
-- The list of each dungeon's bosses is BossData.lua, from the game's own encounter list.
-- A kill comes from the game's boss events (ENCOUNTER_END on a win, BOSS_KILL); both can fire for one kill.
do
    local BOSSES = SimpleSessionTrackerBosses or {}
    local SAME = SimpleSessionTrackerBossIDs or {}
    local function Data(seg)
        if type(seg) ~= "table" or seg.pvp or type(seg.id) ~= "number" then return nil end
        return BOSSES[seg.id]
    end
    local function HasWings(data)
        for _, b in ipairs(data) do if b.wing then return true end end
        return false
    end
    -- wings with a counted kill
    local function Touched(seg, data)
        local t = {}
        for _, b in ipairs(data) do
            if not b.opt and seg.bosses and seg.bosses[b[1]] then t[b.wing or ""] = true end
        end
        return t
    end
    -- what a run's clear time is compared by: the dungeon, and the wing or wings it was in. Nil before the first
    -- kill where there are wings (not known yet), and for a dungeon the list doesn't know. Second value: the wings
    function spend.ClearKey(seg)
        local data = Data(seg)
        if not data then return nil end
        if not HasWings(data) then return seg.id end
        local names = {}
        for w in pairs(Touched(seg, data)) do names[#names + 1] = w end
        if #names == 0 then return nil end
        table.sort(names)
        local wing = table.concat(names, " + ")
        return seg.id .. ":" .. wing, wing ~= "" and wing or nil
    end
    -- the row shows for a dungeon run (live or saved) the list knows, or one with a boss kill
    function spend.BossRowShown(seg)
        if type(seg) ~= "table" or seg.pvp or type(seg.id) ~= "number" then return false end
        return Data(seg) ~= nil or next(seg.bosses or {}) ~= nil
    end
    -- killed, total (counted bosses in the wings you've been in), cleared; nil for a dungeon the list doesn't know
    function spend.BossCount(seg)
        local data = Data(seg)
        if not data then return nil end
        local wings, touched = HasWings(data), Touched(seg, data)
        local killed, total, lasts, lastsDown = 0, 0, 0, 0
        for _, b in ipairs(data) do
            if not b.opt and (not wings or touched[b.wing or ""]) then
                local down = seg.bosses and seg.bosses[b[1]]
                total = total + 1
                if down then killed = killed + 1 end
                if b.last then
                    lasts = lasts + 1
                    if down then lastsDown = lastsDown + 1 end
                end
            end
        end
        return killed, total, lasts > 0 and lastsDown == lasts
    end
    -- the lines under the opened row: a green check for a boss that's down (with the run time at the kill),
    -- a gray dot for one still to go; the final boss is tagged
    local DOWN = "|TInterface\\RaidFrame\\ReadyCheck-Ready:0|t "
    local TOGO = "|TInterface\\Buttons\\UI-RadioButton:0:0:0:0:64:16:0:16:0:16:120:120:120|t "
    function spend.BossLines(seg)
        local list, known = {}, {}
        local data = Data(seg)
        local names = seg and seg.bossNames or {}
        if data then
            local wings, touched = HasWings(data), Touched(seg, data)
            local all = wings and next(touched) == nil -- no wing started yet: list every wing
            for _, b in ipairs(data) do
                known[b[1]] = true
                local at = seg.bosses and seg.bosses[b[1]]
                if at or (not b.opt and (not wings or all or touched[b.wing or ""])) then
                    local name = names[b[1]] or b.as or b[2]
                    if b.as and name == b[2] then name = b.as end -- the game's encounter name isn't what the boss is called
                    if b.wing then name = name .. "  |cff999999" .. b.wing .. "|r" end
                    if b.opt then name = name .. "  |cff999999(optional)|r" end
                    if b.last then name = name .. "  |cffffd100final|r" end
                    if at then
                        list[#list + 1] = { name = DOWN .. "|cff66ff66" .. name .. "|r", v = 0, vtext = "|cffffffff" .. Dur(at) .. "|r" }
                    else
                        list[#list + 1] = { name = TOGO .. "|cff888888" .. name .. "|r", v = 0, vtext = "|cff888888to go|r" }
                    end
                end
            end
        end
        -- kills the list doesn't have (a new dungeon or boss): by the game's name, in kill order
        local extra = {}
        for id, at in pairs(seg and seg.bosses or {}) do
            if not known[id] then extra[#extra + 1] = { id = id, at = at } end
        end
        table.sort(extra, function(a, b) return a.at < b.at end)
        for _, e in ipairs(extra) do
            list[#list + 1] = { name = DOWN .. "|cff66ff66" .. (names[e.id] or ("Boss " .. e.id)) .. "|r", v = 0, vtext = "|cffffffff" .. Dur(e.at) .. "|r" }
        end
        return list
    end
    -- a cleared run ends and is saved; leftover trash starts no new run until you've been outside
    function spend.EndCleared(run)
        run.finalOut = nil
        db.cleared = { id = run.id, name = run.name, at = time(), bosses = run.bosses }
        FinishRun()
    end
    -- a cleared run is saved the moment its last boss dies, before you've looted it: what that boss gives (XP and kill
    -- in the next seconds, its loot in the next minutes) still goes to the run, as long as you're inside. Its time
    -- doesn't change, and trash killed after the clear stays out, with its loot.
    function spend.ClearedRun(within)
        local c = db.cleared
        local run = c and db.history[1]
        if not (run and run.cleared and run.id == c.id and c.at and run.ended == c.at and IsInInstance()) then return nil end
        return time() - c.at <= within and run or nil
    end
    function spend.TailKill(mob, fn, within)
        local run = spend.ClearedRun(within)
        if run then return fn(run) end
        if db.cleared then
            db.cleared.skip = db.cleared.skip or {}
            db.cleared.skip[mob or "?"] = true
        end
    end
    function spend.TailLoot(src, fn)
        local run = spend.ClearedRun(300)
        local skip = run and db.cleared.skip
        if not run or skip and (skip[src] or skip["?"] or src == SRC_GROUP) then return end
        fn(run)
    end
    -- a boss this run already killed is up again, and you've been outside since: a new copy (someone reset
    -- it). The old run is saved as ended when you left, and a new one starts. True when that happened.
    function spend.BossAgain(id)
        if type(id) ~= "number" or (issecretvalue and issecretvalue(id)) then return end
        id = SAME[id] or id
        local run = db and db.run
        if not run or run.pvp or run.outsideSince or not run.resumedFrom or not IsInInstance() then return end
        local at = run.bosses and run.bosses[id]
        if not at or (run.backAt and at >= run.backAt) then return end -- killed since you came back in: this copy
        print(TAG .. run.name .. " was reset: that run is saved, a new one starts.")
        run.outsideSince = run.resumedFrom
        FinishRun()
        CheckZone()
        if db.run then db.run.late = true end
        return db.run ~= nil
    end
    function spend.BossKill(event, id, name, success)
        if event == "ENCOUNTER_END" and success ~= 1 then return end -- a wipe
        if type(id) ~= "number" or (issecretvalue and issecretvalue(id)) then return end
        id = SAME[id] or id
        -- the second event for the boss that cleared it (both events fire for one kill): nothing to do
        -- (within seconds of the clear: later, the same boss again means a reset copy, which starts a new run)
        if db and not db.run and db.cleared and db.cleared.bosses and db.cleared.bosses[id] and time() - (db.cleared.at or 0) < 15 then return end
        if db and not db.run and db.cleared and IsInInstance() then
            db.cleared = nil -- a boss after the clear (another wing): a new run starts with it
            CheckZone()
            if db.run then db.run.late = true end
        end
        local run = db and db.run
        if not run or run.pvp or run.outsideSince or not IsInInstance() then return end
        if run.bosses and run.bosses[id] then
            if not spend.BossAgain(id) then return end -- the second event for the same kill
            run = db.run
            if not run then return end
        end
        if run.waiting then spend.RunStart() end -- a boss down: the run clock runs from here
        if db.session and db.session.paused then run.late = true end -- its time is missing: no best clear
        run.bosses = run.bosses or {}
        run.bosses[id] = math.floor(run.elapsed or 0)
        if type(name) == "string" and name ~= "" and not (issecretvalue and issecretvalue(name)) then
            run.bossNames = run.bossNames or {}
            run.bossNames[id] = name
        end
        local killed, total, cleared = spend.BossCount(run)
        local was = run.cleared
        run.cleared = cleared or nil -- a boss in another wing opens that wing: not cleared until its last boss is down too
        if cleared and killed and killed >= total then
            -- every boss is down: the run ends here and is saved. Leftover trash in this copy starts
            -- no new run; a reset or another boss (a wing you haven't done) does.
            print(TAG .. run.name .. " cleared in " .. Dur(run.elapsed or 0) .. ": run saved.")
            spend.EndCleared(run)
            return
        end
        if cleared and not was then
            -- the final boss is down but others aren't (killed out of order): the run keeps going, so the
            -- rest still count. It ends when the last one is down, or when you leave the dungeon.
            print(TAG .. "final boss down, " .. (total - killed) .. " to go: the run keeps going until they're down or you leave.")
        end
        if Render then Render() end
    end
    local f = CreateFrame("Frame")
    for _, e in ipairs({ "ENCOUNTER_START", "ENCOUNTER_END", "BOSS_KILL" }) do pcall(f.RegisterEvent, f, e) end
    f:SetScript("OnEvent", function(_, event, id, name, _, _, success)
        if event == "ENCOUNTER_START" then
            local ok, new = pcall(spend.BossAgain, id)
            if ok and new then spend.RunStart() end -- the clock runs from the pull
            return
        end
        pcall(spend.BossKill, event, id, name, success)
    end)
end

-- an instance reset ends the run: "Deadmines has been reset." (the game's own message, any language)
do
    local f = CreateFrame("Frame")
    f:RegisterEvent("CHAT_MSG_SYSTEM")
    local pat = INSTANCE_RESET_SUCCESS and ("^" .. INSTANCE_RESET_SUCCESS:gsub("([%(%)%.%-%+%*%?%[%]%^%$])", "%%%1"):gsub("%%s", "(.+)") .. "$")
    f:SetScript("OnEvent", function(_, _, msg)
        if not (pat and db) then return end
        if type(msg) ~= "string" or (issecretvalue and issecretvalue(msg)) then return end
        local ok, name = pcall(string.match, msg, pat)
        local function Same(a, b) return type(a) == "string" and type(b) == "string" and a:lower():match("^%s*(.-)%s*$") == b:lower():match("^%s*(.-)%s*$") end
        if ok and name and spend.LimitReset then spend.Try("instance limits", spend.LimitReset, name) end
        if ok and name and db.cleared and Same(name, db.cleared.name) then db.cleared = nil end -- the cleared copy is gone
        local run = db.run
        if not (run and run.outsideSince and not run.pvp) then return end
        -- only the paused run's own dungeon: a reset can name other instances too
        if ok and name and Same(name, run.name) then
            print(TAG .. name .. " was reset.")
            local done, err = pcall(FinishRun)
            if not done then spend.Oops("dungeon reset", err) end
        end
    end)
end

-- A reset by someone else (a party leader) sends you no message. It's noticed when a boss the run already killed
-- is up again (spend.BossAgain). Don't try to tell copies apart by the IDs in the GUIDs of mobs or spells: the
-- game scrambles those inside dungeons (new numbers for each one), so they split good runs in two.

------------------------------------------------------------------------
-- graph: bars per day, week or month, for this character, another one, or all of them
------------------------------------------------------------------------
do -- own scope: keeps its helpers out of the file's 200-local limit

-- account-wide daily summaries, so every character can be graphed from any character
local function MyKey() return spend.MyKey() end

local function Summary(d)
    local sold, bought, dep = spend.ah.Totals(d)
    return { elapsed = d.elapsed or 0, xp = d.xp or 0, coin = d.coin or 0, loot = d.loot or 0, net = NetOf(d),
             inc = SumTbl(d.inc or {}), exp = SumTbl(d.exp or {}), ah = sold - bought - dep,
             quests = d.quests or 0, kills = d.kills or 0, deaths = d.deaths or 0, combat = d.combat or 0,
             fights = d.fights or 0, hk = d.hk or 0, honor = d.honor or 0, levels = d.levels or 0, items = d.items or 0 }
end

local function AccountChar()
    SimpleSessionTrackerAccountDB = SimpleSessionTrackerAccountDB or {}
    local acct = SimpleSessionTrackerAccountDB
    acct.chars = acct.chars or {}
    local me = acct.chars[MyKey()]
    if not me then
        me = { days = {} }
        acct.chars[MyKey()] = me
    end
    local name, class = UnitName("player"), select(2, UnitClass("player"))
    if spend.Seen(name) then me.name = name end -- hidden: what was saved before stays
    if spend.Seen(class) then me.class = class end
    pcall(spend.AltSave, me) -- level, gold, rested XP and when, for the Your characters list
    -- the second part of your name (this client's realm slot), so mail can tell your characters apart
    -- from other players with the same first name
    -- (UnitName gives "Gold"; GetUnitName(.., true) gives the full "Gold Wrld" on this client)
    local full = GetUnitName and GetUnitName("player", true)
    if type(full) == "string" and not (issecretvalue and issecretvalue(full)) and type(me.name) == "string" then
        local second = full:sub(#me.name + 1):match("^[%s%-]+(.+)$")
        if full:sub(1, #me.name) == me.name and second and second ~= "" then me.second = second end
    end
    return me, acct
end

SyncAccount = function(allDays)
    if not db or not spend.MyKey() then return end -- your name is hidden: saved the next time it can be read
    local me = AccountChar()
    if allDays then
        for k, d in pairs(db.days) do me.days[k] = Summary(d) end
    else
        for i = 0, 1 do -- yesterday too: its last minute before midnight
            local k = date("%Y-%m-%d", spend.Noon() - i * 86400)
            if db.days[k] then me.days[k] = Summary(db.days[k]) end
        end
    end
end

-- what can be graphed. line = a trend that reads best as a left-to-right line (Auto style)
local METRICS = { list = {
    { key = "xp",     label = "XP",             color = { 0.62, 0.45, 1.00 }, fmt = "num",    line = true, get = function(a) return a.xp end },
    { key = "gold",   label = "Gold (loot)",    color = { 1.00, 0.82, 0.00 }, fmt = "money",  line = true, get = function(a) return a.coin + a.loot end },
    { key = "coin",   label = "Gold looted",    color = { 1.00, 0.90, 0.40 }, fmt = "money",  line = true, get = function(a) return a.coin end },
    { key = "loot",   label = "Vendor value",   color = { 0.30, 0.85, 0.35 }, fmt = "money",  line = true, get = function(a) return a.loot end },
    { key = "net",    label = "Net gold",       color = { 0.40, 0.90, 0.40 }, fmt = "signed", line = true, get = function(a) return a.net end },
    { key = "inc",    label = "Income",         color = { 0.40, 0.90, 0.40 }, fmt = "money",  line = true, get = function(a) return a.inc end },
    { key = "exp",    label = "Expenses",       color = { 0.90, 0.35, 0.35 }, fmt = "money",               get = function(a) return a.exp end },
    { key = "ah",     label = "Auction house",  color = { 0.90, 0.60, 0.25 }, fmt = "signed", line = true, get = function(a) return a.ah end },
    { key = "time",   label = "Time played",    color = { 0.30, 0.65, 1.00 }, fmt = "dur", noRate = true,  get = function(a) return a.elapsed end },
    { key = "combat", label = "Time in combat", color = { 0.75, 0.75, 0.75 }, fmt = "dur", noRate = true,  get = function(a) return a.combat end },
    { key = "kills",  label = "Kills",          color = { 0.85, 0.40, 0.40 }, fmt = "num",                 get = function(a) return a.kills end },
    { key = "quests", label = "Quests",         color = { 0.95, 0.90, 0.40 }, fmt = "num",                 get = function(a) return a.quests end },
    { key = "deaths", label = "Deaths",         color = { 0.60, 0.60, 0.60 }, fmt = "num",                 get = function(a) return a.deaths end },
    { key = "levels", label = "Levels gained",  color = { 0.62, 0.45, 1.00 }, fmt = "num", noRate = true,  get = function(a) return a.levels end },
    { key = "hk",     label = "Honorable kills",color = { 0.90, 0.25, 0.25 }, fmt = "num",                 get = function(a) return a.hk end },
    { key = "honor",  label = "Honor",          color = { 0.90, 0.25, 0.25 }, fmt = "num",    line = true, get = function(a) return a.honor end },
} }
for _, m in ipairs(METRICS.list) do METRICS[m.key] = m end
METRICS.nextStyle = { auto = "line", line = "bars", bars = "auto" }
function METRICS.Fmt(m, v)
    if m.fmt == "money" then return Money(v, true) end
    if m.fmt == "signed" then return SignedMoney(v, true) end
    if m.fmt == "dur" then return Dur(v) end
    if v ~= math.floor(v) and math.abs(v) < 10 then return string.format("%.1f", v) end
    return Short(v)
end

-- the characters to pick from: "me", every other one stored, then "all"
local function CharChoices()
    local list, mine = { "me" }, MyKey()
    local acct = SimpleSessionTrackerAccountDB
    local others = {}
    for k in pairs(acct and acct.chars or {}) do if k ~= mine then others[#others + 1] = k end end
    table.sort(others)
    for _, k in ipairs(others) do list[#list + 1] = k end
    if #others > 0 then list[#list + 1] = "all" end
    return list
end

local function CharLabel(c)
    if c == "me" then return "Me" end
    if c == "all" then return "All" end
    local rec = SimpleSessionTrackerAccountDB and SimpleSessionTrackerAccountDB.chars and SimpleSessionTrackerAccountDB.chars[c]
    local first = c:match("^([^-]+)") or c
    -- two characters with one first name: their second names tell them apart
    if type(rec) == "table" and rec.second then
        for k, o in pairs(SimpleSessionTrackerAccountDB.chars) do
            if k ~= c and (k:match("^([^-]+)") or k) == first then return first .. " " .. rec.second end
        end
    end
    return first
end

-- day records for one calendar day under the chosen character(s)
local function DayRecords(key)
    local c, out = db.graph.char or "me", {}
    local acct = SimpleSessionTrackerAccountDB
    if c == "me" or c == "all" then
        if db.days[key] then out[#out + 1] = { d = db.days[key], who = "me" } end
    end
    if c ~= "me" and acct and acct.chars then
        local mine = MyKey()
        for k, ch in pairs(acct.chars) do
            if k ~= mine and (c == "all" or c == k) and ch.days[key] then
                out[#out + 1] = { d = ch.days[key], who = k }
            end
        end
    end
    return out
end

METRICS.stats = { "elapsed", "xp", "coin", "loot", "net", "inc", "exp", "ah", "quests", "kills", "deaths",
    "combat", "fights", "hk", "honor", "levels", "items" }
local function Aggregate(keys)
    local a = { days = 0, who = {} }
    for _, k in ipairs(METRICS.stats) do a[k] = 0 end
    for _, key in ipairs(keys) do
        local played = false
        for _, r in ipairs(DayRecords(key)) do
            local st = r.who == "me" and Summary(r.d) or r.d -- other characters are stored as summaries
            local w = a.who[r.who] or {}
            for _, k in ipairs(METRICS.stats) do
                local v = tonumber(st[k]) or 0
                a[k] = a[k] + v
                w[k] = (w[k] or 0) + v
            end
            a.who[r.who] = w
            if (st.elapsed or 0) >= 60 then played = true end
        end
        if played then a.days = a.days + 1 end
    end
    return a
end

-- what can be followed minute by minute in the "This session" view (stored in the session's timeline)
for _, k in ipairs({ "xp", "gold", "coin", "loot", "net", "kills", "quests", "deaths", "hk", "honor" }) do METRICS[k].session = true end

spend.TICK = { "LevelTick", "FlightTick", "ShipTick", "CampTick", "KillCheck", "RunGroupTick", "PvPTick", "ZoneTick", "VisitTick", "LevelLogTick", "BrokerText" }
-- a past session's graph keeps at most this many points (evenly spread, the last one kept): enough for its
-- graph, and the saved file stays small (a long session's minute-by-minute points were ~130 KB each)
spend.PAST_TL = 180
function spend.Thin(tl, max)
    if type(tl) ~= "table" or #tl <= max then return tl end
    local keep, n = {}, #tl
    for k = 0, max - 1 do
        local p = tl[math.floor(1 + k * (n - 1) / (max - 1) + 0.5)]
        if keep[#keep] ~= p then keep[#keep + 1] = p end
    end
    return keep
end
-- how much history is kept: high enough that nobody misses it, so the saved file can't grow forever
-- (lifetime totals are kept on their own and never shrink)
spend.KEEP = { sessions = 300, runs = 1000, visits = 500, levels = 200, days = 730 }
-- once at login: past sessions' graphs thinned (saved before this), history past the limits dropped,
-- data older versions left behind removed
function spend.Cleanup()
    -- a damaged entry in a saved list is dropped (or gets its name back), so the rest still loads
    for key, name in pairs({ history = "Dungeon", visits = "Unknown", levelLog = "Level", sessions = "Session" }) do
        for i = #db[key], 1, -1 do
            local e = db[key][i]
            if type(e) ~= "table" then table.remove(db[key], i) elseif type(e.name) ~= "string" then e.name = name end
        end
    end
    for name, v in pairs(db.zoneOpen) do
        if type(v) ~= "table" then db.zoneOpen[name] = nil elseif type(v.name) ~= "string" then v.name = name end
    end
    for k, d in pairs(db.days) do if type(d) ~= "table" then db.days[k] = nil end end
    if type(db.run) ~= "table" then db.run = nil end
    if type(db.life) ~= "table" then db.life = nil end
    if db.levelNow and (type(db.levelNow) ~= "table" or type(db.levelNow.level) ~= "number") then db.levelNow = nil end
    for _, p in ipairs(db.sessions or {}) do if type(p) == "table" then p.tl = spend.Thin(p.tl, spend.PAST_TL) end end
    local K = spend.KEEP
    for _, l in ipairs({ { db.sessions, K.sessions }, { db.history, K.runs }, { db.visits, K.visits }, { db.levelLog, K.levels } }) do
        local t, max = l[1], l[2]
        if type(t) == "table" then for i = #t, max + 1, -1 do t[i] = nil end end -- newest first: the oldest go
    end
    local cut = date("%Y-%m-%d", time() - K.days * 86400)
    local function Trim(days)
        if type(days) ~= "table" then return end
        for k in pairs(days) do if type(k) == "string" and k < cut then days[k] = nil end end
    end
    Trim(db.days)
    local acct = SimpleSessionTrackerAccountDB
    for _, ch in pairs(acct and acct.chars or {}) do
        if type(ch) == "table" then
            Trim(ch.days)
            -- a test build saved zeros at logout: unknown until that character's next login
            if ch.restMax == 0 then ch.rested, ch.restMax = nil, nil; if ch.gold == 0 then ch.gold = nil end end
        end
    end
    -- pretend runs a pre-release test build added (/sst demo) never stay in your runs
    for i = #(db.history or {}), 1, -1 do if type(db.history[i]) == "table" and db.history[i].demo then table.remove(db.history, i) end end
    -- the window was showing a past session, run or day that's gone now: back to this session
    if type(db.view) == "string" and db.view:match("^[hpdvl]:") and not ViewSeg(db.view) then db.view = "session" end
    db.mealDebug, db.mealLog = nil, nil -- old meal timer diagnostics, no longer used
    db.ahUndercutSilver = nil -- the 1 silver undercut option was dropped
    db.demoLog = nil -- self-test results from a pre-release test build
    db.bestClears = nil -- test builds counted some partial clears; rebuilt as bestRuns from your saved runs
end

-- the session's timeline: one sample a minute (thinned past 12 hours), drawn by the "This session" view
spend.Sample = function(ses)
    ses.tl = ses.tl or {}
    local tl, last = ses.tl, ses.tl[#ses.tl]
    if last and ses.elapsed - last.t < 60 then return end
    tl[#tl + 1] = { t = math.floor(ses.elapsed), xp = ses.xp, coin = ses.coin, loot = ses.loot, net = NetOf(ses),
                    kills = ses.kills, quests = ses.quests, deaths = ses.deaths, hk = ses.hk, honor = ses.honor }
    if #tl > 720 then
        local keep = {}
        for i, p in ipairs(tl) do if i > 360 or i % 2 == 1 then keep[#keep + 1] = p end end
        ses.tl = keep
    end
end

-- everything else lives in G (the file is near Lua's limit on local names)
local G = { W = 640, H = 300, MINW = 460, MINH = 230, MAXW = 1600, MAXH = 900, LEFT = 56, BOTTOM = 18, TOOL_H = 18,
            RANGES = { 7, 14, 30, 90, 0 }, PALETTE = { { 0.40, 0.75, 1.00 }, { 1.00, 0.55, 0.25 }, { 0.55, 0.90, 0.45 },
            { 0.95, 0.45, 0.80 }, { 0.95, 0.90, 0.35 }, { 0.70, 0.70, 0.70 } } }

function G.Key(t) return date("%Y-%m-%d", t) end

-- the day keys in period i of n (1 = oldest), with a short and a long label; extra = periods further back
function G.Period(i, n, extra)
    local group = db.graph.group or "day"
    local back = n - i + (db.graph.offset or 0) + (extra or 0)
    local now = spend.Noon()
    if group == "week" then
        local wd = tonumber(date("%w", now)) -- 0 = Sunday
        local monday = now - ((wd + 6) % 7) * 86400 - back * 7 * 86400
        local keys = {}
        for d = 0, 6 do keys[#keys + 1] = G.Key(monday + d * 86400) end
        return keys, date("%m/%d", monday), "Week of " .. date("%b %d", monday)
    elseif group == "month" then
        local y, m = tonumber(date("%Y", now)), tonumber(date("%m", now)) - back
        while m < 1 do m = m + 12; y = y - 1 end
        local keys = {}
        for d = 1, 31 do
            local t = time({ year = y, month = m, day = d, hour = 12 })
            if tonumber(date("%m", t)) == m then keys[#keys + 1] = G.Key(t) end
        end
        local mid = time({ year = y, month = m, day = 15, hour = 12 })
        return keys, date("%b", mid), date("%B %Y", mid)
    end
    local t = now - back * 86400
    return { G.Key(t) }, tostring(tonumber(date("%d", t))), DayLabel(G.Key(t))
end

-- how many periods to show: the chosen range, or (all time) back to the first recorded day
function G.Count()
    local r = db.graph.range or GRAPH_DAYS
    if r > 0 then return r end
    local first = date("%Y-%m-%d")
    local function Scan(days) for k in pairs(days or {}) do if k < first then first = k end end end
    local c = db.graph.char or "me"
    if c == "me" or c == "all" then Scan(db.days) end
    local acct = SimpleSessionTrackerAccountDB
    for k, ch in pairs(acct and acct.chars or {}) do
        if k ~= MyKey() and (c == "all" or c == k) then Scan(ch.days) end
    end
    local y, m, d = first:match("^(%d+)-(%d+)-(%d+)$")
    local t0 = time({ year = tonumber(y), month = tonumber(m), day = tonumber(d), hour = 12 })
    local days = math.floor((spend.Noon() - t0) / 86400 + 0.5) + 1
    local group = db.graph.group or "day"
    local n = group == "week" and math.ceil(days / 7) + 1 or group == "month" and math.ceil(days / 30) + 1 or days
    return math.max(7, math.min(n, 400))
end

-- values for a list of period totals: per hour, running total, or plain
function G.Values(aggs, m, rate, running)
    local v, ok, cumV, cumT = {}, {}, 0, 0
    for i, a in ipairs(aggs) do
        local raw = m.get(a) or 0
        if running then
            cumV, cumT = cumV + raw, cumT + (a.elapsed or 0)
            if rate then ok[i] = cumT > 0; v[i] = ok[i] and cumV / cumT * 3600 or 0
            else v[i], ok[i] = cumV, true end
        elseif rate then
            ok[i] = (a.elapsed or 0) > 0; v[i] = ok[i] and PerHourOf(a, raw) or 0
        else
            v[i], ok[i] = raw, (a.elapsed or 0) > 0 or raw ~= 0 -- a day you didn't play is a gap, not a zero
        end
    end
    return { v = v, ok = ok }
end

-- the segment the "This session" view follows: a past session you're looking at, else the current one
function G.SessionSeg()
    if s and s.tl and db.view and db.view:sub(1, 2) == "p:" then return s end
    return db.session
end

-- one point per sample (plus "now"); rates are over the last 10 minutes
function G.SessionValues(pts, m, rate)
    local v, ok = {}, {}
    local j = 1
    for i, p in ipairs(pts) do
        local cur = m.get(p) or 0
        if rate then
            while j < i and pts[j + 1].t <= p.t - 600 do j = j + 1 end
            local dt = p.t - pts[j].t
            ok[i] = dt >= 60
            v[i] = ok[i] and (cur - (m.get(pts[j]) or 0)) / dt * 3600 or 0
        else
            v[i], ok[i] = cur, true
        end
    end
    return { v = v, ok = ok }
end

-- axis numbers: short and in whole units (5s, 1g 50s, 2.5k) instead of the full money text
function G.Axis(m, v)
    if v == 0 then return "0" end
    if m.fmt == "money" or m.fmt == "signed" then
        local a, sign = math.abs(v), v < 0 and "-" or ""
        local g, sv, c = math.floor(a / 10000), math.floor(a / 100) % 100, math.floor(a) % 100
        if g >= 1000 then return sign .. Short(g) .. "g" end
        local parts = {}
        if g > 0 then parts[#parts + 1] = g .. "g" end
        if sv > 0 and g < 100 then parts[#parts + 1] = sv .. "s" end
        if c > 0 and g == 0 then parts[#parts + 1] = c .. "c" end
        return sign .. (#parts > 0 and table.concat(parts, " ") or (g .. "g"))
    end
    return METRICS.Fmt(m, v)
end

function G.Nice(lo, hi, dur)
    if hi <= lo then hi = lo + 1 end
    local raw = (hi - lo) / 4
    local step
    if dur then
        for _, st in ipairs({ 60, 300, 600, 900, 1800, 3600, 7200, 10800, 21600, 43200, 86400, 172800, 432000, 864000, 1728000, 4320000, 8640000 }) do
            step = st
            if st >= raw then break end
        end
    else
        local mag = 10 ^ math.floor(math.log10(raw))
        local f = raw / mag
        step = (f <= 1 and 1 or f <= 2 and 2 or f <= 2.5 and 2.5 or f <= 5 and 5 or 10) * mag
    end
    return math.floor(lo / step) * step, math.ceil(hi / step) * step, step
end

-- object pools on the plot, reused every redraw
function G.Get(f, kind)
    local p = f.pool[kind]
    p.n = p.n + 1
    local o = p[p.n]
    if not o then
        if kind == "line" then o = f.plot:CreateLine(nil, "ARTWORK"); o:SetThickness(2)
        elseif kind == "dot" then o = f.plot:CreateTexture(nil, "OVERLAY")
        elseif kind == "label" then o = f:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
        else o = f.plot:CreateTexture(nil, "BORDER") end
        p[p.n] = o
    end
    o:ClearAllPoints()
    o:Show()
    return o
end

function G.Line(f, x1, y1, x2, y2, c, a, thick)
    if not f.canLine then return end
    local ln = G.Get(f, "line")
    ln:SetThickness(thick or 2)
    ln:SetStartPoint("BOTTOMLEFT", f.plot, x1, y1)
    ln:SetEndPoint("BOTTOMLEFT", f.plot, x2, y2)
    ln:SetColorTexture(c[1], c[2], c[3], a or 1)
end

function G.Dot(f, x, y, c, size)
    local d = G.Get(f, "dot")
    d:SetSize(size or 5, size or 5)
    d:SetPoint("CENTER", f.plot, "BOTTOMLEFT", x, y)
    d:SetColorTexture(c[1], c[2], c[3], 1)
    return d
end

-- a dashed horizontal line across the plot, with a label at its right end
function G.HLine(f, y, c, text)
    local w = f.plot:GetWidth()
    local x = 0
    while x < w do
        local t = G.Get(f, "tex")
        t:SetColorTexture(c[1], c[2], c[3], 0.8)
        t:SetSize(math.min(6, w - x), 1)
        t:SetPoint("BOTTOMLEFT", f.plot, "BOTTOMLEFT", x, y)
        x = x + 10
    end
    if text then
        local l = G.Get(f, "label")
        l:SetText(text); l:SetTextColor(c[1], c[2], c[3])
        l:SetPoint("BOTTOMRIGHT", f.plot, "BOTTOMLEFT", w - 2, y + 1)
    end
end

-- a color for each character: class color, or a palette color when two share a class
function G.WhoColor(who, used)
    local acct = SimpleSessionTrackerAccountDB
    local class = who == "me" and select(2, UnitClass("player"))
        or (acct and acct.chars and acct.chars[who] and acct.chars[who].class)
    local cc = class and RAID_CLASS_COLORS and RAID_CLASS_COLORS[class]
    local c = cc and { cc.r, cc.g, cc.b }
    if not c or used[class or "?"] then
        used.n = (used.n or 0) + 1
        c = G.PALETTE[(used.n - 1) % #G.PALETTE + 1]
    end
    used[class or "?"] = true
    return c
end

function G.WhoName(who)
    return who == "me" and (UnitName("player") or "Me") or CharLabel(who)
end

-- small text button for the toolbar; its text is set when the graph is drawn
-- a plain text button for the toolbar (no box; lights up on hover); its text is set when the graph is drawn
function G.Button(f, tip, onClick)
    local b = CreateFrame("Button", nil, f.tool)
    b:SetHeight(G.TOOL_H)
    b.text = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    b.text:SetPoint("CENTER")
    local hl = b:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints(); hl:SetColorTexture(1, 1, 1, 0.10)
    b:SetScript("OnClick", function(self)
        if f.pick.anchor ~= self then f.pick:Hide() end
        onClick(self)
        RenderGraph(true)
    end)
    b:SetScript("OnEnter", function(self)
        if f.pick:IsShown() then return end
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        TipTitle(tip[1], tip[2])
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)
    f.tool.buttons[#f.tool.buttons + 1] = b
    return b
end

-- state nil: normal, true: lit (gold), false: quiet (gray). list: add a small arrow (it opens a menu)
function G.SetButton(b, text, state, list)
    b.text:SetText(text .. (list and " |cff666666v|r" or ""))
    if state == true then b.text:SetTextColor(1, 0.82, 0)
    elseif state == false then b.text:SetTextColor(0.6, 0.6, 0.6)
    else b.text:SetTextColor(0.95, 0.95, 0.95) end
    b:SetWidth(math.floor(b.text:GetStringWidth() + 14))
end

-- one row: the pickers on the left, older / newer on the right (wraps only when the window is very narrow)
function G.Arrange(f)
    local w = f:GetWidth() - 8
    local rightW = (f.older:IsShown() and (f.older:GetWidth() + f.newer:GetWidth() + 6) or 0)
    local x, y = 4, 0
    for _, b in ipairs({ f.metricBtn, f.cmpBtn, f.rangeBtn, f.charBtn, f.optBtn }) do
        if b:IsShown() then
            if x > 4 and x + b:GetWidth() > w - (y == 0 and rightW or 0) then x, y = 4, y + G.TOOL_H end
            b:ClearAllPoints()
            b:SetPoint("TOPLEFT", f.tool, "TOPLEFT", x, -y)
            x = x + b:GetWidth() + 2
        end
    end
    f.newer:ClearAllPoints(); f.newer:SetPoint("TOPRIGHT", f.tool, "TOPRIGHT", -4, 0)
    f.older:ClearAllPoints(); f.older:SetPoint("TOPRIGHT", f.newer, "TOPLEFT", -2, 0)
    local h = y + G.TOOL_H
    f.tool:SetHeight(h)
    return h
end

-- a menu under a toolbar button. build() returns the items:
-- { text, key, on = checked, keep = stay open after a click } or { header = "Section" }
function G.Pick(f, anchor, build, onPick)
    local p = f.pick
    if p:IsShown() and p.anchor == anchor then p:Hide(); return end
    GameTooltip:Hide()
    p.anchor = anchor
    p:ClearAllPoints()
    p:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, -2)
    local function Fill()
        local items = build()
        local perCol = 18
        local cols = math.ceil(#items / perCol)
        local colW = 110
        for i, it in ipairs(items) do
            local b = p.items[i]
            if not b then
                b = CreateFrame("Button", nil, p)
                b:SetHeight(16)
                b.text = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
                b.text:SetPoint("LEFT", 20, 0)
                b.check = b:CreateTexture(nil, "OVERLAY")
                b.check:SetSize(14, 14); b.check:SetPoint("LEFT", 3, 0)
                b.check:SetTexture("Interface\\Buttons\\UI-CheckBox-Check")
                b.hl = b:CreateTexture(nil, "HIGHLIGHT")
                b.hl:SetAllPoints(); b.hl:SetColorTexture(1, 1, 1, 0.10)
                p.items[i] = b
            end
            b.text:SetText(it.header or it.text)
            colW = math.max(colW, b.text:GetStringWidth() + 32)
        end
        for i, it in ipairs(items) do
            local b = p.items[i]
            b:ClearAllPoints()
            b:SetWidth(colW)
            b:SetPoint("TOPLEFT", 4 + math.floor((i - 1) / perCol) * colW, -4 - ((i - 1) % perCol) * 16)
            b.check:SetShown(it.on and true or false)
            if it.header then
                b.text:ClearAllPoints(); b.text:SetPoint("BOTTOMLEFT", 6, 1)
                b.text:SetTextColor(1, 0.82, 0, 0.8)
                b:EnableMouse(false); b.hl:Hide()
            else
                b.text:ClearAllPoints(); b.text:SetPoint("LEFT", 20, 0)
                if it.on then b.text:SetTextColor(1, 1, 1) else b.text:SetTextColor(0.8, 0.8, 0.8) end
                b:EnableMouse(true); b.hl:Show()
                b:SetScript("OnClick", function()
                    onPick(it.key)
                    RenderGraph(true)
                    if it.keep then Fill() else p:Hide() end
                end)
            end
            b:Show()
        end
        for i = #items + 1, #p.items do p.items[i]:Hide() end
        p:SetSize(cols * colW + 8, math.min(#items, perCol) * 16 + 8)
    end
    Fill()
    p:Show()
end

function G.Build()
    local f = CreateFrame("Frame", "SimpleSessionTrackerDaily", UIParent)
    graphFrame = f
    local size = db.graph.size
    f:SetSize(size and size[1] or G.W, size and size[2] or G.H)
    f:SetScale(db.scale)
    f:SetFrameStrata("HIGH")
    f:SetToplevel(true)
    f:SetClampedToScreen(true)
    f:SetMovable(true)
    f:SetResizable(true)
    if f.SetResizeBounds then f:SetResizeBounds(G.MINW, G.MINH, G.MAXW, G.MAXH)
    elseif f.SetMinResize then f:SetMinResize(G.MINW, G.MINH); f:SetMaxResize(G.MAXW, G.MAXH) end
    G.Locked = function() return db.graph.locked end -- the graph has its own lock (padlock in its title bar)
    Draggable(f, f, G.Locked)
    f:SetScript("OnHide", function() if not f:IsShown() then db.graph.show = false end; f.pick:Hide() end) -- still "shown": only the whole interface is hidden (Alt+Z)
    f.bg = f:CreateTexture(nil, "BACKGROUND")
    f.bg:SetAllPoints(); f.bg:SetColorTexture(0.05, 0.05, 0.06, math.max(db.alpha, 0.6))
    f.pool = { tex = { n = 0 }, line = { n = 0 }, dot = { n = 0 }, label = { n = 0 } }
    f.canLine = f.CreateLine ~= nil

    -- title bar: what's shown, the period and its total, close
    local title = CreateFrame("Frame", nil, f)
    title:SetPoint("TOPLEFT"); title:SetPoint("TOPRIGHT"); title:SetHeight(TITLE_H)
    local tbg = title:CreateTexture(nil, "ARTWORK")
    tbg:SetAllPoints(); tbg:SetColorTexture(0.12, 0.12, 0.14, 0.95)
    Draggable(title, f, G.Locked)
    f.title = title:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    f.title:SetPoint("LEFT", 6, 0)
    f.info = title:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    f.info:SetPoint("RIGHT", -44, 0); f.info:SetJustifyH("RIGHT")
    f.title:SetPoint("RIGHT", f.info, "LEFT", -8, 0); f.title:SetJustifyH("LEFT"); f.title:SetWordWrap(false)
    TitleButton(title, "X", { "Close", "Open it again from the title list, settings, or /sst days." }, function() SetGraphShown(false) end, -2)
    spend.graphLock = TitleButton(title, nil, function()
        if db.graph.locked then return "Graph locked", "Click to unlock, then drag the graph to move it or the corner to resize it. The main window has its own lock." end
        return "Graph unlocked", "Drag it to move, or the corner to resize. Click to lock it in place. The main window has its own lock."
    end, function() db.graph.locked = not db.graph.locked; RefreshLock() end, -22)
    MakeLockIcon(spend.graphLock)
    RefreshLock()

    -- toolbar
    f.tool = CreateFrame("Frame", nil, f)
    f.tool:SetPoint("TOPLEFT", 0, -(TITLE_H + 2)); f.tool:SetPoint("TOPRIGHT", 0, -(TITLE_H + 2))
    Draggable(f.tool, f, G.Locked) -- the gaps between the toolbar buttons move the window too
    f.tool.buttons = {}
    local line = f.tool:CreateTexture(nil, "BACKGROUND")
    line:SetPoint("BOTTOMLEFT", 0, -3); line:SetPoint("BOTTOMRIGHT", 0, -3); line:SetHeight(1)
    line:SetColorTexture(1, 1, 1, 0.08)
    local gr = function() return db.graph end
    local session = function() return gr().view == "session" end
    f.metricBtn = G.Button(f, { "What to graph", "Pick the stat to draw." }, function(self)
        G.Pick(f, self, function()
            local items = {}
            for _, m in ipairs(METRICS.list) do
                if not session() or m.session then items[#items + 1] = { text = m.label, key = m.key, on = m.key == gr().metric } end
            end
            return items
        end, function(k) gr().metric = k end)
    end)
    f.cmpBtn = G.Button(f, { "Compare", "Draw a second line: the period before this one, or another stat (on its own scale, numbers on the right)." }, function(self)
        G.Pick(f, self, function()
            local c = gr().compare or "none"
            local items = { { text = "Nothing", key = "none", on = c == "none" } }
            if not session() then items[#items + 1] = { text = "Previous period", key = "prev", on = c == "prev" } end
            items[#items + 1] = { header = "Another stat" }
            for _, m in ipairs(METRICS.list) do
                if m.key ~= gr().metric and (not session() or m.session) then
                    items[#items + 1] = { text = m.label, key = m.key, on = m.key == c }
                end
            end
            return items
        end, function(k) gr().compare = k end)
    end)
    f.rangeBtn = G.Button(f, { "Time range", "This session minute by minute, or the last 7 to 90 days, weeks or months, or all time." }, function(self)
        G.Pick(f, self, function()
            local hist, group = not session(), gr().group or "day"
            local items = { { text = "This session", key = "s", on = not hist }, { header = "History" } }
            for _, r in ipairs(G.RANGES) do
                items[#items + 1] = { text = r == 0 and "All time" or ("Last " .. r .. " " .. group .. "s"), key = "r" .. r,
                                      on = hist and (gr().range or GRAPH_DAYS) == r }
            end
            items[#items + 1] = { header = "Group by" }
            for _, g in ipairs({ "day", "week", "month" }) do
                items[#items + 1] = { text = g:sub(1, 1):upper() .. g:sub(2), key = "g" .. g, on = hist and group == g, keep = true }
            end
            return items
        end, function(k)
            if k == "s" then gr().view = "session"; return end
            gr().view, gr().offset = "history", 0
            if k:sub(1, 1) == "r" then gr().range = tonumber(k:sub(2)) else gr().group = k:sub(2) end
        end)
    end)
    f.charBtn = G.Button(f, { "Character", "This character, another one, or all of them together. Other characters show up after you log in on them once." }, function(self)
        G.Pick(f, self, function()
            local items = {}
            for _, c in ipairs(CharChoices()) do
                items[#items + 1] = { text = c == "me" and (G.WhoName("me") .. " (you)") or (c == "all" and "All characters" or CharLabel(c)),
                                      key = c, on = c == (gr().char or "me") }
            end
            return items
        end, function(k) gr().char = k end)
    end)
    f.optBtn = G.Button(f, { "Options", "Per hour, running total, average and goal lines, split by character, and line or bars." }, function(self)
        G.Pick(f, self, function()
            local hist, st = not session(), gr().style or "auto"
            local items = { { header = "Show" },
                { text = "Per hour", key = "perHour", on = gr().perHour, keep = true } }
            if hist then items[#items + 1] = { text = "Running total", key = "running", on = gr().running, keep = true } end
            items[#items + 1] = { text = "Average and goal lines", key = "avg", on = gr().avg, keep = true }
            if hist and (gr().char or "me") == "all" then
                items[#items + 1] = { text = "Split by character", key = "split", on = gr().split, keep = true }
            end
            if hist then
                items[#items + 1] = { header = "Style" }
                items[#items + 1] = { text = "Auto (lines for trends)", key = "sauto", on = st == "auto", keep = true }
                items[#items + 1] = { text = "Line", key = "sline", on = st == "line", keep = true }
                items[#items + 1] = { text = "Bars", key = "sbars", on = st == "bars", keep = true }
            end
            return items
        end, function(k)
            if k:sub(1, 1) == "s" and #k > 1 and k ~= "split" then gr().style = k:sub(2) else gr()[k] = not gr()[k] end
        end)
    end)
    f.older = G.Button(f, { "Older", "Go back. Days are kept for 2 years." }, function() gr().offset = (gr().offset or 0) + G.Count() end)
    f.newer = G.Button(f, { "Newer", "Move forward." }, function() gr().offset = math.max(0, (gr().offset or 0) - G.Count()) end)
    G.SetButton(f.older, "<"); G.SetButton(f.newer, ">")

    f.pick = CreateFrame("Frame", nil, f)
    f.pick:SetFrameStrata("DIALOG")
    f.pick:SetClampedToScreen(true)
    local pbg = f.pick:CreateTexture(nil, "BACKGROUND")
    pbg:SetAllPoints(); pbg:SetColorTexture(0.08, 0.08, 0.10, 0.97)
    f.pick.items = {}
    f.pick:Hide()

    -- plot area (numbers on the left, and on the right when comparing with another stat)
    f.plot = CreateFrame("Frame", nil, f)
    f.axis = f:CreateTexture(nil, "ARTWORK")
    f.axis:SetHeight(1); f.axis:SetColorTexture(1, 1, 1, 0.25)

    -- hover: a guide line and a marker on the nearest point; click a day to open it in the main window
    f.hover = CreateFrame("Frame", nil, f)
    f.hover:SetAllPoints(f.plot)
    Draggable(f.hover, f, G.Locked) -- drag anywhere on the chart to move the window (a plain click still opens the day)
    f.guide = f.hover:CreateTexture(nil, "OVERLAY")
    f.guide:SetWidth(1); f.guide:SetColorTexture(1, 1, 1, 0.35)
    f.mark = f.hover:CreateTexture(nil, "OVERLAY")
    f.mark:SetSize(9, 9)
    f.hover:SetScript("OnUpdate", function(self)
        if not f.data or not spend.Hovered(self) then return end
        local x = select(1, GetCursorPosition()) / self:GetEffectiveScale() - self:GetLeft()
        local i = G.Nearest(f, x)
        if i and i ~= f.hoverI then f.hoverI = i; G.ShowHover(f, i) end
    end)
    f.hover:SetScript("OnLeave", function() f.hoverI = nil; f.guide:Hide(); f.mark:Hide(); GameTooltip:Hide() end)
    f.hover:SetScript("OnMouseUp", function(self)
        if self.dragging then self.dragging = nil; return end
        local d, i = f.data, f.hoverI
        if not (d and i) or d.session then return end
        local key = d.keys[i] and d.keys[i][1]
        if (db.graph.group or "day") == "day" and (db.graph.char or "me") == "me" and key and db.days[key] then
            SetShown(true); SetView("d:" .. key)
        end
    end)

    -- resize grip, bottom right
    local grip = CreateFrame("Button", nil, f)
    grip:SetSize(14, 14)
    grip:SetPoint("BOTTOMRIGHT", -1, 1)
    spend.graphGrip = grip
    grip:SetShown(not db.graph.locked) -- hidden while the graph is locked
    grip:SetNormalTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up")
    grip:SetHighlightTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Highlight")
    grip:SetPushedTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Down")
    grip:SetScript("OnMouseDown", function() if not db.graph.locked then f:StartSizing("BOTTOMRIGHT") end end)
    grip:SetScript("OnMouseUp", function()
        f:StopMovingOrSizing()
        db.graph.size = { math.floor(f:GetWidth() + 0.5), math.floor(f:GetHeight() + 0.5) }
        SnapFrame()
        RenderGraph(true)
    end)
    f:SetScript("OnSizeChanged", function() if f:IsShown() then RenderGraph(true) end end)

    f:ClearAllPoints()
    local p = db.graph.pos
    if p then f:SetPoint(p[1], UIParent, p[2] or p[1], p[3], p[4]) else f:SetPoint("CENTER") end
    db.graph.pos = SnapWindow(f) or db.graph.pos
end

-- nearest point to x (plot pixels)
function G.Nearest(f, x)
    local d = f.data
    local best, bi = math.huge, nil
    for i, px in ipairs(d.x) do
        local dist = math.abs(px - x)
        if dist < best then best, bi = dist, i end
    end
    return bi
end

function G.ShowHover(f, i)
    local d = f.data
    local x = d.x[i]
    f.guide:ClearAllPoints()
    f.guide:SetPoint("TOP", f.plot, "TOPLEFT", x, 0); f.guide:SetPoint("BOTTOM", f.plot, "BOTTOMLEFT", x, 0)
    f.guide:Show()
    if d.main.ok[i] and d.Y then
        f.mark:ClearAllPoints()
        f.mark:SetPoint("CENTER", f.plot, "BOTTOMLEFT", x, d.Y(d.main.v[i]))
        f.mark:SetColorTexture(1, 1, 1, 0.9)
        f.mark:Show()
    else
        f.mark:Hide()
    end
    GameTooltip:SetOwner(f.hover, "ANCHOR_CURSOR")
    local m = d.m
    if d.session then
        local p = d.pts[i]
        TipTitle("Session  " .. Dur(p.t))
        TipLine("XP", Comma(p.xp or 0))
        TipLine("Gold (loot)", Money((p.coin or 0) + (p.loot or 0)))
        TipLine("Net gold", SignedMoney(p.net or 0))
        TipLine("Kills / quests", (p.kills or 0) .. " / " .. (p.quests or 0))
    else
        local a = d.aggs[i]
        local single = (db.graph.group or "day") == "day" and (db.graph.char or "me") == "me" and db.days[d.keys[i][1]]
        if single then
            SegmentTip(single)
        else
            TipTitle(d.longs[i] .. "  |cff999999" .. CharLabel(db.graph.char or "me") .. "|r")
            if a.elapsed <= 0 and a.xp <= 0 then
                GameTooltip:AddLine("Nothing recorded.", 0.6, 0.6, 0.6)
            else
                TipLine("Time", Dur(a.elapsed))
                TipLine("XP", Comma(a.xp) .. "  |cff999999" .. Short(PerHourOf(a, a.xp)) .. "/hr|r")
                TipLine("Gold (coin + loot)", Money(a.coin + a.loot) .. "  |cff999999" .. Money(PerHourOf(a, a.coin + a.loot), true) .. "/hr|r")
                TipLine("Net gold", SignedMoney(a.net))
                if a.inc > 0 or a.exp > 0 then TipLine("Income / expenses", Money(a.inc, true) .. " / " .. Money(a.exp, true)) end
                if a.ah ~= 0 then TipLine("Auction house", SignedMoney(a.ah, true)) end
                TipLine("Quests / kills", a.quests .. " / " .. a.kills)
                if a.deaths > 0 then TipLine("Deaths", a.deaths) end
                if a.levels > 0 then TipLine("Levels gained", a.levels) end
                if a.hk > 0 or a.honor > 0 then TipLine("Honor kills / honor", a.hk .. " / " .. Comma(a.honor)) end
                if (db.graph.group or "day") ~= "day" then TipLine("Days played", a.days) end
            end
        end
        if d.split then
            GameTooltip:AddLine(" "); GameTooltip:AddLine("By character", 1, 0.82, 0)
            for _, w in ipairs(d.split) do
                if w.vals.ok[i] then
                    local c = w.color
                    GameTooltip:AddDoubleLine(w.name, METRICS.Fmt(m, w.vals.v[i]), c[1], c[2], c[3], 1, 1, 1)
                end
            end
        end
    end
    GameTooltip:AddLine(" ")
    if d.main.ok[i] then TipLine("Graph: " .. d.label, METRICS.Fmt(m, d.main.v[i])) end
    if d.cmp and d.cmp.ok[i] then TipLine(d.cmpLabel, METRICS.Fmt(d.cm, d.cmp.v[i])) end
    if not d.session and (db.graph.group or "day") == "day" and (db.graph.char or "me") == "me" and db.days[d.keys[i][1]] then
        GameTooltip:AddLine("Click to show this day in the main window.", 0.6, 0.6, 0.6, true)
    end
    GameTooltip:Show()
end

-- gather everything to draw
function G.Data()
    local gr = db.graph
    local session = gr.view == "session"
    local metric = METRICS[gr.metric] and gr.metric or "gold"
    if session and not METRICS[metric].session then metric = "xp" end
    local m = METRICS[metric]
    local rate = gr.perHour and not m.noRate
    local running = gr.running and not session
    local d = { m = m, session = session, rate = rate, running = running }
    d.label = m.label .. (rate and "/hr" or "") .. (running and " (running)" or "")
    local cmpKey = gr.compare or "none"
    if cmpKey ~= "none" and cmpKey ~= "prev" and (not METRICS[cmpKey] or cmpKey == metric or (session and not METRICS[cmpKey].session)) then cmpKey = "none" end
    if session and cmpKey == "prev" then cmpKey = "none" end
    if session then
        local seg = G.SessionSeg()
        local pts = { { t = 0, xp = 0, coin = 0, loot = 0, net = 0, kills = 0, quests = 0, deaths = 0, hk = 0, honor = 0 } }
        for _, p in ipairs(seg.tl or {}) do if p.t > 0 then pts[#pts + 1] = p end end
        pts[#pts + 1] = { t = math.floor(seg.elapsed), xp = seg.xp, coin = seg.coin, loot = seg.loot, net = NetOf(seg),
                          kills = seg.kills, quests = seg.quests, deaths = seg.deaths, hk = seg.hk, honor = seg.honor }
        d.pts, d.n = pts, #pts
        d.main = G.SessionValues(pts, m, rate)
        if cmpKey ~= "none" then
            d.cm = METRICS[cmpKey]
            d.cmp = G.SessionValues(pts, d.cm, gr.perHour and not d.cm.noRate)
            d.cmpLabel = d.cm.label .. ((gr.perHour and not d.cm.noRate) and "/hr" or "")
        end
        d.total = pts[#pts].t
        return d
    end
    local n = G.Count()
    d.n, d.aggs, d.keys, d.shorts, d.longs = n, {}, {}, {}, {}
    local today = date("%Y-%m-%d")
    for i = 1, n do
        local keys, short, long = G.Period(i, n)
        d.aggs[i], d.keys[i], d.shorts[i], d.longs[i] = Aggregate(keys), keys, short, long
        for _, k in ipairs(keys) do if k == today then d.current = i end end
    end
    d.main = G.Values(d.aggs, m, rate, running)
    if cmpKey == "prev" then
        local prev = {}
        for i = 1, n do prev[i] = Aggregate((G.Period(i, n, n))) end
        d.cm, d.cmp, d.cmpPrev = m, G.Values(prev, m, rate, running), true
        d.cmpLabel = "Previous " .. n .. " " .. ((gr.group or "day") == "day" and "days" or (gr.group == "week" and "weeks" or "months"))
    elseif cmpKey ~= "none" then
        d.cm = METRICS[cmpKey]
        local r2 = gr.perHour and not d.cm.noRate
        d.cmp = G.Values(d.aggs, d.cm, r2, running)
        d.cmpLabel = d.cm.label .. (r2 and "/hr" or "")
    end
    if (gr.char or "me") == "all" and gr.split then
        local whos, seen = {}, {}
        for _, a in ipairs(d.aggs) do for who in pairs(a.who) do if not seen[who] then seen[who] = true; whos[#whos + 1] = who end end end
        table.sort(whos, function(a, b) if a == "me" then return true elseif b == "me" then return false end return a < b end)
        if #whos > 1 then
            d.split = {}
            local used, none = {}, {}
            for _, k in ipairs(METRICS.stats) do none[k] = 0 end -- a period this character didn't play
            for _, who in ipairs(whos) do
                local list = {}
                for i, a in ipairs(d.aggs) do
                    list[i] = a.who[who] or none
                end
                d.split[#d.split + 1] = { who = who, name = G.WhoName(who), color = G.WhoColor(who, used), vals = G.Values(list, m, rate, running) }
            end
            d.cmp, d.cmpPrev = nil, nil -- one thing at a time: split replaces compare
        end
    end
    local sum, played = 0, 0
    for _, a in ipairs(d.aggs) do sum = sum + (m.get(a) or 0); played = played + a.days end
    d.sum, d.played = sum, played
    return d
end

function G.Draw(f)
    for _, p in pairs(f.pool) do for i = 1, #p do p[i]:Hide() end; p.n = 0 end
    f.guide:Hide(); f.mark:Hide()
    local gr = db.graph
    local d = G.Data()
    f.data, f.hoverI = d, nil
    local m = d.m
    local style = METRICS.nextStyle[gr.style or "auto"] and (gr.style or "auto") or "auto"
    local bars = not d.session and (style == "bars" or (style == "auto" and not (m.line or d.rate or d.running)))
    if not f.canLine then bars = not d.session end
    local stacked = bars and d.split

    -- toolbar
    local group = gr.group or "day"
    G.SetButton(f.metricBtn, m.label, nil, true)
    if d.cmp then G.SetButton(f.cmpBtn, "vs " .. (d.cmpPrev and "previous" or d.cm.label), true, true)
    else G.SetButton(f.cmpBtn, "Compare", false, true) end
    local r = gr.range or GRAPH_DAYS
    G.SetButton(f.rangeBtn, d.session and "This session" or (r == 0 and ("All time" .. (group ~= "day" and (", by " .. group) or ""))
        or ("Last " .. r .. " " .. group .. "s")), nil, true)
    G.SetButton(f.charBtn, (gr.char or "me") == "me" and G.WhoName("me") or (gr.char == "all" and "All characters" or CharLabel(gr.char)), nil, true)
    G.SetButton(f.optBtn, "Options", (d.rate or d.running) and true or false, true)
    for _, b in ipairs({ f.charBtn, f.older, f.newer }) do b:SetShown(not d.session) end
    G.SetButton(f.older, "<", nil)
    G.SetButton(f.newer, ">", (gr.offset or 0) == 0 and false or nil)
    local toolH = G.Arrange(f)

    -- titles
    f.title:SetText(d.session and ("This session  |cffbbbbbb" .. d.label .. "|r")
        or (d.label .. "  |cff999999by " .. (group == "day" and "day" or group) .. "|r"))
    if d.session then
        f.info:SetText(Dur(d.total) .. "  now " .. METRICS.Fmt(m, d.main.v[d.n]))
    else
        local span = d.longs[1] .. " - " .. d.longs[d.n]
        if group == "day" then
            local function Day(t) return date("%b ", t) .. tonumber(date("%d", t)) end
            local now = spend.Noon()
            span = Day(now - (d.n - 1 + (gr.offset or 0)) * 86400) .. " - " .. Day(now - (gr.offset or 0) * 86400)
        end
        f.info:SetText(span .. "   " .. (d.rate and (d.played .. " days played") or ("total " .. METRICS.Fmt(m, d.sum))))
    end

    -- plot area
    local right = d.cmp and not d.cmpPrev and G.LEFT or 10
    f.plot:ClearAllPoints()
    f.plot:SetPoint("TOPLEFT", f, "TOPLEFT", G.LEFT, -(TITLE_H + 2 + toolH + 8 + (d.split and 14 or 0)))
    f.plot:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -right, G.BOTTOM)
    f.axis:ClearAllPoints()
    f.axis:SetPoint("BOTTOMLEFT", f.plot, "BOTTOMLEFT"); f.axis:SetPoint("BOTTOMRIGHT", f.plot, "BOTTOMRIGHT")
    local W, H = f.plot:GetWidth(), f.plot:GetHeight()
    if W < 20 or H < 20 then return end

    -- x positions
    d.x = {}
    if d.session then
        local T = math.max(60, d.total)
        for i, p in ipairs(d.pts) do d.x[i] = 4 + (W - 8) * p.t / T end
    else
        for i = 1, d.n do d.x[i] = (i - 0.5) * W / d.n end
    end

    -- scale (stacked bars use the per-period sum of the characters)
    local lo, hi = 0, 0
    local function Take(vals) for i, v in ipairs(vals.v) do if vals.ok[i] then lo = math.min(lo, v); hi = math.max(hi, v) end end end
    if stacked then
        for i = 1, d.n do
            local t = 0
            for _, w in ipairs(d.split) do if w.vals.ok[i] then t = t + math.max(0, w.vals.v[i]) end end
            hi = math.max(hi, t)
        end
    elseif d.split then
        for _, w in ipairs(d.split) do Take(w.vals) end
    else
        Take(d.main)
    end
    if d.cmpPrev then Take(d.cmp) end
    local goal = gr.avg and d.rate and ((m.key == "xp" and spend.XpGoal() > 0 and spend.XpGoal()) or (m.key == "gold" and db.goals.gold > 0 and db.goals.gold * 10000))
    if goal then hi = math.max(hi, goal) end
    local noData = hi == 0 and lo == 0
    local step
    lo, hi, step = G.Nice(lo, hi, m.fmt == "dur")
    local Y = function(v) return (v - lo) / (hi - lo) * (H - 4) + 1 end
    d.Y = Y

    -- gridlines and numbers on the left
    for v = lo, hi + step / 2, step do
        local y = Y(v)
        local t = G.Get(f, "tex")
        t:SetColorTexture(1, 1, 1, v == 0 and 0.22 or 0.07)
        t:SetHeight(1)
        t:SetPoint("BOTTOMLEFT", f.plot, "BOTTOMLEFT", 0, y); t:SetPoint("BOTTOMRIGHT", f.plot, "BOTTOMRIGHT", 0, y)
        local l = G.Get(f, "label")
        l:SetTextColor(0.6, 0.6, 0.6)
        l:SetText(G.Axis(m, v))
        l:SetPoint("RIGHT", f.plot, "BOTTOMLEFT", -4, y)
    end

    -- x labels, spaced so they don't overlap
    if d.session then
        local T = math.max(60, d.total)
        local _, _, st = G.Nice(0, T, true)
        for t = 0, T, st do
            local l = G.Get(f, "label")
            l:SetTextColor(0.6, 0.6, 0.6)
            l:SetText(Dur(t))
            l:SetPoint("TOP", f.plot, "BOTTOMLEFT", 4 + (W - 8) * t / T, -3)
        end
    else
        local every = math.max(1, math.ceil(d.n * 34 / W))
        for i = d.n, 1, -every do
            local l = G.Get(f, "label")
            if i == d.current then l:SetTextColor(1, 1, 1) else l:SetTextColor(0.6, 0.6, 0.6) end
            l:SetText(d.shorts[i])
            l:SetPoint("TOP", f.plot, "BOTTOMLEFT", d.x[i], -3)
        end
    end

    if noData then
        local l = G.Get(f, "label")
        l:SetTextColor(0.6, 0.6, 0.6)
        l:SetText(d.session and "Nothing yet: the session graph fills in as you play." or "Nothing recorded in this range.")
        l:SetPoint("CENTER", f.plot, "CENTER")
        return
    end

    local function Series(vals, c, alpha, thick, dots)
        local px, py
        for i = 1, #vals.v do
            if vals.ok[i] then
                local x, y = d.x[i], Y(vals.v[i])
                if px then G.Line(f, px, py, x, y, c, alpha, thick) end
                if dots and (d.n <= 45 or i == d.current) then G.Dot(f, x, y, c, i == d.current and 7 or 4) end
                px, py = x, y
            end
        end
    end
    local colW = W / math.max(1, d.n)
    local gap = colW > 12 and 3 or (colW > 4 and 1 or 0)
    local function Bar(i, from, to, c, alpha)
        local y0, y1 = Y(from), Y(to)
        if math.abs(y1 - y0) < 1 then return end
        local t = G.Get(f, "tex")
        t:SetColorTexture(c[1], c[2], c[3], alpha)
        t:SetSize(math.max(1, colW - gap * 2), math.abs(y1 - y0))
        t:SetPoint("BOTTOMLEFT", f.plot, "BOTTOMLEFT", (i - 1) * colW + gap, math.min(y0, y1))
    end

    if d.cmpPrev then Series(d.cmp, m.color, 0.35, 2, false) end
    if d.split then
        if stacked then
            for i = 1, d.n do
                local base = 0
                for _, w in ipairs(d.split) do
                    if w.vals.ok[i] and w.vals.v[i] > 0 then
                        Bar(i, base, base + w.vals.v[i], w.color, i == d.current and 0.95 or 0.7)
                        base = base + w.vals.v[i]
                    end
                end
            end
        else
            for _, w in ipairs(d.split) do Series(w.vals, w.color, 0.9, 2, true) end
        end
        -- legend
        local lx = 0
        for _, w in ipairs(d.split) do
            local l = G.Get(f, "label")
            l:SetText("- " .. w.name)
            l:SetTextColor(w.color[1], w.color[2], w.color[3])
            l:SetPoint("BOTTOMLEFT", f.plot, "TOPLEFT", lx, 3)
            lx = lx + l:GetStringWidth() + 14
        end
    elseif bars then
        for i = 1, d.n do
            if d.main.ok[i] then
                local v = d.main.v[i]
                local c = v < 0 and { 0.9, 0.3, 0.3 } or m.color
                Bar(i, 0, v, c, i == d.current and 0.95 or 0.6)
            end
        end
    else
        Series(d.main, m.color, 1, 2, true)
    end

    -- second stat on its own scale, numbers on the right
    if d.cmp and not d.cmpPrev then
        local clo, chi = 0, 0
        for i, v in ipairs(d.cmp.v) do if d.cmp.ok[i] then clo = math.min(clo, v); chi = math.max(chi, v) end end
        local cstep
        clo, chi, cstep = G.Nice(clo, chi, d.cm.fmt == "dur")
        local cc = d.cm.color
        if math.abs(cc[1] - m.color[1]) + math.abs(cc[2] - m.color[2]) + math.abs(cc[3] - m.color[3]) < 0.3 then cc = { 0.9, 0.9, 0.9 } end
        local CY = function(v) return (v - clo) / (chi - clo) * (H - 4) + 1 end
        local px, py
        for i, v in ipairs(d.cmp.v) do
            if d.cmp.ok[i] then
                local x, y = d.x[i], CY(v)
                if px then G.Line(f, px, py, x, y, cc, 0.85, 2) end
                px, py = x, y
            end
        end
        for v = clo, chi + cstep / 2, cstep do
            local l = G.Get(f, "label")
            l:SetTextColor(cc[1], cc[2], cc[3])
            l:SetText(G.Axis(d.cm, v))
            l:SetPoint("LEFT", f.plot, "BOTTOMRIGHT", 4, CY(v))
        end
    end

    -- average and goal lines
    if gr.avg and not d.running and not d.split then
        local tot, cnt = 0, 0
        for i, v in ipairs(d.main.v) do
            if d.main.ok[i] and (d.session or d.rate or (d.aggs[i].elapsed or 0) > 0) then tot = tot + v; cnt = cnt + 1 end
        end
        if cnt > 1 and not d.session then G.HLine(f, Y(tot / cnt), { 0.8, 0.8, 0.8 }, "avg " .. METRICS.Fmt(m, tot / cnt)) end
    end
    -- the XP goal is the one for your level now (days do not keep their level), so the label says so
    if goal then G.HLine(f, Y(goal), { 0.4, 0.9, 0.4 }, (m.key == "xp" and db.goals.xpAuto and spend.MyLevel() and ("goal at lvl " .. spend.MyLevel() .. " ") or "goal ") .. METRICS.Fmt(m, goal)) end
end

-- redraws at most every 5 seconds on its own; force = right away (after a click)
RenderGraph = function(force)
    local f = graphFrame
    if not (f and f:IsShown()) then return end
    local now = GetTime()
    if not force and f.drawn and now - f.drawn < 5 then return end
    f.drawn = now
    G.Draw(f)
end

SetGraphShown = function(show)
    if show then
        if not graphFrame then G.Build() end
        db.graph.show = true
        graphFrame:Show(); graphFrame:Raise(); pcall(spend.FitSize, graphFrame); RenderGraph(true)
    elseif graphFrame then
        graphFrame:Hide()
    end
end
end -- graph

------------------------------------------------------------------------
-- minimap button (no libraries)
------------------------------------------------------------------------
do -- own scope: keeps its helpers out of the file's 200-local limit
local atan2 = math.atan2 or atan2

local function PlaceMinimapButton()
    local a = math.rad(db.minimap.angle or 220)
    local r = (Minimap:GetWidth() / 2) + 10
    minimapBtn:ClearAllPoints()
    minimapBtn:SetPoint("CENTER", Minimap, "CENTER", math.cos(a) * r, math.sin(a) * r)
end

BuildMinimapButton = function()
    local b = CreateFrame("Button", "SimpleSessionTrackerMinimapButton", Minimap)
    minimapBtn = b
    b:SetSize(31, 31)
    b:SetFrameStrata("MEDIUM")
    b:SetFrameLevel(8)
    b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    b:RegisterForDrag("LeftButton")
    b:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")

    local back = b:CreateTexture(nil, "BACKGROUND")
    back:SetSize(20, 20); back:SetPoint("TOPLEFT", 7, -5)
    back:SetTexture("Interface\\Minimap\\UI-Minimap-Background")
    local icon = b:CreateTexture(nil, "ARTWORK")
    icon:SetSize(17, 17); icon:SetPoint("TOPLEFT", 7, -6)
    icon:SetTexture("Interface\\AddOns\\SimpleSessionTracker\\icon")
    local border = b:CreateTexture(nil, "OVERLAY")
    border:SetSize(53, 53); border:SetPoint("TOPLEFT")
    border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")

    b:SetScript("OnClick", function(_, button)
        if button == "RightButton" then
            ToggleOptions()
        elseif IsShiftKeyDown() then
            ConfirmReset()
        else
            SetShown(not frame:IsShown())
        end
    end)
    b:SetScript("OnDragStart", function(self)
        self:SetScript("OnUpdate", function()
            local mx, my = Minimap:GetCenter()
            local px, py = GetCursorPosition()
            local sc = Minimap:GetEffectiveScale()
            db.minimap.angle = math.deg(atan2(py / sc - my, px / sc - mx))
            PlaceMinimapButton()
        end)
    end)
    b:SetScript("OnDragStop", function(self) self:SetScript("OnUpdate", nil) end)
    b:SetScript("OnEnter", function(self)
        local ses = db.session
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        GameTooltip:AddLine(ADDON_TITLE)
        TipLine("Time", spend.Exact(ses.elapsed))
        TipLine("XP", Comma(ses.xp))
        TipLine("Gold + loot", Money(ses.coin + ses.loot))
        if db.run then TipLine("Dungeon run", db.run.name .. "  " .. Dur(db.run.elapsed)) end
        if spend.LimitTip then spend.Try("tooltip", spend.LimitTip) end
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine("Left-click: show / hide window", 0.7, 0.7, 0.7)
        GameTooltip:AddLine("Shift-click: reset session", 0.7, 0.7, 0.7)
        GameTooltip:AddLine("Right-click: settings", 0.7, 0.7, 0.7)
        GameTooltip:AddLine("Drag: move button", 0.7, 0.7, 0.7)
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)

    PlaceMinimapButton()
    if not db.minimap.show then b:Hide() end
end
end -- minimap button

------------------------------------------------------------------------
-- settings window
------------------------------------------------------------------------
do -- own scope: keeps its helpers out of the file's 200-local limit
local function Checkbox(parent, label, y, get, set, tip, x)
    local cb = CreateFrame("CheckButton", nil, parent, "UICheckButtonTemplate")
    cb:SetSize(24, 24)
    cb:SetPoint("TOPLEFT", x or 14, y)
    local t = cb:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    t:SetPoint("LEFT", cb, "RIGHT", 4, 0); t:SetText(label)
    cb.label = t
    cb:SetScript("OnShow", function(self) self:SetChecked(get()) end)
    cb:SetScript("OnClick", function(self) set(self:GetChecked() and true or false) end)
    if tip then
        cb:SetScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT"); TipTitle(label, tip); GameTooltip:Show()
        end)
        cb:SetScript("OnLeave", function() GameTooltip:Hide() end)
    end
    return cb
end

local function Slider(parent, label, y, minV, maxV, step, get, set, fmt, x)
    local px = (x or 14) + 4
    local t = parent:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    t:SetPoint("TOPLEFT", px, y)
    local sl = CreateFrame("Slider", nil, parent)
    sl:SetOrientation("HORIZONTAL")
    sl:SetSize(220, 16)
    sl:SetPoint("TOPLEFT", px, y - 18)
    sl:SetMinMaxValues(minV, maxV)
    sl:SetValueStep(step)
    if sl.SetObeyStepOnDrag then sl:SetObeyStepOnDrag(true) end
    local track = sl:CreateTexture(nil, "BACKGROUND")
    track:SetPoint("LEFT"); track:SetPoint("RIGHT"); track:SetHeight(6)
    track:SetColorTexture(0.25, 0.25, 0.28, 1)
    sl:SetThumbTexture("Interface\\Buttons\\UI-SliderBar-Button-Horizontal")
    sl:EnableMouse(true)
    local function Label(v) t:SetText(label .. ":  |cffffffff" .. (type(fmt) == "function" and fmt(v) or string.format(fmt, v)) .. "|r") end
    -- shown or refreshed: the thumb moves to the saved value without saving anything
    function sl.Refresh() sl.quiet = true; sl:SetValue(get()); sl.quiet = nil; Label(get()) end
    sl:SetScript("OnShow", sl.Refresh)
    local function Changed(self, v)
        v = math.floor(v / step + 0.5) * step
        local snapped = set(v) -- a setter can snap the value (e.g. to a marked default)
        if snapped and snapped ~= v then self:SetValue(snapped); return end
        Label(v)
    end
    sl:SetScript("OnValueChanged", function(self, v)
        if self.quiet then return end
        local ok, err = pcall(Changed, self, v) -- quiet errors: a setting that fails never pops up
        if not ok then spend.Oops("settings", err) end
    end)
    return sl, t
end

-- a flat drop-down like the graph's: the button shows the choice, a click opens the list under it.
-- items() returns { key, text, off = a gray note, like "not installed" }
local drop -- the one open list, shared by every drop-down
local function CloseDrop() if drop then drop:Hide() end end
local function OpenDrop(btn, get, set, items)
    if not drop then
        drop = CreateFrame("Frame", nil, options)
        drop:SetFrameStrata("FULLSCREEN_DIALOG"); drop:SetClampedToScreen(true); drop:EnableMouse(true)
        local edge = drop:CreateTexture(nil, "BACKGROUND")
        edge:SetAllPoints(); edge:SetColorTexture(0.35, 0.35, 0.38, 1)
        local dbg = drop:CreateTexture(nil, "BORDER")
        dbg:SetPoint("TOPLEFT", 1, -1); dbg:SetPoint("BOTTOMRIGHT", -1, 1); dbg:SetColorTexture(0.10, 0.10, 0.12, 1)
        drop.items = {}
        -- a click anywhere else closes the list
        drop.away = CreateFrame("Button", nil, options)
        drop.away:SetFrameStrata("FULLSCREEN"); drop.away:SetAllPoints(UIParent)
        drop.away:RegisterForClicks("AnyDown")
        drop.away:SetScript("OnClick", CloseDrop)
        drop:SetScript("OnHide", function(self) self.away:Hide(); self.btn = nil; self:Hide() end) -- also when settings close
    end
    if drop:IsShown() and drop.btn == btn then CloseDrop(); return end
    GameTooltip:Hide()
    local now, list, w = get(), items(), btn:GetWidth()
    for i, it in ipairs(list) do
        local b = drop.items[i]
        if not b then
            b = CreateFrame("Button", nil, drop)
            b:SetHeight(20)
            b.text = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            b.text:SetPoint("LEFT", 22, 0)
            b.check = b:CreateTexture(nil, "OVERLAY")
            b.check:SetSize(14, 14); b.check:SetPoint("LEFT", 4, 0)
            b.check:SetTexture("Interface\\Buttons\\UI-CheckBox-Check")
            local hl = b:CreateTexture(nil, "HIGHLIGHT")
            hl:SetAllPoints(); hl:SetColorTexture(1, 1, 1, 0.10)
            b:SetPoint("TOPLEFT", 1, -4 - (i - 1) * 20); b:SetPoint("RIGHT", -1, 0)
            drop.items[i] = b
        end
        b.text:SetText(it.text .. (it.off and "  |cff888888(" .. it.off .. ")|r" or ""))
        b.check:SetShown(it.key == now)
        b:SetScript("OnClick", function() CloseDrop(); spend.Try("settings", set, it.key); spend.Try("settings", btn.Refresh) end)
        b:Show()
        w = math.max(w, b.text:GetStringWidth() + 32)
    end
    for i = #list + 1, #drop.items do drop.items[i]:Hide() end
    drop:SetSize(w, #list * 20 + 8)
    drop:ClearAllPoints(); drop:SetPoint("TOPLEFT", btn, "BOTTOMLEFT", 0, -1)
    drop.btn = btn
    drop.away:Show(); drop:Show()
end

local function BuildOptions()
    local o = CreateFrame("Frame", "SimpleSessionTrackerOptions", UIParent)
    options = o
    o:SetSize(818, 400) -- three columns; the height is set at the end
    o:SetPoint("CENTER")
    o:SetFrameStrata("HIGH") -- same layer as the graph: whichever you click or open last is on top
    o:SetToplevel(true)
    o:SetClampedToScreen(true)
    o:SetMovable(true)
    o:EnableMouse(true)
    o:RegisterForDrag("LeftButton")
    o:SetScript("OnDragStart", o.StartMoving)
    o:SetScript("OnDragStop", o.StopMovingOrSizing)
    o:Hide()

    local obg = o:CreateTexture(nil, "BACKGROUND")
    obg:SetAllPoints(); obg:SetColorTexture(0.06, 0.06, 0.07, 0.95)
    local head = o:CreateTexture(nil, "ARTWORK")
    head:SetPoint("TOPLEFT"); head:SetPoint("TOPRIGHT"); head:SetHeight(26)
    head:SetColorTexture(0.12, 0.12, 0.14, 1)
    local title = o:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    title:SetPoint("TOPLEFT", 10, -7); title:SetText(ADDON_TITLE .. " settings")
    local hint = o:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    hint:SetPoint("LEFT", title, "RIGHT", 12, 0); hint:SetText("Hover any setting to see what it does")
    -- a flat X like the other windows' buttons (not added to Blizzard's Esc list: that taints the game's Esc handling)
    local headBar = CreateFrame("Frame", nil, o)
    headBar:SetPoint("TOPLEFT"); headBar:SetPoint("TOPRIGHT"); headBar:SetHeight(26)
    TitleButton(headBar, "X", { "Close settings", "Open them again with the gear button, a right-click on the minimap button, or /sst." },
        function() o:Hide() end, -4)

    local y, x = -36, 14
    local COL2, COL3 = 282, 550 -- three columns: rows (x = 14) | timer bars & window | tracking
    -- a section header: gold title with a thin line under it
    local function Section(text)
        y = y - 2
        local h = o:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        h:SetPoint("TOPLEFT", x, y); h:SetText(text)
        local line = o:CreateTexture(nil, "ARTWORK")
        line:SetColorTexture(1, 0.82, 0, 0.30); line:SetSize(250, 1)
        if PixelUtil then PixelUtil.SetHeight(line, 1) end -- a crisp 1-pixel line at any UI scale
        line:SetPoint("TOPLEFT", x, y - 16)
        y = y - 24
    end
    local function Box(label, get, set, tip, indent)
        local cb = Checkbox(o, label, y, get, set, tip, x + (indent or 0))
        -- a label too long for its column wraps onto a second line (never over the next column); the rows below move down
        local room = (x >= COL3 and COL3 or x >= COL2 and COL2 or 14) + 262 - (x + (indent or 0) + 28)
        local extra = 0
        if cb.label and cb.label:GetStringWidth() > room then
            cb.label:ClearAllPoints(); cb.label:SetPoint("TOPLEFT", cb, "TOPRIGHT", 4, -5)
            cb.label:SetWidth(room); cb.label:SetWordWrap(true); cb.label:SetJustifyH("LEFT")
            extra = math.max(0, math.ceil(cb.label:GetStringHeight()) - 14)
        end
        -- the label is part of the button: clicking or hovering the text works like the box
        if cb.label then pcall(cb.SetHitRectInsets, cb, 0, -(math.min(cb.label:GetStringWidth(), room) + 4), 0, -extra) end
        y = y - 24 - extra
        return cb
    end
    local function RowBox(key, label, tip)
        if key == "xp" then
            -- at max level the box shows whether the row is really there: ticking it shows the row anyway
            local function AtMax() local l = spend.MyLevel() return l ~= nil and l >= MaxLevel() end
            return Box(label, function() return db.rows.xp and not (AtMax() and not db.xpAtMax) end, function(v)
                if AtMax() then db.xpAtMax = v or nil; if v then db.rows.xp = true end else db.rows.xp = v end
                Layout()
            end, tip)
        end
        return Box(label, function() return db.rows[key] end, function(v) db.rows[key] = v; Layout() end, tip) -- Layout redraws too
    end
    local function Dropdown(label, get, set, items, tip, indent)
        local lx = x + (indent or 0) + 4
        local t = o:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
        t:SetPoint("TOPLEFT", lx, y - 5); t:SetText(label)
        local b = CreateFrame("Button", nil, o)
        local left = lx + math.ceil(t:GetStringWidth()) + 8
        b:SetSize(math.max(80, x + 250 - left), 20); b:SetPoint("TOPLEFT", left, y - 1) -- to the end of the column
        local face = b:CreateTexture(nil, "BACKGROUND")
        face:SetAllPoints(); face:SetColorTexture(0.18, 0.18, 0.21, 1)
        local hl = b:CreateTexture(nil, "HIGHLIGHT")
        hl:SetAllPoints(); hl:SetColorTexture(1, 1, 1, 0.10)
        local arrow = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        arrow:SetPoint("RIGHT", -7, 0); arrow:SetText("|cff999999v|r")
        b.value = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        b.value:SetPoint("LEFT", 7, 0); b.value:SetPoint("RIGHT", -18, 0)
        b.value:SetJustifyH("LEFT"); b.value:SetWordWrap(false)
        function b.Refresh()
            local now = get()
            for _, it in ipairs(items()) do
                if it.key == now then b.value:SetText(it.off and "|cff888888" .. it.text .. "|r" or it.text); b.off = it.off end
            end
        end
        b:SetScript("OnShow", function() spend.Try("settings", b.Refresh) end)
        b:SetScript("OnClick", function() spend.Try("settings", OpenDrop, b, get, set, items) end)
        b:SetScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT"); TipTitle(label, tip)
            if self.off then GameTooltip:AddLine("Your choice is " .. self.off .. ", so the others are used.", 1, 0.5, 0.3, true) end
            GameTooltip:Show()
        end)
        b:SetScript("OnLeave", function() GameTooltip:Hide() end)
        y = y - 26
        return b
    end
    local function NumberBox(label, get, set, tip)
        local t = o:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
        t:SetPoint("TOPLEFT", x + 4, y - 4); t:SetText(label)
        local e = CreateFrame("EditBox", nil, o, "InputBoxTemplate")
        e:SetSize(70, 20); e:SetPoint("TOPLEFT", x + 160, y)
        e:SetAutoFocus(false); e:SetNumeric(true); e:SetMaxLetters(7)
        local function Save(self)
            -- nothing typed since you clicked in: change nothing (the box may have been refreshed meanwhile)
            if self.before ~= nil and self:GetText() == self.before then self:SetText(get() > 0 and tostring(get()) or ""); return end
            self.before = nil
            set(tonumber(self:GetText()) or 0); self:SetText(get() > 0 and tostring(get()) or ""); Render()
        end
        e:SetScript("OnEditFocusGained", function(self)
            self.before = self:GetText()
            if InCombatLockdown() then self:ClearFocus() end -- in a fight the keyboard stays with the game
        end)
        e:RegisterEvent("PLAYER_REGEN_DISABLED"); e:SetScript("OnEvent", function(self) self:ClearFocus() end)
        e:SetScript("OnShow", function(self) self:SetText(get() > 0 and tostring(get()) or "") end)
        e:SetScript("OnEnterPressed", function(self) Save(self); self:ClearFocus() end)
        e:SetScript("OnEditFocusLost", Save)
        e:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
        e:SetScript("OnEnter", function(self) GameTooltip:SetOwner(self, "ANCHOR_RIGHT"); TipTitle(label, tip); GameTooltip:Show() end)
        e:SetScript("OnLeave", function() GameTooltip:Hide() end)
        y = y - 26
        return e
    end
    local ROW_TIPS = {
        time = "Session time. Hover it for start time and combat time.",
        xp = "XP gained, per hour and time to level. Hover for kills, quest vs kill XP and rested XP. Hidden by itself at max level; tick it there to show it anyway.",
        quests = "Quests turned in with their XP and gold rewards.",
        value = "Gold looted plus the vendor value of looted items. Click the row to see gold looted and vendor value at the top, then your items. Pickpocketing and quest rewards get their own lines.",
        lootah = "Gold looted plus what your looted items are worth at the auction house, from TSM, Forever Profiteer or Auctionator (pick which in settings; the others fill gaps). Items none of them knows count at vendor price. Needs one of them; turn it on next to Loot (vendor) to see both.",
        net = "Your real gold change: all income minus all expenses. Hover for the breakdown; click it, then Gained or Spent, then a line (+) to see what's in it: items sold and bought, skills trained, flights, quests, repairs by zone.",
        exp = "Gold spent: repairs, vendors, training, flights, auction deposits and buys, postage, gold mailed, COD, talent resets, bank slots, transmog.",
        zones = "Time in each zone with XP and gold per hour there, to find the best place to level or farm.",
        ah = "Auction house trading: gold made and spent per item, deposits, and expired or canceled auctions. Click the row for the lists.",
        gather = "Your professions: what you gathered and what it's worth, and what you crafted: time, mats used vs what you made is worth, profit. Uses TSM, Forever Profiteer or Auctionator prices when you have one, else vendor prices. Click a profession for details.",
        skills = "Skill points gained in professions and weapon skills.",
        rep = "Reputation gained per faction.",
        combat = "Share of time spent in combat, and number of fights.",
        bosses = "Dungeon runs only: bosses killed and still to go, with the run time at each kill. Once every boss is down the run is cleared, and it ends and is saved right away (final boss first: it ends when you leave).",
    }
    local MAIN = { time = true, xp = true, value = true, net = true }

    -- column 1: which rows the window shows
    Section("Main rows")
    for _, def in ipairs(ROWS) do
        if MAIN[def.key] then RowBox(def.key, def.label, ROW_TIPS[def.key]) end
        if def.key == "net" then
            Box("Count mail to my alts", function() return db.countAltMail end, function(v)
                db.countAltMail = v; Render()
            end, "Off: gold you mail to or get from your own characters is a transfer, so it isn't counted in Net gold or "
                .. "your gold per hour (it shows in gray, marked alt, when you click Mail from players). On: it counts. "
                .. "Gold to and from other players always counts, as do auction sales, COD and postage. "
                .. "Your characters are the ones that have logged in with Simple Session Tracker. Changes apply to new mail.", 18)
        end
    end
    y = y - 6
    Section("Extra rows")
    for _, def in ipairs(ROWS) do
        if not MAIN[def.key] and def.key ~= "pvp" then RowBox(def.key, def.label, ROW_TIPS[def.key]) end
        if def.key == "lootah" then
            -- where auction prices come from: the one asked first
            Dropdown("Prices from", function() return spend.PriceFirst() end, function(key) db.ahSource = key; Render() end, function()
                local list = {}
                for _, k in ipairs(spend.PRICE_ORDER) do list[#list + 1] = { key = k, text = spend.PRICE_NAMES[k], off = not spend.priceOn[k]() and "not installed" } end
                return list
            end, "Which addon's auction prices are used first, for Loot (auction) and Professions. The others only fill in items the chosen one doesn't know. "
                .. "Prices are taken when you loot, so a change counts for new loot only.", 18)
        end
    end
    local function Remind(label, key, tip)
        Box(label, function() return db[spend.remind.SETTING[key]] end, function(v) spend.RemindSet(key, v) end,
            tip .. " It shows as a line in the window for a minute, and again after 15 minutes. Not in a fight, in town, dead, on a flight or AFK.")
    end
    if spend.remind then -- (Reminders.lua)
        y = y - 6
        Section("Reminders")
        Remind("Gathering tracking is off", "gather", "Reminds you when you know Find Herbs or Find Minerals but neither is on.")
        Remind("Sleeping bag buff missing", "rest", "Reminds you when the sleeping bag's Well-Rested buff (more XP) is about to run out or missing, while you're under max level.")
        Remind("Well Fed missing (leveling)", "fed", "Reminds you when Well Fed is about to run out or missing, while you're under max level.")
        Box("Also say it in chat", function() return db.remindChat end, function(v) db.remindChat = v end,
            "Each reminder also posts one short line in your chat window (only you see it). Handy if the window is small or hidden.")
        NumberBox("Warn early (minutes)", function() return db.remindMin or 2 end, function(v) db.remindMin = v > 0 and math.min(10, v) or 2 end,
            "How long before a buff runs out to remind you: 1 to 10 minutes.")
    end
    local col1Y = y

    -- column 2: the timer bars, then how the window looks
    x, y = COL2, -36
    Section("Timer bars  |cff888888(under the Time row)|r")
    Box("Flight", function() return db.flightTimer end, function(v)
        db.flightTimer = v
        if v then local ok, err = pcall(spend.BarsNow); if not ok then spend.Oops("settings", err) end end
        if not v and spend.flightBar then spend.flightBar:Hide() end
        Render()
    end, "On a flight path: where you're going and the time left. Times are built in for most routes; a route you fly is timed, and that time is used from then on (for all your characters).")
    Box("Boats & zeppelins", function() return db.shipTimer end, function(v)
        db.shipTimer = v
        if v then spend.Try("boat timer", spend.ShipTick) end
        Render()
    end, "Near a dock: how long until the next boat or zeppelin arrives, where it goes, and when it leaves. Click it to list the other ships close by. On board: the time to the next dock. ~ marks an estimate; ride it once and it's exact.")
    Box("Sleeping bag", function() return db.campTimer end, function(v)
        db.campTimer = v
        if v then local ok, err = pcall(spend.BarsNow); if not ok then spend.Oops("settings", err) end end
        if not v and spend.campBar and not spend.CampCur() then spend.campBar:Hide() end
        Render()
    end, "In a sleeping bag: counts down until your Well-Rested stacks are full. A minute for each stack you still need (3 minutes from nothing), or 1 minute to refresh all 3. Getting up just ends it.")
    Box("Campfire", function() return db.fireTimer end, function(v)
        db.fireTimer = v
        if v then local ok, err = pcall(spend.BarsNow); if not ok then spend.Oops("settings", err) end end
        if not v and spend.campBar and not spend.CampCur() then spend.campBar:Hide() end
        Render()
    end, "Sitting at a campfire: counts down the minute until your camp buffs start. Moving away just ends it.")
    Box("Eating & drinking", function() return db.foodTimer end, function(v)
        db.foodTimer = v
        if v then local ok, err = pcall(spend.BarsNow); if not ok then spend.Oops("settings", err) end end
        if not v and spend.mealBar then spend.mealBar:Hide() end
        Render()
    end, "While you eat or drink: time left on the Food / Drink buff and your health and mana. Turns green once you're full, so you can get up early. Standing up just ends it.")
    Box("Crafting", function() return db.craftTimer end, function(v)
        db.craftTimer = v
        if v then local ok, err = pcall(spend.BarsNow); if not ok then spend.Oops("settings", err) end end
        if not v and spend.craftBar then spend.craftBar:Hide() end
        Render()
    end, "While you craft: what you're making, how many are done (12/30 with Create All) and the time left for the whole batch. Moving or running out of mats stops crafting, and the bar goes away.")
    Box("AFK", function() return db.afkTimer end, function(v)
        db.afkTimer = v
        Render()
    end, "While you're AFK: shows right away and counts up how long you've been away. Main window only.")
    Box("Also show independently (movable)", function() return db.flightBar end, function(v)
        db.flightBar = v
        if v then local ok, err = pcall(spend.BarsNow); if not ok then spend.Oops("settings", err) end end
        if not v then
            if spend.flightBar then spend.flightBar:Hide() end
            if spend.campBar then spend.campBar:Hide() end
            if spend.mealBar then spend.mealBar:Hide() end
            if spend.craftBar then spend.craftBar:Hide() end
        end
    end, "The timers above always show inside the main window, under the Time row. Tick this to also give each one (except AFK) its own small bar on your screen, which you can drag anywhere (for example the middle of the screen). Handy if you keep the main window small or hidden. They only show while that timer is running.")
    y = y - 6
    Section("Window")
    Box("Show per-hour rates", function() return db.perHour end, function(v) db.perHour = v; Render() end,
        "Adds rates like 87.0k/hr next to XP, gold and net gold.")
    Box("Show time to level", function() return db.showETA end, function(v) db.showETA = v; Render() end,
        "Adds \"lvl 42m\" to the XP row: how long to your next level at your current XP per hour.")
    Box("Show copper", function() return db.showCopper end, function(v) db.showCopper = v; Render() end,
        "Shows copper on amounts of 1 gold or more too (12g 34s 56c instead of 12g 34s). Amounts under 1 gold always show it. Per-hour rates and other short amounts leave it out from 1 gold up.")
    lockCheck = Box("Lock window position", function() return db.locked end, SetLocked,
        "Stops the windows being dragged by accident. Same as the padlock in the title bar. The graph has its own padlock.")
    Box("Show minimap button", function() return db.minimap.show end, function(v)
        db.minimap.show = v
        if v then minimapBtn:Show() else minimapBtn:Hide() end
    end, "Left-click shows or hides the window, right-click opens settings, shift-click resets. /sst minimap brings it back.")
    y = y - 6
    Slider(o, "Size", y, 0.5, 2, 0.05, function() return db.scale end, function(v) db.scale = v; Layout() end, "%.2f", x); y = y - 44
    Slider(o, "Width", y, 180, 500, 5, function() return db.width or WIDTH end, function(v)
        db.width = v; if frame then frame:SetWidth(v) end
    end, "%d", x); y = y - 44
    Slider(o, "Lines under an opened row", y, 5, SUB_ROWS, 1, function() return db.subRows or 10 end, function(v)
        db.subRows = v; Layout()
    end, "%d", x); y = y - 44
    Slider(o, "Background opacity", y, 0, 1, 0.05, function() return db.alpha end, function(v)
        db.alpha = v; bg:SetColorTexture(0.05, 0.05, 0.06, v)
        if srcFrame then srcFrame.bg:SetColorTexture(0.05, 0.05, 0.06, v) end
        if graphFrame then graphFrame.bg:SetColorTexture(0.05, 0.05, 0.06, math.max(v, 0.6)) end
    end, "%.2f", x); y = y - 46
    Section("Auction house")
    Box("Auto undercut auction house prices (1c)", function() return db.ahUndercut end, function(v) db.ahUndercut = v end,
        "Default auction house: when you place an item to sell, or click a listing, the price it fills in is set 1 copper lower. A listing that's only yours keeps its price (if others sell at that price too, it's still undercut), and a price you type is never changed.")
    Box("Profit in item and recipe tooltips", function() return db.prTips end, function(v) db.prTips = v end,
        "Items you bought or crafted: what you paid, the break-even price after the 5% auction cut, a target price and the profit at the market price. Recipes: what the mats cost and the profit per craft. At the auction house, other items show their usual price and what to buy under. Market prices come from TSM, Forever Profiteer or Auctionator if you have one.")
    NumberBox("Target profit margin (%)", function() return db.prMargin or 10 end, function(v) db.prMargin = math.max(0, math.min(500, v)) end,
        "The margin for the target price in tooltips: 10 means 10% over break-even.")
    local leftY = math.min(col1Y, y)

    -- column 3: what gets tracked
    x, y = COL3, -36
    Section("Tracking")
    Box("Record dungeon runs", function() return db.recordDungeons end, function(v)
        db.recordDungeons = v
        if v then CheckZone() elseif db.run and not db.run.pvp then FinishRun() end
    end, "Track each dungeon or raid run on its own while the session and the day keep counting too. The window shows the run while you're inside and goes back to the session when you leave.")
    Box("Post a summary to my group", function() return db.runSummary end, function(v) db.runSummary = v end,
        "When a dungeon run ends, post one line to your party: time, XP, loot and kills, with per-hour rates. Never in a raid. Off by default.", 18)
    Box("Record battlegrounds", function() return db.recordPvP end, function(v)
        db.recordPvP = v
        if v then CheckZone() elseif db.run and db.run.pvp then FinishRun() end
    end, "Track each battleground or arena on its own (honor, kills, deaths, win or loss) while the session and the day keep counting too.")
    Box("Record zone visits", function() return db.recordZones end, function(v)
        db.recordZones = v
        spend.Try("zone visits", spend.VisitTick)
    end, "Track each visit to a zone on its own, from the first kill, XP or looted gold there, while the session and the day keep counting too. Find them in the list under the window title. Leaving for under 5 minutes doesn't end a visit.")
    Box("Show instance limits", function() return db.showLimits end, function(v) db.showLimits = v end,
        "How many new dungeon and raid copies you entered in the last hour and 24 hours, on all your characters, and when the next slot frees up. Shows when you hover the minimap button, or the Time row inside a dungeon. /sst limits shows it any time.")
    Box("Pause while AFK", function() return db.afkPause end, function(v)
        db.afkPause = v
        local ses = db.session
        if not v and ses.paused and not ses.manual then ses.paused, ses.afkPaused = false, nil; Render() end -- off: resume now
    end,
        "Pauses the timer when you go AFK and starts it again when you're back, so your per-hour rates stay honest.")
    Box("Reset session on login", function() return db.resetOnLogin end, function(v) db.resetOnLogin = v end,
        "Start a fresh session each time you log in to this character (the old one is kept in the history). A /reload never resets it.")
    Box("Lifetime totals", function() return spend.LifeOn() end, function(v) spend.SetLifetime(v) end,
        "Keeps a running total for this character and one for your whole account that never resets (open them from the list under the window title). The first time, it's filled in from the days already saved. It saves more data as you play. This setting is shared by all your characters; turning it off keeps what's saved.")
    Box("Weekly summary", function() return db.weeklyRecap end, function(v) db.weeklyRecap = v end,
        "The first time you log in on a new week, post a short recap of last week in your chat window (only you see it). /sst week shows it any time.")
    Box("Compare with your group", function() return db.groupShare end, function(v)
        db.groupShare = v
        if spend.GroupApply then spend.Try("group", spend.GroupApply) end
    end, "Party members who have this on too see each other's XP and net gold per hour: hover the XP or Net gold row, or type /sst group. It sends your level, those two rates and your session time to your party, never in a raid or battleground. Off: nothing is sent or shown.")
    y = y - 6
    Section("PvP")
    RowBox("pvp", "Show PvP row", "Adds a PvP row. Pick what it shows below; hovering the row always shows everything.")
    local function PvPOpt(label, key, tip)
        Box(label, function() return db.pvpShow[key] end, function(v) db.pvpShow[key] = v; Render() end, tip, 18)
    end
    PvPOpt("Honorable kills", "hk", "Kills that gave honor (HK), in the world and in battlegrounds.")
    PvPOpt("Kills with no honor", "nhk", "Players you killed that gave no honor (too low level, or killed too often). Shown once you have one.")
    PvPOpt("Honor", "honor", "Honor you earned: from kills, objectives and bonus honor.")
    PvPOpt("Killing blows", "kb", "Players you landed the killing blow on (KB), in the world and in battlegrounds.")
    PvPOpt("Deaths", "deaths", "How many times you died (D).")
    PvPOpt("Battlegrounds won / lost", "wl", "Shown as wins-losses, e.g. 3-1.")
    PvPOpt("Rank", "rank", "Your current PvP rank. Hover the row for progress to the next one.")
    y = y - 6
    Section("Goals")
    NumberBox("Gold per hour goal (g)", function() return db.goals.gold end, function(v) db.goals.gold = v end,
        "The loot rows' per-hour rate turns green when you beat it, orange when you're under it. Empty or 0 = off.")
    NumberBox("Gold to reach (g)", function() return db.goals.reach or 0 end, function(v) spend.SetReach(math.min(v, 9999999)) end,
        "An amount of gold to save up on this character, like 100 for your mount. Hover Net gold for how much is left and the time to get there at your net gold per hour; a chat line tells you when you reach it. Empty or 0 = off.")
    -- XP goal: a pace slider. Far left = off; then relaxed to top levelers around the suggested pace (100%,
    -- marked, and the slider snaps to it). The goal follows your level. A number set with /sst goal xp shows as Custom.
    local function PaceName(p)
        return p <= 55 and "Relaxed" or p <= 80 and "Casual" or p < 100 and "Steady" or p == 100 and "Suggested"
            or p <= 125 and "Fast" or p <= 150 and "Top levelers" or "|cffff5555Power farming|r"
    end
    local xpSl
    local xpInfo = o:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    xpSl = Slider(o, "XP per hour goal", y, 30, 200, 5, function()
        if db.goals.xpAuto then return math.floor((db.goals.xpPace or 1) * 100 + 0.5) end
        local xp, lvl = db.goals.xp or 0, spend.MyLevel()
        if xp <= 0 then return 30 end
        return lvl and math.max(35, math.min(200, math.floor(xp / spend.XpGoalFor(lvl) * 20 + 0.5) * 5)) or 100 -- custom: about there
    end, function(v)
        if v < 35 then db.goals.xpAuto = false; db.goals.xp = 0; Render(); return end
        if math.abs(v - 100) <= 5 then v = 100 end -- a slight snap onto the suggested pace (the thumb moves there on release)
        db.goals.xpAuto, db.goals.xpPace = true, v / 100
        Render()
    end, function(v)
        if not db.goals.xpAuto and (db.goals.xp or 0) > 0 then
            xpInfo:SetText("|cff999999Set with /sst goal xp: drag to use a pace instead|r")
            return "Custom " .. Comma(db.goals.xp) .. "/hr"
        end
        if v < 35 or not db.goals.xpAuto then xpInfo:SetText("|cff999999Drag right to set a goal that rises as you level|r"); return "Off" end
        if math.abs(v - 100) <= 5 then v = 100 end -- snapped: show what is saved
        local now = spend.XpGoal()
        -- three short lines, so they fit the settings column
        xpInfo:SetText("|cff999999" .. (now > 0 and ("Goal at level " .. (spend.MyLevel() or "?") .. ": " .. Comma(now) .. " XP/hr\n") or "")
            .. "About " .. math.floor(spend.HoursToMax(v / 100) + 0.5) .. " h played from 1 to " .. MaxLevel() .. "|r"
            .. ((now > 0 and s) and ("\n|cff999999Your rate:|r " .. (PerHour(s.xp) >= now and "|cff66ff66" or "|cffffaa44")
                .. Comma(math.floor(PerHour(s.xp))) .. " XP/hr|r |cff999999(" .. (PerHour(s.xp) >= now and "beating it" or "under") .. ")|r") or ""))
        return v .. "%  " .. PaceName(v)
    end, x)
    xpInfo:SetPoint("TOPLEFT", x + 4, y - 50)
    xpInfo:SetWidth(230); xpInfo:SetJustifyH("LEFT") -- wraps inside the column instead of running past the window
    -- the suggested pace, marked on the track; the two ends named under it
    local tick = xpSl:CreateTexture(nil, "ARTWORK")
    tick:SetColorTexture(1, 0.82, 0, 0.9); tick:SetSize(2, 12)
    -- the thumb (32 px) travels from half its width in to half its width short of the end, so the mark does too
    local function At(p) return 16 + (p - 30) / (200 - 30) * (xpSl:GetWidth() - 32) end
    tick:SetPoint("CENTER", xpSl, "LEFT", At(100), 0)
    -- past 150% (top levelers): a red stretch for power farming (AoE farms, boosts)
    local red = xpSl:CreateTexture(nil, "BORDER")
    red:SetColorTexture(0.85, 0.2, 0.2, 0.8); red:SetHeight(6)
    red:SetPoint("LEFT", xpSl, "LEFT", At(150), 0); red:SetPoint("RIGHT", xpSl, "RIGHT", 0, 0)
    local function End(text, point)
        local fs = o:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
        fs:SetPoint(point, xpSl, point == "TOPLEFT" and "BOTTOMLEFT" or "BOTTOMRIGHT", 0, -1); fs:SetText(text)
    end
    End("Off", "TOPLEFT"); End("|cffff5555Power farming|r", "TOPRIGHT")
    local function XpTip(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        TipTitle("XP per hour goal", "Your XP rate turns green when you beat it, orange when you're under it. The goal rises as you level. "
            .. "100% (the gold mark) is the suggested pace, a steady experienced leveler: about 13,000 XP/hr at level 12, 38,000 at 45 and 48,500 at 59, "
            .. "about 118 hours played from 1 to 60. Relaxed is about half that; top levelers are about 1.5 times it. The red end (up to 2 times) is power farming: AoE farms and boosts. Far left turns it off.")
        GameTooltip:Show()
    end
    xpSl:SetScript("OnEnter", function(self) local ok, err = pcall(XpTip, self); if not ok then spend.Oops("settings", err) end end)
    xpSl:SetScript("OnLeave", function() GameTooltip:Hide() end)
    spend.xpSlider = xpSl -- refreshed on level-up and by /sst goal
    -- let go near 100%: the thumb lands on the snap. While settings stay open, "Your rate" updates every 2 s (not mid-drag)
    local since = 0
    xpSl:HookScript("OnMouseUp", function() local ok, err = pcall(xpSl.Refresh); if not ok then spend.Oops("settings", err) end end)
    xpSl:HookScript("OnUpdate", function(_, dt)
        since = since + dt
        if since < 2 or IsMouseButtonDown("LeftButton") then return end
        since = 0
        local ok, err = pcall(xpSl.Refresh); if not ok then spend.Oops("settings", err) end
    end)
    y = y - 100 -- slider, its ends, and up to three info lines
    local rightY = y
    x, y = 14, col1Y - 6 -- back under column 1, the shortest
    Section("Other windows")
    Box("Show sources window", function() return db.sources.show end, function(v) SetSourcesShown(v) end,
        "A second window with bars: which mobs give you the most XP or gold.")
    local graph = CreateFrame("Button", nil, o, "UIPanelButtonTemplate")
    graph:SetPoint("TOPLEFT", x + 4, y)
    graph:SetText("Open graph")
    graph:SetSize(math.max(110, math.ceil(graph:GetFontString():GetStringWidth()) + 30), 22)
    graph:SetScript("OnClick", function() SetGraphShown(true) end)
    graph:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        TipTitle("Graph", "Your stats over days, weeks or months, or the current session minute by minute. /sst days opens it too.")
        GameTooltip:Show()
    end)
    graph:SetScript("OnLeave", function() GameTooltip:Hide() end)
    y = y - 28

    -- buttons along the bottom
    y = math.min(leftY, rightY, y) - 6
    local reset = CreateFrame("Button", nil, o, "UIPanelButtonTemplate")
    reset:SetSize(160, 22); reset:SetPoint("TOPLEFT", 14, y)
    reset:SetText("Reset session")
    reset:SetScript("OnClick", ConfirmReset)
    local show = CreateFrame("Button", nil, o, "UIPanelButtonTemplate")
    show:SetSize(160, 22); show:SetPoint("LEFT", reset, "RIGHT", 10, 0)
    show:SetText("Show window")
    show:SetScript("OnClick", function() SetShown(true) end)
    local defaults = CreateFrame("Button", nil, o, "UIPanelButtonTemplate")
    defaults:SetSize(170, 22); defaults:SetPoint("LEFT", show, "RIGHT", 10, 0)
    defaults:SetText("Restore defaults")
    defaults:SetScript("OnClick", function() StaticPopup_Show("SIMPLESESSIONTRACKER_DEFAULTS") end)
    defaults:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        TipTitle("Restore defaults", "Puts the rows, options and graph choices back to the recommended set (same as /sst defaults). Your sessions, runs, days, goals and window positions are kept.")
        GameTooltip:Show()
    end)
    defaults:SetScript("OnLeave", function() GameTooltip:Hide() end)
    local bug = CreateFrame("Button", nil, o, "UIPanelButtonTemplate")
    bug:SetSize(160, 22); bug:SetPoint("TOPLEFT", reset, "BOTTOMLEFT", 0, -6)
    bug:SetText("Report a bug")
    bug:SetScript("OnClick", function() spend.ReportBug() end)
    bug:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        TipTitle("Report a bug", "Shows the link to report a bug or ask for a feature, and your version and last errors to paste in (same as /sst bug).")
        GameTooltip:Show()
    end)
    bug:SetScript("OnLeave", function() GameTooltip:Hide() end)
    y = y - 28

    o:SetHeight(-y + 34)
    o:HookScript("OnShow", function(self) spend.FitScreen(self) end)
end

-- Any screen size or UI scale: a window taller or wider than the screen shrinks to fit
-- (never grows past its normal size), and a resizable one is cut down to the screen.
function spend.FitScreen(f, base)
    if not f then return end
    local w, h = f:GetWidth(), f:GetHeight()
    if not (w and h and w > 0 and h > 0) then return end
    base = base or 1
    local sw, sh = UIParent:GetWidth() - 20, UIParent:GetHeight() - 20
    local s = math.min(1, sw / (w * base), sh / (h * base))
    f:SetScale(base * s)
end
function spend.FitSize(f)
    if not f then return end
    local s = f:GetScale()
    local maxW, maxH = (UIParent:GetWidth() - 20) / s, (UIParent:GetHeight() - 20) / s
    if f:GetWidth() > maxW or f:GetHeight() > maxH then
        f:SetSize(math.min(f:GetWidth(), maxW), math.min(f:GetHeight(), maxH))
    end
end
do -- screen size or UI scale changed: fit what's open again
    local w = CreateFrame("Frame")
    w:RegisterEvent("DISPLAY_SIZE_CHANGED")
    w:RegisterEvent("UI_SCALE_CHANGED")
    w:SetScript("OnEvent", function()
        C_Timer.After(0.2, function()
            if options and options:IsShown() then pcall(spend.FitScreen, options) end
            if graphFrame and graphFrame:IsShown() then pcall(spend.FitSize, graphFrame) end
        end)
    end)
end

ToggleOptions = function()
    if not options then BuildOptions() end
    if options:IsShown() then options:Hide() else options:Show(); options:Raise() end
end
end -- settings window

-- the mailbox opened or closed
function spend.MailWindow(open)
    pcall(spend.MailSnapReset)
    spend.inboxN = nil
    if spend.ah and spend.ah.seen then wipe(spend.ah.seen) end -- the places may hold other mails next time
    SetMoneyContext("mail", open)
end
-- newer clients don't send MAIL_CLOSED, only that a window of some kind closed (17: the mailbox). Without this, gold
-- after a visit to the mailbox went on counting as mail until the next vendor, trainer or auction house.
do
    local f = CreateFrame("Frame")
    pcall(f.RegisterEvent, f, "PLAYER_INTERACTION_MANAGER_FRAME_HIDE")
    f:SetScript("OnEvent", function(_, _, kind)
        if spend.Num(kind) ~= (Enum and Enum.PlayerInteractionType and Enum.PlayerInteractionType.MailInfo or 17) then return end
        if db and db.session then spend.MailWindow(false) end
    end)
end

------------------------------------------------------------------------
-- events
------------------------------------------------------------------------
local ev = CreateFrame("Frame")
for _, e in ipairs({ "PLAYER_LOGIN", "PLAYER_LOGOUT", "PLAYER_ENTERING_WORLD", "ZONE_CHANGED_NEW_AREA",
    "PLAYER_XP_UPDATE", "CHAT_MSG_LOOT", "CHAT_MSG_MONEY", "CHAT_MSG_COMBAT_XP_GAIN",
    "LOOT_OPENED", "LOOT_CLOSED", "PLAYER_TARGET_CHANGED", "UPDATE_MOUSEOVER_UNIT", "PLAYER_FLAGS_CHANGED", "TIME_PLAYED_MSG",
    "CHAT_MSG_SKILL", "PLAYER_LEVEL_UP", "UNIT_SPELLCAST_SUCCEEDED", "UNIT_SPELLCAST_CHANNEL_START", "TRADE_SKILL_SHOW", "TRADE_SKILL_CLOSE", "CRAFT_SHOW", "CRAFT_CLOSE",
    "CHAT_MSG_COMBAT_HONOR_GAIN", "PLAYER_DEAD", "UPDATE_BATTLEFIELD_SCORE", "UPDATE_BATTLEFIELD_STATUS",
    "PLAYER_PVP_KILLS_CHANGED", "CURRENCY_DISPLAY_UPDATE", "PVP_MATCH_COMPLETE",
    "CHAT_MSG_COMBAT_FACTION_CHANGE", "PLAYER_MONEY", "QUEST_TURNED_IN", "QUEST_COMPLETE", "QUEST_FINISHED", "QUEST_ACCEPTED", "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED",
    "MERCHANT_SHOW", "MERCHANT_CLOSED", "TRAINER_SHOW", "TRAINER_CLOSED", "TAXIMAP_OPENED", "TAXIMAP_CLOSED",
    "MAIL_SHOW", "MAIL_CLOSED", "MAIL_INBOX_UPDATE", "AUCTION_HOUSE_SHOW", "AUCTION_HOUSE_CLOSED", "UPDATE_INVENTORY_DURABILITY",
    "TRANSMOGRIFY_OPEN", "TRANSMOGRIFY_CLOSE", "TRADE_SHOW", "TRADE_CLOSED",
    "ADDON_ACTION_BLOCKED", "ADDON_ACTION_FORBIDDEN", "UNIT_AURA" }) do
    -- some events only exist on some clients (CRAFT_SHOW is gone on newer ones). Unit events are only wanted
    -- for you: registered for "player" alone, so other players' and mobs' buffs and casts (lots in groups) never reach us
    local unitOk = false
    if e:sub(1, 5) == "UNIT_" and ev.RegisterUnitEvent then
        local ok, res = pcall(ev.RegisterUnitEvent, ev, e, "player")
        unitOk = ok and res ~= false -- an error or a "no" both fall back to the plain registration
    end
    if not unitOk then
        pcall(ev.RegisterEvent, ev, e)
    end
end

-- The clock runs here rather than on the window, so it keeps counting while the window is hidden.
local acc, syncAcc, bgKB = 0, 0, nil
local activity = "other"
-- Flight timer: each flight path's length is learned the first time you fly it (saved for the whole account),
-- then later flights on that route show a countdown bar.
spend.flight = {}
function spend.FlightName(i)
    local n = TaxiNodeName and TaxiNodeName(i)
    return spend.Seen(n) and (n:match("^([^,]+)") or n) or nil
end

function spend.FlightTaken(index)
    spend.flight.gossip = nil -- picked on the flight map: not a talk-option flight
    local from, fromFull
    for i = 1, (NumTaxiNodes and NumTaxiNodes() or 0) do
        if TaxiNodeGetType(i) == "CURRENT" then from, fromFull = spend.FlightName(i), TaxiNodeName(i) end
    end
    local to, toFull = spend.FlightName(index), TaxiNodeName and TaxiNodeName(index)
    if not (from and to) then return end
    -- the route's length on the flight map (every hop), for an estimate on routes not flown yet
    local dist = 0
    pcall(function()
        for r = 1, (GetNumRoutes and GetNumRoutes(index) or 0) do
            local dx = TaxiGetDestX(index, r) - TaxiGetSrcX(index, r)
            local dy = TaxiGetDestY(index, r) - TaxiGetSrcY(index, r)
            dist = dist + math.sqrt(dx * dx + dy * dy)
        end
    end)
    local map = (GetTaxiMapID and GetTaxiMapID()) or "map"
    spend.flight.pending = { from = from, to = to, full = fromFull and toFull and (fromFull .. " > " .. toFull), at = GetTime(), dist = dist > 0 and dist or nil, map = tostring(map) }
end

-- Flights a talk option starts skip the flight map, so TakeTaxiNode never sees them: the druid-only flights
-- out of Moonglade, and any other. The option picked and the place are remembered here; if the taxi starts
-- within 15 s it's that flight. Where it goes: the list below, else learned when you land (whole account).
spend.GOSSIP_TO = { [11800] = "Rut'theran Village", [11798] = "Thunder Bluff" } -- Silva Fil'naveth, Bunthen Plainswind
-- until they're timed: about as long as the flight-map route between the same places (built-in times)
spend.GOSSIP_LIKE = {
    [11800] = { "Alliance", "Nighthaven, Moonglade > Rut'theran Village, Teldrassil" },
    [11798] = { "Horde", "Nighthaven, Moonglade > Thunder Bluff, Mulgore" },
}
-- a value the game hasn't hidden (hidden ones can't be compared or matched); kept if already defined above
spend.Seen = spend.Seen or function(v) return v ~= nil and not (issecretvalue and issecretvalue(v)) end
function spend.Place()
    local s = GetSubZoneText and GetSubZoneText()
    if not (spend.Seen(s) and type(s) == "string" and s ~= "") then s = GetZoneText and GetZoneText() end
    if spend.Seen(s) and type(s) == "string" and s ~= "" then return s end
end
function spend.NpcID()
    local guid = UnitGUID and UnitGUID("npc")
    return spend.Seen(guid) and type(guid) == "string" and tonumber(guid:match("^%a+%-%d+%-%d+%-%d+%-%d+%-(%d+)")) or nil
end
function spend.GossipShown()
    local id = spend.NpcID()
    spend.flight.talk = id and { id = id, at = GetTime() } or nil
end
function spend.GossipPicked(opt, how)
    local from = spend.Place()
    if not from then return end
    local id = spend.NpcID()
    local talk = spend.flight.talk
    if not id and talk and GetTime() - talk.at < 300 then id = talk.id end
    opt = spend.Seen(opt) and type(opt) == "number" and ((how or "") .. opt) or nil
    spend.flight.gossip = { at = GetTime(), npc = id, opt = opt, from = from }
end
-- the flight a talk option started, in the same shape as spend.flight.pending
function spend.GossipFlight(gp)
    -- learned per option (one NPC could offer more than one flight)
    local key = (gp.npc and tostring(gp.npc) or ("@" .. gp.from)) .. ":" .. tostring(gp.opt or "?")
    local learned = SimpleSessionTrackerAccountDB.gossipTo
    local known = gp.npc and spend.GOSSIP_TO[gp.npc]
    local to = known or (learned and learned[key])
    -- guess: not known yet; relearn: learned before, so where you land this time can correct it
    return { from = gp.from, to = to or "a new place", at = GetTime(), gossip = key, guess = not to or nil,
             relearn = (to and not known) or nil, like = gp.npc and spend.GOSSIP_LIKE[gp.npc] }
end

spend.FLIER = 1 / 1.2
-- This character's flight speed: Frequent Flier (Legacy perk) flies 20% faster. Returns the speed factor and
-- whether it's certain: the perk shows as a buff, or this character's last 3 flights of a minute or more agreed on
-- one of the two speeds, each compared with a normal-speed time it didn't save itself (built-in, or another
-- character's). Only characters whose speed is certain add times to the account's shared list (and the flight
-- log), so a hidden perk can't put fast times in it.
function spend.FlightSpeed()
    local ok, b = pcall(aura.Get)
    if ok and b and b.flier then return spend.FLIER, true, true end
    -- the last few flights, each one "N" (normal speed) or "F" (Frequent Flier): certain while the last 3 agree,
    -- so unlocking the perk later (or one odd flight) changes it within a few flights
    local fs = db.flightScale
    if fs and fs.r and not fs.list then
        -- saved by an earlier test build as an average: keep what it had worked out
        local kind = math.abs(fs.r - spend.FLIER) < math.abs(fs.r - 1) and "F" or "N"
        fs.list = {}
        for i = 1, math.min(3, fs.n or 0) do fs.list[i] = kind end
        fs.r, fs.n = nil, nil
    end
    local list = fs and fs.list
    local n = list and #list or 0
    if n >= 3 and list[n] == list[n - 1] and list[n] == list[n - 2] then
        return list[n] == "F" and spend.FLIER or 1, true, false
    end
    return 1, false, false
end
function spend.FlightLearn(t, ref)
    local r = t / ref
    local kind = (math.abs(r - 1) < 0.07 and "N") or (math.abs(r - spend.FLIER) < 0.07 and "F") or nil
    if not kind then return end -- neither speed: the reference is probably wrong, so it says nothing
    local fs = db.flightScale
    if not (fs and fs.list) then fs = { list = {} }; db.flightScale = fs end -- (older format: start over)
    table.insert(fs.list, kind)
    while #fs.list > 5 do table.remove(fs.list, 1) end
end

-- seconds per unit of flight-map distance on this map: learned from your own flights, a rough guess until then
spend.FLIGHT_RATE_GUESS = 700
function spend.FlightRate(map)
    local cal = SimpleSessionTrackerAccountDB.flightCal2 -- normal speed, from characters whose speed is certain
    local c = cal and cal[map]
    if c and c.d > 0 then return c.t / c.d, true end
    return spend.FLIGHT_RATE_GUESS, false
end
function spend.FlightTipText(f)
    if f.known then return "This route takes about " .. spend.Exact(f.len) .. "." end
    if f.len and f.old then return "Timed before an update: about " .. spend.Exact(f.len) .. ". It's being timed again now, so next time it's exact." end
    if f.len and f.like then return "First time on this route: about " .. spend.Exact(f.len) .. ", from the flight-map route between the same places. It's being timed now, so next time it's exact." end
    if f.len and f.rev then return "First time on this route: about " .. spend.Exact(f.len) .. ", from the flight back the other way. It's being timed now, so next time it's exact." end
    if f.len then return "First time on this route: about " .. spend.Exact(f.len) .. ", estimated from its length on the flight map. It's being timed now, so next time it's exact." end
    return "First time on this route: it's being timed now, so next time you'll see a countdown."
end

function spend.FlightBar()
    local b = spend.flightBar
    if b then return b end
    b = CreateFrame("Frame", "SimpleSessionTrackerFlight", UIParent)
    spend.flightBar = b
    b:SetSize(220, 30)
    b:SetFrameStrata("MEDIUM")
    b:SetClampedToScreen(true)
    b:SetMovable(true)
    b:EnableMouse(true)
    b:RegisterForDrag("LeftButton")
    b:SetScript("OnDragStart", function(self) if not db.locked then self:StartMoving() end end)
    b:SetScript("OnDragStop", function(self) self:StopMovingOrSizing(); db.flightPos = SnapWindow(self) end)
    local p = db.flightPos
    if p then b:SetPoint(p[1], UIParent, p[2], p[3], p[4]) else b:SetPoint("TOP", UIParent, "TOP", 0, -150) end
    local bg = b:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints(); bg:SetColorTexture(0.05, 0.05, 0.06, 0.8)
    b.fill = b:CreateTexture(nil, "ARTWORK")
    b.fill:SetPoint("BOTTOMLEFT", 2, 2); b.fill:SetHeight(4)
    b.fill:SetColorTexture(0.30, 0.65, 1.00, 0.9)
    b.text = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    b.text:SetPoint("TOPLEFT", 6, -4); b.text:SetPoint("TOPRIGHT", -46, -4); b.text:SetJustifyH("LEFT"); b.text:SetWordWrap(false)
    b.time = b:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    b.time:SetPoint("TOPRIGHT", -6, -4)
    b:SetScript("OnShow", function(self) self.acc = nil end) -- shown again: drawn right away
    b:SetScript("OnUpdate", function(self, el)
        local f = spend.flight.cur
        if f and (f.unknown or not db.flightTimer) then self:Hide(); return end -- it was up for a boat: not for this flight
        if not (f or db.flightBar and (spend.ship.cur or spend.ship.ride)) then self:Hide(); return end
        self.acc = (self.acc or 1) + el
        if self.acc < 0.1 then return end -- ten times a second is smooth enough (the first one right away)
        self.acc = 0
        local full = self:GetWidth() - 4
        if not f then -- waiting for a boat: the same bar
            local label, value, pct, known = spend.ShipText()
            if not label then self:Hide(); return end -- it's here
            self.text:SetText(label)
            spend.SetApprox(self.time, value, not known)
            self.fill:SetColorTexture(0.25, 0.75, 0.70, 0.9)
            self.fill:SetWidth(math.max(1, full * pct))
            return
        end
        self.fill:SetColorTexture(0.30, 0.65, 1.00, 0.9)
        local t = GetTime() - f.start
        if f.len then
            local left = math.max(0, f.len - t)
            spend.SetApprox(self.time, string.format("%d:%02d", math.floor(left / 60), math.floor(left % 60)), not f.known)
            self.fill:SetWidth(math.max(1, full * math.min(1, t / f.len)))
        else
            spend.SetApprox(self.time, "|cff999999" .. string.format("%d:%02d", math.floor(t / 60), math.floor(t % 60)) .. "|r", false)
            self.fill:SetWidth(1)
        end
    end)
    b:SetScript("OnEnter", function(self)
        local f = spend.flight.cur
        if not f then
            if spend.ShipAway() then GameTooltip:SetOwner(self, "ANCHOR_BOTTOM"); spend.ShipTip(" Drag to move the bar."); GameTooltip:Show() end
            return
        end
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
        TipTitle("Flight: " .. f.from .. " to " .. f.to, spend.FlightTipText(f) .. " Drag to move the bar.")
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)
    return b
end

-- in the main window: the countdown on the Time row and a thin progress line along its bottom
function spend.FlightNow()
    local f = spend.flight.cur
    if not (f and not f.unknown and db.flightTimer and IsLive()) then return nil end
    return f, GetTime() - f.start
end
function spend.FlightRowFrame()
    if spend.flightRow then return spend.flightRow end
    local fr = CreateFrame("Frame", nil, frame)
    fr:SetHeight(SUB_H)
    local bg = fr:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints(); bg:SetColorTexture(0.30, 0.65, 1.00, 0.08)
    fr.fill = fr:CreateTexture(nil, "ARTWORK")
    fr.fill:SetPoint("TOPLEFT"); fr.fill:SetPoint("BOTTOMLEFT")
    fr.fill:SetColorTexture(0.30, 0.65, 1.00, 0.35)
    fr.value = fr:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    fr.value:SetPoint("RIGHT", -6, 0); fr.value:SetJustifyH("RIGHT")
    fr.label = fr:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    fr.label:SetPoint("LEFT", 4, 0); fr.label:SetPoint("RIGHT", fr.value, "LEFT", -6, 0)
    fr.label:SetJustifyH("LEFT"); fr.label:SetWordWrap(false)
    Draggable(fr, frame)
    fr:SetScript("OnEnter", function(self)
        if not spend.FlightNow() and spend.CampNow() then
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT"); spend.CampTip(); GameTooltip:Show()
            return
        end
        if not spend.FlightNow() and spend.CraftNow() then
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT"); spend.CraftTip(); GameTooltip:Show()
            return
        end
        if not spend.FlightNow() and spend.AfkNow() then
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT"); spend.AfkTipNow(); GameTooltip:Show()
            return
        end
        if not spend.FlightNow() and spend.ShipNow() then
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT"); spend.ShipTip(); GameTooltip:Show()
            return
        end
        local f = spend.flight.cur
        if not f then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        TipTitle("Flight: " .. (f.from or "?") .. " to " .. (f.to or "?"), spend.FlightTipText(f))
        GameTooltip:Show()
    end)
    fr:SetScript("OnLeave", function() GameTooltip:Hide() end)
    fr:SetScript("OnMouseUp", function(self, button) spend.ShipClick(self, button) end)
    spend.flightRow = fr
    return fr
end
-- right-aligned time with an estimate mark: the font draws "~" near the top of the line, so it gets its own
-- text, placed just left of the time and moved down to the middle of the numbers
spend.TILDE_DROP = 0.22 -- how far down, as a share of the font size
function spend.SetApprox(fs, text, approx, r, g, b)
    fs:SetText(text)
    local tl = fs.tilde
    if not approx then
        if tl then tl:Hide() end
        return
    end
    if not tl then
        tl = fs:GetParent():CreateFontString(nil, "OVERLAY")
        if fs:GetFontObject() then tl:SetFontObject(fs:GetFontObject()) end
        tl:SetText("~")
        fs.tilde = tl
    end
    local font, size, flags = fs:GetFont()
    if font then tl:SetFont(font, size, flags) end
    if r then tl:SetTextColor(r, g, b) else tl:SetTextColor(fs:GetTextColor()) end
    tl:ClearAllPoints()
    tl:SetPoint("RIGHT", fs, "RIGHT", -(fs:GetStringWidth() + 1), -math.floor((size or 10) * spend.TILDE_DROP + 0.5))
    tl:Show()
end

function spend.FlightRow()
    local fr = spend.flightRow
    local f, t = spend.FlightNow()
    if not (fr and f and spend.flightLaid) then return end
    if f.len then
        local left = math.max(0, f.len - t)
        fr.label:SetText("|cff99ccffFlying to|r " .. f.to)
        spend.SetApprox(fr.value, string.format("|cff66ccff%d:%02d|r", math.floor(left / 60), math.floor(left % 60)), not f.known, 0.4, 0.8, 1)
        fr.fill:SetWidth(math.max(1, (fr:GetWidth() or 200) * math.min(1, t / f.len)))
        fr.fill:Show()
    else
        fr.label:SetText("|cff99ccffFlying to|r " .. f.to .. "  |cff888888(timing)|r")
        spend.SetApprox(fr.value, string.format("|cff7799aa%d:%02d|r", math.floor(t / 60), math.floor(t % 60)), false)
        fr.fill:Hide()
    end
end

-- asked to land early (the leave button on the action bar): not the whole route, so its time isn't learned
spend.Hook("TaxiRequestEarlyLanding", function() if spend.flight.cur then spend.flight.cur.early = true end end)

-- once a second: notice take-off and landing
function spend.FlightTick()
    local fl = spend.flight
    local onTaxi = UnitOnTaxi and UnitOnTaxi("player")
    if issecretvalue and issecretvalue(onTaxi) then return end -- hidden: whatever it was before still holds
    -- a saved flight you didn't come back to (landed while logged out): forget it after 10 s on the ground
    if onTaxi then fl.ground = 0 elseif db.flightSave and not fl.cur then
        fl.ground = (fl.ground or 0) + 1
        if fl.ground >= 10 then db.flightSave = nil end
    end
    if onTaxi and not fl.cur then
        local p = fl.pending
        fl.pending = nil
        local gp = fl.gossip
        fl.gossip = nil
        if not (p and GetTime() - p.at < 15) and gp and GetTime() - gp.at < 15 then p = spend.GossipFlight(gp) end
        if p and GetTime() - p.at < 15 then
            local acct = SimpleSessionTrackerAccountDB
            local route = p.from .. " > " .. p.to .. (p.gossip and " [talk]" or "") -- kept apart from the flight-map route
            local fac = UnitFactionGroup and UnitFactionGroup("player")
            local sc = spend.FlightSpeed()
            -- timed from take-off, not from clicking the destination (the 2-3 s before it would make short flights
            -- look slower than they are)
            local cur = { from = p.from, to = p.to, start = GetTime(), dist = p.dist, map = p.map, full = p.full, gossip = p.gossip, guess = p.guess, relearn = p.relearn }
            -- 1) this character's own time (its own speed, so exact)  2) the account's shared times and
            -- 3) the built-in times (both at normal speed: sped up for this character)  4) the flight back the other
            -- way  5) a time saved before 1.5.0 (speed unknown)  6) the route's length on the flight map
            -- 4 to 6 are estimates ("~"). Anything but 1 is replaced by a real flight over a wide range.
            local mine = db.myFlights and db.myFlights[route]
            local shared = acct.flights2 and acct.flights2[route]
            local ft = SimpleSessionTrackerFlightTimes
            local base = ft and fac and ft[fac] and p.full and ft[fac][p.full]
            local fe = SimpleSessionTrackerFlightEstimates
            local est = fe and fac and fe[fac] and p.full and fe[fac][p.full]
            local old = acct.flights and acct.flights[route]
            -- normal speed, to learn this character's speed from: the built-in time, or a shared time another
            -- character saved (never one it saved itself: that would only agree with what it already believes)
            local me = (UnitName("player") or "?") .. "-" .. (GetRealmName() or "?")
            local who = acct.flights2Who and acct.flights2Who[route]
            cur.ref = base or (shared and who and who ~= me and shared) or nil
            if mine then cur.len, cur.known, cur.mine = mine, true, true
            elseif shared then cur.len, cur.known = shared * sc, true
            elseif base then cur.len, cur.known = base * sc, true
            elseif old then cur.len, cur.old = old, true
            elseif est then cur.len, cur.rev = est * sc, true
            elseif p.like and ft and ft[p.like[1]] and ft[p.like[1]][p.like[2]] then cur.len, cur.like = ft[p.like[1]][p.like[2]] * sc, true
            elseif p.dist then cur.len = p.dist * spend.FlightRate(p.map) * sc end
            fl.cur = cur
            if db.flightTimer and db.flightBar then
                local b = spend.FlightBar()
                b.text:SetText((fl.cur.len and "" or "|cff999999(timing)|r ") .. fl.cur.to)
                b:Show()
            end
        elseif not spend.FlightResume() then
            fl.cur = { unknown = true, start = GetTime() }
        end
        db.flightSave = nil
    elseif not onTaxi and fl.cur then
        local f = fl.cur
        fl.cur = nil
        if spend.flightBar then spend.flightBar:Hide() end
        if not f.unknown and not f.resumed and not f.early then
            local t = GetTime() - f.start
            local acct = SimpleSessionTrackerAccountDB
            -- a talk-option flight to a place not known yet (or only learned): where you landed is where it goes
            if f.guess or f.relearn then
                local here = t > 10 and spend.Place()
                if here and f.relearn and here ~= f.to then f.mine, f.known, f.len = nil, nil, nil end -- another place: start over
                if here then
                    acct.gossipTo = acct.gossipTo or {}
                    acct.gossipTo[f.gossip] = here
                    f.to = here
                else
                    f.to = nil
                end
            end
            local route = f.to and (f.from .. " > " .. f.to .. (f.gossip and " [talk]" or ""))
            -- does it look like a whole flight (not cut short by a disconnect)?
            local ok
            if not route or t <= 10 then ok = false -- no name for the route, or too short to be a whole flight
            elseif f.mine then
                -- this character's own time: within 25%, or two flights in a row that agree replace it
                ok = math.abs(t - f.len) < f.len * 0.25
                if not ok then
                    db.flightMiss = db.flightMiss or {}
                    local prev = db.flightMiss[route]
                    if prev and math.abs(t - prev) < prev * 0.1 then ok = true else db.flightMiss[route] = t end
                end
            elseif f.len and (f.known or f.rev or f.old or f.like) then
                ok = t > f.len * 0.4 and t < f.len * 2.5 -- a built-in or estimated time can be quite wrong
            elseif f.len then
                local learned = f.map and select(2, spend.FlightRate(f.map))
                ok = not learned or math.abs(t - f.len) < f.len * 0.5
            else
                ok = true
            end
            if ok then
                if db.flightMiss then db.flightMiss[route] = nil end
                db.myFlights = db.myFlights or {}
                db.myFlights[route] = math.floor(t + 0.5) -- this character, at its own speed
                -- learn this character's speed from normal-speed times (not while the perk buff already says it)
                local _, _, buff = spend.FlightSpeed()
                -- only routes of a minute or more: on short ones a second or two of timing hides the difference
                if f.ref and f.ref >= 60 and not buff then spend.FlightLearn(t, f.ref) end
                -- the account's shared times, the flight log and the map estimate: only when the speed is certain
                local sc, sure = spend.FlightSpeed()
                if sure then
                    local tn = math.floor(t / sc + 0.5)
                    acct.flights2 = acct.flights2 or {}
                    acct.flights2[route] = tn
                    acct.flights2Who = acct.flights2Who or {}
                    acct.flights2Who[route] = (UnitName("player") or "?") .. "-" .. (GetRealmName() or "?")
                    -- full names and faction, for adding routes to FlightTimes.lua (tools/merge-flights.py reads it
                    -- from your SavedVariables; it never leaves your PC)
                    if f.full then
                        acct.flightLog = acct.flightLog or {}
                        acct.flightLog[(UnitFactionGroup and UnitFactionGroup("player") or "?") .. "|" .. f.full] = tn
                    end
                    if f.dist and f.map then
                        acct.flightCal2 = acct.flightCal2 or {}
                        local c = acct.flightCal2[f.map] or { t = 0, d = 0 }
                        c.t, c.d = c.t + t / sc, c.d + f.dist
                        acct.flightCal2[f.map] = c
                    end
                end
            end
        end
    end
end

-- Flights across a logout or /reload: the flight is saved when you log out, and picked up again when you
-- come back still on the taxi. After a /reload (a short gap) the flight kept going, so the gap is taken off;
-- after a real logout you're only still flying if the flight waited for you, so it carries on from where it was.
function spend.FlightSave()
    local f = spend.flight.cur
    if f and not f.unknown and UnitOnTaxi and UnitOnTaxi("player") then
        db.flightSave = { from = f.from, to = f.to, len = f.len, known = f.known, rev = f.rev, old = f.old, like = f.like, el = GetTime() - f.start, at = time() }
    else
        db.flightSave = nil
    end
end
function spend.FlightResume()
    local sv = db.flightSave
    if not (sv and sv.from and sv.at) then return false end
    local gap = time() - sv.at
    if gap > 6 * 3600 then return false end
    local el = sv.el + (gap < 60 and gap or 0)
    spend.flight.cur = { from = sv.from, to = sv.to, len = sv.len, known = sv.known, rev = sv.rev, old = sv.old, like = sv.like, start = GetTime() - el, resumed = true }
    if db.flightTimer and db.flightBar then
        local b = spend.FlightBar()
        b.text:SetText((sv.len and "" or "|cff999999(timing)|r ") .. sv.to)
        b:Show()
    end
    return true
end

-- Boats and zeppelins: at a dock, how long until the next one arrives, or leaves while it's there. A ship runs a fixed
-- loop on the server's clock (ShipTimes.lua), so no ride is needed. The times are worked out, not seen:
-- an estimate ("~") until you've ridden it once. Then the moment it pulled away from the dock corrects it.
-- SEE: yards from the ship's place where its time shows; DOCK: where you can be boarding it (a ride counts from there);
-- NEXT: other ships this close to the one shown are listed with it; WRAP: the clock starts over (2^32 ms)
spend.ship = { SEE = 250, DOCK = 75, NEXT = 300, WRAP = 4294967.296 }
function spend.ShipList()
    local sh = spend.ship
    if sh.list then return sh.list end
    sh.list = {}
    local ok, _, _, _, ver = pcall(GetBuildInfo)
    if not ok or type(ver) ~= "number" or ver < 16000 or ver >= 20000 then return sh.list end -- other versions have other boats
    local at = {}
    for _, r in ipairs(SimpleSessionTrackerShips or {}) do
        if ver >= r.since then
            at[r.id] = at[r.id] or #sh.list + 1
            sh.list[at[r.id]] = r
        end
    end
    return sh.list
end
-- seconds into the ship's loop, and whether a ride of yours backs it
function spend.ShipPhase(r, now)
    local sh = spend.ship
    local since = now % sh.WRAP
    local acct = SimpleSessionTrackerAccountDB
    local c = acct and acct.ships and acct.ships[r.id]
    if not (c and c.period == r.period) then return since % r.period, false end
    return (since - c.err) % r.period, true
end
-- seconds until it arrives at this dock; nil while it's there
function spend.ShipLeft(r, stop)
    local now = spend.SafeNum(GetServerTime and GetServerTime())
    if not now then return nil end
    local phase, known = spend.ShipPhase(r, now)
    if (phase - stop.arrive) % r.period < stop.stay then return nil end
    return (stop.arrive - phase) % r.period, known
end
-- seconds until it leaves this dock; nil while it's away. It stays at 0 for a moment: on board, the time to the next
-- dock takes over once the ship is seen moving
function spend.ShipStays(r, stop)
    local now = spend.SafeNum(GetServerTime and GetServerTime())
    if not now then return nil end
    local phase, known = spend.ShipPhase(r, now)
    local here = (phase - stop.arrive) % r.period
    if here < stop.stay + 6 then return math.max(0, stop.stay - here), known end
end
-- where it goes from this dock, next stop first
-- where a ship goes from its stop i: the next dock; later: the docks after that one, for a loop of three ("" if none)
function spend.ShipTo(r, i, later)
    local to = {}
    for k = later and 2 or 1, later and #r.stops - 1 or 1 do
        local st = r.stops[(i + k - 1) % #r.stops + 1]
        local name = C_Map and C_Map.GetAreaInfo and C_Map.GetAreaInfo(st.area)
        to[#to + 1] = spend.Seen(name) and type(name) == "string" and name ~= "" and name or st.name
    end
    return table.concat(to, ", ")
end
-- the ship you're riding pulled away from this dock at `left`: how far off the clock was
-- (one that doesn't fit well may be another ship's: two zeppelins can share a tower)
function spend.ShipRide(r, stop, left)
    local sh, acct = spend.ship, SimpleSessionTrackerAccountDB
    local since = left % sh.WRAP
    local err = (since - stop.arrive - stop.stay + r.period / 2) % r.period - r.period / 2
    -- far off: believed only when a second ride says the same
    if math.abs(err) > 15 and not (sh.odd and sh.odd.id == r.id and math.abs(sh.odd.err - err) < 4) then
        sh.odd = { id = r.id, err = err }
        return
    end
    sh.odd = nil
    acct.ships = acct.ships or {}
    acct.ships[r.id] = { err = err, since = since, period = r.period }
end
-- you're on a ship that left the dock at `left` (server clock): count down to its next stop. docks: the stops close by,
-- nearest first; the first one whose ship was due to leave then is yours (two zeppelins can share a tower).
-- exact: `left` was timed standing still, so it's used as it is; else the ship's own clock says when it left
function spend.ShipBoard(docks, left, clock, exact)
    local mine, off, sure
    for _, d in ipairs(docks) do
        local r = d.r
        local phase, known = spend.ShipPhase(r, left)
        local err = (phase - d.stop.arrive - d.stop.stay + r.period / 2) % r.period - r.period / 2
        if math.abs(err) <= 15 then mine, off, sure = d, err, known break end
    end
    if not mine then
        if not exact then return end
        mine, off = docks[1], 0
    end
    local r, i = mine.r, mine.i
    local to = r.stops[i % #r.stops + 1]
    spend.ship.ride = { r = r, i = i, stop = to, len = (to.arrive - mine.stop.arrive - mine.stop.stay) % r.period,
        start = GetTime() - (clock - left) - (exact and 0 or off), known = exact or sure, slow = 0 }
end
-- once a second: which dock you're at, and whether you're leaving it on the ship
function spend.ShipTick()
    local sh = spend.ship
    local was = sh.cur
    sh.cur = nil
    local list = spend.ShipList()
    if #list == 0 or not (db.shipTimer and UnitPosition) or (IsInInstance and IsInInstance()) then sh.x, sh.ride, sh.docks = nil, nil, nil; return end
    local taxi = UnitOnTaxi and UnitOnTaxi("player")
    if spend.Seen(taxi) and taxi then sh.ride, sh.docks = nil, nil end
    if sh.ride and GetTime() - sh.ride.start >= sh.ride.len then sh.ride = nil end -- there
    local x, y, _, map = UnitPosition("player")
    if not (spend.Seen(taxi) and spend.Seen(x) and spend.Seen(y) and spend.Seen(map)) or taxi or type(x) ~= "number" or type(y) ~= "number" then sh.x = nil; return end
    local best, bestD, near = nil, nil, {}
    for _, r in ipairs(list) do
        for i, st in ipairs(r.stops) do
            if st.map == map then
                local d = math.sqrt((x - st.x) ^ 2 + (y - st.y) ^ 2)
                if d <= sh.DOCK + 15 then
                    near[#near + 1] = { r = r, i = i, stop = st, d = d }
                end
                local mine = was and was.stop == st
                if d <= sh.SEE + (mine and 15 or 0) then
                    local rank = d - (mine and (d <= sh.DOCK and 8 or 25) or 0) -- between two docks, or two zeppelins at one tower: no flipping back and forth
                    if not best or rank < bestD then best, bestD = { r = r, i = i, stop = st }, rank end
                end
            end
        end
    end
    sh.cur = best and was and was.stop == best.stop and was or best
    -- a ship leaves at 1 yard/s more every second; nothing you do on foot moves you like that
    local now = GetTime()
    if near[1] then
        table.sort(near, function(a, b) return a.d < b.d end) -- the first: the one you'd be riding
        sh.docks, sh.docksAt = near, now
    elseif sh.docks and now - sh.docksAt > 40 then sh.docks = nil end
    if (best or sh.docks or sh.ride) and sh.x and sh.map == map and now > sh.t and now - sh.t < 3 then
        local dt = now - sh.t
        local v = math.sqrt((x - sh.x) ^ 2 + (y - sh.y) ^ 2) / dt
        local gain = sh.v and (v - sh.v) / ((dt + sh.dt) / 2)
        sh.run = gain and gain > 0.7 and gain < 1.3 and (sh.run or 0) + 1 or 0
        if sh.run == 0 then sh.base = sh.v end
        sh.v, sh.dt = v, dt
        -- timed only standing still on deck, once per ride: from a standstill 3 seconds of it show that; if you were moving
        -- just before, 6 (running along the deck adds your own speed, but no deck is that long)
        local still = sh.base and sh.base < 0.5
        local clock = not sh.ride and sh.run == (still and 3 or 6) and v < (still and 5 or 15) and spend.SafeNum(GetServerTime and GetServerTime())
        if clock and near[1] then
            spend.ShipRide(near[1].r, near[1].stop, clock - dt / 2 - v)
            spend.ShipBoard(near, clock - dt / 2 - v, clock, true)
        end
        local ride = sh.ride
        if ride then -- far too slow for a ship out at sea (30 yards/s at full speed, a mount 14): you're not on it anymore
            local t = now - ride.start
            local rest = math.min(t, ride.len - t) -- seconds from the nearest dock
            ride.slow = rest > 15 and v < (rest > 30 and 16 or 8) and ride.slow + 1 or 0
            if ride.slow >= 3 then sh.ride = nil end
        else -- you walked around on deck as it left: too fast for a mount gives it away
            sh.fast = v > 16 and v < 40 and (sh.fast or 0) + 1 or 0
            clock = sh.fast == 3 and sh.docks and spend.SafeNum(GetServerTime and GetServerTime())
            if clock then spend.ShipBoard(sh.docks, clock - dt / 2 - v, clock, false) end
        end
    else sh.v, sh.dt, sh.base, sh.run, sh.fast = nil, nil, nil, 0, 0 end
    sh.x, sh.y, sh.map, sh.t = x, y, map, now
    if db.flightBar and spend.ShipAway() and not (spend.flightBar and spend.flightBar:IsShown()) then spend.FlightBar():Show() end
end
-- the ship you're on (it has a len) or waiting for: { r, i, stop }, seconds left, known, at the dock (left: until it leaves)
function spend.ShipAway()
    local ride = db.shipTimer and spend.ship.ride
    if ride then
        local left = ride.len - (GetTime() - ride.start)
        if left > 0 then return ride, math.min(left, ride.len), ride.known end
    end
    return spend.ShipAt(db.shipTimer and spend.ship.cur)
end
function spend.ShipAt(cur) -- the same for a ship at a dock you're not on: { r, i, stop }
    if not cur then return nil end
    local left, known = spend.ShipStays(cur.r, cur.stop)
    if left then return cur, left, known, true end
    left, known = spend.ShipLeft(cur.r, cur.stop)
    if left then return cur, left, known end
end
function spend.ShipNow()
    if IsLive() then return spend.ShipAway() end
end
-- the other ships close by: { r, i, stop } each
function spend.ShipOthers(cur)
    if cur.len then return {} end -- on board: only the trip
    if cur.others then return cur.others end
    cur.others = {}
    for _, o in ipairs(spend.ShipList()) do
        for i, st in ipairs(o.stops) do
            if st ~= cur.stop and st.map == cur.stop.map and (st.x - cur.stop.x) ^ 2 + (st.y - cur.stop.y) ^ 2 < spend.ship.NEXT ^ 2 then
                table.insert(cur.others, { r = o, i = i, stop = st })
            end
        end
    end
    return cur.others
end
-- the bar under the Time row is taken by a campfire, a sleeping bag, crafting or AFK: the boat gets a line under it
function spend.ShipUnder()
    return (spend.CampNow() or spend.CraftNow() or spend.AfkNow()) and true or false
end
-- the ship lines under that bar: your boat when the bar is taken (second value: true), then the others close by
-- when clicked open, the soonest first
function spend.ShipLines()
    if not db.rows.time or spend.FlightNow() then return {}, false end
    local under = spend.ShipUnder()
    local cur = (under or db.shipsOpen) and spend.ShipNow()
    if not cur then return {}, false end
    local list = db.shipsOpen and spend.ShipOthers(cur) or {}
    for _, o in ipairs(list) do
        local _, left, _, here = spend.ShipAt(o)
        o.wait = here and 0 or left or 0
    end
    table.sort(list, function(a, b) if a.wait ~= b.wait then return a.wait < b.wait end return a.r.id < b.r.id end)
    if under then
        local all = { cur }
        for _, o in ipairs(list) do all[#all + 1] = o end
        return all, true
    end
    return list, false
end
-- at: a ship at a dock instead of yours; more: how many others there are, when they aren't listed
function spend.ShipText(at, more)
    local cur, left, known, here
    if at then cur, left, known, here = spend.ShipAt(at) else cur, left, known, here = spend.ShipAway() end
    if not cur then return nil end
    more = more and more > 0 and " |cff999999+" .. more .. "|r|cff7fd8d0" or ""
    return "|cff7fd8d0" .. cur.r.kind .. (cur.len and " arrives:|r " or (here and " leaves" or "") .. more .. ":|r ") .. spend.ShipTo(cur.r, cur.i), string.format("%d:%02d", math.floor(left / 60), math.floor(left % 60)),
        1 - left / (cur.len or here and cur.stop.stay or cur.r.period - cur.stop.stay), known
end
function spend.ShipRow()
    local cur = spend.ShipAway()
    local more = cur and not db.shipsOpen and #spend.ShipOthers(cur)
    local list, own = spend.ShipLines()
    if not own then spend.ShipPaint(spend.flightRow, nil, more) end
    for i, o in ipairs(list) do
        if i <= spend.shipLaid then
            local fr, mine = spend.shipRows[i], own and i == 1
            fr.at, fr.mine = not mine and o or nil, mine
            spend.ShipPaint(fr, fr.at, mine and more)
        end
    end
end
-- the lines under it, one per ship
spend.shipRows, spend.shipLaid, spend.shipOwn = {}, 0, false
function spend.ShipLineFrame(i)
    local fr = spend.shipRows[i]
    if fr then return fr end
    fr = CreateFrame("Frame", nil, frame)
    fr:SetHeight(SUB_H)
    local bg = fr:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints(); bg:SetColorTexture(0.25, 0.75, 0.70, 0.08)
    fr.fill = fr:CreateTexture(nil, "ARTWORK")
    fr.fill:SetPoint("TOPLEFT"); fr.fill:SetPoint("BOTTOMLEFT")
    fr.value = fr:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    fr.value:SetPoint("RIGHT", -6, 0); fr.value:SetJustifyH("RIGHT")
    fr.label = fr:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    fr.label:SetPoint("LEFT", 4, 0); fr.label:SetPoint("RIGHT", fr.value, "LEFT", -6, 0)
    fr.label:SetJustifyH("LEFT"); fr.label:SetWordWrap(false)
    Draggable(fr, frame)
    fr:SetScript("OnEnter", function(self)
        if not (self.at or self.mine) then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT"); spend.ShipTip(nil, self.at); GameTooltip:Show()
    end)
    fr:SetScript("OnLeave", function() GameTooltip:Hide() end)
    fr:SetScript("OnMouseUp", spend.ShipClick)
    spend.shipRows[i] = fr
    return fr
end
-- a click on the boat's row or a line under it: list the other ships close by, or not
function spend.ShipClick(self, button)
    if self.dragging then self.dragging = nil; return end
    if button ~= "LeftButton" or spend.FlightNow() or self == spend.flightRow and spend.ShipUnder() then return end
    local cur = spend.ShipNow()
    if not cur or #spend.ShipOthers(cur) == 0 then return end
    db.shipsOpen = not db.shipsOpen
    GameTooltip:Hide()
    Layout()
end
function spend.ShipPaint(fr, at, more)
    local label, value, pct, known = spend.ShipText(at, more)
    if not (fr and label and spend.flightLaid) then return end
    fr.label:SetText(label)
    spend.SetApprox(fr.value, "|cff7fd8d0" .. value .. "|r", not known, 0.5, 0.85, 0.82)
    fr.fill:SetColorTexture(0.25, 0.75, 0.70, 0.35)
    fr.fill:SetWidth(math.max(1, (fr:GetWidth() or 200) * pct))
    fr.fill:Show()
end
function spend.ShipTip(more, at)
    local cur, _, known, here
    if at then cur, _, known, here = spend.ShipAt(at) else cur, _, known, here = spend.ShipAway() end
    if not cur then return end
    local r = cur.r
    if cur.len then
        TipTitle(r.kind .. " to " .. spend.ShipTo(r, cur.i), "You're on board: time until it arrives at the next dock." .. (more or ""))
        TipLine("Whole trip", spend.Exact(cur.len))
        TipLine("Stays at the dock", spend.Exact(cur.stop.stay))
        return
    end
    TipTitle(r.kind .. " to " .. spend.ShipTo(r, cur.i), (here and "It's at the dock: time until it leaves. " or "Time until it arrives at this dock. ")
        .. (known and "Set by a ride of yours, so it's right to a second or two." or "An estimate from the server's clock, usually right to a few seconds. Ride it once and it's set exactly.") .. (more or ""))
    local to = r.stops[cur.i % #r.stops + 1]
    TipLine("Trip to " .. spend.ShipTo(r, cur.i), spend.Exact((to.arrive - cur.stop.arrive - cur.stop.stay) % r.period))
    local later = spend.ShipTo(r, cur.i, true)
    if later ~= "" then TipLine("Then goes on to", later) end
    TipLine("Stays at the dock", spend.Exact(cur.stop.stay))
    TipLine("Comes by every", spend.Exact(r.period))
    local others = spend.ShipOthers(cur)
    for _, o in ipairs(at and {} or others) do -- the other ships close by
        local _, left, sure, there = spend.ShipAt(o)
        if left then
            TipLine(o.r.kind .. " to " .. spend.ShipTo(o.r, o.i), (there and "leaves in " or "") .. (sure and "" or "~") .. spend.Exact(left))
        end
    end
    if not more and #others > 0 then GameTooltip:AddLine(db.shipsOpen and "Click to hide the other ships close by." or "Click to list the other ships close by.", 0.6, 0.6, 0.6, true) end
end

-- Sleeping bag timer. Lying in a WoW Forever sleeping bag gives you the "Resting" buff, and each minute in it
-- adds a stack of Well-Rested (1% XP each, 3 max, lasts 2 hours): a minute per stack still needed (3 from
-- nothing); with all 3 already, 1 minute refreshes them. Getting up early just ends the timer.
spend.camp = {}
spend.aura = aura -- the event handler reaches it through spend: it is at Lua's 60-upvalue limit

function spend.CampTick()
    -- the buff list is only re-read when it changes (see aura.Get); this just runs the clock
    if not (pcall(spend.CampCheck) and pcall(spend.FireCheck)) then
        spend.camp.cur, spend.camp.fire, aura.standing = nil, nil, nil
        if spend.campBar then spend.campBar:Hide() end
    end
    local ok, err = pcall(spend.MealCheck)
    if not ok then spend.meal = nil; spend.Oops("eating bar", err) end
end
-- Campfire timer: sitting at a fire gives "Welcoming Campfire", a 60-second countdown (its own timer is used);
-- when it runs out you have the camp buffs for an hour. Moving cancels it: the bar just goes away.
function spend.FireCheck()
    local c = spend.camp
    local b = aura.Get()
    local now, f = GetTime(), c.fire
    if b.fireT and (not f or f.done) then
        local len, start = 60, now
        if b.fireDur and b.fireDur > 0 and b.fireExp and b.fireExp > now then len, start = b.fireDur, b.fireExp - b.fireDur end
        c.fire = { fire = true, start = start, len = len }
        if db.fireTimer and db.flightBar then spend.CampBar():Show() end
    elseif b.fireT and f and b.fireDur and b.fireDur > 0 and b.fireExp and math.abs(f.start + f.len - b.fireExp) > 1 then
        f.start, f.len = b.fireExp - b.fireDur, b.fireDur -- the countdown restarted (sat down again)
    elseif not b.fireT and f then
        if not f.done and now >= f.start + f.len - 2 then
            f.done, f.doneAt = true, now -- ran its full minute: camp buffs are on
        elseif not f.done or now - (f.doneAt or now) > 8 then
            c.fire = nil -- moved away early, or the "done" note has shown for a few seconds
            if spend.campBar and not c.cur then spend.campBar:Hide() end
        end
    end
end
-- what the camp bar shows: the sleeping bag first, else the campfire
function spend.CampCur()
    -- each bar has its own setting: sleeping bag (campTimer) and campfire (fireTimer)
    return (db.campTimer and spend.camp.cur) or (db.fireTimer and spend.camp.fire) or nil
end
-- Standing up on the bag: the game can keep "Resting" while you stand on it without moving off, but the
-- stacks only build lying down. A stand-up (a step, jump, the sit/stand key, /stand) holds the bar at "stood up";
-- lying back down (the sit/stand key, /sit, /sleep, or the Resting buff renewed) starts a fresh timer.
function spend.CampStand(up)
    local cur = spend.camp.cur
    if not cur or cur.done then return end
    if up then
        cur.standing = cur.standing or GetTime()
        aura.standing = true
    elseif cur.standing then
        spend.camp.cur, aura.standing = nil, nil -- lay back down: CampCheck starts a fresh timer on its next tick
    end
end
spend.Hook("JumpOrAscendStart", function() pcall(spend.CampStand, true) end)
-- a step, even one that stays on the bag, stands you up too (turning doesn't)
for _, name in ipairs({ "MoveForwardStart", "MoveBackwardStart", "StrafeLeftStart", "StrafeRightStart",
    "MoveAndSteerStart", "ToggleAutoRun" }) do
    spend.Hook(name, function() pcall(spend.CampStand, true) end)
end
spend.Hook("SitStandOrDescendStart", function() -- toggles: stands you up, or sits / lies you back down
    local cur = spend.camp.cur
    pcall(spend.CampStand, not (cur and cur.standing))
end)
spend.Hook("DoEmote", function(token)
    if type(token) ~= "string" then return end
    token = token:upper()
    if token == "STAND" then pcall(spend.CampStand, true)
    elseif token == "SIT" or token == "SLEEP" or token == "KNEEL" then pcall(spend.CampStand, false) end
end)
function spend.CampCheck()
    local c = spend.camp
    local b = aura.Get()
    local on, dur, expires = b.resting, b.restDur, b.restExp
    local stacks, wrExp = b.wrStacks, b.wrExp
    -- stood up, then the game put Resting on again (clicked the bag to lie back down): start over
    if on and c.cur and c.cur.standing and expires and c.cur.restExp and expires ~= c.cur.restExp then c.cur = nil end
    -- while lying down, follow the game's own renewals so only one after standing up counts
    if on and c.cur and not c.cur.standing then c.cur.restExp = expires end
    if on and not c.cur then
        local now = GetTime()
        -- each minute lying down adds a stack, so the time is the stacks still needed: 1 stack = 2 minutes.
        -- Already at 3, one minute renews them. Well-Rested about to run out counts as none (it'll be gone).
        local have = (stacks and not (wrExp and wrExp > 0 and wrExp - now < 65)) and math.min(3, stacks) or 0
        local refresh = have >= 3
        c.cur = { start = now, len = refresh and 60 or (3 - have) * 60, refresh = refresh, wrExp = wrExp,
            stacks = have, startStacks = have, expiring = (stacks and have == 0) or nil, restExp = expires }
        -- if the game puts a short timer on the sleep itself, trust that instead
        if dur and dur > 0 and dur <= 600 and expires and expires > now then
            c.cur.len = dur; c.cur.start = expires - dur
        end
        if db.campTimer and db.flightBar then spend.CampBar():Show() end
    elseif not on and c.cur then
        c.cur = nil -- got up (finished or cancelled)
        if spend.campBar and not c.fire then spend.campBar:Hide() end
    elseif c.cur and c.cur.wrExp and not stacks then
        -- the Well-Rested you lay down with ran out: the stacks start over from now, so 3 minutes from now
        local cur = c.cur
        cur.refresh, cur.done, cur.stacks, cur.startStacks, cur.wrExp, cur.expiring = false, nil, 0, 0, nil, nil
        cur.start, cur.len = GetTime(), 180
    elseif c.cur and not c.cur.done then
        local cur = c.cur
        local t = GetTime() - cur.start
        local n = math.min(3, stacks or 0)
        -- stacks about to run out when you lay down don't count, unless the game renewed them
        if cur.expiring and not (wrExp and cur.wrExp and wrExp > cur.wrExp + 5) then n = 0 end
        -- a new stack landed: line the timer up with the game, a minute for each stack still to go
        if n > (cur.stacks or 0) and n < 3 then cur.len = t + (3 - n) * 60 end
        cur.stacks = math.max(cur.stacks or 0, n)
        -- done when the time is up, or as soon as the game shows 3 stacks: reached from fewer, or
        -- (lying down with 3 already) the same buff renewed
        local fresh = n >= 3 and ((cur.startStacks or 0) < 3 or (wrExp and cur.wrExp and wrExp > cur.wrExp + 5))
        if (t >= cur.len and not cur.standing) or fresh then -- standing up, the time doesn't count
            cur.done = true
            cur.len = math.max(1, math.min(cur.len, t))
        end
    end
    aura.standing = (c.cur and c.cur.standing and not c.cur.done) and true or nil -- the Time row's sleep check reads it
end

function spend.CampNow()
    local cur = spend.CampCur()
    if not (cur and IsLive()) then return nil end -- CampCur already leaves out bars that are turned off
    return cur, GetTime() - cur.start
end
function spend.CampText()
    local cur = spend.CampCur()
    local t = GetTime() - cur.start
    if cur.fire then
        if cur.done then return "|cffffb060Camp buffs on|r  |cff999999you can get up|r", "|cffffb060done|r", 1 end
        local left = math.max(0, cur.len - t)
        return "|cffffb060By the campfire|r  |cff999999sitting|r", string.format("|cffffc080%d:%02d|r", math.floor(left / 60), math.floor(left % 60)), math.min(1, t / cur.len)
    end
    if cur.done then return "|cff66ff66Well-Rested x3|r  |cff999999you can get up|r", "|cff66ff66done|r", 1 end
    if cur.standing then -- stood up on the bag: the timer starts over when you lie back down
        -- what a fresh timer would be: a minute per stack still needed, or a 1-minute refresh at 3
        local have = math.min(3, cur.stacks or 0)
        local again = have >= 3 and 60 or (3 - have) * 60
        return "|cffa0e0a0Stood up|r  |cff999999lie down to restart|r", string.format("|cff999999%d:%02d|r", math.floor(again / 60), again % 60), 0
    end
    local left = math.max(0, cur.len - t)
    local label = cur.refresh and "|cffa0e0a0Sleeping|r  |cff999999refreshing|r"
        or ("|cffa0e0a0Sleeping|r  |cff999999" .. (cur.stacks or 0) .. "/3 stacks|r")
    return label, string.format("|cff88dd88%d:%02d|r", math.floor(left / 60), math.floor(left % 60)), math.min(1, t / cur.len)
end
function spend.CampTip()
    local cur = spend.CampCur()
    if not cur then return end
    if cur.fire then
        TipTitle("Campfire", cur.done and "You stayed for the full minute: the camp buffs are on for an hour (longer with the Permanence perk). You can get up."
            or "Sitting at a campfire: stay put until the countdown ends and you get the camp buffs for an hour (longer with the Permanence perk). Moving away stops it.")
        return
    end
    TipTitle("Sleeping bag", cur.done and "Your Well-Rested stacks are full (3% more XP for 2 hours). You can get up."
        or cur.standing and "You stood up, so the stacks stopped building. Lie back down and the timer starts over."
        or cur.refresh and "You already had all 3 Well-Rested stacks, so 1 minute in the bag refreshes them. Getting up early just stops the timer."
        or "Each minute in the bag adds a stack of Well-Rested (1% more XP each, 3 max, lasts 2 hours). Getting up early just stops the timer.")
end
function spend.CampRow()
    local fr = spend.flightRow
    if not (fr and spend.CampNow() and spend.flightLaid) then return end
    local label, value, pct = spend.CampText()
    fr.label:SetText(label)
    spend.SetApprox(fr.value, value, false)
    if spend.CampCur().fire then fr.fill:SetColorTexture(1.00, 0.60, 0.25, 0.35) else fr.fill:SetColorTexture(0.45, 0.85, 0.45, 0.35) end
    fr.fill:SetWidth(math.max(1, (fr:GetWidth() or 200) * pct))
    fr.fill:Show()
end
function spend.CampBar()
    local b = spend.campBar
    if b then return b end
    b = CreateFrame("Frame", "SimpleSessionTrackerCamp", UIParent)
    spend.campBar = b
    b:SetSize(220, 30)
    b:SetFrameStrata("MEDIUM")
    b:SetClampedToScreen(true)
    b:SetMovable(true)
    b:EnableMouse(true)
    b:RegisterForDrag("LeftButton")
    b:SetScript("OnDragStart", function(self) if not db.locked then self:StartMoving() end end)
    b:SetScript("OnDragStop", function(self) self:StopMovingOrSizing(); db.campPos = SnapWindow(self) end)
    local p = db.campPos
    if p then b:SetPoint(p[1], UIParent, p[2], p[3], p[4]) else b:SetPoint("TOP", UIParent, "TOP", 0, -185) end
    local bg = b:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints(); bg:SetColorTexture(0.05, 0.05, 0.06, 0.8)
    b.fill = b:CreateTexture(nil, "ARTWORK")
    b.fill:SetPoint("BOTTOMLEFT", 2, 2); b.fill:SetHeight(4)
    b.fill:SetColorTexture(0.45, 0.85, 0.45, 0.9)
    b.text = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    b.text:SetPoint("TOPLEFT", 6, -4); b.text:SetPoint("TOPRIGHT", -46, -4); b.text:SetJustifyH("LEFT"); b.text:SetWordWrap(false)
    b.time = b:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    b.time:SetPoint("TOPRIGHT", -6, -4)
    b:SetScript("OnShow", function(self) self.acc = nil end) -- shown again: drawn right away
    b:SetScript("OnUpdate", function(self, el)
        if not spend.CampCur() then self:Hide(); return end
        self.acc = (self.acc or 1) + el
        if self.acc < 0.1 then return end -- ten times a second is smooth enough (the first one right away)
        self.acc = 0
        local label, value, pct = spend.CampText()
        self.text:SetText(label)
        self.time:SetText(value)
        if spend.CampCur().fire then self.fill:SetColorTexture(1.00, 0.60, 0.25, 0.9) else self.fill:SetColorTexture(0.45, 0.85, 0.45, 0.9) end
        self.fill:SetWidth(math.max(1, (self:GetWidth() - 4) * pct))
    end)
    b:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOM"); spend.CampTip()
        GameTooltip:AddLine("Drag to move the bar.", 0.6, 0.6, 0.6); GameTooltip:Show()
    end)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)
    return b
end

-- Crafting bar: while you craft, what you're making, how many are done of how many you asked for
-- (Create All or the number box), and the time left: crafts still to go x the time each one takes.
-- Stopping (moving, an interrupt, out of mats, Cancel) ends the game's queue, so the bar just goes away.
function spend.CraftQueue(name, n)
    n = tonumber(n)
    if not n or n < 1 or n > 10000 then n = 1 end
    local was = spend.craftQ -- the last one just finished: its bar stays until this one's cast shows, so nothing jumps
    if not (was and was.st and was.done >= was.total and GetTime() - was.last <= 2) then was = nil end
    spend.craftQ = { name = name, total = math.floor(n), done = 0, last = GetTime(), st = was and was.st, en = was and was.en, len = was and was.name == name and was.len or nil }
    if db.craftTimer and db.flightBar and not (spend.craftBar and spend.craftBar:IsShown()) then spend.CraftBar():Show() end
end
function spend.CraftQueueDone(name)
    local q = spend.craftQ
    if not (q and name == q.name) then return end
    q.done, q.last = math.min(q.total, q.done + 1), GetTime() -- all made: the bar goes away 2 seconds later (CraftNow)
end
-- the craft being cast now: start and end (seconds), or nil
function spend.CraftCast(q)
    local name, _, _, st, en = (UnitCastingInfo or CastingInfo)("player")
    local S = issecretvalue
    if not name or (S and (S(name) or S(st) or S(en))) or name ~= q.name or not (st and en) then return nil end
    return st / 1000, en / 1000
end
function spend.CraftNow(anyView) -- anyView: the separate bar, which shows whatever the window shows
    local q = spend.craftQ
    if not (q and db.craftTimer and (anyView or IsLive())) then return nil end
    local st, en = spend.CraftCast(q)
    if st then
        q.last = GetTime()
        q.len = en - st
        if not q.first or q.done == 0 then q.first, q.doneAtFirst = st, q.done end -- the first craft seen (the bar can open mid-batch)
        if st ~= q.st then q.doneAtSt = q.done end -- crafts finished before this one began
        q.st, q.en = st, en
    elseif GetTime() - q.last > 2 then -- nothing cast for 2 seconds: the batch stopped (or never started: no mats)
        spend.craftQ = nil
        return nil
    end
    return q.st and q or nil -- shows once the craft's cast is seen, so a Create with no mats never flashes it
end
function spend.CraftText()
    local q = spend.craftQ
    local now, casting = GetTime(), q.st and q.en and q.en > GetTime() and q.st <= GetTime()
    -- each craft takes its cast time plus the short gap before the next one starts: measured once one is done
    local seen = (q.doneAtSt or q.done) - (q.doneAtFirst or 0) -- crafts between the first one seen and the current one
    local per = q.len and ((seen > 0 and q.st and q.first and q.st > q.first and (q.st - q.first) / seen) or (q.len + 0.3))
    local frac = casting and q.len and q.len > 0 and math.min(1, (now - q.st) / q.len) or 0
    local left = per and math.max(0, (q.total - q.done - (casting and 1 or 0)) * per + (casting and (q.en - now) or 0))
    local label = "|cffffd100Crafting|r  " .. q.name .. (q.total > 1 and ("  |cff999999" .. q.done .. "/" .. q.total .. "|r") or "")
    local value = left and string.format("|cffffe080%d:%02d|r", math.floor(left / 60), math.floor(left % 60)) or "|cff999999...|r"
    return label, value, math.min(1, (q.done + frac) / q.total)
end
function spend.CraftTip()
    local q = spend.craftQ
    if not q then return end
    TipTitle("Crafting: " .. q.name, (q.total > 1 and (q.done .. " of " .. q.total .. " made. ") or "")
        .. "The time left is the crafts still to go times how long each one takes. Moving, getting interrupted or running out of mats stops crafting, and the bar goes away.")
end
function spend.CraftRow()
    local fr = spend.flightRow
    if not (fr and spend.CraftNow() and spend.flightLaid) then return end
    local label, value, pct = spend.CraftText()
    fr.label:SetText(label)
    spend.SetApprox(fr.value, value, false)
    fr.fill:SetColorTexture(1.00, 0.82, 0.20, 0.35)
    fr.fill:SetWidth(math.max(1, (fr:GetWidth() or 200) * pct))
    fr.fill:Show()
end
function spend.CraftBar()
    local b = spend.craftBar
    if b then return b end
    b = CreateFrame("Frame", "SimpleSessionTrackerCraft", UIParent)
    spend.craftBar = b
    b:SetSize(220, 30)
    b:SetFrameStrata("MEDIUM")
    b:SetClampedToScreen(true)
    b:SetMovable(true)
    b:EnableMouse(true)
    b:RegisterForDrag("LeftButton")
    b:SetScript("OnDragStart", function(self) if not db.locked then self:StartMoving() end end)
    b:SetScript("OnDragStop", function(self) self:StopMovingOrSizing(); db.craftPos = SnapWindow(self) end)
    local p = db.craftPos
    if p then b:SetPoint(p[1], UIParent, p[2], p[3], p[4]) else b:SetPoint("TOP", UIParent, "TOP", 0, -220) end
    local bg = b:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints(); bg:SetColorTexture(0.05, 0.05, 0.06, 0.8)
    b.fill = b:CreateTexture(nil, "ARTWORK")
    b.fill:SetPoint("BOTTOMLEFT", 2, 2); b.fill:SetHeight(4)
    b.fill:SetColorTexture(1.00, 0.82, 0.20, 0.9)
    b.text = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    b.text:SetPoint("TOPLEFT", 6, -4); b.text:SetPoint("TOPRIGHT", -46, -4); b.text:SetJustifyH("LEFT"); b.text:SetWordWrap(false)
    b.time = b:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    b.time:SetPoint("TOPRIGHT", -6, -4)
    b:SetScript("OnShow", function(self) self.acc = nil end) -- shown again: drawn right away
    b:SetScript("OnUpdate", function(self, el)
        self.acc = (self.acc or 1) + el
        if self.acc < 0.1 then return end -- ten times a second is smooth enough (the first one right away)
        self.acc = 0
        local ok, err = pcall(function()
            local q = db.flightBar and spend.CraftNow(true)
            if not (db.flightBar and spend.craftQ) then self:Hide(); return end
            self:SetAlpha(q and 1 or 0) -- waiting for the first cast: kept, but not shown yet
            self:EnableMouse(q and true or false) -- and not catching clicks while unseen
            if not q then return end
            local label, value, pct = spend.CraftText()
            self.text:SetText(label)
            self.time:SetText(value)
            self.fill:SetWidth(math.max(1, (self:GetWidth() - 4) * pct))
        end)
        if not ok then self:Hide(); spend.Oops("crafting bar", err) end
    end)
    b:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOM"); spend.CraftTip()
        GameTooltip:AddLine("Drag to move the bar.", 0.6, 0.6, 0.6); GameTooltip:Show()
    end)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)
    return b
end

-- the bar under the Time row: a flight comes first, then the sleeping bag or campfire, then crafting, then AFK, then
-- a boat. A boat behind one of those (not a flight) has its own line under it (ShipLines)
function spend.SubTimerNow()
    return spend.FlightNow() or spend.CampNow() or spend.CraftNow() or spend.AfkNow() or spend.ShipNow()
end
function spend.SubTimerRow()
    if spend.FlightNow() then
        if spend.flightRow then spend.flightRow.fill:SetColorTexture(0.30, 0.65, 1.00, 0.35) end
        spend.FlightRow()
    elseif spend.CampNow() then
        spend.CampRow(); spend.ShipRow()
    elseif spend.CraftNow() then
        spend.CraftRow(); spend.ShipRow()
    elseif spend.AfkNow() then
        spend.AfkRow(); spend.ShipRow()
    else
        spend.ShipRow()
    end
end

-- AFK bar: shows the second you go AFK and counts up how long you've been away
function spend.AfkNow()
    local since = spend.afkSince
    if not (since and db.afkTimer and IsLive()) then return nil end
    return since, GetTime() - since
end
function spend.AfkRow()
    local fr = spend.flightRow
    local since, t = spend.AfkNow()
    if not (fr and since and spend.flightLaid) then return end
    local paused = db.session.paused and not db.session.manual
    fr.label:SetText("|cffffaa33AFK|r" .. (paused and "  |cff999999timer paused|r" or ""))
    local h, m, sec = math.floor(t / 3600), math.floor(t / 60) % 60, math.floor(t % 60)
    spend.SetApprox(fr.value, h > 0 and string.format("|cffffc066%d:%02d:%02d|r", h, m, sec) or string.format("|cffffc066%d:%02d|r", m, sec), false)
    fr.fill:SetColorTexture(1.00, 0.67, 0.20, 0.35)
    fr.fill:SetWidth(math.max(1, fr:GetWidth() or 200))
    fr.fill:Show()
end
function spend.AfkTipNow()
    local _, t = spend.AfkNow()
    if not t then return end
    TipTitle("AFK", "You've been away " .. Dur(t) .. ". " .. (db.session.paused and not db.session.manual
        and "The session timer is paused until you're back; lifetime totals keep counting."
        or "The time goes to the AFK line in the Time split."))
end

-- Eating & drinking timer: while the Food / Drink buff is on, a bar counts down the buff and shows your
-- health / mana (green once what you're restoring is full: you can get up). Standing up early just ends it.
function spend.SafeNum(v) -- hidden ("secret") or missing numbers count as unknown
    if v == nil or (issecretvalue and issecretvalue(v)) then return nil end
    return v
end
-- a food or drink spell you just cast, told apart by its description ("...while eating" / "...while drinking");
-- remembered per kind, so drinking after eating restarts only the drink timer
spend.mealCast = {}
function spend.MealCastSeen(spellID)
    local S = issecretvalue
    if spellID == nil or (S and S(spellID)) then return end
    local get = (C_Spell and C_Spell.GetSpellDescription) or GetSpellDescription
    local d = get and get(spellID)
    if type(d) ~= "string" or (S and S(d)) then return end
    d = d:lower()
    local now = GetTime()
    if d:find("while eating", 1, true) then spend.mealCast.eat = now end
    if d:find("while drinking", 1, true) then spend.mealCast.drink = now end
    if d:find("well fed", 1, true) then spend.mealCast.fed = now end -- buff food: says so in its description
end
function spend.MealCheck()
    spend.mealMemo = nil -- the meal may change below: work the lines out afresh
    -- in combat the bar is hidden (taking damage removes Food / Drink, and buffs aren't re-read in combat). The meal
    -- is kept, not cleared: flagged in combat while still eating (a pull in a dungeon), it comes back after the fight
    -- with its Well Fed watch intact; if the fight did end the meal, the buff read after combat clears it
    local S = issecretvalue
    local fight = UnitAffectingCombat("player")
    if (not (S and S(fight)) and fight) or (InCombatLockdown and InCombatLockdown()) then -- hidden checked first
        if spend.meal then spend.meal.fight = true end
        return
    end
    local b = aura.Get()
    if not b.food then
        spend.meal = nil
        return
    end
    local m, now = spend.meal, GetTime()
    if m then m.fight = nil end
    if not m then
        m = {}
        spend.meal = m
    end
    -- food and drink each keep their own start and end; a fresh buff of one kind (ate again) restarts only that one
    for _, k in ipairs({ "eat", "drink" }) do
        local on, dur, exp = b[k], b[k .. "Dur"], b[k .. "Exp"]
        local p = m[k .. "T"]
        if not on then
            m[k .. "T"] = nil
        elseif not p or (exp and p.exp and math.abs(exp - p.exp) > 1)
            or (not p.exp and (spend.mealCast[k] or 0) > p.start + 1) then -- no end time: a new cast of this kind (ate or drank again)
            -- ate or drank again (this kind is still on, or already ended earlier in this meal): the bar drops the old
            -- meal and spans only the buffs on now (from the earliest of them, so a drink still going keeps its start)
            if p or m["had" .. k] then m.fresh = true; m.hadeat, m.haddrink = nil, nil end
            m["had" .. k] = true
            p = { start = now }
            if dur and dur > 0 and exp and exp > now then p.start, p.len, p.exp = exp - dur, dur, exp end
            m[k .. "T"] = p
            -- a new food starts the Well Fed watch over (the first food's Well Fed must not count for this one)
            if k == "eat" then m.fed0, m.hadFed, m.fedAt = nil, nil, nil end
        elseif not p.exp and dur and dur > 0 and exp and exp > now then
            p.start, p.len, p.exp = exp - dur, dur, exp -- the end time was hidden at first and shows now: count down
        end
    end
    m.eat, m.drink = b.eat, b.drink
    -- Well Fed landing or refreshed during this meal (its end time moves later, or it appears)
    if m.fed0 == nil then m.fed0, m.hadFed = b.fedExp or 0, b.fed or false end
    if not m.fedAt and ((b.fedExp and b.fedExp > m.fed0 + 5) or (b.fed and not m.hadFed)) then m.fedAt = now end
    if not (m.eatT or m.drinkT) then spend.meal = nil; return end
    -- one bar for the whole meal: from the earliest start to the latest end
    local s, e = nil, nil
    for _, p in ipairs({ m.eatT or false, m.drinkT or false }) do
        if p then
            if not s or p.start < s then s = p.start end
            if p.exp and (not e or p.exp > e) then e = p.exp end
        end
    end
    -- the bar never shrinks back: when the food ends and the drink goes on, it keeps the whole meal's span
    if not m.fresh and m.start and m.start < s then s = m.start end
    if not m.fresh and m.len and m.start and (not e or m.start + m.len > e) then e = m.start + m.len end
    m.fresh = nil
    m.start = s
    m.len = e and e > s and (e - s) or nil
    -- the separate bar follows you whatever the main window shows (Today, Week, Lifetime) or if it's hidden
    if db.foodTimer and db.flightBar and not spend.mealBarBroken and not (spend.mealBar and spend.mealBar:IsShown()) then spend.MealBar():Show() end
end
-- a timer setting switched on in the middle of a flight, sleep, campfire or meal: show its separate bar now,
-- not only from the next one
function spend.BarsNow()
    if not (db and db.flightBar) then return end -- separate bars don't depend on what the main window shows
    local f = spend.flight.cur
    if f and not f.unknown and db.flightTimer and not (spend.flightBar and spend.flightBar:IsShown()) then
        local b = spend.FlightBar()
        b.text:SetText((f.len and "" or "|cff999999(timing)|r ") .. (f.to or ""))
        b:Show()
    end
    if spend.CampCur() and not (spend.campBar and spend.campBar:IsShown()) then spend.CampBar():Show() end
    if spend.meal and db.foodTimer and not spend.mealBarBroken and not (spend.mealBar and spend.mealBar:IsShown()) then spend.MealBar():Show() end
    if spend.craftQ and db.craftTimer and not (spend.craftBar and spend.craftBar:IsShown()) then spend.CraftBar():Show() end
end
-- health and mana as 0-1 (nil if unknown or not a mana user)
function spend.MealPools()
    local SafeNum = spend.SafeNum
    local hp, hpMax = SafeNum(UnitHealth("player")), SafeNum(UnitHealthMax("player"))
    local mp, mpMax = SafeNum(UnitPower("player", 0)), SafeNum(UnitPowerMax("player", 0))
    -- third value: true only when the game shows you have no mana at all (hidden mana is not "no mana")
    return (hp and hpMax and hpMax > 0) and hp / hpMax or nil, (mp and mpMax and mpMax > 0) and mp / mpMax or nil, mpMax == 0
end
spend.WELL_FED_WAIT = 11 -- buff food gives Well Fed after 10 seconds of eating (plus a second to be safe)
-- the bars to show right now: { label, value, pct, r, g, b, tip }
-- worked out once per frame and shared (the main window asks more than once per redraw); none = one shared empty list
spend.noLines = {}
function spend.MealLines(anyView) -- anyView: for the separate bar, which shows whatever the window is on
    if not spend.meal then return spend.noLines end
    local now, c = GetTime(), spend.mealMemo
    if c and c.at == now and c.any == (anyView or false) and c.on == db.foodTimer and c.view == db.view then return c.lines end
    local lines = spend.MealLinesCalc(anyView)
    spend.mealMemo = { at = now, any = anyView or false, on = db.foodTimer, view = db.view, lines = lines }
    return lines
end
function spend.MealLinesCalc(anyView)
    local m = spend.meal
    if not (m and m.start and not m.fight and db.foodTimer and (anyView or IsLive())) then return spend.noLines end
    local now = GetTime()
    local t = now - m.start
    local hp, mp, noMana = spend.MealPools()
    local lines = {}
    local what = (m.eat and m.drink) and "Eating & drinking" or m.drink and "Drinking" or "Eating"
    -- green = you can get up, nothing more to gain:
    --  * eating: full health and long enough for any Well Fed to land; where the game hides your health
    --    (it often does), Well Fed landing or refreshing during this meal
    --  * drinking: full mana (a character without mana, or hidden mana, is never told "full" from drinking)
    local fedLanded = m.fedAt ~= nil
    local eatOk, drinkOk = true, true
    if m.eat then
        if hp then eatOk = hp >= 0.999 and (not m.eatT or now - m.eatT.start >= spend.WELL_FED_WAIT)
        else
            -- health hidden: Well Fed landing, or buff food (known from its cast) eaten past the Well Fed wait
            -- (even where the Well Fed end time is hidden too). Plain food can't be judged: it just counts down
            local castFed = (spend.mealCast.fed or 0) >= (m.eatT and m.eatT.start or now) - 2
            eatOk = fedLanded or (castFed and m.eatT ~= nil and now - m.eatT.start >= spend.WELL_FED_WAIT)
        end
    end
    -- drinking only counts as done at full mana; skipped only for characters with no mana at all
    if m.drink then drinkOk = (mp ~= nil and mp >= 0.999) or (m.eat and noMana) or false end
    local full = eatOk and drinkOk and (m.eat or m.drink) and true or false
    local fullText = (m.eat and not hp and fedLanded) and "Well Fed" or "full"
    local pools = {}
    if m.eat and hp then pools[#pools + 1] = string.format("HP %d%%", math.floor(hp * 100)) end
    if m.drink and mp then pools[#pools + 1] = string.format("MP %d%%", math.floor(mp * 100)) end
    local poolText = #pools > 0 and ("  |cff999999" .. table.concat(pools, "  ") .. "|r") or ""
    local value, pct
    if m.len then
        local left = math.max(0, m.len - t)
        value, pct = string.format("%d:%02d", math.floor(left / 60), math.floor(left % 60)), math.min(1, t / m.len)
    else
        value, pct = string.format("%d:%02d", math.floor(t / 60), math.floor(t % 60)), (m.drink and mp) or hp or 0
    end
    if full then
        lines[1] = { label = "|cff66ff66" .. what .. ": " .. fullText .. "|r  |cff999999you can get up|r", value = "|cff66ff66done|r", pct = 1, r = 0.45, g = 0.85, b = 0.45 }
    else
        lines[1] = { label = "|cffffe0a0" .. what .. "|r" .. poolText, value = "|cffffe0a0" .. value .. "|r", pct = pct, r = 0.95, g = 0.80, b = 0.40 }
    end
    return lines
end
function spend.MealTip()
    TipTitle("Eating & drinking", "Counts down the Food / Drink buff and shows your health and mana. Turns green when there's nothing more to gain: full, and long enough for any Well Fed buff to land (or, where the game hides your health, once Well Fed lands or refreshes). Standing up just ends the bar.")
end
-- rows under the Time row (and the flight / sleeping bag bar) in the main window
spend.mealRows, spend.mealLaid = {}, 0
function spend.MealRowFrame(i)
    local fr = spend.mealRows[i]
    if fr then return fr end
    fr = CreateFrame("Frame", nil, frame)
    fr:SetHeight(SUB_H)
    local bg = fr:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints(); bg:SetColorTexture(0.95, 0.80, 0.40, 0.08)
    fr.fill = fr:CreateTexture(nil, "ARTWORK")
    fr.fill:SetPoint("TOPLEFT"); fr.fill:SetPoint("BOTTOMLEFT")
    fr.value = fr:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    fr.value:SetPoint("RIGHT", -6, 0); fr.value:SetJustifyH("RIGHT")
    fr.label = fr:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    fr.label:SetPoint("LEFT", 4, 0); fr.label:SetPoint("RIGHT", fr.value, "LEFT", -6, 0)
    fr.label:SetJustifyH("LEFT"); fr.label:SetWordWrap(false)
    Draggable(fr, frame)
    fr:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT"); spend.MealTip(); GameTooltip:Show()
    end)
    fr:SetScript("OnLeave", function() GameTooltip:Hide() end)
    spend.mealRows[i] = fr
    return fr
end
function spend.MealPaint(fr, ln, alpha, width)
    fr.label:SetText(ln.label)
    fr.value:SetText(ln.value)
    fr.fill:SetColorTexture(ln.r, ln.g, ln.b, alpha)
    fr.fill:SetWidth(math.max(1, width * math.max(0, math.min(1, ln.pct or 0))))
    fr.fill:Show()
end
function spend.MealRows()
    local lines = spend.MealLines()
    for i = 1, spend.mealLaid do
        local fr, ln = spend.mealRows[i], lines[i]
        local w = fr and fr:GetWidth() or 0
        if fr and ln then spend.MealPaint(fr, ln, 0.35, w > 0 and w or 200) end -- 0 before its first layout
    end
end
-- the separate, draggable bar ("Also show independently (movable)"): one line per meal bar
function spend.MealBar()
    local b = spend.mealBar
    if b then return b end
    b = CreateFrame("Frame", "SimpleSessionTrackerMeal", UIParent)
    spend.mealBar = b
    b:SetSize(220, 30)
    b:SetFrameStrata("MEDIUM")
    b:SetClampedToScreen(true)
    b:SetMovable(true)
    b:EnableMouse(true)
    b:RegisterForDrag("LeftButton")
    b:SetScript("OnDragStart", function(self) if not db.locked then self:StartMoving() end end)
    b:SetScript("OnDragStop", function(self) self:StopMovingOrSizing(); db.mealPos = SnapWindow(self) end)
    local p = db.mealPos
    if p then b:SetPoint(p[1], UIParent, p[2], p[3], p[4]) else b:SetPoint("TOP", UIParent, "TOP", 0, -220) end
    local bg = b:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints(); bg:SetColorTexture(0.05, 0.05, 0.06, 0.8)
    b.lines = {}
    for i = 1, 2 do
        local l = CreateFrame("Frame", nil, b)
        l:SetPoint("TOPLEFT", 2, -2 - (i - 1) * 28); l:SetPoint("TOPRIGHT", -2, -2 - (i - 1) * 28); l:SetHeight(26)
        l.fill = l:CreateTexture(nil, "ARTWORK")
        l.fill:SetPoint("BOTTOMLEFT", 0, 0); l.fill:SetHeight(4)
        l.label = l:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        l.label:SetPoint("TOPLEFT", 4, -2); l.label:SetPoint("TOPRIGHT", -44, -2); l.label:SetJustifyH("LEFT"); l.label:SetWordWrap(false)
        l.value = l:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        l.value:SetPoint("TOPRIGHT", -4, -2)
        l:EnableMouse(false)
        b.lines[i] = l
    end
    local function Paint(self)
        local lines = spend.MealLines(true)
        if #lines == 0 or not db.flightBar then self:Hide(); return end
        for i, l in ipairs(self.lines) do
            local ln = lines[i]
            if ln then spend.MealPaint(l, ln, 0.9, (self:GetWidth() or 220) - 4); l:Show() else l:Hide() end
        end
        self:SetHeight(4 + #lines * 28)
    end
    b:SetScript("OnUpdate", function(self, el)
        self.acc = (self.acc or 0) + el
        if self.acc < 0.2 then return end
        self.acc = 0
        local ok, err = pcall(Paint, self)
        if not ok then self:Hide(); spend.mealBarBroken = true; spend.Oops("eating bar", err) end -- stays hidden until /reload, so a bad redraw never retries
    end)
    -- painted the moment it appears, so it never flashes empty first
    b:SetScript("OnShow", function(self)
        self.acc = 0
        local ok, err = pcall(Paint, self)
        if not ok then spend.Oops("eating bar", err) end
    end)
    b:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOM"); spend.MealTip()
        GameTooltip:AddLine("Drag to move the bar.", 0.6, 0.6, 0.6); GameTooltip:Show()
    end)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)
    b:Hide() -- new frames start shown; hidden here so the caller's Show() paints it at once (OnShow)
    return b
end

-- time played on the current level (all play, pauses included): counted here, made exact by /played
function spend.LevelTick()
    local day = Today()
    if spend.today and spend.today ~= day then spend.FightPart(spend.today, true) end -- midnight in a fight
    spend.today = day
    local now = GetTime()
    local dt = now - (spend.lvlLast or now)
    spend.lvlLast = now
    local lvl = UnitLevel("player")
    local lt = db.lvlTime
    if not spend.Seen(lvl) then lvl = lt and lt.level end -- hidden: the level it was
    if not lvl then return end
    if not lt or lt.level ~= lvl then
        spend.lvlDone = lt -- for the finished level's entry (spend.LevelEnd)
        -- seen the level-up happen (not a first look after logging in): the count starts exactly at 0
        db.lvlTime = { level = lvl, t = 0, exact = dt > 0 and lt and lt.level == lvl - 1 or false }
        return
    end
    if dt > 0 and dt < 10 then lt.t = lt.t + dt end
end

local function AddTime(seg, dt)
    seg.elapsed = seg.elapsed + dt
    if activity ~= "combat" then -- combat time comes from the combat events
        seg.tm = seg.tm or {}
        seg.tm[activity] = (seg.tm[activity] or 0) + dt
    end
end
ev:SetScript("OnUpdate", function(_, dt)
    if not db then return end
    local ses = db.session
    if ses and not ses.paused then
        AddTime(ses, dt)
        local run = db.run
        if run and not run.outsideSince and not run.waiting then AddTime(run, dt) end
        local visit = db.zoneNow and db.zoneOpen[db.zoneNow]
        if visit and not visit.waiting then AddTime(visit, dt) end
        if db.levelNow then AddTime(db.levelNow, dt) end
        AddTime(Today(), dt)
    end
    -- lifetime totals never pause: pausing stops only the session (and today / the run with it)
    for _, seg in ipairs(spend.lifeList) do AddTime(seg, dt) end
    if ses and ses.paused then spend.fightOff = (spend.fightOff or 0) + dt end -- the part of a fight the timer was paused
    if ses and spend.isAfk then spend.AddAfk(ses, dt) end
    acc = acc + dt
    if acc >= 1 then
        if db and spend.seenReady and time() - (db.lastSeen or 0) >= 60 then db.lastSeen = time() end -- last time we were playing (crash-safe)
        -- the second just gone goes to its profession under the same activity the Time row counted it as,
        -- so the Professions lines add up to the Professions total
        local sec = acc
        acc = 0 -- reset first, and wrapped: an error in CraftTick must not stop the once-a-second work
        local ok, err = pcall(spend.CraftTick, sec, activity)
        if not ok then spend.Oops("professions time", err) end
        ok, err = pcall(spend.AfkCheck) -- first, so the AFK line starts the second you go AFK
        if not ok then spend.Oops("AFK", err) end
        ok, err = pcall(Activity)
        if ok then activity = err else spend.Oops("time", err) end
        -- AFK gets its own line under Time (dead, flying and combat still win)
        if spend.isAfk and activity ~= "dead" and activity ~= "flight" and activity ~= "combat" then activity = "afk" end
        ok, err = pcall(spend.CraftAct, activity)
        if ok then activity = err else spend.Oops("professions time", err) end -- on an error: the plain activity
        local run = db.run
        if run and run.outsideSince and time() - run.outsideSince > RUN_GRACE then
            ok, err = pcall(FinishRun)
            if not ok then spend.Oops("run", err) end
        elseif run and run.outsideSince and run.finalOut and time() - run.outsideSince > FINAL_OUT then
            ok, err = pcall(spend.EndCleared, run) -- out after the final boss and not back: the run is done
            if not ok then spend.Oops("run", err) end
        end
        if ses and not ses.paused then pcall(spend.Sample, ses) end -- one timeline point a minute for the session graph
        -- each job on its own: an error in one must not stop the others (or the window) every second
        for _, job in ipairs(spend.TICK) do
            ok, err = pcall(spend[job], job == "ZoneTick" and sec or nil)
            if not ok then spend.Oops(job, err) end
        end
        syncAcc = syncAcc + 1
        if bgKB and syncAcc % 15 == 0 and RequestBattlefieldScoreData then RequestBattlefieldScoreData() end
        if syncAcc >= 60 then
            syncAcc = 0
            ok, err = pcall(SyncAccount, false)
            if not ok then spend.Oops("account sync", err) end
            for _, seg in ipairs(spend.lifeList) do pcall(spend.LifePrune, seg) end
        end
        Render()
    end
end)

local questItemsOpen, questItemsUntil = false, 0
local function QuestItemWindow()
    return questItemsOpen or GetTime() < questItemsUntil
end

local function OnLoot(msg)
    local link, count = spend.Match(msg, LOOT_MULTI)
    if not link then link = msg:match(LOOT_ONE); count = 1 end
    local quest = false
    if not link and QuestItemWindow() then
        link, count = spend.Match(msg, PUSH_MULTI)
        if not link then link = msg:match(PUSH_ONE); count = 1 end
        quest = link ~= nil
    end
    if not link or not link:find("|Hitem:") then return end
    count = tonumber(count) or 1
    local itemName, _, quality, _, _, _, _, _, _, _, price = GetInfo(link)
    if not spend.Seen(itemName) then itemName = nil end
    if not spend.Seen(quality) then quality = nil end
    local value = (spend.Seen(price) and price or 0) * count
    local src, prof
    if quest then src = SRC_QUEST else src, prof = CurrentLootSource() end
    itemName = itemName or link:match("%[(.-)%]") or link
    -- every item is also valued at its auction price when TSM, Forever Profiteer or Auctionator knows it (else vendor price),
    -- for the Loot (auction) row and gathering; quest rewards keep their vendor value
    local p, _, isAH = spend.ItemValue(link)
    local aval = quest and value or p * count
    local gval, gah = 0, false
    if prof then gval, gah = p * count, isAH end
    -- drop rates only take a mob's loot when its kills are being counted: ones that give no XP (gray mobs, max level)
    -- only are when their killing blow was seen (MobKills), else their loot would pile up on the older kills
    -- (5 minutes: a body doesn't lie there longer)
    local rated = not quest and (prof or GetTime() - (spend.mobXP[src] or -300) < 300)
    if not (quest or rated) then -- without XP a kill is counted seconds after it, often after its loot (MobKills adds this then)
        local w = spend.unrated
        w[#w + 1] = { src = src, item = itemName, n = count, at = GetTime(), no = spend.lootNo }
        if #w > 50 then table.remove(w, 1) end
    end
    local function Count(t)
        t.items = t.items + count
        -- saved before auction values: start from the vendor value so far
        t.lootAH = (t.lootAH or t.loot) + aval
        t.itemAV = t.itemAV or {}
        if t.itemAV[itemName] == nil then t.itemAV[itemName] = t.itemV[itemName] or 0 end
        AddTo(t.itemAV, itemName, aval)
        t.loot = t.loot + value
        if quality then
            AddTo(t.q, quality, value)
            AddTo(t.qn, quality, count)
        end
        AddTo(t.src.loot, src, value)
        t.srcItems = t.srcItems or {}
        if rated then -- per source, for drop rates
            local si = t.srcItems[src]
            if not si then si = {}; t.srcItems[src] = si end
            AddTo(si, itemName, count)
        end
        AddTo(t.itemV, itemName, value)
        AddTo(t.itemN, itemName, count)
        if quest then AddTo(t.qItemV, itemName, value); AddTo(t.qItemN, itemName, count) end
        if src == spend.PICK then -- pickpocketed items: vendor value, count, auction value (only saved once you've picked one)
            t.pItemV, t.pItemN, t.pItemAV = t.pItemV or {}, t.pItemN or {}, t.pItemAV or {}
            AddTo(t.pItemV, itemName, value); AddTo(t.pItemN, itemName, count); AddTo(t.pItemAV, itemName, aval)
            t.pickN, t.pickAV = (t.pickN or 0) + count, (t.pickAV or 0) + aval
        end
        if quality then t.itemQ[itemName] = quality end
        if prof then
            local g = t.gather[prof]
            if not g then g = { n = 0, v = 0, items = {} }; t.gather[prof] = g end
            if g.av == nil then g.av = g.v end -- saved before auction values: start from its vendor value
            g.n = g.n + count
            g.v = g.v + value
            g.av = g.av + gval
            if gah then g.ah = true end
            AddTo(g.items, itemName, count)
        end
        if value > 0 then
            table.insert(t.best, { link = link, v = value })
            table.sort(t.best, function(a, b) return a.v > b.v end)
            while #t.best > 3 do table.remove(t.best) end
        end
    end
    Each(Count)
    if not quest then spend.TailLoot(src, Count) end
    local ok, err = pcall(spend.FarmGoalCheck, itemName) -- quest items too: they count in the goal's progress
    if not ok then spend.Oops("farm goal", err) end
end

-- diagnostics: when the game blocks something and blames this addon, keep a note of what and when
local recentEvents = { t = {} }
------------------------------------------------------------------------
-- PvP: honorable kills, honor, scoreboard killing blows, battleground results.
-- WoW Forever runs a newer client: the combat log is closed to addons and the honor chat line can't be trusted,
-- so kills come from the game's own HK counter and honor from the Honor currency. Older clients keep the
-- Classic chat lines as a fallback.
------------------------------------------------------------------------
spend.pvp = { hk = nil, hkOk = false, honor = nil, honorOk = false, HONOR_CURRENCY = 1792,
    kb = nil, kbOk = false, KB_STAT = 1487, kbPend = 0, hkRecent = 0 }

-- a game value addons may not read (hidden "secret" values on newer clients) counts as unknown
function spend.Num(v)
    if v == nil or (issecretvalue and issecretvalue(v)) then return nil end
    return tonumber(v)
end

function spend.LifetimeHK()
    if type(GetPVPLifetimeStats) ~= "function" then return nil end
    local ok, v = pcall(GetPVPLifetimeStats)
    v = ok and spend.Num(v) or nil
    if not v or v < 0 or v ~= v or v == math.huge then return nil end
    return math.floor(v)
end

-- your lifetime killing blows on players: the "Total Killing Blows" statistic (counts kills with no honor too)
function spend.TotalKB()
    if type(GetAchievementCriteriaInfo) ~= "function" then return nil end
    local ok, _, _, _, q = pcall(GetAchievementCriteriaInfo, spend.pvp.KB_STAT, 1)
    q = ok and spend.Num(q) or nil
    if not q or q < 0 or q ~= q or q == math.huge then return nil end
    return math.floor(q)
end

function spend.TodayHK()
    if type(GetPVPSessionStats) ~= "function" then return nil end
    local ok, v = pcall(GetPVPSessionStats)
    return ok and spend.Num(v) or nil
end

function spend.HonorAmount()
    local cc = C_CurrencyInfo
    if not (cc and type(cc.GetCurrencyInfo) == "function") then return nil end
    local ok, info = pcall(cc.GetCurrencyInfo, spend.pvp.HONOR_CURRENCY)
    if not ok or type(info) ~= "table" then return nil end
    return spend.Num(info.quantity)
end

-- once: the first test build counted mob killing blows as kills with no honor. Those move back to kills.
function spend.PvPFix1()
    if not db or db.pvpFix1 then return end
    db.pvpFix1 = true
    local function Fix(t)
        if type(t) ~= "table" or (tonumber(t.nhk) or 0) <= 0 then return end
        local n = t.nhk
        t.kb = math.max(0, (t.kb or 0) - n)
        t.kills = (t.kills or 0) + n
        t.nhk = 0
    end
    -- the account's total holds every character's: only this character's part of it moves
    local acct = SimpleSessionTrackerAccountDB
    local al, mine = acct and acct.life, db.life and tonumber(db.life.nhk) or 0
    if type(al) == "table" and mine > 0 then
        local n = math.min(mine, tonumber(al.nhk) or 0)
        al.nhk, al.kb, al.kills = (al.nhk or 0) - n, math.max(0, (al.kb or 0) - n), (al.kills or 0) + n
    end
    Fix(db.session); Fix(db.run); Fix(db.life)
    for _, list in ipairs({ db.days or {}, db.sessions or {}, db.history or {} }) do for _, t in pairs(list) do Fix(t) end end
end
-- read the starting counts once (login or reload): nothing before this point is counted. Later loading
-- screens keep them, so honor that lands while you zone out of a battleground still counts.
function spend.PvPBaseline()
    pcall(spend.PvPFix1)
    local p = spend.pvp
    local hk = spend.LifetimeHK()
    if hk and (p.hk == nil or p.hkFresh) then p.hkOk = true; p.hk = hk; p.hkFresh = (hk == 0) or nil end
    local kb = spend.TotalKB()
    if kb and (p.kb == nil or p.kb == 0) then p.kbOk = true; p.kb = kb end
    local h = spend.HonorAmount()
    if h and (p.honor == nil or p.honorFresh) then p.honorOk = true; p.honor = h; p.honorFresh = (h == 0) or nil end
end

function spend.PvPKills()
    local p = spend.pvp
    local now = spend.LifetimeHK()
    if not now then return end
    p.hkOk = true
    local before = p.hk
    p.hk = now
    if not before or now <= before then return end
    local d = now - before
    -- right after login the counter can read 0 before the real total arrives: a big first jump is
    -- old kills catching up, not new ones (never more than today's kills, plus a little slack)
    if p.hkFresh then
        p.hkFresh = nil
        local today = spend.TodayHK()
        if d > (today and today + 10 or 1) then return end
    elseif d > 50 then
        return
    end
    Each(function(t) t.hk = t.hk + d end)
    p.hkRecent = p.hkRecent + d; p.hkAt = GetTime()
    spend.PvPTick()
end

-- a hostile player in your target: killing blows around now are on players
function spend.FoeTargeted()
    local ok, yes = pcall(function()
        return UnitExists("target") and UnitIsPlayer("target") and UnitCanAttack("player", "target")
    end)
    return ok and yes == true
end
function spend.InPvPZone()
    local ok, inside, kind = pcall(IsInInstance)
    return ok and inside and (kind == "pvp" or kind == "arena") or false
end
-- every second: the game's killing blow total is read. That statistic also counts the killing blows on mobs,
-- so a few seconds later each new one is sorted: on a player (in a battleground or arena, with an honorable
-- kill, or with a hostile player targeted in the last 20 s) it's a killing blow, and the ones no honorable
-- kill came with gave no honor; otherwise it was a mob (spend.MobKills)
function spend.PvPTick()
    local p = spend.pvp
    local t0 = GetTime()
    if spend.FoeTargeted() then p.foeAt = t0 end
    local now = spend.TotalKB()
    if now then
        p.kbOk = true
        local before = p.kb
        p.kb = now
        if before and before > 0 and now > before and now - before <= 20 then
            p.kbPend = p.kbPend + (now - before); p.kbAt = p.kbAt or t0
        end
    elseif (p.xpk or 0) > 0 then
        p.xpkAt = t0 -- hidden now: kills counted from the XP line wait for it, or they'd count again once it shows
    end
    if p.kbPend > 0 and t0 - p.kbAt >= 4 then
        local d = p.kbPend
        p.kbPend, p.kbAt = 0, nil
        if spend.InPvPZone() or p.hkRecent > 0 or (p.foeAt and t0 - p.foeAt < 20) then
            local n = math.max(0, d - p.hkRecent)
            p.hkRecent = math.max(0, p.hkRecent - d)
            Each(function(t) t.kb = t.kb + d; if n > 0 then t.nhk = (t.nhk or 0) + n end end)
        else
            spend.MobKills(d)
        end
    elseif p.kbPend == 0 and p.hkRecent > 0 and t0 - (p.hkAt or 0) > 8 then
        p.hkRecent = 0 -- honorable kills from your group's blows: nothing of yours to pair them with
    end
end

-- mobs you landed the killing blow on. Kills that gave XP are already counted from the XP line
-- (spend.pvp.xpk, the last 10 s); the rest (max level, gray mobs) count here, named by your dead target.
function spend.MobKills(d)
    local p = spend.pvp
    if p.xpkAt and GetTime() - p.xpkAt > 10 then p.xpk = 0 end
    local had = math.min(d, p.xpk or 0)
    p.xpk = (p.xpk or 0) - had
    local extra = d - had
    if extra <= 0 then return end
    local name
    pcall(function()
        if UnitExists("target") and UnitIsDead("target") and not UnitIsPlayer("target") then
            local n = UnitName("target")
            if type(n) == "string" and not (issecretvalue and issecretvalue(n)) and n ~= "" then name = n end
        end
    end)
    local loot = {}
    if name then
        spend.mobXP[name] = GetTime()
        local left, no = extra, nil
        for i = #spend.unrated, 1, -1 do -- newest first, one body per kill
            local w = spend.unrated[i]
            if GetTime() - w.at >= 10 then break end
            if w.src == name then
                if w.no ~= no then left, no = left - 1, w.no end
                if left < 0 then break end
                loot[#loot + 1] = table.remove(spend.unrated, i)
            end
        end
    end
    local function Count(t)
        t.kills = t.kills + extra
        if name then t.src.kills[name] = (t.src.kills[name] or 0) + extra end
        for _, w in ipairs(loot) do -- taken before this kill was counted
            t.srcItems = t.srcItems or {}
            t.srcItems[name] = t.srcItems[name] or {}
            AddTo(t.srcItems[name], w.item, w.n)
        end
    end
    Each(Count)
    spend.TailKill(name, Count, 8) -- (the killing blow total is read some seconds later)
end

function spend.HonorCurrency()
    local p = spend.pvp
    local now = spend.HonorAmount()
    if not now then return end
    p.honorOk = true
    local before = p.honor
    p.honor = now
    if before and now > before then
        local d = now - before
        -- a 0 read at login can be the currency not loaded yet: a big first jump is your old honor arriving
        if p.honorFresh then p.honorFresh = nil; if d > 300 then return end end
        Each(function(t) t.honor = t.honor + d end)
    end
end

-- the honor chat lines: only used when the client has no HK counter or Honor currency to read
function spend.HonorChat(msg)
    if type(msg) ~= "string" or (issecretvalue and issecretvalue(msg)) then return end
    local p = spend.pvp
    if p.honorOk and p.hkOk then return end
    local award = tonumber(msg:match(HONOR_AWARD_P))
    if award then
        if not p.honorOk then Each(function(t) t.honor = t.honor + award end) end
        return
    end
    local pts
    if HONOR_KILL_P then pts = select(3, msg:match(HONOR_KILL_P)) end
    if not pts and HONOR_KILL_NR_P then pts = select(2, msg:match(HONOR_KILL_NR_P)) end
    pts = tonumber(pts) or tonumber(msg:match("(%d+)%D*$")) or 0
    Each(function(t)
        if not p.hkOk then t.hk = t.hk + 1 end
        if not p.honorOk then t.honor = t.honor + pts end
    end)
end

-- your killing blows on the battleground scoreboard, or nil if you aren't on it
function spend.MyKillingBlows()
    if type(GetNumBattlefieldScores) ~= "function" then return nil end
    local okN, n = pcall(GetNumBattlefieldScores)
    n = okN and spend.Num(n) or 0
    local me = UnitName("player")
    local myGuid = UnitGUID and UnitGUID("player")
    local pvpApi = C_PvP
    for i = 1, n do
        local name, kb
        if pvpApi and type(pvpApi.GetScoreInfo) == "function" then
            local ok, info = pcall(pvpApi.GetScoreInfo, i)
            if ok and type(info) == "table" then
                local guid = info.guid
                if guid and myGuid and not (issecretvalue and (issecretvalue(guid) or issecretvalue(myGuid))) and guid == myGuid then
                    name = me
                else
                    name = info.name
                end
                kb = info.killingBlows
            end
        end
        if name == nil and type(GetBattlefieldScore) == "function" then
            local ok, n1, k1 = pcall(GetBattlefieldScore, i)
            if ok then name, kb = n1, k1 end
        end
        if type(name) == "string" and not (issecretvalue and issecretvalue(name))
            and (name == me or name:match("^([^-]+)") == me) then
            return spend.Num(kb) or 0
        end
    end
    return nil
end

-- a finished battleground: record the win or loss once, also when it isn't recorded as a run (db.bgDone)
function spend.BGResult(winnerArg)
    local run = db.run and db.run.pvp and db.run
    if db.bgDone or (run and run.result) or not spend.InPvPZone() then return end
    local winner = spend.Num(winnerArg)
    if winner == nil and type(GetBattlefieldWinner) == "function" then
        local ok, w = pcall(GetBattlefieldWinner); winner = ok and spend.Num(w) or nil
    end
    local known, over = pcall(function() return C_PvP.IsMatchComplete() end)
    -- (no result while the match is still on: what the game answers then isn't known)
    if winner == nil and C_PvP and type(C_PvP.GetActiveMatchWinner) == "function" and not (known and spend.Seen(over) and not over) then
        local ok, w = pcall(C_PvP.GetActiveMatchWinner); winner = ok and spend.Num(w) or nil
    end
    if winner == nil or winner > 1 then return end -- unknown or a draw
    local mine = UnitFactionGroup("player") == "Alliance" and 1 or 0
    local won = winner == mine
    db.bgDone = true
    if run then run.result = won and "Win" or "Loss" end
    local function Count(t) if won then t.wins = t.wins + 1 else t.losses = t.losses + 1 end end
    Each(Count) -- (a dungeon run is paused while you're in here)
end

ev:SetScript("OnEvent", function(_, event, ...)
    -- the game can hide event details (chat lines, units) as "secret" values the addon may not read: skip those events
    if issecretvalue then
        for i = 1, select("#", ...) do
            if issecretvalue((select(i, ...))) then return end
        end
    end
    if event == "UNIT_AURA" then
        -- fires a lot (often in combat): only note that your buffs changed, they're read later
        if ... == "player" then spend.aura.dirty = true end
        return
    end
    if event == "PLAYER_REGEN_ENABLED" or event == "PLAYER_ENTERING_WORLD" then spend.aura.dirty = true end
    if event ~= "UPDATE_BATTLEFIELD_SCORE" then
        -- only read when an action is blocked: keep it cheap (the time is formatted then, not on every event)
        table.insert(recentEvents, 1, event); table.insert(recentEvents.t, 1, time())
        recentEvents.t[13] = nil
        recentEvents[13] = nil
    end
    if event == "ADDON_ACTION_BLOCKED" or event == "ADDON_ACTION_FORBIDDEN" then
        local who, what = ...
        if db and who == "SimpleSessionTracker" then
            db.blocked = db.blocked or {}
            local open = {}
            if frame and frame:IsShown() then open[#open + 1] = "main" end
            if options and options:IsShown() then open[#open + 1] = "settings" end
            if menu and menu:IsShown() then open[#open + 1] = "runs menu" end
            if srcFrame and srcFrame:IsShown() then open[#open + 1] = "sources" end
            if graphFrame and graphFrame:IsShown() then open[#open + 1] = "graph" end
            table.insert(db.blocked, 1, {
                when = date("%Y-%m-%d %H:%M:%S"), event = event, func = tostring(what),
                combat = InCombatLockdown() and true or false, open = table.concat(open, ", "),
                recent = (function()
                    local r = {}
                    for i, e in ipairs(recentEvents) do r[i] = date("%H:%M:%S", recentEvents.t[i] or time()) .. " " .. e end
                    return r
                end)(), stack = debugstack and debugstack(2, 12, 0) or nil,
            })
            for i = #db.blocked, 11, -1 do db.blocked[i] = nil end
        end
        return
    end
    if event == "PLAYER_LOGIN" then
        SimpleSessionTrackerDB = SimpleSessionTrackerDB or {}
        db = SimpleSessionTrackerDB
        -- the campfire bar used to share the sleeping bag setting: keep it off for anyone who had that off
        if db.fireTimer == nil and db.campTimer == false then db.fireTimer = false end
        -- the XP goal starts at the suggested pace; anyone who already typed their own XP goal keeps it
        if db.goals and db.goals.xpAuto == nil and (db.goals.xp or 0) > 0 then db.goals.xpAuto = false end
        ApplyDefaults(db, DEFAULTS)
        pcall(spend.Cleanup)
        if (db.defaultsVersion or 0) < 4 then -- Coin / Loot / Total became one Loot value row
            if db.rows and (db.rows.coin or db.rows.loot or db.rows.total) then db.rows.value = true end
            if db.rows then db.rows.coin, db.rows.loot, db.rows.total = nil, nil, nil end
            if db.expanded == "coin" or db.expanded == "loot" or db.expanded == "total" then db.expanded = "value" end
        end
        if (db.defaultsVersion or 0) < 3 then -- new recommended defaults: apply them once
            db.defaultsVersion = 3
            db.pendingDefaults = true
        end
        if (db.defaultsVersion or 0) < 5 then -- Gathering and Crafting became one Professions row
            if db.rows and db.rows.crafting then db.rows.gather = true end
            if db.rows then db.rows.crafting = nil end
            if db.expanded == "crafting" then db.expanded = "gather" end
        end
        db.defaultsVersion = 5
        if db.demoSaved then -- settings left over from a pre-release test build
            local d = db.demoSaved
            db.rows, db.perHour, db.scale, db.alpha = d.rows, d.perHour, d.scale, d.alpha
            db.demoSaved = nil
        end
        -- The session only ends when you press reset (or log in, if that's turned on).
        -- While logged out nothing counts, so the timer picks up where it left off.
        if db.session and db.session.coin then
            Fill(db.session)
            if db.run then Fill(db.run) end
            for _, h in ipairs(db.history) do Fill(h) end
            for _, v in ipairs(db.visits) do Fill(v) end
            for _, v in pairs(db.zoneOpen) do Fill(v) end
            for _, v in ipairs(db.levelLog) do Fill(v) end
            if db.levelNow then Fill(db.levelNow) end
            for _, p in ipairs(db.sessions) do Fill(p) end
            for k, d in pairs(db.days) do Fill(d); d.day = k end
            if type(db.view) ~= "string" then db.view = "session" end
            lastXP, lastMaxXP = UnitXP("player"), UnitXPMax("player")
            s = db.session
        else
            NewSession()
        end
        lastMoney = GetMoney()
        spend.Install()
        spend.Try("account sync", SyncAccount, true) -- each on its own: the window comes up even if one fails
        spend.Try("drop rates", spend.DropBase)
        spend.Try("lifetime", spend.LifeSetup)
        if (db.view == "life" or db.view == "acct") and not spend.LifeOn() then db.view = "session" end
        if db.view == "life" or db.view == "acct" then s = ViewSeg(db.view) or db.session end
        BuildFrame()
        BuildMinimapButton()
        if db.pendingDefaults then
            db.pendingDefaults = nil
            RestoreDefaults()
            print(TAG .. "settings set to the new recommended defaults (your data is kept).")
        end
        if db.sources.show then SetSourcesShown(true) end
        if db.graph.show then SetGraphShown(true) end
        spend.Broker()
        if C_Timer and C_Timer.After then
            C_Timer.After(6, function() spend.WeeklyRecap(false) end)
            C_Timer.After(4, spend.LifeAsk)
        else
            spend.WeeklyRecap(false)
        end
        print(TAG .. "loaded. " .. (db.hidden and "Window hidden: click the minimap button or type /sst show." or "/sst for settings, /sst help for commands."))
        return
    end
    if not db or not db.session then return end

    if event == "PLAYER_ENTERING_WORLD" then
        local isInitialLogin, isReload = ...
        if not (isInitialLogin or isReload) then -- zoned: the next battleground result counts again
            db.bgDone, db.bgKB = nil, nil
            if db.run and db.run.pvp and db.run.result then FinishRun() end -- also straight into the same battleground again
        end
        -- logged in outside: the pause started at logout (lastSeen is kept fresh every minute, so a crash
        -- doesn't leave an old time behind; never earlier than the run's own start)
        spend.loggedOutAt = isInitialLogin and db.lastSeen and math.max(db.lastSeen, db.run and db.run.started or 0) or nil
        if isInitialLogin and db.resetOnLogin then
            if db.run then FinishRun() end
            ArchiveSession()
            NewSession()
            print(TAG .. "new session started (reset on login is on).")
        end
        if db.run and not (db.run.pvp and db.recordPvP or not db.run.pvp and db.recordDungeons) then FinishRun() end
        if not combatStart and InCombatLockdown() then combatStart, spend.fightOff = GetTime(), 0 end -- the rest of that fight
        spend.seenReady = true -- the logout time has been read: lastSeen can now be refreshed
        CheckZone()
        local _, kind = IsInInstance()
        bgKB = (kind == "pvp") and (db.bgKB or 0) or nil -- a new battleground starts at 0 killing blows, a /reload in one doesn't
        spend.PvPBaseline()
    elseif event == "ZONE_CHANGED_NEW_AREA" then
        CheckZone()
    elseif event == "PLAYER_LOGOUT" then
        db.lastSeen = time()
        spend.leaving = true
        if combatStart then Each(function(t) spend.FightPart(t, true) end) end -- a /reload in a fight
        pcall(spend.FlightSave)
        SyncAccount(false)
    elseif event == "PLAYER_XP_UPDATE" then
        local cur, max = UnitXP("player"), UnitXPMax("player")
        if issecretvalue and (issecretvalue(cur) or issecretvalue(max)) then return end -- hidden: count it on the next update
        if not (spend.Seen(lastXP) and spend.Seen(lastMaxXP)) then lastXP, lastMaxXP = cur, max; return end -- hidden at login or reset: count from here
        local gain
        if cur == lastXP or cur > lastXP and max == lastMaxXP then gain = cur - lastXP
        else gain = (lastMaxXP - lastXP) + cur end -- leveled up (also when more XP than before is left over)
        lastXP, lastMaxXP = cur, max
        if gain > 0 then
            local function Count(t) t.xp = t.xp + gain end
            Each(Count)
            local run = spend.ClearedRun(3)
            if run then Count(run) end
        end
    elseif event == "CHAT_MSG_COMBAT_XP_GAIN" then
        local mob, amount = spend.Match((...), KILL_P)
        amount = tonumber(amount)
        if mob and amount then
            -- (kills by your group or pet have no killing blow of yours: after 10 s those are forgotten, or they'd hide later ones)
            if GetTime() - (spend.pvp.xpkAt or 0) > 10 then spend.pvp.xpk = 0 end
            spend.pvp.xpk, spend.pvp.xpkAt = (spend.pvp.xpk or 0) + 1, GetTime() -- this kill is counted: the killing blow check skips it
            spend.mobXP[mob] = GetTime()
            spend.RunStart()
            local function Count(t)
                t.kills = t.kills + 1
                t.killXP = t.killXP + amount
                AddTo(t.src.xp, mob, amount)
                AddTo(t.src.kills, mob, 1)
            end
            Each(Count)
            spend.TailKill(mob, Count, 3)
        end
    elseif event == "CHAT_MSG_MONEY" then
        -- "You loot 1 Gold, 2 Silver" or "Your share of the loot is ...": only your own coin
        local msg = ...
        local coin = CoinFromMessage(msg)
        -- quest reward gold is counted from the turn-in itself, so skip any copy of it here
        local share = msg:find(SPLIT_PREFIX) ~= nil
        local looted = share or msg:find(LOOT_PREFIX) ~= nil
        if coin > 0 and (looted or not QuestItemWindow()) then
            local src = share and SRC_GROUP or CurrentLootSource()
            local function Count(t)
                t.coin = t.coin + coin
                AddTo(t.src.coin, src, coin)
            end
            Each(Count)
            spend.TailLoot(src, Count)
        end
    elseif event == "CHAT_MSG_LOOT" then
        OnLoot((...))
    elseif event == "LOOT_OPENED" then
        -- looting means something died (unless it's a pocket): starts a dungeon run that is waiting for its first kill
        if not spend.Picking() then spend.RunStart() end
        FindLootSource()
    elseif event == "LOOT_CLOSED" then
        if lootSource then lootSourceTime = GetTime() end -- chat lines can arrive just after the window closes
    elseif event == "PLAYER_TARGET_CHANGED" then
        RememberUnit("target")
    elseif event == "UPDATE_MOUSEOVER_UNIT" then
        RememberUnit("mouseover")
    elseif event == "UNIT_SPELLCAST_SUCCEEDED" or event == "UNIT_SPELLCAST_CHANNEL_START" then
        local unit, _, spellID = ...
        if unit == "player" then
            NoteGatherCast(spellID); spend.Try("pickpocket", spend.PickSeen, spellID); spend.GatherSeen(spellID); spend.CraftDone(spellID)
            pcall(spend.MealCastSeen, spellID) -- eating or drinking again: restarts that timer even with no end time
        end
    elseif event == "TRADE_SKILL_SHOW" then
        spend.CraftOpen("trade")
    elseif event == "CRAFT_SHOW" then
        spend.CraftOpen("craft")
    elseif event == "TRADE_SKILL_CLOSE" or event == "CRAFT_CLOSE" then
        spend.CraftOpen(nil)
    elseif event == "UPDATE_BATTLEFIELD_SCORE" then
        -- killing blows come from the battleground scoreboard (this client doesn't let addons read the combat log)
        local kb = spend.MyKillingBlows()
        if kb then
            if bgKB and kb > bgKB and not spend.pvp.kbOk then -- the game's own KB counter, when readable, already counted them
                local d = kb - bgKB
                Each(function(t) t.kb = t.kb + d end)
            end
            bgKB, db.bgKB = kb, kb
        end
    elseif event == "CHAT_MSG_COMBAT_HONOR_GAIN" then
        spend.HonorChat(...)
    elseif event == "PLAYER_PVP_KILLS_CHANGED" then
        spend.PvPKills()
    elseif event == "CURRENCY_DISPLAY_UPDATE" then
        spend.HonorCurrency()
    elseif event == "PVP_MATCH_COMPLETE" then
        spend.BGResult(...)
    elseif event == "PLAYER_MONEY" then
        OnMoneyChanged()
    elseif event == "QUEST_TURNED_IN" then
        local qid, xp, money = ...
        spend.Try("net gold", spend.QuestDet, qid, money)
        xp, money = tonumber(xp) or 0, tonumber(money) or 0
        if GetTime() - (spend.questAt or 0) > 10 then questPending = 0 end -- an earlier quest's gold that never came by itself
        if not spend.QuestPaid(money) then questPending, spend.questAt = questPending + money, GetTime() end
        questItemsUntil = GetTime() + 3 -- reward items can land just after the turn-in
        Each(function(t)
            t.quests = t.quests + 1
            t.questXP = t.questXP + xp
            t.questGold = t.questGold + money
            -- quest XP and gold also count in the XP and Loot value rows, under "Quest rewards"
            if xp > 0 then AddTo(t.src.xp, SRC_QUEST, xp) end
            if money > 0 then
                t.coin = t.coin + money
                AddTo(t.src.coin, SRC_QUEST, money)
            end
        end)
    elseif event == "QUEST_COMPLETE" then
        questItemsOpen = true -- the reward window: items are handed over when you click Complete
    elseif event == "QUEST_FINISHED" then
        if questItemsOpen then questItemsUntil = math.max(questItemsUntil, GetTime() + 2) end
        questItemsOpen = false
    elseif event == "QUEST_ACCEPTED" then
        -- the next quest's starting items ("Torwa's Pouch") aren't rewards
        questItemsOpen, questItemsUntil = false, 0
    elseif event == "PLAYER_REGEN_DISABLED" then
        combatStart, spend.fightOff = GetTime(), 0
    elseif event == "PLAYER_REGEN_ENABLED" then
        if combatStart then
            local d = GetTime() - combatStart
            combatStart = nil
            -- only the time the timer counted: not while paused, nor from before a reset or a run's first kill
            local on = math.max(0, d - (spend.fightOff or 0))
            Each(function(t)
                local add = spend.IsLife(t) and d or on
                t.combat = t.combat + math.min(add, math.max(0, t.elapsed - t.combat))
                t.fights = t.fights + 1
            end)
        end
    elseif event == "MERCHANT_SHOW" or event == "MERCHANT_CLOSED" then
        SetMoneyContext("merchant", event == "MERCHANT_SHOW")
    elseif event == "TRAINER_SHOW" or event == "TRAINER_CLOSED" then
        SetMoneyContext("trainer", event == "TRAINER_SHOW")
    elseif event == "TAXIMAP_OPENED" or event == "TAXIMAP_CLOSED" then
        SetMoneyContext("taxi", event == "TAXIMAP_OPENED")
    elseif event == "MAIL_INBOX_UPDATE" then
        pcall(spend.MailSnap) -- which mail's gold just left the inbox
        -- a mail left the inbox: a place in it may now hold a different mail, so the twice-seen checks start over.
        -- Only then: the inbox also updates while a mail is still there (its gold on the way), and a second call
        -- for that same mail must still count once.
        local n = GetInboxNumItems and GetInboxNumItems() or 0
        if spend.inboxN and n < spend.inboxN then
            if spend.ah and spend.ah.seen then wipe(spend.ah.seen) end
            if spend.codSeen then wipe(spend.codSeen) end
            if spend.mail and spend.mail.seen then wipe(spend.mail.seen) end
        end
        spend.inboxN = n
    elseif event == "MAIL_SHOW" or event == "MAIL_CLOSED" then
        spend.MailWindow(event == "MAIL_SHOW")
    elseif event == "AUCTION_HOUSE_SHOW" or event == "AUCTION_HOUSE_CLOSED" then
        SetMoneyContext("auction", event == "AUCTION_HOUSE_SHOW")
        if event == "AUCTION_HOUSE_SHOW" then
            -- the game may load its auction house window after this event reaches us: try now and once more next frame
            local function Try() local ok, err = pcall(spend.UndercutHook); if not ok then spend.Oops("undercut", err) end end
            Try()
            if C_Timer and C_Timer.After then C_Timer.After(0, Try) end
        end
    elseif event == "TRADE_SHOW" or event == "TRADE_CLOSED" then
        if event == "TRADE_SHOW" then spend.tradeWith = UnitName("NPC") end -- who you trade with
        SetMoneyContext("trade", event == "TRADE_SHOW")
    elseif event == "TRANSMOGRIFY_OPEN" or event == "TRANSMOGRIFY_CLOSE" then
        SetMoneyContext("transmog", event == "TRANSMOGRIFY_OPEN")
    elseif event == "UPDATE_INVENTORY_DURABILITY" then
        if spend.repair then spend.repair.done = true end
        if ctxOpen and moneyCtx == "merchant" and GetRepairAllCost and lastRepairCost == nil then lastRepairCost = spend.RepairCost() end
    elseif event == "CHAT_MSG_COMBAT_FACTION_CHANGE" then
        local msg = ...
        local faction, amount = spend.Match(msg, REP_UP_P)
        local sign = 1
        if not faction then faction, amount = spend.Match(msg, REP_DOWN_P); sign = -1 end
        amount = tonumber(amount)
        if faction and amount then
            Each(function(t) AddTo(t.rep, faction, sign * amount) end)
        end
    elseif event == "PLAYER_DEAD" then
        Each(function(t) t.deaths = t.deaths + 1 end)
    elseif event == "UPDATE_BATTLEFIELD_STATUS" then
        spend.BGResult()
    elseif event == "CHAT_MSG_SKILL" then
        local name, rank = spend.Match((...), SKILL_P)
        rank = tonumber(rank)
        if name and rank then
            Each(function(t)
                local e = t.skills[name]
                if e then e.to = math.max(e.to, rank) else t.skills[name] = { from = rank - 1, to = rank } end
            end)
        end
    elseif event == "PLAYER_LEVEL_UP" then
        Each(function(t) t.levels = (t.levels or 0) + 1 end)
        spend.XpGoalLevelUp(...) -- kept out of this handler: it is at Lua's 60-upvalue limit
    elseif event == "TIME_PLAYED_MSG" then
        local _, atLevel = ...
        local lvl = spend.MyLevel()
        if lvl and db.lvlTime and db.lvlTime.level ~= lvl then spend.lvlDone = db.lvlTime end
        if lvl and tonumber(atLevel) then db.lvlTime = { level = lvl, t = tonumber(atLevel), exact = true } end
    elseif event == "PLAYER_FLAGS_CHANGED" then
        spend.AfkCheck()
    end
end)

------------------------------------------------------------------------
-- /sst report: one line to chat
------------------------------------------------------------------------
local CHANNELS = { say = "SAY", party = "PARTY", raid = "RAID", guild = "GUILD", yell = "YELL" }

-- one line for a session or run: time, XP, loot and kills, with per-hour rates
function spend.SegLine(seg, name)
    local total = seg.coin + seg.loot
    local parts = {}
    if seg.xp > 0 then parts[#parts + 1] = Comma(seg.xp) .. " XP (" .. Short(PerHourOf(seg, seg.xp)) .. "/hr)" end
    parts[#parts + 1] = PlainMoney(total) .. " looted (" .. PlainMoney(PerHourOf(seg, total)) .. "/hr)"
    if seg.kills > 0 then parts[#parts + 1] = Comma(seg.kills) .. " kills" end
    return name .. " " .. Dur(seg.elapsed) .. ": " .. table.concat(parts, ", ")
end
local function ReportLine() return spend.SegLine(s, SegmentName(db.view)) end

-- /sst export (or "Copy as text" in the title menu): what the window shows, as plain text to copy
-- (addons can't write files, so it opens in a box: Ctrl+C to copy, Esc to close)
function spend.ExportText()
    local seg = s
    local function Plain(t) return (tostring(t):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")) end
    local function Signed(c) return (c < 0 and "-" or "+") .. PlainMoney(math.abs(c)) end
    local out = {}
    local function Add(a, b) out[#out + 1] = b and (a .. ": " .. b) or a end
    Add(Plain(SegmentName(db.view)) .. (seg.started and ("  (" .. (seg.visit and "zone visit, " or "") .. date("%Y-%m-%d %H:%M", seg.started) .. ")") or ""))
    if seg.result then Add("Result", seg.result) end
    Add("Time", Dur(seg.elapsed))
    Add("XP", Comma(seg.xp) .. "  (" .. Comma(PerHourOf(seg, seg.xp)) .. "/hr)")
    Add("Loot", PlainMoney(seg.coin + seg.loot) .. "  (" .. PlainMoney(PerHourOf(seg, seg.coin + seg.loot)) .. "/hr): gold "
        .. PlainMoney(seg.coin) .. ", items at vendor " .. PlainMoney(seg.loot) .. " (" .. Comma(seg.items or 0) .. ")")
    if next(seg.inc) or next(seg.exp) then
        Add("Net gold", Signed(NetOf(seg)) .. "  (" .. Signed(PerHourOf(seg, NetOf(seg))) .. "/hr)")
        for _, e in ipairs(Top(seg.inc, 50)) do Add("  + " .. e.name, PlainMoney(e.v)) end
        for _, e in ipairs(Top(seg.exp, 50)) do Add("  - " .. e.name, PlainMoney(e.v)) end
    end
    Add("Kills", Comma(seg.kills or 0))
    local killed, total
    if seg.id and not seg.pvp then killed, total = spend.BossCount(seg) end
    if killed and total > 0 then Add("Bosses", killed .. " of " .. total) end
    if HasPvP(seg) then Add("PvP", seg.hk .. " honorable kills, " .. Comma(seg.honor) .. " honor, " .. seg.kb .. " killing blows") end
    if (seg.quests or 0) > 0 then Add("Quests", seg.quests .. "  (" .. Comma(seg.questXP or 0) .. " XP)") end
    if (seg.deaths or 0) > 0 then Add("Deaths", seg.deaths) end
    if (seg.levels or 0) > 0 then Add("Levels gained", seg.levels) end
    local st = seg.id and not seg.pvp and spend.DungeonStats(seg.name, seg, seg)
    if st then
        Add("Your other runs here", st.n .. ", average " .. Dur(st.time) .. ", " .. Short(st.xpHr) .. " XP/hr, " .. PlainMoney(st.goldHr) .. " loot/hr")
    end
    return table.concat(out, "\n")
end
function spend.ShowExport()
    local f = spend.exportFrame
    if not f then
        f = CreateFrame("Frame", "SimpleSessionTrackerExport", UIParent)
        f:SetSize(440, 300); f:SetPoint("CENTER"); f:SetFrameStrata("DIALOG"); f:SetClampedToScreen(true)
        f:SetMovable(true); f:EnableMouse(true); f:RegisterForDrag("LeftButton")
        f:SetScript("OnDragStart", f.StartMoving); f:SetScript("OnDragStop", f.StopMovingOrSizing)
        local bg = f:CreateTexture(nil, "BACKGROUND"); bg:SetAllPoints(); bg:SetColorTexture(0.05, 0.05, 0.06, 0.95)
        local title = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        title:SetPoint("TOPLEFT", 10, -8); title:SetText("Copy as text")
        local hint = f:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
        hint:SetPoint("LEFT", title, "RIGHT", 10, 0); hint:SetText("Ctrl+C to copy")
        local close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
        close:SetPoint("TOPRIGHT", 2, 2)
        local sf = CreateFrame("ScrollFrame", nil, f, "UIPanelScrollFrameTemplate")
        sf:SetPoint("TOPLEFT", 10, -30); sf:SetPoint("BOTTOMRIGHT", -30, 10)
        local e = CreateFrame("EditBox", nil, sf)
        e:SetMultiLine(true); e:SetFontObject(ChatFontNormal); e:SetWidth(390); e:SetAutoFocus(false)
        e:SetScript("OnEscapePressed", function() f:Hide() end)
        -- read only: typing puts the text back (and selects it again for copying)
        e:SetScript("OnTextChanged", function(self, user) if user then self:SetText(f.text or ""); self:HighlightText() end end)
        sf:SetScrollChild(e)
        f:SetScript("OnMouseDown", function() e:SetFocus(); e:HighlightText() end) -- click anywhere: selected again, Esc closes
        -- in a fight the keyboard stays with the game
        e:SetScript("OnEditFocusGained", function(self) if InCombatLockdown() then self:ClearFocus() end end)
        f:RegisterEvent("PLAYER_REGEN_DISABLED"); f:SetScript("OnEvent", function() e:ClearFocus() end)
        f:SetScript("OnHide", function() e:ClearFocus() end)
        f.edit = e
        tinsert(UISpecialFrames, "SimpleSessionTrackerExport") -- Escape closes it
        spend.exportFrame = f
    end
    f.text = spend.ExportText()
    f.edit:SetText(f.text)
    f:Show()
    spend.FitScreen(f)
    f.edit:SetFocus(); f.edit:HighlightText()
end
-- who's in your group while you're in a dungeon run (once a second, only with the summary on)
function spend.PartyName(i)
    local u = "party" .. i
    if not UnitExists(u) then return nil end
    local n = GetUnitName and GetUnitName(u, true) or UnitName(u)
    if not spend.Seen(n) then return nil, true end -- hidden right now
    return n ~= UNKNOWNOBJECT and n or nil -- "Unknown": not loaded yet, could be anyone
end
function spend.RunGroupTick()
    local run = db.run
    if not (db.runSummary and run and not run.pvp and not run.outsideSince) then return end
    local g = spend.runGroup
    if not g or g.run ~= run then g = { run = run, who = {} }; spend.runGroup = g end
    if IsInRaid and IsInRaid() then g.raid = true end
    local who = {}
    for i = 1, 4 do
        local n, hidden = spend.PartyName(i)
        if hidden then return end -- keep the names from before
        if n then who[n] = true end
    end
    g.who = who
end
-- a dungeon run just ended: one line to your group (party, or the instance group), never in a raid or a
-- battleground. Once you've left the dungeon (leftAt), only while someone who was in the run is still with you.
function spend.PostRunSummary(run, leftAt, g, try)
    if not db.runSummary then return end
    local inside, kind = IsInInstance()
    if kind == "pvp" or kind == "arena" then return end
    g = g or (spend.runGroup and spend.runGroup.run == run and spend.runGroup) or { who = {} }
    if g.raid or (IsInRaid and IsInRaid()) then return end
    if leftAt or not inside or select(8, GetInstanceInfo()) ~= run.id then
        local same = false
        for i = 1, 4 do
            local n = spend.PartyName(i)
            if n and g.who[n] then same = true end
        end
        if not same then return end
    end
    -- the game can close chat to addons for a moment (a boss fight): tried again a little later
    local locked = C_ChatInfo and C_ChatInfo.InChatMessagingLockdown and C_ChatInfo.InChatMessagingLockdown()
    if locked ~= nil and (not spend.Seen(locked) or locked) then
        try = (try or 0) + 1
        if try <= 12 then C_Timer.After(5, function() spend.Try("run summary", spend.PostRunSummary, run, leftAt, g, try) end) end
        return
    end
    local chan
    if IsInGroup and LE_PARTY_CATEGORY_INSTANCE and IsInGroup(LE_PARTY_CATEGORY_INSTANCE) then chan = "INSTANCE_CHAT"
    elseif (IsInGroup and IsInGroup()) or (GetNumPartyMembers and GetNumPartyMembers() > 0) then chan = "PARTY" end
    local send = (C_ChatInfo and C_ChatInfo.SendChatMessage) or SendChatMessage -- newer clients moved it
    if chan then send(spend.SegLine(run, run.name), chan) end
end

local function Report(where)
    local chan = CHANNELS[where or ""]
    if not chan and (where or "") ~= "" then print(TAG .. "/sst report [say/party/raid/guild]"); return end -- a typo never posts to your group
    if not chan then
        if IsInGroup and LE_PARTY_CATEGORY_INSTANCE and IsInGroup(LE_PARTY_CATEGORY_INSTANCE) then chan = "INSTANCE_CHAT" -- a battleground's own group
        elseif (IsInRaid and IsInRaid()) then chan = "RAID"
        elseif (IsInGroup and IsInGroup()) or (GetNumPartyMembers and GetNumPartyMembers() > 0) then chan = "PARTY" end
    end
    local line = ReportLine()
    if not chan then
        print(TAG .. line)
        print(TAG .. "not in a group, so it's only shown to you. Post it with /sst report say or /sst report guild.")
        return
    end
    if chan == "GUILD" and IsInGuild and not IsInGuild() then print(TAG .. "you're not in a guild."); return end
    local send = (C_ChatInfo and C_ChatInfo.SendChatMessage) or SendChatMessage -- newer clients moved it
    send(line, chan)
end

------------------------------------------------------------------------
-- slash commands
------------------------------------------------------------------------
SLASH_SIMPLESESSIONTRACKER1 = "/sst"
SLASH_SIMPLESESSIONTRACKER2 = "/simplesessiontracker"
SlashCmdList.SIMPLESESSIONTRACKER = function(input)
    if not db then return end
    local cmd, arg = (input or ""):lower():match("^%s*(%S*)%s*(.-)%s*$")
    if cmd == "week" or cmd == "weekly" then
        spend.WeeklyRecap(true)
    elseif cmd == "defaults" then
        RestoreDefaults(); print(TAG .. "settings restored to the defaults.")
    elseif cmd == "reset" then
        Reset()
    elseif cmd == "pause" then
        spend.TogglePause()
    elseif cmd == "lock" then
        SetLocked(not db.locked)
        print(TAG .. (db.locked and "locked." or "unlocked: drag the window to move it."))
    elseif cmd == "hide" then
        SetShown(false)
    elseif cmd == "show" then
        SetShown(true)
    elseif cmd == "" or cmd == "options" or cmd == "config" or cmd == "settings" then -- /sst alone opens settings
        ToggleOptions()
    elseif cmd == "endrun" then
        if db.run then
            local pvp = db.run.pvp
            FinishRun()
            if not pvp then CheckZone() end
        else print(TAG .. "no dungeon run is open.") end -- still inside: a new run waits for its first kill
    elseif cmd == "runs" or cmd == "history" then
        SetShown(true); ToggleMenu()
    elseif cmd == "find" and spend.FindSet then
        SetShown(true)
        if not (menu and menu:IsShown()) then ToggleMenu() end
        spend.FindSet((input or ""):match("^%s*%S*%s*(.-)$"))
    elseif cmd == "sources" then
        SetSourcesShown(not db.sources.show); spend.SyncOptions()
    elseif cmd == "days" or cmd == "daily" or cmd == "graph" then
        SetGraphShown(not db.graph.show)
    elseif cmd == "goal" then
        local what, amount = arg:match("^(%a+)%s*(%S*)")
        local pct = amount and tonumber(amount:match("^(%d+)%%$") or "") -- 120% = the goal pace slider
        if pct and what == "xp" then -- under 35% is off, same as the slider's far left
            if pct < 35 then amount = "0" else local p = math.min(200, math.floor(pct / 5 + 0.5) * 5); if math.abs(p - 100) <= 5 then p = 100 end; db.goals.xpPace = p / 100; amount = "auto" end -- slider steps and its snap
        end
        local auto = amount == "auto"
        local k = amount and amount:match("^(%d+%.?%d*)k$") -- 60k = 60,000
        amount = k and math.floor(tonumber(k) * 1000) or tonumber(amount)
        if amount and (amount ~= amount or amount >= 1e9) then amount = nil end -- "nan", "inf" and silly sizes: not a number
        if not (auto or amount or what == "off") or (auto and what ~= "xp") then what = nil end -- not a number: show the usage line, change nothing
        if what == "reach" and amount and amount >= 1e7 then what = nil end -- over 10 million gold: a typo
        amount = amount and math.max(0, math.floor(amount)) or 0
        if what == "gold" then db.goals.gold = amount
        elseif what == "reach" then spend.SetReach(amount)
        elseif what == "xp" then db.goals.xpAuto = auto; if not auto then db.goals.xp = amount end
        elseif what == "off" then db.goals.gold, db.goals.xp, db.goals.xpAuto = 0, 0, false -- per-hour goals; gold to reach stays (reach 0 clears it)
        else print(TAG .. "/sst goal gold 10  (10g per hour)  |  /sst goal xp 60000  |  /sst goal xp auto  (a goal that rises as you level, at your last pace)  |  /sst goal xp 120%  (its pace)  |  /sst goal reach 100  (gold to reach; 0 = off)  |  /sst goal off") end
        spend.SyncOptions()
        local xg = spend.XpGoal()
        print(TAG .. "goals: " .. (db.goals.gold > 0 and (db.goals.gold .. "g/hr") or "no gold goal") .. ", "
            .. ((db.goals.reach or 0) > 0 and ("reach " .. Comma(db.goals.reach) .. "g, ") or "")
            .. (xg > 0 and (Comma(xg) .. " XP/hr" .. (db.goals.xpAuto and (" (" .. math.floor((db.goals.xpPace or 1) * 100 + 0.5) .. "% pace, rises as you level)") or "")) or (db.goals.xpAuto and "XP goal by pace (none at max level)" or "no XP goal")))
    elseif cmd == "bug" then
        spend.ReportBug()
    elseif cmd == "farm" then
        spend.FarmCmd((input or ""):match("^%s*%S*%s*(.-)$"))
    elseif cmd == "alts" or cmd == "chars" then
        SetShown(true)
        if not (menu and menu:IsShown()) then ToggleMenu()
        elseif spend.FindReset then spend.FindReset(); spend.MenuFill() end -- a search hides that line
        print(TAG .. "hover \"Your characters\" at the bottom of the list.")
    elseif (cmd == "limits" or cmd == "limit") and spend.LimitCmd then
        spend.LimitCmd()
    elseif cmd == "group" then
        if spend.GroupCmd then spend.Try("group", spend.GroupCmd, arg) end
    elseif cmd == "report" then
        Report(arg)
    elseif cmd == "export" or cmd == "copy" then
        spend.Try("copy as text", spend.ShowExport)
    elseif cmd == "minimap" then
        db.minimap.show = not db.minimap.show
        if db.minimap.show then minimapBtn:Show() else minimapBtn:Hide() end
        spend.SyncOptions()
    elseif cmd == "scale" and tonumber(arg) then
        db.scale = math.min(2, math.max(0.5, tonumber(arg))); Layout(); spend.SyncOptions()
        print(TAG .. "window scale " .. db.scale .. (db.scale ~= tonumber(arg) and " (0.5 to 2)" or "") .. ".")
    else
        print(TAG .. "/sst (settings) | help | reset | defaults | week | pause | endrun | lock | hide | show | runs | sources | days | goal | bug | farm | alts | limits | group | find <text> | export | report [say/party/raid/guild] | minimap | scale <0.5-2>")
    end
    Render()
end

------------------------------------------------------------------------
-- Safety net: if something unexpected fails (this client can hide game values from addons at any time),
-- the addon skips that one step and keeps going instead of throwing the same error over and over.
-- The error is saved (SimpleSessionTrackerDB.errors, read after a /reload) and noted once in chat.
------------------------------------------------------------------------
function spend.Oops(where, err)
    local msg = tostring(err)
    spend.oopsSeen = spend.oopsSeen or {}
    if spend.oopsSeen[msg] then return end
    spend.oopsSeen[msg] = true
    if db then
        db.errors = db.errors or {}
        table.insert(db.errors, 1, { when = date("%Y-%m-%d %H:%M:%S"), where = where, msg = msg,
            version = C_AddOns and C_AddOns.GetAddOnMetadata and C_AddOns.GetAddOnMetadata("SimpleSessionTracker", "Version")
                or GetAddOnMetadata and GetAddOnMetadata("SimpleSessionTracker", "Version") or "?" })
        for i = #db.errors, 11, -1 do db.errors[i] = nil end
    end
    spend.oopsShown = (spend.oopsShown or 0) + 1
    if spend.oopsShown <= 3 then
        -- brief details: "line 1234: attempt to index a nil value" (the file path cut off, kept short)
        local brief = msg:gsub("^.-SimpleSessionTracker%.lua:(%d+):%s*", "line %1: "):gsub("^.-%.lua:(%d+):%s*", "line %1: ")
        if #brief > 90 then brief = brief:sub(1, 87) .. "..." end
        print(TAG .. "|cffff9966error (" .. where .. "): " .. brief .. "|r  |cff999999kept going, saved for a bug report|r")
    end
end
do
    for _, script in ipairs({ "OnEvent", "OnUpdate" }) do
        local h = ev:GetScript(script)
        if h then
            ev:SetScript(script, function(...)
                local ok, err = pcall(h, ...)
                if not ok then spend.Oops(script == "OnEvent" and "game event" or "timer", err) end
            end)
        end
    end
    local draw = Render
    Render = function(...)
        local ok, err = pcall(draw, ...)
        if not ok then spend.Oops("window", err) end
    end
end
-- Any other error from this addon (a menu, tooltip, slash command...) goes to chat instead of the game's Lua
-- error window: one short line, saved for a bug report like the ones above. Other addons' errors are untouched.
do
    local prev = geterrorhandler and geterrorhandler()
    if prev and seterrorhandler then
        seterrorhandler(function(msg, ...)
            if type(msg) == "string" and spend.Seen(msg) and msg:find("SimpleSessionTracker", 1, true) then
                pcall(spend.Oops, "menu or tooltip", msg)
                return
            end
            return prev(msg, ...)
        end)
    end
end

-- the addon's other files (Profit.lua, Limits.lua, Reminders.lua, Group.lua, Search.lua) share the helpers through the addon's own table
do
    local _, ns = ...
    if type(ns) == "table" then
        ns.spend = spend
        ns.api = { DB = function() return db end, Seg = function() return s end, Each = Each, AddTo = AddTo,
            Money = Money, SignedMoney = SignedMoney, TipTitle = TipTitle, TipLine = TipLine, Top = Top, SumTbl = SumTbl,
            TAG = TAG, IsLive = IsLive, Dur = Dur, aura = aura, MaxLevel = MaxLevel, SpellName = SpellName, Draggable = Draggable, NetOf = NetOf, PerHourOf = PerHourOf, Short = Short, SetView = SetView,
            Render = function() Render() end }
    end
end
