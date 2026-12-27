-- net gold bugs that were fixed: each test failed before its fix
local test = T.test

local start
local function Play()
    W.items["Linen Cloth"] = { id = 2589, sell = 13 }
    W.quests[7] = "A Test Quest"
    Login()
    start = W.money
end
local function Inc(line) return db.session.inc[line] or 0 end
local function Exp(line) return db.session.exp[line] or 0 end
local function Balance()
    local sum = 0
    for _, v in pairs(db.session.inc) do sum = sum + v end
    for _, v in pairs(db.session.exp) do sum = sum - v end
    check("the lines add up to the gold change", sum, W.money - start)
end
local function OpenMail(...) W.inbox = { ... }; MailFrame:Show(); Fire("MAIL_SHOW"); Fire("MAIL_INBOX_UPDATE"); Advance(0.5) end
local function CloseMail() MailFrame:Hide(); Fire("MAIL_CLOSED"); Advance(3) end
local function Take(i)
    local m = W.inbox[i]
    TakeInboxMoney(i); Advance(0.2); SetMoney(m.money)
    table.remove(W.inbox, i); Fire("MAIL_INBOX_UPDATE"); Advance(0.3)
end
local function OpenVendor() MerchantFrame:Show(); Fire("MERCHANT_SHOW") end
local function CloseVendor() MerchantFrame:Hide(); Fire("MERCHANT_CLOSED"); Advance(3) end

------------------------------------------------------------------------
-- quest gold: the money can come just before the game says the quest was turned in
------------------------------------------------------------------------
local function PaidFirst(v) SetMoney(v); Fire("QUEST_TURNED_IN", 7, 100, v); Advance(3) end

test("quest gold that comes before the turn-in", function()
    Play(); PaidFirst(800)
    check("quest", Inc("Quest rewards"), 800); check("not looted", Inc("Looted coin & other"), 0)
    SetMoney(6); Advance(5); SetMoney(32); Advance(5)
    check("loot after it is loot", Inc("Looted coin & other"), 38); check("quest gold stays", Inc("Quest rewards"), 800); Balance()
end)

test("quest gold that comes before the turn-in, at the mailbox", function()
    Play(); OpenMail(); PaidFirst(700); CloseMail()
    check("quest", Inc("Quest rewards"), 700); check("not mail", Inc("Other mail"), 0); Balance()
end)

test("quest gold that comes before the turn-in, at a vendor", function()
    Play(); OpenVendor(); PaidFirst(300); CloseVendor()
    check("quest", Inc("Quest rewards"), 300); check("not a sale", Inc("Vendor sales"), 0); Balance()
end)

test("quest gold hidden in a bigger cost doesn't claim later loot", function()
    Play()
    Fire("QUEST_TURNED_IN", 7, 0, 900); SetMoney(-100); Advance(15)
    SetMoney(900); Advance(3)
    check("quest", Inc("Quest rewards"), 0); check("looted", Inc("Looted coin & other"), 900); Balance()
end)

------------------------------------------------------------------------
-- the mailbox
------------------------------------------------------------------------
for name, refresh in pairs({ ["and the inbox says so"] = true, ["with no word from the inbox"] = false }) do
    test("auction mails whose subject loads late " .. name, function()
        Play()
        local header, invoice, ready = GetInboxHeaderInfo, GetInboxInvoiceInfo, W.t + 1.5
        GetInboxHeaderInfo = function(i)
            local a, b, sender, subject, money, cod, days, items = header(i)
            return a, b, sender, W.t < ready and subject and "Retrieving item information" or subject, money, cod, days, items
        end
        GetInboxInvoiceInfo = function(i) if W.t >= ready then return invoice(i) end end
        local sum, list = 0, {}
        for i, v in ipairs({ 281, 194, 196, 251, 1918, 2635 }) do
            sum = sum + v
            list[i] = { sender = "Test Auction House", subject = "Auction successful: Item " .. i, invoice = "Item " .. i, money = v }
        end
        OpenMail(unpack(list)); Advance(1.5)
        if refresh then Fire("MAIL_INBOX_UPDATE") end
        Advance(1)
        while W.inbox[1] do Take(1) end
        CloseMail()
        check("sales", Inc("Auction sales"), sum); check("not from a player", Inc("Mail from players"), 0)
        check("not in the sender list", (db.session.mailGold or {})["Test Auction House"], nil); Balance()
    end)
