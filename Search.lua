-- Simple Session Tracker: search the history.
-- The box at the top of the list under the window title filters your saved dungeon and battleground runs, zone
-- visits, levels and past sessions as you type: by zone, dungeon, boss, mob, looted item or date. Every word has to be
-- found somewhere in the entry. What you type is always plain text, never a Lua pattern.
-- It only reads the saved history. The texts to search are built on the first search and dropped when the list closes.
local _, ns = ...
local spend, api = ns and ns.spend, ns and ns.api
if not (spend and api) then return end

local PAGE = 10 -- matches listed at a time in each part, as in the normal list
local BOX_H = 24
local KINDS = {
    { k = "h", list = "history", title = "Dungeon & battleground runs", what = "runs" },
    { k = "v", list = "visits", title = "Zone visits", what = "visits" },
    { k = "l", list = "levelLog", title = "Levels", what = "levels" },
    { k = "p", list = "sessions", title = "Past sessions", what = "sessions" },
}
-- loot and XP lines that aren't a mob or a place
local GENERIC = { ["Quest rewards"] = true, ["Group loot shares"] = true, ["Chests, nodes & fishing"] = true,
    ["Opened containers"] = true, ["Other"] = true, ["Exploring & other"] = true }

local box
local query, words = "", {} -- what's in the box, and its words
local pages = {}            -- page per part, for the matches only (the normal list keeps its own)
local cache                 -- entry -> { names and day, date in numbers }

-- lower case, also for accented Latin and Cyrillic letters. With some system languages
-- string.lower changes the bytes of other letters; then it only gets A to Z.
local FOLD = {}
for b = 128, 158 do if b ~= 151 then FOLD["\195" .. string.char(b)] = "\195" .. string.char(b + 32) end end
for b = 128, 143 do FOLD["\208" .. string.char(b)] = "\209" .. string.char(b + 16) end
for b = 144, 159 do FOLD["\208" .. string.char(b)] = "\208" .. string.char(b + 32) end
for b = 160, 175 do FOLD["\208" .. string.char(b)] = "\209" .. string.char(b - 32) end
local SAFE = ("\195\208"):lower() == "\195\208"
local function Lower(t)
    return ((SAFE and t:lower() or t:gsub("[A-Z]+", string.lower)):gsub("[\195\208][\128-\191]", FOLD))
end

local function Text(v) return spend.Seen(v) and type(v) == "string" and v ~= "" end
local function Num(v) return spend.Seen(v) and type(v) == "number" and v >= 0 and v < 1e11 and v or nil end -- a time date() can read

