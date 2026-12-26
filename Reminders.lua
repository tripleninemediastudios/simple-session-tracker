-- Simple Session Tracker: buff reminders, each optional and off by default (Settings > Reminders).
--  * Gathering tracking: you know Find Herbs or Find Minerals, but neither is on.
--  * Sleeping bag (while leveling: it only gives XP): Well-Rested is missing or about to run out.
--  * Well Fed (while leveling): missing or about to run out.
-- Quiet: a line at the bottom of the window for a minute, plus a short chat line if you want one. No sounds or popups.
-- Said once, then again only after a while. Never in a fight, in town, dead, on a flight, AFK or just after a loading
-- screen. The game can hide buffs and tracking from addons: what can't be read counts as unknown, never as missing.
local _, ns = ...
local spend, api = ns and ns.spend, ns and ns.api
if not (spend and api) then return end

local rm = { show = {}, since = {}, lines = {}, rows = {}, laid = 0, quiet = true }
spend.remind = rm
rm.AGAIN = 15 * 60 -- the same reminder again only after this long
rm.SHOW = 60 -- how long the line stays in the window
rm.LOGIN = 20 -- nothing in the first seconds after a login or loading screen (buffs and spells still load)
rm.SETTLE = 5 -- nor right after a fight, a flight, leaving town...
rm.HOLD = 3 -- it must be missing this long (a buff being renewed is gone for a moment)
rm.GATHER = { 2383, 2580 } -- Find Herbs, Find Minerals
rm.KEYS = { "gather", "rest", "fed" }
rm.SETTING = { gather = "remindGather", rest = "remindRest", fed = "remindFed" }
rm.NAME = { gather = "Gathering tracking", rest = "Well-Rested", fed = "Well Fed" }

local function Hidden(v) return issecretvalue and issecretvalue(v) or false end
-- a yes/no answer about you; a hidden one counts as yes here (stay quiet)
local function Yes(fn, unit)
    if not fn then return false end
    local v = fn(unit)
    return Hidden(v) or (v and true or false)
end
function rm.Quiet()
    return spend.isAfk or Yes(InCombatLockdown) or Yes(UnitAffectingCombat, "player") or Yes(UnitIsDeadOrGhost, "player")
        or Yes(UnitOnTaxi, "player") or Yes(IsResting) or false
end

-- gathering tracking -----------------------------------------------------
local function Known(id)
    for _, fn in ipairs({ C_SpellBook and C_SpellBook.IsSpellKnown or false, IsPlayerSpell or false, IsSpellKnown or false }) do
        if fn then
            local ok, v = pcall(fn, id)
            if ok and not Hidden(v) and v then return true end
        end
    end
    return false
end
-- is this spell's tracking on? true / false, or nil when the game doesn't say
function rm.TrackingOn(id, name)
    local C = C_Minimap
    if C and C.GetNumTrackingTypes and C.GetTrackingInfo then
        local n = C.GetNumTrackingTypes()
        for i = 1, not Hidden(n) and n or 0 do
            local info, _, active = C.GetTrackingInfo(i) -- a table, or on older clients: name, texture, active
            local iname, iid = info, nil
            if not Hidden(info) and type(info) == "table" then iname, iid, active = info.name, info.spellID, info.active end
            if (spend.Seen(iid) and iid == id) or (name and spend.Seen(iname) and iname == name) then
                if Hidden(active) then return nil end
                return active and true or false
            end
        end
    end
    if GetTrackingTexture then -- the classic way: only the icon of the one tracking spell that's on
        local tex = GetTrackingTexture()
        if Hidden(tex) then return nil end
        if not tex then return false end
        local get = (C_Spell and C_Spell.GetSpellTexture) or GetSpellTexture
        local mine = get and get(id)
        if spend.Seen(mine) and type(mine) == type(tex) then return mine == tex end
    end
    return nil
