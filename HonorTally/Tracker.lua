-- HonorTally tracker: HK counting, enemy scanning, kill attribution, deaths, streaks, alerts
local _, ns = ...
local Safe, SafeCall = ns.Safe, ns.SafeCall

ns.seen = {}      -- this session's sightings, keyed like players (GUID or "name:...")
ns.pending = {}   -- possible victims waiting to be matched to an HK credit

local CANDIDATE_WINDOW = 15 -- seconds a possible victim stays matchable
local MULTI_WINDOW = 10     -- seconds between kills for a multi-kill
local SCORE = { kb = 4, party = 3, chat = 2, witness = 1 }

local MULTI_NAMES = { [2] = "DOUBLE KILL", [3] = "TRIPLE KILL", [4] = "QUAD KILL" }
local STREAK_NAMES = { [5] = "Bloodthirsty", [10] = "Merciless", [15] = "Ruthless", [20] = "Relentless", [25] = "Warmonger" }

---------------------------------------------------------------------------
-- Reading enemy players
---------------------------------------------------------------------------
local function ReadUnit(unit)
    if not SafeCall(UnitExists, unit) or not SafeCall(UnitIsPlayer, unit) then return end

    local myFaction = SafeCall(UnitFactionGroup, "player")
    local faction = SafeCall(UnitFactionGroup, unit)
    if faction and myFaction then
        if faction == myFaction or faction == "Neutral" then return end
    elseif not SafeCall(UnitIsEnemy, "player", unit) then
        return
    end

    local guid = SafeCall(UnitGUID, unit)
    local name = SafeCall(UnitName, unit)
    if not guid and not name then return end
    local _, class = SafeCall(UnitClass, unit)
    local dead = SafeCall(UnitIsDeadOrGhost, unit)
    if dead and UnitIsFeignDeath and SafeCall(UnitIsFeignDeath, unit) then dead = false end

    return {
        guid = guid, name = name, class = class,
        level = SafeCall(UnitLevel, unit),
        race = SafeCall(UnitRace, unit),
        guild = SafeCall(GetGuildInfo, unit),
        dead = dead and true or false,
        targetingMe = SafeCall(UnitIsUnit, unit .. "target", "player") and true or false,
    }
end

-- Best info we have for a GUID / name: this session's sightings, then saved players, then the game
function ns.LookupInfo(guid, name)
    local s = (guid and ns.seen[guid]) or (name and ns.seen["name:" .. name])
    if not s and name then
        for _, v in pairs(ns.seen) do if v.name == name then s = v; break end end
    end
    local p = ns.FindPlayer(guid, name)
    local info = { guid = guid, name = name }
    for _, src in ipairs({ p or {}, s or {} }) do
        for _, f in ipairs({ "guid", "name", "class", "level", "race", "guild" }) do
            if src[f] ~= nil then info[f] = src[f] end
        end
    end
    if guid and (not info.name or not info.class) and GetPlayerInfoByGUID then
        local _, class, _, race, _, gname = SafeCall(GetPlayerInfoByGUID, guid)
        info.class = info.class or class
        info.race = info.race or race
        if gname and gname ~= "" then info.name = info.name or gname end
    end
    return info
end

---------------------------------------------------------------------------
-- Possible victims
---------------------------------------------------------------------------
-- victims already matched to a kill, so a late signal about them can't be pinned on the next kill
local credited = {}

local function RecentlyCredited(c, now)
    for _, k in ipairs({ c.guid or false, c.name or false }) do
        if k and credited[k] and now - credited[k] < 30 then return true end
    end
end

function ns.AddCandidate(c)
    local now = GetTime()
    if RecentlyCredited(c, now) then return end
    for _, p in ipairs(ns.pending) do
        if (c.guid and p.guid == c.guid) or (c.name and p.name == c.name) then
            p.guid, p.name = p.guid or c.guid, p.name or c.name
            p.kb = p.kb or c.kb
            p.score = math.max(p.score, SCORE[c.source] or 0)
            p.t = now
            return
        end
    end
    c.t, c.score = now, SCORE[c.source] or 0
    table.insert(ns.pending, c)
