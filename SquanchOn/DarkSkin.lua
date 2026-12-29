-- SPDX-License-Identifier: MIT
-- Squancher's native dark skin. Original implementation; no skin-addon runtime.
local addonName, ns = ...
local Skin = { panels = {}, byFrame = {}, buttons = {} }
ns.DarkSkin = Skin
-- Reuse the actual Character equipment-slot material for every shared rim.
-- ATLAS_* multiplies custom border TGA slices (near-white preserves native
-- wood/brass hues), while BORDER_* / Skin.rimColor drives chrome accents
-- (arrows, sliders, scrollbars, checkboxes, dividers, active highlights).
local ATLAS_R, ATLAS_G, ATLAS_B = 0.90, 0.684, 0.378
local BORDER_R, BORDER_G, BORDER_B = 0.90, 0.684, 0.378
local BORDER_ALPHA = 0.95
Skin.borderAlpha = BORDER_ALPHA
-- Action-slot reference for every neutral inner outline.
Skin.innerBorderColor = {0.85, 0.66, 0.38, 1}
local PANEL_R, PANEL_G, PANEL_B, PANEL_ALPHA = 0.054901964962482, 0.054901964962482, 0.054901964962482, 0.66216158866882
local FACE_BRIGHTNESS = 1
local MATERIAL = "gear" -- "gear" (Squanch-On Classic default), "wood" (Carved Wood), "espresso" (Espresso Walnut & Brass), "charcoal" (Charcoal Matte & Brass), "iron" (Forged Iron), "ranger" (Green Leather & Bronze)
local IS_STUDIO = false
local PANEL_GRAIN = false
local ACCENT_R, ACCENT_G, ACCENT_B = 0.90, 0.684, 0.378
local USE_ACCENT = false
-- The values above are the shipped theme. Edited values live in ns.db.theme and
-- ns.db.chat (only keys that were changed); Skin:ApplyTheme reloads the locals
-- and retints everything recorded below. Consumers in other files may read the
-- live tables Skin.rimColor, Skin.innerBorderColor, Skin.lineColor,
-- Skin.headerTextColor, Skin.bodyTextColor, Skin.accentColor and Skin.borderAlpha,
-- paint with Skin:FillColor()/Skin:PaintFill(texture), and subscribe with Skin:OnTheme(fn).
Skin.themeDefaults = {
    preset = "classic",
    material = "gear",
    panelGrain = false,
    rim = { r = 0.90, g = 0.684, b = 0.378 }, rimAlpha = 0.95,
    chrome = nil,
    inner = { r = 0.85, g = 0.66, b = 0.38 },
    fill = { r = 0.054901964962482, g = 0.054901964962482, b = 0.054901964962482 }, fillAlpha = 0.66216158866882,
    buttonBrightness = 1,
    accent = { r = 0.90, g = 0.684, b = 0.378 },
    useAccent = false,
    -- Heading text is drawn exactly like an unselected chat tab's label: this
    -- gold at Skin.headerTextColor[4] opacity, in the tab font with an outline.
    headerText = { r = 0.902, g = 0.686, b = 0.376 }, bodyText = { r = 0.9, g = 0.9, b = 0.86 },
}
Skin.accentColor = { 0.90, 0.684, 0.378 }
Skin.chatDefaults = {
    tabFont = "Bui Homizio", tabSize = 10, tabHeight = 18,
    iconStrip = true, friends = true, voice = true,
    toastScale = 0.7, toastTheme = true, compactChannels = true,
    -- fillAlpha: nil follows the theme's panel opacity.
}
Skin.chatTimestampFormat = "|cffb2b2b2[%H:%M]|r "
Skin.rimColor = { 0.90, 0.684, 0.378 }
-- The flat equivalent of the textured inner outline (a flat line at the inner
-- colour reads far brighter than that texture), scaled per channel with
-- theme.inner. Only the nameplates still draw flat lines with it (bar border,
-- cast icon rim); everything else uses Skin:SmallBorder / Skin:SmallRule.
local LINE_DEFAULT = { 0.34, 0.26, 0.145 }
Skin.lineColor = { 0.34, 0.26, 0.145 }
Skin.headerTextColor = { 0.902, 0.686, 0.376, 0.6 }
-- The same heading as one opaque colour, for native regions whose alpha the client owns.
Skin.headerTextFlat = { 0.55, 0.42, 0.23 }
Skin.bodyTextColor = { 0.9, 0.9, 0.86 }
Skin.themeListeners = {}
local function stored(area, defaults, key)
    local db = ns.db or SquanchOnDB
    local values = type(db) == "table" and db[area]
    local value
    if type(values) == "table" then value = values[key] end
    if value == nil then return defaults[key] end
    return value
