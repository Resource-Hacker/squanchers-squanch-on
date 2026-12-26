-- SPDX-License-Identifier: MIT
-- Squanch-On Group Unit Frames controller & live preview (ns.GroupFrames).
-- Provides interactive solo preview frames for 5-man Party and 20-man Raid
-- rendered with DarkSkin's active material theme (Forged Gold, Carved Walnut,
-- Black Iron, etc.), auto-shown in /sqedit so group frames can be positioned
-- and styled cleanly out of group. Also supplies quick group presets and /sqgroup.
local _, ns = ...
local Group = { mode = nil, frames = {}, editorHooked = false, themeHooked = false }
ns.GroupFrames = Group

local WHITE = [[Interface\Buttons\WHITE8X8]]
local LEADER_TEX = [[Interface\GroupFrame\UI-Group-LeaderIcon]]
local READY_TEX = [[Interface\RaidFrame\ReadyCheck-Ready]]

local PARTY_SAMPLES = {
    { name = 'Brogash',   class = 'WARRIOR', role = 'TANK',    hp = 0.88, mp = 0.62, power = { 0.78, 0.22, 0.22 }, leader = true,  ready = true },
    { name = 'Mirelle',   class = 'PRIEST',  role = 'HEALER',  hp = 0.96, mp = 0.81, power = { 0.20, 0.48, 0.92 }, leader = false, ready = true },
    { name = 'Squancher', class = 'HUNTER',  role = 'DAMAGER', hp = 1.00, mp = 0.74, power = { 0.20, 0.48, 0.92 }, leader = false, ready = true },
    { name = 'Vexira',    class = 'MAGE',    role = 'DAMAGER', hp = 0.64, mp = 0.48, power = { 0.20, 0.48, 0.92 }, leader = false, ready = false },
    { name = 'Kaelen',    class = 'ROGUE',   role = 'DAMAGER', hp = 0.79, mp = 0.90, power = { 0.92, 0.82, 0.22 }, leader = false, ready = false, far = true },
}

local RAID_SAMPLES = {
    { name = 'Brogash',   class = 'WARRIOR', hp = 0.92, role = 'TANK',   leader = true },
    { name = 'Thane',     class = 'PALADIN', hp = 0.86, role = 'TANK' },
    { name = 'Mirelle',   class = 'PRIEST',  hp = 1.00, role = 'HEALER' },
    { name = 'Sylvara',   class = 'DRUID',   hp = 0.78, role = 'HEALER' },
    { name = 'Torgrim',   class = 'SHAMAN',  hp = 0.95, role = 'HEALER' },
    { name = 'Squancher', class = 'HUNTER',  hp = 1.00 },
    { name = 'Vexira',    class = 'MAGE',    hp = 0.71 },
    { name = 'Kaelen',    class = 'ROGUE',   hp = 0.83 },
    { name = 'Malakor',   class = 'WARLOCK', hp = 0.62 },
    { name = 'Ragna',     class = 'WARRIOR', hp = 0.54 },
    { name = 'Lyra',      class = 'MAGE',    hp = 0.98 },
    { name = 'Draven',    class = 'ROGUE',   hp = 0.00, status = 'DEAD' },
    { name = 'Orin',      class = 'HUNTER',  hp = 0.88 },
    { name = 'Nyla',      class = 'PRIEST',  hp = 0.91, role = 'HEALER' },
    { name = 'Korr',      class = 'SHAMAN',  hp = 0.74 },
    { name = 'Zara',      class = 'WARLOCK', hp = 0.80 },
    { name = 'Fenris',    class = 'DRUID',   hp = 0.67 },
    { name = 'Talia',     class = 'PALADIN', hp = 0.93 },
    { name = 'Bram',      class = 'WARRIOR', hp = 0.45 },
    { name = 'Soren',     class = 'HUNTER',  hp = 1.00, status = 'OFFLINE', far = true },
}

local CLASS_FALLBACK = {
    WARRIOR = { 0.78, 0.61, 0.43 }, PALADIN = { 0.96, 0.55, 0.73 }, HUNTER = { 0.67, 0.83, 0.45 },
    ROGUE   = { 1.00, 0.96, 0.41 }, PRIEST  = { 0.95, 0.95, 0.95 }, SHAMAN = { 0.00, 0.44, 0.87 },
    MAGE    = { 0.25, 0.78, 0.92 }, WARLOCK = { 0.53, 0.53, 0.93 }, DRUID  = { 1.00, 0.49, 0.04 },
}

