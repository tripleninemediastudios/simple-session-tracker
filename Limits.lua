-- Simple Session Tracker: instance limits.
-- Counts the new dungeon and raid copies you enter, on all your characters, against the game's limits.
-- What is known about them (Dec 2026):
--  * WoW Forever: "reset and enter each dungeon a maximum of 5 times per hour" (hotfix of Nov 20, 2026; 10 before).
--    No daily limit has been announced for it, and not whether it's per character or per account.
--  * WoW Classic: 5 an hour over all dungeons, and 30 a day (since 2020), dungeons and raids, not battlegrounds.
-- So this shows how many you entered, and never says you can't enter. The game's own "too many instances"
-- message is noted when it shows.
-- One copy counts once: walking back in, a corpse run or a /reload adds nothing. Until a mob shows which copy
-- it is (spend.UnitCopy), a dungeon you were in before is taken as the same copy, unless you saw it being reset.
local _, ns = ...
local spend, api = ns and ns.spend, ns and ns.api
if not (spend and api) then return end

local HOUR, DAY = 3600, 86400
local PER_HOUR, PER_DAY = 5, 30
local MAX_LOG = 200 -- copies kept (only the last day's are kept anyway)
local cur -- the instance you're in: { e = its entry in the log, id = map ID, at = when you walked in, known = a mob showed the copy }

-- server time, so a changed PC clock doesn't move the hour or the day
local function Now()
    local t = GetServerTime and GetServerTime()
    return type(t) == "number" and t > 1e9 and t or time()
end

-- saved for the account: log = { { t = entered, id = map ID, n = name, by = character, c = copy, gone = was reset }, ... }, oldest
-- first; block = { t, h, d } = the last "too many instances" message, and what was counted then (last hour, last day)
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
            if not per[k] then per[k] = { name = e.n or "?", n = 0 }; order[#order + 1] = per[k] end
            per[k].n = per[k].n + 1
        end
    end
    table.sort(times)
    table.sort(order, function(a, b) if a.n ~= b.n then return a.n > b.n end return a.name < b.name end)
    local n = #times
    local first = times[math.max(1, n - limit + 1)]
    return n, first and first + win - now, order
end

local function Add(L, e)
    L.log[#L.log + 1] = e
    table.sort(L.log, function(a, b) return a.t < b.t end)
    return e
end

-- you're in an instance (or not): a dungeon this character has been in is taken as the same copy for now
local function Look(fresh)
    local inside, kind = IsInInstance()
    if not inside or (kind ~= "party" and kind ~= "raid") then cur = nil return end
    local name, _, _, _, _, _, _, id = GetInstanceInfo()
    if not (spend.Seen(id) and type(id) == "number") then return end
    if cur and cur.id == id and not fresh then return end
    local L = Data()
    if not L then return end
    local me = spend.MyKey()
    cur = { id = id, at = Now() }
    for i = #L.log, 1, -1 do
        local e = L.log[i]
        if e.id == id and e.by == me then
            if not e.gone then cur.e = e end
            break
        end
    end
    if not cur.e then
        cur.e = Add(L, { t = cur.at, id = id, by = me, n = spend.Seen(name) and type(name) == "string" and name or "Instance" })
        cur.new = true
    end
end

-- a mob here (called from spend.RunCopyCheck): which copy is this? Once per visit is enough
function spend.LimitCopy(unit)
    if not cur or cur.known then return end
    local copy, map = spend.UnitCopy(unit)
    if not copy or map ~= cur.id then return end
    cur.known = true
    if cur.e.c == copy then return end
    local L = Data()
    if not L then return end
    for _, e in ipairs(L.log) do
        if e.id == cur.id and e.c == copy then -- a copy counted before (another wing, or with another character)
            if cur.new then
                for i = #L.log, 1, -1 do if L.log[i] == cur.e then table.remove(L.log, i) end end
            end
            e.by, e.gone = spend.MyKey(), nil
            cur.e, cur.new = e, nil
            return
        end
    end
    if cur.e.c then -- not the copy you were in before: a new one, entered when you walked in
        cur.e = Add(L, { t = cur.at, id = cur.id, by = spend.MyKey(), n = cur.e.n })
        cur.new = true
    end
    cur.e.c = copy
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
        api.TipLine("New instances, last hour", Used(h, PER_HOUR, hWait))
        if full and #list > 1 then
            for i = 1, math.min(#list, 5) do api.TipLine("   " .. list[i].name, list[i].n) end
        end
    end
    api.TipLine("New instances, last 24 hours", Used(d, PER_DAY, dWait))
    local ago = BlockedAgo(L)
    if ago then GameTooltip:AddLine("The game said \"too many instances\" " .. api.Dur(ago) .. " ago.", 1, 0.6, 0.2, true) end
end

-- /sst limits
function spend.LimitCmd()
    local L = Data()
    if not L then return end
    local h, hWait, list = Count(L, HOUR, PER_HOUR)
    local d, dWait = Count(L, DAY, PER_DAY)
    print(api.TAG .. "new dungeon and raid copies entered, all your characters: last hour " .. Used(h, PER_HOUR, hWait)
        .. ", last 24 hours " .. Used(d, PER_DAY, dWait) .. ".")
    if h > 0 then
        local t = {}
        for _, e in ipairs(list) do t[#t + 1] = e.name .. " " .. e.n end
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
    for _, e in ipairs({ "PLAYER_ENTERING_WORLD", "ZONE_CHANGED_NEW_AREA", "UI_ERROR_MESSAGE", "UI_INFO_MESSAGE", "CHAT_MSG_SYSTEM" }) do
        pcall(f.RegisterEvent, f, e)
    end
    f:SetScript("OnEvent", function(_, event, a, b)
        if event == "PLAYER_ENTERING_WORLD" then spend.Try("instance limits", Look, true)
        elseif event == "ZONE_CHANGED_NEW_AREA" then spend.Try("instance limits", Look)
        elseif event == "CHAT_MSG_SYSTEM" then spend.Try("instance limits", Blocked, a)
        else spend.Try("instance limits", Blocked, b) end -- message type, message
    end)
end
