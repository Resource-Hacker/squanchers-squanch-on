-- SPDX-License-Identifier: MIT
-- Per-race, gender, shapeshift-form, mount, and vehicle shoulder camera offset
-- factors (ns.CameraShoulderFix).
--
-- Shoulder-offset factors by race/sex/model/form/mount/vehicle are incorporated
-- from CameraOverShoulderFix by LudiusMaximus (MIT License, Copyright 2018-2024
-- LudiusMaximus; see LICENSES/CameraOverShoulderFix-MIT.txt).
local _, ns = ...

-- Camera.lua's Aim Convergence scale (1.11 yards per shoulder unit, rev 6) was
-- empirically calibrated in game on a Classic hunched Orc male (model factor
-- 0.975 in CameraOverShoulderFix). Using 0.975 as the calibration baseline
-- means:
--   * On a Classic hunched Orc male: CVar ratio = 0.975 / 0.975 = 1.000.
--   * On any other race, sex, posture, shapeshift form, mount, or vehicle:
--       CVar = clamp(raw * effectiveFactor / BASELINE_REACH, -15, 15)
--       PhysicalOffset(CVar) = CVar * (BASELINE_REACH / effectiveFactor)
--     keeping visual framing identical across models while giving Camera.lua's
--     Aim Convergence, reticle follow, and navigation gauge the exact true
--     world-space shift (even if the CVar clamps at +/-15 on extreme mounts).
local BASELINE_REACH = 0.975

