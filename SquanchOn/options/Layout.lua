-- SPDX-License-Identifier: MIT
-- Layout page: opens the layout editor (/sqedit) and exposes the two values
-- the editor keeps for the session, its grid step and the 16:9 stream guide.
local _, ns = ...
local Options = ns.Options
if not Options then return end

local function editor() return ns.LayoutEditor end
Options:Category({ id = 'layout', title = 'Layout', order = 140,
    desc = 'Move and resize the interface on a pixel grid.',
    hidden = function() return not editor() end })

-- Redraw only an editor that has been built and is showing.
local function redraw()
    local e = editor()
    if e.active and e.root then e:DrawCanvas(); e:Refresh() end
end

Options:Add('layout', {
    { id = 'layout.theme', type = 'choice', label = 'HUD layout theme', section = 'Layout Themes', order = 5,
        combatSafe = false,
        desc = 'Applies a complete HUD layout preset (Classic Stacked, Split Center, Cornered Immersion, Character Follow, Group & Healer). Your original Squanch-On Classic layout is preserved and can be restored anytime.',
        keywords = 'layout theme preset gonkast classic split corners plates follow healer default',
        hidden = function() return not ns.LayoutThemes end,
        values = function() return ns.LayoutThemes and ns.LayoutThemes:Ids() or { 'squanchon_default' } end,
        labels = function() return ns.LayoutThemes and ns.LayoutThemes:Labels() or { squanchon_default = 'Squanch-On Classic (Default)' } end,
        get = function() return ns.LayoutThemes and ns.LayoutThemes:CurrentId() or 'squanchon_default' end,
        set = function(_, value) if ns.LayoutThemes then ns.LayoutThemes:Apply(value) end end },
    { id = 'layout.visualPicker', type = 'action', label = 'Visual layout picker', button = 'Open Layout Hub',
        section = 'Layout Themes', order = 8, combatSafe = true,
        desc = 'Opens the interactive visual menu hub with clickable HUD layout diagrams. Same as /sqmenu layout.',
        keywords = 'layout picker visual hub gonkast',
        hidden = function() return not ns.VisualMenu end,
        func = function()
            if ns.OptionsWindow and ns.OptionsWindow.frame then ns.OptionsWindow.frame:Hide() end
            ns.VisualMenu:Open('layout')
        end },
    { id = 'layout.restoreDefault', type = 'action', label = 'Restore Squanch-On Default layout', button = 'Restore Default',
        section = 'Layout Themes', order = 10, combatSafe = false,
        desc = 'Restores your saved original Squanch-On layout positions.',
        keywords = 'layout restore default original reset',
        hidden = function() return not ns.LayoutThemes end,
        func = function()
            local ok, msg = ns.LayoutThemes:Apply('squanchon_default')
            if not ok then return false, msg end
            return msg
        end },
    { id = 'layout.open', type = 'action', label = 'Move and resize the interface', button = 'Open layout editor',
        section = 'Editor', order = 10, combatSafe = false,
        desc = 'Opens the layout grid: drag a box to move it, drag a bottom corner to resize it. Same as /sqedit.',
        keywords = 'layout editor move resize position unlock sqedit',
        func = function()
            if ns.OptionsWindow and ns.OptionsWindow.frame then ns.OptionsWindow.frame:Hide() end
            if editor():Open() == false then return false, 'Layout editing is available out of combat.' end
        end },
    { id = 'layout.grid', type = 'choice', label = 'Grid step', section = 'Editor', order = 20, combatSafe = true,
        desc = 'Distance in screen pixels that dragged boxes snap to and that the grid lines are drawn at. Arrow keys still move 10 pixels, and the step returns to 10 after a reload.',
        keywords = 'grid snap step pixels',
        values = { 5, 10, 20 }, labels = { '5 px', '10 px', '20 px' }, default = 10,
        get = function() return editor().grid end,
        set = function(_, value) editor().grid = value; redraw() end },
    { id = 'layout.stream', type = 'toggle', label = '16:9 stream guide', section = 'Editor', order = 30, combatSafe = true,
        desc = 'Shades the part of an ultrawide screen that falls outside a centred 16:9 capture. Same as the guide button in the editor; it is on again after a reload.',
        keywords = 'stream guide 16:9 obs crop capture',
        default = true,
        get = function() return editor().stream and true or false end,
        set = function(_, value) editor().stream = value; redraw() end },
})
