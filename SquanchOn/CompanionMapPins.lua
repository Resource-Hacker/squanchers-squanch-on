-- SPDX-License-Identifier: MIT
-- Vendor-neutral WorldMapFrame canvas overlay pins for CompanionDrawer options.
-- Renders forged-gold numbered waypoint pins with continent/parent projection,
-- hover route beacons, rich tooltips, and 3-way hover sync with zero combat taint.
local addonName, ns = ...

local Pins = {}
ns.CompanionMapPins = Pins

local ADDON_MEDIA = "Interface\\AddOns\\" .. addonName .. "\\media\\"

local CONST = {
    MAX_PINS = 6,
    MAX_RP_PINS = 24,
    ROUTE_DOT_COUNT = 18,
    TEX_WHITE = [[Interface\Buttons\WHITE8X8]],
    TEX_CIRCLE = ADDON_MEDIA .. "Crosshairs\\circle.tga",
    TEX_GLOW = ADDON_MEDIA .. "horde-reticle\\Aura22.tga",
    TEX_DIAMOND = ADDON_MEDIA .. "native-indicators\\diamond.tga",
    SCALE_MIN = 0.35,
    SCALE_MAX = 2.50,
    HOVER_SCALE_MULT = 1.14,
    OBSIDIAN_R = 0.03,
    OBSIDIAN_G = 0.03,
    OBSIDIAN_B = 0.04,
    OBSIDIAN_A = 0.94,
    ROUTE_UPDATE_INTERVAL = 0.12,
    MAX_SIZE_RETRIES = 6,
}

local RP_STATUS_STYLE = {
    IC          = { short = "IC",  label = "In Character",        r = 0.24, g = 0.90, b = 0.54 }, -- Emerald
    LFC         = { short = "LFC", label = "Looking for Contact", r = 0.98, g = 0.78, b = 0.24 }, -- Amber/Gold
    STORYTELLER = { short = "ST",  label = "Storyteller",         r = 0.78, g = 0.48, b = 0.98 }, -- Violet
    ST          = { short = "ST",  label = "Storyteller",         r = 0.78, g = 0.48, b = 0.98 }, -- Violet
    OOC         = { short = "OOC", label = "Out of Character",    r = 0.46, g = 0.68, b = 0.92 }, -- Steel-Blue
}

local State = {
    overlay = nil,
    overlayCanvas = nil,
    overlayLevel = 2350,
    pins = {},
    activePins = {},
    activeCount = 0,
    rpEntries = nil,
    rpPins = {},
    activeRpPins = {},
    activeRpCount = 0,
    hoveredRpPin = nil,
    viewedMapId = nil,
    lastInvScale = 1,
    lastCanvasW = 0,
    lastCanvasH = 0,
    hoveredIndex = nil,
    hoverSource = nil, -- "pin" | "external" | nil
    refreshQueued = false,
    sizeRetries = 0,
    drawerRegistered = false,
    hookedMap = false,
    hookedScroll = false,
    hookedCanvas = nil,
    hookedOpenMap = false,
    openMapCbOwner = {},
    hookedWaybound = false,
    usingWaybound = false,
    lastWbCx = nil,
    lastWbCy = nil,
    lastWbS = nil,
    fallbackZoneCache = nil,
    routeBeamOuter = nil,
    routeBeamInner = nil,
    routeDots = {},
    routePlayerRing = nil,
    routeVisible = false,
    routeStartX = 0,
    routeStartY = 0,
    routeEndX = 0,
    routeEndY = 0,
    routeActiveDots = 0,
    routeAccum = 0,
    animTime = 0,
    themeSubscribed = false,
}

local H = {}

-- ---------------------------------------------------------------------------
-- Safe utilities & DarkSkin theme helpers
-- ---------------------------------------------------------------------------

function H.isSecret(v)
    return _G.issecretvalue and _G.issecretvalue(v) or false
end

function H.safeStr(v)
    if H.isSecret(v) or type(v) ~= "string" then return nil end
    return v
end

function H.safeNum(v)
    if H.isSecret(v) or type(v) ~= "number" then return nil end
    if v ~= v or v == math.huge or v == -math.huge then return nil end
    return v
end

function H.trim(s)
    if type(s) ~= "string" then return "" end
    return (s:gsub("^%s+", ""):gsub("%s+$", ""))
end

function H.clamp(v, lo, hi)
    if v < lo then return lo end
    if v > hi then return hi end
    return v
end

function H.inCombat()
    return _G.InCombatLockdown and _G.InCombatLockdown() or false
end

function H.rimRGB()
    local c = ns.DarkSkin and ns.DarkSkin.rimColor
    return (c and c[1]) or 0.90, (c and c[2]) or 0.684, (c and c[3]) or 0.378
end

function H.bodyRGB()
    local c = ns.DarkSkin and ns.DarkSkin.bodyTextColor
    return (c and c[1]) or 0.90, (c and c[2]) or 0.90, (c and c[3]) or 0.86
end

function H.bodyFontPath()
    if ns.UnitFrames and ns.UnitFrames.db and ns.UnitFrames.Font then
        local path = ns.UnitFrames:Font(ns.UnitFrames.db.font)
        if path then return path end
    end
    if ns.Media and ns.Media.Resolve then
        return ns.Media:Resolve("font", "PT Sans Narrow")
    end
    return _G.STANDARD_TEXT_FONT or "Fonts\\FRIZQT__.TTF"
end

function H.headingFont(size)
    local skin = ns.DarkSkin
    if skin and skin.HeadingFont then
        return skin:HeadingFont(size)
    end
    return H.bodyFontPath(), size or 10, "OUTLINE"
end

function H.truncate(text, maxChars)
    if type(text) ~= "string" then return "" end
    if #text <= maxChars then return text end
    return string.sub(text, 1, maxChars - 3) .. "..."
end

function H.cleanDetailText(raw)
    if type(raw) ~= "string" or raw == "" then return "" end
    local s = raw:gsub("\r\n", "\n"):gsub("\r", "\n")
    s = s:gsub("%*%*(.-)%*%*", "%1")
    s = s:gsub("`([^`]+)`", "%1")
    return H.trim(s)
end

-- ---------------------------------------------------------------------------
-- Map ID resolution, coordinate projection & player distance
-- ---------------------------------------------------------------------------

function H.normalizeCoords(rawX, rawY)
    local x = H.safeNum(tonumber(rawX))
    local y = H.safeNum(tonumber(rawY))
    if not (x and y) then return nil, nil, nil, nil end
    local nx, ny, dispX, dispY
    if x > 1.0 or y > 1.0 then
        dispX, dispY = x, y
        nx, ny = x / 100.0, y / 100.0
    else
        nx, ny = x, y
        dispX, dispY = x * 100.0, y * 100.0
    end
    nx = H.clamp(nx, 0.001, 0.999)
    ny = H.clamp(ny, 0.001, 0.999)
    dispX = H.clamp(dispX, 0.1, 99.9)
    dispY = H.clamp(dispY, 0.1, 99.9)
    return nx, ny, dispX, dispY
end

function H.getMapInfoSafe(mapId)
    local mapApi = _G.C_Map
    if not (mapApi and mapApi.GetMapInfo and mapId) then return nil end
    local ok, info = pcall(mapApi.GetMapInfo, mapId)
    if ok and type(info) == "table" then return info end
    return nil
end

function H.getPlayerMapId()
    local mapApi = _G.C_Map
    if not (mapApi and mapApi.GetBestMapForUnit) then return nil end
    local ok, mapId = pcall(mapApi.GetBestMapForUnit, "player")
    if ok then return H.safeNum(mapId) end
    return nil
end

function H.resolveFallbackMap(zoneOrId)
    local mapApi = _G.C_Map
    if not mapApi then return nil end
    if zoneOrId == nil or zoneOrId == "" then
        return H.getPlayerMapId()
    end
    local num = H.safeNum(tonumber(zoneOrId))
    if num and num > 0 then
        if not mapApi.GetMapInfo or H.getMapInfoSafe(num) ~= nil then
            return num
        end
    end
    if not State.fallbackZoneCache then
        State.fallbackZoneCache = {}
        if mapApi.GetMapChildrenInfo then
            local ok, children = pcall(mapApi.GetMapChildrenInfo, 947, nil, true)
            if ok and type(children) == "table" then
                for _, info in ipairs(children) do
                    if info and info.mapID and info.name and info.name ~= "" then
                        local k = string.lower(info.name)
                        local existing = State.fallbackZoneCache[k]
                        if not existing or (info.mapType == 3 and existing.mapType ~= 3) then
                            State.fallbackZoneCache[k] = { mapID = info.mapID, mapType = info.mapType }
                        end
                    end
                end
            end
        end
    end
    local needle = string.lower(H.trim(tostring(zoneOrId)))
    if needle == "" then return nil end
    local exact = State.fallbackZoneCache[needle]
    if exact then return exact.mapID end
    for k, entry in pairs(State.fallbackZoneCache) do
        if string.find(k, needle, 1, true) then
            return entry.mapID
        end
    end
    return nil
end

function H.resolveDestMapId(wp)
    if type(wp) ~= "table" then return nil end
    local zone = H.trim(H.safeStr(wp.zone) or "")
    local rawId = wp.uiMapId or wp.uiMapID or wp.mapId or wp.mapID
    local validMapId = nil
    if rawId ~= nil then
        local num = H.safeNum(tonumber(rawId))
        if num and num > 0 then
            local mapApi = _G.C_Map
            local info = (mapApi and mapApi.GetMapInfo) and H.getMapInfoSafe(num) or nil
            if not (mapApi and mapApi.GetMapInfo) or info ~= nil then
                validMapId = num
                if zone == "" then
                    return validMapId
                end
                local mapName = (type(info) == "table") and H.safeStr(info.name) or nil
                if mapName and mapName ~= "" then
                    local normMap = string.lower(H.trim(mapName)):gsub("^the%s+", "")
                    local normZone = string.lower(zone):gsub("^the%s+", "")
                    if normMap == normZone
                        or (normZone ~= "" and string.find(normMap, normZone, 1, true) ~= nil)
                        or (normMap ~= "" and string.find(normZone, normMap, 1, true) ~= nil)
                    then
                        return validMapId
                    end
                end
            end
        end
    end

    if zone ~= "" then
        local drawer = ns.CompanionDrawer
        if drawer and type(drawer.ResolveMapID) == "function" then
            local ok, resolved = pcall(drawer.ResolveMapID, drawer, zone)
            local valid = ok and H.safeNum(resolved)
            if valid and valid > 0 then
                return valid
            end
        end
        local fallback = H.resolveFallbackMap(zone)
        if fallback then return fallback end
        if validMapId then return validMapId end
        return nil
    end

    return H.getPlayerMapId()
