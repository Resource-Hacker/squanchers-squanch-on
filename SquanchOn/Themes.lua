-- SPDX-License-Identifier: MIT
-- Whole-UI Theme Presets (ns.Themes) built on DarkSkin's live multi-material
-- border engine. Keeps Squanch-On's Forged Gold theme as the default while
-- adding original Carved Walnut Wood, Black Iron, Mountaineer Oak, Beastmaster
-- Timber, Survival Ranger, and Winter Veil Frost whole-UI themes.
local _, ns = ...
local Themes = {}
ns.Themes = Themes

local PRESETS = {
    {
        id = 'forged_gold',
        name = 'Forged Gold',
        tag = 'Default',
        subtitle = 'Squanch-On signature forged gold rims and dark charcoal glass',
        material = 'gear',
        panelGrain = false,
        rim = { r = 0.90, g = 0.684, b = 0.378 },
        rimAlpha = 0.95,
        inner = { r = 0.85, g = 0.66, b = 0.38 },
        fill = { r = 0.054901964962482, g = 0.054901964962482, b = 0.054901964962482 },
        fillAlpha = 0.66216158866882,
        accent = { r = 0.90, g = 0.684, b = 0.378 },
        useAccent = false,
        buttonBrightness = 1,
        headerText = { r = 0.902, g = 0.686, b = 0.376 },
        bodyText = { r = 0.90, g = 0.90, b = 0.86 },
        swatch = { rim = { 0.90, 0.68, 0.38 }, fill = { 0.11, 0.11, 0.12 }, accent = { 0.86, 0.65, 0.32 } },
    },
    {
        id = 'walnut',
        name = 'Carved Walnut',
        tag = 'Wood',
        subtitle = 'Carved dark walnut wood borders, oiled planks and wine-red accents',
        material = 'wood',
        panelGrain = true,
        rim = { r = 1.00, g = 0.93, b = 0.85 },
        rimAlpha = 0.98,
        inner = { r = 0.78, g = 0.58, b = 0.38 },
        fill = { r = 0.145, g = 0.095, b = 0.068 },
        fillAlpha = 0.88,
        accent = { r = 0.54, g = 0.15, b = 0.21 },
        useAccent = true,
        buttonBrightness = 1.05,
        headerText = { r = 0.95, g = 0.81, b = 0.55 },
        bodyText = { r = 0.94, g = 0.90, b = 0.82 },
        swatch = { rim = { 0.62, 0.42, 0.26 }, fill = { 0.19, 0.12, 0.08 }, accent = { 0.54, 0.15, 0.21 } },
    },
    {
        id = 'black_iron',
        name = 'Black Iron',
        tag = 'Iron',
        subtitle = 'Forged dark iron beams, riveted corners and cold steel slate',
        material = 'iron',
        panelGrain = false,
        rim = { r = 0.84, g = 0.90, b = 0.98 },
        rimAlpha = 0.96,
        inner = { r = 0.62, g = 0.72, b = 0.84 },
        fill = { r = 0.062, g = 0.078, b = 0.102 },
        fillAlpha = 0.84,
        accent = { r = 0.22, g = 0.38, b = 0.56 },
        useAccent = true,
        buttonBrightness = 1.05,
        headerText = { r = 0.82, g = 0.90, b = 0.98 },
        bodyText = { r = 0.90, g = 0.93, b = 0.97 },
        swatch = { rim = { 0.56, 0.64, 0.76 }, fill = { 0.09, 0.11, 0.15 }, accent = { 0.24, 0.42, 0.62 } },
    },
    {
        id = 'mountaineer',
        name = 'Mountaineer Oak',
        tag = 'Wood',
        subtitle = 'Weathered oak beams, bronze fittings and mountain pine cloth',
        material = 'wood',
        panelGrain = true,
        rim = { r = 1.00, g = 0.96, b = 0.80 },
        rimAlpha = 0.98,
        inner = { r = 0.82, g = 0.72, b = 0.52 },
        fill = { r = 0.088, g = 0.118, b = 0.086 },
        fillAlpha = 0.86,
        accent = { r = 0.20, g = 0.44, b = 0.28 },
        useAccent = true,
        buttonBrightness = 1.05,
        headerText = { r = 0.94, g = 0.84, b = 0.58 },
        bodyText = { r = 0.93, g = 0.92, b = 0.86 },
        swatch = { rim = { 0.72, 0.56, 0.34 }, fill = { 0.11, 0.16, 0.11 }, accent = { 0.20, 0.44, 0.28 } },
    },
    {
        id = 'beastmaster',
        name = 'Beastmaster Timber',
        tag = 'Wood',
        subtitle = 'Smoked dark timber, bound bone inlay and stitched hide',
        material = 'wood',
        panelGrain = true,
        rim = { r = 0.86, g = 0.72, b = 0.58 },
        rimAlpha = 0.98,
        inner = { r = 0.88, g = 0.76, b = 0.56 },
        fill = { r = 0.125, g = 0.082, b = 0.056 },
        fillAlpha = 0.88,
        accent = { r = 0.58, g = 0.28, b = 0.14 },
        useAccent = true,
        buttonBrightness = 1.0,
        headerText = { r = 0.96, g = 0.86, b = 0.64 },
        bodyText = { r = 0.93, g = 0.89, b = 0.80 },
        swatch = { rim = { 0.52, 0.36, 0.22 }, fill = { 0.16, 0.10, 0.07 }, accent = { 0.58, 0.28, 0.14 } },
    },
    {
        id = 'survival',
        name = 'Survival Ranger',
        tag = 'Wood',
        subtitle = 'Woodland timber, burnished bronze and deep forest moss',
        material = 'wood',
        panelGrain = true,
        rim = { r = 0.82, g = 0.92, b = 0.68 },
        rimAlpha = 0.98,
        inner = { r = 0.74, g = 0.78, b = 0.46 },
        fill = { r = 0.068, g = 0.105, b = 0.074 },
        fillAlpha = 0.86,
        accent = { r = 0.26, g = 0.46, b = 0.22 },
        useAccent = true,
        buttonBrightness = 1.02,
        headerText = { r = 0.86, g = 0.88, b = 0.56 },
        bodyText = { r = 0.90, g = 0.94, b = 0.86 },
        swatch = { rim = { 0.50, 0.54, 0.32 }, fill = { 0.09, 0.14, 0.10 }, accent = { 0.26, 0.46, 0.22 } },
    },
    {
        id = 'winter',
        name = 'Winter Veil Frost',
        tag = 'Iron',
        subtitle = 'Frosted silver iron and deep glacial night',
        material = 'iron',
        panelGrain = false,
        rim = { r = 0.78, g = 0.94, b = 1.00 },
        rimAlpha = 0.96,
        inner = { r = 0.64, g = 0.86, b = 0.98 },
        fill = { r = 0.055, g = 0.088, b = 0.130 },
        fillAlpha = 0.84,
        accent = { r = 0.18, g = 0.44, b = 0.66 },
        useAccent = true,
        buttonBrightness = 1.06,
        headerText = { r = 0.80, g = 0.94, b = 1.00 },
        bodyText = { r = 0.92, g = 0.96, b = 1.00 },
        swatch = { rim = { 0.62, 0.84, 0.96 }, fill = { 0.08, 0.13, 0.20 }, accent = { 0.20, 0.48, 0.72 } },
    },
}