end

local function TakeCandidate()
    local now = GetTime()
    for i = #ns.pending, 1, -1 do
        if now - ns.pending[i].t > CANDIDATE_WINDOW then table.remove(ns.pending, i) end
    end
    local best, bi
    for i, p in ipairs(ns.pending) do
        if not best or p.score > best.score or (p.score == best.score and p.t > best.t) then best, bi = p, i end
    end
    if bi then
        table.remove(ns.pending, bi)
        if best.guid then credited[best.guid] = now end
        if best.name then credited[best.name] = now end
    end
    return best
end

---------------------------------------------------------------------------
-- Enemy alerts
---------------------------------------------------------------------------
ns.alerted = {}

function ns.IsKOS(name) return name and ns.global.kos[name] ~= nil end

local function IsNemesis(p)
    return p and p.lastKilledMe and (time() - p.lastKilledMe) < 3 * 86400
end

local function Alert(info, p)
    local db = ns.db
    if db.alerts == "off" then return end
    if SafeCall(IsInInstance) then return end -- world PvP only

    local key = info.guid or info.name
    local now = GetTime()
    if ns.alerted[key] and now - ns.alerted[key] < db.alertCooldown then return end

    local kos, nemesis = ns.IsKOS(info.name), IsNemesis(p)
    if db.alerts == "kos" and not (kos or nemesis) then return end
    ns.alerted[key] = now

    local desc = ns.Describe(info)
    if kos or nemesis then
        local text = kos and ("KOS nearby: " .. desc)
            or ("Nemesis nearby: " .. desc .. " - killed you " .. ns.Ago(p.lastKilledMe))
        if RaidNotice_AddMessage and RaidWarningFrame then
            RaidNotice_AddMessage(RaidWarningFrame, text, ChatTypeInfo and ChatTypeInfo.RAID_WARNING or { r = 1, g = 0.2, b = 0.2 })
        else
            ns.Banner(text, nil, 1, 0.2, 0.2)
        end
        if db.alertSound then ns.PlaySoundKit("RAID_WARNING", 8959) end
        ns.PingSpotted(info, p, kos and "kos" or "nemesis")
    else
        if UIErrorsFrame then UIErrorsFrame:AddMessage("Enemy: " .. desc, 1, 0.55, 0.2) end
        if db.alertSound then ns.PlaySoundKit("TELL_MESSAGE", 3081) end
    end
end

---------------------------------------------------------------------------
-- Scanning: target, focus, mouseover and nameplates
---------------------------------------------------------------------------
function ns.Observe(unit)
    if not ns.db then return end
    local info = ReadUnit(unit)
    if not info then return end

    local key = ns.PlayerKey(info.guid, info.name)
    local now = GetTime()
    local s = ns.seen[key]
    local reappeared = not s or (now - s.lastSeen) > 30
    if not s then s = {}; ns.seen[key] = s end

    -- an enemy we watched go from alive to dead is a possible victim
    if info.dead and s.alive then
        ns.AddCandidate({ guid = info.guid, name = info.name, source = "witness" })
    end
    s.alive = not info.dead
    s.lastSeen = now
    if info.targetingMe then s.lastTargetedMe = now end
    for _, f in ipairs({ "guid", "name", "class", "level", "race", "guild" }) do
        if info[f] ~= nil then s[f] = info[f] end
    end

    local p = ns.TouchPlayer(info)
    if reappeared and not info.dead then Alert(info, p) end
end

local function Scan()
    ns.Observe("target")
    ns.Observe("focus")
    ns.Observe("mouseover")
    if C_NamePlate and C_NamePlate.GetNamePlates then
        local ok, plates = pcall(C_NamePlate.GetNamePlates)
        if ok and type(plates) == "table" then
            for _, plate in ipairs(plates) do
                local unit = plate.namePlateUnitToken or (plate.UnitFrame and plate.UnitFrame.unit)
                if unit then ns.Observe(unit) end
            end
        end
    end
