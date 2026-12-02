-- Ethical Mages: who on the Ethical list is online, and where (one /who per click).
--
-- Online: shown only from real evidence, never guessed: the mage talked or advertised in chat, was seen
-- nearby, or turned up in /who, in the last 15 minutes. (1.1 also whispered every Ethical mage in secret and
-- guessed from the reply; it didn't work on Forever and was removed in 1.2.)
--
-- Where?: a /who for one name, from a click (the game answers an addon's /who only then). Forever's /who
-- ignored class searches (2026-11-30), so the name forms are tried in turn and the first that finds
-- anyone is kept (EthicalMagesDB.whoNameForm). Only the exact full name counts as found.
local ADDON, EM = ...
local Secret = EM.Secret

EM.WHERE_FOR = 15 * 60            -- how long a /who answer shows on the row
EM.EVIDENCE_FOR = 15 * 60         -- how long evidence shows a mage as Online

EM.online = {}      -- [id] = time() of the last evidence
EM.where = {}       -- [id] = { zone = "Orgrimmar", at = time() }

--- Evidence that a listed player is online (talked, advertised, seen nearby, found by /who).
function EM.MarkOnline(id)
    if not id then return end
    local was = EM.OnlineState(id)
    EM.online[id] = time()
    if was ~= "online" then EM.Changed() end
end

--- "online" when there's evidence from the last 15 minutes, else nil; and when it was last seen.
function EM.OnlineState(id)
    local at = EM.online[id]
    if type(at) == "number" and time() - at <= EM.EVIDENCE_FOR then return "online", at end
    return nil, at
end

-- ---------------------------------------------------------------------------
-- Where?: one /who for one name, from a click
-- ---------------------------------------------------------------------------
local whoFor = nil      -- { id, e, form, at }
local tries = {}        -- [id] = the form the next click tries for this mage
local muted = {}

-- The game's own who windows open on any who answer; keep them shut while ours is out.
local function Hush()
    for _, name in ipairs({ "LFGWhoListFrame", "FriendsFrame", "WhoFrame" }) do
        local f = _G[name]
        if type(f) == "table" and f.IsEventRegistered and not muted[name] then
            local okR, reg = pcall(f.IsEventRegistered, f, "WHO_LIST_UPDATE")
            local okV, shown = pcall(f.IsVisible, f)
            if okR and reg == true and okV and not shown and pcall(f.UnregisterEvent, f, "WHO_LIST_UPDATE") then
                muted[name] = f
            end
        end
    end
end

local function Release()
    whoFor = nil
    for name, f in pairs(muted) do
        pcall(f.RegisterEvent, f, "WHO_LIST_UPDATE")
        muted[name] = nil
    end
    if C_FriendList and C_FriendList.SetWhoToUi then pcall(C_FriendList.SetWhoToUi, false) end
end

local function NameForms(e)
    local ntag = (type(WHO_TAG_NAME) == "string" and WHO_TAG_NAME ~= "") and WHO_TAG_NAME or "n-"
    local first = e.n:match("^(%S+)") or e.n
    return {
        ntag .. '"' .. e.n .. '"',        -- n-"Hammor Bladmagix"
        e.n,                              -- Hammor Bladmagix
        ntag .. '"' .. first .. '"',      -- n-"Hammor"
        first,                            -- Hammor
    }
end

function EM.WhereBusy() return whoFor ~= nil end

--- Call from a click. Returns true when the game took the question.
function EM.WhereIs(e)
    if whoFor then return false, "Still waiting on the last search. Try again in a few seconds." end
    local f = C_FriendList
    if not (f and f.SendWho and f.GetNumWhoResults and f.GetWhoInfo) then return false, "This client has no /who for addons." end
    local id = EM.Id(e.n)
    local forms = NameForms(e)
    local form = tries[id] or EM.db.whoNameForm or 1
    if form > #forms then form = 1 end
    local origin = (Enum and Enum.SocialWhoOrigin and Enum.SocialWhoOrigin.Social) or 1
    Hush()
    if f.SetWhoToUi then pcall(f.SetWhoToUi, true) end
    if not pcall(f.SendWho, forms[form], origin) then
        Release()
        return false, "The game refused the /who."
    end
    whoFor = { id = id, e = e, form = form, forms = #forms, at = GetTime() }
    EM.Changed()
    local mine = whoFor
    C_Timer.After(8, function()
        if whoFor == mine then
            Release()
            EM.Print("No answer from /who. The game limits how often it runs; wait a few seconds and click Where? again.")
            EM.Changed()
        end
    end)
    return true
end

local function OnWho()
    local q = whoFor
    if not q then return end
    local okN, n = pcall(C_FriendList.GetNumWhoResults)
    if not okN or Secret(n) or type(n) ~= "number" then n = 0 end
    -- the full name only: a first-name search can find a stranger with the same first name
    local hit
    for i = 1, math.min(n, 50) do
        local ok, info = pcall(C_FriendList.GetWhoInfo, i)
        if ok and type(info) == "table" and not Secret(info.fullName) then
            local key = EM.PlayerKey(info.fullName)
            if key and key:lower() == q.id then hit = info end
        end
    end
    Release()
    local e = q.e
    if hit then
        tries[q.id] = nil
        EM.db.whoNameForm = q.form
        local zone = (not Secret(hit.area) and type(hit.area) == "string" and hit.area ~= "") and hit.area or "an unknown zone"
        EM.where[q.id] = { zone = zone, at = time() }
        EM.MarkOnline(q.id)
        if zone == "Orgrimmar" and EM.AddSighting then EM.AddSighting(q.id, zone, hit.fullName, "who") end
        EM.Print("|c" .. EM.HEX.mage .. e.n .. "|r is in " .. zone .. ".")
    elseif q.form < q.forms then
        tries[q.id] = q.form + 1
        EM.Print(("/who didn't find %s with search %d of %d. Click Where? again in a few seconds to try the next one.")
            :format(e.n, q.form, q.forms))
    else
        tries[q.id] = nil
        EM.Print(("/who can't find %s. They may be offline, or on another layer."):format(e.n))
    end
    EM.Changed()
end

-- ---------------------------------------------------------------------------
-- Events
-- ---------------------------------------------------------------------------
local ev = CreateFrame("Frame")
ev:SetScript("OnEvent", function(_, event)
    if event == "PLAYER_LOGIN" then
        pcall(ev.RegisterEvent, ev, "WHO_LIST_UPDATE")
    elseif event == "WHO_LIST_UPDATE" then
        OnWho()
    end
end)
ev:RegisterEvent("PLAYER_LOGIN")
