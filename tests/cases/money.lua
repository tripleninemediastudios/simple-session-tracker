-- net gold: every way gold comes in or goes out lands on its own line, once
local test = T.test

local start
local function Play()
    W.items["Linen Cloth"] = { id = 2589, sell = 13 }
    W.items["Broken Fang"] = { id = 7073, sell = 50, q = 0 }
    W.items["Torn Claw"] = { id = 7074, sell = 25, q = 0 }
    W.items["Test Relic"] = { id = 7075, sell = 999 }
    W.items["Gromsblood"] = { id = 8846 }
    W.items["Dense Stone"] = { id = 12365 }
    Login({ account = { chars = { ["Ben-Smith"] = { name = "Ben", second = "Smith", days = {} } } } })
    start = W.money
end
local function Inc(line) return db.session.inc[line] end
local function Exp(line) return db.session.exp[line] end
local function In(line, name) local d = db.session.det; return d and d[line] and d[line][name] end
local function Count(line, name) local d = db.session.detN; return d and d[line] and d[line][name] end
-- what the lines add up to is what really changed, except gold moved between your own characters
local function Balance(moved)
    local sum = 0
    for _, v in pairs(db.session.inc) do sum = sum + v end
    for _, v in pairs(db.session.exp) do sum = sum - v end
    check("the lines add up to the gold change", sum, W.money - start - (moved or 0))
end
local function Lines(tbl) local n = 0 for _ in pairs(tbl) do n = n + 1 end return n end
local function Only(tbl, line, v) -- this line and no other
    check(line, tbl[line], v); check("lines used", Lines(tbl), 1)
    check("nothing on the other side", Lines(tbl == db.session.inc and db.session.exp or db.session.inc), 0)
    Balance()
end

local function Vendor() MerchantFrame:Show(); Fire("MERCHANT_SHOW") end
local function Sell(slot) C_Container.UseContainerItem(0, slot); Advance(0.3); W.bags["0:" .. slot] = nil end

test("income: vendor sale", function()
    Play(); Vendor()
    W.bags["0:1"] = { name = "Linen Cloth", n = 5 }
    Sell(1); SetMoney(65)
    Only(db.session.inc, "Vendor sales", 65)
    check("item", In("Vendor sales", "Linen Cloth"), 65); check("count", Count("Vendor sales", "Linen Cloth"), 5)
end)

test("income: sell all junk", function()
    Play(); Vendor()
    W.bags["0:1"], W.bags["0:2"], W.bags["0:3"] = { name = "Broken Fang", n = 2 }, { name = "Torn Claw", n = 1 }, { name = "Linen Cloth", n = 1 }
    C_MerchantFrame.SellAllJunkItems(); Advance(0.3); SetMoney(100); Advance(0.3); SetMoney(25)
    Only(db.session.inc, "Vendor sales", 125)
    check("first", In("Vendor sales", "Broken Fang"), 100); check("second", In("Vendor sales", "Torn Claw"), 25)
    check("not junk, not sold", In("Vendor sales", "Linen Cloth"), nil)
end)

test("income: a sale whose gold never comes doesn't hold up the next", function()
    Play(); Vendor()
    W.bags["0:1"], W.bags["0:2"] = { name = "Test Relic", n = 1 }, { name = "Linen Cloth", n = 1 }
    Sell(1); Sell(2); SetMoney(13)
    check("item", In("Vendor sales", "Linen Cloth"), 13); check("odd item", In("Vendor sales", "Test Relic"), nil)
    Balance()
end)

test("income: quest reward", function()
    Play()
    W.quests[123] = "A Test Quest"
    Fire("QUEST_TURNED_IN", 123, 500, 2500); SetMoney(2500)
    Only(db.session.inc, "Quest rewards", 2500)
    check("quest", In("Quest rewards", "A Test Quest"), 2500); check("in loot value too", db.session.coin, 2500)
end)

test("income: looted coin", function()
    Play()
    W.target = { name = "Young Wolf", dead = true, hostile = true, guid = "Creature-0-1-0-1-299-000001" }
    Fire("LOOT_OPENED"); Fire("CHAT_MSG_MONEY", "You loot 1 Silver, 20 Copper"); SetMoney(120); Fire("LOOT_CLOSED")
    Only(db.session.inc, "Looted coin & other", 120)
    check("gold looted", db.session.coin, 120); check("by mob", db.session.src.coin["Young Wolf"], 120)
end)

