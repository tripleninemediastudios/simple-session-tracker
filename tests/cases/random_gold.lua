-- random play from fixed seeds: whatever order things happen in, every copper lands on its line, and net gold
-- equals the change in money (gold to and from your own characters left out)
local test = T.test
local SEEDS, STEPS = 20, 25
local LAG = 0.2 -- the money comes this long after the click

-- our own dice: math.random gives other numbers on other systems
local seed
local function Roll(lo, hi)
    seed = (seed * 16807) % 2147483647
    return lo + seed % (hi - lo + 1)
end
local function Coin() return Roll(0, 99) < 50 end

local want, moved, serial -- what each line should gain in this step; gold moved between characters so far; for unique names
local function Add(line, v) want[line] = (want[line] or 0) + v end
local function Gain(line, v) Add("in: " .. line, v); SetMoney(v) end
local function Pay(line, v) Add("out: " .. line, v); SetMoney(-v) end

local function OpenMail(list) W.inbox = list; MailFrame:Show(); Fire("MAIL_SHOW"); Fire("MAIL_INBOX_UPDATE"); Advance(0.5) end
local function CloseMail()
    MailFrame:Hide()
    if Coin() then Fire("MAIL_CLOSED") else Fire("PLAYER_INTERACTION_MANAGER_FRAME_HIDE", 17) end
end

-- one random mail; line: where its gold belongs ("own": from your other character, no income)
local function RandomMail()
    serial = serial + 1
    local kind, v = Roll(1, 6), Roll(1000, 3000000)
    if kind == 1 then
        return { sender = "Auction House", subject = "Auction successful: Ore " .. serial, invoice = "Ore " .. serial, money = v, line = "in: Auction sales",
            ready = Coin() and W.t + Roll(0, 30) / 10 or nil } -- the subject may load late
    elseif kind == 2 then return { sender = "Auction House", subject = "Outbid on Ore " .. serial, money = v, line = "in: Outbid refunds" }
    elseif kind == 3 then return { sender = "Ben Smith", subject = "gold " .. serial, money = v, line = "own" }
    elseif kind == 4 then return { sender = "Cara Jones", subject = "gold " .. Roll(1, 3), money = v, line = "in: Mail from players" }
    elseif kind == 5 then return { sender = "Cara Jones", subject = "COD " .. serial, money = 0, cod = v, items = { { name = "Linen Cloth", n = 1 } }, line = "out: COD payments" } end
    return { sender = "Auction House", subject = "Auction expired: Ore " .. serial, money = 0, items = { { name = "Linen Cloth", n = 1 } } }
end

