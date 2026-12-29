-- SPDX-License-Identifier: MIT
-- Squanch-On Unified Test Suite (/sqtest, ns.TestMenu):
-- Consolidates all module UI demos & layout previews into a single luxury
-- espresso/charcoal + forged-gold popup menu and slash dispatcher.
local _, ns = ...

local TM = { cards = {} }
ns.TestMenu = TM

local WHITE = [[Interface\Buttons\WHITE8X8]]
local W, H = 556, 488
local PAD = 14
local HEADER_H = 38
local COL_GAP = 10
local CARD_W = (W - PAD * 2 - COL_GAP) / 2
local CARD_H = 42
local ROW_GAP = 6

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
        fs:SetFont(s:HeadingFont(size or 12), size or 12, 'OUTLINE')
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

local function setStatus(msg, isError)
    if not TM.statusText then return end
    TM.statusText:SetText(msg or '')
    if isError then
        TM.statusText:SetTextColor(1, 0.45, 0.35, 1)
    else
        local c = (skin() and skin().headerTextColor) or { 0.90, 0.72, 0.40 }
        TM.statusText:SetTextColor(c[1], c[2], c[3], 0.95)
    end
end

local function isShownGlobal(name)
    local f = _G[name]
    return f and f.IsShown and f:IsShown() == true or false
end

local function stopCastBars()
    if ns.CastBars and ns.CastBars.ClearPreview then
        ns.CastBars:ClearPreview()
        return true
    end
    return false
end

local function castPreviewActive()
    local cb = ns.CastBars
    if not (cb and cb.bars) then return false end
    for _, entry in pairs(cb.bars) do
        if entry and entry.preview then return true end
    end
    return false
end

