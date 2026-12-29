-- SPDX-License-Identifier: MIT
-- Original native bag-bar fullness deformation, above-rim overflow prop,
-- and theme-matched seam strain glow for Squanch-On.
local addonName, ns = ...

local function isConflictLoaded()
    if C_AddOns and C_AddOns.IsAddOnLoaded then
        local ok, loaded = pcall(C_AddOns.IsAddOnLoaded, "BurstingAtTheSeams")
        if ok and loaded then return true end
    elseif IsAddOnLoaded then
        local ok, loaded = pcall(IsAddOnLoaded, "BurstingAtTheSeams")
        if ok and loaded then return true end
    end
    return false
end

if isConflictLoaded() then return end

local Seams = {
    entries = {},
    byBag = {},
    byButton = {},
    summary = nil,
    initialized = false,
    geometryPending = false,
    hooksInstalled = false,
    demo = nil,
    propAtlasCache = {},
}
ns.BagSeams = Seams

if type(_G.SquanchOn) == "table" then
    _G.SquanchOn.PlayBagSeamsDemo = function() return Seams:PlayDemo() end
    _G.SquanchOn.StopBagSeamsDemo = function() return Seams:StopDemo() end
end

-- Constants ------------------------------------------------------------------
local GRID = 6
local UV_MIN, UV_MAX = 0.07, 0.93
local UV_SPAN = UV_MAX - UV_MIN
local STEP = 1 / 45
local MAX_DT = 0.05
local EPS = 0.001
local LIP_ROW_MIN, LIP_ROW_MAX = 3, 4
local LIP_COL_MIN, LIP_COL_MAX = 2, 5
local GLOW_EDGE_TEX = "Interface\\AddOns\\" .. addonName .. "\\media\\textures\\glow-edge.tga"

-- Half-texel-inset UVs into glow-edge.tga (128x16 RGBA, 8 x 16px tiles):
-- Tile 0 (u=0..1/8): dim left -> bright right; Tile 1 (u=1/8..2/8): bright left -> dim right.
local GLOW_T0_A, GLOW_T0_B = 0.5 / 128, 15.5 / 128
local GLOW_T1_A, GLOW_T1_B = 16.5 / 128, 31.5 / 128

local DEFAULTS = {
    seamsEnable = true,
    seamsSwell = true,
    seamsIntensity = 1.0,
    seamsProp = "auto",
    seamsWarnPct = 85,
    seamsGlow = true,
}

local PROP_CANDIDATES = {
    sword = {
        atlases = { "crosshair_attack_128", "Cursor_Attack_64" },
        fallback = [[Interface\Icons\INV_Sword_04]],
    },
    loot = {
        atlases = { "crosshair_lootall_128", "crosshair_buy_128", "crosshair_attack_128" },
        fallback = [[Interface\Icons\INV_Misc_Bag_08]],
    },
    pick = {
        atlases = { "crosshair_mining_128", "crosshair_attack_128" },
        fallback = [[Interface\Icons\INV_Pick_02]],
    },
}

-- Safe value & setting helpers -----------------------------------------------
local function isSecret(v)
    return _G.issecretvalue and _G.issecretvalue(v) or false
end

local function safeNum(v, fallback)
    if type(v) ~= "number" or isSecret(v) or v ~= v then return fallback end
    return v
end

local function safeStr(v)
    if type(v) ~= "string" or isSecret(v) then return nil end
    return v
end

local function safeBool(v)
    if isSecret(v) then return false end
    return v and true or false
end

local function clamp(x, lo, hi)
    if x < lo then return lo end
    if x > hi then return hi end
    return x
end

local function lerp(a, b, t)
    return a + (b - a) * t
end

local function setting(key)
    if ns.Bags and ns.Bags.Setting then
        local v = ns.Bags:Setting(key)
        if v ~= nil then return v end
    end
    return DEFAULTS[key]
end

local function unsnap(tex)
    if tex and tex.SetSnapToPixelGrid then
        tex:SetSnapToPixelGrid(false)
        tex:SetTexelSnappingBias(0)
    end
end

local function mouseTransparent(frame)
    frame:EnableMouse(false)
    if frame.SetMouseClickEnabled then frame:SetMouseClickEnabled(false) end
    if frame.SetMouseMotionEnabled then frame:SetMouseMotionEnabled(false) end
end

local function getButtonIcon(button)
    if not button then return nil end
    local icon = button.icon or button.Icon
    if not icon and button.GetName then
        local name = button:GetName()
        if name then icon = _G[name .. "Icon"] or _G[name .. "IconTexture"] end
    end
    return icon
end

local function getSlotFill(button)
    local skin = ns.DarkSkin
    local byFrame = skin and skin.byFrame and skin.byFrame[button]
    local border = byFrame and byFrame.icon
    return border and border.slotFill or nil
end

-- Container API wrappers -----------------------------------------------------
local function getNumSlots(bag)
    local fn = (C_Container and C_Container.GetContainerNumSlots) or _G.GetContainerNumSlots
    if not fn then return 0 end
    local ok, slots = pcall(fn, bag)
    return ok and safeNum(slots, 0) or 0
end

local function getNumFreeSlots(bag)
    local fn = (C_Container and C_Container.GetContainerNumFreeSlots) or _G.GetContainerNumFreeSlots
    if not fn then return 0, 0 end
    local ok, free, family = pcall(fn, bag)
    if not ok then return 0, 0 end
    return safeNum(free, 0), safeNum(family, 0)
end

local function getItemInfo(bag, slot)
    if C_Container and C_Container.GetContainerItemInfo then
        local ok, info = pcall(C_Container.GetContainerItemInfo, bag, slot)
        if ok and type(info) == "table" and not isSecret(info) then return info end
        return nil
    end
    if _G.GetContainerItemInfo then
        local ok, icon, count, locked, quality, _, _, link, _, noValue, itemID = pcall(_G.GetContainerItemInfo, bag, slot)
        if ok and icon and not isSecret(icon) then
            return {
                iconFileID = icon,
                stackCount = count,
                isLocked = locked,
                quality = quality,
                hyperlink = link,
                hasNoValue = noValue,
                itemID = itemID,
            }
        end
    end
    return nil
end

local function getItemNameAndPrice(itemRef)
    local fn = (C_Item and C_Item.GetItemInfo) or _G.GetItemInfo
    if not fn or not itemRef then return nil, nil end
    local ok, name, _, _, _, _, _, _, _, _, _, sellPrice = pcall(fn, itemRef)
    if not ok then return nil, nil end
    return safeStr(name), safeNum(sellPrice, nil)
end

