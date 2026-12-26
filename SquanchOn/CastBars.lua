-- SPDX-License-Identifier: MIT
-- Squanch-On native cast bars (ns.CastBars).
-- Forged-gold dark cast bars for player, target, and focus matching the
-- Squanch-On unit frames (DarkSkin panel rim, recessed glass interior, ambient
-- backlight, thin gold inner dividers, secret-safe 1.60.1 DurationObject
-- timers, completion flash/fade, interrupt hold, latency safe zone, and
-- /sqedit layout handles). Replaces Blizzard's unskinned PlayerCastingBarFrame.
local _, ns = ...
local CastBars = {
    bars = {},
    blizzardHooked = false,
    blizzardSuppressed = false,
    layoutHooked = false,
    themeHooked = false,
    previewActive = false,
    pendingLayout = false,
    pendingBlizzard = false,
}
ns.CastBars = CastBars

local WHITE = [[Interface\Buttons\WHITE8X8]]
local FALLBACK_ICON = 136243 -- Interface\ICONS\Trade_Engineering
local SPARK_TEX = [[Interface\CastingBar\UI-CastingBar-Spark]]
local SHIELD_TEX = [[Interface\CastingBar\UI-CastingBar-Small-Shield]]
local FAILED_TEXT = _G.FAILED or 'Failed'
local INTERRUPTED_TEXT = _G.INTERRUPTED or 'Interrupted'

-- Hunter Multi-Shot has no native castbar on Classic/Forever; emulate via
-- UNIT_SPELLCAST_SENT (mirrors embedded oUF Castbar specialCast).
local SPECIAL_CAST = {
    [2643] = 500, [14288] = 500, [14289] = 500,
    [14290] = 500, [25294] = 500, [27021] = 500,
}
local SPECIAL_AURAS = {
    [3045] = 0.4,  -- Rapid Fire
    [6150] = 0.3,  -- Quick Shots
    [26635] = 0.3, -- Berserking
}

local UNITS = {
    { key = 'player', frameName = 'SquanchOnPlayerCastBar', layoutId = 'cast_bar',        label = 'Player cast bar' },
    { key = 'target', frameName = 'SquanchOnTargetCastBar', layoutId = 'target_cast_bar', label = 'Target cast bar' },
    { key = 'focus',  frameName = 'SquanchOnFocusCastBar',  layoutId = 'focus_cast_bar',  label = 'Focus cast bar' },
}
CastBars.UNITS = UNITS

CastBars.defaults = {
    enabled = true,
    hideUnitOverlay = true,
    playerEnabled = true,
    targetEnabled = true,
    focusEnabled = true,
    playerWidth = 294,
    playerHeight = 22,
    targetWidth = 294,
    targetHeight = 22,
    focusWidth = 264,
    focusHeight = 20,
    texture = 'Squanch Smooth',
    font = '',
    fontSize = 11,
    iconSide = 'auto', -- 'auto' (mirrors unit frame), 'left', 'right', 'hide'
    timeFormat = 'remaining', -- 'remaining', 'both', 'elapsed', 'none'
    latency = true,
    spark = true,
    sheen = true,
    glow = true,
    colorMode = 'unit', -- 'unit' (class/reaction), 'gold', 'custom'
    castColor = { r = 0.90, g = 0.68, b = 0.32 },
    channelColor = { r = 0.34, g = 0.72, b = 0.90 },
    noInterruptColor = { r = 0.78, g = 0.25, b = 0.25 },
    interruptedColor = { r = 0.82, g = 0.18, b = 0.18 },
    finishedColor = { r = 0.96, g = 0.82, b = 0.42 },
    finishFlash = true,
    fadeTime = 0.35,
    holdInterrupted = 0.70,
}

local function public(v)
    return not (_G.issecretvalue and _G.issecretvalue(v))
end

local function safeNum(v)
    return public(v) and type(v) == 'number' and v == v and v > -math.huge and v < math.huge
end

local function rgbOf(c, dr, dg, db)
    if type(c) == 'table' then
        return tonumber(c.r or c[1]) or dr, tonumber(c.g or c[2]) or dg, tonumber(c.b or c[3]) or db
    end
    return dr, dg, db
end

local function setAlphaFromBool(region, value, shownAlpha)
    if not region then return end
    if region.SetAlphaFromBoolean then
        local arg = value
        if public(arg) then arg = arg and true or false end
        if pcall(region.SetAlphaFromBoolean, region, arg, shownAlpha, 0) then return end
    end
    region:SetAlpha(public(value) and value and shownAlpha or 0)
end

function CastBars:Settings()
    if ns.db then
        if type(ns.db.castBars) ~= 'table' then ns.db.castBars = {} end
        return ns.db.castBars
    end
    self._fallback = self._fallback or {}
    return self._fallback
end

function CastBars:Setting(key)
    local db = self:Settings()
    if db[key] ~= nil then return db[key] end
    return self.defaults[key]
end

function CastBars:UnitEnabled(unit)
    if not self:Setting('enabled') then return false end
    return self:Setting(unit .. 'Enabled') ~= false
end

function CastBars:OwnsBlizzardPlayer()
    return self:UnitEnabled('player')
end

function CastBars:SuppressesUnitOverlay(unit)
    if not self:Setting('enabled') or not self:Setting('hideUnitOverlay') then return false end
    if unit ~= 'player' and unit ~= 'target' and unit ~= 'focus' then return false end
    return self:UnitEnabled(unit)
end

function CastBars:GetFrame(unit)
    local entry = self.bars[unit]
    return entry and entry.holder or nil
end

local function resolveTexture()
    if ns.DarkSkin and ns.DarkSkin.material == 'espresso' and ns.DarkSkin.ESPRESSO_BAR_FILE then
        return ns.DarkSkin.ESPRESSO_BAR_FILE
    end
    local name = CastBars:Setting('texture')
    if ns.Media and ns.Media.Resolve then
        return ns.Media:Resolve('statusbar', name)
    end
    if ns.UnitFrames and ns.UnitFrames.Texture then
        return ns.UnitFrames:Texture(name)
    end
    return [[Interface\TargetingFrame\UI-StatusBar]]
end

local function resolveFont()
    local custom = CastBars:Setting('font')
    if type(custom) == 'string' and custom ~= '' then
        if ns.Media and ns.Media.Resolve then return ns.Media:Resolve('font', custom) end
    end
    if ns.UnitFrames and ns.UnitFrames.db and ns.UnitFrames.Font then
        return ns.UnitFrames:Font(ns.UnitFrames.db.font)
    end
    if ns.Media and ns.Media.Resolve then
        return ns.Media:Resolve('font', 'Bui Homizio')
    end
    return _G.STANDARD_TEXT_FONT or [[Fonts\FRIZQT__.TTF]]
end

