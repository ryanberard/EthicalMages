-- Ethical Mages: guild sync over hidden addon messages (LibForever + AceComm, which split long messages,
-- throttle sends and retry what an addon-chat lockdown refused).
--
-- Messages (fields separated by tab; a dump has one entry per line):
--   E <tab> 1 <tab> entry        one change, to GUILD, when you add, edit or remove a name
--   Q <tab> 1 <tab> digest       "here is what I have" at login or /em sync, to GUILD
--   C <tab> 1 <tab> name         "I'll answer that one", to GUILD, so the others stay quiet
--   B <tab> 1 \n entry \n ...    many entries: the answer to Q (WHISPER), or what the asker had that the
--                                answer lacked (GUILD)
--   S <tab> 1 <tab> since        1.2.2, right after Q: "I last synced at <since>", so the answer can carry only
--                                the changes this PC got after that time. Older versions ignore S and still
--                                get (and send) whole lists, so every version keeps syncing with every other.
--   B <tab> 1 <tab> D \n ...     1.2.2: an answer that holds only those recent changes
-- Anyone in the guild can change any name. The newest change wins everywhere (EM.Newer).
local ADDON, EM = ...
local LIB = EM.LIB

local PREFIX = "EthicalMages"

local pending = {}        -- [asker key] = timer: our answer waiting to go
local sinceOf = {}        -- [asker key] = { since, at }: when that asker said it last synced (S), heard at GetTime
local askedAt = 0         -- when we last sent a Q (GetTime)
local askSince = 0        -- the "since" we sent with it (0 = we asked for everything)
local askServer = 0       -- the server time we sent it at

EM.SYNC_MARGIN = 10 * 60          -- seconds taken off "since", for clocks and messages in flight
EM.FULL_SYNC_DAYS = 7             -- ask for the whole list again after this long without a sync
EM.sync = { lastWith = nil, lastAt = nil, sent = 0, heard = 0 }

local function Send(text, dist, target, prio)
    if not IsInGuild() then return false end
    local ok, sent = pcall(LIB.Send, PREFIX, text, dist, target, prio)
    if ok and sent then EM.sync.sent = EM.sync.sent + 1 end
    return ok and sent
end

function EM.Broadcast(e)
    Send("E\t1\t" .. EM.Serialize(e), "GUILD")
end

