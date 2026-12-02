-- Ethical Mages: the marketplace. Mages who advertise water or portals in Trade, General, Services or Yell
-- show on the Selling Water and Selling Portals tabs for 5 minutes after their last advert. Say is not read
-- (too much of it, and little selling).
--   Ethical mages      shown first, with a warning when the advert asks more than the guild's limit
--   unlisted mages     shown below them (only when the game says the sender is a mage), with an Add button
--   Avoid mages        never shown
-- Read from our own event frame like Watch.lua: never through a chat filter (see the taint note there).
local ADDON, EM = ...
local Secret = EM.Secret

EM.AD_FOR = 5 * 60       -- seconds an advert stays on the tabs after the mage's last advert
local MAX_AD = 255

-- ---------------------------------------------------------------------------
-- Reading an advert
-- ---------------------------------------------------------------------------
-- Words that name what is for sale. %f[%a] keeps "port" from matching "report" or "support".
local WATER_WORDS = { "%f[%a]water%f[%A]", "%f[%a]waters%f[%A]", "%f[%a]food%f[%A]", "%f[%a]drinks?%f[%A]",
    "%f[%w]h2o%f[%W]", "%f[%w]h20%f[%W]", "%f[%a]refreshments?%f[%A]" }   -- "h20" with a zero is common (1.3)
local PORTAL_WORDS = { "%f[%a]portals?%f[%A]", "%f[%a]ports?%f[%A]", "%f[%a]porting%f[%A]" }
-- An advert also needs a reason to think it is one: a price, or a word that sellers use. ("need", "open"
-- and "available" were dropped in 1.2: too common in ordinary chat.)
local SELL_WORDS = { "%f[%a]wts%f[%A]", "%f[%a]sell", "%f[%a]pst%f[%A]", "%f[%a]whisper", "/w%f[%A]",
    "%f[%a]msg%f[%A]", "%f[%a]inv%f[%A]", "%f[%a]invite", "%f[%a]cheap",
    "%f[%a]stacks?%f[%A]", "%f[%a]offering", "%f[%a]any city", "%f[%a]all cities" }
-- General is chattier: there an advert needs a price or one of these.
local STRONG_WORDS = { "%f[%a]wts%f[%A]", "%f[%a]sell", "%f[%a]pst%f[%A]" }
-- Someone buying, not selling.
local BUY_WORDS = { "%f[%a]wtb%f[%A]", "%f[%a]buying%f[%A]", "%f[%a]lf mage", "%f[%a]lf water", "%f[%a]lf port",
    "%f[%a]looking for a mage", "%f[%a]anyone selling" }
-- Crafting adverts (enchanters above all) mention reagents and tips but aren't selling conjured water.
-- A message with any of these is skipped (1.2).
local CRAFT_WORDS = { "%f[%a]enchant", "%f[%a]ench%f[%A]", "chanter", "%f[%a]lfw%f[%A]",
    "%f[%a]elixirs?%f[%A]", "%f[%a]potions?%f[%A]", "%f[%a]flasks?%f[%A]", "%f[%a]recipe", "%f[%a]formula",
    "%f[%a]patterns?%f[%A]" }
-- "mats" skips an advert only when it names no portals: portal sellers say "40s to cover mats" (1.3).
local MATS_WORDS = { "%f[%a]mats%f[%A]" }
-- Things named "water" that aren't conjured water: blanked out before reading.
local NOT_CONJURED = { "essence of water", "elemental water", "globe of water", "water breathing", "water walking",
    "underwater", "breath of water", "water elementals?", "holy water" }

local UNIT_COPPER = { g = 10000, gold = 10000, s = 100, silver = 100, c = 1, copper = 1 }

-- A quick look before the real read (1.2.2): most chat lines name neither water nor portals, and one plain
-- find per hint skips them before any pattern work. Every WATER_WORDS / PORTAL_WORDS match contains a hint.
local HINTS = { "wat", "port", "food", "drink", "h2o", "h20", "refresh" }
function EM.MaybeAdvert(lower)
    for _, h in ipairs(HINTS) do
        if lower:find(h, 1, true) then return true end
    end
    return false