local PLAY = {
    { "loot", function()
        local v = Roll(1, 300)
        if Coin() then Fire("CHAT_MSG_MONEY", "You loot " .. v .. " Copper") end
        Gain("Looted coin & other", v)
    end },
    { "quest", function()
        local v = Roll(500, 9000)
        if Coin() then Gain("Quest rewards", v); Fire("QUEST_TURNED_IN", 7, 10, v)
        else Fire("QUEST_TURNED_IN", 7, 10, v); Advance(LAG); Gain("Quest rewards", v) end
    end },
    { "vendor", function()
        W.repair = Roll(0, 2000); MerchantFrame:Show(); Fire("MERCHANT_SHOW")
        for _ = 1, Roll(1, 6) do
            local what = Roll(1, 3)
            if what == 1 then
                local n = Roll(1, 20)
                W.bags["0:1"] = { name = "Linen Cloth", n = n }; C_Container.UseContainerItem(0, 1); W.bags["0:1"] = nil; Advance(LAG)
                W.repair = math.max(0, W.repair - Roll(0, 100)) -- it may have been a damaged one
                Gain("Vendor sales", 13 * n)
            elseif what == 2 then
                local price = Roll(5, 5000)
                W.merchant[1] = { name = "Test Pouch", price = price }; BuyMerchantItem(1, 1); Advance(LAG); Pay("Vendor purchases", price)
            elseif W.repair > 0 then
                local cost = W.repair
                RepairAllItems(); Advance(LAG); W.repair = 0; Fire("UPDATE_INVENTORY_DURABILITY")
                if Coin() then Pay("Repairs", cost)
                else -- its charge comes folded into the gold of a sale
                    local v = Roll(1, 4000)
                    Add("out: Repairs", cost); Add("in: Vendor sales", v); SetMoney(v - cost); Advance(3)
                end
            end
            Advance(1.1)
        end
        MerchantFrame:Hide(); Fire("MERCHANT_CLOSED")
    end },
    { "send mail", function()
        OpenMail({})
        local v, own = Roll(100, 90000), Coin()
        SetSendMailMoney(v); SendMail(own and "Ben Smith" or "Cara Jones", "x", "")
        if Roll(1, 4) == 1 then -- it fails, and one without gold goes out
            Fire("MAIL_FAILED"); Advance(1)
            v = 0; SetSendMailMoney(0); SendMail("Cara Jones", "x", "")
        end
        Fire("MAIL_SEND_SUCCESS"); Advance(LAG)
        Add("out: Mail postage", 30)
        if v > 0 then if own then moved = moved - v else Add("out: Gold mailed", v) end end
        SetMoney(-v - 30); CloseMail()
    end },
    { "open mail", function()
        W.zeroOnTake = Roll(1, 3) == 1
        local list = {}
        for i = 1, Roll(1, 14) do list[i] = RandomMail(); list[i].days = 29 - i / 100 end
        local together, owed = Coin(), 0
        local function Land() if owed > 0 then local v = owed; owed = 0; SetMoney(v) end end
        OpenMail(list); Advance(Roll(0, 20) / 10)
        if Coin() then Fire("MAIL_INBOX_UPDATE") end
        while #W.inbox > 0 do
            local i = Coin() and 1 or #W.inbox
            local m = W.inbox[i]
            if m.cod then
                if Coin() then TakeInboxItem(i, 1) end
                Land(); AutoLootMailItem(i); Advance(LAG); Add(m.line, m.cod); SetMoney(-m.cod)
            else
                if Coin() then
                    AutoLootMailItem(i)
                    if Coin() then Advance(0.1); TakeInboxMoney(i) end
                elseif m.items then TakeInboxItem(i, 1) else TakeInboxMoney(i) end
                Advance(LAG)
                if m.line == "own" then moved = moved + m.money elseif m.line then Add(m.line, m.money) end
                owed = owed + m.money
            end
            -- the gold lands before or after the mail leaves, or with the next one's
            local before, wait = Coin(), together and Roll(1, 3) > 1
            if before and not wait then Land() end
            table.remove(W.inbox, i); Fire("MAIL_INBOX_UPDATE")
            if not before and not wait then Advance(0.1); Land() end
            Advance(0.3)
        end
        Land(); Advance(1); CloseMail()
    end },
    { "train", function()
        local cost = Roll(10, 9000)
        Fire("TRAINER_SHOW"); W.trainer[1] = { name = "Test Bolt", cost = cost }; BuyTrainerService(1); Advance(LAG)
        Pay("Training", cost); Fire("TRAINER_CLOSED")
    end },
    { "fly", function()
        W.taxi = { { name = "Stormwind, Elwynn", type = "CURRENT" }, { name = "Ironforge, Dun Morogh", type = "REACHABLE" } }
        Fire("TAXIMAP_OPENED"); TakeTaxiNode(2); Advance(LAG); Pay("Flight paths", Roll(50, 900)); Fire("TAXIMAP_CLOSED")
    end },
    { "trade", function()
        local atMail = Coin()
        if atMail then OpenMail({}) end
        W.npc = "Cara Jones"; Fire("TRADE_SHOW"); Advance(2); Fire("TRADE_CLOSED")
        if Coin() then Gain("Trades", Roll(1, 9999)) else Pay("Trades", Roll(1, 9999)) end
        if atMail then Advance(3); CloseMail() end
    end },
    { "auction house", function()
        W.auctions[1] = { name = "Test Sword", buyout = 5000 }
        local bid = Roll(100, 9999)
        Fire("AUCTION_HOUSE_SHOW"); C_AuctionHouse.PlaceBid(1, bid); Advance(LAG); Pay("Auction purchases", bid)
        C_AuctionHouse.PostItem({}); Advance(5.5) -- this one asks for no deposit
        C_AuctionHouse.PostItem({}); Advance(LAG); Pay("Auction deposits", 77); Fire("AUCTION_HOUSE_CLOSED")
    end },
    { "hours pass", function() Advance(20000, 5000) end },
}

local function Lines(seg)
    local out = {}
    for k, v in pairs(seg.inc) do out["in: " .. k] = v end
    for k, v in pairs(seg.exp) do out["out: " .. k] = v end
    return out
end
local function Net(...)
    local n = 0
    for _, seg in ipairs({ ... }) do
        for _, v in pairs(seg.inc) do n = n + v end
        for _, v in pairs(seg.exp) do n = n - v end
    end
    return n
end

for s = 1, SEEDS do
    test("seed " .. s, function()
        seed, moved, serial = s * 7919, 0, 0
        W.items["Linen Cloth"] = { id = 2589, sell = 13 }
        W.quests[7] = "A Test Quest"
        local header, invoice = GetInboxHeaderInfo, GetInboxInvoiceInfo
        local function Late(i) local m = W.inbox[i]; return m and m.ready and W.t < m.ready end
        GetInboxHeaderInfo = function(i)
            local a, b, sender, subject, money, cod, days, items = header(i)
            return a, b, sender, Late(i) and "Retrieving item information" or subject, money, cod, days, items
        end
        GetInboxInvoiceInfo = function(i) if not Late(i) then return invoice(i) end end
        Login({ account = { lifetime = true, chars = { ["Ben-Smith"] = { name = "Ben", second = "Smith", days = {} } } } })
        -- a first auction mail, loaded: SST knows the auction house by its sender from then on. (Before that, an auction
        -- mail taken while its subject and invoice are both still loading looks like a player's.)
        OpenMail({ { sender = "Auction House", subject = "Auction successful: Ore 0", invoice = "Ore 0", money = 100 } }); CloseMail(); Advance(3)
        local start = W.money
        for step = 1, STEPS do
            local play = PLAY[Roll(1, #PLAY)]
            local before = Lines(db.session)
            want = {}
            play[2](); Advance(12, 1)
            local after = Lines(db.session)
            for line in pairs(want) do after[line] = after[line] or 0 end
            for line, v in pairs(after) do
                local got = v - (before[line] or 0)
                if got ~= (want[line] or 0) then check("step " .. step .. ", " .. play[1] .. ", " .. line, got, want[line] or 0) end
            end
        end
        local days = {}
        for _, d in pairs(db.days) do days[#days + 1] = d end
        check("net, session", Net(db.session), W.money - start - moved)
        check("net, all days", Net(unpack(days)), W.money - start - moved)
        check("net, character", Net(db.life), W.money - start - moved)
        check("net, account", Net(acct.life), W.money - start - moved)
    end)
end
