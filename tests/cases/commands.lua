-- every slash command, by both names
local test = T.test
local TESTED = {}
local function command(names, fn)
    for name in names:gmatch("%S+") do
        TESTED[name] = true
        test("/sst " .. name, function() Login(); ClearChat(); fn(name) end)
    end
end
local function Shown(win) return _G[win] ~= nil and _G[win]:IsShown() end

test("/sst and /simplesessiontracker open and close settings", function()
    Login()
    Slash("/sst"); check("open", Shown("SimpleSessionTrackerOptions"), true)
    Slash("/simplesessiontracker"); check("closed", Shown("SimpleSessionTrackerOptions"), false)
end)
command("options config settings", function(name) Slash("/sst " .. name:upper()); check("open", Shown("SimpleSessionTrackerOptions"), true) end)
command("help", function()
    Slash("/sst help"); check("list", Said("/sst (settings) | help"), true); check("channels", Said("say/party/raid/guild"), true)
end)
command("reset", function() Advance(60); Slash("/sst reset"); check("said", Said("session reset"), true); check("kept", #db.sessions, 1) end)
command("defaults", function()
    db.rows.net, db.scale, db.showCopper = false, 2, true; db.goals.gold = 7
    Slash("/sst defaults")
    check("row", db.rows.net, true); check("scale", db.scale, 1); check("copper", db.showCopper, false); check("goals stay", db.goals.gold, 7)
end)
command("pause", function() Slash("/sst pause"); check("on", db.session.paused, true); Slash("/sst pause"); check("off", db.session.paused, false) end)
command("lock", function()
    Slash("/sst lock"); check("on", db.locked, true); check("said", Said("locked."), true)
    Slash("/sst lock"); check("off", db.locked, false); check("said", Said("unlocked"), true)
end)
command("hide show", function()
    Slash("/sst hide"); check("hidden", Shown("SimpleSessionTrackerFrame"), false); check("saved", db.hidden, true)
    local t = db.session.elapsed; Advance(10); near("still counts", db.session.elapsed, t + 10, 0.01)
    Slash("/sst show"); check("shown", Shown("SimpleSessionTrackerFrame"), true); check("saved", db.hidden, false)
end)
command("week weekly", function(name)
    db.days["2026-12-08"] = { elapsed = 3600, xp = 5000, coin = 100, loot = 50, inc = { x = 100 }, exp = {}, kills = 9, quests = 2, day = "2026-12-08" }
    Slash("/sst " .. name)
    check("last week", Said("Last week (Dec 07 - Dec 13): 1h 00m played, 5,000 XP"), true)
    check("best day", Said("Best day: Tuesday"), true); check("this week", Said("This week so far (Dec 14 - Dec 20)"), true)
end)
command("endrun", function()
    Slash("/sst endrun"); check("none", Said("no dungeon run is open"), true)
    Zone("The Stockade", { kind = "party", id = 34 }); Kill("Test Inmate", 5); Advance(60)
    Slash("/sst endrun"); check("saved", #db.history, 1); check("inside: a new one waits", db.run and db.run.waiting, true)
end)
command("runs history", function(name)
    Slash("/sst hide"); Slash("/sst " .. name); check("list", Shown("SimpleSessionTrackerRuns"), true); check("window", Shown("SimpleSessionTrackerFrame"), true)
    Slash("/sst " .. name); check("closed", Shown("SimpleSessionTrackerRuns"), false)
end)
command("sources", function()
    Slash("/sst sources"); check("open", Shown("SimpleSessionTrackerSources"), true); check("saved", db.sources.show, true)
    Slash("/sst sources"); check("closed", Shown("SimpleSessionTrackerSources"), false); check("saved", db.sources.show, false)
end)
command("days daily graph", function(name)
    Slash("/sst " .. name); check("open", Shown("SimpleSessionTrackerDaily"), true); check("saved", db.graph.show, true)
    Slash("/sst " .. name); check("closed", Shown("SimpleSessionTrackerDaily"), false); check("saved", db.graph.show, false)
end)
command("goal", function()
    local g = db.goals
    Slash("/sst goal gold 10"); check("gold", g.gold, 10); check("said", Said("10g/hr"), true)
    Slash("/sst goal xp 60k"); check("xp", g.xp, 60000); check("not by pace", g.xpAuto, false)
    Slash("/sst goal xp auto"); check("auto", g.xpAuto, true)
    Slash("/sst goal xp 120%"); check("pace", g.xpPace, 1.2)
    Slash("/sst goal xp 102%"); check("snaps to 100%", g.xpPace, 1)
    Slash("/sst goal xp 999%"); check("at most 200%", g.xpPace, 2)
    for _, bad in ipairs({ "", "gold", "gold lots", "gold nan", "gold inf", "xp 1e300", "fish 3" }) do
        ClearChat(); Slash("/sst goal " .. bad)
        check("gold after '" .. bad .. "'", g.gold, 10); check("pace after '" .. bad .. "'", g.xpPace, 2); check("usage after '" .. bad .. "'", Said("/sst goal gold 10"), true)
    end
    Slash("/sst goal xp 10%"); check("under 35% is off", g.xpAuto, false); check("off", g.xp, 0)
    Slash("/sst goal xp 500"); Slash("/sst goal off"); check("gold off", g.gold, 0); check("xp off", g.xp, 0)
end)
command("bug", function()
    Slash("/sst bug"); local win = SimpleSessionTrackerReportBug
    check("open", Shown("SimpleSessionTrackerReportBug"), true)
    check("link", win.url:GetText():find("^https://github%.com/") ~= nil, true); check("details", win.info:GetText():find("no saved errors") ~= nil, true)
end)
command("report", function()
    Kill("Young Wolf", 50)
    Slash("/sst report"); check("alone: only to you", #W.chat, 0); check("shown", Said("50 XP"), true)
    W.guild = true
    for word, chan in pairs({ say = "SAY", party = "PARTY", raid = "RAID", guild = "GUILD", yell = "YELL" }) do
        ClearChat(); Slash("/sst report " .. word); check(word, W.chat[1] and W.chat[1].chan, chan); check(word .. " once", #W.chat, 1)
        check(word .. ": no color codes", W.chat[1].msg:find("|", 1, true), nil)
    end
    W.guild = false; ClearChat(); Slash("/sst report guild"); check("no guild", #W.chat, 0)
    W.group = "party"; ClearChat(); Slash("/sst report"); check("in a party", W.chat[1].chan, "PARTY")
    W.group = "raid"; ClearChat(); Slash("/sst report"); check("in a raid", W.chat[1].chan, "RAID")
end)
command("minimap", function()
    Slash("/sst minimap"); check("off", Shown("SimpleSessionTrackerMinimapButton"), false); check("saved", db.minimap.show, false)
    Slash("/sst minimap"); check("on", Shown("SimpleSessionTrackerMinimapButton"), true)
end)
command("scale", function()
    Slash("/sst scale 1.5"); check("set", db.scale, 1.5); check("window", SimpleSessionTrackerFrame:GetScale(), 1.5)
    Slash("/sst scale 9"); check("at most", db.scale, 2); Slash("/sst scale 0.1"); check("at least", db.scale, 0.5)
    ClearChat(); Slash("/sst scale big"); check("not a number", db.scale, 0.5); check("help", Said("help | reset"), true)
end)
test("a word that isn't a command shows the list", function() Login(); Slash("/sst fish"); check("list", Said("/sst (settings) | help"), true) end)

-- a command added to the addon later should get a test here: this one says which don't have one
test("commands without a test of their own at least run", function()
    Login()
    for _, file in ipairs(HOST.files) do
        for name in file.src:gmatch('cmd == "(%l+)"') do
            if not TESTED[name] then Slash("/sst " .. name); Advance(1); Slash("/sst " .. name); Advance(1) end
        end
    end
    check("window", SimpleSessionTrackerFrame ~= nil, true)
end)

test("copy travel times: flights and boats on one line, no names; says so when there are none", function()
    Login(); Slash("/sst"); local b = SimpleSessionTrackerOptions and SimpleSessionTrackerOptions.times
    check("button", b ~= nil, true)
    W.Script(b, "OnClick"); check("none yet", Said("no travel times to copy yet"), true); check("no window", Shown("SimpleSessionTrackerTimes"), false)
    acct.flights2 = { ["A Town > C Town via B Town"] = 201, ["A Town > C Town via D Town"] = 309, ["A Town > B Town"] = 99.6, bad = "x" }
    acct.ships = { ["ratchet-bootybay"] = { err = -2.25, period = 350 }, broken = 5 }
    W.Script(b, "OnClick"); local win = SimpleSessionTrackerTimes
    check("open", Shown("SimpleSessionTrackerTimes"), true)
    local t = win.box:GetText()
    check("text", t, "SST flights (seconds): A Town > B Town = 100; A Town > C Town via B Town = 201; A Town > C Town via D Town = 309. Boats (seconds off): ratchet-bootybay = " .. string.format("%+.1f", -2.25) .. ".")
    check("no name", t:find("Ann", 1, true), nil); check("focus", win.box:HasFocus(), true)
    W.combat = true; Fire("PLAYER_REGEN_DISABLED"); check("a fight takes the keyboard back", win.box:HasFocus(), false)
end)
