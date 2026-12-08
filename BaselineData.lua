local ADDON_NAME, CFF = ...
if not CFF then
    CFF = {}
end

-- Built-in WoW Forever (1.60.1) base flight network used as fallback
-- for prices (when unvisited) and flight durations (yard lengths).
-- nodes[id] = { fallbackEnglishName, continentID (0=EK, 1=Kalimdor), factionMask (1=A, 2=H, 3=Both), optionalClass }
-- paths[i]  = { fromID, toID, baseCostCopper, lengthYards }
local Baseline = {}
CFF.Baseline = Baseline
Baseline.DEFAULT_SPEED = 30 -- yards/sec (classic flight speed baseline)

Baseline.nodes = {
    [2] = { "Stormwind, Elwynn", 0, 1 },
    [4] = { "Sentinel Hill, Westfall", 0, 1 },
    [5] = { "Lakeshire, Redridge", 0, 1 },
    [6] = { "Ironforge, Dun Morogh", 0, 1 },
    [7] = { "Menethil Harbor, Wetlands", 0, 1 },
    [8] = { "Thelsamar, Loch Modan", 0, 1 },
    [10] = { "The Sepulcher, Silverpine Forest", 0, 2 },
    [11] = { "Undercity, Tirisfal", 0, 2 },
    [12] = { "Darkshire, Duskwood", 0, 1 },
    [13] = { "Tarren Mill, Hillsbrad", 0, 2 },
    [14] = { "Southshore, Hillsbrad", 0, 1 },
    [16] = { "Refuge Pointe, Arathi", 0, 1 },
    [17] = { "Hammerfall, Arathi", 0, 2 },
    [18] = { "Booty Bay, Stranglethorn", 0, 2 },
    [19] = { "Booty Bay, Stranglethorn", 0, 1 },
    [20] = { "Grom'gol, Stranglethorn", 0, 2 },
    [21] = { "Kargath, Badlands", 0, 2 },
    [22] = { "Thunder Bluff, Mulgore", 1, 2 },
    [23] = { "Orgrimmar, Durotar", 1, 2 },
    [25] = { "Crossroads, The Barrens", 1, 2 },
    [26] = { "Auberdine, Darkshore", 1, 1 },
    [27] = { "Rut'theran Village, Teldrassil", 1, 1 },
    [28] = { "Astranaar, Ashenvale", 1, 1 },
    [29] = { "Sun Rock Retreat, Stonetalon Mountains", 1, 2 },
    [30] = { "Freewind Post, Thousand Needles", 1, 2 },
    [31] = { "Thalanaar, Feralas", 1, 1 },
    [32] = { "Theramore, Dustwallow Marsh", 1, 1 },
    [33] = { "Stonetalon Peak, Stonetalon Mountains", 1, 1 },
    [37] = { "Nijel's Point, Desolace", 1, 1 },
    [38] = { "Shadowprey Village, Desolace", 1, 2 },
    [39] = { "Gadgetzan, Tanaris", 1, 1 },
    [40] = { "Gadgetzan, Tanaris", 1, 2 },
    [41] = { "Feathermoon, Feralas", 1, 1 },
    [42] = { "Camp Mojache, Feralas", 1, 2 },
    [43] = { "Aerie Peak, The Hinterlands", 0, 1 },
    [44] = { "Valormok, Azshara", 1, 2 },
    [45] = { "Nethergarde Keep, Blasted Lands", 0, 1 },
    [48] = { "Bloodvenom Post, Felwood", 1, 2 },
    [49] = { "Moonglade", 1, 1 },
    [52] = { "Everlook, Winterspring", 1, 1 },
    [53] = { "Everlook, Winterspring", 1, 2 },
    [55] = { "Brackenwall Village, Dustwallow Marsh", 1, 2 },
    [56] = { "Stonard, Swamp of Sorrows", 0, 2 },
    [58] = { "Zoram'gar Outpost, Ashenvale", 1, 2 },
    [61] = { "Splintertree Post, Ashenvale", 1, 2 },
    [62] = { "Nighthaven, Moonglade", 1, 1, "DRUID" },
    [63] = { "Nighthaven, Moonglade", 1, 2, "DRUID" },
    [64] = { "Talrendis Point, Azshara", 1, 1 },
    [65] = { "Talonbranch Glade, Felwood", 1, 1 },
    [66] = { "Chillwind Camp, Western Plaguelands", 0, 1 },
    [67] = { "Light's Hope Chapel, Eastern Plaguelands", 0, 1 },
    [68] = { "Light's Hope Chapel, Eastern Plaguelands", 0, 2 },
    [69] = { "Moonglade", 1, 2 },
    [70] = { "Flame Crest, Burning Steppes", 0, 2 },
    [71] = { "Morgan's Vigil, Burning Steppes", 0, 1 },
    [72] = { "Cenarion Hold, Silithus", 1, 2 },
    [73] = { "Cenarion Hold, Silithus", 1, 1 },
    [74] = { "Thorium Point, Searing Gorge", 0, 1 },
    [75] = { "Thorium Point, Searing Gorge", 0, 2 },
    [76] = { "Revantusk Village, The Hinterlands", 0, 2 },
    [77] = { "Camp Taurajo, The Barrens", 1, 2 },
    [79] = { "Marshal's Refuge, Un'Goro Crater", 1, 3 },
    [80] = { "Ratchet, The Barrens", 1, 3 },
    [559] = { "Summit of Eternity, Mount Hyjal", 1, 3 },
    [3203] = { "Rog'mar, Riverglades", 0, 2 },
    [3242] = { "Tainted Foothills, Mount Hyjal", 1, 3 },
    [3276] = { "Farholde Keep, Riverglades", 0, 1 },
}