local function classRGB(token)
    local c = (RAID_CLASS_COLORS and RAID_CLASS_COLORS[token]) or CLASS_FALLBACK[token]
    if c then return c.r or c[1], c.g or c[2], c.b or c[3] end
    return 0.6, 0.7, 0.6
end

local function fontPath()
    if ns.UnitFrames and ns.UnitFrames.db and ns.UnitFrames.Font then
        return ns.UnitFrames:Font(ns.UnitFrames.db.font)
    end
    return _G.STANDARD_TEXT_FONT or [[Fonts\FRIZQT__.TTF]]
end

local function barTexture()
    if ns.DarkSkin and ns.DarkSkin.material == 'espresso' and ns.DarkSkin.ESPRESSO_BAR_FILE then
        return ns.DarkSkin.ESPRESSO_BAR_FILE
    end
    if ns.Media and ns.Media.Resolve then
        local name = ns.UnitFrames and ns.UnitFrames.db and ns.UnitFrames.db.statusbar or 'Squanch Smooth'
        return ns.Media:Resolve('statusbar', name)
    end
    return [[Interface\TargetingFrame\UI-StatusBar]]
end

local function roleTex(role)
    if not role or not ns.UnitFrames or not ns.UnitFrames.Resolve then return nil end
    local art = role == 'DAMAGER' and 'dps' or role:lower()
    return ns.UnitFrames:Resolve('texture', 'Interface\\AddOns\\ElvUI_BenikUI\\media\\textures\\roleIcons\\' .. art .. '.tga')
end

local function createPreviewCell(parent, index, compact)
    local cell = CreateFrame('Frame', nil, parent)
    cell:EnableMouse(false)

    local skin = ns.DarkSkin
    local style = compact and 'inner' or 'compact'
    if skin then
        cell.panel = skin:Panel(cell, style, 0)
    end
    local bg = cell:CreateTexture(nil, 'BACKGROUND', nil, -6)
    bg:SetAllPoints(cell)
    if skin then skin:PaintFill(bg) else bg:SetColorTexture(0.06, 0.06, 0.06, 0.82) end
    cell.bg = bg

    local hp = CreateFrame('StatusBar', nil, cell)
    hp:SetStatusBarTexture(barTexture())
    hp:SetMinMaxValues(0, 1)
    hp:SetValue(1)
    hp:SetFrameLevel(cell:GetFrameLevel() + 1)
    cell.hp = hp

    local hpBg = hp:CreateTexture(nil, 'BACKGROUND')
    hpBg:SetAllPoints(hp)
    hpBg:SetColorTexture(0.03, 0.03, 0.03, 0.85)
    cell.hpBg = hpBg

    local pw = CreateFrame('StatusBar', nil, cell)
    pw:SetStatusBarTexture(barTexture())
    pw:SetMinMaxValues(0, 1)
    pw:SetValue(1)
    pw:SetFrameLevel(cell:GetFrameLevel() + 1)
    cell.pw = pw

    local overlay = CreateFrame('Frame', nil, cell)
    overlay:SetAllPoints(cell)
    overlay:SetFrameLevel(cell:GetFrameLevel() + 3)
    cell.overlay = overlay

    local name = overlay:CreateFontString(nil, 'OVERLAY')
    name:SetFont(fontPath(), compact and 9 or 11, 'OUTLINE')
    name:SetJustifyH('LEFT')
    name:SetWordWrap(false)
    cell.name = name

    local pct = overlay:CreateFontString(nil, 'OVERLAY')
    pct:SetFont(fontPath(), compact and 8 or 10, 'OUTLINE')
    pct:SetJustifyH('RIGHT')
    pct:SetWordWrap(false)
    cell.pct = pct

    local role = overlay:CreateTexture(nil, 'OVERLAY')
    role:SetSize(12, 12)
    role:SetPoint('TOPLEFT', cell, 'TOPLEFT', 3, -3)
    cell.role = role

    local leader = overlay:CreateTexture(nil, 'OVERLAY')
    leader:SetTexture(LEADER_TEX)
    leader:SetSize(12, 12)
    leader:SetPoint('TOPRIGHT', cell, 'TOPRIGHT', -2, 5)
    cell.leader = leader

    local ready = overlay:CreateTexture(nil, 'OVERLAY')
    ready:SetTexture(READY_TEX)
    ready:SetSize(16, 16)
    ready:SetPoint('CENTER', hp, 'CENTER', 0, 0)
    cell.ready = ready

    if skin and skin.SmallBorder then
        cell.hpBorder = skin:SmallBorder(hp)
    end
    return cell
