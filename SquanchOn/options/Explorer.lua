-- SPDX-License-Identifier: MIT
-- Explorer Mode page: fades selected HUD surfaces while peacefully exploring
-- and reveals them automatically on combat, targeting, resource/health changes,
-- casting, chat activity, hover, or hold-to-peek.
local _, ns = ...
local Options, Explorer = ns.Options, ns.ExplorerMode
if not Options or not Explorer then return end

local function off() return not Explorer:IsEnabled() end
local function row(key, spec)
    spec.id = 'explorer.' .. key
    spec.default = Explorer:Default(key)
    spec.combatSafe = true
    spec.get = function() return Explorer:Setting(key) end
    spec.set = function(_, value) Explorer:Set(key, value) end
    spec.keywords = 'explorer mode immersion fade hide alpha ' .. (spec.keywords or '')
    if key ~= 'enabled' and spec.disabled == nil then spec.disabled = off end
    return spec
end

Options:Category({
    id = 'explorer',
    title = 'Explorer Mode',
    order = 145,
    desc = 'Fade out the interface while exploring peacefully and reveal elements automatically when needed.',
})

Options:Add('explorer', {
    -- Core settings ----------------------------------------------------------
    row('enabled', {
        type = 'toggle', label = 'Enable Explorer Mode', section = 'Explorer Mode', order = 10,
        desc = 'Smoothly fades selected interface elements while out of combat and reveals them when needed. Toggle anytime with /sqexplore or a keybind.',
        keywords = 'enable toggle sqexplore',
    }),
    row('hiddenAlpha', {
        type = 'slider', label = 'Hidden opacity', section = 'Explorer Mode', order = 20,
        min = 0, max = 0.5, step = 0.01, format = '%.0f%%', scale = 100, drag = true,
        desc = 'Opacity of faded elements while exploring peacefully (0% is completely hidden).',
        keywords = 'opacity alpha visibility ghost dim',
    }),
    row('lingerDelay', {
        type = 'slider', label = 'Linger before fading out', section = 'Explorer Mode', order = 30,
        min = 0, max = 8.0, step = 0.25, format = '%.2f s', drag = true,
        desc = 'Seconds an element remains visible after combat, hover, or another reveal trigger ends.',
        keywords = 'delay wait hold linger seconds',
    }),
    row('fadeInTime', {
        type = 'slider', label = 'Reveal speed (fade in)', section = 'Explorer Mode', order = 40,
        min = 0.05, max = 0.6, step = 0.01, format = '%.2f s', drag = true,
        desc = 'Duration of the smooth fade back to full opacity when waking up.',
        keywords = 'fade in speed duration wake',
    }),
    row('fadeOutTime', {
        type = 'slider', label = 'Hide speed (fade out)', section = 'Explorer Mode', order = 50,
        min = 0.2, max = 2.0, step = 0.05, format = '%.2f s', drag = true,
        desc = 'Duration of the smooth fade down to hidden opacity when settling into peaceful exploration.',
        keywords = 'fade out speed duration sleep',
    }),

    -- Surfaces to Hide -------------------------------------------------------
    row('surfaces.bars', {
        type = 'toggle', label = 'Action bars', section = 'Surfaces to Hide', order = 10,
        desc = 'Fades the main, side, pet, stance, and possess action bars.',
        keywords = 'action bars hotbar pet stance possess',
    }),
    row('surfaces.player', {
        type = 'toggle', label = 'Player & pet unit frames', section = 'Surfaces to Hide', order = 20,
        desc = 'Fades your player, pet, and pet-target frames (including 3D portraits and attached auras) in sync with Explorer Mode.',
        keywords = 'player pet unit frame portrait health',
    }),
    row('surfaces.auras', {
        type = 'toggle', label = 'Player buffs & debuffs', section = 'Surfaces to Hide', order = 30,
        desc = 'Fades the standalone player buff and debuff bars.',
        keywords = 'buffs debuffs auras',
    }),
    row('surfaces.tracker', {
        type = 'toggle', label = 'Quest tracker', section = 'Surfaces to Hide', order = 40,
        desc = 'Fades the quest drawer and its handle independently until hovered or revealed.',
        keywords = 'quest tracker objective drawer',
    }),
    row('surfaces.meter', {
        type = 'toggle', label = 'Damage meter', section = 'Surfaces to Hide', order = 50,
        desc = 'Fades the damage meter drawer and its handle independently until hovered or revealed.',
        keywords = 'damage meter dps details drawer',
    }),
    row('surfaces.chat', {
        type = 'toggle', label = 'Chat panel', section = 'Surfaces to Hide', order = 60,
        desc = 'Fades the chat panel independently. Automatically reveals on hover, typing, incoming messages, or open chat-docked drawers.',
        keywords = 'chat panel messages tabs micro menu',
    }),
    row('surfaces.minimap', {
        type = 'toggle', label = 'Minimap & bag bar', section = 'Surfaces to Hide', order = 70,
        desc = 'Fades the minimap stack (XP bar, minimap, bag slots, and addon button strip) for a completely clean viewport.',
        keywords = 'minimap map bags xp bar',
    }),
    row('surfaces.group', {
        type = 'toggle', label = 'Party & raid frames', section = 'Surfaces to Hide', order = 80,
        desc = 'Fades party, raid, tank, and assist frames while peacefully out of combat.',
        keywords = 'party raid group frames',
    }),

    -- Reveal Triggers --------------------------------------------------------
    row('wakeCombat', {
        type = 'toggle', label = 'In combat', section = 'Reveal Triggers', order = 10,
        desc = 'Immediately reveals the interface whenever you enter combat.',
        keywords = 'combat fight regen',
    }),
    row('wakeHostileTarget', {
        type = 'toggle', label = 'Hostile target', section = 'Reveal Triggers', order = 20,
        desc = 'Reveals the interface while targeting a living attackable enemy.',
        keywords = 'target enemy hostile attack',
    }),
    row('wakeFriendlyTarget', {
        type = 'toggle', label = 'Any living target', section = 'Reveal Triggers', order = 30,
        desc = 'Reveals the interface whenever you have any living target, including friendly players and NPCs.',
        keywords = 'target friendly npc player',
    }),
    row('wakeFocus', {
        type = 'toggle', label = 'Focus target', section = 'Reveal Triggers', order = 40,
        desc = 'Reveals the interface while you have a focus target set.',
        keywords = 'focus target',
    }),
    row('wakeLowHealth', {
        type = 'toggle', label = 'Missing health', section = 'Reveal Triggers', order = 50,
        desc = 'Reveals the interface while your health is below full (or regenerating out of combat).',
        keywords = 'health hp low injured hurt',
    }),
    row('wakePower', {
        type = 'toggle', label = 'Active resource / power', section = 'Reveal Triggers', order = 60,
        desc = 'Reveals the interface when mana, energy, or focus is below full, or when rage, runic power, insanity, fury, maelstrom, or astral power is above zero.',
        keywords = 'power mana energy focus rage runic fury insanity',
    }),
    row('wakeCasting', {
        type = 'toggle', label = 'Casting or channeling', section = 'Reveal Triggers', order = 70,
        desc = 'Reveals the interface while casting or channeling a spell, plus a brief post-cast linger.',
        keywords = 'cast channel spell',
    }),
    row('wakeHover', {
        type = 'toggle', label = 'Mouse hover', section = 'Reveal Triggers', order = 80,
        desc = 'Reveals a faded surface when the cursor approaches it (skipped while mouselooking).',
        keywords = 'hover mouse cursor mouseover',
    }),
    row('wakeInstance', {
        type = 'toggle', label = 'Instances, dungeons & raids', section = 'Reveal Triggers', order = 90,
        desc = 'Keeps the interface visible inside dungeons, raids, battlegrounds, arenas, scenarios, and delves.',
        keywords = 'instance dungeon raid pvp arena delve scenario',
    }),
    row('wakeGroup', {
        type = 'toggle', label = 'In a party or raid', section = 'Reveal Triggers', order = 100,
        desc = 'Keeps the interface visible whenever you are grouped with other players.',
        keywords = 'group party raid',
    }),
    row('wakeVehicle', {
        type = 'toggle', label = 'Vehicle or override bar', section = 'Reveal Triggers', order = 110,
        desc = 'Reveals the interface when riding a vehicle, possessing a unit, or using an override action bar.',
        keywords = 'vehicle override possess bar',
    }),
    row('wakeChatActivity', {
        type = 'toggle', label = 'Chat messages & typing', section = 'Reveal Triggers', order = 120,
        desc = 'Reveals the chat panel while typing and for 10 seconds after incoming whispers, party, raid, guild, say, yell, or emote messages.',
        keywords = 'chat whisper say guild party raid typing',
    }),
})