Baseline.paths = {
    { 2, 4, 110, 2290 },
    { 4, 2, 110, 2435 },
    { 5, 2, 210, 3354 },
    { 2, 5, 210, 3342 },
    { 6, 2, 50, 6103 },
    { 2, 6, 50, 7628 },
    { 8, 6, 110, 3152 },
    { 6, 8, 110, 2915 },
    { 7, 6, 330, 2207 },
    { 6, 7, 330, 3694 },
    { 11, 10, 110, 3117 },
    { 10, 11, 110, 3286 },
    { 12, 2, 330, 2609 },
    { 2, 12, 330, 3456 },
    { 13, 11, 330, 4059 },
    { 11, 13, 330, 4150 },
    { 14, 6, 330, 5696 },
    { 6, 14, 330, 7748 },
    { 16, 6, 530, 7917 },
    { 6, 16, 530, 7443 },
    { 17, 11, 530, 7653 },
    { 11, 17, 530, 8917 },
    { 20, 18, 630, 2419 },
    { 18, 20, 630, 3023 },
    { 18, 21, 630, 12119 },
    { 21, 18, 630, 12412 },
    { 21, 11, 630, 14698 },
    { 11, 21, 630, 14774 },
    { 2, 19, 630, 7278 },
    { 19, 2, 630, 6548 },
    { 23, 22, 50, 6618 },
    { 25, 22, 110, 5365 },
    { 25, 23, 110, 4240 },
    { 22, 25, 110, 4670 },
    { 23, 25, 110, 3240 },
    { 28, 26, 330, 4409 },
    { 26, 28, 330, 5250 },
    { 29, 22, 210, 5152 },
    { 22, 29, 210, 5339 },
    { 30, 22, 430, 6690 },
    { 22, 30, 430, 5996 },
    { 32, 31, 430, 4844 },
    { 31, 32, 730, 4722 },
    { 33, 26, 330, 5210 },
    { 26, 33, 330, 5310 },
    { 18, 56, 630, 7881 },
    { 26, 27, 0, 2513 },
    { 27, 26, 0, 2536 },
    { 56, 18, 630, 7681 },
    { 37, 32, 530, 9080 },
    { 38, 22, 530, 5240 },
    { 22, 38, 530, 4606 },
    { 32, 37, 530, 9925 },
    { 26, 32, 630, 19910 },
    { 32, 26, 630, 18349 },
    { 39, 32, 630, 4595 },
    { 32, 39, 730, 4689 },
    { 40, 23, 730, 10462 },
    { 23, 40, 730, 12372 },
    { 41, 26, 730, 13810 },
    { 26, 41, 730, 13979 },
    { 42, 22, 730, 7693 },
    { 22, 42, 730, 7475 },
    { 43, 14, 330, 2025 },
    { 14, 43, 730, 2112 },
    { 44, 23, 830, 3575 },
    { 23, 44, 830, 2928 },
    { 45, 2, 830, 5593 },
    { 2, 45, 830, 5262 },
    { 4, 5, 210, 3865 },
    { 4, 12, 330, 2878 },
    { 12, 4, 110, 2770 },
    { 5, 4, 110, 3990 },
    { 4, 19, 630, 5526 },
    { 19, 4, 530, 5417 },
    { 5, 12, 330, 1784 },
    { 12, 5, 210, 1767 },
    { 12, 19, 630, 5083 },
    { 19, 12, 330, 5210 },
    { 12, 45, 830, 2867 },
    { 45, 12, 330, 2700 },
    { 6, 43, 730, 8745 },
    { 43, 6, 730, 7366 },
    { 8, 7, 330, 4429 },
    { 7, 8, 110, 4810 },
    { 8, 16, 530, 4839 },
    { 16, 8, 110, 5053 },
    { 7, 16, 530, 3371 },
    { 16, 7, 330, 3753 },
    { 7, 14, 330, 3209 },
    { 14, 7, 330, 3296 },
    { 16, 14, 330, 2583 },
    { 14, 16, 530, 2195 },
    { 16, 43, 730, 2124 },
    { 43, 16, 530, 2238 },
    { 25, 29, 210, 4481 },
    { 29, 25, 210, 4448 },
    { 25, 30, 430, 5528 },
    { 30, 25, 430, 5782 },
    { 25, 44, 830, 4994 },
    { 44, 25, 830, 5137 },
    { 48, 25, 930, 7186 },
    { 25, 48, 930, 7526 },
    { 26, 49, 830, 4346 },
    { 22, 44, 830, 7975 },
    { 44, 22, 830, 7619 },
    { 52, 49, 830, 3563 },
    { 55, 25, 630, 4832 },
    { 58, 25, 110, 6740 },
    { 53, 48, 930, 5791 },
    { 48, 53, 1020, 5604 },
    { 30, 40, 730, 2735 },
    { 22, 40, 730, 8577 },
    { 40, 30, 430, 2562 },
    { 40, 22, 730, 9002 },
    { 62, 27, 0, 4324 },
    { 63, 22, 0, 15876 },
    { 21, 56, 710, 8315 },
    { 56, 21, 630, 8447 },
    { 21, 17, 630, 7776 },
    { 17, 21, 630, 7650 },
    { 17, 13, 330, 3482 },
    { 13, 17, 530, 3523 },
    { 39, 31, 430, 5255 },
    { 31, 39, 730, 5085 },
    { 31, 41, 630, 5304 },
    { 41, 31, 430, 4594 },
    { 61, 23, 530, 2853 },
    { 23, 61, 530, 2665 },
    { 64, 26, 730, 9016 },
    { 26, 64, 730, 8951 },
    { 64, 65, 730, 8462 },
    { 61, 25, 530, 4782 },
    { 25, 61, 530, 4847 },
    { 23, 55, 630, 6789 },
    { 55, 23, 630, 6423 },
    { 23, 48, 830, 7497 },
    { 52, 65, 730, 3599 },
    { 48, 23, 930, 7700 },
    { 56, 20, 630, 5605 },
    { 20, 56, 630, 6103 },
    { 22, 55, 630, 7068 },
    { 66, 14, 330, 2535 },
    { 14, 66, 830, 2407 },
    { 55, 22, 630, 6663 },
    { 43, 67, 1020, 4801 },
    { 58, 61, 530, 4993 },
    { 61, 58, 330, 4973 },
    { 67, 43, 730, 4756 },
    { 42, 25, 730, 7862 },
    { 25, 58, 330, 6808 },
    { 25, 42, 730, 7504 },
    { 38, 29, 210, 5882 },
    { 11, 68, 1020, 7774 },
    { 29, 38, 530, 4199 },
    { 68, 11, 1020, 7763 },
    { 25, 55, 630, 4866 },
    { 20, 21, 630, 9703 },
    { 21, 20, 530, 9273 },
    { 53, 69, 830, 3882 },
    { 69, 48, 930, 4552 },
    { 48, 69, 830, 4800 },
    { 69, 53, 1020, 4117 },
    { 49, 52, 1020, 3828 },
    { 49, 26, 830, 4095 },
    { 65, 26, 730, 5501 },
    { 65, 52, 1020, 3531 },
    { 65, 64, 730, 8426 },
    { 37, 41, 730, 6904 },
    { 41, 37, 730, 6760 },
    { 42, 38, 730, 5964 },
    { 38, 42, 730, 5826 },
    { 70, 21, 830, 2945 },
    { 21, 70, 830, 2542 },
    { 70, 56, 830, 6300 },
    { 56, 70, 830, 5841 },
    { 71, 45, 830, 6237 },
    { 45, 71, 830, 6216 },
    { 37, 26, 530, 8325 },
    { 26, 37, 530, 8593 },
    { 26, 65, 730, 5562 },
    { 22, 23, 50, 6176 },
    { 40, 55, 630, 6617 },
    { 40, 42, 630, 5906 },
    { 55, 40, 730, 6628 },
    { 42, 40, 630, 5963 },
    { 40, 25, 730, 8926 },
    { 25, 40, 730, 9002 },
    { 39, 73, 1020, 5694 },
    { 40, 72, 1020, 6847 },
    { 53, 23, 1020, 8824 },
    { 23, 53, 1020, 9309 },
    { 44, 48, 930, 6918 },
    { 48, 44, 830, 7187 },
    { 74, 6, 830, 2738 },
    { 6, 74, 830, 2522 },
    { 21, 75, 830, 1671 },
    { 75, 21, 630, 2078 },
    { 70, 75, 830, 2117 },
    { 75, 70, 830, 2270 },
    { 71, 74, 830, 3061 },
    { 74, 71, 830, 2837 },
    { 76, 13, 330, 4741 },
    { 13, 76, 730, 5815 },
    { 11, 76, 730, 8402 },
    { 76, 11, 730, 8413 },
    { 77, 25, 110, 2336 },
    { 25, 77, 110, 2698 },
    { 22, 77, 110, 2567 },
    { 77, 22, 110, 3371 },
    { 77, 30, 430, 3729 },
    { 30, 77, 430, 4065 },
    { 72, 40, 730, 7080 },
    { 73, 39, 730, 5511 },
    { 71, 2, 830, 4476 },
    { 2, 71, 830, 4666 },
    { 6, 66, 1020, 8511 },
    { 66, 6, 1020, 7515 },
    { 66, 67, 1020, 4369 },
    { 67, 66, 1020, 4444 },
    { 67, 6, 1020, 10678 },
    { 6, 67, 1020, 10147 },
    { 10, 13, 330, 2849 },
    { 13, 10, 110, 2975 },
    { 28, 33, 330, 4477 },
    { 33, 28, 330, 4515 },
    { 32, 64, 730, 7039 },
    { 64, 32, 630, 7202 },
    { 64, 52, 1030, 5125 },
    { 52, 64, 730, 5073 },
    { 72, 42, 730, 3840 },
    { 42, 72, 1030, 3839 },
    { 73, 41, 730, 5153 },
    { 79, 39, 730, 3045 },
    { 79, 40, 730, 3341 },
    { 79, 72, 1030, 2945 },
    { 79, 73, 1030, 2759 },
    { 72, 79, 830, 2836 },
    { 73, 79, 830, 2668 },
    { 39, 79, 830, 3052 },
    { 40, 79, 830, 3143 },
    { 80, 32, 630, 3144 },
    { 80, 25, 110, 2023 },
    { 25, 80, 110, 1535 },
    { 32, 80, 110, 3442 },
    { 64, 80, 110, 4055 },
    { 80, 64, 730, 3941 },
    { 28, 64, 730, 4414 },
    { 64, 28, 330, 4566 },
    { 5, 71, 830, 1809 },
    { 71, 5, 210, 1862 },
    { 41, 73, 1030, 4714 },
    { 76, 68, 1030, 4105 },
    { 68, 76, 730, 4176 },
    { 43, 66, 1020, 1556 },
    { 66, 43, 730, 1926 },
    { 37, 33, 330, 3461 },
    { 33, 37, 530, 3678 },
    { 49, 65, 730, 1766 },
    { 65, 49, 1020, 1941 },
    { 61, 44, 830, 2858 },
    { 44, 61, 530, 2782 },
    { 17, 76, 730, 2554 },
    { 76, 17, 530, 2673 },
    { 42, 30, 430, 3191 },
    { 30, 42, 730, 3654 },
    { 53, 44, 830, 3824 },
    { 44, 53, 1020, 3672 },
    { 559, 3242, 510, 1714 },
    { 53, 3242, 330, 4029 },
    { 3242, 53, 1020, 3921 },
    { 3242, 559, 510, 1679 },
    { 3242, 52, 1020, 3688 },
    { 52, 3242, 330, 3997 },
    { 3203, 56, 630, 4570 },
    { 56, 3203, 630, 5024 },
    { 3203, 21, 630, 3572 },
    { 21, 3203, 630, 3784 },
    { 3203, 70, 630, 3955 },
    { 70, 3203, 630, 4088 },
    { 3203, 17, 830, 9732 },
    { 17, 3203, 830, 9633 },
    { 3276, 5, 630, 3861 },
    { 5, 3276, 630, 3929 },
    { 3276, 71, 630, 3634 },
    { 71, 3276, 630, 3912 },
    { 3276, 8, 630, 5113 },
    { 8, 3276, 630, 5447 },
}

