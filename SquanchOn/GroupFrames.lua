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
    if ns.DarkSkin and ns.DarkSkin.isStudio and ns.DarkSkin.ESPRESSO_BAR_FILE then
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

local CLASS_ICON_TEX = [[Interface\WorldStateFrame\Icons-Classes]]

local function applyClassIcon(tex, token, w, h)
    tex:SetTexture(CLASS_ICON_TEX)
    local coords = CLASS_ICON_TCOORDS and CLASS_ICON_TCOORDS[token]
    if coords then
        local l, r, t, b = coords[1], coords[2], coords[3], coords[4]
        -- Trim outer 8% margin and crop to aspect ratio so crests stay crisp & circular-centered
        local dx, dy = (r - l) * 0.06, (b - t) * 0.06
        l, r, t, b = l + dx, r - dx, t + dy, b - dy
        if w and h and w > 0 and h > 0 then
            if w > h then
                local trim = (1 - h / w) * (b - t) * 0.5
                t, b = t + trim, b - trim
            elseif h > w then
                local trim = (1 - w / h) * (r - l) * 0.5
                l, r = l + trim, r - trim
            end
        end
        tex:SetTexCoord(l, r, t, b)
    else
        tex:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    end
end

local function createPreviewCell(parent, index, compact)
    local cell = CreateFrame('Frame', nil, parent)
    cell:EnableMouse(false)

    local skin = ns.DarkSkin
    local style = compact and 'inner' or 'unit'
    if skin then
        cell.panel = skin:Panel(cell, style, 0)
    end
    local bg = cell:CreateTexture(nil, 'BACKGROUND', nil, -6)
    if not compact and cell.panel and skin and skin.FitPanelBackground then
        skin:FitPanelBackground(bg, cell.panel)
        bg:SetColorTexture(0.04, 0.04, 0.04, 0.86)
    else
        bg:SetAllPoints(cell)
        if skin then skin:PaintFill(bg) else bg:SetColorTexture(0.06, 0.06, 0.06, 0.82) end
    end
    cell.bg = bg

    -- Subtle inner ambient class/health glow matching OriginalUnitFrameLighting on Player/Pet
    local glow = cell:CreateTexture(nil, 'BACKGROUND', nil, -4)
    if not compact and cell.panel and skin and skin.FitPanelBackground then
        skin:FitPanelBackground(glow, cell.panel)
    else
        glow:SetAllPoints(cell)
    end
    glow:SetTexture(WHITE)
    glow:SetGradient('VERTICAL', CreateColor(0.25, 0.65, 0.35, 0.32), CreateColor(0.05, 0.12, 0.08, 0.04))
    if compact then glow:Hide() end
    cell.glow = glow

    -- Portrait box (miniature twin of Player/Pet portrait on left or right side)
    local portBox = CreateFrame('Frame', nil, cell)
    portBox:SetFrameLevel(cell:GetFrameLevel() + 2)
    portBox:EnableMouse(false)
    local portBg = portBox:CreateTexture(nil, 'BACKGROUND', nil, -2)
    portBg:SetAllPoints(portBox)
    portBg:SetColorTexture(0.054, 0.054, 0.054, 0.92)
    local portTex = portBox:CreateTexture(nil, 'ARTWORK')
    portTex:SetPoint('TOPLEFT', portBox, 'TOPLEFT', 1, -1)
    portTex:SetPoint('BOTTOMRIGHT', portBox, 'BOTTOMRIGHT', -1, 1)
    local portModel = CreateFrame('PlayerModel', nil, portBox)
    portModel:SetPoint('TOPLEFT', portBox, 'TOPLEFT', 1, -1)
    portModel:SetPoint('BOTTOMRIGHT', portBox, 'BOTTOMRIGHT', -1, 1)
    portModel:SetFrameLevel(portBox:GetFrameLevel() + 1)
    portModel:EnableMouse(false)
    portModel:Hide()
    if skin and skin.SmallBorder then
        portBox.border = skin:SmallBorder(portBox)
        portBox.border:SetFrameLevel(portBox:GetFrameLevel() + 3)
    end
    portBox:Hide()
    cell.portraitBox = portBox
    cell.portraitBg = portBg
    cell.portraitTex = portTex
    cell.portraitModel = portModel

    local hp = CreateFrame('StatusBar', nil, cell)
    hp:SetStatusBarTexture(barTexture())
    hp:SetMinMaxValues(0, 1)
    hp:SetValue(1)
    hp:SetFrameLevel(cell:GetFrameLevel() + 2)
    cell.hp = hp

    local hpBg = hp:CreateTexture(nil, 'BACKGROUND', nil, -2)
    hpBg:SetAllPoints(hp)
    hpBg:SetColorTexture(0.054, 0.054, 0.054, 0.80)
    cell.hpBg = hpBg

    -- Missing-health tint strip (mirrors UnitFrames.lua PaintBar transparentHealth)
    local hpLoss = hp:CreateTexture(nil, 'BACKGROUND', nil, -1)
    hpLoss:SetTexture(WHITE)
    hpLoss:Hide()
    cell.hpLoss = hpLoss

    local pw = CreateFrame('StatusBar', nil, cell)
    pw:SetStatusBarTexture(barTexture())
    pw:SetMinMaxValues(0, 1)
    pw:SetValue(1)
    pw:SetFrameLevel(cell:GetFrameLevel() + 6)
    cell.pw = pw

    local pwBg = pw:CreateTexture(nil, 'BACKGROUND')
    pwBg:SetAllPoints(pw)
    pwBg:SetColorTexture(0.03, 0.03, 0.03, 0.92)
    cell.pwBg = pwBg

    local overlay = CreateFrame('Frame', nil, cell)
    overlay:SetAllPoints(cell)
    overlay:SetFrameLevel(cell:GetFrameLevel() + 10)
    cell.overlay = overlay

    local name = overlay:CreateFontString(nil, 'OVERLAY')
    name:SetFont(fontPath(), compact and 9 or 9, 'OUTLINE')
    name:SetJustifyH('CENTER')
    name:SetWordWrap(false)
    cell.name = name

    local pct = overlay:CreateFontString(nil, 'OVERLAY')
    pct:SetFont(fontPath(), compact and 8 or 8, 'OUTLINE')
    pct:SetJustifyH('RIGHT')
    pct:SetWordWrap(false)
    cell.pct = pct

    local role = overlay:CreateTexture(nil, 'OVERLAY')
    role:SetSize(10, 10)
    role:SetPoint('TOPLEFT', cell, 'TOPLEFT', 2, -2)
    cell.role = role

    local leader = overlay:CreateTexture(nil, 'OVERLAY')
    leader:SetTexture(LEADER_TEX)
    leader:SetSize(11, 11)
    leader:SetPoint('TOPRIGHT', cell, 'TOPRIGHT', -2, 5)
    cell.leader = leader

    local ready = overlay:CreateTexture(nil, 'OVERLAY')
    ready:SetTexture(READY_TEX)
    ready:SetSize(14, 14)
    ready:SetPoint('CENTER', hp, 'CENTER', 0, 0)
    cell.ready = ready

    if skin and skin.SmallBorder then
        cell.hpBorder = skin:SmallBorder(hp)
        cell.hpBorder:SetFrameLevel(hp:GetFrameLevel() + 2)
        cell.pwBorder = skin:SmallBorder(pw)
        cell.pwBorder:SetFrameLevel(pw:GetFrameLevel() + 2)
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
    local skin = ns.DarkSkin
    local c = uf and uf.db and uf.db.units and uf.db.units.party
    local w = c and c.width or 106
    local h = c and c.height or 29
    local rimPad = (skin and skin.RimOuterWidth) and (skin:RimOuterWidth('unit') * 2) or 0
    local vGap = (c and c.verticalSpacing or 8) + rimPad
    local hGap = (c and c.horizontalSpacing or 8) + rimPad
    local usePower = not c or not c.power or c.power.enable ~= false
    local spacedPower = usePower and c and c.power and c.power.width == 'spaced'
    local pH = usePower and math.max(5, math.min(13, (c and c.power and c.power.height) or 7)) or 0
    local portCfg = c and c.portrait
    local usePort = (not portCfg or portCfg.enable ~= false) and not (portCfg and portCfg.overlay)
    local portW = usePort and math.max(16, math.min(math.floor(w * 0.42), (portCfg and portCfg.width) or 25)) or 0
    local portStyle = (portCfg and portCfg.style) or '3D'
    local orientRight = c and c.orientation == 'RIGHT'
    local transparentHP = uf and uf.db and uf.db.colors and uf.db.colors.transparentHealth == true
    local showHealthText = c and c.health and type(c.health.text_format) == 'string' and c.health.text_format:match('%S') ~= nil
    local host = ensureContainer('party')
    local grow = (c and c.growthDirection or 'DOWN_RIGHT'):match('^([^_]+)') or 'DOWN'
    local horizontal = (grow == 'LEFT' or grow == 'RIGHT')
    if horizontal then
        host:SetSize(w * 5 + hGap * 4, h)
    else
        host:SetSize(w, h * 5 + vGap * 4)
    end
    host:ClearAllPoints()
    local mover = uf and uf.movers and uf.movers.party
    if mover then
        host:SetPoint('TOPLEFT', mover, 'TOPLEFT', 0, 0)
    else
        host:SetPoint('LEFT', UIParent, 'LEFT', 35, 120)
    end
    local playerName = UnitName and UnitName('player')
    host:Show()
    for i, sample in ipairs(PARTY_SAMPLES) do
        local cell = host.cells[i]
        if not cell then
            cell = createPreviewCell(host, i, false)
            host.cells[i] = cell
        end
        cell:SetSize(w, h)
        cell:Show()
        cell:ClearAllPoints()
        if grow == 'UP' then
            cell:SetPoint('BOTTOMLEFT', host, 'BOTTOMLEFT', 0, (i - 1) * (h + vGap))
        elseif grow == 'RIGHT' then
            cell:SetPoint('TOPLEFT', host, 'TOPLEFT', (i - 1) * (w + hGap), 0)
        elseif grow == 'LEFT' then
            cell:SetPoint('TOPRIGHT', host, 'TOPRIGHT', -(i - 1) * (w + hGap), 0)
        else
            cell:SetPoint('TOPLEFT', host, 'TOPLEFT', 0, -(i - 1) * (h + vGap))
        end
        if cell.panel and skin and skin.FitPanelBackground then
            skin:FitPanelBackground(cell.bg, cell.panel)
            if cell.glow then skin:FitPanelBackground(cell.glow, cell.panel) end
        end

        local r, g, b = classRGB(sample.class)
        if cell.glow then
            cell.glow:SetGradient('VERTICAL',
                CreateColor(r * 0.55 + 0.15, g * 0.55 + 0.15, b * 0.55 + 0.10, 0.34),
                CreateColor(0.03, 0.03, 0.03, 0.02))
            cell.glow:Show()
        end

        -- Health bar geometry mirrors UnitFrames.lua:ConfigureFrame (portrait side + spaced vs fill power bar)
        local bottomOff = 1
        if spacedPower then
            bottomOff = math.floor(pH * 0.5 + 0.5)
        elseif usePower then
            bottomOff = 1 + pH + 1
        end
        cell.hp:ClearAllPoints()
        cell.hp:SetPoint('TOPLEFT', cell, 'TOPLEFT', 1 + (orientRight and 0 or portW), -1)
        cell.hp:SetPoint('BOTTOMRIGHT', cell, 'BOTTOMRIGHT', -1 - (orientRight and portW or 0), bottomOff)
        if transparentHP then
            cell.hp:SetStatusBarTexture(WHITE)
            cell.hp:SetStatusBarColor(r * 0.14 + 0.05, g * 0.14 + 0.05, b * 0.14 + 0.05, 0.84)
            cell.hpBg:SetColorTexture(0.045, 0.045, 0.048, 0.88)
            local fillTex = cell.hp:GetStatusBarTexture()
            cell.hpLoss:ClearAllPoints()
            if fillTex and sample.hp < 0.995 then
                cell.hpLoss:SetPoint('TOPLEFT', fillTex, 'TOPRIGHT')
                cell.hpLoss:SetPoint('BOTTOMLEFT', fillTex, 'BOTTOMRIGHT')
                cell.hpLoss:SetPoint('BOTTOMRIGHT', cell.hp, 'BOTTOMRIGHT')
                cell.hpLoss:SetColorTexture(r * 0.72, g * 0.72, b * 0.72, 0.65)
                cell.hpLoss:Show()
            else
                cell.hpLoss:Hide()
            end
        else
            cell.hp:SetStatusBarTexture(barTexture())
            cell.hp:SetStatusBarColor(r, g, b, 0.92)
            cell.hpBg:SetColorTexture(0.03, 0.03, 0.03, 0.85)
            cell.hpLoss:Hide()
        end
        cell.hp:SetValue(sample.hp)

        -- Portrait box (mirrors UnitFrames.lua:configurePortrait)
        if usePort then
            cell.portraitBox:ClearAllPoints()
            if orientRight then
                cell.portraitBox:SetPoint('TOPRIGHT', cell, 'TOPRIGHT', -1, -1)
                cell.portraitBox:SetPoint('BOTTOMLEFT', cell.hp, 'BOTTOMRIGHT', 1, 0)
            else
                cell.portraitBox:SetPoint('TOPLEFT', cell, 'TOPLEFT', 1, -1)
                cell.portraitBox:SetPoint('BOTTOMRIGHT', cell.hp, 'BOTTOMLEFT', -1, 0)
            end
            cell.portraitBox:Show()
            local isSelf = (sample.name == 'Squancher') or (playerName and sample.name == playerName)
            if portStyle == '3D' and isSelf and cell.portraitModel then
                cell.portraitTex:Hide()
                cell.portraitModel:Show()
                cell.portraitModel:ClearModel()
                cell.portraitModel:SetUnit('player')
                cell.portraitModel:SetPortraitZoom(1)
                cell.portraitModel:SetCamDistanceScale((portCfg and portCfg.camDistanceScale) or 1.25)
                cell.portraitModel:SetRotation(math.rad((portCfg and portCfg.rotation) or 0))
                if cell.portraitModel.SetPaused then cell.portraitModel:SetPaused((portCfg and portCfg.paused) ~= false) end
                if cell.portraitModel.SetModelAlpha then cell.portraitModel:SetModelAlpha(sample.far and 0.45 or 1) end
            else
                if cell.portraitModel then cell.portraitModel:Hide() end
                applyClassIcon(cell.portraitTex, sample.class, portW - 2, math.max(12, h - bottomOff - 2))
                cell.portraitTex:SetDesaturated(portCfg and portCfg.desaturation and portCfg.desaturation > 0.4)
                cell.portraitTex:SetVertexColor(1, 1, 1, 1)
                cell.portraitTex:Show()
            end
        else
            if cell.portraitModel then cell.portraitModel:Hide() end
            cell.portraitBox:Hide()
        end

        -- Power bar (mirrors UnitFrames.lua:Configure_Power spaced vs fill)
        if usePower and pH > 0 then
            cell.pw:ClearAllPoints()
            if spacedPower then
                local pwW = math.max(20, math.floor((w - 2) * 0.5))
                local pwY = math.max(0, math.floor((pH - 1) * 0.5 - pH * 0.5 + 1))
                cell.pw:SetSize(pwW, math.max(4, pH - 1))
                if orientRight then
                    cell.pw:SetPoint('BOTTOMLEFT', cell, 'BOTTOMLEFT', 5, pwY)
                else
                    cell.pw:SetPoint('BOTTOMRIGHT', cell, 'BOTTOMRIGHT', -5, pwY)
                end
            else
                cell.pw:SetPoint('BOTTOMLEFT', cell, 'BOTTOMLEFT', 1 + (orientRight and 0 or portW), 1)
                cell.pw:SetPoint('BOTTOMRIGHT', cell, 'BOTTOMRIGHT', -1 - (orientRight and portW or 0), 1)
                cell.pw:SetHeight(pH)
            end
            cell.pw:SetStatusBarTexture(barTexture())
            cell.pw:SetStatusBarColor(sample.power[1], sample.power[2], sample.power[3], 0.96)
            cell.pw:SetValue(sample.mp)
            cell.pw:Show()
        else
            cell.pw:Hide()
        end

        -- Name centered cleanly on health bar (matching Player/Pet)
        local nameSize = (c and c.name and c.name.size) or (h <= 36 and 9 or 10)
        cell.name:SetFont(fontPath(), nameSize, 'OUTLINE')
        cell.name:ClearAllPoints()
        local nameY = spacedPower and 2 or 0
        cell.name:SetPoint('CENTER', cell.hp, 'CENTER', 0, nameY)
        cell.name:SetWidth(math.max(24, w - portW - 8))
        cell.name:SetJustifyH('CENTER')
        cell.name:SetText(sample.name)
        if transparentHP then
            cell.name:SetTextColor(0.95, 0.93, 0.88, 1)
        else
            cell.name:SetTextColor(r, g, b, 1)
        end

        if showHealthText then
            cell.pct:SetFont(fontPath(), math.max(7, nameSize - 1), 'OUTLINE')
            cell.pct:ClearAllPoints()
            cell.pct:SetPoint('RIGHT', cell.hp, 'RIGHT', -3, nameY)
            cell.pct:SetText(string.format('%d%%', math.floor(sample.hp * 100 + 0.5)))
            cell.pct:SetTextColor(0.94, 0.92, 0.86, 0.92)
            cell.pct:Show()
        else
            cell.pct:Hide()
        end

        -- Role icon tucked cleanly in top-left of portrait box (like Pet happiness icon)
        local rt = roleTex(sample.role)
        if rt then
            cell.role:ClearAllPoints()
            cell.role:SetPoint('TOPLEFT', usePort and cell.portraitBox or cell.hp, 'TOPLEFT', 1, -1)
            cell.role:SetTexture(rt)
            cell.role:Show()
        else
            cell.role:Hide()
        end
        cell.leader:SetShown(sample.leader == true)
        cell.ready:Hide()
        cell:SetAlpha(sample.far and 0.45 or 1)
        cell:Show()
    end
    host:Show()
