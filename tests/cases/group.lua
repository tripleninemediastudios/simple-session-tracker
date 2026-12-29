-- the run summary for your group, and several players comparing numbers (Group.lua run once per player, joined by a fake server)
local test = T.test
local STOCKADE = { kind = "party", id = 34 }
local function Party(names) -- names[unit] = "Bob Jones"
    local exists = UnitExists
    UnitExists = function(u) return names[u] ~= nil or exists(u) end
    local name = UnitName
    UnitName = function(u) local n = names[u]; if n then return n:match("^(%S+) ?(.*)$") end return name(u) end
    GetUnitName = function(u) if u == "player" then return W.full end return names[u] end
    W.group = "party"
end

local function Posted() return #W.chat end
for _, how in ipairs({ "IsInInstance", "GetInstanceInfo", "IsInRaid", "IsInGroup", "UnitExists", "GetUnitName" }) do
    test("run summary: quiet when the game hides " .. how, function()
        Login(); Party({ party1 = "Bob Jones" }); db.runSummary = true
        Zone("The Stockade", STOCKADE); Kill("Test Inmate", 50); Advance(60)
        local real = _G[how]
        _G[how] = function() return W.Hide(true), W.Hide("x"), 0, "", 5, 0, false, W.Hide(34) end
        Advance(3)
        spend.PostRunSummary(db.run)
        _G[how] = real
    end)
end

test("run summary: once, to the party, never in a raid or battleground or when it's off", function()
    LE_PARTY_CATEGORY_INSTANCE = nil
    local names = { party1 = "Bob Jones" }
    Login(); Party(names)
    local function Run(off)
        W.group = "party"; names.party1 = "Bob Jones"; db.runSummary = not off
        Zone("The Stockade", STOCKADE); Kill("Test Inmate", 50); Advance(60); ClearChat()
    end
    Run(); Slash("/sst endrun"); Advance(90); check("once", Posted(), 1); check("party", W.chat[1] and W.chat[1].chan, "PARTY")
    Zone("Elwynn Forest"); Run(true); Slash("/sst endrun"); Advance(90); check("off", Posted(), 0)
    Zone("Elwynn Forest"); Run(); W.group = "raid"; Slash("/sst endrun"); Advance(90); check("raid", Posted(), 0)
    Zone("Elwynn Forest"); Run(); W.group = "raid"; Advance(3); W.group = "party"; Slash("/sst endrun"); Advance(90); check("was a raid", Posted(), 0)
    Zone("Elwynn Forest"); Run(); Zone("Elwynn Forest"); Advance(5); Slash("/sst endrun"); check("left, same party", Posted(), 1)
    Run(); Zone("Elwynn Forest"); names.party1 = "Eve Hill"; Advance(5); Slash("/sst endrun"); check("another party", Posted(), 0)
    Run(); W.group = nil; names.party1 = nil; Slash("/sst endrun"); check("alone", Posted(), 0)
    -- closed chat: waits, and looks again before it posts
    local shut = true
    C_ChatInfo = { InChatMessagingLockdown = function() return shut end }
    Zone("Elwynn Forest"); Run(); Slash("/sst endrun"); Advance(12); check("closed", Posted(), 0); shut = false; Advance(60); check("later, once", Posted(), 1)
    shut = true; Zone("Elwynn Forest"); Run(); Slash("/sst endrun"); Advance(12); db.runSummary = false; shut = false; Advance(60); check("turned off meanwhile", Posted(), 0)
    shut = true; Zone("Elwynn Forest"); Run(); Slash("/sst endrun"); Advance(12); W.group = "raid"; shut = false; Advance(60); check("raid meanwhile", Posted(), 0)
    C_ChatInfo = nil
end)

test("run summary: a name that isn't loaded yet is nobody", function()
    UNKNOWNOBJECT = "Unknown" -- the game's own text for it
    local names = { party1 = UNKNOWNOBJECT }
    Login(); Party(names); db.runSummary = true
    Zone("The Stockade", STOCKADE); Kill("Test Inmate", 50); Advance(60)
    Zone("Elwynn Forest"); Advance(5); ClearChat(); Slash("/sst endrun"); check("posted", Posted(), 0)
end)

