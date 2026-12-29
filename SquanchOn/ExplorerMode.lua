-- SPDX-License-Identifier: MIT
-- Explorer Mode: smoothly fades out selected HUD surfaces while peacefully
-- exploring and reveals them cleanly on combat, targeting, resource/health
-- changes, casts, chat activity, hover, or hold-to-peek.
--
-- Combat-safe by construction: writes alpha only (never Show/Hide/SetPoint/
-- SetParent on protected frames) and guards all Midnight/Forever secret values.
local _, ns = ...
local Explorer = {}
ns.ExplorerMode = Explorer

Explorer.defaults = {
    enabled = true,
    hiddenAlpha = 0.0,
    lingerDelay = 2.0,
    fadeInTime = 0.18,
    fadeOutTime = 0.65,
    -- Reveal triggers
    wakeCombat = true,
    wakeHostileTarget = true,
    wakeFriendlyTarget = false,
    wakeFocus = true,
    wakeLowHealth = true,
    wakePower = true,
    wakeCasting = true,
    wakeHover = true,
    wakeInstance = true,
    wakeGroup = false,
    wakeVehicle = true,
    wakeChatActivity = true,
    -- Per-surface fade toggles
    surfaces = {
        bars = true,
        player = true,
        auras = true,
        tracker = false,
        meter = true,
        chat = true,
        minimap = false,
        group = false,
    },
}

local LIMITS = {
    hiddenAlpha = { 0.0, 0.5 },
    lingerDelay = { 0.0, 8.0 },
    fadeInTime  = { 0.05, 1.0 },
    fadeOutTime = { 0.1, 3.0 },
}

local POLL_IDLE = 0.10
local POLL_MOVING = 0.05
local LOGIN_GRACE = 3.0
local CAST_LINGER = 1.0
local CHAT_LINGER = 10.0
local SECRET_HP_WINDOW = 5.1
local BAR_HOVER_PAD = 14
local PANEL_HOVER_PAD = 12

local ACTION_BAR_NAMES = {
    "MainActionBar", "MultiBarBottomRight", "MultiBarRight", "MultiBarLeft",
    "PetActionBar", "StanceBar", "PossessActionBar",
}
local ACTION_BAR_SET = {}
for _, name in ipairs(ACTION_BAR_NAMES) do ACTION_BAR_SET[name] = true end

local PLAYER_UF_KEYS = { player = true, pet = true, pettarget = true }
local GROUP_UF_KEYS = {
    party = true, raid1 = true, raid2 = true, raid3 = true,
    raidpet = true, tank = true, assist = true,
}

-- Power types whose resting state is full vs zero.
local FULL_REST_POWER = { [0] = true, [2] = true, [3] = true } -- Mana, Focus, Energy
local ZERO_REST_POWER = { [1] = true, [6] = true, [8] = true, [11] = true, [13] = true, [17] = true, [18] = true }

local INSTANCE_TYPES = {
    party = true, raid = true, pvp = true, arena = true, scenario = true, delve = true,
}

local CHAT_DOCK_FRAMES = {
    "CharacterFrame", "SocialUIFrame", "LFGParentFrame",
    "SquancherCompanionDrawer", "SquancherCompanionOptionsDrawer",
    "SquancherVoiceBar", "SquanchOnCompanionLootDrawer", "SquancherCompanionLootDrawer",
}

local MINIMAP_GUARD_FRAMES = {
    "WorldMapFrame", "SquanchOnBags",
    "SquanchOnMinimapThinkingGraph", "SquanchOnActionTraceTooltip",
}

local WAKE_EVENTS = {
    "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED",
    "PLAYER_TARGET_CHANGED", "PLAYER_FOCUS_CHANGED",
    "PLAYER_DEAD", "PLAYER_ALIVE", "PLAYER_UNGHOST",
    "ZONE_CHANGED_NEW_AREA", "GROUP_ROSTER_UPDATE",
    "CURSOR_CHANGED", "ACTIONBAR_SHOWGRID", "ACTIONBAR_HIDEGRID",
    "UPDATE_OVERRIDE_ACTIONBAR", "UPDATE_POSSESS_BAR",
    "UNIT_ENTERED_VEHICLE", "UNIT_EXITED_VEHICLE",
}

local PLAYER_UNIT_EVENTS = {
    "UNIT_HEALTH", "UNIT_MAXHEALTH",
    "UNIT_POWER_UPDATE", "UNIT_MAXPOWER", "UNIT_DISPLAYPOWER",
    "UNIT_SPELLCAST_START", "UNIT_SPELLCAST_STOP",
    "UNIT_SPELLCAST_CHANNEL_START", "UNIT_SPELLCAST_CHANNEL_STOP",
    "UNIT_SPELLCAST_SUCCEEDED", "UNIT_SPELLCAST_INTERRUPTED", "UNIT_SPELLCAST_FAILED",
}