local SECTIONS = {
    {
        title = 'Companion & Dialogue',
        items = {
            {
                key = 'companion',
                title = 'Talking Head',
                sub = 'Squancher talking head + choices',
                active = function() return isShownGlobal('SquancherCompanionDrawer') end,
                run = function()
                    if isShownGlobal('SquancherCompanionDrawer') then
                        if ns.CloseCompanionPanel then ns:CloseCompanionPanel() end
                        return true, 'Talking head closed.'
                    elseif ns.ShowCompanionDemo then
                        ns:ShowCompanionDemo()
                        return true, 'Previewing Squancher talking head.'
                    end
                    return false, 'CompanionDrawer unavailable.'
                end,
                stop = function() if ns.CloseCompanionPanel then ns:CloseCompanionPanel() end end,
            },
            {
                key = 'voice',
                title = 'Voice Subtitle Bar',
                sub = 'NPC/player voice subtitle bar',
                active = function() return isShownGlobal('SquancherVoiceBar') end,
                run = function()
                    if isShownGlobal('SquancherVoiceBar') then
                        if ns.ClearVoiceSubtitle then ns:ClearVoiceSubtitle() end
                        return true, 'Voice subtitle bar cleared.'
                    elseif ns.ShowVoiceDemo then
                        ns:ShowVoiceDemo()
                        return true, 'Previewing voice subtitle bar.'
                    end
                    return false, 'Voice subtitle helper unavailable.'
                end,
                stop = function() if ns.ClearVoiceSubtitle then ns:ClearVoiceSubtitle() end end,
            },
            {
                key = 'dialogue',
                title = 'Dialogue UI',
                sub = 'Target-docked quest & gossip card',
                active = function() return isShownGlobal('SquanchOnDialogueFrame') end,
                run = function()
                    local dui = ns.DialogueUI
                    if not dui then return false, 'DialogueUI unavailable.' end
                    if isShownGlobal('SquanchOnDialogueFrame') then
                        if dui.HidePanel then dui:HidePanel(true) end
                        return true, 'Dialogue UI preview hidden.'
                    elseif dui.OpenPreview then
                        dui:OpenPreview()
                        return true, 'Previewing target-docked Dialogue UI.'
                    end
                    return false, 'DialogueUI preview unavailable.'
                end,
                stop = function() if ns.DialogueUI and ns.DialogueUI.HidePanel then ns.DialogueUI:HidePanel(true) end end,
            },
            {
                key = 'narrator',
                title = 'Spoken Narrator',
                sub = 'Floating luxury narration card',
                active = function() return isShownGlobal('SquanchOnSpokenNarratorFrame') end,
                run = function()
                    local sn = ns.SpokenNarrator
                    if not sn then return false, 'SpokenNarrator unavailable.' end
                    if isShownGlobal('SquanchOnSpokenNarratorFrame') then
                        if sn.ClosePreview then sn:ClosePreview() end
                        return true, 'Spoken Narrator preview closed.'
                    elseif sn.OpenPreview then
                        sn:OpenPreview()
                        return true, 'Previewing Spoken Narrator card.'
                    end
                    return false, 'SpokenNarrator preview unavailable.'
                end,
                stop = function() if ns.SpokenNarrator and ns.SpokenNarrator.ClosePreview then ns.SpokenNarrator:ClosePreview() end end,
            },
            {
                key = 'trace',
                title = 'Thinking Graph',
                sub = 'Minimap action trace & graph demo',
                run = function()
                    local mg = ns.MinimapThinkingGraph
                    if not mg then return false, 'MinimapThinkingGraph unavailable.' end
                    if mg.ToggleDemo then
                        local on = mg:ToggleDemo()
                        return true, on and 'Running 6-second Minimap Thinking Graph demo.' or 'Thinking Graph demo stopped.'
                    elseif mg.StartDemo then
                        mg:StartDemo()
                        return true, 'Running 6-second Minimap Thinking Graph demo.'
                    end
                    return false, 'Thinking Graph demo unavailable.'
                end,
                stop = function() if ns.MinimapThinkingGraph and ns.MinimapThinkingGraph.HideAll then ns.MinimapThinkingGraph:HideAll() end end,
            },
            {
                key = 'loottable',
                title = 'Companion Loot Table',
                sub = 'Ragefire Chasm companion drop table',
                active = function() return ns.CompanionLootDrawer and ns.CompanionLootDrawer.IsShown and ns.CompanionLootDrawer:IsShown() == true or false end,
                run = function()
                    local cl = ns.CompanionLootDrawer
                    if not cl then return false, 'CompanionLootDrawer unavailable.' end
                    if cl.IsShown and cl:IsShown() then
                        if cl.Hide then cl:Hide(false) end
                        return true, 'Companion loot table closed.'
                    elseif cl.ShowDemo then
                        cl:ShowDemo()
                        return true, 'Previewing Ragefire Chasm companion loot table.'
                    end
                    return false, 'Companion loot demo unavailable.'
                end,
                stop = function() if ns.CompanionLootDrawer and ns.CompanionLootDrawer.Hide then ns.CompanionLootDrawer:Hide(false) end end,
            },
        },
    },
    {
        title = 'HUD & Combat',
        items = {
            {
                key = 'cast',
                title = 'Cast Bars',
                sub = 'Player, target & focus cast bars',
                active = castPreviewActive,
                run = function()
                    if not ns.CastBars or not ns.CastBars.Test then return false, 'CastBars unavailable.' end
                    ns.CastBars:Test()
                    return true, 'Previewing Player, Target & Focus cast bars.'
                end,
                stop = stopCastBars,
            },
            {
                key = 'party',
                title = 'Party Frames',
                sub = '5-player party unit frames',
                active = function() return ns.GroupFrames and ns.GroupFrames.mode == 'party' or false end,
                run = function()
                    local gf = ns.GroupFrames
                    if not gf or not gf.Toggle then return false, 'GroupFrames unavailable.' end
                    if InCombatLockdown and InCombatLockdown() then return false, 'Party preview is available out of combat.' end
                    local ok, msg = gf:Toggle('party')
                    return ok, tostring(msg or 'Toggled Party frames.')
                end,
                stop = function()
                    if ns.GroupFrames and ns.GroupFrames.StopTest and not (InCombatLockdown and InCombatLockdown()) then
                        ns.GroupFrames:StopTest()
                    end
                end,
            },
            {
                key = 'raid',
                title = 'Raid Frames',
                sub = '20-player raid frame grid',
                active = function() return ns.GroupFrames and ns.GroupFrames.mode == 'raid' or false end,
                run = function()
                    local gf = ns.GroupFrames
                    if not gf or not gf.Toggle then return false, 'GroupFrames unavailable.' end
                    if InCombatLockdown and InCombatLockdown() then return false, 'Raid preview is available out of combat.' end
                    local ok, msg = gf:Toggle('raid')
                    return ok, tostring(msg or 'Toggled Raid frames.')
                end,
                stop = function()
                    if ns.GroupFrames and ns.GroupFrames.StopTest and not (InCombatLockdown and InCombatLockdown()) then
                        ns.GroupFrames:StopTest()
                    end
                end,
            },
            {
                key = 'auras',
                title = 'Unit Frame Auras',
                sub = '6 mock buffs & debuffs per frame',
                active = function() return ns.UnitFrames and ns.UnitFrames.auraTest ~= nil or false end,
                run = function(arg)
                    local uf = ns.UnitFrames
                    if not (uf and uf.AuraTest) then return false, 'UnitFrames AuraTest unavailable.' end
                    local count = tonumber(arg)
                    local shown = uf:AuraTest(count)
                    return true, shown and ('Previewing ' .. shown .. ' buffs & debuffs per row.') or 'Aura preview off.'
                end,
                stop = function() if ns.UnitFrames and ns.UnitFrames.AuraTest then ns.UnitFrames:AuraTest(0) end end,
            },
            {
                key = 'plates',
                title = 'Nameplates',
                sub = 'Standard preview nameplate row',
                active = function()
                    local r = ns.NameplatePreview and ns.NameplatePreview.rows and ns.NameplatePreview.rows.classic
                    return r and r:IsShown() == true or false
                end,
                run = function(arg)
                    local np = ns.NameplatePreview
                    if not (np and np.Show) then return false, 'NameplatePreview unavailable.' end
                    local wanted = arg == 'on' and true or (arg == 'off' and false or nil)
                    local shown = np:Show(false, wanted)
                    return true, 'Preview nameplates: ' .. (shown and 'shown.' or 'hidden.')
                end,
                stop = function() if ns.NameplatePreview and ns.NameplatePreview.Show then ns.NameplatePreview:Show(false, false) end end,
            },
            {
                key = 'platesenh',
                title = 'Nameplates (Enhanced)',
                sub = 'Threat, cast & aura nameplate row',
                active = function()
                    local r = ns.NameplatePreview and ns.NameplatePreview.rows and ns.NameplatePreview.rows.enhanced
                    return r and r:IsShown() == true or false
                end,
                run = function(arg)
                    local np = ns.NameplatePreview
                    if not (np and np.Show) then return false, 'NameplatePreview unavailable.' end
                    local wanted = arg == 'on' and true or (arg == 'off' and false or nil)
                    local shown = np:Show(true, wanted)
                    return true, 'Enhanced preview nameplates: ' .. (shown and 'shown.' or 'hidden.')
                end,
                stop = function() if ns.NameplatePreview and ns.NameplatePreview.Show then ns.NameplatePreview:Show(true, false) end end,
            },
        },
    },
    {
        title = 'Loot & Bags',
        items = {
            {
                key = 'loot',
                title = 'Loot Stream',
                sub = 'Popup loot toast notifications',
                run = function()
                    if not (ns.LootStream and ns.LootStream.Test) then return false, 'LootStream unavailable.' end
                    ns.LootStream:Test()
                    return true, 'Previewing popup loot stream.'
                end,
                stop = function() if ns.LootStream and ns.LootStream.Clear then ns.LootStream:Clear() end end,
            },
            {
                key = 'seams',
                title = 'Bag Seams',
                sub = 'Overflowing bag seams animation',
                active = function() return ns.BagSeams and ns.BagSeams.demo ~= nil or false end,
                run = function()
                    local bs = ns.BagSeams
                    if not bs then return false, 'BagSeams unavailable.' end
                    if bs.demo then
                        if bs.StopDemo then bs:StopDemo() end
                        return true, 'Bag Seams demo stopped.'
                    elseif bs.PlayDemo then
                        local ok, err = bs:PlayDemo()
                        if not ok then return false, tostring(err or 'Open your bags or adjust seaming settings.') end
                        return true, 'Playing Bag Seams overflow demo.'
                    end
                    return false, 'BagSeams demo unavailable.'
                end,
                stop = function() if ns.BagSeams and ns.BagSeams.StopDemo then ns.BagSeams:StopDemo() end end,
            },
        },
    },
}