-- Cached inventory summary ---------------------------------------------------
local function computeSummary()
    local constants = Constants and Constants.InventoryConstants
    local held = (constants and safeNum(constants.NumBagSlots)) or safeNum(_G.NUM_BAG_SLOTS, 4)
    local reagent = (constants and safeNum(constants.NumReagentBagSlots)) or (_G.CharacterReagentBag0Slot and 1 or 0)
    local maxBag = held + reagent

    local normalFree, normalTotal = 0, 0
    local specFree, specTotal = 0, 0
    local junkCount, junkValue = 0, 0
    local cheapestJunk = nil
    local perBag = {}

    for bag = 0, maxBag do
        local slots = getNumSlots(bag)
        local free, family = 0, 0
        if slots > 0 then
            free, family = getNumFreeSlots(bag)
            free = clamp(free, 0, slots)
        end
        local isSpecialty = (bag > held) or (bag > 0 and family ~= 0)
        local used = math.max(0, slots - free)
        local pct = slots > 0 and (used / slots) or 0
        perBag[bag] = {
            slots = slots,
            free = free,
            used = used,
            pct = pct,
            family = family,
            isSpecialty = isSpecialty,
            equipped = (bag == 0) or (slots > 0),
        }

        if slots > 0 then
            if isSpecialty then
                specFree = specFree + free
                specTotal = specTotal + slots
            else
                normalFree = normalFree + free
                normalTotal = normalTotal + slots
                for slot = 1, slots do
                    local info = getItemInfo(bag, slot)
                    if info then
                        local quality = safeNum(info.quality)
                        local noValue = safeBool(info.hasNoValue)
                        if quality == 0 and not noValue then
                            local itemID = safeNum(info.itemID)
                            local link = safeStr(info.hyperlink)
                            local stack = math.max(1, safeNum(info.stackCount, 1))
                            local name, sellPrice = getItemNameAndPrice(itemID or link)
                            if not name then
                                name = safeStr(info.itemName) or (link and link:match("%[(.-)%]")) or "Poor Item"
                            end
                            local unitPrice = sellPrice or 0
                            local totalPrice = unitPrice * stack
                            junkCount = junkCount + 1
                            junkValue = junkValue + totalPrice
                            if totalPrice > 0 then
                                if not cheapestJunk or cheapestJunk.price <= 0 or totalPrice < cheapestJunk.price then
                                    cheapestJunk = { name = name, price = totalPrice, bag = bag, slot = slot }
                                end
                            elseif not cheapestJunk then
                                cheapestJunk = { name = name, price = 0, bag = bag, slot = slot }
                            end
                        end
                    end
                end
            end
        end
    end

    local normalPct = normalTotal > 0 and ((normalTotal - normalFree) / normalTotal) or 0
    return {
        normalFree = normalFree,
        normalTotal = normalTotal,
        normalPct = normalPct,
        specFree = specFree,
        specTotal = specTotal,
        junkCount = junkCount,
        junkValue = junkValue,
        cheapestJunk = cheapestJunk,
        perBag = perBag,
    }
end

function Seams:InvalidateSummary()
    self.summary = nil
end

function Seams:GetSummary(force)
    if force or not self.summary then
        self.summary = computeSummary()
    end
    return self.summary
end

-- Prop art verification & selection ------------------------------------------
local function verifyPropArt(kind)
    local cached = Seams.propAtlasCache[kind]
    if cached ~= nil then return cached end
    local spec = PROP_CANDIDATES[kind] or PROP_CANDIDATES.sword
    local getAtlas = C_Texture and C_Texture.GetAtlasInfo
    if getAtlas then
        for _, atlas in ipairs(spec.atlases) do
            local ok, info = pcall(getAtlas, atlas)
            if ok and info then
                cached = { kind = "atlas", value = atlas }
                Seams.propAtlasCache[kind] = cached
                return cached
            end
        end
    end
    cached = { kind = "file", value = spec.fallback }
    Seams.propAtlasCache[kind] = cached
    return cached
end

local function selectPropArt(summary)
    local mode = setting("seamsProp") or "auto"
    if mode == "none" then return nil end
    if mode == "sword" or mode == "loot" or mode == "pick" then
        return verifyPropArt(mode)
    end
    -- Smart (auto): loot pouch when >= 30% of filled normal slots are vendor junk, else sword.
    if summary then
        local filled = math.max(0, (summary.normalTotal or 0) - (summary.normalFree or 0))
        if filled > 0 and ((summary.junkCount or 0) / filled) >= 0.30 then
            return verifyPropArt("loot")
        end
    end
    return verifyPropArt("sword")
end

local function applyPropTexture(tex, art)
    if not tex or not art then return end
    if art.kind == "atlas" then
        tex:SetAtlas(art.value, false)
    else
        tex:SetTexture(art.value)
        tex:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    end
end

-- Theme-aware glow palette ---------------------------------------------------
local function getWarnColor()
    local skin = ns.DarkSkin
    local ac = (skin and (skin.accentColor or skin.rimColor)) or { 0.90, 0.684, 0.378 }
    local r = clamp(ac[1] * 0.72 + 0.34, 0, 1)
    local g = clamp(ac[2] * 0.76 + 0.14, 0, 1)
    local b = clamp(ac[3] * 0.45, 0, 1)
    return r, g, b
end

local function getGlintColor()
    local skin = ns.DarkSkin
    local ac = (skin and (skin.accentColor or skin.rimColor)) or { 0.90, 0.684, 0.378 }
    return clamp(ac[1] * 0.55 + 0.48, 0, 1), clamp(ac[2] * 0.58 + 0.36, 0, 1), clamp(ac[3] * 0.45 + 0.20, 0, 1)
end

-- Original 6x6 mesh displacement math ----------------------------------------
-- Reusable 7x7 vertex scratch buffers (zero per-frame table garbage).
local vx, vy = {}, {}
for iy = 0, GRID do
    vx[iy], vy[iy] = {}, {}
end

local function computeVertexGrid(fill, swellOn, intensity, wobble, heave, w, h)
    local s = 0
    if swellOn then
        s = clamp((fill - 0.5) * 2, -1, 1) * intensity
    end
    local pi = math.pi
    for iy = 0, GRID do
        local ny = iy / GRID
        local up = 1 - ny
        local bellyY = math.sin(ny * pi)
        local upSlump = up ^ 1.35
        local upTuck = up ^ 1.20
        local upSwell = up ^ 1.15
        local upWob = up ^ 1.10
        local botCushion = ny ^ 1.50
        local baseSettle = ny * (1 - ny) * 4 * ny
        local rowX, rowY = vx[iy], vy[iy]

        for ix = 0, GRID do
            local nx = ix / GRID
            local cx = nx * 2 - 1
            local arch = math.sin(nx * pi)
            local dx, dy = 0, 0

            if s < 0 then
                -- Empty / deflated: slumped top pouch exposing dark recessed slot well, subtle upper tuck.
                local d = -s
                dx = dx - d * w * 0.085 * cx * upTuck + d * w * 0.025 * cx * baseSettle
                dy = dy - d * h * 0.200 * upSlump * (0.72 + 0.28 * arch)
            elseif s > 0 then
                -- Full / bulging: rounded outward belly and upper-shoulder dome pressing against seams.
                local f = s
                dx = dx + f * w * 0.095 * cx * (0.35 + 0.65 * bellyY) * (0.65 + 0.35 * (1 - ny * 0.4))
                dy = dy + f * h * (0.105 * upSwell * (0.45 + 0.55 * arch) - 0.025 * botCushion * arch)
            end

            if wobble ~= 0 then
                -- Volume-preserving squash-and-rebound on loot pickup/removal.
                dx = dx + wobble * w * 0.110 * cx * (0.35 + 0.65 * bellyY)
                dy = dy - wobble * h * 0.120 * upWob * (0.65 + 0.35 * arch)
            end

            if heave > 0 then
                -- Bursting outward strain pulse when full or ERR_INV_FULL fires.
                dx = dx + heave * w * 0.075 * cx * (0.40 + 0.60 * bellyY)
                dy = dy + heave * h * 0.095 * upWob * (0.50 + 0.50 * arch)
            end

            rowX[ix] = dx
            rowY[ix] = dy
        end
    end

    -- Subtle dim on empty slumped pouches (0.84..1.0), crisp 1.0 at half and above.
    local shade = 1.0
    if s < 0 then
        shade = 1.0 - 0.16 * math.min(1, -s)
    end
    return shade