end

function H.extractVectorXY(vec)
    if not vec then return nil, nil end
    if type(vec.GetXY) == "function" then
        local ok, x, y = pcall(vec.GetXY, vec)
        if ok then
            x, y = H.safeNum(x), H.safeNum(y)
            if x and y then return x, y end
        end
    end
    local x, y = H.safeNum(vec.x), H.safeNum(vec.y)
    if x and y then return x, y end
    return nil, nil
end

function H.isAncestorMap(ancestorId, childId)
    if not (ancestorId and childId) then return false end
    local cur = childId
    for _ = 1, 8 do
        local info = H.getMapInfoSafe(cur)
        local parentId = info and H.safeNum(info.parentMapID)
        if not parentId or parentId <= 0 or parentId == cur then
            return false
        end
        if parentId == ancestorId then
            return true
        end
        cur = parentId
    end
    return false
end

function H.openMapAPI()
    local om = _G.OpenMapAPI
    if om and om.major == 1 then return om end
    return nil
end

function H.openMapStitched()
    local om = H.openMapAPI()
    if om and type(om.IsStitched) == "function" then
        local ok, stitched = pcall(om.IsStitched)
        return ok and stitched == true
    end
    return false
end

function H.wayboundX()
    local x = _G.WBMT_X
    if type(x) == "table" and x.vp and x.frame and type(x.V) == "table" then
        return x
    end
    return nil
end

function H.wayboundActive()
    local x = H.wayboundX()
    if not (x and x.docked and x.frame:IsShown() and x.vp:IsShown()) then
        return false
    end
    local q = x.WIN
    if q and type(q.Active) == "function" then
        local ok, on = pcall(q.Active)
        if not (ok and on == true) then return false end
    end
    if not H.safeNum(x.V.s) or x.V.s <= 0 then
        return false
    end
    return true
end

function H.wayboundInCity()
    local x = H.wayboundX()
    return x and type(x.STADT) == "table" and x.STADT.state == "stadt" or false
end

function H.wayboundMapToPx(destMapId, nx, ny)
    local x = H.wayboundX()
    if not (x and destMapId and nx and ny) then return nil, nil end
    local fn = (type(x.L) == "table" and type(x.L.ToPx) == "function" and x.L.ToPx)
        or (type(x.MapToPx) == "function" and x.MapToPx)
    if not fn then return nil, nil end
    local ok, px, py = pcall(fn, destMapId, nx, ny)
    px, py = ok and H.safeNum(px) or nil, ok and H.safeNum(py) or nil
    if px and py then return px, py end
    return nil, nil
end

function H.wayboundPxToViewport(px, py, vw, vh)
    local x = H.wayboundX()
    if not (x and px and py and vw and vh and vw > 1 and vh > 1) then
        return nil, nil
    end
    local v = x.V
    local cx, cy, s = H.safeNum(v.cx), H.safeNum(v.cy), H.safeNum(v.s)
    if not (cx and cy and s and s > 0) then return nil, nil end
    return (px - cx) * s + vw * 0.5, (py - cy) * s + vh * 0.5
end

function H.projectToViewedMap(destMapId, nx, ny, viewedMapId)
    if not (destMapId and viewedMapId and nx and ny) then
        return nil, nil, false
    end

    -- When OpenMap's seamless stitched map is active, project through OpenMap's
    -- stitched world space so pins from neighboring zones in view stay aligned
    -- across every pan and zoom (including coords outside 0..1 of viewedMapId).
    local om = H.openMapAPI()
    if om and H.openMapStitched()
        and type(om.WorldFromMap) == "function"
        and type(om.MapFromWorld) == "function" then
        local okW, u, v = pcall(om.WorldFromMap, destMapId, nx, ny)
        u, v = okW and H.safeNum(u) or nil, okW and H.safeNum(v) or nil
        if u and v then
            local okM, px, py = pcall(om.MapFromWorld, viewedMapId, u, v)
            px, py = okM and H.safeNum(px) or nil, okM and H.safeNum(py) or nil
            if px and py and px >= -12 and px <= 13 and py >= -12 and py <= 13 then
                return px, py, destMapId == viewedMapId
            end
        end
    end

    if destMapId == viewedMapId then
        return nx, ny, true
    end

    local mapApi = _G.C_Map
    if not mapApi then return nil, nil, false end

    -- Primary projection: world-space conversion (supports continent, zone, subzone maps)
    if type(mapApi.GetWorldPosFromMapPos) == "function"
        and type(mapApi.GetMapPosFromWorldPos) == "function"
        and type(_G.CreateVector2D) == "function" then
        local okProj, px, py = pcall(function()
            local vec = _G.CreateVector2D(nx, ny)
            local continentId, worldPos = mapApi.GetWorldPosFromMapPos(destMapId, vec)
            if not (continentId and worldPos) then return nil, nil end
            local outMapId, mappedPos = mapApi.GetMapPosFromWorldPos(continentId, worldPos, viewedMapId)
            if outMapId ~= viewedMapId or not mappedPos then return nil, nil end
            return H.extractVectorXY(mappedPos)
        end)
        if okProj and px and py and px >= 0.01 and px <= 0.99 and py >= 0.01 and py <= 0.99 then
            return px, py, false
        end
    end

    -- Fallback projection: map rect mapping for multi-continent world maps (e.g. Azeroth)
    if type(mapApi.GetMapRectOnMap) == "function" and H.isAncestorMap(viewedMapId, destMapId) then
        local okRect, minX, maxX, minY, maxY = pcall(mapApi.GetMapRectOnMap, destMapId, viewedMapId)
        minX, maxX = H.safeNum(minX), H.safeNum(maxX)
        minY, maxY = H.safeNum(minY), H.safeNum(maxY)
        if okRect and minX and maxX and minY and maxY and (maxX > minX or maxY > minY) then
            local px = minX + nx * (maxX - minX)
            local py = minY + ny * (maxY - minY)
            if px >= 0.01 and px <= 0.99 and py >= 0.01 and py <= 0.99 then
                return px, py, false
            end
        end
    end

    return nil, nil, false
end

function H.getPlayerOnViewedMap(viewedMapId)
    if State.usingWaybound and H.wayboundActive() and not H.wayboundInCity() then
        local x = H.wayboundX()
        if x and type(x.PlayerPx) == "function" and State.lastCanvasW > 1 and State.lastCanvasH > 1 then
            local ok, px, py = pcall(x.PlayerPx)
            px, py = ok and H.safeNum(px) or nil, ok and H.safeNum(py) or nil
            if px and py then
                local vx, vy = H.wayboundPxToViewport(px, py, State.lastCanvasW, State.lastCanvasH)
                if vx and vy then
                    return vx / State.lastCanvasW, vy / State.lastCanvasH
                end
            end
        end
        return nil, nil
    end

    local mapApi = _G.C_Map
    if not (mapApi and viewedMapId and type(mapApi.GetPlayerMapPosition) == "function") then
        return nil, nil
    end

    local om = H.openMapAPI()
    if om and H.openMapStitched()
        and type(om.WorldFromMap) == "function"
        and type(om.MapFromWorld) == "function" then
        local playerMapId = H.getPlayerMapId()
        if playerMapId then
            local okP, pPos = pcall(mapApi.GetPlayerMapPosition, playerMapId, "player")
            if okP and pPos then
                local px0, py0 = H.extractVectorXY(pPos)
                if px0 and py0 then
                    local okW, u, v = pcall(om.WorldFromMap, playerMapId, px0, py0)
                    u, v = okW and H.safeNum(u) or nil, okW and H.safeNum(v) or nil
                    if u and v then
                        local okM, px, py = pcall(om.MapFromWorld, viewedMapId, u, v)
                        px, py = okM and H.safeNum(px) or nil, okM and H.safeNum(py) or nil
                        if px and py then
                            return px, py
                        end
                    end
                end
            end
        end
    end

    local okDirect, pos = pcall(mapApi.GetPlayerMapPosition, viewedMapId, "player")
    if okDirect and pos then
        local px, py = H.extractVectorXY(pos)
        if px and py and px >= 0.005 and px <= 0.995 and py >= 0.005 and py <= 0.995 then
            return px, py
        end
    end

    local playerMapId = H.getPlayerMapId()
    if playerMapId and playerMapId ~= viewedMapId then
        local okP, pPos = pcall(mapApi.GetPlayerMapPosition, playerMapId, "player")
        if okP and pPos then
            local px0, py0 = H.extractVectorXY(pPos)
            if px0 and py0 then
                local projX, projY = H.projectToViewedMap(playerMapId, px0, py0, viewedMapId)
                if projX and projY then
                    return projX, projY
                end
            end
        end
    end

    return nil, nil
end

function H.computeDistanceYards(destMapId, nx, ny)
    local mapApi = _G.C_Map
    if not (mapApi and destMapId and nx and ny
        and type(mapApi.GetBestMapForUnit) == "function"
        and type(mapApi.GetPlayerMapPosition) == "function"
        and type(mapApi.GetWorldPosFromMapPos) == "function"
        and type(_G.CreateVector2D) == "function") then
        return nil
    end

    local ok, yards = pcall(function()
        local playerMapId = mapApi.GetBestMapForUnit("player")
        if not playerMapId then return nil end
        local playerPos = mapApi.GetPlayerMapPosition(playerMapId, "player")
        if not playerPos then return nil end
        local pCont, pWorld = mapApi.GetWorldPosFromMapPos(playerMapId, playerPos)
        local dCont, dWorld = mapApi.GetWorldPosFromMapPos(destMapId, _G.CreateVector2D(nx, ny))
        if not (pCont and dCont and pCont == dCont and pWorld and dWorld) then
            return nil
        end
        local px, py = H.extractVectorXY(pWorld)
        local dx, dy = H.extractVectorXY(dWorld)
        if not (px and py and dx and dy) then return nil end
        local diffX, diffY = dx - px, dy - py
        return math.floor(math.sqrt(diffX * diffX + diffY * diffY) + 0.5)
    end)

    if ok and H.safeNum(yards) then
        return yards
    end
    return nil
end

-- ---------------------------------------------------------------------------
-- Canvas overlay host & safe frame-level calculation (zero WorldMap taint)
-- ---------------------------------------------------------------------------

function H.getMapCanvas(map)
    if H.wayboundActive() then
        local x = H.wayboundX()
        if x and x.vp then return x.vp, true end
    end
    if not map then return nil, false end
    if type(map.GetCanvas) == "function" then
        local ok, canvas = pcall(map.GetCanvas, map)
        if ok and canvas then return canvas, false end
    end
    if map.ScrollContainer and map.ScrollContainer.Child then
        return map.ScrollContainer.Child, false
    end
    return nil, false
