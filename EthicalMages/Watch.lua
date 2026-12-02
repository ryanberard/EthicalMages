-- Ethical Mages: where the lists show up in the game.
--   tooltips      "Ethical: free" / "Avoid: 2g a stack" under a listed player's name
--   right-click   add or remove a player from their unit menu
--   groups        a raid warning when you're in a group with an Avoid player
--   Seen Nearby   Ethical mages you've targeted, moused over or seen a nameplate for in the last 15 minutes
local ADDON, EM = ...
local Secret = EM.Secret

local function S() return EM.db and EM.db.settings or {} end

-- ---------------------------------------------------------------------------
-- Tooltips
-- ---------------------------------------------------------------------------
local function OnUnitTip(tooltip)
    if tooltip ~= GameTooltip or not S().tooltip or not tooltip.GetUnit then return end
    local ok, _, unit = pcall(tooltip.GetUnit, tooltip)
    if not ok or type(unit) ~= "string" or Secret(unit) then return end
    local key = EM.UnitKey(unit)
    local e = key and EM.Get(key)
    if not e then return end
    tooltip:AddLine(EM.RichLabel(e, 14))
    if e.st and e.l == "W" then tooltip:AddLine(EM.StarText(14) .. " Gold star: a guild favourite", 1, 0.82, 0) end
    if e.t and e.t ~= "" then tooltip:AddLine('"' .. e.t .. '"', EM.C.grey[1], EM.C.grey[2], EM.C.grey[3], true) end
    local tl = EM.TradeLine and EM.TradeLine(e.n)
    if tl then tooltip:AddLine(tl, 1, 0.82, 0) end
    tooltip:Show()
end

-- ---------------------------------------------------------------------------
-- Chat: a listed player who talks is online. Read from our own event frame, never through a chat filter:
-- on Forever's client a filter that hands a message back changed taints the chat box (a whisper's
-- sender became a tainted reply target, and the box's header code then failed on it, 2026-11-30). So
-- chat lines are no longer tagged.
-- ---------------------------------------------------------------------------
local CHAT_EVENTS = { "CHAT_MSG_CHANNEL", "CHAT_MSG_SAY", "CHAT_MSG_YELL", "CHAT_MSG_WHISPER", "CHAT_MSG_GUILD",
    "CHAT_MSG_PARTY", "CHAT_MSG_PARTY_LEADER", "CHAT_MSG_RAID", "CHAT_MSG_RAID_LEADER", "CHAT_MSG_EMOTE" }
local IS_CHAT = {}
for _, e in ipairs(CHAT_EVENTS) do IS_CHAT[e] = true end

local function HeardTalking(author)
    if Secret(author) or type(author) ~= "string" then return end
    local e = EM.Get(author)
    if e and EM.MarkOnline then EM.MarkOnline(EM.Id(e.n)) end
end

-- ---------------------------------------------------------------------------
-- Right-click menus
-- ---------------------------------------------------------------------------
local MENUS = { "PLAYER", "PARTY", "RAID_PLAYER", "RAID", "FRIEND", "TARGET", "CHAT_ROSTER", "COMMUNITIES_GUILD_MEMBER", "GUILD" }

local function MenuKey(ctx)
    if type(ctx) ~= "table" then return nil end
    if ctx.unit and not Secret(ctx.unit) then
        local k = EM.UnitKey(ctx.unit)
        if k then return k end
    end
    if type(ctx.name) == "string" and not Secret(ctx.name) then return EM.PlayerKey(ctx.name) end
    return nil
end