local BY_KEY = {}
for _, sec in ipairs(SECTIONS) do
    for _, spec in ipairs(sec.items) do
        BY_KEY[spec.key] = spec
    end
end

local ALIASES = {
    talkinghead = 'companion',
    head = 'companion',
    comp = 'companion',
    sub = 'voice',
    subtitles = 'voice',
    subtitle = 'voice',
    quest = 'dialogue',
    dialog = 'dialogue',
    spoken = 'narrator',
    narration = 'narrator',
    graph = 'trace',
    minigraph = 'trace',
    drops = 'loottable',
    drop = 'loottable',
    castbar = 'cast',
    castbars = 'cast',
    group = 'party',
    groups = 'party',
    aura = 'auras',
    plate = 'plates',
    plates_enh = 'platesenh',
    enhplates = 'platesenh',
    lootstream = 'loot',
    bag = 'seams',
    bags = 'seams',
}

local function resolveKey(rawKey)
    local k = tostring(rawKey or ''):lower():match('^%s*(.-)%s*$')
    if BY_KEY[k] then return k end
    return ALIASES[k]
end

local function paintCardFace(fill, isHover)
    local s = skin()
    local mat = s and s.material
    if mat == 'charcoal' then
        fill:SetColorTexture(isHover and 0.095 or 0.062, isHover and 0.098 or 0.065, isHover and 0.106 or 0.070, 0.94)
    else
        fill:SetColorTexture(isHover and 0.105 or 0.068, isHover and 0.082 or 0.052, isHover and 0.064 or 0.042, 0.94)
    end
