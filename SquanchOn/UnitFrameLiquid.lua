-- SPDX-License-Identifier: MIT
-- Runtime bridge between Lucid Vials (installed separately) and Squanch-On's
-- oUF unit frames. Drives Lucid Vials's sloshing liquid chambers, waves,
-- caustic shimmer, reflections, damage ember trails, combat hit/heal FX,
-- debuff tinting, and mana-regeneration fizz directly inside Squanch-On's
-- Health, Power, and AdditionalPower bars without copying any Lucid Vials
-- media assets.
local _, ns = ...
local UF = ns.UnitFrames
if not UF then return end

local Bridge = {}
ns.UnitFrameLiquid = Bridge

local WHITE = [[Interface\Buttons\WHITE8X8]]

Bridge.defaults = {
    enabled = true,
    style = 'vials',    -- 'vials' (follow /vials) | 'piston' | 'edge'
    shape = 'bar',      -- 'bar' (rectangular fit inside forged border) | 'capsule' (Lucid Vials rounded mask)
    color = 'bar',      -- 'bar' (match live Squanch-On bar colour) | 'vials' (Lucid Vials curated palette)
    power = true,       -- apply to Power and AdditionalPower bars
    group = true,       -- apply to party and raid frames (lightweight lite+cap mode)
    trail = true,       -- damage ember trail on health bars
    fx = true,          -- combat hit flashes, heal sweeps, mana-regen fizz
    debuffs = true,     -- player health bar debuff tinting & poison bubbles
}

local function public(v)
    return not (issecretvalue and issecretvalue(v))
end

local function isNum(v)
    return public(v) and type(v) == 'number' and v == v
end

local function clamp01(v)
    if v < 0 then return 0 elseif v > 1 then return 1 end
    return v
end

function Bridge:API()
    local api = _G.LucidVialsAPI
    if type(api) ~= 'table' then return nil end
    if not (api.Liquid and api.Skin) then return nil end
    return api
end

function Bridge:Available()
    return self:API() ~= nil
end

function Bridge:Settings()
    if type(ns.db) ~= 'table' then return {} end
    if type(ns.db.unitFrameLiquid) ~= 'table' then ns.db.unitFrameLiquid = {} end
    return ns.db.unitFrameLiquid
end

function Bridge:Setting(key)
    local s = type(ns.db) == 'table' and ns.db.unitFrameLiquid
    if type(s) == 'table' and s[key] ~= nil then return s[key] end
    return self.defaults[key]
end

function Bridge:Enabled()
    return self:Available() and self:Setting('enabled') ~= false
end

function Bridge:OpenVialsConfig()
    local api = self:API()
    if not api then return false, 'Lucid Vials is not loaded.' end
    if ns.OptionsWindow and ns.OptionsWindow.frame then ns.OptionsWindow.frame:Hide() end
    if type(api.OpenConfig) == 'function' then
        api.OpenConfig('liquid')
        return true
    end
    if type(api.RunCommand) == 'function' then
        api.RunCommand('config liquid')
        return true
    end
    return false, 'Lucid Vials configuration window is unavailable.'
end

-- Frame-key classification ----------------------------------------------------
local function isGroupKey(key)
    if type(key) ~= 'string' then return false end
    return key == 'party' or key:match('^raid') ~= nil
        or key == 'assist' or key == 'tank'
        or key:match('_target$') ~= nil
end

local function isSmallKey(key)
    return key == 'targettarget' or key == 'focustarget' or key == 'pet' or key == 'pettarget'
end

local function scopeIdForKey(key)
    if key == 'player' then return 'player' end
    if key == 'target' then return 'target' end
    if key == 'targettarget' then return 'tot' end
    if key == 'focus' then return 'focus' end
    if key == 'focustarget' then return 'focustarget' end
    if key == 'pet' then return 'pet' end
    if key == 'party' then return 'party' end
    if type(key) == 'string' and key:match('^raid') then return 'raid' end
    return nil
end

local function fxRoleFor(key, kind)
    if kind == 'Health' then
        if key == 'player' then return 'player-health' end
        if key == 'target' then return 'target-health' end
        if key == 'focus' then return 'focus-health' end
        if key == 'boss' or key == 'arena' then return 'target-health' end
        return nil
    elseif kind == 'Power' then
        if key == 'player' then return 'player-power' end
        return nil
    end
    return nil
end

