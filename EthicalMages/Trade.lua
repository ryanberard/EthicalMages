-- Ethical Mages: the trade window (1.1).
--   tag      a listed mage's list and prices above the trade window while you trade with them
--   prompt   after a finished trade where a mage gave you conjured water, offer to save what you paid
--            as their water price. A trade without water (a portal payment, a tip) brings no prompt.
--   count    1.3: every finished trade with a mage where they gave water or you paid counts toward their
--            trade high score (Scores.lua)
local ADDON, EM = ...
local Secret = EM.Secret

-- Conjured Water, Fresh, Purified, Spring, Mineral, Sparkling, Crystal
local WATER_IDS = { [5350] = true, [2288] = true, [2136] = true, [3772] = true, [8077] = true, [8078] = true, [8079] = true }

local trade = nil   -- { key, isMage, water = count, waterName, money = copper you gave }

-- ---------------------------------------------------------------------------
-- The tag above the trade window
-- ---------------------------------------------------------------------------
local tag

local function TagFrame()
    if tag then return tag end
    tag = CreateFrame("Frame", "EthicalMagesTradeTag", UIParent, "BackdropTemplate")
    tag:SetFrameStrata("HIGH")
    tag:SetHeight(28)
    if tag.SetBackdrop then
        tag:SetBackdrop({
            bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
            edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
            tile = true, tileSize = 16, edgeSize = 14,
            insets = { left = 3, right = 3, top = 3, bottom = 3 },
        })
        tag:SetBackdropColor(0, 0, 0, 0.85)
        tag:SetBackdropBorderColor(1, 0.82, 0, 0.9)
    end
    tag.text = tag:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    tag.text:SetPoint("CENTER")
    tag:Hide()
    return tag
end

local function ShowTag()
    if EM.db and EM.db.settings.tradeTag == false then if tag then tag:Hide() end return end
    local e = trade and trade.key and EM.Get(trade.key)
    if not e then if tag then tag:Hide() end return end
    local f = TagFrame()
    local star = (e.st and e.l == "W") and (" " .. EM.StarText(16)) or ""
    local line = EM.IconText(EM.ICON[e.l], 18) .. " |c" .. EM.HEX.mage .. e.n .. "|r" .. star .. "  " .. EM.RichLabel(e, 0)
    f.text:SetText(line)
    f:SetWidth(f.text:GetStringWidth() + 28)
    f:ClearAllPoints()
    if TradeFrame and TradeFrame.IsShown and TradeFrame:IsShown() then
        f:SetPoint("BOTTOM", TradeFrame, "TOP", 0, 6)
    else
        f:SetPoint("TOP", UIParent, "TOP", 0, -100)
    end
    f:Show()
end

-- ---------------------------------------------------------------------------
-- What the trade holds
-- ---------------------------------------------------------------------------
local function Snapshot()
    if not trade then return end
    local count, name = 0, nil
    for i = 1, (MAX_TRADABLE_ITEMS or 6) do
        local okL, link = pcall(GetTradeTargetItemLink, i)
        local okI, iname, _, n = pcall(GetTradeTargetItemInfo, i)
        if okI and (Secret(iname) or Secret(n)) then okI = false end
        local id = okL and type(link) == "string" and not Secret(link) and tonumber(link:match("item:(%d+)"))
        local water = (id and WATER_IDS[id])
            or (okI and type(iname) == "string" and iname:find("Conjured", 1, true) and iname:find("Water", 1, true))
        if water then
            count = count + ((okI and tonumber(n)) or 1)
            if okI and type(iname) == "string" then name = iname end
        end
    end
    trade.water, trade.waterName = count, name
    local okM, m = pcall(GetPlayerTradeMoney)
    trade.money = (okM and not Secret(m) and tonumber(m)) or 0
end

local Plain = EM.PlainMoney   -- copper as "1g 50s" (Core.lua)

-- ---------------------------------------------------------------------------
-- The prompt after a finished water trade
-- ---------------------------------------------------------------------------
local prompt