test("income: pickpocketing", function()
    Play()
    W.target = { name = "Test Thug", hostile = true, guid = "Creature-0-1-0-1-94-000001" }
    Fire("PLAYER_TARGET_CHANGED"); Fire("UNIT_SPELLCAST_SUCCEEDED", "player", "cast", 921)
    W.loot = { { guid = W.target.guid, kind = 2 } }
    Fire("LOOT_OPENED"); Fire("CHAT_MSG_MONEY", "You loot 40 Copper"); SetMoney(40); Fire("LOOT_CLOSED")
    Only(db.session.inc, spend.PICK, 40)
    check("mob", In(spend.PICK, "Test Thug"), 40)
end)

for _, side in ipairs({ { "income", 5000, "inc" }, { "expense", -7000, "exp" } }) do
    test(side[1] .. ": trade", function()
        Play()
        W.npc = "Cara Jones"
        Fire("TRADE_SHOW"); Advance(1); Fire("TRADE_CLOSED"); SetMoney(side[2])
        Only(db.session[side[3]], "Trades", math.abs(side[2]))
        check("with", In("Trades", "Cara Jones"), math.abs(side[2]))
    end)
end

------------------------------------------------------------------------
-- the mailbox. Taken the way "Open All" does it: two calls for one mail, the gold a moment later
------------------------------------------------------------------------
local function Mailbox(...) W.inbox = { ... }; MailFrame:Show(); Fire("MAIL_SHOW"); Fire("MAIL_INBOX_UPDATE"); Advance(0.5) end
local function CloseMail() MailFrame:Hide(); Fire("MAIL_CLOSED"); Advance(3) end
local function TakeGold(i, late)
    local m = W.inbox[i]
    AutoLootMailItem(i); Advance(0.2); TakeInboxMoney(i); Advance(0.3)
    if late then table.remove(W.inbox, i); Fire("MAIL_INBOX_UPDATE"); Advance(0.3) end
    SetMoney(m.money)
    if not late then table.remove(W.inbox, i); Fire("MAIL_INBOX_UPDATE") end
    Advance(2)
end
local MAILS = {
    ["auction sale"] = { line = "Auction sales", mail = { sender = "Auction House", subject = "Auction successful: Dense Stone", money = 240000, invoice = "Dense Stone", cut = 12000 } },
    ["gold from a player"] = { line = "Mail from players", mail = { sender = "Cara Jones", subject = "thanks", money = 10000 }, who = true },
    ["outbid refund"] = { line = "Outbid refunds", mail = { sender = "Auction House", subject = "Outbid on Dense Stone", money = 800 } },
    ["gold from your own character"] = { mail = { sender = "Ben Smith", subject = "gold", money = 50000 }, who = true },
}
for name, m in pairs(MAILS) do
    for _, zero in ipairs({ false, true }) do
        for _, late in ipairs({ false, true }) do
            test("income: " .. name .. (zero and ", header reads 0" or "") .. (late and ", gold after the mail is gone" or ""), function()
                Play()
                W.zeroOnTake = zero
                Mailbox(m.mail); TakeGold(1, late); CloseMail()
                if m.line then Only(db.session.inc, m.line, m.mail.money)
                else check("a transfer, not income", Lines(db.session.inc), 0); Balance(m.mail.money) end
                if m.who then check("listed by sender", db.session.mailGold[m.mail.sender], m.mail.money) end
                if name == "auction sale" then
                    check("auction row", db.session.ahSold["Dense Stone"], 240000)
                    check("sold once", db.session.ahSoldN["Dense Stone"], 1)
                end
            end)
        end
    end
end

test("income: gold from your own character, counted when the setting is on", function()
    Play(); db.countAltMail = true
    Mailbox({ sender = "Ben Smith", subject = "gold", money = 50000 }); TakeGold(1); CloseMail()
    Only(db.session.inc, "Mail from your characters", 50000)
end)

test("income: a mail nobody can place", function()
    Play()
    Mailbox(); SetMoney(300); Advance(2); CloseMail()
    Only(db.session.inc, "Other mail", 300)
end)