end

-- Per-button visual construction & geometry ----------------------------------
local function buildMesh(entry)
    local button = entry.button
    local quads = {}
    for row = 1, GRID do
        quads[row] = {}
        for col = 1, GRID do
            local tex = button:CreateTexture(nil, "ARTWORK", nil, 0)
            unsnap(tex)
            tex:Hide()
            quads[row][col] = tex
        end
    end
    entry.quads = quads
end

local function buildGlow(entry)
    local button = entry.button
    local glow = {}
    local names = { "left", "right", "top", "bottom" }
    for _, side in ipairs(names) do
        local tex = button:CreateTexture(nil, "ARTWORK", nil, 3)
        tex:SetTexture(GLOW_EDGE_TEX)
        tex:SetBlendMode("ADD")
        unsnap(tex)
        tex:Hide()
        glow[side] = tex
    end
    glow.left:SetTexCoord(GLOW_T1_A, GLOW_T1_B, 0, 1)
    glow.right:SetTexCoord(GLOW_T0_A, GLOW_T0_B, 0, 1)
    -- 90-degree UV rotation so bright alpha sits cleanly along top & bottom seams.
    glow.top:SetTexCoord(GLOW_T1_A, 0, GLOW_T1_B, 0, GLOW_T1_A, 1, GLOW_T1_B, 1)
    glow.bottom:SetTexCoord(GLOW_T0_A, 0, GLOW_T0_B, 0, GLOW_T0_A, 1, GLOW_T0_B, 1)
    entry.glow = glow
end

local function buildBackpackProp(entry)
    local button = entry.button
    local propFrame = CreateFrame("Frame", nil, button)
    mouseTransparent(propFrame)
    propFrame:SetAllPoints(button)
    propFrame:SetClipsChildren(false)
    propFrame:Hide()

    local propClip = CreateFrame("Frame", nil, propFrame)
    mouseTransparent(propClip)
    propClip:SetClipsChildren(true)

    local propTex = propClip:CreateTexture(nil, "ARTWORK", nil, 0)
    unsnap(propTex)
    propTex:Hide()

    local glintTex = propClip:CreateTexture(nil, "ARTWORK", nil, 1)
    glintTex:SetBlendMode("ADD")
    unsnap(glintTex)
    glintTex:Hide()

    -- Curved mouth-lip frame sits above propClip and clips strictly inside ControlBorder's slot well.
    local lipFrame = CreateFrame("Frame", nil, propFrame)
    mouseTransparent(lipFrame)
    lipFrame:SetClipsChildren(true)
    lipFrame:Hide()

    local lipQuads = {}
    for row = LIP_ROW_MIN, LIP_ROW_MAX do
        lipQuads[row] = {}
        for col = LIP_COL_MIN, LIP_COL_MAX do
            local tex = lipFrame:CreateTexture(nil, "ARTWORK", nil, 2)
            unsnap(tex)
            tex:Hide()
            lipQuads[row][col] = tex
        end
    end

    entry.propFrame = propFrame
    entry.propClip = propClip
    entry.propTex = propTex
    entry.glintTex = glintTex
    entry.lipFrame = lipFrame
    entry.lipQuads = lipQuads
    entry.propEmerg = 0
    entry.propVel = 0
    entry.propTarget = 0
    entry.glint = 0
    entry.propArtKey = nil
    entry.lipActive = false
end

local function raiseBackpackCount(button)
    local count = button and (button.Count or _G.MainMenuBarBackpackButtonCount)
    if count and count.SetDrawLayer then
        pcall(count.SetDrawLayer, count, "OVERLAY", 7)
    end
end

local function applyMeshUVs(entry, uMin, uMax, vMin, vMax)
    local uSpan, vSpan = uMax - uMin, vMax - vMin
    local quads = entry.quads
    for row = 1, GRID do
        local v0 = vMin + ((row - 1) / GRID) * vSpan
        local v1 = vMin + (row / GRID) * vSpan
        for col = 1, GRID do
            local u0 = uMin + ((col - 1) / GRID) * uSpan
            local u1 = uMin + (col / GRID) * uSpan
            quads[row][col]:SetTexCoord(u0, u1, v0, v1)
            local lrow = entry.lipQuads and entry.lipQuads[row]
            if lrow and lrow[col] then
                lrow[col]:SetTexCoord(u0, u1, v0, v1)
            end
        end
    end
end