end

ns.On("NAME_PLATE_UNIT_ADDED", function(unit) ns.Observe(unit) end)
ns.On("PLAYER_TARGET_CHANGED", function() ns.Observe("target") end)
ns.On("UPDATE_MOUSEOVER_UNIT", function() ns.Observe("mouseover") end)

---------------------------------------------------------------------------
-- Kill signals
---------------------------------------------------------------------------
-- Your (or your pet's / party's) killing blow, with the victim's GUID
ns.On("PARTY_KILL", function(attackerGUID, targetGUID)
    attackerGUID, targetGUID = Safe(attackerGUID), Safe(targetGUID)
    if type(targetGUID) ~= "string" or not targetGUID:find("^Player%-") then return end
    local me, pet = SafeCall(UnitGUID, "player"), SafeCall(UnitGUID, "pet")
    local mine = attackerGUID and (attackerGUID == me or attackerGUID == pet)
    local info = ns.LookupInfo(targetGUID)
    ns.AddCandidate({ guid = targetGUID, name = info.name, kb = mine and true or false, source = mine and "kb" or "party" })
end)

-- "<Name> dies, honorable kill ..." chat line, turned into a pattern from the game's own strings
local honorPatterns
local function BuildHonorPatterns()
    honorPatterns = {}
    for _, g in ipairs({ "COMBATLOG_HONORGAIN", "COMBATLOG_HONORGAIN_NO_RANK", "COMBATLOG_HONORGAIN_EXHAUSTION1" }) do
        local s = _G[g]
        if type(s) == "string" and (s:find("^%%s") or s:find("^%%1%$s")) then
            local p = s:gsub("([%(%)%.%+%-%*%?%[%]%^%$])", "%%%1")
            p = p:gsub("%%%d%$s", "(.-)"):gsub("%%s", "(.-)")
            p = p:gsub("%%%d%$d", "%%d+"):gsub("%%d", "%%d+")
            table.insert(honorPatterns, "^" .. p .. "$")
        end
    end
end

ns.On("CHAT_MSG_COMBAT_HONOR_GAIN", function(text)
    C_Timer.After(0.5, ns.UpdateCounts)
    text = Safe(text)
    if type(text) ~= "string" then return end
    if not honorPatterns then BuildHonorPatterns() end
    for _, p in ipairs(honorPatterns) do
        local name = text:match(p)
        if name and name ~= "" then
            ns.AddCandidate({ name = name, guid = ns.LookupInfo(nil, name).guid, source = "chat" })
            break
        end
    end
end)

ns.On("UNIT_DIED", function(guid)
    guid = Safe(guid)
    if type(guid) == "string" and guid:find("^Player%-") and ns.seen[guid] then
        ns.AddCandidate({ guid = guid, name = ns.seen[guid].name, source = "witness" })
    end
end)

---------------------------------------------------------------------------
-- Banner for streaks and multi-kills
---------------------------------------------------------------------------
local banner = CreateFrame("Frame", nil, UIParent)
banner:SetSize(700, 90)
banner:SetPoint("TOP", 0, -170)
banner:SetFrameStrata("HIGH")
banner:SetAlpha(0)
local bMain = banner:CreateFontString(nil, "OVERLAY")
bMain:SetFont(STANDARD_TEXT_FONT, 34, "THICKOUTLINE")
bMain:SetPoint("TOP")
local bSub = banner:CreateFontString(nil, "OVERLAY")
bSub:SetFont(STANDARD_TEXT_FONT, 18, "OUTLINE")
bSub:SetPoint("TOP", bMain, "BOTTOM", 0, -6)
local bAnim = banner:CreateAnimationGroup()
local bFade = bAnim:CreateAnimation("Alpha")
bFade:SetFromAlpha(1); bFade:SetToAlpha(0); bFade:SetStartDelay(2); bFade:SetDuration(0.8)
bAnim:SetScript("OnPlay", function() banner:SetAlpha(1) end)
bAnim:SetScript("OnFinished", function() banner:SetAlpha(0) end)

