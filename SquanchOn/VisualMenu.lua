-- SPDX-License-Identifier: MIT
-- Squanch-On Visual Menu Hub (ns.VisualMenu) — Gonkast-inspired interactive
-- visual configuration hub featuring:
--   * Left column: interactive mini-screen HUD picker (click any piece to edit)
--     plus four carved navigation plates (Look & Theme, Layout Themes, Group &
--     Cast Bars, All Settings).
--   * Right column: live-apply visual Skin/Theme cards (Forged Gold default,
--     Carved Walnut Wood, Black Iron, Mountaineer Oak, Beastmaster Timber,
--     Survival Ranger, Winter Frost), visual HUD Layout Theme cards, and live
--     Group Frame / Cast Bar test & quick controls.
-- All borders and surfaces live-adapt to DarkSkin's active material theme.
local _, ns = ...
local Hub = { tab = 'look', skinCards = {}, layoutCards = {}, navButtons = {}, hotspots = {} }
ns.VisualMenu = Hub

local WHITE = [[Interface\Buttons\WHITE8X8]]
local W, H = 748, 528
local PAD = 14
local HEADER_H = 38
local LEFT_W = 296
local RIGHT_X = PAD + LEFT_W + 14
local RIGHT_W = W - RIGHT_X - PAD

local function skin() return ns.DarkSkin end
local function fontPath()
    if ns.UnitFrames and ns.UnitFrames.db and ns.UnitFrames.Font then
        return ns.UnitFrames:Font(ns.UnitFrames.db.font)
    end
    return _G.STANDARD_TEXT_FONT or [[Fonts\FRIZQT__.TTF]]
end

local function makeLabel(parent, text, size, isHeading)
    local fs = parent:CreateFontString(nil, 'OVERLAY')
    local s = skin()
    if isHeading and s and s.HeadingFont then
        local path = s:HeadingFont(size or 12)
        fs:SetFont(path, size or 12, 'OUTLINE')
        local c = s.headerTextColor or { 0.90, 0.69, 0.38 }
        fs:SetTextColor(c[1], c[2], c[3], 1)
    else
        fs:SetFont(fontPath(), size or 10, '')
        local c = (s and s.bodyTextColor) or { 0.90, 0.90, 0.86 }
        fs:SetTextColor(c[1], c[2], c[3], 1)
    end
    fs:SetShadowColor(0, 0, 0, 0.95)
    fs:SetShadowOffset(1, -1)
    fs:SetJustifyH('LEFT')
    fs:SetText(text or '')
    return fs
end

local function openTreeCategory(catId)
    if Hub.frame then Hub.frame:Hide() end
    if ns.OpenOptions then ns:OpenOptions(catId)
    elseif ns.OptionsWindow and ns.OptionsWindow.Open then ns.OptionsWindow:Open(catId) end
end

local function setStatus(msg, isError)
    if not Hub.statusText then return end
    Hub.statusText:SetText(msg or '')
    if isError then
        Hub.statusText:SetTextColor(1, 0.45, 0.35, 1)
    else
        local c = (skin() and skin().headerTextColor) or { 0.90, 0.72, 0.40 }
        Hub.statusText:SetTextColor(c[1], c[2], c[3], 0.95)
    end
end

-- Mini-screen interactive HUD preview -----------------------------------------
local HOTSPOT_SPECS = {
    { key = 'player', label = 'Player Frame',     color = { 0.36, 0.78, 0.38 }, click = function() openTreeCategory('unitframes.player') end },
    { key = 'target', label = 'Target Frame',     color = { 0.82, 0.30, 0.24 }, click = function() openTreeCategory('unitframes.target') end },
    { key = 'cast',   label = 'Player Cast Bar',  color = { 0.92, 0.72, 0.30 }, click = function() Hub:SelectTab('group') end },
    { key = 'tcast',  label = 'Target Cast Bar',  color = { 0.88, 0.48, 0.24 }, click = function() Hub:SelectTab('group') end },
    { key = 'party',  label = 'Group & Raid',     color = { 0.38, 0.62, 0.92 }, click = function() Hub:SelectTab('group') end },
    { key = 'bars',   label = 'Action Bars',      color = { 0.66, 0.54, 0.36 }, click = function() openTreeCategory('layout') end },
    { key = 'chat',   label = 'Chat Panel',       color = { 0.46, 0.46, 0.50 }, click = function() openTreeCategory('chat') end },
    { key = 'map',    label = 'Minimap & Panel',  color = { 0.76, 0.66, 0.32 }, click = function() openTreeCategory('appearance') end },
}

