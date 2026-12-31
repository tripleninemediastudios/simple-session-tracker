-- zone visits: each trip to a zone saved on its own
local test = T.test

test("visits: starts at the first kill, adds up with the session, saved 5 minutes after leaving", function()
    Login(); Zone("Westfall"); Advance(30)
    check("waiting", db.zoneOpen.Westfall.waiting, true); check("no time yet", db.zoneOpen.Westfall.elapsed, 0)
    Slash("/sst reset"); Advance(1)
    Kill("Young Wolf", 100); Advance(120); Fire("PLAYER_DEAD"); Reload(); Kill("Young Wolf", 50); Advance(30)
    local v = db.zoneOpen.Westfall
    check("xp", v.xp, db.session.xp); check("kills", v.kills, 2); check("death", v.deaths, 1); near("time", v.elapsed, db.session.elapsed, 3)
    check("its zone XP", v.zones.Westfall.xp, 150)
    Zone("Duskwood"); Advance(100); Zone("Westfall"); Kill("Young Wolf", 10); Advance(5)
    check("a short hop carries on", db.zoneOpen.Westfall.xp, 160); check("nothing for the hop", #db.visits, 0)
    local el = db.zoneOpen.Westfall.elapsed
    Slash("/sst reset"); Advance(2); check("a reset leaves it", db.zoneOpen.Westfall.xp, 160)
    Zone("Dungeon", "party"); Kill("Young Wolf", 70); Advance(5); check("dungeon XP isn't in it", db.zoneOpen.Westfall.xp, 160)
    Advance(310)
    check("saved", #db.visits, 1); check("name", db.visits[1].name, "Westfall"); near("time", db.visits[1].elapsed, el, 4)
    near("ended when you left", time() - db.visits[1].ended, 317, 6)
end)

test("visits: flights pass over, logging out ends it", function()
    Login(); Zone("Westfall"); Kill("Young Wolf", 100); Advance(90)
    local real, fly = UnitOnTaxi, true
    UnitOnTaxi = function() return fly end
    Advance(2); W.zone = "Duskwood"; Advance(60)
    check("nothing over Duskwood", db.zoneOpen.Duskwood, nil); check("in no zone", db.zoneNow, nil)
    fly = false; W.zone = "Westfall"; Advance(5); check("back", db.zoneOpen.Westfall.xp, 100)
    UnitOnTaxi = real
    Relog(60); Advance(2); check("a quick relog carries on", #db.visits, 0)
    Relog(3600); Advance(2); check("a long one ends it", #db.visits, 1); check("a new one waits", db.zoneOpen.Westfall.waiting, true)
end)

test("visits: a zone name that stays hidden doesn't end the visit", function()
    Login(); Zone("Westfall"); Kill("Young Wolf", 100); Advance(90)
    local real = spend.ZoneName
    spend.ZoneName = function() return "Unknown" end
    Advance(400); Kill("Young Wolf", 50)
    spend.ZoneName = real; Advance(3)
    check("not split", #db.visits, 0)
    check("all of it", db.zoneOpen.Westfall.xp, 150)
end)

test("visits: several ended by one long logout are saved newest first", function()
    Login()
    local names = { "Westfall", "Duskwood", "Wetlands", "Badlands", "Darkshore" }
    for _, z in ipairs(names) do Zone(z); Kill("Young Wolf", 10); Advance(62) end
    Relog(3600); Advance(2)
    check("all saved", #db.visits, 5)
    for i, v in ipairs(db.visits) do check("place " .. i, v.name, names[6 - i]) end
end)

test("visits: the window goes back to the zone, also after a reload in a dungeon", function()
    Login(); Zone("Westfall"); Kill("Young Wolf", 10); Advance(5)
    db.view = "zone"; Advance(1)
    Zone("Deadmines", { kind = "party", id = 36 }); Advance(3); check("the run meanwhile", db.view, "run")
    Reload(); Advance(2)
    Zone("Westfall"); Advance(3); check("back", db.view, "zone")
end)