local function layoutEntryGeometry(entry)
    local button, icon = entry.button, entry.icon
    if not button or not icon then return end
    local w = safeNum(icon:GetWidth()) or safeNum(button:GetWidth()) or 37
    local h = safeNum(icon:GetHeight()) or safeNum(button:GetHeight()) or 37
    if w < 2 or h < 2 then w, h = 37, 37 end
    entry.w, entry.h = w, h

    local cellW, cellH = w / GRID, h / GRID
    local quads = entry.quads
    for row = 1, GRID do
        local y0 = -(row - 1) * cellH
        for col = 1, GRID do
            local x0 = (col - 1) * cellW
            local tex = quads[row][col]
            tex:ClearAllPoints()
            tex:SetPoint("TOPLEFT", icon, "TOPLEFT", x0, y0)
            tex:SetSize(cellW, cellH)
            local lrow = entry.lipQuads and entry.lipQuads[row]
            if lrow and lrow[col] then
                local ltex = lrow[col]
                ltex:ClearAllPoints()
                ltex:SetPoint("TOPLEFT", icon, "TOPLEFT", x0, y0)
                ltex:SetSize(cellW, cellH)
            end
        end
    end

    local glow = entry.glow
    if glow then
        local rimInset = math.max(1, w * 0.06)
        local depthX = math.max(4, w * 0.27)
        local depthY = math.max(4, h * 0.27)

        glow.left:ClearAllPoints()
        glow.left:SetPoint("TOPLEFT", icon, "TOPLEFT", rimInset, -rimInset)
        glow.left:SetPoint("BOTTOMLEFT", icon, "BOTTOMLEFT", rimInset, rimInset)
        glow.left:SetWidth(depthX)

        glow.right:ClearAllPoints()
        glow.right:SetPoint("TOPRIGHT", icon, "TOPRIGHT", -rimInset, -rimInset)
        glow.right:SetPoint("BOTTOMRIGHT", icon, "BOTTOMRIGHT", -rimInset, rimInset)
        glow.right:SetWidth(depthX)

        glow.top:ClearAllPoints()
        glow.top:SetPoint("TOPLEFT", icon, "TOPLEFT", rimInset, -rimInset)
        glow.top:SetPoint("TOPRIGHT", icon, "TOPRIGHT", -rimInset, -rimInset)
        glow.top:SetHeight(depthY)

        glow.bottom:ClearAllPoints()
        glow.bottom:SetPoint("BOTTOMLEFT", icon, "BOTTOMLEFT", rimInset, rimInset)
        glow.bottom:SetPoint("BOTTOMRIGHT", icon, "BOTTOMRIGHT", -rimInset, rimInset)
        glow.bottom:SetHeight(depthY)
    end

    if entry.isBackpack and entry.propFrame then
        local strata = button:GetFrameStrata() or "MEDIUM"
        local level = safeNum(button:GetFrameLevel(), 40)
        entry.propFrame:SetFrameStrata(strata)
        entry.propFrame:SetFrameLevel(level + 4)

        entry.propClip:ClearAllPoints()
        entry.propClip:SetPoint("TOPLEFT", button, "TOPLEFT", -w * 0.55, h * 1.45)
        entry.propClip:SetPoint("BOTTOMRIGHT", button, "TOPRIGHT", w * 0.55, -h * 0.65)
        entry.propClip:SetFrameStrata(strata)
        entry.propClip:SetFrameLevel(level + 4)

        local propSize = math.max(16, math.min(w, h) * 0.94)
        entry.propTex:SetSize(propSize, propSize)
        entry.glintTex:SetSize(propSize, propSize)

        entry.lipFrame:SetFrameStrata(strata)
        entry.lipFrame:SetFrameLevel(level + 5)
        entry.lipFrame:ClearAllPoints()
        local slotFill = getSlotFill(button)
        if slotFill then
            entry.lipFrame:SetAllPoints(slotFill)
        else
            local pad = math.max(2, w * 0.09)
            entry.lipFrame:SetPoint("TOPLEFT", button, "TOPLEFT", pad, -pad)
            entry.lipFrame:SetPoint("BOTTOMRIGHT", button, "BOTTOMRIGHT", -pad, pad)
        end

        raiseBackpackCount(button)
    end
end

-- Icon mirroring & stock suppression -----------------------------------------
local function setIconSuppressed(entry, suppress)
    local icon = entry.icon
    if not icon then return end
    entry.meshActive = suppress and true or false
    entry.settingIconAlpha = true
    icon:SetAlpha(suppress and 0 or 1)
    entry.settingIconAlpha = nil
end

local function hideEntryVisuals(entry)
    setIconSuppressed(entry, false)
    local quads = entry.quads
    if quads then
        for row = 1, GRID do
            for col = 1, GRID do quads[row][col]:Hide() end
        end
    end
    if entry.glow then
        for _, tex in pairs(entry.glow) do tex:Hide() end
    end
    if entry.propFrame then
        entry.propFrame:Hide()
        entry.propTex:Hide()
        entry.glintTex:Hide()
        entry.lipFrame:Hide()
        entry.lipActive = false
    end
end

local function syncButtonIcon(entry)
    local icon = entry.icon
    if not icon then return false end

    local texSource = nil
    local uMin, uMax, vMin, vMax = UV_MIN, UV_MAX, UV_MIN, UV_MAX
    if icon.GetAtlas then
        local ok, atlas = pcall(icon.GetAtlas, icon)
        atlas = ok and safeStr(atlas) or nil
        if atlas and atlas ~= "" and C_Texture and C_Texture.GetAtlasInfo then
            local aok, info = pcall(C_Texture.GetAtlasInfo, atlas)
            if aok and info and (info.file or info.filename) then
                texSource = info.file or info.filename
                local l, r = safeNum(info.leftTexCoord, 0), safeNum(info.rightTexCoord, 1)
                local t, b = safeNum(info.topTexCoord, 0), safeNum(info.bottomTexCoord, 1)
                uMin = l + (r - l) * UV_MIN
                uMax = l + (r - l) * UV_MAX
                vMin = t + (b - t) * UV_MIN
                vMax = t + (b - t) * UV_MAX
            end
        end
    end
    if not texSource then
        local ok, tex = pcall(icon.GetTexture, icon)
        if ok and tex and not isSecret(tex) then texSource = tex end
    end

    local desat = false
    if icon.IsDesaturated then
        local ok, d = pcall(icon.IsDesaturated, icon)
        desat = ok and safeBool(d) or false
    end

    local cr, cg, cb = 1, 1, 1
    if icon.GetVertexColor then
        local ok, r, g, b = pcall(icon.GetVertexColor, icon)
        if ok then
            cr = safeNum(r, 1)
            cg = safeNum(g, 1)
            cb = safeNum(b, 1)
        end
    end
    entry.iconR, entry.iconG, entry.iconB = cr, cg, cb
    entry.iconDesat = desat

    local shown = true
    if icon.IsShown then
        local ok, s = pcall(icon.IsShown, icon)
        if ok and not isSecret(s) then shown = s and true or false end
    end
    entry.hasTexture = (texSource ~= nil and shown)

    if not entry.hasTexture then
        entry.lastTexSig = nil
        return false
    end

    local uvSig = tostring(texSource) .. "|" .. string.format("%.4f,%.4f,%.4f,%.4f", uMin, uMax, vMin, vMax)
    if entry.lastTexSig ~= uvSig then
        entry.lastTexSig = uvSig
        local quads = entry.quads
        for row = 1, GRID do
            for col = 1, GRID do
                quads[row][col]:SetTexture(texSource)
            end
        end
        if entry.lipQuads then
            for row = LIP_ROW_MIN, LIP_ROW_MAX do
                for col = LIP_COL_MIN, LIP_COL_MAX do
                    entry.lipQuads[row][col]:SetTexture(texSource)
                end
            end
        end
        applyMeshUVs(entry, uMin, uMax, vMin, vMax)
    end

    if entry.lastDesat ~= desat then
        entry.lastDesat = desat
        local quads = entry.quads
        for row = 1, GRID do
            for col = 1, GRID do
                quads[row][col]:SetDesaturated(desat)
            end
        end
        if entry.lipQuads then
            for row = LIP_ROW_MIN, LIP_ROW_MAX do
                for col = LIP_COL_MIN, LIP_COL_MAX do
                    entry.lipQuads[row][col]:SetDesaturated(desat)
                end
            end
        end
    end
    return true
end