local CHAT_WAKE_EVENTS = {
    "CHAT_MSG_WHISPER", "CHAT_MSG_BN_WHISPER",
    "CHAT_MSG_PARTY", "CHAT_MSG_PARTY_LEADER",
    "CHAT_MSG_RAID", "CHAT_MSG_RAID_LEADER", "CHAT_MSG_RAID_WARNING",
    "CHAT_MSG_INSTANCE_CHAT", "CHAT_MSG_INSTANCE_CHAT_LEADER",
    "CHAT_MSG_GUILD", "CHAT_MSG_OFFICER",
    "CHAT_MSG_SAY", "CHAT_MSG_YELL", "CHAT_MSG_EMOTE", "CHAT_MSG_TEXT_EMOTE",
}
local CHAT_EVENT_SET = {}
for _, ev in ipairs(CHAT_WAKE_EVENTS) do CHAT_EVENT_SET[ev] = true end

local CAST_EVENT_SET = {
    UNIT_SPELLCAST_START = true, UNIT_SPELLCAST_STOP = true,
    UNIT_SPELLCAST_CHANNEL_START = true, UNIT_SPELLCAST_CHANNEL_STOP = true,
    UNIT_SPELLCAST_SUCCEEDED = true, UNIT_SPELLCAST_INTERRUPTED = true,
    UNIT_SPELLCAST_FAILED = true,
}

-- Helpers --------------------------------------------------------------------
local function isSecret(v)
    return _G.issecretvalue and _G.issecretvalue(v) or false
end

local function isNum(v)
    return not isSecret(v) and type(v) == "number" and v == v
end

local function isTruthy(v)
    return not isSecret(v) and v and true or false
end

local function clamp(v, lo, hi)
    if v < lo then return lo end
    if v > hi then return hi end
    return v
end

local function isShown(frame)
    return frame ~= nil and frame.IsShown ~= nil and frame:IsShown() == true
end

local function setAlphaIfChanged(frame, alpha)
    if not frame or not frame.SetAlpha then return false end
    local cur = frame:GetAlpha()
    if isNum(cur) and math.abs(cur - alpha) < 0.0005 then return false end
    frame:SetAlpha(alpha)
    return true
end

local function isHovering(frame, padUI)
    if not frame or not frame.IsVisible or not frame:IsVisible() then return false end
    if not padUI or padUI <= 0 then return frame:IsMouseOver() == true end
    local fScale = frame.GetEffectiveScale and frame:GetEffectiveScale()
    local uScale = _G.UIParent and _G.UIParent:GetEffectiveScale() or 1
    local pad = (isNum(fScale) and fScale > 0) and (padUI * uScale / fScale) or padUI
    return frame:IsMouseOver(pad, -pad, -pad, pad) == true
end

-- Sparse settings in ns.db.explorer ------------------------------------------
local function parseKey(key)
    if type(key) ~= "string" then return key, nil end
    local sub = key:match("^surfaces%.(.+)$")
    if sub then return "surfaces", sub end
    return key, nil
end

function Explorer:Default(key)
    local top, sub = parseKey(key)
    if sub then return self.defaults.surfaces[sub] end
    return self.defaults[top]
end

function Explorer:Setting(key)
    local top, sub = parseKey(key)
    local store = ns.db and type(ns.db.explorer) == "table" and ns.db.explorer or nil
    local val
    if sub then
        local surf = store and type(store.surfaces) == "table" and store.surfaces or nil
        if surf and surf[sub] ~= nil then val = surf[sub] else val = self.defaults.surfaces[sub] end
    else
        if store and store[top] ~= nil then val = store[top] else val = self.defaults[top] end
    end
    local lim = not sub and LIMITS[top]
    if lim and type(val) == "number" then return clamp(val, lim[1], lim[2]) end
    return val
end

function Explorer:Set(key, value)
    if not ns.db then return end
    local top, sub = parseKey(key)
    local lim = not sub and LIMITS[top]
    if lim and type(value) == "number" then value = clamp(value, lim[1], lim[2]) end
    local def = self:Default(key)
    local store = type(ns.db.explorer) == "table" and ns.db.explorer or nil
    if sub then
        if value == def then
            if store and type(store.surfaces) == "table" then
                store.surfaces[sub] = nil
                if next(store.surfaces) == nil then store.surfaces = nil end
                if next(store) == nil then ns.db.explorer = nil end
            end
        else
            if not store then store = {}; ns.db.explorer = store end
            if type(store.surfaces) ~= "table" then store.surfaces = {} end
            store.surfaces[sub] = value
        end
    else
        if value == def then
            if store then
                store[top] = nil
                if next(store) == nil then ns.db.explorer = nil end
            end
        else
            if not store then store = {}; ns.db.explorer = store end
            store[top] = value
        end
    end
    self:RefreshSettings()
end

function Explorer:IsEnabled()
    return self:Setting("enabled") == true
end

