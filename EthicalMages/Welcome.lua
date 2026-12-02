-- Ethical Mages: the welcome popup (1.2.1; its own file since 1.2.2).
local ADDON, EM = ...
local C = EM.C
local U = EM.UI
local Make, Text, Button, Input, Check, Try = U.Make, U.Text, U.Button, U.Input, U.Check, U.Try

-- ---------------------------------------------------------------------------
-- Welcome popup (1.2.1): a short overview at login, pointing to the starter lists in Settings, until
-- "Don't show this again" is ticked. /em welcome shows it again.
-- ---------------------------------------------------------------------------
local welcome = nil

local function WelcomeText()
    local t = EM.TEMPLATES and EM.TEMPLATES[1]
    local starter = t and ("|cffffd100New to the addon?|r Open Settings and click |cffffd100Load " .. t.name ..
        "|r to start with " .. #(t.entries or {}) .. " Ethical mages, and they go to your guild too.")
        or "|cffffd100New to the addon?|r Add mages from the Ethical and Avoid tabs, or right-click a player."
    return "A guild-shared list of mages who sell water and portals at a fair price (|c" .. EM.HEX.W .. "Ethical|r: water " .. EM.WATER_LIMIT .. ", portals " .. EM.PORTAL_LIMIT .. ") and mages to |c" .. EM.HEX.B .. "Avoid|r. " ..
        "It tags them in tooltips and the trade window, and lists mages advertising water or portals in chat.\n\n" .. starter
end

local function WelcomeFrame()
    if welcome then return welcome end
    local f = CreateFrame("Frame", "EthicalMagesWelcome", UIParent, "BackdropTemplate")
    f:SetSize(460, 230)
    f:SetPoint("CENTER", UIParent, "CENTER", 0, 120)
    f:SetFrameStrata("DIALOG")
    f:EnableMouse(true)
    f:SetMovable(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", f.StopMovingOrSizing)
    if f.SetBackdrop then
        f:SetBackdrop({
            bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background",
            edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border",
            tile = true, tileSize = 32, edgeSize = 32,
            insets = { left = 11, right = 12, top = 12, bottom = 11 },
        })
    end
    local icon = f:CreateTexture(nil, "ARTWORK")
    icon:SetSize(40, 40)
    icon:SetPoint("TOPLEFT", 22, -22)
    icon:SetTexture(EM.ICON.addon)
    local title = f:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    title:SetPoint("TOPLEFT", icon, "TOPRIGHT", 12, -2)
    title:SetText("Welcome to Ethical Mages")
    f.body = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    f.body:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -10)
    f.body:SetPoint("RIGHT", -24, 0)
    f.body:SetJustifyH("LEFT")
    f.body:SetWordWrap(true)
    f.body:SetSpacing(2)

    f.never = Check(f, "Don't show this again", function(self)
        EM.db.ui.hideWelcome = self:GetChecked() and true or false
    end)
    f.never:SetPoint("BOTTOMLEFT", 20, 18)
    local close = Button(f, "Close", 100, 24, function() f:Hide() end)
    close:SetPoint("BOTTOMRIGHT", -20, 20)
    local open = Button(f, "Open Settings", 120, 24, function()
        f:Hide()
        EM.Toggle("SET")
    end)
    open:SetPoint("RIGHT", close, "LEFT", -8, 0)
    f:SetScript("OnShow", function()
        f.body:SetText(WelcomeText())
        local h = f.body.GetStringHeight and tonumber(f.body:GetStringHeight())
        if h and h > 0 then f:SetHeight(math.max(200, math.floor(h) + 130)) end
        f.never:SetChecked(EM.db.ui.hideWelcome and true or false)
        if PlaySound then pcall(PlaySound, SOUNDKIT and SOUNDKIT.IG_MAINMENU_OPEN or 850) end
    end)
    f:Hide()
    tinsert(UISpecialFrames, "EthicalMagesWelcome")
    welcome = f
    return f
end

--- The welcome popup. force: show it even when "Don't show this again" is ticked (/em welcome).
function EM.ShowWelcome(force)
    if not force and EM.db.ui.hideWelcome then return end
    WelcomeFrame():Show()
end