local function resolveUnitColor(unit, channeling)
    local mode = CastBars:Setting('colorMode') or 'unit'
    if mode == 'gold' then
        if channeling then return rgbOf(CastBars:Setting('channelColor'), 0.34, 0.72, 0.90) end
        local skin = ns.DarkSkin
        if skin and skin.rimColor then return skin.rimColor[1], skin.rimColor[2], skin.rimColor[3] end
        return 0.90, 0.684, 0.378
    elseif mode == 'custom' then
        if channeling then return rgbOf(CastBars:Setting('channelColor'), 0.34, 0.72, 0.90) end
        return rgbOf(CastBars:Setting('castColor'), 0.90, 0.68, 0.32)
    end
    -- 'unit' mode: matches unit frame class / reaction semantics cleanly.
    local uf = ns.UnitFrames
    local palette = uf and uf.palette
    if unit == 'player' then
        local _, class = UnitClass('player')
        if public(class) and class then
            local c = (palette and palette.class and palette.class[class])
                or (RAID_CLASS_COLORS and RAID_CLASS_COLORS[class])
            if c and safeNum(c.r) and safeNum(c.g) and safeNum(c.b) then return c.r, c.g, c.b end
        end
    else
        local isPlayer = UnitIsPlayer and UnitIsPlayer(unit)
        local reaction = UnitReaction and UnitReaction(unit, 'player')
        if public(reaction) and reaction then
            local c = (palette and palette.reaction and palette.reaction[reaction])
                or (FACTION_BAR_COLORS and FACTION_BAR_COLORS[reaction])
            if c and safeNum(c.r) and safeNum(c.g) and safeNum(c.b) then return c.r, c.g, c.b end
        end
        if public(isPlayer) and isPlayer then
            local _, class = UnitClass(unit)
            if public(class) and class then
                local c = (palette and palette.class and palette.class[class])
                    or (RAID_CLASS_COLORS and RAID_CLASS_COLORS[class])
                if c and safeNum(c.r) and safeNum(c.g) and safeNum(c.b) then return c.r, c.g, c.b end
            end
        end
    end
    if channeling then return rgbOf(CastBars:Setting('channelColor'), 0.34, 0.72, 0.90) end
    return rgbOf(CastBars:Setting('castColor'), 0.90, 0.68, 0.32)
end

local function specialSpeedModifier(unit)
    if not (C_UnitAuras and C_UnitAuras.GetPlayerAuraBySpellID) then return 1 end
    local speed = 1
    for spellID, mod in pairs(SPECIAL_AURAS) do
        local ok, aura = pcall(C_UnitAuras.GetPlayerAuraBySpellID, spellID)
        if ok and aura then
            if spellID == 26635 then
                local cur, max = UnitHealth(unit), UnitHealthMax(unit)
                if safeNum(cur) and safeNum(max) and max > 0 then
                    local pct = cur / max
                    if pct <= 0.4 then speed = speed - 0.3
                    elseif pct >= 1 then speed = speed - 0.1
                    else speed = speed - (0.1 + (0.2 * (1 - pct)) / 0.6) end
                else
                    speed = speed - 0.1
                end
            else
                speed = speed - mod
            end
            if speed <= 0.6 then return speed end
        end
    end
    return speed
end

-- Visual chrome helpers -------------------------------------------------------
local SHADE_SPECS = {
    { 'top',    'VERTICAL',   'TOPLEFT',    'TOPRIGHT',    0,    0.72 },
    { 'bottom', 'VERTICAL',   'BOTTOMLEFT', 'BOTTOMRIGHT', 0.72, 0    },
    { 'left',   'HORIZONTAL', 'TOPLEFT',    'BOTTOMLEFT',  0.72, 0    },
    { 'right',  'HORIZONTAL', 'TOPRIGHT',   'BOTTOMRIGHT', 0,    0.72 },
}

local function paintHolderTheme(entry)
    local holder = entry.holder
    local skin = ns.DarkSkin
    if skin then
        skin:PaintFill(entry.bg)
        if entry.panel then skin:FitPanelBackground(entry.bg, entry.panel) end
        local body = skin.bodyTextColor or { 0.94, 0.92, 0.86 }
        entry.text:SetTextColor(body[1], body[2], body[3], 1)
        entry.time:SetTextColor(body[1], body[2], body[3], 0.95)
        local rim = skin.rimColor or { 0.90, 0.684, 0.378 }
        entry.spark:SetVertexColor(
            math.min(1, rim[1] + 0.15),
            math.min(1, rim[2] + 0.24),
            math.min(1, rim[3] + 0.42),
            0.95
        )
    else
        entry.bg:SetColorTexture(0.055, 0.055, 0.055, 0.78)
        entry.text:SetTextColor(0.94, 0.92, 0.86, 1)
        entry.time:SetTextColor(0.94, 0.92, 0.86, 0.95)
        entry.spark:SetVertexColor(1, 0.94, 0.78, 0.95)
    end
    if skin and (skin.material == 'espresso' or skin.panelGrain == true) then
        entry.trackBg:SetColorTexture(0.038, 0.030, 0.025, 0.90)
        entry.iconBg:SetColorTexture(0.038, 0.030, 0.025, 0.94)
    else
        entry.trackBg:SetColorTexture(0.03, 0.03, 0.03, 0.88)
        entry.iconBg:SetColorTexture(0.03, 0.03, 0.03, 0.92)
    end
    local isEspresso = skin and skin.material == 'espresso'
    if entry.espressoIconRim then entry.espressoIconRim:SetShown(isEspresso) end
    if entry.iconBorder then entry.iconBorder:SetShown(not isEspresso) end
    if entry.espressoCapL and entry.espressoCapR then
        entry.espressoCapL:SetShown(isEspresso)
        entry.espressoCapR:SetShown(isEspresso)
        if isEspresso then
            local h = math.max(16, holder:GetHeight() or 22)
            local ch = h + 10
            local cw = math.max(9, math.min(18, ch * 0.44))
            local over = math.floor(cw * 0.56)
            entry.espressoCapL:ClearAllPoints()
            entry.espressoCapL:SetSize(cw, ch)
            entry.espressoCapL:SetPoint('LEFT', holder, 'LEFT', -over, 0)
            entry.espressoCapR:ClearAllPoints()
            entry.espressoCapR:SetSize(cw, ch)
            entry.espressoCapR:SetPoint('RIGHT', holder, 'RIGHT', over, 0)
        end
    end
    if entry.bar then
        local tex = resolveTexture()
        entry.bar:SetStatusBarTexture(tex)
    end
    local nr, ng, nb = rgbOf(CastBars:Setting('noInterruptColor'), 0.78, 0.25, 0.25)
    entry.shieldFill:SetVertexColor(nr, ng, nb)
    if holder.edgeShades then
        local w, h = holder:GetSize()
        local depth = math.max(2, math.min(6, (w > 0 and w or 200) * 0.2, (h > 0 and h or 20) * 0.3))
        for _, spec in ipairs(SHADE_SPECS) do
            local shade = holder.edgeShades[spec[1]]
            if shade then
                if spec[2] == 'VERTICAL' then shade:SetHeight(depth) else shade:SetWidth(depth) end
            end
        end
    end
end