function Explorer:OwnsPlayerFrame()
    return self:IsEnabled() and self:Setting("surfaces.player") == true
end

-- Channel & runtime state ----------------------------------------------------
local CHANNEL_ORDER = { "bars", "side", "chat", "minimap" }
local channels = {}
for _, name in ipairs(CHANNEL_ORDER) do
    channels[name] = { alpha = 1.0, target = 1.0, wasAwake = false, lingerUntil = 0, applied = nil }
end

local touched = {
    auras = false,
    tracker = false,
    meter = false,
    chat = false,
    minimap = false,
    group = false,
}

local peekActive = false
local dialogueActive = false
local castWakeUntil = 0
local lastPlayerHealthEvent = 0
local activeEvents = false
local layoutHooked = false
local moving = false
local pollAccum = 0
local lastReasons = {}

local events = CreateFrame("Frame")
local driver = CreateFrame("Frame")
driver:Hide()

-- Surface classification & public alpha queries ------------------------------
local function isActionBarFrame(frame)
    local name = frame and frame.GetName and frame:GetName()
    return name ~= nil and ACTION_BAR_SET[name] == true
end

local function isPlayerOrPetUF(frame)
    if not frame then return false end
    if frame == _G.SquanchOnUF_Player or frame == _G.SquanchOnUF_Pet or frame == _G.SquanchOnUF_PetTarget then
        return true
    end
    local key = frame.squancherKey
    return key ~= nil and PLAYER_UF_KEYS[key] == true
end

local function isGroupUF(frame)
    local key = frame and frame.squancherKey
    if not key then return false end
    return GROUP_UF_KEYS[key] == true or key:match("^raid%d") ~= nil or key:match("^party_") ~= nil
end

local function isDriving()
    return Explorer:IsEnabled() or dialogueActive or moving
end

local function surfaceWant(key, ch)
    if dialogueActive then return true end
    if Explorer:IsEnabled() and Explorer:Setting("surfaces." .. key) then return true end
    return touched[key] and ch and ch.alpha < 0.999 or false
end

function Explorer:GetAlphaForBar(frame)
    if not isDriving() or not frame then return 1 end
    if frame == _G.BagsBar then
        if not surfaceWant("minimap", channels.minimap) then return 1 end
        local panel = ns.MinimapPanel and ns.MinimapPanel.frame
        -- Parent panel already multiplies BagsBar alpha; avoid squaring.
        if panel and frame:GetParent() == panel then return 1 end
        return channels.minimap.alpha
    end
    if frame == _G.MicroMenuContainer then
        if not surfaceWant("chat", channels.chat) then return 1 end
        local panel = ns.DarkSkin and ns.DarkSkin.chatPanel
        if panel and frame:GetParent() == panel then return 1 end
        return channels.chat.alpha
    end
    if isActionBarFrame(frame) and (dialogueActive or (self:IsEnabled() and self:Setting("surfaces.bars")) or (moving and channels.bars.alpha < 0.999)) then
        return channels.bars.alpha
    end
    return 1
end

function Explorer:GetAlphaForUnitFrame(frame)
    if not isDriving() or not frame then return 1 end
    if isPlayerOrPetUF(frame) then
        return (dialogueActive or (self:IsEnabled() and self:Setting("surfaces.player")) or (moving and channels.bars.alpha < 0.999)) and channels.bars.alpha or 1
    end
    if isGroupUF(frame) then
        return (dialogueActive or (self:IsEnabled() and self:Setting("surfaces.group")) or (touched.group and channels.bars.alpha < 0.999)) and channels.bars.alpha or 1
    end
    return 1
end

-- Wake evaluation ------------------------------------------------------------
local function isChatEditActive()
    if _G.ChatFrameUtil and _G.ChatFrameUtil.GetActiveWindow then
        if _G.ChatFrameUtil.GetActiveWindow() ~= nil then return true end
    end
    if _G.ChatEdit_GetActiveWindow then
        if _G.ChatEdit_GetActiveWindow() ~= nil then return true end
    end
    return false
end

local function isLowHealth(now)
    local cur = _G.UnitHealth and _G.UnitHealth("player")
    local maxH = _G.UnitHealthMax and _G.UnitHealthMax("player")
    if isNum(cur) and isNum(maxH) and maxH > 0 then
        return cur < (maxH * 0.99)
    end
    if _G.UnitHealthPercent and _G.CurveConstants and _G.CurveConstants.ScaleTo100 then
        local ok, pct = pcall(_G.UnitHealthPercent, "player", true, _G.CurveConstants.ScaleTo100)
        if ok and isNum(pct) then return pct < 99 end
    end
    return lastPlayerHealthEvent > 0 and (now - lastPlayerHealthEvent) <= SECRET_HP_WINDOW
end

