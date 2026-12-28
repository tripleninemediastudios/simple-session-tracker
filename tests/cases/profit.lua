-- auction profit, the harder paths: several bids, one deposit over many sales, stacks, names the game forgot, your own COD
local test = T.test

local function Play(saved)
    W.items["Fancy Sword"] = { id = 9001, sell = 100 }
    W.items["Copper Bar"] = { id = 2840, sell = 10 }
    Login(saved)
    GetInboxItem = function(i, a)
        local it = W.inbox[i] and W.inbox[i].items and W.inbox[i].items[a]
        if it then return it.name, W.items[it.name].id, 1, it.n end
    end
    -- an invoice as the game gives it: kind, item, who, bid, buyout, deposit, cut, delay, hour, minute, count
    GetInboxInvoiceInfo = function(i)
        local v = W.inbox[i] and W.inbox[i].inv
        if v then return v.kind, v.item, "Someone", v.bid or 0, v.buyout or 0, v.dep or 0, v.cut or 0, 0, 0, 0, v.n or 1 end
    end
end
local function Bid(id, copper) C_AuctionHouse.PlaceBid(id, copper); Advance(0.3); SetMoney(-copper); Advance(6) end
local function Post(name, dep) C_AuctionHouse.PostCommodity({ name = name }); Advance(0.3); SetMoney(-dep); Advance(6) end
local function Mail(m)
    m.sender, m.days = m.sender or "Auction House", 29
    W.inbox = { m }
    Fire("MAIL_SHOW"); Fire("MAIL_INBOX_UPDATE"); Advance(0.3)
    if m.money then TakeInboxMoney(1) else TakeInboxItem(1, 1) end
    Advance(0.2)
    if m.money or m.cod then SetMoney(m.money or -m.cod) end
    W.inbox = {}
    Fire("MAIL_INBOX_UPDATE"); Advance(3); Fire("MAIL_CLOSED"); Advance(3)
end
local function Won(bid, buyout)
    Mail({ subject = "Auction won: Fancy Sword", items = { { name = "Fancy Sword", n = 1 } }, inv = { kind = "buyer", item = "Fancy Sword", bid = bid, buyout = buyout } })
end
local function Sold(name, n, price, dep)
    Mail({ subject = "Auction successful: " .. name, money = price * 0.95 + dep, inv = { kind = "seller", item = name, bid = price, dep = dep, cut = price * 0.05, n = n } })
end
local function Held(id) local e = acct.prCost and acct.prCost[id]; return e and e.n or 0, e and e.c or 0 end
local function Profit(name) local s = db.session; return ((s.prIn or {})[name] or 0) - ((s.prCost or {})[name] or 0) end

test("profit: a bid you raised costs what you paid in the end", function()
    Play(); W.auctions = { [9001] = { name = "Fancy Sword", buyout = 90000 } }
    Bid(9001, 20000); Bid(9001, 30000)
    Won(30000, 90000)
    local n, c = Held(9001)
    check("held", n, 1); check("cost", c, 30000)
end)

