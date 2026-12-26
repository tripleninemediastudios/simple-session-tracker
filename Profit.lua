-- Simple Session Tracker: auction profit.
--  * Cost basis: what you paid for items (auction buys, COD, vendor buys, and crafted items at their mats' cost),
--    account-wide: how many you hold and what they cost in all. Selling, vendoring or crafting with them takes from it.
--  * Flip and crafting calculators: item and recipe tooltips show break-even, a target price and the profit at
--    the market price now.
--  * Profit tracker: when an item sells, its real profit (sale after the cut, minus what it cost you), in the
--    Auction house row (session, day, run, lifetime) and per item.
--  * Predictor: your own sale history first, then the price addon; bags at market; best flips so far.
-- It only reads and writes this addon's saved data. No other addon is needed: a price addon (TSM, Forever
-- Profiteer or Auctionator) only adds market prices.
local _, ns = ...
local spend, api = ns and ns.spend, ns and ns.api
if not (spend and api) then return end

local CUT = 0.05 -- the auction house keeps 5% of a sale (the deposit comes back when it sells)
local MAX_SALES = 500 -- items kept in your sale history (oldest dropped)
local MAX_COST = 1000 -- items kept in what you paid (oldest dropped)
local STALE = 120 * 86400 -- what you paid for an item untouched this long is dropped (sold or used where SST couldn't see)
local pr = {}
spend.pr = pr

local function DB() return api.DB() end
local function Acct()
    local a = SimpleSessionTrackerAccountDB
    if type(a) ~= "table" then return nil end
    a.prCost = a.prCost or {} -- [itemID] = { n = held, c = total cost of those, t = last change, d = deposits in c for auctions still up, dn = how many }
    a.prSales = a.prSales or {} -- [itemID] = { n = sold, sum = got, p = profit where the cost was known, kn = how many of those, t, name }
    return a
end
local function Num(v) return spend.Seen(v) and tonumber(v) or nil end

-- an item ID from an ID, a link or a name
function pr.ID(x)
    if type(x) == "number" then return x end
    if type(x) ~= "string" or x == "" or not spend.Seen(x) then return nil end
    local id = tonumber(x:match("item:(%d+)"))
    if id then return id end
    local name = x:gsub("%s*%(%d+%)$", "")
    local ids = spend.ItemIDs and spend.ItemIDs()
    if ids and ids[name] then return ids[name] end
    local get = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
    if get then
        local ok, v = pcall(get, name)
        if ok and type(v) == "number" then return v end
    end
end
local function Info(id)
    local get = (C_Item and C_Item.GetItemInfo) or GetItemInfo
    if not get then return nil end
    local ok, n, _, _, _, _, _, _, stack = pcall(get, id)
    if ok then return n, stack end
end
local function Name(id)
    local n = Info(id)
    return type(n) == "string" and n or ("item " .. id)
end
-- items used up rather than sold (food, water, potions, ammo): a vendor buy of one isn't stock to sell
local function UsedUp(id)
    local get = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
    if not get then return false end
    local ok, _, _, _, _, _, class = pcall(get, id)
    return ok and (class == 0 or class == 6) or false
end

-- what one costs you: your average paid price while you hold some, else nil
function pr.Paid(id)
    local a = Acct()
    local e = a and id and a.prCost[id]
    if e and e.n > 0 and e.c > 0 then return e.c / e.n, e.n end
end
-- the market price of one (price addon), else nil; second value: the vendor price
function pr.Market(id)
    if not id then return nil end
    local v, vend, isAH = spend.ItemValue("item:" .. id)
    return isAH and v or nil, vend
end
-- what you usually get for one after the cut: your own sales first (how many back it), else the market
function pr.Usual(id)
    local a = Acct()
    local h = a and id and a.prSales[id]
    if h and h.n > 0 then return h.sum / h.n, h.n end
    local m = pr.Market(id)
    if m then return m * (1 - CUT), 0 end
end
-- one item's cost for a craft: what you paid, else market, else what a vendor pays (marked as a guess)
function pr.UnitCost(id)
    local p = pr.Paid(id)
    if p then return p, false end
    local m, vend = pr.Market(id)
    if m then return m, true end
    return vend or 0, true
end

-- bought (auction, COD, vendor) or crafted: add to what you hold and what it cost
function spend.PrBuy(x, n, amt, vendor)
    local id, a = pr.ID(x), Acct()
    n, amt = Num(n) or 1, Num(amt) or 0
    if not (id and a) or n <= 0 or amt <= 0 then return end
    if vendor and UsedUp(id) then return end
    local e = a.prCost[id]
    if not e then e = { n = 0, c = 0, t = time() }; a.prCost[id] = e; pr.PruneCost(a) end
    e.n, e.c, e.t = e.n + n, e.c + amt, time()
end
-- an auction deposit or cancel fee: part of what the items cost you (a deposit comes back with the sale money if it
-- sells: PrSold takes it out again). fee: gone for good.
function spend.PrDeposit(x, amt, fee)
    local id, a = pr.ID(x), Acct()
    amt = Num(amt) or 0
    local e = id and a and a.prCost[id]
    if not (e and e.n > 0 and amt > 0) then return end
    e.c, e.t = e.c + amt, time()
    if not fee then e.d, e.dn = (e.d or 0) + amt, (e.dn or 0) + 1 end
end
-- an auction expired or was cancelled: its deposit isn't coming back, so it stays a cost
function spend.PrLost(x)
    local id, a = pr.ID(x), Acct()
    local e = id and a and a.prCost[id]
    if e and (e.dn or 0) > 0 then e.d, e.dn = e.d - e.d / e.dn, e.dn - 1 end
end
-- gone without an auction sale (vendored, used in a craft): its share of the cost goes with it
function pr.Take(id, n)
    local a = Acct()
    local e = id and a and a.prCost[id]
    if not e or e.n <= 0 then return 0, 0 end
    local k = math.min(n, e.n)
    -- deposits of auctions still up aren't part of these ones' cost; with the last one everything left goes
    local cost = k >= e.n and e.c or (e.c - (e.d or 0)) / e.n * k
    e.n, e.c, e.t = e.n - k, e.c - cost, time()
    if e.n <= 0.001 then a.prCost[id] = nil end
    return cost, k
end
function spend.PrGone(x, n)
    local id = pr.ID(x)
    local cost, k = pr.Take(id, Num(n) or 1)
    if k <= 0 then return end
    local g = pr.gone[id] or { n = 0, c = 0 } -- sold to a vendor: what it cost, in case you buy it back
    g.n, g.c = g.n + k, g.c + cost
    pr.gone[id] = g
end
pr.gone = {}
-- bought back from the vendor: it costs you what it did before (the vendor's gold went in and out again)
function spend.PrBack(x, n)
    local id = pr.ID(x)
    local g = id and pr.gone[id]
    if not g then return end
    local k = math.min(Num(n) or 1, g.n)
    local cost = g.c / g.n * k
    spend.PrBuy(id, k, cost)
    g.n, g.c = g.n - k, g.c - cost
    if g.n <= 0.001 then pr.gone[id] = nil end
end
-- outbid on the newer auction house (there a bid counts as bought when you place it): you don't have it after all
function spend.PrOutbid(x, amt)
    local id, a = pr.ID(x), Acct()
    local e = id and a and a.prCost[id]
    if not e then return end
    e.n, e.c = e.n - 1, math.max(e.d or 0, e.c - (Num(amt) or 0)) -- (deposits still out stay in the cost)
    if e.n <= 0.001 then a.prCost[id] = nil end
end
-- an auction sale (gold taken from the mail, after the cut and with the deposit back): its real profit where
-- the cost is known. How many sold comes from the mail; when it doesn't say, only an item that can't stack counts.
function spend.PrSold(x, cnt, money, deposit)
    local id, a, db = pr.ID(x), Acct(), DB()
    cnt, money = Num(cnt), Num(money) or 0
    if not (id and a and db) or money <= 0 then return end
    if not cnt then
        local _, stack = Info(id)
        if stack ~= 1 then return end
        cnt = 1
    end
    cnt = math.max(1, cnt)
    -- the deposit in the mail is your own gold coming back: no profit, and no longer a cost
    local dep, held = math.min(money, math.max(0, Num(deposit) or 0)), a.prCost[id]
    if held and (held.dn or 0) > 0 then
        local back = math.min(dep, held.d)
        held.c, held.d, held.dn = held.c - back, held.d - back, held.dn - 1
    end
    money = money - dep
    local cost, k = pr.Take(id, cnt)
    local name = type(x) == "string" and not x:find("item:", 1, true) and x or Name(id)
    local h = a.prSales[id] or { n = 0, sum = 0, p = 0, kn = 0 }
    h.n, h.sum, h.t, h.name = h.n + cnt, h.sum + money, time(), name
    if k > 0 then
        local got = money * k / cnt -- the part of the sale whose cost is known
        h.p, h.kn = h.p + got - cost, h.kn + k
        api.Each(function(t)
            t.prIn, t.prCost, t.prN = t.prIn or {}, t.prCost or {}, t.prN or {}
            api.AddTo(t.prIn, name, math.floor(got + 0.5))
            api.AddTo(t.prCost, name, math.floor(cost + 0.5))
            api.AddTo(t.prN, name, k)
        end)
    end
    a.prSales[id] = h
    pr.Prune(a)
end
-- a craft: the mats it used leave your stock, and what it made gets their cost
function spend.PrCraft(r)
    if type(r) ~= "table" then return end
    local total, made = 0, Num(r.made) or 1
    for _, m in ipairs(r.mats or {}) do
        local id, n = pr.ID(m.link), Num(m.n) or 0
        if id and n > 0 then
            local paid, k = pr.Take(id, n) -- what you paid for the ones you held
            local rest = n - k
            if rest > 0 then paid = paid + pr.UnitCost(id) * rest end
            total = total + paid
        end
    end
    local out = pr.ID(r.out)
    if out and total > 0 and made > 0 then spend.PrBuy(out, made, total) end
end
-- keep the saved data small: the oldest entries go first
local function Trim(tbl, max, gone)
    local n = 0
    for _ in pairs(tbl) do n = n + 1 end
    if n <= max then return end
    local list = {}
    for id, h in pairs(tbl) do list[#list + 1] = { id = id, t = h.t or 0 } end
    table.sort(list, function(x, y) return x.t < y.t end)
    for i = 1, n - max do
        if gone then gone(tbl[list[i].id]) end
        tbl[list[i].id] = nil
    end
end
function pr.Prune(a)
    Trim(a.prSales, MAX_SALES, function(h) -- its profit stays in the total so far
        a.prOld = a.prOld or { p = 0, kn = 0 }
        a.prOld.p, a.prOld.kn = a.prOld.p + (h.p or 0), a.prOld.kn + (h.kn or 0)
    end)
end
function pr.PruneCost(a) Trim(a.prCost, MAX_COST) end
-- once a session: what you paid for items untouched for months goes (used, or sold where SST couldn't see it)
function pr.DropStale()
    local a = Acct()
    if not a then return end
    local old = time() - STALE
    for id, e in pairs(a.prCost) do if (e.t or 0) < old then a.prCost[id] = nil end end
    pr.PruneCost(a)
end

-- prices for a target margin: break-even (what it cost / what's left after the cut), and margin% above that
local function BreakEven(cost) return cost / (1 - CUT) end
local function Margin()
    local db = DB()
    return math.max(0, math.min(500, tonumber(db and db.prMargin) or 10)) / 100
end
local function M(c) return api.Money(math.floor(c + 0.5), true) end
local function Signed(c) return api.SignedMoney(math.floor(c + 0.5), true) end
local function AHOpen() -- the auction house window, newer or classic
    for _, f in ipairs({ AuctionHouseFrame, AuctionFrame }) do
        if type(f) == "table" and f.IsShown and f:IsShown() then return true end
    end
    return false
end
local TAGL = "|cff4da6ffSST|r "

-- item tooltip: what you paid and what to sell at (flip calculator), or what to buy under (predictor)
function pr.ItemTip(tt, id)
    local db = DB()
    if not (db and db.prTips and id) then return end
    local margin = Margin()
    local paid, held = pr.Paid(id)
    if paid then
        local market = pr.Market(id)
        local be = BreakEven(paid)
        tt:AddDoubleLine(TAGL .. "Paid", M(paid) .. " each  |cff999999(" .. math.floor(held + 0.5) .. ")|r", 0.8, 0.8, 0.8, 1, 1, 1)
        tt:AddDoubleLine(TAGL .. "Break-even", M(be) .. "  |cff999999+" .. math.floor(margin * 100 + 0.5) .. "%:|r " .. M(be * (1 + margin)), 0.8, 0.8, 0.8, 1, 1, 1)
        if market then
            tt:AddDoubleLine(TAGL .. "At market " .. M(market), Signed(market * (1 - CUT) - paid) .. " each", 0.8, 0.8, 0.8, 1, 1, 1)
        end
    elseif AHOpen() then
        local usual, n = pr.Usual(id)
        if not usual then return end
        local from = n >= 3 and ("from " .. n .. " of your sales") or n > 0 and ("from " .. n .. " sale" .. (n > 1 and "s" or "") .. ": a rough guess") or "market price, no sales of yours yet"
        tt:AddDoubleLine(TAGL .. "Usual price", M(usual / (1 - CUT)) .. "  |cff999999(" .. from .. ")|r", 0.8, 0.8, 0.8, 1, 1, 1)
        tt:AddDoubleLine(TAGL .. "Buy under", M(usual / (1 + margin)) .. "  |cff999999for +" .. math.floor(margin * 100 + 0.5) .. "%|r", 0.8, 0.8, 0.8, 1, 1, 1)
    end
end

-- a recipe: its mats and what it makes. Modern profession window (recipe ID) or the classic one (index).
function pr.Recipe(kind, key)
    local r = { mats = {}, made = 1 }
    if kind == "recipe" then
        local s = C_TradeSkillUI and C_TradeSkillUI.GetRecipeSchematic and C_TradeSkillUI.GetRecipeSchematic(key, false)
        if not s then return nil end
        for _, slot in ipairs(s.reagentSlotSchematics or {}) do
            local id = slot.reagents and slot.reagents[1] and slot.reagents[1].itemID
            if id and slot.quantityRequired and slot.required ~= false then r.mats[#r.mats + 1] = { id = id, n = slot.quantityRequired } end
        end
        r.out = s.outputItemID
        r.made = ((s.quantityMin or 1) + (s.quantityMax or s.quantityMin or 1)) / 2
    else
        local num = kind == "trade" and GetTradeSkillNumReagents or GetCraftNumReagents
        local info = kind == "trade" and GetTradeSkillReagentInfo or GetCraftReagentInfo
        local link = kind == "trade" and GetTradeSkillReagentItemLink or GetCraftReagentItemLink
        if not (num and info) then return nil end
        for i = 1, num(key) or 0 do
            local _, _, count = info(key, i)
            local id = link and pr.ID(link(key, i))
            if id and count then r.mats[#r.mats + 1] = { id = id, n = count } end
        end
        if kind == "trade" then
            r.out = GetTradeSkillItemLink and pr.ID(GetTradeSkillItemLink(key))
            if GetTradeSkillNumMade then local lo, hi = GetTradeSkillNumMade(key); r.made = ((lo or 1) + (hi or lo or 1)) / 2 end
        end
    end
    if #r.mats == 0 then return nil end
    return r
end
-- how many you asked to make (the number box), for the batch line
local function BatchN()
    local n
    pcall(function()
        local box = ProfessionsFrame and ProfessionsFrame.CraftingPage and ProfessionsFrame.CraftingPage.CreateMultipleInputBox
        n = box and box.GetValue and box:GetValue()
    end)
    if not n then pcall(function() n = TradeSkillInputBox and TradeSkillInputBox:GetNumber() end) end
    n = tonumber(n)
    return n and n > 1 and math.floor(n) or nil
end
-- recipe tooltip: what the mats cost, break-even, and the profit per craft at the market price (crafting calculator)
function pr.RecipeTip(tt, kind, key)
    local db = DB()
    if not (db and db.prTips) then return end
    local r = pr.Recipe(kind, key)
    if not r then return end
    local cost, guess = 0, false
    for _, m in ipairs(r.mats) do
        local unit, g = pr.UnitCost(m.id)
        cost, guess = cost + unit * m.n, guess or g
    end
    if cost <= 0 then return end
    local made = r.made > 0 and r.made or 1
    tt:AddDoubleLine(TAGL .. "Mats per craft", M(cost) .. (made ~= 1 and ("  |cff999999(makes " .. made .. ")|r") or "") .. (guess and "  |cff999999~|r" or ""), 0.8, 0.8, 0.8, 1, 1, 1)
    if not r.out then return end
    local each = cost / made
    local margin = Margin()
    tt:AddDoubleLine(TAGL .. "Craft break-even", M(BreakEven(each)) .. " each  |cff999999+" .. math.floor(margin * 100 + 0.5) .. "%:|r " .. M(BreakEven(each) * (1 + margin)), 0.8, 0.8, 0.8, 1, 1, 1)
    local usual = pr.Usual(r.out)
    if usual then
        local per = usual * made - cost
        local n = BatchN()
        tt:AddDoubleLine(TAGL .. "Profit per craft", Signed(per) .. (n and ("  |cff999999x" .. n .. ":|r " .. Signed(per * n)) or ""), 0.8, 0.8, 0.8, 1, 1, 1)
    end
    if guess then tt:AddLine("|cff999999~ some mats priced at market or vendor price (you didn't buy them)|r", 1, 1, 1, true) end
end

-- the Auction house row: profit on sales whose cost is known, open stock, bags at market, best flips
local function Sum(tbl) local n = 0; for _, v in pairs(tbl or {}) do n = n + v end; return n end
function pr.SegProfit(seg)
    local got, cost = Sum(seg and seg.prIn), Sum(seg and seg.prCost)
    return got - cost, got, cost
end
function pr.Open() -- how many items, what they cost, what they'd bring, and for how many of them that's known
    local a = Acct()
    local n, paid, worth, known = 0, 0, 0, 0
    for id, e in pairs(a and a.prCost or {}) do
        if e.n > 0 then
            n = n + 1
            paid = paid + e.c
            local u = pr.Usual(id)
            if u then worth, known = worth + u * e.n, known + 1 end
        end
    end
    return n, paid, worth, known
end
-- what posting everything in your bags would bring after the cut (items a price addon knows, not soulbound)
function pr.Bags()
    local total, n = 0, 0
    local C = C_Container
    if not (C and C.GetContainerNumSlots and C.GetContainerItemInfo) then return 0, 0 end
    for bag = 0, (NUM_BAG_SLOTS or 4) do
        for slot = 1, (C.GetContainerNumSlots(bag) or 0) do
            local info = C.GetContainerItemInfo(bag, slot)
            if type(info) == "table" and info.itemID and not info.isBound and spend.Seen(info.itemID) then
                local u = pr.Usual(info.itemID)
                if u then total, n = total + u * (info.stackCount or 1), n + 1 end
            end
        end
    end
    return total, n
end
function spend.PrRowTip(seg)
    local db = DB()
    local p, got, cost = pr.SegProfit(seg)
    local a = Acct()
    local old = a and a.prOld
    local life, kn = old and old.p or 0, old and old.kn or 0
    for _, h in pairs(a and a.prSales or {}) do life, kn = life + (h.p or 0), kn + (h.kn or 0) end
    local n, paid, worth, known = pr.Open()
    local bags, bn = pr.Bags()
    if kn == 0 and n == 0 and bn == 0 then return end -- nothing bought, sold or priced yet: no lines
    GameTooltip:AddLine(" ")
    if cost > 0 then
        api.TipLine("Profit on sales", Signed(p) .. "  |cff999999(" .. math.floor(p / cost * 100 + 0.5) .. "% on what they cost)|r")
    elseif kn > 0 then
        api.TipLine("Profit on sales", "|cff999999none this time|r")
    end
    -- other periods, from the daily records
    if kn > 0 and db and db.days then
        local today, week = 0, 0
        for i = 0, 6 do
            local d = db.days[date("%Y-%m-%d", time() - i * 86400)]
            local dp = d and pr.SegProfit(d) or 0
            week = week + dp
            if i == 0 then today = dp end
        end
        api.TipLine("  Today  |cff999999·|r  last 7 days", Signed(today) .. "  |cff999999·|r  " .. Signed(week))
    end
    if kn > 0 then api.TipLine("  All your characters, so far", Signed(life)) end
    if n > 0 then api.TipLine("Bought or crafted, not sold", n .. " items  |cff999999paid|r " .. M(paid)
        .. (known > 0 and ("  |cff999999worth|r " .. M(worth) .. (known < n and ("  |cff999999(" .. known .. " of " .. n .. " priced)|r") or "")) or "")) end
    if bn > 0 then api.TipLine("Your bags at market", M(bags) .. "  |cff999999(after the cut)|r") end
    -- best flips and crafts so far
    local best = {}
    for _, h in pairs(a and a.prSales or {}) do if (h.p or 0) > 0 then best[#best + 1] = h end end
    table.sort(best, function(x, y) return x.p > y.p end)
    for i = 1, math.min(3, #best) do api.TipLine(i == 1 and "Best so far" or " ", (best[i].name or "?") .. "  " .. Signed(best[i].p)) end
end
-- the row's click list: a Profit group, per item (profit and how many)
function spend.PrRowList(seg, list, open)
    local p, got, cost = pr.SegProfit(seg)
    if got <= 0 then return end
    list[#list + 1] = { name = (open.prProfit and "- " or "+ ") .. "|cff66ccffProfit|r  |cff999999(cost known)|r", v = math.abs(p), sv = p, signed = true, header = "prProfit" }
    if not open.prProfit then return end
    local per = {}
    for name, g in pairs(seg.prIn or {}) do per[name] = g - ((seg.prCost or {})[name] or 0) end
    local rows = {}
    for name, v in pairs(per) do rows[#rows + 1] = { name = name, v = v } end
    table.sort(rows, function(x, y) return x.v > y.v end)
    for i = 1, math.min(#rows, 30) do
        local e = rows[i]
        local n = (seg.prN or {})[e.name]
        list[#list + 1] = { name = "     " .. e.name .. (n and ("  |cff999999x" .. math.floor(n + 0.5) .. "|r") or ""), v = math.abs(e.v), sv = e.v, signed = true, child = true, item = e.name }
    end
end

-- tooltip hooks (each guarded: an error is saved quietly and the tooltip shows as usual)
local function ItemPost(tt, data)
    if tt ~= GameTooltip and tt ~= ItemRefTooltip then return end
    local id = data and data.id
    if not id and tt.GetItem then local _, link = tt:GetItem(); id = link and pr.ID(link) end
    if spend.Seen(id) and type(id) == "number" then spend.Try("profit", pr.ItemTip, tt, id) end
end
if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and Enum and Enum.TooltipDataType and Enum.TooltipDataType.Item then
    TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, ItemPost)
elseif GameTooltip and GameTooltip.HookScript then
    GameTooltip:HookScript("OnTooltipSetItem", function(tt) ItemPost(tt) end)
end
-- saved data loads after this file runs: drop stale costs once you're logged in
do
    local f = CreateFrame("Frame")
    f:RegisterEvent("PLAYER_LOGIN")
    f:SetScript("OnEvent", function(self) self:UnregisterAllEvents(); spend.Try("profit", pr.DropStale) end)
end
if GameTooltip then
    if GameTooltip.SetRecipeResultItem then
        hooksecurefunc(GameTooltip, "SetRecipeResultItem", function(tt, recipeID) spend.Try("profit", pr.RecipeTip, tt, "recipe", recipeID); tt:Show() end)
    end
    if GameTooltip.SetTradeSkillItem then
        hooksecurefunc(GameTooltip, "SetTradeSkillItem", function(tt, index, reagent) if not reagent then spend.Try("profit", pr.RecipeTip, tt, "trade", index); tt:Show() end end)
    end
    if GameTooltip.SetCraftItem then
        hooksecurefunc(GameTooltip, "SetCraftItem", function(tt, index, reagent) if not reagent then spend.Try("profit", pr.RecipeTip, tt, "craft", index); tt:Show() end end)
    end
end
