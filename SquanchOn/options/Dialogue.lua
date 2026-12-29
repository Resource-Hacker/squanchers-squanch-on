-- SPDX-License-Identifier: MIT
-- Dialogue & Quests options page for Squanch-On's native luxury DialogueUI.
-- Values are stored sparsely in ns.db.dialogue.
local _, ns = ...
local Options, DUI = ns.Options, ns.DialogueUI
if not Options or not DUI then return end

local function off() return not DUI:Setting('enabled') end
local function camOff() return off() or DUI:Setting('cameraMode') == 'off' end
local function narratorOff() return not DUI:Setting('narratorEnabled') end

local function row(key, spec)
    spec.id = 'dialogue.' .. key
    spec.default = DUI:Default(key)
    spec.combatSafe = true
    spec.get = function() return DUI:Setting(key) end
    spec.set = function(_, value) DUI:Set(key, value) end
    spec.keywords = 'dialogue quest gossip npc book spoken voiceover ' .. (spec.keywords or '')
    if key ~= 'enabled' and spec.disabled == nil then spec.disabled = off end
    return spec
end

Options:Category({
    id = 'dialogue',
    title = 'Dialogue & Quests',
    order = 102,
    desc = 'Immersive luxury NPC dialogue, quest rewards, Spoken voiceover bar, and book reader.',
})

