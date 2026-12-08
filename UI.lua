local ADDON_NAME, CFF = ...

local BACKDROP_TEMPLATE = BackdropTemplateMixin and "BackdropTemplate" or nil

-- Live session state while Flight Master map is open
local state = {
    isOpen = false,
    continentKey = nil,
    factionKey = nil,
    currentOrigin = nil,
    liveNodes = {},      -- [name] = { cost, hops, slot }
    slotToName = {},     -- [slot] = name
    nameToSlot = {},     -- [name] = slot
    routesByDest = {},   -- [destName] = routeObj
    selectedDest = nil,  -- locked destination in planner
    hoveredDest = nil,   -- currently hovered map node
    searchText = "",
    learnedReachableHubs = 0,
    totalReachableHubs = 0,
    flightTakenThisOpen = false,
}

local hookedButtons = {}
local savingsBadges = {}
local highlightMarkers = {}
local hooksInstalled = {
    tooltip = false,
    takeTaxi = false,
}
local ui = {}

-- Live flight duration watcher (records real flight times & calibrates speed perks)
local flightWatch = {
    token = 0,
    from = nil,
    to = nil,
    hops = 1,
    askedAt = 0,
    startedAt = nil,
}

local function PollFlightTimer(token)
    if token ~= flightWatch.token then
        return
    end
    if not UnitOnTaxi or not GetTime then
        return
    end
    if UnitOnTaxi("player") then
        flightWatch.startedAt = flightWatch.startedAt or GetTime()
    elseif flightWatch.startedAt then
        local elapsed = GetTime() - flightWatch.startedAt
        if flightWatch.from and flightWatch.to and elapsed >= 5 then
            CFF.RecordFlightTime(flightWatch.from, flightWatch.to, elapsed, flightWatch.hops)
        end
        flightWatch.from = nil
        flightWatch.to = nil
        flightWatch.startedAt = nil
        return
    elseif (GetTime() - (flightWatch.askedAt or 0)) > 10 then
        -- Never took off (cancelled / failed)
        flightWatch.from = nil
        flightWatch.to = nil
        flightWatch.startedAt = nil
        return
    end
    if C_Timer and C_Timer.After then
        C_Timer.After(0.5, function()
            PollFlightTimer(token)
        end)
    end
end

local function StartFlightTimer(fromName, toName, hops)
    if not fromName or not toName or fromName == toName or not GetTime then
        return
    end
    flightWatch.token = flightWatch.token + 1
    flightWatch.from = fromName
    flightWatch.to = toName
    flightWatch.hops = hops or 1
    flightWatch.askedAt = GetTime()
    flightWatch.startedAt = nil
    local tok = flightWatch.token
    if C_Timer and C_Timer.After then
        C_Timer.After(0.5, function()
            PollFlightTimer(tok)
        end)
    end
end