end

local function layoutRaidPreview()
    local uf = ns.UnitFrames
    local skin = ns.DarkSkin
    local c = uf and uf.db and uf.db.units and uf.db.units.raid1
    local w = c and c.width or 78
    local h = c and c.height or 32
    local rimPad = (skin and skin.RimOuterWidth) and (skin:RimOuterWidth('inner') * 2) or 0
    local hGap = math.max(3, (c and c.horizontalSpacing or 0)) + rimPad
    local vGap = math.max(3, (c and c.verticalSpacing or 0)) + rimPad
    local host = ensureContainer('raid')
    local cols = 4
    local rows = 5
    host:SetSize(cols * w + (cols - 1) * hGap, rows * h + (rows - 1) * vGap)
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
        cell:SetPoint('TOPLEFT', host, 'TOPLEFT', col * (w + hGap), -row * (h + vGap))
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
    if self.mode == 'party' or (self.editorPreview and self.mode ~= 'raid') then layoutPartyPreview()
    elseif self.mode == 'raid' then layoutRaidPreview() end
end

-- Quick party style switch: classic portrait cards vs compact healer bars.
function Group:SetPartyStyle(style)
    if InCombatLockdown() then return false, 'Available out of combat.' end
    local uf = ns.UnitFrames
    if not (uf and uf.db and uf.db.units and uf.db.units.party) then return false, 'Unit frames not ready.' end
    local p = uf.db.units.party
    if style == 'compact' then
        p.width, p.height = 106, 29
        p.verticalSpacing = 8
        p.colorOverride = 'FORCE_OFF'
        p.portrait = p.portrait or {}
        p.portrait.enable = true; p.portrait.style = '3D'; p.portrait.width = 25; p.portrait.overlay = false
        p.power = p.power or {}
        p.power.enable = true; p.power.width = 'spaced'; p.power.height = 7
        p.name = p.name or {}
        p.name.attachTextTo = 'Health'; p.name.position = 'CENTER'; p.name.xOffset = 0; p.name.yOffset = 2; p.name.size = 9; p.name.text_format = '[classcolor][name:short]'
        p.health = p.health or {}
        p.health.text_format = ''
    else
        p.width, p.height = 140, 36
        p.verticalSpacing = 10
        p.colorOverride = 'FORCE_OFF'
        p.portrait = p.portrait or {}
        p.portrait.enable = true; p.portrait.style = '3D'; p.portrait.width = 32; p.portrait.overlay = false
        p.power = p.power or {}
        p.power.enable = true; p.power.width = 'spaced'; p.power.height = 9
        p.name = p.name or {}
        p.name.attachTextTo = 'Health'; p.name.position = 'CENTER'; p.name.xOffset = 0; p.name.yOffset = 3; p.name.size = 10; p.name.text_format = '[classcolor][name:medium]'
    end
    p.enable = true
    uf:Update_AllFrames()
    self:Refresh()
    return true, style == 'compact' and 'Party style: Mini player cards (50%)' or 'Party style: Medium player cards'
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