local function isActivePower()
    if not (_G.UnitPowerType and _G.UnitPower and _G.UnitPowerMax) then return false end
    local pType = _G.UnitPowerType("player")
    if not isNum(pType) then return false end
    local cur = _G.UnitPower("player", pType)
    local maxP = _G.UnitPowerMax("player", pType)
    if not (isNum(cur) and isNum(maxP)) then return false end
    if FULL_REST_POWER[pType] then
        return maxP > 0 and cur < (maxP * 0.99)
    end
    if ZERO_REST_POWER[pType] then
        return cur > 0
    end
    return false
end

local function isCastingNow(now)
    if _G.UnitCastingInfo then
        local name = _G.UnitCastingInfo("player")
        if isSecret(name) or name ~= nil then
            castWakeUntil = math.max(castWakeUntil, now + CAST_LINGER)
            return true
        end
    end
    if _G.UnitChannelInfo then
        local name = _G.UnitChannelInfo("player")
        if isSecret(name) or name ~= nil then
            castWakeUntil = math.max(castWakeUntil, now + CAST_LINGER)
            return true
        end
    end
    return now < castWakeUntil
end

local function checkGlobalAlwaysWake()
    if peekActive then return "peek" end
    if _G.UnitIsDeadOrGhost and isTruthy(_G.UnitIsDeadOrGhost("player")) then return "dead" end
    if (_G.GetCursorInfo and _G.GetCursorInfo() ~= nil) or isShown(_G.SpellFlyout) then return "cursor" end
    if ns.LayoutEditor and ns.LayoutEditor.active then return "layout" end
    if isShown(ns.OptionsWindow and ns.OptionsWindow.frame)
        or isShown(ns.VisualMenu and ns.VisualMenu.frame)
        or isShown(_G.SquanchOnVisualMenu) then
        return "options"
    end
    if isShown(_G.GameMenuFrame) then return "menu" end
    if not dialogueActive and ns.IsMenuOpen and ns:IsMenuOpen() then return "menu" end
    return nil
end

local function checkGlobalTriggerWake(now)
    if Explorer:Setting("wakeCombat")
        and ((_G.InCombatLockdown and _G.InCombatLockdown())
            or (_G.UnitAffectingCombat and isTruthy(_G.UnitAffectingCombat("player")))) then
        return "combat"
    end
    if Explorer:Setting("wakeVehicle")
        and ((_G.UnitHasVehicleUI and isTruthy(_G.UnitHasVehicleUI("player")))
            or (_G.HasOverrideActionBar and isTruthy(_G.HasOverrideActionBar()))
            or (_G.IsPossessBarVisible and isTruthy(_G.IsPossessBarVisible()))) then
        return "vehicle"
    end
    if Explorer:Setting("wakeInstance") and _G.IsInInstance then
        local inInst, instType = _G.IsInInstance()
        if isTruthy(inInst) and INSTANCE_TYPES[instType] then return "instance" end
    end
    if Explorer:Setting("wakeGroup")
        and ((_G.IsInGroup and isTruthy(_G.IsInGroup())) or (_G.IsInRaid and isTruthy(_G.IsInRaid()))) then
        return "group"
    end
    if _G.UnitExists and isTruthy(_G.UnitExists("target"))
        and not (_G.UnitIsDeadOrGhost and isTruthy(_G.UnitIsDeadOrGhost("target"))) then
        if Explorer:Setting("wakeFriendlyTarget") then return "target" end
        if Explorer:Setting("wakeHostileTarget") and _G.UnitCanAttack and isTruthy(_G.UnitCanAttack("player", "target")) then
            return "hostile"
        end
    end
    if Explorer:Setting("wakeFocus") and _G.UnitExists and isTruthy(_G.UnitExists("focus")) then
        return "focus"
    end
    if Explorer:Setting("wakeLowHealth") and isLowHealth(now) then return "health" end
    if Explorer:Setting("wakePower") and isActivePower() then return "power" end
    if Explorer:Setting("wakeCasting") and isCastingNow(now) then return "casting" end
    return nil
end

local function checkChatGuardWake()
    if isChatEditActive() then return "chat-edit" end
    for _, name in ipairs(CHAT_DOCK_FRAMES) do
        if isShown(_G[name]) then return "chat-drawer" end
    end
    if ns.CompanionLootDrawer and isShown(ns.CompanionLootDrawer.frame) then return "chat-drawer" end
    if ns.CompanionReader and ns.IsCompanionReaderOpen and ns:IsCompanionReaderOpen() then return "reader" end
    if ns.CompanionDrawer and ns.CompanionDrawer.IsSpeaking and ns.CompanionDrawer:IsSpeaking() then return "companion" end
    return nil
end

local function checkMinimapGuardWake()
    for _, name in ipairs(MINIMAP_GUARD_FRAMES) do
        if isShown(_G[name]) then return "minimap-guard" end
    end
    if ns.MinimapPanel and ns.MinimapPanel.dragging then return "minimap-drag" end
    return nil
end

