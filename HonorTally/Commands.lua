-- HonorTally slash commands and KOS list
local _, ns = ...

function ns.ToggleKOS(name)
    if not name then return end
    if ns.global.kos[name] then
        ns.global.kos[name] = nil
        ns.Print(name .. " removed from your KOS list.")
    else
        ns.global.kos[name] = time()
        ns.Print(name .. " added to your KOS list.")
    end
    ns.NotifyChanged()
end

local function TargetName()
    if not ns.SafeCall(UnitIsPlayer, "target") then return end
    return ns.SafeCall(UnitName, "target")
end

local HELP = {
    "|cffffd100/tally|r - open or close the tracker window",
    "|cffffd100/tally kills|r, |cffffd100deaths|r, |cffffd100enemies|r, |cffffd100stats|r - open a tab",
    "|cffffd100/tally goal <number>|r - daily HK goal bar (0 turns it off)",
    "|cffffd100/tally kos [name]|r - add or remove a name (or your target) on your KOS list",
    "|cffffd100/tally kos list|r - show your KOS list",
    "|cffffd100/tally alerts all / kos / off|r - enemy alerts for everyone, only KOS and nemeses, or none",
    "|cffffd100/tally alertsound on / off|r - sound with enemy alerts",
    "|cffffd100/tally pins on / off|r - pin the spot on your map when a KOS target or nemesis is seen",
    "|cffffd100/tally pintrack on / off|r - also show the on-screen arrow to the pin",
    "|cffffd100/tally share off / party / guild|r - send KOS sightings to your group or guild (they need HonorTally)",
    "|cffffd100/tally announce on / off|r - streak and multi-kill banners",
    "|cffffd100/tally sound on / off / test / master / sfx|r - the kill sound",
    "|cffffd100/tally lock / unlock / show / hide / center / scale <0.5-3>|r - the box",
    "|cffffd100/tally reset|r - reset session and today counts",
    "|cffffd100/tally wipe|r - clear the kill and death logs and stats for this character",
}

local function OnOff(arg, current)
    if arg == "on" then return true elseif arg == "off" then return false end
    return not current
end

SLASH_HONORTALLY1 = "/tally"
SLASH_HONORTALLY2 = "/honortally"
SlashCmdList.HONORTALLY = function(msg)
    local db = ns.db
    msg = msg or ""
    local cmd, rest = msg:match("^(%S*)%s*(.-)%s*$")
    cmd = cmd:lower()
    local arg = rest:lower()

    if cmd == "" then
        ns.ToggleWindow()
    elseif cmd == "kills" or cmd == "deaths" or cmd == "enemies" or cmd == "stats" then
        ns.ToggleWindow(cmd:sub(1, 1):upper() .. cmd:sub(2))
    elseif cmd == "help" then
        for _, l in ipairs(HELP) do print(l) end

    -- box
    elseif cmd == "lock" then db.locked = true; ns.Print("box locked.")
    elseif cmd == "unlock" then db.locked = false; ns.Print("box unlocked, drag to move.")
    elseif cmd == "show" then db.shown = true; ns.boxFrame:Show()
    elseif cmd == "hide" then db.shown = false; ns.boxFrame:Hide(); ns.Print("box hidden. /tally show brings it back.")
    elseif cmd == "center" then db.point = CopyTable(ns.CHAR_DEFAULTS.point); ns.ApplyBoxPosition()
    elseif cmd == "scale" and tonumber(arg) then
        db.scale = math.min(3, math.max(0.5, tonumber(arg))); ns.ApplyBoxPosition()

    -- goal
    elseif cmd == "goal" then
        local n = tonumber(arg)
        if not n then ns.Print("usage: /tally goal 50  (0 turns it off)"); return end
        db.goal = math.max(0, math.floor(n))
        ns.Print(db.goal > 0 and ("daily goal set to " .. db.goal .. " HKs.") or "daily goal off.")
        ns.NotifyChanged()

    -- KOS
    elseif cmd == "kos" then
        if arg == "list" then
            local names = {}
            for n in pairs(ns.global.kos) do names[#names + 1] = n end
            table.sort(names)
            if #names == 0 then ns.Print("your KOS list is empty.") return end
            ns.Print("KOS list:")
            for _, n in ipairs(names) do
                local p = ns.FindPlayer(nil, n)
                local spot = p and p.lastSpot
                print("  " .. ns.Describe(p or { name = n }) .. (spot
                    and ("  |cff999999last spotted " .. ns.Ago(spot.t) .. " near|r " .. ns.MapLink(spot.map, spot.x, spot.y))
                    or ""))
            end
        else
            local name = rest ~= "" and rest or TargetName()
            if not name then ns.Print("target an enemy player or type /tally kos <name>.") return end
            -- match the capitalisation of a known player if there is one
            local p = ns.FindPlayer(nil, name)
            if not p then
                for _, q in pairs(ns.global.players) do
                    if q.name and q.name:lower() == name:lower() then p = q; break end
                end
            end
            ns.ToggleKOS(p and p.name or name)
        end

    -- alerts
    elseif cmd == "alerts" then
        if arg == "all" or arg == "kos" or arg == "off" then db.alerts = arg end
        ns.Print("enemy alerts: " .. ({ all = "every enemy player", kos = "KOS and nemeses only", off = "off" })[db.alerts] .. ".")
    elseif cmd == "alertsound" then
        db.alertSound = OnOff(arg, db.alertSound)
        ns.Print("alert sounds " .. (db.alertSound and "on." or "off."))
    elseif cmd == "pins" then
        db.pins = OnOff(arg, db.pins)
        ns.Print("KOS map pins " .. (db.pins and "on." or "off."))
    elseif cmd == "pintrack" then
        db.pinTrack = OnOff(arg, db.pinTrack)
        ns.Print("on-screen arrow to KOS pins " .. (db.pinTrack and "on." or "off."))
    elseif cmd == "share" then
        if arg == "off" or arg == "party" or arg == "guild" then db.pinShare = arg end
        ns.Print("KOS sightings shared with: " .. ({ off = "nobody", party = "your party or raid", guild = "your guild" })[db.pinShare] .. ".")
    elseif cmd == "announce" then
        db.announce = OnOff(arg, db.announce)
        ns.Print("streak banners " .. (db.announce and "on." or "off."))

    -- kill sound
    elseif cmd == "sound" then
        if arg == "test" then PlaySoundFile(ns.SOUND_KILL, db.soundChannel); return end
        if arg == "master" or arg == "sfx" then
            db.soundChannel = arg == "sfx" and "SFX" or "Master"
            ns.Print("kill sound plays on the " .. db.soundChannel .. " channel.")
            return
        end
        db.sound = OnOff(arg, db.sound)
        ns.Print("kill sound " .. (db.sound and "on." or "off."))

    -- data
    elseif cmd == "reset" then
        db.sessionBase, db.dayBase = nil, nil
        ns.lastLifetime = nil
        ns.UpdateCounts()
        ns.Print("session and today counts reset.")
    elseif cmd == "wipe" then
        if arg ~= "confirm" then
            ns.Print("this clears this character's kill and death logs, zones and streaks. Type |cffffd100/tally wipe confirm|r to do it.")
            return
        end
        db.kills, db.deaths, db.zones, db.daily = {}, {}, {}, {}
        db.streak, db.bestStreak = 0, 0
        ns.Print("logs and stats cleared.")
        ns.NotifyChanged()
    else
        ns.Print("unknown command. /tally help lists them all.")
    end
end
