local ADDON_NAME, CFF = ...
if not CFF then
    -- Allow loading Graph.lua standalone in offline Lua unit tests
    CFF = {}
end

local Graph = {}
CFF.Graph = Graph

-- Record all live outgoing prices from `origin` into character & faction graphs.
-- liveNodes: { [destName] = { cost = copper, hops = numRoutes, slot = slotIndex } }
function Graph.RecordFromOrigin(charGraph, factionGraph, origin, liveNodes, now)
    if not origin or type(liveNodes) ~= "table" then
        return 0
    end
    local ts = now or (time and time() or 0)
    local recorded = 0

    if charGraph then
        charGraph[origin] = charGraph[origin] or {}
    end
    if factionGraph then
        factionGraph[origin] = factionGraph[origin] or {}
    end

    for dest, info in pairs(liveNodes) do
        if dest ~= origin and info and info.cost and info.cost > 0 then
            local entry = {
                cost = info.cost,
                hops = info.hops or 1,
                updated = ts,
            }
            if charGraph then
                charGraph[origin][dest] = entry
            end
            if factionGraph then
                factionGraph[origin][dest] = {
                    cost = entry.cost,
                    hops = entry.hops,
                    updated = entry.updated,
                }
            end
            recorded = recorded + 1
        end
    end
    return recorded
end

function Graph.CountStats(graph)
    if type(graph) ~= "table" then
        return 0, 0
    end
    local hubs = 0
    local edges = 0
    for _, dests in pairs(graph) do
        if type(dests) == "table" then
            local hasEdge = false
            for _, info in pairs(dests) do
                if info and info.cost and info.cost > 0 then
                    edges = edges + 1
                    hasEdge = true
                end
            end
            if hasEdge then
                hubs = hubs + 1
            end
        end
    end
    return hubs, edges
end

-- Detect large global discount shifts (e.g. unlocking 50% Frequent Flier perk
-- or importing prices from a player with a different account perk), while
-- preserving normal ~10% faction reputation differences between hubs.
local function GetHubScaleFactor(storedGraph, hub, currentOrigin, liveNodes)
    if not storedGraph or not hub or hub == currentOrigin then
        return 1, false
    end
    local hubEdges = storedGraph[hub]
    local liveToHub = liveNodes and liveNodes[hub]
    if not hubEdges or not liveToHub or not liveToHub.cost or liveToHub.cost <= 0 then
        return 1, false
    end
    local storedBack = hubEdges[currentOrigin]
    if not storedBack or not storedBack.cost or storedBack.cost <= 0 then
        return 1, false
    end

    local ratio = liveToHub.cost / storedBack.cost
    if ratio < 0.85 or ratio > 1.18 then
        return ratio, true
    end
    return 1, false
end

local function ScaleCost(cost, scale)
    local c = math.floor(cost * scale + 0.5)
    return c > 0 and c or 1
end