local function checkSideGuardWake()
    if isShown(_G.WorldMapFrame) then return "worldmap" end
    if ns.CompanionReader and ns.IsCompanionReaderOpen and ns:IsCompanionReaderOpen() then return "reader" end
    if isShown(_G.SquanchOnActionTraceTooltip) then return "trace" end
    return nil
end

local function checkBarsHover()
    if Explorer:Setting("surfaces.bars") then
        for _, name in ipairs(ACTION_BAR_NAMES) do
            if isHovering(_G[name], BAR_HOVER_PAD) then return true end
        end
    end
    if Explorer:Setting("surfaces.player") then
        local pf = _G.SquanchOnUF_Player
        if isHovering(pf, PANEL_HOVER_PAD)
            or (pf and (isHovering(pf.Buffs, PANEL_HOVER_PAD) or isHovering(pf.Debuffs, PANEL_HOVER_PAD)))
            or isHovering(_G.SquanchOnUF_Pet, PANEL_HOVER_PAD)
            or isHovering(_G.SquanchOnUF_PetTarget, PANEL_HOVER_PAD) then
            return true
        end
    end
    if Explorer:Setting("surfaces.auras") then
        if isHovering(_G.SquanchOnPlayerBuffs, PANEL_HOVER_PAD)
            or isHovering(_G.SquanchOnPlayerDebuffs, PANEL_HOVER_PAD) then
            return true
        end
    end
    if Explorer:Setting("surfaces.group") and ns.UnitFrames and ns.UnitFrames.objects then
        for _, uf in ipairs(ns.UnitFrames.objects) do
            if isGroupUF(uf) and isHovering(uf, PANEL_HOVER_PAD) then return true end
        end
    end
    return false
end

local function checkSideHover()
    if Explorer:Setting("surfaces.tracker") and ns.QuestDrawer then
        if isHovering(ns.QuestDrawer.frame, PANEL_HOVER_PAD)
            or isHovering(ns.QuestDrawer.handle, PANEL_HOVER_PAD + 20)
            or (not isShown(ns.QuestDrawer.frame) and ns.MinimapPanel and isHovering(ns.MinimapPanel.frame, PANEL_HOVER_PAD)) then
            return true
        end
    end
    if Explorer:Setting("surfaces.meter") and ns.MeterDrawer then
        if isHovering(ns.MeterDrawer.frame, PANEL_HOVER_PAD)
            or isHovering(ns.MeterDrawer.handle, PANEL_HOVER_PAD) then
            return true
        end
    end
    return false
end

local function checkChatHover()
    if not Explorer:Setting("surfaces.chat") then return false end
    local panel = ns.DarkSkin and ns.DarkSkin.chatPanel
    return isHovering(panel, PANEL_HOVER_PAD)
end

local function checkMinimapHover()
    if not Explorer:Setting("surfaces.minimap") then return false end
    local panel = ns.MinimapPanel and ns.MinimapPanel.frame
    if isHovering(panel, PANEL_HOVER_PAD) then return true end
    if isHovering(_G.SquanchOnMinimapButtons, PANEL_HOVER_PAD) then return true end
    return false
end

-- Surface application --------------------------------------------------------
local function isMinimapStripMouseOverOnly()
    local imp = ns.db and ns.db.auxiliaryImport
    local cfg = imp and (imp.minimapButtons or imp.SquareMinimapButtons)
    return not cfg or cfg.BarMouseOver ~= false
end

local function applyBars(force)
    local active = isDriving()
    local a = active and channels.bars.alpha or 1
    if not force and channels.bars.applied == a then return end
    channels.bars.applied = a

    if ns.NativeActionBars and ns.NativeActionBars.RefreshOpacity then
        ns.NativeActionBars:RefreshOpacity(true)
    end
    local UF = ns.UnitFrames
    if UF and UF.RefreshFade and UF.objects then
        local wantPlayer = active and (dialogueActive or (Explorer:IsEnabled() and Explorer:Setting("surfaces.player")))
        local wantGroup = active and (dialogueActive or (Explorer:IsEnabled() and Explorer:Setting("surfaces.group")))
        if wantGroup then touched.group = true end
        for _, frame in ipairs(UF.objects) do
            if isPlayerOrPetUF(frame) or (isGroupUF(frame) and (wantGroup or touched.group)) then
                UF:RefreshFade(frame, true)
            end
        end
        if not wantGroup and touched.group and a >= 0.999 then touched.group = false end
    end
    local wantAuras = active and surfaceWant("auras", channels.bars)
    if wantAuras or touched.auras then
        local auraAlpha = wantAuras and a or 1
        setAlphaIfChanged(_G.SquanchOnPlayerBuffs, auraAlpha)
        setAlphaIfChanged(_G.SquanchOnPlayerDebuffs, auraAlpha)
        touched.auras = wantAuras
    end
end

