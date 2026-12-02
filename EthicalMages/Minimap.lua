-- Ethical Mages: the minimap button (1.2.1; its own file since 1.2.2).
local ADDON, EM = ...
local C = EM.C
local U = EM.UI
local Make, Text, Button, Input, Check, Try = U.Make, U.Text, U.Button, U.Input, U.Check, U.Try

-- ---------------------------------------------------------------------------
-- Minimap button (1.2.1): off by default, turned on in Settings or with /em minimap.
-- Left-click opens the window, right-click opens Settings, drag moves it round the minimap.
-- ---------------------------------------------------------------------------
local mmButton = nil

local function PlaceMinimapButton()
    local angle = math.rad(tonumber(EM.db.ui.minimapAngle) or 200)
    local r = (Minimap:GetWidth() / 2) + 5
    mmButton:ClearAllPoints()
    mmButton:SetPoint("CENTER", Minimap, "CENTER", math.cos(angle) * r, math.sin(angle) * r)
end

local function BuildMinimapButton()
    local b = CreateFrame("Button", "EthicalMagesMinimapButton", Minimap)
    b:SetSize(31, 31)
    b:SetFrameStrata("MEDIUM")
    b:SetFrameLevel(8)
    b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    b:RegisterForDrag("LeftButton")
    b:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")
    local bg = b:CreateTexture(nil, "BACKGROUND")
    bg:SetSize(24, 24)
    bg:SetTexture("Interface\\Minimap\\UI-Minimap-Background")
    bg:SetPoint("CENTER", 0, 0)
    local icon = b:CreateTexture(nil, "ARTWORK")
    icon:SetSize(18, 18)
    icon:SetTexture(EM.ICON.addon)
    icon:SetTexCoord(0.05, 0.95, 0.05, 0.95)
    icon:SetPoint("CENTER", 0, 0)
    local border = b:CreateTexture(nil, "OVERLAY")
    border:SetSize(50, 50)
    border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
    border:SetPoint("TOPLEFT", 0, 0)
    -- a gold pulse round the icon while someone is offering free water (minimapGlow)
    -- three additive layers on a frame above the border: much brighter than one, and the pulse fades
    -- the whole frame
    b.glow = CreateFrame("Frame", nil, b)
    b.glow:SetSize(50, 50)
    b.glow:SetPoint("CENTER", 0, 0)
    b.glow:SetFrameLevel(b:GetFrameLevel() + 2)
    for i = 1, 3 do
        local t = b.glow:CreateTexture(nil, "OVERLAY", nil, i)
        t:SetTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")
        t:SetBlendMode("ADD")
        t:SetVertexColor(1, 0.9, 0.35)
        t:SetAllPoints(b.glow)
    end
    b.glow:Hide()
    local okP, pulse = Try(b.glow, "CreateAnimationGroup")
    if okP and pulse then
        local _, a = Try(pulse, "CreateAnimation", "Alpha")
        if a then
            if not Try(a, "SetFromAlpha", 0.45) then Try(a, "SetChange", -0.55) end
            Try(a, "SetToAlpha", 1)
            Try(a, "SetDuration", 0.8)
            Try(pulse, "SetLooping", "BOUNCE")
            b.pulse = pulse
        end
    end

    b:SetScript("OnClick", function(_, btn)
        if btn == "RightButton" then EM.Toggle("SET") else EM.Toggle() end
    end)
    b:SetScript("OnDragStart", function(self)
        self:SetScript("OnUpdate", function()
            local mx, my = Minimap:GetCenter()
            local px, py = GetCursorPosition()
            local scale = Minimap:GetEffectiveScale()
            EM.db.ui.minimapAngle = math.deg(math.atan2(py / scale - my, px / scale - mx))
            PlaceMinimapButton()
        end)
    end)
    b:SetScript("OnDragStop", function(self) self:SetScript("OnUpdate", nil) end)
    b:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        GameTooltip:SetText("Ethical Mages")
        GameTooltip:AddLine("Click to open the window.", 1, 1, 1)
        GameTooltip:AddLine("Right-click for Settings.", 1, 1, 1)
        GameTooltip:AddLine("Drag to move this button.", 1, 1, 1)
        local free = EM.FreeWaterSellers()
        if #free > 0 then
            GameTooltip:AddLine(" ")
            GameTooltip:AddLine("Free water now: " .. table.concat(free, ", "), 1, 0.82, 0, true)
        end
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)
    return b
end

local DING_EVERY = 5 * 60              -- seconds: the ding plays at most this often
local DING_SOUND = (SOUNDKIT and SOUNDKIT.MAP_PING) or 3175
local lastDing, seenFree = nil, {}

--- Pulse the button while a free water advert from the last 5 minutes is on the Selling Water tab,
--- and ding when a new name offers it (at most once every 5 minutes).
local function UpdateMinimapGlow()
    if not mmButton then return end
    local s = EM.db.settings
    local free = EM.FreeWaterSellers()
    local isNew, now = false, {}
    for _, n in ipairs(free) do
        now[n] = true
        if not seenFree[n] then isNew = true end
    end
    seenFree = now
    if isNew and s.minimap and s.minimapDing ~= false and (not lastDing or GetTime() - lastDing >= DING_EVERY) then
        lastDing = GetTime()
        if PlaySound then pcall(PlaySound, DING_SOUND) end
    end
    local on = s.minimap and s.minimapGlow ~= false and #free > 0
    mmButton.glow:SetShown(on and true or false)
    if mmButton.pulse then
        local playing = mmButton.pulse:IsPlaying()
        if on and not playing then Try(mmButton.pulse, "Play")
        elseif not on and playing then Try(mmButton.pulse, "Stop") end
    end
end

--- Show or hide the minimap button to match the setting. Built the first time it is turned on.
function EM.UpdateMinimapButton()
    if not (EM.db and Minimap) then return end
    if EM.db.settings.minimap then
        if not mmButton then
            mmButton = BuildMinimapButton()
            -- adverts age out without any event, so check again every 15 seconds
            C_Timer.NewTicker(15, function() pcall(UpdateMinimapGlow) end)
            EM.OnChange(UpdateMinimapGlow)
        end
        PlaceMinimapButton()
        mmButton:Show()
        UpdateMinimapGlow()
    elseif mmButton then
        mmButton:Hide()
        UpdateMinimapGlow()
    end
end