end

local function ensureContainer(kind)
    local host = Group.frames[kind]
    if host then return host end
    host = CreateFrame('Frame', 'SquanchOnGroupPreview_' .. kind, UIParent)
    host:SetFrameStrata('LOW')
    host:SetFrameLevel(20)
    host:EnableMouse(false)
    host.cells = {}
    host:Hide()
    Group.frames[kind] = host
    return host
end

local function layoutPartyPreview()
    local uf = ns.UnitFrames
    local c = uf and uf.db and uf.db.units and uf.db.units.party
    local w = c and c.width or 200
    local h = c and c.height or 50
    local vGap = c and c.verticalSpacing or 6
    local pH = (c and c.power and c.power.enable ~= false) and math.max(5, math.min(13, c.power.height or 10)) or 0
    local host = ensureContainer('party')
    host:SetSize(w, h * 5 + vGap * 4)
    host:ClearAllPoints()
    local mover = uf and uf.movers and uf.movers.party
    if mover then
        host:SetPoint('TOPLEFT', mover, 'TOPLEFT', 0, 0)
    else
        host:SetPoint('LEFT', UIParent, 'LEFT', 35, 120)
    end
    local grow = (c and c.growthDirection or 'DOWN_RIGHT'):match('^([^_]+)') or 'DOWN'
    for i, sample in ipairs(PARTY_SAMPLES) do
        local cell = host.cells[i]
        if not cell then
            cell = createPreviewCell(host, i, false)
            host.cells[i] = cell
        end
        cell:SetSize(w, h)
        cell:ClearAllPoints()
        if grow == 'UP' then
            cell:SetPoint('BOTTOMLEFT', host, 'BOTTOMLEFT', 0, (i - 1) * (h + vGap))
        elseif grow == 'RIGHT' then
            cell:SetPoint('TOPLEFT', host, 'TOPLEFT', (i - 1) * (w + math.max(4, vGap)), 0)
        else
            cell:SetPoint('TOPLEFT', host, 'TOPLEFT', 0, -(i - 1) * (h + vGap))
        end
        cell.hp:ClearAllPoints()
        cell.hp:SetPoint('TOPLEFT', cell, 'TOPLEFT', 3, -3)
        cell.hp:SetPoint('BOTTOMRIGHT', cell, 'BOTTOMRIGHT', -3, 3 + (pH > 0 and (pH + 2) or 0))
        cell.hp:SetStatusBarTexture(barTexture())
        local r, g, b = classRGB(sample.class)
        cell.hp:SetStatusBarColor(r, g, b, 0.92)
        cell.hp:SetValue(sample.hp)
        if pH > 0 then
            cell.pw:ClearAllPoints()
            cell.pw:SetPoint('BOTTOMLEFT', cell, 'BOTTOMLEFT', 3, 3)
            cell.pw:SetPoint('BOTTOMRIGHT', cell, 'BOTTOMRIGHT', -3, 3)
            cell.pw:SetHeight(pH)
            cell.pw:SetStatusBarTexture(barTexture())
            cell.pw:SetStatusBarColor(sample.power[1], sample.power[2], sample.power[3], 0.92)
            cell.pw:SetValue(sample.mp)
            cell.pw:Show()
        else
            cell.pw:Hide()
        end
        cell.name:SetFont(fontPath(), 11, 'OUTLINE')
        cell.name:ClearAllPoints()
        cell.name:SetPoint('LEFT', cell.hp, 'LEFT', 18, 0)
        cell.name:SetPoint('RIGHT', cell.pct, 'LEFT', -4, 0)
        cell.name:SetText(sample.name)
        cell.name:SetTextColor(r, g, b, 1)
        cell.pct:SetFont(fontPath(), 10, 'OUTLINE')
        cell.pct:ClearAllPoints()
        cell.pct:SetPoint('RIGHT', cell.hp, 'RIGHT', -6, 0)
        cell.pct:SetText(string.format('%d%%', math.floor(sample.hp * 100 + 0.5)))
        cell.pct:SetTextColor(0.94, 0.92, 0.86, 1)
        local rt = roleTex(sample.role)
        if rt then cell.role:SetTexture(rt); cell.role:Show() else cell.role:Hide() end
        cell.leader:SetShown(sample.leader == true)
        cell.ready:SetShown(sample.ready == true)
        cell:SetAlpha(sample.far and 0.45 or 1)
        cell:Show()
    end
    host:Show()