local function paintBarColor(entry, r, g, b)
    entry.bar:SetStatusBarColor(r, g, b, 0.96)
    if CastBars:Setting('glow') then
        entry.glowFill:SetColorTexture(r, g, b, 0.34)
        entry.glowFill:Show()
    else
        entry.glowFill:Hide()
    end
end

local function stopAnimations(entry)
    entry.fading = nil
    entry.holdUntil = nil
    if entry.fadeGroup then entry.fadeGroup:Stop() end
    if entry.flashGroup then entry.flashGroup:Stop() end
    entry.flash:Hide()
    entry.holder:SetAlpha(1)
end

local function playFinishFlash(entry)
    if not CastBars:Setting('finishFlash') then return end
    if not entry.flashGroup then
        local group = entry.flash.CreateAnimationGroup and entry.flash:CreateAnimationGroup()
        local rise = group and group.CreateAnimation and group:CreateAnimation('Alpha')
        local fall = rise and group:CreateAnimation('Alpha')
        if fall and rise.SetFromAlpha and rise.SetOrder then
            rise:SetOrder(1); rise:SetDuration(0.09); rise:SetFromAlpha(0); rise:SetToAlpha(0.75)
            fall:SetOrder(2); fall:SetDuration(0.20); fall:SetFromAlpha(0.75); fall:SetToAlpha(0)
            group:SetScript('OnFinished', function() entry.flash:Hide() end)
            entry.flashGroup = group
        else
            entry.flashGroup = false
        end
    end
    if entry.flashGroup then
        entry.flashGroup:Stop()
        entry.flash:Show()
        entry.flashGroup:Play()
    end
end

local function startFadeOut(entry, delay)
    local fade = math.max(0, tonumber(CastBars:Setting('fadeTime')) or 0.35)
    delay = math.max(0, delay or 0)
    if fade <= 0 and delay <= 0 then
        entry.holder:Hide()
        return
    end
    if not entry.fadeGroup then
        local group = entry.holder.CreateAnimationGroup and entry.holder:CreateAnimationGroup()
        local step = group and group.CreateAnimation and group:CreateAnimation('Alpha')
        if step and step.SetFromAlpha and step.SetToAlpha and step.SetStartDelay then
            if group.SetToFinalAlpha then group:SetToFinalAlpha(true) end
            group.step = step
            group:SetScript('OnFinished', function()
                entry.fading = nil
                if not entry.active and not entry.preview then
                    entry.holder:Hide()
                    entry.holder:SetAlpha(1)
                end
            end)
            entry.fadeGroup = group
        else
            entry.fadeGroup = false
        end
    end
    if entry.fadeGroup then
        entry.fadeGroup:Stop()
        entry.fadeGroup.step:SetFromAlpha(entry.holder:GetAlpha() or 1)
        entry.fadeGroup.step:SetToAlpha(0)
        entry.fadeGroup.step:SetStartDelay(delay)
        entry.fadeGroup.step:SetDuration(math.max(0.05, fade))
        entry.fading = true
        entry.fadeGroup:Play()
    else
        entry.holdUntil = GetTime() + delay + fade
    end
end

local function effectiveIconSide(unit)
    local side = CastBars:Setting('iconSide') or 'auto'
    if side == 'hide' or side == 'left' or side == 'right' then return side end
    if unit == 'target' then return 'right' end
    return 'left'
end

local function applyBarLayout(entry)
    local unit = entry.unit
    local holder = entry.holder
    local width = math.max(100, math.floor(tonumber(CastBars:Setting(unit .. 'Width')) or CastBars.defaults[unit .. 'Width'] or 294))
    local height = math.max(14, math.floor(tonumber(CastBars:Setting(unit .. 'Height')) or CastBars.defaults[unit .. 'Height'] or 22))
    holder:SetSize(width, height)

    -- Inner padding leaves a subtle 2px recessed channel inside the forged-gold rim.
    local pad = 2
    local innerH = math.max(10, height - pad * 2)
    local gap = 3
    local side = effectiveIconSide(unit)
    local showIcon = side ~= 'hide'

    entry.iconHost:ClearAllPoints()
    entry.barHost:ClearAllPoints()
    if showIcon then
        entry.iconHost:SetSize(innerH, innerH)
        entry.iconHost:Show()
        if side == 'right' then
            entry.iconHost:SetPoint('TOPRIGHT', holder, 'TOPRIGHT', -pad, -pad)
            entry.barHost:SetPoint('TOPLEFT', holder, 'TOPLEFT', pad, -pad)
            entry.barHost:SetPoint('BOTTOMRIGHT', entry.iconHost, 'BOTTOMLEFT', -gap, 0)
        else
            entry.iconHost:SetPoint('TOPLEFT', holder, 'TOPLEFT', pad, -pad)
            entry.barHost:SetPoint('TOPLEFT', entry.iconHost, 'TOPRIGHT', gap, 0)
            entry.barHost:SetPoint('BOTTOMRIGHT', holder, 'BOTTOMRIGHT', -pad, pad)
        end
        entry.iconShield:ClearAllPoints()
        entry.iconShield:SetPoint('CENTER', entry.iconHost, 'CENTER', 0, 0)
        entry.iconShield:SetSize(innerH * 1.45, innerH * 1.45)
    else
        entry.iconHost:Hide()
        entry.barHost:SetPoint('TOPLEFT', holder, 'TOPLEFT', pad, -pad)
        entry.barHost:SetPoint('BOTTOMRIGHT', holder, 'BOTTOMRIGHT', -pad, pad)
    end

    local barW = math.max(40, width - pad * 2 - (showIcon and (innerH + gap) or 0))
    entry.barWidth = barW
    entry.barHeight = innerH

    local tex = resolveTexture()
    if entry.appliedTexture ~= tex then
        entry.bar:SetStatusBarTexture(tex)
        entry.appliedTexture = tex
    end
    local fill = entry.bar:GetStatusBarTexture()
    if fill then
        entry.shieldFill:ClearAllPoints()
        entry.shieldFill:SetAllPoints(fill)
        entry.sheen:ClearAllPoints()
        entry.sheen:SetPoint('TOPLEFT', fill, 'TOPLEFT', 0, 0)
        entry.sheen:SetPoint('TOPRIGHT', fill, 'TOPRIGHT', 0, 0)
        entry.sheen:SetHeight(math.max(4, math.floor(innerH * 0.45)))
        entry.spark:ClearAllPoints()
        entry.spark:SetPoint('CENTER', fill, 'RIGHT', 0, 0)
    end
    entry.sheen:SetShown(CastBars:Setting('sheen') ~= false)
    entry.spark:SetSize(16, math.max(14, innerH * 2.1))
    if not CastBars:Setting('spark') then entry.spark:Hide() end

    -- Typography sized to stay crisp inside the bar track.
    local fontPath = resolveFont()
    local baseSize = tonumber(CastBars:Setting('fontSize')) or 11
    local fitSize = math.max(8, math.min(baseSize, innerH - 4))
    entry.text:SetFont(fontPath, fitSize, 'OUTLINE')
    entry.text:SetShadowColor(0, 0, 0, 0.85)
    entry.text:SetShadowOffset(1, -1)
    entry.time:SetFont(fontPath, math.max(8, fitSize - 0.5), 'OUTLINE')
    entry.time:SetShadowColor(0, 0, 0, 0.85)
    entry.time:SetShadowOffset(1, -1)

    local showTime = CastBars:Setting('timeFormat') ~= 'none'
    entry.time:SetShown(showTime)
    entry.text:ClearAllPoints()
    entry.time:ClearAllPoints()
    entry.time:SetPoint('RIGHT', entry.overlay, 'RIGHT', -6, 0)
    entry.text:SetPoint('LEFT', entry.overlay, 'LEFT', 6, 0)
    if showTime then
        entry.text:SetPoint('RIGHT', entry.time, 'LEFT', -6, 0)
    else
        entry.text:SetPoint('RIGHT', entry.overlay, 'RIGHT', -6, 0)
    end

    if entry.iconBorder and entry.iconBorder.SetFrameLevel then
        entry.iconBorder:SetFrameLevel(entry.iconHost:GetFrameLevel() + 1)
    end
    if entry.barBorder and entry.barBorder.SetFrameLevel then
        entry.barBorder:SetFrameLevel(entry.bar:GetFrameLevel() + 1)
    end

    paintHolderTheme(entry)
