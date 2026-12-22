-- Simple Session Tracker: buff reminders, each optional and off by default (Settings > Reminders).
--  * Gathering tracking: you know Find Herbs or Find Minerals but neither is on.
--  * Sleeping bag: the Well-Rested buff runs out soon, or just ran out.
--  * Well Fed (while leveling): runs out soon, or just ran out.
-- One short chat line, no popups or sounds. Checked only out of combat (this client hides buffs in a fight), and
-- never while resting in town, dead, on a flight or AFK. Each reminder says it once, then again only after a while.
local _, ns = ...
local spend, api = ns and ns.spend, ns and ns.api
if not (spend and api) then return end

local rm = { said = {}, had = {} }
spend.remind = rm
rm.AGAIN = 15 * 60 -- the same reminder again only after this long
rm.GATHER = { 2383, 2580 } -- Find Herbs, Find Minerals

local function Known(id)
    if IsPlayerSpell and IsPlayerSpell(id) then return true end
    if IsSpellKnown and IsSpellKnown(id) then return true end
    return false
end
-- the tracking that's on, by spell ID and name (modern minimap API, else the classic one)
function rm.Tracking()
    local on = {}
    local C = C_Minimap
    if C and C.GetNumTrackingTypes and C.GetTrackingInfo then
        for i = 1, C.GetNumTrackingTypes() or 0 do
            local a, b, c = C.GetTrackingInfo(i)
            if type(a) == "table" then
                if a.active then on[#on + 1] = { id = a.spellID, name = a.name } end
            elseif c then
                on[#on + 1] = { name = a }
            end
        end
        return on, true
    end
    if GetTrackingTexture then
        local tex = GetTrackingTexture()
        if tex then on[#on + 1] = { tex = tex } end
        return on, true
    end
    return on, false
end
-- known gathering tracking spells, and whether one of them is on
function rm.GatherState()
    local known, names = {}, {}
    for _, id in ipairs(rm.GATHER) do
        if Known(id) then
            local n = api.SpellName(id)
            known[#known + 1] = { id = id, name = n }
            if n then names[n] = true end
        end
    end
    if #known == 0 then return nil end
    local on, readable = rm.Tracking()
    if not readable then return nil end
    for _, t in ipairs(on) do
        if t.tex then return known, true end -- the classic API shows only a texture: something's on, trust it
        if (t.id and Known(t.id) and (t.id == 2383 or t.id == 2580)) or (t.name and names[t.name]) then return known, true end
    end
    return known, false
end

local function Say(key, text)
    local now = GetTime()
    if rm.said[key] and now - rm.said[key] < rm.AGAIN then return end
    rm.said[key] = now
    print(api.TAG .. "|cffffd100reminder:|r " .. text)
end
local function Quiet()
    if InCombatLockdown and InCombatLockdown() then return true end
    if UnitIsDeadOrGhost and UnitIsDeadOrGhost("player") then return true end
    if UnitOnTaxi and UnitOnTaxi("player") then return true end
    if UnitIsAFK and UnitIsAFK("player") then return true end
    if IsResting and IsResting() then return true end
    return false
end
local function Mins(sec) return math.max(1, math.floor(sec / 60 + 0.5)) end

-- a buff that runs out: "soon" once per buff (its end time), "ran out" once when it goes (only if you had it)
local function Watch(key, label, has, exp, soon)
    local now = GetTime()
    if has then
        rm.had[key] = true
        if exp and spend.Seen(exp) and exp > now and exp - now <= soon and rm.said[key .. "soon"] ~= exp then
            rm.said[key .. "soon"] = exp
            print(api.TAG .. "|cffffd100reminder:|r " .. label .. " runs out in " .. Mins(exp - now) .. " min.")
        end
    elseif rm.had[key] then
        rm.had[key] = nil
        Say(key .. "gone", label .. " ran out.")
    end
end

function rm.Check()
    local db = api.DB()
    if not (db and (db.remindGather or db.remindRest or db.remindFed)) then return end
    if Quiet() then return end
    local aura = api.aura
    local st = aura and (aura.Get and aura.Get() or aura.state) or {} -- rescanned when a buff changed
    local soon = math.max(1, tonumber(db.remindMin) or 2) * 60
    if db.remindFed then
        local lvl = UnitLevel and UnitLevel("player")
        if spend.Seen(lvl) and lvl and lvl < api.MaxLevel() then Watch("fed", "Well Fed", st.fed, st.fedExp, soon) end
    end
    if db.remindRest then Watch("rest", "Well-Rested (sleeping bag)", st.wrStacks ~= nil, st.wrExp, soon) end
    if db.remindGather then
        local known, on = rm.GatherState()
        if known and not on then
            local names = {}
            for _, k in ipairs(known) do if k.name then names[#names + 1] = k.name end end
            Say("gather", "gathering tracking is off (" .. table.concat(names, " or ") .. ").")
        end
    end
end

-- every 5 seconds; an error is saved quietly and never stops the rest of the addon
local f = CreateFrame("Frame")
local acc = 0
f:SetScript("OnUpdate", function(_, dt)
    acc = acc + dt
    if acc < 5 then return end
    acc = 0
    spend.Try("reminders", rm.Check)
end)
