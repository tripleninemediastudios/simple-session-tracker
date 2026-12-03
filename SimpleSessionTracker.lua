-- Simple Session Tracker: a Details!-style window for time, XP, coin looted and loot vendor value.
-- Read-only: it only listens to game events and draws text. No automation.
-- Minimap button: left-click show/hide, shift-click reset, right-click settings, drag to move.
-- Commands: /sst  reset | pause | lock | hide | show | options | runs | sources | report | minimap | scale 1.2

local ADDON_TITLE = "Simple Session Tracker"
local TAG = "|cff4da6ffSimple Session Tracker|r "
local ROW_H, WIDTH, TITLE_H = 18, 250, 20
local PAGE = 15               -- runs / sessions listed at a time (all are kept)
local SUB_ROWS = 5            -- source lines under a clicked row
local SUB_H = 14
local RUN_GRACE = 600         -- seconds a run stays open after leaving it dead (corpse run)
local MAX_BARS = 8            -- bars in the sources window
local OTHER_XP = "Quests, exploring & other"
local SRC_GROUP = "Group loot shares"
local SRC_OBJECT = "Chests, nodes & fishing"
local SRC_ITEM = "Opened containers"
local SRC_OTHER = "Other"

local DEFAULTS = {
    rows = { time = true, xp = true, coin = true, loot = true, total = true, skills = false, gather = false, pvp = false, rep = false },
    pvpShow = { hk = true, honor = true, kb = true, deaths = false, wl = false, rank = false },
    perHour = true, locked = false, hidden = false, scale = 1, alpha = 0.75,
    minimap = { show = true, angle = 220 },
    resetOnLogin = false,
    recordDungeons = true,
    recordPvP = true,
    history = {},
    sessions = {},
    view = "session",
    afkPause = true,
    showETA = true,
    collapsed = false,
    sources = { show = false, mode = "xp" },
    days = {},
    graph = { show = false, metric = "gold", perHour = false, offset = 0 },
}