end

local function defaultPlace(entry)
    local holder = entry.holder
    local unit = entry.unit
    holder:SetScale(1)
    holder:ClearAllPoints()
    if unit == 'player' then
        holder:SetPoint('BOTTOM', UIParent, 'BOTTOM', 0, 147)
    elseif unit == 'target' then
        local playerBar = CastBars:GetFrame('player')
        if playerBar then
            holder:SetPoint('BOTTOM', playerBar, 'TOP', 0, 12)
        else
            holder:SetPoint('BOTTOM', UIParent, 'BOTTOM', 0, 185)
        end
    elseif unit == 'focus' then
        local focusFrame = _G.SquanchOnUF_Focus
        if focusFrame then
            holder:SetPoint('TOP', focusFrame, 'BOTTOM', 0, -10)
        else
            local targetBar = CastBars:GetFrame('target')
            if targetBar then holder:SetPoint('BOTTOM', targetBar, 'TOP', 0, 12)
            else holder:SetPoint('CENTER', UIParent, 'CENTER', 0, -180) end
        end
    end
end

-- Castbar runtime logic -------------------------------------------------------
local function updateSafeZone(entry)
    local safe = entry.safeZone
    if not safe then return end
    if entry.unit ~= 'player' or not CastBars:Setting('latency') or not safeNum(entry.maxDur) or entry.maxDur <= 0 then
        safe:Hide()
        return
    end
    local _, _, _, worldPing = GetNetStats()
    if not safeNum(worldPing) or worldPing <= 0 then
        safe:Hide()
        return
    end
    local ratio = math.min(0.45, (worldPing * 0.001) / entry.maxDur)
    local barW = entry.bar:GetWidth()
    if not safeNum(barW) or barW <= 0 then barW = entry.barWidth or 240 end
    safe:ClearAllPoints()
    safe:SetPoint('TOP', entry.bar, 'TOP', 0, 0)
    safe:SetPoint('BOTTOM', entry.bar, 'BOTTOM', 0, 0)
    if entry.channeling then
        safe:SetPoint('LEFT', entry.bar, 'LEFT', 0, 0)
    else
        safe:SetPoint('RIGHT', entry.bar, 'RIGHT', 0, 0)
    end
    safe:SetWidth(math.max(1, barW * ratio))
    safe:Show()
end

local function formatTime(entry, remaining)
    local mode = CastBars:Setting('timeFormat') or 'remaining'
    if mode == 'none' then
        entry.time:SetText('')
        return
    end
    if not public(remaining) then
        pcall(entry.time.SetFormattedText, entry.time, '%.1f', remaining)
        return
    end
    if type(remaining) ~= 'number' then
        entry.time:SetText('')
        return
    end
    local rem = math.max(0, remaining)
    if mode == 'both' and safeNum(entry.maxDur) and entry.maxDur > 0 then
        entry.time:SetFormattedText('%.1f / %.1f', rem, entry.maxDur)
    elseif mode == 'elapsed' and safeNum(entry.maxDur) and entry.maxDur > 0 then
        entry.time:SetFormattedText('%.1f', math.max(0, entry.maxDur - rem))
    else
        entry.time:SetFormattedText('%.1f', rem)
    end
end

local function finishCast(entry, failed, label, interruptedBy)
    if not entry.active then return end
    entry.active = false
    entry.casting = false
    entry.channeling = false
    entry.empowering = false
    entry.manual = false
    entry.castID = nil
    entry.spark:Hide()
    entry.safeZone:Hide()
    entry.shieldFill:SetAlpha(0)
    entry.iconShield:SetAlpha(0)
    entry.bar:SetMinMaxValues(0, 1)
    entry.bar:SetValue(1)

    if failed then
        local r, g, b = rgbOf(CastBars:Setting('interruptedColor'), 0.82, 0.18, 0.18)
        paintBarColor(entry, r, g, b)
        local text = label or INTERRUPTED_TEXT
        if public(interruptedBy) and type(interruptedBy) == 'string' and _G.GetPlayerInfoByGUID then
            local ok, _, class, _, _, _, name = pcall(GetPlayerInfoByGUID, interruptedBy)
            if ok and public(name) and type(name) == 'string' and name ~= '' then
                local c = public(class) and class and RAID_CLASS_COLORS and RAID_CLASS_COLORS[class]
                if c and safeNum(c.r) and safeNum(c.g) and safeNum(c.b) then
                    name = string.format('|cff%02x%02x%02x%s|r',
                        math.floor(c.r * 255 + 0.5), math.floor(c.g * 255 + 0.5), math.floor(c.b * 255 + 0.5), name)
                end
                text = text .. ' [' .. name .. ']'
            end
        end
        entry.text:SetText(text)
        entry.time:SetText('')
        startFadeOut(entry, tonumber(CastBars:Setting('holdInterrupted')) or 0.70)
    else
        local r, g, b = rgbOf(CastBars:Setting('finishedColor'), 0.96, 0.82, 0.42)
        paintBarColor(entry, r, g, b)
        entry.time:SetText('')
        playFinishFlash(entry)
        startFadeOut(entry, 0)
    end
end

local function clearCastImmediate(entry)
    stopAnimations(entry)
    entry.active = false
    entry.casting = false
    entry.channeling = false
    entry.empowering = false
    entry.manual = false
    entry.castID = nil
    entry.maxDur = nil
    entry.shieldFill:SetAlpha(0)
    entry.iconShield:SetAlpha(0)
    entry.spark:Hide()
    entry.safeZone:Hide()
    if not entry.preview then
        entry.holder:Hide()
    end
end