local function applySide(force)
    local active = isDriving()
    local a = active and channels.side.alpha or 1
    if not force and channels.side.applied == a then return end
    channels.side.applied = a

    local wantTracker = active and surfaceWant("tracker", channels.side)
    if wantTracker or touched.tracker then
        local ta = wantTracker and a or 1
        local qd = ns.QuestDrawer
        if qd then
            setAlphaIfChanged(qd.frame, ta)
            setAlphaIfChanged(qd.handle, ta)
        end
        touched.tracker = wantTracker
    end
    local wantMeter = active and surfaceWant("meter", channels.side)
    if wantMeter or touched.meter then
        local ma = wantMeter and a or 1
        local md = ns.MeterDrawer
        if md then
            setAlphaIfChanged(md.frame, ma)
            setAlphaIfChanged(md.handle, ma)
        end
        touched.meter = wantMeter
    end
end

local function applyChat(force)
    local active = isDriving()
    local a = active and channels.chat.alpha or 1
    if not force and channels.chat.applied == a then return end
    channels.chat.applied = a

    local wantChat = active and surfaceWant("chat", channels.chat)
    if wantChat or touched.chat then
        local ca = wantChat and a or 1
        local panel = ns.DarkSkin and ns.DarkSkin.chatPanel
        if panel then setAlphaIfChanged(panel, ca) end
        touched.chat = wantChat
    end
end

local function applyMinimap(force)
    local active = isDriving()
    local a = active and channels.minimap.alpha or 1
    if not force and channels.minimap.applied == a then return end
    channels.minimap.applied = a

    local wantMap = active and surfaceWant("minimap", channels.minimap)
    if wantMap or touched.minimap then
        local ma = wantMap and a or 1
        local panel = ns.MinimapPanel and ns.MinimapPanel.frame
        local changed = false
        if panel then
            changed = setAlphaIfChanged(panel, ma)
            if _G.Minimap then
                -- Keep linear fade via parent while ensuring Minimap's own local
                -- alpha reaches 0 at full hide and returns cleanly to 1 on wake.
                local mapLocal = (_G.Minimap:GetParent() == panel) and (ma <= 0.001 and 0 or 1) or ma
                setAlphaIfChanged(_G.Minimap, mapLocal)
            end
            if (changed or force) and _G.BagsBar and ns.DarkSkin and ns.DarkSkin.SyncControlAlphas then
                ns.DarkSkin:SyncControlAlphas(_G.BagsBar)
            end
        end
        local strip = _G.SquanchOnMinimapButtons
        if strip then
            if not isMinimapStripMouseOverOnly() then
                setAlphaIfChanged(strip, ma)
            elseif ma < 0.999 then
                local cur = strip:GetAlpha()
                if isNum(cur) and cur > ma then setAlphaIfChanged(strip, ma) end
            end
        end
        touched.minimap = wantMap
    end
end

local APPLIERS = {
    bars = applyBars,
    side = applySide,
    chat = applyChat,
    minimap = applyMinimap,
}

-- Core evaluation & animation step -------------------------------------------
local function evaluateTargets(now)
    if not Explorer:IsEnabled() and not dialogueActive then
        lastReasons = { bars = "off", side = "off", chat = "off", minimap = "off" }
        for _, name in ipairs(CHANNEL_ORDER) do
            local ch = channels[name]
            ch.target = 1.0
            ch.wasAwake = false
            ch.lingerUntil = 0
        end
        return
    end
    local hidden = Explorer:Setting("hiddenAlpha")
    local linger = Explorer:Setting("lingerDelay")
    local allowHover = Explorer:Setting("wakeHover") and not (_G.IsMouselooking and _G.IsMouselooking())

    local globalAlways = checkGlobalAlwaysWake()
    if dialogueActive then
        local combatWake = ((_G.InCombatLockdown and _G.InCombatLockdown())
            or (_G.UnitAffectingCombat and isTruthy(_G.UnitAffectingCombat("player")))) and "combat" or nil
        local globalReason = globalAlways or combatWake
        local reasons = {
            bars = globalReason,
            side = globalReason,
            chat = globalReason or (isChatEditActive() and "chat-edit" or nil),
            minimap = globalReason,
        }
        lastReasons = reasons
        for _, name in ipairs(CHANNEL_ORDER) do
            local ch = channels[name]
            ch.wasAwake = false
            ch.lingerUntil = 0
            ch.target = reasons[name] and 1.0 or hidden
        end
        return
    end
    local globalTrigger = not globalAlways and checkGlobalTriggerWake(now) or nil
    local globalReason = globalAlways or globalTrigger

    local sideHover = allowHover and checkSideHover() or false
    local sideGuard = checkSideGuardWake()
    local barsReason = globalReason or (allowHover and checkBarsHover() and "hover" or nil)
    local sideReason = globalReason or sideGuard or (sideHover and "hover" or nil)
    local chatReason = globalReason or checkChatGuardWake() or (allowHover and checkChatHover() and "hover" or nil)
    local minimapReason = globalReason or checkMinimapGuardWake()
        or (allowHover and checkMinimapHover() and "hover" or nil)
        -- Quest & Meter drawers are children of SquancherMinimapPanel; waking
        -- minimap on side wake ensures docked drawers remain visible when
        -- minimap hiding is enabled.
        or ((sideHover or sideGuard) and Explorer:Setting("surfaces.minimap") and "side-wake" or nil)

    local reasons = {
        bars = barsReason,
        side = sideReason,
        chat = chatReason,
        minimap = minimapReason,
    }
    lastReasons = reasons

    for _, name in ipairs(CHANNEL_ORDER) do
        local ch = channels[name]
        local reason = reasons[name]
        local rawAwake = reason ~= nil
        if rawAwake then
            -- Peek release fades back promptly without adding full lingerDelay.
            if reason ~= "peek" then ch.wasAwake = true end
            ch.target = 1.0
        else
            if ch.wasAwake then
                ch.wasAwake = false
                if linger > 0 then
                    ch.lingerUntil = math.max(ch.lingerUntil, now + linger)
                end
            end
            if now < ch.lingerUntil then
                ch.target = 1.0
                reasons[name] = "linger"
            else
                ch.target = hidden
            end
        end
    end
