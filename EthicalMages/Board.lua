-- Ethical Mages: the Scores tab (1.3). Two leaderboards side by side:
--   Top mages      guild trades with each mage (Scores.lua), coins for the top three
--   Top spenders   gold each guildie paid to Ethical mages
-- and a line under them with your own last 7 days.
local ADDON, EM = ...
local C = EM.C

local LINES, LINE_H = 12, 24
local frame, board

local function Column(page, x, title, valueHead)
    local Text = EM.UI.Text
    local col = { x = x, lines = {} }
    local h = Text(page, "GameFontNormal")
    h:SetPoint("TOPLEFT", x, -10)
    h:SetText(title)
    local vh = Text(page, "GameFontNormalSmall", nil, "RIGHT")
    vh:SetPoint("TOPRIGHT", page, "TOPLEFT", x + 370, -12)
    vh:SetText(valueHead)
    local line = page:CreateTexture(nil, "ARTWORK")
    line:SetColorTexture(C.gold[1], C.gold[2], C.gold[3], 0.35)
    line:SetPoint("TOPLEFT", h, "BOTTOMLEFT", 0, -4)
    line:SetSize(370, 1)
    for i = 1, LINES do
        local y = -34 - (i - 1) * LINE_H
        local r = {}
        if i % 2 == 0 then
            r.stripe = page:CreateTexture(nil, "BACKGROUND")
            r.stripe:SetColorTexture(1, 1, 1, 0.03)
            r.stripe:SetPoint("TOPLEFT", x - 4, y + 4)
            r.stripe:SetSize(378, LINE_H)
        end
        r.medal = page:CreateTexture(nil, "ARTWORK")
        r.medal:SetSize(16, 16)
        r.medal:SetPoint("TOPLEFT", x + 4, y)
        r.rank = Text(page, "GameFontHighlightSmall", C.grey, "RIGHT")
        r.rank:SetPoint("TOPRIGHT", page, "TOPLEFT", x + 22, y - 2)
        r.name = Text(page, "GameFontNormal")
        r.name:SetPoint("TOPLEFT", x + 30, y)
        r.name:SetWidth(200)
        r.value = Text(page, "GameFontHighlight", C.white, "RIGHT")
        r.value:SetPoint("TOPRIGHT", page, "TOPLEFT", x + 370, y)
        col.lines[i] = r
    end
    col.empty = Text(page, "GameFontHighlightSmall", C.grey)
    col.empty:SetPoint("TOPLEFT", x + 4, -40)
    col.empty:SetWidth(360)
    col.empty:SetWordWrap(true)
    return col
end

local function Fill(col, rows, nameOf, colorOf, valueOf, medalOf, emptyText)
    col.empty:SetText(#rows == 0 and emptyText or "")
    for i = 1, LINES do
        local r, d = col.lines[i], rows[i]
        local medal = d and medalOf(d)
        r.medal:SetShown(medal ~= nil)
        if medal then r.medal:SetTexture(medal) end
        r.rank:SetText((d and not medal) and (i .. ".") or "")
        r.name:SetText(d and nameOf(d) or "")
        if d then
            local c = colorOf(d)
            r.name:SetTextColor(c[1], c[2], c[3])
        end
        r.value:SetText(d and valueOf(d) or "")
    end
end

function EM.BuildBoardPage(main, holder)
    frame = main
    local page = CreateFrame("Frame", nil, holder)
    page:SetPoint("TOPLEFT", 4, -4); page:SetPoint("BOTTOMRIGHT", -4, 4)
    page:Hide()
    frame.board = page
    board = {
        mages = Column(page, 16, "Top mages", "Trades with the guild"),
        spenders = Column(page, 420, "Top spenders", "Gold on Ethical mages"),
    }
    board.me = EM.UI.Text(page, "GameFontHighlightSmall", C.white)
    -- right under the boards (the inset runs behind the info strip at the bottom of the window)
    board.me:SetPoint("TOPLEFT", 20, -34 - LINES * LINE_H - 6)
    board.me:SetPoint("TOPRIGHT", -20, -34 - LINES * LINE_H - 6)
    board.me:SetWordWrap(true)
end

local function MageColor()
    local cc = RAID_CLASS_COLORS and RAID_CLASS_COLORS.MAGE
    return cc and { cc.r, cc.g, cc.b } or C.mage
end

function EM.RefreshBoard()
    if not board then return end
    local me = EM.Me()
    Fill(board.mages, EM.TopMages(LINES),
        function(d) return d.n end,
        function() return MageColor() end,
        function(d) return d.c .. (d.c == 1 and " trade" or " trades") end,
        function(d) return d.rank and EM.MEDAL[d.rank] or nil end,
        "No trades yet. Trade with a mage (water, a portal or a tip) and they show up here.")
    Fill(board.spenders, EM.TopSpenders(LINES),
        function(d) return d.n .. ((d.n == me) and " (you)" or "") end,
        function(d) return d.n == me and C.gold or C.white end,
        function(d) return EM.PriceText(EM.PlainMoney(d.cp)) .. "|cff9d9d9d  " .. d.t .. "x|r" end,
        function() return nil end,
        "No gold spent on Ethical mages yet. Pay a mage on the Ethical list and you're on the board.")
    local cp, paid, all = EM.MyHistory(7)
    local total, t = EM.SpentBy(me or "")
    if all == 0 and total == 0 then
        board.me:SetText("|cffffd100You:|r no trades with mages yet.")
    else
        board.me:SetText(("|cffffd100You:|r %s on Ethical mages in all (%d paid trade%s). Last 7 days: %d trade%s with mages, %s to Ethical mages.")
            :format(EM.PriceText(EM.PlainMoney(total)), t, t == 1 and "" or "s", all, all == 1 and "" or "s",
                EM.PriceText(EM.PlainMoney(cp))))
    end
end
