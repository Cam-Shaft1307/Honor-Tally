-- HonorTally core: saved data, events, shared helpers
local ADDON_NAME, ns = ...
ns.ADDON_NAME = ADDON_NAME
ns.SOUND_KILL = "Interface\\AddOns\\HonorTally\\Media\\Intervention.mp3"

local MAX_LOG = 1000      -- kills / deaths kept per character
local MAX_PLAYERS = 3000  -- enemy players remembered per account

ns.CHAR_DEFAULTS = {
    -- box
    locked = false, shown = true, scale = 1, point = { "CENTER", "CENTER", 0, 220 },
    -- kill sound
    sound = true, soundChannel = "Master",
    -- streak / multi-kill banners
    announce = true,
    -- enemy alerts: "all" | "kos" | "off"
    alerts = "all", alertSound = true, alertCooldown = 120,
    -- map pins for KOS / nemesis sightings; share: "off" | "party" | "guild"
    pins = true, pinTrack = false, pinShare = "off",
    -- daily HK goal (0 = off)
    goal = 0,
    -- data
    kills = {}, deaths = {}, zones = {}, daily = {},
    streak = 0, bestStreak = 0,
    session = {},
}
ns.GLOBAL_DEFAULTS = { players = {}, kos = {} }

ns.counts = { session = 0, today = 0, lifetime = 0 }

---------------------------------------------------------------------------
-- Secret-value-safe helpers (Forever hands addons "secret" values in some situations)
---------------------------------------------------------------------------
local function IsSecret(v) return issecretvalue and issecretvalue(v) or false end

function ns.Safe(v)
    if IsSecret(v) then return nil end
    return v
end

local function pack(...) return { n = select("#", ...), ... } end

-- Calls fn safely and returns its results with any secret values replaced by nil
function ns.SafeCall(fn, ...)
    if type(fn) ~= "function" then return end
    local r = pack(pcall(fn, ...))
    if not r[1] then return end
    for i = 2, r.n do
        if IsSecret(r[i]) then r[i] = nil end
    end
    return unpack(r, 2, r.n)
end

function ns.DayKey(t) return date("%Y-%m-%d", t) end

function ns.Day(key)
    key = key or ns.DayKey()
    local d = ns.db.daily[key]
    if not d then d = { deaths = 0 }; ns.db.daily[key] = d end
    return d
end

function ns.Where()
    local zone = ns.SafeCall(GetZoneText) or "Unknown"
    local sub = ns.SafeCall(GetSubZoneText)
    if sub == "" or sub == zone then sub = nil end
    local _, itype = ns.SafeCall(IsInInstance)
    return zone, sub, itype or "none"
end

function ns.Trim(list, max)
    for i = #list, (max or MAX_LOG) + 1, -1 do list[i] = nil end
end
ns.MAX_LOG = MAX_LOG

---------------------------------------------------------------------------
-- Remembered enemy players (account-wide)
---------------------------------------------------------------------------
function ns.PlayerKey(guid, name)
    if guid then return guid end
    if name then return "name:" .. name end
end

function ns.FindPlayer(guid, name)
    local players = ns.global.players
    if guid and players[guid] then return players[guid], guid end
    if name then
        if players["name:" .. name] then return players["name:" .. name], "name:" .. name end
        -- fall back to the most recently seen player with that name
        local best, bestKey
        for k, p in pairs(players) do
            if p.name == name and (not best or (p.lastSeen or 0) > (best.lastSeen or 0)) then
                best, bestKey = p, k
            end
        end
        return best, bestKey
    end
end

-- Create or update a remembered player from whatever info we have
function ns.TouchPlayer(info, noSeen)
    if not (info.guid or info.name) then return end
    local p, key = ns.FindPlayer(info.guid, info.name)
    if not p then
        key = ns.PlayerKey(info.guid, info.name)
        p = { kills = 0, deaths = 0 }
        ns.global.players[key] = p
    elseif info.guid and key ~= info.guid then
        -- upgrade a name-only entry to a GUID entry
        ns.global.players[key] = nil
        ns.global.players[info.guid] = p
    end
    for _, f in ipairs({ "name", "class", "level", "race", "guild" }) do
        if info[f] ~= nil and info[f] ~= "" then p[f] = info[f] end
    end
    if not noSeen then
        p.lastSeen = time()
        p.lastZone = ns.Where()
    end
    return p
end