test("income: two sold mails with one subject", function()
    Play(); W.zeroOnTake = true
    local function Sold(v) return { sender = "Auction House", subject = "Auction successful: Dense Stone", money = v, invoice = "Dense Stone" } end
    Mailbox(Sold(30000), Sold(70000)); TakeGold(2); TakeGold(1); CloseMail()
    Only(db.session.inc, "Auction sales", 100000)
    check("value", db.session.ahSold["Dense Stone"], 100000); check("count", db.session.ahSoldN["Dense Stone"], 2)
end)

test("income: several mails' gold landing at once", function()
    Play()
    Mailbox({ sender = "Auction House", subject = "Auction successful: Dense Stone", money = 3000, invoice = "Dense Stone" },
        { sender = "Cara Jones", subject = "hi", money = 500 })
    TakeInboxMoney(1); TakeInboxMoney(2); W.inbox = {}; Fire("MAIL_INBOX_UPDATE"); SetMoney(3500); Advance(2); CloseMail()
    check("sales", Inc("Auction sales"), 3000); check("player", Inc("Mail from players"), 500); Balance()
end)

test("income: a sale and a refund for the same gold, both gone before either lands", function()
    Play()
    local function Mails() return { sender = "Auction House", subject = "Auction successful: Dense Stone", money = 800, invoice = "Dense Stone" },
        { sender = "Auction House", subject = "Outbid on Gromsblood", money = 800 } end
    Mailbox(Mails())
    TakeInboxMoney(1); TakeInboxMoney(2); W.inbox = {}; Fire("MAIL_INBOX_UPDATE"); SetMoney(800); Advance(0.1); SetMoney(800); Advance(3); CloseMail()
    check("sales", Inc("Auction sales"), 800); check("refunds", Inc("Outbid refunds"), 800); Balance()
end)

test("income: quest gold at the mailbox, the turn-in after the mail was placed", function()
    Play()
    Mailbox({ sender = "Auction House", subject = "Auction successful: Dense Stone", money = 800, invoice = "Dense Stone" })
    SetMoney(800); Advance(0.5); W.inbox = {}; Fire("MAIL_INBOX_UPDATE"); Advance(1.5)
    check("placed", Inc("Auction sales"), 800)
    Fire("QUEST_TURNED_IN", 7, 0, 800); SetMoney(800); Advance(2); CloseMail()
    check("sales", Inc("Auction sales"), 800); check("quest", Inc("Quest rewards"), 800); Balance()
end)

test("income: old quest gold that never came isn't added to the next quest's", function()
    Play()
    Fire("QUEST_TURNED_IN", 7, 0, 900); SetMoney(-100); Advance(60) -- landed together with a bigger cost
    Fire("QUEST_TURNED_IN", 8, 0, 500); SetMoney(500); Advance(1)
    Fire("CHAT_MSG_MONEY", "You loot 40 Copper"); SetMoney(40)
    check("quest", Inc("Quest rewards"), 500); check("looted", Inc("Looted coin & other"), 40); Balance()
end)

local function Send(to, gold)
    if gold then SetSendMailMoney(gold) end
    SendMail(to, "x", ""); Fire("MAIL_SEND_SUCCESS"); Advance(0.3); SetMoney(-(gold or 0) - 30)
end
for _, zero in ipairs({ false, true }) do
    test("expense: COD" .. (zero and ", header reads 0" or ""), function()
        Play(); W.zeroOnTake = zero
        Mailbox({ sender = "Cara Jones", subject = "Gromsblood", cod = 25000, items = { { name = "Gromsblood", n = 5 } } })
        TakeInboxItem(1, 1); Advance(0.1); AutoLootMailItem(1); Advance(0.3); SetMoney(-25000)
        W.inbox = {}; Fire("MAIL_INBOX_UPDATE"); Advance(0.3)
        Only(db.session.exp, "COD payments", 25000)
        Send("Cara Jones"); CloseMail() -- right after: the second call for the COD mail must not take this gold
        check("COD once", Exp("COD payments"), 25000); check("postage", Exp("Mail postage"), 30); Balance()
        check("item", db.session.mailCOD["Gromsblood"], 25000)
    end)
end

test("expense: two identical CODs in a row", function()
    Play()
    local function Cod() return { sender = "Cara Jones", subject = "Gromsblood", cod = 700, items = { { name = "Gromsblood", n = 1 } } } end
    Mailbox(Cod(), Cod())
    for _ = 1, 2 do
        TakeInboxItem(1, 1); Advance(0.2); SetMoney(-700); table.remove(W.inbox, 1); Fire("MAIL_INBOX_UPDATE"); Advance(0.5)
    end
    CloseMail()
    Only(db.session.exp, "COD payments", 1400)
end)

