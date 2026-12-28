-- Simple Session Tracker: compare with your group (off by default).
-- Party members who also run this addon and turned this on see each other's XP and net gold per hour, in the XP and
-- Net gold row tooltips and with /sst group. Off: nothing is sent, nothing is listened to, nothing is shown.
--  * Sent: your level, XP per hour, net gold per hour and session length. Only to your party, never in a raid or
--    battleground, at most every 30 seconds, only when the numbers changed (or every 4 minutes, so
--    a paused member isn't dropped), and not while the game blocks addon messages.
--  * Received: anything may arrive, so a message must fit the exact format and ranges and come from someone in your
--    party now. Names shown are the ones the game gives for your party, never text from a message.
-- Nothing is saved except the setting itself (db.groupShare).
local _, ns = ...
local spend, api = ns and ns.spend, ns and ns.api
if not (spend and api) then return end

local PREFIX = "SSTGroup"
-- 1:U:60:87000:-12345:80 = format version, kind (U = update, H = hello: also asks the others for theirs), level,
-- XP per hour, net gold per hour in copper, session minutes
local FORMAT = "1:%s:%.0f:%.0f:%.0f:%.0f" -- (not %d: big gold numbers don't fit it everywhere)
local PATTERN = "^1:([UH]):(%d+):(%d+):(%-?%d+):(%d+)$"
local MAX_LEN = 48
local MAX_LEVEL, MAX_XP, MAX_GOLD, MAX_MIN = 100, 1e8, 1e10, 1e5
local MAX_PEERS = 4 -- a full party without you
local EVERY = 30 -- seconds between two messages at the least
local JITTER = 8 -- and up to this much more, so a party doesn't send all at once
local BACKOFF_MAX = 300 -- longest wait after the game refused a message
local KEEP = 240 -- the same numbers are sent again after this long, before the others drop you
local STALE = 300 -- a member not heard from for this long is dropped
local R = { ok = 0, throttle = 3, noGroup = 5, channel = 8 } -- Enum.SendAddonMessageResult

local g = { peers = {}, on = false } -- peers[name key] = { name, level, xp, gold, min, t }
spend.group = g

-- the first result of a game call. nil + true when it's hidden or the call failed
local function Ask(fn, ...)
    if type(fn) ~= "function" then return nil end
    local ok, v = pcall(fn, ...)
    if not ok or (issecretvalue and issecretvalue(v)) then return nil, true end
    return v
end

------------------------------------------------------------------------
-- who is in the party
------------------------------------------------------------------------
-- the channel that reaches your party now, or nil (alone, in a raid, or in a battleground or arena)
local function Channel()
    local grouped = Ask(IsInGroup)
    if not grouped then return nil end
    local raid, hidden = Ask(IsInRaid)
    if raid or hidden then return nil end
    local ok, inside, kind = pcall(IsInInstance)
    if not ok or (issecretvalue and (issecretvalue(inside) or issecretvalue(kind))) then return nil end
    if kind == "pvp" or kind == "arena" then return nil end
    -- a group the game put together (a dungeon finder) has its own channel; "PARTY" would go to the party you left behind
    if type(LE_PARTY_CATEGORY_INSTANCE) == "number" and Ask(IsInGroup, LE_PARTY_CATEGORY_INSTANCE) then
        return "INSTANCE_CHAT"
    end
    return "PARTY"
end

-- one way to write a name: "Ann-Smith" and "Ann  Smith" are both "Ann Smith" (this client's second names come with a
-- space or a hyphen, other clients put the realm after a hyphen)
local function Norm(v)
    return (v:gsub("[%s%-]+", " "):gsub("^ ", ""):gsub(" $", ""))
end
-- the name without a realm behind a second name ("Ann Smith-Realm"), else nil
local function NoRealm(v)
    local cut = v:match("^(.-)%-[^%-]*$")
    return cut and cut:find("%s") and Norm(cut) or nil
end
local function Text(v) return spend.Seen(v) and type(v) == "string" and v ~= "" end

-- a unit's names: { first, full, cut, realm (first name + your realm), show }. nil + true = the game hides it
local function Names(unit)
    local ok, first, second = pcall(UnitName, unit)
    if not ok or (issecretvalue and (issecretvalue(first) or issecretvalue(second))) then return nil, true end
    if not Text(first) or first == UNKNOWNOBJECT then return nil end
    local whole, hidden = Ask(GetUnitName, unit, true)
    if hidden then return nil, true end
    if not Text(whole) then whole = Text(second) and (first .. "-" .. second) or first end
    local n = { first = Norm(first), full = Norm(whole), cut = NoRealm(whole), show = whole }
    if n.full == n.first then
        if Text(second) then n.full, n.show = Norm(first .. " " .. second), first .. "-" .. second
        else
            local realm = Ask(GetNormalizedRealmName) or Ask(GetRealmName)
            if Text(realm) then n.realm = Norm(first .. " " .. realm) end
        end
    end
    return n
end

-- the party member a message came from, as the game names them. nil: you, a stranger, or not clear which one
local function Member(sender)
    local raw, cut = Norm(sender), NoRealm(sender)
    local first = raw:match("^%S+")
    local units, anyHidden = {}, false
    for i = 0, MAX_PEERS do
        local n, hidden = Names(i == 0 and "player" or ("party" .. i))
        if n then n.me = i == 0; units[#units + 1] = n end
        if hidden then anyHidden = true end
    end
    local best, who, tie = 0, nil, false
    for _, n in ipairs(units) do
        local rank = 0
        if raw == n.full or raw == n.realm then rank = 3
        elseif raw == n.cut or (cut and (cut == n.full or cut == n.cut)) then rank = 2
        -- only a first name on one of the two sides: good enough when nobody else fits
        elseif not anyHidden and (raw == n.first or (sender:find("%s") and n.full == n.first and first == n.first)) then rank = 1 end
        if rank > best then best, who, tie = rank, n, false
        elseif rank > 0 and rank == best then tie = true end
    end
    if best == 0 or tie or who.me then return nil end
    return who
end

-- after the group changed: forget who left, and say hello when it's a new group
local function Roster()
    g.dirty = nil
    local chan = Channel()
    if chan ~= g.chan then
        g.chan = chan
        wipe(g.peers)
        g.hello, g.reply, g.last = chan ~= nil, nil, nil
        if chan then g.next = math.max((g.sentAt or -EVERY) + EVERY, GetTime() + 2 + math.random() * 4) end
        return
    end
    if not next(g.peers) then return end
    local here = {}
    for i = 1, MAX_PEERS do
        local n, hidden = Names("party" .. i)
        if hidden then return end -- can't tell who left: they expire on their own
        if n then here[n.full] = true end
    end
    for key in pairs(g.peers) do if not here[key] then g.peers[key] = nil end end
end

------------------------------------------------------------------------
-- sending
------------------------------------------------------------------------
-- the game blocks addon messages (boss fights; on some clients the whole instance)
local function Locked()
    if C_ChatInfo then
        local shut, hidden = Ask(C_ChatInfo.InChatMessagingLockdown)
        if shut or hidden then return true end
    end
    local fight, hidden = Ask(IsEncounterInProgress)
    return (fight or hidden) and true or false
end

local function Clamp(v, lo, hi)
    v = tonumber(v) or 0
    if v ~= v then v = 0 end
    return math.floor(math.max(lo, math.min(hi, v)) + 0.5)
end

-- your numbers: this session's, whatever the window shows. nil when the game hides your level
local function Mine()
    local db = api.DB()
    local ses = db and db.session
    local level = Ask(UnitLevel, "player")
    if not ses or type(level) ~= "number" then return nil end
    return { level = Clamp(level, 1, MAX_LEVEL), xp = Clamp(api.PerHourOf(ses, ses.xp or 0), 0, MAX_XP),
        gold = Clamp(api.PerHourOf(ses, api.NetOf(ses)), -MAX_GOLD, MAX_GOLD), min = Clamp(math.floor((ses.elapsed or 0) / 60), 0, MAX_MIN) }
end

-- true when it went out; else false and the game's reason, if it gave one
local function Send(text)
    local send = C_ChatInfo and C_ChatInfo.SendAddonMessage or SendAddonMessage
    if type(send) ~= "function" then return false end
    local out = { pcall(send, PREFIX, text, g.chan) }
    local n = #out
    if not out[1] then return false end
    if n == 1 then return true end -- older clients return nothing
    local res = out[n] -- the result is the last value
    if issecretvalue and issecretvalue(res) then return false end
    return res == true or res == R.ok, res
end

-- once a second (from the main file's clock)
function spend.GroupTick()
    if not g.on then return end
    local now = GetTime()
    if g.dirty or now >= (g.checkAt or 0) then g.checkAt = now + 5; Roster() end
    for key, p in pairs(g.peers) do if now - p.t > STALE then g.peers[key] = nil end end
    if not g.chan or now < (g.next or 0) then return end
    if Locked() then g.locked = true; g.next = now + 5; return end
    if g.locked then g.locked = nil; g.next = now + 1 + math.random() * 5; return end -- not everyone at once after a boss
    local me = Mine()
    if not me then g.next = now + 5; return end
    local body = FORMAT:format("U", me.level, me.xp, me.gold, me.min)
    if body == g.last and not (g.hello or g.reply) and now - (g.sentAt or 0) < KEEP then g.next = now + 5; return end
    local ok, res = Send(g.hello and FORMAT:format("H", me.level, me.xp, me.gold, me.min) or body)
    g.sentAt = now -- a refused try counts too: never more than one every 30 seconds
    if ok then
        g.last, g.hello, g.reply, g.wait = body, nil, nil, nil
        g.next = now + EVERY + math.random() * JITTER
    else
        g.dirty = res == R.noGroup or g.dirty
        g.wait = math.min(BACKOFF_MAX, (g.wait or EVERY) * 2)
        g.next = now + g.wait + math.random() * JITTER
    end
end

------------------------------------------------------------------------
-- receiving
------------------------------------------------------------------------
-- a message's numbers, or nil when anything about it is off
local function Parse(text)
    if type(text) ~= "string" or #text > MAX_LEN then return nil end
    local kind, level, xp, gold, min = text:match(PATTERN)
    if not kind then return nil end
    level, xp, gold, min = tonumber(level), tonumber(xp), tonumber(gold), tonumber(min)
    if level < 1 or level > MAX_LEVEL or xp > MAX_XP or math.abs(gold) > MAX_GOLD or min > MAX_MIN then return nil end
    return { level = level, xp = xp, gold = gold, min = min }, kind
end

local function Receive(prefix, text, chan, sender)
    if not g.on or not spend.Seen(prefix) or prefix ~= PREFIX then return end
    if not (spend.Seen(text) and spend.Seen(chan) and Text(sender)) then return end
    if g.dirty then Roster() end
    if not g.chan or chan ~= g.chan then return end
    local p, kind = Parse(text)
    local who = p and Member(sender)
    if not who then return end
    if not g.peers[who.full] then
        local n = 0
        for _ in pairs(g.peers) do n = n + 1 end
        if n >= MAX_PEERS then return end
    end
    p.name, p.t = who.show, GetTime()
    g.peers[who.full] = p
    if kind == "H" and not g.reply then -- answer a newcomer, even with the same numbers; the 30 seconds still count
        g.reply = true
        g.next = math.max(g.next or 0, p.t + 1 + math.random() * 4)
    end
end

------------------------------------------------------------------------
-- on and off
------------------------------------------------------------------------
local f = CreateFrame("Frame")
f:SetScript("OnEvent", function(_, event, ...)
    if event == "CHAT_MSG_ADDON" then spend.Try("group", Receive, ...)
    elseif event == "GROUP_ROSTER_UPDATE" then g.dirty = true
    else spend.Try("group", spend.GroupApply) end
end)
f:RegisterEvent("PLAYER_ENTERING_WORLD") -- the saved setting is loaded by then

-- follow the setting
function spend.GroupApply()
    local db = api.DB()
    local on = db and db.groupShare == true or false
    if on then g.dirty = true end
    if on == g.on then return end
    g.on = on
    wipe(g.peers)
    g.chan, g.hello, g.reply, g.last, g.locked = nil, nil, nil, nil, nil -- the last send and any wait are kept: off and on doesn't get around them
    if on then
        if not g.registered then
            local reg = C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix or RegisterAddonMessagePrefix
            if reg then pcall(reg, PREFIX) end
            g.registered = true
        end
        f:RegisterEvent("CHAT_MSG_ADDON")
        f:RegisterEvent("GROUP_ROSTER_UPDATE")
    else
        f:UnregisterEvent("CHAT_MSG_ADDON")
        f:UnregisterEvent("GROUP_ROSTER_UPDATE")
    end
end

------------------------------------------------------------------------
-- showing
------------------------------------------------------------------------
-- you and the members heard from, best first ("xp" or "gold"). Empty when it's off or nobody shares
local function List(by)
    local list = {}
    if not g.on or not g.chan then return list end
    local now = GetTime()
    for _, p in pairs(g.peers) do if now - p.t <= STALE then list[#list + 1] = p end end
    if #list == 0 then return list end
    local me = Mine()
    if me then me.name, me.t, me.me = "You", now, true; list[#list + 1] = me end
    table.sort(list, function(a, b)
        if a[by] ~= b[by] then return a[by] > b[by] end
        return a.name < b.name
    end)
    return list
end
local function Who(p)
    local old = GetTime() - p.t
    return (p.me and "|cffffffffYou|r" or p.name) .. "  |cff999999" .. p.level
        .. (old >= 90 and (", " .. api.Dur(old) .. " ago") or "") .. "|r"
end
local function XpText(p) return api.Short(p.xp) .. "/hr" end
local function GoldText(p) return api.SignedMoney(p.gold, true) .. "/hr" end

-- XP and Net gold row tooltips (key = the row)
function spend.GroupTip(key)
    if not (g.on and api.IsLive()) then return end
    local list = List(key == "xp" and "xp" or "gold")
    if #list == 0 then return end
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine("Your group  |cff999999(" .. (key == "xp" and "XP" or "net gold") .. ", each player's session)|r", 1, 0.82, 0)
    for _, p in ipairs(list) do
        api.TipLine(Who(p), (key == "xp" and XpText or GoldText)(p) .. "  |cff999999" .. api.Dur(p.min * 60) .. "|r")
    end
end

-- /sst group [on / off]
function spend.GroupCmd(arg)
    local db, TAG = api.DB(), api.TAG
    if arg == "on" or arg == "off" then
        db.groupShare = arg == "on"
        spend.GroupApply()
        spend.SyncOptions()
        if arg == "off" then print(TAG .. "group compare is off: nothing is sent or shown."); return end
    end
    if not g.on then
        print(TAG .. "group compare is off. /sst group on shares your level, XP and net gold per hour and session time with your party, and shows theirs if they have it on too.")
        return
    end
    Roster()
    if not g.chan then
        print(TAG .. "group compare is on. It works in a party, not in raids or battlegrounds.")
        return
    end
    local list = List("xp")
    if #list == 0 then
        print(TAG .. "no numbers from your party yet. They need Simple Session Tracker with group compare on.")
    else
        print(TAG .. "your group, per hour this session:")
        for _, p in ipairs(list) do
            print("  " .. Who(p) .. "  " .. XpText(p):gsub("/hr$", " XP/hr") .. "  " .. GoldText(p) .. "  |cff999999" .. api.Dur(p.min * 60) .. "|r")
        end
    end
    if Locked() then print(TAG .. "the game blocks addon messages right now, so new numbers wait until that ends.") end
end

spend.TICK[#spend.TICK + 1] = "GroupTick"