end
function Skin:Theme(key) return stored("theme", self.themeDefaults, key) end
function Skin:ChatSetting(key) return stored("chat", self.chatDefaults, key) end
function Skin:OnTheme(fn) self.themeListeners[#self.themeListeners + 1] = fn end
local function themeColor(key)
    local color, default = Skin:Theme(key), Skin.themeDefaults[key]
    if type(color) ~= "table" then color = default end
    return tonumber(color.r) or default.r, tonumber(color.g) or default.g, tonumber(color.b) or default.b
end
local function loadTheme()
    local mat = Skin:Theme("material")
    if mat == "burgundy" then mat = "espresso" end
    if mat ~= "wood" and mat ~= "espresso" and mat ~= "charcoal" and mat ~= "iron" and mat ~= "ranger" then mat = "gear" end
    MATERIAL = mat
    IS_STUDIO = (MATERIAL == "espresso" or MATERIAL == "charcoal")
    Skin.material = MATERIAL
    Skin.isStudio = IS_STUDIO
    PANEL_GRAIN = Skin:Theme("panelGrain") == true
    Skin.panelGrain = PANEL_GRAIN
    ATLAS_R, ATLAS_G, ATLAS_B = themeColor("rim")
    local chrome = Skin:Theme("chrome")
    if type(chrome) == "table" and tonumber(chrome.r) and tonumber(chrome.g) and tonumber(chrome.b) then
        BORDER_R, BORDER_G, BORDER_B = tonumber(chrome.r), tonumber(chrome.g), tonumber(chrome.b)
    else
        BORDER_R, BORDER_G, BORDER_B = ATLAS_R, ATLAS_G, ATLAS_B
    end
    BORDER_ALPHA = tonumber(Skin:Theme("rimAlpha")) or Skin.themeDefaults.rimAlpha
    Skin.borderAlpha = BORDER_ALPHA
    local rim, line = Skin.rimColor, Skin.lineColor
    rim[1], rim[2], rim[3] = BORDER_R, BORDER_G, BORDER_B
    local inner = Skin.innerBorderColor
    inner[1], inner[2], inner[3] = themeColor("inner")
    local shipped = Skin.themeDefaults.inner
    line[1], line[2], line[3] = LINE_DEFAULT[1] * inner[1] / shipped.r,
        LINE_DEFAULT[2] * inner[2] / shipped.g, LINE_DEFAULT[3] * inner[3] / shipped.b
    PANEL_R, PANEL_G, PANEL_B = themeColor("fill")
    PANEL_ALPHA = tonumber(Skin:Theme("fillAlpha")) or Skin.themeDefaults.fillAlpha
    FACE_BRIGHTNESS = tonumber(Skin:Theme("buttonBrightness")) or 1
    ACCENT_R, ACCENT_G, ACCENT_B = themeColor("accent")
    USE_ACCENT = Skin:Theme("useAccent") == true
    Skin.accentColor[1], Skin.accentColor[2], Skin.accentColor[3] = ACCENT_R, ACCENT_G, ACCENT_B
    Skin.useAccent = USE_ACCENT
    local header, body = Skin.headerTextColor, Skin.bodyTextColor
    header[1], header[2], header[3] = themeColor("headerText")
    local flat = Skin.headerTextFlat
    flat[1], flat[2], flat[3] = header[1] * 0.61, header[2] * 0.61, header[3] * 0.61
    body[1], body[2], body[3] = themeColor("bodyText")
end
-- What ApplyTheme revisits. Weak keys: released pool textures drop out.
local weak = { __mode = "k" }
local tinted = setmetatable({}, weak)         -- texture -> enabled, via TintChrome
local innerTinted = setmetatable({}, weak)    -- unit inner outline pieces
local fills = setmetatable({}, weak)          -- texture -> true | "chat"
local rimAlphaRegions = setmetatable({}, weak) -- dividers and seams at rim opacity
local rimSlices = setmetatable({}, weak)      -- texture -> { x1, y1, x2, y2, inner, divider }
local gearMasks = setmetatable({}, weak)      -- mask -> native mask texture path
local rawSlotBorders = setmetatable({}, weak) -- RawSlotBorder frames for live material layout updates
local slotWellTextures = setmetatable({}, weak) -- Empty slot well textures swapped to 3D anodized socket on espresso
local styledTitlePlates = setmetatable({}, weak) -- Floating title plates upgraded to 3D diamond brass plaques on espresso
local fittedFills = setmetatable({}, weak) -- Panel background textures fitted via FitPanelBackground
local appliedRimAlpha = BORDER_ALPHA          -- rim opacity last written to frames
local BORDER_MASKS = "Interface\\AddOns\\" .. addonName .. "\\media\\borders\\"
local WOOD_ATLAS_FILE = BORDER_MASKS .. "wood-border-atlas.tga"
local ESPRESSO_ATLAS_FILE = BORDER_MASKS .. "espresso-studio-v15-atlas.tga"
local CHARCOAL_ATLAS_FILE = BORDER_MASKS .. "charcoal-studio-v1-atlas.tga"
local IRON_ATLAS_FILE = BORDER_MASKS .. "iron-border-atlas.tga"
local RANGER_ATLAS_FILE = BORDER_MASKS .. "ranger-border-atlas.tga"
local WOOD_PANEL_FILE = BORDER_MASKS .. "wood-panel-grain.tga"
local ESPRESSO_PANEL_FILE = BORDER_MASKS .. "espresso-studio-v2-panel.tga"
local CHARCOAL_PANEL_FILE = BORDER_MASKS .. "charcoal-studio-v1-panel.tga"
local ESPRESSO_CORNER_FILES = {
    TL = BORDER_MASKS .. "espresso-studio-v13-corner-tl.tga",
    TR = BORDER_MASKS .. "espresso-studio-v13-corner-tr.tga",
    BL = BORDER_MASKS .. "espresso-studio-v13-corner-bl.tga",
    BR = BORDER_MASKS .. "espresso-studio-v13-corner-br.tga",
}
Skin.ESPRESSO_CORNERS = ESPRESSO_CORNER_FILES
local ESPRESSO_KEYSTONE_FILES = ESPRESSO_CORNER_FILES
local ESPRESSO_PLAQUE_L = BORDER_MASKS .. "espresso-studio-v4-plaque-left.tga"
local ESPRESSO_PLAQUE_M = BORDER_MASKS .. "espresso-studio-v4-plaque-mid.tga"
local ESPRESSO_PLAQUE_R = BORDER_MASKS .. "espresso-studio-v4-plaque-right.tga"
local ESPRESSO_SLOT_WELL = BORDER_MASKS .. "espresso-studio-v6-slot-well.tga"
local ESPRESSO_SLOT_BEZEL = BORDER_MASKS .. "espresso-studio-v16-slot-bezel.tga"
local ESPRESSO_SLOT_BEZEL_NOLEFT = BORDER_MASKS .. "espresso-studio-v16-slot-bezel-noleft.tga"
local ESPRESSO_SLOT_BEZEL_NORIGHT = BORDER_MASKS .. "espresso-studio-v16-slot-bezel-noright.tga"
local CHARCOAL_SLOT_BEZEL = BORDER_MASKS .. "charcoal-studio-v1-slot-bezel.tga"
local CHARCOAL_SLOT_BEZEL_NOLEFT = BORDER_MASKS .. "charcoal-studio-v1-slot-bezel-noleft.tga"
local CHARCOAL_SLOT_BEZEL_NORIGHT = BORDER_MASKS .. "charcoal-studio-v1-slot-bezel-noright.tga"
local ESPRESSO_SLOT_OUTER_BLACK = BORDER_MASKS .. "espresso-studio-v8-slot-outer-black.tga"
Skin.ESPRESSO_BAR_CORNERS = {
    TL = BORDER_MASKS .. "espresso-studio-v13-bar-corner-tl.tga",
    TR = BORDER_MASKS .. "espresso-studio-v13-bar-corner-tr.tga",
    BL = BORDER_MASKS .. "espresso-studio-v13-bar-corner-bl.tga",
    BR = BORDER_MASKS .. "espresso-studio-v13-bar-corner-br.tga",
}
Skin.ESPRESSO_ICON_RIM = BORDER_MASKS .. "espresso-studio-v6-icon-rim.tga"
Skin.ESPRESSO_WOOD_BED = BORDER_MASKS .. "espresso-studio-v7-wood-bed.tga"
Skin.ESPRESSO_CRADLE_L = BORDER_MASKS .. "espresso-studio-v2-cradle-end-l.tga"
Skin.ESPRESSO_CRADLE_R = BORDER_MASKS .. "espresso-studio-v2-cradle-end-r.tga"
Skin.ESPRESSO_CRADLE_TOP = BORDER_MASKS .. "espresso-studio-v7-cradle-top.tga"
Skin.ESPRESSO_CRADLE_BOT = BORDER_MASKS .. "espresso-studio-v7-cradle-bot.tga"
Skin.ESPRESSO_CRADLE_LEFT = BORDER_MASKS .. "espresso-studio-v7-cradle-left.tga"
Skin.ESPRESSO_CRADLE_RIGHT = BORDER_MASKS .. "espresso-studio-v7-cradle-right.tga"
Skin.ESPRESSO_BAR_FILE = "Interface\\AddOns\\" .. addonName .. "\\media\\textures\\bar-espresso.tga"
Skin.ESPRESSO_MEDIA = {
    ring = BORDER_MASKS .. "espresso-studio-v2-map-ring.tga",
    crumb = BORDER_MASKS .. "espresso-studio-v2-crumb.tga",
    compass = BORDER_MASKS .. "espresso-studio-v1-icon-compass.tga",
    map = BORDER_MASKS .. "espresso-studio-v1-icon-map.tga",
    lock = BORDER_MASKS .. "espresso-studio-v1-icon-lock.tga",
    unlock = BORDER_MASKS .. "espresso-studio-v1-icon-unlock.tga",
    gear = BORDER_MASKS .. "espresso-studio-v1-icon-gear.tga",
    chevronR = BORDER_MASKS .. "espresso-studio-v1-icon-chevron-r.tga",
    chevronL = BORDER_MASKS .. "espresso-studio-v1-icon-chevron-l.tga",
    crumbSep = BORDER_MASKS .. "espresso-studio-v1-icon-crumb-sep.tga",
}
local function applySurfaceFill(texture, alpha)
    if PANEL_GRAIN then
        local panelTex = MATERIAL == "charcoal" and CHARCOAL_PANEL_FILE
            or (MATERIAL == "espresso" and ESPRESSO_PANEL_FILE or WOOD_PANEL_FILE)
        texture:SetTexture(panelTex)
        texture:SetTexCoord(0, 1, 0, 1)
        texture:SetVertexColor(math.min(1, PANEL_R * 1.65), math.min(1, PANEL_G * 1.65), math.min(1, PANEL_B * 1.65), alpha)
    else
        texture:SetColorTexture(PANEL_R, PANEL_G, PANEL_B, alpha)
        texture:SetVertexColor(1, 1, 1, 1)
    end
end
local function applySlotWell(texture)
    slotWellTextures[texture] = true
    if IS_STUDIO then
        texture:SetTexture(ESPRESSO_SLOT_WELL)
        texture:SetTexCoord(0, 1, 0, 1)
        texture:SetVertexColor(1, 1, 1, 0.96)
    else
        applySurfaceFill(texture, PANEL_ALPHA)
    end
end
local function paintFill(texture, chat)
    fills[texture] = chat and "chat" or true
    local alpha = chat and tonumber(Skin:ChatSetting("fillAlpha")) or PANEL_ALPHA
    applySurfaceFill(texture, alpha)
end
-- For fills owned by other files. PaintFill records a long-lived texture so
-- ApplyTheme repaints it; PaintPooledFill paints transient pooled regions.
function Skin:FillColor() return PANEL_R, PANEL_G, PANEL_B, PANEL_ALPHA end
function Skin:PaintFill(texture) paintFill(texture) end
function Skin:PaintPooledFill(texture, alphaOverride)
    applySurfaceFill(texture, alphaOverride or PANEL_ALPHA)
end
Skin.material = MATERIAL
Skin.isStudio = IS_STUDIO
Skin.panelGrain = PANEL_GRAIN
local BORDER_ATLAS = "UI-Character-Info-GearSlot"
local WHITE = [[Interface\Buttons\WHITE8X8]]
-- Exact client atlas:55x55 logical units (110x110 raw). The painted rim runs
-- from4.5 to9; the outer black shadow is omitted.13-unit caps retain the diamonds.
local styles = {
    dialog = { edge = 13, offset = 5 },
    unit = { edge = 13, offset = 12 },
    tooltip = { edge = 13, offset = 9 },
    compact = { edge = 13, offset = 5 },
    minimap = { edge = 13, offset = 5, contentFit = true },
    inner = { edge = 5, offset = 1 },
    icon = { edge = 13, offset = 0, paintFit = true },
    row = { edge = 13, offset = 0, contentFit = true },
    actionbar = { edge = 13, offset = 5 },
    petbar = { edge = 13, offset = 5 },
}
Skin.styles = styles

function Skin:TintChrome(texture, enabled)
    if not texture then return end
    local _, _, _, alpha = texture:GetVertexColor()
    local shade = enabled == false and 0.50 or 1
    tinted[texture] = enabled ~= false
    local isCustomAtlas = rimSlices[texture] ~= nil and MATERIAL ~= "gear"
    if texture.SetDesaturated then texture:SetDesaturated(not isCustomAtlas) end
    if isCustomAtlas then
        texture:SetVertexColor(ATLAS_R * shade, ATLAS_G * shade, ATLAS_B * shade, alpha)
    else
        texture:SetVertexColor(BORDER_R * shade, BORDER_G * shade, BORDER_B * shade, alpha)
    end
end

local function mouseTransparent(frame)
    frame:EnableMouse(false)
    if frame.EnableMouseWheel then frame:EnableMouseWheel(false) end
    frame.ignoreInLayout = true
end

local ESPRESSO_STYLE_EDGE = {
    dialog = 17,
    minimap = 17,
    compact = 17,
    tooltip = 17,
    unit = 17,
}
local function effectiveSpec(styleName, spec, border)
    spec = spec or styles[styleName or "compact"] or styles.compact
    local innerFactor = border and border.innerScaleFactor
    if not innerFactor and border and not border.isMotionProxy and border.GetScale then
        local bs = border:GetScale()
        if bs and bs > 0 and math.abs(bs - 1) > 0.001 then innerFactor = 1 / bs end
    end
    if not IS_STUDIO or (border and border.isRaisedControl) then
        if innerFactor and not spec.paintFit and not spec.contentFit then
            local baseInner = (spec.offset - spec.edge * 9 / 13) * innerFactor
            return { edge = spec.edge, offset = spec.edge * 9 / 13 + baseInner, contentFit = spec.contentFit, paintFit = spec.paintFit }
        end
        return spec
    end
    local e = ESPRESSO_STYLE_EDGE[styleName]
    if not e or spec.paintFit then return spec end
    -- Scale architectural beam outward while locking the inner fill boundary
    -- (adjusted by innerFactor so scale-normalized dialog borders never clip scaled window content).
    local offset
    if spec.contentFit then
        offset = e * 9 / 13
    else
        local baseInner = (spec.offset - spec.edge * 9 / 13) * (innerFactor or 1)
        offset = e * 9 / 13 + baseInner
    end
    return { edge = e, offset = offset, contentFit = spec.contentFit, paintFit = spec.paintFit }
end

-- Fit the visible native gold rather than the atlas's shadow margins.
function Skin:FitPanelBorder(border, frame, spec)
    local eff = effectiveSpec(border and border.styleName, spec, border)
    local offset = eff.offset
    if eff.paintFit then offset = eff.edge * 6 / 13
    elseif eff.contentFit then offset = eff.edge * 9 / 13 end
    border:ClearAllPoints()
    border:SetPoint("TOPLEFT", frame, "TOPLEFT", -offset, offset)
    border:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", offset, -offset)
    return eff.edge
end

-- Standard visual border scale on Studio themes (Espresso / Charcoal):
-- matches MinimapPanel's exact screen border & corner proportion across every
-- window (Chat, Unit Frames, Cast Bars, Quests, Damage, Bags, Drawers, Tooltips).
local lastStandardBorderScale = nil
function Skin:StandardBorderScale()
    if not IS_STUDIO then return 1 end
    local uiScale = UIParent and UIParent.GetEffectiveScale and UIParent:GetEffectiveScale() or 1
    if not (uiScale > 0) then uiScale = 1 end
    local mp = ns.MinimapPanel
    local mf = mp and mp.frame
    if mf and mf.GetEffectiveScale and mf:GetScale() and math.abs(mf:GetScale() - 1) > 0.005 then
        local s = mf:GetEffectiveScale() / uiScale
        if s > 0.50 and s < 1.25 then return s end
    end
    local editor = ns.LayoutEditor
    local rect = editor and editor.Read and editor:Read("minimap_panel")
    if rect and rect.w and editor.Metrics then
        local _, _, ux = editor:Metrics()
        local baseW = (mp and mp.width) or 174.933349609375
        if ux and ux > 0 and baseW > 50 then
            local extra = math.max(0, (17 * (9 - 2.74) / 13) - 4.5)
            local fitW = math.max(100, rect.w - 2 * extra * ux)
            local s = fitW / (ux * baseW)
            if s > 0.50 and s < 1.25 then return s end
        end
    end
    return 0.78
end

-- Keep panel borders & brass corners at one standardized visual proportion:
-- on Studio themes, every architectural panel border (dialog/compact/minimap/unit/tooltip)
-- matches MinimapPanel's exact screen scale; on non-Studio themes, dialog borders match refFrame/UIParent.
local scaleHookedHosts = setmetatable({}, weak)
function Skin:SyncPanelScale(border, refFrame)
    if not border or border.isRaisedControl or border.isChatTab or border.isMotionProxy or border.noStandardScale then return end
    local style = border.styleName
    local isStudioStyle = ESPRESSO_STYLE_EDGE[style] ~= nil
    if not isStudioStyle then return end
    local host = border.hostFrame
    if not host then return end
    if refFrame ~= nil then border.scaleRef = refFrame end
    if InCombatLockdown() and host.IsProtected and host:IsProtected() then return end
    local uiScale = (UIParent and UIParent.GetEffectiveScale and UIParent:GetEffectiveScale()) or 1
    local hostScale = host.GetEffectiveScale and host:GetEffectiveScale() or uiScale
    if not (uiScale > 0 and hostScale > 0) then return end
    local desired
    if IS_STUDIO then
        local targetScale = uiScale * self:StandardBorderScale()
        desired = math.max(0.5, math.min(3.0, targetScale / hostScale))
    elseif style == "dialog" then
        local ref = border.scaleRef
        local targetScale = (ref and ref.GetEffectiveScale and ref:GetEffectiveScale()) or uiScale
        desired = math.max(0.5, math.min(3.0, targetScale / hostScale))
    else
        desired = 1
    end
    local current = border:GetScale() or 1
    if math.abs(current - desired) > 0.001 then
        border:SetScale(desired)
        self:FitPanelBorder(border, host, styles[style])
        if border.TopLeftCorner and self.RefreshBorderEdges then self:RefreshBorderEdges(border) end
        for tex, ownerBorder in pairs(fittedFills) do
            if ownerBorder == border and border.cornerSize then
                self:FitPanelBackground(tex, border)
            end
        end
    end
end
function Skin:MatchBorderScale(frame, refFrame, style)
    if not frame then return end
    local by = self.byFrame[frame]
    local border = by and by[style or "dialog"]
    if border then self:SyncPanelScale(border, refFrame) end
end

-- Exact outer rim protrusion in effective-scale units (handles both normal and
-- standardized-scale borders across all materials).
function Skin:RimOuterPixels(frame, style)
    local name = style or "compact"
    local border = frame and self.byFrame[frame] and self.byFrame[frame][name]
    local eff = effectiveSpec(name, styles[name] or styles.compact, border)
    local edgeOuter = MATERIAL == "gear" and 4.5 or (IS_STUDIO and 2.74 or 3.15)
    local outerLocal
    if eff.paintFit then outerLocal = eff.edge * (6 - edgeOuter) / 13
    elseif eff.contentFit then outerLocal = eff.edge * (9 - edgeOuter) / 13
    else outerLocal = math.max(0, eff.offset - eff.edge * edgeOuter / 13) end
    local effScale = (border and border.GetEffectiveScale and border:GetEffectiveScale())
        or (frame and frame.GetEffectiveScale and frame:GetEffectiveScale()) or 1
    return outerLocal * effScale
end

-- Solid painted rim width extending outside a scale-1.0 host frame for the active material.
-- On Studio themes, non-minimap styles reflect the Minimap-standardized border scale so
-- Chat, UnitFrames, StackedGap, and auras stay 0.0px flush; minimap keeps local units so
-- MinimapPanel's inward footprint calculation stays stable with zero feedback loop.
function Skin:RimOuterWidth(style)
    local name = style or "compact"
    local edgeOuter = MATERIAL == "gear" and 4.5 or (IS_STUDIO and 2.74 or 3.15)
    if IS_STUDIO and name ~= "minimap" then
        local baseSpec = styles[name] or styles.compact
        local e = ESPRESSO_STYLE_EDGE[name]
        if e and not baseSpec.paintFit then
            local beamOut = e * (9 - edgeOuter) / 13 * self:StandardBorderScale()
            if baseSpec.contentFit then return beamOut end
            local baseInner = baseSpec.offset - baseSpec.edge * 9 / 13
            return math.max(0, baseInner + beamOut)
        end
    end
    local spec = effectiveSpec(name, styles[name] or styles.compact)
    if spec.paintFit then return spec.edge * (6 - edgeOuter) / 13
    elseif spec.contentFit then return spec.edge * (9 - edgeOuter) / 13 end
    return math.max(0, spec.offset - spec.edge * edgeOuter / 13)
end

function Skin:StackedGap(bottomStyle, topStyle)
    if MATERIAL == "gear" then return 0 end
    return self:RimOuterWidth(bottomStyle or "compact") + self:RimOuterWidth(topStyle or "compact")
end

-- Minimum width/height a DrawerMotion unfold/retract proxy needs so opposite
-- corner caps never invert. On Espresso, keystone corners crop cleanly via
-- SetTexCoord so drawers can unzip right out of the 0px flush seam.
function Skin:MinProxyExtent(style)
    if IS_STUDIO then return 6 end
    local name = style or "dialog"
    local eff = effectiveSpec(name, styles[name] or styles.dialog)
    local offset = eff.contentFit and (eff.edge * 9 / 13) or eff.offset
    return math.max(16, math.ceil(eff.edge * 2 - offset * 2 + 4))
end

-- Editor bounds use the painted gold, excluding the atlas's empty halo.
-- Only inspect panels belonging to the explicit moving control, never arbitrary
-- child frames (detached bars and aura containers can have independent anchors).
function Skin:VisitLayoutBorders(frame, visit)
    local function panels(root)
        for _, border in pairs(root and self.byFrame[root] or {}) do
            if border:IsShown() then
                if border.rawViews then visit(border, border:GetWidth()*2/55, border:GetHeight()*2/55)
                elseif border.cornerSize then visit(border, border.cornerSize*2/13, border.cornerSize*2/13) end
            end
        end
    end
    panels(frame)
    -- These explicit native children move with their sheet. Their raised
    -- portrait/title plates can extend beyond the main window's rectangle.
    local owner = frame == WorldMapFrame and frame.BorderFrame or frame
    if owner ~= frame then panels(owner) end
    panels(owner and owner.PortraitContainer)
    panels(owner and self.titlePlates[owner])
    if frame == GameMenuFrame then panels(frame.Header) end
    if frame == CharacterFrame then
        if ns.CharacterDock and ns.CharacterDock.GetSplitShells then
            local ls, rs = ns.CharacterDock:GetSplitShells()
            if ls and ls:IsVisible() then panels(ls) end
            if rs and rs:IsVisible() then panels(rs) end
        end
        for _, tab in ipairs(frame.ModeTabs and frame.ModeTabs.Tabs or {}) do
            if tab:IsVisible() then
                visit(tab, 0, 0)
                -- Native contoured side tabs are tinted in place, with no
                -- registered rectangular panel. Include their visible chrome.
                for _, key in ipairs({"Background", "SelectedTexture", "TabGlow", "HighlightTexture"}) do
                    local art = tab[key]
                    if art and art:IsShown() and art:GetAlpha() > 0 then visit(art, 0, 0) end
                end
            end
        end
    end
end

function Skin:FitPanelBackground(texture, border)
    fittedFills[texture] = border
    local parentScale = texture:GetParent():GetEffectiveScale()
    -- The fill and every corner/edge share the exact nine-unit inner boundary.
    -- Independent ceil rounding opens a subpixel seam against the corner pieces.
    local inset = border.cornerSize * 9 / 13 * border:GetEffectiveScale() / parentScale
    if texture.SetSnapToPixelGrid then
        texture:SetSnapToPixelGrid(false);texture:SetTexelSnappingBias(0)
    end
    if texture.SetRoundLayoutToNearestPixel then texture:SetRoundLayoutToNearestPixel(false) end
    texture:ClearAllPoints()
    texture:SetPoint("TOPLEFT", border, "TOPLEFT", inset, -inset)
    texture:SetPoint("BOTTOMRIGHT", border, "BOTTOMRIGHT", -inset, inset)
end

-- The native gear atlas never changes in a session; custom wood/iron atlases
-- use full [0..1] UV space over the identical 55x55 virtual grid so ApplyTheme
-- can swap every rim live across the whole UI without reloading.
local atlasFile, atlasLeft, atlasTop, atlasDX, atlasDY
local CUSTOM_ATLASES = {
    wood = WOOD_ATLAS_FILE,
    espresso = ESPRESSO_ATLAS_FILE,
    charcoal = CHARCOAL_ATLAS_FILE,
    burgundy = ESPRESSO_ATLAS_FILE,
    iron = IRON_ATLAS_FILE,
    ranger = RANGER_ATLAS_FILE,
}
local function applyAtlasSlice(texture, x1, y1, x2, y2, isInner, isDivider)
    local customFile = CUSTOM_ATLASES[MATERIAL]
    if customFile then
        texture:SetTexture(customFile)
        local inv = 1 / 55
        -- For custom atlases, sample the sculpted inner brass/wood bevel crest
        -- for thin inner outlines (46.0..46.68 machined antique brass on espresso,
        -- 47.0..48.2 on timber/iron) and full timber cross-section (3.15..9.0) for dividers.
        local sx1, sy1, sx2, sy2 = x1, y1, x2, y2
        if isInner then
            local a, b = IS_STUDIO and 46.0 or 47.0, IS_STUDIO and 46.68 or 48.2
            if sy1 == 49 and sy2 == 50 then sy1, sy2 = a, b
            elseif sx1 == 49 and sx2 == 50 then sx1, sx2 = a, b end
        elseif isDivider then
            if sy1 == 4.5 and sy2 == 9 then sy1, sy2 = 3.15, 9.0
            elseif sx1 == 4.5 and sx2 == 9 then sx1, sx2 = 3.15, 9.0 end
        end
        texture:SetTexCoord(sx1 * inv, sx2 * inv, sy1 * inv, sy2 * inv)
        if isInner then
            if texture.SetDesaturated then texture:SetDesaturated(false) end
            texture:SetVertexColor(unpack(Skin.innerBorderColor))
        else
            Skin:TintChrome(texture)
        end
        return
    end
    if not atlasFile then
        local info = C_Texture.GetAtlasInfo(BORDER_ATLAS)
        if not info then return end
        atlasLeft, atlasTop = info.leftTexCoord, info.topTexCoord
        atlasDX = (info.rightTexCoord - atlasLeft) / 55
        atlasDY = (info.bottomTexCoord - atlasTop) / 55
        atlasFile = info.file
    end
    texture:SetTexture(atlasFile)
    local left, top, dx, dy = atlasLeft, atlasTop, atlasDX, atlasDY
    texture:SetTexCoord(left + x1 * dx, left + x2 * dx, top + y1 * dy, top + y2 * dy)
    if isInner then
        if texture.SetDesaturated then texture:SetDesaturated(true) end
        texture:SetVertexColor(unpack(Skin.innerBorderColor))
    else
        Skin:TintChrome(texture)
    end
end
local function atlasSlice(texture, x1, y1, x2, y2, isInner, isDivider)
    rimSlices[texture] = { x1, y1, x2, y2, isInner and true or false, isDivider and true or false }
    applyAtlasSlice(texture, x1, y1, x2, y2, isInner, isDivider)
end
local function applyMaskTexture(mask, nativePath)
    gearMasks[mask] = nativePath
    if MATERIAL == "gear" then
        mask:SetTexture(nativePath, "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
    else
        -- Custom wood/iron atlases carry their own clean alpha corners.
        mask:SetTexture(WHITE, "CLAMPTOWHITE", "CLAMPTOWHITE")
    end
end

local CORNER_HARDWARE_SIZE = {
    dialog = 25,
    minimap = 25,
    compact = 25,
    unit = 25,
    tooltip = 22,
}
local CORNER_HARDWARE_ANCHORS = {
    { key = "TL", point = "TOPLEFT",     sx =  1, sy = -1 },
    { key = "TR", point = "TOPRIGHT",    sx = -1, sy = -1 },
    { key = "BL", point = "BOTTOMLEFT",  sx =  1, sy =  1 },
    { key = "BR", point = "BOTTOMRIGHT", sx = -1, sy =  1 },
}
local SIDE_EDGE_VCUT = 0.28
local SIDE_EDGE_MID_V1 = 0.30
local SIDE_EDGE_MID_V2 = 0.50
local function updateCornerHardware(border)
    if not border then return end
    local sz = CORNER_HARDWARE_SIZE[border.styleName]
    local show = IS_STUDIO and sz ~= nil
        and not border.isChatTab and not border.isTitlePlate and not border.noCornerHardware
    if not show then
        if border.cornerHost then border.cornerHost:Hide() end
        if border.espressoCorners then
            for _, tex in pairs(border.espressoCorners) do tex:Hide() end
        end
        if border.espressoSideEdges then
            for _, tex in pairs(border.espressoSideEdges) do tex:Hide() end
        end
        return
    end
    -- Unit frames wear full 25u Chat-matched inlaid corners on Player/Target while
    -- shorter Pet/TargetTarget frames clamp cleanly so vertical clasps leave crisp wood between them.
    if border.styleName == "unit" then
        local w, h = border:GetWidth() or 0, border:GetHeight() or 0
        if w > 10 and h > 10 then
            sz = math.min(sz, math.max(20, math.floor(math.min(w, h) * 0.44)))
        end
        if not border._sqUnitCornerHook then
            border._sqUnitCornerHook = true
            border:HookScript("OnSizeChanged", function(self) updateCornerHardware(self) end)
        end
    end
    -- Mount flush-inlaid brass corner hardware on a dedicated child host ABOVE TopLeftCorner
    -- wood miters & edges, strictly INSIDE beamOuter (0.0px overhang past outer black line!).
    local cornerHost = border.cornerHost
    if not cornerHost then
        cornerHost = CreateFrame("Frame", nil, border)
        mouseTransparent(cornerHost)
        cornerHost:SetAllPoints(border)
        border.cornerHost = cornerHost
    end
    cornerHost:SetFrameLevel(border:GetFrameLevel() + 4)
    local cSize = border.cornerSize or 13
    local beamOuter = cSize * 2.74 / 13
    local inset = beamOuter
    if border.isMotionProxy then
        cornerHost:Hide()
    else
        cornerHost:Show()
    end
    -- Short horizontal bars (e.g. cast bars) lack vertical room for four separate
    -- corners without clipping; fuse top & bottom corners into one continuous
    -- brushed-brass C-bracket edge on each side (left & right).
    if border.sideEdgeHardware then
        if border.espressoCorners then
            for _, tex in pairs(border.espressoCorners) do tex:Hide() end
        end
        local edges = border.espressoSideEdges
        if not edges then
            edges = {}
            local files = {
                LT = ESPRESSO_CORNER_FILES.TL,
                LM = ESPRESSO_CORNER_FILES.TL,
                LB = ESPRESSO_CORNER_FILES.BL,
                RT = ESPRESSO_CORNER_FILES.TR,
                RM = ESPRESSO_CORNER_FILES.TR,
                RB = ESPRESSO_CORNER_FILES.BR,
            }
            for key, file in pairs(files) do
                local tex = cornerHost:CreateTexture(nil, "OVERLAY", nil, 6)
                tex:SetTexture(file)
                tex:SetSnapToPixelGrid(false); tex:SetTexelSnappingBias(0)
                tex:SetVertexColor(1, 1, 1, 1)
                edges[key] = tex
            end
            border.espressoSideEdges = edges
        end
        local bh = border:GetHeight() or 0
        local visH = bh - 2 * inset
        local vCut = SIDE_EDGE_VCUT
        if visH > 2 and visH < sz * vCut * 2 then
            vCut = math.max(0.05, (visH * 0.5) / sz)
        end
        local capH = sz * vCut
        local showMid = not (visH > 2 and visH <= capH * 2 + 0.1)
        local function placeSide(topTex, midTex, botTex, side, sx, hidden)
            if hidden then
                topTex:SetAlpha(0); topTex:Hide()
                midTex:SetAlpha(0); midTex:Hide()
                botTex:SetAlpha(0); botTex:Hide()
                return
            end
            topTex:ClearAllPoints()
            topTex:SetTexCoord(0, 1, 0, vCut)
            topTex:SetSize(sz, capH)
            topTex:SetPoint("TOP" .. side, cornerHost, "TOP" .. side, sx * inset, -inset)
            topTex:SetAlpha(1)
            topTex:Show()

            botTex:ClearAllPoints()
            botTex:SetTexCoord(0, 1, 1 - vCut, 1)
            botTex:SetSize(sz, capH)
            botTex:SetPoint("BOTTOM" .. side, cornerHost, "BOTTOM" .. side, sx * inset, inset)
            botTex:SetAlpha(1)
            botTex:Show()

            midTex:ClearAllPoints()
            midTex:SetTexCoord(0, 1, SIDE_EDGE_MID_V1, SIDE_EDGE_MID_V2)
            midTex:SetPoint("TOPLEFT", topTex, "BOTTOMLEFT", 0, 0)
            midTex:SetPoint("BOTTOMRIGHT", botTex, "TOPRIGHT", 0, 0)
            midTex:SetAlpha(1)
            midTex:SetShown(showMid)
        end
        placeSide(edges.LT, edges.LM, edges.LB, "LEFT", 1, border.omitLeft or border.isMotionProxy)
        placeSide(edges.RT, edges.RM, edges.RB, "RIGHT", -1, border.omitRightCorners or border.isMotionProxy)
        return
    end
    if border.espressoSideEdges then
        for _, tex in pairs(border.espressoSideEdges) do tex:Hide() end
    end
    local corners = border.espressoCorners
    if not corners then
        corners = {}
        for _, spec in ipairs(CORNER_HARDWARE_ANCHORS) do
            local tex = cornerHost:CreateTexture(nil, "OVERLAY", nil, 6)
            tex:SetTexture(ESPRESSO_CORNER_FILES[spec.key])
            tex:SetSnapToPixelGrid(false); tex:SetTexelSnappingBias(0)
            tex:SetVertexColor(1, 1, 1, 1)
            corners[spec.key] = tex
        end
        border.espressoCorners = corners
    end
    for _, spec in ipairs(CORNER_HARDWARE_ANCHORS) do
        local tex = corners[spec.key]
        local hideLeft = border.omitLeft and (spec.key == "TL" or spec.key == "BL")
        local hideRight = border.omitRightCorners and (spec.key == "TR" or spec.key == "BR")
        if hideLeft or hideRight or border.isMotionProxy then
            tex:SetAlpha(0)
            tex:Hide()
        else
            tex:ClearAllPoints()
            tex:SetSize(sz, sz)
            tex:SetPoint(spec.point, cornerHost, spec.point, spec.sx * inset, spec.sy * inset)
            tex:SetAlpha(1)
            tex:Show()
        end
    end
end

-- Smoothly reveal/hide overhanging 3D brass clasps on transient slide proxies
-- only once the unfolding drawer is tall/wide enough to seat them without colliding.
function Skin:SyncProxyCorners(border, extent)
    if not (border and border.espressoCorners) then return end
    if border.keystoneHost then
        for _, tex in pairs(border.espressoCorners) do tex:Hide() end
        return
    end
    local sz = CORNER_HARDWARE_SIZE[border.styleName] or 30
    local minClear = sz * 1.45
    local alpha = 0
    if extent and extent > minClear then
        alpha = math.min(1, (extent - minClear) / math.max(18, sz * 1.1))
    end
    for key, tex in pairs(border.espressoCorners) do
        local hideLeft = border.omitLeft and (key == "TL" or key == "BL")
        local hideRight = border.omitRightCorners and (key == "TR" or key == "BR")
        if hideLeft or hideRight or alpha <= 0.01 then
            tex:Hide()
        else
            tex:SetAlpha(alpha)
            tex:Show()
        end
    end
end

local function clamp01(x) return x < 0 and 0 or (x > 1 and 1 or x) end
local function smoothStep(a, b, x)
    local t = clamp01((x - a) / math.max(0.0001, b - a))
    return t * t * (3 - 2 * t)
end

local function ensureKeystoneHost(border)
    if border.keystoneHost then return border.keystoneHost end
    local host = CreateFrame("Frame", nil, border)
    mouseTransparent(host)
    host:SetAllPoints(border)
    host:SetFrameLevel(border:GetFrameLevel() + 6)
    local rails = {}
    for _, key in ipairs({ "top", "bottom", "left", "right" }) do
        local r = host:CreateTexture(nil, "OVERLAY", nil, 2)
        r:SetColorTexture(0.03, 0.03, 0.03, 1)
        r:SetSnapToPixelGrid(false); r:SetTexelSnappingBias(0)
        rails[key] = r
    end
    local corners = {}
    for _, spec in ipairs(CORNER_HARDWARE_ANCHORS) do
        local tex = host:CreateTexture(nil, "OVERLAY", nil, 6)
        tex:SetTexture(ESPRESSO_KEYSTONE_FILES[spec.key])
        tex:SetSnapToPixelGrid(false); tex:SetTexelSnappingBias(0)
        tex:SetVertexColor(1, 1, 1, 1)
        corners[spec.key] = tex
    end
    host.rails = rails
    host.corners = corners
    border.keystoneHost = host
    return host
end

local function setCapAlpha(cap, alpha)
    if not cap then return end
    if alpha <= 0.005 then
        cap:SetAlpha(0)
        cap:Hide()
    else
        cap:SetAlpha(alpha)
        cap:Show()
    end
end

-- Keystone architectural draw-out choreography for Espresso drawers:
--   Stage 1 (0.00..0.14): 4 hollow satin-brass keystone corners emerge FIRST
--                         out of the flush dock seam (SetTexCoord-cropped while
--                         tight so opposite corners unzip without colliding).
--   Stage 2 (0.10..0.48): Outer matte-black anodized perimeter line traces out
--                         from the anchor edge between the brass keystones.
--   Stage 3 (0.26..0.86): Hand-painted espresso wood beams & dark obsidian fill
--                         sweep out from the bottom/anchor edge into the black
--                         frame and brass keystones.
-- Plays in exact reverse when closing (u: 1 -> 0). Non-Espresso themes bypass
-- cleanly with zero changes.
function Skin:SyncKeystoneMotion(proxy, fill, border, direction, u)
    if not border then return false end
    if not IS_STUDIO then
        if border.keystoneHost then border.keystoneHost:Hide() end
        for _, k in ipairs({ "TopLeftCorner", "TopRightCorner", "BottomLeftCorner", "BottomRightCorner",
            "TopEdge", "BottomEdge", "LeftEdge", "RightEdge" }) do
            if border[k] then border[k]:SetAlpha(1); border[k]:Show() end
        end
        if fill then fill:SetAlpha(1); self:FitPanelBackground(fill, border) end
        return false
    end

    u = clamp01(u or 0)
    local host = ensureKeystoneHost(border)
    host:SetFrameLevel(border:GetFrameLevel() + 6)
    host:Show()
    if border.espressoCorners then
        for _, tex in pairs(border.espressoCorners) do tex:Hide() end
    end

    local cSize = border.cornerSize or 17
    local effSpec = effectiveSpec(border.styleName, styles[border.styleName or "compact"] or styles.compact, border)
    local bOffset = effSpec.paintFit and (cSize * 6 / 13) or (effSpec.contentFit and (cSize * 9 / 13) or effSpec.offset)
    local sz = CORNER_HARDWARE_SIZE[border.styleName] or 25
    local beamOuter = cSize * 2.74 / 13
    local edgeOuter = cSize * 2.66 / 13
    local thick = cSize * 6.34 / 13
    local inset = beamOuter
    local pw = proxy and proxy:GetWidth() or 0
    local ph = proxy and proxy:GetHeight() or 0
    local bw = (pw > 1) and (pw + 2 * bOffset) or math.max(1, border:GetWidth() or 1)
    local bh = (ph > 1) and (ph + 2 * bOffset) or math.max(1, border:GetHeight() or 1)
    local dir = (direction == "left" or direction == "right") and direction or "up"
    local sideways = dir == "left" or dir == "right"

    -- Stage 1: Flush-inlaid brass keystone corners come out FIRST strictly inside beamOuter (0.0px overhang!)
    local cornerA = smoothStep(0.00, 0.12, u)
    local spanAxis = sideways and bw or bh
    local maxCornerAxis = math.max(2, math.min(sz, (spanAxis - 2 * inset) * 0.5))
    local frac = clamp01(maxCornerAxis / sz)
    for _, spec in ipairs(CORNER_HARDWARE_ANCHORS) do
        local tex = host.corners[spec.key]
        local hideLeft = border.omitLeft and (spec.key == "TL" or spec.key == "BL")
        local hideRight = border.omitRightCorners and (spec.key == "TR" or spec.key == "BR")
        if hideLeft or hideRight or cornerA <= 0.005 then
            tex:Hide()
        else
            tex:ClearAllPoints()
            if sideways then
                local w = sz * frac
                tex:SetSize(w, sz)
                if spec.sx > 0 then tex:SetTexCoord(0, frac, 0, 1) else tex:SetTexCoord(1 - frac, 1, 0, 1) end
            else
                local h = sz * frac
                tex:SetSize(sz, h)
                if spec.sy < 0 then tex:SetTexCoord(0, 1, 0, frac) else tex:SetTexCoord(0, 1, 1 - frac, 1) end
            end
            tex:SetPoint(spec.point, border, spec.point, spec.sx * inset, spec.sy * inset)
            tex:SetAlpha(cornerA)
            tex:Show()
        end
    end

    -- Stage 2: Matte-black anodized wireframe rails trace out next strictly along beamOuter
    local railW = math.max(1.8, cSize * 1.15 / 13)
    local railFadeOut = 1 - smoothStep(0.56, 0.72, u) -- seamlessly merges into beams before content fades in
    local anchorRailA = smoothStep(0.06, 0.18, u) * railFadeOut
    local sideRailA   = smoothStep(0.10, 0.22, u) * railFadeOut
    local sideRailG   = smoothStep(0.10, 0.40, u)
    local leadRailA   = smoothStep(0.22, 0.40, u) * railFadeOut
    local rLeft, rRight = beamOuter, beamOuter
    local rTop, rBot = beamOuter, beamOuter
    local spanX = math.max(1, bw - rLeft - rRight)
    local spanY = math.max(1, bh - rTop - rBot)
    local rails = host.rails

    local function placeRail(tex, alpha, pt, rx, ry, w, h)
        if alpha <= 0.005 or w <= 0.4 or h <= 0.4 then tex:Hide(); return end
        tex:ClearAllPoints()
        tex:SetPoint(pt, border, pt, rx, ry)
        tex:SetSize(w, h)
        tex:SetAlpha(alpha)
        tex:Show()
    end

    if dir == "up" then
        placeRail(rails.bottom, anchorRailA, "BOTTOMLEFT", rLeft, rBot, spanX, railW)
        placeRail(rails.left,   sideRailA,   "BOTTOMLEFT", rLeft, rBot, railW, spanY * sideRailG)
        placeRail(rails.right,  sideRailA,   "BOTTOMRIGHT", -rRight, rBot, railW, spanY * sideRailG)
        placeRail(rails.top,    leadRailA,   "TOPLEFT",    rLeft, -rTop, spanX, railW)
    elseif dir == "left" then
        placeRail(rails.right,  anchorRailA, "TOPRIGHT",   -rRight, -rTop, railW, spanY)
        placeRail(rails.top,    sideRailA,   "TOPRIGHT",   -rRight, -rTop, spanX * sideRailG, railW)
        placeRail(rails.bottom, sideRailA,   "BOTTOMRIGHT", -rRight, rBot, spanX * sideRailG, railW)
        placeRail(rails.left,   leadRailA,   "TOPLEFT",    rLeft, -rTop, railW, spanY)
    else -- "right"
        placeRail(rails.left,   anchorRailA, "TOPLEFT",    rLeft, -rTop, railW, spanY)
        placeRail(rails.top,    sideRailA,   "TOPLEFT",    rLeft, -rTop, spanX * sideRailG, railW)
        placeRail(rails.bottom, sideRailA,   "BOTTOMLEFT", rLeft, rBot, spanX * sideRailG, railW)
        placeRail(rails.right,  leadRailA,   "TOPRIGHT",   -rRight, -rTop, railW, spanY)
    end

    -- Stage 3: Beams & dark panel fill finish sweeping cleanly before content cross-fades in
    local woodBaseA = smoothStep(0.16, 0.34, u)
    local woodSideA = smoothStep(0.18, 0.36, u)
    local woodSweep = smoothStep(0.20, 0.66, u)
    local woodLeadA = smoothStep(0.46, 0.72, u)
    local fillA     = smoothStep(0.20, 0.48, u)
    local fillSweep = smoothStep(0.22, 0.70, u)

    local tl, tr, bl, br = border.TopLeftCorner, border.TopRightCorner, border.BottomLeftCorner, border.BottomRightCorner
    local topE, botE, leftE, rightE = border.TopEdge, border.BottomEdge, border.LeftEdge, border.RightEdge
    local inv = 1 / 55
    local midSpanY = math.max(0, bh - 2 * cSize)
    local midSpanX = math.max(0, bw - 2 * cSize)

    local function sweepVertEdge(tex, isLeft, fromBottom, alpha, sweep)
        if not tex then return end
        local h = midSpanY * sweep
        if alpha <= 0.005 or h <= 0.4 then tex:Hide(); return end
        local u1, u2 = (isLeft and 2.66 or 46.0) * inv, (isLeft and 9.0 or 52.34) * inv
        local vSpan = (42.0 - 13.0) * inv * sweep
        if fromBottom then
            tex:SetTexCoord(u1, u2, 42.0 * inv - vSpan, 42.0 * inv)
            tex:ClearAllPoints()
            tex:SetSize(thick, h)
            tex:SetPoint(isLeft and "BOTTOMLEFT" or "BOTTOMRIGHT", isLeft and bl or br,
                isLeft and "TOPLEFT" or "TOPRIGHT", isLeft and edgeOuter or -edgeOuter, 0)
        else
            tex:SetTexCoord(u1, u2, 13.0 * inv, 13.0 * inv + vSpan)
            tex:ClearAllPoints()
            tex:SetSize(thick, h)
            tex:SetPoint(isLeft and "TOPLEFT" or "TOPRIGHT", isLeft and tl or tr,
                isLeft and "BOTTOMLEFT" or "BOTTOMRIGHT", isLeft and edgeOuter or -edgeOuter, 0)
        end
        tex:SetAlpha(alpha)
        tex:Show()
    end

    local function sweepHorizEdge(tex, isTop, fromRight, alpha, sweep)
        if not tex then return end
        local w = midSpanX * sweep
        if alpha <= 0.005 or w <= 0.4 then tex:Hide(); return end
        local v1, v2 = (isTop and 2.66 or 46.0) * inv, (isTop and 9.0 or 52.34) * inv
        local uSpan = (42.0 - 13.0) * inv * sweep
        if fromRight then
            tex:SetTexCoord(42.0 * inv - uSpan, 42.0 * inv, v1, v2)
            tex:ClearAllPoints()
            tex:SetSize(w, thick)
            tex:SetPoint(isTop and "TOPRIGHT" or "BOTTOMRIGHT", isTop and tr or br,
                isTop and "TOPLEFT" or "BOTTOMLEFT", 0, isTop and -edgeOuter or edgeOuter)
        else
            tex:SetTexCoord(13.0 * inv, 13.0 * inv + uSpan, v1, v2)
            tex:ClearAllPoints()
            tex:SetSize(w, thick)
            tex:SetPoint(isTop and "TOPLEFT" or "BOTTOMLEFT", isTop and tl or bl,
                isTop and "TOPRIGHT" or "BOTTOMRIGHT", 0, isTop and -edgeOuter or edgeOuter)
        end
        tex:SetAlpha(alpha)
        tex:Show()
    end

    local function fullEdge(tex, isHoriz, alpha)
        if not tex then return end
        if alpha <= 0.005 or (isHoriz and midSpanX <= 0.4) or (not isHoriz and midSpanY <= 0.4) then
            tex:Hide(); return
        end
        if isHoriz then
            local isTop = tex == topE
            tex:SetTexCoord(13.0 * inv, 42.0 * inv, (isTop and 2.66 or 46.0) * inv, (isTop and 9.0 or 52.34) * inv)
            tex:ClearAllPoints()
            tex:SetHeight(thick)
            local y = isTop and -edgeOuter or edgeOuter
            tex:SetPoint((isTop and "TOP" or "BOTTOM") .. "LEFT", isTop and tl or bl, (isTop and "TOP" or "BOTTOM") .. "RIGHT", 0, y)
            tex:SetPoint((isTop and "TOP" or "BOTTOM") .. "RIGHT", isTop and tr or br, (isTop and "TOP" or "BOTTOM") .. "LEFT", 0, y)
        else
            local isLeft = tex == leftE
            tex:SetTexCoord((isLeft and 2.66 or 46.0) * inv, (isLeft and 9.0 or 52.34) * inv, 13.0 * inv, 42.0 * inv)
            tex:ClearAllPoints()
            tex:SetWidth(thick)
            local x = isLeft and edgeOuter or -edgeOuter
            tex:SetPoint("TOP" .. (isLeft and "LEFT" or "RIGHT"), isLeft and tl or tr, "BOTTOM" .. (isLeft and "LEFT" or "RIGHT"), x, 0)
            tex:SetPoint("BOTTOM" .. (isLeft and "LEFT" or "RIGHT"), isLeft and bl or br, "TOP" .. (isLeft and "LEFT" or "RIGHT"), x, 0)
        end
        tex:SetAlpha(alpha)
        tex:Show()
    end

    -- Hide wood corner caps until the border is tall/wide enough that opposite wood miters don't cross!
    local capRoom = smoothStep(cSize * 1.45, cSize * 2.0, spanAxis)
    if dir == "up" then
        setCapAlpha(bl, woodBaseA * capRoom); setCapAlpha(br, woodBaseA * capRoom)
        setCapAlpha(tl, woodLeadA * capRoom); setCapAlpha(tr, woodLeadA * capRoom)
        fullEdge(botE, true, woodBaseA)
        sweepVertEdge(leftE,  true,  true, woodSideA, woodSweep)
        sweepVertEdge(rightE, false, true, woodSideA, woodSweep)
        fullEdge(topE, true, woodLeadA)
    elseif dir == "left" then
        setCapAlpha(tr, woodBaseA * capRoom); setCapAlpha(br, woodBaseA * capRoom)
        setCapAlpha(tl, woodLeadA * capRoom); setCapAlpha(bl, woodLeadA * capRoom)
        fullEdge(rightE, false, woodBaseA)
        sweepHorizEdge(topE, true,  true, woodSideA, woodSweep)
        sweepHorizEdge(botE, false, true, woodSideA, woodSweep)
        fullEdge(leftE, false, woodLeadA)
    else -- "right"
        setCapAlpha(tl, woodBaseA * capRoom); setCapAlpha(bl, woodBaseA * capRoom)
        setCapAlpha(tr, woodLeadA * capRoom); setCapAlpha(br, woodLeadA * capRoom)
        fullEdge(leftE, false, woodBaseA)
        sweepHorizEdge(topE, true,  false, woodSideA, woodSweep)
        sweepHorizEdge(botE, false, false, woodSideA, woodSweep)
        fullEdge(rightE, false, woodLeadA)
    end

    -- Sweep the dark smoked obsidian panel fill smoothly from the anchor/bottom edge
    if fill then
        local parentScale = fill:GetParent():GetEffectiveScale()
        local bScale = border:GetEffectiveScale()
        local fillInset = cSize * 9 / 13 * bScale / parentScale
        local innerW = math.max(0, bw * bScale / parentScale - 2 * fillInset)
        local innerH = math.max(0, bh * bScale / parentScale - 2 * fillInset)
        if fillA <= 0.005 or fillSweep <= 0.01 or innerW <= 0.5 or innerH <= 0.5 then
            fill:SetAlpha(0)
        else
            fill:ClearAllPoints()
            if dir == "up" then
                fill:SetPoint("BOTTOMLEFT", border, "BOTTOMLEFT", fillInset, fillInset)
                fill:SetPoint("BOTTOMRIGHT", border, "BOTTOMRIGHT", -fillInset, fillInset)
                fill:SetHeight(math.max(0.5, innerH * fillSweep))
            elseif dir == "left" then
                fill:SetPoint("TOPRIGHT", border, "TOPRIGHT", -fillInset, -fillInset)
                fill:SetPoint("BOTTOMRIGHT", border, "BOTTOMRIGHT", -fillInset, fillInset)
                fill:SetWidth(math.max(0.5, innerW * fillSweep))
            else
                fill:SetPoint("TOPLEFT", border, "TOPLEFT", fillInset, -fillInset)
                fill:SetPoint("BOTTOMLEFT", border, "BOTTOMLEFT", fillInset, fillInset)
                fill:SetWidth(math.max(0.5, innerW * fillSweep))
            end
            fill:SetAlpha(fillA)
        end
    end
    return true
end

local function layoutBorderEdges(border)
    if not border or not border.cornerSize or border.isChatTab then return end
    local size = border.cornerSize
    local tl, tr, bl, br = border.TopLeftCorner, border.TopRightCorner, border.BottomLeftCorner, border.BottomRightCorner
    if not (tl and tr and bl and br) then return end
    -- Native gear atlas keeps its exact 4.5..9.0 thin forged rim. Custom carved
    -- wood/iron/ranger atlases expand outward into 2.0..9.0 (solid carved timber
    -- 3.15..9.0 + soft outer drop shadow 2.08..3.15) while keeping the exact 9.0
    -- inner boundary untouched so layout and fills never shift.
    local custom = MATERIAL ~= "gear"
    local isEspresso = IS_STUDIO
    local edgeOuter = isEspresso and 2.66 or (custom and 2.0 or 4.5)
    local edgeThick = isEspresso and 6.34 or (custom and 7.0 or 4.5)
    local edgeFar = isEspresso and 52.34 or (custom and 53.0 or 50.5)
    local outer = size * edgeOuter / 13
    local thick = size * edgeThick / 13
    local function place(name, x1, y1, x2, y2, first, firstPoint, last, lastPoint, vertical)
        local texture = border[name]
        if not texture then return end
        atlasSlice(texture, x1, y1, x2, y2)
        texture:ClearAllPoints()
        if vertical then
            local x = firstPoint == "LEFT" and outer or -outer
            texture:SetWidth(thick)
            texture:SetPoint("TOP" .. firstPoint, first, "BOTTOM" .. firstPoint, x, 0)
            texture:SetPoint("BOTTOM" .. lastPoint, last, "TOP" .. lastPoint, x, 0)
        else
            local y = firstPoint == "TOP" and -outer or outer
            texture:SetHeight(thick)
            texture:SetPoint(firstPoint .. "LEFT", first, firstPoint .. "RIGHT", 0, y)
            texture:SetPoint(lastPoint .. "RIGHT", last, lastPoint .. "LEFT", 0, y)
        end
    end
    place("TopEdge", 13, edgeOuter, 42, 9, tl, "TOP", tr, "TOP")
    place("BottomEdge", 13, 46, 42, edgeFar, bl, "BOTTOM", br, "BOTTOM")
    place("LeftEdge", edgeOuter, 13, 9, 42, tl, "LEFT", bl, "LEFT", true)
    place("RightEdge", 46, 13, edgeFar, 42, tr, "RIGHT", br, "RIGHT", true)
    -- Docked side-by-side drawer (e.g. MeterDrawer beside MinimapPanel): omit
    -- the duplicate left vertical beam and left corner miters, and bridge the
    -- top/bottom planks cleanly over the shared seam into one continuous beam.
    if border.omitLeft then
        if border.LeftEdge then border.LeftEdge:Hide() end
        tl:Hide()
        bl:Hide()
        local rimW = size * (IS_STUDIO and 6.15 or (custom and 5.85 or 4.5)) / 13
        local bridgeX = size * 5 / 13 - rimW - 0.6
        if border.TopEdge then
            border.TopEdge:ClearAllPoints()
            border.TopEdge:SetHeight(thick)
            border.TopEdge:SetPoint("TOPLEFT", border, "TOPLEFT", bridgeX, -outer)
            border.TopEdge:SetPoint("TOPRIGHT", tr, "TOPLEFT", 0, -outer)
        end
        if border.BottomEdge then
            border.BottomEdge:ClearAllPoints()
            border.BottomEdge:SetHeight(thick)
            border.BottomEdge:SetPoint("BOTTOMLEFT", border, "BOTTOMLEFT", bridgeX, outer)
            border.BottomEdge:SetPoint("BOTTOMRIGHT", br, "BOTTOMLEFT", 0, outer)
        end
    else
        if border.LeftEdge then border.LeftEdge:Show() end
        tl:Show()
        bl:Show()
    end
    if border.sideEdgeHardware then
        local bh = border:GetHeight() or 0
        local shortVert = bh > 1 and bh <= size * 2
        if border.LeftEdge and not border.omitLeft then border.LeftEdge:SetShown(not shortVert) end
        if border.RightEdge then border.RightEdge:SetShown(not shortVert) end
    end
    updateCornerHardware(border)
end
function Skin:RefreshBorderEdges(border) layoutBorderEdges(border) end

local function resizeBorderCorners(border, size)
    if not (border and size) or border.isChatTab then return end
    border.cornerSize = size
    for _, name in ipairs({"TopLeftCorner", "TopRightCorner", "BottomLeftCorner", "BottomRightCorner"}) do
        local cap = border[name]
        if cap then
            cap:SetSize(size, size)
            local strip = cap.bandStrip
            if strip then
                strip:ClearAllPoints()
                strip:SetPoint(cap.anchor, cap, cap.anchor, (cap.left and 1 or -1) * size * 2 / 13,
                    (cap.top and -1 or 1) * size * 2 / 13)
                strip:SetSize(size * 11 / 13, size * 11 / 13)
            end
        end
    end
end

local CORNER_KEYS = { TopLeftCorner = "TL", TopRightCorner = "TR", BottomLeftCorner = "BL", BottomRightCorner = "BR" }
local function gearBorder(border, size)
    border.cornerSize = size
    local function corner(name, anchor, x1, y1, x2, y2)
        local cap = CreateFrame("Frame", nil, border)
        mouseTransparent(cap)
        cap:SetRoundLayoutToNearestPixel(false)
        cap:SetSize(size, size)
        cap:SetPoint(anchor, border, anchor)
        local top = anchor:find("TOP") ~= nil
        local left = anchor:find("LEFT") ~= nil
        cap.anchor, cap.left, cap.top = anchor, left, top
        local function drawBand(span)
            local yStart,yEnd,xStart,xEnd=span[1]/2,span[2]/2,span[3]/2,span[4]/2
            local strip=cap:CreateTexture(nil,"BORDER")
            atlasSlice(strip,left and x1+xStart or x2-xEnd,top and y1+yStart or y2-yEnd,
                left and x1+xEnd or x2-xStart,top and y1+yEnd or y2-yStart)
            strip:SetSnapToPixelGrid(false);strip:SetTexelSnappingBias(0)
            strip:SetPoint(anchor,cap,anchor,(left and 1 or -1)*size*xStart/13,
                (top and -1 or 1)*size*yStart/13)
            strip:SetSize(size*(xEnd-xStart)/13,size*(yEnd-yStart)/13)
            cap.bandStrip = strip
        end
        -- One texture per corner (owner, 2026-11-12): every texture costs the
        -- game time at each combat start and end, and the measured row bands
        -- were ~17 textures per corner. The square spans the diamond's extent.
        drawBand({4,26,4,26})
        -- The corner's measured contour (with the elbow texels) as one mask.
        local mask=cap:CreateMaskTexture()
        applyMaskTexture(mask, BORDER_MASKS.."corner-mask-v2-"..CORNER_KEYS[name])
        mask:SetAllPoints(cap)
        for _,region in ipairs({cap:GetRegions()}) do
            if region~=mask and region.AddMaskTexture then region:AddMaskTexture(mask) end
        end
        border[name] = cap
        return cap
    end
    corner("TopLeftCorner", "TOPLEFT", 0, 0, 13, 13)
    corner("TopRightCorner", "TOPRIGHT", 42, 0, 55, 13)
    corner("BottomLeftCorner", "BOTTOMLEFT", 0, 42, 13, 55)
    corner("BottomRightCorner", "BOTTOMRIGHT", 42, 42, 55, 55)
    for _, name in ipairs({"TopEdge", "BottomEdge", "LeftEdge", "RightEdge"}) do
        local texture = border:CreateTexture(nil, "BORDER")
        texture:SetSnapToPixelGrid(false); texture:SetTexelSnappingBias(0)
        border[name] = texture
    end
    layoutBorderEdges(border)
end

-- A small continuous bevel for unit-frame interiors, sampled from the same
-- equipment-slot material. Top/bottom own the corners so no diagonal gaps form.
function Skin:SetUnitOutlineOccluded(frame, active)
    for _,texture in pairs(frame.unitInnerTextures or {}) do texture:SetAlpha(active and 0 or 1) end
    for _,pieces in pairs(frame.unitInnerOcclusionTextures or {}) do
        for _,texture in ipairs(pieces) do texture:SetAlpha(active and 1 or 0) end
    end
end
-- One strip of that same bevel for a free-standing line (a table divider):
-- the solid bright outer gold ridge of the material, with the inner tint.
function Skin:UnitOutlineStrip(texture, vertical)
    if vertical then atlasSlice(texture, 49, 13, 50, 42, true) else atlasSlice(texture, 13, 49, 42, 50, true) end
    texture:SetSnapToPixelGrid(false); texture:SetTexelSnappingBias(0)
    texture:SetVertexColor(unpack(Skin.innerBorderColor))
    innerTinted[texture] = true
end
function Skin:TexturedUnitOutline(frame, width, exclusion)
    local textures=frame.unitInnerTextures
    if not textures then
        textures={}
        frame.unitInnerOcclusionTextures={}
        for _,name in ipairs({'top','bottom','left','right'}) do
            textures[name]=frame:CreateTexture(nil,'OVERLAY')
            frame.unitInnerOcclusionTextures[name]={frame:CreateTexture(nil,'OVERLAY'),frame:CreateTexture(nil,'OVERLAY')}
        end
        frame.unitInnerTextures=textures
    end
    local w,h=frame:GetWidth(),frame:GetHeight()
    if w<=width*2 or h<=width*2 then
        for _,texture in pairs(textures) do texture:Hide() end
        for _,pieces in pairs(frame.unitInnerOcclusionTextures) do for _,texture in ipairs(pieces) do texture:Hide() end end
        return
    end
    local rects={top={0,h-width,w,h},bottom={0,0,w,width},left={0,width,width,h-width},right={w-width,width,w,h-width}}
    -- Sample only the solid bright outer gold ridge (49..50, avoiding the dark
    -- center groove of the 4.5..9 / 46..50.5 double-bevel) so thin inner
    -- borders never collapse to black on subpixel offsets.
    local samples={top={13,49,42,50},bottom={13,49,42,50},left={49,13,50,42},right={49,13,50,42}}
    local function place(texture,r,sample)
        texture:ClearAllPoints()
        if r[3]<=r[1] or r[4]<=r[2] then texture:Hide();return end
        texture:SetPoint('BOTTOMLEFT',frame,'BOTTOMLEFT',r[1],r[2])
        texture:SetSize(r[3]-r[1],r[4]-r[2])
        texture:SetSnapToPixelGrid(false);texture:SetTexelSnappingBias(0)
        local sx1, sy1, sx2, sy2 = unpack(sample)
        atlasSlice(texture, sx1, sy1, sx2, sy2, true)
        texture:SetVertexColor(unpack(Skin.innerBorderColor))
        innerTinted[texture] = true
        texture:Show()
    end
    for name,r in pairs(rects) do
        local sample=samples[name]
        place(textures[name],r,sample)
        local pieces=frame.unitInnerOcclusionTextures[name]
        local horizontal=name=='top' or name=='bottom'
        local axis=horizontal and 1 or 2
        local finish=axis+2
        local cut=exclusion and exclusion[1]<r[3] and exclusion[3]>r[1] and exclusion[2]<r[4] and exclusion[4]>r[2]
        local low=cut and math.max(r[axis],exclusion[axis]) or r[finish]
        local high=cut and math.min(r[finish],exclusion[finish]) or r[finish]
        for index,interval in ipairs({{r[axis],low},{high,r[finish]}}) do
            local part={unpack(r)};part[axis],part[finish]=interval[1],interval[2]
            local uv={unpack(sample)}
            local fraction1=(interval[1]-r[axis])/(r[finish]-r[axis])
            local fraction2=(interval[2]-r[axis])/(r[finish]-r[axis])
            if horizontal then
                uv[1]=sample[1]+(sample[3]-sample[1])*fraction1
                uv[3]=sample[1]+(sample[3]-sample[1])*fraction2
            else -- Source V grows down while local UI Y grows up.
                uv[2]=sample[4]-(sample[4]-sample[2])*fraction2
                uv[4]=sample[4]-(sample[4]-sample[2])*fraction1
            end
            place(pieces[index],part,uv)
        end
    end
    self:SetUnitOutlineOccluded(frame,exclusion~=nil)
end

-- THE SMALL BORDER. Every thin border, rule and divider the addon draws is the
-- unit frames' inner border above; other modules use only these three.
--   Skin:SmallBorderWidth(frame)        its thickness in the frame's own units
--   Skin:SmallBorder(frame[, width])    an outline round the frame; returns its host
--   Skin:SmallBox(frame[, unit])        that outline placed as a box/control rim
--   Skin:SmallRule(texture[, vertical[, width]])  one free-standing line
-- The unit frames draw it 1 / effective scale thick, so the default width
-- weighs the same on screen whatever scale the owner has. Colour follows the
-- theme through innerTinted; nothing here runs per frame.
function Skin:SmallBorderWidth(frame)
    local scale = frame and frame:GetEffectiveScale() or 1
    if scale <= 0 then scale = 1 end
    local factor = PixelUtil and PixelUtil.GetPixelToUIUnitFactor and PixelUtil.GetPixelToUIUnitFactor()
    if not factor or factor <= 0 then
        local _, physH = GetPhysicalScreenSize and GetPhysicalScreenSize()
        if physH and physH > 0 then factor = 768 / physH end
    end
    if factor and factor > 0 then
        local px = math.max(2, math.floor((1 / factor) + 0.5))
        return (px * factor) / scale
    end
    return 1 / scale
end
-- Paints the texture and sets its thickness; the caller anchors its length.
function Skin:SmallRule(texture, vertical, width)
    self:UnitOutlineStrip(texture, vertical)
    width = width or self:SmallBorderWidth(texture:GetParent())
    if vertical then texture:SetWidth(width) else texture:SetHeight(width) end
    return width
end
local smallBorders = setmetatable({}, weak) -- owner frame -> outline host
local function fitSmallBorder(host)
    local w, h = host:GetSize()
    local width = host.smallWidth or Skin:SmallBorderWidth(host)
    if host.fitW == w and host.fitH == h and host.fitWidth == width then return end
    host.fitW, host.fitH, host.fitWidth = w, h, width
    Skin:TexturedUnitOutline(host, width)
end
-- The host is a mouse-transparent child one level above the frame, covering
-- it; re-anchor or re-level it freely. It refits when its size changes and
-- rechecks its scale when shown.
function Skin:SmallBorder(frame, width)
    local host = smallBorders[frame]
    if not host then
        host = CreateFrame("Frame", nil, frame)
        mouseTransparent(host)
        host:SetAllPoints(frame)
        host:SetFrameLevel(frame:GetFrameLevel() + 1)
        host:SetScript("OnSizeChanged", fitSmallBorder)
        host:SetScript("OnShow", fitSmallBorder)
        smallBorders[frame] = host
    end
    host.smallWidth = width
    fitSmallBorder(host)
    return host
end
-- A box's small border (inputs, checks, insets, cards, native controls): its
-- outer edge sits where the thin gear rim's gold began. `unit` converts that
-- inset for a frame drawn at another scale. A frame that wears a raised
-- 'inner' face keeps that rim alone; it is returned instead.
local BOX_INSET = styles.inner.edge * 4.5 / 13 - styles.inner.offset
function Skin:SmallBox(frame, unit)
    if not frame then return end
    local raised = self.byFrame[frame] and self.byFrame[frame].inner
    if raised then return raised end
    local host = self:SmallBorder(frame)
    local inset = BOX_INSET * (unit or 1)
    if host.boxInset ~= inset then
        host.boxInset = inset
        host:ClearAllPoints()
        host:SetPoint("TOPLEFT", frame, "TOPLEFT", inset, -inset)
        host:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -inset, inset)
    end
    return host
end

function Skin:StylePanelBackground(texture, border)
    texture:SetVertexColor(1, 1, 1, 1)
    paintFill(texture)
    self:FitPanelBackground(texture, border)
end

-- Preserve the source tint/opacity through native bar fades. Icon corners follow
-- the native button scale; normalizing them would make small-cell corners overlap.
local controlBorders, alphaOwners = {}, {}
local function controlAlpha(border)
    local owner = border.alphaOwner
    local alpha = owner:GetAlpha()
    -- A secret alpha (the player frame's idle fade) cannot be scaled: pass it on.
    if issecretvalue and issecretvalue(alpha) then
        border:SetAlpha(alpha)
        if border.slotFill then border.slotFill:SetAlpha(alpha) end
        if border.espressoOuterBlack then border.espressoOuterBlack:SetAlpha(alpha) end
        return
    end
    local effective = alpha > 0 and border.control:GetEffectiveAlpha() or 0
    if issecretvalue and issecretvalue(effective) then
        border:SetAlpha(effective)
        if border.slotFill then border.slotFill:SetAlpha(effective) end
        if border.espressoOuterBlack then border.espressoOuterBlack:SetAlpha(effective) end
        return
    end
    local inherited = alpha > 0 and effective / alpha or 0
    local fade = math.min(1, alpha / border.restingAlpha)
    border:SetAlpha(border.baseAlpha * inherited * fade)
    if border.slotFill then border.slotFill:SetAlpha(inherited * fade) end
    if border.espressoOuterBlack then border.espressoOuterBlack:SetAlpha(inherited * fade) end
end
-- Rims are kept per alpha owner, so a fading frame visits only its own.
local function ownRim(border, owner)
    local previous = border.alphaOwner
    if previous and previous ~= owner and alphaOwners[previous] then alphaOwners[previous][border] = nil end
    border.alphaOwner = owner
    local rims = alphaOwners[owner]
    if not rims then
        rims = {}
        alphaOwners[owner] = rims
        hooksecurefunc(owner, "SetAlpha", function() for rim in pairs(rims) do controlAlpha(rim) end end)
    end
    rims[border] = true
end
function Skin:ControlBorder(frame, style, alphaOwner, restingAlpha)
    local existing = self.byFrame[frame] and self.byFrame[frame][style]
    if InCombatLockdown() and not existing then return end
    local border = existing or self:Panel(frame, style, 0)
    border.control = frame
    ownRim(border, alphaOwner or frame)
    border.restingAlpha = restingAlpha or 1
    if not controlBorders[border] then
        controlBorders[border] = true
        border:SetIgnoreParentAlpha(true)
    end
    if not InCombatLockdown() then
        border:SetScale(style == "icon" and 1 or UIParent:GetEffectiveScale() / frame:GetEffectiveScale())
        self:FitPanelBorder(border, frame, styles[style])
    end
    controlAlpha(border)
    return border
end
-- Bag cells share the action slots' fill and baseline-fade compensation.
function Skin:BagSlotFill(border, frame)
    if not border then return end
    local fill=border.slotFill
    if not fill then
        fill=CreateFrame("Frame",nil,frame)
        mouseTransparent(fill)
        fill:SetIgnoreParentAlpha(true)
        fill.texture=fill:CreateTexture(nil,"BACKGROUND")
        fill.texture:SetAllPoints(fill)
        applySlotWell(fill.texture)
        border.slotFill=fill
    end
    self:FitPanelBackground(fill, border)
    fill:SetFrameLevel(math.max(0,frame:GetFrameLevel()-1))
    controlAlpha(border)
    return fill
end

-- Square action cells use the unmodified native atlas, never panel slices.
-- Character slots have37-unit icons on a43-unit pitch under55-unit artwork.
-- Retain native coordinates/scale while excluding the bitmap's exterior black
-- shadow. Each disjoint rectangle maps source to destination at the same scale;
-- unlike panel caps, no corner or straight run is stretched independently.
-- Four edges and four corner squares (owner, 2026-11-12): 8 textures per slot
-- instead of 58 measured bands; the game re-processes every texture at each
-- combat start and end (~70 slots x 58 bands froze a frame for ~55 ms).
local rawSlotRectsGear = {{13,4.5,42,9},{13,46,42,50.5},{4.5,13,9,42},{46,13,50.5,42},
    {2,2,13,13},{42,2,53,13},{2,42,13,53},{42,42,53,53}}
local rawSlotRectsCustom = {{13,2,42,9},{13,46,42,53},{2,13,9,42},{46,13,53,42},
    {2,2,13,13},{42,2,53,13},{2,42,13,53},{42,42,53,53}}
local function layoutRawSlotViews(border, force)
    if not border or not border.rawViews then return end
    local rects = MATERIAL == "gear" and rawSlotRectsGear or rawSlotRectsCustom
    local width, height = border:GetSize()
    if not width or width <= 0 or not height or height <= 0 then return end
    if not force and border.viewWidth == width and border.viewHeight == height and border.viewMat == MATERIAL and border.viewEdgeRole == border.espressoEdgeRole then return end
    border.viewWidth, border.viewHeight, border.viewMat, border.viewEdgeRole = width, height, MATERIAL, border.espressoEdgeRole
    if IS_STUDIO then
        local isChar = MATERIAL == "charcoal"
        local bezelTex = border.espressoEdgeRole == "left" and (isChar and CHARCOAL_SLOT_BEZEL_NOLEFT or ESPRESSO_SLOT_BEZEL_NOLEFT)
            or (border.espressoEdgeRole == "right" and (isChar and CHARCOAL_SLOT_BEZEL_NORIGHT or ESPRESSO_SLOT_BEZEL_NORIGHT))
            or (isChar and CHARCOAL_SLOT_BEZEL or ESPRESSO_SLOT_BEZEL)
        if not border.espressoBezel then
            local b = border:CreateTexture(nil, "BACKGROUND", nil, 1)
            b:SetSnapToPixelGrid(false); b:SetTexelSnappingBias(0)
            b:SetAllPoints(border)
            b:SetVertexColor(1, 1, 1, 1)
            border.espressoBezel = b
        end
        border.espressoBezel:SetTexture(bezelTex)
        border.espressoBezel:Show()
        -- LOW-strata outer matte-black anodized aluminum rail strictly beneath all MEDIUM
        -- button borders: hidden automatically between adjacent buttons, visible cleanly along
        -- every exposed outer edge right between the sculpted brass corner diamonds!
        if not border.espressoOuterBlack then
            local ob = CreateFrame("Frame", nil, border)
            mouseTransparent(ob)
            ob:SetIgnoreParentAlpha(true)
            ob:SetAllPoints(border)
            local obt = ob:CreateTexture(nil, "BACKGROUND", nil, -6)
            obt:SetTexture(ESPRESSO_SLOT_OUTER_BLACK)
            obt:SetSnapToPixelGrid(false); obt:SetTexelSnappingBias(0)
            obt:SetAllPoints(ob)
            obt:SetVertexColor(1, 1, 1, 1)
            border.espressoOuterBlack = ob
        end
        do
            local ob = border.espressoOuterBlack
            local host = border.control
            if border.outerBlackInStrata and host and host.GetFrameStrata then
                ob:SetFrameStrata(host:GetFrameStrata())
                ob:SetFrameLevel(math.max(1, (host:GetFrameLevel() or 6) - (border.outerBlackLevelOffset or 5)))
            else
                ob:SetFrameStrata("LOW")
                ob:SetFrameLevel(1)
            end
            ob:Show()
        end
        for _, view in ipairs(border.rawViews) do view.texture:Hide() end
    else
        if border.espressoBezel then border.espressoBezel:Hide() end
        if border.espressoOuterBlack then border.espressoOuterBlack:Hide() end
        for idx, view in ipairs(border.rawViews) do
            local r = rects[idx] or view.rect
            view.rect = r
            atlasSlice(view.texture, unpack(r))
            view.texture:ClearAllPoints()
            view.texture:SetPoint("TOPLEFT", border, "TOPLEFT", width * r[1] / 55, -height * r[2] / 55)
            view.texture:SetSize(width * (r[3] - r[1]) / 55, height * (r[4] - r[2]) / 55)
            view.texture:Show()
        end
    end
    if border.slotFill then
        border.slotFill:SetPoint("CENTER", border, "CENTER")
        local wellUnits = IS_STUDIO and 35 or 37
        border.slotFill:SetSize(width * wellUnits / 55, height * wellUnits / 55)
        if border.slotFill.texture then applySlotWell(border.slotFill.texture) end
    end
end
function Skin:RefreshRawSlot(border)
    if border then layoutRawSlotViews(border, true) end
end
function Skin:RawSlotBorder(frame, alphaOwner, restingAlpha, opts)
    local byStyle=self.byFrame[frame]
    local border=byStyle and byStyle.rawSlot
    if not border then
        border=CreateFrame("Frame",nil,frame)
        mouseTransparent(border)
        border:SetIgnoreParentAlpha(true)
        -- Sparse native-coordinate views omit the opaque center and outer
        -- black halo. They retain the complete measured gold/diamond contour.
        border.rawViews={}
        -- One mask keeps exactly the measured gold contour (no centre, no dark
        -- halo) for all eight pieces (asset-source/generate-border-masks.py).
        local mask=border:CreateMaskTexture()
        applyMaskTexture(mask, BORDER_MASKS.."slot-mask-v2")
        mask:SetAllPoints(border)
        border.mask=mask
        local rects = MATERIAL == "gear" and rawSlotRectsGear or rawSlotRectsCustom
        for _,rect in ipairs(rects) do
            local texture=border:CreateTexture(nil,"BACKGROUND")
            atlasSlice(texture,unpack(rect))
            texture:AddMaskTexture(mask)
            texture:SetSnapToPixelGrid(false);texture:SetTexelSnappingBias(0)
            border.rawViews[#border.rawViews+1]={texture=texture,rect=rect}
        end
        local fill=CreateFrame("Frame",nil,border)
        mouseTransparent(fill)
        fill:SetIgnoreParentAlpha(true)
        fill.texture=fill:CreateTexture(nil,"BACKGROUND")
        fill.texture:SetAllPoints(fill)
        applySlotWell(fill.texture)
        border.slotFill=fill
        border.baseAlpha=BORDER_ALPHA
        border.control=frame
        border.restingAlpha=restingAlpha or 1
        ownRim(border, alphaOwner or frame)
        controlBorders[border]=true
        rawSlotBorders[border]=true
        self.byFrame[frame]=byStyle or {}
        self.byFrame[frame].rawSlot=border
    end
    if type(opts) == "table" then
        if opts.sizeScale ~= nil then border.rawSizeScale = opts.sizeScale end
        if opts.outerBlackInStrata ~= nil then border.outerBlackInStrata = opts.outerBlackInStrata end
        if opts.outerBlackLevelOffset ~= nil then border.outerBlackLevelOffset = opts.outerBlackLevelOffset end
    end
    local szScale = border.rawSizeScale or 1
    border:SetPoint("CENTER",frame,"CENTER")
    border:SetSize(frame:GetWidth()*55/43*szScale,frame:GetHeight()*55/43*szScale)
    border:SetFrameLevel(math.max(0,frame:GetFrameLevel()-1))
    layoutRawSlotViews(border)
    border.slotFill:SetFrameLevel(math.max(0,border:GetFrameLevel()-1))
    controlAlpha(border)
    return border
end

-- A whole-interface fade visits only rims on screen; a hidden one is brought
-- up to date when it next shows.
local function showControl(border)
    if border.alphaStale then border.alphaStale = nil; controlAlpha(border) end
end
hooksecurefunc(UIParent, "SetAlpha", function()
    for border in pairs(controlBorders) do
        if border:IsVisible() then controlAlpha(border)
        elseif not border.alphaStale then
            border.alphaStale = true
            if not border.alphaShowHooked then
                border.alphaShowHooked = true
                border:HookScript("OnShow", showControl)
            end
        end
    end
end)

function Skin:SyncControlAlphas(owner)
    local rims = owner and alphaOwners[owner]
    if not rims then return end
    for rim in pairs(rims) do controlAlpha(rim) end
end

-- The background is a region on the control itself, BELOW its art and children.
-- The child frame paints only the border, so it never dims text, icons or maps.
function Skin:Panel(frame, style, fillAlpha, opts)
    if not frame then return end
    style = style or "dialog"
    local byStyle = self.byFrame[frame]
    if byStyle and byStyle[style] then return byStyle[style] end
    local spec = styles[style] or styles.dialog
    local parent = frame
    if spec.paintFit then
        -- Keep a separate decoration host for group fitting, but allow every
        -- equipment-slot corner diamond to paint beyond the cell boundary.
        parent = CreateFrame("Frame", nil, frame)
        mouseTransparent(parent)
        parent:SetAllPoints(frame)
        parent:SetClipsChildren(false)
        parent:SetRoundLayoutToNearestPixel(true)
        parent:SetFrameLevel(frame:GetFrameLevel() + 1)
    end
    local border = CreateFrame("Frame", nil, parent)
    mouseTransparent(border)
    border:SetFrameLevel(parent:GetFrameLevel() + 1)
    border:SetRoundLayoutToNearestPixel(true)
    border.clip = parent ~= frame and parent or nil
    border.styleName = style
    border.hostFrame = frame
    if type(opts) == "table" then
        if opts.noCornerHardware then border.noCornerHardware = true end
        if opts.sideEdgeHardware then border.sideEdgeHardware = true end
        if opts.motionProxy then border.isMotionProxy = true end
        if opts.raisedControl then border.isRaisedControl = true end
        if opts.noStandardScale then border.noStandardScale = true end
        if opts.scaleRef then border.scaleRef = opts.scaleRef end
    end
    if ESPRESSO_STYLE_EDGE[style] and not border.isMotionProxy and not border.isRaisedControl and not border.noStandardScale then
        self:SyncPanelScale(border)
        if not scaleHookedHosts[frame] and type(frame.SetScale) == "function" then
            scaleHookedHosts[frame] = true
            hooksecurefunc(frame, "SetScale", function(selfHost)
                for _, b in pairs(Skin.byFrame[selfHost] or {}) do
                    Skin:SyncPanelScale(b)
                end
            end)
        end
    end
    local effEdge = self:FitPanelBorder(border, frame, spec)
    gearBorder(border, effEdge or spec.edge)
    updateCornerHardware(border)
    border.baseAlpha = BORDER_ALPHA
    -- Source M33 black textures use ADD: black contributes no filled pixels.
    border.fillAlpha = fillAlpha == nil and 0 or fillAlpha
    if border.fillAlpha ~= 0 then
        local background = frame:CreateTexture(nil, "BACKGROUND", nil, -8)
        self:FitPanelBackground(background, border)
        background:SetColorTexture(0, 0, 0, border.fillAlpha)
        border.background = background
    end
    border:SetAlpha(border.baseAlpha)
    self.byFrame[frame] = byStyle or {}
    self.byFrame[frame][style] = border
    self.panels[#self.panels + 1] = border
    return border
end

-- The same equipment-slot top bevel supplies section rules.
function Skin:Divider(parent, width)
    local line = parent:CreateTexture(nil, "BORDER")
    atlasSlice(line, 13, 4.5, 42, 9, false, true)
    line:SetAlpha(BORDER_ALPHA)
    rimAlphaRegions[line] = true
    line:SetHeight(4.5)
    line.paintCenter = 2.25
    self:SizeDivider(line, width)
    return line
end
function Skin:SizeDivider(line, width)
    line:SetWidth(width)
end

local function hide(object)
    if object and object.Hide then object:Hide() end
end

-- Hide only source-retired art/controls, keeping native owners and scripts.
-- Reappearance from native events is suppressed without replacing Show methods.
local function conceal(object)
    if not object then return end
    if object.GetObjectType and object:GetObjectType() == "Texture" then
        object:SetAlpha(0)
        return
    end
    object:Hide()
    if object.HookScript and not object.squancherConcealed then
        object.squancherConcealed = true
        object:HookScript("OnShow", function(self) self:Hide() end)
    end
end

local function tintHeader(header)
    if not header then return end
    if ns.NativeText then ns.NativeText:Header(header.Text,"compactHeader") end
    -- Native headers keep their text, collapse/filter controls and layout.
    -- A thin Quests rule separates the expanded list without boxing each entry.
    -- Native AddAnim restores alpha to1; hide the art so it cannot repaint the slab.
    if header.Background then header.Background:Hide() end
    if not ObjectiveTrackerFrame or header ~= ObjectiveTrackerFrame.Header then
        if header.squancherDarkHeader then header.squancherDarkHeader:Hide() end
        if QuestObjectiveTracker and header == QuestObjectiveTracker.Header then
            if not header.squancherSectionDivider then
                local line = Skin:Divider(header, header:GetWidth() + 31)
                line:SetHeight(4)
                line:SetPoint("TOPLEFT", header, "BOTTOMLEFT", -28, 4 * 7 / 28)
                header.squancherSectionDivider = line
                if type(header.SetCollapsed) == "function" then
                    hooksecurefunc(header, "SetCollapsed", function(_, collapsed)
                        line:SetShown(not collapsed)
                    end)
                end
            end
            Skin:SizeDivider(header.squancherSectionDivider, header:GetWidth() + 31)
            header.squancherSectionDivider:SetShown(not header.isCollapsed)
        end
        return
    end
    if not header.squancherDarkHeader then
        local line = Skin:Divider(header, header:GetWidth() + 35)
        line:SetPoint("TOPLEFT", header, "BOTTOMLEFT", -30, line.paintCenter)
        header.squancherDarkHeader = line
    end
    Skin:SizeDivider(header.squancherDarkHeader, header:GetWidth() + 35)
    -- Align the primary title with the fitted shell's left padding.
    header.Text:ClearAllPoints()
    header.Text:SetPoint("LEFT", header, "LEFT", -23, 0)
    local minimize = header.MinimizeButton
    if minimize and not minimize.squancherTinted then
        minimize.squancherTinted = true
        local function tintControl()
            for _, getter in ipairs({"GetNormalTexture", "GetPushedTexture", "GetHighlightTexture"}) do
                local texture = minimize[getter](minimize)
                if texture then texture:SetDesaturated(true); texture:SetVertexColor(0.85, 0.85, 0.85) end
            end
        end
        hooksecurefunc(minimize, "SetNormalAtlas", tintControl)
        hooksecurefunc(minimize, "SetPushedAtlas", tintControl)
        tintControl()
    end
end

local function tintTrackerBlocks(module)
    -- Native quest gutters and indentation stay intact inside one fitted shell.
    -- A separate rectangle around every title/objective made nested boxes collide.
    tintHeader(module.Header)
    for _,blocks in pairs(module.usedBlocks or {}) do
        for _,block in pairs(blocks) do
            if ns.NativeText then ns.NativeText:Header(block.HeaderText,module == QuestObjectiveTracker and "questHeader" or 9) end
            -- Native title links remain; omit the oversized map-navigation orb.
            local poi=block.poiButton
            if poi then poi:SetAlpha(0) end
        end
    end
end

function Skin:FitTracker()
    local tracker = ObjectiveTrackerFrame
    local drawer = ns.QuestDrawer
    if drawer and not drawer.fitting then
        drawer:RequestLayout()
        if drawer.ready then return end
    end
    if tracker and ns.LayoutTargets and not (drawer and drawer.ready) and not InCombatLockdown() then
        ns.LayoutTargets:ApplyScale("quest_tracker", tracker)
    end
    if not tracker or not tracker.Header then return end
    if drawer and drawer.ready then
        tracker.Header:Hide()
    else
        tintHeader(tracker.Header)
    end
    for _,module in ipairs(tracker.modules or {}) do tintTrackerBlocks(module) end
    if not self.questFrame then
        local shell = CreateFrame("Frame", nil, tracker)
        mouseTransparent(shell)
        self:Panel(shell, "compact", 0)
        -- Draw on the tracker beneath its native content, not on the raised rim.
        -- Use the exact same color/opacity as the chat panel, including in combat.
        local background = tracker:CreateTexture(nil, "BACKGROUND", nil, -8)
        background:SetAllPoints(shell)
        paintFill(background)
        self.questBackground = background
        self.questFrame = shell
    end
    local bottom = tracker.Header
    if not tracker:IsCollapsed() then
        for _, module in ipairs(tracker.modules or {}) do
            if module:IsShown() and module:GetContentsHeight() > 0 then bottom = module end
        end
    end
    local shell = self.questFrame
    shell:ClearAllPoints()
    -- Match the native container's authored -30/+5 content gutters: quest POI
    -- buttons extend left of HeaderText and must sit inside the decorative rim.
    -- Extra right room also keeps collapse/filter controls clear of its corners.
    if drawer and drawer.ready then
        shell:SetPoint("TOPLEFT", drawer.frame, "TOPLEFT", 0, 0)
        shell:SetPoint("TOPRIGHT", drawer.frame, "TOPRIGHT", 0, 0)
    else
        shell:SetPoint("TOPLEFT", tracker.Header, "TOPLEFT", -30, 0)
        shell:SetPoint("TOPRIGHT", tracker.Header, "TOPRIGHT", 5, 0)
    end
    local bottomPadding = drawer and drawer.ready and drawer.contentPadding or 12
    shell:SetPoint("BOTTOM", bottom, "BOTTOM", 0, -bottomPadding)
    local questBorder = self.byFrame[shell] and self.byFrame[shell].compact
    if questBorder then self:SyncPanelScale(questBorder) end
    self:FitPanelBackground(self.questBackground, questBorder)
    if tracker.Header.squancherDarkHeader then
        tracker.Header.squancherDarkHeader:SetShown(not (drawer and drawer.ready) and not tracker:IsCollapsed())
    end
    if tracker.NineSlice then tracker.NineSlice:SetAlpha(0) end
end

function Skin:Tracker()
    if ns.NativeText then ns.NativeText:Tracker(ObjectiveTrackerFrame) end
    local tracker = ObjectiveTrackerFrame
    if not tracker then return end
    tintHeader(tracker.Header)
    local names = { "ScenarioObjectiveTracker", "UIWidgetObjectiveTracker",
        "CampaignQuestObjectiveTracker", "QuestObjectiveTracker", "AdventureObjectiveTracker",
        "AchievementObjectiveTracker", "MonthlyActivitiesObjectiveTracker",
        "ProfessionsRecipeTracker", "BonusObjectiveTracker", "WorldQuestObjectiveTracker",
        "InitiativeTasksObjectiveTracker" }
    for _, name in ipairs(names) do
        local module = _G[name]
        if module then
            tintHeader(module.Header)
            tintTrackerBlocks(module)
            if module.EndLayout and not module.squancherDarkBlocksHooked then
                module.squancherDarkBlocksHooked = true
                hooksecurefunc(module, "EndLayout", tintTrackerBlocks)
            end
        end
    end
    if not self.trackerFitHooked then
        self.trackerFitHooked = true
        hooksecurefunc(tracker, "Update", function() Skin:FitTracker() end)
        if tracker.UpdateHeaderPosition then
            hooksecurefunc(tracker, "UpdateHeaderPosition", function()
                -- QuestDrawer owns UpdateHeaderPosition refitting once ready.
                local drawer = ns.QuestDrawer
                if drawer and drawer.ready then return end
                Skin:FitTracker()
            end)
        end
    end
    self:FitTracker()
    if Menu and Menu.ModifyMenu and not self.questContextMenuHooked then
        self.questContextMenuHooked = true
        Menu.ModifyMenu("MENU_QUEST_OBJECTIVE_TRACKER", function(_, rootDescription)
            rootDescription:AddMenuAcquiredCallback(function(menuFrame)
                Skin:Panel(menuFrame, "compact", 0):Show()
            end)
            rootDescription:AddMenuReleasedCallback(function(menuFrame)
                local panels = Skin.byFrame[menuFrame]
                if panels and panels.compact then panels.compact:Hide() end
            end)
        end)
    end
end

function Skin:RaisedPlate(frame, style)
    local border = self:Panel(frame, style or "inner", 0, { raisedControl = true })
    if border.raisedPaint then return border.raisedPaint, border end
    -- Inline 20-24px raised buttons & dropdowns keep sleek native edge=13 sizing
    -- without oversized window wood beams or 30u overhanging brass clasps.
    border.isRaisedControl = true
    border.noCornerHardware = true
    if border.GetScale and math.abs((border:GetScale() or 1) - 1) > 0.001 then
        border:SetScale(1)
    end
    if IS_STUDIO and border.hostFrame and border.styleName then
        local effEdge = self:FitPanelBorder(border, border.hostFrame, styles[border.styleName])
        if effEdge and border.cornerSize ~= effEdge then resizeBorderCorners(border, effEdge) end
        layoutBorderEdges(border)
    end
    -- A control boxed before it became a raised button keeps one rim.
    if smallBorders[frame] and (style or "inner") == "inner" then smallBorders[frame]:Hide() end
    local face = frame:CreateTexture(nil, "BACKGROUND", nil, -7)
    face:SetTexture(WHITE)
    self:FitPanelBackground(face, border)
    local edges = {}
    for _, side in ipairs({"TOP", "LEFT", "BOTTOM", "RIGHT"}) do
        local edge = frame:CreateTexture(nil, "BACKGROUND", nil, -6)
        if side == "TOP" or side == "BOTTOM" then
            edge:SetPoint(side.."LEFT", face, side.."LEFT")
            edge:SetPoint(side.."RIGHT", face, side.."RIGHT")
        else
            edge:SetPoint("TOP"..side, face, "TOP"..side)
            edge:SetPoint("BOTTOM"..side, face, "BOTTOM"..side)
        end
        edges[side] = edge
    end
    local function syncRaisedChrome(isEspresso, enabled, hovered, pressed)
        local hideWood = isEspresso and not border.isTitlePlate
        for _, part in ipairs({"TopLeftCorner","TopRightCorner","BottomLeftCorner","BottomRightCorner","TopEdge","BottomEdge","LeftEdge","RightEdge"}) do
            local r = border[part]
            if r then r:SetShown(not hideWood) end
        end
        if hideWood then
            face:ClearAllPoints()
            face:SetPoint("TOPLEFT", frame, "TOPLEFT", 1, -1)
            face:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -1, 1)
        else
            Skin:FitPanelBackground(face, border)
        end
        return hideWood
    end
    local stateEnabled, statePressed, stateHovered = true, false, false
    local function paint(enabled, pressed, hovered)
        stateEnabled, statePressed, stateHovered = enabled, pressed, hovered
        local pixel = PixelUtil.GetPixelToUIUnitFactor() / frame:GetEffectiveScale()
        local isEsp = IS_STUDIO
        local sleek = syncRaisedChrome(isEsp, enabled, hovered, pressed)
        local top, bottom = 0.17, 0.055
        if not enabled then top, bottom = 0.09, 0.045
        elseif pressed then top, bottom = 0.045, 0.12
        elseif hovered then top, bottom = 0.23, 0.085 end
        top, bottom = math.min(1, top * FACE_BRIGHTNESS), math.min(1, bottom * FACE_BRIGHTNESS)
        if MATERIAL == "charcoal" then
            -- Matte charcoal-slate anodized button / tab faces with burnished antique-brass hover/press
            if not enabled then
                face:SetGradient("VERTICAL", CreateColor(0.044, 0.046, 0.050, 0.92), CreateColor(0.070, 0.073, 0.078, 0.92))
            elseif pressed then
                face:SetGradient("VERTICAL", CreateColor(0.145, 0.118, 0.076, 0.98), CreateColor(0.068, 0.064, 0.060, 0.98))
            elseif hovered then
                face:SetGradient("VERTICAL", CreateColor(0.092, 0.086, 0.076, 0.98), CreateColor(0.185, 0.154, 0.104, 0.98))
            else
                face:SetGradient("VERTICAL", CreateColor(0.050, 0.052, 0.056, 0.96), CreateColor(0.098, 0.102, 0.108, 0.96))
            end
        elseif isEsp then
            -- Luxury ProArt smoked espresso-obsidian anodized button / tab faces
            -- with deep inlaid bronze press state and burnished antique-brass hover.
            if not enabled then
                face:SetGradient("VERTICAL", CreateColor(0.042, 0.036, 0.030, 0.92), CreateColor(0.068, 0.056, 0.046, 0.92))
            elseif pressed then
                face:SetGradient("VERTICAL", CreateColor(0.165, 0.118, 0.064, 0.98), CreateColor(0.072, 0.054, 0.036, 0.98))
            elseif hovered then
                face:SetGradient("VERTICAL", CreateColor(0.096, 0.072, 0.044, 0.98), CreateColor(0.215, 0.156, 0.086, 0.98))
            else
                face:SetGradient("VERTICAL", CreateColor(0.048, 0.039, 0.032, 0.96), CreateColor(0.096, 0.078, 0.062, 0.96))
            end
        elseif USE_ACCENT and enabled and (hovered or pressed) then
            local k = pressed and 0.62 or 0.78
            face:SetGradient("VERTICAL",
                CreateColor(math.min(1, bottom * 0.5 + ACCENT_R * k * 0.45), math.min(1, bottom * 0.5 + ACCENT_G * k * 0.45), math.min(1, bottom * 0.5 + ACCENT_B * k * 0.45), 1),
                CreateColor(math.min(1, top * 0.4 + ACCENT_R * k * 0.85), math.min(1, top * 0.4 + ACCENT_G * k * 0.85), math.min(1, top * 0.4 + ACCENT_B * k * 0.85), 1))
        elseif PANEL_GRAIN then
            -- Warm dark walnut-tinted button face matching wood themes.
            face:SetGradient("VERTICAL",
                CreateColor(math.min(1, bottom * 1.25 + PANEL_R * 0.45), math.min(1, bottom * 1.05 + PANEL_G * 0.45), math.min(1, bottom * 0.85 + PANEL_B * 0.45), 1),
                CreateColor(math.min(1, top * 1.22 + PANEL_R * 0.55), math.min(1, top * 1.02 + PANEL_G * 0.55), math.min(1, top * 0.84 + PANEL_B * 0.55), 1))
        else
            face:SetGradient("VERTICAL", CreateColor(bottom, bottom, bottom, 1),
                CreateColor(top, top, top, 1))
        end
        -- Lit bevel: on Espresso inline controls, draw sleek 1px satin antique-brass
        -- architectural border matching Knowledge's benchmark tabs & buttons (zero wood clash!).
        local litR, litG, litB
        if sleek then
            local bMul = not enabled and 0.45 or (hovered and 1.12 or (pressed and 0.95 or 0.82))
            for side, edge in pairs(edges) do
                if side == "TOP" or side == "BOTTOM" then edge:SetHeight(pixel)
                else edge:SetWidth(pixel) end
                local topHi = (side == "TOP" or side == "LEFT") and 1.05 or 0.80
                edge:SetColorTexture(
                    math.min(1, 0.72 * bMul * topHi),
                    math.min(1, 0.57 * bMul * topHi),
                    math.min(1, 0.30 * bMul * topHi),
                    enabled and 0.88 or 0.45)
            end
        else
            if enabled and not hovered then
                local flat = Skin.headerTextFlat
                litR, litG, litB = flat[1] or BORDER_R * 0.61, flat[2] or BORDER_G * 0.61, flat[3] or BORDER_B * 0.61
            else
                local gold = enabled and 0.80 or 0.30 / 0.90
                litR, litG, litB = BORDER_R * gold, BORDER_G * gold, BORDER_B * gold
            end
            for side, edge in pairs(edges) do
                if side == "TOP" or side == "BOTTOM" then edge:SetHeight(2 * pixel)
                else edge:SetWidth(2 * pixel) end
                local lit = side == "TOP" or side == "LEFT"
                if pressed then lit = not lit end
                if lit then edge:SetColorTexture(litR, litG, litB, 1)
                else edge:SetColorTexture(0.025, 0.022, 0.018, 1) end
            end
        end
    end
    border.raisedPaint, border.raisedFace, border.raisedEdges = paint, face, edges
    border.raisedRepaint = function() paint(stateEnabled, statePressed, stateHovered) end
    frame:HookScript("OnSizeChanged", function() paint(stateEnabled, statePressed, stateHovered) end)
    paint(true, false, false)
    return paint, border
end

function Skin:RaisedButton(button, style)
    local paint, border = self:RaisedPlate(button, style)
    if border.raisedButton then return border end
    border.raisedButton = true
    local hovered, down = false, false
    local function refresh()
        local enabled = button:IsEnabled()
        paint(enabled, enabled and (down or button:GetButtonState() == "PUSHED"), enabled and hovered)
    end
    button:HookScript("OnEnter", function() hovered = true; refresh() end)
    button:HookScript("OnLeave", function() hovered = false; refresh() end)
    button:HookScript("OnMouseDown", function(_, mouse) if mouse == "LeftButton" then down = true; refresh() end end)
    button:HookScript("OnMouseUp", function() down = false; refresh() end)
    button:HookScript("OnEnable", refresh)
    button:HookScript("OnDisable", function() down = false; refresh() end)
    button:HookScript("OnShow", function() hovered, down = false, false; refresh() end)
    button:HookScript("OnHide", function() hovered, down = false, false end)
    hooksecurefunc(button, "SetButtonState", refresh)
    if button.GetHighlightTexture then
        local highlight = button:GetHighlightTexture()
        if highlight then highlight:SetColorTexture(1, 0.78, 0.42, 0.04) end
    end
    refresh()
    return border
end

-- THE TITLE PLATE: the raised name plate the drawers wear on their top rim
-- (Quests, Bags, Damage, the settings window), for any window. 18 high and at
-- least 76 wide (else the label plus 12 each side) in interface units, whatever
-- the window's own scale; centred, its bottom on the window rim's inner edge;
-- the label in the heading look. `title` is the window's native title
-- FontString: it is concealed (alpha only, it keeps its text and anchors) and
-- followed through its own SetText/SetFormattedText, so the plate changes
-- whenever the window retitles itself. A `text` fixes the label instead.
-- Presentation only: the plate takes no mouse and is a child of the window, so
-- it shows, hides and fades with it. Skin.titlePlates[window] is the plate,
-- plate.paint its raised paint.
local TITLE_W, TITLE_H, TITLE_PAD = 76, 18, 12
Skin.titlePlates = setmetatable({}, weak)
local function updateTitlePlateArt(plate)
    if not plate then return end
    local by = Skin.byFrame[plate]
    local border = by and (by.compact or by.inner or by.dialog)
    if border then
        border.isTitlePlate = true
        updateCornerHardware(border)
    end
    if IS_STUDIO then
        if border then
            border:Hide()
            if border.raisedFace then border.raisedFace:Hide() end
            if border.raisedEdges then
                for _, e in pairs(border.raisedEdges) do e:Hide() end
            end
        end
        local pl = plate.espressoPlaque
        if not pl then
            local function mk(path)
                local t = plate:CreateTexture(nil, "ARTWORK", nil, -2)
                t:SetTexture(path)
                t:SetSnapToPixelGrid(false); t:SetTexelSnappingBias(0)
                t:SetVertexColor(1, 1, 1, 1)
                return t
            end
            pl = { L = mk(ESPRESSO_PLAQUE_L), M = mk(ESPRESSO_PLAQUE_M), R = mk(ESPRESSO_PLAQUE_R) }
            plate.espressoPlaque = pl
        end
        local h = math.max(16, plate:GetHeight() or TITLE_H)
        local ph = h + 10
        local capW = math.floor(ph * 0.92 + 0.5)
        local ext = math.floor(capW * 0.52)
        pl.L:ClearAllPoints()
        pl.L:SetSize(capW, ph)
        pl.L:SetPoint("LEFT", plate, "LEFT", -ext, 0)
        pl.R:ClearAllPoints()
        pl.R:SetSize(capW, ph)
        pl.R:SetPoint("RIGHT", plate, "RIGHT", ext, 0)
        pl.M:ClearAllPoints()
        pl.M:SetHeight(ph)
        pl.M:SetPoint("LEFT", pl.L, "RIGHT", -0.5, 0)
        pl.M:SetPoint("RIGHT", pl.R, "LEFT", 0.5, 0)
        pl.L:Show(); pl.M:Show(); pl.R:Show()
    else
        if plate.espressoPlaque then
            plate.espressoPlaque.L:Hide()
            plate.espressoPlaque.M:Hide()
            plate.espressoPlaque.R:Hide()
        end
        if border then
            border:Show()
            if border.raisedFace then border.raisedFace:Show() end
            if border.raisedEdges then
                for _, e in pairs(border.raisedEdges) do e:Show() end
            end
        end
    end
end
function Skin:StyleTitlePlate(plate)
    if not plate then return end
    if not styledTitlePlates[plate] then
        styledTitlePlates[plate] = true
        if plate.HookScript then
            plate:HookScript("OnSizeChanged", function(self) updateTitlePlateArt(self) end)
        end
    end
    updateTitlePlateArt(plate)
end
local function paintTitlePlate(plate)
    plate.label:SetFont(Skin:HeadingFont(8))
    local color = Skin.headerTextColor
    plate.label:SetTextColor(color[1], color[2], color[3], color[4] or 1)
end
local function fitTitlePlate(plate)
    local owner = plate.owner
    local scale, ui = owner:GetEffectiveScale(), UIParent:GetEffectiveScale()
    if not (scale > 0 and ui > 0) then return end
    -- Match MinimapPanel's standardized plaque scale on Studio themes so every
    -- window title plaque has identical proportions to Quests, Bags, and Damage.
    local targetScale = IS_STUDIO and (ui * Skin:StandardBorderScale()) or ui
    plate:SetScale(targetScale / scale)
    local width = plate.label:GetUnboundedStringWidth()
    if issecretvalue and issecretvalue(width) then width = 0 end
    local minW = IS_STUDIO and 84 or TITLE_W
    local h = IS_STUDIO and 20 or TITLE_H
    plate:SetSize(math.max(minW, math.ceil(width) + TITLE_PAD * 2), h)
    -- The dialog rim's gold ends this far inside the window (FitPanelBorder).
    local inner = styles.dialog.edge * 9 / 13 - styles.dialog.offset
    -- On Espresso/Charcoal, seat the 3D diamond plaque cleanly centered on the top beam.
    local yLift = plate.yLift ~= nil and plate.yLift or (IS_STUDIO and -3.0 or 0)
    plate:ClearAllPoints()
    plate:SetPoint("BOTTOM", owner, "TOP", 0, -inner * scale / targetScale + yLift)
    local rim = Skin.byFrame[owner] and Skin.byFrame[owner].dialog
    local baseLevel = (rim or owner):GetFrameLevel() + 6
    if plate.levelAnchor and plate.levelAnchor.GetFrameLevel then
        baseLevel = math.max(baseLevel, plate.levelAnchor:GetFrameLevel() + (plate.levelOffset or 6))
    end
    plate:SetFrameLevel(baseLevel)
    updateTitlePlateArt(plate)
end
local function followTitle(plate)
    local text = plate.text
    if text == nil and plate.title then text = plate.title:GetText() end
    local secret = issecretvalue and issecretvalue(text)
    plate.label:SetText(text or "")
    plate:SetShown(secret or (text ~= nil and text ~= ""))
    fitTitlePlate(plate)
end
function Skin:TitlePlate(frame, title, text)
    local plate = self.titlePlates[frame]
    if not plate then
        plate = CreateFrame("Frame", nil, frame)
        plate.ignoreInLayout = true
        plate:EnableMouse(false)
        plate.owner, plate.title, plate.text = frame, title, text
        plate.paint = self:RaisedPlate(plate, "compact")
        self:StyleTitlePlate(plate)
        local label = plate:CreateFontString(nil, "OVERLAY")
        label:SetAllPoints(plate); label:SetJustifyH("CENTER"); label:SetWordWrap(false)
        label:SetShadowColor(0, 0, 0, 1); label:SetShadowOffset(1, -1)
        plate.label = label
        paintTitlePlate(plate)
        self.titlePlates[frame] = plate
        if title and text == nil then
            local function retitle() followTitle(plate) end
            hooksecurefunc(title, "SetText", retitle)
            hooksecurefunc(title, "SetFormattedText", retitle)
        end
        -- Keep interface units when the window, or the window holding it (the
        -- world map's border frame), is rescaled.
        local function refit() fitTitlePlate(plate) end
        hooksecurefunc(frame, "SetScale", refit)
        local parent = frame:GetParent()
        if parent and parent ~= UIParent then hooksecurefunc(parent, "SetScale", refit) end
    end
    if title then self:HoldInvisible(title) end
    followTitle(plate)
    return plate
end
-- A native text the plate replaces stays invisible, whatever later repaints
-- it: alpha 0 and hidden. It keeps its text and anchors, so the plate still
-- reads it. Alpha alone did not hold on the character sheet: its name showed
-- twice (each open retitles it; SetTitleColor writes a colour with alpha 1).
local held = setmetatable({}, weak)
function Skin:HoldInvisible(region)
    if not region or not region.SetAlpha then return end
    region:SetAlpha(0)
    if region.Hide then region:Hide() end
    if held[region] then return end
    held[region] = true
    hooksecurefunc(region, "SetAlpha", function(text, alpha)
        if alpha ~= 0 then text:SetAlpha(0) end
    end)
    if region.Show then hooksecurefunc(region, "Show", function(text) text:Hide() end) end
    if region.SetShown then
        hooksecurefunc(region, "SetShown", function(text, shown) if shown then text:Hide() end end)
    end
end
Skin:OnTheme(function()
    for _, plate in pairs(Skin.titlePlates) do paintTitlePlate(plate); fitTitlePlate(plate) end
    for plate in pairs(styledTitlePlates) do updateTitlePlateArt(plate) end
end)

-- THE DRAWER ARROW: the minimap panel's side handle (the damage meter's, the
-- quest list's map arrows). The tinted scrollbar arrow (handle.arrow), 18 x 22,
-- its name (handle.label) shown above it while the mouse is over it.
-- `template` makes it, e.g., a secure action button. Callers anchor it, act on
-- its click and turn it with PointDrawerArrow.
function Skin:DrawerArrow(parent, name, template)
    local handle = CreateFrame("Button", nil, parent, template)
    handle.ignoreInLayout = true
    handle:SetSize(18, 22)
    handle:RegisterForClicks("LeftButtonUp")
    local arrow = handle:CreateTexture(nil, "ARTWORK")
    arrow:SetTexture([[Interface\Buttons\UI-ScrollBar-ScrollUpButton-Up]])
    arrow:SetPoint("CENTER"); arrow:SetSize(22, 18)
    self:TintChrome(arrow)
    handle.arrow = arrow
    local color = self.headerTextColor
    local label = ns.OptionWidgets:Label(handle, name, 10, color[1], color[2], color[3])
    label:SetPoint("BOTTOM", handle, "TOP", 0, 2); label:Hide()
    handle.label = label
    handle:HookScript("OnEnter", function() label:Show() end)
    handle:HookScript("OnLeave", function() label:Hide() end)
    handle:HookScript("OnHide", function() label:Hide() end)
    return handle
end
-- 'left' or 'right'. The art points up; a texture rotation is legal in combat.
function Skin:PointDrawerArrow(handle, direction)
    handle.arrow:SetRotation(direction == "left" and math.pi / 2 or -math.pi / 2)
end

local function menuButton(button)
    if ns.NativeText then ns.NativeText:Frame(button) end
    if button.squancherDarkMenu then return end
    button.squancherDarkMenu = true
    -- ThreeSlice updates its atlas on every state change; keep only native input.
    hide(button.Left); hide(button.Center); hide(button.Right)
    Skin:RaisedButton(button, "compact")
end

function Skin:Menu()
    local menu = GameMenuFrame
    if not menu then return end
    if ns.NativeText and menu.Header then
        for _, region in ipairs({menu.Header:GetRegions()}) do
            if region.IsObjectType and region:IsObjectType("FontString") then ns.NativeText:Header(region) end
        end
    end
    if not menu.squancherDarkMenu then
        menu.squancherDarkMenu = true
        hide(menu.Border); hide(menu.NineSlice)
        -- Keep native title text above a raised charcoal and gold title plate.
        if menu.Header and menu.Header.GetRegions then
            for _, region in ipairs({menu.Header:GetRegions()}) do
                if region.GetObjectType and region:GetObjectType() == "Texture" then
                    hide(region)
                end
            end
            self:RaisedPlate(menu.Header, "compact")
        end
        local border = self:Panel(menu, "dialog", 0)
        -- Match the translucent chat/quest body; raised controls own their faces.
        local background = menu:CreateTexture(nil, "BACKGROUND", nil, -8)
        self:StylePanelBackground(background, border)
        self.menuBackground = background
        -- Clean Squanch-On Hub launcher tucked beneath the Escape menu (never
        -- mutates GameMenuFrame's secure buttonPool or Layout).
        if not self.menuHubButton then
            local hub = CreateFrame("Button", "SquanchOnGameMenuHubButton", menu)
            hub:SetSize(184, 26)
            hub:SetPoint("TOP", menu, "BOTTOM", 0, -10)
            hub:RegisterForClicks("LeftButtonUp")
            local label = hub:CreateFontString(nil, "OVERLAY")
            label:SetFont(self:HeadingFont(11))
            label:SetPoint("CENTER")
            label:SetText("Squanch-On UI")
            hub.label = label
            self:RaisedButton(hub, "compact")
            local function tintLabel()
                local c = Skin.headerTextColor
                label:SetTextColor(c[1], c[2], c[3], 1)
            end
            tintLabel()
            self:OnTheme(tintLabel)
            hub:SetScript("OnClick", function()
                if HideUIPanel and GameMenuFrame then pcall(HideUIPanel, GameMenuFrame) end
                if ns.VisualMenu and ns.VisualMenu.Open then ns.VisualMenu:Open()
                elseif ns.OpenOptions then ns:OpenOptions() end
            end)
            self.menuHubButton = hub
        end
        menu:HookScript("OnShow", function() Skin:Menu() end)
        if menu.AddButton then
            hooksecurefunc(menu, "AddButton", function() Skin:Menu() end)
        end
    end
    if menu.buttonPool and menu.buttonPool.EnumerateActive then
        for button in menu.buttonPool:EnumerateActive() do menuButton(button) end
    else
        for _, button in ipairs({menu:GetChildren()}) do
            if button.GetObjectType and button:GetObjectType() == "Button" then menuButton(button) end
        end
    end
end

function Skin:Minimap()
    local map = Minimap
    if not map then return end
    -- These are the exact native extras suppressed by the former map owner.
    for _, name in ipairs({"GameTimeFrame", "TimeManagerClockButton", "MiniMapMailBorder",
        "MinimapNorthTag", "MiniMapWorldMapButton", "MinimapZoneTextButton",
        "MinimapCompassTexture", "MinimapCompassTextureUnderlay", "MinimapBorder", "MinimapBorderTop"}) do
        conceal(_G[name])
    end
    conceal(map.ZoomIn); conceal(map.ZoomOut)
    local cluster = MinimapCluster
    if cluster then
        conceal(cluster.ZoneTextButton); conceal(cluster.DielFrame)
        if cluster.MinimapContainer then conceal(cluster.MinimapContainer.PlayerCoords) end
    end
    -- Formerly anchored to the calendar at the screen's top right; source
    -- compartment placement is the map's RIGHT, offset(-5,+10), size18.
    local compartment = AddonCompartmentFrame
    if compartment and not self.compartmentPlaced then
        self.compartmentPlaced = true
        compartment:SetParent(map)
        compartment:ClearAllPoints()
        compartment:SetPoint("RIGHT", map, "RIGHT", -5, 10)
        compartment:SetSize(18,18)
        compartment:SetFrameStrata("MEDIUM"); compartment:SetFrameLevel(math.max(20, (map:GetFrameLevel() or 11) + 15))
        if compartment.Text then
            compartment.Text:SetFont(ns.Media:Resolve("font","Expressway"),13,"")
            compartment.Text:SetShadowColor(0,0,0,1); compartment.Text:SetShadowOffset(1,-1)
        end
    end
    if self.minimapPlaced then return end
    self.minimapPlaced = true
    map:SetParent(UIParent)
    map:ClearAllPoints()
    -- Current saved runtime geometry, anchored relative to the bottom-centre.
    -- UI units inherit the current scale. These are never physical-screen pixels.
    map:SetPoint("BOTTOMLEFT", UIParent, "BOTTOM", 434.86669921875, 81.0667037963867)
    map:SetSize(174.933349609375, 174.933349609375)
    map:SetMaskTexture(WHITE)
    local rim = self:Panel(map, "minimap", 0)
    rim:SetFrameStrata("BACKGROUND")
    hide(MinimapBorder); hide(MinimapBorderTop)
    hide(MinimapCompassTexture); hide(MinimapCompassTextureUnderlay)
    if cluster then
        hide(cluster.ZoneTextButton)
        if cluster.MinimapContainer then
            -- Remove the empty native container's hit area; the map owns input.
            cluster.MinimapContainer:EnableMouse(false)
        end
        cluster:EnableMouse(false)
        if cluster.IndicatorFrame then
            cluster.IndicatorFrame:SetParent(map)
            cluster.IndicatorFrame:ClearAllPoints()
            cluster.IndicatorFrame:SetPoint("TOPRIGHT", map, "TOPRIGHT", 3, 4)
            cluster.IndicatorFrame:SetFrameStrata("MEDIUM")
            cluster.IndicatorFrame:SetFrameLevel(math.max(20, (map:GetFrameLevel() or 11) + 15))
        end
        -- Keep the tracking menu reachable on the square map.
        if cluster.Tracking then
            cluster.Tracking:SetParent(map)
            cluster.Tracking:ClearAllPoints()
            cluster.Tracking:SetPoint("BOTTOMLEFT", map, "BOTTOMLEFT", 3, 3)
            cluster.Tracking:SetScale(1.2)
            cluster.Tracking:SetFrameStrata("MEDIUM")
            cluster.Tracking:SetFrameLevel(math.max(20, (map:GetFrameLevel() or 11) + 15))
        end
    end
    -- The active runtime has calendar.hide=true; do not reintroduce it.
    hide(GameTimeFrame)
    -- Conventional minimap shape hint for native-compatible addon launchers.
    if not GetMinimapShape then
        _G.GetMinimapShape = function() return "SQUARE" end
    end

end

local function stripRegions(owner)
    if not owner or not owner.GetRegions then return end
    for _,region in ipairs({owner:GetRegions()}) do
        if region.GetObjectType and region:GetObjectType()=="Texture" then region:SetAlpha(0) end
    end
end

-- Native hover fades explicitly raise these textures' alpha. Hide the retired
-- chrome rather than fighting its fade; the custom panel remains the fill owner.
local hiddenChatChrome = setmetatable({}, {__mode="k"})
local function hideNativeChatChrome(chat)
    local name = chat:GetName()
    for _, suffix in ipairs(CHAT_FRAME_TEXTURES or {}) do
        local region = chat[suffix] or _G[name..suffix]
        if region and region.IsObjectType and region:IsObjectType("Texture") then
            if UIFrameFadeRemoveFrame then UIFrameFadeRemoveFrame(region) end
            region:Hide()
            if not hiddenChatChrome[region] then
                hiddenChatChrome[region] = true
                hooksecurefunc(region, "Show", function(self) self:Hide() end)
            end
        end
    end
end

local function nativeTabAlpha(chat)
    local name=chat and chat.GetName and chat:GetName()
    if not name or not name:match("^ChatFrame%d+$") then return end
    local tab=_G[name.."Tab"]
    if not tab then return end
    local selected=not chat.isDocked or (GeneralDockManager and FCFDock_GetSelectedWindow
        and chat==FCFDock_GetSelectedWindow(GeneralDockManager))
    local alpha=selected and 1 or .6
    -- Native per-tab storage isolates this presentation write from later secure
    -- readers. Both hover endpoints match the original always-readable tab style.
    if UIFrameFadeRemoveFrame then UIFrameFadeRemoveFrame(tab) end
    if ChatFrameUtil and ChatFrameUtil.SetTabAlphas then ChatFrameUtil.SetTabAlphas(tab,alpha,alpha) end
    tab:SetAlpha(alpha)
end

local chatTabPlates = {}
local function chatBorderWidth(frame)
    return 2 * PixelUtil.GetPixelToUIUnitFactor() / frame:GetEffectiveScale()
end
-- The compact panel rim is a scale-1 child of the chat panel, so its painted
-- inner boundary (FitPanelBackground's 9/13 rule) is constant in panel units.
local function chatInnerInset()
    return styles.compact.edge * 9 / 13 - styles.compact.offset
end
local function fitChatTabBorder(tab, state)
    local border = state.border
    -- Blizzard reparents docked tabs. Keep their rim above the native face.
    border:SetFrameStrata(tab:GetFrameStrata())
    border:SetFrameLevel(tab:GetFrameLevel()+1)
    -- Docked on the panel, the panel rim is the General tab's left edge; only
    -- an undocked General tab needs its own.
    if tab==ChatFrame1Tab then state.joinedLeft=state.docked and Skin.chatDockPlaced and true or false end
    local width = chatBorderWidth(tab)
    local topInset = state.docked and 0 or -width
    local botInset = state.docked and 0 or width
    border.raisedFace:ClearAllPoints()
    border.raisedFace:SetPoint("TOPLEFT", tab, "TOPLEFT", state.joinedLeft and 0 or width, topInset)
    border.raisedFace:SetPoint("BOTTOMRIGHT", tab, "BOTTOMRIGHT", -width, botInset)
    -- Full-width top/bottom own the corners; one right edge owns each seam.
    for _, side in ipairs({"Top", "Bottom"}) do
        local edge = border[side.."Edge"]
        if side == "Top" then atlasSlice(edge, 13, 5, 42, 9)
        else atlasSlice(edge, 13, 46, 42, 50) end
        edge:ClearAllPoints()
        edge:SetPoint(side:upper().."LEFT", tab, side:upper().."LEFT")
        edge:SetPoint(side:upper().."RIGHT", tab, side:upper().."RIGHT")
        edge:SetHeight(width)
        -- Docked tabs sit flush between the panel's top rim and the dock's
        -- continuous bottom rule, so omit both redundant horizontal slivers.
        edge:SetShown(not state.docked)
    end
    for _, side in ipairs({"Left", "Right"}) do
        local edge = border[side.."Edge"]
        -- The native left slice collapses to shadow at two physical pixels.
        -- Use the visible right bevel on both sides of these thin tab rims.
        atlasSlice(edge, 46, 13, 50, 42)
        local inset = side == "Left" and 0 or -width
        edge:ClearAllPoints()
        edge:SetPoint("TOPLEFT", tab, "TOP"..side:upper(), inset, topInset)
        edge:SetPoint("BOTTOMLEFT", tab, "BOTTOM"..side:upper(), inset, botInset)
        edge:SetWidth(width)
        edge:SetShown(side == "Right" or not state.joinedLeft)
    end
end
local function nativeTabStyle(tab, selected, joinedLeft)
    local name=tab and tab.GetName and tab:GetName()
    if not name or not name:match("^ChatFrame%d+Tab$") or not tab.Text then return end
    for _,state in ipairs({"","Selected","Active","Highlight"}) do
        for _,side in ipairs({"Left","Middle","Right"}) do
            local region=tab[state..side] or _G[name..state..side]
            if region then region:SetAlpha(0) end
        end
    end
    tab.Text:SetFont(ns.Media:Resolve("font",Skin:ChatSetting("tabFont")),Skin:ChatSetting("tabSize"),"OUTLINE")
    tab:SetHeight(Skin:ChatSetting("tabHeight"))
    tab.Text:ClearAllPoints();tab.Text:SetPoint("CENTER",tab,"CENTER",0,-1)
    local state = chatTabPlates[tab]
    if not state then
        local paint, border = Skin:RaisedPlate(tab, "inner")
        border.isChatTab = true
        state = { selected=false, hovered=false, down=false, border=border }
        chatTabPlates[tab] = state
        for _, edge in pairs(border.raisedEdges) do edge:Hide() end
        for _, corner in ipairs({"TopLeftCorner", "TopRightCorner", "BottomLeftCorner", "BottomRightCorner"}) do
            border[corner]:Hide()
        end
        tab:HookScript("OnSizeChanged", function() fitChatTabBorder(tab, state) end)
        local function refresh()
            local enabled = tab:IsEnabled()
            paint(enabled, enabled and (state.selected or state.down), enabled and state.hovered)
        end
        state.refresh = refresh
        tab:HookScript("OnEnter", function() state.hovered=true;refresh() end)
        tab:HookScript("OnLeave", function() state.hovered=false;state.down=false;refresh() end)
        tab:HookScript("OnMouseDown", function(_, mouse) if mouse=="LeftButton" then state.down=true;refresh() end end)
        tab:HookScript("OnMouseUp", function() state.down=false;refresh() end)
        tab:HookScript("OnDragStop", function() state.down=false;refresh() end)
        tab:HookScript("OnShow", function() state.hovered=false;state.down=false;refresh() end)
        tab:HookScript("OnHide", function() state.hovered=false;state.down=false end)
        tab:HookScript("OnEnable", refresh)
        tab:HookScript("OnDisable", refresh)
    end
    if joinedLeft ~= nil then state.joinedLeft = joinedLeft end
    local chat = _G[name:sub(1, -4)]
    state.docked = chat and chat.isDocked and Skin.chatTabDivider ~= nil
    if not chat or not chat.isDocked then state.joinedLeft = false end
    state.selected = selected and true or false
    state.refresh()
    fitChatTabBorder(tab, state)
    local title=FCF_GetChatWindowInfo and FCF_GetChatWindowInfo(tab:GetID())
    if not title or issecretvalue and issecretvalue(title) then return end
    -- The raised face carries selection; native docking, alerts and input stay intact.
    tab.Text:SetText(title)
    -- An unselected tab is this heading gold under the client's own 0.6 tab alpha.
    if selected then
        if IS_STUDIO then tab.Text:SetTextColor(1, 0.95, 0.84) else tab.Text:SetTextColor(1, 1, 1) end
    else
        local h=Skin.headerTextColor
        tab.Text:SetTextColor(h[1],h[2],h[3])
    end
end

local chatStyleRequested = setmetatable({}, { __mode = "k" })
-- Native dynamic tabs use an extra -1 offset and resize after the color hook.
-- Keep native widths/order/scrolling, then align the whole row and its labels.
function Skin:AlignChatTabs(dock)
    if dock ~= GeneralDockManager or not self.chatDockPlaced then return end
    local scroll = dock.scrollFrame
    local child = scroll and scroll:GetScrollChild()
    if not child then return end
    for i = 1, scroll:GetNumPoints() do
        local point, relative, relativePoint, x = scroll:GetPoint(i)
        if point == "BOTTOMRIGHT" then
            scroll:SetPoint(point, relative, relativePoint, x, 0)
            break
        end
    end
    local tabHeight = self:ChatSetting("tabHeight")
    scroll:SetHeight(tabHeight);child:SetHeight(tabHeight)
    local lastStatic, lastDynamic
    local hasStatic = false
    for _, chat in ipairs(dock.DOCKED_CHAT_FRAMES or {}) do
        if chat.isStaticDocked then hasStatic = true;break end
    end
    local selected = FCFDock_GetSelectedWindow(dock)
    for _, chat in ipairs(dock.DOCKED_CHAT_FRAMES or {}) do
        local tab = _G[chat:GetName().."Tab"]
        -- A window docked after login is styled once, when it first appears here.
        if not chat.squancherChatStyled and not chatStyleRequested[chat] and chat:GetID() <= (NUM_CHAT_WINDOWS or 10) then
            chatStyleRequested[chat] = true
            C_Timer.After(0, function()
                if InCombatLockdown() then Skin.pending = true; return end
                Skin:Chat(); Skin:LayoutChat()
            end)
        end
        if tab then
            local joined
            if chat.isStaticDocked then
                joined = lastStatic ~= nil
                if lastStatic then
                    tab:SetPoint("LEFT", lastStatic, "RIGHT", 0, 0)
                else
                    -- The primary tab starts exactly on the dock's left edge,
                    -- which is the panel rim's painted inner boundary.
                    for i = 1, tab:GetNumPoints() do
                        local point, relative, relativePoint, _, y = tab:GetPoint(i)
                        if relative == dock and point:find("LEFT") then
                            tab:SetPoint(point, relative, relativePoint, 0, y)
                            break
                        end
                    end
                end
                -- The first tab sits on the panel rim, which is its left edge:
                -- its own left line would double it with a dark pixel between.
                joined = true
                lastStatic = tab
            else
                joined = lastDynamic ~= nil or hasStatic
                tab:SetPoint("LEFT", lastDynamic or child, lastDynamic and "RIGHT" or "LEFT", 0, 0)
                lastDynamic = tab
            end
            nativeTabStyle(tab, chat == selected, joined)
        end
    end
    -- The voice control lives in the unified chatIconStrip when enabled;
    -- otherwise it follows the last chat tab.
    local voice = ChatFrameChannelButton
    local last = dock.overflowButton and dock.overflowButton:IsShown() and dock.overflowButton or lastDynamic or lastStatic
    if voice and voice.squancherPinned and last and not self.chatIconStrip then
        voice:ClearAllPoints()
        voice:SetPoint("LEFT", last, "RIGHT", 2, 0)
    end
end

-- Header icon strip: micro buttons, then Friends, ending on the panel rim's
-- inner right boundary. The panel's top rim, right rim and tab divider are its
-- outer edges; each cell owns only one thin seam on its left, drawn with the
-- chat tabs' seam slice and thickness. NativeActionBars supplies cell widths
-- in panel units, from the right rim leftward.
function Skin:FitChatIconStrip(widths)
    local strip = self.chatIconStrip
    if not strip then return end
    local width = chatBorderWidth(strip)
    local x = 0
    for index, cell in ipairs(widths) do
        x = x + cell
        local seam = strip.seams[index]
        if not seam then
            seam = strip:CreateTexture(nil, "BORDER")
            atlasSlice(seam, 46, 13, 50, 42)
            seam:SetAlpha(BORDER_ALPHA)
            rimAlphaRegions[seam] = true
            strip.seams[index] = seam
        end
        seam:ClearAllPoints()
        -- End on the divider's upper edge so the junction is not doubled.
        seam:SetPoint("TOPLEFT", strip, "TOPRIGHT", -x, 0)
        seam:SetPoint("BOTTOMLEFT", strip, "BOTTOMRIGHT", -x, width * .5)
        seam:SetWidth(width)
        seam:Show()
    end
    for index = #widths + 1, #strip.seams do strip.seams[index]:Hide() end
    strip:SetWidth(math.max(1, x))
end

-- Friends is the strip's last cell: a micro-button-sized cell with no chrome
-- of its own. Native click, tooltip, count and toasts stay with the button.
function Skin:PinChatFriends(width, height, cellScale, gap, lift)
    local friends, strip = QuickJoinToastButton, self.chatIconStrip
    if not friends or not strip or friends.squancherPinning then return end
    -- A plain button: a toast's ChatAlertFrame:UpdateAnchors re-anchors it in
    -- combat too, so pin it then unless a secure frame now depends on it.
    if InCombatLockdown() and (friends:IsProtected() or friends:IsAnchoringRestricted()) then self.pending = true; return end
    if not self:ChatSetting("friends") then
        -- Hidden, NativeActionBars leaves the cell out of the strip.
        if friends:IsShown() then self.chatFriendsHidden = true; friends:Hide() end
        return
    end
    if width then self.chatIconCell = { width, height, cellScale, gap or 0, lift or 0 } end
    local cell = self.chatIconCell or { 32, 40, 0.5, 0, 0 }
    friends.squancherPinning = true
    friends:SetParent(self.chatPanel);friends:ClearAllPoints()
    friends:SetSize(cell[1], cell[2]);friends:SetScale(cell[3])
    -- One pixel clear of the right rim, like every cell's art.
    friends:SetPoint("RIGHT", strip, "RIGHT", -(cell[4] or 0) / cell[3], (cell[5] or 0) / cell[3])
    friends:SetFrameStrata("LOW")
    friends:SetFrameLevel(self.chatPanel:GetFrameLevel() + 8)
    friends.squancherPinning = nil
    self:FitChatToasts()
end

-- Friend-online and quick-join toasts sit as one compact strip on the chat
-- panel's top edge: 70% of native size, painted rims aligned with the panel's
-- left rim and a 2-unit gap above its top rim. Native icon, text, click, sound
-- and fade animations stay with the toast; only its anchor, scale and chrome
-- change. DIALOG (BNToastFrame's native strata) keeps the transient toast
-- above any drawer window opened on the same edge.
local CHAT_TOAST_GAP, CHAT_TOAST_TEXT = 2, 8
function Skin:FitChatToast(toast)
    local panel = self.chatPanel
    if not toast or not panel or toast.squancherToastFitting or not self:ChatSetting("toastTheme") then return end
    toast.squancherToastFitting = true
    local parent = toast:GetParent() or UIParent
    local panelScale, parentScale = panel:GetEffectiveScale(), parent:GetEffectiveScale()
    local width = toast:GetWidth()
    local scale = self:ChatSetting("toastScale")
    if width > 0 then scale = math.min(scale, panel:GetWidth() / width) end
    toast:SetScale(scale * panelScale / parentScale)
    local ratio = panelScale / toast:GetEffectiveScale()
    -- Quick-join toasts are permanently shown frames whose own art fades in and
    -- out; a rim and fill on them would sit above the chat as an empty box.
    if toast ~= BNToastFrame then
        toast:SetFrameStrata("DIALOG")
        toast:ClearAllPoints()
        toast:SetPoint("BOTTOMLEFT", panel, "TOPLEFT", 0, CHAT_TOAST_GAP * ratio)
        toast.squancherToastFitting = nil
        return
    end
    local border = self:Panel(toast, "compact", 0)
    -- Keep the standardized border thickness instead of shrinking with the toast.
    border:SetScale(ratio * (IS_STUDIO and self:StandardBorderScale() or 1))
    self:FitPanelBorder(border, toast, styles.compact)
    if border.TopLeftCorner and self.RefreshBorderEdges then self:RefreshBorderEdges(border) end
    if not toast.squancherToastFill then
        toast.squancherToastFill = toast:CreateTexture(nil, "BACKGROUND", nil, -8)
        if toast.NineSlice then toast.NineSlice:SetAlpha(0) end
        if toast.GetBackdrop and toast:GetBackdrop() then
            toast:SetBackdropColor(0, 0, 0, 0);toast:SetBackdropBorderColor(0, 0, 0, 0)
        end
        if toast.Background then toast.Background:SetAlpha(0) end
        local name = toast:GetName()
        local glow = toast.glowFrame or name and _G[name .. "GlowFrame"]
        if glow then glow:SetAlpha(0) end
    end
    self:StylePanelBackground(toast.squancherToastFill, border)
    -- Body text keeps at least the shared 8-unit size after scaling.
    local floor = CHAT_TOAST_TEXT * ratio
    for _, region in ipairs({ toast:GetRegions() }) do
        if region:GetObjectType() == "FontString" then
            local file, size, flags = region:GetFont()
            if file and size and size < floor - 0.01 then region:SetFont(file, floor, flags) end
        end
    end
    toast:SetFrameStrata("DIALOG")
    -- Both rims paint (edge*2/13 - offset) outside their frames, in panel units.
    local paint = self:RimOuterWidth("compact")
    toast:ClearAllPoints()
    toast:SetPoint("BOTTOMLEFT", panel, "TOPLEFT", 0, (2 * paint + CHAT_TOAST_GAP) * ratio)
    toast.squancherToastFitting = nil
end

function Skin:FitChatToasts()
    local friends = QuickJoinToastButton
    -- Any of these may be absent on this client; a table would stop at a gap.
    local function own(toast)
        if type(toast) ~= "table" or not toast.SetPoint then return end
        if not toast.squancherToastHooked then
            toast.squancherToastHooked = true
            local function fit() Skin:FitChatToast(toast) end
            -- Blizzard's UpdateAnchor and toast animations re-anchor via SetPoint.
            hooksecurefunc(toast, "SetPoint", fit)
            toast:HookScript("OnShow", fit)
        end
        self:FitChatToast(toast)
    end
    own(BNToastFrame)
    if friends then own(friends.Toast);own(friends.Toast2) end
end

-- Rename the existing primary window once; its normal conversation/reward
-- subscriptions and native zone channels already form the desired General view.
function Skin:ConfigureGeneralChat()
    local settings=SquanchOnDB
    local character=UnitGUID("player")
    if not settings or not character or not ChatFrame1 or InCombatLockdown() then return end
    settings.generalChat20261110=settings.generalChat20261110 or {}
    if settings.generalChat20261110[character] then return end
    local before=GetChatWindowInfo(1)
    if before~="G, S & W" then return end
    local record={before=before,after=GENERAL or "General",groups={}}
    for _,group in pairs(ChatFrame1.messageTypeList or {}) do
        record.groups[#record.groups+1]=group
    end
    FCF_SetWindowName(ChatFrame1,record.after)
    -- The observed extra General window has no subscriptions. Close it only
    -- after confirming it also has no history; preserve any history as Archive.
    local duplicate=ChatFrame4
    if duplicate and not duplicate.isTemporary and GetChatWindowInfo(4)==record.after
        and type(duplicate.messageTypeList)=="table" and not next(duplicate.messageTypeList)
        and type(duplicate.channelList)=="table" and not next(duplicate.channelList)
        and type(duplicate.zoneChannelList)=="table" and not next(duplicate.zoneChannelList) then
        record.duplicate={before=record.after,docked=duplicate.isDocked and true or false}
        if duplicate:GetNumMessages()==0 then
            FCF_Close(duplicate)
            record.duplicate.action="closed_empty"
        else
            FCF_SetWindowName(duplicate,"Archive")
            record.duplicate.action="renamed_archive"
        end
    end
    settings.generalChat20261110[character]=record
    if GeneralDockManager then FCFDock_UpdateTabs(GeneralDockManager,true) end
end

function Skin:Chat()
    self:ConfigureGeneralChat()
    local settings=SquanchOnDB
    if settings and settings.chatTimestampRestored~=2 then
        -- Native formatter uses this string verbatim; source brackets and its
        -- custom RGB(.7,.7,.7) colour are literal parts of the format.
        C_CVar.SetCVar("showTimestamps", self.chatTimestampFormat)
        settings.chatTimestampRestored=2
    end
    if not self.chatCompactPrefixInstalled and ChatFrameUtil and ChatFrameUtil.ResolvePrefixedChannelName then
        self.chatCompactPrefixInstalled=true
        local resolve=ChatFrameUtil.ResolvePrefixedChannelName
        -- This helper supplies display text only. Native MessageFormatter keeps
        -- the actual channel hyperlink ID, message/event owner and metadata.
        ChatFrameUtil.ResolvePrefixedChannelName=function(channel)
            if Skin:ChatSetting("compactChannels") and type(channel)=="string" and (not issecretvalue or not issecretvalue(channel)) then
                local number=channel:match("^([1-9]%d*)%. ")
                if number then return number end
            end
            return resolve(channel)
        end
    end
    if not ChatFrame1 then return end
    if not self.chatPlaced then
        self.chatPlaced=true
        local panel=CreateFrame("Frame","SquancherChatPanel",UIParent)
        panel:SetFrameStrata("BACKGROUND");panel:SetFrameLevel(300)
        mouseTransparent(panel)
        panel:SetPoint("BOTTOMLEFT",UIParent,"BOTTOM",-783.3333740234375,30)
        panel:SetSize(349.86669921875,174.933349609375)
        self.chatPanel=panel
        local fill=panel:CreateTexture(nil,"BACKGROUND",nil,-8)
        fill:SetAllPoints(panel)
        -- Actual old panelColor. The black ADD aura never darkened this fill.
        paintFill(fill, true)
        local rim=self:Panel(panel,"compact",0);rim:SetFrameStrata("BACKGROUND")
        self.chatBackground=fill
        self:FitPanelBackground(fill,rim)
    end
    local panel=self.chatPanel
    local selected=GeneralDockManager and FCFDock_GetSelectedWindow and FCFDock_GetSelectedWindow(GeneralDockManager)
    local font=ns.Media:Resolve("font","Bui Homizio")
    -- Ordinary chat text shares the owner-requested 8-point body size.
    for i=1,NUM_CHAT_WINDOWS or 10 do
        local chat=_G["ChatFrame"..i]
        if chat and (i==1 or chat.isDocked) then
            if not chat.squancherChatStyled then
                chat.squancherChatStyled=true
                chat:SetParent(panel);chat:SetFrameStrata("BACKGROUND");chat:SetFrameLevel(304)
                chat:ClearAllPoints();chat:SetPoint("BOTTOMLEFT",panel,"BOTTOMLEFT",5,5)
                chat:SetSize(340,i==2 and 116 or 140)
                -- Size is presentation only; native chat geometry stays intact.
                local size=8
                chat:SetFont(font,size,"");chat:SetShadowColor(0,0,0,1);chat:SetShadowOffset(1,-1)
                chat:SetClampRectInsets(0,0,0,0);chat:SetClampedToScreen(false)
                if chat.FontStringContainer then
                    chat.FontStringContainer:ClearAllPoints()
                    chat.FontStringContainer:SetPoint("TOPLEFT",chat,"TOPLEFT",-3,3)
                    chat.FontStringContainer:SetPoint("BOTTOMRIGHT",chat,"BOTTOMRIGHT",3,-3)
                end
                local editbox=chat.editBox or _G["ChatFrame"..i.."EditBox"]
                if editbox then
                    stripRegions(editbox)
                    for _,part in ipairs({"focusLeft","focusMid","focusRight"}) do
                        if editbox[part] then editbox[part]:SetAlpha(0) end
                    end
                    local fittingEntry
                    local function fitEntry()
                        if fittingEntry or InCombatLockdown() then return end
                        fittingEntry=true
                        local gap = Skin:StackedGap("compact", "dialog")
                        editbox:ClearAllPoints()
                        editbox:SetPoint("BOTTOMLEFT",panel,"TOPLEFT",0,gap)
                        editbox:SetPoint("TOPRIGHT",panel,"TOPRIGHT",0,22+gap)
                        fittingEntry=nil
                    end
                    fitEntry()
                    hooksecurefunc(editbox,"SetPoint",fitEntry)
                    editbox:HookScript("OnShow",fitEntry)
                    editbox:SetFont(font,size,"");editbox:SetShadowColor(0,0,0,1);editbox:SetShadowOffset(1,-1)
                    if editbox.header then editbox.header:SetFont(font,size,"") end
                    local bg=editbox:CreateTexture(nil,"BACKGROUND",nil,-8)
                    paintFill(bg)
                    local entryRim=self:Panel(editbox,"dialog",0,{ sideEdgeHardware = true })
                    self:FitPanelBackground(bg,entryRim)
                    local function entryFocus()
                        fitEntry()
                        local focused=editbox:HasFocus()
                        bg:SetShown(focused);entryRim:SetShown(focused)
                        if focused then self:RefreshBorderEdges(entryRim) end
                    end
                    editbox:HookScript("OnEditFocusGained",entryFocus)
                    editbox:HookScript("OnEditFocusLost",entryFocus)
                    entryFocus()
                end
            end
            -- Default floating chat art adds another black background and chrome.
            -- Source removed all these regions and hid the side/scroll controls.
            stripRegions(chat)
            hideNativeChatChrome(chat)
            conceal(chat.buttonFrame);conceal(chat.ScrollBar);conceal(chat.ScrollToBottomButton)
            conceal(_G["ChatFrame"..i.."ThumbTexture"]);conceal(_G["ChatFrame"..i.."MinimizeButton"])
            nativeTabStyle(_G["ChatFrame"..i.."Tab"],chat==selected)
            nativeTabAlpha(chat)
        end
    end
    local dock=GeneralDockManager
    if dock and not self.chatDockPlaced then
        self.chatDockPlaced=true
        dock:SetParent(panel);dock:ClearAllPoints()
        -- Tabs sit flush on the panel rim's painted inner top/left boundaries,
        -- aligned with chatIconStrip instead of poking up into the top rim.
        local inset=chatInnerInset()
        dock:SetPoint("TOPLEFT",panel,"TOPLEFT",inset,-inset)
        dock:SetPoint("TOPRIGHT",panel,"TOPRIGHT",-inset,-inset)
    end
    if dock then
        local tabHeight=self:ChatSetting("tabHeight")
        dock:SetHeight(tabHeight)
        if GeneralDockManagerScrollFrame then GeneralDockManagerScrollFrame:SetHeight(tabHeight) end
        if GeneralDockManagerScrollFrameChild then GeneralDockManagerScrollFrameChild:SetHeight(tabHeight) end
    end
    if dock and not self.chatTabDivider then
        local line = panel:CreateTexture(nil, "BORDER")
        -- Three physical pixels, with the extra pixel below the tab faces.
        -- Keep the top aligned with the vertical rims so the corners stay closed.
        -- A solid gold rule avoids dark bands from the compressed atlas strip.
        line:SetColorTexture(BORDER_R * .5, BORDER_G * .5, BORDER_B * .5, 1)
        self:TintChrome(line)
        local width = chatBorderWidth(panel)
        line:SetAlpha(1)
        line:SetHeight(width * 1.5)
        line:SetPoint("BOTTOMLEFT", dock, "BOTTOMLEFT", 0, -width * .5)
        line:SetPoint("BOTTOMRIGHT", dock, "BOTTOMRIGHT", 0, -width * .5)
        self.chatTabDivider = line
    end
    if dock and not self.chatIconStrip and self:ChatSetting("iconStrip") then
        -- Top rim boundary down to the tab divider, flush with the right rim.
        local strip=CreateFrame("Frame",nil,panel)
        mouseTransparent(strip)
        strip:SetFrameStrata("BACKGROUND");strip:SetFrameLevel(panel:GetFrameLevel()+2)
        local inset=chatInnerInset()
        strip:SetPoint("TOPRIGHT",panel,"TOPRIGHT",-inset,-inset)
        strip:SetPoint("BOTTOMRIGHT",dock,"BOTTOMRIGHT")
        strip:SetWidth(1)
        strip.seams={}
        self.chatIconStrip=strip
    end
    -- Keep the original native voice action in the tab row, immediately right of
    -- the last tab (AlignChatTabs anchors it); remove its default button chrome
    -- and the separate TTS frame omitted by the old owner.
    local voice=ChatFrameChannelButton
    if voice and dock and not voice.squancherPinned then
        voice.squancherPinned=true;voice:SetParent(panel);voice:ClearAllPoints()
        voice:SetPoint("LEFT",dock,"LEFT")
        if voice.Icon then voice.Icon:SetDesaturated(true) end
        for _,method in ipairs({"GetNormalTexture","GetPushedTexture","GetHighlightTexture","GetDisabledTexture"}) do
            local texture=voice[method] and voice[method](voice)
            if texture then texture:SetAlpha(0) end
        end
    end
    conceal(TextToSpeechButtonFrame)
    if TextToSpeechButton and voice and dock and not TextToSpeechButton.squancherPinned then
        TextToSpeechButton.squancherPinned=true;TextToSpeechButton:SetParent(panel)
        TextToSpeechButton:ClearAllPoints()
        -- As before: beside the voice control when TTS is on, otherwise over it.
        if GetCVarBool and GetCVarBool("textToSpeech") then
            TextToSpeechButton:SetPoint("LEFT",voice,"RIGHT")
        else
            TextToSpeechButton:SetPoint("CENTER",voice,"CENTER")
        end
    end
    -- Both controls fill the tab row; the volume setting hides them in place.
    local showVoice=self:ChatSetting("voice")
    for _,control in pairs({voice=voice,speech=TextToSpeechButton}) do
        if control.squancherPinned then
            if not self.chatIconStrip or control ~= voice then
                control:SetScale(self:ChatSetting("tabHeight")/math.max(1,control:GetHeight()))
            end
            if not showVoice or control.squancherVoiceHidden then
                control.squancherVoiceHidden=not showVoice or nil
                control:SetAlpha(showVoice and 1 or 0);control:EnableMouse(showVoice)
            end
        end
    end
    -- The dock/chat message frames live in BACKGROUND. Native controls must
    -- receive pointer hits above that subtree, including its scrolling region.
    if voice and dock then
        voice:SetFrameStrata("LOW")
        voice:SetFrameLevel(math.max(panel:GetFrameLevel(),dock:GetFrameLevel())+4)
    end
    -- Keep the native Friends action/count/toasts as the strip's last cell.
    local friends=QuickJoinToastButton
    if friends and self.chatIconStrip then
        if not friends.squancherPinHooked then
            friends.squancherPinHooked=true
            local function pinFriends() Skin:PinChatFriends() end
            hooksecurefunc(friends,"SetPoint",pinFriends)
            hooksecurefunc(friends,"SetParent",pinFriends)
            friends:HookScript("OnShow",pinFriends)
        end
        self:PinChatFriends()
        if friends.FriendsButton then self:TintChrome(friends.FriendsButton) end
        -- Retire the separate box the former layout drew around Friends.
        local box=self.byFrame[friends] and self.byFrame[friends].inner
        if box then
            box:Hide()
            if box.background then box.background:Hide() end
        end
    end
    if not self.chatTabHooked and FCFTab_UpdateColors then
        self.chatTabHooked=true;hooksecurefunc("FCFTab_UpdateColors",nativeTabStyle)
    end
    if not self.chatTabAlphaHooked and FCFTab_UpdateAlpha then
        self.chatTabAlphaHooked=true;hooksecurefunc("FCFTab_UpdateAlpha",nativeTabAlpha)
    end
    if not self.chatAnchorHooked and ChatFrame1.ApplySystemAnchor then
        self.chatAnchorHooked=true
        hooksecurefunc(ChatFrame1,"ApplySystemAnchor",function() Skin:QueueChatLayout() end)
    end
    if not self.chatTabAlignHooked and FCFDock_UpdateTabs then
        self.chatTabAlignHooked=true
        hooksecurefunc("FCFDock_UpdateTabs",function(owner) Skin:AlignChatTabs(owner) end)
    end
    self:AlignChatTabs(dock)
end

-- Geometry is replayable independently of one-time native chat styling.
function Skin:LayoutChat()
    if InCombatLockdown() then self.pending = true; return end
    local panel, editor = self.chatPanel, ns.LayoutEditor
    if not panel or not editor then return end
    local rect = editor:Read("chat")
    if rect then
        local fitRect = rect
        if IS_STUDIO and self.RimOuterWidth then
            -- Compensate inward for Espresso's thicker outer wood+black border so Chat's
            -- outer painted edges occupy the EXACT same screen footprint as Classic default!
            local extra = math.max(0, self:RimOuterWidth("compact") - 0.5)
            if extra > 0 and editor.Metrics then
                local _, _, ux, uy = editor:Metrics()
                local dx, dy = extra * (ux or 1), extra * (uy or 1)
                fitRect = {
                    x = rect.x + dx,
                    y = rect.y + dy,
                    w = math.max(120, rect.w - 2 * dx),
                    h = math.max(80, rect.h - 2 * dy),
                }
            end
        end
        editor:Place(panel, fitRect)
        editor:Size(panel, fitRect.w, fitRect.h)
    else
        panel:ClearAllPoints()
        panel:SetPoint("BOTTOMLEFT", UIParent, "BOTTOM", -783.3333740234375, 30)
        panel:SetSize(349.86669921875, 174.933349609375)
    end
    self:FitPanelBackground(self.chatBackground,self.byFrame[panel].compact)
    if self.chatTabDivider then self.chatTabDivider:SetHeight(chatBorderWidth(panel)) end
    -- The client's own chat-window update re-anchors the dock to ChatFrame1
    -- (FCFDock_SetPrimary); restate the panel anchors placed by Chat().
    local dock = GeneralDockManager
    if dock and self.chatDockPlaced then
        if dock:GetParent() ~= panel then dock:SetParent(panel) end
        local inset = chatInnerInset()
        dock:ClearAllPoints()
        dock:SetPoint("TOPLEFT", panel, "TOPLEFT", inset, -inset)
        dock:SetPoint("TOPRIGHT", panel, "TOPRIGHT", -inset, -inset)
    end
    local width, height = panel:GetSize()
    -- The message area gives up exactly what a taller tab row takes (0 at 22),
    -- plus clearance below the docked tab bar so top chat lines never clip.
    local extra = self:ChatSetting("tabHeight") - 22
    for i = 1, NUM_CHAT_WINDOWS or 10 do
        local chat = _G["ChatFrame" .. i]
        if chat and chat.squancherChatStyled and (i == 1 or chat.isDocked) then
            chat:ClearAllPoints()
            chat:SetPoint("BOTTOMLEFT", panel, "BOTTOMLEFT", 5, 5)
            if rect then
                chat:SetSize(math.max(50, width - 9.86669921875), math.max(40, height - (i == 2 and 59 or 35) - extra))
            else
                chat:SetSize(340, (i == 2 and 116 or 140) - extra)
            end
        end
    end
end

-- One coalesced geometry pass after the client re-ran its own chat-window or
-- Edit Mode placement. Combat defers it through Skin.pending.
function Skin:QueueChatLayout()
    if self.chatLayoutQueued or not self.started or not self.chatPanel then return end
    self.chatLayoutQueued = true
    C_Timer.After(0, function()
        self.chatLayoutQueued = nil
        if InCombatLockdown() then self.pending = true; return end
        self:LayoutChat()
        self:AlignChatTabs(GeneralDockManager)
    end)
end

-- Pixel-thick bevels follow the screen pixel; repaint them after a display change.
function Skin:RepaintRaised()
    for _, border in ipairs(self.panels) do
        if border.raisedRepaint then border.raisedRepaint() end
    end
end

-- Chat presentation settings, replayed live. Returns false, reason in combat.
function Skin:ApplyChat()
    if InCombatLockdown() then return false, "Chat layout changes wait until combat ends." end
    if not self.chatPanel then return end
    paintFill(self.chatBackground, true)
    local friends = QuickJoinToastButton
    if friends and self.chatFriendsHidden and self:ChatSetting("friends") then
        self.chatFriendsHidden = nil
        friends:Show() -- its OnShow hook pins it back into the strip
    end
    self:Chat()
    self:LayoutChat()
    self:FitChatToasts()
    if ns.NativeActionBars and ns.NativeActionBars.QueueMicroMenu then ns.NativeActionBars:QueueMicroMenu() end
end

local function near(a, b)
    if issecretvalue and (issecretvalue(a) or issecretvalue(b)) then return false end
    return type(a) == "number" and type(b) == "number" and math.abs(a - b) < 0.004
end
-- Rim opacity lives on frames that may be children of secure unit buttons.
local function applyRimAlpha()
    local old = appliedRimAlpha
    appliedRimAlpha = BORDER_ALPHA
    local seen = {}
    local function update(border)
        if seen[border] then return end
        seen[border] = true
        if not near(border.baseAlpha, old) then return end
        border.baseAlpha = BORDER_ALPHA
        if controlBorders[border] then controlAlpha(border)
        elseif near(border:GetAlpha(), old) then border:SetAlpha(BORDER_ALPHA) end
    end
    for _, border in ipairs(Skin.panels) do update(border) end
    for border in pairs(controlBorders) do update(border) end
end
local function refreshBorderGeometry()
    for _, border in ipairs(Skin.panels) do
        if border.hostFrame and border.styleName and not border.isChatTab then
            Skin:SyncPanelScale(border)
            local effEdge = Skin:FitPanelBorder(border, border.hostFrame, styles[border.styleName])
            if effEdge and border.cornerSize ~= effEdge then
                resizeBorderCorners(border, effEdge)
            end
        end
        layoutBorderEdges(border)
    end
    for tex, border in pairs(fittedFills) do
        if border and border.cornerSize then Skin:FitPanelBackground(tex, border) end
    end
    for border in pairs(rawSlotBorders) do layoutRawSlotViews(border, true) end
    for tex in pairs(slotWellTextures) do applySlotWell(tex) end
    for plate in pairs(styledTitlePlates) do updateTitlePlateArt(plate) end
    for _, plate in pairs(Skin.titlePlates) do fitTitlePlate(plate) end
end
function Skin:SyncStandardBorderScale()
    if not IS_STUDIO then lastStandardBorderScale = nil; return end
    local cur = self:StandardBorderScale()
    if lastStandardBorderScale and math.abs(lastStandardBorderScale - cur) <= 0.002 then return end
    lastStandardBorderScale = cur
    if InCombatLockdown() then self.themeGeometryPending = true; return end
    refreshBorderGeometry()
    self:QueueChatLayout()
    if ns.UnitFrames and ns.UnitFrames.Initialized and ns.UnitFrames.Update_AllFrames then
        ns.UnitFrames:Update_AllFrames()
    end
    if ns.LayoutWindows and ns.LayoutWindows.Restate then
        ns.LayoutWindows:Restate()
    end
    if ns.SocialDrawer and ns.SocialDrawer.Queue then
        ns.SocialDrawer:Queue()
    end
end
-- Reloads the theme from ns.db.theme and retints what is on screen: every rim
-- piece and tinted native glyph still showing the previous rim colour, unit
-- inner outlines, shared fills, raised faces and bevels, dividers and chat tabs.
function Skin:ApplyTheme()
    local oldR, oldG, oldB = BORDER_R, BORDER_G, BORDER_B
    local oldAtlasR, oldAtlasG, oldAtlasB = ATLAS_R, ATLAS_G, ATLAS_B
    local oldMat = MATERIAL
    loadTheme()
    if oldMat ~= MATERIAL then
        for mask, nativePath in pairs(gearMasks) do
            applyMaskTexture(mask, nativePath)
        end
        for texture, slice in pairs(rimSlices) do
            applyAtlasSlice(texture, slice[1], slice[2], slice[3], slice[4], slice[5], slice[6])
        end
        if InCombatLockdown() then self.themeGeometryPending = true
        else self.themeGeometryPending = nil; refreshBorderGeometry(); self:QueueChatLayout() end
    end
    for texture, enabled in pairs(tinted) do
        local shade = enabled and 1 or 0.50
        local r, g, b = texture:GetVertexColor()
        local wasCustomAtlas = rimSlices[texture] ~= nil and oldMat ~= "gear"
        local cmpR = wasCustomAtlas and oldAtlasR or oldR
        local cmpG = wasCustomAtlas and oldAtlasG or oldG
        local cmpB = wasCustomAtlas and oldAtlasB or oldB
        -- A pooled texture another owner has recoloured since is left alone.
        if oldMat ~= MATERIAL or (near(r, cmpR * shade) and near(g, cmpG * shade) and near(b, cmpB * shade)) then
            self:TintChrome(texture, enabled)
        end
    end
    for texture in pairs(innerTinted) do texture:SetVertexColor(unpack(self.innerBorderColor)) end
    for texture, kind in pairs(fills) do paintFill(texture, kind == "chat") end
    for region in pairs(rimAlphaRegions) do region:SetAlpha(BORDER_ALPHA) end
    for _, border in ipairs(self.panels) do
        if border.raisedRepaint then border.raisedRepaint() end
    end
    local divider = self.chatTabDivider
    if divider then
        local alpha = divider:GetAlpha()
        divider:SetColorTexture(BORDER_R * .5, BORDER_G * .5, BORDER_B * .5, 1)
        self:TintChrome(divider)
        divider:SetAlpha(alpha)
    end
    for tab, state in pairs(chatTabPlates) do nativeTabStyle(tab, state.selected) end
    if InCombatLockdown() then self.themePending = true
    else self.themePending = nil; applyRimAlpha() end
    for _, fn in ipairs(self.themeListeners) do
        local ok, err = pcall(fn)
        if not ok and geterrorhandler then geterrorhandler()(err) end
    end
end

-- The independent tooltip adapter owns its native anchors and content styling.
function Skin:Tooltips()
    if ns.TooltipSkin then ns.TooltipSkin:Refresh() end
end

function Skin:Interface()
    if InCombatLockdown() then self.pending = true; return end
    self.pending = false
    self:Minimap()
    self:Chat()
    self:LayoutChat()
    self:Tracker()
    self:Menu()
    -- Native visibility controls hide/show attached decorative borders.
    -- BNToastFrame is fitted and rimmed by FitChatToasts.
    self:FitChatToasts()
    for _, name in ipairs({ "StaticPopup1", "StaticPopup2", "QueueStatusFrame" }) do
        local frame = _G[name]
        if frame then self:Panel(frame, "dialog", 0) end
    end
end

function Skin:Start()
    self.started = true
    self:Interface()
end

-- Parts of the interface a load-on-demand addon can add after login. The full
-- pass stays with login, world entry and work deferred by combat.
function Skin:AddonLoaded(name)
    if InCombatLockdown() then self.pending = true; return end
    self:Minimap()
    self:Menu()
    if name == "Blizzard_ObjectiveTracker" or (ObjectiveTrackerFrame and not self.trackerFitHooked) then self:Tracker() end
    local friends, speech = QuickJoinToastButton, TextToSpeechButton
    if (friends and not friends.squancherPinHooked) or (speech and not speech.squancherPinned) or not self.chatPlaced then
        self:Chat()
        self:LayoutChat()
    end
    self:FitChatToasts()
    for _, popup in ipairs({ "StaticPopup1", "StaticPopup2", "QueueStatusFrame" }) do
        local frame = _G[popup]
        if frame then self:Panel(frame, "dialog", 0) end
    end
end

local events = CreateFrame("Frame")
events:RegisterEvent("PLAYER_LOGIN")
events:RegisterEvent("PLAYER_ENTERING_WORLD")
events:RegisterEvent("ADDON_LOADED")
events:RegisterEvent("PLAYER_REGEN_ENABLED")
events:RegisterEvent("UPDATE_CHAT_WINDOWS")
events:RegisterEvent("UPDATE_FLOATING_CHAT_WINDOWS")
local themeLoaded
events:SetScript("OnEvent", function(_, event, name)
    if not themeLoaded and (ns.db or SquanchOnDB) then
        themeLoaded = true
        local db = ns.db or SquanchOnDB
        -- Untouched settings: the locals above already hold the theme.
        if type(db.theme) == "table" and next(db.theme) then
            if type(db.theme.preset) == "string" and db.theme.preset ~= "classic"
                and (db.theme.paletteVersion or 0) < 19 and ns.Themes and ns.Themes.Apply then
                ns.Themes:Apply(db.theme.preset)
            else
                Skin:ApplyTheme()
            end
        end
    elseif event == "PLAYER_REGEN_ENABLED" and (Skin.themePending or Skin.themeGeometryPending) then
        if Skin.themePending then Skin.themePending = nil; applyRimAlpha() end
        if Skin.themeGeometryPending then Skin.themeGeometryPending = nil; refreshBorderGeometry() end
    end
    if event == "UPDATE_CHAT_WINDOWS" or event == "UPDATE_FLOATING_CHAT_WINDOWS" then
        Skin:QueueChatLayout()
        return
    end
    if event == "PLAYER_LOGIN" then Skin.started = true end
    if not Skin.started then return end
    if event == "ADDON_LOADED" then
        Skin:AddonLoaded(name)
    elseif event ~= "PLAYER_REGEN_ENABLED" or Skin.pending then
        -- Combat end repeats the pass only when combat deferred part of it.
        Skin:Interface()
    end
end)

-- The heading look, literally the unselected chat tab's label: tab font and
-- size family, outline, heading gold at the tab's opacity.
function Skin:HeadingFont(size)
    return ns.Media:Resolve("font", self:ChatSetting("tabFont")), size or self:ChatSetting("tabSize"), "OUTLINE"
end