end

local function stepChannels(elapsed, forceApply)
    local fadeIn = Explorer:Setting("fadeInTime")
    local fadeOut = Explorer:Setting("fadeOutTime")
    local anyMoving = false

    for _, name in ipairs(CHANNEL_ORDER) do
        local ch = channels[name]
        local diff = ch.target - ch.alpha
        if math.abs(diff) > 0.002 then
            if elapsed > 0 then
                local dur = diff > 0 and fadeIn or fadeOut
                if dur <= 0.001 then
                    ch.alpha = ch.target
                else
                    local delta = elapsed / dur
                    if diff > 0 then
                        ch.alpha = math.min(ch.target, ch.alpha + delta)
                    else
                        ch.alpha = math.max(ch.target, ch.alpha - delta)
                    end
                end
            end
            if math.abs(ch.target - ch.alpha) <= 0.002 then
                ch.alpha = ch.target
            else
                anyMoving = true
            end
        elseif ch.alpha ~= ch.target then
            ch.alpha = ch.target
        end
        APPLIERS[name](forceApply)
    end
    moving = anyMoving
end

local function poke(forceApply)
    if not Explorer:IsEnabled() and not dialogueActive then return end
    pollAccum = 0
    evaluateTargets(GetTime())
    stepChannels(0, forceApply)
    if not driver:IsShown() then driver:Show() end
end

-- Event & lifecycle wiring ---------------------------------------------------
local function setWakeEvents(on)
    if activeEvents == on then return end
    activeEvents = on
    if on then
        for _, ev in ipairs(WAKE_EVENTS) do pcall(events.RegisterEvent, events, ev) end
        for _, ev in ipairs(PLAYER_UNIT_EVENTS) do pcall(events.RegisterUnitEvent, events, ev, "player") end
        for _, ev in ipairs(CHAT_WAKE_EVENTS) do pcall(events.RegisterEvent, events, ev) end
    else
        events:UnregisterAllEvents()
        events:RegisterEvent("PLAYER_LOGIN")
        events:RegisterEvent("PLAYER_ENTERING_WORLD")
    end
end

local function hookLayoutEditor()
    if layoutHooked or not (ns.LayoutEditor and ns.LayoutEditor.Open) then return end
    layoutHooked = true
    hooksecurefunc(ns.LayoutEditor, "Open", function() poke() end)
    hooksecurefunc(ns.LayoutEditor, "Close", function() poke() end)
end

local function syncPlayerIdleHandoff()
    if ns.PlayerIdleFade and ns.PlayerIdleFade.Refresh then
        ns.PlayerIdleFade:Refresh()
    end
end

function Explorer:RefreshSettings()
    local enabled = self:IsEnabled()
    setWakeEvents(enabled or dialogueActive)
    syncPlayerIdleHandoff()
    if not enabled and not dialogueActive then
        driver:Hide()
        moving = false
        peekActive = false
        for _, name in ipairs(CHANNEL_ORDER) do
            local ch = channels[name]
            ch.alpha, ch.target, ch.wasAwake, ch.lingerUntil, ch.applied = 1.0, 1.0, false, 0, nil
            APPLIERS[name](true)
        end
        return
    end
    hookLayoutEditor()
    for _, name in ipairs(CHANNEL_ORDER) do channels[name].applied = nil end
    poke(true)
end

function Explorer:SetPeek(active)
    local nextState = active and true or false
    if peekActive == nextState then return end
    peekActive = nextState
    if self:IsEnabled() or dialogueActive then poke() end
end