-- State tables (weak-keyed by frame / StatusBar) ------------------------------
local entries = setmetatable({}, { __mode = 'k' }) -- bar -> entry
local entryList = {}                               -- ordered list for Refresh/ApplyAll
local frameBars = setmetatable({}, { __mode = 'k' }) -- frame -> { entry... }
local frameHooked = setmetatable({}, { __mode = 'k' })
local barHooked = setmetatable({}, { __mode = 'k' })
local installed = false
local vialsSubscribed = false

local function hideFlatBar(bar)
    local tex = bar.GetStatusBarTexture and bar:GetStatusBarTexture()
    if tex and tex.SetAlpha then tex:SetAlpha(0) end
    if bar.bg and bar.bg.SetAlpha then bar.bg:SetAlpha(0) end
end

local function showFlatBar(bar)
    local tex = bar.GetStatusBarTexture and bar:GetStatusBarTexture()
    if tex and tex.SetAlpha then tex:SetAlpha(1) end
    if bar.bg and bar.bg.SetAlpha then bar.bg:SetAlpha(1) end
end

local function barReverseFill(bar)
    if bar and bar.GetReverseFill then
        local ok, rev = pcall(bar.GetReverseFill, bar)
        if ok and public(rev) and rev == true then return true end
    end
    return false
end

local function barSupported(bar)
    if not bar then return false end
    if bar.GetOrientation then
        local ok, orient = pcall(bar.GetOrientation, bar)
        if ok and public(orient) and orient == 'VERTICAL' then return false end
    end
    return true
end

local function entryWanted(entry)
    if not Bridge:Enabled() then return false end
    if entry.kind ~= 'Health' and not Bridge:Setting('power') then return false end
    if entry.isGroup and not Bridge:Setting('group') then return false end
    if not barSupported(entry.bar) then return false end
    return true
end

-- Colour & tint resolution ----------------------------------------------------
local function vialPaletteTint(entry, api, vcfg)
    local frame = entry.frame
    local unit = frame and (frame.unit or frame.__unit)
    if not public(unit) or type(unit) ~= 'string' then unit = nil end
    local Skin = api.Skin
    if entry.kind == 'Health' then
        if unit then
            local connected = UnitIsConnected and UnitIsConnected(unit)
            if public(connected) and connected == false then
                return { tex = 'mono', color = { 0.50, 0.50, 0.50 } }
            end
            local dead = UnitIsDeadOrGhost and UnitIsDeadOrGhost(unit)
            if public(dead) and dead == true then
                return { tex = 'mono', color = { 0.25, 0.25, 0.28 } }
            end
            local tapped = UnitIsTapDenied and UnitIsTapDenied(unit)
            if public(tapped) and tapped == true then
                return Skin.TINTS.tapped
            end
            local hcolor = vcfg and vcfg.healthColor or 'default'
            local isPlayer = UnitIsPlayer and UnitIsPlayer(unit)
            if (hcolor == 'class' or hcolor == 'classnpc') and public(isPlayer) and isPlayer then
                local _, class = UnitClass(unit)
                local cc = public(class) and RAID_CLASS_COLORS and RAID_CLASS_COLORS[class]
                if cc and isNum(cc.r) and isNum(cc.g) and isNum(cc.b) then
                    return { tex = 'mono', color = { cc.r, cc.g, cc.b } }
                end
            end
            if unit == 'player' then return Skin.TINTS.player end
            local reaction = UnitReaction and UnitReaction(unit, 'player')
            if isNum(reaction) then
                if reaction <= 3 then return Skin.TINTS.hostile end
                if reaction == 4 then return Skin.TINTS.neutral end
                return Skin.TINTS.friendly
            end
        end
        return Skin.TINTS.player
    else
        if unit and UnitPowerType then
            local pType, pToken = UnitPowerType(unit)
            local pColor = (public(pToken) and PowerBarColor and PowerBarColor[pToken])
                or (public(pType) and PowerBarColor and PowerBarColor[pType])
            if pColor and isNum(pColor.r) and isNum(pColor.g) and isNum(pColor.b) then
                return { tex = 'mono', color = { pColor.r, pColor.g, pColor.b } }
            end
        end
        local pd = Skin.POWER_DEFAULT or { 0.20, 0.45, 1.0 }
        return { tex = 'mono', color = { pd[1], pd[2], pd[3] } }
    end
end