end

function H.computeOverlayFrameLevel(map, canvas, isWaybound)
    local canvasLevel = (canvas and canvas.GetFrameLevel and H.safeNum(canvas:GetFrameLevel())) or 10
    if isWaybound then
        -- Waybound renders Fremdmarker at +33, player arrow at +58, hint text at +60.
        return canvasLevel + 62
    end
    local desired = math.max(canvasLevel + 260, 2350)

    -- Read Blizzard's waypoint pin level if available (pure read, no mutation)
    local mgr = map and map.pinFrameLevelsManager
    if mgr and type(mgr.GetValidFrameLevel) == "function" then
        local okLvl, wpLvl = pcall(mgr.GetValidFrameLevel, mgr, "PIN_FRAME_LEVEL_WAYPOINT_LOCATION")
        local n = okLvl and H.safeNum(wpLvl)
        if n and n > canvasLevel then
            desired = math.max(desired, n + 40)
        end
    end

    -- Stay cleanly beneath map overlay buttons, NavBar, and BorderFrame chrome
    local ceiling = nil
    local function considerCeiling(frame)
        if not (frame and frame.GetFrameLevel) then return end
        local lvl = H.safeNum(frame:GetFrameLevel())
        if lvl and lvl > canvasLevel + 500 then
            if not ceiling or lvl < ceiling then
                ceiling = lvl
            end
        end
    end

    if map then
        considerCeiling(map.BorderFrame)
        considerCeiling(map.NavBar)
        if type(map.overlayFrames) == "table" then
            for _, ov in ipairs(map.overlayFrames) do
                considerCeiling(ov)
            end
        end
    end

    -- Stay cleanly above OpenMap's stitched canvas art when OpenMap is active
    local om = H.openMapAPI()
    local omArtFloor = nil
    if om and H.openMapStitched() and type(om.ArtTopLevel) == "function" then
        local okTop, artTop = pcall(om.ArtTopLevel)
        artTop = okTop and H.safeNum(artTop) or nil
        if artTop and artTop > 0 then
            omArtFloor = artTop + 20
            desired = math.max(desired, omArtFloor)
        end
    end

    if ceiling and (not omArtFloor or ceiling - 28 >= omArtFloor) then
        desired = math.min(desired, ceiling - 28)
    end
    return math.max(canvasLevel + 20, math.floor(desired))
end

function H.computeInvScale(map, canvas, isWaybound)
    if isWaybound then
        return 1.0
    end
    local canvasScale = nil
    local uiParent = _G.UIParent
    if canvas and canvas.GetEffectiveScale and uiParent and uiParent.GetEffectiveScale then
        local cEff = H.safeNum(canvas:GetEffectiveScale())
        local uEff = H.safeNum(uiParent:GetEffectiveScale())
        if cEff and uEff and cEff > 0 and uEff > 0 then
            canvasScale = cEff / uEff
        end
    end
    if not canvasScale and map and type(map.GetCanvasScale) == "function" then
        local ok, cs = pcall(map.GetCanvasScale, map)
        if ok and H.safeNum(cs) and cs > 0 then
            canvasScale = cs
        end
    end
    if not canvasScale and canvas and canvas.GetScale then
        local cs = H.safeNum(canvas:GetScale())
        if cs and cs > 0 then
            canvasScale = cs
        end
    end
    canvasScale = H.clamp(canvasScale or 1.0, CONST.SCALE_MIN, CONST.SCALE_MAX)
    return 1.0 / canvasScale
end

function H.ensureOverlay()
    local map = _G.WorldMapFrame
    local canvas, isWaybound = H.getMapCanvas(map)
    if not (map and canvas) then return nil, nil, nil, false end

    if not State.overlay then
        local overlay = CreateFrame("Frame", nil, canvas)
        overlay:SetAllPoints(canvas)
        overlay:EnableMouse(false)
        if overlay.EnableMouseWheel then
            overlay:EnableMouseWheel(false)
        end
        overlay.ignoreInLayout = true
        State.overlay = overlay
        State.overlayCanvas = canvas
    elseif State.overlayCanvas ~= canvas then
        State.overlay:SetParent(canvas)
        State.overlay:ClearAllPoints()
        State.overlay:SetAllPoints(canvas)
        State.overlayCanvas = canvas
    end

    local lvl = H.computeOverlayFrameLevel(map, canvas, isWaybound)
    State.overlayLevel = lvl
    State.usingWaybound = isWaybound and true or false
    State.overlay:SetFrameLevel(lvl)
    return State.overlay, map, canvas, isWaybound
end

-- ---------------------------------------------------------------------------
-- Suggested Route Beacon Line (CreateLine beam + glowing dotted trail)
-- ---------------------------------------------------------------------------

function H.ensureRoutePrimitives(overlay)
    if not State.routePlayerRing then
        local ring = overlay:CreateTexture(nil, "ARTWORK", nil, 1)
        ring:SetTexture(CONST.TEX_CIRCLE)
        ring:SetBlendMode("ADD")
        ring:Hide()
        State.routePlayerRing = ring
    end

    if type(overlay.CreateLine) == "function" and not State.routeBeamOuter then
        local outer = overlay:CreateLine(nil, "ARTWORK", nil, 1)
        if outer.SetSnapToPixelGrid then
            outer:SetSnapToPixelGrid(false)
            outer:SetTexelSnappingBias(0)
        end
        outer:Hide()
        State.routeBeamOuter = outer

        local inner = overlay:CreateLine(nil, "ARTWORK", nil, 2)
        if inner.SetSnapToPixelGrid then
            inner:SetSnapToPixelGrid(false)
            inner:SetTexelSnappingBias(0)
        end
        inner:Hide()
        State.routeBeamInner = inner
    end

    if #State.routeDots == 0 then
        for i = 1, CONST.ROUTE_DOT_COUNT do
            local dot = overlay:CreateTexture(nil, "ARTWORK", nil, 3)
            dot:SetTexture(CONST.TEX_GLOW)
            dot:SetBlendMode("ADD")
            dot:Hide()
            State.routeDots[i] = dot
        end
    end
end

function H.hideRoute()
    State.routeVisible = false
    State.routeActiveDots = 0
    if State.routeBeamOuter then State.routeBeamOuter:Hide() end
    if State.routeBeamInner then State.routeBeamInner:Hide() end
    if State.routePlayerRing then State.routePlayerRing:Hide() end
    for i = 1, #State.routeDots do
        State.routeDots[i]:Hide()
    end
end

function H.animateRouteDots(nowPhase)
    if not State.routeVisible or State.routeActiveDots <= 0 then return end
    local rimR, rimG, rimB = H.rimRGB()
    local invScale = State.lastInvScale
    local baseSize = 7.5 * invScale
    local count = State.routeActiveDots
    for i = 1, count do
        local dot = State.routeDots[i]
        local frac = i / (count + 1)
        -- Traveling golden pulse flowing from player toward the target pin
        local wave = 0.5 + 0.5 * math.sin((nowPhase * 4.2) - (frac * 9.0))
        local alpha = 0.36 + 0.58 * wave
        local size = baseSize * (0.85 + 0.38 * wave)
        dot:SetSize(size, size)
        dot:SetVertexColor(
            H.clamp(rimR + 0.14 * wave, 0, 1),
            H.clamp(rimG + 0.22 * wave, 0, 1),
            H.clamp(rimB + 0.12 * wave, 0, 1),
            alpha
        )
    end
    if State.routePlayerRing and State.routePlayerRing:IsShown() then
        local pulse = 0.5 + 0.5 * math.sin(nowPhase * 3.6)
        local rSize = (15 + 4 * pulse) * invScale
        State.routePlayerRing:SetSize(rSize, rSize)
        State.routePlayerRing:SetVertexColor(1.0, 0.86, 0.42, 0.40 + 0.30 * pulse)
    end
end

function H.updateRouteLine()
    local overlay = State.overlay
    local map = _G.WorldMapFrame
    if not (overlay and map and map:IsShown() and State.hoveredIndex and State.viewedMapId) then
        H.hideRoute()
        return
    end

    local pin = H.getPinByOptionIndex(State.hoveredIndex)
    if not (pin and pin:IsShown()) then
        H.hideRoute()
        return
    end

    local pnx, pny = H.getPlayerOnViewedMap(State.viewedMapId)
    if not (pnx and pny) then
        H.hideRoute()
        return
    end

    local canvasW, canvasH = State.lastCanvasW, State.lastCanvasH
    if canvasW <= 1 or canvasH <= 1 then
        H.hideRoute()
        return
    end

    local sx, sy = pnx * canvasW, pny * canvasH
    local ex, ey = pin.mapX, pin.mapY
    local dx, dy = ex - sx, ey - sy
    local distPx = math.sqrt(dx * dx + dy * dy)
    local invScale = State.lastInvScale
    if distPx < (14 * invScale) then
        H.hideRoute()
        return
    end

    H.ensureRoutePrimitives(overlay)
    State.routeVisible = true
    State.routeStartX, State.routeStartY = sx, sy
    State.routeEndX, State.routeEndY = ex, ey

    local rimR, rimG, rimB = H.rimRGB()
    if State.routeBeamOuter and State.routeBeamInner then
        State.routeBeamOuter:SetStartPoint("TOPLEFT", overlay, sx, -sy)
        State.routeBeamOuter:SetEndPoint("TOPLEFT", overlay, ex, -ey)
        State.routeBeamOuter:SetThickness(3.8 * invScale)
        State.routeBeamOuter:SetColorTexture(1.0, 0.80, 0.30, 0.22)
        if State.routeBeamOuter.SetBlendMode then
            State.routeBeamOuter:SetBlendMode("ADD")
        end
        State.routeBeamOuter:Show()

        State.routeBeamInner:SetStartPoint("TOPLEFT", overlay, sx, -sy)
        State.routeBeamInner:SetEndPoint("TOPLEFT", overlay, ex, -ey)
        State.routeBeamInner:SetThickness(1.3 * invScale)
        State.routeBeamInner:SetColorTexture(
            H.clamp(rimR * 1.12, 0, 1),
            H.clamp(rimG * 1.18, 0, 1),
            H.clamp(rimB * 1.10, 0, 1),
            0.48
        )
        if State.routeBeamInner.SetBlendMode then
            State.routeBeamInner:SetBlendMode("BLEND")
        end
        State.routeBeamInner:Show()
    end

    if State.routePlayerRing then
        State.routePlayerRing:ClearAllPoints()
        State.routePlayerRing:SetPoint("CENTER", overlay, "TOPLEFT", sx, -sy)
        State.routePlayerRing:Show()
    end

    local spacing = 14 * invScale
    local usableDist = math.max(0, distPx - (18 * invScale))
    local count = H.clamp(math.floor(usableDist / math.max(6, spacing)), 2, CONST.ROUTE_DOT_COUNT)
    State.routeActiveDots = count

    for i = 1, CONST.ROUTE_DOT_COUNT do
        local dot = State.routeDots[i]
        if i <= count then
            local t = i / (count + 1)
            local px = sx + dx * t
            local py = sy + dy * t
            dot:ClearAllPoints()
            dot:SetPoint("CENTER", overlay, "TOPLEFT", px, -py)
            dot:Show()
        else
            dot:Hide()
        end
    end

    H.animateRouteDots(State.animTime)
