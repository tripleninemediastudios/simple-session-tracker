-- Simple Session Tracker: a Details!-style window for time, XP, coin looted and loot vendor value.
-- Read-only: it only listens to game events and draws text. No automation.
-- Minimap button: left-click show/hide, shift-click reset, right-click settings, drag to move.
-- Commands: /sst  reset | pause | lock | hide | show | options | minimap | scale 1.2

local ADDON_TITLE = "Simple Session Tracker"
local TAG = "|cff4da6ffSimple Session Tracker|r "
local ROW_H, WIDTH, TITLE_H = 18, 250, 20

local DEFAULTS = {
    rows = { time = true, xp = true, coin = true, loot = true, total = true },
    perHour = true, locked = false, hidden = false, scale = 1, alpha = 0.75,
    minimap = { show = true, angle = 220 },
}

local db, s
local lastXP, lastMaxXP
local frame, bg, rows, pauseBtn = nil, nil, {}, nil
local minimapBtn, options
local SnapFrame -- defined further down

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

local function PerHour(v)
    local h = (s.elapsed or 0) / 3600
    if h < 1 / 60 then return 0 end -- rates show after the first minute
    return v / h
end

------------------------------------------------------------------------
-- chat parsing (built from the game's own strings, so it follows the client language)
------------------------------------------------------------------------
local function Pattern(fmt)
    local p = fmt:gsub("([%(%)%.%+%-%*%?%[%]%^%$])", "%%%1")
    p = p:gsub("%%s", "(.+)"):gsub("%%d", "(%%d+)")
    return "^" .. p .. "$"
end
local LOOT_MULTI = Pattern(LOOT_ITEM_SELF_MULTIPLE or "You receive loot: %sx%d.")
local LOOT_ONE = Pattern(LOOT_ITEM_SELF or "You receive loot: %s.")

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
-- saved settings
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

local function NewSession()
    s = { elapsed = 0, xp = 0, coin = 0, loot = 0, items = 0, paused = false }
    db.session = s
    lastXP, lastMaxXP = UnitXP("player"), UnitXPMax("player")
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
}

local function Rate(text)
    return db.perHour and ("  |cff999999" .. text .. "/hr|r") or ""
end

local function Render()
    if not frame then return end
    local v = {
        time  = Clock(s.elapsed) .. (s.paused and " |cffff5555II|r" or ""),
        xp    = Comma(s.xp) .. Rate(Short(PerHour(s.xp))),
        coin  = Money(s.coin) .. Rate(Money(PerHour(s.coin), true)),
        loot  = Money(s.loot) .. "  |cff999999(" .. s.items .. ")|r",
        total = Money(s.coin + s.loot) .. Rate(Money(PerHour(s.coin + s.loot), true)),
    }
    for _, r in ipairs(rows) do r.value:SetText(v[r.key]) end
    if pauseBtn then pauseBtn.text:SetText(s.paused and ">" or "II") end
end

local function Layout()
    if not frame then return end
    local y = TITLE_H + 1
    for _, r in ipairs(rows) do
        if db.rows[r.key] then
            r:ClearAllPoints()
            r:SetPoint("TOPLEFT", 1, -y)
            r:SetPoint("TOPRIGHT", -1, -y)
            r:Show()
            y = y + ROW_H + 1
        else
            r:Hide()
        end
    end
    frame:SetHeight(y)
    -- change size around the top-left corner, so the window stays where it is on screen
    local es, l, top = frame:GetEffectiveScale(), frame:GetLeft(), frame:GetTop()
    frame:SetScale(db.scale)
    if l and top then
        local ne = frame:GetEffectiveScale()
        frame:ClearAllPoints()
        frame:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", l * es / ne, top * es / ne)
    end
    if SnapFrame then SnapFrame() end
    bg:SetColorTexture(0.05, 0.05, 0.06, db.alpha)
    Render()
end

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
        GameTooltip:SetOwner(self, "ANCHOR_TOP"); GameTooltip:AddLine(tip); GameTooltip:Show()
    end)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)
    return b
end

