-- SPDX-License-Identifier: MIT
-- Loot stream page: minimalist popup loot feed beside the character
-- (LootStream.lua). Values live sparsely in ns.db.lootStream.
local _, ns = ...
local Options, Stream = ns.Options, ns.LootStream
if not Options or not Stream then return end

Options:Root('lootStream', function() return Stream:Settings() end)
Options:Category({ id = 'loot', title = 'Loot stream', order = 96,
    desc = 'Minimalist floating loot notifications beside your character (+Item Name with square icon). Move or scale it in /sqedit.' })

local defaults = Stream.defaults
local function apply() Stream:Apply() end
local function disabled() return not Stream:Setting('enabled') end

local list = {}
local function add(key, spec)
    spec.id = 'loot.' .. key
    spec.root, spec.path, spec.default = 'lootStream', key, defaults[key]
    spec.combatSafe = true
    if spec.apply == nil then spec.apply = apply end
    if key ~= 'enabled' and spec.disabled == nil then spec.disabled = disabled end
    spec.keywords = 'loot stream feed popup toast drop pickup ' .. (spec.keywords or '')
    list[#list + 1] = spec
end

add('enabled', { type = 'toggle', label = 'Show loot stream', section = 'Stream', order = 10,
    desc = 'Shows newly looted items, coins, and currencies as clean icon + text rows that glide in and fade out.',
    keywords = 'enable disable on off' })

list[#list + 1] = { id = 'loot.test', type = 'action', label = 'Preview loot stream', button = 'Test stream',
    section = 'Stream', order = 20, combatSafe = true,
    desc = 'Spawns sample loot rows so you can preview size, speed, and placement live. Same as /sqloot test.',
    keywords = 'loot stream test preview demo sample',
    func = function() Stream:Test() end }

list[#list + 1] = { id = 'loot.reset', type = 'action', label = 'Reset position', button = 'Reset place',
    section = 'Stream', order = 30, combatSafe = false,
    desc = 'Returns the loot stream anchor to its default spot beside your character. Same as /sqloot reset.',
    keywords = 'loot stream reset position anchor default move',
    func = function() Stream:ResetPosition(); return 'Loot stream position reset.' end }

add('minQuality', { type = 'choice', label = 'Minimum item quality', section = 'Sources & Filters', order = 10,
    values = { 0, 1, 2, 3, 4 },
    labels = { 'Poor (all items)', 'Common', 'Uncommon', 'Rare', 'Epic' },
    desc = 'Items below this rarity are not shown in the stream.',
    keywords = 'rarity filter grey white green blue purple junk' })

add('showMoney', { type = 'toggle', label = 'Show looted coins', section = 'Sources & Filters', order = 20,
    desc = 'Displays gold, silver, and copper pickups in the stream.',
    keywords = 'money gold silver copper coin' })

add('showPushed', { type = 'toggle', label = 'Show quest & received items', section = 'Sources & Filters', order = 30,
    desc = 'Includes items pushed directly into your bags (quest rewards, mail, or container items).',
    keywords = 'quest reward pushed received' })

add('showCrafted', { type = 'toggle', label = 'Show crafted items', section = 'Sources & Filters', order = 40,
    desc = 'Includes items you craft or create via professions.',
    keywords = 'craft profession create' })

add('showCurrency', { type = 'toggle', label = 'Show currencies', section = 'Sources & Filters', order = 50,
    desc = 'Includes currency gains (marks, badges, honor tokens).',
    keywords = 'currency badge token honor' })

add('mergeDuplicates', { type = 'toggle', label = 'Merge rapid duplicate drops', section = 'Sources & Filters', order = 60,
    desc = 'Combines repeated pickups of the same item while it is still on screen into one growing count. Off: each pickup adds its own line.',
    keywords = 'merge stack combine duplicate count' })

add('grow', { type = 'choice', label = 'Scroll direction', section = 'Appearance', order = 10,
    values = { 'up', 'down' }, labels = { 'Stack upward', 'Stack downward' },
    desc = 'Direction older rows move as new items arrive.',
    keywords = 'direction up down stack grow' })

add('iconSize', { type = 'slider', label = 'Icon size', section = 'Appearance', order = 20,
    min = 16, max = 40, step = 1, integer = true, format = '%.0f px',
    keywords = 'icon size width height' })

add('fontSize', { type = 'slider', label = 'Font size', section = 'Appearance', order = 30,
    min = 10, max = 22, step = 1, integer = true, format = '%.0f px',
    keywords = 'font text size' })

add('spacing', { type = 'slider', label = 'Row spacing', section = 'Appearance', order = 40,
    min = 0, max = 14, step = 1, integer = true, format = '%.0f px',
    keywords = 'gap spacing padding' })

add('qualityColors', { type = 'toggle', label = 'Colour names by quality', section = 'Appearance', order = 50,
    desc = 'Common items stay crisp white; uncommon, rare, and epic items take their rarity colour.',
    keywords = 'color colour rarity text' })

add('qualityBorders', { type = 'toggle', label = 'Quality icon borders', section = 'Appearance', order = 60,
    desc = 'Tints the thin border around uncommon and better item icons to match rarity.',
    keywords = 'border frame rarity color colour' })

add('tooltips', { type = 'toggle', label = 'Hover tooltips', section = 'Appearance', order = 70,
    desc = 'Shows item tooltips on mouseover (pausing fade) when not mouselooking. Off: completely click-through.',
    keywords = 'tooltip hover mouse click through mouselook' })

add('maxRows', { type = 'slider', label = 'Maximum rows', section = 'Timing', order = 10,
    min = 3, max = 12, step = 1, integer = true,
    keywords = 'max limit count lines' })

add('holdTime', { type = 'slider', label = 'Display duration', section = 'Timing', order = 20,
    min = 1.5, max = 10, step = 0.5, format = '%.1f s',
    keywords = 'hold time duration seconds stay' })

add('fadeTime', { type = 'slider', label = 'Fade-out duration', section = 'Timing', order = 30,
    min = 0.3, max = 2.5, step = 0.1, format = '%.1f s',
    keywords = 'fade out alpha duration speed' })

Options:Add('loot', list)
