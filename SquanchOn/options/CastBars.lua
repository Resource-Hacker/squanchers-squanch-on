-- SPDX-License-Identifier: MIT
-- Cast bars options page: Squanch-On forged-gold cast bars for player, target,
-- and focus (CastBars.lua). Values live sparsely in ns.db.castBars.
local _, ns = ...
local Options, CastBars = ns.Options, ns.CastBars
if not Options or not CastBars then return end

Options:Root('castBars', function() return CastBars:Settings() end)
Options:Category({ id = 'castbars', title = 'Cast bars', order = 42,
    desc = 'Forged-gold Squanch-On cast bars for player, target, and focus matching the unit frames. Drag or resize them in /sqedit.' })

local defaults = CastBars.defaults
local function apply() CastBars:Apply() end
local function disabled() return not CastBars:Setting('enabled') end
local function openEditor()
    if ns.OptionsWindow and ns.OptionsWindow.frame then ns.OptionsWindow.frame:Hide() end
    if ns.LayoutEditor and ns.LayoutEditor:Open() == false then
        return false, 'Layout editing is available out of combat.'
    end
end

local list = {}
local function add(key, spec)
    spec.id = 'castbars.' .. key
    spec.root, spec.path, spec.default = 'castBars', key, defaults[key]
    spec.combatSafe = spec.combatSafe ~= false
    if spec.apply == nil then spec.apply = apply end
    if key ~= 'enabled' and spec.disabled == nil then spec.disabled = disabled end
    spec.keywords = 'cast bar castbar spell timer latency interrupt ' .. (spec.keywords or '')
    list[#list + 1] = spec
end

add('enabled', { type = 'toggle', label = 'Use Squanch-On cast bars', section = 'Cast bars', order = 10,
    combatSafe = false,
    desc = 'Replaces Blizzard\'s player cast bar and adds matching forged-gold cast bars for target and focus.',
    keywords = 'enable disable blizzard replace' })

add('hideUnitOverlay', { type = 'toggle', label = 'Hide duplicate unit-frame cast bars', section = 'Cast bars', order = 15,
    combatSafe = false,
    desc = 'Turns off the small overlaid unit-frame cast bar on player, target, and focus while their dedicated Squanch-On cast bar is active.',
    keywords = 'duplicate overlay power bar unitframe' })

list[#list + 1] = { id = 'castbars.test', type = 'action', label = 'Preview cast bars', button = 'Test bars',
    section = 'Cast bars', order = 20, combatSafe = true,
    desc = 'Plays live sample casts on player, target, and focus so you can tune size, colour, and placement. Same as /sqcast test.',
    keywords = 'test preview demo sample',
    disabled = disabled,
    func = function() CastBars:Test() end }

list[#list + 1] = { id = 'castbars.layout', type = 'action', label = 'Move and resize cast bars', button = 'Open layout editor',
    section = 'Cast bars', order = 25, combatSafe = false,
    desc = 'Opens /sqedit with live cast-bar previews so you can drag or scale them on the pixel grid.',
    keywords = 'move resize position layout editor sqedit',
    hidden = function() return not ns.LayoutEditor end,
    func = openEditor }

list[#list + 1] = { id = 'castbars.reset', type = 'action', label = 'Reset positions', button = 'Reset place',
    section = 'Cast bars', order = 30, combatSafe = false,
    desc = 'Returns player, target, and focus cast bars to their default spots. Same as /sqcast reset.',
    keywords = 'reset position default anchor',
    func = function()
        local ok, err = CastBars:ResetPositions()
        if not ok then return false, err end
        return 'Cast bar positions reset.'
    end }

-- Per-unit toggles and dimensions ---------------------------------------------
add('playerEnabled', { type = 'toggle', label = 'Player cast bar', section = 'Units & Size', order = 10,
    combatSafe = false, desc = 'Shows Squanch-On\'s player cast bar (replacing Blizzard\'s default).', keywords = 'player' })
add('playerWidth', { type = 'slider', label = 'Player width', section = 'Units & Size', order = 12,
    combatSafe = false, min = 140, max = 500, step = 2, integer = true, format = '%.0f px',
    disabled = function() return disabled() or not CastBars:Setting('playerEnabled') end, keywords = 'player width size' })
add('playerHeight', { type = 'slider', label = 'Player height', section = 'Units & Size', order = 14,
    combatSafe = false, min = 16, max = 44, step = 1, integer = true, format = '%.0f px',
    disabled = function() return disabled() or not CastBars:Setting('playerEnabled') end, keywords = 'player height size' })

add('targetEnabled', { type = 'toggle', label = 'Target cast bar', section = 'Units & Size', order = 20,
    combatSafe = false, desc = 'Shows Squanch-On\'s forged-gold cast bar for your target.', keywords = 'target enemy' })
add('targetWidth', { type = 'slider', label = 'Target width', section = 'Units & Size', order = 22,
    combatSafe = false, min = 140, max = 500, step = 2, integer = true, format = '%.0f px',
    disabled = function() return disabled() or not CastBars:Setting('targetEnabled') end, keywords = 'target width size' })
add('targetHeight', { type = 'slider', label = 'Target height', section = 'Units & Size', order = 24,
    combatSafe = false, min = 16, max = 44, step = 1, integer = true, format = '%.0f px',
    disabled = function() return disabled() or not CastBars:Setting('targetEnabled') end, keywords = 'target height size' })

add('focusEnabled', { type = 'toggle', label = 'Focus cast bar', section = 'Units & Size', order = 30,
    combatSafe = false, desc = 'Shows Squanch-On\'s forged-gold cast bar for your focus target.', keywords = 'focus' })
add('focusWidth', { type = 'slider', label = 'Focus width', section = 'Units & Size', order = 32,
    combatSafe = false, min = 140, max = 500, step = 2, integer = true, format = '%.0f px',
    disabled = function() return disabled() or not CastBars:Setting('focusEnabled') end, keywords = 'focus width size' })
add('focusHeight', { type = 'slider', label = 'Focus height', section = 'Units & Size', order = 34,
    combatSafe = false, min = 16, max = 44, step = 1, integer = true, format = '%.0f px',
    disabled = function() return disabled() or not CastBars:Setting('focusEnabled') end, keywords = 'focus height size' })

-- Appearance ------------------------------------------------------------------
add('texture', { type = 'statusbar', label = 'Bar texture', section = 'Appearance', order = 10,
    desc = 'Statusbar fill texture used inside the forged-gold cast bars.', keywords = 'texture statusbar smooth' })
add('font', { type = 'font', label = 'Font', section = 'Appearance', order = 15,
    allowEmpty = true, emptyLabel = 'Match unit frames',
    desc = 'Font used for spell names and cast timers. Empty matches your unit-frame font.', keywords = 'font typeface text' })
add('fontSize', { type = 'slider', label = 'Font size', section = 'Appearance', order = 20,
    min = 8, max = 20, step = 1, integer = true, format = '%.0f px', keywords = 'font text size' })
add('iconSide', { type = 'choice', label = 'Spell icon position', section = 'Appearance', order = 25,
    values = { 'auto', 'left', 'right', 'hide' },
    labels = { 'Match unit frames', 'Left', 'Right', 'Hidden' },
    desc = 'Match unit frames places the player/focus icon on the left and the target icon on the right, mirroring their portraits.',
    keywords = 'icon side left right hide portrait' })
add('timeFormat', { type = 'choice', label = 'Timer text', section = 'Appearance', order = 30,
    values = { 'remaining', 'both', 'elapsed', 'none' },
    labels = { 'Remaining (1.4)', 'Remaining / total (1.4 / 2.5)', 'Elapsed (1.1)', 'Hidden' },
    desc = 'Format of the cast countdown on the right side of the bar. Secret combat casts automatically show remaining seconds.',
    keywords = 'time timer duration seconds remaining' })
add('latency', { type = 'toggle', label = 'Player latency zone', section = 'Appearance', order = 35,
    desc = 'Marks the tail of your player cast bar covered by live server latency.', keywords = 'latency safezone ping lag' })
add('spark', { type = 'toggle', label = 'Leading spark', section = 'Appearance', order = 40,
    desc = 'Draws a glowing gold spark along the moving cast edge.', keywords = 'spark glow edge' })
add('sheen', { type = 'toggle', label = 'Glass sheen', section = 'Appearance', order = 45,
    desc = 'Adds a subtle top specular highlight across the cast bar fill.', keywords = 'sheen glass highlight' })
add('glow', { type = 'toggle', label = 'Interior ambient glow', section = 'Appearance', order = 50,
    desc = 'Shines a subtle cast-coloured backlight behind the recessed gap between icon and bar, matching the unit frames.',
    keywords = 'glow backlight ambient unitframe' })

-- Colours & animation ---------------------------------------------------------
add('colorMode', { type = 'choice', label = 'Bar colour mode', section = 'Colours & Animation', order = 10,
    values = { 'unit', 'gold', 'custom' },
    labels = { 'Class / reaction (matches unit frames)', 'Forged gold', 'Custom colour' },
    desc = 'Class / reaction colours your casts by class and target/focus casts by hostility; Forged gold follows your theme rim.',
    keywords = 'color colour class reaction gold' })
add('castColor', { type = 'color', label = 'Custom cast colour', section = 'Colours & Animation', order = 15,
    disabled = function() return disabled() or CastBars:Setting('colorMode') ~= 'custom' end,
    keywords = 'color colour cast custom' })
add('channelColor', { type = 'color', label = 'Channel colour', section = 'Colours & Animation', order = 20,
    disabled = function() return disabled() or CastBars:Setting('colorMode') == 'unit' end,
    keywords = 'color colour channel' })
add('noInterruptColor', { type = 'color', label = 'Uninterruptible colour', section = 'Colours & Animation', order = 25,
    desc = 'Fill tint shown on uninterruptible spells (alongside the shield icon).', keywords = 'color uninterruptible shield lock' })
add('interruptedColor', { type = 'color', label = 'Interrupted / failed colour', section = 'Colours & Animation', order = 30,
    keywords = 'color interrupted failed kick' })
add('finishFlash', { type = 'toggle', label = 'Completion flash', section = 'Colours & Animation', order = 35,
    desc = 'Pulses a brief golden flash when a cast finishes cleanly.', keywords = 'flash finish complete' })
add('fadeTime', { type = 'slider', label = 'Fade-out duration', section = 'Colours & Animation', order = 40,
    min = 0, max = 1.5, step = 0.05, format = '%.2f s', keywords = 'fade duration alpha' })
add('holdInterrupted', { type = 'slider', label = 'Hold on interrupt / fail', section = 'Colours & Animation', order = 45,
    min = 0, max = 2.0, step = 0.1, format = '%.1f s', keywords = 'hold interrupt fail duration' })

Options:Add('castbars', list)
