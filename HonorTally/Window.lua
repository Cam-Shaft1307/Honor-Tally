-- HonorTally tracker window: Kills, Deaths, Enemies, Stats
local _, ns = ...

local ROW_H = 18
local WIDTH, HEIGHT = 620, 430
local TABS = { "Kills", "Deaths", "Enemies", "Stats" }

local W = CreateFrame("Frame", "HonorTallyWindow", UIParent, "BasicFrameTemplateWithInset")
W:SetSize(WIDTH, HEIGHT)
W:SetPoint("CENTER")
W:SetFrameStrata("DIALOG")
W:SetMovable(true)
W:EnableMouse(true)
W:RegisterForDrag("LeftButton")
W:SetScript("OnDragStart", W.StartMoving)
W:SetScript("OnDragStop", W.StopMovingOrSizing)
W:SetClampedToScreen(true)
W:Hide()
tinsert(UISpecialFrames, "HonorTallyWindow") -- Esc closes it

local title = W:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
title:SetPoint("TOP", 0, -5)
title:SetText("HonorTally - World PvP")

W.tab = "Kills"
local tabButtons = {}
for i, name in ipairs(TABS) do
    local b = CreateFrame("Button", nil, W, "UIPanelButtonTemplate")
    b:SetSize(100, 22)
    b:SetPoint("TOPLEFT", 12 + (i - 1) * 104, -30)
    b:SetText(name)
    b:SetScript("OnClick", function()
        W.tab = name
        W.scroll:SetVerticalScroll(0)
        ns.UpdateWindow()
    end)
    tabButtons[name] = b
end

local summary = W:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
summary:SetPoint("TOPLEFT", 16, -60)
summary:SetPoint("TOPRIGHT", -16, -60)
summary:SetJustifyH("LEFT")

local scroll = CreateFrame("ScrollFrame", nil, W, "UIPanelScrollFrameTemplate")
scroll:SetPoint("TOPLEFT", 12, -78)
scroll:SetPoint("BOTTOMRIGHT", -32, 12)
W.scroll = scroll
local content = CreateFrame("Frame", nil, scroll)
content:SetSize(WIDTH - 50, 1)
scroll:SetScrollChild(content)

local rows = {}
local function GetRow(i)
    local r = rows[i]
    if r then return r end
    r = CreateFrame("Frame", nil, content)
    r:SetSize(WIDTH - 50, ROW_H)
    r:SetPoint("TOPLEFT", 0, -(i - 1) * ROW_H)
    r.text = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    r.text:SetPoint("LEFT", 4, 0)
    r.text:SetPoint("RIGHT", -64, 0)
    r.text:SetJustifyH("LEFT")
    r.text:SetWordWrap(false)
    r.btn = CreateFrame("Button", nil, r, "UIPanelButtonTemplate")
    r.btn:SetSize(58, 16)
    r.btn:SetPoint("RIGHT", -2, 0)
    r.btn:SetScript("OnClick", function(self)
        ns.ToggleKOS(self.playerName)
        ns.UpdateWindow()
    end)
    rows[i] = r
    return r
end

