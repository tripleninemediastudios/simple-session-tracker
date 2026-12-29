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
