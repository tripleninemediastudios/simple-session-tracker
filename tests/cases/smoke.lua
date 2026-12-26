-- the addon loads, draws and survives a few minutes, on its own and with every row, window and setting on
local test = T.test

test("loads on a new character", function()
    Login()
    check("window", SimpleSessionTrackerFrame:IsShown(), true)
    check("greeting", Said("loaded."), true)
    Advance(130)
    near("the clock runs", db.session.elapsed, 131, 1)
    check("time row", RowText("time") ~= "", true)
end)

test("every row, open and hovered, with nothing in it and with something in it", function()
    W.items["Linen Cloth"] = { id = 2589, sell = 13 }
    W.quests[7] = "A Test Quest"
    Login()
    for k in pairs(db.rows) do db.rows[k] = true end
    local function Look()
        for k in pairs(db.rows) do
            local r = Row(k)
            if check("row " .. k, r ~= nil, true) then
                W.Script(r, "OnEnter"); W.Script(r, "OnLeave")
                db.expanded = nil
                W.Script(r, "OnMouseUp", "LeftButton")
                Advance(1)
            end
        end
    end
    Look()
    Kill("Young Wolf", 50); LootItem("Linen Cloth", 3)
    Fire("CHAT_MSG_MONEY", "You loot 5 Silver"); SetMoney(500)
    Fire("QUEST_TURNED_IN", 7, 100, 200); SetMoney(200)
    Fire("CHAT_MSG_SKILL", "Your skill in Swords has increased to 12.")
    Fire("CHAT_MSG_COMBAT_FACTION_CHANGE", "Your reputation with Stormwind has increased by 25.")
    Advance(90)
    Look()
end)

test("every window, for five minutes", function()
    Login()
    Slash("/sst sources"); Slash("/sst days"); Slash("/sst runs"); Slash("/sst"); Slash("/sst bug")
    Kill("Young Wolf", 50)
    Advance(300)
    for _, m in ipairs({ "xp", "gold", "net", "time", "kills" }) do db.graph.metric = m; Advance(6) end
    db.graph.view = "session"; Advance(6)
end)