local function beginCast(entry, forced)
    local unit = entry.unit
    if not CastBars:UnitEnabled(unit) then
        clearCastImmediate(entry)
        return
    end
    local name, text, texture, startTime, endTime, isTradeSkill, notInterruptible, spellID, barID, channeling, empowering, manual
    if forced then
        name, text, texture = forced.name, forced.text or forced.name, forced.texture
        startTime, endTime = forced.startTime, forced.endTime
        notInterruptible = forced.notInterruptible or false
        spellID, barID = forced.spellID, forced.castID
        channeling, empowering, manual = forced.channeling or false, false, true
    else
        local castID
        name, text, texture, startTime, endTime, isTradeSkill, castID, notInterruptible, spellID, barID = UnitCastingInfo(unit)
        barID = barID ~= nil and barID or castID
        channeling, empowering = false, false
        if public(name) and not name then
            local cID
            name, text, texture, startTime, endTime, isTradeSkill, notInterruptible, spellID, empowering, _, cID = UnitChannelInfo(unit)
            barID = cID
            channeling = not empowering
        end
        if public(name) and not name then
            clearCastImmediate(entry)
            return
        end
    end

    entry.preview = nil
    stopAnimations(entry)
    entry.active = true
    entry.casting = not channeling
    entry.channeling = channeling
    entry.empowering = empowering and true or false
    entry.castID = barID
    entry.spellID = spellID
    entry.notInterruptible = notInterruptible
    entry.manual = false
    entry.maxDur = nil
    entry.startSec = nil
    entry.endSec = nil

    if safeNum(startTime) and safeNum(endTime) then
        local sSec, eSec = startTime * 0.001, endTime * 0.001
        if entry.empowering and _G.GetUnitEmpowerHoldAtMaxTime then
            local ok, hold = pcall(GetUnitEmpowerHoldAtMaxTime, unit)
            if ok and safeNum(hold) then eSec = eSec + hold * 0.001 end
        end
        entry.startSec = sSec
        entry.endSec = eSec
        entry.maxDur = math.max(0.05, eSec - sSec)
    end

    local usedTimer = false
    if not manual and entry.bar.SetTimerDuration then
        local durObj
        if entry.empowering and _G.UnitEmpoweredChannelDuration then
            durObj = UnitEmpoweredChannelDuration(unit)
        elseif entry.channeling and _G.UnitChannelDuration then
            durObj = UnitChannelDuration(unit)
        elseif _G.UnitCastingDuration then
            durObj = UnitCastingDuration(unit)
        end
        if durObj then
            local dirEnum = Enum and Enum.StatusBarTimerDirection
            local interpEnum = Enum and Enum.StatusBarInterpolation
            local dir = entry.channeling and (dirEnum and dirEnum.RemainingTime) or (dirEnum and dirEnum.ElapsedTime)
            local interp = interpEnum and interpEnum.Immediate
            local ok = pcall(entry.bar.SetTimerDuration, entry.bar, durObj, interp, dir)
            if ok then usedTimer = true end
        end
    end

    if not usedTimer then
        entry.manual = true
        local maxDur = entry.maxDur or 1.5
        entry.maxDur = maxDur
        if not entry.startSec then
            entry.startSec = GetTime()
            entry.endSec = entry.startSec + maxDur
        end
        entry.bar:SetMinMaxValues(0, maxDur)
        local now = GetTime()
        local val = entry.channeling and math.max(0, entry.endSec - now) or math.max(0, now - entry.startSec)
        entry.bar:SetValue(val)
    end

    entry.icon:SetTexture(texture or FALLBACK_ICON)
    entry.text:SetText(text or name or '')
    entry.time:SetText('')

    local r, g, b = resolveUnitColor(unit, entry.channeling)
    paintBarColor(entry, r, g, b)
    setAlphaFromBool(entry.shieldFill, notInterruptible, 0.92)
    setAlphaFromBool(entry.iconShield, notInterruptible, 1)
    entry.spark:SetShown(CastBars:Setting('spark') ~= false)
    updateSafeZone(entry)
    entry.holder:Show()
end

local function onBarUpdate(self, elapsed)
    local entry = self._entry
    if not entry then return end

    if entry.preview then
        if entry.preview.animated then
            local p = entry.preview
            p.elapsed = p.elapsed + elapsed
            if p.elapsed >= p.duration then
                entry.preview = nil
                finishCast(entry, p.failAtEnd, p.failAtEnd and INTERRUPTED_TEXT or nil)
                return
            end
            entry.bar:SetMinMaxValues(0, p.duration)
            local val = p.channeling and (p.duration - p.elapsed) or p.elapsed
            entry.bar:SetValue(val)
            formatTime(entry, p.duration - p.elapsed)
            if p.lockAt and not p.locked and p.elapsed >= p.lockAt then
                p.locked = true
                setAlphaFromBool(entry.shieldFill, true, 0.92)
                setAlphaFromBool(entry.iconShield, true, 1)
            end
        end
        return
    end

    if entry.holdUntil then
        if GetTime() >= entry.holdUntil then
            entry.holdUntil = nil
            entry.holder:Hide()
            entry.holder:SetAlpha(1)
        end
        return
    end

    if not entry.active then return end

    if entry.manual then
        local now = GetTime()
        local remaining = math.max(0, (entry.endSec or now) - now)
        local val = entry.channeling and remaining or math.max(0, now - (entry.startSec or now))
        entry.bar:SetValue(val)
        formatTime(entry, remaining)
        if remaining <= 0 then
            finishCast(entry, false)
        end
        return
    end

    entry.clock = (entry.clock or 0) + elapsed
    if entry.clock < 0.05 then return end
    entry.clock = 0
    local durObj = entry.bar.GetTimerDuration and entry.bar:GetTimerDuration()
    if durObj and durObj.GetRemainingDuration then
        local ok, left = pcall(durObj.GetRemainingDuration, durObj)
        if ok then formatTime(entry, left) end
    elseif safeNum(entry.endSec) then
        formatTime(entry, math.max(0, entry.endSec - GetTime()))
    end
end