local function applyTint(entry, r, g, b, force)
    local lb = entry.lb
    local api = Bridge:API()
    if not (lb and api) then return end

    if isNum(r) and isNum(g) and isNum(b) then
        entry.r, entry.g, entry.b = clamp01(r), clamp01(g), clamp01(b)
    end

    local tint
    if Bridge:Setting('color') == 'vials' then
        local cfg = api.Skin.GetConfig(entry.scopeId)
        tint = vialPaletteTint(entry, api, cfg and cfg.liquid)
    elseif entry.r ~= nil then
        tint = {
            tex = 'mono',
            color = { entry.r, entry.g, entry.b },
            base = { entry.r * 0.50, entry.g * 0.50, entry.b * 0.50 },
        }
    else
        local ok, br, bg, bb = pcall(entry.bar.GetStatusBarColor, entry.bar)
        if ok and isNum(br) and isNum(bg) and isNum(bb) then
            entry.r, entry.g, entry.b = clamp01(br), clamp01(bg), clamp01(bb)
            tint = {
                tex = 'mono',
                color = { entry.r, entry.g, entry.b },
                base = { entry.r * 0.50, entry.g * 0.50, entry.b * 0.50 },
            }
        else
            local cfg = api.Skin.GetConfig(entry.scopeId)
            tint = vialPaletteTint(entry, api, cfg and cfg.liquid)
        end
    end

    local c = tint and tint.color
    if not (c and isNum(c[1]) and isNum(c[2]) and isNum(c[3])) then return end
    local tex = tint.tex or 'mono'
    if not force and entry.lastTex == tex and entry.lastR == c[1] and entry.lastG == c[2] and entry.lastB == c[3] then
        return
    end
    entry.lastTex, entry.lastR, entry.lastG, entry.lastB = tex, c[1], c[2], c[3]
    api.Liquid.SetTint(lb, tint)
end

-- Layering & layout -----------------------------------------------------------
-- Liquid chambers occupy frame levels [level .. level + 3]. Keep Health
-- prediction ClipFrame, RaisedElementParent, and 3D overlay portraits cleanly
-- above lb.top while staying below Power (15) and TextOverlay (100).
local function syncLevels(entry, active)
    local bar = entry.bar
    local frame = entry.frame
    local baseLevel = bar:GetFrameLevel() or 10
    if active then
        local above = baseLevel + 4
        if entry.kind == 'Power' and baseLevel < 9 then
            -- Offset power bar intentionally sits behind Health (backdrop 9).
            above = math.min(above, 8)
        end
        if bar.ClipFrame then pcall(bar.ClipFrame.SetFrameLevel, bar.ClipFrame, above) end
        if bar.RaisedElementParent then pcall(bar.RaisedElementParent.SetFrameLevel, bar.RaisedElementParent, above) end
        if entry.kind == 'Health' and frame and frame.USE_PORTRAIT_OVERLAY and frame.PortraitModel then
            pcall(frame.PortraitModel.SetFrameLevel, frame.PortraitModel, above)
        end
    else
        if bar.ClipFrame then pcall(bar.ClipFrame.SetFrameLevel, bar.ClipFrame, baseLevel + 1) end
        if bar.RaisedElementParent then pcall(bar.RaisedElementParent.SetFrameLevel, bar.RaisedElementParent, baseLevel + 2) end
        if entry.kind == 'Health' and frame and frame.USE_PORTRAIT_OVERLAY and frame.PortraitModel then
            pcall(frame.PortraitModel.SetFrameLevel, frame.PortraitModel, baseLevel)
        end
    end
end

local function layoutEntry(entry, force)
    local lb = entry.lb
    local api = Bridge:API()
    if not (lb and api) then return end
    local bar = entry.bar
    local okW, w = pcall(bar.GetWidth, bar)
    local okH, h = pcall(bar.GetHeight, bar)
    w = okW and isNum(w) and w or nil
    h = okH and isNum(h) and h or nil
    local level = bar:GetFrameLevel() or 10
    local wantRev = barReverseFill(bar)
    local revChanged = (lb.reverse == true) ~= wantRev
    if revChanged and api.Liquid.SetReverseFill then
        api.Liquid.SetReverseFill(lb, wantRev)
    end
    local wantMask = Bridge:Setting('shape') == 'capsule' and nil or WHITE
    local maskChanged = lb.opts.mask ~= wantMask
    lb.opts.mask = wantMask
    if not force and not maskChanged and not revChanged and lb.level == level
        and w and h and lb.w and lb.h
        and math.abs(lb.w - w) < 0.25 and math.abs(lb.h - h) < 0.25 then
        return
    end
    api.Liquid.Layout(lb, bar, level, w or 120, h or 14)
    syncLevels(entry, true)