function Explorer:SetDialogueMode(active)
    local nextState = active and true or false
    if dialogueActive == nextState then return end
    dialogueActive = nextState
    setWakeEvents(self:IsEnabled() or dialogueActive)
    for _, name in ipairs(CHANNEL_ORDER) do
        local ch = channels[name]
        if nextState then ch.wasAwake = false; ch.lingerUntil = 0 end
        ch.applied = nil
    end
    pollAccum = 0
    evaluateTargets(GetTime())
    stepChannels(0, true)
    if nextState or moving or self:IsEnabled() then
        if not driver:IsShown() then driver:Show() end
    end
end

function Explorer:Toggle()
    local nextState = not self:IsEnabled()
    self:Set("enabled", nextState)
    print(("|cffd4af37Squanch-On Explorer Mode:|r %s"):format(nextState and "|cff55dd55ON|r" or "|cffff6655OFF|r"))
    return nextState
end

driver:SetScript("OnUpdate", function(self, elapsed)
    if not Explorer:IsEnabled() and not dialogueActive and not moving then self:Hide(); return end
    local dt = math.min(elapsed, 0.1)
    pollAccum = pollAccum + dt
    local interval = moving and POLL_MOVING or POLL_IDLE
    if pollAccum >= interval then
        pollAccum = 0
        evaluateTargets(GetTime())
    end
    if moving then
        stepChannels(dt, false)
    else
        -- Apply any newly flipped channel target immediately on the next step.
        for _, name in ipairs(CHANNEL_ORDER) do
            local ch = channels[name]
            if math.abs(ch.target - ch.alpha) > 0.002 then
                stepChannels(dt, false)
                break
            end
        end
    end
    if not Explorer:IsEnabled() and not dialogueActive and not moving then self:Hide() end
end)

events:RegisterEvent("PLAYER_LOGIN")
events:RegisterEvent("PLAYER_ENTERING_WORLD")
events:SetScript("OnEvent", function(_, event)
    if event == "PLAYER_LOGIN" or event == "PLAYER_ENTERING_WORLD" then
        hookLayoutEditor()
        if event == "PLAYER_ENTERING_WORLD" then
            local graceUntil = GetTime() + LOGIN_GRACE
            for _, name in ipairs(CHANNEL_ORDER) do
                local ch = channels[name]
                ch.alpha = 1.0
                ch.target = 1.0
                ch.wasAwake = false
                ch.lingerUntil = math.max(ch.lingerUntil, graceUntil)
                ch.applied = nil
            end
        end
        Explorer:RefreshSettings()
        if C_Timer and C_Timer.After then
            C_Timer.After(0, syncPlayerIdleHandoff)
        end
        return
    end

    if not Explorer:IsEnabled() and not dialogueActive then return end
    local now = GetTime()

    if event == "UNIT_HEALTH" then
        if not (_G.InCombatLockdown and _G.InCombatLockdown()) then
            lastPlayerHealthEvent = now
        end
    elseif CAST_EVENT_SET[event] then
        castWakeUntil = math.max(castWakeUntil, now + CAST_LINGER)
    elseif CHAT_EVENT_SET[event] then
        if Explorer:Setting("wakeChatActivity") then
            channels.chat.lingerUntil = math.max(channels.chat.lingerUntil, now + CHAT_LINGER)
        end
    end

    poke()
end)

-- Global keybind entrypoints & slash command ---------------------------------
_G.SquanchOnExplorerPeek = function(down) Explorer:SetPeek(down) end
_G.SquanchOnExplorerToggle = function() Explorer:Toggle() end

SLASH_SQUANCHONEXPLORER1 = "/sqexplore"
SlashCmdList.SQUANCHONEXPLORER = function(msg)
    local cmd = (msg or ""):lower():match("^%s*(.-)%s*$")
    if cmd == "" or cmd == "toggle" then
        Explorer:Toggle()
    elseif cmd == "on" or cmd == "enable" then
        Explorer:Set("enabled", true)
        print("|cffd4af37Squanch-On Explorer Mode:|r |cff55dd55ON|r")
    elseif cmd == "off" or cmd == "disable" then
        Explorer:Set("enabled", false)
        print("|cffd4af37Squanch-On Explorer Mode:|r |cffff6655OFF|r")
    elseif cmd == "status" then
        local stateStr = Explorer:IsEnabled() and "|cff55dd55ON|r" or "|cffff6655OFF|r"
        print(("|cffd4af37Squanch-On Explorer Mode:|r %s (bars=%.2f[%s], side=%.2f[%s], chat=%.2f[%s], map=%.2f[%s])"):format(
            stateStr,
            channels.bars.alpha, lastReasons.bars or "sleep",
            channels.side.alpha, lastReasons.side or "sleep",
            channels.chat.alpha, lastReasons.chat or "sleep",
            channels.minimap.alpha, lastReasons.minimap or "sleep"))
    else
        print("|cffd4af37Squanch-On Explorer Mode:|r /sqexplore [on | off | toggle | status]")
    end
end