test("expense: postage", function()
    Play(); Mailbox(); Send("Cara Jones"); CloseMail()
    Only(db.session.exp, "Mail postage", 30)
end)

test("expense: gold mailed to a player", function()
    Play(); Mailbox(); Send("Cara Jones", 5000); CloseMail()
    check("gold", Exp("Gold mailed"), 5000); check("postage", Exp("Mail postage"), 30)
    check("to", db.session.mailSent["Cara Jones"], 5000); Balance()
end)

test("expense: gold mailed to your own character", function()
    Play(); Mailbox(); Send("Ben Smith", 100000)
    check("a transfer", Exp("Gold mailed to your characters"), nil); check("postage counts", Exp("Mail postage"), 30)
    check("listed", db.session.mailSent["Ben Smith"], 100000); Balance(-100000)
    db.countAltMail = true
    Send("ben smith", 2000); CloseMail()
    check("counted when the setting is on", Exp("Gold mailed to your characters"), 2000); Balance(-100000)
end)

test("expense: a send that fails leaves nothing behind", function()
    Play(); Mailbox()
    SetSendMailMoney(9000); SendMail("Nobody", "x", ""); Fire("MAIL_FAILED"); Advance(0.5)
    Send("Cara Jones", 400); CloseMail()
    check("gold", Exp("Gold mailed"), 400); check("postage", Exp("Mail postage"), 30)
    check("nothing to the failed one", db.session.mailSent["Nobody"], nil); Balance()
end)

test("expense: an inbox error doesn't drop a waiting send", function()
    Play(); Mailbox({ sender = "Cara Jones", subject = "Linen Cloth", items = { { name = "Linen Cloth", n = 1 } } })
    SetSendMailMoney(9000); SendMail("Cara Jones", "x", "")
    TakeInboxItem(1, 1); Fire("MAIL_FAILED", 2589); Advance(0.5); SetMoney(-9030); CloseMail()
    check("gold", Exp("Gold mailed"), 9000); check("postage", Exp("Mail postage"), 30); Balance()
end)

------------------------------------------------------------------------
test("expense: vendor purchases", function()
    Play(); Vendor()
    W.merchant = { { name = "Test Pouch", price = 2000 }, { name = "Ice Cold Milk", price = 500, stack = 5 }, { name = "Heavy Box", price = 9999 } }
    BuyMerchantItem(1, 1); Advance(0.3); SetMoney(-2000)
    BuyMerchantItem(2); Advance(0.3); SetMoney(-500)
    BuyMerchantItem(2, 10); Advance(0.3); SetMoney(-1000)
    BuyMerchantItem(3, 1); Advance(0.3); BuyMerchantItem(1, 1); Advance(0.3); SetMoney(-2000) -- bags full, then one that works
    Only(db.session.exp, "Vendor purchases", 5500)
    check("item", In("Vendor purchases", "Test Pouch"), 4000); check("failed buy", In("Vendor purchases", "Heavy Box"), nil)
    check("stacks", Count("Vendor purchases", "Ice Cold Milk"), 15)
end)

test("expense: buyback", function()
    Play(); Vendor()
    W.buyback = { { name = "Linen Cloth", price = 65, n = 5 } }
    BuybackItem(1); Advance(0.3); SetMoney(-65)
    Only(db.session.exp, "Vendor purchases", 65)
    check("item", In("Vendor purchases", "Linen Cloth  (buyback)"), 65)
end)

test("expense: junk sold and gear repaired in the same moment, durability first", function()
    Play(); W.repair = 1000; Vendor()
    RepairAllItems(); W.repair = 0
    SetMoney(250); SetMoney(-1000)
    check("repair", Exp("Repairs"), 1000); check("no purchase", Exp("Vendor purchases") or 0, 0)
    Balance()
end)

