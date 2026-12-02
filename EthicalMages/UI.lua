-- Ethical Mages: the window, slash commands and start-up. The Settings tab, minimap button and welcome
-- popup live in Settings.lua, Minimap.lua and Welcome.lua (1.2.2).
-- Look: the game's own window (ButtonFrameTemplate) with a Conjured Crystal Water portrait, bottom tabs,
-- gold headers, Blizzard buttons, input and search boxes, coin icons for prices and mage-blue names.
local ADDON, EM = ...
local C = EM.C

local ROWS, ROW_H = 13, 26
local DIVIDER_H = 11    -- the Selling tabs' "not on a list" line
local W, H = 840, 580   -- 840 wide so seven bottom tabs fit (1.2)

local frame, rows, tabs, inputs = nil, {}, {}, {}
-- 1.3: the change history ("LOG") is no tab of its own; Settings > History opens it
local TAB_ORDER = { "WATER", "PORT", "W", "B", "NEAR", "TOP", "SET" }
local MARKET = { WATER = "water", PORT = "portal" }   -- marketplace tabs and the kind each one shows
local state = { tab = "WATER", offset = 0, search = "", data = {} }

-- ---------------------------------------------------------------------------
-- Building blocks (all Blizzard templates the Forever client ships)
-- ---------------------------------------------------------------------------
local function Make(kind, name, parent, template)
    local ok, f = pcall(CreateFrame, kind, name, parent, template)
    if ok and f then return f end
    return CreateFrame(kind, name, parent)
end

local function Text(parent, font, c, justify)
    local fs = parent:CreateFontString(nil, "OVERLAY", font or "GameFontHighlightSmall")
    if c then fs:SetTextColor(c[1], c[2], c[3]) end
    fs:SetJustifyH(justify or "LEFT")
    fs:SetWordWrap(false)
    return fs
end

local function Button(parent, label, w, h, onClick)
    local b = Make("Button", nil, parent, "UIPanelButtonTemplate")
    b:SetSize(w, h or 22)
    b:SetText(label)
    if onClick then b:SetScript("OnClick", onClick) end
    return b
end

-- InputBoxTemplate draws its left cap 5px outside the box: callers add 6 to x.
local function Input(parent, w, maxLetters, placeholder)
    local e = Make("EditBox", nil, parent, "InputBoxTemplate")
    e:SetSize(w, 20)
    e:SetAutoFocus(false)
    e:SetMaxLetters(maxLetters)
    e.ph = Text(e, "GameFontDisableSmall")
    e.ph:SetPoint("LEFT", 2, 0)
    e.ph:SetText(placeholder or "")
    local function upd() e.ph:SetShown(e:GetText() == "" and not e:HasFocus()) end
    e:HookScript("OnEditFocusGained", upd)
    e:HookScript("OnEditFocusLost", upd)
    e:HookScript("OnTextChanged", upd)
    e:SetScript("OnEscapePressed", e.ClearFocus)
    return e
end

local function Check(parent, label, onClick)
    local cb = Make("CheckButton", nil, parent, "UICheckButtonTemplate")
    cb:SetSize(24, 24)
    local fs = cb.Text or cb.text
    if not fs then
        fs = Text(cb, "GameFontHighlightSmall")
        fs:SetPoint("LEFT", cb, "RIGHT", 2, 0)
    end
    fs:SetText(label)
    fs:SetFontObject("GameFontHighlightSmall")
    cb.label = fs
    cb:SetScript("OnClick", onClick)
    return cb
end

local function MageColor()
    local c = RAID_CLASS_COLORS and RAID_CLASS_COLORS.MAGE
    return c and { c.r, c.g, c.b } or C.mage
end