end

-- ---------------------------------------------------------------------------
-- Forged-gold numbered pin widgets, hover sync & tooltip
-- ---------------------------------------------------------------------------

function H.getPinByOptionIndex(idx)
    if not idx then return nil end
    for i = 1, State.activeCount do
        local pin = State.activePins[i]
        if pin and pin.optionIndex == idx then
            return pin
        end
    end
    return nil
end

function H.applyPinTheme(pin)
    local rimR, rimG, rimB = H.rimRGB()
    local bR, bG, bB = H.bodyRGB()
    pin.numText:SetFont(H.headingFont(10))
    pin.nameText:SetFont(H.bodyFontPath(), 9, "OUTLINE")
    pin.nameText:SetTextColor(
        H.clamp(bR * 0.55 + rimR * 0.52, 0, 1),
        H.clamp(bG * 0.52 + rimG * 0.48, 0, 1),
        H.clamp(bB * 0.44 + rimB * 0.40, 0, 1),
        1
    )
    pin.stem:SetColorTexture(rimR, rimG, rimB, 0.88)
end

function H.positionPin(pin, force)
    if not (pin and State.overlay) then return end
    local hovered = (State.hoveredIndex ~= nil and State.hoveredIndex == pin.optionIndex)
    local mult = hovered and CONST.HOVER_SCALE_MULT or 1.0
    local finalScale = State.lastInvScale * mult
    if finalScale <= 0.05 then finalScale = 0.05 end
    local ox = pin.mapX / finalScale
    local oy = -pin.mapY / finalScale
    if not force
        and pin.appliedScale and math.abs(pin.appliedScale - finalScale) <= 0.0005
        and pin.appliedX and math.abs(pin.appliedX - ox) <= 0.05
        and pin.appliedY and math.abs(pin.appliedY - oy) <= 0.05 then
        return
    end
    pin.appliedScale = finalScale
    pin.appliedX = ox
    pin.appliedY = oy
    pin:SetScale(finalScale)
    pin:ClearAllPoints()
    -- Offset divided by pin's own scale places CENTER at exact (mapX, -mapY) in overlay space.
    pin:SetPoint("CENTER", State.overlay, "TOPLEFT", ox, oy)
end

function H.animatePinPulse(pin, phase)
    if not pin then return end
    local rimR, rimG, rimB = H.rimRGB()
    local hovered = (State.hoveredIndex ~= nil and State.hoveredIndex == pin.optionIndex)
    local pulse = 0.5 + 0.5 * math.sin((phase or State.animTime) * 2.8 + (pin.pulseOffset or 0))

    if hovered then
        pin.glow:SetSize(40 + 6 * pulse, 40 + 6 * pulse)
        pin.glow:SetVertexColor(1.0, 0.88, 0.42, 0.78 + 0.18 * pulse)
        pin.ring:SetSize(18 + 2 * pulse, 18 + 2 * pulse)
    else
        pin.glow:SetSize(26 + 6 * pulse, 26 + 6 * pulse)
        pin.glow:SetVertexColor(
            H.clamp(rimR * 1.05, 0, 1),
            H.clamp(rimG * 0.92, 0, 1),
            H.clamp(rimB * 0.62, 0, 1),
            0.30 + 0.22 * pulse
        )
    end
end

function H.updatePinVisualState(pin, phase, forcePos)
    if not pin then return end
    local rimR, rimG, rimB = H.rimRGB()
    local hovered = (State.hoveredIndex ~= nil and State.hoveredIndex == pin.optionIndex)
    local pinLevel = hovered and (State.overlayLevel + 14) or (State.overlayLevel + 2 + (pin.poolIndex or 1))

    pin:SetFrameLevel(pinLevel)
    pin.pill:SetFrameLevel(pinLevel + 1)
    if pin.pill.rim then pin.pill.rim:SetFrameLevel(pinLevel + 2) end
    pin.nameBadge:SetFrameLevel(pinLevel + 2)
    if pin.nameBadge.rim then pin.nameBadge.rim:SetFrameLevel(pinLevel + 3) end

    if hovered then
        pin.ring:SetVertexColor(1.0, 0.90, 0.48, 0.95)
        pin.diamond:SetSize(11, 11)
        pin.diamond:SetVertexColor(1.0, 0.96, 0.74, 1.0)
        pin.pillHover:Show()
        pin.numText:SetTextColor(1.0, 0.96, 0.74, 1.0)
        if pin.shortLabel and pin.shortLabel ~= "" then
            pin.nameBadge:Show()
        end
    else
        pin.ring:SetSize(15, 15)
        pin.ring:SetVertexColor(rimR, rimG, rimB, 0.58)
        pin.diamond:SetSize(10, 10)
        pin.diamond:SetVertexColor(1.0, 0.84, 0.36, 1.0)
        pin.pillHover:Hide()
        pin.numText:SetTextColor(1.0, 0.85, 0.38, 1.0)
        pin.nameBadge:Hide()
    end

    H.animatePinPulse(pin, phase)
    H.positionPin(pin, forcePos)
end

function H.showPinTooltip(pin)
    local tip = _G.GameTooltip
    if not (tip and pin) then return end

    local anchorSide = "ANCHOR_RIGHT"
    local cx = pin.GetCenter and H.safeNum((pin:GetCenter()))
    local uiW = _G.UIParent and H.safeNum(_G.UIParent:GetWidth())
    if cx and uiW and uiW > 0 then
        local pScale = (pin.GetEffectiveScale and H.safeNum(pin:GetEffectiveScale())) or 1
        local uScale = (_G.UIParent.GetEffectiveScale and H.safeNum(_G.UIParent:GetEffectiveScale())) or 1
        local screenX = cx * pScale / math.max(0.01, uScale)
        if screenX > uiW * 0.72 then
            anchorSide = "ANCHOR_LEFT"
        end
    end

    local offsetX = (anchorSide == "ANCHOR_RIGHT") and 8 or -8
    tip:SetOwner(pin, anchorSide, offsetX, 0)

    local idText = tostring(pin.displayId or pin.optionIndex or 1)
    local labelText = pin.label or ("Option " .. idText)
    tip:SetText("|cffd4af37[" .. idText .. "]|r |cffffd100" .. labelText .. "|r")

    if pin.detail and pin.detail ~= "" then
        tip:AddLine(pin.detail, 0.94, 0.92, 0.87, true)
    end

    local distYards = H.computeDistanceYards(pin.destMapId, pin.rawNx, pin.rawNy)
    local coordText
    if pin.zoneName and pin.zoneName ~= "" then
        coordText = string.format("%s  ·  %.1f, %.1f", pin.zoneName, pin.dispX or 0, pin.dispY or 0)
    else
        coordText = string.format("%.1f, %.1f", pin.dispX or 0, pin.dispY or 0)
    end
    if distYards then
        coordText = coordText .. string.format("  ·  ~%d yd away", distYards)
    end
    tip:AddLine(coordText, 0.46, 0.84, 1.0, true)

    local rimR, rimG, rimB = H.rimRGB()
    tip:AddLine("Left-click: Set 3D Waypoint", rimR, rimG, rimB, false)
    if not pin.isExactZone then
        tip:AddLine("Right-click: Zoom to Zone", rimR, rimG, rimB, false)
    end

    tip:Show()
end

function H.hidePinTooltip(pin)
    local tip = _G.GameTooltip
    if not tip then return end
    if pin then
        if tip.IsOwned and tip:IsOwned(pin) then
            tip:Hide()
        end
        return
    end
    for i = 1, #State.pins do
        local p = State.pins[i]
        if p and tip.IsOwned and tip:IsOwned(p) then
            tip:Hide()
            return
        end
    end
    for i = 1, #State.rpPins do
        local p = State.rpPins[i]
        if p and tip.IsOwned and tip:IsOwned(p) then
            tip:Hide()
            return
        end
    end
end

function H.notifyDrawerHover(idx, active)
    local drawer = ns.CompanionDrawer
    if drawer and type(drawer.SetExternalHover) == "function" then
        pcall(drawer.SetExternalHover, drawer, idx, active)
    end
end

