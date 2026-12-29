-- SPDX-License-Identifier: MIT
-- The player frame steps aside when there is nothing to read on it: out of
-- combat, at full health and power, with no target and no cast. Alpha only, so
-- it is safe in combat and the frame stays where it is for the layout editor.
local _, ns = ...
local Fade = { shown = true }
ns.PlayerIdleFade = Fade

local function setting()
    return not ns.db or ns.db.playerIdleHide ~= false
end
local function secret(value) return issecretvalue and issecretvalue(value) end
local function full(current, maximum)
    if secret(current) or secret(maximum) then return false end
    return type(current) == 'number' and type(maximum) == 'number' and current >= maximum
end
-- Health may be a secret value to addon code, so "full" is never compared in
-- Lua: the client evaluates a step curve (anything below full -> 1, full -> 0)
-- and the result goes straight into SetAlpha.
local curve
local function healthAlpha()
    if not (C_CurveUtil and C_CurveUtil.CreateCurve and UnitHealthPercent and Enum and Enum.LuaCurveType) then return nil end
    if not curve then
        curve = C_CurveUtil.CreateCurve()
        curve:SetType(Enum.LuaCurveType.Step)
        curve:AddPoint(0, 1)
        curve:AddPoint(0.9995, 0)
    end
    local ok, alpha = pcall(UnitHealthPercent, 'player', true, curve)
    if ok then return alpha end
end
local function explorerOwns()
    return ns.ExplorerMode and ns.ExplorerMode:OwnsPlayerFrame() and true or false
end
-- Everything except health: true when the frame may step aside.
local function quiet()
    if explorerOwns() then return false end
    if not setting() then return false end
    if InCombatLockdown() or UnitAffectingCombat('player') then return false end
    if UnitExists('target') or UnitIsDeadOrGhost('player') then return false end
    if UnitCastingInfo and UnitCastingInfo('player') or UnitChannelInfo and UnitChannelInfo('player') then return false end
    if ns.LayoutEditor and ns.LayoutEditor.active then return false end
    return true
end

-- The 3D portrait cannot take a secret alpha, so when health is a secret value
-- it follows the frame's fade via a vertical hidden StatusBar extending 4000u
-- below the portrait box: value 1 puts the model's top flush with the box;
-- value 0 slides the entire fixed-size model 4000u off the bottom of the screen
-- (never crushing it to 0-width on screen, which can leave a 1px D3D12 sliver).
-- When health/alpha is readable (non-secret), the model is hidden directly too.
local OFF_SCREEN = 4000
local gate, wrapped, sizeHooked
local function syncModelHeight(frame, model)
    local inset = ns.UnitFrames and ns.UnitFrames.BORDER or 1
    local spacing = ns.UnitFrames and ns.UnitFrames.SPACING or 0
    local h = (model.backdrop and model.backdrop:GetHeight() or 0) - 2 * inset
    if h <= 1 then
        h = (frame.UNIT_HEIGHT or frame:GetHeight() or 0) - 2 * (inset + spacing)
    end
    if h > 1 then model:SetHeight(h) end
end
local function tie(frame)
    local model = frame.PortraitModel
    if not model or frame.Portrait ~= model or not model.backdrop then return nil end
    if not gate then
        gate = CreateFrame('StatusBar', nil, frame)
        gate:SetOrientation('VERTICAL')
        gate:SetStatusBarTexture([[Interface\Buttons\WHITE8X8]])
        local tex = gate:GetStatusBarTexture()
        tex:SetAlpha(0)
        if tex.SetSnapToPixelGrid then tex:SetSnapToPixelGrid(false) end
        if tex.SetTexelSnappingBias then tex:SetTexelSnappingBias(0) end
        gate:SetMinMaxValues(0, 1); gate:SetValue(1); gate:EnableMouse(false)
        gate:SetClampedToScreen(false)
    end
    model:SetClampedToScreen(false)
    if not sizeHooked and model.backdrop.HookScript then
        sizeHooked = true
        model.backdrop:HookScript('OnSizeChanged', function()
            if frame.Portrait == model and not frame.USE_PORTRAIT_OVERLAY then
                syncModelHeight(frame, model)
            end
        end)
    end
    local place = frame.squancherPortraitPlace
    if place and place ~= wrapped then
        local function anchored()
            place()
            local inset = ns.UnitFrames and ns.UnitFrames.BORDER or 1
            gate:ClearAllPoints()
            gate:SetPoint('TOPLEFT', model.backdrop, 'TOPLEFT', inset, -inset)
            gate:SetPoint('TOPRIGHT', model.backdrop, 'TOPRIGHT', -inset, -inset)
            gate:SetPoint('BOTTOMLEFT', model.backdrop, 'BOTTOMLEFT', inset, inset - OFF_SCREEN)
            local tex = gate:GetStatusBarTexture()
            model:ClearAllPoints()
            model:SetPoint('TOPLEFT', tex, 'TOPLEFT', 0, 0)
            model:SetPoint('TOPRIGHT', tex, 'TOPRIGHT', 0, 0)
            syncModelHeight(frame, model)
        end
        wrapped = anchored
        frame.squancherPortraitPlace = anchored
        anchored()
    end
    return gate