function ns.Banner(main, sub, r, g, b)
    bMain:SetText(main)
    bMain:SetTextColor(r or 1, g or 0.82, b or 0)
    bSub:SetText(sub or "")
    bAnim:Stop()
    bAnim:Play()
end

---------------------------------------------------------------------------
-- Recording kills
---------------------------------------------------------------------------
ns.multi = { count = 0, last = 0 }

local function RecordKill()
    local db = ns.db
    local c = TakeCandidate()
    local info = c and ns.LookupInfo(c.guid, c.name) or {}
    local zone, sub, where = ns.Where()

    table.insert(db.kills, 1, {
        t = time(), guid = info.guid, name = info.name, class = info.class, level = info.level,
        race = info.race, guild = info.guild, zone = zone, sub = sub, where = where,
        kb = c and c.kb or false,
    })
    ns.Trim(db.kills)
    db.zones[zone] = (db.zones[zone] or 0) + 1
    db.session.kills = (db.session.kills or 0) + 1
    if info.guid or info.name then
        local p = ns.TouchPlayer(info, true)
        if p then p.kills = (p.kills or 0) + 1; p.lastKilled = time() end
    end

    -- streaks and multi-kills
    db.streak = db.streak + 1
    if db.streak > db.bestStreak then db.bestStreak = db.streak end
    local now = GetTime()
    if now - ns.multi.last <= MULTI_WINDOW then ns.multi.count = ns.multi.count + 1 else ns.multi.count = 1 end
    ns.multi.last = now
end

local function Announce()
    if not ns.db.announce then return end
    local db, m = ns.db, ns.multi.count
    local streakName = (db.streak >= 30 and db.streak % 5 == 0) and "Unstoppable" or STREAK_NAMES[db.streak]
    local multiName = m >= 5 and "MASSACRE" or MULTI_NAMES[m]
    if multiName then
        ns.Banner(multiName, streakName and (streakName .. " - " .. db.streak .. " kill streak") or nil, 1, 0.3, 0.1)
    elseif streakName then
        ns.Banner(streakName, db.streak .. " kills without dying", 1, 0.82, 0)
        ns.PlaySoundKit("RAID_WARNING", 8959)
    end
end

function ns.OnHonorableKills(n)
    for _ = 1, n do RecordKill() end
    if ns.db.sound then pcall(PlaySoundFile, ns.SOUND_KILL, ns.db.soundChannel) end
    if ns.Pop then ns.Pop(n) end
    Announce()
end