--- Many changes in one message (a restore): guildies apply it like a sync.
function EM.BroadcastMany(list)
    if #list == 0 then return end
    local lines = { "B\t1" }
    for _, e in ipairs(list) do lines[#lines + 1] = EM.Serialize(e) end
    Send(table.concat(lines, "\n"), "GUILD", nil, "BULK")
end

-- Our answer: every entry, or (since > 0) only those this PC got at or after since.
local function Dump(since)
    local lines = { since > 0 and "B\t1\tD" or "B\t1" }
    for _, e in pairs(EM.Store().entries) do
        if since == 0 or (e.r or e.ts or 0) >= since then lines[#lines + 1] = EM.Serialize(e) end
    end
    return table.concat(lines, "\n")
end

-- What to ask for: changes since our last sync, or everything when we never synced or it was long ago.
local function SinceForAsk()
    local last = tonumber(EM.Store().syncedAt)
    if not last or EM.Now() - last > EM.FULL_SYNC_DAYS * 86400 then return 0 end
    return math.max(1, last - EM.SYNC_MARGIN)
end

--- Ask the guild for what we're missing.
function EM.Ask(manual)
    if not IsInGuild() or not EM.GuildName() then
        if manual then EM.Print("Not in a guild (or the guild hasn't loaded yet). The lists stay on this PC.") end
        return
    end
    askedAt, askServer, askSince = GetTime(), EM.Now(), SinceForAsk()
    Send("Q\t1\t" .. EM.Digest(), "GUILD")
    if askSince > 0 then Send("S\t1\t" .. askSince, "GUILD") end
    if manual then EM.Print("Asked the guild for updates. Guildies with the addon answer within 15 seconds.") end
end

local function Answer(asker, rawAsker)
    pending[asker] = nil
    local s = sinceOf[asker]
    sinceOf[asker] = nil
    -- only an S heard with this question (a minute at most) counts; otherwise send everything
    local since = (s and GetTime() - s.at <= 60) and s.since or 0
    if not Send("C\t1\t" .. asker, "GUILD") then return end
    -- after the claim, so the asker has heard us on the guild channel (whispers are only taken from guildies)
    C_Timer.After(2, function() Send(Dump(since), "WHISPER", rawAsker, "BULK") end)
end

local function OnBulk(body, dist, sender)
    local got, applied = {}, {}
    local delta = body:sub(1, 2) == "D\n" or body == "D"   -- an answer with only the recent changes (1.2.2)
    if delta then body = body:sub(3) end
    for line in body:gmatch("[^\n]+") do
        local e = EM.Parse(line)
        if e then
            got[EM.Id(e.n)] = e
            local ok, old = EM.Apply(e, sender, true)
            if ok then applied[#applied + 1] = { e = e, old = old } end
        end
    end
    -- A few changes get their own rows on the Changes tab (with Undo); more than that, one summary row,
    -- so a first sync doesn't push the real history out.
    local changed = #applied
    if changed > 0 and changed <= 3 then
        for _, a in ipairs(applied) do EM.LogChange(EM.Store(), a.e, a.old, sender) end
    elseif changed > 3 then
        EM.LogSummary("sync", sender, changed)
    end
    if dist ~= "WHISPER" then return end
    -- The answer to our Q: tell the guild what we had that it didn't (changes made while they were offline).
    -- After a short answer, only what we got since that same time can be missing on their side.
    EM.sync.lastWith, EM.sync.lastAt = sender, EM.Now()
    local s = EM.Store()
    s.syncedAt = askServer > 0 and askServer or EM.Now()
    local push = {}
    for id, e in pairs(s.entries) do
        local theirs = got[id]
        local recent = not delta or (e.r or e.ts or 0) >= askSince
        if recent and (not theirs or EM.Newer(e, theirs)) then push[#push + 1] = EM.Serialize(e) end
    end
    if #push > 0 then Send("B\t1\n" .. table.concat(push, "\n"), "GUILD", nil, "BULK") end
    if changed > 0 or #push > 0 then
        EM.Print(("Synced with %s: %d update%s in, %d out."):format(sender, changed, changed == 1 and "" or "s", #push))
    end
end

local function OnMessage(_, text, dist, rawSender)
    if type(text) ~= "string" or EM.Secret(text) then return end
    local sender = EM.PlayerKey(rawSender)
    if not sender then return end
    EM.sync.heard = EM.sync.heard + 1
    -- until our guild's name has loaded, a change would land in the "(no guild)" lists: wait for the sync
    -- that runs once it loads
    if not EM.GuildName() then return end
    local kind, ver = text:sub(1, 1), text:sub(3, 3)
    if ver ~= "1" then return end
    if kind == "E" and dist == "GUILD" then
        local e = EM.Parse(text:sub(5))
        if e then EM.Apply(e, sender) end
    elseif kind == "Q" and dist == "GUILD" then
        local theirs = text:sub(5)
        if theirs == EM.Digest() or pending[sender] then return end
        sinceOf[sender] = nil   -- a fresh question: its S (if any) follows
        local raw = rawSender
        pending[sender] = C_Timer.NewTimer(2 + math.random() * 8, function() Answer(sender, raw) end)
    elseif kind == "S" and dist == "GUILD" then
        local since = tonumber(text:sub(5))
        if since and since > 0 and since <= EM.Now() + 300 then sinceOf[sender] = { since = math.floor(since), at = GetTime() } end
    elseif kind == "C" and dist == "GUILD" then
        local asker = EM.PlayerKey(text:sub(5))
        if asker and pending[asker] then
            pending[asker]:Cancel()
            pending[asker] = nil
        end
        if asker then sinceOf[asker] = nil end
    elseif kind == "B" then
        -- a whispered dump only when we asked in the last few minutes
        if dist == "WHISPER" and GetTime() - askedAt > 180 then return end
        OnBulk(text:sub(5), dist, sender)
    end
end

function EM.InitSync()
    if not LIB.RegisterComm(PREFIX, OnMessage) then
        EM.Print("Guild sync is off: AceComm didn't load.")
        return
    end
    -- Sync with whatever guild you're in, as soon as its name is known: the guild loads a little after
    -- login (sometimes minutes on Forever), and you can join or change guilds mid-session (1.2.1).
    local syncedGuild = nil
    local function TryAsk()
        local g = EM.GuildName()
        if g then
            if g == syncedGuild then return end
            syncedGuild = g
            -- today's backup first, so it holds the lists as you left them, before the guild's changes arrive
            pcall(EM.DailyBackup)
            EM.Ask(false)
            EM.Changed()
        elseif not IsInGuild() then
            if syncedGuild ~= false then pcall(EM.DailyBackup) end
            syncedGuild = false
        end
    end
    -- after the login burst of addon traffic, then whenever the guild changes or its roster arrives,
    -- plus a slow check in case neither event fires
    C_Timer.After(12, function()
        TryAsk()
        local ev = CreateFrame("Frame")
        for _, e in ipairs({ "PLAYER_GUILD_UPDATE", "GUILD_ROSTER_UPDATE" }) do pcall(ev.RegisterEvent, ev, e) end
        ev:SetScript("OnEvent", TryAsk)
        C_Timer.NewTicker(30, TryAsk)
    end)
    -- hourly, so a session that runs past midnight still gets the next day's backup
    C_Timer.NewTicker(3600, function() pcall(EM.DailyBackup) end)
end