function H.createPin(overlay, poolIndex)
    local pin = CreateFrame("Button", nil, overlay)
    pin:SetSize(28, 28)
    pin:EnableMouse(true)
    pin:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    -- Extend top hit rect so both the diamond and numbered pill above it share one seamless hover/click target.
    pin:SetHitRectInsets(-4, -4, -18, 0)
    pin.poolIndex = poolIndex
    pin.pulseOffset = poolIndex * 1.15

    -- Additive forged-gold pulse glow halo behind the anchor point
    local glow = pin:CreateTexture(nil, "BACKGROUND", nil, 0)
    glow:SetTexture(CONST.TEX_GLOW)
    glow:SetBlendMode("ADD")
    glow:SetPoint("CENTER", pin, "CENTER", 0, 0)
    glow:SetSize(28, 28)
    pin.glow = glow

    -- Crisp reticle ring framing the exact map coordinate
    local ring = pin:CreateTexture(nil, "BORDER", nil, 0)
    ring:SetTexture(CONST.TEX_CIRCLE)
    ring:SetPoint("CENTER", pin, "CENTER", 0, 0)
    ring:SetSize(15, 15)
    pin.ring = ring

    -- Subtle obsidian shadow under the precision diamond for contrast on light terrain
    local diamondShadow = pin:CreateTexture(nil, "ARTWORK", nil, 0)
    diamondShadow:SetTexture(CONST.TEX_DIAMOND)
    diamondShadow:SetPoint("CENTER", pin, "CENTER", 0, 0)
    diamondShadow:SetSize(13, 13)
    diamondShadow:SetVertexColor(0.0, 0.0, 0.0, 0.85)
    pin.diamondShadow = diamondShadow

    -- Precision anchor diamond directly at exact (nx * canvasW, -ny * canvasH)
    local diamond = pin:CreateTexture(nil, "ARTWORK", nil, 2)
    diamond:SetTexture(CONST.TEX_DIAMOND)
    diamond:SetPoint("CENTER", pin, "CENTER", 0, 0)
    diamond:SetSize(10, 10)
    pin.diamond = diamond

    -- Vertical forged-gold stem linking diamond to numbered pill
    local stem = pin:CreateTexture(nil, "ARTWORK", nil, 1)
    stem:SetSize(1.5, 6)
    stem:SetPoint("BOTTOM", pin, "CENTER", 0, 3)
    pin.stem = stem

    -- Forged-gold framed numbered pill [1] / [2] sitting right above the diamond
    local pill = CreateFrame("Frame", nil, pin)
    pill:EnableMouse(false)
    pill:SetSize(26, 18)
    pill:SetPoint("BOTTOM", pin, "CENTER", 0, 8)
    local pillFill = pill:CreateTexture(nil, "BACKGROUND", nil, 0)
    pillFill:SetColorTexture(CONST.OBSIDIAN_R, CONST.OBSIDIAN_G, CONST.OBSIDIAN_B, CONST.OBSIDIAN_A)
    local skin = ns.DarkSkin
    if skin and skin.SmallBox then
        local rim = skin:SmallBox(pill)
        pillFill:ClearAllPoints()
        pillFill:SetAllPoints(rim)
        pill.rim = rim
    else
        pillFill:SetAllPoints(pill)
    end
    local pillHover = pill:CreateTexture(nil, "ARTWORK", nil, 1)
    pillHover:SetColorTexture(1.0, 0.82, 0.42, 0.22)
    pillHover:SetAllPoints(pillFill)
    pillHover:Hide()
    pin.pill = pill
    pin.pillFill = pillFill
    pin.pillHover = pillHover

    local numText = pill:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    numText:SetShadowColor(0, 0, 0, 1)
    numText:SetShadowOffset(1, -1)
    numText:SetJustifyH("CENTER")
    numText:SetPoint("CENTER", pill, "CENTER", 0, 0)
    pin.numText = numText

    -- Compact label badge shown on hover / external card sync
    local nameBadge = CreateFrame("Frame", nil, pin)
    nameBadge:EnableMouse(false)
    nameBadge:SetSize(90, 17)
    nameBadge:SetPoint("BOTTOM", pill, "TOP", 0, 3)
    local nameFill = nameBadge:CreateTexture(nil, "BACKGROUND", nil, 0)
    nameFill:SetColorTexture(CONST.OBSIDIAN_R, CONST.OBSIDIAN_G, CONST.OBSIDIAN_B, CONST.OBSIDIAN_A)
    if skin and skin.SmallBox then
        local nRim = skin:SmallBox(nameBadge)
        nameFill:ClearAllPoints()
        nameFill:SetAllPoints(nRim)
        nameBadge.rim = nRim
    else
        nameFill:SetAllPoints(nameBadge)
    end
    local nameText = nameBadge:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    nameText:SetShadowColor(0, 0, 0, 1)
    nameText:SetShadowOffset(1, -1)
    nameText:SetJustifyH("CENTER")
    nameText:SetWordWrap(false)
    nameText:SetPoint("CENTER", nameBadge, "CENTER", 0, 0)
    nameBadge:Hide()
    pin.nameBadge = nameBadge
    pin.nameText = nameText

    pin:SetScript("OnEnter", function(self)
        local idx = self.optionIndex
        if not idx then return end
        local prevIdx = State.hoveredIndex
        local prevSource = State.hoverSource
        State.hoveredIndex = idx
        State.hoverSource = "pin"
        if prevIdx and prevIdx ~= idx and prevSource == "pin" then
            H.notifyDrawerHover(prevIdx, false)
        end
        H.refreshAllPinVisuals()
        H.updateRouteLine()
        H.notifyDrawerHover(idx, true)
        H.showPinTooltip(self)
    end)

    pin:SetScript("OnLeave", function(self)
        local idx = self.optionIndex
        H.hidePinTooltip(self)
        if idx and State.hoveredIndex == idx and State.hoverSource == "pin" then
            State.hoveredIndex = nil
            State.hoverSource = nil
            H.notifyDrawerHover(idx, false)
            H.hideRoute()
        end
        H.refreshAllPinVisuals()
    end)

    pin:SetScript("OnClick", function(self, button)
        local idx = self.optionIndex
        if not idx then return end
        if button == "RightButton" then
            if State.usingWaybound and H.wayboundActive() and self.wbPx and self.wbPy then
                local x = H.wayboundX()
                if x and type(x.GlideTo) == "function" then
                    local lmin, lmax = -8, 0
                    if type(x.ZoomLimits) == "function" then
                        local okZ, z0, z1 = pcall(x.ZoomLimits)
                        if okZ and H.safeNum(z0) and H.safeNum(z1) then lmin, lmax = z0, z1 end
                    end
                    local curLz = H.safeNum(x.V.lz) or lmin
                    local targetLz = math.max(curLz, lmin + (lmax - lmin) * 0.58)
                    H.hidePinTooltip(self)
                    pcall(x.GlideTo, self.wbPx, self.wbPy, targetLz)
                    return
                end
            end
            local map = _G.WorldMapFrame
            if self.destMapId and self.destMapId ~= State.viewedMapId
                and map and map:IsShown()
                and type(map.SetMapID) == "function"
                and not H.inCombat() then
                H.hidePinTooltip(self)
                pcall(map.SetMapID, map, self.destMapId)
            end
            return
        end
        H.hidePinTooltip(self)
        local drawer = ns.CompanionDrawer
        if drawer and type(drawer.InvokeOption) == "function" then
            pcall(drawer.InvokeOption, drawer, idx)
        end
    end)

    H.applyPinTheme(pin)
    pin:Hide()
    return pin
end

function H.refreshAllPinVisuals()
    for i = 1, State.activeCount do
        H.updatePinVisualState(State.activePins[i], State.animTime)
    end
end

-- ---------------------------------------------------------------------------
-- Compact jewel-toned Roleplay map-scan pins (read-only hover tooltips only)
-- ---------------------------------------------------------------------------

function H.getRpStatusStyle(status)
    local key = type(status) == "string" and string.upper(H.trim(status)) or ""
    return RP_STATUS_STYLE[key] or RP_STATUS_STYLE.IC
end

function H.positionRpPin(pin, force)
    if not (pin and State.overlay) then return end
    local hovered = (State.hoveredRpPin == pin)
    local mult = hovered and CONST.HOVER_SCALE_MULT or 1.0
    local finalScale = State.lastInvScale * mult
    if finalScale <= 0.05 then finalScale = 0.05 end
    local ox = pin.mapX / finalScale
    local oy = -pin.mapY / finalScale
    if not force
        and pin.appliedScale and math.abs(pin.appliedScale - finalScale) <= 0.0005
        and pin.appliedX and math.abs(pin.appliedX - ox) <= 0.05
        and pin.appliedY and math.abs(pin.appliedY - oy) <= 0.05 then
        return
    end
    pin.appliedScale = finalScale
    pin.appliedX = ox
    pin.appliedY = oy
    pin:SetScale(finalScale)
    pin:ClearAllPoints()
    pin:SetPoint("CENTER", State.overlay, "TOPLEFT", ox, oy)
end

function H.animateRpPinPulse(pin, phase)
    if not pin then return end
    local st = pin.statusStyle or RP_STATUS_STYLE.IC
    local hovered = (State.hoveredRpPin == pin)
    local pulse = 0.5 + 0.5 * math.sin((phase or State.animTime) * 2.4 + (pin.pulseOffset or 0))
    if hovered then
        pin.glow:SetSize(24 + 4 * pulse, 24 + 4 * pulse)
        pin.glow:SetVertexColor(st.r, st.g, st.b, 0.62 + 0.18 * pulse)
    elseif st.short == "OOC" then
        pin.glow:SetSize(16, 16)
        pin.glow:SetVertexColor(st.r, st.g, st.b, 0.24)
    else
        pin.glow:SetSize(17 + 3 * pulse, 17 + 3 * pulse)
        pin.glow:SetVertexColor(st.r, st.g, st.b, 0.24 + 0.16 * pulse)
    end
end

function H.updateRpPinVisualState(pin, phase, forcePos)
    if not pin then return end
    local st = pin.statusStyle or RP_STATUS_STYLE.IC
    local hovered = (State.hoveredRpPin == pin)
    local pinLevel = hovered and (State.overlayLevel + 12) or (State.overlayLevel + 1)
    pin:SetFrameLevel(pinLevel)

    if hovered then
        pin.ring:SetSize(16, 16)
        pin.ring:SetVertexColor(
            H.clamp(st.r + 0.15, 0, 1),
            H.clamp(st.g + 0.15, 0, 1),
            H.clamp(st.b + 0.15, 0, 1),
            0.96
        )
        pin.diamond:SetSize(9.5, 9.5)
        pin.diamond:SetVertexColor(
            H.clamp(st.r + 0.22, 0, 1),
            H.clamp(st.g + 0.22, 0, 1),
            H.clamp(st.b + 0.22, 0, 1),
            1.0
        )
    else
        pin.ring:SetSize(13, 13)
        pin.ring:SetVertexColor(st.r, st.g, st.b, 0.68)
        pin.diamond:SetSize(8, 8)
        pin.diamond:SetVertexColor(st.r, st.g, st.b, 1.0)
    end

    H.animateRpPinPulse(pin, phase)
    H.positionRpPin(pin, forcePos)
end