-- this client doesn't send MAIL_CLOSED: only the general "a window closed" event, with the window's number
test("the mailbox closes without MAIL_CLOSED", function()
    Play(); MailFrame:Show(); Fire("MAIL_SHOW"); Advance(1); MailFrame:Hide()
    Fire("PLAYER_INTERACTION_MANAGER_FRAME_HIDE", 5); SetMoney(-30); check("another window: still open", Exp("Mail postage"), 30)
    Fire("PLAYER_INTERACTION_MANAGER_FRAME_HIDE", 17); Advance(5)
    SetMoney(14); check("looted coin", Inc("Looted coin & other"), 14); check("no mail", Inc("Other mail"), nil)
    SetMoney(-1000); check("a later cost", Exp("Other"), 1000); check("postage stays", Exp("Mail postage"), 30); Balance()
end)
test("expense: a bank slot, bought the newer way", function()
    Play(); C_Bank.PurchaseBankTab(0); Advance(0.3); SetMoney(-1000)
    Only(db.session.exp, "Bank slots", 1000); Balance()
end)

-- the game can fold a repair's charge into the gold of a sale that lands with it: one smaller gain, no cost to see
test("expense: a repair folded into a junk sale", function()
    Play(); W.repair = 499; Vendor()
    SetMoney(300); RepairAllItems(); Advance(0.2); W.repair = 0; Fire("UPDATE_INVENTORY_DURABILITY")
    SetMoney(5527 - 499); SetMoney(700); Advance(4)
    check("repair", Exp("Repairs"), 499); check("sales", Inc("Vendor sales"), 300 + 5527 + 700); Balance()
    check("zone", In("Repairs", "Elwynn Forest"), 499)
    W.merchant = { { name = "Test Pouch", price = 2000 } }
    BuyMerchantItem(1, 1); SetMoney(-2000)
    check("a later buy is no repair", Exp("Vendor purchases"), 2000); check("repair stays", Exp("Repairs"), 499); Balance()
end)
test("expense: a repair that cost more than the sale it landed with", function()
    Play(); W.repair = 1000; Vendor()
    RepairAllItems(); Advance(0.2); W.repair = 0; Fire("UPDATE_INVENTORY_DURABILITY"); SetMoney(400 - 1000); Advance(4)
    check("repair", Exp("Repairs"), 1000); check("sales", Inc("Vendor sales"), 400); Balance()
end)
test("expense: a sale next to a repair that wasn't folded in, wasn't paid by you or didn't happen", function()
    Play(); W.repair = 1000; Vendor()
    RepairAllItems(); SetMoney(250); Advance(0.2); W.repair = 0; Fire("UPDATE_INVENTORY_DURABILITY"); SetMoney(-1000); Advance(4)
    check("once", Exp("Repairs"), 1000); check("sales", Inc("Vendor sales"), 250)
    Fire("MERCHANT_CLOSED"); W.repair = 600; Fire("MERCHANT_SHOW")
    RepairAllItems(true); W.repair = 0; Fire("UPDATE_INVENTORY_DURABILITY"); SetMoney(100); Advance(4) -- the guild paid
    check("guild", Exp("Repairs"), 1000); check("sales 2", Inc("Vendor sales"), 350)
    Fire("MERCHANT_CLOSED"); W.repair = 600; Fire("MERCHANT_SHOW")
    RepairAllItems(); SetMoney(100); Advance(4) -- refused: the cost is still there
    check("refused", Exp("Repairs"), 1000); check("sales 3", Inc("Vendor sales"), 450); Balance()
end)

test("expense: repairs, alone and together with a purchase", function()
    Play(); W.repair = 1000; Vendor()
    W.repair = 0; SetMoney(-1000)
    Only(db.session.exp, "Repairs", 1000)
    check("zone", In("Repairs", "Elwynn Forest"), 1000)
    Fire("MERCHANT_CLOSED"); W.repair = 300; Fire("MERCHANT_SHOW")
    W.merchant = { { name = "Test Pouch", price = 2000 } }
    BuyMerchantItem(1, 1); W.repair = 0; SetMoney(-2300)
    check("repair", Exp("Repairs"), 1300); check("purchase", Exp("Vendor purchases"), 2000); Balance()
end)

test("expense: training", function()
    Play(); Fire("TRAINER_SHOW")
    W.trainer = { { name = "Fireball", rank = "Rank 5", cost = 4000 } }
    BuyTrainerService(1); Advance(0.3); SetMoney(-4000); Fire("TRAINER_CLOSED")
    Only(db.session.exp, "Training", 4000)
    check("skill", In("Training", "Fireball  |cff999999Rank 5|r"), 4000)
end)