end

local function paintCardState(card)
    local s = skin()
    local rc = (s and s.rimColor) or { 0.90, 0.72, 0.36 }
    local active = card.spec.active and card.spec.active() == true or false
    paintCardFace(card.fill, card.hovered)
    if active then
        card.led:SetColorTexture(rc[1], rc[2], rc[3], 1)
        card.activeGlow:SetColorTexture(rc[1], rc[2], rc[3], 0.14)
        card.activeGlow:Show()
        if card.stopBtn then card.stopBtn:Show() end
    else
        card.led:SetColorTexture(0.36, 0.34, 0.30, 0.75)
        card.activeGlow:Hide()
        if card.stopBtn then card.stopBtn:Hide() end
    end
end

function TM:Refresh()
    if not self.frame then return end
    for _, card in ipairs(self.cards) do
        paintCardState(card)
    end
end

function TM:Run(rawKey, arg)
    local key = resolveKey(rawKey)
    local spec = key and BY_KEY[key]
    if not spec then
        return false, 'Unknown test "' .. tostring(rawKey or '') .. '".'
    end
    local ok, msg = spec.run(arg)
    if msg then setStatus(msg, not ok) end
    self:Refresh()
    return ok, msg
end

function TM:Stop(rawKey)
    local key = resolveKey(rawKey)
    local spec = key and BY_KEY[key]
    if not (spec and spec.stop) then return false end
    spec.stop()
    setStatus('Stopped ' .. spec.title .. '.', false)
    self:Refresh()
    return true
end

function TM:StopAll()
    for _, sec in ipairs(SECTIONS) do
        for _, spec in ipairs(sec.items) do
            if spec.stop then pcall(spec.stop) end
        end
    end
    setStatus('All active previews & test demos stopped.', false)
    self:Refresh()
end

