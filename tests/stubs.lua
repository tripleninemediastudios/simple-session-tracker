-- A fake WoW client, just enough of it to run the addon. W is the world: tests set it, the API functions read it.
-- Run again on a /reload (see Reload in harness.lua): the world stays, frames and hooks are new.
local realType, realPcall, realTostring = HOST.type or type, HOST.pcall or pcall, tostring
HOST.type, HOST.pcall = realType, realPcall
HOST.date = HOST.date or os.date
-- addons don't have these: using one is an error here too
os, io, require, package, module, dofile, loadfile, newproxy, HOST.newproxy = nil, nil, nil, nil, nil, nil, nil, nil, HOST.newproxy or newproxy

local START = 1797595200 -- 2026-12-18 12:00 UTC, a Friday
W = W or { t = 1000, epoch = START - 1000, money = 1000000, level = 30, maxLevel = 60, xp = 0, xpMax = 50000, zone = "Elwynn Forest",
    inbox = {}, merchant = {}, buyback = {}, bags = {}, trainer = {}, taxi = {}, items = {}, scores = {}, quests = {}, auctions = {}, loot = {},
    kbStat = 500, hk = 100, honor = 50, first = "Ann", full = "Ann Smith", faction = "Alliance" }
W.frames, W.timers, W.printed, W.chat, W.luaErrors, W.swallowed, W.owned = {}, {}, {}, {}, {}, {}, {}

local function noop() end