test("profit: a buyout's mail doesn't count another bid as won", function()
    Play(); W.auctions = { [9001] = { name = "Fancy Sword", buyout = 50000 } }
    Bid(9001, 20000); Bid(9001, 50000)
    Won(50000, 50000)
    local n, c = Held(9001)
    check("held", n, 1); check("cost", c, 50000); check("the bid still waits", #db.ahBids, 1)
    Mail({ subject = "Outbid on Fancy Sword", money = 20000 })
    check("no bid left", #db.ahBids, 0)
end)

test("profit: an outbid mail drops the bid it pays back", function()
    Play(); W.auctions = { [9001] = { name = "Fancy Sword", buyout = 90000 } }
    Bid(9001, 20000); Bid(9001, 30000)
    Mail({ subject = "Outbid on Fancy Sword", money = 30000 })
    check("one left", #db.ahBids, 1); check("the other one", db.ahBids[1].amount, 20000)
end)

test("profit: one deposit coming back over several sales", function()
    Play()
    spend.PrBuy(2840, 20, 20000)
    Post("Copper Bar", 200)
    Sold("Copper Bar", 10, 20000, 100); Sold("Copper Bar", 10, 20000, 100)
    check("profit", Profit("Copper Bar"), 38000 - 20000); check("none left", (Held(2840)), 0)
end)

test("profit: the last one you paid for sells while others are still up", function()
    Play()
    spend.PrBuy(2840, 1, 1000)
    Post("Copper Bar", 100); Post("Copper Bar", 100) -- the second is one you looted
    Sold("Copper Bar", 1, 2000, 100)
    check("profit", Profit("Copper Bar"), 1900 - 1000)
end)

test("profit: a deposit that's still coming back isn't in what you paid", function()
    Play()
    spend.PrBuy(2840, 1, 1000); Post("Copper Bar", 100)
    check("still up", (spend.pr.Paid(2840)), 1000)
    Mail({ subject = "Auction expired: Copper Bar", items = { { name = "Copper Bar", n = 1 } } })
    check("expired: a cost now", (spend.pr.Paid(2840)), 1100)
end)

test("profit: a stack bought out counts all of it", function()
    Play(); W.auctions = { [2840] = { name = "Copper Bar", buyout = 5000, n = 5 } }
    Bid(2840, 5000)
    local n, c = Held(2840)
    check("held", n, 5); check("cost", c, 5000)
end)

test("profit: a sale in a later session, the item gone from your bags", function()
    Play()
    spend.PrBuy(9001, 1, 10000)
    local info = GetItemInfo
    GetItemInfo = function(x) if x == "Fancy Sword" then return nil end return info(x) end -- by name: only items the game has at hand
    Sold("Fancy Sword", 1, 20000, 0)
    GetItemInfo = info
    check("profit", Profit("Fancy Sword"), 9000)
end)

test("profit: COD from your own character isn't a second buy", function()
    Play({ account = { chars = { ["Bob-Jones"] = { name = "Bob", second = "Jones", days = {} } } } })
    spend.PrBuy(2840, 5, 5000)
    Mail({ sender = "Bob Jones", subject = "Copper Bar", cod = 5000, items = { { name = "Copper Bar", n = 5 } } })
    local n, c = Held(2840)
    check("held", n, 5); check("cost", c, 5000)
    Mail({ sender = "Cara Smith", subject = "Copper Bar", cod = 700, items = { { name = "Copper Bar", n = 1 } } })
    n, c = Held(2840)
    check("from somebody else: held", n, 6); check("from somebody else: cost", c, 5700)
end)

test("profit: a bid won in a later session, a name the game doesn't know yet", function()
    Play(); W.auctions = { [9001] = { name = "Fancy Sword", buyout = 90000 } }
    local info = GetItemInfo
    GetItemInfo = function(x) if x == "Fancy Sword" then return nil end return info(x) end
    Bid(9001, 20000)
    Won(20000, 90000)
    GetItemInfo = info
    local n, c = Held(9001)
    check("held", n, 1); check("cost", c, 20000)
end)

-- bought, posted, sold (every other time in parts) or expired, in any order: once nothing is left, the profit is the gold in minus the gold out
test("profit: adds up to the gold once everything is sold", function()
    Play()
    local seed = 7
    local function Rnd(n) seed = (seed * 1103 + 12345) % 65536; return math.floor(seed / 16) % n + 1 end
    for round = 1, 40 do
        local parts = round % 2 == 0
        local gold, bag, up = 0, 0, {}
        local before = Profit("Copper Bar")
        local n = Rnd(20) + 5
        spend.PrBuy(2840, n, n * 1000); gold, bag = gold - n * 1000, bag + n
        while bag > 0 or #up > 0 do
            local what = Rnd(4)
            if what <= 2 and bag > 0 then
                local k, dep = Rnd(bag), 600
                spend.PrDeposit(2840, dep); gold, bag = gold - dep, bag - k
                up[#up + 1] = { n = k, each = dep / k }
            elseif what == 3 and #up > 0 then
                local a = up[Rnd(#up)]
                local k = parts and Rnd(a.n) or a.n
                local money = k * 1500 + k * a.each
                spend.PrSold("Copper Bar", k, money, k * a.each); gold, a.n = gold + money, a.n - k
            elseif not parts and #up > 0 and Rnd(3) == 1 then
                local a = table.remove(up, Rnd(#up))
                spend.PrLost(2840); bag = bag + a.n
            end
            for i = #up, 1, -1 do if up[i].n <= 0 then table.remove(up, i) end end
        end
        near("profit", Profit("Copper Bar") - before, gold, 60)
        check("none left", acct.prCost[2840], nil)
    end
end)
