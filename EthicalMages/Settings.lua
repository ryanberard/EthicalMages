-- Ethical Mages: the Settings tab (1.2; its own file since 1.2.2): every option, the price limit, guild sync,
-- the daily backups, the starter lists and the credit.
local ADDON, EM = ...
local C = EM.C
local U = EM.UI
local Make, Text, Button, Input, Check, Try = U.Make, U.Text, U.Button, U.Input, U.Check, U.Try

local OPTIONS = {
    { head = "Tooltips and warnings" },
    { key = "tooltip", label = "Tag listed players in tooltips" },
    { key = "chatTag", label = "Tag listed mages in chat ([Ethical] / [Avoid] before the name)" },
    { key = "groupWarn", label = "Warn me when I group with an Avoid player" },
    { key = "tradeTag", label = "Show a mage's list and prices above the trade window" },
    { key = "tradePrompt", label = "Offer to save the price after a water trade" },
    { head = "Selling tabs" },
    { key = "showUnlisted", label = "Show mages who aren't on a list" },
    { key = "shine", label = "Make free water and portals shine" },
    { head = "Minimap" },
    { key = "minimap", label = "Show a minimap button", apply = function() EM.UpdateMinimapButton() end },
    { key = "minimapGlow", label = "Pulse it when someone offers free water (last 5 minutes)",
      apply = function() EM.UpdateMinimapButton() end },
    -- 1.2.2: the switches few people change, together at the bottom
    { head = "Advanced" },
    { chans = { "Trade", "General", "Services", "Yell" } },
    { key = "minimapDing", label = "Ding when someone offers free water (at most every 5 minutes)" },
}
local RESTORE_WAIT = 15      -- seconds a Restore waits for Confirm
local restoreAsk = nil       -- { i, at }: the backup waiting for Confirm

local function AddonVersion()
    local get = (C_AddOns and C_AddOns.GetAddOnMetadata) or GetAddOnMetadata
    if get then
        local ok, v = pcall(get, ADDON, "Version")
        if ok and type(v) == "string" then return v end
    end
    return ""
end

local frame = nil            -- the main window (EM.BuildSettingsPage)

local function RestoreClick(i)
    local page = frame.page
    if restoreAsk and restoreAsk.i == i and GetTime() - restoreAsk.at <= RESTORE_WAIT then
        restoreAsk = nil
        local done, err, day = EM.Restore(i)
        if not done then page.backupMsg:SetText(err)
        elseif done == 0 then page.backupMsg:SetText("The lists already match the backup from " .. day .. ".")
        else
            page.backupMsg:SetText(("Restored the backup from %s: %d name%s changed and sent to the guild."):format(
                day, done, done == 1 and "" or "s"))
        end
    else
        local plan, c, day = EM.RestorePlan(i)
        if not plan then page.backupMsg:SetText(c)
        elseif #plan == 0 then page.backupMsg:SetText("The lists already match the backup from " .. day .. ". Nothing to restore.")
        else
            restoreAsk = { i = i, at = GetTime() }
            page.backupMsg:SetText(("Restoring %s puts back %d, changes %d and removes %d, for the whole guild. Click Confirm within %d seconds to do it."):format(
                day, c.back, c.edited, c.removed, RESTORE_WAIT))
            C_Timer.After(RESTORE_WAIT + 0.5, function() if EM.RefreshSettings then EM.RefreshSettings() end end)
        end
    end
    if PlaySound then pcall(PlaySound, 856) end
    EM.RefreshSettings()
end

local templateAsk = nil      -- { key, at }: the starter list waiting for Confirm

local function TemplateClick(key)
    local page = frame.page
    if templateAsk and templateAsk.key == key and GetTime() - templateAsk.at <= RESTORE_WAIT then
        templateAsk = nil
        local n, t = EM.LoadTemplate(key)
        if not n then page.templateMsg:SetText(t)
        elseif n == 0 then page.templateMsg:SetText("Your lists already have every name in the " .. t.name .. " starter list.")
        else
            page.templateMsg:SetText(("Added %d name%s from the %s starter list%s."):format(n, n == 1 and "" or "s", t.name,
                IsInGuild() and " and sent them to the guild" or ""))
        end
    else
        local plan, t, skipped = EM.TemplatePlan(key)
        if not plan then page.templateMsg:SetText(t)
        elseif #plan == 0 then page.templateMsg:SetText("Your lists already have every name in the " .. t.name .. " starter list.")
        else
            templateAsk = { key = key, at = GetTime() }
            page.templateMsg:SetText(("Adds %d name%s%s%s. Click Confirm within %d seconds."):format(#plan,
                #plan == 1 and "" or "s", skipped > 0 and (" (" .. skipped .. " you already have stay as they are)") or "",
                IsInGuild() and ", for the whole guild" or "", RESTORE_WAIT))
            C_Timer.After(RESTORE_WAIT + 0.5, function() if EM.RefreshSettings then EM.RefreshSettings() end end)
        end
    end
    if PlaySound then pcall(PlaySound, 856) end
    EM.RefreshSettings()