-- Frame construction ----------------------------------------------------------
local function createCastBar(spec)
    local unit = spec.key
    local holder = CreateFrame('Frame', spec.frameName, UIParent)
    holder:SetFrameStrata('MEDIUM')
    holder:SetFrameLevel(12)
    holder:EnableMouse(false)
    holder:SetClampedToScreen(true)

    local panel = ns.DarkSkin and ns.DarkSkin:Panel(holder, 'compact', 0) or nil
    if panel then panel.noCornerHardware = true end

    local bg = holder:CreateTexture(nil, 'BACKGROUND', nil, -7)
    bg:SetAllPoints(holder)

    local glowFill = holder:CreateTexture(nil, 'BACKGROUND', nil, -6)
    glowFill:SetAllPoints(bg)
    glowFill:Hide()

    holder.edgeShades = {}
    for _, s in ipairs(SHADE_SPECS) do
        local shade = holder:CreateTexture(nil, 'BACKGROUND', nil, -5)
        shade:SetTexture(WHITE)
        if shade.SetGradient and _G.CreateColor then
            shade:SetGradient(s[2], CreateColor(0, 0, 0, s[5]), CreateColor(0, 0, 0, s[6]))
        else
            shade:SetColorTexture(0, 0, 0, 0.25)
        end
        shade:SetPoint(s[3], bg, s[3])
        shade:SetPoint(s[4], bg, s[4])
        holder.edgeShades[s[1]] = shade
    end

    local iconHost = CreateFrame('Frame', nil, holder)
    iconHost:EnableMouse(false)
    iconHost:SetFrameLevel(holder:GetFrameLevel() + 1)
    local iconBg = iconHost:CreateTexture(nil, 'BACKGROUND')
    iconBg:SetAllPoints(iconHost)
    local icon = iconHost:CreateTexture(nil, 'ARTWORK')
    icon:SetAllPoints(iconHost)
    icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    local iconBorder = ns.DarkSkin and ns.DarkSkin.SmallBorder and ns.DarkSkin:SmallBorder(iconHost) or nil
    local espressoIconRim = nil
    if ns.DarkSkin and ns.DarkSkin.ESPRESSO_ICON_RIM then
        espressoIconRim = iconHost:CreateTexture(nil, 'OVERLAY', nil, 2)
        espressoIconRim:SetTexture(ns.DarkSkin.ESPRESSO_ICON_RIM)
        espressoIconRim:SetSnapToPixelGrid(false); espressoIconRim:SetTexelSnappingBias(0)
        espressoIconRim:SetPoint('TOPLEFT', iconHost, 'TOPLEFT', -1, 1)
        espressoIconRim:SetPoint('BOTTOMRIGHT', iconHost, 'BOTTOMRIGHT', 1, -1)
        espressoIconRim:Hide()
    end
    local espressoCapL, espressoCapR = nil, nil
    if ns.DarkSkin and ns.DarkSkin.ESPRESSO_CRADLE_L then
        espressoCapL = holder:CreateTexture(nil, 'OVERLAY', nil, 5)
        espressoCapL:SetTexture(ns.DarkSkin.ESPRESSO_CRADLE_L)
        espressoCapL:SetSnapToPixelGrid(false); espressoCapL:SetTexelSnappingBias(0)
        espressoCapL:Hide()
        espressoCapR = holder:CreateTexture(nil, 'OVERLAY', nil, 5)
        espressoCapR:SetTexture(ns.DarkSkin.ESPRESSO_CRADLE_R)
        espressoCapR:SetSnapToPixelGrid(false); espressoCapR:SetTexelSnappingBias(0)
        espressoCapR:Hide()
    end
    local iconShield = iconHost:CreateTexture(nil, 'OVERLAY', nil, 4)
    iconShield:SetTexture(SHIELD_TEX)
    iconShield:SetAlpha(0)

    local barHost = CreateFrame('Frame', nil, holder)
    barHost:EnableMouse(false)
    barHost:SetFrameLevel(holder:GetFrameLevel() + 1)
    local trackBg = barHost:CreateTexture(nil, 'BACKGROUND')
    trackBg:SetAllPoints(barHost)

    local bar = CreateFrame('StatusBar', nil, barHost)
    bar:SetAllPoints(barHost)
    bar:SetFrameLevel(barHost:GetFrameLevel() + 1)
    bar:SetMinMaxValues(0, 1)
    bar:SetValue(0)
    bar:EnableMouse(false)

    local shieldFill = bar:CreateTexture(nil, 'ARTWORK', nil, 1)
    shieldFill:SetTexture(WHITE)
    shieldFill:SetAlpha(0)

    local sheen = bar:CreateTexture(nil, 'ARTWORK', nil, 2)
    sheen:SetTexture(WHITE)
    if sheen.SetGradient and _G.CreateColor then
        sheen:SetGradient('VERTICAL', CreateColor(1, 1, 1, 0), CreateColor(1, 1, 1, 0.16))
    else
        sheen:SetColorTexture(1, 1, 1, 0.10)
    end

    local safeZone = bar:CreateTexture(nil, 'ARTWORK', nil, 3)
    safeZone:SetColorTexture(0.82, 0.14, 0.14, 0.42)
    safeZone:Hide()

    local barBorder = ns.DarkSkin and ns.DarkSkin.SmallBorder and ns.DarkSkin:SmallBorder(barHost) or nil

    local overlay = CreateFrame('Frame', nil, barHost)
    overlay:SetAllPoints(barHost)
    overlay:SetFrameLevel(bar:GetFrameLevel() + 3)
    overlay:EnableMouse(false)

    local spark = overlay:CreateTexture(nil, 'OVERLAY', nil, 2)
    spark:SetTexture(SPARK_TEX)
    spark:SetBlendMode('ADD')
    spark:Hide()

    local flash = overlay:CreateTexture(nil, 'OVERLAY', nil, 5)
    flash:SetAllPoints(overlay)
    flash:SetColorTexture(1, 0.96, 0.78, 1)
    flash:SetBlendMode('ADD')
    flash:Hide()

    local text = overlay:CreateFontString(nil, 'OVERLAY', nil, 6)
    text:SetJustifyH('LEFT')
    text:SetJustifyV('MIDDLE')
    text:SetWordWrap(false)
    if text.SetNonSpaceWrap then text:SetNonSpaceWrap(false) end

    local time = overlay:CreateFontString(nil, 'OVERLAY', nil, 6)
    time:SetJustifyH('RIGHT')
    time:SetJustifyV('MIDDLE')
    time:SetWordWrap(false)

    local entry = {
        unit = unit,
        spec = spec,
        holder = holder,
        panel = panel,
        bg = bg,
        glowFill = glowFill,
        iconHost = iconHost,
        iconBg = iconBg,
        iconBorder = iconBorder,
        espressoIconRim = espressoIconRim,
        espressoCapL = espressoCapL,
        espressoCapR = espressoCapR,
        icon = icon,
        iconBorder = iconBorder,
        iconShield = iconShield,
        barHost = barHost,
        trackBg = trackBg,
        bar = bar,
        barBorder = barBorder,
        shieldFill = shieldFill,
        sheen = sheen,
        safeZone = safeZone,
        overlay = overlay,
        spark = spark,
        flash = flash,
        text = text,
        time = time,
    }
    holder._entry = entry
    holder:SetScript('OnUpdate', onBarUpdate)
    holder:Hide()

    CastBars.bars[unit] = entry
    applyBarLayout(entry)
    defaultPlace(entry)
    return entry
end

-- Blizzard castbar suppression ------------------------------------------------
function CastBars:SyncBlizzard()
    local blizz = _G.PlayerCastingBarFrame or _G.CastingBarFrame
    if not blizz then return end
    if not self:OwnsBlizzardPlayer() then return end
    if InCombatLockdown() then
        self.pendingBlizzard = true
        return
    end
    self.pendingBlizzard = false
    if blizz.UnregisterAllEvents then blizz:UnregisterAllEvents() end
    blizz:Hide()
    blizz:SetAlpha(0)
    if blizz.EnableMouse then blizz:EnableMouse(false) end
    self.blizzardSuppressed = true
    if not self.blizzardHooked then
        self.blizzardHooked = true
        hooksecurefunc(blizz, 'Show', function(frame)
            if CastBars:OwnsBlizzardPlayer() then
                frame:Hide()
                frame:SetAlpha(0)
            end
        end)
    end
