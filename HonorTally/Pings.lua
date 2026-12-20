-- HonorTally map pings: pin the spot where a KOS target or nemesis was seen, and optionally tell your group or guild
--
-- Everything here uses the game's own addon API. Addons can't read where an enemy player is,
-- so the pin marks where *you* were when you spotted them (they're within nameplate range of it).
-- Minimap pings (PingLocation) are blocked for addons on the Midnight client, so this uses the
-- map's own user waypoint pin, which shows on the world map and the minimap.
local ADDON_NAME, ns = ...
local Safe, SafeCall = ns.Safe, ns.SafeCall

local PREFIX = "HonorTally"
local SHARE_COOLDOWN = 60 -- seconds before the same target is shared again

---------------------------------------------------------------------------
-- Positions and pins
---------------------------------------------------------------------------
-- Your map ID and 0-1 coordinates, or nil where the game hides them (instances, secret values)
function ns.MyMapPosition()
    if not (C_Map and C_Map.GetBestMapForUnit and C_Map.GetPlayerMapPosition) then return end
    local mapID = SafeCall(C_Map.GetBestMapForUnit, "player")
    if type(mapID) ~= "number" then return end
    local pos = SafeCall(C_Map.GetPlayerMapPosition, mapID, "player")
    if type(pos) ~= "table" or not pos.GetXY then return end
    local x, y = SafeCall(pos.GetXY, pos)
    if type(x) ~= "number" or type(y) ~= "number" or (x == 0 and y == 0) then return end
    return mapID, x, y
end

local function MapName(mapID)
    local info = C_Map and C_Map.GetMapInfo and SafeCall(C_Map.GetMapInfo, mapID)
    return info and Safe(info.name) or "Unknown"
end

-- Clickable chat link; clicking it puts the game's map pin on that spot
function ns.MapLink(mapID, x, y)
    local label = string.format("%s (%.1f, %.1f)", MapName(mapID), x * 100, y * 100)
    return string.format("|cffffff00|Hworldmap:%d:%d:%d|h[%s]|h|r", mapID, math.floor(x * 10000 + 0.5), math.floor(y * 10000 + 0.5), label)
end

-- Put the game's map pin (world map + minimap) on a spot
function ns.SetMapPin(mapID, x, y)
    if not (C_Map and C_Map.SetUserWaypoint and UiMapPoint and UiMapPoint.CreateFromCoordinates) then return false end
    if C_Map.CanSetUserWaypointOnMap and not SafeCall(C_Map.CanSetUserWaypointOnMap, mapID) then return false end
    local point = UiMapPoint.CreateFromCoordinates(mapID, x, y)
    local ok = pcall(C_Map.SetUserWaypoint, point)
    if ok and ns.db.pinTrack and C_SuperTrack and C_SuperTrack.SetSuperTrackedUserWaypoint then
        pcall(C_SuperTrack.SetSuperTrackedUserWaypoint, true)
    end
    return ok
end

---------------------------------------------------------------------------
-- Sharing with your group or guild
---------------------------------------------------------------------------
local shared = {}

local function ShareChannel()
    local mode = ns.db.pinShare
    if mode == "party" then
        if IsInRaid and IsInRaid() then return "RAID" end
        if IsInGroup and IsInGroup() then return "PARTY" end
    elseif mode == "guild" then
        if IsInGuild and IsInGuild() then return "GUILD" end
    end
end

-- Plain fields only, so a stray "|" can't break the message apart
local function Clean(s) return (tostring(s or ""):gsub("[|\n]", "")) end

local function Share(info, kind, mapID, x, y)
    local channel = ShareChannel()
    if not channel or not (C_ChatInfo and C_ChatInfo.SendAddonMessage) then return end
    local key = info.guid or info.name
    local now = GetTime()
    if shared[key] and now - shared[key] < SHARE_COOLDOWN then return end
    shared[key] = now
    local msg = table.concat({ "SPOT", kind, Clean(info.name), Clean(info.class), tostring(info.level or 0),
        tostring(mapID), string.format("%.4f", x), string.format("%.4f", y) }, "|")
    -- addon messages are blocked in PvP matches, keystones and encounters; pcall so that's harmless
    pcall(C_ChatInfo.SendAddonMessage, PREFIX, msg, channel)
end

local function MyName()
    local name, realm = SafeCall(UnitFullName, "player")
    return name, realm
end

ns.On("CHAT_MSG_ADDON", function(prefix, text, channel, sender)
    prefix, text, sender = Safe(prefix), Safe(text), Safe(sender)
    if prefix ~= PREFIX or type(text) ~= "string" or type(sender) ~= "string" then return end
    if not ns.db or ns.db.pinShare == "off" then return end

    -- ignore our own messages
    local short = Ambiguate and Ambiguate(sender, "none") or sender:match("^[^-]+")
    if short == MyName() then return end

    local tag, kind, name, class, level, mapID, x, y = strsplit("|", text)
    mapID, x, y, level = tonumber(mapID), tonumber(x), tonumber(y), tonumber(level)
    if tag ~= "SPOT" or not name or name == "" or not mapID or not x or not y then return end
    if x < 0 or x > 1 or y < 0 or y > 1 then return end
    if SafeCall(IsInInstance) then return end -- world PvP only, like alerts

    local info = { name = name, class = (class ~= "" and class) or nil, level = (level and level ~= 0) and level or nil }
    local what = kind == "nemesis" and "a nemesis" or "KOS"
    local text2 = ns.ColorName(short, nil) .. " spotted " .. what .. ": " .. ns.Describe(info)
    ns.Print(text2 .. " near " .. ns.MapLink(mapID, x, y) .. " |cff999999(click to pin)|r")
    if UIErrorsFrame then UIErrorsFrame:AddMessage(short .. " spotted " .. what .. ": " .. name, 1, 0.3, 0.3) end
    if ns.db.alertSound then ns.PlaySoundKit("TELL_MESSAGE", 3081) end
end)

ns.OnLoad(function()
    if C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix then
        pcall(C_ChatInfo.RegisterAddonMessagePrefix, PREFIX)
    end
end)

---------------------------------------------------------------------------
-- Called by the enemy alert when a KOS target or nemesis shows up in the open world
---------------------------------------------------------------------------
function ns.PingSpotted(info, p, kind)
    local db = ns.db
    if not db.pins and db.pinShare == "off" then return end
    local mapID, x, y = ns.MyMapPosition()
    if not mapID then return end

    if p then p.lastSpot = { map = mapID, x = x, y = y, t = time() } end

    if db.pins then
        local pinned = ns.SetMapPin(mapID, x, y)
        ns.Print((kind == "nemesis" and "Nemesis " or "KOS ") .. ns.Describe(info) .. " spotted near "
            .. ns.MapLink(mapID, x, y) .. (pinned and " |cff999999(pinned on your map)|r" or ""))
    end
    Share(info, kind, mapID, x, y)
end