local BY_ID = {}
local IDS, LABELS = {}, {}
for _, preset in ipairs(PRESETS) do
    BY_ID[preset.id] = preset
    IDS[#IDS + 1] = preset.id
    LABELS[preset.id] = preset.name .. ' (' .. preset.tag .. ')'
end

local ALIASES = {
    gold = 'forged_gold', default = 'forged_gold', forged = 'forged_gold',
    wood = 'walnut', walnut = 'walnut', gonkast = 'walnut',
    iron = 'black_iron', steel = 'black_iron',
    oak = 'mountaineer', dwarf = 'mountaineer',
    rexxar = 'beastmaster', timber = 'beastmaster',
    hunter = 'survival', ranger = 'survival',
    frost = 'winter', ice = 'winter',
}

local function copyColor(c)
    return { r = c.r, g = c.g, b = c.b }
end

function Themes:List() return PRESETS end
function Themes:Ids() return IDS end
function Themes:Labels() return LABELS end

function Themes:Get(id)
    if not id then return BY_ID.forged_gold end
    local key = tostring(id):lower()
    return BY_ID[key] or BY_ID[ALIASES[key]]
end

function Themes:CurrentId()
    local db = ns.db or _G.SquanchOnDB
    local t = type(db) == 'table' and db.theme
    if type(t) == 'table' and type(t.preset) == 'string' and BY_ID[t.preset] then
        return t.preset
    end
    return 'forged_gold'
end

function Themes:Current()
    return BY_ID[self:CurrentId()] or BY_ID.forged_gold
end

function Themes:Apply(id)
    local preset = self:Get(id)
    if not preset then return false, 'Unknown theme: ' .. tostring(id) end
    local db = ns.db or _G.SquanchOnDB
    if type(db) == 'table' then
        if preset.id == 'forged_gold' then
            -- Returning to the shipped default clears overrides so Forged Gold stays untouched.
            db.theme = nil
        else
            db.theme = {
                preset = preset.id,
                material = preset.material,
                panelGrain = preset.panelGrain,
                rim = copyColor(preset.rim),
                rimAlpha = preset.rimAlpha,
                inner = copyColor(preset.inner),
                fill = copyColor(preset.fill),
                fillAlpha = preset.fillAlpha,
                accent = copyColor(preset.accent),
                useAccent = preset.useAccent,
                buttonBrightness = preset.buttonBrightness,
                headerText = copyColor(preset.headerText),
                bodyText = copyColor(preset.bodyText),
            }
        end
    end
    if ns.DarkSkin and ns.DarkSkin.ApplyTheme then
        ns.DarkSkin:ApplyTheme()
    end
    return true, 'Theme applied: ' .. preset.name
end

SLASH_SQUANCHERTHEME1 = '/sqtheme'
SlashCmdList.SQUANCHERTHEME = function(msg)
    local arg = tostring(msg or ''):lower():match('^%s*(.-)%s*$')
    if arg == '' or arg == 'list' then
        local names = {}
        for _, p in ipairs(PRESETS) do
            local mark = p.id == Themes:CurrentId() and '*' or ''
            names[#names + 1] = p.id .. mark
        end
        print('|cffd4af37Squanch-On Themes:|r ' .. table.concat(names, ', '))
        return
    end
    local ok, out = Themes:Apply(arg)
    print('|cffd4af37Squanch-On:|r ' .. tostring(out))
end