end

-- Public API: Apply, Layout, Preview, Reset -----------------------------------
function CastBars:ApplyLayout()
    if InCombatLockdown() then
        self.pendingLayout = true
        return
    end
    self.pendingLayout = false
    for _, spec in ipairs(UNITS) do
        local entry = self.bars[spec.key]
        if entry then
            applyBarLayout(entry)
            defaultPlace(entry)
            if ns.LayoutTargets and ns.LayoutTargets.ApplyScale then
                ns.LayoutTargets:ApplyScale(spec.layoutId, entry.holder)
            end
        end
    end
end

function CastBars:Apply()
    self:SyncBlizzard()
    for _, spec in ipairs(UNITS) do
        local entry = self.bars[spec.key]
        if entry then
            applyBarLayout(entry)
            if not self:UnitEnabled(spec.key) then
                clearCastImmediate(entry)
            elseif entry.active then
                local r, g, b = resolveUnitColor(spec.key, entry.channeling)
                paintBarColor(entry, r, g, b)
                entry.spark:SetShown(self:Setting('spark') ~= false)
                updateSafeZone(entry)
            end
        end
    end
    if not InCombatLockdown() then
        self:ApplyLayout()
        if ns.UnitFrames and ns.UnitFrames.Initialized and ns.UnitFrames.Update_AllFrames then
            ns.UnitFrames:Update_AllFrames()
        end
    else
        self.pendingLayout = true
    end
end

function CastBars:ResetPositions()
    if InCombatLockdown() then return false, 'Cannot reset cast bar positions in combat.' end
    if ns.LayoutEditor and ns.LayoutEditor.Store then
        for _, spec in ipairs(UNITS) do
            ns.LayoutEditor:Store(spec.layoutId, nil)
        end
    end
    for _, spec in ipairs(UNITS) do
        local entry = self.bars[spec.key]
        if entry then defaultPlace(entry) end
    end
    return true
end

function CastBars:ShowStaticPreview()
    self.previewActive = true
    local samples = {
        player = { name = 'Aimed Shot',  icon = 135130, pct = 0.68, time = '1.0', locked = false },
        target = { name = 'Shadow Bolt', icon = 136197, pct = 0.54, time = '1.4', locked = true  },
        focus  = { name = 'Polymorph',   icon = 136071, pct = 0.42, time = '1.1', locked = false },
    }
    for _, spec in ipairs(UNITS) do
        local entry = self.bars[spec.key]
        local sample = samples[spec.key]
        if entry and sample and self:UnitEnabled(spec.key) then
            stopAnimations(entry)
            entry.active = false
            entry.preview = { animated = false }
            entry.bar:SetMinMaxValues(0, 1)
            entry.bar:SetValue(sample.pct)
            entry.icon:SetTexture(sample.icon or FALLBACK_ICON)
            entry.text:SetText(sample.name)
            entry.time:SetText(sample.time)
            local r, g, b = resolveUnitColor(spec.key, false)
            paintBarColor(entry, r, g, b)
            setAlphaFromBool(entry.shieldFill, sample.locked, 0.92)
            setAlphaFromBool(entry.iconShield, sample.locked, 1)
            entry.spark:SetShown(self:Setting('spark') ~= false)
            entry.safeZone:Hide()
            entry.holder:Show()
        end
    end
end

function CastBars:ClearPreview()
    self.previewActive = false
    for _, spec in ipairs(UNITS) do
        local entry = self.bars[spec.key]
        if entry and entry.preview then
            entry.preview = nil
            clearCastImmediate(entry)
        end
    end
end

function CastBars:Test()
    local samples = {
        player = { name = 'Aimed Shot',  icon = 135130, duration = 2.5, channeling = false, lockAt = nil, failAtEnd = false },
        target = { name = 'Shadow Bolt', icon = 136197, duration = 2.4, channeling = false, lockAt = 1.2, failAtEnd = false },
        focus  = { name = 'Polymorph',   icon = 136071, duration = 2.0, channeling = false, lockAt = nil, failAtEnd = true  },
    }
    for _, spec in ipairs(UNITS) do
        local entry = self.bars[spec.key]
        local s = samples[spec.key]
        if entry and s and self:UnitEnabled(spec.key) then
            stopAnimations(entry)
            entry.active = true
            entry.casting = not s.channeling
            entry.channeling = s.channeling
            entry.maxDur = s.duration
            entry.preview = {
                animated = true, elapsed = 0, duration = s.duration,
                channeling = s.channeling, lockAt = s.lockAt, failAtEnd = s.failAtEnd,
            }
            entry.bar:SetMinMaxValues(0, s.duration)
            entry.bar:SetValue(0)
            entry.icon:SetTexture(s.icon or FALLBACK_ICON)
            entry.text:SetText(s.name)
            formatTime(entry, s.duration)
            local r, g, b = resolveUnitColor(spec.key, s.channeling)
            paintBarColor(entry, r, g, b)
            setAlphaFromBool(entry.shieldFill, false, 0.92)
            setAlphaFromBool(entry.iconShield, false, 1)
            entry.spark:SetShown(self:Setting('spark') ~= false)
            updateSafeZone(entry)
            entry.holder:Show()
        end
    end
end