test("expense: flight path", function()
    Play()
    W.taxi = { { name = "Stormwind, Elwynn", type = "CURRENT" }, { name = "Ironforge, Dun Morogh", type = "REACHABLE" } }
    Fire("TAXIMAP_OPENED"); TakeTaxiNode(2); Advance(0.3); SetMoney(-500); Fire("TAXIMAP_CLOSED"); Advance(3)
    Only(db.session.exp, "Flight paths", 500)
    check("route", In("Flight paths", "Stormwind > Ironforge"), 500)
end)

-- newer auction house window, then the older functions
for name, buy in pairs({
    ["commodity"] = function() C_AuctionHouse.ConfirmCommoditiesPurchase(8846, 8) end,
    ["item"] = function() W.auctions = { [77] = { name = "Gromsblood", buyout = 28800 } }; C_AuctionHouse.PlaceBid(77, 28800) end,
    ["buyout, older window"] = function() W.auctions = { { name = "Gromsblood", n = 8, buyout = 28800 } }; PlaceAuctionBid("list", 1, 28800) end,
}) do
    test("expense: auction bought, " .. name, function()
        Play(); Fire("AUCTION_HOUSE_SHOW")
        buy(); Advance(0.3); SetMoney(-28800); Fire("AUCTION_HOUSE_CLOSED")
        Only(db.session.exp, "Auction purchases", 28800)
        check("item", db.session.ahBuy["Gromsblood"], 28800)
    end)
end

test("expense: a bid, won by mail later", function()
    Play(); Fire("AUCTION_HOUSE_SHOW")
    W.auctions = { { name = "Gromsblood", n = 8, buyout = 28800 } }
    PlaceAuctionBid("list", 1, 900); Advance(0.3); SetMoney(-900); Fire("AUCTION_HOUSE_CLOSED"); Advance(3)
    Only(db.session.exp, "Auction purchases", 900)
    check("not bought yet", db.session.ahBuy["Gromsblood"], nil)
    Mailbox({ sender = "Auction House", subject = "Auction won: Gromsblood", items = { { name = "Gromsblood", n = 8 } } })
    TakeInboxItem(1, 1); CloseMail()
    check("bought", db.session.ahBuy["Gromsblood"], 900); check("count", db.session.ahBuyN["Gromsblood"], 8); Balance()
end)

for name, post in pairs({
    ["item"] = function() C_AuctionHouse.PostItem({ name = "Dense Stone" }) end,
    ["commodity"] = function() C_AuctionHouse.PostCommodity({ name = "Dense Stone" }) end,
    ["older window"] = function() W.sellSlot = "Dense Stone"; ClickAuctionSellItemButton(); W.sellSlot = nil; PostAuction(1, 2, 3, 1, 1) end,
}) do
    test("expense: auction deposit, " .. name, function()
        Play(); Fire("AUCTION_HOUSE_SHOW")
        post(); Advance(0.3); SetMoney(-120); Fire("AUCTION_HOUSE_CLOSED")
        Only(db.session.exp, "Auction deposits", 120)
        check("item", db.session.ahDep["Dense Stone"], 120)
    end)
end

for name, cancel in pairs({
    ["newer window"] = function() W.auctions = { [77] = { name = "Dense Stone" } }; C_AuctionHouse.CancelAuction(77) end,
    ["older window"] = function() W.auctions = { { name = "Dense Stone" } }; CancelAuction(1) end,
}) do
    test("expense: auction cancel fee, " .. name, function()
        Play(); Fire("AUCTION_HOUSE_SHOW")
        cancel(); Advance(0.3); SetMoney(-55); Fire("AUCTION_HOUSE_CLOSED")
        Only(db.session.exp, "Auction cancel fees", 55)
        check("cancelled", db.session.ahCan["Dense Stone"], 1)
    end)
end

test("expense: transmog", function()
    Play(); Fire("TRANSMOGRIFY_OPEN"); SetMoney(-640); Fire("TRANSMOGRIFY_CLOSE")
    Only(db.session.exp, "Transmog", 640)
end)

for line, pay in pairs({ ["Bank slots"] = "PurchaseSlot", ["Stable slots"] = "BuyStableSlot", ["Talent resets"] = "ConfirmTalentWipe", ["Guild charter"] = "BuyGuildCharter" }) do
    test("expense: " .. line, function()
        Play(); _G[pay](); Advance(0.3); SetMoney(-1000)
        Only(db.session.exp, line, 1000)
    end)
