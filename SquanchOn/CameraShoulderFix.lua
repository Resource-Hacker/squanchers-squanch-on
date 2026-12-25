-- SPDX-License-Identifier: MIT
-- Per-race, gender, shapeshift-form and mount shoulder camera offset factors
-- (ns.CameraShoulderFix).
--
-- Shoulder-offset factors by race/sex/form/mount are incorporated from
-- CameraOverShoulderFix by LudiusMaximus (MIT License, Copyright 2018-2024
-- LudiusMaximus; see LICENSES/CameraOverShoulderFix-MIT.txt).
local _, ns = ...
local Fix = {
    tall = 1.0,
    reach = 1.0,
    mounted = false,
    form = 0,
    race = nil,
    sex = 2,
    listeners = {},
}
ns.CameraShoulderFix = Fix

-- Relative character height by race token (used for feet screen projection).
local RACE_HEIGHT = {
    Gnome = 0.55, Mechagnome = 0.55, Goblin = 0.62, Vulpera = 0.62,
    Dwarf = 0.78, DarkIronDwarf = 0.78, EarthenDwarf = 0.78,
    Scourge = 0.95, Human = 1.00, BloodElf = 1.00, VoidElf = 1.00,
    Orc = 1.05, MagharOrc = 1.05, Pandaren = 1.10,
    NightElf = 1.12, Nightborne = 1.12,
    Draenei = 1.15, LightforgedDraenei = 1.15, Worgen = 1.15,
    Troll = 1.15, Tauren = 1.15, HighmountainTauren = 1.15,
    KulTiran = 1.20, Dracthyr = 1.20, ZandalariTroll = 1.25,
}

-- CameraOverShoulderFix per-race shoulder reach factors: { male, female }.
-- Higher reach means a given test_cameraOverShoulder value shifts less in
-- screen space; dividing by reach normalizes screen projection across races.
local RACE_REACH = {
    Human = { 1.26, 1.458 }, Dwarf = { 1.15, 1.428 }, NightElf = { 1.20, 1.38 },
    Gnome = { 1.392, 1.403 }, Worgen = { 0.936, 1.182 }, Orc = { 0.975, 1.229 },
    MagharOrc = { 1.00, 1.229 }, Tauren = { 0.90, 1.10 }, Troll = { 0.98, 1.25 },
    Goblin = { 1.31, 1.30 }, Vulpera = { 1.21, 1.21 }, Draenei = { 0.962, 1.28 },
    VoidElf = { 1.337, 1.41 }, LightforgedDraenei = { 0.965, 1.28 },
    DarkIronDwarf = { 1.14, 1.45 }, EarthenDwarf = { 1.15, 1.428 },
    KulTiran = { 0.999, 1.20 }, Mechagnome = { 1.421, 1.453 },
    Scourge = { 1.22, 1.362 }, BloodElf = { 1.337, 1.41 },
    Nightborne = { 1.198, 1.267 }, HighmountainTauren = { 0.90, 1.10 },
    ZandalariTroll = { 1.046, 1.077 }, Pandaren = { 0.95, 1.07 },
    Dracthyr = { 0.721, 0.721 },
}

-- Shapeshift form height & reach overrides (Cat, Travel, Aquatic, Bear, Ghost Wolf, Flight).
local FORM_HEIGHT = { [1] = 0.70, [3] = 0.80, [4] = 0.70, [5] = 0.90, [16] = 0.65, [27] = 0.80, [29] = 0.80 }
local FORM_REACH  = { [1] = 1.00, [3] = 1.00, [4] = 1.00, [5] = 1.00, [16] = 0.758, [27] = 1.00, [29] = 1.00 }
local MOUNT_HEIGHT_DELTA = 0.35
local MOUNT_REACH = 6.0
local BASELINE_REACH = 1.0

local function public(v)
    return not (_G.issecretvalue and _G.issecretvalue(v))
end