---------------------------------------------------------------------------
-- HK counter (the game's own lifetime total)
---------------------------------------------------------------------------
local function ReadLifetime()
    local hk = SafeCall(GetPVPLifetimeStats)
    if type(hk) == "number" then return hk end
end

function ns.UpdateCounts()
    local db = ns.db
    if not db then return end
    local life = ReadLifetime()
    if not life then return end
    -- right after login the game can report 0 before stats arrive
    if life == 0 and (db.lastLifetime or 0) > 0 then return end

    if db.sessionBase == nil or life < db.sessionBase then db.sessionBase = life end
    local today = ns.DayKey()
    if db.dayKey ~= today or db.dayBase == nil or life < db.dayBase then
        db.dayKey, db.dayBase = today, life
    end

    local c = ns.counts
    c.lifetime, c.session, c.today = life, life - db.sessionBase, life - db.dayBase

    local delta = ns.lastLifetime and (life - ns.lastLifetime) or 0
    ns.lastLifetime = life
    db.lastLifetime = life
    -- a huge jump is the game loading stats, not real kills
    if delta > 0 and delta <= 20 then ns.OnHonorableKills(delta) end
    ns.NotifyChanged()
end

---------------------------------------------------------------------------
-- Deaths
---------------------------------------------------------------------------
local lastRecap = 0

local function RecapHasEvents(id)
    if C_DeathRecap.HasRecapEvents then
        return SafeCall(C_DeathRecap.HasRecapEvents, id) and true or false
    end
    local ev = SafeCall(C_DeathRecap.GetRecapEvents, id)
    return type(ev) == "table" and #ev > 0
end

local function KillerFromRecap()
    if not (C_DeathRecap and C_DeathRecap.GetRecapEvents) then return end
    local found
    for id = lastRecap + 1, lastRecap + 30 do
        if RecapHasEvents(id) then found = id elseif found then break end
    end
    if not found then return end
    lastRecap = found

    local events = SafeCall(C_DeathRecap.GetRecapEvents, found)
    if type(events) ~= "table" then return end
    local me = SafeCall(UnitGUID, "player")
    local best, bestT
    for i, e in ipairs(events) do
        if type(e) == "table" then
            local src = Safe(e.sourceGUID)
            if type(src) == "string" and src:find("^Player%-") and src ~= me then
                local t = Safe(e.timestamp) or -i
                if not bestT or t > bestT then best, bestT = e, t end
            end
        end
    end
    if best then
        return { guid = Safe(best.sourceGUID), name = Safe(best.sourceName), spell = Safe(best.spellName) }
    end
end

-- Fallback: the enemy player most recently seen targeting you
local function KillerFromTargeting()
    local now, best = GetTime(), nil
    for _, s in pairs(ns.seen) do
        if s.lastTargetedMe and now - s.lastTargetedMe < 10 and (not best or s.lastTargetedMe > best.lastTargetedMe) then
            best = s
        end
    end
    if best then return { guid = best.guid, name = best.name, guess = true } end
end

local function RecordDeath()
    local db = ns.db
    local k = KillerFromRecap() or KillerFromTargeting()
    if not k then return end -- not killed by an enemy player

    local info = ns.LookupInfo(k.guid, k.name)
    local zone, sub, where = ns.Where()
    table.insert(db.deaths, 1, {
        t = time(), guid = info.guid, name = info.name, class = info.class, level = info.level,
        race = info.race, guild = info.guild, spell = k.spell, zone = zone, sub = sub, where = where,
        guess = k.guess,
    })
    ns.Trim(db.deaths)
    ns.Day().deaths = ns.Day().deaths + 1
    db.session.deaths = (db.session.deaths or 0) + 1
    local p = ns.TouchPlayer(info, true)
    if p then p.deaths = (p.deaths or 0) + 1; p.lastKilledMe = time() end
    ns.NotifyChanged()
end

ns.On("PLAYER_DEAD", function()
    local db = ns.db
    if not db then return end
    if db.streak >= 5 and db.announce then
        ns.Banner("Streak ended", db.streak .. " kills", 0.7, 0.7, 0.7)
    end
    db.streak = 0
    ns.multi.count = 0
    C_Timer.After(1, RecordDeath) -- give the death recap a moment to fill in
    ns.NotifyChanged()
end)

---------------------------------------------------------------------------
-- Startup
---------------------------------------------------------------------------
ns.On("PLAYER_ENTERING_WORLD", function(isInitialLogin)
    local db = ns.db
    if isInitialLogin then
        db.sessionBase = nil
        db.session = { start = time(), kills = 0, deaths = 0 }
    elseif not db.session.start then
        db.session = { start = time(), kills = 0, deaths = 0 }
    end
    C_Timer.After(2, ns.UpdateCounts)
end)

for _, e in ipairs({ "PLAYER_PVP_KILLS_CHANGED", "HONOR_XP_UPDATE" }) do
    ns.On(e, function() C_Timer.After(0.5, ns.UpdateCounts) end)
end

ns.OnLoad(function()
    C_Timer.NewTicker(1, Scan)
    C_Timer.NewTicker(5, ns.UpdateCounts) -- fallback if an event never fires
end)