local function buildCard(parent, spec, x, y)
    local card = CreateFrame('Button', nil, parent)
    card:SetSize(CARD_W, CARD_H)
    card:SetPoint('TOPLEFT', parent, 'TOPLEFT', x, y)
    card:RegisterForClicks('LeftButtonUp')
    card.spec = spec
    card.hovered = false

    local fill = card:CreateTexture(nil, 'BACKGROUND', nil, -5)
    fill:SetAllPoints(card)
    card.fill = fill

    local s = skin()
    if s and s.SmallBorder then s:SmallBorder(card) end

    local activeGlow = card:CreateTexture(nil, 'BORDER')
    activeGlow:SetPoint('TOPLEFT', card, 'TOPLEFT', 2, -2)
    activeGlow:SetPoint('BOTTOMRIGHT', card, 'BOTTOMRIGHT', -2, 2)
    activeGlow:Hide()
    card.activeGlow = activeGlow

    local led = card:CreateTexture(nil, 'ARTWORK')
    led:SetSize(6, 6)
    led:SetPoint('TOPLEFT', card, 'TOPLEFT', 10, -10)
    card.led = led

    local stopBtn = nil
    if ns.OptionWidgets and ns.OptionWidgets.SmallButton then
        stopBtn = ns.OptionWidgets:SmallButton(card, '×', 18, function()
            TM:Stop(spec.key)
        end)
        stopBtn:SetPoint('RIGHT', card, 'RIGHT', -8, 0)
        stopBtn:SetFrameLevel(card:GetFrameLevel() + 3)
        stopBtn:Hide()
    end
    card.stopBtn = stopBtn

    local title = makeLabel(card, spec.title, 10, true)
    title:SetPoint('TOPLEFT', card, 'TOPLEFT', 22, -6)
    title:SetWidth(CARD_W - 50)
    if title.SetWordWrap then title:SetWordWrap(false) end

    local sub = makeLabel(card, spec.sub, 9, false)
    sub:SetPoint('TOPLEFT', card, 'TOPLEFT', 22, -22)
    sub:SetWidth(CARD_W - 50)
    sub:SetTextColor(0.74, 0.72, 0.66, 0.92)
    if sub.SetWordWrap then sub:SetWordWrap(false) end

    card:SetScript('OnEnter', function(self)
        self.hovered = true
        paintCardFace(self.fill, true)
    end)
    card:SetScript('OnLeave', function(self)
        self.hovered = false
        paintCardFace(self.fill, false)
    end)
    card:SetScript('OnClick', function()
        TM:Run(spec.key)
    end)

    TM.cards[#TM.cards + 1] = card
    paintCardState(card)
    return card
end

local function build()
    if TM.frame then return TM.frame end
    local frame = CreateFrame('Frame', 'SquanchOnTestMenu', UIParent)
    frame:SetSize(W, H)
    frame:SetPoint('CENTER', UIParent, 'CENTER', 0, 24)
    frame:SetFrameStrata('DIALOG')
    frame:SetFrameLevel(42)
    frame:SetMovable(true)
    frame:EnableMouse(true)
    frame:RegisterForDrag('LeftButton')
    frame:SetClampedToScreen(true)
    frame:SetScript('OnDragStart', frame.StartMoving)
    frame:SetScript('OnDragStop', frame.StopMovingOrSizing)
    if _G.UISpecialFrames then
        table.insert(UISpecialFrames, 'SquanchOnTestMenu')
    end

    local s = skin()
    local border = s and s:Panel(frame, 'dialog', 0) or nil
    local bg = frame:CreateTexture(nil, 'BACKGROUND', nil, -8)
    if s and border then s:StylePanelBackground(bg, border)
    else bg:SetAllPoints(frame); bg:SetColorTexture(0.06, 0.06, 0.06, 0.94) end

    local title = makeLabel(frame, 'Squanch-On Test Suite', 15, true)
    title:SetPoint('TOPLEFT', frame, 'TOPLEFT', PAD + 4, -12)

    if ns.OptionWidgets then
        local close = ns.OptionWidgets:SmallButton(frame, '×', 20, function() frame:Hide() end)
        close:SetPoint('TOPRIGHT', frame, 'TOPRIGHT', -10, -9)

        local stopAllBtn = ns.OptionWidgets:Button(frame, 'Stop All', 82, function() TM:StopAll() end, 22, 'compact')
        stopAllBtn:SetPoint('RIGHT', close, 'LEFT', -8, 0)
    end

    if s and s.Divider then
        local div = s:Divider(frame, W - PAD * 2)
        div:SetPoint('TOPLEFT', frame, 'TOPLEFT', PAD, -HEADER_H)
    end

    local y = -(HEADER_H + 10)
    for _, sec in ipairs(SECTIONS) do
        local secLbl = makeLabel(frame, sec.title, 11, true)
        secLbl:SetPoint('TOPLEFT', frame, 'TOPLEFT', PAD + 2, y)
        y = y - 18

        local rows = math.ceil(#sec.items / 2)
        for idx, spec in ipairs(sec.items) do
            local col = (idx - 1) % 2
            local row = math.floor((idx - 1) / 2)
            local cx = PAD + col * (CARD_W + COL_GAP)
            local cy = y - row * (CARD_H + ROW_GAP)
            buildCard(frame, spec, cx, cy)
        end
        y = y - (rows * CARD_H + math.max(0, rows - 1) * ROW_GAP) - 14
    end

    local status = makeLabel(frame, 'Click any card to run or toggle its live preview.', 9, false)
    status:SetPoint('BOTTOMLEFT', frame, 'BOTTOMLEFT', PAD + 2, 11)
    status:SetWidth(330)
    TM.statusText = status

    local hint = makeLabel(frame, '/sqtest <name>  •  /sqtest stop', 9, false)
    hint:SetPoint('BOTTOMRIGHT', frame, 'BOTTOMRIGHT', -PAD - 2, 11)
    hint:SetJustifyH('RIGHT')
    hint:SetTextColor(0.68, 0.66, 0.60, 0.85)

    local pollAccum = 0
    frame:SetScript('OnShow', function()
        pollAccum = 0
        TM:Refresh()
    end)
    frame:SetScript('OnUpdate', function(_, elapsed)
        pollAccum = pollAccum + (elapsed or 0)
        if pollAccum >= 0.25 then
            pollAccum = 0
            TM:Refresh()
        end
    end)

    TM.frame = frame
    if s and s.OnTheme then
        s:OnTheme(function() TM:Refresh() end)
    end
    frame:Hide()
    return frame
end

function TM:Open()
    local f = build()
    self:Refresh()
    f:Show()
end

function TM:Toggle()
    if self.frame and self.frame:IsShown() then
        self.frame:Hide()
    else
        self:Open()
    end
end

local function printTestHelp()
    local keys = {}
    for _, sec in ipairs(SECTIONS) do
        for _, spec in ipairs(sec.items) do
            keys[#keys + 1] = spec.key
        end
    end
    print('|cffd4af37Squanch-On Test Suite:|r /sqtest (menu) | /sqtest stop | /sqtest <name>')
    print('  Tests: ' .. table.concat(keys, ', '))
end

SLASH_SQUANCHONTEST1 = '/sqtest'
SLASH_SQUANCHONTEST2 = '/sqtests'
SlashCmdList.SQUANCHONTEST = function(raw)
    local msg = tostring(raw or ''):match('^%s*(.-)%s*$')
    local cmd, rest = msg:match('^(%S+)%s*(.*)$')
    cmd = (cmd or ''):lower()
    rest = (rest or ''):lower():match('^%s*(.-)%s*$')

    if cmd == '' or cmd == 'menu' or cmd == 'ui' or cmd == 'toggle' then
        TM:Toggle()
    elseif cmd == 'stop' or cmd == 'clear' or cmd == 'off' or cmd == 'reset' then
        TM:StopAll()
        print('|cffd4af37Squanch-On Test Suite:|r all active previews & demos stopped.')
    elseif cmd == 'list' or cmd == 'help' then
        printTestHelp()
    elseif cmd == 'plates' and rest == 'enh' then
        local ok, info = TM:Run('platesenh')
        print('|cffd4af37Squanch-On Test Suite:|r ' .. tostring(info))
        if not ok then TM:Open() end
    else
        local key = resolveKey(cmd)
        if key then
            local ok, info = TM:Run(key, rest ~= '' and rest or nil)
            if info then print('|cffd4af37Squanch-On Test Suite:|r ' .. tostring(info)) end
            if not ok then printTestHelp() end
        else
            printTestHelp()
        end
    end
end