function Fix:Refresh()
    local race
    if _G.UnitRace then
        local ok, _, token = pcall(UnitRace, 'player')
        if ok and public(token) and type(token) == 'string' then race = token end
    end
    local sex = 2
    if _G.UnitSex then
        local ok, s = pcall(UnitSex, 'player')
        if ok and public(s) and type(s) == 'number' then sex = s end
    end
    local form = 0
    if _G.GetShapeshiftFormID then
        local ok, f = pcall(GetShapeshiftFormID)
        if ok and public(f) and type(f) == 'number' then form = f end
    end
    local mounted = false
    if _G.IsMounted then
        local ok, m = pcall(IsMounted)
        if ok and public(m) and m == true then mounted = true end
    end

    local tall = RACE_HEIGHT[race or ''] or 1.0
    local pair = RACE_REACH[race or '']
    local reach = pair and pair[sex == 3 and 2 or 1] or BASELINE_REACH
    if form ~= 0 and FORM_HEIGHT[form] then
        tall = FORM_HEIGHT[form]
        reach = FORM_REACH[form] or BASELINE_REACH
    end
    if mounted then
        tall = tall + MOUNT_HEIGHT_DELTA
        reach = MOUNT_REACH
    end

    local changed = (tall ~= self.tall) or (reach ~= self.reach)
        or (mounted ~= self.mounted) or (form ~= self.form) or (race ~= self.race)
    self.race, self.sex, self.form, self.mounted = race, sex, form, mounted
    self.tall, self.reach = tall, reach
    if changed then
        for _, fn in ipairs(self.listeners) do pcall(fn, self) end
    end
    return self.tall, self.reach
end

function Fix:OnChange(fn)
    if type(fn) == 'function' then
        self.listeners[#self.listeners + 1] = fn
    end
end

-- Normalizes a configured test_cameraOverShoulder value for the active
-- race/gender/form/mount so the character sits at a consistent screen-space
-- horizontal offset across alts, Druid/Shaman forms, and mounts.
function Fix:Compensate(rawOffset)
    if type(rawOffset) ~= 'number' or rawOffset == 0 then return rawOffset end
    -- Scale gently by race/form reach; cap mount scaling to avoid extreme CVar jumps.
    local effectiveReach = self.mounted and math.min(self.reach, 1.85) or self.reach
    local scaled = rawOffset * (effectiveReach / BASELINE_REACH)
    if scaled > 15 then scaled = 15 elseif scaled < -15 then scaled = -15 end
    return scaled
end

-- Computes the approximate screen-space offset (dx, dy from UIParent CENTER)
-- to anchor a floating player frame cleanly beneath the character's feet.
local REF_ZOOM, FEET_FRAC, TRAVEL_FRAC, SIDE_FRAC, FAR_SIDE = 7.0, 0.25, 0.65, 0.15, 2.2
function Fix:CharacterOffset(zoom, floorMargin)
    local h = (UIParent and UIParent.GetHeight and UIParent:GetHeight()) or 1080
    local z = (type(zoom) == 'number' and zoom > 0.5) and zoom or REF_ZOOM
    local near = REF_ZOOM / z
    local getCVar = (C_CVar and C_CVar.GetCVar) or GetCVar
    local shoulder = tonumber(getCVar and getCVar('test_cameraOverShoulder')) or 0
    local reach = (self.reach and self.reach > 0.05) and self.reach or 1.0
    local side = shoulder / reach
    local dx = -SIDE_FRAC * side * math.min(near, FAR_SIDE) * h
    local rawY = FEET_FRAC * (self.tall or 1.0) * (near >= 1 and near or (1 - TRAVEL_FRAC * (1 - near))) * h
    local maxDown = math.max(60, h * 0.5 - (floorMargin or 150))
    local dy = -math.min(rawY, maxDown)
    return dx, dy
end

local events = CreateFrame('Frame')
for _, ev in ipairs({ 'PLAYER_ENTERING_WORLD', 'PLAYER_LOGIN', 'UPDATE_SHAPESHIFT_FORM', 'PLAYER_MOUNT_DISPLAY_CHANGED' }) do
    pcall(events.RegisterEvent, events, ev)
end
events:SetScript('OnEvent', function() Fix:Refresh() end)