-- Rendering one entry --------------------------------------------------------
local function renderEntry(entry, activeEnabled, swellOn, intensity, warnFrac, glowOn)
    local isEquipped = entry.equipped and entry.hasTexture
    if not activeEnabled or not isEquipped then
        hideEntryVisuals(entry)
        return
    end

    setIconSuppressed(entry, true)

    local w, h = entry.w or 37, entry.h or 37
    local wobble = entry.wobbleCur or 0
    local heave = entry.heaveCur or 0
    local shade = computeVertexGrid(entry.curFill or 0, swellOn, intensity, wobble, heave, w, h)
    local r = (entry.iconR or 1) * shade
    local g = (entry.iconG or 1) * shade
    local b = (entry.iconB or 1) * shade

    local lipActive = entry.isBackpack and entry.propFrame and (entry.propEmerg or 0) > 0.01 and entry.propArt ~= nil
    entry.lipActive = lipActive and true or false

    local quads = entry.quads
    for row = 1, GRID do
        local rTopX, rTopY = vx[row - 1], vy[row - 1]
        local rBotX, rBotY = vx[row], vy[row]
        local lrow = entry.lipQuads and entry.lipQuads[row]
        for col = 1, GRID do
            local tex = quads[row][col]
            local ltex = lipActive and lrow and lrow[col]
            if ltex then
                tex:Hide()
                ltex:SetVertexOffset(1, rTopX[col - 1], rTopY[col - 1])
                ltex:SetVertexOffset(2, rBotX[col - 1], rBotY[col - 1])
                ltex:SetVertexOffset(3, rTopX[col],     rTopY[col])
                ltex:SetVertexOffset(4, rBotX[col],     rBotY[col])
                ltex:SetVertexColor(r, g, b, 1)
                ltex:Show()
            else
                tex:SetVertexOffset(1, rTopX[col - 1], rTopY[col - 1])
                tex:SetVertexOffset(2, rBotX[col - 1], rBotY[col - 1])
                tex:SetVertexOffset(3, rTopX[col],     rTopY[col])
                tex:SetVertexOffset(4, rBotX[col],     rBotY[col])
                tex:SetVertexColor(r, g, b, 1)
                tex:Show()
            end
        end
    end

    -- Inner seam strain glow
    local glow = entry.glow
    if glow then
        local fill = entry.curFill or 0
        local isFull = entry.isFull or fill >= 0.999
        local showGlow = false
        local gr, gg, gb, ga = 1, 1, 1, 0
        if glowOn then
            local pulse = entry.glowPulse or 0
            if entry.isSpecialty then
                if isFull then
                    showGlow = true
                    gr, gg, gb = 0.16, 0.88, 0.72
                    ga = clamp(0.64 + pulse * 0.30, 0, 1)
                end
            else
                if isFull then
                    showGlow = true
                    gr, gg, gb = 0.98, 0.28, 0.10
                    ga = clamp(0.70 + pulse * 0.30 + heave * 0.28, 0, 1)
                elseif fill >= warnFrac then
                    showGlow = true
                    gr, gg, gb = getWarnColor()
                    local span = math.max(0.01, 1 - warnFrac)
                    local frac = clamp((fill - warnFrac) / span, 0, 1)
                    ga = clamp(0.36 + frac * 0.22 + pulse * 0.24, 0, 0.92)
                end
            end
        end
        if showGlow and ga > 0.01 then
            for _, tex in pairs(glow) do
                tex:SetVertexColor(gr, gg, gb, ga)
                tex:Show()
            end
        else
            for _, tex in pairs(glow) do tex:Hide() end
        end
    end

    -- Backpack above-the-rim overflow prop & mouth lip
    if entry.isBackpack and entry.propFrame then
        local emerg = entry.propEmerg or 0
        if lipActive then
            local art = entry.propArt
            local artKey = art.kind .. ":" .. tostring(art.value)
            if entry.propArtKey ~= artKey then
                entry.propArtKey = artKey
                applyPropTexture(entry.propTex, art)
                applyPropTexture(entry.glintTex, art)
            end

            local slideY = lerp(-0.72 * h, 0.12 * h, emerg) + heave * 0.10 * h
            local slideX = lerp(0.02 * w, 0.06 * w, emerg)
            local rot = math.rad(lerp(-6, -14, emerg) + wobble * 10)
            local alpha = clamp((emerg - 0.02) / 0.16, 0, 1)

            entry.propTex:ClearAllPoints()
            entry.propTex:SetPoint("CENTER", entry.button, "TOP", slideX, slideY)
            if entry.propTex.SetRotation then entry.propTex:SetRotation(rot) end
            entry.propTex:SetAlpha(alpha)
            entry.propTex:Show()

            local glint = clamp((entry.glint or 0) + heave * 0.85, 0, 1)
            if glint > 0.02 then
                local lr, lg, lb = getGlintColor()
                entry.glintTex:ClearAllPoints()
                entry.glintTex:SetPoint("CENTER", entry.button, "TOP", slideX, slideY)
                if entry.glintTex.SetRotation then entry.glintTex:SetRotation(rot) end
                entry.glintTex:SetVertexColor(lr, lg, lb, glint * alpha * 0.85)
                entry.glintTex:Show()
            else
                entry.glintTex:Hide()
            end

            entry.propFrame:Show()
            entry.lipFrame:Show()
        else
            entry.propFrame:Hide()
            entry.propTex:Hide()
            entry.glintTex:Hide()
            entry.lipFrame:Hide()
        end
    end
end

-- Self-sleeping physics driver -----------------------------------------------
local driver = CreateFrame("Frame")
local accum = 0
local sleeping = true

local function isBagBarFolded()
    local b0 = _G.CharacterBag0Slot
    if not b0 then return true end
    local ok, visible = pcall(b0.IsVisible, b0)
    if not ok or isSecret(visible) then return false end
    return not visible
end

local function triggerWobble(entry, strength)
    if not entry then return end
    local fly = entry.button and entry.button.FlyIn
    local flying = false
    if fly and fly.IsPlaying then
        local ok, playing = pcall(fly.IsPlaying, fly)
        flying = ok and safeBool(playing) or false
    end
    if flying then
        entry.flyDelay = 0.70
        entry.pendingWobble = strength
    else
        entry.flyDelay = 0
        entry.pendingWobble = 0
        entry.wobbleAmp = clamp((entry.wobbleAmp or 0) + strength, -0.45, 0.45)
        entry.wobbleTime = 0
    end
end

local function triggerHeave(entry, strength)
    if not entry then return end
    entry.heaveAmp = math.max(entry.heaveAmp or 0, strength or 1.0)
    entry.heaveTime = 0
    entry.glowPulse = math.max(entry.glowPulse or 0, 1.0)
    if entry.isBackpack then
        entry.glint = math.max(entry.glint or 0, 1.0)
    end
end

