-- SPDX-License-Identifier: MIT
-- Squanch-On HUD Layout Themes (ns.LayoutThemes).
-- Keeps the user's current Squanch-On layout as the non-destructive default
-- (auto-snapshotted before switching away) and adds selectable Gonkast-inspired
-- HUD layout presets: Classic Stacked, Split Center, Cornered Immersion, and
-- Group & Healer Center.
local _, ns = ...
local Layouts = {}
ns.LayoutThemes = Layouts

-- Normalized diagram boxes (x, y from bottom-left [0..1], w, h) used both to
-- render accurate miniature previews in the Visual Hub and to compute clean
-- screen-independent unit/cast bar coordinates.
local PRESETS = {
    {
        id = 'squanchon_default',
        name = 'Squanch-On Classic',
        tag = 'Default',
        subtitle = 'Your current Squanch-On layout (Player & Target flanking center cast bars)',
        diagram = {
            player = { 0.24, 0.17, 0.16, 0.08 },
            target = { 0.60, 0.17, 0.16, 0.08 },
            cast   = { 0.42, 0.20, 0.16, 0.04 },
            tcast  = { 0.42, 0.26, 0.16, 0.04 },
            party  = { 0.05, 0.46, 0.12, 0.30 },
            bars   = { 0.35, 0.05, 0.30, 0.08 },
            chat   = { 0.03, 0.05, 0.20, 0.24 },
            map    = { 0.82, 0.05, 0.14, 0.24 },
        },
    },
    {
        id = 'classic',
        name = 'Classic Stacked',
        tag = 'Gonkast',
        subtitle = 'Player centered low above bars; Target centered high like a boss frame',
        diagram = {
            player = { 0.41, 0.18, 0.18, 0.08 },
            target = { 0.41, 0.82, 0.18, 0.08 },
            cast   = { 0.39, 0.12, 0.22, 0.04 },
            tcast  = { 0.40, 0.75, 0.20, 0.04 },
            party  = { 0.04, 0.48, 0.13, 0.32 },
            bars   = { 0.35, 0.04, 0.30, 0.06 },
            chat   = { 0.03, 0.05, 0.20, 0.24 },
            map    = { 0.82, 0.05, 0.14, 0.24 },
        },
    },
    {
        id = 'split',
        name = 'Split Center',
        tag = 'Gonkast',
        subtitle = 'Player and Target paired side-by-side right above center action bars',
        diagram = {
            player = { 0.31, 0.17, 0.18, 0.08 },
            target = { 0.51, 0.17, 0.18, 0.08 },
            cast   = { 0.31, 0.27, 0.18, 0.04 },
            tcast  = { 0.51, 0.27, 0.18, 0.04 },
            party  = { 0.04, 0.46, 0.13, 0.32 },
            bars   = { 0.35, 0.05, 0.30, 0.08 },
            chat   = { 0.03, 0.05, 0.20, 0.24 },
            map    = { 0.82, 0.05, 0.14, 0.24 },
        },
    },
    {
        id = 'corners',
        name = 'Cornered Immersion',
        tag = 'Gonkast',
        subtitle = 'Open center view: Player bottom-left, Target mirrored top-right',
        diagram = {
            player = { 0.06, 0.34, 0.17, 0.08 },
            target = { 0.77, 0.80, 0.17, 0.08 },
            cast   = { 0.39, 0.16, 0.22, 0.04 },
            tcast  = { 0.77, 0.73, 0.17, 0.04 },
            party  = { 0.04, 0.54, 0.13, 0.30 },
            bars   = { 0.35, 0.05, 0.30, 0.08 },
            chat   = { 0.03, 0.05, 0.20, 0.24 },
            map    = { 0.82, 0.05, 0.14, 0.24 },
        },
    },
    {
        id = 'plates',
        name = 'Character Follow',
        tag = 'Gonkast',
        subtitle = 'Player frame tracks beneath your character using race/form camera offsets',
        diagram = {
            player = { 0.42, 0.34, 0.16, 0.08 },
            target = { 0.41, 0.78, 0.18, 0.08 },
            cast   = { 0.41, 0.26, 0.18, 0.04 },
            tcast  = { 0.41, 0.71, 0.18, 0.04 },
            party  = { 0.04, 0.48, 0.13, 0.30 },
            bars   = { 0.35, 0.04, 0.30, 0.07 },
            chat   = { 0.03, 0.05, 0.20, 0.24 },
            map    = { 0.82, 0.05, 0.14, 0.24 },
        },
    },
    {
        id = 'group_center',
        name = 'Group & Healer',
        tag = 'Group',
        subtitle = 'Party & Raid frames centered in your sightline flanked by Player and Target',
        diagram = {
            player = { 0.16, 0.18, 0.16, 0.08 },
            target = { 0.68, 0.18, 0.16, 0.08 },
            cast   = { 0.40, 0.12, 0.20, 0.04 },
            tcast  = { 0.68, 0.28, 0.16, 0.04 },
            party  = { 0.36, 0.20, 0.28, 0.22 },
            bars   = { 0.35, 0.04, 0.30, 0.06 },
            chat   = { 0.03, 0.05, 0.18, 0.22 },
            map    = { 0.82, 0.05, 0.14, 0.22 },
        },
    },
}

