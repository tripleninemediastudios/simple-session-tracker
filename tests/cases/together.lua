-- dates when the clocks change, and auction bids next to buyouts
local test = T.test

-- half an hour into the Monday after the clocks went forward: 24 hours ago was Saturday
local function ClockChange()
    local start, plain, stamp = nil, date, time
    local monday = stamp({ year = 2027, month = 3, day = 15, hour = 0, min = 0 })
    W.epoch = W.epoch + monday - 3600 - 600 - stamp() -- Sunday 23:50 on the clock
    local change = monday - 22 * 3600
    local function Off(t) return t >= change and 3600 or 0 end
    date = function(fmt, t) t = t or stamp(); return plain(fmt, t + Off(t)) end
    time = function(t)
        if not t then return stamp() end
        local v = stamp(t)
        return v >= change + 3600 and v - 3600 or v
    end
end

test("the last minutes before midnight reach the account after a clock change", function()
    ClockChange(); Login()
    Advance(590); Kill("Wolf", 10); Advance(120)
    check("the next day", date("%a"), "Mon")
    check("kills on Sunday", acct.chars[spend.MyKey()].days["2027-03-14"].kills, 1)
end)

-- bids and buyouts of the same item
local function Setup()
    W.items["Fancy Sword"] = { id = 9001, sell = 100 }
    W.auctions = { [9001] = { name = "Fancy Sword", buyout = 50000 }, [9002] = { name = "Linen Cloth", buyout = 4000, n = 20 } }
    Login()
end
local function Bid(id, copper) C_AuctionHouse.PlaceBid(id, copper); Advance(0.3); SetMoney(-copper); Advance(6) end
local function Mail(m, take)
    m.sender, m.days = "Auction House", 29; W.inbox = { m }
    Fire("MAIL_SHOW"); Fire("MAIL_INBOX_UPDATE"); Advance(0.3)
    take(1, 1); Advance(0.2); if m.money then SetMoney(m.money) end
    W.inbox = {}; Fire("MAIL_INBOX_UPDATE"); Advance(3); Fire("MAIL_CLOSED"); Advance(3)
end
test("an outbid mail closes the bid of that amount", function()
    Setup(); Bid(9001, 20000); Bid(9001, 30000)
    Mail({ subject = "Outbid on Fancy Sword", money = 30000 }, TakeInboxMoney)
    check("left", db.ahBids[1].amount, 20000)
end)
test("a buyout is counted once when an older bid on the same item is still open", function()
    Setup(); Bid(9001, 20000); Bid(9001, 50000)
    check("bought once", db.session.ahBuy["Fancy Sword"], 50000)
    GetInboxInvoiceInfo = function() return "buyer", "Fancy Sword", "Seller", 50000, 50000, 0, 0 end
    Mail({ subject = "Auction won: Fancy Sword", items = { { name = "Fancy Sword", n = 1 } } }, TakeInboxItem)
    check("bought", db.session.ahBuy["Fancy Sword"], 50000); check("n", db.session.ahBuyN["Fancy Sword"], 1); check("bid waits", #db.ahBids, 1)
end)
test("a bought-out stack counts every item in it", function() Setup(); Bid(9002, 4000); check("n", db.session.ahBuyN["Linen Cloth"], 20) end)

-- auctions that didn't go as planned
test("a buyout or bid that fails counts nothing, and leaves the next one its own gold", function()
    Setup(); W.auctions[9003] = { name = "Test Axe", buyout = 7000 }
    C_AuctionHouse.PlaceBid(9001, 50000); Advance(1) -- somebody else was faster
    check("nothing bought", db.session.ahBuyN["Fancy Sword"], nil)
    Bid(9003, 7000)
    check("its gold", db.session.ahBuy["Test Axe"], 7000); check("not on the other", db.session.ahBuy["Fancy Sword"], nil)
    C_AuctionHouse.PlaceBid(9001, 20000); Advance(6) -- a bid too low
    check("no bid waits", #db.ahBids, 0)
end)
test("a buy right after a posting without a deposit is a buy", function()
    Setup(); C_AuctionHouse.PostItem({ name = "Linen Cloth" }); Advance(1); Bid(9001, 50000)
    check("bought", db.session.exp["Auction purchases"], 50000); check("no deposit", db.session.exp["Auction deposits"], nil)
end)
test("raising a bid that costs only the difference leaves the next cost alone", function()
    Setup(); Bid(9001, 20000)
    C_AuctionHouse.PlaceBid(9001, 30000); Advance(0.3); SetMoney(-10000); Advance(1)
    C_AuctionHouse.PostItem({ name = "Linen Cloth" }); Advance(0.3); SetMoney(-77); Advance(6)
    check("bids", db.session.exp["Auction purchases"], 30000); check("deposit", db.session.exp["Auction deposits"], 77)
end)
test("a won auction taken from the mailbox a week later is still bought", function()
    Setup(); db.rows.ah = true; Bid(9001, 20000); Skip(7 * 86400); Advance(1)
    W.Script(Row("ah"), "OnEnter")
    check("not shown as waiting", table.concat(GameTooltip._lines, "\n"):find("Bids waiting", 1, true), nil)
    GetInboxInvoiceInfo = function() return "buyer", "Fancy Sword", "Seller", 20000, 50000, 0, 0 end
    Mail({ subject = "Auction won: Fancy Sword", items = { { name = "Fancy Sword", n = 1 } } }, TakeInboxItem)
    check("bought", db.session.ahBuy["Fancy Sword"], 20000)
end)
test("a bid that comes back because the seller canceled no longer waits", function()
    Setup(); Bid(9001, 20000); Bid(9001, 30000)
    Mail({ subject = "Auction cancelled: Fancy Sword", items = { { name = "Fancy Sword", n = 1 } } }, TakeInboxItem) -- your own auction
    check("both wait", #db.ahBids, 2)
    Mail({ subject = "Auction cancelled: Fancy Sword", money = 20000 }, TakeInboxMoney)
    check("one waits", #db.ahBids, 1); check("which", db.ahBids[1].amount, 30000); check("not outbid", db.session.ahOutbid, 0)
end)
test("a failed buy doesn't take the smaller cost right after it", function()
    Setup(); C_AuctionHouse.PlaceBid(9001, 50000); Advance(1)
    C_AuctionHouse.PostItem({ name = "Linen Cloth" }); Advance(0.3); SetMoney(-77)
    check("deposit", db.session.exp["Auction deposits"], 77); check("not bought", db.session.exp["Auction purchases"], nil)
    Advance(6); W.merchant = { { name = "Test Pouch", price = 900 } }; Fire("MERCHANT_SHOW")
    BuyMerchantItem(1, 1); Fire("MERCHANT_CLOSED"); Advance(1) -- the bags are full
    W.taxi = { { name = "Stormwind, Elwynn", type = "CURRENT" }, { name = "Ironforge, Dun Morogh", type = "REACHABLE" } }
    Fire("TAXIMAP_OPENED"); TakeTaxiNode(2); Advance(0.3); SetMoney(-200)
    check("flight", db.session.exp["Flight paths"], 200); check("no purchase", db.session.exp["Vendor purchases"], nil)
end)
