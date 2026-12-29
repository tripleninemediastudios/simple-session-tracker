-- dates: the clocks change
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
