-- Ethical Mages: the lists, names and saved data.
-- Two lists per guild: W (Ethical: fair or free water) and B (Avoid). Anyone in the guild with the addon
-- can add, edit and remove; the newest change to a name wins (Sync.lua). A removal is kept as list X so a
-- guildie who was offline can't bring the name back.
local ADDON, EM = ...
_G.EthicalMages = EM

local LIB = LibStub("LibForever-1.0")
EM.LIB = LIB

EM.MAX_NAME, EM.MAX_PRICE, EM.MAX_NOTE = 48, 24, 90
EM.MAX_ENTRIES = 3000
EM.MAX_LOG = 300

EM.LIST_NAME = { W = "Ethical", B = "Avoid" }

-- The game's own colours: uncommon-item green for Ethical, red for Avoid, gold for headers, mage blue
-- for names. Every colour also comes with a word ("Ethical", "Avoid") and an icon.
EM.C = {
    W     = { 0.12, 1.00, 0.00 },
    B     = { 1.00, 0.20, 0.20 },
    gold  = { 1.00, 0.82, 0.00 },
    white = { 1.00, 1.00, 1.00 },
    grey  = { 0.62, 0.62, 0.62 },
    mage  = { 0.25, 0.78, 0.92 },
}
EM.HEX = { W = "ff1eff00", B = "ffff3333", gold = "ffffd100", grey = "ff9d9d9d", mage = "ff3fc7eb" }
EM.ICON = {
    W = "Interface\\Icons\\INV_Drink_18",                                -- Conjured Crystal Water
    B = "Interface\\TargetingFrame\\UI-RaidTargetingIcon_8",              -- skull
    addon = "Interface\\Icons\\INV_Drink_18",
    portal = "Interface\\Icons\\Spell_Arcane_PortalOrgrimmar",          -- Portal: Orgrimmar (1.3, Selling Portals tab)
}

--- "|T...|t" for an icon in a line of text.
function EM.IconText(path, size)
    return "|T" .. path .. ":" .. (size or 0) .. "|t"
end

--- "[icon] Ethical" / "[icon] Avoid" in the list's colour.
function EM.Tag(list, size)
    return EM.IconText(EM.ICON[list], size) .. " |c" .. EM.HEX[list] .. EM.LIST_NAME[list] .. "|r"
end

function EM.Print(msg)
    print(EM.IconText(EM.ICON.addon) .. " |cffffd100Ethical Mages|r: " .. tostring(msg))
end

-- ---------------------------------------------------------------------------
-- Values the client may hide from addons (12.x secret values)
-- ---------------------------------------------------------------------------
local function Secret(v)
    if not issecretvalue then return false end
    local ok, s = pcall(issecretvalue, v)
    return (not ok) or (s and true or false)
end
EM.Secret = Secret

--- Text from a player or the wire, safe to keep, show and send: no control characters (so no tab or
--- newline, our separators), no UI escape codes, trimmed and capped.
function EM.Clean(s, n)
    if s == nil or Secret(s) then return "" end
    return LIB.Sanitize(s, n or 64)
end

-- ---------------------------------------------------------------------------
-- Names. Forever names every player "First Last" with no realm, and names are unique in the region.
-- The client and the wire can still add a realm, or put the surname where a realm goes ("Unc-Shark").
-- ---------------------------------------------------------------------------
local function LooksLikeRealm(s)
    local r = LIB.Realm and LIB.Realm()
    return (r and s == r) or s:find("%d") ~= nil or s:find("PvP", 1, true) ~= nil or s:find("PvE", 1, true) ~= nil
end

--- Any name as "First Last" (or "First"), or nil.
function EM.PlayerKey(name)
    if type(name) ~= "string" or Secret(name) then return nil end
    name = EM.Clean(name, 60):gsub("%-+$", ""):gsub("%s+", " ")
    name = strtrim(name)
    if name == "" then return nil end
    local first, after = name:match("^(.-)%-([^%-]+)$")
    if first and first ~= "" then
        if not first:find(" ", 1, true) and not LooksLikeRealm(after) then
            name = first .. " " .. after
        else
            name = first
        end
    end
    -- first letter of each word upper case, the rest as typed
    name = name:gsub("(%S)(%S*)", function(a, b) return a:upper() .. b end)
    if #name > EM.MAX_NAME then return nil end
    return name