end

-- Secret-safe value seeding & snapping ----------------------------------------
local function seedValues(entry, snap)
    local lb = entry.lb
    local api = Bridge:API()
    if not (lb and api) then return end
    local bar = entry.bar
    local okMM, _, maxVal = pcall(bar.GetMinMaxValues, bar)
    local okV, curVal = pcall(bar.GetValue, bar)
    if okMM then
        if snap then api.Liquid.SnapMax(lb, maxVal) else api.Liquid.SetMax(lb, maxVal) end
    end
    if okV then
        if snap then api.Liquid.SnapValue(lb, curVal) else api.Liquid.SetValue(lb, curVal) end
    end
end

local function snapEntry(entry)
    local lb = entry.lb
    local api = Bridge:API()
    if not (lb and api and entry.active) then return end
    api.Liquid.Snap(lb)
    seedValues(entry, true)
end

-- Tube creation & configuration -----------------------------------------------
local function ensureTube(entry)
    if entry.lb then return entry.lb end
    local api = Bridge:API()
    if not api then return nil end

    local opts = {
        frame = false,
        under = 0,
        mask = Bridge:Setting('shape') == 'capsule' and nil or WHITE,
        trail = entry.kind == 'Health' and not entry.isSmall,
        fizz = entry.key == 'player' and entry.kind == 'Power',
    }
    if entry.isGroup then
        opts.lite = true
        opts.cap = true
        opts.trail = false
        opts.fizz = false
        opts.stepEvery = 1 / 15
        opts.motion = 0.5
        opts.hidden = function()
            local ok, shown = pcall(entry.bar.IsVisible, entry.bar)
            return ok and public(shown) and shown == false
        end
    end

    local lb = api.Liquid.Create(entry.bar, opts)
    entry.lb = lb
    return lb
end

local function applyEntry(entry)
    local api = Bridge:API()
    if not api then return end

    local want = entryWanted(entry)
    if not want then
        if entry.lb then
            if entry.active then
                api.Liquid.SetFx(entry.lb, nil, false, false)
                if api.Fizz and entry.lb.fx and entry.lb.fx.fizz then
                    api.Fizz.SetPulse(entry.lb, false)
                    api.Fizz.SetCountdown(entry.lb, false, false)
                end
                api.Liquid.Hide(entry.lb)
            end
            entry.active = false
        end
        showFlatBar(entry.bar)
        syncLevels(entry, false)
        return
    end

    local lb = ensureTube(entry)
    if not lb then return end

    local cfg = api.Skin.GetConfig(entry.scopeId)
    local lq = cfg and cfg.liquid or {}
    local globalCfg = api.Skin.GetConfig()
    local glq = globalCfg and globalCfg.liquid or lq

    local styleChoice = Bridge:Setting('style')
    local style = (styleChoice == 'piston' or styleChoice == 'edge') and styleChoice or (lq.style or 'piston')
    if lb.lite then style = 'piston' end
    if lb.style ~= style then
        api.Liquid.SetStyle(lb, style)
    end

    local smooth = lq.smooth ~= false
    local trailOn = (entry.kind == 'Health') and not entry.isSmall and not lb.lite
        and Bridge:Setting('trail') ~= false and lq.trail ~= false
    api.Liquid.SetOptions(lb, smooth, trailOn)

    if not lb.lite then
        local role = fxRoleFor(entry.key, entry.kind)
        local fxOn = role ~= nil and Bridge:Setting('fx') ~= false and lq.fx ~= false
        local debuffsOn = (role == 'player-health') and Bridge:Setting('debuffs') ~= false and lq.debuffs ~= false
        api.Liquid.SetFx(lb, role, fxOn, debuffsOn)

        if api.Fizz and lb.fx and lb.fx.fizz then
            local isPlayerPower = entry.key == 'player' and entry.kind == 'Power'
            api.Fizz.SetPulse(lb, isPlayerPower and glq.regenPulse == true)
            api.Fizz.SetCountdown(lb, isPlayerPower and glq.regenCountdown == true, glq.regenSeconds ~= false)
            if api.Fizz.SetRegenStyle then
                api.Fizz.SetRegenStyle(lb, {
                    ring = glq.regenRing ~= false,
                    tint = glq.regenTint == true,
                    glow = glq.regenGlow == true,
                    mode = glq.regenTintMode,
                    gleam = glq.regenGleam ~= false,
                })
            end
            if api.Fizz.SetCostOnly then
                api.Fizz.SetCostOnly(glq.regenCostOnly ~= false)
            end
        end
    end

    if api.Liquid.SetReverseFill then
        api.Liquid.SetReverseFill(lb, barReverseFill(entry.bar))
    end
    layoutEntry(entry, true)
    hideFlatBar(entry.bar)
    applyTint(entry, nil, nil, nil, true)

    local wasActive = entry.active
    entry.active = true
    local okVis, barShown = pcall(entry.bar.IsShown, entry.bar)
    if not okVis or not public(barShown) or barShown then
        if not wasActive then
            seedValues(entry, true)
            api.Liquid.Show(lb)
        elseif not lb.active then
            seedValues(entry, true)
            api.Liquid.Show(lb)
        else
            api.Liquid.SyncFade(lb)
        end
    else
        api.Liquid.Hide(lb)
    end