local function applyDemoState(dt)
    local demo = Seams.demo
    if not demo then return false end
    demo.elapsed = demo.elapsed + dt
    local t = demo.elapsed
    local warnFrac = clamp((tonumber(setting("seamsWarnPct")) or 85) / 100, 0.50, 0.99)
    local fill = 0
    local propTarget = 0
    local isFull = false

    -- 9.0s choreographed demo:
    -- 0.0-1.6 empty sag -> 1.6-3.0 half + bounce -> 3.0-4.6 warn peek + bounce
    -- -> 4.6-7.2 100% bursting + heave + glint -> 7.2-9.0 smooth return to real inventory.
    if t < 1.6 then
        fill = 0.0
        propTarget = 0.0
    elseif t < 3.0 then
        local u = (t - 1.6) / 1.4
        fill = lerp(0.0, 0.50, u)
        if not demo.bounce1 and t >= 2.3 then
            demo.bounce1 = true
            for _, e in ipairs(Seams.entries) do
                if e.equipped then triggerWobble(e, 0.30) end
            end
        end
    elseif t < 4.6 then
        local u = (t - 3.0) / 1.6
        fill = lerp(0.50, math.min(0.95, warnFrac + 0.05), u)
        if fill >= warnFrac then propTarget = 0.42 end
        if not demo.bounce2 and t >= 3.8 then
            demo.bounce2 = true
            for _, e in ipairs(Seams.entries) do
                if e.equipped then
                    triggerWobble(e, 0.32)
                    e.glowPulse = 0.85
                end
            end
        end
    elseif t < 7.2 then
        local u = clamp((t - 4.6) / 0.5, 0, 1)
        fill = lerp(math.min(0.95, warnFrac + 0.05), 1.0, u)
        isFull = true
        propTarget = 1.0
        if not demo.fullHit then
            demo.fullHit = true
            for _, e in ipairs(Seams.entries) do
                if e.equipped then triggerHeave(e, 0.85) end
            end
        end
        if not demo.strainHeave and t >= 5.6 then
            demo.strainHeave = true
            for _, e in ipairs(Seams.entries) do
                if e.equipped then triggerHeave(e, 1.0) end
            end
        end
    elseif t < 9.0 then
        if not demo.returning then
            demo.returning = true
            Seams:SyncTargets(false)
        end
        return true
    else
        Seams:StopDemo()
        return false
    end

    local summary = Seams:GetSummary()
    local demoProp = selectPropArt(summary)
    if not demoProp then demoProp = verifyPropArt("sword") end

    for _, entry in ipairs(Seams.entries) do
        if entry.equipped then
            entry.targetFill = fill
            entry.isFull = isFull
            if entry.isBackpack then
                entry.propTarget = propTarget
                entry.propArt = demoProp
            end
        end
    end
    return true
end

local function stepAll(dt)
    local demoActive = Seams.demo ~= nil
    if demoActive then
        demoActive = applyDemoState(dt)
    end

    local activeEnabled = demoActive or (setting("seamsEnable") ~= false)
    local swellOn = setting("seamsSwell") ~= false
    local intensity = clamp(tonumber(setting("seamsIntensity")) or 1.0, 0.5, 1.5)
    local warnFrac = clamp((tonumber(setting("seamsWarnPct")) or 85) / 100, 0.50, 0.99)
    local glowOn = setting("seamsGlow") ~= false

    local anyMoving = demoActive

    for _, entry in ipairs(Seams.entries) do
        if activeEnabled and entry.equipped and entry.hasTexture then
            -- Deferred FlyIn wobble
            if (entry.flyDelay or 0) > 0 then
                local fly = entry.button and entry.button.FlyIn
                local playing = false
                if fly and fly.IsPlaying then
                    local ok, p = pcall(fly.IsPlaying, fly)
                    playing = ok and safeBool(p) or false
                end
                entry.flyDelay = entry.flyDelay - dt
                if not playing or entry.flyDelay <= 0 then
                    entry.flyDelay = 0
                    entry.wobbleAmp = clamp((entry.wobbleAmp or 0) + (entry.pendingWobble or 0), -0.45, 0.45)
                    entry.pendingWobble = 0
                    entry.wobbleTime = 0
                end
                anyMoving = true
            end

            -- Smooth spring for fill level (critically-damped feel)
            local diff = (entry.targetFill or 0) - (entry.curFill or 0)
            local vel = entry.fillVel or 0
            if math.abs(diff) > EPS or math.abs(vel) > EPS then
                local stiffness, damping = 64, 15
                local acc = diff * stiffness - vel * damping
                vel = vel + acc * dt
                entry.curFill = clamp((entry.curFill or 0) + vel * dt, 0, 1)
                entry.fillVel = vel
                anyMoving = true
            else
                entry.curFill = entry.targetFill or 0
                entry.fillVel = 0
            end

            -- Damped harmonic wobble
            if math.abs(entry.wobbleAmp or 0) > EPS then
                entry.wobbleTime = (entry.wobbleTime or 0) + dt
                local decay = math.exp(-7.5 * entry.wobbleTime)
                local amp = (entry.wobbleAmp or 0) * decay
                if math.abs(amp) <= EPS then
                    entry.wobbleAmp = 0
                    entry.wobbleCur = 0
                    entry.wobbleTime = 0
                else
                    entry.wobbleCur = amp * math.cos(21.0 * entry.wobbleTime)
                    anyMoving = true
                end
            else
                entry.wobbleCur = 0
            end

            -- Strain heave pulse (0.55s smooth burst)
            if (entry.heaveAmp or 0) > EPS then
                entry.heaveTime = (entry.heaveTime or 0) + dt
                local dur = 0.55
                if entry.heaveTime >= dur then
                    entry.heaveAmp = 0
                    entry.heaveCur = 0
                    entry.heaveTime = 0
                else
                    local u = entry.heaveTime / dur
                    entry.heaveCur = entry.heaveAmp * math.sin(u * math.pi) * (1 - u * 0.25)
                    anyMoving = true
                end
            else
                entry.heaveCur = 0
            end

            -- Finite glow pulse decay (settles to steady glow -> zero idle CPU)
            if (entry.glowPulse or 0) > EPS then
                entry.glowPulse = math.max(0, entry.glowPulse - dt * 1.15)
                if entry.glowPulse <= EPS then entry.glowPulse = 0 else anyMoving = true end
            end

            -- Backpack overflow prop spring & brass glint
            if entry.isBackpack and entry.propFrame then
                local pDiff = (entry.propTarget or 0) - (entry.propEmerg or 0)
                local pVel = entry.propVel or 0
                if math.abs(pDiff) > EPS or math.abs(pVel) > EPS then
                    local stiffness, damping = 72, 12.5
                    local acc = pDiff * stiffness - pVel * damping
                    pVel = pVel + acc * dt
                    entry.propEmerg = clamp((entry.propEmerg or 0) + pVel * dt, 0, 1.12)
                    entry.propVel = pVel
                    anyMoving = true
                else
                    entry.propEmerg = entry.propTarget or 0
                    entry.propVel = 0
                end

                if (entry.glint or 0) > EPS then
                    entry.glint = math.max(0, entry.glint - dt * 1.35)
                    if entry.glint <= EPS then entry.glint = 0 else anyMoving = true end
                end
            end
        end

        renderEntry(entry, activeEnabled, swellOn, intensity, warnFrac, glowOn)
    end

    if not anyMoving then
        sleeping = true
        driver:SetScript("OnUpdate", nil)
    end
end

local function onUpdate(_, elapsed)
    accum = accum + math.min(elapsed or 0, MAX_DT)
    if accum < STEP then return end
    local dt = accum
    accum = 0
    stepAll(dt)
end

local function wake()
    if sleeping then
        sleeping = false
        accum = 0
        driver:SetScript("OnUpdate", onUpdate)
    end
end