------------------------------------------------------------------------
-- errors: like the game, an error in a script or hook goes to the error handler and the rest carries on
------------------------------------------------------------------------
local handler = function(msg) W.luaErrors[#W.luaErrors + 1] = realTostring(msg) end
function geterrorhandler() return handler end
function seterrorhandler(fn) handler = fn end
local function Run(fn, ...)
    local ok, err = realPcall(fn, ...)
    if not ok then handler(err) end
end
W.Run = Run
-- the addon's own pcalls work as usual, and what they caught is noted (python tests/run.py -v shows it)
local function Note(ok, ...)
    if not ok then W.swallowed[#W.swallowed + 1] = realTostring((...)) end
    return ok, ...
end
function pcall(fn, ...) return Note(realPcall(fn, ...)) end
function hooksecurefunc(a, b, c)
    local tbl, name, fn = _G, a, b
    if realType(a) == "table" then tbl, name, fn = a, b, c end
    local orig = tbl[name]
    assert(realType(orig) == "function", "hooksecurefunc: no function " .. realTostring(name))
    tbl[name] = function(...)
        local function After(args, ...) -- the hook runs after the original, with the same arguments
            Run(fn, unpack(args, 1, args.n))
            return ...
        end
        return After({ n = select("#", ...), ... }, orig(...))
    end
end
function securecall(f, ...) return f(...) end
function debugstack() return "" end

------------------------------------------------------------------------
-- hidden ("secret") values: they can be passed around, but comparing, math and reading them are errors
------------------------------------------------------------------------
HOST.hidden = HOST.hidden or setmetatable({}, { __mode = "k" })
local hidden = HOST.hidden
local function Refuse(what) return function() error("attempt to " .. what .. " a hidden value", 2) end end
function W.Hide(v)
    local p = HOST.newproxy(true)
    local mt = getmetatable(p)
    for _, op in ipairs({ "add", "sub", "mul", "div", "mod", "pow", "unm" }) do mt["__" .. op] = Refuse("do math on") end
    for _, op in ipairs({ "eq", "lt", "le" }) do mt["__" .. op] = Refuse("compare") end
    mt.__index, mt.__newindex, mt.__call, mt.__len = Refuse("index"), Refuse("index"), Refuse("call"), Refuse("measure")
    mt.__concat = function() return W.Hide("") end
    mt.__tostring = function() return "<hidden>" end
    hidden[p] = realType(v)
    return p
end
function issecretvalue(v) return hidden[v] ~= nil end
function type(...)
    if select("#", ...) == 0 then return realType() end
    local v = ...
    return hidden[v] or realType(v)
end

------------------------------------------------------------------------
-- frames
------------------------------------------------------------------------
local FrameMT, NewFrame
local function Script(f, name, ...)
    local fn = f._scripts[name]
    if fn then Run(fn, f, ...) end
end
W.Script = Script
local function Visible(f)
    while f do
        if not f._shown then return false end
        f = f._parent
    end
    return true
end
local function Tell(f, script) -- a shown or hidden window tells what's in it too
    Script(f, script)
    for _, c in ipairs(f._children) do if c._shown then Tell(c, script) end end
end
local methods = {
    SetScript = function(self, k, fn) self._scripts[k] = fn end,
    GetScript = function(self, k) return self._scripts[k] end,
    HookScript = function(self, k, fn)
        local old = self._scripts[k]
        self._scripts[k] = function(...)
            if old then old(...) end
            fn(...)
        end
    end,
    RegisterEvent = function(self, e) self._events[e] = true; return true end,
    RegisterUnitEvent = function(self, e, ...) self._events[e] = { ... }; return true end,
    UnregisterEvent = function(self, e) self._events[e] = nil end,
    UnregisterAllEvents = function(self) self._events = {} end,
    IsEventRegistered = function(self, e) return self._events[e] ~= nil end,
    Show = function(self)
        if self._shown then return end
        self._shown = true
        if Visible(self) then Tell(self, "OnShow") end
    end,
    Hide = function(self)
        if not self._shown then return end
        local seen = Visible(self)
        self._shown = false
        if seen then Tell(self, "OnHide") end
    end,
    SetShown = function(self, v) if v then self:Show() else self:Hide() end end,
    IsShown = function(self) return self._shown end,
    IsVisible = Visible,
    SetText = function(self, t)
        self._text = t == nil and "" or t
        Script(self, "OnTextChanged", false)
    end,
    GetText = function(self) return self._text end,
    GetName = function(self) return self._name end,
    GetParent = function(self) return self._parent end,
    SetParent = function(self, p) self._parent = p end,
    GetChildren = function(self) return unpack(self._children) end,
    SetSize = function(self, w, h) self._w, self._h = w, h end,
    SetWidth = function(self, w) self._w = w end,
    SetHeight = function(self, h) self._h = h end,
    GetWidth = function(self) return self._w end,
    GetHeight = function(self) return self._h end,
    GetSize = function(self) return self._w, self._h end,
    SetScale = function(self, s) self._scale = s end,
    GetScale = function(self) return self._scale end,
    GetEffectiveScale = function(self) return self._scale * (self._parent and self._parent:GetEffectiveScale() or 1) end,
    SetClampedToScreen = function(self, v) self._clamped = v end,
    IsClampedToScreen = function(self) return self._clamped or false end,
    SetAlpha = function(self, a) self._alpha = a end,
    GetAlpha = function(self) return self._alpha end,
    SetChecked = function(self, v) self._checked = v and true or false end,
    GetChecked = function(self) return self._checked end,
    SetMinMaxValues = function(self, lo, hi) self._lo, self._hi = lo, hi end,
    GetMinMaxValues = function(self) return self._lo, self._hi end,
    SetValue = function(self, v)
        v = math.max(self._lo, math.min(self._hi, v))
        if v == self._value then return end
        self._value = v
        Script(self, "OnValueChanged", v)
    end,
    GetValue = function(self) return self._value end,
    Click = function(self, button)
        if self._kind == "CheckButton" then self._checked = not self._checked end
        Script(self, "OnClick", button or "LeftButton")
    end,
    SetFocus = function(self) self._focus = true; Script(self, "OnEditFocusGained") end,
    ClearFocus = function(self)
        if not self._focus then return end
        self._focus = false
        Script(self, "OnEditFocusLost")
    end,
    HasFocus = function(self) return self._focus or false end,
    GetStringWidth = function(self) return #realTostring(self._text) * 6 end,
    GetUnboundedStringWidth = function(self) return #realTostring(self._text) * 6 end,
    GetStringHeight = function() return 12 end,
    GetLineHeight = function() return 12 end,
    GetSpacing = function() return 0 end,
    GetLeft = function() return 100 end, GetRight = function() return 300 end,
    GetTop = function() return 500 end, GetBottom = function() return 300 end,
    GetCenter = function() return 200, 400 end,
    GetFont = function() return "Fonts\\FRIZQT__.TTF", 12, "" end,
    GetTextColor = function() return 1, 1, 1, 1 end,
    GetNumPoints = function() return 0 end, GetPoint = function() return nil end,
    GetFrameLevel = function() return 1 end, GetFrameStrata = function() return "MEDIUM" end,
    GetNumLines = function() return 0 end, GetObjectType = function(self) return self._kind end,
    GetNumRegions = function() return 0 end, GetRegions = noop,
    GetVerticalScroll = function() return 0 end, GetVerticalScrollRange = function() return 0 end,
    GetCursorPosition = function() return 0 end, GetNumber = function(self) return tonumber(self._text) or 0 end,
    GetJustifyH = function() return "LEFT" end, GetID = function() return 0 end,
    IsMouseOver = function() return false end, IsOwned = function() return false end, IsForbidden = function() return false end,
    IsTruncated = function() return false end, IsDragging = function() return false end, IsMovable = function() return true end,
    IsUserPlaced = function() return false end, IsEnabled = function() return true end,
    GetFontString = function(self) self._fs = self._fs or NewFrame("FontString", nil, self); return self._fs end,
    -- the tooltip: what it says is kept
    SetOwner = function(self, owner) self._owner, self._lines = owner, {} end,
    ClearLines = function(self) self._lines = {} end,
    AddLine = function(self, a) table.insert(self._lines, realTostring(a)) end,
    AddDoubleLine = function(self, a, b) table.insert(self._lines, realTostring(a) .. " = " .. realTostring(b)) end,
}
FrameMT = { __index = function(_, k)
    local m = methods[k]
    if m or realType(k) ~= "string" then return m end
    if k:match("^Create") then
        return function(self, name) return NewFrame(k:sub(7), name, self) end
    end
    if k:match("^Get%u%a+Texture$") then return function(self) return NewFrame("Texture", nil, self) end end
    if k:match("^%u") then return noop end -- a method that only changes how it looks
end }
function NewFrame(kind, name, parent)
    local f = setmetatable({ _kind = kind, _name = name, _parent = parent, _scripts = {}, _events = {}, _children = {}, _lines = {},
        _shown = true, _text = "", _w = 200, _h = 20, _scale = 1, _alpha = 1, _checked = false, _lo = 0, _hi = 1, _value = 0 }, FrameMT)
    W.frames[#W.frames + 1] = f
    if parent then parent._children[#parent._children + 1] = f end
    if name then _G[name] = f; W.owned[#W.owned + 1] = name end
    return f
end
function CreateFrame(kind, name, parent) return NewFrame(kind, name, parent) end
UIParent = NewFrame("Frame", "UIParent"); UIParent:SetSize(1366, 768)
WorldFrame, Minimap = NewFrame("Frame", "WorldFrame"), NewFrame("Frame", "Minimap", UIParent)
GameTooltip, ItemRefTooltip = NewFrame("GameTooltip", "GameTooltip", UIParent), NewFrame("GameTooltip", "ItemRefTooltip", UIParent)
MerchantFrame, MailFrame = NewFrame("Frame", "MerchantFrame", UIParent), NewFrame("Frame", "MailFrame", UIParent)
MerchantFrame._shown, MailFrame._shown, GameTooltip._shown = false, false, false
GameFontNormal, GameFontHighlightSmall, ChatFontNormal = NewFrame("Font"), NewFrame("Font"), NewFrame("Font")
DEFAULT_CHAT_FRAME = NewFrame("ScrollingMessageFrame", "DEFAULT_CHAT_FRAME", UIParent)
DEFAULT_CHAT_FRAME.AddMessage = function(_, m) W.printed[#W.printed + 1] = m end
function print(...)
    local t = {}
    for i = 1, select("#", ...) do t[i] = realTostring((select(i, ...))) end
    W.printed[#W.printed + 1] = table.concat(t, " ")
end
SlashCmdList, StaticPopupDialogs, UISpecialFrames = {}, {}, {}
function StaticPopup_Show(name) W.popup = name end
function StaticPopup_Hide() W.popup = nil end
GetCursorPosition = function() return 0, 0 end
IsMouseButtonDown = function() return false end
IsShiftKeyDown, IsControlKeyDown, IsAltKeyDown = IsMouseButtonDown, IsMouseButtonDown, IsMouseButtonDown

------------------------------------------------------------------------
-- time: a fake clock, and dates always in UTC, so every machine gets the same answers
------------------------------------------------------------------------
function GetTime() return W.t end
local function Days(y, m, d) -- days since 1970
    if m <= 2 then y = y - 1 end
    local era = math.floor(y / 400)
    local yoe, doy = y - era * 400, math.floor((153 * (m + (m > 2 and -3 or 9)) + 2) / 5) + d - 1
    return era * 146097 + yoe * 365 + math.floor(yoe / 4) - math.floor(yoe / 100) + doy - 719468
end
function time(t)
    if t then return Days(t.year, t.month, t.day) * 86400 + (t.hour or 12) * 3600 + (t.min or 0) * 60 + (t.sec or 0) end
    return W.epoch + math.floor(W.t)
end
GetServerTime = time
function date(fmt, t) return HOST.date("!" .. (fmt or "%c"):gsub("^!", ""), t or time()) end
local function Timer(sec, fn, every)
    local t = { at = W.t + sec, fn = fn, every = every }
    function t:Cancel() self.off = true end
    function t:IsCancelled() return self.off or false end
    W.timers[#W.timers + 1] = t
    return t
end
C_Timer = { After = function(sec, fn) Timer(sec, fn) end, NewTimer = function(sec, fn) return Timer(sec, fn) end,
    NewTicker = function(sec, fn) return Timer(sec, fn, sec) end }

------------------------------------------------------------------------
-- small library functions
------------------------------------------------------------------------
function wipe(t) for k in pairs(t) do t[k] = nil end return t end
function strsplit(sep, s)
    local out = {}
    for p in (s .. sep):gmatch("(.-)" .. sep:gsub("%p", "%%%0")) do out[#out + 1] = p end
    return unpack(out)
end
function strtrim(s) return (s:gsub("^%s+", ""):gsub("%s+$", "")) end
string.trim = strtrim
tinsert, tremove, strlower, strupper, strfind, strsub, gsub, format = table.insert, table.remove, string.lower, string.upper, string.find, string.sub, string.gsub, string.format
floor, ceil, max, min, abs = math.floor, math.ceil, math.max, math.min, math.abs
function Mixin(o, ...)
    for i = 1, select("#", ...) do for k, v in pairs((select(i, ...))) do o[k] = v end end
    return o
end
function CreateFromMixins(...) return Mixin({}, ...) end

------------------------------------------------------------------------
-- the client
------------------------------------------------------------------------
INSTANCE_RESET_SUCCESS = "%s has been reset."
NUM_BAG_SLOTS, ATTACHMENTS_MAX_RECEIVE = 4, 16
Enum = { PvPRanks = { Rank_1 = 1 } }
local white = { r = 1, g = 1, b = 1, hex = "|cffffffff", colorStr = "ffffffff" }
RAID_CLASS_COLORS = setmetatable({}, { __index = function() return white end })
ITEM_QUALITY_COLORS = RAID_CLASS_COLORS
function GetLocale() return "enUS" end
function GetBuildInfo() return "1.60.1", "1", "Dec 1 2026", 16001 end
C_AddOns = { GetAddOnMetadata = function() return "test" end, IsAddOnLoaded = function() return false end }
GetAddOnMetadata, IsAddOnLoaded = C_AddOns.GetAddOnMetadata, C_AddOns.IsAddOnLoaded
function InCombatLockdown() return W.combat or false end
function IsLoggedIn() return true end
function GetFramerate() return 60 end
PlaySound, PlaySoundFile, SetCVar = noop, noop, noop
function GetCVar() return "0" end
function GetCVarBool() return false end
function SendChatMessage(msg, chan) W.chat[#W.chat + 1] = { msg = msg, chan = chan } end

-- units: "player", and W.target (name, guid, level, dead, hostile, player)
function UnitName(u)
    if u == "player" then return W.first end
    if u == "target" and W.target then return W.target.name end
    if u == "NPC" then return W.npc end
end
function GetUnitName(u) if u == "player" then return W.full end return UnitName(u) end
function GetRealmName() return "" end -- this client has none: characters have a second name instead
function UnitClass() return "Mage", "MAGE" end
function UnitRace() return "Human", "Human" end
function UnitFactionGroup() return W.faction, W.faction end
function UnitLevel(u) if u == "player" then return W.level end return W.target and W.target.level or 1 end
function UnitXP() return W.xp end
function UnitXPMax() return W.xpMax end
function GetXPExhaustion() return W.rested end
function UnitGUID(u) if u == "player" then return "Player-1-1" end return u == "target" and W.target and W.target.guid or nil end
function UnitExists(u) return u == "player" or (u == "target" and W.target ~= nil) end
function UnitIsPlayer(u) return u == "player" or (u == "target" and W.target and W.target.player) or false end
function UnitCanAttack(_, u) return u == "target" and W.target and W.target.hostile or false end
function UnitPlayerControlled(u) return UnitIsPlayer(u) end
function UnitIsDead(u) if u == "player" then return W.dead or false end return u == "target" and W.target and W.target.dead or false end
function UnitIsDeadOrGhost(u) return UnitIsDead(u) end
function UnitIsFriend(_, u) return u == "target" and W.target ~= nil and not W.target.hostile end
function UnitIsTapDenied() return false end
function UnitAffectingCombat() return W.combat or false end
function UnitHealth() return 100 end
function UnitHealthMax() return 100 end
function UnitPower() return 100 end
function UnitPowerMax() return 100 end
function UnitBuff() return nil end
function UnitAura() return nil end
function UnitIsAFK() return W.afk or false end
function UnitOnTaxi() return W.flying or false end
function UnitInBattleground() return nil end
function UnitPVPRank() return 0 end
function IsResting() return W.resting or false end
function IsMounted() return false end
function IsFlying() return false end
function IsSwimming() return false end
function IsInGroup(category) return W.group ~= nil and (category == nil or category == 1 or W.instance ~= nil) end -- 1: a group you made, 2: a battleground's
function IsInRaid() return W.group == "raid" end
function IsInGuild() return W.guild or false end
function GetNumGroupMembers() return W.group and 5 or 0 end
function GetMaxPlayerLevel() return W.maxLevel end
function GetMaxLevelForPlayerExpansion() return W.maxLevel end
function GetMoney() return W.money end
function GetNumSkillLines() return 0 end
function GetNumFactions() return 0 end
function GetWatchedFactionInfo() return nil end
function GetNumQuestLogEntries() return 0 end

-- where you are: W.zone, and W.instance = { kind = "party", id = 34 } inside
function GetRealZoneText() return W.zone end
function GetZoneText() return W.zone end
function GetSubZoneText() return "" end
function GetMinimapZoneText() return W.zone end
function IsInInstance() return W.instance ~= nil, W.instance and W.instance.kind or "none" end
function GetInstanceInfo() return W.zone, W.instance and W.instance.kind or "none", 0, "", 5, 0, false, W.instance and W.instance.id or 0 end

-- PvP
function GetPVPLifetimeStats() return W.hk end
function GetPVPSessionStats() return 0, 0 end
function GetAchievementCriteriaInfo(id) if id == 1487 then return "Total Killing Blows", 0, false, W.kbStat, 0 end end
C_CurrencyInfo = { GetCurrencyInfo = function(id) if id == 1792 then return { quantity = W.honor } end end }
function GetNumBattlefieldScores() return #W.scores end
function GetBattlefieldScore(i) local e = W.scores[i]; if e then return e.name, e.kb end end
function GetBattlefieldWinner() return W.winner end
RequestBattlefieldScoreData = noop

-- quests and items
C_QuestLog = { GetTitleForQuestID = function(id) return W.quests[id] end, IsQuestFlaggedCompleted = function() return false end }
function GetTitleText() return "Fallback Quest" end
function W.Link(name) return "|cffffffff|Hitem:" .. W.items[name].id .. "::::|h[" .. name .. "]|h|r" end
function GetItemInfo(x)
    local id = realType(x) == "number" and x or tonumber(realTostring(x):match("item:(%d+)"))
    for name, it in pairs(W.items) do
        if it.id == id or name == x then return name, W.Link(name), it.q or 1, 1, 1, "Misc", "Misc", it.stack or 20, "", 1, it.sell or 0 end
    end
end
function GetItemInfoInstant(x)
    local _, link = GetItemInfo(x)
    if link then return tonumber(link:match("item:(%d+)")), "Misc", "Misc", "", 1, 15, 0 end
end
C_Item = { GetItemInfo = function(x) return GetItemInfo(x) end, GetItemInfoInstant = function(x) return GetItemInfoInstant(x) end,
    GetItemNameByID = function(id) return (GetItemInfo(id)) end, GetItemName = function(loc) return loc and loc.name end,
    GetItemQualityByID = function() return 1 end }
-- the open loot window: W.loot = { { guid = "Creature-...", kind = 1 (item) or 2 (coin) }, ... }
function GetNumLootItems() return #W.loot end
function GetLootSourceInfo(i) return W.loot[i] and W.loot[i].guid end
function GetLootSlotType(i) return W.loot[i] and W.loot[i].kind end
local SPELLS = { [921] = "Pick Pocket", [2575] = "Mining", [2366] = "Herb Gathering", [8613] = "Skinning", [7620] = "Fishing", [13262] = "Disenchant",
    [433] = "Food", [430] = "Drink", [19705] = "Well Fed" }
C_Spell = { GetSpellName = function(id) return SPELLS[id] end }

-- vendor and trainer
function GetMerchantItemInfo(i) local m = W.merchant[i]; if m then return m.name, 1, m.price, m.stack or 1, -1, true end end
BuyMerchantItem, BuybackItem, RepairAllItems = noop, noop, noop
function GetBuybackItemInfo(i) local b = W.buyback[i]; if b then return b.name, 1, b.price, b.n end end
function GetRepairAllCost() return W.repair or 0, (W.repair or 0) > 0 end
C_MerchantFrame = { SellAllJunkItems = noop }
C_Container = { -- W.bags["0:1"] = { name = "Linen Cloth", n = 5 }
    GetContainerItemInfo = function(b, s)
        local e = W.bags[b .. ":" .. s]
        local it = e and W.items[e.name]
        if it then return { hyperlink = W.Link(e.name), stackCount = e.n, quality = it.q or 1, hasNoValue = (it.sell or 0) == 0 } end
    end,
    GetContainerNumSlots = function(b) return b == 0 and 16 or 0 end,
    UseContainerItem = noop,
}
function GetTrainerServiceInfo(i) local t = W.trainer[i]; if t then return t.name, t.rank, "available" end end
function GetTrainerServiceCost(i) return W.trainer[i] and W.trainer[i].cost or 0 end
C_Bank = { PurchaseBankTab = noop }
BuyTrainerService, PurchaseSlot, BuyStableSlot, ConfirmTalentWipe, BuyGuildCharter, BuyPetition = noop, noop, noop, noop, noop, noop

-- flights
function NumTaxiNodes() return #W.taxi end
function TaxiNodeName(i) return W.taxi[i] and W.taxi[i].name end
function TaxiNodeGetType(i) return W.taxi[i] and W.taxi[i].type end
function GetNumRoutes(i) local w = W.taxi[i] and W.taxi[i].way; return w and #w or 0 end -- way: the slots it passes, itself last
function TaxiGetNodeSlot(i, r, source) if source then return r > 1 and W.taxi[i].way[r - 1] or 1 end return W.taxi[i].way[r] end
function TaxiGetSrcX() return 0 end
TaxiGetSrcY, TaxiGetDestX, TaxiGetDestY = TaxiGetSrcX, TaxiGetSrcX, TaxiGetSrcX
TakeTaxiNode = noop

-- mail. W.zeroOnTake: the header reads 0 gold the moment a take is asked for, before the gold lands
function GetInboxNumItems() return #W.inbox, #W.inbox end
function GetInboxHeaderInfo(i)
    local m = W.inbox[i]
    if not m then return end
    local gone = m.taken and W.zeroOnTake
    return nil, nil, m.sender, m.subject, gone and 0 or m.money or 0, gone and 0 or m.cod or 0, (m.days or 29) - (W.t - 1000) / 86400, m.items and #m.items or 0
end
function GetInboxInvoiceInfo(i) local m = W.inbox[i]; if m and m.invoice then return "seller", m.invoice, "Buyer", 0, 0, 0, m.cut or 0 end end
function GetInboxItem(i, a) local m = W.inbox[i]; local it = m and m.items and m.items[a]; if it then return it.name, 1, 1, it.n end end
function GetInboxItemLink(i, a) local m = W.inbox[i]; local it = m and m.items and m.items[a]; if it and W.items[it.name] then return W.Link(it.name) end end
local function Take(i) if W.inbox[i] then W.inbox[i].taken = true end end
function TakeInboxMoney(i) Take(i) end
function AutoLootMailItem(i) Take(i) end
function TakeInboxItem(i) Take(i) end
ReturnInboxItem = noop
function SetSendMailMoney(c) W.sendMoney = c end
function GetSendMailMoney() return W.sendMoney or 0 end
function GetSendMailPrice() return 30 end
function SendMail() W.sendMoney = 0 end -- reads 0 before a hook can look

-- auction house: the newer window, and the older functions (list / owner items in W.auctions)
C_AuctionHouse = { PostItem = noop, PostCommodity = noop, PlaceBid = noop, ConfirmCommoditiesPurchase = noop, CancelAuction = noop,
    GetAuctionInfoByID = function(id) return W.auctions[id] and { itemKey = { itemID = id }, buyoutAmount = W.auctions[id].buyout, quantity = W.auctions[id].n or 1 } end,
    GetItemKeyInfo = function(key) return { itemName = W.auctions[key.itemID].name } end }
function GetAuctionItemInfo(_, i)
    local a = W.auctions[i]
    if a then return a.name, 1, a.n or 1, 1, true, 1, "", a.minBid or 1, 1, a.buyout or 0 end
end
function GetAuctionSellItemInfo() return W.sellSlot end
ClickAuctionSellItemButton, PostAuction, StartAuction, PlaceAuctionBid, CancelAuction = noop, noop, noop, noop, noop
