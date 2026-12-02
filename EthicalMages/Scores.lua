-- Ethical Mages: trade high scores (1.3). Every finished trade with a mage counts: they gave you water, or you
-- paid them (a portal, a tip). Each guildie counts their own trades, and the guild total for a mage is the sum.
-- The top three mages by guild total get a gold, silver or copper coin next to their name.
--
-- Gold spent: each guildie's total paid to mages on Ethical at the time of the trade (water, portals, tips),
-- and how many of those paid trades, for the Scores tab's Top spenders.
--
-- Stored per guild: EM.Store().trades[mage id] = { n = "First Last", by = { ["Guildie Name"] = count } }
--                   EM.Store().spent["Guildie Name"] = { cp = copper, t = paid trades }
-- Your own last trades (this PC only): EM.db.myTrades = { { at, n = mage, cp, w = waters }, ... }
-- Every number only ever goes up, so merging is "keep the higher number" and order never matters.
--
-- Messages (Sync.lua passes them here; older versions ignore both kinds):
--   T <tab> 1 <tab> mage <tab> count <tab> cp <tab> t   one guildie's new count with one mage, and their
--                                                        spending totals, to GUILD
--   U <tab> 1 \n mage <tab> guildie <tab> count ...      many counts: with a sync answer (WHISPER), or what
--       ... $ <tab> guildie <tab> cp <tab> t            the asker had that the answer lacked (GUILD)
local ADDON, EM = ...

EM.MAX_TRADES = 100000      -- a count above this is junk
EM.MAX_SPENT = 1000000000   -- copper (100,000 gold): above this is junk
EM.MY_TRADES = 200          -- your own trades kept for the history line
EM.MEDAL_MIN = 3            -- trades a mage needs before they can get a coin
EM.MEDAL = {
    "Interface\\MoneyFrame\\UI-GoldIcon",
    "Interface\\MoneyFrame\\UI-SilverIcon",
    "Interface\\MoneyFrame\\UI-CopperIcon",
}
EM.MEDAL_NAME = { "Gold", "Silver", "Copper" }

local function Trades()
    local s = EM.Store()
    if type(s.trades) ~= "table" then s.trades = {} end
    return s.trades
end

local function Spent()
    local s = EM.Store()
    if type(s.spent) ~= "table" then s.spent = {} end
    return s.spent
end

--- Merge one guildie's spending totals. Returns true when either number went up.
function EM.MergeSpent(guildie, cp, t)
    local g = EM.PlayerKey(guildie)
    cp, t = tonumber(cp), tonumber(t)
    if not g or not cp or not t then return false end
    cp, t = math.floor(cp), math.floor(t)
    if cp < 0 or cp > EM.MAX_SPENT or t < 0 or t > EM.MAX_TRADES then return false end
    local rec = Spent()[g] or { cp = 0, t = 0 }
    local up = cp > rec.cp or t > rec.t
    if up then
        rec.cp, rec.t, rec.r = math.max(rec.cp, cp), math.max(rec.t, t), EM.Now()
        Spent()[g] = rec
    end
    return up
end

--- A guildie's spending: copper, paid trades.
function EM.SpentBy(guildie)
    local rec = Spent()[EM.PlayerKey(guildie) or ""]
    if not rec then return 0, 0 end
    return rec.cp, rec.t
end

local ranks          -- [mage id] = 1..3, built on demand, dropped on every change
local function Dirty() ranks = nil end

--- Merge one count. Returns true when it raised what we had.
function EM.MergeTrades(mage, guildie, count)
    local n, g = EM.PlayerKey(mage), EM.PlayerKey(guildie)
    count = tonumber(count)
    if not n or not g or not count then return false end
    count = math.floor(count)
    if count < 1 or count > EM.MAX_TRADES then return false end
    local t = Trades()
    local id = EM.Id(n)
    local rec = t[id]
    if not rec then rec = { n = n, by = {} }; t[id] = rec end
    if (rec.by[g] or 0) >= count then return false end
    rec.by[g] = count
    if type(rec.at) ~= "table" then rec.at = {} end
    rec.at[g] = EM.Now()   -- when this row last went up here (never sent)
    Dirty()
    return true