local Fix = {
    tall = 1.0,
    reach = BASELINE_REACH,
    baseline = BASELINE_REACH,
    mounted = false,
    onTaxi = false,
    inVehicle = false,
    form = 0,
    race = nil,
    sex = 2,
    modelId = nil,
    mountId = nil,
    lastActiveMount = nil,
    source = 'default',
    refreshed = false,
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

-- CameraOverShoulderFix exact player/illusion modelFileID factors.
-- Higher factor means a given test_cameraOverShoulder CVar shifts less in world
-- yards; multiplying the CVar by (factor / BASELINE_REACH) keeps world shift constant.
local PLAYER_MODEL_FACTORS = {
    -- Alliance core races
    [1011653] = 1.26,   -- Human male
    [1000764] = 1.458,  -- Human female
    [878772]  = 1.15,   -- Dwarf male
    [950080]  = 1.428,  -- Dwarf female
    [974343]  = 1.20,   -- NightElf male
    [921844]  = 1.38,   -- NightElf female
    [900914]  = 1.392,  -- Gnome male
    [940356]  = 1.403,  -- Gnome female
    [1005887] = 0.962,  -- Draenei male
    [1022598] = 1.28,   -- Draenei female
    [307454]  = 0.936,  -- Worgen male
    [307453]  = 1.182,  -- Worgen female
    -- Alliance allied races
    [1734034] = 1.337,  -- VoidElf male
    [1733758] = 1.41,   -- VoidElf female
    [1620605] = 0.965,  -- LightforgedDraenei male
    [1593999] = 1.28,   -- LightforgedDraenei female
    [1890765] = 1.14,   -- DarkIronDwarf male
    [1890763] = 1.45,   -- DarkIronDwarf female
    [1721003] = 0.999,  -- KulTiran male
    [1886724] = 1.20,   -- KulTiran female
    [2622502] = 1.421,  -- Mechagnome male
    [2564806] = 1.453,  -- Mechagnome female
    -- Horde core races
    [1968587] = 1.00,   -- (Maghar)Orc male (upright)
    [917116]  = 0.975,  -- (Maghar)Orc male (hunched)
    [949470]  = 1.229,  -- (Maghar)Orc female
    [959310]  = 1.22,   -- Scourge male
    [997378]  = 1.362,  -- Scourge female
    [968705]  = 0.90,   -- Tauren male
    [986648]  = 1.10,   -- Tauren female
    [1022938] = 0.98,   -- Troll male
    [1018060] = 1.25,   -- Troll female
    [1100087] = 1.337,  -- BloodElf male
    [1100258] = 1.41,   -- BloodElf female
    [119376]  = 1.31,   -- Goblin male
    [119369]  = 1.30,   -- Goblin female
    -- Horde allied races
    [1814471] = 1.198,  -- Nightborne male
    [1810676] = 1.267,  -- Nightborne female
    [1630218] = 0.90,   -- HighmountainTauren male
    [1630402] = 1.10,   -- HighmountainTauren female
    [1630447] = 1.046,  -- ZandalariTroll male
    [1662187] = 1.077,  -- ZandalariTroll female
    [1890761] = 1.21,   -- Vulpera male
    [1890759] = 1.21,   -- Vulpera female
    -- Pandaren & Dracthyr
    [535052]  = 0.95,   -- Pandaren male
    [589715]  = 1.07,   -- Pandaren female
    [4207724] = 0.721,  -- Dracthyr dragon form
    [4220448] = 1.455,  -- Dracthyr visage female
    [4395382] = 1.33,   -- Dracthyr visage male
    -- Non-player illusion models
    [118653]  = 1.03,   -- Dragonmaw Fel Orc male
    [124118]  = 0.87,   -- Furbolg Form (Stave of Fur and Claw)
    [124640]  = 1.00,   -- Soul Conduit transport visual
    [1113034] = 1.20,   -- Murloc Costume
}

-- Fallback per-race shoulder factors: { male, female } when GetModelFileID()
-- is unavailable or unmapped on Classic/Forever builds.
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

-- Druid shapeshift form factors from CameraOverShoulderFix (race -> sex -> formId).
-- Form IDs: 1=Cat, 2=Tree, 3=Travel, 4=Aquatic, 5=Bear, 27=Swift Flight, 29=Flight, 31=Moonkin.
local DRUID_FORM_FACTORS = {
    Tauren = {
        [2] = { [1] = 0.862, [2] = 0.78, [3] = 0.888, [4] = 0.71, [5] = 0.83, [27] = 0.532, [29] = 0.545, [31] = 0.933 },
        [3] = { [1] = 0.788, [2] = 0.715, [3] = 0.815, [4] = 0.651, [5] = 0.76, [27] = 0.49, [29] = 0.49, [31] = 0.853 },
    },
    Troll = {
        [2] = { [1] = 0.685, [2] = 0.633, [3] = 0.639, [4] = 0.513, [5] = 0.675, [27] = 0.355, [29] = 0.355, [31] = 0.771 },
        [3] = { [1] = 0.685, [2] = 0.633, [3] = 0.639, [4] = 0.513, [5] = 0.675, [27] = 0.355, [29] = 0.355, [31] = 0.771 },
    },
    HighmountainTauren = {
        [2] = { [1] = 0.858, [2] = 0.776, [3] = 0.881, [4] = 0.71, [5] = 0.827, [27] = 0.587, [29] = 0.587, [31] = 1.00 },
        [3] = { [1] = 0.778, [2] = 0.706, [3] = 0.804, [4] = 0.644, [5] = 0.75, [27] = 0.532, [29] = 0.532, [31] = 0.905 },
    },
    ZandalariTroll = {
        [2] = { [1] = 0.596, [2] = 0.844, [3] = 0.431, [4] = 0.319, [5] = 0.605, [27] = 0.507, [29] = 0.507, [31] = 0.701 },
        [3] = { [1] = 0.601, [2] = 0.855, [3] = 0.433, [4] = 0.321, [5] = 0.61, [27] = 0.513, [29] = 0.513, [31] = 0.71 },
    },
    NightElf = {
        [2] = { [1] = 0.739, [2] = 0.634, [3] = 0.66, [4] = 0.512, [5] = 0.688, [27] = 0.383, [29] = 0.383, [31] = 0.773 },
        [3] = { [1] = 0.75, [2] = 0.641, [3] = 0.67, [4] = 0.519, [5] = 0.698, [27] = 0.388, [29] = 0.388, [31] = 0.785 },
    },
    Worgen = {
        [2] = { [1] = 0.689, [2] = 0.63, [3] = 0.663, [4] = 0.515, [5] = 0.68, [27] = 0.38, [29] = 0.38, [31] = 0.72 },
        [3] = { [1] = 0.685, [2] = 0.63, [3] = 0.66, [4] = 0.515, [5] = 0.678, [27] = 0.38, [29] = 0.38, [31] = 0.72 },
    },
    KulTiran = {
        [2] = { [1] = 0.689, [2] = 0.844, [3] = 0.64, [4] = 0.455, [5] = 0.663, [27] = 1.055, [29] = 1.055, [31] = 0.80 },
        [3] = { [1] = 0.689, [2] = 0.849, [3] = 0.642, [4] = 0.457, [5] = 0.663, [27] = 1.055, [29] = 1.055, [31] = 0.80 },
    },
}

local DH_META_FACTORS = {
    BloodElf = { [2] = { Havoc = 0.52, Vengeance = 0.74 }, [3] = { Havoc = 0.57, Vengeance = 0.87 } },
    NightElf = { [2] = { Havoc = 0.52, Vengeance = 0.74 }, [3] = { Havoc = 0.61, Vengeance = 0.91 } },
}

local MOUNT_FACTORS = {
    [6]   = 7.74, -- Brown Horse
    [17]  = 7.6,  -- Felsteed
    [19]  = 6.0,  -- Dire Wolf
    [71]  = 4.7,  -- Gray Kodo
    [72]  = 4.7,  -- Brown Kodo
    [76]  = 4.3,  -- Black War Kodo
    [101] = 4.3,  -- Great White Kodo
    [102] = 4.3,  -- Great Gray Kodo
    [103] = 4.3,  -- Great Brown Kodo
    [152] = 6.45, -- Red Hawkstrider
    [157] = 6.45, -- Purple Hawkstrider
    [158] = 6.45, -- Blue Hawkstrider
    [159] = 6.45, -- Black Hawkstrider
    [203] = 5.71, -- Cenarion War Hippogryph
    [268] = 2.5,  -- Albino Drake
    [309] = 4.7,  -- White Kodo
    [310] = 6.1,  -- Black Wolf
    [435] = 7.6,  -- Mountain Horse
    [547] = 5.7,  -- Hearthsteed
    [651] = 5.6,  -- Warlord's Deathwheel
    [780] = 5.4,  -- Felsaber
    [934] = 5.75, -- Swift Spectral Hippogryph
}

local VEHICLE_FACTORS = {
    [35129]  = 0.38, -- Reprogrammed Shredder
    [40854]  = 0.20, -- River Boat
    [113042] = 1.00,
    [113101] = 1.00,
    [114281] = 1.00,
    [235294] = 1.00,
}

-- Shapeshift form height overrides (Cat, Travel, Aquatic, Bear, Ghost Wolf, Flight, Moonkin).
local FORM_HEIGHT = { [1] = 0.70, [2] = 1.10, [3] = 0.80, [4] = 0.70, [5] = 0.90, [16] = 0.65, [27] = 0.80, [29] = 0.80, [31] = 1.15 }
local GHOST_WOLF_REACH = 0.758
local MOUNT_HEIGHT_DELTA = 0.35
local MOUNT_REACH = 6.0
local TAXI_REACH = 2.5

local modelFrame

local function public(v)
    return not (_G.issecretvalue and _G.issecretvalue(v))
end

local function hasAuraBySpellID(spellId)
    local api = _G.C_UnitAuras
    if not (api and api.GetPlayerAuraBySpellID) then return false end
    local ok, aura = pcall(api.GetPlayerAuraBySpellID, spellId)
    return ok and public(aura) and aura ~= nil
end

local function readModelFileID()
    if not _G.CreateFrame then return nil end
    if not modelFrame then
        local ok, frame = pcall(CreateFrame, 'PlayerModel')
        if ok and frame then modelFrame = frame else return nil end
    end
    if modelFrame.ClearModel then pcall(modelFrame.ClearModel, modelFrame) end
    local okSet = pcall(modelFrame.SetUnit, modelFrame, 'player')
    if not okSet then return nil end
    local okId, id = pcall(modelFrame.GetModelFileID, modelFrame)
    if okId and public(id) and type(id) == 'number' and id > 0 then return id end
    return nil
end

local function activeMountID(self)
    local journal = _G.C_MountJournal
    if not (journal and journal.GetMountInfoByID) then return nil end
    if self.lastActiveMount then
        local ok, _, _, _, active = pcall(journal.GetMountInfoByID, self.lastActiveMount)
        if ok and public(active) and active == true then
            return self.lastActiveMount
        end
    end
    if not journal.GetMountIDs then return nil end
    local okIds, ids = pcall(journal.GetMountIDs)
    if not (okIds and type(ids) == 'table') then return nil end
    for i = 1, #ids do
        local id = ids[i]
        local ok, _, _, _, active = pcall(journal.GetMountInfoByID, id)
        if ok and public(active) and active == true then
            self.lastActiveMount = id
            return id
        end
    end
    return nil
end

local function vehicleIDFromGUID(guid)
    if not (guid and public(guid) and type(guid) == 'string') then return nil end
    if _G.strsplit then
        local _, _, _, _, _, id = strsplit('-', guid)
        return tonumber(id)
    end
    local parts = {}
    for seg in guid:gmatch('[^-]+') do parts[#parts + 1] = seg end
    return tonumber(parts[6])
end

function Fix:Refresh()
    local race
    if _G.UnitRace then
        local ok, _, token = pcall(UnitRace, 'player')
        if ok and public(token) and type(token) == 'string' and token ~= '' then race = token end
    end
    local sex = 2
    if _G.UnitSex then
        local ok, s = pcall(UnitSex, 'player')
        if ok and public(s) and type(s) == 'number' and (s == 2 or s == 3) then sex = s end
    end
    local englishClass
    if _G.UnitClass then
        local ok, _, cls = pcall(UnitClass, 'player')
        if ok and public(cls) and type(cls) == 'string' then englishClass = cls end
    end
    local form = 0
    if _G.GetShapeshiftFormID then
        local ok, f = pcall(GetShapeshiftFormID, true)
        if not ok then ok, f = pcall(GetShapeshiftFormID) end
        if ok and public(f) and type(f) == 'number' then form = f end
    end
    local inVehicle = false
    if _G.UnitInVehicle then
        local ok, v = pcall(UnitInVehicle, 'player')
        if ok and public(v) and v == true then inVehicle = true end
    end
    local mounted = false
    if _G.IsMounted then
        local ok, m = pcall(IsMounted)
        if ok and public(m) and m == true then mounted = true end
    end
    local onTaxi = false
    if _G.UnitOnTaxi then
        local ok, t = pcall(UnitOnTaxi, 'player')
        if ok and public(t) and t == true then onTaxi = true end
    end

    local tall = RACE_HEIGHT[race or ''] or 1.0
    local racePair = RACE_REACH[race or '']
    local raceFactor = racePair and racePair[sex == 3 and 2 or 1] or BASELINE_REACH
    local modelId = readModelFileID()
    local modelFactor = modelId and PLAYER_MODEL_FACTORS[modelId] or nil
    local reach = modelFactor or raceFactor
    local mountId = nil
    local source = modelFactor and ('model:' .. tostring(modelId)) or (racePair and 'race' or 'default')

    -- Priority matches CameraOverShoulderFix: vehicle > mount/taxi > shapeshift > normal/metamorphosis.
    if inVehicle then
        local okG, vGuid
        if _G.UnitGUID then okG, vGuid = pcall(UnitGUID, 'vehicle') end
        local vid = okG and vehicleIDFromGUID(vGuid) or nil
        if vid and VEHICLE_FACTORS[vid] then
            reach = VEHICLE_FACTORS[vid]
            source = 'vehicle:' .. tostring(vid)
        else
            -- Unknown vehicle: keep baseline pass-through instead of zeroing the camera.
            reach = BASELINE_REACH
            source = 'vehicle:unknown'
        end
    elseif mounted then
        tall = tall + MOUNT_HEIGHT_DELTA
        if onTaxi then
            reach = TAXI_REACH
            source = 'taxi'
        else
            mountId = activeMountID(self)
            if mountId and MOUNT_FACTORS[mountId] then
                reach = MOUNT_FACTORS[mountId]
                source = 'mount:' .. tostring(mountId)
            elseif not mountId and hasAuraBySpellID(87840) then
                -- Worgen Running Wild
                local wf = modelFactor or (RACE_REACH.Worgen and RACE_REACH.Worgen[sex == 3 and 2 or 1]) or raceFactor
                reach = wf * 10
                source = 'mount:running-wild'
            elseif not mountId and hasAuraBySpellID(40212) then
                -- Dragonmaw Nether Drake
                reach = 2.5
                source = 'mount:nether-drake'
            elseif not mountId and hasAuraBySpellID(386196) then
                -- Dracthyr Soar
                local df = modelFactor or (RACE_REACH.Dracthyr and RACE_REACH.Dracthyr[sex == 3 and 2 or 1]) or raceFactor
                reach = df * 10
                source = 'mount:soar'
            else
                reach = MOUNT_REACH
                source = mountId and ('mount:default(' .. tostring(mountId) .. ')') or 'mount:default'
            end
        end
    elseif form ~= 0 and form ~= 30 then
        -- Form 30 is Stealth (not a model change).
        if englishClass == 'DRUID' then
            local byRace = DRUID_FORM_FACTORS[race or '']
            local bySex = byRace and byRace[sex]
            if bySex and bySex[form] then
                reach = bySex[form]
                tall = FORM_HEIGHT[form] or tall
                source = 'druid-form:' .. tostring(form)
            end
        elseif form == 16 then
            reach = GHOST_WOLF_REACH
            tall = FORM_HEIGHT[16] or tall
            source = 'ghost-wolf'
        end
    elseif englishClass == 'DEMONHUNTER' then
        local byRace = DH_META_FACTORS[race or '']
        local bySex = byRace and byRace[sex]
        if bySex and hasAuraBySpellID(162264) and bySex.Havoc then
            reach = bySex.Havoc
            source = 'dh:havoc'
        elseif bySex and hasAuraBySpellID(187827) and bySex.Vengeance then
            reach = bySex.Vengeance
            source = 'dh:vengeance'
        end
    end

    local changed = (tall ~= self.tall) or (reach ~= self.reach)
        or (mounted ~= self.mounted) or (onTaxi ~= self.onTaxi)
        or (inVehicle ~= self.inVehicle) or (form ~= self.form)
        or (race ~= self.race) or (sex ~= self.sex) or (modelId ~= self.modelId)
    self.race, self.sex, self.form = race, sex, form
    self.mounted, self.onTaxi, self.inVehicle = mounted, onTaxi, inVehicle
    self.modelId, self.mountId, self.source = modelId, mountId, source
    self.tall, self.reach = tall, reach
    if race ~= nil or mounted or inVehicle then self.refreshed = true end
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

-- Returns WoW's active model factor for a shoulder offset of the given sign.
-- Handles the persistent Blizzard client bug documented in CameraOverShoulderFix
-- where negative test_cameraOverShoulder offsets shift 10x further while mounted.
function Fix:EffectiveFactor(value)
    if not self.refreshed then self:Refresh() end
    local factor = (self.reach and self.reach > 0.05) and self.reach or BASELINE_REACH
    if self.mounted and type(value) == 'number' and value < 0 then
        factor = factor / 10
    end
    return factor
end

function Fix:ScaleRatio(value)
    return self:EffectiveFactor(value) / BASELINE_REACH
end

-- Normalizes a configured test_cameraOverShoulder value for the active
-- race/gender/posture/form/mount/vehicle so the camera sits at the exact same
-- world-space sideways offset as Camera.lua's calibrated Orc baseline.
function Fix:Compensate(rawOffset)
    if type(rawOffset) ~= 'number' or rawOffset == 0 then return rawOffset end
    local factor = self:EffectiveFactor(rawOffset)
    local scaled = rawOffset * (factor / BASELINE_REACH)
    if scaled > 15 then scaled = 15 elseif scaled < -15 then scaled = -15 end
    return scaled
end

-- Converts an actual test_cameraOverShoulder CVar value back to its
-- Orc-baseline physical equivalent so Camera.lua's Aim Convergence
-- (offset * cfg.converge.scale) always uses the true world-space shift,
-- cancelling CVar compensation exactly and staying accurate if clamped at +/-15.
function Fix:PhysicalOffset(cvarOffset)
    if type(cvarOffset) ~= 'number' or cvarOffset == 0 then return cvarOffset end
    local factor = self:EffectiveFactor(cvarOffset)
    return cvarOffset * (BASELINE_REACH / factor)
end

function Fix:Describe(sampleValue)
    if not self.refreshed then self:Refresh() end
    local factor = self:EffectiveFactor(sampleValue or 1)
    local ratio = factor / BASELINE_REACH
    local tag = (self.race or '?') .. '/' .. (self.sex == 3 and 'F' or 'M')
    if self.inVehicle then tag = tag .. ' vehicle'
    elseif self.mounted then tag = tag .. (self.onTaxi and ' taxi' or ' mounted')
    elseif self.form and self.form ~= 0 and self.form ~= 30 then tag = tag .. ' form=' .. tostring(self.form) end
    return ('%s factor=%.3f (x%.3f, %s)'):format(tag, factor, ratio, tostring(self.source or 'default'))
end

-- Computes the approximate screen-space offset (dx, dy from UIParent CENTER)
-- to anchor a floating player frame cleanly beneath the character's feet.
local REF_ZOOM, FEET_FRAC, TRAVEL_FRAC, SIDE_FRAC, FAR_SIDE = 7.0, 0.25, 0.65, 0.15, 2.2
function Fix:CharacterOffset(zoom, floorMargin)
    if not self.refreshed then self:Refresh() end
    local h = (UIParent and UIParent.GetHeight and UIParent:GetHeight()) or 1080
    local z = (type(zoom) == 'number' and zoom > 0.5) and zoom or REF_ZOOM
    local near = REF_ZOOM / z
    local getCVar = (C_CVar and C_CVar.GetCVar) or GetCVar
    local shoulder = tonumber(getCVar and getCVar('test_cameraOverShoulder')) or 0
    local factor = self:EffectiveFactor(shoulder)
    local side = shoulder / factor
    local dx = -SIDE_FRAC * side * math.min(near, FAR_SIDE) * h
    local rawY = FEET_FRAC * (self.tall or 1.0) * (near >= 1 and near or (1 - TRAVEL_FRAC * (1 - near))) * h
    local maxDown = math.max(60, h * 0.5 - (floorMargin or 150))
    local dy = -math.min(rawY, maxDown)
    return dx, dy
end

if _G.CreateFrame then
    local events = CreateFrame('Frame')
    for _, ev in ipairs({
        'PLAYER_ENTERING_WORLD',
        'PLAYER_LOGIN',
        'UPDATE_SHAPESHIFT_FORM',
        'PLAYER_MOUNT_DISPLAY_CHANGED',
        'UNIT_ENTERED_VEHICLE',
        'UNIT_EXITED_VEHICLE',
        'UNIT_MODEL_CHANGED',
    }) do
        pcall(events.RegisterEvent, events, ev)
    end
    events:SetScript('OnEvent', function(_, event, unit)
        if event == 'UNIT_MODEL_CHANGED' and unit ~= 'player' then return end
        Fix:Refresh()
    end)
end