local function paintMiniMap(container, diagram, interactive)
    local cw, ch = container:GetSize()
    if cw <= 1 or ch <= 1 then return end
    for _, spec in ipairs(HOTSPOT_SPECS) do
        local box = diagram and diagram[spec.key]
        local slot = container._slots[spec.key]
        if slot and box then
            slot:ClearAllPoints()
            slot:SetPoint('BOTTOMLEFT', container, 'BOTTOMLEFT', box[1] * cw, box[2] * ch)
            slot:SetSize(math.max(10, box[3] * cw), math.max(5, box[4] * ch))
            slot:Show()
        elseif slot then
            slot:Hide()
        end
    end
end

local function createMiniMap(parent, w, h, interactive)
    local box = CreateFrame('Frame', nil, parent)
    box:SetSize(w, h)
    local s = skin()
    -- Stylized twilight Azeroth sky-to-earth gradient backdrop inside the screen preview
    local sky = box:CreateTexture(nil, 'BACKGROUND', nil, -6)
    sky:SetPoint('TOPLEFT', box, 'TOPLEFT', 2, -2)
    sky:SetPoint('BOTTOMRIGHT', box, 'BOTTOMRIGHT', -2, h * 0.42)
    sky:SetTexture(WHITE)
    if sky.SetGradient and _G.CreateColor then
        sky:SetGradient('VERTICAL', CreateColor(0.28, 0.16, 0.11, 0.92), CreateColor(0.08, 0.08, 0.12, 0.95))
    else
        sky:SetColorTexture(0.14, 0.10, 0.09, 0.95)
    end
    local ground = box:CreateTexture(nil, 'BACKGROUND', nil, -6)
    ground:SetPoint('TOPLEFT', box, 'TOPLEFT', 2, -h * 0.58)
    ground:SetPoint('BOTTOMRIGHT', box, 'BOTTOMRIGHT', -2, 2)
    ground:SetTexture(WHITE)
    if ground.SetGradient and _G.CreateColor then
        ground:SetGradient('VERTICAL', CreateColor(0.05, 0.06, 0.05, 0.96), CreateColor(0.14, 0.11, 0.08, 0.96))
    else
        ground:SetColorTexture(0.08, 0.07, 0.06, 0.96)
    end
    if s and s.SmallBorder then s:SmallBorder(box) end

    box._slots = {}
    for _, spec in ipairs(HOTSPOT_SPECS) do
        local kind = interactive and 'Button' or 'Frame'
        local item = CreateFrame(kind, nil, box)
        local bg = item:CreateTexture(nil, 'ARTWORK')
        bg:SetAllPoints(item)
        bg:SetColorTexture(spec.color[1], spec.color[2], spec.color[3], interactive and 0.62 or 0.78)
        item.bg = bg
        local rim = item:CreateTexture(nil, 'OVERLAY')
        rim:SetAllPoints(item)
        rim:SetColorTexture(1, 0.88, 0.56, 0)
        item.rim = rim
        if interactive then
            item:RegisterForClicks('LeftButtonUp')
            item:SetScript('OnEnter', function(self)
                self.bg:SetColorTexture(spec.color[1], spec.color[2], spec.color[3], 0.95)
                self.rim:SetColorTexture(1, 0.90, 0.56, 0.25)
                if Hub.mapHint then Hub.mapHint:SetText('Click to edit: ' .. spec.label) end
            end)
            item:SetScript('OnLeave', function(self)
                self.bg:SetColorTexture(spec.color[1], spec.color[2], spec.color[3], 0.62)
                self.rim:SetColorTexture(1, 0.88, 0.56, 0)
                if Hub.mapHint then Hub.mapHint:SetText('Click a piece of your HUD to change it') end
            end)
            item:SetScript('OnClick', spec.click)
        end
        box._slots[spec.key] = item
    end
    return box