function H.showRpPinTooltip(pin)
    local tip = _G.GameTooltip
    if not (tip and pin) then return end

    local anchorSide = "ANCHOR_RIGHT"
    local cx = pin.GetCenter and H.safeNum((pin:GetCenter()))
    local uiW = _G.UIParent and H.safeNum(_G.UIParent:GetWidth())
    if cx and uiW and uiW > 0 then
        local pScale = (pin.GetEffectiveScale and H.safeNum(pin:GetEffectiveScale())) or 1
        local uScale = (_G.UIParent.GetEffectiveScale and H.safeNum(_G.UIParent:GetEffectiveScale())) or 1
        local screenX = cx * pScale / math.max(0.01, uScale)
        if screenX > uiW * 0.72 then
            anchorSide = "ANCHOR_LEFT"
        end
    end

    local offsetX = (anchorSide == "ANCHOR_RIGHT") and 8 or -8
    tip:SetOwner(pin, anchorSide, offsetX, 0)

    local st = pin.statusStyle or RP_STATUS_STYLE.IC
    local r255 = math.floor(st.r * 255 + 0.5)
    local g255 = math.floor(st.g * 255 + 0.5)
    local b255 = math.floor(st.b * 255 + 0.5)
    local displayName = (pin.rpName and pin.rpName ~= "") and pin.rpName or (pin.shortName or "Roleplayer")
    tip:SetText(string.format("%s  |cff%02x%02x%02x[%s]|r", displayName, r255, g255, b255, st.short), 1.0, 0.96, 0.88)

    if pin.title and pin.title ~= "" then
        tip:AddLine(pin.title, 0.88, 0.76, 0.48, true)
    end
    if pin.currently and pin.currently ~= "" then
        tip:AddLine("Currently: " .. pin.currently, 0.92, 0.90, 0.84, true)
    end

    local coordText
    if pin.zoneName and pin.zoneName ~= "" then
        coordText = string.format("%s  ·  %.1f, %.1f", pin.zoneName, pin.dispX or 0, pin.dispY or 0)
    else
        coordText = string.format("%.1f, %.1f", pin.dispX or 0, pin.dispY or 0)
    end
    tip:AddLine(coordText, 0.54, 0.82, 0.96, false)

    local addonText = (pin.addon and pin.addon ~= "") and pin.addon or "MSP"
    tip:AddDoubleLine(st.label, addonText, st.r, st.g, st.b, 0.62, 0.64, 0.68)

    tip:Show()
end

function H.createRpPin(overlay, poolIndex)
    local pin = CreateFrame("Frame", nil, overlay)
    pin:SetSize(18, 18)
    pin:EnableMouse(true)
    pin:SetHitRectInsets(-3, -3, -3, -3)
    pin.poolIndex = poolIndex
    pin.pulseOffset = poolIndex * 0.85

    local glow = pin:CreateTexture(nil, "BACKGROUND", nil, 0)
    glow:SetTexture(CONST.TEX_GLOW)
    glow:SetBlendMode("ADD")
    glow:SetPoint("CENTER", pin, "CENTER", 0, 0)
    glow:SetSize(18, 18)
    pin.glow = glow

    local ring = pin:CreateTexture(nil, "BORDER", nil, 0)
    ring:SetTexture(CONST.TEX_CIRCLE)
    ring:SetPoint("CENTER", pin, "CENTER", 0, 0)
    ring:SetSize(13, 13)
    pin.ring = ring

    local diamondShadow = pin:CreateTexture(nil, "ARTWORK", nil, 0)
    diamondShadow:SetTexture(CONST.TEX_DIAMOND)
    diamondShadow:SetPoint("CENTER", pin, "CENTER", 0, 0)
    diamondShadow:SetSize(11, 11)
    diamondShadow:SetVertexColor(0.0, 0.0, 0.0, 0.88)
    pin.diamondShadow = diamondShadow

    local diamond = pin:CreateTexture(nil, "ARTWORK", nil, 2)
    diamond:SetTexture(CONST.TEX_DIAMOND)
    diamond:SetPoint("CENTER", pin, "CENTER", 0, 0)
    diamond:SetSize(8, 8)
    pin.diamond = diamond

    pin:SetScript("OnEnter", function(self)
        local prev = State.hoveredRpPin
        State.hoveredRpPin = self
        if prev and prev ~= self then
            H.updateRpPinVisualState(prev, State.animTime, false)
        end
        H.updateRpPinVisualState(self, State.animTime, false)
        H.showRpPinTooltip(self)
    end)

    pin:SetScript("OnLeave", function(self)
        H.hidePinTooltip(self)
        if State.hoveredRpPin == self then
            State.hoveredRpPin = nil
        end
        H.updateRpPinVisualState(self, State.animTime, false)
    end)

    pin:Hide()
    return pin
end

-- ---------------------------------------------------------------------------
-- Per-frame pulse, live zoom compensation & route tracking (active pins only)
-- ---------------------------------------------------------------------------

function H.onOverlayUpdate(_, elapsed)
    local map = _G.WorldMapFrame
    local canvas = State.overlayCanvas
    if not (map and map:IsShown() and canvas and (State.activeCount > 0 or State.activeRpCount > 0)) then
        if State.overlay then State.overlay:SetScript("OnUpdate", nil) end
        return
    end

    local wbActive = H.wayboundActive()
    if wbActive ~= State.usingWaybound then
        H.scheduleRefresh()
        return
    end

    local dt = H.clamp(H.safeNum(elapsed) or 0, 0, 0.12)
    State.animTime = State.animTime + dt

    local w = H.safeNum(canvas:GetWidth()) or 0
    local h = H.safeNum(canvas:GetHeight()) or 0
    local invScale = H.computeInvScale(map, canvas, State.usingWaybound)

    if State.usingWaybound then
        local x = H.wayboundX()
        if not x or H.wayboundInCity() then
            for i = 1, State.activeCount do
                State.activePins[i]:Hide()
            end
            for i = 1, State.activeRpCount do
                State.activeRpPins[i]:Hide()
            end
            H.hideRoute()
            return
        end
        local v = x.V
        local cx, cy, s = H.safeNum(v.cx), H.safeNum(v.cy), H.safeNum(v.s)
        local viewChanged = (cx ~= State.lastWbCx)
            or (cy ~= State.lastWbCy)
            or (s ~= State.lastWbS)
            or (math.abs(w - State.lastCanvasW) > 0.5)
            or (math.abs(h - State.lastCanvasH) > 0.5)
            or (math.abs(invScale - State.lastInvScale) > 0.002)

        if viewChanged and cx and cy and s and s > 0 and w > 1 and h > 1 then
            State.lastWbCx = cx
            State.lastWbCy = cy
            State.lastWbS = s
            State.lastCanvasW = w
            State.lastCanvasH = h
            State.lastInvScale = invScale
            local pad = 36
            for i = 1, State.activeCount do
                local pin = State.activePins[i]
                if pin.wbPx and pin.wbPy then
                    local vx = (pin.wbPx - cx) * s + w * 0.5
                    local vy = (pin.wbPy - cy) * s + h * 0.5
                    pin.mapX = vx
                    pin.mapY = vy
                    pin.projX = vx / w
                    pin.projY = vy / h
                    local inside = (vx >= -pad and vx <= w + pad and vy >= -pad and vy <= h + pad)
                    if inside then
                        H.positionPin(pin, false)
                        if not pin:IsShown() then pin:Show() end
                    else
                        if pin:IsShown() then pin:Hide() end
                    end
                end
            end
            for i = 1, State.activeRpCount do
                local pin = State.activeRpPins[i]
                if pin.wbPx and pin.wbPy then
                    local vx = (pin.wbPx - cx) * s + w * 0.5
                    local vy = (pin.wbPy - cy) * s + h * 0.5
                    pin.mapX = vx
                    pin.mapY = vy
                    pin.projX = vx / w
                    pin.projY = vy / h
                    local inside = (vx >= -pad and vx <= w + pad and vy >= -pad and vy <= h + pad)
                    if inside then
                        H.positionRpPin(pin, false)
                        if not pin:IsShown() then pin:Show() end
                    else
                        if pin:IsShown() then pin:Hide() end
                    end
                end
            end
            if State.hoveredIndex then
                H.updateRouteLine()
            end
        end
    else
        local geomChanged = (math.abs(invScale - State.lastInvScale) > 0.002)
            or (math.abs(w - State.lastCanvasW) > 0.5)
            or (math.abs(h - State.lastCanvasH) > 0.5)

        if geomChanged and w > 1 and h > 1 then
            State.lastInvScale = invScale
            State.lastCanvasW = w
            State.lastCanvasH = h
            for i = 1, State.activeCount do
                local pin = State.activePins[i]
                pin.mapX = pin.projX * w
                pin.mapY = pin.projY * h
                H.positionPin(pin, false)
            end
            for i = 1, State.activeRpCount do
                local pin = State.activeRpPins[i]
                pin.mapX = pin.projX * w
                pin.mapY = pin.projY * h
                H.positionRpPin(pin, false)
            end
            if State.hoveredIndex then
                H.updateRouteLine()
            end
        end
    end

    for i = 1, State.activeCount do
        local pin = State.activePins[i]
        if pin:IsShown() then
            H.animatePinPulse(pin, State.animTime)
        end
    end
    for i = 1, State.activeRpCount do
        local pin = State.activeRpPins[i]
        if pin:IsShown() then
            H.animateRpPinPulse(pin, State.animTime)
        end
    end

    if State.hoveredIndex then
        State.routeAccum = State.routeAccum + dt
        if State.routeAccum >= CONST.ROUTE_UPDATE_INTERVAL then
            State.routeAccum = 0
            H.updateRouteLine()
        else
            H.animateRouteDots(State.animTime)
        end
    end
end

function H.setOverlayUpdatesEnabled(enabled)
    if not State.overlay then return end
    if enabled then
        State.overlay:SetScript("OnUpdate", H.onOverlayUpdate)
    else
        State.overlay:SetScript("OnUpdate", nil)
    end
end

-- ---------------------------------------------------------------------------
-- WorldMapFrame hooks & refresh scheduling (strictly read-only on map objects)
-- ---------------------------------------------------------------------------

function H.scheduleRefresh()
    if State.refreshQueued then return end
    State.refreshQueued = true
    if _G.C_Timer and _G.C_Timer.After then
        _G.C_Timer.After(0, function()
            State.refreshQueued = false
            Pins:Refresh()
        end)
    else
        State.refreshQueued = false
        Pins:Refresh()
    end
end