-- the texts one entry is found by. Any part can be missing (saved by an older version).
local function Build(e, kind)
    local names, nums, had = {}, {}, {}
    local function Name(v) if Text(v) then names[#names + 1] = v end end
    local function Keys(t)
        if type(t) ~= "table" then return end
        for k in pairs(t) do -- one item or mob is in several of these lists: once is enough
            if type(k) == "string" and not GENERIC[k] and not had[k] then had[k] = true; names[#names + 1] = k end
        end
    end
    Name(e.name)
    Keys(e.zones)
    Keys(e.itemN); Keys(e.itemV); Keys(e.pItemN) -- looted, also pickpocketed
    Keys(e.nodes)
    if type(e.src) == "table" then Keys(e.src.kills); Keys(e.src.xp); Keys(e.src.coin); Keys(e.src.loot) end
    if type(e.bosses) == "table" then
        for id in pairs(e.bosses) do Name(type(e.bossNames) == "table" and e.bossNames[id]) end
        for _, b in ipairs((SimpleSessionTrackerBosses or {})[e.id or 0] or {}) do if e.bosses[b[1]] then Name(b[2]) end end
        local ok, _, wing = pcall(spend.ClearKey, e)
        if ok then Name(wing) end
    end
    local seen = {}
    for _, t in ipairs({ Num(e.started) or false, Num(e.ended) or false }) do
        local day = t and date("%Y-%m-%d", t)
        if day and not seen[day] then
            seen[day] = true
            local y, m, d = day:match("(%d+)-(%d+)-(%d+)")
            local short = tonumber(d)
            names[#names + 1] = date("%B %b ", t) .. d .. " " .. short
            nums[#nums + 1] = day .. " " .. m .. "/" .. d .. "/" .. y .. " " .. tonumber(m) .. "/" .. short .. "/" .. y
                .. " " .. m .. "/" .. d .. "/" .. y:sub(3) .. " " .. tonumber(m) .. "/" .. short .. "/" .. y:sub(3) -- "12/28/26"
        end
    end
    if kind == "p" and Num(e.started) then nums[#nums + 1] = date("%H:%M", e.started) end -- shown in its name
    return { Lower(table.concat(names, "\n")), table.concat(nums, "\n") }
end

local function Entry(e, kind)
    cache = cache or setmetatable({}, { __mode = "k" })
    local c = cache[e]
    if not c then
        local ok, made = pcall(Build, e, kind)
        if not ok then spend.Oops("search", made); made = { "", "" } end -- one bad entry doesn't stop the search
        c = made; cache[e] = c
    end
    return c
end

-- a long history takes a moment to read: once you click in the box, a few entries are read each frame, so the
-- first letter doesn't stutter. Typing sooner reads the rest at once.
local warm = CreateFrame("Frame")
warm:Hide()
local warmKind, warmAt = 1, 0
local function Warm()
    for _ = 1, 10 do
        local kind = KINDS[warmKind]
        if not kind then warm:Hide(); return end
        warmAt = warmAt + 1
        local e = (api.DB()[kind.list] or {})[warmAt]
        if e == nil then warmKind, warmAt = warmKind + 1, 0
        elseif type(e) == "table" then Entry(e, kind.k) end
    end
end
warm:SetScript("OnUpdate", function()
    local ok, err = pcall(Warm)
    if not ok then warm:Hide(); spend.Oops("search", err) end
end)

-- is this number or month/day in the text on its own, not as a part of a longer number? open: more digits may follow.
-- (the same as the pattern "%f[%d]" .. w .. "%f[%D]", which takes far longer over a whole history)
local function Whole(text, w, open)
    local from, to = text:find(w, 1, true)
    while from do
        if not (from > 1 and text:find("^%d", from - 1)) and (open or not text:find("^%d", to + 1)) then return true end
        from, to = text:find(w, from + 1, true)
    end
    return false
end

local function Matches(e, kind)
    if type(e) ~= "table" then return false end
    local c = Entry(e, kind)
    for _, w in ipairs(words) do
        if w.day then -- one or two digits: a whole number, so "dec 2" isn't every day in 2026
            if not Whole(c[1], w.t) then return false end
        elseif w.date then -- the same for month/day: "1/2" isn't 11/25
            if not Whole(c[2], w.t, w.open) then return false end
        elseif not (c[1]:find(w.t, 1, true) or c[2]:find(w.t, 1, true)) then return false end
    end
    return true
end

local function Clean(t)
    if not Text(t) then return "" end
    if t:find("|H", 1, true) then t = t:gsub("|H.-|h%[?(.-)%]?|h", "%1"):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|cn.-:", ""):gsub("|r", "") end -- a shift-clicked item
    t = t:gsub("||", "|"):gsub("[ \t\r\n]+", " "):gsub("^ ", ""):gsub(" $", "")
    return t
end

local function SetQuery(t)
    t = Clean(t)
    if t == query then return end
    query, words = t, {}
    for w in Lower(t):gmatch("[^ ]+") do
        w = w:gsub(",+$", "") -- "Dec 28, 2026"
        local full = w:find("^%d%d?/%d%d?/%d*$") ~= nil -- with a year, maybe still being typed
        if w ~= "" then words[#words + 1] = { t = w, day = w:find("^%d%d?$") ~= nil, date = full or w:find("^%d%d?/%d%d?$") ~= nil, open = full } end
    end
    wipe(pages)
end

-- open an entry by itself, not by the place it had when the list was drawn: a run saved meanwhile moves them all
local function Open(kind, e)
    for i, x in ipairs(api.DB()[kind.list] or {}) do
        if x == e then api.DB().zoneBack = nil; api.SetView(kind.k .. ":" .. i); return end
    end
end

local function Fill(Add, Mark)
    local db = api.DB()
    local found, all, hits = 0, 0, {}
    for _, kind in ipairs(KINDS) do
        local l = {}
        for i, e in ipairs(db[kind.list] or {}) do
            all = all + 1
            if Matches(e, kind.k) then l[#l + 1] = i end
        end
        hits[kind.k] = l
        found = found + #l
    end
    if all == 0 then Add({ text = "|cff888888No history to search yet|r" }); return end
    Add({ text = found > 0 and ("|cffffd100Found " .. found .. "|r") or "|cff888888Nothing found|r", right = "|cff888888of " .. all .. "|r" })
    for _, kind in ipairs(KINDS) do
        local l, k = hits[kind.k], kind.k
        if #l > 0 then
            local page = math.min(pages[k] or 0, math.ceil(#l / PAGE) - 1)
            local last = math.min(#l, (page + 1) * PAGE)
            Add({ text = "|cffffd100" .. kind.title .. "|r  |cff888888" .. #l .. "|r" })
            for n = page * PAGE + 1, last do
                local e = db[kind.list][l[n]]
                local name, right = Text(e.name) and e.name or "?", api.Dur(Num(e.elapsed))
                local at = Num(e.ended) or Num(e.started)
                if k == "p" then name = "Session " .. (Num(e.started) and date("%b %d  %H:%M", e.started) or "?")
                else
                    if k == "h" then name = name .. ((e.result == "Win" and "  |cff66ff66W|r") or (e.result == "Loss" and "  |cffff6666L|r") or "") end
                    right = right .. "  |cff888888" .. (at and date("%b %d", at) or "?") .. "|r"
                end
                Add({ text = Mark(k .. ":" .. l[n]) .. name, right = right, seg = e, action = function() Open(kind, e) end })
            end
            if page > 0 then
                Add({ text = "|cff66ccff^ Newer " .. kind.what .. "|r", turn = function() pages[k] = page - 1 end })
            end
            if last < #l then
                Add({ text = "|cff66ccffv Older " .. kind.what .. "|r", right = "|cff888888" .. (#l - last) .. " more|r", turn = function() pages[k] = page + 1 end })
            end
        end
    end
end

-- the list's lines while something is typed; false: show the normal list (also if the search fails)
function spend.FindList(Add, Mark)
    if #words == 0 then return false end
    local lines = {}
    local ok, err = pcall(Fill, function(e) lines[#lines + 1] = e end, Mark)
    if not ok then spend.Oops("search", err); return false end
    for _, e in ipairs(lines) do Add(e) end
    return true
end

local function Hint()
    box.hint:SetShown(box:GetText() == "" and not box:HasFocus())
end

-- put a text in the box and show its matches (/sst find). The keyboard stays with the game.
function spend.FindSet(t)
    if not box then return end
    t = Clean(t)
    box:SetText((t:gsub("|", "||")))
    box:SetCursorPosition(0)
    SetQuery(t)
    Hint()
    spend.MenuFill()
end

-- the list opens unfiltered
function spend.FindReset()
    if box then box:SetText(""); SetQuery(""); Hint() end
end

-- the box, made with the list. Returns the height it takes.
function spend.FindBox(menu)
    if box then return BOX_H end
    box = CreateFrame("EditBox", nil, menu, "InputBoxTemplate")
    box:SetPoint("TOPLEFT", 12, -4); box:SetPoint("TOPRIGHT", -7, -4)
    box:SetHeight(18)
    box:SetAutoFocus(false)
    box:SetMaxLetters(80)
    box.hint = box:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    box.hint:SetPoint("LEFT", 2, 0); box.hint:SetPoint("RIGHT", -4, 0) -- in a narrow window it's cut off, never outside the box
    box.hint:SetJustifyH("LEFT"); box.hint:SetWordWrap(false)
    box.hint:SetText("Search: zone, boss, item, date")

    -- the keyboard goes back to the game when a fight starts or you click elsewhere (listens only while typing)
    local ev = CreateFrame("Frame")
    ev:SetScript("OnEvent", function(_, event)
        spend.Try("search", function()
            if event == "PLAYER_REGEN_DISABLED" or not box:IsMouseOver() then box:ClearFocus() end
        end)
    end)
    local function On(name, fn) box:SetScript(name, function(...) spend.Try("search", fn, ...) end) end
    On("OnEditFocusGained", function(self)
        if InCombatLockdown() then self:ClearFocus(); return end
        ev:RegisterEvent("PLAYER_REGEN_DISABLED")
        pcall(ev.RegisterEvent, ev, "GLOBAL_MOUSE_DOWN")
        self.hint:Hide()
        warmKind, warmAt = 1, 0
        warm:Show()
    end)
    On("OnEditFocusLost", function() ev:UnregisterAllEvents(); Hint() end)
    On("OnTextChanged", function(self)
        local was = query
        SetQuery(self:GetText())
        Hint()
        if query ~= was then spend.MenuFill() end
    end)
    On("OnEnterPressed", function(self) self:ClearFocus() end)
    On("OnEscapePressed", function(self) -- back to the normal list
        self:SetText("")
        self:ClearFocus()
        if query ~= "" then SetQuery(""); spend.MenuFill() end
    end)
    On("OnHide", function(self) self:ClearFocus(); warm:Hide(); cache = nil end) -- the list closed
    return BOX_H
end