end

--- A mage's guild total, and our own part of it.
function EM.TradeCount(name)
    local id = EM.Id(EM.PlayerKey(name))
    local rec = id and Trades()[id]
    if not rec then return 0, 0 end
    local total = 0
    for _, c in pairs(rec.by) do total = total + c end
    return total, rec.by[EM.Me() or ""] or 0
end

--- 1, 2 or 3 for the guild's top three mages (at least EM.MEDAL_MIN trades, not on Avoid), else nil.
function EM.TradeRank(name)
    if not ranks then
        local list = {}
        for id, rec in pairs(Trades()) do
            local e = EM.Get(rec.n)
            local total = EM.TradeCount(rec.n)
            if total >= EM.MEDAL_MIN and not (e and e.l == "B") then list[#list + 1] = { id = id, n = rec.n, c = total } end
        end
        table.sort(list, function(a, b) if a.c ~= b.c then return a.c > b.c end return a.n < b.n end)
        ranks = {}
        for i = 1, math.min(3, #list) do ranks[list[i].id] = i end
    end
    local id = EM.Id(EM.PlayerKey(name))
    return id and ranks[id] or nil
end

--- The coin for a top-three mage as inline text (" |T..|t"), or "".
function EM.MedalText(name, size)
    local r = EM.TradeRank(name)
    return r and (" " .. EM.IconText(EM.MEDAL[r], size or 12)) or ""
end

--- "37 trades with the guild (Gold, #1)" for tooltips, or nil when there are none.
function EM.TradeLine(name)
    local total, mine = EM.TradeCount(name)
    if total == 0 then return nil end
    local s = total .. (total == 1 and " trade" or " trades") .. " with the guild"
    if mine > 0 and mine < total then s = s .. " (" .. mine .. " yours)" end
    local r = EM.TradeRank(name)
    if r then s = EM.IconText(EM.MEDAL[r], 14) .. " " .. s .. ": " .. EM.MEDAL_NAME[r] .. ", #" .. r .. " in the guild" end
    return s
end

--- A finished trade with a mage (Trade.lua). copper: what you paid; waters: what they gave. Counts it,
--- adds the gold to your spending when they're on Ethical, keeps it in your history and tells the guild.
function EM.CountTrade(mage, copper, waters)
    local me, n = EM.Me(), EM.PlayerKey(mage)
    if not me or not n then return end
    copper = math.max(0, math.floor(tonumber(copper) or 0))
    local _, mine = EM.TradeCount(n)
    EM.MergeTrades(n, me, mine + 1)
    local cp, t = EM.SpentBy(me)
    local e = EM.Get(n)
    if copper > 0 and e and e.l == "W" then
        cp, t = cp + copper, t + 1
        EM.MergeSpent(me, cp, t)
    end
    if type(EM.db.myTrades) ~= "table" then EM.db.myTrades = {} end
    local h = EM.db.myTrades
    h[#h + 1] = { at = EM.Now(), n = n, cp = copper, w = tonumber(waters) or 0, l = e and e.l or nil }
    while #h > EM.MY_TRADES do table.remove(h, 1) end
    if EM.SendTrades then EM.SendTrades(("T\t1\t%s\t%d\t%d\t%d"):format(n, mine + 1, cp, t), "GUILD") end
    EM.Changed()
end

-- A row this PC raised at or after since (since 0: every row).
local function RowSince(rec, g, since)
    return since == 0 or ((type(rec.at) == "table" and rec.at[g]) or 0) >= since
end

--- The counts we hold, as U lines ("mage \t guildie \t count", "$ \t guildie \t cp \t t"): every one, or
--- (since > 0) only those that went up here at or after since, like the lists' short answers.
function EM.TradeLines(since)
    since = since or 0
    local out = {}
    for _, rec in pairs(Trades()) do
        for g, c in pairs(rec.by) do
            if RowSince(rec, g, since) then out[#out + 1] = rec.n .. "\t" .. g .. "\t" .. c end
        end
    end
    for g, r in pairs(Spent()) do
        if since == 0 or (r.r or 0) >= since then out[#out + 1] = "$\t" .. g .. "\t" .. r.cp .. "\t" .. r.t end
    end
    return out
end

--- A U body (after "U\t1"): merge every line. Returns the counts it held, as [mage id .. "\t" .. guildie] = n.
function EM.OnTradeBulk(body)
    local got, changed = {}, false
    for line in body:gmatch("[^\n]+") do
        local m, g, c, t = strsplit("\t", line)
        local n, gk = EM.PlayerKey(m), EM.PlayerKey(g)
        if m == "$" and gk and tonumber(c) and tonumber(t) then
            got["$\t" .. gk] = { tonumber(c), tonumber(t) }
            if EM.MergeSpent(gk, c, t) then changed = true end
        elseif n and gk and tonumber(c) then
            got[EM.Id(n) .. "\t" .. gk] = tonumber(c)
            if EM.MergeTrades(n, gk, c) then changed = true end
        end
    end
    if changed then EM.Changed() end
    return got
end

--- After a sync answer's U: the counts we hold that it lacked or had lower, as U lines. After a short
--- answer (since > 0) only rows that went up here since then can be missing on their side.
function EM.TradesMissing(got, since)
    since = since or 0
    local out = {}
    for id, rec in pairs(Trades()) do
        for g, c in pairs(rec.by) do
            if RowSince(rec, g, since) and (got[id .. "\t" .. g] or 0) < c then
                out[#out + 1] = rec.n .. "\t" .. g .. "\t" .. c
            end
        end
    end
    for g, r in pairs(Spent()) do
        local theirs = got["$\t" .. g]
        if (since == 0 or (r.r or 0) >= since) and (not theirs or theirs[1] < r.cp or theirs[2] < r.t) then
            out[#out + 1] = "$\t" .. g .. "\t" .. r.cp .. "\t" .. r.t
        end
    end
    return out
end

--- The Scores tab, left: mages by guild trades, most first (Avoid mages left out). { { n, c, rank } ... }
function EM.TopMages(max)
    local list = {}
    for _, rec in pairs(Trades()) do
        local e = EM.Get(rec.n)
        local c = EM.TradeCount(rec.n)
        if c > 0 and not (e and e.l == "B") then list[#list + 1] = { n = rec.n, c = c } end
    end
    table.sort(list, function(a, b) if a.c ~= b.c then return a.c > b.c end return a.n < b.n end)
    local out = {}
    for i = 1, math.min(max or #list, #list) do
        out[i] = list[i]
        out[i].rank = EM.TradeRank(list[i].n)
    end
    return out
end

--- The Scores tab, right: guildies by gold spent on Ethical mages, most first. { { n, cp, t } ... }
function EM.TopSpenders(max)
    local list = {}
    for g, r in pairs(Spent()) do
        if r.cp > 0 then list[#list + 1] = { n = g, cp = r.cp, t = r.t } end
    end
    table.sort(list, function(a, b) if a.cp ~= b.cp then return a.cp > b.cp end return a.n < b.n end)
    local out = {}
    for i = 1, math.min(max or #list, #list) do out[i] = list[i] end
    return out
end

--- Your own history over the last days: copper paid to Ethical mages, paid trades, all trades.
function EM.MyHistory(days)
    local cut = EM.Now() - (days or 7) * 86400
    local cp, paid, all = 0, 0, 0
    for _, h in ipairs(type(EM.db.myTrades) == "table" and EM.db.myTrades or {}) do
        if (h.at or 0) >= cut then
            all = all + 1
            if (h.cp or 0) > 0 and h.l == "W" then cp, paid = cp + h.cp, paid + 1 end
        end
    end
    return cp, paid, all
end

EM.OnChange(Dirty)   -- a list change can move a mage onto Avoid, which drops their coin