function H.onMapShow()
    State.sizeRetries = 0
    if ns.RoleplayProtocol and type(ns.RoleplayProtocol.GetMapScanPins) == "function" then
        local okRp, rpList = pcall(ns.RoleplayProtocol.GetMapScanPins, ns.RoleplayProtocol)
        if okRp and type(rpList) == "table" and (#rpList > 0 or State.rpEntries == nil) then
            State.rpEntries = rpList
        end
    end
    Pins:Refresh()
    H.scheduleRefresh()
end

function H.onMapHide()
    State.sizeRetries = 0
    H.hidePinTooltip(nil)
    if State.hoverSource == "pin" and State.hoveredIndex then
        local prevIdx = State.hoveredIndex
        State.hoveredIndex = nil
        State.hoverSource = nil
        H.notifyDrawerHover(prevIdx, false)
    end
    State.hoveredRpPin = nil
    H.hideRoute()
    for i = 1, #State.pins do
        State.pins[i]:Hide()
        State.activePins[i] = nil
    end
    State.activeCount = 0
    for i = 1, #State.rpPins do
        State.rpPins[i]:Hide()
        State.activeRpPins[i] = nil
    end
    State.activeRpCount = 0
    H.setOverlayUpdatesEnabled(false)
end

function H.ensureMapHooks()
    local map = _G.WorldMapFrame
    if not map then return end

    if not State.hookedMap then
        State.hookedMap = true
        if map.HookScript then
            map:HookScript("OnShow", H.onMapShow)
            map:HookScript("OnHide", H.onMapHide)
        end
        if type(map.OnMapChanged) == "function" then
            hooksecurefunc(map, "OnMapChanged", H.scheduleRefresh)
        end
        if type(map.SetMapID) == "function" then
            hooksecurefunc(map, "SetMapID", H.scheduleRefresh)
        end
        if type(map.OnCanvasScaleChanged) == "function" then
            hooksecurefunc(map, "OnCanvasScaleChanged", H.scheduleRefresh)
        end
    end

    local sc = map.ScrollContainer
    if sc and not State.hookedScroll then
        State.hookedScroll = true
        if sc.HookScript then
            sc:HookScript("OnSizeChanged", H.scheduleRefresh)
        end
        if type(sc.SetZoomTarget) == "function" then
            hooksecurefunc(sc, "SetZoomTarget", H.scheduleRefresh)
        end
        if type(sc.InstantPanAndZoom) == "function" then
            hooksecurefunc(sc, "InstantPanAndZoom", H.scheduleRefresh)
        end
        if type(sc.OnCanvasScaleChanged) == "function" then
            hooksecurefunc(sc, "OnCanvasScaleChanged", H.scheduleRefresh)
        end
    end

    local canvas = H.getMapCanvas(map)
    if canvas and State.hookedCanvas ~= canvas and canvas.HookScript then
        State.hookedCanvas = canvas
        canvas:HookScript("OnSizeChanged", H.scheduleRefresh)
    end

    if not State.hookedOpenMap then
        local om = H.openMapAPI()
        if om and type(om.RegisterCallback) == "function" then
            State.hookedOpenMap = true
            local onOpenMapChange = function() H.scheduleRefresh() end
            pcall(om.RegisterCallback, State.openMapCbOwner, "OpenMap_ViewChanged", onOpenMapChange)
            pcall(om.RegisterCallback, State.openMapCbOwner, "OpenMap_StitchedChanged", onOpenMapChange)
            pcall(om.RegisterCallback, State.openMapCbOwner, "OpenMap_Showing", onOpenMapChange)
        end
    end

    if not State.hookedWaybound then
        local wb = H.wayboundX()
        if wb and wb.frame and wb.frame.HookScript then
            State.hookedWaybound = true
            wb.frame:HookScript("OnShow", H.scheduleRefresh)
            wb.frame:HookScript("OnHide", H.scheduleRefresh)
            if wb.vp and wb.vp.HookScript then
                wb.vp:HookScript("OnSizeChanged", H.scheduleRefresh)
            end
        end
    end
end

-- ---------------------------------------------------------------------------
-- CompanionDrawer listeners & public API
-- ---------------------------------------------------------------------------

function H.getActiveOptionsSafe()
    local drawer = ns.CompanionDrawer
    if not drawer then return {} end
    if type(drawer.IsShown) == "function" then
        local okShown, shown = pcall(drawer.IsShown, drawer)
        if okShown and not shown then
            return {}
        end
    end
    if type(drawer.GetActiveOptions) ~= "function" then
        return {}
    end
    local ok, opts = pcall(drawer.GetActiveOptions, drawer)
    if ok and type(opts) == "table" then
        return opts
    end
    return {}
end

function H.onDrawerOptionsChanged()
    Pins:Refresh()
end

function H.onDrawerHoverChanged(idx, active)
    local numIdx = H.safeNum(idx)
    if active and numIdx then
        State.hoveredIndex = numIdx
        State.hoverSource = "external"
    elseif State.hoverSource == "external" and (not numIdx or State.hoveredIndex == numIdx) then
        State.hoveredIndex = nil
        State.hoverSource = nil
    end
    local map = _G.WorldMapFrame
    if map and map:IsShown() and State.activeCount > 0 then
        H.refreshAllPinVisuals()
        if State.hoveredIndex then
            H.updateRouteLine()
        else
            H.hideRoute()
        end
    end
end

function H.registerDrawerListeners()
    if State.drawerRegistered then return true end
    local drawer = ns.CompanionDrawer
    if not drawer then return false end
    local registered = false
    if type(drawer.RegisterOptionsListener) == "function" then
        pcall(drawer.RegisterOptionsListener, drawer, H.onDrawerOptionsChanged)
        registered = true
    end
    if type(drawer.RegisterHoverListener) == "function" then
        pcall(drawer.RegisterHoverListener, drawer, H.onDrawerHoverChanged)
        registered = true
    end
    if registered then
        State.drawerRegistered = true
    end
    return registered
end

function H.subscribeTheme()
    if State.themeSubscribed then return end
    if ns.DarkSkin and type(ns.DarkSkin.OnTheme) == "function" then
        State.themeSubscribed = true
        ns.DarkSkin:OnTheme(function()
            for i = 1, #State.pins do
                H.applyPinTheme(State.pins[i])
            end
            if State.activeCount > 0 then
                H.refreshAllPinVisuals()
                if State.routeVisible then
                    H.updateRouteLine()
                end
            end
        end)
    end
end

function Pins:SetRoleplayPins(entries)
    if type(entries) == "table" then
        State.rpEntries = entries
    else
        State.rpEntries = {}
    end
    if _G.WorldMapFrame and _G.WorldMapFrame:IsShown() then
        H.scheduleRefresh()
    end
end

function Pins:Refresh()
    H.registerDrawerListeners()
    H.subscribeTheme()
    H.ensureMapHooks()

    local map = _G.WorldMapFrame
    if not (map and map:IsShown()) then
        H.onMapHide()
        return
    end

    local options = H.getActiveOptionsSafe()
    if State.rpEntries == nil and ns.RoleplayProtocol and type(ns.RoleplayProtocol.GetMapScanPins) == "function" then
        local okRp, rpList = pcall(ns.RoleplayProtocol.GetMapScanPins, ns.RoleplayProtocol)
        if okRp and type(rpList) == "table" then
            State.rpEntries = rpList
        end
    end
    local rpEntries = type(State.rpEntries) == "table" and State.rpEntries or {}

    if #options == 0 and #rpEntries == 0 then
        H.hidePinTooltip(nil)
        if State.hoverSource == "pin" and State.hoveredIndex then
            local prevIdx = State.hoveredIndex
            State.hoveredIndex = nil
            State.hoverSource = nil
            H.notifyDrawerHover(prevIdx, false)
        end
        State.hoveredRpPin = nil
        H.hideRoute()
        for i = 1, #State.pins do
            State.pins[i]:Hide()
            State.activePins[i] = nil
        end
        State.activeCount = 0
        for i = 1, #State.rpPins do
            State.rpPins[i]:Hide()
            State.activeRpPins[i] = nil
        end
        State.activeRpCount = 0
        H.setOverlayUpdatesEnabled(false)
        return
    end

    local overlay, _, canvas, isWaybound = H.ensureOverlay()
    if not (overlay and canvas) then
        return
    end

    local okMapId, viewedMapId = pcall(map.GetMapID, map)
    viewedMapId = okMapId and H.safeNum(viewedMapId)
    if not viewedMapId and not isWaybound then
        State.hoveredRpPin = nil
        H.hideRoute()
        for i = 1, #State.pins do
            State.pins[i]:Hide()
            State.activePins[i] = nil
        end
        State.activeCount = 0
        for i = 1, #State.rpPins do
            State.rpPins[i]:Hide()
            State.activeRpPins[i] = nil
        end
        State.activeRpCount = 0
        H.setOverlayUpdatesEnabled(false)
        return
    end

    local canvasW = H.safeNum(canvas:GetWidth()) or 0
    local canvasH = H.safeNum(canvas:GetHeight()) or 0
    if canvasW <= 1 or canvasH <= 1 then
        if State.sizeRetries < CONST.MAX_SIZE_RETRIES then
            State.sizeRetries = State.sizeRetries + 1
            H.scheduleRefresh()
        end
        return
    end
    State.sizeRetries = 0
    State.viewedMapId = viewedMapId or 947
    State.lastCanvasW = canvasW
    State.lastCanvasH = canvasH
    State.lastInvScale = H.computeInvScale(map, canvas, isWaybound)
    if isWaybound then
        local wb = H.wayboundX()
        State.lastWbCx = wb and H.safeNum(wb.V.cx) or nil
        State.lastWbCy = wb and H.safeNum(wb.V.cy) or nil
        State.lastWbS = wb and H.safeNum(wb.V.s) or nil
    else
        State.lastWbCx, State.lastWbCy, State.lastWbS = nil, nil, nil
    end

    local used = 0
    local hoveredStillPresent = false
    local wbCity = isWaybound and H.wayboundInCity() or false

    for i = 1, #options do
        if used >= CONST.MAX_PINS then break end
        local opt = options[i]
        local wp = type(opt) == "table" and opt.waypoint
        if type(wp) == "table" then
            local nx, ny, dispX, dispY = H.normalizeCoords(wp.x, wp.y)
            if nx and ny then
                local destMapId = H.resolveDestMapId(wp)
                if destMapId then
                    local projX, projY, isExactZone, wbPx, wbPy, visibleOnCanvas
                    if isWaybound then
                        wbPx, wbPy = H.wayboundMapToPx(destMapId, nx, ny)
                        if wbPx and wbPy then
                            local vx, vy = H.wayboundPxToViewport(wbPx, wbPy, canvasW, canvasH)
                            if vx and vy then
                                projX, projY = vx / canvasW, vy / canvasH
                                isExactZone = (destMapId == viewedMapId)
                                visibleOnCanvas = (not wbCity) and (vx >= -36 and vx <= canvasW + 36 and vy >= -36 and vy <= canvasH + 36)
                            end
                        end
                    else
                        projX, projY, isExactZone = H.projectToViewedMap(destMapId, nx, ny, viewedMapId)
                        visibleOnCanvas = true
                    end
                    if projX and projY then
                        used = used + 1
                        local pin = State.pins[used]
                        if not pin then
                            pin = H.createPin(overlay, used)
                            State.pins[used] = pin
                        elseif pin:GetParent() ~= overlay then
                            pin:SetParent(overlay)
                            pin.appliedScale = nil
                        end

                        local optIdx = H.safeNum(opt.index) or i
                        local displayId = opt.id ~= nil and opt.id or optIdx
                        local label = H.trim(H.safeStr(opt.label) or "")
                        if label == "" then
                            label = H.trim(H.safeStr(wp.label) or "")
                        end
                        if label == "" then
                            label = "Option " .. tostring(displayId)
                        end
                        local zoneName = H.trim(H.safeStr(wp.zone) or "")
                        if zoneName == "" then
                            local info = H.getMapInfoSafe(destMapId)
                            zoneName = (info and H.safeStr(info.name)) or ""
                        end

                        pin.optionIndex = optIdx
                        pin.displayId = displayId
                        pin.label = label
                        pin.shortLabel = H.truncate(label, 26)
                        pin.detail = H.cleanDetailText(H.safeStr(opt.detail) or "")
                        pin.zoneName = zoneName
                        pin.destMapId = destMapId
                        pin.rawNx = nx
                        pin.rawNy = ny
                        pin.dispX = dispX
                        pin.dispY = dispY
                        pin.wbPx = wbPx
                        pin.wbPy = wbPy
                        pin.projX = projX
                        pin.projY = projY
                        pin.mapX = projX * canvasW
                        pin.mapY = projY * canvasH
                        pin.isExactZone = isExactZone

                        local badgeStr = "[" .. tostring(displayId) .. "]"
                        pin.numText:SetText(badgeStr)
                        local numW = H.safeNum(pin.numText:GetStringWidth()) or 14
                        pin.pill:SetSize(math.max(24, math.ceil(numW) + 10), 18)

                        pin.nameText:SetWidth(0)
                        pin.nameText:SetText(pin.shortLabel)
                        local nameW = H.safeNum(pin.nameText:GetStringWidth()) or 60
                        local badgeW = H.clamp(math.ceil(nameW) + 12, 48, 176)
                        pin.nameBadge:SetSize(badgeW, 17)
                        pin.nameText:SetWidth(badgeW - 10)

                        if State.hoveredIndex == optIdx then
                            hoveredStillPresent = true
                        end

                        State.activePins[used] = pin
                        H.updatePinVisualState(pin, State.animTime, true)
                        if visibleOnCanvas then
                            pin:Show()
                        else
                            pin:Hide()
                        end
                    end
                end
            end
        end
    end

    for i = used + 1, #State.pins do
        State.pins[i]:Hide()
        State.activePins[i] = nil
    end
    State.activeCount = used

    local usedRp = 0
    local hoveredRpStillPresent = false
    for i = 1, #rpEntries do
        if usedRp >= CONST.MAX_RP_PINS then break end
        local entry = rpEntries[i]
        if type(entry) == "table" then
            local nx, ny, dispX, dispY = H.normalizeCoords(entry.x, entry.y)
            local destMapId = H.safeNum(tonumber(entry.mapID or entry.mapId))
            if nx and ny and destMapId and destMapId > 0 then
                local projX, projY, wbPx, wbPy, visibleOnCanvas
                if isWaybound then
                    wbPx, wbPy = H.wayboundMapToPx(destMapId, nx, ny)
                    if wbPx and wbPy then
                        local vx, vy = H.wayboundPxToViewport(wbPx, wbPy, canvasW, canvasH)
                        if vx and vy then
                            projX, projY = vx / canvasW, vy / canvasH
                            visibleOnCanvas = (not wbCity) and (vx >= -36 and vx <= canvasW + 36 and vy >= -36 and vy <= canvasH + 36)
                        end
                    end
                else
                    projX, projY = H.projectToViewedMap(destMapId, nx, ny, viewedMapId)
                    visibleOnCanvas = true
                end
                if projX and projY then
                    usedRp = usedRp + 1
                    local pin = State.rpPins[usedRp]
                    if not pin then
                        pin = H.createRpPin(overlay, usedRp)
                        State.rpPins[usedRp] = pin
                    elseif pin:GetParent() ~= overlay then
                        pin:SetParent(overlay)
                        pin.appliedScale = nil
                    end

                    local info = H.getMapInfoSafe(destMapId)
                    pin.fullName = H.safeStr(entry.fullName) or ""
                    pin.shortName = H.safeStr(entry.shortName) or ""
                    pin.rpName = H.trim(H.safeStr(entry.rpName) or "")
                    if pin.rpName == "" then pin.rpName = pin.shortName end
                    pin.title = H.trim(H.safeStr(entry.title) or "")
                    pin.currently = H.trim(H.safeStr(entry.currently) or "")
                    pin.addon = H.trim(H.safeStr(entry.addon) or "")
                    pin.status = H.safeStr(entry.status) or "IC"
                    pin.statusStyle = H.getRpStatusStyle(pin.status)
                    pin.zoneName = (info and H.safeStr(info.name)) or ""
                    pin.destMapId = destMapId
                    pin.rawNx = nx
                    pin.rawNy = ny
                    pin.dispX = dispX
                    pin.dispY = dispY
                    pin.wbPx = wbPx
                    pin.wbPy = wbPy
                    pin.projX = projX
                    pin.projY = projY
                    pin.mapX = projX * canvasW
                    pin.mapY = projY * canvasH

                    if State.hoveredRpPin == pin and visibleOnCanvas then
                        hoveredRpStillPresent = true
                    end

                    State.activeRpPins[usedRp] = pin
                    H.updateRpPinVisualState(pin, State.animTime, true)
                    if visibleOnCanvas then
                        pin:Show()
                    else
                        pin:Hide()
                    end
                end
            end
        end
    end

    for i = usedRp + 1, #State.rpPins do
        State.rpPins[i]:Hide()
        State.activeRpPins[i] = nil
    end
    State.activeRpCount = usedRp

    if State.hoveredRpPin and not hoveredRpStillPresent then
        H.hidePinTooltip(State.hoveredRpPin)
        State.hoveredRpPin = nil
    end

    if State.hoveredIndex and not hoveredStillPresent then
        if State.hoverSource == "pin" then
            local prevIdx = State.hoveredIndex
            State.hoveredIndex = nil
            State.hoverSource = nil
            H.hidePinTooltip(nil)
            H.notifyDrawerHover(prevIdx, false)
        end
        H.hideRoute()
    elseif State.hoveredIndex and hoveredStillPresent then
        H.updateRouteLine()
    else
        H.hideRoute()
    end

    H.setOverlayUpdatesEnabled(used > 0 or usedRp > 0)
end

function Pins:PreviewOptionOnMap(idx)
    local targetIdx = H.safeNum(idx)
    if not targetIdx then return false end

    local map = _G.WorldMapFrame
    if not (map and map:IsShown() and type(map.SetMapID) == "function") then
        return false
    end
    if H.inCombat() then
        return false
    end

    local options = H.getActiveOptionsSafe()
    local targetOpt = nil
    for i = 1, #options do
        local opt = options[i]
        if type(opt) == "table" and ((H.safeNum(opt.index) or i) == targetIdx) then
            targetOpt = opt
            break
        end
    end
    if not (targetOpt and type(targetOpt.waypoint) == "table") then
        return false
    end

    local destMapId = H.resolveDestMapId(targetOpt.waypoint)
    if not destMapId then
        return false
    end

    -- When Waybound Map is active, smoothly glide its 3D camera to the option.
    if H.wayboundActive() then
        local wb = H.wayboundX()
        local nx, ny = H.normalizeCoords(targetOpt.waypoint.x, targetOpt.waypoint.y)
        if wb and nx and ny and type(wb.GlideTo) == "function" then
            local px, py = H.wayboundMapToPx(destMapId, nx, ny)
            if px and py then
                local lmin, lmax = -8, 0
                if type(wb.ZoomLimits) == "function" then
                    local okZ, z0, z1 = pcall(wb.ZoomLimits)
                    if okZ and H.safeNum(z0) and H.safeNum(z1) then lmin, lmax = z0, z1 end
                end
                local curLz = H.safeNum(wb.V.lz) or lmin
                local targetLz = math.max(curLz, lmin + (lmax - lmin) * 0.58)
                local okG = pcall(wb.GlideTo, px, py, targetLz)
                if okG then
                    H.scheduleRefresh()
                    return true
                end
            end
        end
    end

    -- When OpenMap is showing its stitched map, smoothly glide the camera to
    -- the option's world position instead of snapping Blizzard's zone map.
    local om = H.openMapAPI()
    if om and H.openMapStitched()
        and type(om.WorldFromMap) == "function"
        and type(om.ShowWorld) == "function" then
        local nx, ny = H.normalizeCoords(targetOpt.waypoint.x, targetOpt.waypoint.y)
        if nx and ny then
            local okW, u, v = pcall(om.WorldFromMap, destMapId, nx, ny)
            u, v = okW and H.safeNum(u) or nil, okW and H.safeNum(v) or nil
            if u and v then
                local okShow = pcall(om.ShowWorld, u, v)
                if okShow then
                    H.scheduleRefresh()
                    return true
                end
            end
        end
    end

    local okCur, curMapId = pcall(map.GetMapID, map)
    if not (okCur and curMapId == destMapId) then
        local okSet = pcall(map.SetMapID, map, destMapId)
        if not okSet then return false end
    end

    Pins:Refresh()
    return true
end

-- ---------------------------------------------------------------------------
-- Initialization & passive WoW event subscriptions
-- ---------------------------------------------------------------------------

local events = CreateFrame("Frame")
events:RegisterEvent("PLAYER_LOGIN")
events:RegisterEvent("PLAYER_ENTERING_WORLD")
events:RegisterEvent("ADDON_LOADED")
pcall(events.RegisterEvent, events, "ZONE_CHANGED_NEW_AREA")
pcall(events.RegisterEvent, events, "USER_WAYPOINT_UPDATED")

events:SetScript("OnEvent", function(_, event, arg1)
    if event == "ADDON_LOADED" then
        if arg1 == "OpenMap" or arg1 == "Waybound_Map" then
            H.ensureMapHooks()
            if _G.WorldMapFrame and _G.WorldMapFrame:IsShown() then
                H.scheduleRefresh()
            end
        end
        return
    end
    if event == "PLAYER_LOGIN" or event == "PLAYER_ENTERING_WORLD" then
        H.registerDrawerListeners()
        H.subscribeTheme()
        H.ensureMapHooks()
        if _G.WorldMapFrame and _G.WorldMapFrame:IsShown() then
            H.scheduleRefresh()
        end
        return
    end
    if _G.WorldMapFrame and _G.WorldMapFrame:IsShown() and (State.activeCount > 0 or State.activeRpCount > 0) then
        H.scheduleRefresh()
    end
end)

-- Attempt immediate registration when CompanionDrawer loads before this module.
H.registerDrawerListeners()
H.subscribeTheme()
H.ensureMapHooks()