-- Determine conservative scale factor for built-in WoW Forever baseline fares:
--  * If live prices are ~50% of baseline (Frequent Flier Legacy Perk), scale by 0.50.
--  * If live prices are within normal rep range (0.85..1.15), keep 1.00 so we never
--    invent fake 10% savings at unvisited hubs that might be Neutral.
local function GetBaselineScaleFactor(baselineGraph, currentOrigin, liveNodes)
    if not baselineGraph or not currentOrigin or not liveNodes then
        return 1
    end
    local originEdges = baselineGraph[currentOrigin]
    if not originEdges then
        return 1
    end
    local ratios = {}
    for dest, baseInfo in pairs(originEdges) do
        local liveInfo = liveNodes[dest]
        if baseInfo and baseInfo.cost and baseInfo.cost > 0 and liveInfo and liveInfo.cost and liveInfo.cost > 0 then
            ratios[#ratios + 1] = liveInfo.cost / baseInfo.cost
        end
    end
    if #ratios == 0 then
        return 1
    end
    table.sort(ratios)
    local median = ratios[math.floor((#ratios + 1) / 2)]
    if median <= 0.60 then
        return 0.50
    elseif median >= 0.85 and median <= 1.15 then
        return 1
    end
    return median
end

-- Resolve the best known cost for flying directly from `u` to `v`.
-- Returns: { cost, hops, source, estimated } or nil
function Graph.ResolveEdge(u, v, currentOrigin, liveNodes, charGraph, factionGraph, options, scaleCache, baselineGraph)
    if u == v then
        return nil
    end

    -- 1. Live outgoing edge from current flight master
    if u == currentOrigin then
        local info = liveNodes and liveNodes[v]
        if info and info.cost and info.cost > 0 then
            return {
                cost = info.cost,
                hops = info.hops or 1,
                source = "live",
                estimated = false,
            }
        end
        return nil
    end

    local useFaction = options and options.useFactionFallback ~= false
    local useBaseline = options and options.useBaselineFallback ~= false
    local useReverse = options and options.useReverseEstimate ~= false
    local baseG = baselineGraph or (options and options.baselineGraph)

    local function getScale(graphObj, cacheKey, hub)
        if not scaleCache then
            return GetHubScaleFactor(graphObj, hub, currentOrigin, liveNodes)
        end
        local key = cacheKey .. "|" .. hub
        local cached = scaleCache[key]
        if cached then
            return cached.scale, cached.scaled
        end
        local s, didScale = GetHubScaleFactor(graphObj, hub, currentOrigin, liveNodes)
        scaleCache[key] = { scale = s, scaled = didScale }
        return s, didScale
    end

    -- 2. Exact character recorded outgoing cost from u -> v
    if charGraph and charGraph[u] and charGraph[u][v] and charGraph[u][v].cost and charGraph[u][v].cost > 0 then
        local entry = charGraph[u][v]
        local scale, didScale = getScale(charGraph, "char", u)
        return {
            cost = didScale and ScaleCost(entry.cost, scale) or entry.cost,
            hops = entry.hops or 1,
            source = didScale and "char_scaled" or "char",
            estimated = didScale,
        }
    end

    -- 3. Same-faction alt/imported recorded outgoing cost from u -> v
    if useFaction and factionGraph and factionGraph[u] and factionGraph[u][v] and factionGraph[u][v].cost and factionGraph[u][v].cost > 0 then
        local entry = factionGraph[u][v]
        local scale, didScale = getScale(factionGraph, "fac", u)
        return {
            cost = didScale and ScaleCost(entry.cost, scale) or entry.cost,
            hops = entry.hops or 1,
            source = didScale and "faction_scaled" or "faction",
            estimated = true,
        }
    end

    -- 4. Built-in WoW Forever baseline direct flight network fallback (directional)
    if useBaseline and baseG and baseG[u] and baseG[u][v] and baseG[u][v].cost and baseG[u][v].cost > 0 then
        local baseScale = 1
        if scaleCache then
            if scaleCache.__baselineScale == nil then
                scaleCache.__baselineScale = GetBaselineScaleFactor(baseG, currentOrigin, liveNodes)
            end
            baseScale = scaleCache.__baselineScale
        else
            baseScale = GetBaselineScaleFactor(baseG, currentOrigin, liveNodes)
        end
        local entry = baseG[u][v]
        return {
            cost = (baseScale ~= 1) and ScaleCost(entry.cost, baseScale) or entry.cost,
            hops = entry.hops or 1,
            source = "baseline",
            estimated = true,
        }
    end

    -- 5. Reverse-edge estimate (v -> u) when u hasn't been visited yet
    if useReverse then
        if v == currentOrigin and liveNodes and liveNodes[u] and liveNodes[u].cost and liveNodes[u].cost > 0 then
            return {
                cost = liveNodes[u].cost,
                hops = liveNodes[u].hops or 1,
                source = "reverse_live",
                estimated = true,
            }
        end
        if charGraph and charGraph[v] and charGraph[v][u] and charGraph[v][u].cost and charGraph[v][u].cost > 0 then
            local entry = charGraph[v][u]
            local scale, didScale = getScale(charGraph, "char", v)
            return {
                cost = didScale and ScaleCost(entry.cost, scale) or entry.cost,
                hops = entry.hops or 1,
                source = "reverse_char",
                estimated = true,
            }
        end
        if useFaction and factionGraph and factionGraph[v] and factionGraph[v][u] and factionGraph[v][u].cost and factionGraph[v][u].cost > 0 then
            local entry = factionGraph[v][u]
            local scale, didScale = getScale(factionGraph, "fac", v)
            return {
                cost = didScale and ScaleCost(entry.cost, scale) or entry.cost,
                hops = entry.hops or 1,
                source = "reverse_faction",
                estimated = true,
            }
        end
    end

    return nil
end

-- Lexicographic comparison: lower cost > fewer legs > fewer estimated legs > fewer auto-hops
local function IsBetterState(a, b)
    if not b then
        return true
    end
    if a.cost ~= b.cost then
        return a.cost < b.cost
    end
    if a.legs ~= b.legs then
        return a.legs < b.legs
    end
    if a.estLegs ~= b.estLegs then
        return a.estLegs < b.estLegs
    end
    return a.hops < b.hops
end

local DEFAULT_FLIGHT_SPEED = 30 -- yards/sec (classic flight speed baseline)

-- Calibrate effective flight speed (yards/sec) from any measured 1-hop flights
-- so players with speed perks (e.g. Frequent Flier) get scaled estimates everywhere.
function Graph.GetEffectiveSpeed(baselineGraph, measuredTimes)
    if type(baselineGraph) ~= "table" or type(measuredTimes) ~= "table" then
        return DEFAULT_FLIGHT_SPEED
    end
    local speeds = {}
    for key, entry in pairs(measuredTimes) do
        if type(entry) == "table" and entry.secs and entry.secs >= 10 and (entry.hops or 1) == 1 then
            local fromName, toName = tostring(key):match("^([^|]+)|(.+)$")
            if fromName and toName and baselineGraph[fromName] and baselineGraph[fromName][toName] then
                local len = baselineGraph[fromName][toName].length
                if len and len > 0 then
                    local spd = len / entry.secs
                    if spd >= 18 and spd <= 100 then
                        speeds[#speeds + 1] = spd
                    end
                end
            end
        end
    end
    if #speeds == 0 then
        return DEFAULT_FLIGHT_SPEED
    end
    table.sort(speeds)
    return speeds[math.floor((#speeds + 1) / 2)]
end

local function LookupHopTime(u, v, baselineGraph, measuredTimes, speedYps)
    if measuredTimes then
        local m = measuredTimes[u .. "|" .. v]
        if m and m.secs and m.secs > 0 then
            return m.secs, false
        end
    end
    if baselineGraph and baselineGraph[u] and baselineGraph[u][v] then
        local len = baselineGraph[u][v].length
        if len and len > 0 then
            return math.max(1, math.floor(len / (speedYps or DEFAULT_FLIGHT_SPEED) + 0.5)), true
        end
    end
    return nil, true
end

-- Shortest-distance Dijkstra on baselineGraph to estimate Blizzard's auto-routed
-- flight time when a direct hop chain is not explicitly known.
local function EstimateShortestDistTime(fromName, toName, baselineGraph, measuredTimes, speedYps, allowedSet)
    if not baselineGraph or not baselineGraph[fromName] then
        return nil, true
    end
    local nodes = {}
    local seen = {}
    local function addNode(n)
        if not seen[n] and (not allowedSet or allowedSet[n]) then
            seen[n] = true
            nodes[#nodes + 1] = n
        end
    end
    addNode(fromName)
    addNode(toName)
    for u, dests in pairs(baselineGraph) do
        addNode(u)
        for v in pairs(dests) do
            addNode(v)
        end
    end

    local dist = { [fromName] = 0 }
    local prev = {}
    local visited = {}

    for _ = 1, #nodes do
        local u = nil
        local bestD = nil
        for i = 1, #nodes do
            local cand = nodes[i]
            if not visited[cand] and dist[cand] and (not bestD or dist[cand] < bestD) then
                u = cand
                bestD = dist[cand]
            end
        end
        if not u or u == toName then
            break
        end
        visited[u] = true
        local edges = baselineGraph[u]
        if edges then
            for v, info in pairs(edges) do
                if not visited[v] and seen[v] and info and info.length and info.length > 0 then
                    local nd = bestD + info.length
                    if not dist[v] or nd < dist[v] then
                        dist[v] = nd
                        prev[v] = u
                    end
                end
            end
        end
    end

    if not dist[toName] then
        return nil, true
    end

    -- Sum hop durations along the shortest-distance path
    local totalSecs = 0
    local anyEst = false
    local cur = toName
    local guard = 0
    while cur and cur ~= fromName and guard <= #nodes do
        guard = guard + 1
        local p = prev[cur]
        if not p then
            return nil, true
        end
        local secs, isEst = LookupHopTime(p, cur, baselineGraph, measuredTimes, speedYps)
        if not secs then
            return nil, true
        end
        totalSecs = totalSecs + secs
        if isEst then
            anyEst = true
        end
        cur = p
    end
    if cur ~= fromName or totalSecs <= 0 then
        return nil, true
    end
    return totalSecs, anyEst
end

-- Estimate flight time in seconds from `fromName` to `toName`.
-- Returns: seconds (number or nil), isEstimate (boolean)
function Graph.EstimateFlightTime(fromName, toName, baselineGraph, measuredTimes, speedYps, hopChain, allowedSet)
    if not fromName or not toName or fromName == toName then
        return nil, true
    end
    local spd = speedYps or DEFAULT_FLIGHT_SPEED

    -- 1. Exact measured time for this exact ticket (1-hop or multi-hop)
    if measuredTimes then
        local m = measuredTimes[fromName .. "|" .. toName]
        if m and m.secs and m.secs > 0 then
            return m.secs, false
        end
    end

    -- 2. Live hop chain from Blizzard's TaxiGetNodeSlot (exact auto-routed path)
    if type(hopChain) == "table" and #hopChain > 0 then
        local sum = 0
        local anyEst = false
        local okAll = true
        for _, hop in ipairs(hopChain) do
            if hop and hop.from and hop.to then
                local secs, isEst = LookupHopTime(hop.from, hop.to, baselineGraph, measuredTimes, spd)
                if secs then
                    sum = sum + secs
                    if isEst then
                        anyEst = true
                    end
                else
                    okAll = false
                    break
                end
            else
                okAll = false
                break
            end
        end
        if okAll and sum > 0 then
            return sum, anyEst
        end
    end

    -- 3. Direct 1-hop baseline length
    local directSecs, directEst = LookupHopTime(fromName, toName, baselineGraph, measuredTimes, spd)
    if directSecs then
        return directSecs, directEst
    end

    -- 4. Multi-hop shortest-distance estimate on baselineGraph (unlocked nodes first, then full continent)
    if allowedSet then
        local s, e = EstimateShortestDistTime(fromName, toName, baselineGraph, measuredTimes, spd, allowedSet)
        if s then
            return s, e
        end
    end
    return EstimateShortestDistTime(fromName, toName, baselineGraph, measuredTimes, spd, nil)
end

-- Compute cheapest routes from `currentOrigin` to EVERY reachable node in `liveNodes`.
-- Restricts all intermediate stops strictly to nodes in `liveNodes` (i.e. currently
-- discovered & reachable on the open TaxiMap).
-- Returns: routesByDest[destName] = {
--   origin, destination, destSlot,
--   directCost, totalCost, savings, savingsPct,
--   isCheaper, hasEstimate,
--   legs = { { from, to, cost, hops, source, estimated, slot }, ... },
--   stops = { intermediate stop names in order },
--   nextStop = legs[1].to, nextSlot = legs[1].slot,
-- }
function Graph.FindAllCheapestRoutes(currentOrigin, liveNodes, charGraph, factionGraph, options, baselineGraph)
    options = options or {}
    local minSavings = options.minSavingsCopper or 1
    local routesByDest = {}
    local baseG = baselineGraph or options.baselineGraph
    local measuredTimes = options.measuredTimes
    local speedYps = Graph.GetEffectiveSpeed(baseG, measuredTimes)

    if not currentOrigin or type(liveNodes) ~= "table" then
        return routesByDest
    end

    -- Build vertex list: currentOrigin + all reachable nodes
    local vertices = { currentOrigin }
    local seen = { [currentOrigin] = true }
    for name, info in pairs(liveNodes) do
        if not seen[name] and info and info.cost and info.cost > 0 then
            seen[name] = true
            vertices[#vertices + 1] = name
        end
    end

    local dist = {}
    local prev = {}
    local prevEdge = {}
    local visited = {}
    local scaleCache = {}

    dist[currentOrigin] = { cost = 0, legs = 0, estLegs = 0, hops = 0 }

    -- Standard O(V^2) Dijkstra (fast for <= 50 flight nodes per continent)
    for _ = 1, #vertices do
        local u = nil
        local bestU = nil
        for i = 1, #vertices do
            local candidate = vertices[i]
            if not visited[candidate] and dist[candidate] and IsBetterState(dist[candidate], bestU) then
                u = candidate
                bestU = dist[candidate]
            end
        end

        if not u then
            break
        end
        visited[u] = true

        for i = 1, #vertices do
            local v = vertices[i]
            if not visited[v] and v ~= u then
                local edge = Graph.ResolveEdge(u, v, currentOrigin, liveNodes, charGraph, factionGraph, options, scaleCache, baseG)
                if edge and edge.cost and edge.cost > 0 then
                    local candidateState = {
                        cost = bestU.cost + edge.cost,
                        legs = bestU.legs + 1,
                        estLegs = bestU.estLegs + (edge.estimated and 1 or 0),
                        hops = bestU.hops + (edge.hops or 1),
                    }
                    if IsBetterState(candidateState, dist[v]) then
                        dist[v] = candidateState
                        prev[v] = u
                        prevEdge[v] = edge
                    end
                end
            end
        end
    end

    -- Reconstruct routes for every reachable destination
    for dest, liveInfo in pairs(liveNodes) do
        if dest ~= currentOrigin and liveInfo and liveInfo.cost and liveInfo.cost > 0 then
            local directCost = liveInfo.cost
            local best = dist[dest]

            -- Reconstruct legs
            local legs = {}
            local hasEstimate = false
            local totalCost = directCost

            if best and best.cost < directCost and (directCost - best.cost) >= minSavings then
                local revLegs = {}
                local cur = dest
                local guard = 0
                while cur and cur ~= currentOrigin and guard <= #vertices do
                    guard = guard + 1
                    local p = prev[cur]
                    local e = prevEdge[cur]
                    if not p or not e then
                        revLegs = {}
                        break
                    end
                    revLegs[#revLegs + 1] = {
                        from = p,
                        to = cur,
                        cost = e.cost,
                        hops = e.hops or 1,
                        source = e.source,
                        estimated = e.estimated and true or false,
                        slot = liveNodes[cur] and liveNodes[cur].slot or nil,
                    }
                    if e.estimated then
                        hasEstimate = true
                    end
                    cur = p
                end
                if #revLegs > 0 and cur == currentOrigin then
                    for i = #revLegs, 1, -1 do
                        legs[#legs + 1] = revLegs[i]
                    end
                    totalCost = best.cost
                end
            end

            -- Fallback to direct flight if no cheaper multi-stop path exists
            if #legs == 0 then
                legs[1] = {
                    from = currentOrigin,
                    to = dest,
                    cost = directCost,
                    hops = liveInfo.hops or 1,
                    source = "live",
                    estimated = false,
                    slot = liveInfo.slot,
                }
                totalCost = directCost
                hasEstimate = false
            end

            local stops = {}
            for i = 1, #legs - 1 do
                stops[#stops + 1] = legs[i].to
            end

            local savings = directCost - totalCost
            local isCheaper = (#legs > 1) and (savings >= minSavings)
            local savingsPct = (directCost > 0) and ((savings / directCost) * 100) or 0

            -- Estimate flight times for direct route and each leg of the chosen route
            local directTime, directTimeEst = Graph.EstimateFlightTime(
                currentOrigin,
                dest,
                baseG,
                measuredTimes,
                speedYps,
                liveInfo.hopChain,
                seen
            )

            local totalTime = 0
            local totalTimeEst = false
            local allLegsTimed = true

            if #legs == 1 then
                legs[1].duration = directTime
                legs[1].durationEst = directTimeEst
                totalTime = directTime
                totalTimeEst = directTimeEst
                allLegsTimed = (directTime ~= nil)
            else
                for _, leg in ipairs(legs) do
                    local legChain = (leg.from == currentOrigin and liveNodes[leg.to]) and liveNodes[leg.to].hopChain or nil
                    local legSec, legEst = Graph.EstimateFlightTime(
                        leg.from,
                        leg.to,
                        baseG,
                        measuredTimes,
                        speedYps,
                        legChain,
                        seen
                    )
                    leg.duration = legSec
                    leg.durationEst = legEst
                    if legSec then
                        totalTime = totalTime + legSec
                        if legEst then
                            totalTimeEst = true
                        end
                    else
                        allLegsTimed = false
                    end
                end
            end

            if not allLegsTimed or not totalTime or totalTime <= 0 then
                totalTime = nil
            end
            local timeDiff = (totalTime and directTime) and (totalTime - directTime) or nil

            routesByDest[dest] = {
                origin = currentOrigin,
                destination = dest,
                destSlot = liveInfo.slot,
                directCost = directCost,
                totalCost = totalCost,
                savings = savings,
                savingsPct = savingsPct,
                isCheaper = isCheaper,
                hasEstimate = hasEstimate,
                directTime = directTime,
                directTimeEst = directTimeEst,
                totalTime = totalTime,
                totalTimeEst = totalTimeEst,
                timeDiff = timeDiff,
                legs = legs,
                stops = stops,
                nextStop = legs[1].to,
                nextSlot = legs[1].slot,
            }
        end
    end

    return routesByDest
end

function Graph.FindCheapestRoute(currentOrigin, destination, liveNodes, charGraph, factionGraph, options, baselineGraph)
    local all = Graph.FindAllCheapestRoutes(currentOrigin, liveNodes, charGraph, factionGraph, options, baselineGraph)
    return all[destination]
end

-- Percent-encoding helpers for safe Import/Export of node names containing commas/apostrophes
local function EncodeToken(str)
    return (tostring(str):gsub("([^%w%-_%. ])", function(c)
        return string.format("%%%02X", string.byte(c))
    end))
end

local function DecodeToken(str)
    return (tostring(str):gsub("%%(%x%x)", function(hex)
        return string.char(tonumber(hex, 16))
    end))
end

-- Serialize a continent graph into a compact copy-pasteable string
function Graph.ExportGraph(graph, factionKey, continentKey)
    if type(graph) ~= "table" then
        return ""
    end
    local hubs = {}
    for origin in pairs(graph) do
        hubs[#hubs + 1] = origin
    end
    table.sort(hubs)

    local hubBlocks = {}
    for _, origin in ipairs(hubs) do
        local dests = {}
        for dest, info in pairs(graph[origin]) do
            if info and info.cost and info.cost > 0 then
                dests[#dests + 1] = dest
            end
        end
        table.sort(dests)
        if #dests > 0 then
            local pairsOut = {}
            for _, dest in ipairs(dests) do
                local info = graph[origin][dest]
                pairsOut[#pairsOut + 1] = EncodeToken(dest) .. ":" .. tostring(math.floor(info.cost))
            end
            hubBlocks[#hubBlocks + 1] = EncodeToken(origin) .. "=" .. table.concat(pairsOut, ",")
        end
    end

    return string.format(
        "CFF1|%s|%s|%s",
        EncodeToken(factionKey or "Neutral"),
        EncodeToken(continentKey or "inst:0"),
        table.concat(hubBlocks, ";")
    )
end

-- Parse an exported string and merge into targetGraph (without overwriting if overwrite == false)
-- Returns: ok, metaOrErr, importedEdges, importedHubs
function Graph.ImportGraph(serialized, targetGraph, overwrite)
    if type(serialized) ~= "string" then
        return false, "Import text is empty."
    end
    local trimmed = serialized:match("^%s*(.-)%s*$")
    local version, encFaction, encCont, payload = trimmed:match("^(CFF1)|([^|]+)|([^|]+)|(.*)$")
    if version ~= "CFF1" then
        return false, "Invalid format. Expected string starting with 'CFF1|'."
    end

    local factionKey = DecodeToken(encFaction)
    local continentKey = DecodeToken(encCont)
    local importedEdges = 0
    local importedHubs = 0
    local now = time and time() or 0

    if payload and payload ~= "" and type(targetGraph) == "table" then
        for hubBlock in payload:gmatch("[^;]+") do
            local encOrigin, edgesStr = hubBlock:match("^([^=]+)=(.*)$")
            if encOrigin and edgesStr then
                local origin = DecodeToken(encOrigin)
                local hubAdded = false
                targetGraph[origin] = targetGraph[origin] or {}
                for edgePair in edgesStr:gmatch("[^,]+") do
                    local encDest, costStr = edgePair:match("^([^:]+):(%d+)$")
                    local cost = tonumber(costStr)
                    if encDest and cost and cost > 0 then
                        local dest = DecodeToken(encDest)
                        if overwrite or not targetGraph[origin][dest] then
                            targetGraph[origin][dest] = {
                                cost = cost,
                                hops = 1,
                                updated = now,
                            }
                            importedEdges = importedEdges + 1
                            hubAdded = true
                        end
                    end
                end
                if hubAdded then
                    importedHubs = importedHubs + 1
                end
            end
        end
    end

    return true, { faction = factionKey, continent = continentKey }, importedEdges, importedHubs
end

return Graph