local db, s                    -- s = the segment the windows are showing
local lastXP, lastMaxXP
local frame, bg, rows, pauseBtn, titleText = nil, nil, {}, nil, nil
local minimapBtn, options, menu, srcFrame
local SnapFrame, SetView, Render, RenderSources, FinishRun, ToggleOptions, ToggleMenu, SetSourcesShown
local graphFrame, RenderGraph, SetGraphShown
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
    if not (short and g > 0) then t[#t + 1] = "|cffeda55f" .. cp .. "c|r" end
    return table.concat(t, " ")
end

local function Clock(sec)
    sec = math.floor(sec)
    return string.format("%d:%02d:%02d", math.floor(sec / 3600), math.floor(sec / 60) % 60, sec % 60)
end

local function Dur(sec)
    sec = math.floor(sec or 0)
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
    local p = fmt:gsub("([%(%)%.%+%-%*%?%[%]%^%$])", "%%%1")
    p = p:gsub("%%s", "(.+)"):gsub("%%d", "(%%d+)")
    return "^" .. p .. (open and "" or "$")
end
local LOOT_MULTI = Pattern(LOOT_ITEM_SELF_MULTIPLE or "You receive loot: %sx%d.")
local LOOT_ONE = Pattern(LOOT_ITEM_SELF or "You receive loot: %s.")
-- "Boar dies, you gain 45 experience." (a rested bonus may follow, so only the start is matched)
-- "Your skill in Engineering has increased to 215."
-- honor: "Name dies, honorable kill Rank: Private (Estimated Honor Points: 12)" and bonus honor
local HONOR_KILL_P = COMBATLOG_HONORGAIN and Pattern(COMBATLOG_HONORGAIN)
local HONOR_KILL_NR_P = COMBATLOG_HONORGAIN_NO_RANK and Pattern(COMBATLOG_HONORGAIN_NO_RANK)
-- "Your reputation with Stormwind has increased by 25." (newer clients may add a bonus note, so only the start is matched)
local function RepPattern(fmt, fallback)
    return Pattern(((fmt or fallback):match("^(.-%%d)")) or fallback, true)
end
local REP_UP_P = RepPattern(FACTION_STANDING_INCREASED, "Your reputation with %s has increased by %d")
local REP_DOWN_P = RepPattern(FACTION_STANDING_DECREASED, "Your reputation with %s has decreased by %d")
local HONOR_AWARD_P = Pattern(COMBATLOG_HONORAWARD or "You have been awarded %d honor points.")
local SKILL_P = Pattern(SKILL_RANK_UP or "Your skill in %s has increased to %d.")
local KILL_P = Pattern(((COMBATLOG_XPGAIN_FIRSTPERSON or "%s dies, you gain %d experience."):match("^(.-%%d)")) or "%s dies, you gain %d", true)
local SPLIT_PREFIX = (LOOT_MONEY_SPLIT or "Your share of the loot is %s."):match("^(.-)%%s") or "Your share of the loot is"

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
    hk = 0, honor = 0, kb = 0, deaths = 0, wins = 0, losses = 0, rep = {},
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

local function Today()
    local k = date("%Y-%m-%d")
    local d = db.days[k]
    if not d then
        d = NewSegment(DayLabel(k))
        d.day = k
        db.days[k] = d
    end
    return d
end

-- Everything that happens counts into the session, today, and the dungeon run while you're inside it.
local function Each(fn)
    fn(db.session)
    fn(Today())
    local run = db.run
    if run and not run.outsideSince then fn(run) end
end

local function AddTo(tbl, key, v)
    tbl[key] = (tbl[key] or 0) + v
end

-- views: "session", "run" (the current dungeon run), "h:3" (a saved run), "p:2" (a past session)
local function ViewSeg(v)
    if v == "session" then return db.session end
    if v == "run" then return db.run end
    if type(v) == "string" then
        if v:sub(1, 2) == "d:" then return db.days[v:sub(3)] end
        local kind, i = v:match("^(%a):(%d+)$")
        i = tonumber(i)
        if kind == "h" then return db.history[i] end
        if kind == "p" then return db.sessions[i] end
    end
end

local function IsLive()
    return db.view == "session" or db.view == "run"
end

local function SegmentName(v)
    local seg = ViewSeg(v)
    if not seg or v == "session" then return "Session" end
    if v:sub(1, 2) == "p:" then return "Session " .. date("%b %d", seg.ended or seg.started) end
    if v:sub(1, 2) == "d:" then return DayLabel(v:sub(3)) end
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
    if guid and not guidNames[guid] then
        if guidCount > 300 then guidNames, guidCount = {}, 0 end
        guidNames[guid] = UnitName(unit)
        guidCount = guidCount + 1
    end
end

local function SourceFromGUID(guid)
    if not guid then return nil end
    local kind = guid:match("^(%a+)")
    if kind == "GameObject" then return SRC_OBJECT end
    if kind == "Item" then return SRC_ITEM end
    if kind == "Creature" or kind == "Vehicle" or kind == "Pet" then return guidNames[guid] or "Unknown mob" end
    return nil
end

-- gathering: a Mining / Herb Gathering / Skinning / Fishing cast just before the loot window
local GATHER_SPELLS = { 2575, 2366, 8613, 7620 } -- names are read from the game, so any language works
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

local function GatherName(spellID)
    if not gatherNames then
        gatherNames = {}
        for _, id in ipairs(GATHER_SPELLS) do
            local n = SpellName(id)
            if n then gatherNames[n] = n end
        end
    end
    local n = spellID and SpellName(spellID)
    return n and gatherNames[n]
end

local function NoteGatherCast(spellID)
    local prof = GatherName(spellID)
    if prof then gatherProf, gatherTime = prof, GetTime() end
end

local function FindLootSource()
    local src
    -- fishing loot can come up to ~25 s after the cast, the others right after
    if gatherProf and GetTime() - gatherTime < 25 then
        lootSource, lootSourceTime, lootGather = gatherProf, GetTime(), gatherProf
        gatherProf = nil
        return
    end
    lootGather = nil
    if GetLootSourceInfo and GetNumLootItems then
        for slot = 1, GetNumLootItems() do
            src = SourceFromGUID((GetLootSourceInfo(slot)))
            if src then break end
        end
    end
    if not src and UnitExists("target") and UnitIsDead("target") then src = UnitName("target") end
    lootSource, lootSourceTime = src or SRC_OTHER, GetTime()
end

local function CurrentLootSource()
    if lootSource and GetTime() - lootSourceTime < 3 then return lootSource, lootGather end
    return SRC_OTHER, nil
end

local function HasPvP(seg)
    return seg.hk + seg.honor + seg.kb + seg.deaths + seg.wins + seg.losses > 0
end

local function RankName()
    local rank = UnitPVPRank and UnitPVPRank("player") or 0
    if rank < 5 then return nil end -- ranks start at 5 in the Classic numbering
    return (GetPVPRankInfo and GetPVPRankInfo(rank)) or ("Rank " .. (rank - 4))
end

-- the PvP row, built from the stats ticked in settings
local function PvPText(seg, live)
    local o, parts = db.pvpShow, {}
    if o.hk then parts[#parts + 1] = seg.hk .. " HK" end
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
    local num = GetNumFactions and GetNumFactions() or 0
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

local function RankText()
    local rank = UnitPVPRank and UnitPVPRank("player") or 0
    if rank < 5 then return "No rank yet" end -- ranks start at 5 in the Classic numbering
    local name = GetPVPRankInfo and GetPVPRankInfo(rank) or ("Rank " .. (rank - 4))
    local progress = GetPVPRankProgress and GetPVPRankProgress()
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

------------------------------------------------------------------------
-- tooltips
------------------------------------------------------------------------
local function Anchor(owner)
    local x = owner:GetCenter()
    GameTooltip:SetOwner(owner, (x and x > UIParent:GetWidth() / 2) and "ANCHOR_LEFT" or "ANCHOR_RIGHT")
end

local function TipTitle(text, desc)
    GameTooltip:AddLine(text, 1, 0.82, 0)
    if desc then GameTooltip:AddLine(desc, 0.8, 0.8, 0.8, true) end
end

local function TipLine(left, right)
    GameTooltip:AddDoubleLine(left, right, 0.7, 0.7, 0.7, 1, 1, 1)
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

local function GoldBySource(seg)
    local t = {}
    for k, v in pairs(seg.src.coin) do AddTo(t, k, v) end
    for k, v in pairs(seg.src.loot) do AddTo(t, k, v) end
    return t
end

local function OtherXP(seg)
    return { name = OTHER_XP, v = math.max(0, seg.xp - seg.killXP), other = true }
end

local function QualityName(q)
    local name = _G["ITEM_QUALITY" .. q .. "_DESC"] or ("Quality " .. q)
    local c = ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[q]
    if c and c.hex then return c.hex .. name .. "|r" end
    return name
end

-- the summary shown when hovering a run in the history list
local function SegmentTip(seg)
    TipTitle(seg.name or "Session")
    TipLine("Started", When(seg.started))
    if seg.ended then TipLine("Ended", When(seg.ended)) end
    TipLine("Time", Dur(seg.elapsed))
    GameTooltip:AddLine(" ")
    TipLine("XP", Comma(seg.xp) .. "  |cff999999" .. Short(PerHourOf(seg, seg.xp)) .. "/hr|r")
    TipLine("Coin looted", Money(seg.coin))
    TipLine("Loot (vendor)", Money(seg.loot) .. "  |cff999999(" .. seg.items .. ")|r")
    TipLine("Total", Money(seg.coin + seg.loot) .. "  |cff999999" .. Money(PerHourOf(seg, seg.coin + seg.loot), true) .. "/hr|r")
    TipLine("Kills", Comma(seg.kills))
    if (seg.levels or 0) > 0 then TipLine("Levels gained", seg.levels) end
    local sk = SkillList(seg)
    local reps = RepList(seg)
    if #reps > 0 then
        GameTooltip:AddLine(" "); GameTooltip:AddLine("Reputation", 0.35, 0.75, 0.95)
        for i = 1, math.min(5, #reps) do TipLine(reps[i].name, Signed(reps[i].v)) end
    end
    if HasPvP(seg) then
        GameTooltip:AddLine(" "); GameTooltip:AddLine("PvP", 0.9, 0.25, 0.25)
        TipLine("HK / honor", seg.hk .. " / " .. Comma(seg.honor))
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
        for _, e in ipairs(sk) do TipLine(e.name, "+" .. e.v) end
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

local function RowTip(r)
    Anchor(r)
    local k = r.key
    if k == "time" then
        if db.view == "session" then
            TipTitle("Time", "How long this session has run. It only counts while you're logged in and stops while paused. "
                .. (db.resetOnLogin and "Starts over when you log in or press R." or "It keeps going until you press R."))
        elseif db.view == "run" then
            TipTitle("Time: " .. s.name, "Time spent inside this dungeon run. It's saved to the run history when you leave. If you leave dead, it stays open for 10 minutes for the corpse run.")
        elseif db.view:sub(1, 2) == "p:" then
            TipTitle("Time: past session", "A session from before your last reset.")
        else
            if db.view:sub(1, 2) == "d:" then
                TipTitle("Time: " .. SegmentName(db.view), "Everything you did on this day, across all sessions. Time counts only while logged in and not paused.")
            else
                TipTitle("Time: " .. s.name, "A finished dungeon run.")
            end
        end
        TipLine("Started", When(s.started))
        if s.ended then TipLine("Ended", When(s.ended)) end
        if IsLive() and db.session.paused then
            GameTooltip:AddLine(db.session.afkPaused and "Paused while you're AFK: it resumes when you're back."
                or "Paused: press > in the title bar to resume.", 1, 0.4, 0.4, true)
        end
        GameTooltip:AddLine("Double-click the title to shrink the window to one line.", 0.6, 0.6, 0.6, true)
    elseif k == "xp" then
        TipTitle("XP", "All XP gained: kills, quests, exploring and anything else.")
        TipLine("Per hour", Comma(PerHour(s.xp)))
        TipLine("From kills", Comma(s.killXP))
        TipLine("Quests and other", Comma(math.max(0, s.xp - s.killXP)))
        if s.kills > 0 then TipLine("Kills", Comma(s.kills) .. "  |cff999999(~" .. Comma(s.killXP / s.kills) .. " XP each)|r") end
        if IsLive() and UnitLevel("player") < MaxLevel() then
            local need = UnitXPMax("player") - UnitXP("player")
            GameTooltip:AddLine(" ")
            TipLine("To next level", Comma(need))
            local rate = PerHour(s.xp)
            if rate > 0 then TipLine("Time to level", "~" .. Dur(need / rate * 3600)) end
            if s.kills > 0 and s.killXP > 0 then TipLine("Kills to level", "~" .. Comma(math.ceil(need / (s.killXP / s.kills)))) end
            local rested = GetXPExhaustion and GetXPExhaustion()
            if rested and rested > 0 then TipLine("Rested XP", Comma(rested)) end
        end
        if (s.levels or 0) > 0 then TipLine("Levels gained", s.levels) end
    elseif k == "coin" then
        TipTitle("Coin looted", "Coin you looted yourself, including your share of group loot. Quest rewards, vendor sales, the auction house and mail don't count.")
        TipLine("Per hour", Money(PerHour(s.coin)))
        local top = Top(s.src.coin, 3)
        if #top > 0 then
            GameTooltip:AddLine(" "); GameTooltip:AddLine("Most coin from", 1, 0.82, 0)
            for _, e in ipairs(top) do TipLine(e.name, Money(e.v)) end
        end
    elseif k == "loot" then
        TipTitle("Loot (vendor)", "What the items you looted would sell for at a vendor. The number in brackets is how many items.")
        TipLine("Items", Comma(s.items))
        for q = 0, 5 do
            if s.qn[q] then TipLine(QualityName(q) .. "  |cff999999x" .. s.qn[q] .. "|r", Money(s.q[q] or 0)) end
        end
        if #s.best > 0 then
            GameTooltip:AddLine(" "); GameTooltip:AddLine("Best drops", 1, 0.82, 0)
            for _, b in ipairs(s.best) do TipLine(b.link, Money(b.v)) end
        end
    elseif k == "rep" then
        TipTitle("Reputation", "Reputation gained (or lost) with each faction.")
        local list = RepList(s)
        if #list == 0 then GameTooltip:AddLine("No changes yet.", 0.6, 0.6, 0.6) end
        for _, e in ipairs(list) do
            local standing = IsLive() and FactionStanding(e.name)
            TipLine(e.name, Signed(e.v) .. (standing and ("  " .. standing) or ""))
        end
    elseif k == "pvp" then
        TipTitle("PvP", "Honorable kills (HK), estimated honor, killing blows (KB) and deaths. Honor is the game's own estimate; the final weekly honor can differ.")
        TipLine("Honorable kills", Comma(s.hk))
        TipLine("Honor (estimated)", Comma(s.honor))
        TipLine("Killing blows", Comma(s.kb))
        TipLine("Deaths", Comma(s.deaths))
        if s.deaths > 0 then TipLine("KB per death", string.format("%.1f", s.kb / s.deaths)) end
        if s.wins + s.losses > 0 then TipLine("Battlegrounds won / lost", s.wins .. " / " .. s.losses) end
        if s.result then TipLine("Result", s.result) end
        if IsLive() then TipLine("Rank", RankText()) end
    elseif k == "gather" then
        TipTitle("Gathering", "What you got from mining, herbalism, skinning and fishing. The value is what it sells for at a vendor; the number in brackets is how many items.")
        local any = false
        for prof, g in pairs(s.gather) do
            any = true
            GameTooltip:AddLine(" ")
            GameTooltip:AddDoubleLine(prof, g.n .. " items  " .. Money(g.v), 0.3, 0.8, 0.75, 1, 1, 1)
            local list = GatherItems(s, prof)
            for i = 1, math.min(5, #list) do TipLine("  " .. list[i].name, "x" .. list[i].v) end
        end
        if not any then GameTooltip:AddLine("Nothing gathered yet.", 0.6, 0.6, 0.6) end
    elseif k == "skills" then
        TipTitle("Skill-ups", "Skill points gained in professions, weapon skills and the like (Engineering 210 > 225 counts as +15).")
        local sk = SkillList(s)
        if #sk == 0 then GameTooltip:AddLine("None yet.", 0.6, 0.6, 0.6) end
        for _, e in ipairs(sk) do TipLine(e.name, "+" .. e.v) end
    elseif k == "total" then
        TipTitle("Total", "Coin looted plus the vendor value of your loot. Auction house prices aren't included.")
        TipLine("Per hour", Money(PerHour(s.coin + s.loot)))
        TipLine("Coin looted", Money(s.coin))
        TipLine("Loot (vendor)", Money(s.loot))
    end
    if k ~= "time" then
        GameTooltip:AddLine(db.expanded == k and "Click to close the source list." or "Click to see where it came from.", 0.6, 0.6, 0.6)
    end
    GameTooltip:Show()
end

------------------------------------------------------------------------
-- main window (Details!-like: title bar with buttons, one bar per stat)
------------------------------------------------------------------------
local ROWS = {
    { key = "time",  label = "Time",          color = { 0.30, 0.65, 1.00 } },
    { key = "xp",    label = "XP",            color = { 0.62, 0.45, 1.00 } },
    { key = "coin",  label = "Coin looted",   color = { 1.00, 0.82, 0.00 } },
    { key = "loot",  label = "Loot (vendor)", color = { 0.30, 0.85, 0.35 } },
    { key = "total", label = "Total",         color = { 0.90, 0.90, 0.90 } },
    { key = "skills", label = "Skill-ups",    color = { 0.95, 0.55, 0.25 } },
    { key = "gather", label = "Gathering",    color = { 0.30, 0.80, 0.75 } },
    { key = "pvp",    label = "PvP",          color = { 0.90, 0.25, 0.25 } },
    { key = "rep",    label = "Reputation",   color = { 0.35, 0.75, 0.95 } },
}

local function Rate(text)
    return db.perHour and ("  |cff999999" .. text .. "/hr|r") or ""
end

-- the source list under a clicked row
local subRows, laidOutSubs = {}, 0
local Layout

local function SubList()
    local k = db.expanded
    if db.collapsed or not k or not db.rows[k] or not s then return {} end
    if k == "xp" then return Top(s.src.xp, SUB_ROWS, OtherXP(s)) end
    if k == "coin" then return Top(s.src.coin, SUB_ROWS) end
    if k == "loot" then return Top(s.src.loot, SUB_ROWS) end
    if k == "total" then return Top(GoldBySource(s), SUB_ROWS) end
    if k == "rep" then
        local list = RepList(s)
        for i = #list, SUB_ROWS + 1, -1 do list[i] = nil end
        return list
    end
    if k == "gather" then
        local list = GatherItems(s)
        for i = #list, SUB_ROWS + 1, -1 do list[i] = nil end
        return list
    end
    if k == "skills" then
        local list = SkillList(s)
        for i = #list, SUB_ROWS + 1, -1 do list[i] = nil end
        return list
    end
    return {}
end

local function TimeToLevel()
    if not (IsLive() and db.showETA) or UnitLevel("player") >= MaxLevel() then return nil end
    local rate = PerHour(s.xp)
    if rate <= 0 then return nil end
    return (UnitXPMax("player") - UnitXP("player")) / rate * 3600
end

Render = function()
    if frame and s and frame:IsShown() then
        local paused = IsLive() and db.session.paused
        local total = s.coin + s.loot
        if titleText then
            local v = db.view
            if db.collapsed then
                titleText:SetText(Clock(s.elapsed) .. (paused and " |cffff5555II|r" or "") .. "   " .. Money(total, true)
                    .. (v ~= "session" and ("  |cff888888" .. SegmentName(v) .. "|r") or ""))
            elseif v == "session" then
                titleText:SetText(db.run and not db.run.outsideSince and ("Session  |cff66ccff(" .. db.run.name .. ")|r") or "Session")
            elseif v == "run" then titleText:SetText("|cff66ccff" .. s.name .. "|r")
            else titleText:SetText("|cffbbbbbb" .. SegmentName(v) .. "  " .. Dur(s.elapsed) .. "|r") end
        end
        if not db.collapsed then
            local eta = TimeToLevel()
            local v = {
                time  = Clock(s.elapsed) .. (paused and " |cffff5555II|r" or ""),
                xp    = Comma(s.xp) .. Rate(Short(PerHour(s.xp))) .. (eta and ("  |cff999999lvl " .. Dur(eta) .. "|r") or ""),
                coin  = Money(s.coin) .. Rate(Money(PerHour(s.coin), true)),
                loot  = Money(s.loot) .. "  |cff999999(" .. s.items .. ")|r",
                total = Money(total) .. Rate(Money(PerHour(total), true)),
                pvp = PvPText(s, IsLive()),
                rep = (function()
                    local list = RepList(s)
                    if #list == 0 then return "|cff888888none yet|r" end
                    local total = 0
                    for _, e in ipairs(list) do total = total + e.v end
                    return Signed(total) .. "  |cff999999(" .. #list .. (#list == 1 and " faction)" or " factions)") .. "|r"
                end)(),
                gather = (function()
                    local n, gv = GatherTotals(s)
                    if n == 0 then return "|cff888888none yet|r" end
                    return Money(gv, true) .. "  |cff999999(" .. n .. ")|r"
                end)(),
                skills = (function()
                    local g, n = SkillTotal(s)
                    if n == 0 then return "|cff888888none yet|r" end
                    return "+" .. g .. "  |cff999999(" .. n .. (n == 1 and " skill)" or " skills)") .. "|r"
                end)(),
            }
            local rested = IsLive() and GetXPExhaustion and (GetXPExhaustion() or 0) > 0
            for _, r in ipairs(rows) do
                r.value:SetText(v[r.key])
                if r.key == "xp" then r.label:SetText(rested and "XP |cff4da6ffrested|r" or "XP") end
            end

            local list = SubList()
            local want = db.expanded and db.rows[db.expanded] and math.max(1, #list) or 0
            if want ~= laidOutSubs then Layout(); return end
            local money = db.expanded ~= "xp" and db.expanded ~= "skills" and db.expanded ~= "gather" and db.expanded ~= "rep"
            local whole = (db.expanded == "xp" and s.xp) or (db.expanded == "coin" and s.coin)
                or (db.expanded == "loot" and s.loot) or (db.expanded == "skills" and SkillTotal(s))
                or (db.expanded == "gather" and GatherTotals(s))
                or (db.expanded == "rep" and 0) or total
            local top = list[1] and list[1].v or 0
            for i = 1, laidOutSubs do
                local sr, e = subRows[i], list[i]
                if e then
                    sr.label:SetText(e.name)
                    local pct = whole > 0 and string.format("  |cff999999%d%%|r", math.floor(e.v / whole * 100 + 0.5)) or ""
                    if e.skill then sr.value:SetText("+" .. e.v)
                    elseif e.rep then sr.value:SetText(Signed(e.v))
                    elseif e.gathered then sr.value:SetText("x" .. e.v .. pct)
                    else sr.value:SetText((money and Money(e.v, true) or Short(e.v)) .. pct) end
                    sr.fill:SetWidth(math.max(1, (sr:GetWidth() or 200) * (top > 0 and e.v / top or 0)))
                    sr.fill:Show()
                else
                    sr.label:SetText("|cff888888Nothing yet|r"); sr.value:SetText(""); sr.fill:Hide()
                end
            end
        end
        if pauseBtn then pauseBtn.text:SetText(db.session.paused and ">" or "II") end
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
    local subs = (db.expanded and db.rows[db.expanded]) and math.max(1, #SubList()) or 0
    laidOutSubs = 0
    for _, sr in ipairs(subRows) do sr:Hide() end
    if db.collapsed then
        for _, r in ipairs(rows) do r:Hide() end
        y = TITLE_H
    else
        for _, r in ipairs(rows) do
            if db.rows[r.key] then
                r:ClearAllPoints()
                r:SetPoint("TOPLEFT", 1, -y)
                r:SetPoint("TOPRIGHT", -1, -y)
                r:Show()
                y = y + ROW_H + 1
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
    frame:SetHeight(y)
    ScaleWindow(frame)
    if srcFrame then ScaleWindow(srcFrame); srcFrame.bg:SetColorTexture(0.05, 0.05, 0.06, db.alpha) end
    if graphFrame then ScaleWindow(graphFrame); graphFrame.bg:SetColorTexture(0.05, 0.05, 0.06, math.max(db.alpha, 0.6)) end
    SnapFrame()
    bg:SetColorTexture(0.05, 0.05, 0.06, db.alpha)
    Render()
end

-- tip: a string, or a function returning title and description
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
        if type(tip) == "function" then TipTitle(tip()) else TipTitle(tip) end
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
local function Draggable(child, win)
    child:EnableMouse(true)
    child:RegisterForDrag("LeftButton")
    child:SetScript("OnDragStart", function(self)
        if not db.locked then self.dragging = true; win:StartMoving() end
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

local function RefreshLock()
    if lockBtn and lockBtn.lockParts then
        local p, locked = lockBtn.lockParts, db.locked
        -- locked: both legs sit on the body. unlocked: the right leg is taller and the left leg floats above the body.
        PixelSize(p.right, 1, locked and 4 or 6)
        p.left:ClearAllPoints()
        PixelPoint(p.left, "BOTTOMLEFT", p.body, "TOPLEFT", 1, locked and 0 or 2)
        local r, g, bl = 1, 0.82, 0              -- unlocked: yellow
        if locked then r, g, bl = 1, 0.25, 0.25 end -- locked: red
        for _, t in ipairs(p.all) do t:SetColorTexture(r, g, bl, 1) end
    end
    if lockCheck then lockCheck:SetChecked(db.locked) end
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
    ses.ended = time()
    ses.paused, ses.afkPaused = nil, nil
    table.insert(db.sessions, 1, ses)
    ShiftView("p")
end

local function Reset()
    ArchiveSession(); NewSession(); print(TAG .. "session reset. The old one is in the list under the window title.")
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
    text = "Delete all saved dungeon runs and past sessions?\nYour current session isn't touched.",
    button1 = YES or "Yes",
    button2 = NO or "No",
    OnAccept = function()
        wipe(db.history)
        wipe(db.sessions)
        SetView(db.view)
        print(TAG .. "history cleared.")
    end,
    timeout = 0,
    whileDead = true,
    hideOnEscape = true,
    preferredIndex = 3,
}

local function ConfirmReset()
    StaticPopup_Show("SIMPLESESSIONTRACKER_RESET")
end

local function BuildFrame()
    frame = CreateFrame("Frame", "SimpleSessionTrackerFrame", UIParent)
    frame:SetWidth(WIDTH)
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
        function() db.session.paused = not db.session.paused; db.session.afkPaused = nil; Render() end, -42)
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
    tb:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        TipTitle("Showing: " .. SegmentName(db.view), "Click to switch between the whole session, past sessions and your dungeon runs."
            .. (db.recordDungeons and "" or " Turn on \"Record dungeon runs\" in settings to save runs."))
        GameTooltip:AddLine(db.collapsed and "Double-click to show all rows again." or "Double-click to shrink the window to one line.", 0.6, 0.6, 0.6, true)
        GameTooltip:Show()
    end)
    tb:SetScript("OnLeave", function() GameTooltip:Hide() end)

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
        r.key = def.key
        r.color = def.color
        Draggable(r, frame)
        r:SetScript("OnEnter", RowTip)
        r:SetScript("OnLeave", function() GameTooltip:Hide() end)
        -- click a row (not Time) to list where that XP or gold came from
        r:SetScript("OnMouseUp", function(self, button)
            if self.dragging then self.dragging = nil; return end
            if button ~= "LeftButton" or self.key == "time" then return end
            db.expanded = (db.expanded ~= self.key) and self.key or nil
            Layout()
            if GameTooltip:IsOwned(self) then RowTip(self) end
        end)
        rows[#rows + 1] = r
    end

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
        sr:Hide()
        subRows[i] = sr
    end

    frame:ClearAllPoints()
    local p = db.pos
    if p then frame:SetPoint(p[1], UIParent, p[2] or p[1], p[3], p[4])
    else frame:SetPoint("RIGHT", UIParent, "RIGHT", -40, -120) end
    Layout()
    SetView(db.view)
    if db.hidden then frame:Hide() end
end

------------------------------------------------------------------------
-- session / dungeon run list (click the title), like Details! segments
------------------------------------------------------------------------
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
            if not self.seg then return end
            GameTooltip:SetOwner(self, "ANCHOR_NONE")
            local x = menu:GetCenter()
            if x and x > UIParent:GetWidth() / 2 then GameTooltip:SetPoint("TOPRIGHT", menu, "TOPLEFT", -4, 0)
            else GameTooltip:SetPoint("TOPLEFT", menu, "TOPRIGHT", 4, 0) end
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

local function FillMenu()
    local list = {}
    local function Add(e) list[#list + 1] = e end
    local function Mark(v) return db.view == v and "|cffffd100> |r" or "" end

    Add({ text = Mark("session") .. "Current session", right = Dur(db.session.elapsed), view = "session", seg = db.session })
    if db.run then
        Add({ text = Mark("run") .. "|cff66ccffNow: " .. db.run.name .. "|r", right = Dur(db.run.elapsed), view = "run", seg = db.run })
    end
    if not db.recordDungeons then
        Add({ text = "|cff888888Dungeon runs are off (settings)|r" })
    end
    menu.runPage = math.min(menu.runPage or 0, math.max(0, math.ceil(#db.history / PAGE) - 1))
    menu.sesPage = math.min(menu.sesPage or 0, math.max(0, math.ceil(#db.sessions / PAGE) - 1))
    local function Pager(count, key, what)
        local page = menu[key]
        local first, last = page * PAGE + 1, math.min(count, (page + 1) * PAGE)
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
    if #db.history > 0 or #db.sessions > 0 then
        Add({ text = "|cffff6666Delete history|r", clear = true })
    end

    local y = -4
    for i, e in ipairs(list) do
        local b = MenuItem(i)
        b:ClearAllPoints()
        b:SetPoint("TOPLEFT", 2, y); b:SetPoint("TOPRIGHT", -2, y)
        b.l:SetText(e.text); b.r:SetText(e.right or "")
        b.seg = e.seg
        local clickable = e.view or e.clear or e.action or e.page
        b:EnableMouse(clickable and true or false)
        b:SetScript("OnClick", function()
            if e.page then -- older / newer: stay open
                menu[e.page[1]] = math.max(0, (menu[e.page[1]] or 0) + e.page[2])
                FillMenu()
                return
            end
            menu:Hide()
            if e.clear then StaticPopup_Show("SIMPLESESSIONTRACKER_CLEARRUNS")
            elseif e.action then e.action()
            else SetView(e.view) end
        end)
        b:Show()
        y = y - 16
    end
    for i = #list + 1, #(menu.items or {}) do menu.items[i]:Hide() end
    menu:SetSize(WIDTH, -y + 4)
end

ToggleMenu = function()
    if not menu then BuildMenu() end
    if menu:IsShown() then menu:Hide(); return end
    FillMenu()
    menu:ClearAllPoints()
    menu:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, -TITLE_H)
    menu:Show()
end

------------------------------------------------------------------------
-- sources window: Details!-style bars of which mobs give the most XP or gold
------------------------------------------------------------------------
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
        TipLine("Coin", Money(s.src.coin[e.name] or 0))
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
    if e.other then
        GameTooltip:AddLine("XP that didn't come from a kill: quest turn-ins, discovering places and the like.", 0.8, 0.8, 0.8, true)
    elseif e.name == SRC_GROUP then
        GameTooltip:AddLine("Your share of coin another group member looted.", 0.8, 0.8, 0.8, true)
    elseif e.name == SRC_OBJECT then
        GameTooltip:AddLine("Chests, mining and herb nodes, fishing and other world objects.", 0.8, 0.8, 0.8, true)
    elseif e.name == SRC_ITEM then
        GameTooltip:AddLine("Things you opened from your bags, like clams and lockboxes.", 0.8, 0.8, 0.8, true)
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

    TitleButton(title, "X", { "Hide sources", "Turn it back on in settings or with /sst sources." }, function() SetSourcesShown(false) end, -2)
    f.goldBtn = TitleButton(title, "G", { "Gold sources", "Coin looted plus the vendor value of items, by mob or source." },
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
            b.value:SetText((mode == "gold" and Money(e.v, true) or Short(e.v)) .. pct)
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

------------------------------------------------------------------------
-- dungeon runs: recorded alongside the session while you're inside a dungeon or raid
------------------------------------------------------------------------
FinishRun = function()
    local run = db.run
    if not run then return end
    db.run = nil
    run.ended = time()
    run.outsideSince = nil
    local saved = run.elapsed >= 30
    if saved then
        table.insert(db.history, 1, run)
        print(TAG .. "saved " .. (run.pvp and "battleground" or "dungeon run") .. ": " .. run.name .. (run.result and (" (" .. run.result .. ", ") or " (") .. Dur(run.elapsed) .. "). Click the window title to see it.")
    end
    if db.view == "run" then
        db.view = "session" -- back to the whole session; the run is in the list
    elseif saved then
        ShiftView("h")
    end
    SetView(db.view)
end

local function CheckZone()
    if not (db.recordDungeons or db.recordPvP) then return end
    local inInstance, kind = IsInInstance()
    local run = db.run
    local pvpZone = kind == "pvp" or kind == "arena"
    if inInstance and ((db.recordDungeons and (kind == "party" or kind == "raid")) or (db.recordPvP and pvpZone)) then
        local name, _, _, _, _, _, _, id = GetInstanceInfo()
        if run and run.id == id then
            run.outsideSince = nil -- back from a corpse run, or logged back in inside
        else
            if run then FinishRun() end
            db.run = NewSegment(name or "Dungeon")
            db.run.id = id
            db.run.pvp = pvpZone or nil
            print(TAG .. "recording " .. (pvpZone and "battleground: " or "dungeon run: ") .. db.run.name .. ". Your whole session keeps counting too.")
            if db.view == "session" then db.view = "run" end -- show the run while you're in it
        end
    elseif run and not run.outsideSince then
        if UnitIsDeadOrGhost("player") then
            run.outsideSince = time() -- died and released: keep the run open for the corpse run
        else
            FinishRun()
        end
    end
    SetView(db.view)
end

------------------------------------------------------------------------
-- daily graph: one bar per day for the last two weeks
------------------------------------------------------------------------
local METRICS = {
    xp   = { label = "XP",   color = { 0.62, 0.45, 1.00 }, get = function(d) return d.xp end,
             fmt = function(v) return Short(v) end },
    gold = { label = "Gold", color = { 1.00, 0.82, 0.00 }, get = function(d) return d.coin + d.loot end,
             fmt = function(v) return Money(v, true) end },
    time = { label = "Time", color = { 0.30, 0.65, 1.00 }, get = function(d) return d.elapsed end,
             fmt = function(v) return Dur(v) end },
}

local function GraphValue(d, metric)
    if not d then return 0 end
    local v = METRICS[metric].get(d)
    if db.graph.perHour and metric ~= "time" then v = PerHourOf(d, v) end
    return v
end

local function BuildGraph()
    local f = CreateFrame("Frame", "SimpleSessionTrackerDaily", UIParent)
    graphFrame = f
    f:SetSize(340, 170)
    f:SetScale(db.scale)
    f:SetFrameStrata("MEDIUM")
    f:SetClampedToScreen(true)
    f:SetMovable(true)
    Draggable(f, f)
    f:SetScript("OnHide", function() db.graph.show = false end)
    f.bg = f:CreateTexture(nil, "BACKGROUND")
    f.bg:SetAllPoints(); f.bg:SetColorTexture(0.05, 0.05, 0.06, math.max(db.alpha, 0.6))

    local title = CreateFrame("Frame", nil, f)
    title:SetPoint("TOPLEFT"); title:SetPoint("TOPRIGHT"); title:SetHeight(TITLE_H)
    local tbg = title:CreateTexture(nil, "ARTWORK")
    tbg:SetAllPoints(); tbg:SetColorTexture(0.12, 0.12, 0.14, 0.95)
    Draggable(title, f)
    f.title = title:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    f.title:SetPoint("LEFT", 6, 0)

    TitleButton(title, "X", { "Close", "Open it again from the title list, settings, or /sst days." }, function() SetGraphShown(false) end, -2)
    f.rateBtn = TitleButton(title, "/h", { "Per hour", "Show XP and gold per hour played that day instead of the day's total." },
        function() db.graph.perHour = not db.graph.perHour; RenderGraph() end, -22)
    f.btns = {}
    f.btns.time = TitleButton(title, "T", { "Time played", "Hours played each day." }, function() db.graph.metric = "time"; RenderGraph() end, -46)
    f.btns.gold = TitleButton(title, "G", { "Gold", "Coin looted plus vendor value of loot, each day." }, function() db.graph.metric = "gold"; RenderGraph() end, -66)
    f.btns.xp = TitleButton(title, "XP", { "XP", "XP gained each day." }, function() db.graph.metric = "xp"; RenderGraph() end, -86)
    f.newer = TitleButton(title, ">", { "Newer", "Move forward two weeks." },
        function() db.graph.offset = math.max(0, (db.graph.offset or 0) - GRAPH_DAYS); RenderGraph() end, -110)
    f.older = TitleButton(title, "<", { "Older", "Go back two weeks. Every day is kept." },
        function() db.graph.offset = (db.graph.offset or 0) + GRAPH_DAYS; RenderGraph() end, -128)

    f.maxText = f:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    f.maxText:SetPoint("TOPLEFT", 6, -(TITLE_H + 4))
    f.sumText = f:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    f.sumText:SetPoint("TOPRIGHT", -6, -(TITLE_H + 4))

    local left, right, top, bottom = 6, 6, TITLE_H + 20, 16
    local plotW = 340 - left - right
    local colW = plotW / GRAPH_DAYS
    local plotH = 170 - top - bottom
    f.plotH = plotH
    local axis = f:CreateTexture(nil, "ARTWORK")
    axis:SetPoint("BOTTOMLEFT", left, bottom); axis:SetPoint("BOTTOMRIGHT", -right, bottom)
    axis:SetHeight(1); axis:SetColorTexture(1, 1, 1, 0.2)

    f.cols = {}
    for i = 1, GRAPH_DAYS do
        local c = CreateFrame("Button", nil, f)
        c:SetSize(colW, plotH + bottom)
        c:SetPoint("BOTTOMLEFT", left + (i - 1) * colW, 0)
        c.bar = c:CreateTexture(nil, "ARTWORK")
        c.bar:SetPoint("BOTTOMLEFT", 2, bottom); c.bar:SetPoint("BOTTOMRIGHT", -2, bottom)
        c.day = c:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
        c.day:SetPoint("BOTTOM", 0, 3)
        local hl = c:CreateTexture(nil, "HIGHLIGHT")
        hl:SetPoint("TOPLEFT", 0, 0); hl:SetPoint("BOTTOMRIGHT", 0, bottom)
        hl:SetColorTexture(1, 1, 1, 0.08)
        c:RegisterForDrag("LeftButton")
        c:SetScript("OnDragStart", function() if not db.locked then f:StartMoving() end end)
        c:SetScript("OnDragStop", function() SavePos(f) end)
        c:SetScript("OnEnter", function(self)
            Anchor(self)
            local d = db.days[self.key]
            if not d then
                TipTitle(DayLabel(self.key), "Nothing recorded this day.")
            else
                SegmentTip(d)
                GameTooltip:AddLine(" "); GameTooltip:AddLine("Click to show this day in the main window.", 0.6, 0.6, 0.6)
            end
            GameTooltip:Show()
        end)
        c:SetScript("OnLeave", function() GameTooltip:Hide() end)
        c:SetScript("OnClick", function(self)
            if db.days[self.key] then SetShown(true); SetView("d:" .. self.key) end
        end)
        f.cols[i] = c
    end

    f:ClearAllPoints()
    local p = db.graph.pos
    if p then f:SetPoint(p[1], UIParent, p[2] or p[1], p[3], p[4]) else f:SetPoint("CENTER") end
    db.graph.pos = SnapWindow(f) or db.graph.pos
end

RenderGraph = function()
    local f = graphFrame
    if not (f and f:IsShown()) then return end
    local metric = METRICS[db.graph.metric] and db.graph.metric or "gold"
    local m = METRICS[metric]
    local rate = db.graph.perHour and metric ~= "time"
    local offset = db.graph.offset or 0
    local now = time() - offset * 86400
    f.title:SetText(m.label .. (rate and "/hr" or "") .. "  |cff999999" .. date("%b %d", now - (GRAPH_DAYS - 1) * 86400) .. " - " .. date("%b %d", now) .. "|r")
    f.newer.text:SetTextColor(offset > 0 and 1 or 0.35, offset > 0 and 0.82 or 0.35, offset > 0 and 0 or 0.35)
    for k, b in pairs(f.btns) do
        local on = k == metric
        b.text:SetTextColor(on and 1 or 0.5, on and 0.82 or 0.5, on and 0 or 0.5)
    end
    f.rateBtn.text:SetTextColor(rate and 1 or 0.5, rate and 0.82 or 0.5, rate and 0 or 0.5)

    local keys, vals, maxV, sum, played = {}, {}, 0, 0, 0
    for i = 1, GRAPH_DAYS do
        local key = date("%Y-%m-%d", now - (GRAPH_DAYS - i) * 86400)
        keys[i] = key
        local v = GraphValue(db.days[key], metric)
        vals[i] = v
        if v > maxV then maxV = v end
        if db.days[key] then
            sum = sum + (rate and 0 or v)
            if db.days[key].elapsed >= 60 then played = played + 1 end
        end
    end
    f.maxText:SetText(maxV > 0 and ("best day: " .. m.fmt(maxV)) or "nothing recorded yet")
    f.sumText:SetText(rate and (played .. " days played") or ("14-day total: " .. m.fmt(sum)))
    local today = date("%Y-%m-%d")
    for i, c in ipairs(f.cols) do
        c.key = keys[i]
        local h = maxV > 0 and math.floor(f.plotH * vals[i] / maxV + 0.5) or 0
        if h < 1 then c.bar:Hide() else
            c.bar:SetHeight(h)
            c.bar:SetColorTexture(m.color[1], m.color[2], m.color[3], keys[i] == today and 0.9 or 0.55)
            c.bar:Show()
        end
        c.day:SetText((keys[i] == today and "|cffffffff" or "") .. tonumber(keys[i]:sub(9, 10)) .. (keys[i] == today and "|r" or ""))
    end
end

SetGraphShown = function(show)
    if show then
        if not graphFrame then BuildGraph() end
        db.graph.show = true
        graphFrame:Show(); RenderGraph()
    elseif graphFrame then
        graphFrame:Hide()
    end
end

------------------------------------------------------------------------
-- minimap button (no libraries)
------------------------------------------------------------------------
local atan2 = math.atan2 or atan2

local function PlaceMinimapButton()
    local a = math.rad(db.minimap.angle or 220)
    local r = (Minimap:GetWidth() / 2) + 10
    minimapBtn:ClearAllPoints()
    minimapBtn:SetPoint("CENTER", Minimap, "CENTER", math.cos(a) * r, math.sin(a) * r)
end

local function BuildMinimapButton()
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
        TipLine("Time", Clock(ses.elapsed))
        TipLine("XP", Comma(ses.xp))
        TipLine("Coin + loot", Money(ses.coin + ses.loot))
        if db.run then TipLine("Dungeon run", db.run.name .. "  " .. Dur(db.run.elapsed)) end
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

------------------------------------------------------------------------
-- settings window
------------------------------------------------------------------------
local function Checkbox(parent, label, y, get, set, tip, x)
    local cb = CreateFrame("CheckButton", nil, parent, "UICheckButtonTemplate")
    cb:SetSize(24, 24)
    cb:SetPoint("TOPLEFT", x or 14, y)
    local t = cb:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    t:SetPoint("LEFT", cb, "RIGHT", 4, 0); t:SetText(label)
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

local function Slider(parent, label, y, minV, maxV, step, get, set, fmt)
    local t = parent:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    t:SetPoint("TOPLEFT", 18, y)
    local sl = CreateFrame("Slider", nil, parent)
    sl:SetOrientation("HORIZONTAL")
    sl:SetSize(220, 16)
    sl:SetPoint("TOPLEFT", 18, y - 18)
    sl:SetMinMaxValues(minV, maxV)
    sl:SetValueStep(step)
    if sl.SetObeyStepOnDrag then sl:SetObeyStepOnDrag(true) end
    local track = sl:CreateTexture(nil, "BACKGROUND")
    track:SetPoint("LEFT"); track:SetPoint("RIGHT"); track:SetHeight(6)
    track:SetColorTexture(0.25, 0.25, 0.28, 1)
    sl:SetThumbTexture("Interface\\Buttons\\UI-SliderBar-Button-Horizontal")
    sl:EnableMouse(true)
    local function Label(v) t:SetText(label .. ":  |cffffffff" .. string.format(fmt, v) .. "|r") end
    sl:SetScript("OnShow", function(self) self:SetValue(get()); Label(get()) end)
    sl:SetScript("OnValueChanged", function(_, v)
        v = math.floor(v / step + 0.5) * step
        set(v); Label(v)
    end)
    return sl
end

local function BuildOptions()
    local o = CreateFrame("Frame", "SimpleSessionTrackerOptions", UIParent)
    options = o
    o:SetSize(540, 400)
    o:SetPoint("CENTER")
    o:SetFrameStrata("DIALOG")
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
    -- a flat X like the other windows' buttons (not added to Blizzard's Esc list: that taints the game's Esc handling)
    local headBar = CreateFrame("Frame", nil, o)
    headBar:SetPoint("TOPLEFT"); headBar:SetPoint("TOPRIGHT"); headBar:SetHeight(26)
    TitleButton(headBar, "X", { "Close settings", "Open them again with the gear button, a right-click on the minimap button, or /sst options." },
        function() o:Hide() end, -4)

    local y, x = -36, 14
    local function Section(text)
        local h = o:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        h:SetPoint("TOPLEFT", x, y); h:SetText(text)
        y = y - 16
    end
    local function Box(label, get, set, tip, indent)
        local cb = Checkbox(o, label, y, get, set, tip, x + (indent or 0))
        y = y - 24
        return cb
    end
    local function RowBox(key, label, tip)
        return Box(label, function() return db.rows[key] end, function(v) db.rows[key] = v; Layout() end, tip)
    end

    -- left column: rows and the window
    Section("Rows")
    for _, def in ipairs(ROWS) do
        if def.key ~= "pvp" and def.key ~= "rep" then RowBox(def.key, def.label) end
    end
    y = y - 6
    Section("Window")
    Box("Show per-hour rates", function() return db.perHour end, function(v) db.perHour = v; Render() end,
        "Adds rates like 87.0k/hr next to XP, coin and total.")
    lockCheck = Box("Lock window position", function() return db.locked end, SetLocked,
        "Stops the windows being dragged by accident. Same as the padlock in the title bar.")
    Box("Show minimap button", function() return db.minimap.show end, function(v)
        db.minimap.show = v
        if v then minimapBtn:Show() else minimapBtn:Hide() end
    end, "Left-click shows or hides the window, right-click opens settings, shift-click resets. /sst minimap brings it back.")
    y = y - 6
    Slider(o, "Size", y, 0.5, 2, 0.05, function() return db.scale end, function(v) db.scale = v; Layout() end, "%.2f"); y = y - 44
    Slider(o, "Background opacity", y, 0, 1, 0.05, function() return db.alpha end, function(v)
        db.alpha = v; bg:SetColorTexture(0.05, 0.05, 0.06, v)
        if srcFrame then srcFrame.bg:SetColorTexture(0.05, 0.05, 0.06, v) end
    end, "%.2f"); y = y - 46
    local leftY = y

    -- right column: what gets tracked
    x, y = 284, -36
    Section("Tracking")
    Box("Reset session on login", function() return db.resetOnLogin end, function(v) db.resetOnLogin = v end,
        "Start a fresh session each time you log in to this character. A /reload never resets it. Off: the session keeps going until you press Reset.")
    Box("Record dungeon runs", function() return db.recordDungeons end, function(v)
        db.recordDungeons = v
        if v then CheckZone() elseif db.run and not db.run.pvp then FinishRun() end
    end, "Track each dungeon or raid run on its own (time, XP, coin, loot, kills) while the whole session keeps counting too. Runs are saved when you leave; click the window's title to see them.")
    Box("Show sources window", function() return db.sources.show end, function(v) SetSourcesShown(v) end,
        "A second window with Details-style bars: which mobs give you the most XP or gold.")
    Box("Pause while AFK", function() return db.afkPause end, function(v) db.afkPause = v end,
        "Pauses the timer when you go AFK and starts it again when you're back, so your per-hour rates stay honest. The game marks you AFK after about 5 minutes idle.")
    Box("Show time to level", function() return db.showETA end, function(v) db.showETA = v; Render() end,
        "Adds \"lvl 42m\" to the XP row: how long to your next level at your current XP per hour.")
    y = y - 6
    Section("PvP")
    RowBox("pvp", "Show PvP row", "Adds a PvP row to the window. Pick what it shows below; hovering the row always shows everything.")
    local function PvPOpt(label, key, tip)
        Box(label, function() return db.pvpShow[key] end, function(v) db.pvpShow[key] = v; Render() end, tip, 18)
    end
    PvPOpt("Honorable kills", "hk", "Kills that gave honor (HK).")
    PvPOpt("Honor", "honor", "Estimated honor from kills and bonus honor. The final weekly honor can differ.")
    PvPOpt("Killing blows", "kb", "Players you landed the killing blow on (KB).")
    PvPOpt("Deaths", "deaths", "How many times you died (D).")
    PvPOpt("Battlegrounds won / lost", "wl", "Shown as wins-losses, e.g. 3-1. Needs \"Record battlegrounds\".")
    PvPOpt("Rank", "rank", "Your current PvP rank. Hover the row for progress to the next one.")
    Box("Record battlegrounds", function() return db.recordPvP end, function(v)
        db.recordPvP = v
        if v then CheckZone() elseif db.run and db.run.pvp then FinishRun() end
    end, "Track each battleground or arena on its own (honor, kills, deaths, win or loss) while the whole session keeps counting too. Saved runs show W or L in the list under the window title.")
    y = y - 6
    Section("Reputation")
    RowBox("rep", "Show reputation row", "Adds a row with reputation gained per faction. Hover it for each faction and your current standing; click it to list them.")
    local rightY = y

    -- buttons along the bottom
    y = math.min(leftY, rightY) - 6
    local reset = CreateFrame("Button", nil, o, "UIPanelButtonTemplate")
    reset:SetSize(160, 22); reset:SetPoint("TOPLEFT", 14, y)
    reset:SetText("Reset session")
    reset:SetScript("OnClick", ConfirmReset)
    local show = CreateFrame("Button", nil, o, "UIPanelButtonTemplate")
    show:SetSize(160, 22); show:SetPoint("LEFT", reset, "RIGHT", 10, 0)
    show:SetText("Show window")
    show:SetScript("OnClick", function() SetShown(true) end)
    local graph = CreateFrame("Button", nil, o, "UIPanelButtonTemplate")
    graph:SetSize(170, 22); graph:SetPoint("LEFT", show, "RIGHT", 10, 0)
    graph:SetText("Daily graph")
    graph:SetScript("OnClick", function() SetGraphShown(true) end)

    o:SetHeight(-y + 34)
end

ToggleOptions = function()
    if not options then BuildOptions() end
    if options:IsShown() then options:Hide() else options:Show() end
end

------------------------------------------------------------------------
-- events
------------------------------------------------------------------------
local ev = CreateFrame("Frame")
for _, e in ipairs({ "PLAYER_LOGIN", "PLAYER_LOGOUT", "PLAYER_ENTERING_WORLD", "ZONE_CHANGED_NEW_AREA",
    "PLAYER_XP_UPDATE", "CHAT_MSG_LOOT", "CHAT_MSG_MONEY", "CHAT_MSG_COMBAT_XP_GAIN",
    "LOOT_OPENED", "LOOT_CLOSED", "PLAYER_TARGET_CHANGED", "UPDATE_MOUSEOVER_UNIT", "PLAYER_FLAGS_CHANGED",
    "CHAT_MSG_SKILL", "PLAYER_LEVEL_UP", "UNIT_SPELLCAST_SUCCEEDED", "UNIT_SPELLCAST_CHANNEL_START",
    "CHAT_MSG_COMBAT_HONOR_GAIN", "PLAYER_DEAD", "COMBAT_LOG_EVENT_UNFILTERED", "UPDATE_BATTLEFIELD_STATUS",
    "CHAT_MSG_COMBAT_FACTION_CHANGE" }) do
    ev:RegisterEvent(e)
end

-- The clock runs here rather than on the window, so it keeps counting while the window is hidden.
local acc = 0
ev:SetScript("OnUpdate", function(_, dt)
    if not db then return end
    local ses = db.session
    if ses and not ses.paused then
        ses.elapsed = ses.elapsed + dt
        local run = db.run
        if run and not run.outsideSince then run.elapsed = run.elapsed + dt end
        local day = Today()
        day.elapsed = day.elapsed + dt
    end
    acc = acc + dt
    if acc >= 1 then
        acc = 0
        local run = db.run
        if run and run.outsideSince and time() - run.outsideSince > RUN_GRACE then FinishRun() end
        Render()
    end
end)

local function OnLoot(msg)
    local link, count = msg:match(LOOT_MULTI)
    if not link then link = msg:match(LOOT_ONE); count = 1 end
    if not link or not link:find("|Hitem:") then return end
    count = tonumber(count) or 1
    local itemName, _, quality, _, _, _, _, _, _, _, price = GetInfo(link)
    local value = (price or 0) * count
    local src, prof = CurrentLootSource()
    itemName = itemName or link:match("%[(.-)%]") or link
    Each(function(t)
        t.items = t.items + count
        t.loot = t.loot + value
        if quality then
            AddTo(t.q, quality, value)
            AddTo(t.qn, quality, count)
        end
        AddTo(t.src.loot, src, value)
        if prof then
            local g = t.gather[prof]
            if not g then g = { n = 0, v = 0, items = {} }; t.gather[prof] = g end
            g.n = g.n + count
            g.v = g.v + value
            AddTo(g.items, itemName, count)
        end
        if value > 0 then
            table.insert(t.best, { link = link, v = value })
            table.sort(t.best, function(a, b) return a.v > b.v end)
            while #t.best > 3 do table.remove(t.best) end
        end
    end)
end

ev:SetScript("OnEvent", function(_, event, ...)
    if event == "PLAYER_LOGIN" then
        SimpleSessionTrackerDB = SimpleSessionTrackerDB or {}
        db = SimpleSessionTrackerDB
        ApplyDefaults(db, DEFAULTS)
        if (db.defaultsVersion or 0) < 2 then -- run recording became on by default
            db.recordDungeons, db.recordPvP = true, true
            db.defaultsVersion = 2
        end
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
            for _, p in ipairs(db.sessions) do Fill(p) end
            for k, d in pairs(db.days) do Fill(d); d.day = k end
            if type(db.view) ~= "string" then db.view = "session" end
            db.session.afkPaused = nil
            lastXP, lastMaxXP = UnitXP("player"), UnitXPMax("player")
            s = db.session
        else
            NewSession()
        end
        BuildFrame()
        BuildMinimapButton()
        if db.sources.show then SetSourcesShown(true) end
        if db.graph.show then SetGraphShown(true) end
        print(TAG .. "loaded. " .. (db.hidden and "Window hidden: click the minimap button or type /sst show." or "/sst for commands."))
        return
    end
    if not db or not db.session then return end

    if event == "PLAYER_ENTERING_WORLD" then
        local isInitialLogin = ...
        if isInitialLogin and db.resetOnLogin then
            if db.run then FinishRun() end
            ArchiveSession()
            NewSession()
            print(TAG .. "new session started (reset on login is on).")
        end
        if db.run and not (db.run.pvp and db.recordPvP or not db.run.pvp and db.recordDungeons) then FinishRun() end
        CheckZone()
    elseif event == "ZONE_CHANGED_NEW_AREA" then
        CheckZone()
    elseif event == "PLAYER_LOGOUT" then
        db.lastSeen = time()
    elseif event == "PLAYER_XP_UPDATE" then
        local cur, max = UnitXP("player"), UnitXPMax("player")
        local gain
        if cur >= lastXP then gain = cur - lastXP
        else gain = (lastMaxXP - lastXP) + cur end -- leveled up
        lastXP, lastMaxXP = cur, max
        if gain > 0 then Each(function(t) t.xp = t.xp + gain end) end
    elseif event == "CHAT_MSG_COMBAT_XP_GAIN" then
        local mob, amount = (...):match(KILL_P)
        amount = tonumber(amount)
        if mob and amount then
            Each(function(t)
                t.kills = t.kills + 1
                t.killXP = t.killXP + amount
                AddTo(t.src.xp, mob, amount)
                AddTo(t.src.kills, mob, 1)
            end)
        end
    elseif event == "CHAT_MSG_MONEY" then
        -- "You loot 1 Gold, 2 Silver" or "Your share of the loot is ...": only your own coin
        local msg = ...
        local coin = CoinFromMessage(msg)
        if coin > 0 then
            local src = (msg:sub(1, #SPLIT_PREFIX) == SPLIT_PREFIX) and SRC_GROUP or CurrentLootSource()
            Each(function(t)
                t.coin = t.coin + coin
                AddTo(t.src.coin, src, coin)
            end)
        end
    elseif event == "CHAT_MSG_LOOT" then
        OnLoot((...))
    elseif event == "LOOT_OPENED" then
        FindLootSource()
    elseif event == "LOOT_CLOSED" then
        if lootSource then lootSourceTime = GetTime() end -- chat lines can arrive just after the window closes
    elseif event == "PLAYER_TARGET_CHANGED" then
        RememberUnit("target")
    elseif event == "UPDATE_MOUSEOVER_UNIT" then
        RememberUnit("mouseover")
    elseif event == "UNIT_SPELLCAST_SUCCEEDED" or event == "UNIT_SPELLCAST_CHANNEL_START" then
        local unit, _, spellID = ...
        if unit == "player" then NoteGatherCast(spellID) end
    elseif event == "COMBAT_LOG_EVENT_UNFILTERED" then
        -- only killing blows on players; everything else returns straight away
        if not CombatLogGetCurrentEventInfo then return end
        local _, sub, _, srcGUID, _, _, _, dstGUID = CombatLogGetCurrentEventInfo()
        if sub == "PARTY_KILL" and srcGUID == UnitGUID("player") and dstGUID and dstGUID:sub(1, 6) == "Player" then
            Each(function(t) t.kb = t.kb + 1 end)
        end
    elseif event == "CHAT_MSG_COMBAT_HONOR_GAIN" then
        local msg = ...
        local award = tonumber(msg:match(HONOR_AWARD_P))
        if award then
            Each(function(t) t.honor = t.honor + award end)
        else
            local pts
            if HONOR_KILL_P then pts = select(3, msg:match(HONOR_KILL_P)) end
            if not pts and HONOR_KILL_NR_P then pts = select(2, msg:match(HONOR_KILL_NR_P)) end
            pts = tonumber(pts) or tonumber(msg:match("(%d+)%D*$")) or 0
            Each(function(t) t.hk = t.hk + 1; t.honor = t.honor + pts end)
        end
    elseif event == "CHAT_MSG_COMBAT_FACTION_CHANGE" then
        local msg = ...
        local faction, amount = msg:match(REP_UP_P)
        local sign = 1
        if not faction then faction, amount = msg:match(REP_DOWN_P); sign = -1 end
        amount = tonumber(amount)
        if faction and amount then
            Each(function(t) AddTo(t.rep, faction, sign * amount) end)
        end
    elseif event == "PLAYER_DEAD" then
        Each(function(t) t.deaths = t.deaths + 1 end)
    elseif event == "UPDATE_BATTLEFIELD_STATUS" then
        -- a finished battleground: record win or loss once
        local run = db.run
        local winner = GetBattlefieldWinner and GetBattlefieldWinner()
        if winner and run and run.pvp and not run.result then
            local mine = UnitFactionGroup("player") == "Alliance" and 1 or 0
            local won = winner == mine
            run.result = won and "Win" or "Loss"
            local function Count(t) if won then t.wins = t.wins + 1 else t.losses = t.losses + 1 end end
            Count(db.session); Count(Today()); Count(run)
        end
    elseif event == "CHAT_MSG_SKILL" then
        local name, rank = (...):match(SKILL_P)
        rank = tonumber(rank)
        if name and rank then
            Each(function(t)
                local e = t.skills[name]
                if e then e.to = math.max(e.to, rank) else t.skills[name] = { from = rank - 1, to = rank } end
            end)
        end
    elseif event == "PLAYER_LEVEL_UP" then
        Each(function(t) t.levels = (t.levels or 0) + 1 end)
    elseif event == "PLAYER_FLAGS_CHANGED" then
        if ... ~= "player" then return end
        local ses = db.session
        if UnitIsAFK("player") then
            if db.afkPause and not ses.paused then
                ses.paused, ses.afkPaused = true, true
                print(TAG .. "paused while you're AFK.")
            end
        elseif ses.afkPaused then
            ses.paused, ses.afkPaused = false, nil
            print(TAG .. "welcome back: timer running again.")
        end
        Render()
    end
end)

------------------------------------------------------------------------
-- /sst report: one line to chat
------------------------------------------------------------------------
local CHANNELS = { say = "SAY", party = "PARTY", raid = "RAID", guild = "GUILD", yell = "YELL" }

local function ReportLine()
    local total = s.coin + s.loot
    local parts = {}
    if s.xp > 0 then parts[#parts + 1] = Comma(s.xp) .. " XP (" .. Short(PerHour(s.xp)) .. "/hr)" end
    parts[#parts + 1] = PlainMoney(total) .. " looted (" .. PlainMoney(PerHour(total)) .. "/hr)"
    if s.kills > 0 then parts[#parts + 1] = Comma(s.kills) .. " kills" end
    return SegmentName(db.view) .. " " .. Dur(s.elapsed) .. ": " .. table.concat(parts, ", ")
end

local function Report(where)
    local chan = CHANNELS[where or ""]
    if not chan then
        if (IsInRaid and IsInRaid()) then chan = "RAID"
        elseif (IsInGroup and IsInGroup()) or (GetNumPartyMembers and GetNumPartyMembers() > 0) then chan = "PARTY" end
    end
    local line = ReportLine()
    if not chan then
        print(TAG .. line)
        print(TAG .. "not in a group, so it's only shown to you. Post it with /sst report say or /sst report guild.")
        return
    end
    if chan == "GUILD" and IsInGuild and not IsInGuild() then print(TAG .. "you're not in a guild."); return end
    SendChatMessage(line, chan)
end

------------------------------------------------------------------------
-- slash commands
------------------------------------------------------------------------
SLASH_SIMPLESESSIONTRACKER1 = "/sst"
SLASH_SIMPLESESSIONTRACKER2 = "/simplesessiontracker"
SlashCmdList.SIMPLESESSIONTRACKER = function(input)
    if not db then return end
    local cmd, arg = (input or ""):lower():match("^(%S*)%s*(.-)$")
    if cmd == "reset" then
        Reset()
    elseif cmd == "pause" then
        db.session.paused = not db.session.paused
    elseif cmd == "lock" then
        SetLocked(not db.locked)
        print(TAG .. (db.locked and "locked." or "unlocked: drag the window to move it."))
    elseif cmd == "hide" then
        SetShown(false)
    elseif cmd == "show" then
        SetShown(true)
    elseif cmd == "options" or cmd == "config" or cmd == "settings" then
        ToggleOptions()
    elseif cmd == "runs" or cmd == "history" then
        SetShown(true); ToggleMenu()
    elseif cmd == "sources" then
        SetSourcesShown(not db.sources.show)
    elseif cmd == "days" or cmd == "daily" or cmd == "graph" then
        SetGraphShown(not db.graph.show)
    elseif cmd == "report" then
        Report(arg)
    elseif cmd == "minimap" then
        db.minimap.show = not db.minimap.show
        if db.minimap.show then minimapBtn:Show() else minimapBtn:Hide() end
    elseif cmd == "scale" and tonumber(arg) then
        db.scale = math.min(2, math.max(0.5, tonumber(arg))); Layout()
    else
        print(TAG .. "/sst reset | pause | lock | hide | show | options | runs | sources | days | report [say|party|raid|guild] | minimap | scale <0.5-2>")
    end
    Render()
end