end
local function modelShown(frame, value)
    local model = frame.PortraitModel
    if not model or frame.Portrait ~= model or frame.USE_PORTRAIT == false then return end
    local bar = tie(frame)
    if bar then bar:SetValue(value) end
    if model.SetModelAlpha then
        local knownHidden = (not secret(value) and value <= 0.001)
            or (Fade.shown == false and full(UnitHealth('player'), UnitHealthMax('player')))
        if knownHidden then
            model:SetModelAlpha(0)
        else
            local mult = frame.USE_PORTRAIT_OVERLAY and (frame.db and frame.db.portrait and frame.db.portrait.overlayAlpha or 0.5) or 1
            if not secret(value) then model:SetModelAlpha(value * mult)
            else model:SetModelAlpha(mult) end
        end
    end
end
-- Other code fades this frame too (range and smooth fades write its alpha
-- after ours). While the frame is idle, any such write is answered with ours.
local writing, guarded = false, {}
local function guard(frame)
    if guarded[frame] then return end
    guarded[frame] = true
    hooksecurefunc(frame, 'SetAlpha', function()
        if writing or Fade.shown ~= false or not quiet() then return end
        local alpha = healthAlpha()
        if alpha == nil then return end
        writing = true
        frame:SetAlpha(alpha)
        writing = false
        modelShown(frame, alpha)
    end)
end

local rowKeys = { 'Buffs', 'Debuffs' }
function Fade:Refresh()
    local frame = _G.SquanchOnUF_Player
    if not frame then return end
    -- Already shown on this frame: only a write that changes something is repeated.
    local was = self.shown == true and self.frame == frame
    self.frame = frame
    guard(frame)
    if explorerOwns() then
        local hadHidden = self.shown == false
        self.shown = true
        local current = frame:GetAlpha()
        if hadHidden or secret(current) then
            frame:SetAlpha(1)
            modelShown(frame, 1)
            for _, key in ipairs(rowKeys) do if frame[key] then frame[key]:SetAlpha(1) end end
            if ns.UnitFrames and ns.UnitFrames.RefreshFade then
                frame.squancherFadeTarget = nil
                ns.UnitFrames:RefreshFade(frame, true)
            end
        end
        return
    end
    if quiet() then
        local alpha = healthAlpha()
        if alpha ~= nil then
            self.shown = false
            writing = true; frame:SetAlpha(alpha); writing = false
            modelShown(frame, alpha)
            -- Aura rows own their cells' rims; they follow the same alpha.
            for _, key in ipairs(rowKeys) do if frame[key] then frame[key]:SetAlpha(alpha) end end
            return
        end
    end
    self.shown = true
    local current = frame:GetAlpha()
    if not was or secret(current) or current ~= 1 then frame:SetAlpha(1) end
    modelShown(frame, 1)
    if not was then
        for _, key in ipairs(rowKeys) do if frame[key] then frame[key]:SetAlpha(1) end end
    end
end

local events = CreateFrame('Frame')
for _, event in ipairs({ 'PLAYER_ENTERING_WORLD', 'PLAYER_REGEN_DISABLED', 'PLAYER_REGEN_ENABLED', 'PLAYER_TARGET_CHANGED',
    'PLAYER_ALIVE', 'PLAYER_DEAD', 'PLAYER_UNGHOST' }) do events:RegisterEvent(event) end
for _, event in ipairs({ 'UNIT_HEALTH', 'UNIT_MAXHEALTH', 'UNIT_POWER_UPDATE', 'UNIT_MAXPOWER', 'UNIT_DISPLAYPOWER',
    'UNIT_SPELLCAST_START', 'UNIT_SPELLCAST_STOP', 'UNIT_SPELLCAST_CHANNEL_START', 'UNIT_SPELLCAST_CHANNEL_STOP' }) do
    events:RegisterUnitEvent(event, 'player')
end
local hooked
events:SetScript('OnEvent', function(_, event)
    if not hooked and ns.LayoutEditor and ns.LayoutEditor.Open then
        hooked = true
        hooksecurefunc(ns.LayoutEditor, 'Open', function() Fade:Refresh() end)
        hooksecurefunc(ns.LayoutEditor, 'Close', function() Fade:Refresh() end)
    end
    if event == 'PLAYER_ENTERING_WORLD' and C_Timer then C_Timer.After(1, function() Fade.frame = nil; Fade:Refresh() end) end
    Fade:Refresh()
end)
