-- SPDX-License-Identifier: MIT
-- Whole-UI Theme Presets (ns.Themes) built on DarkSkin's live multi-material
-- border engine. Keeps Squanch-On Classic (Forged Gold) as the default and
-- includes all six GonkastUI-inspired themes using original MIT procedural
-- wood, iron, and riveted leather/bronze border textures.
local _, ns = ...
local Themes = {}
ns.Themes = Themes

local PRESETS = {
    {
        id = 'classic',
        name = 'Squanch-On Classic',
        tag = 'Default',
        subtitle = 'Signature forged gold rims and dark charcoal glass',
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
        name = 'Walnut',
        tag = 'Wood',
        subtitle = 'Weathered carved dark oak, smoky charcoal and wine-red accents',
        material = 'wood',
        panelGrain = true,
        rim = { r = 1.00, g = 0.99, b = 0.96 },
        chrome = { r = 0.80, g = 0.66, b = 0.48 },
        rimAlpha = 0.99,
        inner = { r = 0.84, g = 0.72, b = 0.58 },
        fill = { r = 0.105, g = 0.098, b = 0.088 },
        fillAlpha = 0.91,
        accent = { r = 0.54, g = 0.15, b = 0.21 },
        useAccent = true,
        buttonBrightness = 1.05,
        headerText = { r = 0.95, g = 0.84, b = 0.56 },
        bodyText = { r = 0.94, g = 0.91, b = 0.85 },
        swatch = { rim = { 0.58, 0.46, 0.36 }, fill = { 0.11, 0.10, 0.09 }, accent = { 0.54, 0.15, 0.21 } },
    },
    {
        id = 'iron',
        name = 'Black Iron',
        tag = 'Iron',
        subtitle = 'Forged black iron beams and cold steel slate',
        material = 'iron',
        panelGrain = false,
        rim = { r = 0.92, g = 0.96, b = 1.00 },
        chrome = { r = 0.66, g = 0.78, b = 0.92 },
        rimAlpha = 0.98,
        inner = { r = 0.68, g = 0.78, b = 0.90 },
        fill = { r = 0.062, g = 0.078, b = 0.102 },
        fillAlpha = 0.86,
        accent = { r = 0.22, g = 0.38, b = 0.56 },
        useAccent = true,
        buttonBrightness = 1.05,
        headerText = { r = 0.84, g = 0.91, b = 0.98 },
        bodyText = { r = 0.90, g = 0.93, b = 0.97 },
        swatch = { rim = { 0.56, 0.64, 0.76 }, fill = { 0.09, 0.11, 0.15 }, accent = { 0.24, 0.42, 0.62 } },
    },
    {
        id = 'dwarf',
        name = 'Dwarf Mountaineer',
        tag = 'Wood',
        subtitle = 'Weathered oak beams, steel fittings and green cloth',
        material = 'wood',
        panelGrain = true,
        rim = { r = 1.00, g = 0.97, b = 0.86 },
        chrome = { r = 0.84, g = 0.72, b = 0.48 },
        rimAlpha = 0.99,
        inner = { r = 0.86, g = 0.78, b = 0.62 },
        fill = { r = 0.088, g = 0.115, b = 0.086 },
        fillAlpha = 0.89,
        accent = { r = 0.20, g = 0.44, b = 0.28 },
        useAccent = true,
        buttonBrightness = 1.05,
        headerText = { r = 0.94, g = 0.84, b = 0.58 },
        bodyText = { r = 0.93, g = 0.92, b = 0.86 },
        swatch = { rim = { 0.66, 0.54, 0.38 }, fill = { 0.11, 0.15, 0.11 }, accent = { 0.20, 0.44, 0.28 } },
    },
    {
        id = 'rexxar',
        name = 'Rexxar Beastmaster',
        tag = 'Wood',
        subtitle = 'Charred carved timber, bone inlay and stitched hide',
        material = 'wood',
        panelGrain = true,
        rim = { r = 0.92, g = 0.80, b = 0.66 },
        chrome = { r = 0.82, g = 0.66, b = 0.44 },
        rimAlpha = 0.99,
        inner = { r = 0.88, g = 0.76, b = 0.58 },
        fill = { r = 0.115, g = 0.082, b = 0.060 },
        fillAlpha = 0.90,
        accent = { r = 0.58, g = 0.28, b = 0.14 },
        useAccent = true,
        buttonBrightness = 1.0,
        headerText = { r = 0.96, g = 0.86, b = 0.64 },
        bodyText = { r = 0.93, g = 0.89, b = 0.80 },
        swatch = { rim = { 0.52, 0.38, 0.26 }, fill = { 0.14, 0.10, 0.07 }, accent = { 0.58, 0.28, 0.14 } },
    },
    {
        id = 'espresso',
        name = 'Espresso & Brass',
        tag = 'Wood',
        subtitle = 'Smoked dark walnut, matte black inlays and antique brass corners',
        material = 'espresso',
        panelGrain = true,
        rim = { r = 1.00, g = 0.99, b = 0.96 },
        chrome = { r = 0.82, g = 0.64, b = 0.30 },
        rimAlpha = 0.99,
        inner = { r = 0.76, g = 0.58, b = 0.28 },
        fill = { r = 0.088, g = 0.078, b = 0.070 },
        fillAlpha = 0.93,
        accent = { r = 0.48, g = 0.34, b = 0.14 },
        useAccent = true,
        buttonBrightness = 0.94,
        headerText = { r = 0.88, g = 0.72, b = 0.40 },
        bodyText = { r = 0.92, g = 0.90, b = 0.85 },
        swatch = { rim = { 0.46, 0.34, 0.18 }, fill = { 0.08, 0.07, 0.06 }, accent = { 0.58, 0.44, 0.18 } },
    },
    {
        id = 'charcoal',
        name = 'Charcoal & Brass',
        tag = 'Matte',
        subtitle = 'Textured matte charcoal slate, black inlays and antique brass corners',
        material = 'charcoal',
        panelGrain = true,
        rim = { r = 1.00, g = 1.00, b = 1.00 },
        chrome = { r = 0.84, g = 0.67, b = 0.34 },
        rimAlpha = 0.99,
        inner = { r = 0.78, g = 0.61, b = 0.30 },
        fill = { r = 0.090, g = 0.094, b = 0.100 },
        fillAlpha = 0.94,
        accent = { r = 0.50, g = 0.37, b = 0.16 },
        useAccent = true,
        buttonBrightness = 0.96,
        headerText = { r = 0.90, g = 0.75, b = 0.44 },
        bodyText = { r = 0.92, g = 0.93, b = 0.94 },
        swatch = { rim = { 0.36, 0.38, 0.41 }, fill = { 0.09, 0.095, 0.10 }, accent = { 0.74, 0.57, 0.27 } },
    },
    {
        id = 'hunter',
        name = 'Hunter Survival',
        tag = 'Leather',
        subtitle = 'Oiled forest leather timber, riveted bronze corners and spear steel',
        material = 'ranger',
        panelGrain = true,
        rim = { r = 1.00, g = 0.99, b = 0.94 },
        chrome = { r = 0.78, g = 0.64, b = 0.36 },
        rimAlpha = 0.99,
        inner = { r = 0.84, g = 0.72, b = 0.48 },
        fill = { r = 0.072, g = 0.108, b = 0.078 },
        fillAlpha = 0.90,
        accent = { r = 0.24, g = 0.48, b = 0.26 },
        useAccent = true,
        buttonBrightness = 1.04,
        headerText = { r = 0.92, g = 0.86, b = 0.56 },
        bodyText = { r = 0.90, g = 0.94, b = 0.86 },
        swatch = { rim = { 0.72, 0.56, 0.34 }, fill = { 0.08, 0.14, 0.10 }, accent = { 0.26, 0.50, 0.26 } },
    },
    {
        id = 'winter',
        name = 'Winter Veil',
        tag = 'Frost',
        subtitle = 'Frosted silver iron, glacial teal bevels and winter night',
        material = 'iron',
        panelGrain = false,
        rim = { r = 0.76, g = 0.94, b = 1.00 },
        chrome = { r = 0.64, g = 0.86, b = 0.98 },
        rimAlpha = 0.96,
        inner = { r = 0.64, g = 0.86, b = 0.98 },
        fill = { r = 0.055, g = 0.088, b = 0.130 },
        fillAlpha = 0.84,
        accent = { r = 0.18, g = 0.44, b = 0.66 },
        useAccent = true,
        buttonBrightness = 1.06,
        headerText = { r = 0.80, g = 0.94, b = 1.00 },
        bodyText = { r = 0.92, g = 0.96, b = 1.00 },
        swatch = { rim = { 0.56, 0.82, 0.92 }, fill = { 0.08, 0.13, 0.20 }, accent = { 0.20, 0.48, 0.72 } },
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
    forged_gold = 'classic', gold = 'classic', default = 'classic', forged = 'classic', squanchon = 'classic',
    wood = 'walnut', gonkast = 'walnut',
    black_iron = 'iron', steel = 'iron',
    oak = 'dwarf', mountaineer = 'dwarf',
    beastmaster = 'rexxar', timber = 'rexxar',
    proart = 'espresso', brass = 'espresso', dark_walnut = 'espresso', dark_wood = 'espresso',
    charcoal_brass = 'charcoal', slate = 'charcoal', graphite = 'charcoal', matte = 'charcoal', matte_charcoal = 'charcoal',
    burgundy = 'espresso', mahogany = 'espresso', oxblood = 'espresso', crimson = 'espresso', wine = 'espresso', dark_burgundy = 'espresso',
    survival = 'hunter', ranger = 'hunter',
    frost = 'winter', ice = 'winter',
}

local function copyColor(c)
    return { r = c.r, g = c.g, b = c.b }
end

function Themes:List() return PRESETS end
function Themes:Ids() return IDS end
function Themes:Labels() return LABELS end

function Themes:Get(id)
    if not id then return BY_ID.classic end
    local key = tostring(id):lower()
    return BY_ID[key] or BY_ID[ALIASES[key]]
end

function Themes:CurrentId()
    local db = ns.db or _G.SquanchOnDB
    local t = type(db) == 'table' and db.theme
    if type(t) == 'table' and type(t.preset) == 'string' then
        local resolved = self:Get(t.preset)
        if resolved then return resolved.id end
    end
    return 'classic'
end

function Themes:Current()
    return BY_ID[self:CurrentId()] or BY_ID.classic
end

function Themes:Apply(id)
    local preset = self:Get(id)
    if not preset then return false, 'Unknown theme: ' .. tostring(id) end
    local db = ns.db or _G.SquanchOnDB
    if type(db) == 'table' then
        if preset.id == 'classic' then
            -- Returning to Squanch-On Classic clears overrides so the default stays untouched.
            db.theme = nil
        else
            db.theme = {
                preset = preset.id,
                paletteVersion = 19,
                material = preset.material,
                panelGrain = preset.panelGrain,
                rim = copyColor(preset.rim),
                chrome = preset.chrome and copyColor(preset.chrome) or nil,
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
