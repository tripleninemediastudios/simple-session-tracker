-- Simple Session Tracker: instance limits.
-- Counts the new dungeon and raid copies you enter, on all your characters, next to the game's limits.
-- What is known about them (Dec 2026):
--  * WoW Forever: "reset and enter each dungeon a maximum of 5 times per hour" (hotfix of Nov 20, 2026; 10 before).
--    No daily limit has been announced for it, and not whether it's per character or per account.
--  * WoW Classic: 5 an hour over all dungeons, and 30 a day (since 2020), dungeons and raids, not battlegrounds.
-- So this shows how many you entered, and never says you can't enter. The game's own "too many instances"
-- message is noted when it shows.
-- One copy counts once: walking back in, a corpse run or a /reload adds nothing. A dungeon you were in before is
-- taken as the same copy, unless you saw it being reset or a boss you killed is up again (Boss). The game
-- scrambles the IDs that would tell copies apart, so a reset by your party leader can go uncounted.
local _, ns = ...
local spend, api = ns and ns.spend, ns and ns.api
if not (spend and api) then return end

local HOUR, DAY = 3600, 86400
local PER_HOUR, PER_DAY = 5, 30
local FOREVER = (tonumber((select(4, GetBuildInfo()))) or 0) >= 16000 -- its limit is per dungeon, with none per day
local MAX_LOG = 200 -- copies kept (only the last day's are kept anyway)
local cur -- the instance you're in: { e = its entry in the log, id = map ID }

-- server time, so a changed PC clock doesn't move the hour or the day
local function Now()
    local t = GetServerTime and GetServerTime()
    return type(t) == "number" and t > 1e9 and t or time()
end

-- saved for the account: log = { { t = entered, id = map ID, n = name, by = character, gone = was reset,
-- at = last walked in, b = { boss = when killed } }, ... }, oldest first; block = { t, h, d } = the last "too many instances" message, and what was counted then (last hour, last day)
local function Data()
    local a = SimpleSessionTrackerAccountDB
    if type(a) ~= "table" then return nil end
    a.limits = a.limits or {}
    local L, now = a.limits, Now()
    L.log = L.log or {}
    for i = #L.log, 1, -1 do
        local e = L.log[i]
        if type(e) ~= "table" or type(e.t) ~= "number" or now - e.t >= DAY then
            table.remove(L.log, i)
        elseif e.t > now + 60 then
            e.t = now -- from a clock that was ahead: it leaves within a day
        end
    end
    while #L.log > MAX_LOG do table.remove(L.log, 1) end
    return L
end

-- copies entered in the last `win` seconds, seconds until one fewer than the limit counts, and how many per dungeon
local function Count(L, win, limit)
    local now, times, per, order = Now(), {}, {}, {}
    for _, e in ipairs(L.log) do
        if now - e.t < win then
            times[#times + 1] = e.t
            local k = e.id or e.n
            if not per[k] then per[k] = { name = e.n or "?", n = 0, times = {} }; order[#order + 1] = per[k] end
            per[k].n = per[k].n + 1
            table.insert(per[k].times, e.t)
        end
    end
    table.sort(order, function(a, b) if a.n ~= b.n then return a.n > b.n end return a.name < b.name end)
    local function Wait(t)
        table.sort(t)
        local first = t[math.max(1, #t - limit + 1)]
        return first and first + win - now
    end
    for _, e in ipairs(order) do e.wait = Wait(e.times) end
    return #times, Wait(times), order
end

local function Add(L, e)
    L.log[#L.log + 1] = e
    table.sort(L.log, function(a, b) return a.t < b.t end)
    return e
end

-- you're in an instance (or not): a dungeon this character has been in is taken as the same copy for now
-- (reload: the interface was reloaded, so you didn't walk in now)
local function Look(fresh, reload)
    local inside, kind = IsInInstance()
    if not inside or (kind ~= "party" and kind ~= "raid") then cur = nil return end
    local name, _, _, _, _, _, _, id = GetInstanceInfo()
    if not (spend.Seen(id) and type(id) == "number") then return end
    if cur and cur.id == id and not fresh then return end
    local L = Data()
    if not L then return end
    local me = spend.MyKey()
    if not me then return end -- your name is hidden: looked at again the next time
    cur = { id = id }
    for i = #L.log, 1, -1 do
        local e = L.log[i]
        if e.id == id and e.by == me then
            if not e.gone then cur.e = e end
            break
        end
    end
    if not cur.e then
        cur.e = Add(L, { t = Now(), id = id, by = me, n = spend.Seen(name) and type(name) == "string" and name or "Instance" })
    end
    if not (reload and cur.e.at) then cur.e.at = Now() end
end

-- a boss you killed before you last walked in is up again: this is a new copy, entered when you walked in.
-- Kept here and not taken from the runs: a cleared run is closed by then, and runs can be turned off.
local function Boss(event, id, success)
    if not (cur and cur.e and spend.Seen(id) and type(id) == "number") then return end
    local L = Data()
    if not L then return end
    id = (SimpleSessionTrackerBossIDs or {})[id] or id
    local e = cur.e
    local down = e.b and e.b[id]
    if down and down < e.at then
        e = Add(L, { t = e.at, at = e.at, id = e.id, by = e.by, n = e.n })
        cur.e = e
    end
    if event == "BOSS_KILL" or event == "ENCOUNTER_END" and spend.Seen(success) and success == 1 then
        e.b = e.b or {}
        e.b[id] = Now()
    end
end

-- "Deadmines has been reset.": going back in is a new copy
function spend.LimitReset(name)
    local function Plain(v) return type(v) == "string" and v:lower():match("^%s*(.-)%s*$") end
    local L = Data()
    if not L then return end
    local me = spend.MyKey()
    for _, e in ipairs(L.log) do
        if e.by == me and Plain(e.n) == Plain(name) then e.gone = true end
    end
end

-- the game's "You have entered too many instances recently." (its own text, any language)
local function Blocked(msg)
    if not (spend.Seen(msg) and type(msg) == "string" and TRANSFER_ABORT_TOO_MANY_INSTANCES) then return end
    if msg ~= TRANSFER_ABORT_TOO_MANY_INSTANCES then return end
    local L = Data()
    if L then L.block = { t = Now(), h = (Count(L, HOUR, PER_HOUR)), d = (Count(L, DAY, PER_DAY)) } end
end

-- how long ago the game turned you away, while that still matters: within the hour, and no new copy since
local function BlockedAgo(L)
    local b = L.block
    if type(b) ~= "table" or type(b.t) ~= "number" then return nil end
    local ago = Now() - b.t
    local last = L.log[#L.log]
    if ago < 0 or ago >= HOUR or (last and last.t > b.t) then return nil end
    return ago
end

local function Used(n, limit, wait)
    return (n >= limit and "|cffff9933" or "") .. n .. " of " .. limit .. (n >= limit and "|r" or "")
        .. (wait and ("  |cff999999" .. (n >= limit and "next slot" or "one frees up") .. " in " .. api.Dur(math.max(1, wait)) .. "|r") or "")
end

-- lines for the minimap button's tooltip and, inside an instance, the Time row's (full: per dungeon too)
function spend.LimitTip(full)
    local db = api.DB()
    if not (db and db.showLimits) then return end
    if full then
        local inside, kind = IsInInstance()
        if not inside or (kind ~= "party" and kind ~= "raid") then return end
    end
    local L = Data()
    if not L then return end
    local d, dWait = Count(L, DAY, PER_DAY)
    if d == 0 then return end
    local h, hWait, list = Count(L, HOUR, PER_HOUR)
    if h > 0 then
        api.TipLine("New instances, last hour", FOREVER and h or Used(h, PER_HOUR, hWait))
        if FOREVER or full and #list > 1 then
            for i = 1, math.min(#list, 5) do
                local e = list[i]
                api.TipLine("   " .. e.name, FOREVER and Used(e.n, PER_HOUR, e.wait) or e.n)
            end
        end
    end
    api.TipLine("New instances, last 24 hours", FOREVER and d or Used(d, PER_DAY, dWait))
    local ago = BlockedAgo(L)
    if ago then GameTooltip:AddLine("The game said \"too many instances\" " .. api.Dur(ago) .. " ago.", 1, 0.6, 0.2, true) end
end

-- /sst limits
function spend.LimitCmd()
    local L = Data()
    if not L then return end
    local h, hWait, list = Count(L, HOUR, PER_HOUR)
    local d, dWait = Count(L, DAY, PER_DAY)
    print(api.TAG .. "new dungeon and raid copies entered, all your characters: last hour " .. (FOREVER and h or Used(h, PER_HOUR, hWait))
        .. ", last 24 hours " .. (FOREVER and d or Used(d, PER_DAY, dWait)) .. ".")
    if h > 0 then
        local t = {}
        for _, e in ipairs(list) do t[#t + 1] = e.name .. " " .. (FOREVER and Used(e.n, PER_HOUR, e.wait) or e.n) end
        print("   Last hour: " .. table.concat(t, ", ") .. ".")
    end
    local b = L.block
    if type(b) == "table" and type(b.t) == "number" then
        print("   The game last said \"too many instances\" " .. api.Dur(math.max(0, Now() - b.t)) .. " ago, with "
            .. (b.h or 0) .. " counted in the hour and " .. (b.d or 0) .. " in the day before it.")
    end
    print("   |cff999999WoW Forever's announced limit is 5 an hour for each dungeon, with none per day. WoW Classic's is 5 an hour in all and 30 a day.|r")
end

do
    local f = CreateFrame("Frame")
    for _, e in ipairs({ "PLAYER_ENTERING_WORLD", "ZONE_CHANGED_NEW_AREA", "UI_ERROR_MESSAGE", "UI_INFO_MESSAGE", "CHAT_MSG_SYSTEM",
        "ENCOUNTER_START", "ENCOUNTER_END", "BOSS_KILL" }) do
        pcall(f.RegisterEvent, f, e)
    end
    f:SetScript("OnEvent", function(_, event, a, b, _, _, success)
        if event == "PLAYER_ENTERING_WORLD" then spend.Try("instance limits", Look, true, b) -- b: a /reload
        elseif event == "ZONE_CHANGED_NEW_AREA" then spend.Try("instance limits", Look)
        elseif event == "CHAT_MSG_SYSTEM" then spend.Try("instance limits", Blocked, a)
        elseif event == "ENCOUNTER_START" or event == "ENCOUNTER_END" or event == "BOSS_KILL" then spend.Try("instance limits", Boss, event, a, success)
        else spend.Try("instance limits", Blocked, b) end -- message type, message
    end)
end