-- Inventory -> target synchronization ----------------------------------------
function Seams:SyncTargets(allowImpulses)
    if self.conflictDisabled or not self.initialized then return end
    local summary = self:GetSummary()
    local enabled = (self.demo ~= nil) or (setting("seamsEnable") ~= false)
    local warnFrac = clamp((tonumber(setting("seamsWarnPct")) or 85) / 100, 0.50, 0.99)
    local folded = isBagBarFolded()
    local normalAllFull = summary.normalTotal > 0 and summary.normalFree == 0
    local propArt = selectPropArt(summary)

    local propTarget = 0
    if enabled and propArt then
        if normalAllFull then
            propTarget = 1.0
        elseif summary.normalPct >= warnFrac then
            propTarget = 0.42
        end
    end

    local wasNormalFull = self.wasNormalFull
    self.wasNormalFull = normalAllFull

    for _, entry in ipairs(self.entries) do
        local info = summary.perBag[entry.bagID]
        local slots = info and info.slots or 0
        local isEquipped = entry.isBackpack or (slots > 0)
        entry.equipped = isEquipped
        entry.isSpecialty = info and info.isSpecialty or false
        syncButtonIcon(entry)

        local newFill = 0
        local isFull = false
        if entry.isBackpack and folded then
            newFill = summary.normalPct or 0
            isFull = normalAllFull
        elseif info and slots > 0 then
            newFill = info.pct or 0
            isFull = info.free == 0
        end

        local prevUsed = entry.lastUsed
        local curUsed = info and info.used or 0
        entry.lastUsed = curUsed

        if self.demo == nil or self.demo.returning then
            entry.targetFill = newFill
            entry.isFull = isFull
            if entry.isBackpack then
                entry.propTarget = propTarget
                entry.propArt = propArt
            end
        end

        if allowImpulses and enabled and isEquipped and prevUsed ~= nil and curUsed ~= prevUsed then
            local delta = curUsed - prevUsed
            local mag = clamp(0.18 + math.min(4, math.abs(delta)) * 0.045, 0.18, 0.36)
            triggerWobble(entry, delta > 0 and mag or -mag * 0.72)
            if isFull or newFill >= warnFrac then
                entry.glowPulse = math.max(entry.glowPulse or 0, 0.75)
            end
            if isFull and delta > 0 then
                triggerHeave(entry, 0.70)
            end
        end
    end

    if allowImpulses and enabled and normalAllFull and not wasNormalFull then
        local bp = self.byBag[0]
        if bp then triggerHeave(bp, 1.0) end
    end

    if not enabled then
        -- Render once cleanly to restore stock icons and sleep immediately.
        stepAll(0)
        return
    end

    wake()
end

function Seams:RefreshSettings()
    if self.conflictDisabled or not self.initialized then return end
    if self.demo == nil then
        self:SyncTargets(false)
    else
        wake()
    end
end

function Seams:RefreshGeometry()
    if self.conflictDisabled or not self.initialized then return end
    if InCombatLockdown() then
        self.geometryPending = true
        return
    end
    self.geometryPending = false
    for _, entry in ipairs(self.entries) do
        layoutEntryGeometry(entry)
        syncButtonIcon(entry)
    end
    self:SyncTargets(false)
end

-- Demo controls --------------------------------------------------------------
function Seams:PlayDemo()
    if self.conflictDisabled then return false end
    if not self.initialized then self:Init() end
    if not self.initialized then return false end
    self.demo = {
        elapsed = 0,
        bounce1 = false,
        bounce2 = false,
        fullHit = false,
        strainHeave = false,
        returning = false,
    }
    for _, entry in ipairs(self.entries) do
        if entry.equipped then
            entry.curFill = 0
            entry.fillVel = 0
            entry.targetFill = 0
            entry.wobbleAmp = 0
            entry.wobbleCur = 0
            entry.heaveAmp = 0
            entry.heaveCur = 0
            entry.glowPulse = 0
            if entry.isBackpack then
                entry.propEmerg = 0
                entry.propVel = 0
                entry.propTarget = 0
                entry.glint = 0
            end
        end
    end
    wake()
    return true
end

function Seams:StopDemo()
    if not self.demo then return false end
    self.demo = nil
    self:SyncTargets(false)
    return true
end