end

function EM.Id(name) return name and name:lower() or nil end

--- The key for a unit ("target", "party1"), or nil when the client won't say who it is.
function EM.UnitKey(unit)
    if type(unit) ~= "string" or not UnitExists(unit) then return nil end
    local ok, isPlayer = pcall(UnitIsPlayer, unit)
    if not ok or Secret(isPlayer) or not isPlayer then return nil end
    local okK, key = pcall(LIB.UnitKey, unit)
    if not okK then return nil end
    return EM.PlayerKey(key)
end

function EM.Me()
    local me = LIB.PlainMe and LIB.PlainMe()
    if type(me) == "string" and me ~= "" then return EM.PlayerKey(me) end
    local n = UnitName("player")
    return EM.PlayerKey(n) or "?"
end

function EM.Now()
    return (GetServerTime and GetServerTime()) or time()
end

-- ---------------------------------------------------------------------------
-- Saved data: one store per guild (by name), plus settings
-- ---------------------------------------------------------------------------
local DEFAULTS = {
    tooltip = true,      -- tag listed players in tooltips
    chatTag = true,      -- [Ethical] / [Avoid] before a listed name in chat, added after the line is drawn (1.2.1)
    groupWarn = true,    -- warn when a group has an Avoid player
    tradeTag = true,     -- a listed mage's list and prices above the trade window (1.2)
    tradePrompt = true,  -- offer to save the price after a water trade (1.2)
    showUnlisted = true, -- Selling tabs: show mages who aren't on a list (1.2)
    shine = true,        -- Selling tabs: free water and portals shine (1.2)
    chanTrade = true, chanGeneral = true, chanServices = true, chanYell = true,   -- where adverts are read (1.2)
    minimap = false,     -- a minimap button, off until turned on in Settings (1.2.1)
    minimapGlow = true,  -- the minimap button pulses while someone offers free water (1.2.1)
    minimapDing = true,  -- and dings when a new name offers it, at most every 5 minutes (1.2.1)
    waterMax = 10000,    -- price limit (1.2.2): copper for 6 stacks of water; higher goes on Avoid
    portalMax = 5000,    -- price limit (1.2.2): copper for a portal
}

function EM.InitDB()
    if type(EthicalMagesDB) ~= "table" then EthicalMagesDB = {} end
    local db = EthicalMagesDB
    db.version = 1
    db.guilds = type(db.guilds) == "table" and db.guilds or {}
    db.settings = type(db.settings) == "table" and db.settings or {}
    for k, v in pairs(DEFAULTS) do
        if db.settings[k] == nil then db.settings[k] = v end
    end
    db.ui = type(db.ui) == "table" and db.ui or {}
    db.lastWho, db.whoForm, db.whoForm2 = nil, nil, nil   -- the /who search is gone (2026-11-30)
    if LIB.RegisterSavedTable then LIB.RegisterSavedTable(db) end
    EM.db = db
    EM.ApplyLimits()
end

function EM.GuildName()
    if not IsInGuild() then return nil end
    local g = GetGuildInfo("player")
    if type(g) == "string" and g ~= "" and not Secret(g) then return g end
    return nil
end

local NO_GUILD = "(no guild)"

--- This guild's store (or a local one when not in a guild, or before the guild name arrives).
function EM.Store()
    local g = EM.GuildName() or NO_GUILD
    local s = EM.db.guilds[g]
    if not s then
        s = { entries = {}, log = {} }
        EM.db.guilds[g] = s
    end
    return s, g
end