local function PromptFrame()
    if prompt then return prompt end
    local f = CreateFrame("Frame", "EthicalMagesTradePrompt", UIParent, "BackdropTemplate")
    f:SetSize(420, 150)
    f:SetPoint("TOP", UIParent, "TOP", 0, -135)
    f:SetFrameStrata("DIALOG")
    f:EnableMouse(true)
    if f.SetBackdrop then
        f:SetBackdrop({
            bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background",
            edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border",
            tile = true, tileSize = 32, edgeSize = 32,
            insets = { left = 11, right = 12, top = 12, bottom = 11 },
        })
    end
    f.icon = f:CreateTexture(nil, "ARTWORK")
    f.icon:SetSize(36, 36)
    f.icon:SetPoint("TOPLEFT", 22, -22)
    f.icon:SetTexture(EM.ICON.W)
    f.text = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    f.text:SetPoint("TOPLEFT", f.icon, "TOPRIGHT", 12, 2)
    f.text:SetPoint("RIGHT", -22, 0)
    f.text:SetJustifyH("LEFT")
    f.text:SetWordWrap(true)
    local function Btn(label, w, onClick)
        local b = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
        b:SetSize(w, 24)
        b:SetText(label)
        b:SetScript("OnClick", onClick)
        return b
    end
    f.save = Btn("Save", 100, function() f:Save() end)
    f.edit = Btn("Edit First", 100, function() f:Edit() end)
    f.later = Btn("Not Now", 100, function() f:Hide() end)
    f.edit:SetPoint("BOTTOM", 0, 18)
    f.save:SetPoint("RIGHT", f.edit, "LEFT", -8, 0)
    f.later:SetPoint("LEFT", f.edit, "RIGHT", 8, 0)
    function f:Save()
        local cur = EM.Get(self.name)
        local e, err, ruled = EM.Set(self.name, self.list or "W", self.price, cur and cur.t or "", nil)
        EM.Print(e and EM.SavedText(e, ruled) or err)
        self:Hide()
    end
    function f:Edit()
        EM.OpenEditor(self.name, self.list or "W", { price = self.price })
        self:Hide()
    end
    f:Hide()
    tinsert(UISpecialFrames, "EthicalMagesTradePrompt")
    prompt = f
    return f
end

local function Offer(t)
    local name = EM.PlayerKey(t.key)
    if not name then return end
    local price = Plain(t.money) .. " for " .. t.water
    local cur = EM.Get(name)
    -- the same price already saved: nothing to ask
    if cur and EM.ParsePrice(cur.p) == t.money then return end
    -- someone already on Avoid stays there (choosing Avoid always sticks); otherwise the price decides
    local list = (cur and cur.l == "B") and "B" or (EM.ListForPrices(price, cur and cur.pp or "") or "W")
    local f = PromptFrame()
    f.name, f.price, f.list = name, price, list
    local paid = t.money > 0 and (EM.PriceText(Plain(t.money))) or "|cff1eff00nothing|r"
    local what = t.water .. " " .. (t.waterName or "Conjured Water")
    local where = (cur and cur.l == "B") and ("They stay on " .. EM.Tag("B") .. ".") or ("That puts them on " .. EM.Tag(list) .. ".")
    local s = ("You paid %s for %s from |c%s%s|r.\n\nSave it as their water price? %s"):format(
        paid, what, EM.HEX.mage, name, where)
    if cur and cur.p ~= "" then s = s .. "\n|cff9d9d9dSaved price now: " .. EM.PriceText(cur.p) .. "|r" end
    f.text:SetText(s)
    f:SetHeight(math.max(150, f.text:GetStringHeight() + 90))
    f.icon:SetTexture(EM.ICON[list])
    f:Show()
end

local function Finished()
    local t = trade
    trade = nil
    if not t or not t.isMage or not t.key then return end
    if (t.water or 0) > 0 or (t.money or 0) > 0 then pcall(EM.CountTrade, t.key, t.money, t.water) end
    if (t.water or 0) <= 0 then return end
    if EM.db and EM.db.settings.tradePrompt == false then return end
    Offer(t)
end

-- ---------------------------------------------------------------------------
-- Events
-- ---------------------------------------------------------------------------
local ev = CreateFrame("Frame")
ev:SetScript("OnEvent", function(_, event, ...)
    if event == "PLAYER_LOGIN" then
        for _, e in ipairs({ "TRADE_SHOW", "TRADE_CLOSED", "TRADE_TARGET_ITEM_CHANGED", "TRADE_MONEY_CHANGED",
            "TRADE_PLAYER_ITEM_CHANGED", "TRADE_ACCEPT_UPDATE", "UI_INFO_MESSAGE" }) do
            pcall(ev.RegisterEvent, ev, e)
        end
    elseif event == "TRADE_SHOW" then
        local okC, _, class = pcall(UnitClass, "NPC")
        trade = { key = EM.UnitKey("NPC"), isMage = okC and not Secret(class) and class == "MAGE" }
        Snapshot()
        C_Timer.After(0, ShowTag)   -- after the trade window has opened, to sit on top of it
    elseif event == "TRADE_CLOSED" then
        if tag then tag:Hide() end
        -- "Trade complete" can arrive after the window closes: keep the trade a moment for it
        local t = trade
        C_Timer.After(3, function() if trade == t then trade = nil end end)
    elseif event == "UI_INFO_MESSAGE" then
        local _, text = ...
        if trade and not Secret(text) and type(ERR_TRADE_COMPLETE) == "string" and text == ERR_TRADE_COMPLETE then
            Finished()
        end
    else
        Snapshot()
    end
end)
ev:RegisterEvent("PLAYER_LOGIN")
