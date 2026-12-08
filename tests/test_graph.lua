-- Offline unit test suite for CheapFlightForever/Graph.lua
-- Run with: lua tests/test_graph.lua

local Graph = dofile("Graph.lua")

local passed = 0
local failed = 0

local function assertEq(actual, expected, msg)
    if actual ~= expected then
        failed = failed + 1
        print(string.format("[FAIL] %s: expected %s, got %s", msg, tostring(expected), tostring(actual)))
    else
        passed = passed + 1
    end
end

local function assertTrue(cond, msg)
    if not cond then
        failed = failed + 1
        print("[FAIL] " .. msg)
    else
        passed = passed + 1
    end
end

-- Test 1: User's exact example: Undercity -> Kargath (Badlands) -> Rog'mar (Riverglades)
do
    local charG = {}
    local facG = {}

    -- Player previously visited Kargath, Badlands
    Graph.RecordFromOrigin(charG, facG, "Kargath, Badlands", {
        ["Undercity, Tirisfal"] = { cost = 630, hops = 2, slot = 1 },
        ["Rog'mar, Riverglades"] = { cost = 630, hops = 1, slot = 2 },
    }, 1000)

    -- Now player opens Undercity Flight Master
    local liveUC = {
        ["Kargath, Badlands"] = { cost = 630, hops = 2, slot = 3 },
        ["Rog'mar, Riverglades"] = { cost = 1490, hops = 3, slot = 4 },
    }
    Graph.RecordFromOrigin(charG, facG, "Undercity, Tirisfal", liveUC, 1010)

    local route = Graph.FindCheapestRoute("Undercity, Tirisfal", "Rog'mar, Riverglades", liveUC, charG, facG, {})
    assertTrue(route ~= nil, "T1 route found")
    assertTrue(route.isCheaper, "T1 split route is cheaper")
    assertEq(route.directCost, 1490, "T1 direct cost")
    assertEq(route.totalCost, 1260, "T1 cheapest total cost")
    assertEq(route.savings, 230, "T1 savings")
    assertEq(#route.legs, 2, "T1 two legs")
    assertEq(route.legs[1].to, "Kargath, Badlands", "T1 first stop is Kargath")
    assertEq(route.legs[2].to, "Rog'mar, Riverglades", "T1 second leg is Rog'mar")
    assertEq(route.hasEstimate, false, "T1 exact verified route")
end

-- Test 2: Reverse-edge estimation (visited Undercity & Rog'mar, NEVER visited Kargath yet)
do
    local charG = {}
    local facG = {}

    Graph.RecordFromOrigin(charG, facG, "Rog'mar, Riverglades", {
        ["Kargath, Badlands"] = { cost = 630, hops = 1, slot = 2 },
        ["Undercity, Tirisfal"] = { cost = 1490, hops = 3, slot = 1 },
    }, 1000)

    local liveUC = {
        ["Kargath, Badlands"] = { cost = 630, hops = 2, slot = 3 },
        ["Rog'mar, Riverglades"] = { cost = 1490, hops = 3, slot = 4 },
    }
    Graph.RecordFromOrigin(charG, facG, "Undercity, Tirisfal", liveUC, 1010)

    local route = Graph.FindCheapestRoute("Undercity, Tirisfal", "Rog'mar, Riverglades", liveUC, charG, facG, {
        useReverseEstimate = true,
    })
    assertTrue(route.isCheaper, "T2 reverse estimate finds cheaper route via Kargath")
    assertEq(route.totalCost, 1260, "T2 reverse estimate total cost")
    assertEq(route.hasEstimate, true, "T2 marked as estimate")

    -- Turning off reverse estimate falls back to direct
    local routeNoRev = Graph.FindCheapestRoute("Undercity, Tirisfal", "Rog'mar, Riverglades", liveUC, charG, facG, {
        useReverseEstimate = false,
    })
    assertEq(routeNoRev.isCheaper, false, "T2b disabled reverse estimate stays direct")
    assertEq(routeNoRev.totalCost, 1490, "T2b direct cost")
end

-- Test 3: Multi-stop chain (3 legs: A -> B -> C -> D)
do
    local charG = {}
    local facG = {}

    Graph.RecordFromOrigin(charG, facG, "Hub B", {
        ["Hub C"] = { cost = 200, hops = 1 },
        ["Hub D"] = { cost = 900, hops = 2 },
    })
    Graph.RecordFromOrigin(charG, facG, "Hub C", {
        ["Hub D"] = { cost = 250, hops = 1 },
    })

    local liveA = {
        ["Hub B"] = { cost = 200, hops = 1, slot = 1 },
        ["Hub C"] = { cost = 700, hops = 2, slot = 2 },
        ["Hub D"] = { cost = 1200, hops = 3, slot = 3 },
    }
    Graph.RecordFromOrigin(charG, facG, "Hub A", liveA)

    local route = Graph.FindCheapestRoute("Hub A", "Hub D", liveA, charG, facG, {})
    assertTrue(route.isCheaper, "T3 3-leg route is cheaper")
    assertEq(route.totalCost, 650, "T3 total cost 200+200+250=650")
    assertEq(#route.legs, 3, "T3 3 legs")
    assertEq(#route.stops, 2, "T3 2 stops")
    assertEq(route.stops[1], "Hub B", "T3 stop 1")
    assertEq(route.stops[2], "Hub C", "T3 stop 2")
end

-- Test 4: Must NOT route through undiscovered / unreachable hubs!
do
    local charG = {}
    local facG = {}

    -- Alt knew a super cheap hub "Flame Crest", but current character has NOT unlocked it
    Graph.RecordFromOrigin(nil, facG, "Flame Crest, Burning Steppes", {
        ["Rog'mar, Riverglades"] = { cost = 100, hops = 1 },
    })
    Graph.RecordFromOrigin(nil, facG, "Undercity, Tirisfal", {
        ["Flame Crest, Burning Steppes"] = { cost = 100, hops = 1 },
    })

    -- Current character can only reach Rog'mar directly (Flame Crest NOT in liveUC)
    local liveUC = {
        ["Rog'mar, Riverglades"] = { cost = 1490, hops = 3, slot = 4 },
    }
    local route = Graph.FindCheapestRoute("Undercity, Tirisfal", "Rog'mar, Riverglades", liveUC, charG, facG, {})
    assertEq(route.isCheaper, false, "T4 must ignore undiscovered Flame Crest")
    assertEq(route.totalCost, 1490, "T4 stays direct")
end

-- Test 5: Frequent Flier 50% discount perk unlocked AFTER visiting Kargath
do
    local charG = {}
    local facG = {}

    -- Recorded BEFORE Frequent Flier (100% price)
    Graph.RecordFromOrigin(charG, facG, "Kargath, Badlands", {
        ["Undercity, Tirisfal"] = { cost = 630, hops = 2 },
        ["Rog'mar, Riverglades"] = { cost = 630, hops = 1 },
    })

    -- Now player has 50% Frequent Flier perk at Undercity
    local liveUC = {
        ["Kargath, Badlands"] = { cost = 315, hops = 2, slot = 3 },
        ["Rog'mar, Riverglades"] = { cost = 745, hops = 3, slot = 4 },
    }
    local route = Graph.FindCheapestRoute("Undercity, Tirisfal", "Rog'mar, Riverglades", liveUC, charG, facG, {})
    assertTrue(route.isCheaper, "T5 detects 50% discount shift and finds cheaper stop")
    assertEq(route.totalCost, 630, "T5 scaled total 315 + 315 = 630")
    assertEq(route.savings, 115, "T5 savings 745 - 630 = 115")
    assertEq(route.hasEstimate, true, "T5 scaled price flagged as estimate")
end

-- Test 6: Export / Import lossless round-trip with commas & apostrophes
do
    local src = {}
    Graph.RecordFromOrigin(src, nil, "Undercity, Tirisfal", {
        ["Kargath, Badlands"] = { cost = 630, hops = 2 },
        ["Rog'mar, Riverglades"] = { cost = 1490, hops = 3 },
    })
    Graph.RecordFromOrigin(src, nil, "Kargath, Badlands", {
        ["Rog'mar, Riverglades"] = { cost = 630, hops = 1 },
    })

    local serialized = Graph.ExportGraph(src, "Horde", "inst:0")
    local dst = {}
    local ok, meta, edges, hubs = Graph.ImportGraph(serialized, dst, false)
    assertTrue(ok, "T6 import succeeds")
    assertEq(meta.faction, "Horde", "T6 faction preserved")
    assertEq(meta.continent, "inst:0", "T6 continent preserved")
    assertEq(edges, 3, "T6 3 edges imported")
    assertEq(hubs, 2, "T6 2 hubs imported")
    assertEq(dst["Kargath, Badlands"]["Rog'mar, Riverglades"].cost, 630, "T6 exact cost preserved")
    assertEq(dst["Undercity, Tirisfal"]["Rog'mar, Riverglades"].cost, 1490, "T6 apostrophe/comma node preserved")
end

-- Test 7: Tie-breaker prefers direct when multi-stop costs exact same copper
do
    local charG = {}
    Graph.RecordFromOrigin(charG, nil, "Mid", {
        ["End"] = { cost = 500, hops = 1 },
    })
    local live = {
        ["Mid"] = { cost = 500, hops = 1, slot = 1 },
        ["End"] = { cost = 1000, hops = 2, slot = 2 },
    }
    local route = Graph.FindCheapestRoute("Start", "End", live, charG, nil, {})
    assertEq(route.isCheaper, false, "T7 tie prefers direct flight")
    assertEq(#route.legs, 1, "T7 single leg")
end

-- Test 8: Built-in WoW Forever baseline fallback works with ZERO visited hubs
do
    local Baseline = dofile("BaselineData.lua")
    local baseEK = Baseline.BuildContinentGraph("Horde", "inst:0", "MAGE")
    assertTrue(baseEK ~= nil, "T8 baseline EK Horde built")
    assertTrue(baseEK["Kargath, Badlands"] ~= nil, "T8 Kargath exists in baseline")

    -- Player stands at Undercity (Honored 10% off) with ZERO other hubs visited
    local liveUC = {
        ["Tarren Mill, Hillsbrad"] = { cost = 297, hops = 1, slot = 1 },
        ["Hammerfall, Arathi"] = { cost = 477, hops = 1, slot = 2 },
        ["Kargath, Badlands"] = { cost = 567, hops = 1, slot = 3 },
        ["Rog'mar, Riverglades"] = { cost = 1521, hops = 3, slot = 4 },
    }
    local route = Graph.FindCheapestRoute("Undercity, Tirisfal", "Rog'mar, Riverglades", liveUC, {}, {}, {
        useBaselineFallback = true,
        useReverseEstimate = false,
    }, baseEK)
    assertTrue(route.isCheaper, "T8 baseline finds cheaper Kargath stop without visiting Kargath")
    assertEq(route.legs[1].to, "Kargath, Badlands", "T8 recommends stopping at Kargath")
    assertEq(route.legs[2].source, "baseline", "T8 second leg uses baseline fallback")
    assertEq(route.totalCost, 567 + 630, "T8 conservative 1.0x baseline on unvisited Kargath")

    -- With Frequent Flier (50% off), baseline scales to 0.50x
    local liveUC50 = {
        ["Tarren Mill, Hillsbrad"] = { cost = 165, hops = 1, slot = 1 },
        ["Kargath, Badlands"] = { cost = 315, hops = 1, slot = 3 },
        ["Rog'mar, Riverglades"] = { cost = 845, hops = 3, slot = 4 },
    }
    local route50 = Graph.FindCheapestRoute("Undercity, Tirisfal", "Rog'mar, Riverglades", liveUC50, {}, {}, {
        useBaselineFallback = true,
        useReverseEstimate = false,
    }, baseEK)
    assertTrue(route50.isCheaper, "T8b Frequent Flier 50% scales baseline and still finds Kargath stop")
    assertEq(route50.totalCost, 315 + 315, "T8b Frequent Flier total = 630c")
    assertTrue(route.directTime ~= nil and route.directTime > 500, "T8c direct time estimated from baseline yards")
    assertTrue(route.totalTime ~= nil and route.totalTime > 500, "T8c split time estimated from baseline yards")
    assertTrue(route.timeDiff ~= nil, "T8c time diff computed")
end

print(string.format("Tests complete: %d passed, %d failed.", passed, failed))
if failed > 0 then
    os.exit(1)
end