-- ---------------------------------------------------------------------------
-- Entries: { n = "First Last", l = "W"|"B"|"X", p = water price, pp = portal price (1.1), t = note,
--            b = changed by, ts = server time, st = true for a gold star, the guild's favourites (1.1) }
-- ---------------------------------------------------------------------------
--- The portal price goes last and only when there is one, so an entry without it reads the same as in
--- 1.0 (older clients ignore the extra field, and their fingerprints still match).
function EM.Serialize(e)
    local line = table.concat({ e.n, e.l, e.p or "", e.t or "", e.b or "", tostring(e.ts) }, "\t")
    if e.st then
        line = line .. "\t" .. (e.pp or "") .. "\t1"
    elseif e.pp and e.pp ~= "" then
        line = line .. "\t" .. e.pp
    end
    return line
end

--- An entry from the wire, checked, or nil.
function EM.Parse(line)
    if type(line) ~= "string" then return nil end
    local n, l, p, t, b, ts, pp, st = strsplit("\t", line)
    n = EM.PlayerKey(n)
    ts = tonumber(ts)
    if not n or (l ~= "W" and l ~= "B" and l ~= "X") or not ts then return nil end
    ts = math.floor(ts)
    -- A date far in the future would make the entry impossible to change: refuse it.
    if ts <= 0 or ts > EM.Now() + 300 then return nil end
    return {
        n = n, l = l, ts = ts,
        p = EM.Clean(p, EM.MAX_PRICE),
        pp = EM.Clean(pp, EM.MAX_PRICE),
        t = EM.Clean(t, EM.MAX_NOTE),
        b = EM.PlayerKey(b) or "?",
        st = (st == "1" and l ~= "X") or nil,
    }
end

--- Does a beat b? Newest wins; a tie is settled the same way on every client.
function EM.Newer(a, b)
    if not b then return true end
    if a.ts ~= b.ts then return a.ts > b.ts end
    return EM.Serialize(a) > EM.Serialize(b)
end

-- Names on a list (removals don't count toward the cap). Counted once per store, then kept up to date by
-- Apply (1.2.2: counting the whole store for every new name made a first sync of a big list slow).
local liveCount = setmetatable({}, { __mode = "k" })
local function Count(s)
    if not liveCount[s] then
        local n = 0
        for _, e in pairs(s.entries) do if e.l ~= "X" then n = n + 1 end end
        liveCount[s] = n
    end
    return liveCount[s]
end

-- A removal is kept so an offline guildie can't bring the name back, but only for 60 days (1.2).
EM.REMOVED_DAYS = 60
local function RemovedCutoff() return EM.Now() - EM.REMOVED_DAYS * 86400 end

--- Forget removals older than 60 days, in every guild's store.
function EM.PurgeRemoved()
    local cut = RemovedCutoff()
    for _, s in pairs(EM.db.guilds) do
        if type(s) == "table" and type(s.entries) == "table" then
            for id, e in pairs(s.entries) do
                if e.l == "X" and (e.ts or 0) < cut then s.entries[id] = nil end
            end
        end
    end
end

-- Each change keeps what the entry was before it (old), so the Changes tab can undo it (1.1).
local function Log(s, e, old, via)
    local log = s.log
    log[#log + 1] = {
        at = e.ts, by = e.b, n = e.n, from = old and old.l or nil, to = e.l, p = e.p, pp = e.pp, t = e.t, via = via,
        v = 2,
        st = e.st, old = old and { l = old.l, p = old.p, pp = old.pp, t = old.t, st = old.st } or false,
    }
    while #log > EM.MAX_LOG do table.remove(log, 1) end
end
EM.LogChange = Log

--- One row on the Changes tab for many changes at once: what = "sync" (from = who sent them) or
--- "restore" (day = the backup's date). These rows have no Undo.
function EM.LogSummary(what, by, count, day)
    local log = EM.Store().log
    log[#log + 1] = { at = EM.Now(), by = by, n = "", sum = count, what = what, day = day }
    while #log > EM.MAX_LOG do table.remove(log, 1) end
    EM.Changed()
end

local listeners = {}
function EM.OnChange(fn) listeners[#listeners + 1] = fn end

local changePending = false
function EM.Changed()
    if changePending then return end
    changePending = true
    C_Timer.After(0.2, function()
        changePending = false
        for _, fn in ipairs(listeners) do pcall(fn) end
    end)
end

--- Keep an entry if it is newer than what we have. via: who it came from ("you" for your own).
--- quiet: don't log it (the caller logs a summary). Returns true and the entry it replaced.
function EM.Apply(e, via, quiet)
    local s = EM.Store()
    local id = EM.Id(e.n)
    local cur = s.entries[id]
    if cur and not EM.Newer(e, cur) then return false end
    if not cur and e.l == "X" and e.ts < RemovedCutoff() then return false end   -- a removal we already forgot
    local wasLive, isLive = cur ~= nil and cur.l ~= "X", e.l ~= "X"
    if isLive and not wasLive and Count(s) >= EM.MAX_ENTRIES then return false end
    if liveCount[s] and wasLive ~= isLive then liveCount[s] = liveCount[s] + (isLive and 1 or -1) end
    e.r = EM.Now()   -- when this PC got the change (never sent): sync answers send what arrived since (1.2.2)
    s.entries[id] = e
    if not quiet then Log(s, e, cur, via) end
    EM.Changed()
    return true, cur
end

--- The live entry for a name (not removed), or nil. The full name only: until 1.2 a lone first-name match
--- also counted, which gave a stranger with the same first name a listed mage's tag in the trade window.
function EM.Get(name)
    local id = EM.Id(EM.PlayerKey(name))
    if not id then return nil end
    local e = EM.Store().entries[id]
    if e and e.l ~= "X" then return e end
    return nil
end

-- The price limit: water at 1g for 6 stacks (120 waters) or less and portals 50s or less are Ethical;
-- either one higher is Avoid. A water price that names no quantity counts as 6 stacks (2026-11-30).
-- 1.2.2: both limits can be changed in Settings (waterMax, portalMax); 1g and 50s stay the default.
EM.ETHICAL_MAX = 10000   -- copper, water, per EM.WATER_PER waters
EM.WATER_PER = 120       -- waters the water limit is for
EM.STACK = 20            -- conjured water per stack
EM.PORTAL_MAX = 5000     -- copper, portals
local UNITS = { g = 10000, gold = 10000, s = 100, silver = 100, c = 1, copper = 1 }

--- Copper as "1g 50s" (plain text, so it can be saved as a price and read back); 0 is "free".
function EM.PlainMoney(copper)
    if copper <= 0 then return "free" end
    local g, s, c = math.floor(copper / 10000), math.floor(copper % 10000 / 100), copper % 100
    local out = {}
    if g > 0 then out[#out + 1] = g .. "g" end
    if s > 0 then out[#out + 1] = s .. "s" end
    if c > 0 then out[#out + 1] = c .. "c" end
    return table.concat(out, " ")
end

--- Read the price limits from Settings and update the texts that quote them.
function EM.ApplyLimits()
    local s = EM.db and EM.db.settings or {}
    local w, p = tonumber(s.waterMax), tonumber(s.portalMax)
    EM.ETHICAL_MAX = (w and w > 0) and math.floor(w) or 10000
    EM.PORTAL_MAX = (p and p > 0) and math.floor(p) or 5000
    EM.WATER_LIMIT = EM.PlainMoney(EM.ETHICAL_MAX) .. " for 6 stacks"
    EM.PORTAL_LIMIT = EM.PlainMoney(EM.PORTAL_MAX)
    EM.LIMIT_TEXT = "water " .. EM.WATER_LIMIT .. " (120), portals " .. EM.PORTAL_LIMIT
end
EM.ApplyLimits()

--- A price typed by a player in copper, or nil when it names no amount ("tips", "ask").
--- "free" is 0, but only when no amount is named ("2g, not free anymore" is 2g). "1g 50s", "1.5g",
--- "75s a stack" work; "3 stacks" is not read as 3 silver.
function EM.ParsePrice(s)
    if type(s) ~= "string" then return nil end
    s = s:lower()
    local total, any = 0, false
    for num, unit in s:gmatch("(%d+%.?%d*)%s*(%a+)") do
        local mult = UNITS[unit]
        if mult then
            total = total + math.floor(tonumber(num) * mult + 0.5)
            any = true
        end
    end
    if any then return total end
    if s:find("free", 1, true) then return 0 end
    return nil
end

--- A price for display: coin icons when it is only an amount ("1g 50s"), "Free", or the text as typed.
function EM.PriceText(p)
    if type(p) ~= "string" or p == "" then return "-" end
    local cp = EM.ParsePrice(p)
    if cp == 0 and p:lower():find("free", 1, true) then return "|cff1eff00Free|r" end
    if cp then
        local rest = p:lower():gsub("(%d+%.?%d*)%s*(%a+)", function(_, u) if UNITS[u] then return "" end end)
        if rest:match("^%s*$") and cp > 0 then
            local coins = (C_CurrencyInfo and C_CurrencyInfo.GetCoinTextureString) or GetCoinTextureString
            if coins then
                local ok, s = pcall(coins, cp)
                if ok and type(s) == "string" then return s end
            end
        end
    end
    return p
end

-- After a number: is it money ("1g") rather than a count?
local function IsMoney(s, stop)
    local u = s:sub(stop):match("^%s*(%a+)")
    return u ~= nil and UNITS[u] ~= nil
end

local QTY_PATTERNS = { "%f[%a]for%s+(%d+)()", "%f[%a]per%s+(%d+)()", "%f[%a]x%s*(%d+)()", "/%s*(%d+)()",
    "(%d+)%s*x()%f[%A]", "(%d+)%s*waters?()%f[%A]", "(%d+)()%s+for%f[%A]" }

-- Levels of conjured water and food (Conjure Water ranks 1-7): "55 water" is Crystal Water, not 55 of them.
local WATER_LEVELS = { [1] = true, [5] = true, [15] = true, [25] = true, [35] = true, [45] = true, [55] = true }

-- "/water" counts only right after a price ("2s/water"): a "//" or a spaced "/" between offers is a divider,
-- as in "Ports 50s // Water lvl 55" (1.2.1).
local ONE_WATER = { "%f[%a]per water%f[%A]", "%f[%a]a water%f[%A]", "%f[%a]each water%f[%A]", "%f[%a]ea water%f[%A]",
    "%d[%a%.]*/water%f[%A]", "%f[%a]per bottle%f[%A]", "%f[%a]a bottle%f[%A]" }

--- How many waters a price is for, or nil when it doesn't say. "6 stacks" = 120, "a stack" / "per stk" /
--- "/stack" = 20, "for 20", "x20", "/120", "20 water", "20 for 1g", "per water" = 1, and a bare "each" /
--- "ea" = a stack (mages price water by the stack). Levels and ranks ("level 55 water") are not counts.
function EM.ParseWaterQty(s)
    if type(s) ~= "string" then return nil end
    s = s:lower()
    for _, p in ipairs({ "%f[%a]level%s*%d+", "%f[%a]lvl%s*%d+", "%f[%a]lv%s*%d+", "%f[%a]rank%s*%d+" }) do
        s = s:gsub(p, " ")
    end
    -- "55 water", "45 food": the conjured water and food levels, not amounts
    s = s:gsub("%f[%d](%d+)(%s*)(%a+)", function(num, sp, word)
        if WATER_LEVELS[tonumber(num)] and (word:find("^water") or word:find("^food") or word:find("^drink")) then
            return " " .. sp .. word
        end
    end)
    s = s:gsub("%f[%a]stks?%f[%A]", "stack"):gsub("%f[%a]stax%f[%A]", "stacks")
    local n = s:match("(%d+)%s*stacks?%f[%A]")
    if n and tonumber(n) > 0 then return tonumber(n) * EM.STACK end
    if s:find("%f[%a]a stack%f[%A]") or s:find("%f[%a]per stack%f[%A]") or s:find("%f[%a]each stack%f[%A]")
        or s:find("%f[%a]ea stack%f[%A]") or s:find("/%s*stack%f[%A]") then
        return EM.STACK
    end
    for _, p in ipairs(QTY_PATTERNS) do
        for num, stop in s:gmatch(p) do
            local q = tonumber(num)
            if q and q > 0 and not IsMoney(s, stop) then return q end
        end
    end
    for _, p in ipairs(ONE_WATER) do
        if s:find(p) then return 1 end
    end
    if s:find("%f[%a]each%f[%A]") or s:find("%f[%a]ea%f[%A]") or s:find("%f[%a]apiece%f[%A]") then return EM.STACK end
    return nil
end

--- Is a water price (copper, for qty waters; nil = 6 stacks) over the guild's limit?
function EM.WaterOver(cp, qty)
    if type(cp) ~= "number" then return false end
    return cp * EM.WATER_PER > EM.ETHICAL_MAX * (qty or EM.WATER_PER)
end

--- The list the prices put a mage on, and why; nil when neither price names an amount.
function EM.ListForPrices(water, portal)
    local w, pt = EM.ParsePrice(water), EM.ParsePrice(portal)
    if w and EM.WaterOver(w, EM.ParseWaterQty(water)) then return "B", "water over " .. EM.WATER_LIMIT .. " goes on Avoid" end
    if pt and pt > EM.PORTAL_MAX then return "B", "a portal over " .. EM.PORTAL_LIMIT .. " goes on Avoid" end
    if w or pt then
        return "W", "water at " .. EM.WATER_LIMIT .. " or less and portals " .. EM.PORTAL_LIMIT .. " or less go on Ethical"
    end
    return nil
end

--- Add, edit or remove (list "X") a name. Returns the entry, or nil and a reason. A price over the limit
--- moves an Ethical choice to Avoid; the third return says when it did.
--- portal, star: nil keeps what the entry already has.
function EM.Set(name, list, price, note, portal, star)
    local n = EM.PlayerKey(name)
    if not n then return nil, "Type a player name (48 characters at most)." end
    if list ~= "W" and list ~= "B" and list ~= "X" then return nil, "Unknown list." end
    local s = EM.Store()
    local cur = s.entries[EM.Id(n)]
    if portal == nil then portal = cur and cur.l ~= "X" and cur.pp or "" end
    if star == nil then star = cur and cur.l ~= "X" and cur.st or false end
    -- A price over the limit puts a mage on Avoid whatever was chosen. A fair price never moves anyone off
    -- Avoid: choosing Avoid always sticks, so a rude or scamming mage can be avoided at any price (1.2).
    local ruled
    if list == "W" then
        local byPrice, why = EM.ListForPrices(EM.Clean(price, EM.MAX_PRICE), EM.Clean(portal, EM.MAX_PRICE))
        if byPrice == "B" then
            ruled = why
            list = "B"
        end
    end
    if list == "X" and not (cur and cur.l ~= "X") then return nil, n .. " is not on either list." end
    local e = {
        n = n, l = list, b = EM.Me(), ts = EM.Now(),
        p = list == "X" and "" or EM.Clean(price, EM.MAX_PRICE),
        pp = list == "X" and "" or EM.Clean(portal, EM.MAX_PRICE),
        t = list == "X" and "" or EM.Clean(note, EM.MAX_NOTE),
        st = (list ~= "X" and star) and true or nil,
    }
    if cur and e.ts <= cur.ts then e.ts = cur.ts + 1 end
    if not EM.Apply(e, "you") then return nil, "The list is full (" .. EM.MAX_ENTRIES .. " names)." end
    if EM.Broadcast then EM.Broadcast(e) end
    return e, nil, ruled
end

--- Undo one change from the Changes tab: put the entry back as it was before it (or remove it, if the
--- change added it). Works for changes logged by 1.1 or later, which keep the before state.
function EM.CanUndo(r) return type(r) == "table" and r.v == 2 and r.old ~= nil end

function EM.Undo(r)
    if not EM.CanUndo(r) then return nil, "This change was made before undo existed, so it can't be undone." end
    local o = r.old
    if not o or o.l == "X" then
        if not EM.Get(r.n) then return nil, r.n .. " is already off both lists." end
        return EM.Set(r.n, "X")
    end
    return EM.Set(r.n, o.l, o.p or "", o.t or "", o.pp or "", o.st and true or false)
end

-- ---------------------------------------------------------------------------
-- Daily backups (1.2): once a day, a copy of this guild's lists in EthicalMagesDB.backups, the last 7 kept.
-- A restore puts every name back as it was that day, as new changes, and sends them to the guild.
-- ---------------------------------------------------------------------------
EM.BACKUP_DAYS = 7

local function Backups()
    if type(EM.db.backups) ~= "table" then EM.db.backups = {} end
    local _, g = EM.Store()
    if type(EM.db.backups[g]) ~= "table" then EM.db.backups[g] = {} end
    return EM.db.backups[g]
end

-- The live names as wire lines, sorted (so two copies of the same lists compare equal), and a fingerprint.
local function LiveLines()
    local lines = {}
    for _, e in pairs(EM.Store().entries) do
        if e.l ~= "X" then lines[#lines + 1] = EM.Serialize(e) end
    end
    table.sort(lines)
    return lines
end

local function Fingerprint(lines)
    local sorted = {}
    for i, l in ipairs(lines) do sorted[i] = l end
    table.sort(sorted)
    local h = 7
    for _, l in ipairs(sorted) do
        for i = 1, #l do h = (h * 31 + l:byte(i)) % 2147483647 end
        h = (h * 31 + 10) % 2147483647
    end
    return #sorted .. ":" .. h
end

--- Take today's backup if there isn't one yet. When the lists haven't changed since the last backup, that
--- backup just runs on to today (b.till) instead of storing another copy, so 7 backups can reach back much
--- further than 7 days. Skipped before the guild name has loaded, and when the lists are empty (an empty
--- day never pushes out a good backup). Returns "new", "same", or nil when nothing was done.
function EM.DailyBackup()
    if IsInGuild() and not EM.GuildName() then return nil end
    local list, day = Backups(), date("%Y-%m-%d")
    local top = list[1]
    if top and (top.day == day or top.till == day) then return nil end
    local lines = LiveLines()
    if #lines == 0 then return nil end
    local sum = Fingerprint(lines)
    if top then
        top.sum = top.sum or Fingerprint(top.lines)
        if top.sum == sum then
            top.till = day
            return "same"
        end
    end
    table.insert(list, 1, { day = day, at = EM.Now(), lines = lines, sum = sum })
    while #list > EM.BACKUP_DAYS do table.remove(list) end
    return "new"
end

--- Take a backup now, replacing one taken earlier today. Returns the number of names, whether it matched
--- the last backup ("same", nothing stored), or nil and a reason.
function EM.BackupNow()
    if IsInGuild() and not EM.GuildName() then return nil, "The guild hasn't loaded yet. Try again in a moment." end
    local live = #LiveLines()
    if live == 0 then return nil, "Nothing to back up: both lists are empty." end
    local list, day = Backups(), date("%Y-%m-%d")
    if list[1] and list[1].day == day then table.remove(list, 1)
    elseif list[1] and list[1].till == day then list[1].till = nil end
    local how = EM.DailyBackup()
    return live, how
end

--- The backups, newest first: { { day, till, count }, ... }. till: the last day the lists still matched it.
function EM.BackupList()
    local out = {}
    for i, b in ipairs(Backups()) do out[i] = { day = b.day, till = b.till, count = #b.lines } end
    return out
end

--- "2026-11-28" or "2026-11-28 to 2026-11-30".
function EM.BackupDays(b)
    return (b.till and b.till ~= b.day) and (b.day .. " to " .. b.till) or b.day
end

--- What restoring backup i would change: the new entries, and counts { back, edited, removed }.
function EM.RestorePlan(i)
    local b = Backups()[i]
    if not b then return nil, "There is no backup " .. tostring(i) .. ". Type /em backups to see them." end
    local want = {}
    for _, line in ipairs(b.lines) do
        local e = EM.Parse(line)
        if e then want[EM.Id(e.n)] = e end
    end
    local s, me, now = EM.Store(), EM.Me(), EM.Now()
    local out, counts = {}, { back = 0, edited = 0, removed = 0 }
    local function Stamp(e, cur)
        e.b, e.ts = me, now
        if cur and e.ts <= cur.ts then e.ts = cur.ts + 1 end
        out[#out + 1] = e
    end
    for id, w in pairs(want) do
        local cur = s.entries[id]
        local live = cur and cur.l ~= "X"
        if not live then
            counts.back = counts.back + 1
            Stamp(w, cur)
        elseif cur.l ~= w.l or (cur.p or "") ~= w.p or (cur.pp or "") ~= w.pp or (cur.t or "") ~= w.t
            or (cur.st and true or false) ~= (w.st and true or false) then
            counts.edited = counts.edited + 1
            Stamp(w, cur)
        end
    end
    for id, cur in pairs(s.entries) do
        if cur.l ~= "X" and not want[id] then
            counts.removed = counts.removed + 1
            Stamp({ n = cur.n, l = "X", p = "", pp = "", t = "" }, cur)
        end
    end
    return out, counts, b.day
end

--- Restore backup i. Returns the number of names changed, or nil and a reason.
function EM.Restore(i)
    local plan, counts, day = EM.RestorePlan(i)
    if not plan then return nil, counts end
    if #plan == 0 then return 0, nil, day end
    local done = {}
    for _, e in ipairs(plan) do
        if EM.Apply(e, "you", true) then done[#done + 1] = e end
    end
    EM.LogSummary("restore", EM.Me(), #done, day)
    if EM.BroadcastMany then EM.BroadcastMany(done) end
    return #done, nil, day
end

-- ---------------------------------------------------------------------------
-- Starter lists (1.2.1): EM.TEMPLATES (Templates.lua, built from the latest synced lists). Loading one
-- merges: it adds only names your lists have never had (a name you removed stays removed), then sends the
-- additions to your guild like a restore.
-- ---------------------------------------------------------------------------
function EM.Template(key)
    for _, t in ipairs(EM.TEMPLATES or {}) do
        if t.key == key then return t end
    end
    return nil
end

--- The entries loading template key would add, the template, and how many it skips. nil and a reason when
--- it can't be loaded.
function EM.TemplatePlan(key)
    local t = EM.Template(key)
    if not t then return nil, "There is no starter list called " .. tostring(key) .. "." end
    if IsInGuild() and not EM.GuildName() then return nil, "The guild hasn't loaded yet. Try again in a moment." end
    local s, me, now = EM.Store(), EM.Me(), EM.Now()
    local out, skipped = {}, 0
    for _, row in ipairs(t.entries or {}) do
        local line = table.concat({ row[1] or "", row[2] or "", row[3] or "", "", me, tostring(now), row[4] or "" }, "\t")
        local e = EM.Parse(line)
        if e and e.l ~= "X" then
            if s.entries[EM.Id(e.n)] then skipped = skipped + 1 else out[#out + 1] = e end
        end
    end
    return out, t, skipped
end

--- Load template key. Returns how many names were added and the template, or nil and a reason.
function EM.LoadTemplate(key)
    local plan, t = EM.TemplatePlan(key)
    if not plan then return nil, t end
    if #plan == 0 then return 0, t end
    local done = {}
    for _, e in ipairs(plan) do
        if EM.Apply(e, "you", true) then done[#done + 1] = e end
    end
    EM.LogSummary("template", EM.Me(), #done, t.name)
    if EM.BroadcastMany then EM.BroadcastMany(done) end
    return #done, t
end

--- Give or take a gold star, keeping everything else.
function EM.SetStar(name, on)
    local e = EM.Get(name)
    if not e then return nil, (EM.PlayerKey(name) or "That name") .. " is not on either list." end
    return EM.Set(e.n, e.l, e.p, e.t, e.pp, on and true or false)
end

EM.STAR_ICON = "Interface\\TargetingFrame\\UI-RaidTargetingIcon_1"   -- the yellow star
function EM.StarText(size) return EM.IconText(EM.STAR_ICON, size) end

--- "Saved X to Avoid (water over 1g for 6 stacks goes on Avoid)."
function EM.SavedText(e, ruled)
    return "Saved " .. e.n .. " to " .. EM.LIST_NAME[e.l] .. (ruled and (" (" .. ruled .. ")") or "") .. "."
end

--- Live entries of one list, sorted by name, filtered by a search text.
function EM.List(list, search)
    local out = {}
    search = search and search ~= "" and search:lower() or nil
    for _, e in pairs(EM.Store().entries) do
        if e.l == list then
            if not search or e.n:lower():find(search, 1, true) or (e.t or ""):lower():find(search, 1, true)
                or (e.p or ""):lower():find(search, 1, true) or (e.pp or ""):lower():find(search, 1, true) then
                out[#out + 1] = e
            end
        end
    end
    table.sort(out, function(a, b) return a.n < b.n end)
    return out
end

function EM.Counts()
    local w, b = 0, 0
    for _, e in pairs(EM.Store().entries) do
        if e.l == "W" then w = w + 1 elseif e.l == "B" then b = b + 1 end
    end
    return w, b
end

--- Order-independent fingerprint of the whole store (removals included), to tell if two clients differ.
function EM.Digest()
    local n, h = 0, 0
    for _, e in pairs(EM.Store().entries) do
        n = n + 1
        local s, x = EM.Serialize(e), 7
        for i = 1, #s do x = (x * 31 + s:byte(i)) % 2147483647 end
        h = (h + x) % 2147483647
    end
    return n .. ":" .. h
end

function EM.Ago(ts)
    local d = EM.Now() - (ts or 0)
    if d < 60 then return "just now" end
    if d < 3600 then return math.floor(d / 60) .. " min ago" end
    if d < 86400 then return math.floor(d / 3600) .. " h ago" end
    return math.floor(d / 86400) .. " d ago"
end

--- The same with the list's icon and colour, and coin icons for the prices.
function EM.RichLabel(e, size)
    local s = EM.Tag(e.l, size)
    if e.p and e.p ~= "" then s = s .. "|cffffffff: water |r" .. EM.PriceText(e.p) end
    if e.pp and e.pp ~= "" then s = s .. "|cffffffff, portal |r" .. EM.PriceText(e.pp) end
    return s
end