local localizedNames = nil

-- Resolve nodeID -> localized client name (supports enUS, deDE, frFR, etc.)
function Baseline.GetLocalizedNames()
    if localizedNames then
        return localizedNames
    end
    local names = {}
    for id, info in pairs(Baseline.nodes) do
        names[id] = info[1]
    end
    local localizedCount = 0
    if C_TaxiMap and C_TaxiMap.GetTaxiNodesForMap then
        -- 1414 = Kalimdor, 1415 = Eastern Kingdoms
        local continents = { 1414, 1415 }
        for _, mapID in ipairs(continents) do
            local ok, list = pcall(C_TaxiMap.GetTaxiNodesForMap, mapID)
            if ok and type(list) == "table" then
                for _, info in ipairs(list) do
                    if type(info) == "table" and info.nodeID and type(info.name) == "string" and info.name ~= "" then
                        if Baseline.nodes[info.nodeID] then
                            names[info.nodeID] = info.name
                            localizedCount = localizedCount + 1
                        end
                    end
                end
            end
        end
    end
    if localizedCount > 0 then
        localizedNames = names
    end
    return names
end

-- Build a continent baseline cost+length graph keyed by localized node names:
-- graph[fromName][toName] = { cost = baseCopper, length = lengthYards, hops = 1 }
function Baseline.BuildContinentGraph(factionKey, continentKey, playerClass)
    local contID = tonumber(tostring(continentKey or ""):match("^inst:(%d+)$"))
    if contID ~= 0 and contID ~= 1 then
        return nil
    end
    local factionBit = 0
    if factionKey == "Alliance" then
        factionBit = 1
    elseif factionKey == "Horde" then
        factionBit = 2
    else
        return nil
    end

    local cls = playerClass
    if not cls and UnitClass then
        local _, classFile = UnitClass("player")
        cls = classFile
    end

    local names = Baseline.GetLocalizedNames()
    local allowed = {}
    for id, info in pairs(Baseline.nodes) do
        local nodeCont, nodeFac, reqClass = info[2], info[3], info[4]
        local facOk = (nodeFac == 3) or (nodeFac == factionBit)
        local classOk = (not reqClass) or (reqClass == cls)
        if nodeCont == contID and facOk and classOk then
            allowed[id] = names[id] or info[1]
        end
    end

    local graph = {}
    for _, edge in ipairs(Baseline.paths) do
        local fromID, toID, cost, length = edge[1], edge[2], edge[3], edge[4]
        local fromName = allowed[fromID]
        local toName = allowed[toID]
        if fromName and toName and fromName ~= toName and cost and cost > 0 then
            graph[fromName] = graph[fromName] or {}
            local existing = graph[fromName][toName]
            if not existing or cost < existing.cost then
                graph[fromName][toName] = { cost = cost, length = length or 0, hops = 1 }
            end
        end
    end
    return graph
end

return Baseline