-- Pixel snapping: thin 1-unit lines land on in-between screen pixels when the window sits at a
-- fractional position (or the UI scale isn't 1), and then they shift as it moves. Snap the window,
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

-- Re-anchor the window by its top-left corner on a whole screen pixel, and remember that spot.
SnapFrame = function()
    if not frame then return end
    local l, t = frame:GetLeft(), frame:GetTop()
    if not (l and t) then return end
    l, t = Snap(l, frame), Snap(t, frame)
    frame:ClearAllPoints()
    frame:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", l, t)
    db.pos = { "TOPLEFT", "BOTTOMLEFT", l, t }
end

local function SavePos(self)
    self:StopMovingOrSizing()
    -- keep the game's own layout cache out of it, so our saved spot is the only one used
    if self.SetUserPlaced then self:SetUserPlaced(false) end
    SnapFrame()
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

local ToggleOptions -- defined below

local function SetShown(show)
    db.hidden = not show
    if show then frame:Show() else frame:Hide() end
end

------------------------------------------------------------------------
-- demo mode: sample numbers and layouts for screenshots. Your real session keeps
-- counting underneath and your settings come back with /sst demo off.
------------------------------------------------------------------------
local ALL_ROWS = { time = true, xp = true, coin = true, loot = true, total = true }
local DEMOS = {
    { -- leveling, every row, per-hour rates
        s = { elapsed = 2832, xp = 68450, coin = 41862, loot = 70340, items = 126 },
        view = { rows = ALL_ROWS, perHour = true, scale = 1, alpha = 0.75 },
    },
    { -- longer session, bigger window, no rates, no total
        s = { elapsed = 5525, xp = 131900, coin = 87410, loot = 135188, items = 241 },
        view = { rows = { time = true, xp = true, coin = true, loot = true, total = false }, perHour = false, scale = 1.15, alpha = 0.9 },
    },
    { -- max level gold farming: no XP row, see-through background
        s = { elapsed = 7540, xp = 0, coin = 214037, loot = 341260, items = 388 },
        view = { rows = { time = true, xp = false, coin = true, loot = true, total = true }, perHour = true, scale = 1, alpha = 0.45 },
    },
    { -- a fresh session right after reset
        s = { elapsed = 0, xp = 0, coin = 0, loot = 0, items = 0 },
        view = { rows = ALL_ROWS, perHour = true, scale = 1, alpha = 0.75 },
    },
}

local function CopyTable(t)
    local c = {}
    for k, v in pairs(t) do c[k] = v end
    return c
end

local function RefreshOptions()
    -- the settings window reads its values when shown, so re-show it after a demo changes them
    if options and options:IsShown() then options:Hide(); options:Show() end
end

local function DemoOff()
    local saved = db.demoSaved
    if saved then
        db.rows, db.perHour, db.scale, db.alpha = saved.rows, saved.perHour, saved.scale, saved.alpha
        db.demoSaved = nil
    end
    s = db.session
    Layout()
    RefreshOptions()
end

local function Demo(n)
    local d = DEMOS[n]
    if not d then DemoOff(); print(TAG .. "demo off: your real session and settings are back."); return end
    if not db.demoSaved then
        db.demoSaved = { rows = CopyTable(db.rows), perHour = db.perHour, scale = db.scale, alpha = db.alpha }
    end
    s = CopyTable(d.s); s.paused = false; s.demo = true
    db.rows, db.perHour, db.scale, db.alpha = CopyTable(d.view.rows), d.view.perHour, d.view.scale, d.view.alpha
    Layout()
    RefreshOptions()
    print(TAG .. "demo " .. n .. " (sample numbers). /sst demo off to go back.")
end

local function Reset()
    if s and s.demo then DemoOff() end
    NewSession(); Render(); print(TAG .. "session reset.")
end

-- Buttons ask first; typing /sst reset resets straight away.
StaticPopupDialogs["SIMPLESESSIONTRACKER_RESET"] = {
    text = "Reset your session?\nTime, XP, coin and loot go back to zero.",
    button1 = YES or "Yes",
    button2 = NO or "No",
    OnAccept = function() Reset() end,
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
    frame:EnableMouse(true)
    frame:RegisterForDrag("LeftButton")
    frame:SetScript("OnDragStart", function(self) if not db.locked then self:StartMoving() end end)
    frame:SetScript("OnDragStop", SavePos)

    bg = frame:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()

    local title = CreateFrame("Frame", nil, frame)
    title:SetPoint("TOPLEFT"); title:SetPoint("TOPRIGHT"); title:SetHeight(TITLE_H)
    local tbg = title:CreateTexture(nil, "ARTWORK")
    tbg:SetAllPoints(); tbg:SetColorTexture(0.12, 0.12, 0.14, 0.95)
    local tt = title:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    tt:SetPoint("LEFT", 6, 0); tt:SetText("Session")
    title:EnableMouse(true)
    title:RegisterForDrag("LeftButton")
    title:SetScript("OnDragStart", function() if not db.locked then frame:StartMoving() end end)
    title:SetScript("OnDragStop", function() SavePos(frame) end)

    TitleButton(title, "x", "Hide  (minimap button or /sst show brings it back)", function() SetShown(false) end, -2)
    TitleButton(title, "R", "Reset session", ConfirmReset, -22)
    pauseBtn = TitleButton(title, "II", "Pause / resume timer", function() db.session.paused = not db.session.paused; Render() end, -42)
    TitleButton(title, nil, "Settings", function() ToggleOptions() end, -62, "Interface\\Buttons\\UI-OptionsButton")
    lockBtn = TitleButton(title, nil, "Lock / unlock window position", function() SetLocked(not db.locked) end, -82)
    MakeLockIcon(lockBtn)
    RefreshLock()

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
        rows[#rows + 1] = r
    end

    local acc = 0
    frame:SetScript("OnUpdate", function(_, dt)
        local real = db.session -- the real session keeps time even while a demo is showing
        if real and not real.paused then real.elapsed = real.elapsed + dt end
        acc = acc + dt
        if acc >= 1 then acc = 0; Render() end
    end)

    frame:ClearAllPoints()
    local p = db.pos
    if p then frame:SetPoint(p[1], UIParent, p[2] or p[1], p[3], p[4])
    else frame:SetPoint("RIGHT", UIParent, "RIGHT", -40, -120) end
    Layout()
    SnapFrame()
    if db.hidden then frame:Hide() end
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
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        GameTooltip:AddLine(ADDON_TITLE)
        GameTooltip:AddDoubleLine("Time", Clock(s.elapsed), 1, 1, 1, 1, 1, 1)
        GameTooltip:AddDoubleLine("XP", Comma(s.xp), 1, 1, 1, 1, 1, 1)
        GameTooltip:AddDoubleLine("Coin + loot", Money(s.coin + s.loot), 1, 1, 1, 1, 1, 1)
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
local function Checkbox(parent, label, y, get, set)
    local cb = CreateFrame("CheckButton", nil, parent, "UICheckButtonTemplate")
    cb:SetSize(24, 24)
    cb:SetPoint("TOPLEFT", 14, y)
    local t = cb:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    t:SetPoint("LEFT", cb, "RIGHT", 4, 0); t:SetText(label)
    cb:SetScript("OnShow", function(self) self:SetChecked(get()) end)
    cb:SetScript("OnClick", function(self) set(self:GetChecked() and true or false) end)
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
    o:SetSize(270, 400)
    o:SetPoint("CENTER")
    o:SetFrameStrata("DIALOG")
    o:SetClampedToScreen(true)
    o:SetMovable(true)
    o:EnableMouse(true)
    o:RegisterForDrag("LeftButton")
    o:SetScript("OnDragStart", o.StartMoving)
    o:SetScript("OnDragStop", o.StopMovingOrSizing)
    o:Hide()
    if UISpecialFrames then table.insert(UISpecialFrames, "SimpleSessionTrackerOptions") end -- Esc closes it

    local obg = o:CreateTexture(nil, "BACKGROUND")
    obg:SetAllPoints(); obg:SetColorTexture(0.06, 0.06, 0.07, 0.95)
    local head = o:CreateTexture(nil, "ARTWORK")
    head:SetPoint("TOPLEFT"); head:SetPoint("TOPRIGHT"); head:SetHeight(26)
    head:SetColorTexture(0.12, 0.12, 0.14, 1)
    local title = o:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    title:SetPoint("TOPLEFT", 10, -7); title:SetText(ADDON_TITLE .. " settings")
    local close = CreateFrame("Button", nil, o, "UIPanelCloseButton")
    close:SetPoint("TOPRIGHT", 2, 2)

    local y = -36
    local function Section(text)
        local h = o:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        h:SetPoint("TOPLEFT", 14, y); h:SetText(text)
        y = y - 16
    end

    Section("Rows")
    for _, def in ipairs(ROWS) do
        local key = def.key
        Checkbox(o, def.label, y, function() return db.rows[key] end, function(v) db.rows[key] = v; Layout() end)
        y = y - 24
    end
    y = y - 6
    Section("Window")
    Checkbox(o, "Show per-hour rates", y, function() return db.perHour end, function(v) db.perHour = v; Render() end); y = y - 24
    lockCheck = Checkbox(o, "Lock window position", y, function() return db.locked end, SetLocked); y = y - 24
    Checkbox(o, "Show minimap button", y, function() return db.minimap.show end, function(v)
        db.minimap.show = v
        if v then minimapBtn:Show() else minimapBtn:Hide() end
    end); y = y - 30
    Slider(o, "Size", y, 0.5, 2, 0.05, function() return db.scale end, function(v) db.scale = v; Layout() end, "%.2f"); y = y - 44
    Slider(o, "Background opacity", y, 0, 1, 0.05, function() return db.alpha end, function(v)
        db.alpha = v; bg:SetColorTexture(0.05, 0.05, 0.06, v)
    end, "%.2f"); y = y - 46

    local reset = CreateFrame("Button", nil, o, "UIPanelButtonTemplate")
    reset:SetSize(120, 22); reset:SetPoint("TOPLEFT", 14, y)
    reset:SetText("Reset session")
    reset:SetScript("OnClick", ConfirmReset)
    local show = CreateFrame("Button", nil, o, "UIPanelButtonTemplate")
    show:SetSize(110, 22); show:SetPoint("LEFT", reset, "RIGHT", 8, 0)
    show:SetText("Show window")
    show:SetScript("OnClick", function() SetShown(true) end)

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
for _, e in ipairs({ "PLAYER_LOGIN", "PLAYER_LOGOUT", "PLAYER_XP_UPDATE", "CHAT_MSG_LOOT", "CHAT_MSG_MONEY" }) do
    ev:RegisterEvent(e)
end

ev:SetScript("OnEvent", function(_, event, msg)
    if event == "PLAYER_LOGIN" then
        SimpleSessionTrackerDB = SimpleSessionTrackerDB or {}
        db = SimpleSessionTrackerDB
        ApplyDefaults(db, DEFAULTS)
        if db.demoSaved then -- reloaded while a demo was showing: put the real settings back
            local d = db.demoSaved
            db.rows, db.perHour, db.scale, db.alpha = d.rows, d.perHour, d.scale, d.alpha
            db.demoSaved = nil
        end
        -- The session only ends when you press reset. While logged out nothing counts,
        -- so the timer is effectively paused and picks up where it left off.
        if db.session and db.session.coin then
            s = db.session
            lastXP, lastMaxXP = UnitXP("player"), UnitXPMax("player")
        else
            NewSession()
        end
        BuildFrame()
        BuildMinimapButton()
        print(TAG .. "loaded. " .. (db.hidden and "Window hidden: click the minimap button or type /sst show." or "/sst for commands."))
        return
    end
    local t = db and db.session -- always count into the real session, even during a demo
    if not t then return end

    if event == "PLAYER_LOGOUT" then
        db.lastSeen = time()
    elseif event == "PLAYER_XP_UPDATE" then
        local cur, max = UnitXP("player"), UnitXPMax("player")
        if cur >= lastXP then t.xp = t.xp + (cur - lastXP)
        else t.xp = t.xp + (lastMaxXP - lastXP) + cur end -- leveled up
        lastXP, lastMaxXP = cur, max
    elseif event == "CHAT_MSG_MONEY" then
        -- "You loot 1 Gold, 2 Silver" or "Your share of the loot is ...": only your own coin
        t.coin = t.coin + CoinFromMessage(msg)
    elseif event == "CHAT_MSG_LOOT" then
        local link, count = msg:match(LOOT_MULTI)
        if not link then link = msg:match(LOOT_ONE); count = 1 end
        if not link or not link:find("|Hitem:") then return end
        count = tonumber(count) or 1
        t.items = t.items + count
        t.loot = t.loot + (select(11, GetInfo(link)) or 0) * count
    end
end)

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
    elseif cmd == "demo" then
        Demo(tonumber(arg))
    elseif cmd == "lock" then
        SetLocked(not db.locked)
        print(TAG .. (db.locked and "locked." or "unlocked: drag the window to move it."))
    elseif cmd == "hide" then
        SetShown(false)
    elseif cmd == "show" then
        SetShown(true)
    elseif cmd == "options" or cmd == "config" or cmd == "settings" then
        ToggleOptions()
    elseif cmd == "minimap" then
        db.minimap.show = not db.minimap.show
        if db.minimap.show then minimapBtn:Show() else minimapBtn:Hide() end
    elseif cmd == "scale" and tonumber(arg) then
        db.scale = math.min(2, math.max(0.5, tonumber(arg))); Layout()
    else
        print(TAG .. "/sst reset | pause | lock | hide | show | options | minimap | scale <0.5-2> | demo <1-4|off>")
    end
    Render()
end