local BY_ID, IDS, LABELS = {}, {}, {}
for _, p in ipairs(PRESETS) do
    BY_ID[p.id] = p
    IDS[#IDS + 1] = p.id
    LABELS[p.id] = p.name .. ' (' .. p.tag .. ')'
end
local ALIASES = {
    default = 'squanchon_default', squanchon = 'squanchon_default', mine = 'squanchon_default',
    classic = 'classic', split = 'split', corners = 'corners',
    plates = 'plates', follow = 'plates', platehud = 'plates',
    group = 'group_center', healer = 'group_center', raid = 'group_center',
}

local function deepCopy(v)
    if type(v) ~= 'table' then return v end
    local out = {}
    for k, val in pairs(v) do out[k] = deepCopy(val) end
    return out
end

local function store()
    if ns.db then
        if type(ns.db.layoutThemes) ~= 'table' then ns.db.layoutThemes = {} end
        return ns.db.layoutThemes
    end
    Layouts._fallback = Layouts._fallback or {}
    return Layouts._fallback
end

function Layouts:List() return PRESETS end
function Layouts:Ids() return IDS end
function Layouts:Labels() return LABELS end

function Layouts:Get(id)
    if not id then return BY_ID.squanchon_default end
    local k = tostring(id):lower()
    return BY_ID[k] or BY_ID[ALIASES[k]]
end

function Layouts:CurrentId()
    local s = store()
    if type(s.active) == 'string' and BY_ID[s.active] then return s.active end
    return 'squanchon_default'
end

function Layouts:Current()
    return BY_ID[self:CurrentId()] or BY_ID.squanchon_default
end

local SNAP_MOVERS = { 'player', 'target', 'pet', 'targettarget', 'focus', 'party', 'raid1', 'raid2', 'raid3' }
local SNAP_TARGETS = { 'cast_bar', 'target_cast_bar', 'focus_cast_bar' }

function Layouts:CaptureDefaultSnapshot(force)
    local s = store()
    if s.defaultSnapshot and not force then return end
    local uf = ns.UnitFrames
    local snap = { movers = {}, targets = {}, party = nil }
    if uf and uf.db and uf.db.movers then
        for _, key in ipairs(SNAP_MOVERS) do
            if uf.db.movers[key] ~= nil then
                snap.movers[key] = deepCopy(uf.db.movers[key])
            end
        end
        if uf.db.units and uf.db.units.party then
            local p = uf.db.units.party
            snap.party = {
                width = p.width, height = p.height,
                growthDirection = p.growthDirection,
                verticalSpacing = p.verticalSpacing,
                horizontalSpacing = p.horizontalSpacing,
            }
        end
    end
    if ns.LayoutEditor and ns.LayoutEditor.Read then
        for _, id in ipairs(SNAP_TARGETS) do
            local r = ns.LayoutEditor:Read(id)
            if r then snap.targets[id] = deepCopy(r) end
        end
    end
    s.defaultSnapshot = snap
end

local function placeUnitMover(key, xFromLeft, yFromBottom)
    local uf = ns.UnitFrames
    if not (uf and uf.db and uf.db.movers) then return end
    uf.db.movers[key] = { x = math.floor(xFromLeft + 0.5), y = math.floor(yFromBottom + 0.5) }
end

local function placeLayoutTarget(id, centerXFrac, bottomYFrac, widthPx, heightPx)
    if not (ns.LayoutEditor and ns.LayoutEditor.Metrics and ns.LayoutEditor.Store) then return end
    local pw, ph = ns.LayoutEditor:Metrics()
    if not pw or not ph or pw <= 0 or ph <= 0 then return end
    local w = widthPx or 300
    local h = heightPx or 26
    local x = pw * centerXFrac - w * 0.5
    local y = ph * (1 - bottomYFrac) - h
    ns.LayoutEditor:Store(id, { x = math.floor(x + 0.5), y = math.floor(y + 0.5), w = w, h = h })
end

function Layouts:Apply(id)
    if InCombatLockdown() then return false, 'Layout themes can be switched out of combat.' end
    local preset = self:Get(id)
    if not preset then return false, 'Unknown layout theme: ' .. tostring(id) end
    local uf = ns.UnitFrames
    if not (uf and uf.db) then return false, 'Unit frames not initialized yet.' end

    local s = store()
    -- Capture the user's original Squanch-On layout once before modifying movers.
    if self:CurrentId() == 'squanchon_default' and preset.id ~= 'squanchon_default' then
        self:CaptureDefaultSnapshot(false)
    end

    if preset.id == 'squanchon_default' then
        local snap = s.defaultSnapshot
        if snap then
            for _, key in ipairs(SNAP_MOVERS) do
                if snap.movers[key] ~= nil then uf.db.movers[key] = deepCopy(snap.movers[key]) end
            end
            if snap.party and uf.db.units and uf.db.units.party then
                local p = uf.db.units.party
                for k, v in pairs(snap.party) do p[k] = v end
            end
            if ns.LayoutEditor and ns.LayoutEditor.Store then
                for _, tid in ipairs(SNAP_TARGETS) do
                    ns.LayoutEditor:Store(tid, snap.targets[tid] and deepCopy(snap.targets[tid]) or nil)
                end
            end
        end
    else
        local uiW = (UIParent and UIParent.GetWidth and UIParent:GetWidth()) or 1920
        local uiH = (UIParent and UIParent.GetHeight and UIParent:GetHeight()) or 1080
        local pw = (uf.db.units.player and uf.db.units.player.width) or 205
        local ph = (uf.db.units.player and uf.db.units.player.height) or 47
        local tw = (uf.db.units.target and uf.db.units.target.width) or 205
        local th = (uf.db.units.target and uf.db.units.target.height) or 47
        local fw = (uf.db.units.focus and uf.db.units.focus.width) or 270
        local party = uf.db.units.party

        if preset.id == 'classic' then
            placeUnitMover('player', uiW * 0.50 - pw * 0.5, uiH * 0.25)
            placeUnitMover('pet', uiW * 0.50 - pw * 0.5 - 104, uiH * 0.23)
            placeUnitMover('target', uiW * 0.50 - tw * 0.5, uiH * 0.90)
            placeUnitMover('targettarget', uiW * 0.50 + tw * 0.5 + 10, uiH * 0.885)
            placeUnitMover('focus', uiW * 0.72, uiH * 0.70)
            placeUnitMover('party', uiW * 0.04, uiH * 0.78)
            placeUnitMover('raid1', uiW * 0.04, uiH * 0.78)
            if party then party.growthDirection = 'DOWN_RIGHT'; party.verticalSpacing = 6 end
            placeLayoutTarget('cast_bar', 0.50, 0.165, 300, 26)
            placeLayoutTarget('target_cast_bar', 0.50, 0.79, 280, 24)
            placeLayoutTarget('focus_cast_bar', 0.78, 0.62, 260, 22)
        elseif preset.id == 'split' then
            local gap = 14
            placeUnitMover('player', uiW * 0.50 - gap * 0.5 - pw, uiH * 0.24)
            placeUnitMover('pet', uiW * 0.50 - gap * 0.5 - pw, uiH * 0.24 - ph - 20)
            placeUnitMover('target', uiW * 0.50 + gap * 0.5, uiH * 0.24)
            placeUnitMover('targettarget', uiW * 0.50 + gap * 0.5 + tw - 93, uiH * 0.24 - th - 20)
            placeUnitMover('focus', uiW * 0.76, uiH * 0.62)
            placeUnitMover('party', uiW * 0.04, uiH * 0.76)
            placeUnitMover('raid1', uiW * 0.04, uiH * 0.76)
            if party then party.growthDirection = 'DOWN_RIGHT'; party.verticalSpacing = 6 end
            placeLayoutTarget('cast_bar', 0.44, 0.285, 220, 24)
            placeLayoutTarget('target_cast_bar', 0.56, 0.285, 220, 24)
            placeLayoutTarget('focus_cast_bar', 0.82, 0.54, 240, 22)
        elseif preset.id == 'corners' then
            placeUnitMover('player', uiW * 0.06, uiH * 0.36)
            placeUnitMover('pet', uiW * 0.06, uiH * 0.36 - ph - 18)
            placeUnitMover('target', uiW * 0.94 - tw, uiH * 0.90)
            placeUnitMover('targettarget', uiW * 0.94 - 93, uiH * 0.90 - th - 18)
            placeUnitMover('focus', uiW * 0.94 - fw, uiH * 0.74)
            placeUnitMover('party', uiW * 0.04, uiH * 0.86)
            placeUnitMover('raid1', uiW * 0.04, uiH * 0.86)
            if party then party.growthDirection = 'DOWN_RIGHT'; party.verticalSpacing = 6 end
            placeLayoutTarget('cast_bar', 0.50, 0.165, 300, 26)
            placeLayoutTarget('target_cast_bar', 0.88, 0.79, 240, 24)
            placeLayoutTarget('focus_cast_bar', 0.88, 0.66, 240, 22)
        elseif preset.id == 'plates' then
            -- Character-tracking layout powered by MIT CameraOverShoulderFix.
            local dx, dy = 0, -180
            if ns.CameraShoulderFix and ns.CameraShoulderFix.CharacterOffset then
                ns.CameraShoulderFix:Refresh()
                local zoom = _G.GetCameraZoom and GetCameraZoom() or 7
                dx, dy = ns.CameraShoulderFix:CharacterOffset(zoom, 170)
            end
            placeUnitMover('player', uiW * 0.50 + dx - pw * 0.5, uiH * 0.50 + dy)
            placeUnitMover('pet', uiW * 0.50 + dx - pw * 0.5 - 104, uiH * 0.50 + dy - 4)
            placeUnitMover('target', uiW * 0.50 - tw * 0.5, uiH * 0.86)
            placeUnitMover('targettarget', uiW * 0.50 + tw * 0.5 + 10, uiH * 0.845)
            placeUnitMover('focus', uiW * 0.74, uiH * 0.70)
            placeUnitMover('party', uiW * 0.04, uiH * 0.78)
            placeUnitMover('raid1', uiW * 0.04, uiH * 0.78)
            if party then party.growthDirection = 'DOWN_RIGHT'; party.verticalSpacing = 6 end
            placeLayoutTarget('cast_bar', 0.50, 0.24, 240, 22)
            placeLayoutTarget('target_cast_bar', 0.50, 0.75, 260, 22)
            placeLayoutTarget('focus_cast_bar', 0.80, 0.62, 240, 20)
        elseif preset.id == 'group_center' then
            placeUnitMover('player', uiW * 0.18, uiH * 0.25)
            placeUnitMover('pet', uiW * 0.18, uiH * 0.25 - ph - 18)
            placeUnitMover('target', uiW * 0.82 - tw, uiH * 0.25)
            placeUnitMover('targettarget', uiW * 0.82 - 93, uiH * 0.25 - th - 18)
            placeUnitMover('focus', uiW * 0.82 - fw, uiH * 0.66)
            -- Center party & raid grid cleanly between Player and Target!
            if party then
                party.width = 136; party.height = 36
                party.growthDirection = 'RIGHT_DOWN'
                party.horizontalSpacing = 6; party.verticalSpacing = 6
            end
            placeUnitMover('party', uiW * 0.50 - (136 * 5 + 24) * 0.5, uiH * 0.30)
            placeUnitMover('raid1', uiW * 0.50 - (75 * 5 + 12) * 0.5, uiH * 0.38)
            placeLayoutTarget('cast_bar', 0.50, 0.165, 300, 24)
            placeLayoutTarget('target_cast_bar', 0.76, 0.30, 220, 24)
            placeLayoutTarget('focus_cast_bar', 0.78, 0.58, 240, 22)
        end
    end

    s.active = preset.id
    uf:Update_AllFrames()
    if ns.CastBars and ns.CastBars.ApplyLayout then ns.CastBars:ApplyLayout() end
    if ns.GroupFrames and ns.GroupFrames.Refresh then ns.GroupFrames:Refresh() end
    if self.SyncCharacterFollow then self:SyncCharacterFollow() end
    if ns.VisualMenu and ns.VisualMenu.Refresh then ns.VisualMenu:Refresh() end
    return true, 'Layout theme applied: ' .. preset.name
end

-- Smooth out-of-combat character-following loop when the 'plates' layout is active.
local followDriver, curX, curY
function Layouts:SyncCharacterFollow()
    local active = self:CurrentId() == 'plates'
    if not active then
        if followDriver then followDriver:SetScript('OnUpdate', nil) end
        curX, curY = nil, nil
        return
    end
    if not followDriver then followDriver = CreateFrame('Frame') end
    followDriver:SetScript('OnUpdate', function(_, dt)
        if InCombatLockdown() or (ns.LayoutEditor and ns.LayoutEditor.active) then return end
        local uf = ns.UnitFrames
        local mover = uf and uf.movers and uf.movers.player
        local fix = ns.CameraShoulderFix
        if not (mover and fix and fix.CharacterOffset) then return end
        local uiW = (UIParent and UIParent.GetWidth and UIParent:GetWidth()) or 1920
        local uiH = (UIParent and UIParent.GetHeight and UIParent:GetHeight()) or 1080
        local pw = mover:GetWidth()
        if not pw or pw <= 1 then pw = 205 end
        local zoom = _G.GetCameraZoom and GetCameraZoom() or 7
        local dx, dy = fix:CharacterOffset(zoom, 170)
        local tx = uiW * 0.50 + dx - pw * 0.5
        local ty = uiH * 0.50 + dy
        if not curX then curX, curY = tx, ty
        else
            local k = math.min(1, (dt or 0.016) * 10)
            curX = curX + (tx - curX) * k
            curY = curY + (ty - curY) * k
        end
        if math.abs(tx - curX) > 0.25 or math.abs(ty - curY) > 0.25 or not mover._sqFollowPlaced then
            mover._sqFollowPlaced = true
            mover:ClearAllPoints()
            mover:SetPoint('TOPLEFT', UIParent, 'BOTTOMLEFT', curX, curY)
        end
    end)
end

local followInit = CreateFrame('Frame')
followInit:RegisterEvent('PLAYER_ENTERING_WORLD')
followInit:SetScript('OnEvent', function() Layouts:SyncCharacterFollow() end)

SLASH_SQUANCHERLAYOUTTHEME1 = '/sqlayout'
SlashCmdList.SQUANCHERLAYOUTTHEME = function(msg)
    local arg = tostring(msg or ''):lower():match('^%s*(.-)%s*$')
    if arg == '' or arg == 'list' then
        local names = {}
        for _, p in ipairs(PRESETS) do
            local mark = p.id == Layouts:CurrentId() and '*' or ''
            names[#names + 1] = p.id .. mark
        end
        print('|cffd4af37Squanch-On Layout Themes:|r ' .. table.concat(names, ', '))
        return
    end
    local ok, out = Layouts:Apply(arg)
    print('|cffd4af37Squanch-On:|r ' .. tostring(out))
end