Options:Add('dialogue', {
    -- Core & Layout ----------------------------------------------------------
    row('enabled', {
        type = 'toggle', label = 'Enable Luxury Dialogue UI', section = 'Dialogue & Layout', order = 10,
        desc = 'Replaces Blizzard quest and gossip windows with Squanch-On\'s carved-walnut and forged-brass dialogue frame. Toggling off immediately restores native Blizzard frames without reloading.',
        keywords = 'enable toggle replace quest gossip frame',
    }),
    {
        id = 'dialogue.preview', type = 'action', label = 'Preview Dialogue UI', button = 'Preview Dialogue',
        section = 'Dialogue & Layout', order = 15, combatSafe = true,
        desc = 'Opens a live sample quest dialogue with 3D portrait, Spoken bar, and reward upgrade/sell badges so you can inspect placement and style away from an NPC. Same as /sqdialogue test.',
        keywords = 'dialogue preview test demo mockup sample sqdialogue',
        func = function() DUI:OpenPreview() end,
    },
    row('replaceBooks', {
        type = 'toggle', label = 'Use for readable books & scrolls', section = 'Dialogue & Layout', order = 20,
        desc = 'Displays lore books, plaques, and scrolls inside the same Dialogue UI with keyboard page turning.',
        keywords = 'book scroll item text readable lore page',
    }),
    row('side', {
        type = 'choice', label = 'Screen placement', section = 'Dialogue & Layout', order = 30,
        values = { 'target', 'right', 'left', 'center' },
        labels = { 'Target Drawer', 'Right', 'Left', 'Center' },
        desc = 'Docks flushly out of the Target unit frame drawer by default, automatically falling back to a floating panel whenever no Target frame is visible (such as readable books or preview without a target). Camera shoulder framing opens space opposite the panel.',
        keywords = 'side position anchor target drawer left right center dock',
    }),
    row('scale', {
        type = 'slider', label = 'Frame scale', section = 'Dialogue & Layout', order = 40,
        min = 0.75, max = 1.35, step = 0.05, format = '%.0f%%', scale = 100, drag = true,
        desc = 'Overall scale of the Dialogue UI frame.',
        keywords = 'scale size zoom proportion',
    }),
    row('fontSize', {
        type = 'slider', label = 'Body text size', section = 'Dialogue & Layout', order = 50,
        min = 11, max = 18, step = 1, format = '%.0f pt', drag = true,
        desc = 'Font size used for quest descriptions, gossip text, objectives, and book pages.',
        keywords = 'font text size readable typography',
    }),
    row('showPortrait', {
        type = 'toggle', label = 'Show 3D animated NPC portrait', section = 'Dialogue & Layout', order = 60,
        desc = 'Displays a framed 3D NPC bust beside the title that lip-syncs automatically while Spoken voiceover is playing.',
        keywords = 'portrait 3d model bust face lipsync animation',
    }),
    row('animateOpen', {
        type = 'toggle', label = 'Smooth opening animation', section = 'Dialogue & Layout', order = 70,
        desc = 'Uses Squanch-On\'s drawer unfold motion when a new NPC conversation opens.',
        keywords = 'animation unfold motion open transition',
    }),

    -- Controls & Keyboard ----------------------------------------------------
    row('keySpace', {
        type = 'toggle', label = 'Spacebar to advance & confirm', section = 'Controls & Keyboard', order = 10,
        desc = 'Press Space to scroll long text, accept or turn in quests, confirm inline prompts, or turn book pages.',
        keywords = 'spacebar space confirm accept turnin keyboard',
    }),
    row('keyNumbers', {
        type = 'toggle', label = 'Number keys 1–9 for choices', section = 'Controls & Keyboard', order = 20,
        desc = 'Press 1 through 9 to pick gossip options, select quests, or choose quest rewards.',
        keywords = 'number keys hotkeys 1 9 select gossip reward',
    }),
    row('keyTab', {
        type = 'toggle', label = 'Tab to cycle quest rewards', section = 'Controls & Keyboard', order = 30,
        desc = 'Press Tab during quest completion to cycle through selectable reward cards.',
        keywords = 'tab cycle reward choice keyboard',
    }),
    row('autoSelectSingle', {
        type = 'toggle', label = 'Auto-select single gossip option', section = 'Controls & Keyboard', order = 40,
        desc = 'Automatically selects a lone non-quest gossip option when Blizzard flags it as the sole action (hold Shift to stay on the greeting).',
        keywords = 'auto select single gossip skip shift',
    }),
    row('rightClickClose', {
        type = 'toggle', label = 'Right-click panel to close', section = 'Controls & Keyboard', order = 50,
        desc = 'Right-clicking empty space inside the dialogue window closes the conversation cleanly.',
        keywords = 'right click close dismiss mouse',
    }),

    -- Quest Rewards ----------------------------------------------------------
    row('highlightUpgrades', {
        type = 'toggle', label = 'Highlight item level upgrades', section = 'Quest Rewards', order = 10,
        desc = 'Marks usable quest reward gear that exceeds your equipped item level with a green +ilvl badge.',
        keywords = 'upgrade ilvl item level gear badge green',
    }),
    row('markBestSell', {
        type = 'toggle', label = 'Mark highest vendor-value choice', section = 'Quest Rewards', order = 20,
        desc = 'Highlights the highest-selling choice reward with a gold vendor-value badge.',
        keywords = 'best sell vendor gold money price coin',
    }),
    row('autoCompare', {
        type = 'toggle', label = 'Auto-compare hovered rewards', section = 'Quest Rewards', order = 30,
        desc = 'Automatically shows equipped comparison tooltips when hovering a quest reward card.',
        keywords = 'compare tooltip equipped gear hover',
    }),

    -- Immersion, Camera & Spoken Voiceover -----------------------------------
    row('cameraMode', {
        type = 'choice', label = 'Dialogue camera focus', section = 'Immersion & Voiceover', order = 10,
        values = { 'off', 'pan', 'focus' },
        labels = { 'Off', 'Gentle Pan', 'Close Focus' },
        desc = 'Smoothly zooms, tightens FOV, frames your character opposite the dialogue panel, and restores your exact camera when finished.',
        keywords = 'camera zoom shoulder fov focus pan immersion',
    }),
    row('cameraZoom', {
        type = 'slider', label = 'Dialogue camera distance', section = 'Immersion & Voiceover', order = 20,
        min = 2.5, max = 10.0, step = 0.25, format = '%.2f yd', drag = true,
        disabled = camOff,
        desc = 'Target camera distance (yards) when dialogue camera focus zooms in on an NPC conversation.',
        keywords = 'camera distance zoom yards closeup',
    }),
    row('dimHud', {
        type = 'toggle', label = 'Dim HUD while talking', section = 'Immersion & Voiceover', order = 30,
        desc = 'Smoothly fades action bars, side drawers, chat, and minimap through Explorer Mode while keeping the dialogue frame crisp (never hides UIParent).',
        keywords = 'dim hud fade hide explorer mode immersion',
    }),
    row('showSpokenBar', {
        type = 'toggle', label = 'Show embedded Spoken voiceover bar', section = 'Immersion & Voiceover', order = 40,
        desc = 'Integrates Spoken playback controls, progress bar, queue count, and R hotkey directly inside the dialogue header when Spoken is installed.',
        keywords = 'spoken voiceover audio bar progress controls r',
    }),
    row('highlightSpoken', {
        type = 'toggle', label = 'Highlight spoken sentence in gold', section = 'Immersion & Voiceover', order = 50,
        desc = 'Softly illuminates the words currently being narrated by Spoken inside the dialogue text.',
        keywords = 'spoken highlight sentence word caption gold karaoke',
    }),

    -- Spoken Narration Card --------------------------------------------------
    row('narratorEnabled', {
        type = 'toggle', label = 'Enable Luxury Spoken Narrator', section = 'Spoken Narration Card', order = 10,
        disabled = false,
        desc = 'Registers Squanch-On as Spoken\'s active narrator card with carved-wood & beaten-brass framing, live 3D portrait, word-level karaoke captions, and smooth handoff from the Dialogue UI. Toggling off restores your previous Spoken style immediately.',
        keywords = 'spoken narrator card voiceover style enable toggle',
    }),
    {
        id = 'dialogue.narratorPreview', type = 'action', label = 'Preview Narrator Card', button = 'Preview Narrator',
        section = 'Spoken Narration Card', order = 15, combatSafe = true,
        desc = 'Displays a live sample Spoken narration card with 3D talking portrait, simulated word-level karaoke progress, and queue drawer. Same as /sqdialogue narrator test or /sqnarrator test.',
        keywords = 'spoken narrator preview test sample demo sqnarrator',
        func = function()
            if ns.SpokenNarrator and ns.SpokenNarrator.OpenPreview then
                ns.SpokenNarrator:OpenPreview()
            end
        end,
    },
    row('narratorPortrait3D', {
        type = 'toggle', label = '3D talking portrait', section = 'Spoken Narration Card', order = 20,
        disabled = narratorOff,
        desc = 'Shows a live 3D lip-synced NPC bust inside the narrator card portrait bezel when the speaker is a creature, falling back cleanly to Spoken\'s emblem or book art for places and readables.',
        keywords = 'spoken narrator portrait 3d model bust lipsync',
    }),
    row('narratorShowArtwork', {
        type = 'toggle', label = 'Show zone artwork for Spoken Places', section = 'Spoken Narration Card', order = 30,
        disabled = narratorOff,
        desc = 'Displays scenic 2:1 zone and subzone artwork in a framed strip when Spoken Places narrates a location.',
        keywords = 'spoken places artwork picture zone scenery image',
    }),
    row('narratorTypewriter', {
        type = 'toggle', label = 'Typewriter reveal mode', section = 'Spoken Narration Card', order = 40,
        disabled = narratorOff,
        desc = 'Reveals caption text progressively as words are spoken instead of showing the full gliding text with gold word-level karaoke highlighting.',
        keywords = 'spoken narrator typewriter reveal karaoke captions',
    }),
    row('narratorLines', {
        type = 'slider', label = 'Visible caption lines', section = 'Spoken Narration Card', order = 50,
        min = 2, max = 5, step = 1, format = '%.0f lines', drag = true,
        disabled = narratorOff,
        desc = 'Number of gliding caption lines visible before scrolling or expanding the full transcript.',
        keywords = 'spoken narrator lines rows caption height',
    }),
    row('narratorScale', {
        type = 'slider', label = 'Card scale', section = 'Spoken Narration Card', order = 60,
        min = 0.75, max = 1.40, step = 0.05, format = '%.0f%%', scale = 100, drag = true,
        disabled = narratorOff,
        desc = 'Overall scale of the Spoken narration card. You can also hold Ctrl and scroll the mouse wheel over the card.',
        keywords = 'spoken narrator scale size zoom',
    }),
    row('narratorLocked', {
        type = 'toggle', label = 'Lock & click-through body', section = 'Spoken Narration Card', order = 70,
        disabled = narratorOff,
        desc = 'Keeps the narration card body click-through so it never steals mouselook or world clicks while keeping the top header drag handle, transport buttons, caption scroll wheel, and queue pill interactive.',
        keywords = 'spoken narrator lock click through mouse drag',
    }),
    {
        id = 'dialogue.narratorReset', type = 'action', label = 'Reset Narrator Position', button = 'Reset Position',
        section = 'Spoken Narration Card', order = 80, combatSafe = true,
        desc = 'Returns the Spoken narration card to its default top-center resting position. Same as /sqdialogue narrator reset.',
        keywords = 'spoken narrator reset position anchor default',
        func = function()
            if ns.SpokenNarrator and ns.SpokenNarrator.ResetPosition then
                ns.SpokenNarrator:ResetPosition()
            end
        end,
    },
})