end

function Bridge:SyncPhysics()
    local api = self:API()
    if not (api and api.Physics and api.Skin) then return end
    local cfg = api.Skin.GetConfig()
    local lq = cfg and cfg.liquid
    if not lq then return end
    local on = self:Enabled() and (lq.slosh ~= false)
    api.Physics.Configure(on, lq.sloshStrength, lq.sloshDamping)
    if on then api.Physics.InstallHooks() end
end

-- Bar & frame hooks -----------------------------------------------------------
local function hookBar(entry)
    local bar = entry.bar
    if barHooked[bar] then return end
    barHooked[bar] = true

    hooksecurefunc(bar, 'SetMinMaxValues', function(_, _, maxVal)
        local e = entries[bar]
        local api = e and e.active and e.lb and Bridge:API()
        if api then api.Liquid.SetMax(e.lb, maxVal) end
    end)

    hooksecurefunc(bar, 'SetValue', function(_, val)
        local e = entries[bar]
        local api = e and e.active and e.lb and Bridge:API()
        if api then api.Liquid.SetValue(e.lb, val) end
    end)

    hooksecurefunc(bar, 'SetStatusBarColor', function(_, r, g, b)
        local e = entries[bar]
        if not (e and e.active) then return end
        hideFlatBar(bar)
        applyTint(e, r, g, b)
    end)

    bar:HookScript('OnSizeChanged', function()
        local e = entries[bar]
        if e and e.active then layoutEntry(e, false) end
    end)

    bar:HookScript('OnShow', function()
        local e = entries[bar]
        local api = e and e.active and e.lb and Bridge:API()
        if not api then return end
        hideFlatBar(bar)
        layoutEntry(e, false)
        seedValues(e, true)
        api.Liquid.Show(e.lb)
        if api.Liquid.Wake then api.Liquid.Wake() end
    end)

    bar:HookScript('OnHide', function()
        local e = entries[bar]
        local api = e and e.lb and Bridge:API()
        if api then api.Liquid.Hide(e.lb) end
    end)
end

