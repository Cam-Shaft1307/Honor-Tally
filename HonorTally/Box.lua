-- HonorTally on-screen box: live counts, streak, K/D, daily goal
local _, ns = ...

local ROW_H = 13
local LABELS = { "Session", "Today", "Lifetime", "Streak", "K/D today" }

local f = CreateFrame("Frame", "HonorTallyFrame", UIParent, "BackdropTemplate")
f:SetSize(160, 24 + #LABELS * ROW_H + 8)
f:SetFrameStrata("MEDIUM")
f:SetClampedToScreen(true)
f:SetMovable(true)
f:EnableMouse(true)
f:RegisterForDrag("LeftButton")
f:SetBackdrop({
    bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
    edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
    tile = true, tileSize = 16, edgeSize = 12,
    insets = { left = 3, right = 3, top = 3, bottom = 3 },
})
f:SetBackdropColor(0, 0, 0, 0.6)
f:SetBackdropBorderColor(0.6, 0.6, 0.6, 0.9)
f:Hide()

local title = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
title:SetPoint("TOP", 0, -7)
title:SetText("Honorable Kills")

local values = {}
for i, label in ipairs(LABELS) do
    local l = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    l:SetPoint("TOPLEFT", 10, -10 - i * ROW_H)
    l:SetText(label)
    local v = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    v:SetPoint("TOPRIGHT", -10, -10 - i * ROW_H)
    v:SetText("-")
    values[label] = v
end

-- daily goal bar
local bar = CreateFrame("StatusBar", nil, f)
bar:SetPoint("BOTTOMLEFT", 8, 7)
bar:SetPoint("BOTTOMRIGHT", -8, 7)
bar:SetHeight(10)
bar:SetStatusBarTexture("Interface\\TargetingFrame\\UI-StatusBar")
bar:SetStatusBarColor(0.85, 0.65, 0.1)
local barBg = bar:CreateTexture(nil, "BACKGROUND")
barBg:SetAllPoints()
barBg:SetColorTexture(0, 0, 0, 0.5)
local barText = bar:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
barText:SetPoint("CENTER", 0, 0)
bar:Hide()

-- "+1" pop on each kill
local plus = f:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
plus:SetPoint("LEFT", f, "RIGHT", 6, 0)
plus:SetTextColor(1, 0.82, 0)
plus:SetAlpha(0)
local pop = plus:CreateAnimationGroup()
local fade = pop:CreateAnimation("Alpha")
fade:SetFromAlpha(1); fade:SetToAlpha(0); fade:SetStartDelay(0.4); fade:SetDuration(1.1)
local rise = pop:CreateAnimation("Translation")
rise:SetOffset(0, 18); rise:SetDuration(1.5)
pop:SetScript("OnPlay", function() plus:SetAlpha(1) end)
pop:SetScript("OnFinished", function() plus:SetAlpha(0) end)

function ns.Pop(n)
    plus:SetText("+" .. n)
    pop:Stop()
    pop:Play()
end

local function Layout()
    local h = 24 + #LABELS * ROW_H + 8
    if ns.db.goal > 0 then h = h + 14 end
    f:SetHeight(h)
end

function ns.UpdateBox()
    local db = ns.db
    if not db then return end
    local c = ns.counts
    values.Session:SetText(BreakUpLargeNumbers(c.session))
    values.Today:SetText(BreakUpLargeNumbers(c.today))
    values.Lifetime:SetText(BreakUpLargeNumbers(c.lifetime))
    values.Streak:SetText(db.streak .. " |cff888888(best " .. db.bestStreak .. ")|r")
    values["K/D today"]:SetText(ns.KD(c.today, ns.Day().deaths))

    if db.goal > 0 then
        bar:Show()
        bar:SetMinMaxValues(0, db.goal)
        bar:SetValue(math.min(c.today, db.goal))
        barText:SetText(c.today >= db.goal and ("Goal done! " .. c.today .. "/" .. db.goal) or (c.today .. " / " .. db.goal))
    else
        bar:Hide()
    end
    Layout()
end
ns.OnChanged(ns.UpdateBox)

function ns.ApplyBoxPosition()
    local p = ns.db.point
    f:ClearAllPoints()
    f:SetPoint(p[1], UIParent, p[2], p[3], p[4])
    f:SetScale(ns.db.scale)
end

f:SetScript("OnMouseDown", function(self) self.dragged = false end)
f:SetScript("OnDragStart", function(self)
    if not ns.db.locked then self.dragged = true; self:StartMoving() end
end)
f:SetScript("OnDragStop", function(self)
    self:StopMovingOrSizing()
    local p, _, rp, x, y = self:GetPoint()
    ns.db.point = { p, rp, x, y }
end)
f:SetScript("OnMouseUp", function(self, button)
    if not self.dragged and (button == "LeftButton" or button == "RightButton") and ns.ToggleWindow then
        ns.ToggleWindow()
    end
end)

f:SetScript("OnEnter", function(self)
    local db = ns.db
    GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
    GameTooltip:AddLine("HonorTally")
    local s = db.session
    if s.start then
        local hrs = (time() - s.start) / 3600
        GameTooltip:AddDoubleLine("Session time", string.format("%dh %02dm", math.floor(hrs), math.floor((hrs % 1) * 60)), 1, 1, 1, 1, 1, 1)
        if hrs > 0.08 then
            GameTooltip:AddDoubleLine("Kills per hour", string.format("%.1f", ns.counts.session / hrs), 1, 1, 1, 1, 1, 1)
        end
        GameTooltip:AddDoubleLine("Deaths to players", s.deaths or 0, 1, 1, 1, 1, 1, 1)
    end
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine("Click to open the tracker window.", 0.7, 0.7, 0.7)
    GameTooltip:AddLine(db.locked and "Locked. /tally unlock to move." or "Drag to move.", 0.7, 0.7, 0.7)
    GameTooltip:Show()
end)
f:SetScript("OnLeave", function() GameTooltip:Hide() end)

ns.boxFrame = f
ns.OnLoad(function()
    ns.ApplyBoxPosition()
    f:SetShown(ns.db.shown)
    ns.UpdateBox()
end)
