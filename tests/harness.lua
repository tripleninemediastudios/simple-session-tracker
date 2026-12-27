-- What the tests use: T.test / T.known to define one, check / near to look at a result, and helpers that
-- play the game (Login, Advance, Fire, SetMoney, Slash, ...). Every test gets a fresh Lua and a fresh client.
T = {}
local tests, result = {}, nil

function T.test(name, fn) tests[#tests + 1] = { name = name, fn = fn } end
-- a real addon bug that isn't fixed yet: it may fail without failing the run, which says so once it passes
function T.known(name, why, fn) tests[#tests + 1] = { name = name, fn = fn, known = why } end
function T.names()
    local list, seen = {}, {}
    for i, t in ipairs(tests) do
        assert(not seen[t.name], "two tests are called " .. t.name)
        seen[t.name], list[i] = true, t.name
    end
    return list
end

local function Problem(text) table.insert(result.problems, text) end
local function Show(v) return type(v) == "string" and string.format("%q", v) or tostring(v) end
function check(name, got, want)
    result.checks = result.checks + 1
    local ok = not issecretvalue(got) and got == want
    if not ok then Problem(name .. ": got " .. Show(got) .. ", want " .. Show(want)) end
    return ok
end
function near(name, got, want, tol)
    result.checks = result.checks + 1
    if type(got) ~= "number" or math.abs(got - want) > tol then Problem(name .. ": got " .. Show(got) .. ", want about " .. want) end
end
-- this test makes the addon save an error on purpose
function T.expectErrors() result.errorsOk = true end

------------------------------------------------------------------------
-- saved data: copied the way the game would write and read it, and refused where the game couldn't
------------------------------------------------------------------------
local SAVED = { "SimpleSessionTrackerAccountDB", "SimpleSessionTrackerDB" }
local function Copy(v, path, bad, depth)
    if issecretvalue(v) then bad[#bad + 1] = path .. " is a hidden value"; return nil end
    local kind = type(v)
    if kind == "table" then
        if depth > 40 then bad[#bad + 1] = path .. " contains itself"; return nil end
        local out = {}
        for k, x in pairs(v) do
            if issecretvalue(k) then bad[#bad + 1] = path .. " has a hidden value as a key"
            elseif type(k) == "table" or type(k) == "function" then bad[#bad + 1] = path .. " has a " .. type(k) .. " as a key"
            else out[k] = Copy(x, path .. "." .. tostring(k), bad, depth + 1) end
        end
        return out
    elseif kind == "number" then
        if v ~= v or v == math.huge or v == -math.huge then bad[#bad + 1] = path .. " is " .. tostring(v) end
    elseif kind == "string" then
        if v:find("<hidden>", 1, true) then bad[#bad + 1] = path .. " has a hidden value in its text" end
    elseif kind ~= "boolean" and kind ~= "nil" then
        bad[#bad + 1] = path .. " is a " .. kind
    end
    return v
end
local function Saved()
    local out, bad = {}, {}
    for _, name in ipairs(SAVED) do out[name] = Copy(_G[name], name, bad, 0) end
    return out, bad
end

------------------------------------------------------------------------
-- playing
------------------------------------------------------------------------
function Fire(event, ...)
    for _, f in ipairs(W.frames) do
        local reg = f._events[event]
        if reg and (type(reg) ~= "table" or reg[1] == nil or reg[1] == (...) or reg[2] == (...)) then W.Script(f, "OnEvent", event, ...) end
    end
end
-- move the clock: timers that are due, then a frame for every visible window
function Advance(sec, step)
    step = step or 0.5
    local left = sec
    while left > 0 do
        local dt = math.min(step, left)
        W.t, left = W.t + dt, left - dt
        local due, wait = {}, {}
        for i, t in ipairs(W.timers) do
            t.n = i
            if not t.off then table.insert(t.at <= W.t and due or wait, t) end
        end
        W.timers = wait
        table.sort(due, function(a, b) if a.at ~= b.at then return a.at < b.at end return a.n < b.n end)
        for _, t in ipairs(due) do
            W.Run(t.fn)
            if t.every and not t.off then t.at = t.at + t.every; W.timers[#W.timers + 1] = t end
        end
        for i = 1, #W.frames do
            local f = W.frames[i]
            if f._scripts.OnUpdate and f:IsVisible() then W.Script(f, "OnUpdate", dt) end
        end
    end
end
-- time passes with the game closed (or, in a long wait, without drawing every second)
function Skip(sec) W.t = W.t + sec end

local function LoadAddon()
    local ns = {}
    for _, file in ipairs(HOST.files) do
        local fn = assert(loadstring(file.src, "@Interface/AddOns/SimpleSessionTracker/" .. file.name))
        local ok, err = xpcall(function() fn("SimpleSessionTracker", ns) end, debug.traceback)
        if not ok then error("loading " .. file.name .. ": " .. tostring(err), 0) end
    end
end
local function Stubs() assert(loadstring(HOST.stubs, "@stubs.lua"))() end
local function Start(saved, isLogin)
    LoadAddon()
    for _, name in ipairs(SAVED) do _G[name] = saved and saved[name] or nil end
    Fire("ADDON_LOADED", "SimpleSessionTracker")
    Fire("PLAYER_LOGIN")
    db, acct = SimpleSessionTrackerDB, SimpleSessionTrackerAccountDB
    spend = _SST.spend
    Fire("PLAYER_ENTERING_WORLD", isLogin, not isLogin)
    Advance(1)
end
-- log in for the first time. saved: { char = SimpleSessionTrackerDB, account = SimpleSessionTrackerAccountDB }
-- (lifetime totals are off unless a test asks: then the question about them doesn't come up)
function Login(saved)
    saved = saved or {}
    local account = saved.account or {}
    if account.lifetime == nil then account.lifetime = false end
    Start({ SimpleSessionTrackerDB = saved.char, SimpleSessionTrackerAccountDB = account }, true)
end
local function Leave()
    Fire("PLAYER_LOGOUT")
    local saved, bad = Saved()
    for _, b in ipairs(bad) do Problem("saved data: " .. b) end
    for _, e in ipairs(W.luaErrors) do Problem("Lua error: " .. e) end
    for _, name in ipairs(W.owned) do _G[name] = nil end
    Stubs()
    return saved
end
function Reload() Start(Leave(), false) end
-- log out, stay away, log in again (change W in between with `meanwhile`)
function Relog(away, meanwhile)
    local saved = Leave()
    Skip(away or 60)
    if meanwhile then meanwhile() end
    Start(saved, true)
end

function SetMoney(change) W.money = W.money + change; Fire("PLAYER_MONEY") end
function Zone(name, instance)
    W.zone, W.instance = name, instance
    Fire("ZONE_CHANGED_NEW_AREA")
    Advance(1)
end
function GainXP(n) W.xp = W.xp + n; Fire("PLAYER_XP_UPDATE") end
function Kill(mob, xp)
    Fire("CHAT_MSG_COMBAT_XP_GAIN", mob .. " dies, you gain " .. xp .. " experience.")
    GainXP(xp)
end
function LootItem(name, n)
    Fire("CHAT_MSG_LOOT", "You receive loot: " .. W.Link(name) .. (n and "x" .. n or "") .. ".")
end
-- type a slash command, found by its registered names like the game does
function Slash(line)
    local word, rest = line:match("^(%S+)%s*(.-)$")
    for key, fn in pairs(SlashCmdList) do
        local i = 1
        while _G["SLASH_" .. key .. i] do
            if _G["SLASH_" .. key .. i] == word then W.Run(fn, rest, {}); return end
            i = i + 1
        end
    end
    Problem("no slash command " .. word)
end
function Accept(name) -- press the first button of the game's question
    if check("asks " .. name, W.popup, name) then W.popup = nil; W.Run(StaticPopupDialogs[name].OnAccept) end
end
-- was this said in the chat window (plain text) since the last ClearChat?
function ClearChat() wipe(W.printed); wipe(W.chat) end
function Said(text)
    for _, line in ipairs(W.printed) do if line:find(text, 1, true) then return true end end
    return false
end
-- a row of the main window, by its name in the settings
function Row(key)
    for _, f in ipairs(W.frames) do if rawget(f, "key") == key and f._parent == SimpleSessionTrackerFrame and f._scripts.OnMouseUp then return f end end
end
function Plain(text) return (tostring(text):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")) end
function RowText(key) local r = Row(key); return r and Plain(r.value:GetText()) end
-- a button of a window, by its text
function Button(win, text)
    for _, f in ipairs(W.frames) do
        local label = rawget(f, "label")
        local t = type(label) == "table" and label:GetText() or f:GetText()
        if t == text and f._scripts.OnClick then
            local p = f._parent
            while p and p ~= win do p = p._parent end
            if p then return f end
        end
    end
end

------------------------------------------------------------------------
-- running one
------------------------------------------------------------------------
function T.run(name)
    local t
    for _, e in ipairs(tests) do if e.name == name then t = e end end
    result = { problems = {}, notes = {}, checks = 0, known = t.known }
    Stubs()
    local ok, err = xpcall(t.fn, debug.traceback)
    if not ok then Problem(tostring(err)) end
    -- whatever the test was about: no errors, and saved data the game can write
    for _, e in ipairs(W.luaErrors) do Problem("Lua error: " .. e) end
    local seen = {}
    for _, e in ipairs(W.swallowed) do if not seen[e] then seen[e] = true; table.insert(result.notes, "caught: " .. e) end end
    if SimpleSessionTrackerDB then
        if not result.errorsOk then
            for _, e in ipairs(SimpleSessionTrackerDB.errors or {}) do Problem("saved error (" .. tostring(e.where) .. "): " .. tostring(e.msg)) end
        end
        local _, bad = Saved()
        for _, b in ipairs(bad) do Problem("saved data: " .. b) end
    end
    return result
end