end

-- A price limit box: shows the limit, and on Enter (or leaving the box) saves what was typed.
local function LimitBox(page, key, w, x, y, what)
    local box = Input(page, w, 12, "")
    box:SetPoint("TOPLEFT", x, y)
    local function Save(self)
        local cp = EM.ParsePrice(self:GetText())
        if cp and cp > 0 and cp < 10000000 then
            if cp ~= EM.db.settings[key] then
                EM.db.settings[key] = cp
                EM.ApplyLimits()
                EM.Print("Price limit: " .. EM.LIMIT_TEXT .. ". Prices you save from now on use it.")
                EM.Changed()
            end
        elseif self:GetText() ~= "" then
            EM.Print('"' .. self:GetText() .. '" is not a price. Type an amount like 1g, 75s or 1g 50s.')
        end
        self:SetText(EM.PlainMoney(EM.db.settings[key] or 0))
    end
    box:SetScript("OnEnterPressed", function(self) Save(self); self:ClearFocus() end)
    box:SetScript("OnEditFocusLost", Save)
    box:HookScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:AddLine("Price limit for " .. what, 1, 1, 1)
        GameTooltip:AddLine("A mage you save at a higher price goes on Avoid. This is your own setting: each guildie sets theirs. The default is 1g for 6 stacks of water and 50s for a portal.", nil, nil, nil, true)
        GameTooltip:Show()
    end)
    box:HookScript("OnLeave", function() GameTooltip:Hide() end)
    box.key = key
    page.limitBoxes[#page.limitBoxes + 1] = box
    return box
end

function EM.BuildSettingsPage(main, holder)
    frame = main
    local page = CreateFrame("Frame", nil, holder)
    page:SetPoint("TOPLEFT", 4, -4); page:SetPoint("BOTTOMRIGHT", -4, 4)
    page:Hide()
    frame.page = page
    page.checks = {}

    local function Head(text, x, y)
        local h = Text(page, "GameFontNormal")
        h:SetPoint("TOPLEFT", x, y)
        h:SetText(text)
        local line = page:CreateTexture(nil, "ARTWORK")
        line:SetColorTexture(C.gold[1], C.gold[2], C.gold[3], 0.35)
        line:SetPoint("TOPLEFT", h, "BOTTOMLEFT", 0, -3)
        line:SetSize(370, 1)
    end
    local function Toggle(key, apply)
        return function(self)
            EM.db.settings[key] = self:GetChecked() and true or false
            PlaySound(self:GetChecked() and 856 or 857)
            if apply then apply() end
            EM.Changed()
        end
    end

    -- left: the options
    local y = -10
    for _, o in ipairs(OPTIONS) do
        if o.head then
            if y < -10 then y = y - 8 end
            Head(o.head, 12, y)
            y = y - 26
        elseif o.key then
            local cb = Check(page, o.label, Toggle(o.key, o.apply))
            cb:SetPoint("TOPLEFT", 10, y)
            cb.key = o.key
            page.checks[#page.checks + 1] = cb
            y = y - 24
        elseif o.chans then
            local l = Text(page, "GameFontHighlightSmall")
            l:SetPoint("TOPLEFT", 14, y - 6)
            l:SetText("Read adverts from:")
            local x = 118
            for _, c in ipairs(o.chans) do
                local cb = Check(page, c, Toggle("chan" .. c))
                cb:SetPoint("TOPLEFT", x, y)
                cb.key = "chan" .. c
                page.checks[#page.checks + 1] = cb
                x = x + 74
            end
            y = y - 24
        end
    end

    -- right: guild sync and backups
    local rx = 430
    Head("Guild sync", rx, -10)
    page.syncText = Text(page, "GameFontHighlightSmall", C.grey)
    page.syncText:SetPoint("TOPLEFT", rx + 2, -42)
    page.syncText:SetWidth(250)
    local sync = Button(page, "Sync Now", 100, 22, function()
        EM.Ask(true)
        C_Timer.After(2, function() if EM.RefreshSettings then EM.RefreshSettings() end end)
    end)
    sync:SetPoint("TOPLEFT", rx + 270, -36)

    -- price limit (1.2.2): 1g for 6 stacks and 50s stay the default
    Head("Price limit", rx, -72)
    page.limitBoxes = {}
    -- stacked (1.2.2 fix: on one line the Default button stuck out of the window)
    local lw = Text(page, "GameFontHighlightSmall")
    lw:SetPoint("TOPLEFT", rx + 2, -102)
    lw:SetText("Ethical water up to")
    LimitBox(page, "waterMax", 60, rx + 120, -96, "water (6 stacks)")
    local ls = Text(page, "GameFontHighlightSmall")
    ls:SetPoint("TOPLEFT", rx + 188, -102)
    ls:SetText("for 6 stacks")
    local lp = Text(page, "GameFontHighlightSmall")
    lp:SetPoint("TOPLEFT", rx + 2, -124)
    lp:SetText("Ethical portals up to")
    LimitBox(page, "portalMax", 60, rx + 120, -118, "a portal")
    local reset = Button(page, "Default", 58, 20, function()
        EM.db.settings.waterMax, EM.db.settings.portalMax = 10000, 5000
        EM.ApplyLimits()
        EM.Print("Price limit back to the default: " .. EM.LIMIT_TEXT .. ".")
        EM.Changed()
        EM.RefreshSettings()
    end)
    reset:SetPoint("TOPLEFT", rx + 188, -118)

    Head("Daily backups", rx, -148)
    local about = Text(page, "GameFontHighlightSmall", C.grey)
    about:SetPoint("TOPLEFT", rx + 2, -174)
    about:SetWidth(370)
    about:SetWordWrap(true)
    about:SetText("A copy of the lists is kept each day you log in (7 copies; a day with no changes extends the last one). Restore puts the lists back as they were that day, for the whole guild.")
    page.backupRows = {}
    for i = 1, EM.BACKUP_DAYS do
        local row = CreateFrame("Frame", nil, page)
        row:SetSize(370, 22)
        row:SetPoint("TOPLEFT", rx, -202 - (i - 1) * 22)
        row.text = Text(row, "GameFontHighlightSmall", C.white)
        row.text:SetPoint("LEFT", 2, 0)
        row.btn = Button(row, "Restore", 80, 20, function() RestoreClick(i) end)
        row.btn:SetPoint("RIGHT", 0, 0)
        page.backupRows[i] = row
    end
    local now = Button(page, "Back Up Now", 110, 22, function()
        local n, how = EM.BackupNow()
        if not n then page.backupMsg:SetText(how)
        elseif how == "same" then page.backupMsg:SetText("Nothing has changed since the last backup, so that one now runs to today.")
        else page.backupMsg:SetText("Backed up " .. n .. " name" .. (n == 1 and "" or "s") .. ".") end
        if PlaySound then pcall(PlaySound, 856) end
        EM.RefreshSettings()
    end)
    now:SetPoint("TOPLEFT", rx, -202 - EM.BACKUP_DAYS * 22 - 4)
    -- 1.3: the change history moved here from its own tab
    local hist = Button(page, "Change History", 120, 22, function() EM.Toggle("LOG") end)
    hist:SetPoint("LEFT", now, "RIGHT", 8, 0)
    hist:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine("Change History", 1, 1, 1)
        GameTooltip:AddLine("Every add, edit and removal from you and the guild, with Undo. Also /em history.", nil, nil, nil, true)
        GameTooltip:Show()
    end)
    hist:SetScript("OnLeave", function() GameTooltip:Hide() end)
    page.backupMsg = Text(page, "GameFontHighlightSmall", C.white)
    page.backupMsg:SetPoint("TOPLEFT", now, "BOTTOMLEFT", 2, -6)
    page.backupMsg:SetWidth(370)
    page.backupMsg:SetWordWrap(true)

    -- under the page, in the bottom strip: the credit
    local credit = CreateFrame("Frame", nil, frame)
    credit:SetPoint("BOTTOMLEFT", 12, 10); credit:SetPoint("BOTTOMRIGHT", -12, 10); credit:SetHeight(88)
    credit:Hide()
    frame.credit = credit
    local icon = credit:CreateTexture(nil, "ARTWORK")
    icon:SetSize(32, 32)
    icon:SetPoint("LEFT", 4, 0)
    icon:SetTexture(EM.ICON.addon)
    local by = Text(credit, "GameFontNormal")
    by:SetPoint("TOPLEFT", icon, "TOPRIGHT", 10, -1)
    by:SetText("Created by Ranguh Forever")
    local ver = Text(credit, "GameFontHighlightSmall", C.grey)
    ver:SetPoint("TOPLEFT", by, "BOTTOMLEFT", 0, -4)
    local v = AddonVersion()
    ver:SetText("Ethical Mages" .. (v ~= "" and (" " .. v) or ""))

    -- right of the credit: starter lists, one button per ruleset (1.2.1)
    local tx = 418
    local th = Text(credit, "GameFontNormal")
    th:SetPoint("TOPLEFT", tx, -2)
    th:SetText("Starter lists")
    page.templateBtns = {}
    local ty = -22
    for _, t in ipairs(EM.TEMPLATES or {}) do
        local about = Text(credit, "GameFontHighlightSmall", C.grey)
        about:SetPoint("TOPLEFT", tx + 2, ty - 4)
        about:SetWidth(250)
        about:SetText(("%s: %d Ethical mages from %s, %s"):format(t.name, #(t.entries or {}), t.from or "?", t.built or "?"))
        local btn = Button(credit, "Load " .. t.name, 136, 22, function() TemplateClick(t.key) end)
        btn:SetPoint("TOPLEFT", tx + 258, ty)
        btn.key, btn.label = t.key, "Load " .. t.name
        btn:SetScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_TOP")
            GameTooltip:AddLine(t.name .. " starter list", 1, 1, 1)
            GameTooltip:AddLine("Adds the Ethical mages your lists don't have yet, with their prices, and sends them to your guild. Names already on your lists, or removed from them, stay as they are. No notes, gold stars or Avoid names.", nil, nil, nil, true)
            GameTooltip:Show()
        end)
        btn:SetScript("OnLeave", function() GameTooltip:Hide() end)
        page.templateBtns[#page.templateBtns + 1] = btn
        ty = ty - 26
    end
    page.templateMsg = Text(credit, "GameFontHighlightSmall", C.white)
    page.templateMsg:SetPoint("TOPLEFT", tx + 2, ty - 2)
    page.templateMsg:SetWidth(394)
    page.templateMsg:SetWordWrap(true)
    if #page.templateBtns == 0 then page.templateMsg:SetText("No starter lists in this version.") end
end

--- Fill the Settings tab from the saved settings, the last sync and the backups.
function EM.RefreshSettings()
    local page = frame and frame.page
    if not page or not page:IsShown() then return end
    local s = EM.db.settings
    for _, cb in ipairs(page.checks) do cb:SetChecked(s[cb.key] ~= false) end
    for _, box in ipairs(page.limitBoxes) do
        if not box:HasFocus() then box:SetText(EM.PlainMoney(s[box.key] or 0)) end
    end
    page.syncText:SetText(EM.sync.lastAt and ("Last sync with " .. EM.sync.lastWith .. ", " .. EM.Ago(EM.sync.lastAt) .. ".")
        or (IsInGuild() and "No sync yet this session." or "Not in a guild: the lists stay on this PC."))
    if restoreAsk and GetTime() - restoreAsk.at > RESTORE_WAIT then
        restoreAsk = nil
        page.backupMsg:SetText("")
    end
    if templateAsk and GetTime() - templateAsk.at > RESTORE_WAIT then
        templateAsk = nil
        page.templateMsg:SetText("")
    end
    for _, btn in ipairs(page.templateBtns) do
        btn:SetText((templateAsk and templateAsk.key == btn.key) and "Confirm" or btn.label)
    end
    local list, today = EM.BackupList(), date("%Y-%m-%d")
    for i, row in ipairs(page.backupRows) do
        local b = list[i]
        row:SetShown(b ~= nil)
        if b then
            local current = (b.till or b.day) == today and " (today)" or ""
            row.text:SetText(("%s%s: %d name%s"):format(EM.BackupDays(b), current, b.count, b.count == 1 and "" or "s"))
            row.btn:SetText((restoreAsk and restoreAsk.i == i) and "Confirm" or "Restore")
        end
    end
    if #list == 0 and page.backupMsg:GetText() == "" then
        page.backupMsg:SetText("No backups yet. One is taken each day you log in, or click Back Up Now.")
    end
end