end

test("expense: unknown, by zone", function()
    Play(); SetMoney(-777)
    Only(db.session.exp, "Other", 777)
    check("zone", In("Other", "Elwynn Forest"), 777)
end)

------------------------------------------------------------------------
test("the Net gold list opens per line and shows what no detail covers", function()
    Play(); W.repair = 1000; Vendor(); W.repair = 0; SetMoney(-1000)
    db.lootOpen["s:Repairs"] = true
    local list = {}
    spend.NetLine(list, db.session, { name = "Repairs", v = 1500 }, -1, "s")
    check("header", list[1].header, "s:Repairs"); check("lines", #list, 3); check("not itemized", list[3].v, 500)
end)

test("Trades: received lines keep a plus and given lines a minus, whichever part was opened first", function()
    Login(); W.npc = "Bob"
    Fire("TRADE_SHOW"); SetMoney(300); Fire("TRADE_CLOSED"); Advance(3)
    Fire("TRADE_SHOW"); SetMoney(-100); Fire("TRADE_CLOSED"); Advance(3)
    db.expanded = "net"
    local function Signs() -- the sign of each open line about Bob, top to bottom
        _SST.Render(); _SST.Render()
        local out = ""
        for _, f in ipairs(W.frames) do
            local e = f._parent == SimpleSessionTrackerFrame and f:IsShown() and rawget(f, "entry")
            if e and e.name:find("Bob", 1, true) then out = out .. Plain(f.value:GetText()):sub(1, 1) end
        end
        return out
    end
    local open = db.lootOpen
    open.gain, open["g:Trades"], open.spent, open["s:Trades"] = true, true, false, false; check("received", Signs(), "+")
    open.gain, open.spent, open["s:Trades"] = false, true, true; check("given", Signs(), "-")
    open.gain = true; check("both", Signs(), "+-")
end)

test("an error in a detail is saved quietly and the gold still counts", function()
    Play(); T.expectErrors()
    GetTrainerServiceInfo = function() error("boom") end
    Fire("TRAINER_SHOW"); BuyTrainerService(1); Advance(0.3); SetMoney(-100)
    check("saved", #db.errors, 1); check("counted", Exp("Training"), 100)
end)

test("gold spent also counts for today, the run and lifetime", function()
    Login({ account = { lifetime = true } })
    Zone("The Stockade", { kind = "party", id = 34 }); Kill("Test Inmate", 10)
    SetMoney(-50)
    for name, seg in pairs({ session = db.session, today = db.days["2026-12-18"], run = db.run, character = db.life, account = acct.life }) do
        check(name, seg.exp.Other, 50)
    end
end)

test("an auction you won, taken again after full bags, counts one bid", function()
    Play()
    W.auctions = { [77] = { name = "Fancy Sword", buyout = 50000 } }
    for _, copper in ipairs({ 20000, 30000 }) do C_AuctionHouse.PlaceBid(77, copper); Advance(0.3); SetMoney(-copper); Advance(6) end
    W.inbox = { { sender = "Auction House", days = 29, subject = "Auction won: Fancy Sword", items = { { name = "Fancy Sword", n = 1 } } } }
    Fire("MAIL_SHOW"); Fire("MAIL_INBOX_UPDATE"); Advance(0.3)
    TakeInboxItem(1, 1); Advance(20); TakeInboxItem(1, 1); Advance(1)
    check("bought", db.session.ahBuyN["Fancy Sword"], 1); check("still waiting", #db.ahBids, 1)
end)

test("a trained skill's name has no status after it", function()
    Login(); W.trainer = { { name = "Backstab", rank = "available", cost = 27 }, { name = "Rupture", rank = "Rank 2", cost = 10 } }
    local real = GetTrainerServiceCost; GetTrainerServiceCost = function(i) return W.trainer[i].cost end
    Fire("TRAINER_SHOW"); BuyTrainerService(1); SetMoney(-27); Advance(3); BuyTrainerService(2); SetMoney(-10); Advance(3); Fire("TRAINER_CLOSED")
    GetTrainerServiceCost = real
    local t = db.session.det.Training
    check("plain", t["Backstab"] ~= nil, true); check("a real rank stays", t["Rupture  |cff999999Rank 2|r"] ~= nil, true)
end)