end

local function layoutRaidPreview()
    local uf = ns.UnitFrames
    local c = uf and uf.db and uf.db.units and uf.db.units.raid1
    local w = c and c.width or 78
    local h = c and c.height or 32
    local gap = math.max(3, (c and c.horizontalSpacing or 0), (c and c.verticalSpacing or 0))
    local host = ensureContainer('raid')
    local cols = 4
    local rows = 5
    host:SetSize(cols * w + (cols - 1) * gap, rows * h + (rows - 1) * gap)
    host:ClearAllPoints()
    local mover = uf and uf.movers and uf.movers.raid1
    if mover then
        host:SetPoint('TOPLEFT', mover, 'TOPLEFT', 0, 0)
    else
        host:SetPoint('TOPLEFT', UIParent, 'TOPLEFT', 35, -180)
    end
    for i, sample in ipairs(RAID_SAMPLES) do
        local cell = host.cells[i]
        if not cell then
            cell = createPreviewCell(host, i, true)
            host.cells[i] = cell
        end
        local col = math.floor((i - 1) / 5)
        local row = (i - 1) % 5
        cell:SetSize(w, h)
        cell:ClearAllPoints()
        cell:SetPoint('TOPLEFT', host, 'TOPLEFT', col * (w + gap), -row * (h + gap))
        cell.hp:ClearAllPoints()
        cell.hp:SetPoint('TOPLEFT', cell, 'TOPLEFT', 2, -2)
        cell.hp:SetPoint('BOTTOMRIGHT', cell, 'BOTTOMRIGHT', -2, 2)
        cell.hp:SetStatusBarTexture(barTexture())
        local r, g, b = classRGB(sample.class)
        if sample.status == 'DEAD' or sample.status == 'OFFLINE' then
            cell.hp:SetStatusBarColor(0.32, 0.32, 0.34, 0.9)
        else
            cell.hp:SetStatusBarColor(r, g, b, 0.92)
        end
        cell.hp:SetValue(sample.hp)
        cell.pw:Hide()
        cell.name:SetFont(fontPath(), 9, 'OUTLINE')
        cell.name:ClearAllPoints()
        cell.name:SetPoint('TOPLEFT', cell.hp, 'TOPLEFT', sample.role and 14 or 4, -2)
        cell.name:SetPoint('TOPRIGHT', cell.hp, 'TOPRIGHT', -2, -2)
        cell.name:SetText(sample.name)
        cell.name:SetTextColor(1, 1, 1, 1)
        cell.pct:SetFont(fontPath(), 8, 'OUTLINE')
        cell.pct:ClearAllPoints()
        cell.pct:SetPoint('BOTTOMRIGHT', cell.hp, 'BOTTOMRIGHT', -3, 2)
        cell.pct:SetText(sample.status or string.format('%d%%', math.floor(sample.hp * 100 + 0.5)))
        cell.pct:SetTextColor(sample.status and 0.95 or 0.90, sample.status and 0.35 or 0.90, sample.status and 0.35 or 0.85, 1)
        local rt = roleTex(sample.role)
        if rt then cell.role:SetTexture(rt); cell.role:Show() else cell.role:Hide() end
        cell.leader:SetShown(sample.leader == true)
        cell.ready:Hide()
        cell:SetAlpha(sample.far and 0.45 or 1)
        cell:Show()
    end
    host:Show()
end

function Group:StopTest()
    self.mode = nil
    for _, host in pairs(self.frames) do host:Hide() end
end

function Group:TestParty()
    if InCombatLockdown() then return false, 'Group preview is available out of combat.' end
    self:StopTest()
    self.mode = 'party'
    layoutPartyPreview()
    return true, 'Showing 5-player Party preview.'