test("run summary: names hidden at the end don't lose the group", function()
    local names = { party1 = "Bob Jones" }
    Login(); Party(names); db.runSummary = true
    Zone("The Stockade", STOCKADE); Kill("Test Inmate", 50); Advance(60)
    local real = GetUnitName
    GetUnitName = function() return W.Hide("Bob Jones") end; Advance(3); GetUnitName = real
    W.zone, W.instance = "Elwynn Forest", nil; Fire("ZONE_CHANGED_NEW_AREA")
    ClearChat(); Slash("/sst endrun"); check("posted", Posted(), 1)
end)

------------------------------------------------------------------------
local src
for _, file in ipairs(HOST.files) do if file.name == "Group.lua" then src = file.src end end
local function World()
    local w = { clients = {}, sent = {}, kind = "none", party = {} }
    function w.Join(who, second, opt)
        local c = { first = who, second = second, on = true, said = {}, db = { groupShare = true, session = { xp = 5000, net = 100, elapsed = 600 } } }
        for k, v in pairs(opt or {}) do c[k] = v end
        local function Unit(u)
            if u == "player" then return c end
            local i = tonumber((u or ""):match("^party(%d)$"))
            if not (i and c.inParty) then return nil end
            for _, o in ipairs(w.clients) do if o ~= c and o.inParty then i = i - 1; if i == 0 then return o end end end
        end
        local env = setmetatable({
            CreateFrame = function() local f = { ev = {} }; c.f = f
                f.SetScript = function(_, _, fn) f.fn = fn end
                f.RegisterEvent = function(_, e) f.ev[e] = true end; f.UnregisterEvent = function(_, e) f.ev[e] = nil end
                return f end,
            UnitName = function(u) local o = Unit(u); if o then return o.first, o.second end end,
            GetUnitName = function(u) local o = Unit(u); return o and o.first .. " " .. o.second end,
            UnitLevel = function() return 30 end,
            IsInGroup = function(cat) return c.inParty and (cat == nil or cat == 1) or false end,
            IsInRaid = function() return w.raid or false end, IsInInstance = function() return w.kind ~= "none", w.kind end,
            LE_PARTY_CATEGORY_INSTANCE = 2, IsEncounterInProgress = function() return w.boss or false end,
            print = function(t) c.said[#c.said + 1] = Plain(t) end,
            C_ChatInfo = { RegisterAddonMessagePrefix = function() end, InChatMessagingLockdown = function() return false end,
                SendAddonMessage = function(p, text, chan)
                    w.sent[#w.sent + 1] = { t = W.t, from = c, chan = chan, text = text, raid = w.raid, kind = w.kind, boss = w.boss, off = not c.db.groupShare, alone = not c.inParty }
                    if c.refuse then return c.refuse end
                    for _, o in ipairs(w.clients) do if o.inParty and c.inParty then w.Event(o, "CHAT_MSG_ADDON", p, text, chan, c.first .. "-" .. c.second) end end
                    return 0
                end },
        }, { __index = _G })
        c.spend = { TICK = {}, Seen = spend.Seen, SyncOptions = function() end, Try = function(_, fn, ...) fn(...) end }
        c.api = { DB = function() return c.db end, PerHourOf = function(s, v) return v / (s.elapsed / 3600) end, NetOf = function(s) return s.net end,
            IsLive = function() return true end, Dur = function(s) return math.floor(s / 60) .. "m" end, Short = tostring, SignedMoney = tostring, TAG = "" }
        local fn = assert(loadstring(src, "@Group.lua")); setfenv(fn, env); fn("x", c)
        w.clients[#w.clients + 1] = c
        w.Event(c, "PLAYER_ENTERING_WORLD")
        return c
    end
    function w.Event(c, e, ...) if c.f.ev[e] then c.f.fn(c.f, e, ...) end end
    function w.Set(c, inParty) c.inParty = inParty; w.All("GROUP_ROSTER_UPDATE") end
    function w.All(e) for _, c in ipairs(w.clients) do w.Event(c, e) end end
    function w.Run(sec) for _ = 1, sec do W.t = W.t + 1
        for _, c in ipairs(w.clients) do if not c.quit then c.db.session.elapsed = c.db.session.elapsed + (c.paused and 0 or 1); c.spend.GroupTick() end end end end
    function w.Peers(c) local l = {}; for k in pairs(c.spend.group.peers) do l[#l + 1] = k end table.sort(l); return table.concat(l, ",") end
    return w
end

test("group compare: several players, joining, leaving, turning it off, raids and battlegrounds", function()
    Login()
    local w = World()
    local a, b, c, d = w.Join("Ann", "Smith"), w.Join("Bob", "Jones"), w.Join("Bob", "Hill"), w.Join("Cy", "Lee", { db = { groupShare = false, session = { xp = 1, net = 1, elapsed = 100 } } })
    w.Run(60); check("alone: nothing", #w.sent, 0)
    for _, p in ipairs({ a, b, c, d }) do w.Set(p, true) end
    w.Run(45)
    check("a sees", w.Peers(a), "Bob Hill,Bob Jones"); check("b sees", w.Peers(b), "Ann Smith,Bob Hill"); check("off sees", w.Peers(d), "")
    b.db.session.xp = 999999; w.Run(80)
    check("the right Bob", a.spend.group.peers["Bob Jones"].xp > a.spend.group.peers["Bob Hill"].xp, true)
    a.spend.GroupCmd(""); check("list", #a.said, 4)
    w.Set(b, false); w.Run(2); check("b left", w.Peers(a), "Bob Hill"); check("b forgot", w.Peers(b), "")
    w.Set(b, true); w.Run(45); check("b back", w.Peers(a), "Bob Hill,Bob Jones"); check("b hears", w.Peers(b), "Ann Smith,Bob Hill")
    c.db.groupShare = false; c.spend.GroupApply(); w.Run(400); check("c turned it off", w.Peers(a), "Bob Jones")
    w.boss = true; w.Run(100); w.boss = nil; w.Run(60)
    w.raid = true; w.All("GROUP_ROSTER_UPDATE"); w.Run(100); check("raid", w.Peers(a), ""); w.raid = nil; w.All("GROUP_ROSTER_UPDATE"); w.Run(45)
    check("party again", w.Peers(a), "Bob Jones")
    w.kind = "pvp"; w.All("PLAYER_ENTERING_WORLD"); w.Run(100); check("bg", w.Peers(a), ""); w.kind = "none"; w.All("PLAYER_ENTERING_WORLD"); w.Run(45)
    a.refuse = 3; w.Run(1000); a.refuse = nil; w.Run(400); check("refused, then back", w.Peers(b), "Ann Smith")
    local last = {}
    for _, m in ipairs(w.sent) do
        if m.raid or m.kind == "pvp" or m.boss or m.off or m.alone or m.chan ~= "PARTY" then check("never sent there", m.text, nil) end
        if last[m.from] then check("30 apart", m.t - last[m.from] >= 30, true) end
        last[m.from] = m.t
    end
end)

test("group compare: a member who's AFK (timer paused) stays in the list", function()
    Login()
    local w = World()
    local a, b = w.Join("Ann", "Smith"), w.Join("Bob", "Jones"); w.Set(a, true); w.Set(b, true); w.Run(60)
    b.paused = true; local n = #w.sent
    for _ = 1, 12 do w.Run(100); check("still there", w.Peers(a), "Bob Jones") end
    local mine = 0; for i = n + 1, #w.sent do if w.sent[i].from == b then mine = mine + 1 end end
    check("few messages", mine <= 6, true)
    b.db.groupShare = false; b.spend.GroupApply(); w.Run(305); check("turned off: gone", w.Peers(a), "")
end)

test("group compare: random joining and leaving", function()
    Login(); math.randomseed(7)
    local w = World()
    local cs = { w.Join("Ann", "Smith"), w.Join("Bob", "Jones"), w.Join("Bob", "Hill"), w.Join("Cy", "Lee"), w.Join("Cy", "Hill") }
    for _ = 1, 400 do
        local c = cs[math.random(5)]
        if math.random() < 0.3 then c.db.groupShare = not c.db.groupShare; c.spend.GroupApply() else w.Set(c, not c.inParty) end
        w.Run(math.random(1, 90))
    end
    for _, c in ipairs(cs) do w.Set(c, true); c.db.groupShare = true; c.spend.GroupApply() end
    w.Run(120)
    for _, c in ipairs(cs) do local n = 0; for _ in pairs(c.spend.group.peers) do n = n + 1 end check(c.first .. c.second, n, 4) end
    local last = {}
    for _, m in ipairs(w.sent) do
        if m.off or m.alone then check("never", m.text, nil) end
        if last[m.from] and m.t - last[m.from] < 30 then check("30 apart", m.t - last[m.from], 30) end
        last[m.from] = m.t
    end
end)