local function Render(lines)
    for i, line in ipairs(lines) do
        local r = GetRow(i)
        r.text:SetText(line.text)
        if line.name then
            r.btn.playerName = line.name
            r.btn:SetText(ns.IsKOS(line.name) and "Un-KOS" or "KOS")
            r.btn:Show()
        else
            r.btn:Hide()
        end
        r:Show()
    end
    for i = #lines + 1, #rows do rows[i]:Hide() end
    content:SetHeight(math.max(1, #lines * ROW_H))
end

local function WhereText(e)
    local s = e.zone or "Unknown"
    if e.sub then s = e.sub .. ", " .. s end
    if e.where == "pvp" then s = s .. " |cff8888ff[BG]|r" elseif e.where == "arena" then s = s .. " |cff8888ff[Arena]|r" end
    return "|cff999999" .. s .. "|r"
end

---------------------------------------------------------------------------
-- Tabs
---------------------------------------------------------------------------
local builders = {}

function builders.Kills()
    local lines = {}
    for _, k in ipairs(ns.db.kills) do
        lines[#lines + 1] = {
            text = "|cffbbbbbb" .. ns.FmtTime(k.t) .. "|r  " .. ns.Describe(k) .. "  " .. WhereText(k)
                .. (k.kb and "  |cffffd100KB|r" or ""),
            name = k.name,
        }
    end
    if #lines == 0 then lines[1] = { text = "No kills logged yet. Go get some." } end
    return lines
end

function builders.Deaths()
    local lines = {}
    for _, d in ipairs(ns.db.deaths) do
        lines[#lines + 1] = {
            text = "|cffbbbbbb" .. ns.FmtTime(d.t) .. "|r  " .. ns.Describe(d)
                .. (d.spell and ("  |cffff8080" .. d.spell .. "|r") or "") .. "  " .. WhereText(d)
                .. (d.guess and "  |cff888888(best guess)|r" or ""),
            name = d.name,
        }
    end
    if #lines == 0 then lines[1] = { text = "No deaths to enemy players logged. Keep it that way." } end
    return lines
end

function builders.Enemies()
    local list = {}
    for _, p in pairs(ns.global.players) do
        if p.name then list[#list + 1] = p end
    end
    table.sort(list, function(a, b)
        local ka, kb = ns.IsKOS(a.name), ns.IsKOS(b.name)
        if ka ~= kb then return ka end
        return (a.lastSeen or 0) > (b.lastSeen or 0)
    end)
    local lines = {}
    for i = 1, math.min(#list, 400) do
        local p = list[i]
        local tags = ""
        if ns.IsKOS(p.name) then tags = tags .. " |cffff3030[KOS]|r" end
        if p.lastKilledMe and time() - p.lastKilledMe < 3 * 86400 then tags = tags .. " |cffff8000[Nemesis]|r" end
        lines[#lines + 1] = {
            text = ns.Describe(p) .. tags .. "  |cff80ff80K " .. (p.kills or 0) .. "|r / |cffff8080D " .. (p.deaths or 0) .. "|r"
                .. "  |cff999999seen " .. ns.Ago(p.lastSeen) .. (p.lastZone and (" in " .. p.lastZone) or "") .. "|r",
            name = p.name,
        }
    end
    if #lines == 0 then lines[1] = { text = "No enemy players seen yet. Players show up here once you target, mouse over or see their nameplate." } end
    return lines
end

local function Header(lines, s) lines[#lines + 1] = { text = " " }; lines[#lines + 1] = { text = "|cffffd100" .. s .. "|r" } end
local function Line(lines, label, value) lines[#lines + 1] = { text = "   " .. label .. ":  |cffffffff" .. tostring(value) .. "|r" } end

local function TopN(map, n)
    local list = {}
    for k, v in pairs(map) do list[#list + 1] = { k = k, v = v } end
    table.sort(list, function(a, b) return a.v > b.v end)
    local out = {}
    for i = 1, math.min(n, #list) do out[i] = list[i] end
    return out
end

function builders.Stats()
    local db, c, lines = ns.db, ns.counts, {}
    local logged, deaths = #db.kills, #db.deaths

    lines[#lines + 1] = { text = "|cffffd100This session|r" }
    local s = db.session
    local hrs = s.start and (time() - s.start) / 3600 or 0
    Line(lines, "Honorable kills", c.session)
    Line(lines, "Deaths to players", s.deaths or 0)
    Line(lines, "K/D", ns.KD(c.session, s.deaths or 0))
    Line(lines, "Kills per hour", hrs > 0.08 and string.format("%.1f", c.session / hrs) or "-")

    Header(lines, "Today")
    Line(lines, "Honorable kills", c.today .. (db.goal > 0 and (" / " .. db.goal .. " goal") or ""))
    Line(lines, "Deaths to players", ns.Day().deaths)
    Line(lines, "K/D", ns.KD(c.today, ns.Day().deaths))

    Header(lines, "All time")
    Line(lines, "Honorable kills (game total)", BreakUpLargeNumbers(c.lifetime))
    Line(lines, "Kills logged by HonorTally", logged)
    Line(lines, "Deaths logged", deaths)
    Line(lines, "Logged K/D", ns.KD(logged, deaths))
    Line(lines, "Current streak", db.streak)
    Line(lines, "Best streak", db.bestStreak)

    Header(lines, "Top zones")
    local zones = TopN(db.zones, 8)
    if #zones == 0 then Line(lines, "None yet", "-") end
    for _, z in ipairs(zones) do Line(lines, z.k, z.v) end

    local byClass, victims, nemeses = {}, {}, {}
    for _, k in ipairs(db.kills) do
        if k.class then byClass[k.class] = (byClass[k.class] or 0) + 1 end
    end
    for _, p in pairs(ns.global.players) do
        if p.name and (p.kills or 0) > 0 then victims[ns.Describe(p)] = p.kills end
        if p.name and (p.deaths or 0) > 0 then nemeses[ns.Describe(p)] = p.deaths end
    end

    Header(lines, "Kills by class")
    local classes = TopN(byClass, 12)
    if #classes == 0 then Line(lines, "None yet", "-") end
    for _, x in ipairs(classes) do Line(lines, ns.ColorName(ns.ClassName(x.k), x.k), x.v) end

    Header(lines, "Most killed")
    local v = TopN(victims, 5)
    if #v == 0 then Line(lines, "None yet", "-") end
    for _, x in ipairs(v) do Line(lines, x.k, x.v .. " kills") end

    Header(lines, "Killed you the most")
    local n = TopN(nemeses, 5)
    if #n == 0 then Line(lines, "Nobody yet", "-") end
    for _, x in ipairs(n) do Line(lines, x.k, x.v .. " deaths") end
    return lines
end

---------------------------------------------------------------------------
function ns.UpdateWindow()
    if not W:IsShown() or not ns.db then return end
    for name, b in pairs(tabButtons) do
        if name == W.tab then b:LockHighlight() else b:UnlockHighlight() end
    end
    local c, db = ns.counts, ns.db
    local hrs = db.session.start and (time() - db.session.start) / 3600 or 0
    summary:SetText(string.format(
        "Today |cffffffff%d|r kills  ·  |cffffffff%d|r deaths  ·  K/D |cffffffff%s|r  ·  Streak |cffffffff%d|r (best %d)  ·  |cffffffff%s|r kills/hr",
        c.today, ns.Day().deaths, ns.KD(c.today, ns.Day().deaths), db.streak, db.bestStreak,
        hrs > 0.08 and string.format("%.1f", c.session / hrs) or "-"))
    Render(builders[W.tab]())
end
ns.OnChanged(ns.UpdateWindow)

function ns.ToggleWindow(tab)
    if tab then W.tab = tab end
    if W:IsShown() and not tab then W:Hide() else W:Show(); ns.UpdateWindow() end
end

-- keep the Enemies tab fresh while it's open
local elapsed = 0
W:SetScript("OnUpdate", function(_, dt)
    elapsed = elapsed + dt
    if elapsed > 2 then
        elapsed = 0
        if W.tab == "Enemies" or W.tab == "Stats" then ns.UpdateWindow() end
    end
end)