-- Button discovery & hooks ---------------------------------------------------
local function attachButton(button, bagID, isBackpack)
    if not button or Seams.byButton[button] then return end
    local icon = getButtonIcon(button)
    if not icon then return end

    local entry = {
        button = button,
        icon = icon,
        bagID = bagID,
        isBackpack = isBackpack and true or false,
        equipped = isBackpack and true or false,
        isSpecialty = false,
        curFill = 0,
        targetFill = 0,
        fillVel = 0,
        wobbleAmp = 0,
        wobbleCur = 0,
        wobbleTime = 0,
        heaveAmp = 0,
        heaveCur = 0,
        heaveTime = 0,
        glowPulse = 0,
        flyDelay = 0,
        pendingWobble = 0,
        iconR = 1,
        iconG = 1,
        iconB = 1,
    }

    buildMesh(entry)
    buildGlow(entry)
    if isBackpack then buildBackpackProp(entry) end
    layoutEntryGeometry(entry)

    -- Keep stock icon suppressed while mesh is active, and mirror texture/color writes immediately.
    hooksecurefunc(icon, "SetAlpha", function(selfIcon, a)
        if entry.settingIconAlpha then return end
        if entry.meshActive and not isSecret(a) and a ~= 0 then
            entry.settingIconAlpha = true
            selfIcon:SetAlpha(0)
            entry.settingIconAlpha = nil
        end
    end)

    local function onIconChanged()
        local had = entry.hasTexture
        local has = syncButtonIcon(entry)
        if entry.meshActive or (had ~= has) then wake() end
    end
    hooksecurefunc(icon, "SetTexture", onIconChanged)
    if icon.SetAtlas then hooksecurefunc(icon, "SetAtlas", onIconChanged) end
    if icon.SetDesaturated then hooksecurefunc(icon, "SetDesaturated", onIconChanged) end
    if icon.SetVertexColor then hooksecurefunc(icon, "SetVertexColor", onIconChanged) end
    hooksecurefunc(icon, "Show", onIconChanged)
    hooksecurefunc(icon, "Hide", onIconChanged)
    if icon.SetShown then hooksecurefunc(icon, "SetShown", onIconChanged) end

    button:HookScript("OnSizeChanged", function()
        if not InCombatLockdown() then
            layoutEntryGeometry(entry)
            wake()
        else
            Seams.geometryPending = true
        end
    end)

    Seams.entries[#Seams.entries + 1] = entry
    Seams.byBag[bagID] = entry
    Seams.byButton[button] = entry
end

local function discoverButtons()
    attachButton(_G.MainMenuBarBackpackButton, 0, true)
    attachButton(_G.CharacterBag0Slot, 1, false)
    attachButton(_G.CharacterBag1Slot, 2, false)
    attachButton(_G.CharacterBag2Slot, 3, false)
    attachButton(_G.CharacterBag3Slot, 4, false)
    if _G.CharacterReagentBag0Slot then
        attachButton(_G.CharacterReagentBag0Slot, 5, false)
    end
end

local function installExternalHooks()
    if Seams.hooksInstalled then return end
    Seams.hooksInstalled = true

    if ns.MinimapPanel and ns.MinimapPanel.LayoutBags then
        hooksecurefunc(ns.MinimapPanel, "LayoutBags", function()
            Seams:RefreshGeometry()
        end)
    end
    if ns.NativeActionBars and ns.NativeActionBars.LayoutBags then
        hooksecurefunc(ns.NativeActionBars, "LayoutBags", function()
            Seams:RefreshGeometry()
        end)
    end
    if ns.DarkSkin and ns.DarkSkin.OnTheme then
        ns.DarkSkin:OnTheme(function()
            Seams:RefreshGeometry()
        end)
    end
end

function Seams:Init()
    if self.initialized or self.conflictDisabled then return end
    if isConflictLoaded() then
        self.conflictDisabled = true
        return
    end
    if InCombatLockdown() then
        self.initPending = true
        return
    end
    self.initPending = false
    discoverButtons()
    if #self.entries == 0 then return end
    self.initialized = true
    installExternalHooks()

    -- Snap initial fill immediately without startup bounce.
    local summary = self:GetSummary(true)
    local folded = isBagBarFolded()
    for _, entry in ipairs(self.entries) do
        local info = summary.perBag[entry.bagID]
        local fill = (entry.isBackpack and folded) and (summary.normalPct or 0) or (info and info.pct or 0)
        entry.curFill = fill
        entry.targetFill = fill
        entry.lastUsed = info and info.used or 0
    end
    self.wasNormalFull = summary.normalTotal > 0 and summary.normalFree == 0
    self:SyncTargets(false)

    -- One settled pass after login layouts finish (MinimapPanel / ActionButtonBorders).
    if C_Timer and C_Timer.After then
        C_Timer.After(0.6, function()
            if not self.conflictDisabled then self:RefreshGeometry() end
        end)
    end
end

-- Events ---------------------------------------------------------------------
local events = CreateFrame("Frame")
events:RegisterEvent("PLAYER_LOGIN")
events:RegisterEvent("PLAYER_ENTERING_WORLD")
events:RegisterEvent("PLAYER_REGEN_ENABLED")
events:RegisterEvent("BAG_UPDATE_DELAYED")
events:RegisterEvent("BAG_CONTAINER_UPDATE")
events:RegisterEvent("PLAYER_EQUIPMENT_CHANGED")
events:RegisterEvent("ITEM_LOCK_CHANGED")
events:RegisterEvent("UI_ERROR_MESSAGE")

events:SetScript("OnEvent", function(_, event, arg1, arg2)
    if event == "PLAYER_LOGIN" then
        Seams:Init()
        return
    end
    if event == "PLAYER_ENTERING_WORLD" then
        if not Seams.initialized then
            Seams:Init()
            return
        end
        if Seams.conflictDisabled then return end
        Seams:InvalidateSummary()
        for _, entry in ipairs(Seams.entries) do syncButtonIcon(entry) end
        Seams:SyncTargets(false)
        return
    end
    if event == "PLAYER_REGEN_ENABLED" then
        if Seams.initPending then Seams:Init() end
        if Seams.geometryPending then Seams:RefreshGeometry() end
        return
    end
    if Seams.conflictDisabled or not Seams.initialized then return end

    if event == "BAG_UPDATE_DELAYED" then
        Seams:InvalidateSummary()
        Seams:SyncTargets(true)
    elseif event == "BAG_CONTAINER_UPDATE" or event == "PLAYER_EQUIPMENT_CHANGED" then
        Seams:InvalidateSummary()
        for _, entry in ipairs(Seams.entries) do syncButtonIcon(entry) end
        Seams:SyncTargets(false)
    elseif event == "ITEM_LOCK_CHANGED" then
        for _, entry in ipairs(Seams.entries) do syncButtonIcon(entry) end
        wake()
    elseif event == "UI_ERROR_MESSAGE" then
        if setting("seamsEnable") == false then return end
        local errId = safeNum(arg1)
        local msg = safeStr(arg2)
        local fullId = safeNum(_G.LE_GAME_ERR_INV_FULL)
        local fullStr = safeStr(_G.ERR_INV_FULL)
        local isInvFull = (fullId and errId == fullId) or (msg and fullStr and msg == fullStr)
        if isInvFull then
            local bp = Seams.byBag[0]
            if bp then triggerHeave(bp, 1.0) end
            for _, entry in ipairs(Seams.entries) do
                if entry.equipped and not entry.isSpecialty and entry.isFull then
                    triggerHeave(entry, 0.85)
                end
            end
            wake()
        end
    end
end)

-- Slash commands -------------------------------------------------------------
local function printMsg(text)
    if DEFAULT_CHAT_FRAME and DEFAULT_CHAT_FRAME.AddMessage then
        DEFAULT_CHAT_FRAME:AddMessage("|cffe6af60Squanch-On Seams:|r " .. text)
    else
        print("Squanch-On Seams: " .. text)
    end
end

local function handleSlash(msg)
    local cmd = tostring(msg or ""):gsub("^%s+", ""):gsub("%s+$", ""):lower()
    if cmd == "demo" then
        if Seams:PlayDemo() then
            printMsg("Playing bag fullness demo (~9s).")
        else
            printMsg("Unable to start demo (disabled or bag buttons unavailable).")
        end
    elseif cmd == "stop" then
        Seams:StopDemo()
        printMsg("Demo stopped.")
    elseif cmd == "on" then
        if ns.Bags and ns.Bags.Set then ns.Bags:Set("seamsEnable", true) end
        Seams:RefreshSettings()
        printMsg("Enabled.")
    elseif cmd == "off" then
        Seams:StopDemo()
        if ns.Bags and ns.Bags.Set then ns.Bags:Set("seamsEnable", false) end
        Seams:RefreshSettings()
        printMsg("Disabled.")
    elseif cmd == "status" or cmd == "" then
        local summary = Seams:GetSummary()
        local enabled = setting("seamsEnable") ~= false
        local propMode = setting("seamsProp") or "auto"
        local art = selectPropArt(summary)
        local artDesc = art and (art.kind .. ":" .. tostring(art.value)) or "none"
        local coinFmt = (C_CurrencyInfo and C_CurrencyInfo.GetCoinTextureString) or _G.GetCoinTextureString
        local junkStr = summary.junkCount > 0
            and (summary.junkCount .. " items (" .. (coinFmt and coinFmt(summary.junkValue) or tostring(summary.junkValue)) .. ")")
            or "none"
        local specPart = summary.specTotal > 0
            and string.format(", specialty %d/%d free", summary.specFree, summary.specTotal)
            or ""
        printMsg(string.format(
            "%s | normal %d/%d free (%d%% full)%s | junk: %s | prop: %s (%s) | commands: demo, stop, on, off, status",
            enabled and "ON" or "OFF",
            summary.normalFree,
            summary.normalTotal,
            math.floor((summary.normalPct or 0) * 100 + 0.5),
            specPart,
            junkStr,
            propMode,
            artDesc
        ))
    else
        printMsg("Usage: /sqseams [demo | stop | on | off | status]")
    end
end

_G.SLASH_SQUANCHONSEAMS1 = "/sqseams"
_G.SlashCmdList["SQUANCHONSEAMS"] = handleSlash
if _G.SLASH_SEAMS1 == nil then
    _G.SLASH_SEAMS1 = "/seams"
    _G.SlashCmdList["SEAMS"] = handleSlash
end