end

function Group:TestRaid()
    if InCombatLockdown() then return false, 'Group preview is available out of combat.' end
    self:StopTest()
    self.mode = 'raid'
    layoutRaidPreview()
    return true, 'Showing 20-player Raid preview.'
end

function Group:Toggle(kind)
    if self.mode == kind then
        self:StopTest()
        return true, 'Group preview hidden.'
    end
    return kind == 'raid' and self:TestRaid() or self:TestParty()
end

function Group:Refresh()
    if self.mode == 'party' then layoutPartyPreview()
    elseif self.mode == 'raid' then layoutRaidPreview() end
end

-- Quick party style switch: classic portrait cards vs compact healer bars.
function Group:SetPartyStyle(style)
    if InCombatLockdown() then return false, 'Available out of combat.' end
    local uf = ns.UnitFrames
    if not (uf and uf.db and uf.db.units and uf.db.units.party) then return false, 'Unit frames not ready.' end
    local p = uf.db.units.party
    if style == 'compact' then
        p.width, p.height = 148, 34
        p.verticalSpacing = 4
        p.portrait = p.portrait or {}
        p.portrait.enable = false
        p.power = p.power or {}
        p.power.enable = true; p.power.height = 6
    else
        p.width, p.height = 200, 50
        p.verticalSpacing = 6
        p.portrait = p.portrait or {}
        p.portrait.enable = true; p.portrait.style = 'Class'
        p.power = p.power or {}
        p.power.enable = true; p.power.height = 12
    end
    p.enable = true
    uf:Update_AllFrames()
    self:Refresh()
    return true, style == 'compact' and 'Party style: Compact bars' or 'Party style: Classic cards'
end

local function hookEditor()
    if Group.editorHooked or not ns.LayoutEditor then return end
    Group.editorHooked = true
    if type(ns.LayoutEditor.Open) == 'function' then
        hooksecurefunc(ns.LayoutEditor, 'Open', function()
            if ns.LayoutEditor.active and not IsInGroup() then
                layoutPartyPreview()
                Group.editorPreview = true
                if ns.LayoutEditor.Refresh then ns.LayoutEditor:Refresh() end
            end
        end)
    end
    if type(ns.LayoutEditor.Close) == 'function' then
        hooksecurefunc(ns.LayoutEditor, 'Close', function()
            if Group.editorPreview then
                Group.editorPreview = nil
                if not Group.mode then Group:StopTest() end
            end
        end)
    end
end

local function hookTheme()
    if Group.themeHooked or not (ns.DarkSkin and ns.DarkSkin.OnTheme) then return end
    Group.themeHooked = true
    ns.DarkSkin:OnTheme(function() Group:Refresh() end)
end

local events = CreateFrame('Frame')
events:RegisterEvent('PLAYER_LOGIN')
events:RegisterEvent('PLAYER_REGEN_DISABLED')
events:SetScript('OnEvent', function(_, event)
    if event == 'PLAYER_LOGIN' then
        hookEditor()
        hookTheme()
    elseif event == 'PLAYER_REGEN_DISABLED' then
        -- Never leave fake group frames on screen during real combat.
        Group:StopTest()
    end
end)

SLASH_SQUANCHERGROUP1 = '/sqgroup'
SlashCmdList.SQUANCHERGROUP = function(msg)
    local cmd = tostring(msg or ''):lower():match('^%s*(.-)%s*$')
    if cmd == '' or cmd == 'party' or cmd == 'test' then
        local _, out = Group:Toggle('party')
        print('|cffd4af37Squanch-On Group Frames:|r ' .. tostring(out))
    elseif cmd == 'raid' then
        local _, out = Group:Toggle('raid')
        print('|cffd4af37Squanch-On Group Frames:|r ' .. tostring(out))
    elseif cmd == 'off' or cmd == 'stop' or cmd == 'clear' then
        Group:StopTest()
        print('|cffd4af37Squanch-On Group Frames:|r preview hidden.')
    elseif cmd == 'compact' or cmd == 'cards' then
        local _, out = Group:SetPartyStyle(cmd)
        print('|cffd4af37Squanch-On Group Frames:|r ' .. tostring(out))
    else
        print('|cffd4af37Squanch-On Group Frames:|r /sqgroup party | raid | off | cards | compact')
    end
end