-- Extract Blizzard's exact direct hop chain for `slot` when TaxiGetNodeSlot is available
local function ExtractDirectHopChain(slot, hops)
    if not TaxiGetNodeSlot or not hops or hops <= 0 then
        return nil
    end
    local chain = {}
    for h = 1, hops do
        local okS, srcSlot = pcall(TaxiGetNodeSlot, slot, h, true)
        local okD, dstSlot = pcall(TaxiGetNodeSlot, slot, h, false)
        if not okS or not okD or not srcSlot or not dstSlot then
            return nil
        end
        local srcName = state.slotToName[srcSlot] or (TaxiNodeName and TaxiNodeName(srcSlot))
        local dstName = state.slotToName[dstSlot] or (TaxiNodeName and TaxiNodeName(dstSlot))
        if not srcName or not dstName or srcName == "" or dstName == "" then
            return nil
        end
        chain[#chain + 1] = { from = srcName, to = dstName }
    end
    return (#chain > 0) and chain or nil
end

local function EnsureHooks()
    if not hooksInstalled.tooltip and hooksecurefunc and type(TaxiNodeOnButtonEnter) == "function" then
        hooksInstalled.tooltip = true
        hooksecurefunc("TaxiNodeOnButtonEnter", function(button)
            if ui.EnhanceTaxiTooltip then
                ui.EnhanceTaxiTooltip(button)
            end
        end)
    end
    if not hooksInstalled.takeTaxi and hooksecurefunc and type(TakeTaxiNode) == "function" then
        hooksInstalled.takeTaxi = true
        hooksecurefunc("TakeTaxiNode", function(slot)
            if not state.isOpen or state.flightTakenThisOpen then
                return
            end
            local clickedName = state.slotToName[slot] or (TaxiNodeName and TaxiNodeName(slot))
            if not clickedName or clickedName == state.currentOrigin then
                return
            end
            local liveInfo = state.liveNodes[clickedName]
            local legCost = (liveInfo and liveInfo.cost) or (TaxiNodeCost and TaxiNodeCost(slot)) or 0
            if legCost <= 0 then
                return
            end
            if GetMoney and GetMoney() < legCost then
                return
            end

            -- Measure actual flight duration to refine future estimates and speed perks
            StartFlightTimer(state.currentOrigin, clickedName, (liveInfo and liveInfo.hops) or 1)

            local j = CFF.GetActiveJourney()
            -- If user selected a cheaper split route in the panel and manually clicked Step 1 on the map, arm the journey!
            if not j then
                local sel = state.selectedDest and state.routesByDest[state.selectedDest]
                if sel and sel.isCheaper and clickedName == sel.nextStop and clickedName ~= sel.destination then
                    CFF.SetActiveJourney(sel.destination, sel)
                    j = CFF.GetActiveJourney()
                end
            end

            if j then
                state.flightTakenThisOpen = true
                local completed, saved, spent, direct = CFF.RecordJourneyLeg(clickedName, legCost)
                if completed then
                    if saved > 0 then
                        local cSaved, _, aSaved = CFF.GetLifetimeSavings()
                        CFF.Print(string.format(
                            "Cheap trip to |cffffd200%s|r complete! Saved |cff33ff99%s|r (paid %s vs %s direct). Lifetime: %s (Account: %s).",
                            clickedName,
                            CFF.FormatMoneyPlain(saved),
                            CFF.FormatMoneyPlain(spent),
                            CFF.FormatMoneyPlain(direct),
                            CFF.FormatMoneyPlain(cSaved),
                            CFF.FormatMoneyPlain(aSaved)
                        ))
                    else
                        CFF.Print("Completed trip to |cffffd200" .. clickedName .. "|r.")
                    end
                end
            end
        end)
    end
end

local function SafeAfter(delay, fn)
    if C_Timer and C_Timer.After then
        C_Timer.After(delay, fn)
    else
        fn()
    end
end

local function ApplyDarkBackdrop(frame, borderR, borderG, borderB)
    if not frame or not frame.SetBackdrop then
        return
    end
    frame:SetBackdrop({
        bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
        edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
        tile = true,
        tileSize = 16,
        edgeSize = 14,
        insets = { left = 3, right = 3, top = 3, bottom = 3 },
    })
    frame:SetBackdropColor(0.06, 0.07, 0.10, 0.94)
    frame:SetBackdropBorderColor(borderR or 0.45, borderG or 0.45, borderB or 0.50, 0.95)
end

local function CreateCheckbox(parent, labelText, initialValue, onClick, tooltipTitle, tooltipLines)
    local cb = CreateFrame("CheckButton", nil, parent, "UICheckButtonTemplate")
    cb:SetSize(20, 20)
    cb:SetChecked(initialValue and true or false)
    local label = cb:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    label:SetPoint("LEFT", cb, "RIGHT", 2, 0)
    label:SetText(labelText)
    cb.label = label
    -- Extend mouse hit area over the text label so hovering/clicking the label works too
    local labelW = math.ceil(label:GetStringWidth() or 60)
    cb:SetHitRectInsets(0, -(labelW + 6), 0, 0)
    cb:SetScript("OnClick", function(self)
        local checked = self:GetChecked() and true or false
        if onClick then
            onClick(checked)
        end
    end)
    if tooltipTitle then
        cb:SetScript("OnEnter", function(self)
            if not GameTooltip then
                return
            end
            GameTooltip:SetOwner(self, "ANCHOR_TOP")
            GameTooltip:AddLine("|cff33ff99" .. tooltipTitle .. "|r")
            if type(tooltipLines) == "table" then
                for _, line in ipairs(tooltipLines) do
                    if type(line) == "table" then
                        GameTooltip:AddLine(line[1], line[2] or 1, line[3] or 1, line[4] or 1, true)
                    else
                        GameTooltip:AddLine(line, 1, 1, 1, true)
                    end
                end
            elseif type(tooltipLines) == "string" then
                GameTooltip:AddLine(tooltipLines, 1, 1, 1, true)
            end
            GameTooltip:Show()
        end)
        cb:SetScript("OnLeave", function()
            if GameTooltip then
                GameTooltip:Hide()
            end
        end)
    end
    return cb
end

-- Clamp a UIPanelButtonTemplate's FontString inside its frame so text can never overflow
local function ClampButtonText(btn)
    if not btn or not btn.GetFontString then
        return
    end
    local fs = btn:GetFontString()
    if fs then
        fs:ClearAllPoints()
        fs:SetPoint("LEFT", btn, "LEFT", 10, 0)
        fs:SetPoint("RIGHT", btn, "RIGHT", -10, 0)
        fs:SetJustifyH("CENTER")
        fs:SetWordWrap(false)
    end
end

-- Find all currently active TaxiButtons on TaxiFrame
local function GetTaxiButtonsBySlot()
    local bySlot = {}
    local maxNodes = (NumTaxiNodes and NumTaxiNodes()) or 0
    local limit = math.max(maxNodes, 80)
    for i = 1, limit do
        local btn = _G["TaxiButton" .. i]
        if btn and btn:IsShown() then
            local slot = btn:GetID()
            if slot and slot > 0 then
                bySlot[slot] = btn
            end
        end
    end
    return bySlot
end

local function ClearHighlights()
    for _, marker in ipairs(highlightMarkers) do
        marker:Hide()
    end
end

local function AcquireHighlightMarker(index)
    local marker = highlightMarkers[index]
    if not marker then
        local parent = TaxiRouteMap or TaxiFrame or UIParent
        marker = CreateFrame("Frame", nil, parent, BACKDROP_TEMPLATE)
        marker:SetFrameStrata("HIGH")
        marker:SetSize(24, 24)
        marker:EnableMouse(false)

        local ring = marker:CreateTexture(nil, "OVERLAY")
        ring:SetAllPoints(marker)
        ring:SetTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")
        ring:SetBlendMode("ADD")
        marker.ring = ring

        local pill = CreateFrame("Frame", nil, marker, BACKDROP_TEMPLATE)
        pill:SetPoint("BOTTOM", marker, "TOP", 0, 2)
        pill:SetHeight(16)
        ApplyDarkBackdrop(pill, 0.2, 0.9, 0.4)
        marker.pill = pill

        local text = pill:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        text:SetPoint("CENTER", pill, "CENTER", 0, 0)
        marker.text = text

        highlightMarkers[index] = marker
    end
    return marker
end

-- Highlight route stops directly on TaxiFrame map
local function UpdateMapHighlights(destName)
    ClearHighlights()
    if not state.isOpen or not TaxiFrame or not TaxiFrame:IsShown() then
        return
    end
    local route = destName and state.routesByDest[destName]
    if not route then
        return
    end

    local bySlot = GetTaxiButtonsBySlot()
    local markerIdx = 0

    local function PlaceMarker(slot, label, r, g, b)
        local btn = slot and bySlot[slot]
        if not btn then
            return
        end
        markerIdx = markerIdx + 1
        local m = AcquireHighlightMarker(markerIdx)
        m:SetParent(TaxiRouteMap or TaxiFrame)
        m:SetFrameLevel((btn:GetFrameLevel() or 10) + 10)
        m:ClearAllPoints()
        m:SetPoint("CENTER", btn, "CENTER", 0, 0)
        m.ring:SetVertexColor(r, g, b, 1)
        if m.pill.SetBackdropBorderColor then
            m.pill:SetBackdropBorderColor(r, g, b, 1)
        end
        m.text:SetTextColor(r, g, b)
        m.text:SetText(label)
        m.pill:SetWidth(math.max(46, m.text:GetStringWidth() + 12))
        m:Show()
    end

    if route.isCheaper then
        -- Highlight every stop in order, plus final destination
        for i = 1, #route.legs do
            local leg = route.legs[i]
            if i == 1 then
                PlaceMarker(leg.slot, "1: FLY HERE", 0.20, 1.00, 0.45)
            elseif i < #route.legs then
                PlaceMarker(leg.slot, i .. ": SWITCH", 1.00, 0.82, 0.15)
            else
                PlaceMarker(leg.slot, "GOAL", 0.35, 0.85, 1.00)
            end
        end
    else
        -- Highlight single direct destination (e.g., final leg of an active journey)
        local j = CFF.GetActiveJourney()
        if j and j.destination == destName then
            PlaceMarker(route.destSlot, "FINAL LEG", 0.20, 1.00, 0.45)
        else
            PlaceMarker(route.destSlot, "DIRECT", 0.35, 0.85, 1.00)
        end
    end
end

-- Small green coin/savings badge on every map node that has a cheaper multi-stop route
local function UpdateMapBadgesAndHooks()
    for _, badge in pairs(savingsBadges) do
        badge:Hide()
    end
    if not state.isOpen or not TaxiFrame or not TaxiFrame:IsShown() then
        return
    end

    local bySlot = GetTaxiButtonsBySlot()
    for slot, btn in pairs(bySlot) do
        -- Attach one-time right-click selector and leave handler
        if not hookedButtons[btn] then
            hookedButtons[btn] = true
            btn:HookScript("OnMouseUp", function(self, mouseBtn)
                if mouseBtn == "RightButton" and state.isOpen then
                    local s = self:GetID()
                    local name = state.slotToName[s] or (TaxiNodeName and TaxiNodeName(s))
                    if name and state.routesByDest[name] then
                        state.selectedDest = name
                        if ui.panel and not ui.panel:IsShown() then
                            ui.panel:Show()
                        end
                        CFF.RefreshUI()
                        local r = state.routesByDest[name]
                        if r.isCheaper then
                            CFF.Print(string.format(
                                "Selected |cffffd200%s|r: Cheapest is %s via |cff33ff99%s|r (saves %s).",
                                name,
                                CFF.FormatMoneyPlain(r.totalCost),
                                table.concat(r.stops, " -> "),
                                CFF.FormatMoneyPlain(r.savings)
                            ))
                        end
                    end
                end
            end)
            btn:HookScript("OnLeave", function()
                state.hoveredDest = nil
                UpdateMapHighlights(state.selectedDest)
            end)
        end

        local name = state.slotToName[slot]
        local route = name and state.routesByDest[name]
        if CFF.settings.showMapBadges and route and route.isCheaper then
            local badge = savingsBadges[btn]
            if not badge then
                badge = CreateFrame("Frame", nil, btn)
                badge:SetSize(14, 14)
                badge:SetPoint("TOPRIGHT", btn, "TOPRIGHT", 5, 5)
                badge:EnableMouse(false)

                local bg = badge:CreateTexture(nil, "BACKGROUND")
                bg:SetAllPoints(badge)
                bg:SetColorTexture(0.05, 0.35, 0.12, 0.92)
                badge.bg = bg

                local txt = badge:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
                txt:SetPoint("CENTER", badge, "CENTER", 0, 0)
                txt:SetText("|cff33ff66$|r")
                badge.txt = txt

                savingsBadges[btn] = badge
            end
            badge:SetFrameLevel((btn:GetFrameLevel() or 10) + 5)
            badge:Show()
        end
    end
end

-- Build/recalculate routes from the currently open Flight Master
local function RecomputeRoutes()
    if not state.isOpen or not state.currentOrigin then
        return
    end
    local charG = CFF.GetCharContinentGraph(state.continentKey, true)
    local facG = CFF.GetFactionContinentGraph(state.factionKey, state.continentKey, true)
    -- Always build baseline graph so flight lengths are available for time estimates
    -- (useBaselineFallback still controls whether baseline *prices* are used)
    local baseG = nil
    if CFF.Baseline and CFF.Baseline.BuildContinentGraph then
        baseG = CFF.Baseline.BuildContinentGraph(state.factionKey, state.continentKey)
    end

    local routeOpts = {
        useBaselineFallback = CFF.settings.useBaselineFallback,
        useReverseEstimate = CFF.settings.useReverseEstimate,
        useFactionFallback = CFF.settings.useFactionFallback,
        minSavingsCopper = CFF.settings.minSavingsCopper,
        measuredTimes = CFF.GetMeasuredFlightTimes(),
    }

    state.routesByDest = CFF.Graph.FindAllCheapestRoutes(
        state.currentOrigin,
        state.liveNodes,
        charG,
        facG,
        routeOpts,
        baseG
    )

    -- Count how many reachable hubs have known outgoing prices (visited or baseline)
    local learned = 0
    local total = 0
    for name in pairs(state.liveNodes) do
        total = total + 1
        local knownChar = charG and charG[name] and next(charG[name]) ~= nil
        local knownFac = CFF.settings.useFactionFallback and facG and facG[name] and next(facG[name]) ~= nil
        local knownBase = CFF.settings.useBaselineFallback and baseG and baseG[name] and next(baseG[name]) ~= nil
        if knownChar or knownFac or knownBase then
            learned = learned + 1
        end
    end
    state.learnedReachableHubs = learned
    state.totalReachableHubs = total
end

-- Format a single route leg line for the scrollable planner detail card
local function FormatLegDescription(leg, index, totalLegs)
    local money = "|cffffd200" .. CFF.FormatMoney(leg.cost, leg.estimated) .. "|r"
    local durText = CFF.FormatDuration(leg.duration, leg.durationEst)
    local meta = (durText ~= "") and (money .. " |cff666666/|r |cff88ccff" .. durText .. "|r") or money
    local destShort = CFF.ShortNodeName(leg.to)
    if index == 1 then
        if totalLegs == 1 then
            return string.format("|cff33ff99• Direct:|r |cffffffff%s|r  (%s)", destShort, meta)
        end
        return string.format("|cff33ff99• 1. Fly now -> %s|r  (%s)", destShort, meta)
    else
        return string.format(
            "|cffffd200• %d.|r |cffffffff%s|r  (%s)",
            index,
            destShort,
            meta
        )
    end
end

-- Append cheapest route info to Blizzard's Flight Master GameTooltip
local function EnhanceTaxiTooltip(button)
    if not state.isOpen or not button or not GameTooltip then
        return
    end
    local slot = button:GetID()
    if not slot or slot <= 0 then
        return
    end
    local destName = state.slotToName[slot] or (TaxiNodeName and TaxiNodeName(slot))
    if not destName or destName == state.currentOrigin then
        return
    end

    state.hoveredDest = destName
    local route = state.routesByDest[destName]
    if not route and TaxiNodeGetType and TaxiNodeGetType(slot) == "REACHABLE" then
        local hops = (GetNumRoutes and GetNumRoutes(slot)) or 1
        local cost = (TaxiNodeCost and TaxiNodeCost(slot)) or 0
        if cost > 0 then
            state.liveNodes[destName] = {
                cost = cost,
                hops = hops,
                slot = slot,
                hopChain = ExtractDirectHopChain(slot, hops),
            }
            state.nameToSlot[destName] = slot
            local charG = CFF.GetCharContinentGraph(state.continentKey, true)
            local facG = CFF.GetFactionContinentGraph(state.factionKey, state.continentKey, true)
            CFF.Graph.RecordFromOrigin(charG, facG, state.currentOrigin, { [destName] = state.liveNodes[destName] })
            RecomputeRoutes()
            route = state.routesByDest[destName]
        end
    end
    if not route then
        return
    end

    UpdateMapHighlights(destName)

    GameTooltip:AddLine(" ")
    if route.isCheaper then
        local stopCount = #route.stops
        GameTooltip:AddDoubleLine(
            string.format("|cff33ff99CheapFlight|r |cffaaaaaa(%d stop%s)|r", stopCount, stopCount == 1 and "" or "s"),
            string.format("|cff33ff99Save %s (%.0f%%)|r", CFF.FormatMoney(route.savings, route.hasEstimate), route.savingsPct)
        )

        local splitDur = CFF.FormatDuration(route.totalTime, route.totalTimeEst)
        local dirDur = CFF.FormatDuration(route.directTime, route.directTimeEst)
        local deltaText = (route.timeDiff ~= nil) and (" (" .. CFF.FormatDurationDelta(route.timeDiff) .. ")") or ""

        GameTooltip:AddDoubleLine(
            "  |cffccccccSplit Total:|r  |cff33ff99" .. CFF.FormatMoney(route.totalCost, route.hasEstimate) .. "|r",
            (splitDur ~= "" and ("|cff88ccff" .. splitDur .. "|r" .. deltaText) or "")
        )
        GameTooltip:AddDoubleLine(
            "  |cffaaaaaaDirect:|r       |cffcccccc" .. CFF.FormatMoney(route.directCost, false) .. "|r",
            (dirDur ~= "" and ("|cff999999" .. dirDur .. "|r") or "")
        )

        GameTooltip:AddLine(" ")
        GameTooltip:AddDoubleLine("|cffffd200Route Stops|r", "|cffaaaaaaCost   Time|r")
        for i, leg in ipairs(route.legs) do
            local stopName = CFF.ShortNodeName(leg.to)
            local leftCol
            if i == 1 then
                leftCol = string.format("  |cff33ff99• 1. %s|r |cff88cc99(Take now)|r", stopName)
            elseif i == #route.legs then
                leftCol = string.format("  |cffffd200• %d.|r |cffffffff%s|r", i, stopName)
            else
                leftCol = string.format("  |cffffd200• %d.|r |cffdddddd%s|r", i, stopName)
            end

            local legMoney = "|cffffd200" .. CFF.FormatMoney(leg.cost, leg.estimated) .. "|r"
            local legDur = CFF.FormatDuration(leg.duration, leg.durationEst)
            local rightCol = (legDur ~= "") and (legMoney .. "  |cff88ccff" .. legDur .. "|r") or legMoney
            GameTooltip:AddDoubleLine(leftCol, rightCol)
        end

        GameTooltip:AddLine(" ")
        GameTooltip:AddLine("|cff66ccffRight-click node to select in CheapFlight panel|r")
    else
        local dirDur = CFF.FormatDuration(route.directTime, route.directTimeEst)
        GameTooltip:AddDoubleLine(
            "|cff33ff99CheapFlight:|r Direct is cheapest",
            (dirDur ~= "" and ("|cff88ccff" .. dirDur .. "|r") or "")
        )
    end

    GameTooltip:Show()
end
ui.EnhanceTaxiTooltip = EnhanceTaxiTooltip

-- Update the Selected Route Detail Card in the planner panel
local function RefreshDetailCard()
    if not ui.panel then
        return
    end

    local route = state.selectedDest and state.routesByDest[state.selectedDest]
    if not route then
        ui.detailTitle:SetText("|cffaaaaaaSelect a destination above (or right-click a map node)|r")
        ui.detailSummary:SetText("CheapFlight compares the direct fare against multi-stop trips where you land and buy a separate ticket.")
        ui.detailSteps:SetText("")
        if ui.stepsContent then
            ui.stepsContent:SetHeight(1)
        end
        if ui.stepsScroll then
            ui.stepsScroll:SetVerticalScroll(0)
        end
        ui.flyNextBtn:ClearAllPoints()
        ui.flyNextBtn:SetPoint("BOTTOMLEFT", ui.detailBox, "BOTTOMLEFT", 8, 8)
        ui.flyNextBtn:SetPoint("BOTTOMRIGHT", ui.detailBox, "BOTTOMRIGHT", -8, 8)
        ui.flyNextBtn:Disable()
        ui.flyNextBtn:SetText("Select a destination")
        ClampButtonText(ui.flyNextBtn)
        ui.flyDirectBtn:Disable()
        ui.flyDirectBtn:Hide()
        return
    end

    ui.detailTitle:SetText("|cffffd200" .. route.destination .. "|r")

    if route.isCheaper then
        local dirDur = CFF.FormatDuration(route.directTime, route.directTimeEst)
        local splitDur = CFF.FormatDuration(route.totalTime, route.totalTimeEst)
        local dirStr = CFF.FormatMoney(route.directCost, false) .. (dirDur ~= "" and (" |cffaaaaaa(" .. dirDur .. ")|r") or "")
        local splitStr = CFF.FormatMoney(route.totalCost, route.hasEstimate) .. (splitDur ~= "" and (" |cff99ddff(" .. splitDur .. ")|r") or "")
        local timePart = (route.timeDiff ~= nil) and ("  |  Time: " .. CFF.FormatDurationDelta(route.timeDiff)) or ""
        ui.detailSummary:SetText(string.format(
            "Direct: %s  ->  |cff33ff99Split:|r %s\n|cff33ff99Save %s (%.0f%%)|r (%d stop%s)%s",
            dirStr,
            splitStr,
            CFF.FormatMoney(route.savings, route.hasEstimate),
            route.savingsPct,
            #route.stops,
            #route.stops == 1 and "" or "s",
            timePart
        ))
    else
        local dirDur = CFF.FormatDuration(route.directTime, route.directTimeEst)
        local durPart = (dirDur ~= "") and ("  |  |cff99ddff" .. dirDur .. "|r") or ""
        ui.detailSummary:SetText(string.format(
            "Direct: %s%s  (|cff33ff99Cheapest known|r)",
            CFF.FormatMoney(route.directCost, false),
            durPart
        ))
    end

    local lines = {}
    for i, leg in ipairs(route.legs) do
        lines[#lines + 1] = FormatLegDescription(leg, i, #route.legs)
    end
    ui.detailSteps:SetText(table.concat(lines, "\n"))
    if ui.stepsContent then
        local textH = math.ceil((ui.detailSteps:GetStringHeight() or 20) + 6)
        ui.stepsContent:SetHeight(math.max(1, textH))
    end
    if ui.stepsScroll then
        if ui.stepsScroll.UpdateScrollChildRect then
            ui.stepsScroll:UpdateScrollChildRect()
        end
        ui.stepsScroll:SetVerticalScroll(0)
    end

    local firstLeg = route.legs[1]
    if firstLeg and firstLeg.slot then
        ui.flyNextBtn:Enable()
        ui.flyNextBtn:ClearAllPoints()
        ui.flyNextBtn:SetPoint("BOTTOMLEFT", ui.detailBox, "BOTTOMLEFT", 8, 8)
        if route.isCheaper then
            ui.flyNextBtn:SetPoint("BOTTOMRIGHT", ui.detailBox, "BOTTOMRIGHT", -112, 8)
            ui.flyNextBtn:SetText("Fly Step 1: " .. CFF.ShortNodeName(firstLeg.to))
            ClampButtonText(ui.flyNextBtn)
            ui.flyDirectBtn:Show()
            ui.flyDirectBtn:Enable()
            ui.flyDirectBtn:SetText("Fly Direct")
            ClampButtonText(ui.flyDirectBtn)
        else
            ui.flyNextBtn:SetPoint("BOTTOMRIGHT", ui.detailBox, "BOTTOMRIGHT", -8, 8)
            ui.flyNextBtn:SetText("Fly Direct: " .. CFF.ShortNodeName(route.destination))
            ClampButtonText(ui.flyNextBtn)
            ui.flyDirectBtn:Hide()
        end
    else
        ui.flyNextBtn:Disable()
        ui.flyNextBtn:SetText("Unavailable")
        ClampButtonText(ui.flyNextBtn)
        ui.flyDirectBtn:Hide()
    end
end

-- Update the Active Journey Banner at the top of the planner panel
local function RefreshJourneyBanner()
    if not ui.journeyBanner then
        return
    end
    local j = CFF.GetActiveJourney()
    local route = j and state.routesByDest[j.destination]
    if j and route then
        ui.journeyBanner:Show()
        local firstLeg = route.legs[1]
        if route.isCheaper then
            ui.journeyText:SetText(string.format(
                "|cffffd200Active Trip -> %s|r\nNext stop: |cff33ff99%s|r (%s)",
                CFF.ShortNodeName(j.destination),
                CFF.ShortNodeName(firstLeg.to),
                CFF.FormatMoney(firstLeg.cost, false)
            ))
        else
            ui.journeyText:SetText(string.format(
                "|cffffd200Active Trip -> %s|r\nFinal leg: |cff33ff99%s|r (%s)",
                CFF.ShortNodeName(j.destination),
                CFF.ShortNodeName(route.destination),
                CFF.FormatMoney(route.directCost, false)
            ))
        end
        ui.journeyFlyBtn:SetScript("OnClick", function()
            if firstLeg and firstLeg.slot and TakeTaxiNode then
                -- Keep activeJourney armed so TakeTaxiNode's post-hook records this leg and credits lifetime savings
                TakeTaxiNode(firstLeg.slot)
            end
        end)
        ui.listTopAnchor:ClearAllPoints()
        ui.listTopAnchor:SetPoint("TOPLEFT", ui.journeyBanner, "BOTTOMLEFT", 0, -6)
        ui.listTopAnchor:SetPoint("TOPRIGHT", ui.journeyBanner, "BOTTOMRIGHT", 0, -6)
    else
        ui.journeyBanner:Hide()
        ui.listTopAnchor:ClearAllPoints()
        ui.listTopAnchor:SetPoint("TOPLEFT", ui.panel, "TOPLEFT", 10, -48)
        ui.listTopAnchor:SetPoint("TOPRIGHT", ui.panel, "TOPRIGHT", -10, -48)
    end
end

local function NormalizeSearch(str)
    return (tostring(str or ""):lower():gsub("[%p%s]+", ""))
end

-- Rebuild the scrollable list of destinations
local function RefreshDestinationList()
    if not ui.panel or not ui.listContent then
        return
    end

    local items = {}
    local query = (state.searchText or ""):lower()
    local normQuery = NormalizeSearch(query)
    local savingsOnly = CFF.settings.savingsOnlyFilter
    local cheapCount = 0

    for dest, route in pairs(state.routesByDest) do
        if route.isCheaper then
            cheapCount = cheapCount + 1
        end
        local matchesSearch = (query == "")
            or dest:lower():find(query, 1, true)
            or (normQuery ~= "" and NormalizeSearch(dest):find(normQuery, 1, true))
        local matchesFilter = (not savingsOnly) or route.isCheaper
        if matchesSearch and matchesFilter then
            items[#items + 1] = route
        end
    end

    -- Sort: biggest savings first, then alphabetical
    table.sort(items, function(a, b)
        if a.isCheaper ~= b.isCheaper then
            return a.isCheaper
        end
        if a.savings ~= b.savings then
            return a.savings > b.savings
        end
        return a.destination < b.destination
    end)

    ui.statusText:SetText(string.format(
        "From: |cffffffff%s|r  |  Deals: |cff33ff99%d|r  |  Hubs: %d/%d",
        CFF.ShortNodeName(state.currentOrigin or "?"),
        cheapCount,
        state.learnedReachableHubs,
        state.totalReachableHubs
    ))

    local rowHeight = 24
    ui.rows = ui.rows or {}

    for i, route in ipairs(items) do
        local row = ui.rows[i]
        if not row then
            row = CreateFrame("Button", nil, ui.listContent)
            row:SetHeight(rowHeight)

            local bg = row:CreateTexture(nil, "BACKGROUND")
            bg:SetAllPoints(row)
            row.bg = bg

            local hl = row:CreateTexture(nil, "HIGHLIGHT")
            hl:SetAllPoints(row)
            hl:SetColorTexture(1, 1, 1, 0.12)

            local nameTxt = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            nameTxt:SetPoint("LEFT", row, "LEFT", 6, 0)
            nameTxt:SetJustifyH("LEFT")
            nameTxt:SetWidth(202)
            nameTxt:SetWordWrap(false)
            row.nameTxt = nameTxt

            local rightTxt = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            rightTxt:SetPoint("RIGHT", row, "RIGHT", -6, 0)
            rightTxt:SetJustifyH("RIGHT")
            row.rightTxt = rightTxt

            ui.rows[i] = row
        end

        row:SetPoint("TOPLEFT", ui.listContent, "TOPLEFT", 0, -((i - 1) * rowHeight))
        row:SetPoint("TOPRIGHT", ui.listContent, "TOPRIGHT", -2, -((i - 1) * rowHeight))

        local isSelected = (state.selectedDest == route.destination)
        if isSelected then
            row.bg:SetColorTexture(0.18, 0.45, 0.30, 0.65)
        elseif i % 2 == 0 then
            row.bg:SetColorTexture(1, 1, 1, 0.04)
        else
            row.bg:SetColorTexture(0, 0, 0, 0)
        end

        if route.isCheaper then
            row.nameTxt:SetText("|cff33ff99*|r " .. route.destination)
            row.rightTxt:SetText(string.format(
                "|cff33ff99-%s|r",
                CFF.FormatMoney(route.savings, route.hasEstimate)
            ))
        else
            row.nameTxt:SetText("|cffcccccc" .. route.destination .. "|r")
            row.rightTxt:SetText("|cff888888" .. CFF.FormatMoney(route.directCost, false) .. "|r")
        end

        row:SetScript("OnClick", function()
            state.selectedDest = route.destination
            CFF.RefreshUI()
        end)
        row:SetScript("OnEnter", function()
            UpdateMapHighlights(route.destination)
        end)
        row:SetScript("OnLeave", function()
            UpdateMapHighlights(state.selectedDest)
        end)
        row:Show()
    end

    for i = #items + 1, #ui.rows do
        ui.rows[i]:Hide()
    end

    if #items == 0 then
        ui.emptyListText:Show()
        if savingsOnly then
            ui.emptyListText:SetText("No cheaper split routes found yet from here.\nVisit more Flight Masters to learn outgoing hub fares!")
        else
            ui.emptyListText:SetText("No matching destinations.")
        end
    else
        ui.emptyListText:Hide()
    end

    ui.listContent:SetHeight(math.max(1, #items * rowHeight))
end

local function RefreshSavingsBadge()
    if not ui.savingsBadgeText then
        return
    end
    local cSaved, _, aSaved = CFF.GetLifetimeSavings()
    local displayCopper = (aSaved > cSaved) and aSaved or cSaved
    ui.savingsBadgeText:SetText("|cff33ff99Saved:|r " .. CFF.FormatMoney(displayCopper, false))
end

function CFF.RefreshUI()
    if not state.isOpen then
        return
    end
    RecomputeRoutes()
    if ui.panel and ui.panel:IsShown() then
        RefreshSavingsBadge()
        RefreshJourneyBanner()
        RefreshDestinationList()
        RefreshDetailCard()
        if ui.autoBoardCB then
            ui.autoBoardCB:SetChecked(CFF.settings.autoBoardNextLeg and true or false)
        end
    end
    UpdateMapBadgesAndHooks()
    UpdateMapHighlights(state.hoveredDest or state.selectedDest)
end

-- Build the docked Cheapest Route Planner side panel
local function CreatePlannerPanel()
    if ui.panel then
        return ui.panel
    end

    local parent = TaxiFrame or UIParent
    local panel = CreateFrame("Frame", "CheapFlightForeverPanel", parent, BACKDROP_TEMPLATE)
    panel:SetSize(356, 496)
    panel:SetFrameStrata("HIGH")
    ApplyDarkBackdrop(panel, 0.25, 0.75, 0.45)
    if TaxiFrame then
        panel:SetPoint("TOPLEFT", TaxiFrame, "TOPRIGHT", 6, -12)
    else
        panel:SetPoint("CENTER")
    end
    panel:Hide()
    ui.panel = panel

    -- Header
    local title = panel:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    title:SetPoint("TOPLEFT", panel, "TOPLEFT", 12, -10)
    title:SetText("|cff33ff99CheapFlight Forever|r")

    local closeBtn = CreateFrame("Button", nil, panel, "UIPanelCloseButton")
    closeBtn:SetPoint("TOPRIGHT", panel, "TOPRIGHT", -2, -2)
    closeBtn:SetScript("OnClick", function()
        panel:Hide()
    end)

    -- Lifetime Savings Badge (hover for Character + Account breakdown)
    local savingsBtn = CreateFrame("Frame", nil, panel)
    savingsBtn:SetSize(130, 18)
    savingsBtn:SetPoint("RIGHT", closeBtn, "LEFT", -2, 0)
    savingsBtn:EnableMouse(true)

    local savingsText = savingsBtn:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    savingsText:SetPoint("RIGHT", savingsBtn, "RIGHT", 0, 0)
    savingsText:SetJustifyH("RIGHT")
    savingsText:SetText("|cff33ff99Saved:|r 0c")
    ui.savingsBadgeText = savingsText

    savingsBtn:SetScript("OnEnter", function(self)
        if not GameTooltip then
            return
        end
        local cSaved, cTrips, aSaved, aTrips = CFF.GetLifetimeSavings()
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:AddLine("|cff33ff99CheapFlight Lifetime Savings|r")
        GameTooltip:AddDoubleLine(
            "This Character:",
            string.format("%s (%d trip%s)", CFF.FormatMoney(cSaved, false), cTrips, cTrips == 1 and "" or "s"),
            1, 1, 1, 0.2, 1, 0.5
        )
        GameTooltip:AddDoubleLine(
            "Account-Wide:",
            string.format("%s (%d trip%s)", CFF.FormatMoney(aSaved, false), aTrips, aTrips == 1 and "" or "s"),
            1, 1, 1, 1, 0.85, 0.2
        )
        local j = CFF.GetActiveJourney()
        if j and j.directCost and j.directCost > 0 then
            GameTooltip:AddLine(" ")
            GameTooltip:AddLine("|cffffd200Active Trip -> " .. CFF.ShortNodeName(j.destination) .. "|r")
            GameTooltip:AddDoubleLine("Spent so far:", CFF.FormatMoney(j.spentSoFar or 0, false), 0.85, 0.85, 0.85, 1, 1, 1)
            GameTooltip:AddDoubleLine("Original direct fare:", CFF.FormatMoney(j.directCost, false), 0.85, 0.85, 0.85, 0.85, 0.85, 0.85)
        end
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine("|cff999999Credited when you complete a multi-stop trip.|r")
        GameTooltip:Show()
    end)
    savingsBtn:SetScript("OnLeave", function()
        if GameTooltip then
            GameTooltip:Hide()
        end
    end)

    local statusText = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    statusText:SetPoint("TOPLEFT", panel, "TOPLEFT", 12, -28)
    statusText:SetPoint("TOPRIGHT", panel, "TOPRIGHT", -28, -28)
    statusText:SetJustifyH("LEFT")
    statusText:SetText("Open a Flight Master to scan prices.")
    ui.statusText = statusText

    -- Active Journey Banner
    local journeyBanner = CreateFrame("Frame", nil, panel, BACKDROP_TEMPLATE)
    journeyBanner:SetPoint("TOPLEFT", panel, "TOPLEFT", 10, -46)
    journeyBanner:SetPoint("TOPRIGHT", panel, "TOPRIGHT", -10, -46)
    journeyBanner:SetHeight(44)
    ApplyDarkBackdrop(journeyBanner, 1.0, 0.82, 0.15)
    journeyBanner:Hide()
    ui.journeyBanner = journeyBanner

    local journeyText = journeyBanner:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    journeyText:SetPoint("LEFT", journeyBanner, "LEFT", 8, 0)
    journeyText:SetPoint("RIGHT", journeyBanner, "RIGHT", -78, 0)
    journeyText:SetJustifyH("LEFT")
    ui.journeyText = journeyText

    local journeyCancelBtn = CreateFrame("Button", nil, journeyBanner, "UIPanelButtonTemplate")
    journeyCancelBtn:SetSize(22, 22)
    journeyCancelBtn:SetPoint("RIGHT", journeyBanner, "RIGHT", -6, 0)
    journeyCancelBtn:SetText("X")
    journeyCancelBtn:SetScript("OnClick", function()
        CFF.ClearActiveJourney()
        CFF.RefreshUI()
    end)

    local journeyFlyBtn = CreateFrame("Button", nil, journeyBanner, "UIPanelButtonTemplate")
    journeyFlyBtn:SetSize(44, 22)
    journeyFlyBtn:SetPoint("RIGHT", journeyCancelBtn, "LEFT", -3, 0)
    journeyFlyBtn:SetText("Fly")
    ui.journeyFlyBtn = journeyFlyBtn

    -- Filter bar anchor
    local listTopAnchor = CreateFrame("Frame", nil, panel)
    listTopAnchor:SetPoint("TOPLEFT", panel, "TOPLEFT", 10, -48)
    listTopAnchor:SetPoint("TOPRIGHT", panel, "TOPRIGHT", -10, -48)
    listTopAnchor:SetHeight(24)
    ui.listTopAnchor = listTopAnchor

    local searchBox = CreateFrame("EditBox", nil, listTopAnchor, "InputBoxTemplate")
    searchBox:SetSize(200, 20)
    searchBox:SetPoint("LEFT", listTopAnchor, "LEFT", 6, 0)
    searchBox:SetAutoFocus(false)
    searchBox:SetScript("OnTextChanged", function(self)
        state.searchText = self:GetText() or ""
        RefreshDestinationList()
    end)
    searchBox:SetScript("OnEscapePressed", function(self)
        self:ClearFocus()
    end)
    local placeholder = searchBox:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    placeholder:SetPoint("LEFT", searchBox, "LEFT", 4, 0)
    placeholder:SetText("Search destination...")
    searchBox:HookScript("OnTextChanged", function(self)
        if (self:GetText() or "") == "" then
            placeholder:Show()
        else
            placeholder:Hide()
        end
    end)

    local dealsCB = CreateCheckbox(
        listTopAnchor,
        "Deals only",
        CFF.settings.savingsOnlyFilter,
        function(checked)
            CFF.settings.savingsOnlyFilter = checked
            RefreshDestinationList()
        end,
        "Deals only",
        "Hide destinations where flying direct is already the cheapest known option."
    )
    dealsCB:SetPoint("LEFT", searchBox, "RIGHT", 10, 0)

    -- Scrollable Destination List
    local listBox = CreateFrame("Frame", nil, panel, BACKDROP_TEMPLATE)
    listBox:SetPoint("TOPLEFT", listTopAnchor, "BOTTOMLEFT", 0, -4)
    listBox:SetPoint("TOPRIGHT", listTopAnchor, "BOTTOMRIGHT", 0, -4)
    listBox:SetPoint("BOTTOM", panel, "BOTTOM", 0, 224)
    ApplyDarkBackdrop(listBox, 0.30, 0.35, 0.40)

    local scrollFrame = CreateFrame("ScrollFrame", "CheapFlightForeverScrollFrame", listBox, "UIPanelScrollFrameTemplate")
    scrollFrame:SetPoint("TOPLEFT", listBox, "TOPLEFT", 5, -5)
    scrollFrame:SetPoint("BOTTOMRIGHT", listBox, "BOTTOMRIGHT", -25, 5)

    local listContent = CreateFrame("Frame", nil, scrollFrame)
    listContent:SetWidth(298)
    listContent:SetHeight(1)
    scrollFrame:SetScrollChild(listContent)
    ui.listContent = listContent

    local emptyListText = listBox:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    emptyListText:SetPoint("CENTER", listBox, "CENTER", -8, 0)
    emptyListText:SetWidth(260)
    emptyListText:SetJustifyH("CENTER")
    emptyListText:Hide()
    ui.emptyListText = emptyListText

    -- Selected Route Detail Card
    local detailBox = CreateFrame("Frame", nil, panel, BACKDROP_TEMPLATE)
    detailBox:SetPoint("TOPLEFT", listBox, "BOTTOMLEFT", 0, -6)
    detailBox:SetPoint("TOPRIGHT", listBox, "BOTTOMRIGHT", 0, -6)
    detailBox:SetPoint("BOTTOM", panel, "BOTTOM", 0, 56)
    ApplyDarkBackdrop(detailBox, 0.25, 0.65, 0.40)
    ui.detailBox = detailBox

    local detailTitle = detailBox:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    detailTitle:SetPoint("TOPLEFT", detailBox, "TOPLEFT", 9, -8)
    detailTitle:SetPoint("TOPRIGHT", detailBox, "TOPRIGHT", -9, -8)
    detailTitle:SetJustifyH("LEFT")
    ui.detailTitle = detailTitle

    local detailSummary = detailBox:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    detailSummary:SetPoint("TOPLEFT", detailTitle, "BOTTOMLEFT", 0, -3)
    detailSummary:SetPoint("RIGHT", detailBox, "RIGHT", -9, 0)
    detailSummary:SetJustifyH("LEFT")
    detailSummary:SetSpacing(2)
    ui.detailSummary = detailSummary

    local detailDivider = detailBox:CreateTexture(nil, "ARTWORK")
    detailDivider:SetHeight(1)
    detailDivider:SetPoint("TOPLEFT", detailSummary, "BOTTOMLEFT", 0, -5)
    detailDivider:SetPoint("RIGHT", detailBox, "RIGHT", -9, 0)
    detailDivider:SetColorTexture(0.25, 0.55, 0.38, 0.55)

    -- Scrollable Route Steps Container
    local stepsScroll = CreateFrame("ScrollFrame", "CheapFlightForeverStepsScroll", detailBox, "UIPanelScrollFrameTemplate")
    stepsScroll:SetPoint("TOPLEFT", detailDivider, "BOTTOMLEFT", 0, -4)
    stepsScroll:SetPoint("BOTTOMRIGHT", detailBox, "BOTTOMRIGHT", -26, 38)
    ui.stepsScroll = stepsScroll

    local stepsContent = CreateFrame("Frame", nil, stepsScroll)
    stepsContent:SetWidth(292)
    stepsContent:SetHeight(1)
    stepsScroll:SetScrollChild(stepsContent)
    ui.stepsContent = stepsContent

    local detailSteps = stepsContent:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    detailSteps:SetPoint("TOPLEFT", stepsContent, "TOPLEFT", 1, -1)
    detailSteps:SetWidth(290)
    detailSteps:SetJustifyH("LEFT")
    detailSteps:SetSpacing(3)
    ui.detailSteps = detailSteps

    local flyNextBtn = CreateFrame("Button", nil, detailBox, "UIPanelButtonTemplate")
    flyNextBtn:SetHeight(26)
    flyNextBtn:SetPoint("BOTTOMLEFT", detailBox, "BOTTOMLEFT", 8, 8)
    flyNextBtn:SetPoint("BOTTOMRIGHT", detailBox, "BOTTOMRIGHT", -112, 8)
    flyNextBtn:SetText("Select a destination")
    ClampButtonText(flyNextBtn)
    flyNextBtn:Disable()
    flyNextBtn:SetScript("OnClick", function()
        local route = state.selectedDest and state.routesByDest[state.selectedDest]
        if not route or not route.nextSlot or not TakeTaxiNode then
            return
        end
        local active = CFF.GetActiveJourney()
        if route.isCheaper then
            -- Only start a fresh journey if not already mid-trip to this same destination
            if not active or active.destination ~= route.destination then
                CFF.SetActiveJourney(route.destination, route)
                CFF.Print(string.format(
                    "Starting cheap trip to |cffffd200%s|r: Flying Step 1 to |cff33ff99%s|r (%s).",
                    route.destination,
                    route.nextStop,
                    CFF.FormatMoneyPlain(route.legs[1].cost)
                ))
            end
        elseif not active or active.destination ~= route.destination then
            CFF.ClearActiveJourney()
        end
        TakeTaxiNode(route.nextSlot)
    end)
    flyNextBtn:SetScript("OnEnter", function(self)
        local route = state.selectedDest and state.routesByDest[state.selectedDest]
        if not route or not GameTooltip then
            return
        end
        local firstLeg = route.legs[1]
        if not firstLeg then
            return
        end
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        if route.isCheaper then
            GameTooltip:AddLine("|cff33ff99Start Cheapest Route (Step 1)|r")
            GameTooltip:AddDoubleLine("Fly now to:", firstLeg.to, 0.85, 0.85, 0.85, 1, 0.82, 0.2)
            local legDur = CFF.FormatDuration(firstLeg.duration, firstLeg.durationEst)
            GameTooltip:AddDoubleLine(
                "Step 1 fare:",
                CFF.FormatMoney(firstLeg.cost, false) .. (legDur ~= "" and ("  |cff99ddff(" .. legDur .. ")|r") or ""),
                0.85, 0.85, 0.85, 1, 1, 1
            )
            local totDur = CFF.FormatDuration(route.totalTime, route.totalTimeEst)
            GameTooltip:AddDoubleLine(
                "Full split total:",
                CFF.FormatMoney(route.totalCost, route.hasEstimate) .. (totDur ~= "" and ("  |cff99ddff(" .. totDur .. ")|r") or ""),
                0.85, 0.85, 0.85, 0.2, 1, 0.5
            )
            GameTooltip:AddDoubleLine(
                "You save:",
                string.format("%s (%.0f%%)", CFF.FormatMoney(route.savings, route.hasEstimate), route.savingsPct),
                0.85, 0.85, 0.85, 0.2, 1, 0.5
            )
            GameTooltip:AddLine(" ")
            GameTooltip:AddLine("|cff999999Arms the Active Trip tracker for your stopover(s).|r", 0.65, 0.65, 0.65, true)
        else
            GameTooltip:AddLine("|cff33ff99Fly Direct|r")
            GameTooltip:AddDoubleLine("Destination:", route.destination, 0.85, 0.85, 0.85, 1, 1, 1)
            local dirDur = CFF.FormatDuration(route.directTime, route.directTimeEst)
            GameTooltip:AddDoubleLine(
                "Direct fare:",
                CFF.FormatMoney(route.directCost, false) .. (dirDur ~= "" and ("  |cff99ddff(" .. dirDur .. ")|r") or ""),
                0.85, 0.85, 0.85, 1, 1, 1
            )
        end
        GameTooltip:Show()
    end)
    flyNextBtn:SetScript("OnLeave", function()
        if GameTooltip then
            GameTooltip:Hide()
        end
    end)
    ui.flyNextBtn = flyNextBtn

    local flyDirectBtn = CreateFrame("Button", nil, detailBox, "UIPanelButtonTemplate")
    flyDirectBtn:SetSize(98, 26)
    flyDirectBtn:SetPoint("BOTTOMRIGHT", detailBox, "BOTTOMRIGHT", -8, 8)
    flyDirectBtn:SetText("Fly Direct")
    ClampButtonText(flyDirectBtn)
    flyDirectBtn:Hide()
    flyDirectBtn:SetScript("OnClick", function()
        local route = state.selectedDest and state.routesByDest[state.selectedDest]
        if route and route.destSlot and TakeTaxiNode then
            CFF.ClearActiveJourney()
            TakeTaxiNode(route.destSlot)
        end
    end)
    flyDirectBtn:SetScript("OnEnter", function(self)
        local route = state.selectedDest and state.routesByDest[state.selectedDest]
        if not route or not GameTooltip then
            return
        end
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:AddLine("|cffffd200Fly Direct (Skip Stops)|r")
        GameTooltip:AddDoubleLine("Destination:", route.destination, 0.85, 0.85, 0.85, 1, 1, 1)
        local dirDur = CFF.FormatDuration(route.directTime, route.directTimeEst)
        GameTooltip:AddDoubleLine(
            "Direct fare:",
            CFF.FormatMoney(route.directCost, false) .. (dirDur ~= "" and ("  |cff99ddff(" .. dirDur .. ")|r") or ""),
            0.85, 0.85, 0.85, 1, 1, 1
        )
        if route.isCheaper and route.savings > 0 then
            GameTooltip:AddDoubleLine(
                "Extra cost vs split:",
                "+" .. CFF.FormatMoney(route.savings, route.hasEstimate),
                0.85, 0.85, 0.85, 1, 0.45, 0.35
            )
            if route.timeDiff ~= nil and route.timeDiff > 2 then
                GameTooltip:AddDoubleLine(
                    "Time saved:",
                    CFF.FormatDuration(route.timeDiff, false),
                    0.85, 0.85, 0.85, 0.6, 0.85, 1
                )
            end
        end
        GameTooltip:Show()
    end)
    flyDirectBtn:SetScript("OnLeave", function()
        if GameTooltip then
            GameTooltip:Hide()
        end
    end)
    ui.flyDirectBtn = flyDirectBtn

    -- Footer Settings Bar (2 rows with explanatory hover tooltips)
    local autoBoardCB = CreateCheckbox(
        panel,
        "Auto-board next leg (hold Shift to pause)",
        CFF.settings.autoBoardNextLeg,
        function(checked)
            CFF.settings.autoBoardNextLeg = checked
        end,
        "Auto-board next leg",
        {
            "When you have an active multi-stop trip, clicking a transit Flight Master automatically skips gossip and boards your next leg.",
            { "Hold |cffffd200Shift|r while clicking the Flight Master to pause.", 0.85, 0.85, 0.85 },
        }
    )
    autoBoardCB:SetPoint("BOTTOMLEFT", panel, "BOTTOMLEFT", 10, 30)
    ui.autoBoardCB = autoBoardCB

    local baseCB = CreateCheckbox(
        panel,
        "Base DB",
        CFF.settings.useBaselineFallback,
        function(checked)
            CFF.settings.useBaselineFallback = checked
            CFF.RefreshUI()
        end,
        "Base DB (Built-in WoW Forever Fares)",
        {
            "Uses WoW Forever's built-in flight network (~base) as a fallback for hubs you have not visited yet.",
            { "Automatically scales for the 50% Frequent Flier perk. Visiting a hub overrides ~base with your exact reputation-adjusted fare.", 0.82, 0.82, 0.82 },
        }
    )
    baseCB:SetPoint("BOTTOMLEFT", panel, "BOTTOMLEFT", 10, 8)

    local revCB = CreateCheckbox(
        panel,
        "Reverse",
        CFF.settings.useReverseEstimate,
        function(checked)
            CFF.settings.useReverseEstimate = checked
            CFF.RefreshUI()
        end,
        "Reverse-Price Estimate",
        {
            "When hub B has not been visited yet, estimates B -> C using the known reverse fare C -> B (~est).",
            { "Helpful if Base DB is disabled or for newly added hubs.", 0.82, 0.82, 0.82 },
        }
    )
    revCB:SetPoint("LEFT", baseCB.label, "RIGHT", 12, 0)

    local altCB = CreateCheckbox(
        panel,
        "Alts",
        CFF.settings.useFactionFallback,
        function(checked)
            CFF.settings.useFactionFallback = checked
            CFF.RefreshUI()
        end,
        "Same-Faction Alt & Imported Prices",
        {
            "Reuses flight fares recorded on your other characters of the same faction (or imported via Share / /cf import) as ~est fallback.",
            { "Replaced automatically with exact prices once this character visits each hub.", 0.82, 0.82, 0.82 },
        }
    )
    altCB:SetPoint("LEFT", revCB.label, "RIGHT", 12, 0)

    local shareBtn = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
    shareBtn:SetSize(56, 20)
    shareBtn:SetPoint("BOTTOMRIGHT", panel, "BOTTOMRIGHT", -10, 8)
    shareBtn:SetText("Share")
    ClampButtonText(shareBtn)
    shareBtn:SetScript("OnClick", function()
        CFF.ShowExportDialog()
    end)
    shareBtn:SetScript("OnEnter", function(self)
        if not GameTooltip then
            return
        end
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:AddLine("|cff33ff99Export / Import Flight Prices|r")
        GameTooltip:AddLine("Share your learned continent price table with friends or guildmates via a CFF1|... string.", 1, 1, 1, true)
        GameTooltip:Show()
    end)
    shareBtn:SetScript("OnLeave", function()
        if GameTooltip then
            GameTooltip:Hide()
        end
    end)

    -- Toggle button anchored neatly onto TaxiFrame
    if TaxiFrame and not ui.toggleBtn then
        local toggleBtn = CreateFrame("Button", "CheapFlightForeverToggleBtn", TaxiFrame, "UIPanelButtonTemplate")
        toggleBtn:SetSize(88, 22)
        toggleBtn:SetPoint("TOPRIGHT", TaxiFrame, "TOPRIGHT", -34, -34)
        toggleBtn:SetText("CheapFlight")
        toggleBtn:SetScript("OnClick", function()
            CFF.TogglePanel()
        end)
        ui.toggleBtn = toggleBtn
    end

    return panel
end

function CFF.TogglePanel()
    local panel = CreatePlannerPanel()
    if panel:IsShown() then
        panel:Hide()
    else
        panel:Show()
        CFF.RefreshUI()
    end
end

-- Shared Import / Export Modal Dialog
local function GetShareDialog()
    if ui.shareDialog then
        return ui.shareDialog
    end

    local dlg = CreateFrame("Frame", "CheapFlightForeverShareDialog", UIParent, BACKDROP_TEMPLATE)
    dlg:SetSize(440, 260)
    dlg:SetPoint("CENTER")
    dlg:SetFrameStrata("DIALOG")
    dlg:SetMovable(true)
    dlg:EnableMouse(true)
    dlg:RegisterForDrag("LeftButton")
    dlg:SetScript("OnDragStart", dlg.StartMoving)
    dlg:SetScript("OnDragStop", dlg.StopMovingOrSizing)
    ApplyDarkBackdrop(dlg, 0.35, 0.75, 0.50)
    dlg:Hide()

    local title = dlg:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    title:SetPoint("TOPLEFT", dlg, "TOPLEFT", 14, -12)
    dlg.title = title

    local sub = dlg:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    sub:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -4)
    sub:SetPoint("TOPRIGHT", dlg, "TOPRIGHT", -32, -26)
    sub:SetJustifyH("LEFT")
    dlg.sub = sub

    local closeBtn = CreateFrame("Button", nil, dlg, "UIPanelCloseButton")
    closeBtn:SetPoint("TOPRIGHT", dlg, "TOPRIGHT", -2, -2)

    local scroll = CreateFrame("ScrollFrame", "CheapFlightForeverShareScroll", dlg, "UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", dlg, "TOPLEFT", 14, -52)
    scroll:SetPoint("BOTTOMRIGHT", dlg, "BOTTOMRIGHT", -32, 42)

    local editBox = CreateFrame("EditBox", nil, scroll)
    editBox:SetMultiLine(true)
    editBox:SetFontObject("ChatFontNormal")
    editBox:SetWidth(385)
    editBox:SetAutoFocus(false)
    editBox:SetScript("OnEscapePressed", function()
        dlg:Hide()
    end)
    scroll:SetScrollChild(editBox)
    dlg.editBox = editBox

    local actionBtn = CreateFrame("Button", nil, dlg, "UIPanelButtonTemplate")
    actionBtn:SetSize(110, 24)
    actionBtn:SetPoint("BOTTOMRIGHT", dlg, "BOTTOMRIGHT", -14, 10)
    dlg.actionBtn = actionBtn

    local switchBtn = CreateFrame("Button", nil, dlg, "UIPanelButtonTemplate")
    switchBtn:SetSize(110, 24)
    switchBtn:SetPoint("BOTTOMLEFT", dlg, "BOTTOMLEFT", 14, 10)
    dlg.switchBtn = switchBtn

    ui.shareDialog = dlg
    return dlg
end

function CFF.ShowExportDialog()
    local dlg = GetShareDialog()
    local cKey = CFF.GetContinentKey()
    local fKey = CFF.GetFactionKey()
    local facG = CFF.GetFactionContinentGraph(fKey, cKey, false)
    local charG = CFF.GetCharContinentGraph(cKey, false)
    local sourceGraph = (facG and next(facG)) and facG or charG
    local exported = CFF.Graph.ExportGraph(sourceGraph or {}, fKey, cKey)

    dlg.title:SetText("|cff33ff99CheapFlight Forever - Export Prices|r")
    dlg.sub:SetText("Press Ctrl+C to copy your learned WoW Forever flight prices for this continent.")
    dlg.editBox:SetText(exported)
    dlg.editBox:HighlightText()
    dlg.editBox:SetFocus()

    dlg.actionBtn:SetText("Select All")
    dlg.actionBtn:SetScript("OnClick", function()
        dlg.editBox:HighlightText()
        dlg.editBox:SetFocus()
    end)

    dlg.switchBtn:SetText("Switch to Import")
    dlg.switchBtn:SetScript("OnClick", function()
        CFF.ShowImportDialog()
    end)
    dlg:Show()
end

function CFF.ShowImportDialog()
    local dlg = GetShareDialog()
    dlg.title:SetText("|cff33ff99CheapFlight Forever - Import Prices|r")
    dlg.sub:SetText("Paste a CFF1|... string below to merge prices into your faction fallback database.")
    dlg.editBox:SetText("")
    dlg.editBox:SetFocus()

    dlg.actionBtn:SetText("Import")
    dlg.actionBtn:SetScript("OnClick", function()
        local text = dlg.editBox:GetText()
        local fKey = CFF.GetFactionKey()
        local cKey = CFF.GetContinentKey()
        local facG = CFF.GetFactionContinentGraph(fKey, cKey, true)
        local ok, metaOrErr, edges, hubs = CFF.Graph.ImportGraph(text, facG, false)
        if ok then
            CFF.Print(string.format("Imported %d flight prices across %d hubs (faction fallback).", edges, hubs))
            dlg:Hide()
            CFF.RefreshUI()
        else
            CFF.Print("|cffff5555Import failed:|r " .. tostring(metaOrErr))
        end
    end)

    dlg.switchBtn:SetText("Switch to Export")
    dlg.switchBtn:SetScript("OnClick", function()
        CFF.ShowExportDialog()
    end)
    dlg:Show()
end

-- Flight Master Event Handling
local function OnTaxiMapOpened()
    EnsureHooks()
    if not NumTaxiNodes or not TaxiNodeGetType or not TaxiNodeName or not TaxiNodeCost then
        return
    end

    state.isOpen = true
    state.flightTakenThisOpen = false
    state.continentKey = CFF.GetContinentKey()
    state.factionKey = CFF.GetFactionKey()
    state.currentOrigin = nil
    state.liveNodes = {}
    state.slotToName = {}
    state.nameToSlot = {}
    state.hoveredDest = nil

    local numNodes = NumTaxiNodes() or 0
    -- First pass: populate slotToName so TaxiGetNodeSlot hop chains resolve cleanly
    for slot = 1, numNodes do
        local name = TaxiNodeName(slot)
        if name and name ~= "" then
            state.slotToName[slot] = name
        end
    end

    -- Second pass: read node types, costs, hop counts, and live direct hop chains
    for slot = 1, numNodes do
        local nodeType = TaxiNodeGetType(slot)
        local name = state.slotToName[slot]
        if name and name ~= "" then
            if nodeType == "CURRENT" then
                state.currentOrigin = name
                state.nameToSlot[name] = slot
            elseif nodeType == "REACHABLE" then
                -- IMPORTANT: Call GetNumRoutes(slot) BEFORE TaxiNodeCost(slot)!
                -- In WoW Classic/Forever, multi-hop route costs are lazily calculated
                -- by GetNumRoutes(slot); calling TaxiNodeCost(slot) first returns 0.
                local hops = (GetNumRoutes and GetNumRoutes(slot)) or 1
                local cost = TaxiNodeCost(slot) or 0
                state.nameToSlot[name] = slot
                if cost > 0 then
                    state.liveNodes[name] = {
                        cost = cost,
                        hops = hops,
                        slot = slot,
                        hopChain = ExtractDirectHopChain(slot, hops),
                    }
                end
            elseif not state.nameToSlot[name] then
                state.nameToSlot[name] = slot
            end
        end
    end

    if not state.currentOrigin then
        return
    end

    -- Auto-record live prices from this Flight Master
    local charG = CFF.GetCharContinentGraph(state.continentKey, true)
    local facG = CFF.GetFactionContinentGraph(state.factionKey, state.continentKey, true)
    CFF.Graph.RecordFromOrigin(charG, facG, state.currentOrigin, state.liveNodes)

    -- Compute cheapest multi-stop routes
    RecomputeRoutes()

    -- Check Active Journey progress
    local shouldAutoBoardSlot = nil
    local shouldAutoBoardName = nil
    local shouldAutoBoardCost = 0
    local journey = CFF.GetActiveJourney()
    if journey then
        if journey.destination == state.currentOrigin then
            CFF.Print("You arrived at your destination: |cff33ff99" .. journey.destination .. "|r!")
            CFF.ClearActiveJourney()
            state.selectedDest = nil
        elseif state.routesByDest[journey.destination] then
            state.selectedDest = journey.destination
            local route = state.routesByDest[journey.destination]
            local nextLeg = route.legs[1]
            if CFF.settings.autoBoardNextLeg and (journey.legsTaken or 0) >= 1 and nextLeg and nextLeg.slot and nextLeg.to ~= state.currentOrigin then
                if IsShiftKeyDown and IsShiftKeyDown() then
                    CFF.Print("Shift held - auto-board paused. Next flight: |cff33ff99" .. nextLeg.to .. "|r (" .. CFF.FormatMoneyPlain(nextLeg.cost) .. ").")
                elseif GetMoney and GetMoney() < (nextLeg.cost or 0) then
                    CFF.Print("|cffff6666Not enough money to auto-board|r -> " .. nextLeg.to .. " (" .. CFF.FormatMoneyPlain(nextLeg.cost) .. ").")
                else
                    shouldAutoBoardSlot = nextLeg.slot
                    shouldAutoBoardName = nextLeg.to
                    shouldAutoBoardCost = nextLeg.cost or 0
                end
            else
                CFF.Print(string.format(
                    "Continuing trip to |cffffd200%s|r -> Next flight: |cff33ff99%s|r (%s).",
                    journey.destination,
                    nextLeg.to,
                    CFF.FormatMoneyPlain(nextLeg.cost)
                ))
            end
        else
            state.selectedDest = nil
        end
    else
        -- Default select the biggest savings deal if available
        local bestDest = nil
        local bestSavings = 0
        for dest, route in pairs(state.routesByDest) do
            if route.isCheaper and route.savings > bestSavings then
                bestSavings = route.savings
                bestDest = dest
            end
        end
        state.selectedDest = bestDest
    end

    local panel = CreatePlannerPanel()
    if TaxiFrame then
        panel:SetParent(TaxiFrame)
        panel:ClearAllPoints()
        panel:SetPoint("TOPLEFT", TaxiFrame, "TOPRIGHT", 6, -12)
        if not ui.toggleBtn then
            local toggleBtn = CreateFrame("Button", "CheapFlightForeverToggleBtn", TaxiFrame, "UIPanelButtonTemplate")
            toggleBtn:SetSize(88, 22)
            toggleBtn:SetPoint("TOPRIGHT", TaxiFrame, "TOPRIGHT", -34, -34)
            toggleBtn:SetText("CheapFlight")
            toggleBtn:SetScript("OnClick", function()
                CFF.TogglePanel()
            end)
            ui.toggleBtn = toggleBtn
        end
    end
    if CFF.settings.autoShowPanel or CFF.GetActiveJourney() then
        panel:Show()
    end

    -- Defer one frame so Blizzard's TaxiFrame finishes laying out TaxiButton1..N
    SafeAfter(0, function()
        if state.isOpen then
            CFF.RefreshUI()
            if shouldAutoBoardSlot and TakeTaxiNode and not state.flightTakenThisOpen then
                if IsShiftKeyDown and IsShiftKeyDown() then
                    CFF.Print("Shift held - auto-board cancelled.")
                    return
                end
                CFF.Print(string.format(
                    "Auto-boarding next leg -> |cff33ff99%s|r (%s)...",
                    shouldAutoBoardName or "next stop",
                    CFF.FormatMoneyPlain(shouldAutoBoardCost)
                ))
                TakeTaxiNode(shouldAutoBoardSlot)
            end
        end
    end)
end

-- Auto-select Flight Master gossip option during an active journey when Auto-board is enabled
local function OnGossipShow()
    if not CFF.settings or not CFF.settings.autoBoardNextLeg then
        return
    end
    if IsShiftKeyDown and IsShiftKeyDown() then
        return
    end
    local j = CFF.GetActiveJourney()
    if not j or (j.legsTaken or 0) < 1 then
        return
    end
    if C_GossipInfo and C_GossipInfo.GetOptions and C_GossipInfo.SelectOption then
        local opts = C_GossipInfo.GetOptions()
        if type(opts) == "table" then
            for _, opt in ipairs(opts) do
                if opt and opt.gossipOptionID and (opt.icon == 132057 or opt.type == "taxi") then
                    C_GossipInfo.SelectOption(opt.gossipOptionID)
                    return
                end
            end
        end
    end
end

local function OnTaxiMapClosed()
    state.isOpen = false
    state.flightTakenThisOpen = false
    state.hoveredDest = nil
    ClearHighlights()
    if ui.panel then
        ui.panel:Hide()
    end
end

function CFF.InitUI()
    local f = CreateFrame("Frame")
    f:RegisterEvent("TAXIMAP_OPENED")
    f:RegisterEvent("TAXIMAP_CLOSED")
    f:RegisterEvent("GOSSIP_SHOW")
    f:SetScript("OnEvent", function(_, event)
        if event == "TAXIMAP_OPENED" then
            OnTaxiMapOpened()
        elseif event == "TAXIMAP_CLOSED" then
            OnTaxiMapClosed()
        elseif event == "GOSSIP_SHOW" then
            OnGossipShow()
        end
    end)

    EnsureHooks()
end