-- ---------------------------------------------------------------------------
-- Data for the current tab
-- ---------------------------------------------------------------------------
local function LogText(r)
    local function tag(l) return "|c" .. (EM.HEX[l] or "ffffffff") .. (EM.LIST_NAME[l] or "?") .. "|r" end
    if r.sum then
        local n = r.sum .. " change" .. (r.sum == 1 and "" or "s")
        if r.what == "restore" then return "restored the backup from " .. (r.day or "?") .. " (" .. n .. ")" end
        if r.what == "template" then
            return "loaded the " .. (r.day or "?") .. " starter list (" .. r.sum .. " name" .. (r.sum == 1 and "" or "s") .. ")"
        end
        return "sent " .. n .. " in a sync"
    end
    if r.to == "X" then return "removed " .. r.n .. (r.from and r.from ~= "X" and (" from " .. tag(r.from)) or "") end
    local s = (r.from and r.from ~= "X" and r.from ~= r.to) and ("moved " .. r.n .. " to " .. tag(r.to))
        or (r.from == r.to and ("edited " .. r.n .. " on " .. tag(r.to)))
        or ("added " .. r.n .. " to " .. tag(r.to))
    local prices = {}
    if r.p and r.p ~= "" then prices[#prices + 1] = "water " .. EM.PriceText(r.p) end
    if r.pp and r.pp ~= "" then prices[#prices + 1] = "portal " .. EM.PriceText(r.pp) end
    if #prices > 0 then s = s .. " (" .. table.concat(prices, ", ") .. ")" end
    local had = type(r.old) == "table" and r.old.st
    if r.st and not had then s = s .. " and gave a gold star"
    elseif had and not r.st then s = s .. " and took away the gold star" end
    return s
end

local function BuildData()
    local t = state.tab
    if t == "W" or t == "B" then
        state.data = EM.List(t, state.search)
        if t == "W" then
            -- Online first (seen, heard or found by /who lately), then the rest; by name within each
            local function r(e) return EM.OnlineState(EM.Id(e.n)) == "online" and 1 or 2 end
            table.sort(state.data, function(a, b)
                local ra, rb = r(a), r(b)
                if ra ~= rb then return ra < rb end
                if (a.st and true or false) ~= (b.st and true or false) then return a.st and true or false end
                return a.n < b.n
            end)
        end
    elseif t == "NEAR" then
        state.data = EM.NearbyList()
    elseif MARKET[t] then
        state.data = EM.MarketList(MARKET[t])
    elseif t == "SET" or t == "TOP" then
        state.data = {}
    else
        local log, out = EM.Store().log, {}
        for i = #log, 1, -1 do out[#out + 1] = log[i] end
        state.data = out
    end
    local max = math.max(0, #state.data - ROWS)
    if state.offset > max then state.offset = max end
end

-- ---------------------------------------------------------------------------
-- Rows
-- ---------------------------------------------------------------------------
local function ShowRowTip(row)
    local d = row.data
    if not d or d.divider then return end
    GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
    if MARKET[state.tab] then
        local kind, e, ad = MARKET[state.tab], d.e, d.ad
        local m = MageColor()
        GameTooltip:AddLine(e.n, m[1], m[2], m[3])
        if d.listed then
            GameTooltip:AddLine(EM.RichLabel(e, 14))
            if e.st then GameTooltip:AddLine(EM.StarText(14) .. " Gold star: a guild favourite", C.gold[1], C.gold[2], C.gold[3]) end
            local tl = EM.TradeLine(e.n)
            if tl then GameTooltip:AddLine(tl, C.gold[1], C.gold[2], C.gold[3]) end
        else
            GameTooltip:AddLine("Not on either list yet.", C.grey[1], C.grey[2], C.grey[3])
        end
        if d.free then GameTooltip:AddLine("Free " .. (kind == "water" and "water" or "portals") .. "! Listed at the top.", C.W[1], C.W[2], C.W[3]) end
        GameTooltip:AddLine("Asking: " .. EM.AdPriceText(ad.cp) .. " for " ..
            (kind == "water" and (ad.q and (ad.q .. " water") or "water (no amount given, counted as 6 stacks)") or "a portal"), 1, 1, 1)
        if EM.AdOverLimit(kind, ad.cp, ad.q) then
            GameTooltip:AddLine("Over the price limit (" .. (kind == "water" and ("water " .. EM.WATER_LIMIT) or ("portals " .. EM.PORTAL_LIMIT)) .. ").", C.B[1], C.B[2], C.B[3])
        end
        if kind == "portal" and type(ad.dest) == "table" and #ad.dest > 0 then
            GameTooltip:AddLine("Portals to: " .. table.concat(ad.dest, ", "), C.gold[1], C.gold[2], C.gold[3], true)
        end
        GameTooltip:AddLine('"' .. (ad.msg or "") .. '"', 1, 1, 1, true)
        GameTooltip:AddLine("In " .. (ad.chan or "chat") .. (ad.zone and (", " .. ad.zone) or "") .. ", " .. EM.Ago(ad.at) .. ".",
            C.grey[1], C.grey[2], C.grey[3])
        GameTooltip:AddLine("Click the name to target them if they're nearby.", C.gold[1], C.gold[2], C.gold[3])
        GameTooltip:AddLine("Right-click to save them to Ethical or Avoid with these prices.", C.gold[1], C.gold[2], C.gold[3])
    elseif state.tab == "LOG" then
        GameTooltip:AddLine(d.by .. " " .. LogText(d), 1, 1, 1, true)
        if d.t and d.t ~= "" then GameTooltip:AddLine('"' .. d.t .. '"', C.grey[1], C.grey[2], C.grey[3], true) end
        GameTooltip:AddLine(date("%Y-%m-%d %H:%M", d.at) .. ((d.via and d.via ~= "you" and d.via ~= d.by) and (", passed on by " .. d.via) or ""),
            C.grey[1], C.grey[2], C.grey[3])
    else
        local e = d.e or d
        local m = MageColor()
        GameTooltip:AddLine(e.n, m[1], m[2], m[3])
        GameTooltip:AddLine(EM.RichLabel(e, 14))
        if e.st and e.l == "W" then GameTooltip:AddLine(EM.StarText(14) .. " Gold star: a guild favourite", C.gold[1], C.gold[2], C.gold[3]) end
        if e.t and e.t ~= "" then GameTooltip:AddLine('"' .. e.t .. '"', 1, 1, 1, true) end
        local tl = EM.TradeLine(e.n)
        if tl then GameTooltip:AddLine(tl, C.gold[1], C.gold[2], C.gold[3]) end
        if d.near then
            GameTooltip:AddLine((d.via == "who" and "Found by /who " or "Seen ") .. (d.zone and ("in " .. d.zone .. ", ") or "") .. EM.Ago(d.near) .. ".", 1, 1, 1)
        end
        if e.l == "W" then
            local st, at = EM.OnlineState(EM.Id(e.n))
            if st == "online" then
                GameTooltip:AddLine("Online: heard, seen or found by /who " .. EM.Ago(at) .. ".", C.W[1], C.W[2], C.W[3])
            elseif at then
                GameTooltip:AddLine("Last heard, seen or found by /who " .. EM.Ago(at) .. ".", C.grey[1], C.grey[2], C.grey[3])
            end
            local wh = EM.where[EM.Id(e.n)]
            if wh then GameTooltip:AddLine("/who: in " .. wh.zone .. ", " .. EM.Ago(wh.at) .. ".", 1, 1, 1) end
        end
        GameTooltip:AddLine("Last change by " .. (e.b or "?") .. ", " .. EM.Ago(e.ts) .. ".", C.grey[1], C.grey[2], C.grey[3])
        GameTooltip:AddLine("Click the name to target them if they're nearby.", C.gold[1], C.gold[2], C.gold[3])
    end
    GameTooltip:Show()
end

-- ---------------------------------------------------------------------------
-- Selling tabs: right-click a name to save that mage to Ethical or Avoid with their advertised prices (1.2)
-- ---------------------------------------------------------------------------
--- An advert's price as typed into the form ("30s for 20", "free"), or nil when it named none.
local function AdPrice(ad)
    if type(ad) ~= "table" then return nil end
    local p = EM.AdPriceInput(ad.cp)
    if p == "" then return nil end
    if ad.q and type(ad.cp) == "number" and ad.cp > 0 then p = p .. " for " .. ad.q end
    return p
end

-- Prices to save: what they advertise, else what's already saved.
local function PricesFor(d)
    local cur = EM.Get(d.e.n)
    local rec = d.rec or {}
    return AdPrice(rec.water) or (cur and cur.p) or "", AdPrice(rec.portal) or (cur and cur.pp) or "", cur
end

-- 1.3: a mage saved to Avoid from an advert gets the advert itself as the note (where, when, what they
-- asked), so Avoid notes stay factual by themselves. A note someone typed is never replaced.
local function AutoNote(t) return t == "" or t:find("^Seen advertising in ") ~= nil end

local function SaveFromAdvert(d, list)
    local water, portal, cur = PricesFor(d)
    local avoid = list == "B" or (cur and cur.l == "B") or EM.ListForPrices(water, portal) == "B"
    local note = cur and cur.t or ("Seen advertising in " .. ((d.ad and d.ad.chan) or "chat") .. ".")
    if avoid and AutoNote(note) then note = EM.AdvertNote(d.ad) or note end
    local e, err, ruled = EM.Set(d.e.n, list, water, note, portal, nil)
    if e and PlaySound then pcall(PlaySound, 856) end
    EM.Print(e and EM.SavedText(e, ruled) or err)
end

local function EditFromAdvert(d)
    local water, portal = PricesFor(d)
    EM.OpenEditor(d.e.n, EM.ListForPrices(water, portal) or "W", { price = water, portal = portal, quote = EM.AdvertNote(d.ad) })
end

local function AdvertMenu(owner, d)
    if not d or d.divider or not d.e then return end
    if not (MenuUtil and MenuUtil.CreateContextMenu) then EditFromAdvert(d); return end
    local rec = d.rec or {}
    local asks = {}
    local wa, pa = AdPrice(rec.water), AdPrice(rec.portal)
    if wa then asks[#asks + 1] = "water " .. wa end
    if pa then asks[#asks + 1] = "portal " .. pa end
    local what = #asks > 0 and (" (" .. table.concat(asks, ", ") .. ")") or ""
    local water, portal = PricesFor(d)
    local over = EM.ListForPrices(water, portal) == "B"
    -- The menu belongs to the window, not to the row or the target button: a menu closes when its owner
    -- hides, and the target button hides as soon as the mouse leaves the name for the menu (1.2 fix).
    pcall(MenuUtil.CreateContextMenu, frame or owner, function(_, root)
        root:CreateTitle(d.e.n)
        root:CreateButton((d.listed and "Update on Ethical" or "Save to Ethical") .. what ..
            (over and ": over the limit, goes on Avoid" or ""), function() SaveFromAdvert(d, "W") end)
        root:CreateButton("Save to Avoid" .. what, function() SaveFromAdvert(d, "B") end)
        root:CreateButton("Edit before saving...", function() EditFromAdvert(d) end)
        root:CreateDivider()
        root:CreateButton("Whisper", function() EM.WhisperLink(d.e, d.who or d.e.n) end)
    end)
end

-- ---------------------------------------------------------------------------
-- Click a name to target that player. Targeting is protected, so this is a secure macro button. It
-- belongs to UIParent rather than the window, so the window can still open and close during combat. It
-- covers the name part of the row under the mouse, and is left alone during combat.
-- ---------------------------------------------------------------------------
local targetBtn

-- The exact full name only. When they aren't in range you end up with no target (1.2: the old macro then
-- tried the first name alone, which could target a stranger, and put your last target back).
local function TargetMacro(e, who)
    local full = EM.PlayerKey(who) or e.n
    return "/cleartarget\n/targetexact " .. full
end

local function TargetButton()
    if targetBtn then return targetBtn end
    local b = CreateFrame("Button", "EthicalMagesTargetButton", UIParent, "SecureActionButtonTemplate")
    b:RegisterForClicks("AnyUp", "AnyDown")
    b:SetAttribute("type1", "macro")   -- left button targets; the right button opens the Selling tabs' menu
    b:SetFrameStrata("DIALOG")
    b:Hide()
    local hl = b:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints()
    hl:SetColorTexture(1, 0.82, 0, 0.12)
    b:SetScript("OnEnter", function(self) if self.row then ShowRowTip(self.row) end end)
    b:SetScript("OnLeave", function(self)
        GameTooltip:Hide()
        if not InCombatLockdown() then self:Hide() end
    end)
    local checking = false
    b:SetScript("PostClick", function(self, button, down)
        if button == "RightButton" then
            if not down and self.row and MARKET[state.tab] then AdvertMenu(self, self.row.data) end
            return
        end
        if checking or not self.entry then return end
        checking = true
        local e = self.entry
        C_Timer.After(0.3, function()
            checking = false
            local key = EM.UnitKey("target")
            if not (key and EM.Id(key) == EM.Id(e.n)) then
                EM.Print(e.n .. " isn't close enough to target, or is on a different layer.")
            end
        end)
    end)
    targetBtn = b
    return b
end

--- Put the target button over a row's name (outside combat only).
local function OfferTarget(row)
    if InCombatLockdown() or state.tab == "LOG" or not row.data or row.data.divider then return end
    local d = row.data
    local e = d.e or d
    local b = TargetButton()
    b:ClearAllPoints()
    b:SetPoint("TOPLEFT", row, "TOPLEFT", 28, 0)
    b:SetPoint("BOTTOMRIGHT", row, "BOTTOMLEFT", 186, 0)
    b:SetAttribute("macrotext", TargetMacro(e, d.who or e.n))
    b.row, b.entry = row, e
    b:Show()
end

local function DropTarget()
    if targetBtn and targetBtn:IsShown() and not InCombatLockdown() then targetBtn:Hide() end
end

local function MakeRow(parent, i)
    local r = CreateFrame("Button", nil, parent)
    r:SetHeight(ROW_H)
    r:SetPoint("TOPLEFT", 0, -(i - 1) * ROW_H)
    r:SetPoint("TOPRIGHT", 0, -(i - 1) * ROW_H)
    if i % 2 == 0 then
        local stripe = r:CreateTexture(nil, "BACKGROUND")
        stripe:SetAllPoints()
        stripe:SetColorTexture(1, 1, 1, 0.03)
        r.stripe = stripe
    end
    -- the Selling tabs' divider: a thin gold line in place of a row (1.2)
    r.line = r:CreateTexture(nil, "ARTWORK")
    r.line:SetColorTexture(C.gold[1], C.gold[2], C.gold[3], 0.45)
    r.line:SetPoint("LEFT", 6, 0)
    r.line:SetPoint("RIGHT", -6, 0)
    r.line:SetHeight(1)
    r.line:Hide()
    local hl = r:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints()
    hl:SetTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight")
    hl:SetBlendMode("ADD")
    hl:SetAlpha(0.35)
    r.icon = r:CreateTexture(nil, "ARTWORK")
    r.icon:SetSize(18, 18)
    r.icon:SetPoint("LEFT", 6, 0)
    -- Ethical tab: a gold star in place of the icon. Lit = a guild favourite; dim = click to give one.
    r.star = CreateFrame("Button", nil, r)
    r.star:SetSize(20, 20)
    r.star:SetPoint("LEFT", 5, 0)
    r.star.tex = r.star:CreateTexture(nil, "ARTWORK")
    r.star.tex:SetAllPoints()
    r.star.tex:SetTexture(EM.STAR_ICON)
    local shine = r.star:CreateTexture(nil, "HIGHLIGHT")
    shine:SetAllPoints()
    shine:SetTexture(EM.STAR_ICON)
    shine:SetBlendMode("ADD")
    shine:SetAlpha(0.5)
    r.star:SetScript("OnEnter", function(self)
        local e = self.entry
        if not e then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        if e.st then
            GameTooltip:AddLine(EM.StarText(14) .. " Gold star: a guild favourite", C.gold[1], C.gold[2], C.gold[3])
            GameTooltip:AddLine("Click to take the gold star away.", 1, 1, 1)
        else
            GameTooltip:AddLine("No gold star", C.grey[1], C.grey[2], C.grey[3])
            GameTooltip:AddLine("Click to give " .. e.n .. " a gold star (guild favourite).", 1, 1, 1, true)
        end
        GameTooltip:Show()
    end)
    r.star:SetScript("OnLeave", function() GameTooltip:Hide() end)
    r.star:SetScript("OnClick", function(self)
        local e = self.entry
        if not e then return end
        local ok, err = EM.SetStar(e.n, not e.st)
        if ok then
            PlaySound(ok.st and 856 or 857)
            EM.Print(e.n .. (ok.st and " has a gold star." or " no longer has a gold star."))
        else
            EM.Print(err)
        end
        GameTooltip:Hide()
    end)
    r.star:Hide()
    r.c1 = Text(r, "GameFontNormal")
    r.c1:SetPoint("LEFT", 30, 0); r.c1:SetWidth(150)
    r.c2 = Text(r, "GameFontHighlightSmall", C.white)
    r.c2:SetPoint("LEFT", 186, 0); r.c2:SetWidth(80)
    r.c4 = Text(r, "GameFontHighlightSmall", C.white)
    r.c4:SetPoint("LEFT", 270, 0); r.c4:SetWidth(80)
    r.c3 = Text(r, "GameFontHighlightSmall", C.grey)
    -- right to left: Remove, Edit, Where?, Whisper (placed by LayoutButtons, only the ones shown)
    r.b2 = Button(r, "Remove", 62, 20)
    r.b1 = Button(r, "Edit", 44, 20)
    r.b0 = Button(r, "Where?", 58, 20)
    r.b3 = Button(r, "Whisper", 64, 20)
    r:SetScript("OnEnter", function(self) ShowRowTip(self); OfferTarget(self) end)
    r:SetScript("OnLeave", function() GameTooltip:Hide() end)
    -- Selling tabs: right-click anywhere on the row (the name too, through the target button)
    r:RegisterForClicks("RightButtonUp")
    r:SetScript("OnClick", function(self, button)
        if button == "RightButton" and MARKET[state.tab] then AdvertMenu(self, self.data) end
    end)
    return r
end

-- ---------------------------------------------------------------------------
-- Shine: free water or portals. A gold glow pulses behind the name and a glint sweeps across it every
-- couple of seconds. Built the first time a row needs it; every step is wrapped, so a client without
-- some animation call still shows the glow.
-- ---------------------------------------------------------------------------
local function Try(obj, method, ...)
    if obj and obj[method] then return pcall(obj[method], obj, ...) end
    return false
end

local function BuildShine(r)
    local s = {}
    s.glow = r:CreateTexture(nil, "BACKGROUND", nil, 1)
    s.glow:SetTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight")
    s.glow:SetBlendMode("ADD")
    s.glow:SetVertexColor(1, 0.82, 0)
    s.glow:SetPoint("TOPLEFT", r, "TOPLEFT", 26, 0)
    s.glow:SetPoint("BOTTOMRIGHT", r, "BOTTOMLEFT", 186, 0)
    s.glow:SetAlpha(0.4)
    local okP, pulse = Try(s.glow, "CreateAnimationGroup")
    if okP and pulse then
        local _, a = Try(pulse, "CreateAnimation", "Alpha")
        if a then
            if not Try(a, "SetFromAlpha", 0.15) then Try(a, "SetChange", -0.25) end
            Try(a, "SetToAlpha", 0.6)
            Try(a, "SetDuration", 0.9)
            Try(pulse, "SetLooping", "BOUNCE")
            s.pulse = pulse
        end
    end
    -- the glint lives on a child frame so it draws over the name
    s.layer = CreateFrame("Frame", nil, r)
    s.layer:SetAllPoints(r)
    s.layer:SetFrameLevel(r:GetFrameLevel() + 2)
    s.star = s.layer:CreateTexture(nil, "OVERLAY")
    s.star:SetTexture("Interface\\Cooldown\\star4")
    s.star:SetBlendMode("ADD")
    s.star:SetSize(22, 22)
    s.star:SetPoint("CENTER", r, "LEFT", 32, 0)
    s.star:SetAlpha(0)
    local okG, sweep = Try(s.star, "CreateAnimationGroup")
    if okG and sweep then
        local _, fadeIn = Try(sweep, "CreateAnimation", "Alpha")
        local _, move = Try(sweep, "CreateAnimation", "Translation")
        local _, fadeOut = Try(sweep, "CreateAnimation", "Alpha")
        if fadeIn and move and fadeOut then
            Try(fadeIn, "SetFromAlpha", 0); Try(fadeIn, "SetToAlpha", 1); Try(fadeIn, "SetDuration", 0.2)
            Try(fadeIn, "SetStartDelay", 1.4); Try(fadeIn, "SetOrder", 1)
            Try(move, "SetOffset", 145, 0); Try(move, "SetDuration", 1.0)
            Try(move, "SetStartDelay", 1.4); Try(move, "SetOrder", 1)
            Try(fadeOut, "SetFromAlpha", 1); Try(fadeOut, "SetToAlpha", 0); Try(fadeOut, "SetDuration", 0.25)
            Try(fadeOut, "SetStartDelay", 2.15); Try(fadeOut, "SetOrder", 1)
            Try(sweep, "SetLooping", "REPEAT")
            s.sweep = sweep
        end
    end
    r.shine = s
    return s
end

local function SetShine(r, on)
    local s = r.shine
    if not on then
        if s then
            s.glow:Hide(); s.layer:Hide()
            Try(s.pulse, "Stop"); Try(s.sweep, "Stop")
        end
        return
    end
    s = s or BuildShine(r)
    s.glow:Show(); s.layer:Show()
    if s.pulse and not s.pulse:IsPlaying() then Try(s.pulse, "Play") end
    if s.sweep and not s.sweep:IsPlaying() then Try(s.sweep, "Play") end
end

-- The building blocks, for Settings.lua, Minimap.lua and Welcome.lua (1.2.2: split out of this file)
EM.UI = { Make = Make, Text = Text, Button = Button, Input = Input, Check = Check, Try = Try }

-- Chain the shown buttons from the right edge, and give the note column what's left.
local NOTE_X = 356
local function LayoutNote(r, left)
    local x = -6
    for _, b in ipairs({ r.b2, r.b1, r.b0, r.b3 }) do
        if b:IsShown() then
            b:ClearAllPoints()
            b:SetPoint("RIGHT", r, "RIGHT", x, 0)
            x = x - b:GetWidth() - 4
        end
    end
    r.c3:ClearAllPoints()
    r.c3:SetPoint("LEFT", left or NOTE_X, 0)
    r.c3:SetPoint("RIGHT", r, "RIGHT", x - 6, 0)
end

-- ---------------------------------------------------------------------------
-- Refresh
-- ---------------------------------------------------------------------------
local function SetEmpty(msg)
    frame.empty:SetText(msg or "")
    frame.empty:SetShown(msg ~= nil)
end

local function SelectTabVisual(t)
    if t == "LOG" then t = "SET" end   -- the history belongs to Settings
    for i, key in ipairs(TAB_ORDER) do
        local tab = tabs[key]
        if frame.realTabs then
            if key == t then pcall(PanelTemplates_SelectTab, tab) else pcall(PanelTemplates_DeselectTab, tab) end
        else
            if key == t then tab:LockHighlight() else tab:UnlockHighlight() end
        end
        if key == t then frame.selectedTab = i end
    end
end

local function Refresh()
    if not frame or not frame:IsShown() then return end
    DropTarget()   -- the rows may now hold other names
    BuildData()
    local t = state.tab
    local w, b = EM.Counts()
    tabs.W:SetText("|c" .. EM.HEX.W .. "Ethical (" .. w .. ")|r")          -- green, like the list (1.3)
    tabs.B:SetText("|c" .. EM.HEX.B .. "Avoid (" .. b .. ")|r")            -- red
    local _, we, wu = EM.MarketList("water")
    local _, pe, pu = EM.MarketList("portal")
    tabs.WATER:SetText(EM.IconText(EM.ICON.W, 14) .. " Selling Water (" .. (we + wu) .. ")")   -- Conjured Crystal Water
    tabs.PORT:SetText(EM.IconText(EM.ICON.portal, 14) .. " Selling Portals (" .. (pe + pu) .. ")")
    if frame.realTabs then
        for _, key in ipairs(TAB_ORDER) do pcall(PanelTemplates_TabResize, tabs[key], 0) end
    end
    SelectTabVisual(t)

    local _, guild = EM.Store()
    local sync = EM.sync.lastAt and ("Last sync with " .. EM.sync.lastWith .. ", " .. EM.Ago(EM.sync.lastAt) .. ".")
        or (IsInGuild() and "No sync yet this session." or "Not in a guild: the lists stay on this PC.")
    if EM.GuildName() then frame.guild:SetText("<" .. guild .. ">")
    elseif IsInGuild() then frame.guild:SetText("<Guild loading...>")
    else frame.guild:SetText("No guild") end
    -- 1.3: guildies with the addon, beside the guild name
    if EM.GuildName() then
        local total, online = EM.AddonUsers()
        frame.users:SetText(EM.IconText(EM.ICON.addon, 14) .. " |cffffffff" .. total .. "|r with the addon, |cff1eff00" ..
            online .. " online|r")
        frame.usersHit:SetWidth(frame.users:GetStringWidth() + 4)
        frame.users:Show(); frame.usersHit:Show()
    else
        frame.users:Hide(); frame.usersHit:Hide()
    end
    frame.status:SetText(sync)

    local isList = t == "W" or t == "B"
    local isSet = t == "SET"
    local isTop = t == "TOP"           -- 1.3: the Scores tab is a page of its own, like Settings
    local isPage = isSet or isTop
    frame.search:SetShown(isList)
    frame.form:SetShown(isList)
    frame.ruleText:SetText(EM.IconText(EM.ICON.W) .. " |cff1eff00Ethical|r: water " .. EM.WATER_LIMIT .. ", portals " ..
        EM.PORTAL_LIMIT .. "    " .. EM.IconText(EM.ICON.B) .. " Higher: |cffff3333Avoid|r")
    frame.settings:SetShown(not isList and not isSet)
    frame.orgText:SetShown(t == "NEAR" or isTop or MARKET[t] ~= nil)
    -- the Settings tab swaps the list for its own page, and the credit sits under it
    frame.page:SetShown(isSet)
    frame.credit:SetShown(isSet)
    frame.board:SetShown(isTop)
    frame.listRef:SetShown(not isPage)
    frame.rule:SetShown(not isPage)
    for _, h in ipairs({ frame.h1, frame.h2, frame.h3, frame.h4 }) do h:SetShown(not isPage) end
    if isSet then EM.RefreshSettings() end
    if isTop then EM.RefreshBoard() end

    frame.h3:ClearAllPoints()
    frame.h3:SetPoint("BOTTOMLEFT", frame.listRef, "TOPLEFT", t == "LOG" and 270 or NOTE_X, 6)
    if t == "LOG" then
        frame.h1:SetText("Who"); frame.h2:SetText("When"); frame.h4:SetText(""); frame.h3:SetText("Change")
    elseif MARKET[t] then
        frame.h1:SetText("Name"); frame.h2:SetText("Asking"); frame.h4:SetText("Saved price")
        frame.h3:SetText(t == "PORT" and "Destinations and advert" or "Advert")
    elseif t == "NEAR" then
        frame.h1:SetText("Name"); frame.h2:SetText("Water"); frame.h4:SetText("Portal"); frame.h3:SetText("Seen")
    else
        frame.h1:SetText("Name"); frame.h2:SetText("Water"); frame.h4:SetText("Portal")
        frame.h3:SetText(t == "W" and "Status and note" or "Note")
    end
    frame.refreshBtn:SetShown(MARKET[t] ~= nil)
    frame.backBtn:SetShown(t == "LOG")

    local mage = MageColor()
    for i = 1, ROWS do
        local r, d = rows[i], state.data[i + state.offset]
        r.data = d
        r:SetShown(d ~= nil)
        SetShine(r, d ~= nil and MARKET[t] ~= nil and d.free == true and EM.db.settings.shine ~= false)
        if d then
            -- every row starts as a regular one; the divider below turns itself into a line
            r.line:Hide()
            r:SetHeight(ROW_H)
            r:EnableMouse(true)
            if r.stripe then r.stripe:Show() end
            if d.divider then
                r.star:Hide(); r.icon:Hide()
                r.c1:SetText(""); r.c2:SetText(""); r.c3:SetText(""); r.c4:SetText("")
                r.b0:Hide(); r.b1:Hide(); r.b2:Hide(); r.b3:Hide()
                if r.stripe then r.stripe:Hide() end
                r:SetHeight(DIVIDER_H)
                r:EnableMouse(false)
                r.line:Show()
            elseif MARKET[t] then
                local kind, e, ad = MARKET[t], d.e, d.ad
                r.star:Hide()
                if d.listed and e.st then r.icon:SetTexture(EM.STAR_ICON)
                elseif d.listed then r.icon:SetTexture(EM.ICON.W)
                else r.icon:SetTexture("Interface\\Icons\\INV_Misc_QuestionMark") end
                r.icon:Show()
                r.c1:SetText(e.n .. (d.listed and EM.MedalText(e.n, 14) or ""))
                local nc = (d.listed or d.free) and mage or C.grey
                r.c1:SetTextColor(nc[1], nc[2], nc[3])
                local over = EM.AdOverLimit(kind, ad.cp, ad.q)
                local per = (kind == "water" and ad.q) and ("/" .. ad.q) or ""
                r.c2:SetText(over and ("|cffff3333" .. EM.AdPriceInput(ad.cp) .. per .. "|r") or (EM.AdPriceText(ad.cp) .. per))
                if d.listed then
                    r.c4:SetText(EM.PriceText(kind == "water" and e.p or e.pp))
                else
                    r.c4:SetText("|cff9d9d9dNot listed|r")
                end
                local dest = (kind == "portal" and type(ad.dest) == "table" and #ad.dest > 0)
                    and ("|cffffd100To " .. table.concat(ad.dest, ", ") .. ".|r ") or ""
                r.c3:SetText((over and "|cffff3333Over the limit: Avoid.|r " or "") .. dest ..
                    "|cffffffff" .. EM.Ago(ad.at) .. "|r  " .. (ad.msg or ""))
                r.c3:SetTextColor(C.grey[1], C.grey[2], C.grey[3])
                r.b0:Hide(); r.b2:Hide(); r.b3:Show()
                local whisperTo = d.who or e.n
                r.b3:SetScript("OnClick", function() EM.WhisperLink(e, whisperTo) end)
                r.b1:SetShown(not d.listed)
                r.b1:SetText("Add")
                r.b1:SetScript("OnClick", function()
                    local wp = kind == "water" and EM.AdPriceInput(ad.cp) or ""
                    if wp ~= "" and ad.q and type(ad.cp) == "number" then wp = wp .. " for " .. ad.q end
                    local pp = kind == "portal" and EM.AdPriceInput(ad.cp) or ""
                    EM.OpenEditor(e.n, EM.ListForPrices(wp, pp) or "W", { price = wp, portal = pp, quote = EM.AdvertNote(ad) })
                end)
                LayoutNote(r)
            elseif t == "LOG" then
                r.star:Hide()
                r.icon:SetTexture(EM.ICON[d.to] or nil)
                r.icon:SetShown(EM.ICON[d.to] ~= nil)
                r.c1:SetText(d.by or "?"); r.c1:SetTextColor(C.gold[1], C.gold[2], C.gold[3])
                r.c2:SetText(EM.Ago(d.at)); r.c4:SetText(""); r.c3:SetText(LogText(d))
                r.c3:SetTextColor(1, 1, 1)
                r.b0:Hide(); r.b1:Hide(); r.b3:Hide()
                r.b2:SetShown(EM.CanUndo(d)); r.b2:SetText("Undo")
                r.b2:SetScript("OnClick", function()
                    local ok, err = EM.Undo(d)
                    EM.Print(ok and ("Undone: " .. d.n .. " is " .. (ok.l == "X" and "off both lists" or ("back on " .. EM.LIST_NAME[ok.l])) .. ".") or err)
                end)
                LayoutNote(r, 270)
            else
                local e = d.e or d
                if t == "W" then
                    r.icon:Hide()
                    r.star.entry = e
                    r.star.tex:SetDesaturated(not e.st)
                    r.star.tex:SetAlpha(e.st and 1 or 0.35)
                    r.star:Show()
                    r.c1:SetText(e.n .. EM.MedalText(e.n, 14))
                else
                    r.star:Hide()
                    r.icon:SetTexture(EM.ICON[e.l]); r.icon:Show()
                    r.c1:SetText(e.n .. ((e.st and e.l == "W") and (" " .. EM.StarText(14)) or ""))
                end
                r.c1:SetTextColor(mage[1], mage[2], mage[3])
                r.c2:SetText(EM.PriceText(e.p))
                r.c4:SetText(EM.PriceText(e.pp))
                if t == "NEAR" then
                    r.c3:SetText((d.zone or "Unknown zone") .. ", " .. EM.Ago(d.near))
                    local c = d.here and C.white or C.grey
                    r.c3:SetTextColor(c[1], c[2], c[3])
                elseif t == "W" then
                    -- "Online, in Orgrimmar 3 min ago. note" / the note alone when there's no recent sign of them
                    local id = EM.Id(e.n)
                    local st = EM.OnlineState(id)
                    local wh = EM.where[id]
                    local parts = {}
                    if st == "online" then parts[1] = "|cff1eff00Online|r" end
                    if wh and time() - wh.at <= EM.WHERE_FOR then
                        parts[#parts + 1] = "in |cffffffff" .. wh.zone .. "|r " .. EM.Ago(wh.at)
                    end
                    local trades = EM.TradeCount(e.n)
                    if trades > 0 then
                        parts[#parts + 1] = (EM.TradeRank(e.n) and "|cffffd100" or "|cffffffff") .. trades ..
                            (trades == 1 and " trade" or " trades") .. "|r"
                    end
                    local status = table.concat(parts, ", ")
                    local note = e.t or ""
                    r.c3:SetText(status .. ((status ~= "" and note ~= "") and ". " or "") .. note)
                    r.c3:SetTextColor(C.grey[1], C.grey[2], C.grey[3])
                else
                    r.c3:SetText(e.t or ""); r.c3:SetTextColor(C.grey[1], C.grey[2], C.grey[3])
                end
                -- Whisper puts a clickable name in chat; the game opens the whisper from that click (EM.WhisperLink)
                local whisperTo = d.who or e.n
                r.b3:SetScript("OnClick", function() EM.WhisperLink(e, whisperTo) end)
                if t == "NEAR" then
                    r.b0:Hide(); r.b1:Hide(); r.b2:Hide(); r.b3:Show()
                    LayoutNote(r)
                else
                    r.b1:Show(); r.b1:SetText("Edit"); r.b2:Show(); r.b2:SetText("Remove")
                    -- Ethical tab: Where? and Whisper on every row (there's no online check to hide them by)
                    r.b0:SetShown(t == "W")
                    r.b3:SetShown(t == "W")
                    r.b0:SetEnabled(not EM.WhereBusy())
                    r.b0:SetScript("OnClick", function()
                        local ok, err = EM.WhereIs(e)
                        if not ok then EM.Print(err) end
                    end)
                    r.b1:SetScript("OnClick", function() EM.OpenEditor(e.n, e.l) end)
                    r.b2:SetScript("OnClick", function()
                        local ok, err = EM.Set(e.n, "X")
                        EM.Print(ok and (e.n .. " removed from " .. EM.LIST_NAME[e.l] .. ".") or err)
                    end)
                    LayoutNote(r)
                end
            end
        end
    end

    -- stack the rows: each one starts where the last ended, so the divider line takes only its own height
    local y = 0
    for i = 1, ROWS do
        local r = rows[i]
        r:ClearAllPoints()
        r:SetPoint("TOPLEFT", 0, -y)
        r:SetPoint("TOPRIGHT", 0, -y)
        if r:IsShown() then y = y + r:GetHeight() end
    end

    -- the scroll bar: thumb size = the share of rows on screen, position = how far down we are
    local total, max = #state.data, math.max(0, #state.data - ROWS)
    if isPage or max == 0 then
        frame.bar:Hide()
    else
        frame.bar:Show()
        local h = ROWS * ROW_H
        local th = math.max(18, math.floor(h * ROWS / total))
        frame.bar.thumb:SetHeight(th)
        frame.bar.thumb:ClearAllPoints()
        frame.bar.thumb:SetPoint("TOPLEFT", frame.bar, "TOPLEFT", 0, -math.floor((h - th) * state.offset / max + 0.5))
    end

    if t == "NEAR" then
        local here = 0
        for _, d in ipairs(state.data) do if d.here then here = here + 1 end end
        local mins = math.floor(EM.NEAR_FOR / 60)
        frame.orgText:SetText(#state.data == 0
            and ("Ethical mages you target, mouse over or see a nameplate for show up here for " .. mins .. " minutes. Friendly nameplates (Shift+V) pick them up without mousing over.")
            or (("%d Ethical mage%s seen in the last %d minutes, %d in your zone. Click a name to target them."):format(
                #state.data, #state.data == 1 and "" or "s", mins, here)))
        SetEmpty(#state.data == 0 and ("No Ethical mages seen in the last " .. mins .. " minutes.") or nil)
    elseif MARKET[t] then
        local what = MARKET[t] == "water" and "water" or "portals"
        local mins = math.floor(EM.AD_FOR / 60)
        local chans = {}
        for _, c in ipairs({ "Trade", "General", "Services", "Yell" }) do
            if EM.db.settings["chan" .. c] ~= false then chans[#chans + 1] = c end
        end
        local where = #chans == 0 and "chat (every channel is turned off in Settings)"
            or (#chans == 1 and chans[1]) or (table.concat(chans, ", ", 1, #chans - 1) .. " or " .. chans[#chans])
        frame.orgText:SetText(EM.GoingRateText(MARKET[t]) .. "\n" .. "Mages advertising " .. what .. " in " .. where .. " in the last " ..
            mins .. " minutes. Ethical mages come first; mages below the line aren't on a list yet (check their price, then click Add). Avoid mages are never shown. A red price is over the price limit (" ..
            EM.LIMIT_TEXT .. "). Click a name to target them.")
        SetEmpty(#state.data == 0 and ("No one has advertised " .. what .. " in the last " .. mins ..
            " minutes.\nAdverts show up here when you see them in chat.") or nil)
    elseif isTop then
        frame.orgText:SetText("Every finished trade with a mage counts: they gave you water, or you paid for a portal or a tip. " ..
            "Gold spent counts only what was paid to mages on Ethical at the time. Each guildie counts their own trades and " ..
            "shares them with the guild (on 1.3 or newer). The top three mages get a gold, silver or copper coin by their name.")
        SetEmpty(nil)
    elseif isSet then
        SetEmpty(nil)
    elseif #state.data == 0 then
        if t == "LOG" then SetEmpty("No changes yet. Adds, edits and removals from you and the guild show up here.")
        elseif state.search ~= "" then SetEmpty('No names match "' .. state.search .. '".')
        else
            SetEmpty("No one on the " .. EM.LIST_NAME[t] .. " list yet.\nAdd a name below, or right-click a player and pick Ethical Mages.")
        end
    else
        SetEmpty(nil)
    end
end
EM.Refresh = Refresh

-- ---------------------------------------------------------------------------
-- The form
-- ---------------------------------------------------------------------------
local function FormMsg(text, bad)
    local c = bad and C.B or C.grey
    frame.formMsg:SetTextColor(c[1], c[2], c[3])
    frame.formMsg:SetText(text)
end

local function Save(list)
    local note = inputs.note:GetText()
    local q = state.quote
    if q and note == "" and EM.Id(EM.PlayerKey(inputs.name:GetText())) == q.id
        and (list == "B" or EM.ListForPrices(inputs.price:GetText(), inputs.portal:GetText()) == "B") then
        note = q.text
    end
    local e, err, ruled = EM.Set(inputs.name:GetText(), list, inputs.price:GetText(), note,
        inputs.portal:GetText(), frame.starCheck:GetChecked() and true or false)
    if not e then FormMsg(err, true); return end
    PlaySound(SOUNDKIT and SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON or 856)
    FormMsg(EM.SavedText(e, ruled))
    state.quote = nil
    for _, i in pairs(inputs) do i:SetText(""); i:ClearFocus() end
    frame.starCheck:SetChecked(false)
    state.tab = e.l
    Refresh()
end

local function UseTarget()
    local key = EM.UnitKey("target")
    if not key then FormMsg("Target a player first.", true); return end
    inputs.name:SetText(key)
    inputs.price:SetFocus()
end

-- ---------------------------------------------------------------------------
-- Build the window
-- ---------------------------------------------------------------------------
local function SelectTab(t)
    if PlaySound then pcall(PlaySound, SOUNDKIT and SOUNDKIT.IG_CHARACTER_INFO_TAB or 841) end
    state.tab, state.offset = t, 0
    Refresh()
end

local function SetupChrome()
    if frame.SetTitle then pcall(frame.SetTitle, frame, "Ethical Mages")
    else
        local tt = frame.TitleText or (frame.TitleContainer and frame.TitleContainer.TitleText)
        if tt then tt:SetText("Ethical Mages") end
    end
    if frame.SetPortraitToAsset then
        pcall(frame.SetPortraitToAsset, frame, EM.ICON.addon)
    else
        local p = frame.portrait or (frame.PortraitContainer and frame.PortraitContainer.portrait)
        if p then
            if SetPortraitToTexture then pcall(SetPortraitToTexture, p, EM.ICON.addon) else p:SetTexture(EM.ICON.addon) end
        end
    end
    if ButtonFrameTemplate_HideButtonBar then pcall(ButtonFrameTemplate_HideButtonBar, frame) end
    if frame.Inset then
        frame.Inset:ClearAllPoints()
        frame.Inset:SetPoint("TOPLEFT", 4, -62)
        frame.Inset:SetPoint("BOTTOMRIGHT", -6, 104)
    end
end

local function BuildTabs()
    local prev
    for i, key in ipairs(TAB_ORDER) do
        local label = ({ W = "Ethical", B = "Avoid", WATER = "Selling Water", PORT = "Selling Portals",
            NEAR = "Seen Nearby", TOP = "Scores", LOG = "Changes", SET = "Settings" })[key]
        local ok, tab = pcall(CreateFrame, "Button", "EthicalMagesFrameTab" .. i, frame, "PanelTabButtonTemplate")
        if not ok or not tab then
            tab = Button(frame, label, 110, 24)
            frame.realTabs = false
        else
            frame.realTabs = frame.realTabs ~= false
            tab:SetText(label)
        end
        tab:SetID(i)
        tab:SetScript("OnClick", function() SelectTab(key) end)
        if prev then tab:SetPoint("LEFT", prev, "RIGHT", frame.realTabs and 0 or 4, 0)
        else tab:SetPoint("TOPLEFT", frame, "BOTTOMLEFT", 12, frame.realTabs and 2 or -2) end
        tabs[key], prev = tab, tab
    end
    frame.Tabs = {}
    for i, key in ipairs(TAB_ORDER) do frame.Tabs[i] = tabs[key] end
    frame.numTabs = #TAB_ORDER
    if frame.realTabs and PanelTemplates_SetNumTabs then pcall(PanelTemplates_SetNumTabs, frame, #TAB_ORDER) end
end

local function Build()
    frame = Make("Frame", "EthicalMagesFrame", UIParent, "ButtonFrameTemplate")
    frame:SetSize(W, H)
    frame:SetFrameStrata("HIGH")
    frame:SetToplevel(true)
    frame:SetClampedToScreen(true)
    frame:SetMovable(true)
    frame:EnableMouse(true)
    frame:RegisterForDrag("LeftButton")
    frame:SetScript("OnDragStart", frame.StartMoving)
    frame:SetScript("OnDragStop", function()
        frame:StopMovingOrSizing()
        local p, _, rp, x, y = frame:GetPoint()
        EM.db.ui.pos = { p, rp, x, y }
    end)
    local pos = EM.db.ui.pos
    if pos then frame:SetPoint(pos[1], UIParent, pos[2], pos[3], pos[4]) else frame:SetPoint("CENTER") end
    tinsert(UISpecialFrames, "EthicalMagesFrame")
    frame:SetScript("OnShow", function()
        if PlaySound then pcall(PlaySound, SOUNDKIT and SOUNDKIT.IG_CHARACTER_INFO_OPEN or 839) end
        Refresh()
    end)
    frame:SetScript("OnHide", function()
        DropTarget()
        if PlaySound then pcall(PlaySound, SOUNDKIT and SOUNDKIT.IG_CHARACTER_INFO_CLOSE or 840) end
    end)
    SetupChrome()

    -- the strip under the title, beside the portrait: guild and sync on the left, search on the right
    frame.guild = Text(frame, "GameFontNormal", C.W)
    frame.guild:SetPoint("TOPLEFT", 66, -32)
    frame.users = Text(frame, "GameFontHighlightSmall", C.grey)
    frame.users:SetPoint("LEFT", frame.guild, "RIGHT", 10, 0)
    -- hover: who's online with it
    frame.usersHit = CreateFrame("Frame", nil, frame)
    frame.usersHit:SetPoint("LEFT", frame.users, "LEFT", -2, 0)
    frame.usersHit:SetHeight(18)
    frame.usersHit:EnableMouse(true)
    frame.usersHit:SetScript("OnEnter", function(self)
        local total, online, names = EM.AddonUsers()
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
        GameTooltip:AddLine("Guildies with Ethical Mages", 1, 1, 1)
        GameTooltip:AddLine(total .. " heard from in the last " .. EM.USERS_DAYS .. " days, " .. online .. " online now.", C.grey[1], C.grey[2], C.grey[3], true)
        for i, n in ipairs(names) do
            if i > 25 then GameTooltip:AddLine("and " .. (#names - 25) .. " more", C.grey[1], C.grey[2], C.grey[3]); break end
            GameTooltip:AddLine(n, C.W[1], C.W[2], C.W[3])
        end
        GameTooltip:Show()
    end)
    frame.usersHit:SetScript("OnLeave", function() GameTooltip:Hide() end)
    frame.status = Text(frame, "GameFontHighlightSmall", C.grey)
    frame.status:SetPoint("TOPLEFT", 66, -48)
    frame.status:SetWidth(250)

    frame.search = Make("EditBox", nil, frame, "SearchBoxTemplate")
    frame.search:SetSize(190, 20)
    frame.search:SetPoint("TOPRIGHT", -14, -34)
    frame.search:SetAutoFocus(false)
    -- Selling tabs: clear stale adverts and adverts from mages now on Avoid, then redraw
    frame.refreshBtn = Button(frame, "Refresh", 110, 22, function()
        local n = EM.ClearAdverts()
        if PlaySound then pcall(PlaySound, SOUNDKIT and SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON or 856) end
        EM.Print(n > 0 and ("Cleared " .. n .. " stale or Avoid advert" .. (n == 1 and "" or "s") .. ".") or "Selling lists are up to date.")
        Refresh()
    end)
    frame.refreshBtn:SetPoint("TOPRIGHT", -14, -34)
    frame.refreshBtn:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
        GameTooltip:AddLine("Refresh", 1, 1, 1)
        GameTooltip:AddLine("Clears adverts older than 5 minutes and mages now on Avoid.", nil, nil, nil, true)
        GameTooltip:Show()
    end)
    frame.refreshBtn:SetScript("OnLeave", function() GameTooltip:Hide() end)
    -- the history's way back to Settings (1.3), in the same spot
    frame.backBtn = Button(frame, "Back to Settings", 130, 22, function() SelectTab("SET") end)
    frame.backBtn:SetPoint("TOPRIGHT", -14, -34)
    frame.backBtn:Hide()
    frame.search:HookScript("OnTextChanged", function(self)
        state.search, state.offset = self:GetText() or "", 0
        Refresh()
    end)


    -- the list, inside the inset
    local holder = frame.Inset or frame
    local list = CreateFrame("Frame", nil, holder)
    list:SetPoint("TOPLEFT", 4, -26)
    list:SetPoint("TOPRIGHT", -16, -26)   -- room on the right for the scroll bar (1.2.2)
    list:SetHeight(ROWS * ROW_H)
    frame.h1 = Text(holder, "GameFontNormalSmall"); frame.h1:SetPoint("BOTTOMLEFT", list, "TOPLEFT", 30, 6)
    frame.h2 = Text(holder, "GameFontNormalSmall"); frame.h2:SetPoint("BOTTOMLEFT", list, "TOPLEFT", 186, 6)
    frame.h4 = Text(holder, "GameFontNormalSmall"); frame.h4:SetPoint("BOTTOMLEFT", list, "TOPLEFT", 270, 6)
    frame.h3 = Text(holder, "GameFontNormalSmall"); frame.h3:SetPoint("BOTTOMLEFT", list, "TOPLEFT", NOTE_X, 6)
    frame.listRef = list
    local rule = holder:CreateTexture(nil, "ARTWORK")
    frame.rule = rule
    rule:SetColorTexture(C.gold[1], C.gold[2], C.gold[3], 0.35)
    rule:SetPoint("BOTTOMLEFT", list, "TOPLEFT", 4, 2); rule:SetPoint("BOTTOMRIGHT", list, "TOPRIGHT", -4, 2); rule:SetHeight(1)
    for i = 1, ROWS do rows[i] = MakeRow(list, i) end
    local function Wheel(_, delta)
        local max = math.max(0, #state.data - ROWS)
        state.offset = math.min(max, math.max(0, state.offset - delta * 3))
        Refresh()
    end
    list:EnableMouseWheel(true)
    list:SetScript("OnMouseWheel", Wheel)

    -- a slim scroll bar right of the list (1.2.2): shown only when there are more rows than fit. Drag the
    -- thumb, click the track to jump, or use the mouse wheel anywhere on the list.
    local bar = CreateFrame("Frame", nil, holder)
    bar:SetPoint("TOPLEFT", list, "TOPRIGHT", 5, 0)
    bar:SetPoint("BOTTOMLEFT", list, "BOTTOMRIGHT", 5, 0)
    bar:SetWidth(6)
    bar.track = bar:CreateTexture(nil, "BACKGROUND")
    bar.track:SetAllPoints(bar)
    bar.track:SetColorTexture(1, 1, 1, 0.08)
    bar.thumb = bar:CreateTexture(nil, "ARTWORK")
    bar.thumb:SetWidth(6)
    bar.thumb:SetColorTexture(C.gold[1], C.gold[2], C.gold[3], 0.75)
    bar:EnableMouse(true)
    bar:EnableMouseWheel(true)
    bar:SetScript("OnMouseWheel", Wheel)
    local function DragTo()
        local max = math.max(0, #state.data - ROWS)
        local h, top = bar:GetHeight(), bar:GetTop()
        if max == 0 or not h or not top or h <= 0 then return end
        local _, cy = GetCursorPosition()
        cy = cy / bar:GetEffectiveScale()
        local th = bar.thumb:GetHeight()
        local frac = (top - cy - th / 2) / math.max(1, h - th)
        local want = math.floor(math.min(1, math.max(0, frac)) * max + 0.5)
        if want ~= state.offset then state.offset = want; Refresh() end
    end
    bar:SetScript("OnMouseDown", function(self)
        DragTo()
        self:SetScript("OnUpdate", DragTo)
    end)
    bar:SetScript("OnMouseUp", function(self) self:SetScript("OnUpdate", nil) end)
    bar:SetScript("OnHide", function(self) self:SetScript("OnUpdate", nil) end)
    frame.bar = bar
    frame.empty = Text(list, "GameFontHighlight", C.grey, "CENTER")
    frame.empty:SetPoint("TOPLEFT", 30, -60); frame.empty:SetPoint("TOPRIGHT", -30, -60)
    frame.empty:SetWordWrap(true)

    -- add / edit form (Ethical and Avoid tabs), under the inset
    local form = CreateFrame("Frame", nil, frame)
    form:SetPoint("BOTTOMLEFT", 12, 10); form:SetPoint("BOTTOMRIGHT", -12, 10); form:SetHeight(88)
    frame.form = form
    local function Label(s, xOff)
        local l = Text(form, "GameFontNormalSmall")
        l:SetPoint("TOPLEFT", xOff, -2)
        l:SetText(s)
    end
    Label("Name", 0); Label("Water", 166); Label("Portal", 264); Label("Note", 362)
    frame.ruleText = Text(form, "GameFontHighlightSmall", C.grey, "RIGHT")
    frame.ruleText:SetPoint("TOPRIGHT", 0, -2)
    inputs.name = Input(form, 150, EM.MAX_NAME, "First Last")
    inputs.name:SetPoint("TOPLEFT", 6, -18)
    inputs.price = Input(form, 86, EM.MAX_PRICE, "1g for 120")
    inputs.price:SetPoint("TOPLEFT", 172, -18)
    inputs.portal = Input(form, 86, EM.MAX_PRICE, "free, 50s")
    inputs.portal:SetPoint("TOPLEFT", 270, -18)
    inputs.note = Input(form, W - 24 - 374, EM.MAX_NOTE, "where to find them, what happened")
    inputs.note:SetPoint("TOPLEFT", 368, -18)
    local order = { inputs.name, inputs.price, inputs.portal, inputs.note }
    for i, box in ipairs(order) do
        box:SetScript("OnTabPressed", function()
            order[(IsShiftKeyDown() and (i - 2) or i) % #order + 1]:SetFocus()
        end)
        box:SetScript("OnEnterPressed", function() Save(state.tab == "B" and "B" or "W") end)
    end
    local tgt = Button(form, "Use Target", 100, 24, UseTarget)
    tgt:SetPoint("TOPLEFT", 0, -46)
    local sw = Button(form, "Save to Ethical", 130, 24, function() Save("W") end)
    sw:SetPoint("LEFT", tgt, "RIGHT", 6, 0)
    local sb = Button(form, "Save to Avoid", 120, 24, function() Save("B") end)
    sb:SetPoint("LEFT", sw, "RIGHT", 6, 0)
    frame.starCheck = Check(form, EM.StarText(14) .. " Gold star (guild favourite)", function(self)
        PlaySound(self:GetChecked() and 856 or 857)
    end)
    frame.starCheck:SetPoint("LEFT", sb, "RIGHT", 10, 0)
    frame.formMsg = Text(form, "GameFontHighlightSmall", C.grey)
    frame.formMsg:SetPoint("LEFT", sb, "RIGHT", 210, 0)
    frame.formMsg:SetPoint("RIGHT")

    -- info strip under the list (Selling, Seen Nearby and Changes tabs)
    local set = CreateFrame("Frame", nil, frame)
    set:SetPoint("BOTTOMLEFT", 12, 10); set:SetPoint("BOTTOMRIGHT", -12, 10); set:SetHeight(88)
    frame.settings = set
    frame.orgText = Text(set, "GameFontHighlightSmall", C.white)
    frame.orgText:SetPoint("TOPLEFT", 0, -4); frame.orgText:SetPoint("TOPRIGHT", 0, -4)
    frame.orgText:SetWordWrap(true)

    EM.BuildSettingsPage(frame, holder)
    EM.BuildBoardPage(frame, holder)

    BuildTabs()
    frame:Hide()
end

-- ---------------------------------------------------------------------------
-- Public
-- ---------------------------------------------------------------------------
function EM.Toggle(tab)
    if not frame then Build() end
    if tab then state.tab, state.offset = tab, 0 end
    if frame:IsShown() and not tab then frame:Hide() else frame:Show(); Refresh() end
end

--- Open the form for a name, filled in from its entry when there is one. fill: { price = "...",
--- portal = "..." } to start from other prices (the trade prompt's Edit First, the marketplace's Add).
--- fill.quote: the advert as a note, used if the name is saved to Avoid with the note left empty (1.3).
function EM.OpenEditor(name, list, fill)
    if not frame then Build() end
    local qid = EM.Id(EM.PlayerKey(name))
    state.quote = (fill and fill.quote and qid) and { id = qid, text = fill.quote } or nil
    state.tab, state.offset = (list == "B") and "B" or "W", 0
    frame:Show()
    local e = EM.Get(name)
    inputs.name:SetText(EM.PlayerKey(name) or "")
    inputs.price:SetText((fill and fill.price) or (e and e.p) or "")
    inputs.portal:SetText((fill and fill.portal) or (e and e.pp) or "")
    local note = e and e.t or ""
    if state.quote and list == "B" and AutoNote(note) then note = state.quote.text end
    inputs.note:SetText(note)
    frame.starCheck:SetChecked(e and e.st and true or false)
    frame.formMsg:SetText("")
    Refresh()
    inputs.price:SetFocus()
end

function EthicalMages_OnCompartmentClick() EM.Toggle() end

function EM.WindowShown() return frame ~= nil and frame:IsShown() end

EM.OnChange(Refresh)

-- ---------------------------------------------------------------------------
-- Slash commands
-- ---------------------------------------------------------------------------
local HELP = {
    "/em - open the window",
    "/em ethical First Last, price, note - add or update (no name: your target)",
    "/em avoid First Last, price, note - add to Avoid (no name: your target)",
    "/em remove First Last - take a name off both lists",
    "/em star First Last - give or take away a gold star (no name: your target)",
    "/em check First Last - which list a name is on",
    "/em nearby - Ethical mages seen in the last 15 minutes",
    "/em water | portals - mages advertising in chat in the last 5 minutes",
    "/em settings - options, guild sync, backups and starter lists",
    "/em welcome - show the welcome message again",
    "/em backups - the daily backups of the lists (last 7 days)",
    "/em restore N - put the lists back as they were in backup N",
    "/em sync - ask the guild for updates",
    "/em tooltip | warn - turn tooltip tags or the group warning on or off",
    "/em minimap - show or hide the minimap button",
}

local function SlashAdd(list, rest)
    local name, price, note = strsplit(",", rest or "", 3)
    name = name and strtrim(name) or ""
    if name == "" then
        local key = EM.UnitKey("target")
        if not key then EM.Print("Give a name or target a player."); return end
        if not price then EM.OpenEditor(key, list); return end
        name = key
    end
    local e, err, ruled = EM.Set(name, list, price and strtrim(price) or "", note and strtrim(note) or "")
    EM.Print(e and EM.SavedText(e, ruled) or err)
end

SLASH_ETHICALMAGES1, SLASH_ETHICALMAGES2 = "/em", "/ethicalmages"
SlashCmdList.ETHICALMAGES = function(msg)
    msg = strtrim(msg or "")
    local cmd, rest = msg:match("^(%S+)%s*(.-)$")
    cmd = cmd and cmd:lower() or ""
    if cmd == "" then EM.Toggle()
    elseif cmd == "ethical" or cmd == "white" or cmd == "add" then SlashAdd("W", rest)
    elseif cmd == "avoid" or cmd == "black" then SlashAdd("B", rest)
    elseif cmd == "remove" or cmd == "rm" then
        local name = rest ~= "" and rest or EM.UnitKey("target")
        local ok, err = EM.Set(name, "X")
        EM.Print(ok and (ok.n .. " removed.") or err)
    elseif cmd == "star" then
        local name = rest ~= "" and rest or EM.UnitKey("target")
        local e = name and EM.Get(name)
        if not e then EM.Print((EM.PlayerKey(name) or "That name") .. " is not on either list."); return end
        local ok, err = EM.SetStar(e.n, not e.st)
        EM.Print(ok and (e.n .. (ok.st and " has a gold star." or " no longer has a gold star.")) or err)
    elseif cmd == "check" then
        local name = rest ~= "" and rest or EM.UnitKey("target")
        local e = name and EM.Get(name)
        if e then
            EM.Print("|c" .. EM.HEX.mage .. e.n .. "|r: " .. EM.RichLabel(e) .. (e.t ~= "" and (". " .. e.t) or "") ..
                ". Last change by " .. e.b .. ", " .. EM.Ago(e.ts) .. ".")
        else
            EM.Print((EM.PlayerKey(name) or "That name") .. " is not on either list.")
        end
    elseif cmd == "nearby" or cmd == "near" or cmd == "org" then
        EM.Toggle("NEAR")
    elseif cmd == "water" or cmd == "market" or cmd == "selling" then
        EM.Toggle("WATER")
    elseif cmd == "portals" or cmd == "portal" or cmd == "ports" then
        EM.Toggle("PORT")
    elseif cmd == "history" or cmd == "changes" or cmd == "log" then
        EM.Toggle("LOG")
    elseif cmd == "scores" or cmd == "top" or cmd == "leaderboard" then
        EM.Toggle("TOP")
    elseif cmd == "settings" or cmd == "options" or cmd == "config" then
        EM.Toggle("SET")
    elseif cmd == "backups" or cmd == "backup" then
        local list = EM.BackupList()
        if #list == 0 then EM.Print("No backups yet. One is taken each day you log in."); return end
        for i, b in ipairs(list) do EM.Print(("%d. %s: %d name%s"):format(i, EM.BackupDays(b), b.count, b.count == 1 and "" or "s")) end
        EM.Print("Type /em restore N to see what restoring one would change.")
    elseif cmd == "restore" then
        local n, confirm = rest:match("^(%d+)%s*(%a*)")
        n = tonumber(n)
        if not n then EM.Print("Type /em restore N, where N is a number from /em backups."); return end
        if confirm:lower() == "confirm" then
            local done, err, day = EM.Restore(n)
            if not done then EM.Print(err)
            elseif done == 0 then EM.Print("The lists already match the backup from " .. day .. ". Nothing changed.")
            else EM.Print(("Restored the backup from %s: %d name%s changed and sent to the guild."):format(day, done, done == 1 and "" or "s")) end
        else
            local plan, c, day = EM.RestorePlan(n)
            if not plan then EM.Print(c); return end
            if #plan == 0 then EM.Print("The lists already match the backup from " .. day .. "."); return end
            EM.Print(("Restoring the backup from %s puts back %d name%s, changes %d, and removes %d added since. It changes the lists for the whole guild."):format(
                day, c.back, c.back == 1 and "" or "s", c.edited, c.removed))
            EM.Print("Type /em restore " .. n .. " confirm to do it.")
        end
    elseif cmd == "online" then
        EM.Toggle("W")
    elseif cmd == "sync" then EM.Ask(true)
    elseif cmd == "welcome" or cmd == "intro" then
        EM.ShowWelcome(true)
    elseif cmd == "minimap" then
        EM.db.settings.minimap = not EM.db.settings.minimap
        EM.UpdateMinimapButton()
        EM.Print("The minimap button is now " .. (EM.db.settings.minimap and "on" or "off") .. ".")
        if EM.RefreshSettings then EM.RefreshSettings() end
    elseif cmd == "tooltip" or cmd == "warn" then
        local key = cmd == "warn" and "groupWarn" or cmd
        EM.db.settings[key] = not EM.db.settings[key]
        EM.Print(cmd .. " is now " .. (EM.db.settings[key] and "on" or "off") .. ".")
    else
        for _, line in ipairs(HELP) do EM.Print(line) end
    end
end

-- ---------------------------------------------------------------------------
-- Start-up
-- ---------------------------------------------------------------------------
local boot = CreateFrame("Frame")
boot:RegisterEvent("ADDON_LOADED")
boot:RegisterEvent("PLAYER_LOGIN")
boot:RegisterEvent("PLAYER_GUILD_UPDATE")
boot:SetScript("OnEvent", function(_, event, arg)
    if event == "ADDON_LOADED" and arg == ADDON then
        EM.InitDB()
    elseif event == "PLAYER_LOGIN" then
        pcall(EM.PurgeRemoved)
        pcall(EM.PruneSeen)
        EM.InitSync()
        pcall(EM.UpdateMinimapButton)
        -- after the login burst of chat and addon messages
        C_Timer.After(6, function() pcall(EM.ShowWelcome) end)
    elseif event == "PLAYER_GUILD_UPDATE" then
        EM.Changed()
    end
end)
