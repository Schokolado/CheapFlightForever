local ADDON_NAME, CFF = ...
_G.CheapFlightForever = CFF

CFF.VERSION = "1.1.1"
CFF.PREFIX = "|cff33ff99[CheapFlight]|r "

-- Default settings
CFF.DEFAULTS = {
    useBaselineFallback = true,
    useReverseEstimate = true,
    useFactionFallback = true,
    autoBoardNextLeg = false,
    autoShowPanel = true,
    savingsOnlyFilter = false,
    showMapBadges = true,
    minSavingsCopper = 1,
}

-- Safe money formatter with coin icons for tooltips/UI
function CFF.FormatMoney(copper, isEstimate)
    if not copper or copper < 0 then
        return "|cff888888N/A|r"
    end
    copper = math.floor(copper + 0.5)
    local prefix = isEstimate and "~" or ""
    if GetCoinTextureString then
        return prefix .. GetCoinTextureString(copper)
    end
    return prefix .. CFF.FormatMoneyPlain(copper)
end

-- Plain text money formatter (for chat, export, and offline tests)
function CFF.FormatMoneyPlain(copper)
    if not copper or copper < 0 then
        return "N/A"
    end
    copper = math.floor(copper + 0.5)
    local gold = math.floor(copper / 10000)
    local silver = math.floor((copper % 10000) / 100)
    local cop = copper % 100

    local parts = {}
    if gold > 0 then
        parts[#parts + 1] = gold .. "g"
    end
    if silver > 0 or gold > 0 then
        parts[#parts + 1] = silver .. "s"
    end
    parts[#parts + 1] = cop .. "c"
    return table.concat(parts, " ")
end

-- Format flight duration in seconds -> "10m 19s" or "42s" (prefixed with ~ if estimated)
function CFF.FormatDuration(seconds, isEstimate)
    if not seconds or seconds <= 0 then
        return ""
    end
    seconds = math.floor(seconds + 0.5)
    local prefix = isEstimate and "~" or ""
    if seconds >= 60 then
        local mins = math.floor(seconds / 60)
        local secs = seconds % 60
        return string.format("%s%dm %02ds", prefix, mins, secs)
    end
    return string.format("%s%ds", prefix, seconds)
end

-- Format signed time difference (splitTime - directTime)
function CFF.FormatDurationDelta(diffSeconds)
    if diffSeconds == nil then
        return ""
    end
    diffSeconds = math.floor(diffSeconds + 0.5)
    if math.abs(diffSeconds) < 3 then
        return "|cffaaaaaa~same time|r"
    end
    local sign = diffSeconds > 0 and "+" or "-"
    local absSec = math.abs(diffSeconds)
    local text
    if absSec >= 60 then
        text = string.format("%s%dm %02ds", sign, math.floor(absSec / 60), absSec % 60)
    else
        text = string.format("%s%ds", sign, absSec)
    end
    if diffSeconds > 0 then
        return "|cffffaa44" .. text .. "|r"
    end
    return "|cff33ff99" .. text .. "|r"
end

-- Shorten "Kargath, Badlands" -> "Kargath" for compact badges while keeping full name in details
function CFF.ShortNodeName(fullName)
    if not fullName then
        return ""
    end
    local short = fullName:match("^([^,]+)")
    return short and short:match("^%s*(.-)%s*$") or fullName
end

function CFF.Print(msg)
    if DEFAULT_CHAT_FRAME then
        DEFAULT_CHAT_FRAME:AddMessage(CFF.PREFIX .. tostring(msg))
    else
        print("[CheapFlight] " .. tostring(msg))
    end
end

function CFF.GetContinentKey()
    if GetInstanceInfo then
        local _, _, _, _, _, _, _, instanceID = GetInstanceInfo()
        if instanceID then
            return "inst:" .. tostring(instanceID)
        end
    end
    if C_Map and C_Map.GetBestMapForUnit then
        local mapID = C_Map.GetBestMapForUnit("player")
        if mapID then
            return "map:" .. tostring(mapID)
        end
    end
    return "inst:0"
end

function CFF.GetFactionKey()
    if UnitFactionGroup then
        local faction = UnitFactionGroup("player")
        if faction then
            return faction
        end
    end
    return "Neutral"
end

function CFF.InitDB()
    if type(CheapFlightForeverDB) ~= "table" then
        CheapFlightForeverDB = {}
    end
    if type(CheapFlightForeverDB.settings) ~= "table" then
        CheapFlightForeverDB.settings = {}
    end
    for k, v in pairs(CFF.DEFAULTS) do
        if CheapFlightForeverDB.settings[k] == nil then
            CheapFlightForeverDB.settings[k] = v
        end
    end
    if type(CheapFlightForeverDB.factionGraphs) ~= "table" then
        CheapFlightForeverDB.factionGraphs = {}
    end
    if type(CheapFlightForeverDB.stats) ~= "table" then
        CheapFlightForeverDB.stats = {}
    end
    CheapFlightForeverDB.stats.savedCopper = tonumber(CheapFlightForeverDB.stats.savedCopper) or 0
    CheapFlightForeverDB.stats.tripsCount = tonumber(CheapFlightForeverDB.stats.tripsCount) or 0
    if type(CheapFlightForeverDB.flightTimes) ~= "table" then
        CheapFlightForeverDB.flightTimes = {}
    end

    if type(CheapFlightForeverCharDB) ~= "table" then
        CheapFlightForeverCharDB = {}
    end
    if type(CheapFlightForeverCharDB.graphs) ~= "table" then
        CheapFlightForeverCharDB.graphs = {}
    end
    if type(CheapFlightForeverCharDB.activeJourney) ~= "table" then
        CheapFlightForeverCharDB.activeJourney = nil
    end
    if type(CheapFlightForeverCharDB.stats) ~= "table" then
        CheapFlightForeverCharDB.stats = {}
    end
    CheapFlightForeverCharDB.stats.savedCopper = tonumber(CheapFlightForeverCharDB.stats.savedCopper) or 0
    CheapFlightForeverCharDB.stats.tripsCount = tonumber(CheapFlightForeverCharDB.stats.tripsCount) or 0

    CFF.db = CheapFlightForeverDB
    CFF.charDB = CheapFlightForeverCharDB
    CFF.settings = CheapFlightForeverDB.settings
end

function CFF.GetCharContinentGraph(continentKey, createIfMissing)
    local key = continentKey or CFF.GetContinentKey()
    local g = CFF.charDB.graphs[key]
    if not g and createIfMissing then
        g = {}
        CFF.charDB.graphs[key] = g
    end
    return g
end

function CFF.GetFactionContinentGraph(factionKey, continentKey, createIfMissing)
    local fKey = factionKey or CFF.GetFactionKey()
    local cKey = continentKey or CFF.GetContinentKey()
    local byFaction = CFF.db.factionGraphs[fKey]
    if not byFaction then
        if not createIfMissing then
            return nil
        end
        byFaction = {}
        CFF.db.factionGraphs[fKey] = byFaction
    end
    local g = byFaction[cKey]
    if not g and createIfMissing then
        g = {}
        byFaction[cKey] = g
    end
    return g
end

-- Active multi-stop journey & lifetime savings helpers
function CFF.SetActiveJourney(destination, route)
    if not destination then
        CFF.charDB.activeJourney = nil
        return
    end
    CFF.charDB.activeJourney = {
        origin = route and route.origin or nil,
        destination = destination,
        continent = CFF.GetContinentKey(),
        startedAt = time and time() or 0,
        plannedStops = route and route.stops or {},
        directCost = route and route.directCost or 0,
        expectedTotal = route and route.totalCost or 0,
        spentSoFar = 0,
        legsTaken = 0,
    }
end

function CFF.GetLifetimeSavings()
    local charSaved = (CFF.charDB and CFF.charDB.stats and CFF.charDB.stats.savedCopper) or 0
    local charTrips = (CFF.charDB and CFF.charDB.stats and CFF.charDB.stats.tripsCount) or 0
    local acctSaved = (CFF.db and CFF.db.stats and CFF.db.stats.savedCopper) or 0
    local acctTrips = (CFF.db and CFF.db.stats and CFF.db.stats.tripsCount) or 0
    return charSaved, charTrips, acctSaved, acctTrips
end

function CFF.AddLifetimeSavings(copper)
    copper = math.floor((tonumber(copper) or 0) + 0.5)
    if copper <= 0 then
        return
    end
    if CFF.charDB and CFF.charDB.stats then
        CFF.charDB.stats.savedCopper = (CFF.charDB.stats.savedCopper or 0) + copper
        CFF.charDB.stats.tripsCount = (CFF.charDB.stats.tripsCount or 0) + 1
    end
    if CFF.db and CFF.db.stats then
        CFF.db.stats.savedCopper = (CFF.db.stats.savedCopper or 0) + copper
        CFF.db.stats.tripsCount = (CFF.db.stats.tripsCount or 0) + 1
    end
end

-- Record a boarded flight leg toward the active multi-stop journey.
-- Returns: completed, savedCopper, totalSpent, directCost
function CFF.RecordJourneyLeg(destName, legCost)
    local j = CFF.GetActiveJourney()
    if not j then
        return false, 0, 0, 0
    end
    legCost = tonumber(legCost) or 0
    j.spentSoFar = (j.spentSoFar or 0) + legCost
    j.legsTaken = (j.legsTaken or 0) + 1

    if destName == j.destination then
        local direct = tonumber(j.directCost) or 0
        local spent = j.spentSoFar
        local saved = 0
        if j.legsTaken >= 2 and direct > spent then
            saved = direct - spent
            CFF.AddLifetimeSavings(saved)
        end
        CFF.ClearActiveJourney()
        return true, saved, spent, direct
    end
    return false, 0, j.spentSoFar, j.directCost or 0
end

function CFF.GetMeasuredFlightTimes()
    if CFF.db and type(CFF.db.flightTimes) == "table" then
        return CFF.db.flightTimes
    end
    return nil
end

function CFF.RecordFlightTime(fromName, toName, seconds, hops)
    if not fromName or not toName or fromName == toName then
        return
    end
    seconds = math.floor((tonumber(seconds) or 0) + 0.5)
    if seconds < 5 or seconds > 3600 then
        return
    end
    if not CFF.db then
        return
    end
    CFF.db.flightTimes = CFF.db.flightTimes or {}
    local key = fromName .. "|" .. toName
    CFF.db.flightTimes[key] = {
        secs = seconds,
        hops = tonumber(hops) or 1,
        updated = time and time() or 0,
    }
end

function CFF.ClearActiveJourney()
    if CFF.charDB then
        CFF.charDB.activeJourney = nil
    end
end

function CFF.GetActiveJourney()
    if not CFF.charDB or not CFF.charDB.activeJourney then
        return nil
    end
    local j = CFF.charDB.activeJourney
    -- Expire abandoned journeys after 2 hours
    if time and j.startedAt and (time() - j.startedAt) > 7200 then
        CFF.charDB.activeJourney = nil
        return nil
    end
    if j.continent ~= CFF.GetContinentKey() then
        return nil
    end
    return j
end

-- Event bootstrap
local eventFrame = CreateFrame and CreateFrame("Frame") or nil
if eventFrame then
    eventFrame:RegisterEvent("ADDON_LOADED")
    eventFrame:SetScript("OnEvent", function(self, event, arg1)
        if event == "ADDON_LOADED" and arg1 == ADDON_NAME then
            CFF.InitDB()
            if CFF.InitUI then
                CFF.InitUI()
            end
            self:UnregisterEvent("ADDON_LOADED")
        end
    end)
end

-- Slash commands
if SlashCmdList then
    SLASH_CHEAPFLIGHTFOREVER1 = "/cheapflight"
    SLASH_CHEAPFLIGHTFOREVER2 = "/cf"
    SlashCmdList["CHEAPFLIGHTFOREVER"] = function(msg)
        local cmd = (msg or ""):match("^%s*(%S*)"):lower()
        if cmd == "" or cmd == "help" then
            CFF.Print("Commands:")
            CFF.Print("  /cf status       - Show learned hubs and lifetime savings")
            CFF.Print("  /cf savings      - Show character & account lifetime savings")
            CFF.Print("  /cf autoboard    - Toggle auto-boarding the next leg at transit Flight Masters")
            CFF.Print("  /cf toggle       - Show/hide the planner panel at the Flight Master")
            CFF.Print("  /cf cancel       - Clear your current multi-stop journey tracker")
            CFF.Print("  /cf export       - Export learned flight prices to share")
            CFF.Print("  /cf import       - Import flight prices from another player")
            CFF.Print("  /cf reset        - Clear learned flight prices for this character")
            CFF.Print("  /cf resetsavings - Reset character lifetime savings counter")
            return
        elseif cmd == "autoboard" then
            CFF.settings.autoBoardNextLeg = not CFF.settings.autoBoardNextLeg
            CFF.Print("Auto-board next leg: " .. (CFF.settings.autoBoardNextLeg and "|cff33ff99ON|r (hold Shift at Flight Master to pause)" or "|cffff6666OFF|r"))
            if CFF.RefreshUI then
                CFF.RefreshUI()
            end
            return
        elseif cmd == "savings" then
            local cSaved, cTrips, aSaved, aTrips = CFF.GetLifetimeSavings()
            CFF.Print(string.format(
                "Lifetime Savings -> Character: |cff33ff99%s|r (%d trip%s)  |  Account: |cffffd200%s|r (%d trip%s)",
                CFF.FormatMoneyPlain(cSaved), cTrips, cTrips == 1 and "" or "s",
                CFF.FormatMoneyPlain(aSaved), aTrips, aTrips == 1 and "" or "s"
            ))
            return
        elseif cmd == "status" then
            local cKey = CFF.GetContinentKey()
            local fKey = CFF.GetFactionKey()
            local charG = CFF.GetCharContinentGraph(cKey, false)
            local facG = CFF.GetFactionContinentGraph(fKey, cKey, false)
            local charHubs, charEdges = CFF.Graph.CountStats(charG)
            local facHubs, facEdges = CFF.Graph.CountStats(facG)
            local cSaved, cTrips, aSaved, aTrips = CFF.GetLifetimeSavings()
            CFF.Print(string.format(
                "Continent %s (%s): Character knows %d hubs (%d prices); Faction knows %d hubs (%d prices).",
                cKey, fKey, charHubs, charEdges, facHubs, facEdges
            ))
            CFF.Print(string.format(
                "Lifetime Savings -> Character: |cff33ff99%s|r (%d trip%s)  |  Account: |cffffd200%s|r (%d trip%s)",
                CFF.FormatMoneyPlain(cSaved), cTrips, cTrips == 1 and "" or "s",
                CFF.FormatMoneyPlain(aSaved), aTrips, aTrips == 1 and "" or "s"
            ))
            local j = CFF.GetActiveJourney()
            if j then
                CFF.Print("Active journey target: |cffffd200" .. j.destination .. "|r")
            end
        elseif cmd == "resetsavings" then
            if CFF.charDB and CFF.charDB.stats then
                CFF.charDB.stats.savedCopper = 0
                CFF.charDB.stats.tripsCount = 0
            end
            CFF.Print("Reset this character's lifetime savings counter.")
            if CFF.RefreshUI then
                CFF.RefreshUI()
            end
        elseif cmd == "toggle" then
            if CFF.TogglePanel then
                CFF.TogglePanel()
            end
        elseif cmd == "cancel" then
            CFF.ClearActiveJourney()
            CFF.Print("Active multi-stop journey cleared.")
            if CFF.RefreshUI then
                CFF.RefreshUI()
            end
        elseif cmd == "export" then
            if CFF.ShowExportDialog then
                CFF.ShowExportDialog()
            end
        elseif cmd == "import" then
            if CFF.ShowImportDialog then
                CFF.ShowImportDialog()
            end
        elseif cmd == "reset" then
            local cKey = CFF.GetContinentKey()
            if CFF.charDB and CFF.charDB.graphs then
                CFF.charDB.graphs[cKey] = nil
            end
            CFF.ClearActiveJourney()
            CFF.Print("Cleared this character's learned flight prices for " .. cKey .. ".")
            if CFF.RefreshUI then
                CFF.RefreshUI()
            end
        else
            CFF.Print("Unknown command '" .. cmd .. "'. Type /cf help for options.")
        end
    end
end
