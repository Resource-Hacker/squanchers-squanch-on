-- SPDX-License-Identifier: MIT
-- Reticle page. The two rows keep the ids first declared on the General page,
-- so declaring them here moves them: one row per setting, on the page the
-- category tree names for it. `apply` repeats /sqms reticle.
local _, ns = ...
local Options = ns.Options
if not Options then return end

Options:Category({ id = 'reticle', parent = 'mouselook', title = 'Reticle', order = 30,
    desc = 'The Horde reticle drawn at the aim point, with detachable waypoint compass and contextual target/interact glow.' })

local function refreshReticle()
    if ns.HordeReticle and ns.HordeReticle.Refresh then ns.HordeReticle:Refresh() end
end

Options:Add('reticle', {
    { id = 'reticle.enabled', type = 'toggle', label = 'Show centre reticle', section = 'Reticle', order = 10,
        desc = 'The Horde reticle at the aim point. Same as /sqms reticle on and off.',
        keywords = 'reticle crosshair horde centre center show hide',
        root = 'db', path = 'hordeReticleEnabled', default = true, combatSafe = true,
        apply = function() ns:UpdateReticle() end },
    { id = 'reticle.scale', type = 'slider', label = 'Reticle size', section = 'Reticle', order = 20,
        desc = 'Size of the centre reticle as a share of its original artwork. It does not follow the interface scale. Same as /sqms reticle scale.',
        keywords = 'reticle size scale bigger smaller',
        root = 'db', path = 'hordeReticleScale', min = 0.1, max = 2, step = 0.01, format = '%.0f%%', scale = 100,
        default = 2 / 3, drag = true, combatSafe = true,
        disabled = function() return not ns.HordeReticle end,
        apply = function() ns.HordeReticle:ApplyReticleScale() end },

    { id = 'reticle.compass', type = 'toggle', label = 'Waypoint compass on reticle', section = 'Waypoint Compass', order = 30,
        desc = 'When a map waypoint is active, the Horde crest centre diamond rotates toward your destination with an orbiting directional chevron.',
        keywords = 'reticle waypoint compass arrow chevron orbit direction',
        root = 'db', path = 'hordeReticleCompass', default = true, combatSafe = true,
        apply = refreshReticle },
    { id = 'reticle.compassDistance', type = 'toggle', label = 'Show distance under reticle', section = 'Waypoint Compass', order = 40,
        desc = 'Displays compact yard distance beneath the crest while the compass needle is detached.',
        keywords = 'reticle compass distance yards readout',
        root = 'db', path = 'hordeReticleCompassDistance', default = true, combatSafe = true,
        disabled = function() return not (ns.db and ns.db.hordeReticleCompass ~= false) end,
        apply = refreshReticle },
    { id = 'reticle.compassAutoClear', type = 'toggle', label = 'Auto-clear waypoint on arrival', section = 'Waypoint Compass', order = 50,
        desc = 'Automatically clears the user waypoint and docks the centre diamond back into the crest once within 10 yards.',
        keywords = 'reticle compass arrive clear dock auto',
        root = 'db', path = 'hordeReticleCompassAutoClear', default = true, combatSafe = true,
        disabled = function() return not (ns.db and ns.db.hordeReticleCompass ~= false) end,
        apply = refreshReticle },
    { id = 'reticle.compassQuests', type = 'toggle', label = 'Track active quest & objectives', section = 'Waypoint Compass', order = 60,
        desc = 'Points the reticle compass at your supertracked quest objective, map pin, POI, or corpse when tracking one.',
        keywords = 'reticle compass quest supertrack objective pin poi corpse',
        root = 'db', path = 'hordeReticleCompassQuests', default = true, combatSafe = true,
        disabled = function() return not (ns.db and ns.db.hordeReticleCompass ~= false) end,
        apply = refreshReticle },
    { id = 'reticle.compassCombatDim', type = 'toggle', label = 'Hide compass during combat', section = 'Waypoint Compass', order = 70,
        desc = 'Hides the reticle compass while in combat so combat cues stay completely uncluttered. It also hides whenever the reticle mouseover gate is open.',
        keywords = 'reticle compass combat hide alpha',
        root = 'db', path = 'hordeReticleCompassCombatDim', default = true, combatSafe = true,
        disabled = function() return not (ns.db and ns.db.hordeReticleCompass ~= false) end,
        apply = refreshReticle },

    { id = 'reticle.interactGold', type = 'toggle', label = 'Gold glow over interactables', section = 'Contextual Cues', order = 80,
        desc = 'Turns the Horde crest and aura gold when aimed at an interactable NPC, questgiver, vendor, or lootable corpse.',
        keywords = 'reticle gold interact npc quest vendor loot',
        root = 'db', path = 'hordeReticleInteractGold', default = true, combatSafe = true,
        apply = refreshReticle },
    { id = 'reticle.worldObjects', type = 'toggle', label = 'Gathering & world object cues', section = 'Contextual Cues', order = 85,
        desc = 'Detects mining veins, herbs, chests, mailboxes, fishing bobbers, skinnable corpses, and quest objects under the reticle.',
        keywords = 'reticle mining herb skinning chest loot object node gather',
        root = 'db', path = 'hordeReticleWorldObjects', default = true, combatSafe = true,
        apply = refreshReticle },
    { id = 'reticle.contextIcon', type = 'toggle', label = 'Morph centre glyph by context', section = 'Contextual Cues', order = 88,
        desc = 'Transforms the Horde crest centre diamond into a custom minimalist glyph (pickaxe, leaf, dagger, loot star, padlock, ring, envelope) when aimed at gathering nodes, corpses, or interactables.',
        keywords = 'reticle glyph morph centre center pickaxe herb loot dagger lock',
        root = 'db', path = 'hordeReticleContextIcon', default = true, combatSafe = true,
        apply = refreshReticle },
    { id = 'reticle.friendlyGlow', type = 'toggle', label = 'Green glow on friendly when reticle open', section = 'Contextual Cues', order = 90,
        desc = 'Shows an emerald glow around the reticle when the mouseover gate is open over a friendly player, NPC, or pet.',
        keywords = 'reticle green friendly glow mouseover open ally',
        root = 'db', path = 'hordeReticleFriendlyGlow', default = true, combatSafe = true,
        apply = refreshReticle },
})