end
-- "ok", "gone", or nil (nothing to gather with, or the game doesn't say); and the spells you know
function rm.Gather()
    local names, off, unknown = {}, false, false
    for _, id in ipairs(rm.GATHER) do
        if Known(id) then
            local name = api.SpellName(id)
            if not spend.Seen(name) then name = nil end
            names[#names + 1] = name
            local on = rm.TrackingOn(id, name)
            if on then return "ok", names end
            if on == nil then unknown = true else off = true end
        end
    end
    if unknown or not off then return nil, names end
    return "gone", names
end

-- buffs (read by the main file's buff scan) -------------------------------
local function Buff(has, exp, hidden, soon)
    if has then
        local now = GetTime()
        if spend.Seen(exp) and exp > now and exp - now <= soon then return "soon", exp end
        return "ok"
    end
    -- a buff on you couldn't be told apart, or the game hides buffs right now: it may be this one
    if hidden or (C_Secrets and C_Secrets.ShouldAurasBeSecret and Yes(C_Secrets.ShouldAurasBeSecret)) then
        if GetTime() - (rm.auraAt or 0) >= 30 then rm.auraAt, api.aura.dirty = GetTime(), true end -- look again later
        return nil
    end
    return "gone"
end

-- "ok", "soon" (and when it ends), "gone", or nil for unknown
function rm.State(key)
    if key == "gather" then
        if rm.trackDirty or GetTime() - (rm.trackAt or 0) >= 30 then -- normally read only when it changes
            rm.trackDirty, rm.trackAt = false, GetTime()
            rm.track, rm.trackNames = rm.Gather()
        end
        return rm.track
    end
    local st = api.aura.Get()
    if api.aura.dirty then return nil end -- couldn't be read now
    local db = api.DB()
    local soon = math.max(1, math.min(10, tonumber(db.remindMin) or 2)) * 60
    local lvl = UnitLevel("player")
    if not spend.Seen(lvl) or lvl >= api.MaxLevel() then return nil end -- both are for leveling (Well-Rested only gives XP)
    if key == "rest" then
        if st.resting and not st.wrStacks then return nil end -- lying in the bag: it's on its way
        return Buff(st.wrStacks ~= nil, st.wrExp, st.hidden, soon)
    end
    if st.food and not st.fed then return nil end -- eating: it's on its way
    return Buff(st.fed, st.fedExp, st.hidden, soon)
end

-- once per reminder: a missing one again after rm.AGAIN, a "runs out" one per buff. Saved, so a /reload doesn't repeat it
local function Due(key, kind, exp)
    local db, now = api.DB(), time()
    local said = db.remindSaid and db.remindSaid[key .. kind]
    if not said then return true end
    if kind == "soon" then return math.abs(now + (exp - GetTime()) - said) > 30 end -- another end time: another buff
    return now - said >= rm.AGAIN or now < said
end
local function Say(key, kind, exp)
    local db = api.DB()
    db.remindSaid = db.remindSaid or {}
    db.remindSaid[key .. kind] = time() + (kind == "soon" and math.floor(exp - GetTime() + 0.5) or 0)
    rm.show[key] = { kind = kind, exp = exp, left = rm.SHOW }
    if db.remindChat then
        local text = rm.NAME[key] .. (key == "gather" and " is off" or " is missing")
        if kind == "soon" then text = rm.NAME[key] .. " runs out in " .. math.max(1, math.floor((exp - GetTime()) / 60 + 0.5)) .. " min" end
        print(api.TAG .. "|cffffd100reminder:|r " .. text .. ".")
    end
end

local ev = CreateFrame("Frame")
ev:RegisterEvent("PLAYER_ENTERING_WORLD")
ev:SetScript("OnEvent", function(_, event)
    if event == "PLAYER_ENTERING_WORLD" then rm.ready = GetTime() + rm.LOGIN end
    rm.trackDirty = true
end)
-- tracking events are only listened to while that reminder is on
local function Listen(on)
    if on == rm.listening then return end
    rm.listening, rm.trackDirty = on, true
    for _, e in ipairs({ "MINIMAP_UPDATE_TRACKING", "SPELLS_CHANGED" }) do
        if on then pcall(ev.RegisterEvent, ev, e) else pcall(ev.UnregisterEvent, ev, e) end
    end
end

-- once a second, from the main file's clock
function spend.RemindTick()
    local db = api.DB()
    if not db then return end
    Listen(db.remindGather and true or false)
    if not (db.remindGather or db.remindRest or db.remindFed) then
        if next(rm.show) then wipe(rm.show) end
        return
    end
    local now = GetTime()
    if not rm.ready or now < rm.ready or rm.Quiet() then
        rm.quiet, rm.clear = true, nil
        if next(rm.since) then wipe(rm.since) end
        return -- a line that was showing comes back afterwards, if it still holds
    end
    rm.clear = rm.clear or now
    if now - rm.clear < rm.SETTLE then return end
    rm.quiet = false
    for _, key in ipairs(rm.KEYS) do
        local kind, exp
        if db[rm.SETTING[key]] then kind, exp = rm.State(key) end
        local cur = rm.show[key]
        if cur then
            cur.left, cur.exp = cur.left - 1, exp
            if cur.kind ~= kind or cur.left <= 0 then rm.show[key], cur = nil, nil end
        end
        if kind ~= "soon" and kind ~= "gone" then
            rm.since[key] = nil
        elseif not cur then
            rm.since[key] = rm.since[key] or now
            if now - rm.since[key] >= rm.HOLD and Due(key, kind, exp) then
                rm.trackDirty, api.aura.dirty = true, true -- read it afresh before saying anything
                local again, exp2 = rm.State(key)
                if again == kind then Say(key, kind, exp2) end
            end
        end
    end
end
-- a reminder's switch in settings: turned on, it may speak up right away
function spend.RemindSet(key, on)
    local db = api.DB()
    db[rm.SETTING[key]] = on
    if db.remindSaid then db.remindSaid[key .. "gone"], db.remindSaid[key .. "soon"] = nil, nil end
end

-- the lines in the window --------------------------------------------------
local function Lines()
    local out = rm.lines
    wipe(out)
    if rm.quiet or rm.broken then return out end
    for _, key in ipairs(rm.KEYS) do
        if rm.show[key] then out[#out + 1] = key end
    end
    return out
end
local function Tip(self)
    local key = self.key
    local cur = key and rm.show[key]
    if not cur then return end
    local text
    if key == "gather" then
        text = "Turn on " .. (#(rm.trackNames or {}) > 0 and table.concat(rm.trackNames, " or ") or "your gathering tracking") .. " to see nodes on the minimap."
    elseif key == "rest" then
        text = "Lie in a sleeping bag to " .. (cur.kind == "soon" and "renew it." or "get it.")
    else
        text = "Eat food that gives Well Fed to " .. (cur.kind == "soon" and "renew it." or "get it.")
    end
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    api.TipTitle(rm.NAME[key], text .. " This line goes away by itself. Turn reminders on or off in settings.")
    GameTooltip:Show()
end
local function Row(i, win)
    local fr = rm.rows[i]
    if fr then return fr end
    fr = CreateFrame("Frame", nil, win)
    fr:SetHeight(14)
    local bg = fr:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints(); bg:SetColorTexture(1.00, 0.82, 0, 0.08)
    fr.value = fr:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    fr.value:SetPoint("RIGHT", -6, 0); fr.value:SetJustifyH("RIGHT")
    fr.label = fr:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    fr.label:SetPoint("LEFT", 4, 0); fr.label:SetPoint("RIGHT", fr.value, "LEFT", -6, 0)
    fr.label:SetJustifyH("LEFT"); fr.label:SetWordWrap(false)
    api.Draggable(fr, win)
    fr:SetScript("OnEnter", function(self) spend.Try("reminders", Tip, self) end)
    fr:SetScript("OnLeave", function() GameTooltip:Hide() end)
    rm.rows[i] = fr
    return fr
end
local function Paint(lines)
    for i = 1, rm.laid do
        local fr, key = rm.rows[i], lines[i]
        local cur = key and rm.show[key]
        if fr and cur then
            fr.key = key
            local soon = cur.kind == "soon" and spend.Seen(cur.exp)
            local left = soon and math.max(0, cur.exp - GetTime()) or 0
            fr.label:SetText("|cffffd100" .. rm.NAME[key] .. (soon and " runs out" or key == "gather" and " is off" or " is missing") .. "|r")
            fr.value:SetText(soon and string.format("|cffffd100%d:%02d|r", math.floor(left / 60), math.floor(left % 60)) or "")
        end
    end
end
local function Lay(win, y, lines)
    for i = 1, rm.laid do
        local fr = Row(i, win)
        fr:ClearAllPoints()
        fr:SetPoint("TOPLEFT", 1, -y)
        fr:SetPoint("TOPRIGHT", -1, -y)
        fr:Show()
        y = y + 15
    end
    Paint(lines)
    return y
end
-- called by the window's layout: puts the lines at the bottom (y) and returns the new bottom
function spend.RemindLay(win, y, collapsed)
    for _, fr in ipairs(rm.rows) do fr:Hide() end
    local lines = Lines()
    rm.laid = collapsed and 0 or #lines
    if rm.laid == 0 then return y end
    local ok, res = pcall(Lay, win, y, lines)
    if ok then return res end
    rm.broken, rm.laid = true, 0 -- no lines from here on; the rest of the window stays as it was
    for _, fr in ipairs(rm.rows) do fr:Hide() end
    spend.Oops("reminders", res)
    return y
end
-- called on every redraw: true when the window must be laid out again (a line came or went)
function spend.RemindDraw()
    if rm.laid == 0 and not next(rm.show) then return false end
    local lines = Lines()
    if #lines ~= rm.laid then return true end
    if rm.laid > 0 then spend.Try("reminders", Paint, lines) end
    return false
end
spend.TICK[#spend.TICK + 1] = "RemindTick"