end

-- Skin / Theme cards (Tab: 'look') --------------------------------------------
local function buildLookTab(parent)
    local panel = CreateFrame('Frame', nil, parent)
    panel:SetAllPoints(parent)

    local heading = makeLabel(panel, 'Look & Theme', 14, true)
    heading:SetPoint('TOPLEFT', panel, 'TOPLEFT', 4, -2)
    local sub = makeLabel(panel, 'Switch border material and colours live across the entire UI (no reload).', 9, false)
    sub:SetPoint('TOPLEFT', heading, 'BOTTOMLEFT', 0, -3)

    local s = skin()
    local list = (ns.Themes and ns.Themes:List()) or {}
    local compact = #list > 8
    local y = compact and -36 or -40
    local cardH = compact and 41 or 47
    local gap = compact and 4 or 5

    for _, preset in ipairs(list) do
        local card = CreateFrame('Button', nil, panel)
        card:SetSize(RIGHT_W - 8, cardH)
        card:SetPoint('TOPLEFT', panel, 'TOPLEFT', 4, y)
        card:RegisterForClicks('LeftButtonUp')
        card.presetId = preset.id

        local fill = card:CreateTexture(nil, 'BACKGROUND', nil, -5)
        fill:SetAllPoints(card)
        fill:SetColorTexture(preset.swatch.fill[1], preset.swatch.fill[2], preset.swatch.fill[3], 0.92)
        card.fill = fill

        local border = s and s:SmallBorder(card) or nil
        card.border = border

        -- Active highlight glow rim
        local activeGlow = card:CreateTexture(nil, 'BORDER')
        activeGlow:SetAllPoints(card)
        activeGlow:SetColorTexture(preset.swatch.rim[1], preset.swatch.rim[2], preset.swatch.rim[3], 0.16)
        activeGlow:Hide()
        card.activeGlow = activeGlow

        -- Miniature unit-frame swatch on left of card (mirroring Gonkast Look tab)
        local preview = CreateFrame('Frame', nil, card)
        preview:SetSize(70, 30)
        preview:SetPoint('LEFT', card, 'LEFT', 10, 0)
        local pBorder = preview:CreateTexture(nil, 'BACKGROUND')
        pBorder:SetAllPoints(preview)
        pBorder:SetColorTexture(preset.swatch.rim[1], preset.swatch.rim[2], preset.swatch.rim[3], 0.95)
        local pIn = preview:CreateTexture(nil, 'ARTWORK')
        pIn:SetPoint('TOPLEFT', preview, 'TOPLEFT', 3, -3)
        pIn:SetPoint('BOTTOMRIGHT', preview, 'BOTTOMRIGHT', -3, 3)
        pIn:SetColorTexture(preset.swatch.fill[1], preset.swatch.fill[2], preset.swatch.fill[3], 1)
        local pHp = preview:CreateTexture(nil, 'OVERLAY')
        pHp:SetPoint('TOPLEFT', pIn, 'TOPLEFT', 16, -4)
        pHp:SetPoint('RIGHT', pIn, 'RIGHT', -4, 0)
        pHp:SetHeight(11)
        pHp:SetColorTexture(0.28, 0.72, 0.30, 0.95)
        local pPw = preview:CreateTexture(nil, 'OVERLAY')
        pPw:SetPoint('TOPLEFT', pHp, 'BOTTOMLEFT', 0, -2)
        pPw:SetPoint('RIGHT', pIn, 'RIGHT', -12, 0)
        pPw:SetHeight(6)
        pPw:SetColorTexture(preset.swatch.accent[1], preset.swatch.accent[2], preset.swatch.accent[3], 0.95)
        local pPort = preview:CreateTexture(nil, 'OVERLAY')
        pPort:SetPoint('TOPLEFT', pIn, 'TOPLEFT', 3, -4)
        pPort:SetSize(11, 20)
        pPort:SetColorTexture(preset.swatch.rim[1] * 0.75, preset.swatch.rim[2] * 0.75, preset.swatch.rim[3] * 0.75, 0.95)

        local title = makeLabel(card, preset.name, 12, true)
        title:SetPoint('TOPLEFT', preview, 'TOPRIGHT', 12, -1)
        card.title = title

        local badge = makeLabel(card, preset.tag, 9, false)
        badge:SetPoint('TOPRIGHT', card, 'TOPRIGHT', -12, -10)
        badge:SetJustifyH('RIGHT')
        card.badge = badge

        local desc = makeLabel(card, preset.subtitle, 9, false)
        desc:SetPoint('TOPLEFT', title, 'BOTTOMLEFT', 0, -3)
        desc:SetPoint('RIGHT', card, 'RIGHT', -10, 0)
        desc:SetWordWrap(false)
        card.desc = desc

        card:SetScript('OnEnter', function(self)
            self.fill:SetColorTexture(
                math.min(1, preset.swatch.fill[1] + preset.swatch.accent[1] * 0.18),
                math.min(1, preset.swatch.fill[2] + preset.swatch.accent[2] * 0.18),
                math.min(1, preset.swatch.fill[3] + preset.swatch.accent[3] * 0.18),
                0.96
            )
        end)
        card:SetScript('OnLeave', function(self)
            self.fill:SetColorTexture(preset.swatch.fill[1], preset.swatch.fill[2], preset.swatch.fill[3], 0.92)
        end)
        card:SetScript('OnClick', function()
            if ns.Themes then
                local ok, msg = ns.Themes:Apply(preset.id)
                setStatus(msg, not ok)
                Hub:Refresh()
            end
        end)

        Hub.skinCards[#Hub.skinCards + 1] = card
        y = y - (cardH + gap)
    end

    local customBtn = ns.OptionWidgets and ns.OptionWidgets:Button(panel, 'Fine-tune Theme Colours...', 190, function()
        openTreeCategory('appearance.theme')
    end, 22, 'compact')
    if customBtn then
        customBtn:SetPoint('BOTTOMRIGHT', panel, 'BOTTOMRIGHT', -4, 4)
    end

    return panel
end

-- Layout Theme cards (Tab: 'layout') ------------------------------------------
local function buildLayoutTab(parent)
    local panel = CreateFrame('Frame', nil, parent)
    panel:SetAllPoints(parent)

    local heading = makeLabel(panel, 'Layout Themes', 14, true)
    heading:SetPoint('TOPLEFT', panel, 'TOPLEFT', 4, -2)
    local sub = makeLabel(panel, 'Your current Squanch-On layout is saved as Default and can be restored anytime.', 9, false)
    sub:SetPoint('TOPLEFT', heading, 'BOTTOMLEFT', 0, -3)

    local s = skin()
    local list = (ns.LayoutThemes and ns.LayoutThemes:List()) or {}
    local colW = math.floor((RIGHT_W - 18) / 2)
    local cardH = 102
    local gapX, gapY = 10, 8

    for i, preset in ipairs(list) do
        local col = (i - 1) % 2
        local row = math.floor((i - 1) / 2)
        local card = CreateFrame('Button', nil, panel)
        card:SetSize(colW, cardH)
        card:SetPoint('TOPLEFT', panel, 'TOPLEFT', 4 + col * (colW + gapX), -40 - row * (cardH + gapY))
        card:RegisterForClicks('LeftButtonUp')
        card.presetId = preset.id

        local bg = card:CreateTexture(nil, 'BACKGROUND', nil, -5)
        bg:SetAllPoints(card)
        if s then s:PaintFill(bg) else bg:SetColorTexture(0.08, 0.07, 0.06, 0.9) end
        card.bg = bg

        local glow = card:CreateTexture(nil, 'BORDER')
        glow:SetAllPoints(card)
        glow:SetColorTexture(0.90, 0.72, 0.36, 0.16)
        glow:Hide()
        card.activeGlow = glow

        if s and s.SmallBorder then s:SmallBorder(card) end

        local mini = createMiniMap(card, colW - 16, 54, false)
        mini:SetPoint('TOP', card, 'TOP', 0, -6)
        paintMiniMap(mini, preset.diagram, false)
        card.mini = mini

        local title = makeLabel(card, preset.name, 10, true)
        title:SetPoint('TOPLEFT', mini, 'BOTTOMLEFT', 0, -5)
        card.title = title

        local badge = makeLabel(card, '', 8, false)
        badge:SetPoint('TOPRIGHT', mini, 'BOTTOMRIGHT', 0, -6)
        badge:SetJustifyH('RIGHT')
        card.badge = badge

        local desc = makeLabel(card, preset.subtitle, 8, false)
        desc:SetPoint('TOPLEFT', title, 'BOTTOMLEFT', 0, -2)
        desc:SetPoint('RIGHT', card, 'RIGHT', -8, 0)
        desc:SetWordWrap(false)
        card.desc = desc

        card:SetScript('OnClick', function()
            if ns.LayoutThemes then
                local ok, msg = ns.LayoutThemes:Apply(preset.id)
                setStatus(msg, not ok)
                Hub:Refresh()
            end
        end)
        Hub.layoutCards[#Hub.layoutCards + 1] = card
    end

    if ns.OptionWidgets then
        local editBtn = ns.OptionWidgets:Button(panel, 'Open Layout Editor (/sqedit)', 190, function()
            Hub.frame:Hide()
            if ns.LayoutEditor then ns.LayoutEditor:Open() end
        end, 24, 'compact')
        editBtn:SetPoint('BOTTOMLEFT', panel, 'BOTTOMLEFT', 4, 4)

        local restoreBtn = ns.OptionWidgets:Button(panel, 'Restore My Default Layout', 180, function()
            if ns.LayoutThemes then
                local ok, msg = ns.LayoutThemes:Apply('squanchon_default')
                setStatus(msg, not ok)
                Hub:Refresh()
            end
        end, 24, 'compact')
        restoreBtn:SetPoint('BOTTOMRIGHT', panel, 'BOTTOMRIGHT', -4, 4)
    end

    return panel
end

-- Group Frames & Cast Bars tab (Tab: 'group') ---------------------------------
local function buildGroupTab(parent)
    local panel = CreateFrame('Frame', nil, parent)
    panel:SetAllPoints(parent)

    local heading = makeLabel(panel, 'Group Frames & Cast Bars', 14, true)
    heading:SetPoint('TOPLEFT', panel, 'TOPLEFT', 4, -2)
    local sub = makeLabel(panel, 'Preview and tune Party/Raid frames and Squanch-On cast bars live.', 9, false)
    sub:SetPoint('TOPLEFT', heading, 'BOTTOMLEFT', 0, -3)

    local Wg = ns.OptionWidgets
    if not Wg then return panel end

    local gHead = makeLabel(panel, 'Group Unit Frames (Party & Raid)', 11, true)
    gHead:SetPoint('TOPLEFT', panel, 'TOPLEFT', 4, -46)

    local bParty = Wg:Button(panel, 'Test Party (5)', 124, function()
        if ns.GroupFrames then local ok, msg = ns.GroupFrames:Toggle('party'); setStatus(msg, not ok) end
    end, 24, 'compact')
    bParty:SetPoint('TOPLEFT', gHead, 'BOTTOMLEFT', 0, -10)

    local bRaid = Wg:Button(panel, 'Test Raid (20)', 124, function()
        if ns.GroupFrames then local ok, msg = ns.GroupFrames:Toggle('raid'); setStatus(msg, not ok) end
    end, 24, 'compact')
    bRaid:SetPoint('LEFT', bParty, 'RIGHT', 10, 0)

    local bStop = Wg:Button(panel, 'Hide Preview', 112, function()
        if ns.GroupFrames then ns.GroupFrames:StopTest(); setStatus('Group preview hidden.') end
    end, 24, 'compact')
    bStop:SetPoint('LEFT', bRaid, 'RIGHT', 10, 0)

    local bCards = Wg:Button(panel, 'Party: Classic Cards', 180, function()
        if ns.GroupFrames then local ok, msg = ns.GroupFrames:SetPartyStyle('cards'); setStatus(msg, not ok) end
    end, 24, 'compact')
    bCards:SetPoint('TOPLEFT', bParty, 'BOTTOMLEFT', 0, -12)

    local bCompact = Wg:Button(panel, 'Party: Compact Bars', 180, function()
        if ns.GroupFrames then local ok, msg = ns.GroupFrames:SetPartyStyle('compact'); setStatus(msg, not ok) end
    end, 24, 'compact')
    bCompact:SetPoint('LEFT', bCards, 'RIGHT', 12, 0)

    local bPartyOpt = Wg:Button(panel, 'Party Frame Settings...', 180, function()
        openTreeCategory('unitframes.party')
    end, 22, 'compact')
    bPartyOpt:SetPoint('TOPLEFT', bCards, 'BOTTOMLEFT', 0, -12)

    local bRaidOpt = Wg:Button(panel, 'Raid Frame Settings...', 180, function()
        openTreeCategory('unitframes.raid1')
    end, 22, 'compact')
    bRaidOpt:SetPoint('LEFT', bPartyOpt, 'RIGHT', 12, 0)

    -- Cast bars section
    local cHead = makeLabel(panel, 'Squanch-On Cast Bars (Player, Target, Focus)', 11, true)
    cHead:SetPoint('TOPLEFT', bPartyOpt, 'BOTTOMLEFT', 0, -28)

    local bCastTest = Wg:Button(panel, 'Test Cast Bars', 180, function()
        if ns.CastBars then ns.CastBars:Test(); setStatus('Playing sample Player, Target & Focus casts.') end
    end, 24, 'compact')
    bCastTest:SetPoint('TOPLEFT', cHead, 'BOTTOMLEFT', 0, -10)

    local bCastReset = Wg:Button(panel, 'Reset Cast Positions', 180, function()
        if ns.CastBars then
            local ok, err = ns.CastBars:ResetPositions()
            setStatus(ok and 'Cast bar positions reset.' or err, not ok)
        end
    end, 24, 'compact')
    bCastReset:SetPoint('LEFT', bCastTest, 'RIGHT', 12, 0)

    local bCastOpt = Wg:Button(panel, 'All Cast Bar Options...', 180, function()
        openTreeCategory('castbars')
    end, 22, 'compact')
    bCastOpt:SetPoint('TOPLEFT', bCastTest, 'BOTTOMLEFT', 0, -12)

    local bLootTest = Wg:Button(panel, 'Test Loot Stream', 180, function()
        if ns.LootStream then ns.LootStream:Test(); setStatus('Previewing popup loot stream.') end
    end, 22, 'compact')
    bLootTest:SetPoint('LEFT', bCastOpt, 'RIGHT', 12, 0)

    return panel
end

-- Build window ----------------------------------------------------------------
local function build()
    if Hub.frame then return Hub.frame end
    local frame = CreateFrame('Frame', 'SquanchOnVisualMenu', UIParent)
    frame:SetSize(W, H)
    frame:SetPoint('CENTER', UIParent, 'CENTER', 0, 20)
    frame:SetFrameStrata('DIALOG')
    frame:SetFrameLevel(40)
    frame:SetMovable(true)
    frame:EnableMouse(true)
    frame:RegisterForDrag('LeftButton')
    frame:SetClampedToScreen(true)
    frame:SetScript('OnDragStart', frame.StartMoving)
    frame:SetScript('OnDragStop', frame.StopMovingOrSizing)
    if _G.UISpecialFrames then
        table.insert(UISpecialFrames, 'SquanchOnVisualMenu')
    end

    local s = skin()
    local border = s and s:Panel(frame, 'dialog', 0) or nil
    local bg = frame:CreateTexture(nil, 'BACKGROUND', nil, -8)
    if s and border then s:StylePanelBackground(bg, border)
    else bg:SetAllPoints(frame); bg:SetColorTexture(0.06, 0.06, 0.06, 0.94) end

    -- Header
    local title = makeLabel(frame, 'Squanch-On UI', 15, true)
    title:SetPoint('TOPLEFT', frame, 'TOPLEFT', PAD + 4, -12)
    Hub.title = title

    local activeInfo = makeLabel(frame, '', 10, false)
    activeInfo:SetPoint('LEFT', title, 'RIGHT', 12, -1)
    Hub.activeInfo = activeInfo

    if ns.OptionWidgets then
        local close = ns.OptionWidgets:SmallButton(frame, '×', 20, function() frame:Hide() end)
        close:SetPoint('TOPRIGHT', frame, 'TOPRIGHT', -10, -9)

        local treeBtn = ns.OptionWidgets:Button(frame, 'All Settings', 96, function() openTreeCategory() end, 22, 'compact')
        treeBtn:SetPoint('RIGHT', close, 'LEFT', -8, 0)

        local testBtn = ns.OptionWidgets:Button(frame, 'Test Suite', 84, function()
            frame:Hide()
            if ns.TestMenu then ns.TestMenu:Open() end
        end, 22, 'compact')
        testBtn:SetPoint('RIGHT', treeBtn, 'LEFT', -8, 0)
    end

    if s and s.Divider then
        local div = s:Divider(frame, W - PAD * 2)
        div:SetPoint('TOPLEFT', frame, 'TOPLEFT', PAD, -HEADER_H)
    end

    -- Left column: Interactive Mini-Screen + 4 Navigation Plates
    local mini = createMiniMap(frame, LEFT_W, 180, true)
    mini:SetPoint('TOPLEFT', frame, 'TOPLEFT', PAD, -(HEADER_H + 12))
    Hub.miniMap = mini

    local hint = makeLabel(frame, 'Click a piece of your HUD to change it', 9, false)
    hint:SetPoint('TOP', mini, 'BOTTOM', 0, -6)
    hint:SetJustifyH('CENTER')
    Hub.mapHint = hint

    local navSpecs = {
        { id = 'look',   title = 'Look & Theme',      sub = 'Wood, iron & forged gold skins' },
        { id = 'layout', title = 'Layout Themes',     sub = 'HUD presets & Edit Mode' },
        { id = 'group',  title = 'Group & Cast Bars', sub = 'Party, Raid & Cast Bar preview' },
        { id = 'tree',   title = 'All Settings',      sub = 'Full Squanch-On options tree' },
    }
    local navY = -(HEADER_H + 220)
    for _, item in ipairs(navSpecs) do
        local btn = CreateFrame('Button', nil, frame)
        btn:SetSize(LEFT_W, 44)
        btn:SetPoint('TOPLEFT', frame, 'TOPLEFT', PAD, navY)
        btn:RegisterForClicks('LeftButtonUp')
        if s then s:RaisedButton(btn, 'compact') end

        local activeBar = btn:CreateTexture(nil, 'ARTWORK')
        activeBar:SetPoint('TOPLEFT', btn, 'TOPLEFT', 5, -5)
        activeBar:SetPoint('BOTTOMLEFT', btn, 'BOTTOMLEFT', 5, 5)
        activeBar:SetWidth(3)
        activeBar:SetColorTexture(0.92, 0.74, 0.38, 1)
        activeBar:Hide()
        btn.activeBar = activeBar

        local lbl = makeLabel(btn, item.title, 11, true)
        lbl:SetPoint('TOPLEFT', btn, 'TOPLEFT', 16, -7)
        local sub = makeLabel(btn, item.sub, 8, false)
        sub:SetPoint('TOPLEFT', lbl, 'BOTTOMLEFT', 0, -2)

        btn.tabId = item.id
        btn:SetScript('OnClick', function()
            if item.id == 'tree' then openTreeCategory() else Hub:SelectTab(item.id) end
        end)
        Hub.navButtons[item.id] = btn
        navY = navY - 52
    end

    -- Right column host
    local content = CreateFrame('Frame', nil, frame)
    content:SetPoint('TOPLEFT', frame, 'TOPLEFT', RIGHT_X, -(HEADER_H + 10))
    content:SetPoint('BOTTOMRIGHT', frame, 'BOTTOMRIGHT', -PAD, 30)
    Hub.content = content

    Hub.tabs = {
        look = buildLookTab(content),
        layout = buildLayoutTab(content),
        group = buildGroupTab(content),
    }

    -- Footer status line
    local status = makeLabel(frame, 'Everything is saved automatically.', 9, false)
    status:SetPoint('BOTTOMRIGHT', frame, 'BOTTOMRIGHT', -PAD - 4, 10)
    status:SetJustifyH('RIGHT')
    Hub.statusText = status

    Hub.frame = frame
    if s and s.OnTheme then
        s:OnTheme(function() Hub:Refresh() end)
    end
    Hub:SelectTab('look')
    frame:Hide()
    return frame
end

function Hub:SelectTab(id)
    self.tab = self.tabs and self.tabs[id] and id or 'look'
    for k, panel in pairs(self.tabs or {}) do
        panel:SetShown(k == self.tab)
    end
    for k, btn in pairs(self.navButtons or {}) do
        if btn.activeBar then btn.activeBar:SetShown(k == self.tab) end
    end
    self:Refresh()
end

function Hub:Refresh()
    if not self.frame then return end
    local curTheme = ns.Themes and ns.Themes:Current()
    local curLayout = ns.LayoutThemes and ns.LayoutThemes:Current()
    if self.activeInfo then
        self.activeInfo:SetText(string.format('%s  •  %s',
            curTheme and curTheme.name or 'Squanch-On Classic',
            curLayout and curLayout.name or 'Squanch-On Classic'))
    end
    if self.miniMap and curLayout then
        paintMiniMap(self.miniMap, curLayout.diagram, true)
    end
    local s = skin()
    local rc = (s and s.rimColor) or { 0.90, 0.72, 0.36 }
    for _, btn in pairs(self.navButtons or {}) do
        if btn.activeBar then btn.activeBar:SetColorTexture(rc[1], rc[2], rc[3], 1) end
    end
    local themeId = ns.Themes and ns.Themes:CurrentId() or 'classic'
    for _, card in ipairs(self.skinCards) do
        local on = card.presetId == themeId
        card.activeGlow:SetShown(on)
        local p = ns.Themes and ns.Themes:Get(card.presetId)
        card.badge:SetText(on and 'In use' or (p and p.tag or ''))
        if on then card.badge:SetTextColor(rc[1], rc[2], rc[3], 1)
        else card.badge:SetTextColor(0.72, 0.70, 0.64, 0.9) end
    end
    local layoutId = ns.LayoutThemes and ns.LayoutThemes:CurrentId() or 'squanchon_default'
    for _, card in ipairs(self.layoutCards) do
        local on = card.presetId == layoutId
        card.activeGlow:SetColorTexture(rc[1], rc[2], rc[3], 0.16)
        card.activeGlow:SetShown(on)
        card.badge:SetText(on and 'In use' or '')
        if on then card.badge:SetTextColor(rc[1], rc[2], rc[3], 1) end
    end
end

function Hub:Open(tab)
    local f = build()
    if tab then self:SelectTab(tab) else self:Refresh() end
    f:Show()
end

function Hub:Toggle(tab)
    if self.frame and self.frame:IsShown() then self.frame:Hide() else self:Open(tab) end
end

SLASH_SQUANCHERMENU1 = '/sqmenu'
SLASH_SQUANCHERMENU2 = '/sqhub'
SlashCmdList.SQUANCHERMENU = function(msg)
    local arg = tostring(msg or ''):lower():match('^%s*(.-)%s*$')
    if arg == 'layout' or arg == 'layouts' then Hub:Open('layout')
    elseif arg == 'group' or arg == 'cast' or arg == 'party' or arg == 'raid' then Hub:Open('group')
    elseif arg == 'look' or arg == 'theme' or arg == 'skin' then Hub:Open('look')
    else Hub:Toggle() end
end