-- Event handling --------------------------------------------------------------
local function handleCastEvent(event, unit, ...)
    local entry = CastBars.bars[unit]
    if not entry then return end

    if event == 'UNIT_SPELLCAST_START' or event == 'UNIT_SPELLCAST_CHANNEL_START'
        or event == 'UNIT_SPELLCAST_EMPOWER_START' then
        beginCast(entry)
    elseif event == 'UNIT_SPELLCAST_DELAYED' or event == 'UNIT_SPELLCAST_CHANNEL_UPDATE'
        or event == 'UNIT_SPELLCAST_EMPOWER_UPDATE' then
        if entry.active then beginCast(entry) end
    elseif event == 'UNIT_SPELLCAST_STOP' or event == 'UNIT_SPELLCAST_CHANNEL_STOP'
        or event == 'UNIT_SPELLCAST_EMPOWER_STOP' then
        local interruptedBy
        if event == 'UNIT_SPELLCAST_EMPOWER_STOP' then
            interruptedBy = select(4, ...)
        elseif event == 'UNIT_SPELLCAST_CHANNEL_STOP' then
            interruptedBy = select(3, ...)
        end
        if interruptedBy then
            finishCast(entry, true, INTERRUPTED_TEXT, interruptedBy)
        else
            finishCast(entry, false)
        end
    elseif event == 'UNIT_SPELLCAST_SUCCEEDED' then
        local castGUID = ...
        if entry.active and entry.manual and entry.castID and entry.castID == castGUID then
            finishCast(entry, false)
        end
    elseif event == 'UNIT_SPELLCAST_INTERRUPTED' or event == 'UNIT_SPELLCAST_FAILED' then
        if not entry.active then return end
        local interruptedBy, castID
        if event == 'UNIT_SPELLCAST_INTERRUPTED' then
            interruptedBy, castID = select(3, ...)
        else
            castID = select(3, ...)
        end
        if entry.castID ~= nil and public(entry.castID) and public(castID)
            and entry.castID ~= castID then
            return
        end
        finishCast(entry, true, event == 'UNIT_SPELLCAST_FAILED' and FAILED_TEXT or INTERRUPTED_TEXT, interruptedBy)
    elseif event == 'UNIT_SPELLCAST_INTERRUPTIBLE' or event == 'UNIT_SPELLCAST_NOT_INTERRUPTIBLE' then
        if not entry.active then return end
        local locked = event == 'UNIT_SPELLCAST_NOT_INTERRUPTIBLE'
        entry.notInterruptible = locked
        setAlphaFromBool(entry.shieldFill, locked, 0.92)
        setAlphaFromBool(entry.iconShield, locked, 1)
    elseif event == 'UNIT_SPELLCAST_SENT' then
        local _, castGUID, spellID = ...
        local baseTime = public(spellID) and SPECIAL_CAST[spellID]
        if not baseTime or unit ~= 'player' then return end
        local name, texture, castDuration
        if _G.C_Spell and C_Spell.GetSpellInfo then
            local info = C_Spell.GetSpellInfo(spellID)
            if info then name, texture, castDuration = info.name, info.iconID, info.castTime end
        elseif _G.GetSpellInfo then
            name, _, texture, castDuration = GetSpellInfo(spellID)
        end
        if not name then return end
        local durMs = (safeNum(castDuration) and castDuration > 0) and castDuration or baseTime
        durMs = durMs * specialSpeedModifier(unit)
        local nowMs = GetTime() * 1000
        beginCast(entry, {
            name = name, text = name, texture = texture or FALLBACK_ICON,
            startTime = nowMs, endTime = nowMs + durMs,
            spellID = spellID, castID = castGUID, notInterruptible = false,
        })
    end
end

local function hookEditor()
    if CastBars.layoutHooked or not ns.LayoutEditor then return end
    CastBars.layoutHooked = true
    if type(ns.LayoutEditor.Open) == 'function' then
        hooksecurefunc(ns.LayoutEditor, 'Open', function()
            if ns.LayoutEditor.active then
                CastBars:ShowStaticPreview()
                if ns.LayoutEditor.Refresh then ns.LayoutEditor:Refresh() end
            end
        end)
    end
    if type(ns.LayoutEditor.Close) == 'function' then
        hooksecurefunc(ns.LayoutEditor, 'Close', function() CastBars:ClearPreview() end)
    end
end

local function hookTheme()
    if CastBars.themeHooked or not (ns.DarkSkin and type(ns.DarkSkin.OnTheme) == 'function') then return end
    CastBars.themeHooked = true
    ns.DarkSkin:OnTheme(function()
        for _, spec in ipairs(UNITS) do
            local entry = CastBars.bars[spec.key]
            if entry then
                paintHolderTheme(entry)
                if entry.active or entry.preview then
                    local r, g, b = resolveUnitColor(spec.key, entry.channeling)
                    paintBarColor(entry, r, g, b)
                end
            end
        end
    end)
end

function CastBars:Initialize()
    if self.initialized then return end
    self.initialized = true
    for _, spec in ipairs(UNITS) do createCastBar(spec) end
    self:SyncBlizzard()
    hookEditor()
    hookTheme()
    self:ApplyLayout()
end

local events = CreateFrame('Frame')
local GLOBAL_EVENTS = {
    'PLAYER_LOGIN', 'PLAYER_ENTERING_WORLD', 'PLAYER_REGEN_ENABLED',
    'PLAYER_TARGET_CHANGED', 'PLAYER_FOCUS_CHANGED',
    'UNIT_SPELLCAST_START', 'UNIT_SPELLCAST_STOP', 'UNIT_SPELLCAST_DELAYED',
    'UNIT_SPELLCAST_FAILED', 'UNIT_SPELLCAST_INTERRUPTED',
    'UNIT_SPELLCAST_INTERRUPTIBLE', 'UNIT_SPELLCAST_NOT_INTERRUPTIBLE',
    'UNIT_SPELLCAST_CHANNEL_START', 'UNIT_SPELLCAST_CHANNEL_STOP', 'UNIT_SPELLCAST_CHANNEL_UPDATE',
    'UNIT_SPELLCAST_SUCCEEDED', 'UNIT_SPELLCAST_SENT',
    'UNIT_SPELLCAST_EMPOWER_START', 'UNIT_SPELLCAST_EMPOWER_STOP', 'UNIT_SPELLCAST_EMPOWER_UPDATE',
}
for _, ev in ipairs(GLOBAL_EVENTS) do pcall(events.RegisterEvent, events, ev) end
events:SetScript('OnEvent', function(_, event, ...)
    if event == 'PLAYER_LOGIN' then
        CastBars:Initialize()
        return
    elseif event == 'PLAYER_ENTERING_WORLD' then
        if not CastBars.initialized then CastBars:Initialize() end
        CastBars:SyncBlizzard()
        for _, spec in ipairs(UNITS) do
            local entry = CastBars.bars[spec.key]
            if entry then beginCast(entry) end
        end
        return
    elseif event == 'PLAYER_REGEN_ENABLED' then
        if CastBars.pendingBlizzard then CastBars:SyncBlizzard() end
        if CastBars.pendingLayout then CastBars:ApplyLayout() end
        return
    elseif event == 'PLAYER_TARGET_CHANGED' then
        local entry = CastBars.bars.target
        if entry then beginCast(entry) end
        return
    elseif event == 'PLAYER_FOCUS_CHANGED' then
        local entry = CastBars.bars.focus
        if entry then beginCast(entry) end
        return
    end
    handleCastEvent(event, ...)
end)

SLASH_SQUANCHERCAST1 = '/sqcast'
SlashCmdList.SQUANCHERCAST = function(msg)
    local cmd = tostring(msg or ''):lower():match('^%s*(.-)%s*$')
    if cmd == '' or cmd == 'test' or cmd == 'demo' then
        CastBars:Test()
    elseif cmd == 'reset' then
        local ok, err = CastBars:ResetPositions()
        if ok then print('|cffd4af37Squanch-On Cast Bars:|r positions reset.')
        else print('|cffd4af37Squanch-On Cast Bars:|r ' .. tostring(err)) end
    elseif cmd == 'options' or cmd == 'opt' or cmd == 'config' then
        if ns.OpenOptions then ns:OpenOptions('castbars') end
    else
        print('|cffd4af37Squanch-On Cast Bars:|r /sqcast test | reset | options')
    end
end