-- The player's class file ("MAGE"), or nil when the menu can't say: from the unit, else from the chat
-- line the name was clicked on (its sender's GUID).
local function MenuClass(ctx)
    if ctx.unit and not Secret(ctx.unit) then
        local ok, _, class = pcall(UnitClass, ctx.unit)
        if ok and type(class) == "string" and not Secret(class) then return class end
    end
    local line = ctx.lineID
    local guidOf = C_ChatInfo and C_ChatInfo.GetChatLineSenderGUID
    if line and not Secret(line) and guidOf and GetPlayerInfoByGUID then
        local okG, guid = pcall(guidOf, line)
        if okG and type(guid) == "string" and guid ~= "" and not Secret(guid) then
            local okP, _, class = pcall(GetPlayerInfoByGUID, guid)
            if okP and type(class) == "string" and not Secret(class) then return class end
        end
    end
    return nil
end

local function OnUnitMenu(_, root, ctx)
    local key = MenuKey(ctx)
    if not key or key == EM.Me() then return end
    local e = EM.Get(key)
    -- Adding is for mages only; a player already listed can still be edited or removed.
    local mage = MenuClass(ctx) == "MAGE"
    if not mage and not e then return end
    if root.CreateDivider then root:CreateDivider() end
    local sub = root:CreateButton("Ethical Mages")
    if mage and (not e or e.l ~= "W") then sub:CreateButton("Add to Ethical...", function() EM.OpenEditor(key, "W") end) end
    if mage and (not e or e.l ~= "B") then sub:CreateButton("Add to Avoid...", function() EM.OpenEditor(key, "B") end) end
    if e then
        sub:CreateButton("Edit entry...", function() EM.OpenEditor(key, e.l) end)
        if e.l == "W" then
            sub:CreateButton(e.st and "Take away gold star" or "Give gold star (guild favourite)", function()
                local ok, err = EM.SetStar(key, not e.st)
                EM.Print(ok and (key .. (ok.st and " has a gold star." or " no longer has a gold star.")) or err)
            end)
        end
        sub:CreateButton("Remove from " .. EM.LIST_NAME[e.l], function()
            local ok, err = EM.Set(key, "X")
            EM.Print(ok and (key .. " removed.") or err)
        end)
    end
end

local function AddMenus()
    if not (Menu and Menu.ModifyMenu) then return end
    for _, which in ipairs(MENUS) do pcall(Menu.ModifyMenu, "MENU_UNIT_" .. which, OnUnitMenu) end
end

-- ---------------------------------------------------------------------------
-- Group warning
-- ---------------------------------------------------------------------------
local warned = {}   -- [id] = true for Avoid players already warned about in the current group

local function Warn(e)
    local skull = EM.IconText(EM.ICON.B)
    local text = skull .. " Avoid-listed player in your group: " .. e.n .. " " .. skull
    if RaidNotice_AddMessage and RaidWarningFrame then
        pcall(RaidNotice_AddMessage, RaidWarningFrame, text, ChatTypeInfo and ChatTypeInfo.RAID_WARNING or { r = 1, g = 0.48, b = 0.48 })
    end
    if PlaySound and SOUNDKIT and SOUNDKIT.RAID_WARNING then pcall(PlaySound, SOUNDKIT.RAID_WARNING) end
    local why = (e.p ~= "" and EM.PriceText(e.p) or "") .. ((e.p ~= "" and e.t ~= "") and ". " or "") .. (e.t or "")
    EM.Print("|c" .. EM.HEX.B .. text .. "|r" .. (why ~= "" and (" (" .. why .. ")") or "") ..
        ". Added by " .. (e.b or "?") .. ", " .. EM.Ago(e.ts) .. ".")
end

function EM.CheckGroup()
    if not IsInGroup() then wipe(warned); return end
    if not S().groupWarn then return end
    local raid = IsInRaid()
    local prefix = raid and "raid" or "party"
    local n = raid and GetNumGroupMembers() or GetNumSubgroupMembers()
    local me, here = EM.Me(), {}
    for i = 1, n do
        local key = EM.UnitKey(prefix .. i)
        if key and key ~= me then
            local id = EM.Id(key)
            here[id] = true
            local e = EM.Get(key)
            if e and e.l == "B" and not warned[id] then
                warned[id] = true
                Warn(e)
            end
        end
    end
    -- someone who left and comes back is warned about again
    for id in pairs(warned) do if not here[id] then warned[id] = nil end end
end

-- ---------------------------------------------------------------------------
-- Seen Nearby: Ethical mages you have targeted, moused over or seen a nameplate for in the last 15
-- minutes, wherever you were. Kept in the saved file, so a /reload doesn't empty the tab.
-- (Replaced the /who search on 2026-11-30: Forever's /who ignores the class filter and stops at 50 players.)
-- ---------------------------------------------------------------------------
EM.NEAR_FOR = 15 * 60   -- seconds a sighting stays on the tab

local function Seen()
    if type(EM.db.seen) ~= "table" then EM.db.seen = {} end
    return EM.db.seen
end

local function See(unit)
    local key = EM.UnitKey(unit)
    if not key then return end
    local e = EM.Get(key)
    if not e then return end
    local id = EM.Id(e.n)
    local z = GetZoneText and GetZoneText()
    if Secret(z) or type(z) ~= "string" or z == "" then z = nil end
    EM.AddSighting(id, z, key)
    if EM.MarkOnline then EM.MarkOnline(id) end
end

--- Record a sighting (from your own eyes, or a /who that found them in Orgrimmar: via = "who").
function EM.AddSighting(id, zone, who, via)
    local seen = Seen()
    local prev = seen[id]
    seen[id] = { at = time(), zone = zone, who = who, via = via }
    if not prev or time() - prev.at > 30 or prev.zone ~= zone then EM.Changed() end
end

--- When a listed player was last seen (time()), or nil.
function EM.SeenAt(id)
    local s = Seen()[id]
    return s and s.at or nil
end

--- Ethical mages seen in the last 15 minutes: those in your current zone first, then the most recent.
function EM.NearbyList()
    local out, now = {}, time()
    local here = GetZoneText and GetZoneText()
    if Secret(here) then here = nil end
    local seen = Seen()
    for id, s in pairs(seen) do
        if now - s.at > EM.NEAR_FOR then
            seen[id] = nil
        else
            local e = EM.Store().entries[id]
            if e and e.l == "W" then
                out[#out + 1] = { e = e, who = s.who, near = s.at, zone = s.zone, via = s.via,
                                  here = (s.zone ~= nil and s.zone == here) }
            end
        end
    end
    table.sort(out, function(a, b)
        if a.here ~= b.here then return a.here end
        return a.near > b.near
    end)
    return out
end

-- The tab counts down by itself: redraw the open window once a minute so sightings and adverts age out.
-- (1.2.2: only the window. A full change notice also re-checked the group and the minimap glow.)
C_Timer.NewTicker(60, function() if EM.Refresh then EM.Refresh() end end)

--- Forget sightings older than 15 minutes (at login, so the saved file doesn't keep old ones).
function EM.PruneSeen()
    local seen, now = Seen(), time()
    for id, s in pairs(seen) do
        if type(s) ~= "table" or not s.at or now - s.at > EM.NEAR_FOR then seen[id] = nil end
    end
end

--- Whisper, the safe way: put a clickable player name in chat. Clicking it runs the game's own link
--- handler, which opens the whisper. Opening it from addon code (SendTell, OpenChat) taints the chat box
--- on Forever and broke it (2026-11-30, v1.0.1).
function EM.WhisperLink(e, who)
    local name = EM.PlayerKey(who) or e.n
    local link = "|Hplayer:" .. name .. "|h|c" .. EM.HEX.mage .. "[" .. name .. "]|r|h"
    EM.Print(link .. " click the name to whisper them (right-click for invite and more).")
end

-- ---------------------------------------------------------------------------
-- Chat tags (back in 1.2.1, done differently). 1.0 changed chat lines in a message filter, and the changed
-- values flowed back into the game's chat code: "secret number value, execution tainted by EthicalMages".
-- Now the game adds the line untouched; a hooksecurefunc post-hook (which can't taint the caller) then edits
-- the text of the line already stored in that chat window and redraws it. Only plain-text lines with a
-- player link from a listed name; anything secret, odd or missing is left alone.
-- ---------------------------------------------------------------------------
local TAGGED = "|cff010203|r"    -- an empty colour span: invisible, and marks a line as already tagged

--- The line with a list tag in front of the sender's name, or nil when it gets none.
function EM.TagChatLine(text)
    if type(text) ~= "string" or Secret(text) or text:find(TAGGED, 1, true) then return nil end
    local s, raw = text:match("()|Hplayer:([^:|]+)")
    if not s then return nil end
    local e = EM.Get(EM.PlayerKey(raw))
    if not e then return nil end
    return text:sub(1, s - 1) .. TAGGED .. "|c" .. EM.HEX[e.l] .. "[" .. EM.LIST_NAME[e.l] .. "]|r " .. text:sub(s)
end

local function AfterAddMessage(cf, text)
    if not (EM.db and EM.db.settings.chatTag ~= false) then return end
    local new = EM.TagChatLine(text)
    if not new then return end
    local buf = cf.historyBuffer
    if not (buf and buf.GetNumElements and buf.GetEntryAtIndex) then return end
    local n = buf:GetNumElements()
    local entry = n and n > 0 and buf:GetEntryAtIndex(n)
    if type(entry) ~= "table" or entry.message ~= text then return end
    entry.message = new
    if cf.MarkDisplayDirty then cf:MarkDisplayDirty() end
end

local hooked = {}
local function HookChatFrames()
    for i = 1, (NUM_CHAT_WINDOWS or 10) do
        local cf = _G["ChatFrame" .. i]
        if cf and not hooked[cf] and cf.AddMessage and cf.historyBuffer then
            hooked[cf] = true
            hooksecurefunc(cf, "AddMessage", function(self, text) pcall(AfterAddMessage, self, text) end)
        end
    end
end

-- ---------------------------------------------------------------------------
-- Events
-- ---------------------------------------------------------------------------
local ev = CreateFrame("Frame")
ev:SetScript("OnEvent", function(_, event, ...)
    if event == "PLAYER_LOGIN" then
        AddMenus()
        pcall(HookChatFrames)
        if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and Enum and Enum.TooltipDataType then
            TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Unit, OnUnitTip)
        end
        for _, e in ipairs({ "GROUP_ROSTER_UPDATE", "GROUP_JOINED", "GROUP_LEFT",
            "NAME_PLATE_UNIT_ADDED", "PLAYER_TARGET_CHANGED", "UPDATE_MOUSEOVER_UNIT" }) do
            pcall(ev.RegisterEvent, ev, e)
        end
        for _, e in ipairs(CHAT_EVENTS) do pcall(ev.RegisterEvent, ev, e) end
        C_Timer.After(3, EM.CheckGroup)
    elseif IS_CHAT[event] then
        HeardTalking((select(2, ...)))
    elseif event == "NAME_PLATE_UNIT_ADDED" then
        local unit = ...
        if type(unit) == "string" and not Secret(unit) then See(unit) end
    elseif event == "PLAYER_TARGET_CHANGED" then
        See("target")
    elseif event == "UPDATE_MOUSEOVER_UNIT" then
        See("mouseover")
    else
        -- names in a fresh group can arrive a moment after the roster does
        EM.CheckGroup()
        C_Timer.After(2, EM.CheckGroup)
    end
end)
ev:RegisterEvent("PLAYER_LOGIN")

EM.OnChange(function() EM.CheckGroup() end)