local function attachBar(frame, bar, kind)
    if not (frame and bar) then return end
    local key = frame.squancherKey or 'unknown'
    local entry = entries[bar]
    if not entry then
        entry = {
            frame = frame,
            bar = bar,
            kind = kind,
            key = key,
            scopeId = scopeIdForKey(key),
            isGroup = isGroupKey(key),
            isSmall = isSmallKey(key),
            active = false,
        }
        entries[bar] = entry
        entryList[#entryList + 1] = entry
        local list = frameBars[frame]
        if not list then list = {}; frameBars[frame] = list end
        list[#list + 1] = entry
        hookBar(entry)
    else
        entry.key = key
        entry.scopeId = scopeIdForKey(key)
        entry.isGroup = isGroupKey(key)
        entry.isSmall = isSmallKey(key)
    end
    applyEntry(entry)
end

function Bridge:AttachFrame(frame)
    if not frame or not frame.squancherKey then return end
    if not frameHooked[frame] then
        frameHooked[frame] = true
        frame:HookScript('OnShow', function(self)
            local list = frameBars[self]
            local api = list and Bridge:API()
            if not (list and api) then return end
            for i = 1, #list do
                local e = list[i]
                if e.active then
                    hideFlatBar(e.bar)
                    layoutEntry(e, false)
                    snapEntry(e)
                    applyTint(e, nil, nil, nil, false)
                end
            end
            if api.Liquid.Wake then api.Liquid.Wake() end
        end)
        hooksecurefunc(frame, 'SetAlpha', function(self)
            local list = frameBars[self]
            local api = list and Bridge:API()
            if not api then return end
            for i = 1, #list do
                local e = list[i]
                if e.active and e.lb then api.Liquid.SyncFade(e.lb) end
            end
        end)
    end
    if frame.Health then attachBar(frame, frame.Health, 'Health') end
    if frame.Power then attachBar(frame, frame.Power, 'Power') end
    if frame.AdditionalPower then attachBar(frame, frame.AdditionalPower, 'AdditionalPower') end
end

function Bridge:RefreshFrame(frame)
    if not frame then return end
    if not self:Available() then return end
    self:AttachFrame(frame)
end

function Bridge:ApplyAll()
    if not self:Available() then return end
    self:SubscribeVials()
    self:SyncPhysics()
    for _, frame in ipairs(UF.objects or {}) do
        self:AttachFrame(frame)
    end
    for i = 1, #entryList do
        applyEntry(entryList[i])
    end
end

function Bridge:SnapKeys(keySet)
    for i = 1, #entryList do
        local e = entryList[i]
        if e.active and (not keySet or keySet[e.key]) then
            snapEntry(e)
            if self:Setting('color') == 'vials' then applyTint(e, nil, nil, nil, false) end
        end
    end
end

function Bridge:SubscribeVials()
    if vialsSubscribed then return end
    local api = self:API()
    if not api then return end
    vialsSubscribed = true
    if api.Skin and api.Skin.OnConfigChanged then
        api.Skin.OnConfigChanged(function() Bridge:ApplyAll() end)
    end
    if api.Store and api.Store.RegisterCallback then
        api.Store.RegisterCallback(function() Bridge:ApplyAll() end)
    end
end

function Bridge:Install()
    if installed then
        self:ApplyAll()
        return
    end
    if not self:Available() then return end
    installed = true

    self:SubscribeVials()

    hooksecurefunc(UF, 'ConfigureFrame', function(_, frame)
        Bridge:RefreshFrame(frame)
    end)
    hooksecurefunc(UF, 'Configure_Power', function(_, frame)
        if frame and frame.Power and entries[frame.Power] then
            applyEntry(entries[frame.Power])
        end
    end)
    hooksecurefunc(UF, 'PaintBar', function(_, bar)
        local e = entries[bar]
        if e and e.active then hideFlatBar(bar) end
    end)
    hooksecurefunc(UF, 'SetStatusBarColor', function(_, bar, r, g, b)
        local e = entries[bar]
        if not (e and e.active) then return end
        hideFlatBar(bar)
        applyTint(e, r, g, b)
    end)
    hooksecurefunc(UF, 'Update_AllFrames', function()
        Bridge:ApplyAll()
    end)

    local engine = UF.Engine and UF.Engine.oUF
    if engine and engine.RegisterInitCallback then
        engine:RegisterInitCallback(function(frame) Bridge:RefreshFrame(frame) end)
    end

    self:ApplyAll()
end

-- Lifecycle & snap events -----------------------------------------------------
local targetKeys = { target = true, targettarget = true }
local focusKeys = { focus = true, focustarget = true }
local petKeys = { pet = true, pettarget = true }

local ev = CreateFrame('Frame')
ev:RegisterEvent('ADDON_LOADED')
ev:RegisterEvent('PLAYER_LOGIN')
ev:RegisterEvent('PLAYER_ENTERING_WORLD')
ev:RegisterEvent('PLAYER_TARGET_CHANGED')
ev:RegisterEvent('PLAYER_FOCUS_CHANGED')
ev:RegisterEvent('UNIT_PET')
ev:SetScript('OnEvent', function(_, event, arg1)
    if event == 'ADDON_LOADED' then
        if arg1 == 'LucidVials' or arg1 == 'SquanchOn' then
            if Bridge:Available() and UF.Initialized then Bridge:Install() end
        end
    elseif event == 'PLAYER_LOGIN' then
        Bridge:Install()
        if C_Timer and C_Timer.After then
            C_Timer.After(0, function() Bridge:Install() end)
        end
    elseif event == 'PLAYER_ENTERING_WORLD' then
        if not installed then Bridge:Install() else Bridge:SnapKeys(nil) end
    elseif event == 'PLAYER_TARGET_CHANGED' then
        Bridge:SnapKeys(targetKeys)
    elseif event == 'PLAYER_FOCUS_CHANGED' then
        Bridge:SnapKeys(focusKeys)
    elseif event == 'UNIT_PET' and arg1 == 'player' then
        Bridge:SnapKeys(petKeys)
    end
end)