end

test("a trade at the mailbox: mail after it is still mail", function()
    Play()
    OpenMail({ sender = "Auction House", subject = "Auction successful: Dense Stone", invoice = "Dense Stone", money = 4000 })
    W.npc = "Cara Jones"; Fire("TRADE_SHOW"); Advance(1); Fire("TRADE_CLOSED"); Advance(0.3); SetMoney(-50); Advance(4)
    Take(1); Advance(3)
    check("trade", Exp("Trades"), 50); check("sale", Inc("Auction sales"), 4000)
    CloseMail(); SetMoney(5); Advance(3); check("closed: loot again", Inc("Looted coin & other"), 5); Balance()
end)

test("a trade at a vendor: a sale after it is still a sale", function()
    Play(); OpenVendor()
    W.npc = "Cara Jones"; Fire("TRADE_SHOW"); Advance(1); Fire("TRADE_CLOSED"); Advance(0.3); SetMoney(50); Advance(4)
    W.bags["0:1"] = { name = "Linen Cloth", n = 5 }
    C_Container.UseContainerItem(0, 1); W.bags["0:1"] = nil; Advance(0.3); SetMoney(65); CloseVendor()
    check("trade", Inc("Trades"), 50); check("sale", Inc("Vendor sales"), 65); Balance()
end)

test("an expired auction tried again after full bags counts once", function()
    Play()
    OpenMail({ sender = "Auction House", subject = "Auction expired: Linen Cloth", items = { { name = "Linen Cloth", n = 5 } } })
    AutoLootMailItem(1); Fire("MAIL_FAILED", 2589); Advance(20)
    AutoLootMailItem(1); Advance(0.3); W.inbox = {}; Fire("MAIL_INBOX_UPDATE"); CloseMail()
    check("expired", db.session.ahExp["Linen Cloth"], 1)
end)

test("a mail with a hidden subject causes no error", function()
    Play()
    local header = GetInboxHeaderInfo
    GetInboxHeaderInfo = function(i)
        local a, b, sender, subject, money, cod, days, items = header(i)
        return a, b, sender, subject and W.Hide(subject), money, cod, days, items
    end
    OpenMail({ sender = "Cara Jones", subject = "hi", money = 500 }); Take(1); CloseMail()
    Balance() -- (an error the addon saved fails the test)
end)

------------------------------------------------------------------------
-- vendor and auction house
------------------------------------------------------------------------
test("selling a damaged item isn't a repair", function()
    Play(); W.repair = 1000; OpenVendor()
    W.repair = 700; SetMoney(250); Advance(1) -- the damaged item is gone, and its repair cost with it
    W.merchant = { { name = "Test Pouch", price = 500 } }
    BuyMerchantItem(1, 1); Advance(0.3); SetMoney(-500); Advance(1)
    check("no repair", Exp("Repairs"), 0); check("bought", Exp("Vendor purchases"), 500)
    W.repair = 0; SetMoney(-700); check("a real one still counts", Exp("Repairs"), 700); CloseVendor(); Balance()
end)

test("a plain bid on the newer auction house isn't bought until it's won", function()
    Play()
    W.auctions = { { name = "Test Sword", buyout = 50000 }, { name = "Test Axe", buyout = 20000 } }
    Fire("AUCTION_HOUSE_SHOW")
    C_AuctionHouse.PlaceBid(1, 10000); Advance(0.3); SetMoney(-10000)
    C_AuctionHouse.PlaceBid(2, 20000); Advance(0.3); SetMoney(-20000)
    Fire("AUCTION_HOUSE_CLOSED"); Advance(3)
    check("a bid", db.session.ahBuy["Test Sword"], nil); check("a buyout", db.session.ahBuy["Test Axe"], 20000)
    OpenMail({ sender = "Auction House", subject = "Outbid on Test Sword", money = 10000 }); Take(1); CloseMail()
    check("refund", Inc("Outbid refunds"), 10000); check("outbid: nothing bought", db.session.ahBuy["Test Sword"], nil); Balance()
end)