local function PrunePlayers()
    local list = {}
    for k, p in pairs(ns.global.players) do list[#list + 1] = { k = k, t = p.lastSeen or 0, keep = (p.kills or 0) + (p.deaths or 0) > 0 } end
    if #list <= MAX_PLAYERS then return end
    table.sort(list, function(a, b)
        if a.keep ~= b.keep then return a.keep end
        return a.t > b.t
    end)
    for i = MAX_PLAYERS + 1, #list do ns.global.players[list[i].k] = nil end
end

---------------------------------------------------------------------------
-- Display helpers
---------------------------------------------------------------------------
function ns.ClassName(class)
    return (class and LOCALIZED_CLASS_NAMES_MALE and LOCALIZED_CLASS_NAMES_MALE[class]) or class
end

function ns.ColorName(name, class)
    name = name or "Unknown"
    local c = class and RAID_CLASS_COLORS and RAID_CLASS_COLORS[class]
    if c and c.colorStr then return "|c" .. c.colorStr .. name .. "|r" end
    return name
end

-- "Name (60 Rogue) <Guild>"
function ns.Describe(info)
    if not info then return "|cff888888Unknown|r" end
    local s = ns.ColorName(info.name, info.class)
    local bits = {}
    if info.level then bits[#bits + 1] = (info.level > 0) and tostring(info.level) or "??" end
    if info.class then bits[#bits + 1] = ns.ClassName(info.class) end
    if #bits > 0 then s = s .. " |cffaaaaaa(" .. table.concat(bits, " ") .. ")|r" end
    if info.guild then s = s .. " |cff40c040<" .. info.guild .. ">|r" end
    return s
end

function ns.FmtTime(t)
    if ns.DayKey(t) == ns.DayKey() then return date("%H:%M", t) end
    return date("%b %d %H:%M", t)
end

function ns.Ago(t)
    local s = time() - (t or 0)
    if s < 60 then return "just now" end
    if s < 3600 then return math.floor(s / 60) .. "m ago" end
    if s < 86400 then return math.floor(s / 3600) .. "h ago" end
    return math.floor(s / 86400) .. "d ago"
end

function ns.KD(k, d)
    if d == 0 then return k > 0 and string.format("%d.0", k) or "-" end
    return string.format("%.1f", k / d)
end

function ns.Print(s) print("|cffffd100HonorTally:|r " .. s) end

function ns.PlaySoundKit(name, fallbackId)
    local id = (SOUNDKIT and SOUNDKIT[name]) or fallbackId
    if id then pcall(PlaySound, id, "Master") end
end

---------------------------------------------------------------------------
-- Events
---------------------------------------------------------------------------
local ev = CreateFrame("Frame")
ns.handlers = {}

function ns.On(event, fn)
    if not ns.handlers[event] then
        ns.handlers[event] = {}
        pcall(ev.RegisterEvent, ev, event) -- some events may not exist on this client
    end
    table.insert(ns.handlers[event], fn)
end

ev:SetScript("OnEvent", function(_, event, ...)
    for _, fn in ipairs(ns.handlers[event]) do
        local ok, err = pcall(fn, ...)
        if not ok then geterrorhandler()(err) end
    end
end)

-- Listeners for "data changed" (box, window)
ns.listeners = {}
function ns.OnChanged(fn) table.insert(ns.listeners, fn) end
function ns.NotifyChanged()
    for _, fn in ipairs(ns.listeners) do pcall(fn) end
end

-- Things to run once saved data is ready
ns.loadHooks = {}
function ns.OnLoad(fn) table.insert(ns.loadHooks, fn) end

local function ApplyDefaults(target, defaults)
    for k, v in pairs(defaults) do
        if target[k] == nil then
            target[k] = type(v) == "table" and CopyTable(v) or v
        end
    end
end

ns.On("ADDON_LOADED", function(name)
    if name ~= ADDON_NAME then return end
    HonorTallyDB = HonorTallyDB or {}
    HonorTallyGlobal = HonorTallyGlobal or {}
    ApplyDefaults(HonorTallyDB, ns.CHAR_DEFAULTS)
    ApplyDefaults(HonorTallyGlobal, ns.GLOBAL_DEFAULTS)
    ns.db, ns.global = HonorTallyDB, HonorTallyGlobal
    PrunePlayers()
    for _, fn in ipairs(ns.loadHooks) do fn() end
end)