end

local function AnyOf(s, list)
    for _, p in ipairs(list) do if s:find(p) then return true end end
    return false
end

-- Where each word of a list starts in the text.
local function Marks(s, list, kind, out)
    for _, p in ipairs(list) do
        for pos in s:gmatch("()" .. p) do out[#out + 1] = { pos = pos, kind = kind } end
    end
end

-- Prices in the text, in order: { pos, stop, cp } where cp is copper, 0 for free, or "tips".
-- "1g 50s" is one price.
local function Prices(s)
    local raw = {}
    for a, num, unit, b in s:gmatch("()(%d+%.?%d*)%s*(%a+)()") do
        local mult = UNIT_COPPER[unit]
        if mult then raw[#raw + 1] = { pos = a, stop = b, cp = math.floor(tonumber(num) * mult + 0.5) } end
    end
    for a, b in s:gmatch("()%f[%a]free%f[%A]()") do raw[#raw + 1] = { pos = a, stop = b, cp = 0 } end
    for a, b in s:gmatch("()%f[%a]tips?%f[%A]()") do raw[#raw + 1] = { pos = a, stop = b, cp = "tips" } end
    table.sort(raw, function(x, y) return x.pos < y.pos end)
    local out = {}
    for _, p in ipairs(raw) do
        local last = out[#out]
        if last and type(last.cp) == "number" and last.cp > 0 and type(p.cp) == "number" and p.cp > 0
            and s:sub(last.stop, p.pos - 1):match("^%s*$") then
            last.cp, last.stop = last.cp + p.cp, p.stop
        else
            out[#out + 1] = { pos = p.pos, stop = p.stop, cp = p.cp }
        end
    end
    return out
end

-- Only top-level water (level 55, Conjured Crystal Water) is worth listing (1.2). The highest water level an
-- advert names, or nil when it names none: "45 water", "level 35 water", "lvl 55 drinks", "rank 6 water"
-- (Conjure Water rank 7 = level 55).
local LOW_LEVELS = { [1] = true, [5] = true, [15] = true, [25] = true, [35] = true, [45] = true, [55] = true }
local RANK_LEVEL = { 1, 5, 15, 25, 35, 45, 55 }    -- Conjure Water rank 1 = level 1 water ... rank 6 = 45, rank 7 = 55
local function WaterLevel(s)
    local best
    local function Take(n) if n and (not best or n > best) then best = n end end
    -- levels right before the word, alone or as a list: "45 water", "55 and 45 water", "55/45 drinks"
    local joined = s:gsub("%f[%a]and%f[%A]", "&"):gsub("%f[%a]or%f[%A]", "&")
    for _, word in ipairs({ "waters?", "drinks?" }) do
        for run in joined:gmatch("([%d%s/&,]+)" .. word .. "%f[%A]") do
            for num in run:gmatch("%d+") do
                local n = tonumber(num); if LOW_LEVELS[n] then Take(n) end
            end
        end
    end
    -- "level 45 water", "lvl 50 h20", "lv 35 food": any number, so "lvl 50" (a level 50 mage's water) counts
    -- as below 55 too (1.3: h2o, h20, food, drinks)
    for _, pre in ipairs({ "level", "lvl", "lv" }) do
        for _, word in ipairs({ "waters?", "h2o", "h20", "food", "drinks?" }) do
            for num in s:gmatch("%f[%a]" .. pre .. "%s*(%d+)%s*%a*%s*" .. word .. "%f[%W]") do Take(tonumber(num)) end
        end
    end
    for num in s:gmatch("%f[%a]rank%s*(%d+)%s*waters?%f[%A]") do
        Take(RANK_LEVEL[tonumber(num)] or nil)
    end
    return best
end

--- What an advert offers and asks: { water = bool, portal = bool, wcp = price or nil, pcp = price or nil,
--- wq = how many waters the price is for, or nil }, or nil when the text isn't an advert. A price goes to
--- the nearest offer word before it ("water 5s, ports 50s"), or after it when none comes before ("free
--- water"). An offer left without a price takes the only price in the text ("water and ports 20s each").
--- strict (General chat): needs a price or wts / sell / pst.
function EM.ReadAdvert(text, strict)
    if type(text) ~= "string" or text == "" then return nil end
    local s = text:lower()
    if not EM.MaybeAdvert(s) then return nil end
    if AnyOf(s, BUY_WORDS) or AnyOf(s, CRAFT_WORDS) then return nil end
    if AnyOf(s, MATS_WORDS) and not AnyOf(s, PORTAL_WORDS) then return nil end
    for _, p in ipairs(NOT_CONJURED) do
        s = s:gsub(p, function(m) return (" "):rep(#m) end)   -- same length, so positions still line up
    end
    local marks = {}
    Marks(s, WATER_WORDS, "water", marks)
    Marks(s, PORTAL_WORDS, "portal", marks)
    if #marks == 0 then return nil end
    table.sort(marks, function(a, b) return a.pos < b.pos end)
    local prices = Prices(s)
    -- "tips" alone doesn't make an advert (enchanters say it too); an amount or "free" does
    local priced = false
    for _, p in ipairs(prices) do if p.cp ~= "tips" then priced = true end end
    if not priced and not AnyOf(s, strict and STRONG_WORDS or SELL_WORDS) then return nil end

    local ad, got, waterAt = {}, {}, nil
    for _, m in ipairs(marks) do ad[m.kind] = true end
    for i, p in ipairs(prices) do
        local before, after
        for _, m in ipairs(marks) do
            if m.pos < p.pos then before = m elseif not after then after = m end
        end
        local m = before or after
        if m and got[m.kind] == nil then
            got[m.kind] = p.cp
            if m.kind == "water" then waterAt, ad.wmark = i, m.pos end
        end
    end
    -- The only price is shared with an offer left without one only when every offer word sits on the same
    -- side of it ("water and ports 20s each", "free water and ports"). "Portals 50s, also selling water"
    -- names no water price, so the water stays unpriced.
    if #prices == 1 then
        local p, before, after = prices[1], false, false
        for _, m in ipairs(marks) do
            if m.pos < p.pos then before = true else after = true end
        end
        if not (before and after) then
            for _, kind in ipairs({ "water", "portal" }) do
                if ad[kind] and got[kind] == nil then got[kind] = p.cp end
            end
        end
    end
    ad.wcp, ad.pcp = got.water, got.portal
    if ad.water then
        -- The amount of water is read only around the water price: from the start of its sentence or
        -- clause (never before the price ahead of it) to the next price or portal word after it, so
        -- "ports 40s each" or "x2" isn't counted.
        local from, to = 1, #s
        if waterAt then
            local p = prices[waterAt]
            local anchor = math.min(p.pos, ad.wmark)
            for b in s:sub(1, anchor - 1):gmatch("()[,;!|]") do from = b + 1 end
            for b in s:sub(1, anchor - 1):gmatch("()%.%f[%s%z]") do if b + 1 > from then from = b + 1 end end
            if prices[waterAt - 1] and prices[waterAt - 1].stop > from then from = prices[waterAt - 1].stop end
            if prices[waterAt + 1] then to = prices[waterAt + 1].pos - 1 end
            for _, m in ipairs(marks) do
                if m.kind == "portal" and m.pos > p.stop and m.pos - 1 < to then to = m.pos - 1 end
            end
        end
        ad.wq = EM.ParseWaterQty(s:sub(from, to))
    end
    ad.wmark = nil
    -- Water below level 55 isn't listed; the rest of the advert (portals) still counts.
    if ad.water then
        local lvl = WaterLevel(s)
        if lvl and lvl < 55 then ad.water, ad.wcp, ad.wq = nil, nil, nil end
    end
    if not ad.water and not ad.portal then return nil end
    return ad
end

-- Portal destinations: the name shown, then what mages type. "if" is left out for Ironforge (too common
-- a word).
local CITIES = {
    { "Orgrimmar", { "orgrimmar", "orgrimar", "orgri", "org", "og" } },
    { "Undercity", { "undercity", "uc" } },
    { "Thunder Bluff", { "thunder bluff", "thunderbluff", "tb" } },
    { "Stormwind", { "stormwind", "sw" } },
    { "Ironforge", { "ironforge" } },
    { "Darnassus", { "darnassus", "darn" } },
}
local ALL_CITIES = { "%f[%a]all cities%f[%A]", "%f[%a]any city%f[%A]", "%f[%a]every city%f[%A]",
    "%f[%a]all capitals%f[%A]" }

--- Where a portal advert says it goes, in the order written: { "Undercity", "Thunder Bluff" }, or
--- { "All cities" }. A city right after "from", "in" or "at" is where the mage is, not a destination.
function EM.PortalDestinations(text)
    if type(text) ~= "string" then return {} end
    local s = text:lower()
    for _, p in ipairs(ALL_CITIES) do
        if s:find(p) then return { "All cities" } end
    end
    local found = {}
    for _, city in ipairs(CITIES) do
        local first
        for _, alias in ipairs(city[2]) do
            for pos in s:gmatch("()%f[%a]" .. alias .. "%f[%A]") do
                local before = s:sub(1, pos - 1)
                if not (before:find("%f[%a]from%s*$") or before:find("%f[%a]in%s*$") or before:find("%f[%a]at%s*$")) then
                    if not first or pos < first then first = pos end
                end
            end
        end
        if first then found[#found + 1] = { pos = first, name = city[1] } end
    end
    table.sort(found, function(a, b) return a.pos < b.pos end)
    local out = {}
    for i, f in ipairs(found) do out[i] = f.name end
    return out
end

--- A price from ReadAdvert as text ("Free", "Tips", coins), or "-" when the advert named none.
function EM.AdPriceText(cp)
    if cp == nil then return "-" end
    if cp == "tips" then return "Tips" end
    if cp == 0 then return "|cff1eff00Free|r" end
    local g, sv, c = math.floor(cp / 10000), math.floor(cp % 10000 / 100), cp % 100
    local parts = {}
    if g > 0 then parts[#parts + 1] = g .. "g" end
    if sv > 0 then parts[#parts + 1] = sv .. "s" end
    if c > 0 then parts[#parts + 1] = c .. "c" end
    return EM.PriceText(table.concat(parts, " "))
end

--- The same as typed into the form ("free", "1g 50s"), for Add; "" when there is no amount.
function EM.AdPriceInput(cp)
    if cp == nil then return "" end
    if cp == "tips" then return "tips" end
    return EM.PlainMoney(cp)
end

--- True when an asked price is over the guild's limit for that kind. q: waters the price is for (nil =
--- 6 stacks, as on the lists).
function EM.AdOverLimit(kind, cp, q)
    if type(cp) ~= "number" then return false end
    if kind == "water" then return EM.WaterOver(cp, q) end
    return cp > EM.PORTAL_MAX
end

-- ---------------------------------------------------------------------------
-- The going rate (1.3): every priced advert from a mage is kept as one number per mage per day (their last
-- price that day; water as copper per 6 stacks), for 7 days, in EM.db.rates[day][kind][mage id]. Avoid
-- mages count too: they're part of the market even though the tabs hide them.
-- ---------------------------------------------------------------------------
EM.RATE_DAYS = 7

local function Rates()
    if type(EM.db.rates) ~= "table" then EM.db.rates = {} end
    return EM.db.rates
end

local function Day(ago) return date("%Y-%m-%d", time() - (ago or 0) * 86400) end

--- Drop days older than EM.RATE_DAYS.
function EM.PruneRates()
    local keep = {}
    for i = 0, EM.RATE_DAYS - 1 do keep[Day(i)] = true end
    local r = Rates()
    for day in pairs(r) do if not keep[day] then r[day] = nil end end
end

--- Keep one advertised price. q: waters a water price is for (nil = 6 stacks).
function EM.RecordRate(kind, id, cp, q)
    if type(cp) ~= "number" or not id then return end
    local v = cp
    if kind == "water" then v = math.floor(cp * EM.WATER_PER / ((q and q > 0) and q or EM.WATER_PER) + 0.5) end
    local r, today = Rates(), Day()
    if not r[today] then r[today] = {}; EM.PruneRates() end
    r[today][kind] = r[today][kind] or {}
    r[today][kind][id] = v
end

local function Median(list)
    if #list == 0 then return nil end
    table.sort(list)
    local m = math.floor((#list + 1) / 2)
    if #list % 2 == 1 then return list[m] end
    return math.floor((list[m] + list[m + 1]) / 2 + 0.5)
end

--- The going rate for "water" or "portal": { today = median copper or nil, n = paid adverts today,
--- free = free adverts today, week = median over EM.RATE_DAYS days or nil, wn = paid samples in them }.
function EM.GoingRate(kind)
    local out, today, week = { n = 0, free = 0, wn = 0 }, {}, {}
    local r = Rates()
    for i = 0, EM.RATE_DAYS - 1 do
        local d = r[Day(i)] and r[Day(i)][kind]
        if d then
            for _, v in pairs(d) do
                if v > 0 then
                    week[#week + 1] = v
                    if i == 0 then today[#today + 1] = v end
                elseif i == 0 then
                    out.free = out.free + 1
                end
            end
        end
    end
    out.n, out.wn = #today, #week
    out.today, out.week = Median(today), Median(week)
    return out
end

-- Copper rounded to the silver (from 1s up), with coin icons.
local function Coins(cp)
    if cp >= 100 then cp = math.floor(cp / 100 + 0.5) * 100 end
    return EM.PriceText(EM.PlainMoney(cp))
end

--- One line for the top of a Selling tab.
function EM.GoingRateText(kind)
    local g = EM.GoingRate(kind)
    local unit = kind == "water" and " for 6 stacks" or " a portal"
    local what = kind == "water" and "water" or "portal"
    local s
    if g.today then
        s = "|cffffd100Going rate today:|r about " .. Coins(g.today) .. unit .. " (" .. g.n .. " mage" .. (g.n == 1 and "" or "s")
        if g.free > 0 then s = s .. ", " .. g.free .. " more free" end
        s = s .. ")."
    else
        s = "|cffffd100Going rate:|r no priced " .. what .. " adverts seen today yet" ..
            (g.free > 0 and (" (" .. g.free .. " free)") or "") .. "."
    end
    if g.week and g.wn > g.n then s = s .. " Last " .. EM.RATE_DAYS .. " days: about " .. Coins(g.week) .. unit .. "." end
    return s
end

--- An advert as a note for Avoid (1.3): where and when, then the advert itself, cut to fit a note.
--- 'Trade, Dec 01 14:32: "WTS water 3g a stack"'
function EM.AdvertNote(ad)
    if type(ad) ~= "table" or type(ad.msg) ~= "string" or ad.msg == "" then return nil end
    local head = (ad.chan or "Chat") .. ", " .. date("%b %d %H:%M", ad.at or time()) .. ': "'
    local room = EM.MAX_NOTE - #head - 1
    local msg = ad.msg
    if #msg > room then
        msg = msg:sub(1, room - 3):gsub("[\192-\255][\128-\191]*$", "") .. "..."   -- never cut a letter in half
    end
    return head .. msg .. '"'
end

-- ---------------------------------------------------------------------------
-- Adverts seen: EM.db.ads[id] = { n, who, water = { at, cp, msg, chan, zone }, portal = { ... } }
-- Kept in the saved file, so a /reload inside the 5 minutes keeps them. Stale ones are cleared on every new
-- advert and at login, so they never pile up while the window stays shut.
-- ---------------------------------------------------------------------------
local function Ads()
    if type(EM.db.ads) ~= "table" then EM.db.ads = {} end
    return EM.db.ads
end

--- Drop adverts not seen for EM.AD_FOR, and mages left with none.
function EM.PruneAdverts()
    local now, ads = time(), Ads()
    for id, rec in pairs(ads) do
        for _, k in ipairs({ "water", "portal" }) do
            if type(rec[k]) == "table" and now - (rec[k].at or 0) > EM.AD_FOR then rec[k] = nil end
        end
        if not rec.water and not rec.portal then ads[id] = nil end
    end
end

--- The Refresh button: drop stale adverts and adverts from mages now on Avoid. Returns how many mages
--- were dropped.
function EM.ClearAdverts()
    local ads, n = Ads(), 0
    for _ in pairs(ads) do n = n + 1 end
    EM.PruneAdverts()
    for id, rec in pairs(ads) do
        local e = EM.Get(rec.n)
        if e and e.l == "B" then ads[id] = nil end
    end
    for _ in pairs(ads) do n = n - 1 end
    EM.Changed()
    return n
end

--- Keep an advert. who: the sender as chat gave it; mage: the game said the sender is a mage.
--- Returns true when it was kept. The text is read first: most chat lines stop there, before any name work.
function EM.AddAdvert(who, text, chan, mage)
    local ad = EM.ReadAdvert(text, chan == "General")
    if not ad then return false end
    local key = EM.PlayerKey(who)
    if not key or key == EM.Me() then return false end
    local e = EM.Get(key)
    if e or mage then   -- the going rate: every mage's price, Avoid too
        local rid = EM.Id(e and e.n or key)
        if ad.water then EM.RecordRate("water", rid, ad.wcp, ad.wq) end
        if ad.portal then EM.RecordRate("portal", rid, ad.pcp) end
    end
    if e and e.l ~= "W" then return false end          -- Avoid: never shown
    if not e and not mage then return false end         -- unlisted: only when we know it's a mage
    EM.PruneAdverts()
    local id = EM.Id(e and e.n or key)
    local z = GetZoneText and GetZoneText()
    if Secret(z) or type(z) ~= "string" or z == "" then z = nil end
    local rec = Ads()[id] or {}
    rec.n, rec.who = e and e.n or key, key
    local msg = EM.Clean(text, MAX_AD)
    local now = time()
    if ad.water then rec.water = { at = now, cp = ad.wcp, q = ad.wq, msg = msg, chan = chan, zone = z } end
    if ad.portal then
        rec.portal = { at = now, cp = ad.pcp, msg = msg, chan = chan, zone = z, dest = EM.PortalDestinations(text) }
    end
    Ads()[id] = rec
    EM.Changed()
    return true
end

--- Who is selling one kind ("water" or "portal") right now: free adverts first (Ethical, then unlisted),
--- then Ethical mages, then a divider row, then unlisted mages; cheapest first within each. Each row:
--- { e, who, ad, listed, free } where e is the list entry or { n = name } for an unlisted mage.
function EM.MarketList(kind)
    EM.PruneAdverts()
    local ethical, unlisted = {}, {}
    for _, rec in pairs(Ads()) do
        if rec[kind] then
            local e = EM.Get(rec.n)
            local free = rec[kind].cp == 0
            if e and e.l == "W" then
                ethical[#ethical + 1] = { e = e, who = rec.who, ad = rec[kind], rec = rec, listed = true, free = free }
            elseif not e and EM.db.settings.showUnlisted ~= false then
                unlisted[#unlisted + 1] = { e = { n = rec.n }, who = rec.who, ad = rec[kind], rec = rec, listed = false, free = free }
            end
        end
    end
    -- Cheapest first in each section: free, then amounts (water compared per water, so "30s a stack" and
    -- "1g for 6 stacks" line up), then "tips", then adverts with no price. Ties: gold star, then newest.
    local function Cost(d)
        local cp = d.ad.cp
        if type(cp) == "number" then
            if kind == "water" then return 0, cp / (d.ad.q or EM.WATER_PER) end
            return 0, cp
        end
        if cp == "tips" then return 1, 0 end
        return 2, 0
    end
    local function Cheaper(a, b)
        local ra, va = Cost(a)
        local rb, vb = Cost(b)
        if ra ~= rb then return ra < rb end
        if va ~= vb then return va < vb end
        if (a.e.st and true or false) ~= (b.e.st and true or false) then return a.e.st and true or false end
        return a.ad.at > b.ad.at
    end
    table.sort(ethical, Cheaper)
    table.sort(unlisted, Cheaper)
    -- Free adverts go to the very top (Ethical ones first, then unlisted), above everyone who charges.
    local out = {}
    for _, d in ipairs(ethical) do if d.free then out[#out + 1] = d end end
    for _, d in ipairs(unlisted) do if d.free then out[#out + 1] = d end end
    for _, d in ipairs(ethical) do if not d.free then out[#out + 1] = d end end
    local divided = false
    for _, d in ipairs(unlisted) do
        if not d.free then
            if not divided then out[#out + 1] = { divider = true }; divided = true end
            out[#out + 1] = d
        end
    end
    return out, #ethical, #unlisted
end

--- Names offering free water right now (the free rows at the top of the Selling Water tab), for the
--- minimap button's pulse. Same rules as the tab: never Avoid, unlisted only when shown.
function EM.FreeWaterSellers()
    local names = {}
    for _, d in ipairs((EM.MarketList("water"))) do
        if d.free then names[#names + 1] = d.e.n end
    end
    return names
end

-- ---------------------------------------------------------------------------
-- Chat
-- ---------------------------------------------------------------------------
local CHANNELS = { trade = "Trade", general = "General", services = "Services" }

-- "Trade - City" / "2. Trade - Orgrimmar" -> "Trade", or nil for a channel we don't read.
local function ChannelLabel(base, full)
    for _, name in ipairs({ base, full }) do
        if type(name) == "string" and not Secret(name) then
            local word = name:lower():match("^%d*%.?%s*(%a+)")
            if word and CHANNELS[word] then return CHANNELS[word] end
        end
    end
    return nil
end

local function IsMage(guid)
    if type(guid) ~= "string" or guid == "" or Secret(guid) or not GetPlayerInfoByGUID then return false end
    local ok, _, class = pcall(GetPlayerInfoByGUID, guid)
    return ok and class == "MAGE"
end

local ev = CreateFrame("Frame")
ev:SetScript("OnEvent", function(_, event, ...)
    if event == "PLAYER_LOGIN" then
        for _, e in ipairs({ "CHAT_MSG_CHANNEL", "CHAT_MSG_YELL" }) do pcall(ev.RegisterEvent, ev, e) end
        pcall(EM.PruneAdverts)
        pcall(EM.PruneRates)
        return
    end
    local text, author = ...
    if Secret(text) or Secret(author) or type(text) ~= "string" or type(author) ~= "string" then return end
    if not EM.MaybeAdvert(text:lower()) then return end   -- most lines: skip before any other work
    local chan
    if event == "CHAT_MSG_CHANNEL" then
        chan = ChannelLabel((select(9, ...)), (select(4, ...)))
        if not chan then return end
    else
        chan = "Yell"
    end
    -- the Settings tab can turn each channel off
    if EM.db and EM.db.settings["chan" .. chan] == false then return end
    pcall(EM.AddAdvert, author, text, chan, IsMage((select(12, ...))))
end)
ev:RegisterEvent("PLAYER_LOGIN")
