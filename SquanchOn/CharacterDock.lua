-- SPDX-License-Identifier: MIT
-- Unified dark-gold hub above the chat panel unifying CharacterFrame,
-- Squancher's speaking drawer, AtlasLoot right-wing drawer, Professions,
-- and Spells into one cohesive tabbed workspace.
--
-- Combat & client safety invariants:
--   * Never translate CharacterFrame or write CharacterFrame:SetAlpha.
--   * Never mutate UIPanelWindows["CharacterFrame"] or reparent CharacterFrame children.
--   * Never anchor secure buttons or addon frames directly to protected CharacterFrame;
--     position SquancherCharacterDockBar on UIParent by exact screen rect.
--   * Never call ShowUIPanel / HideUIPanel / ToggleCharacter / SetAttribute /
--     Show / Hide / SetPoint on secure bar frames during InCombatLockdown().

local _, ns = ...

local Dock = {
    BAR_HEIGHT = 18,
    BAR_TOP_INSET = 2,
    BAR_SIDE_INSET = 3,
    STRATA = "DIALOG",
    BAR_LEVEL = 540,
    COMPANION_LEVEL = 534,
    RIGHT_WING_LEVEL = 532,
}
ns.CharacterDock = Dock

local TEX_CIRCLE = [[Interface\CHARACTERFRAME\TempPortraitAlphaMaskSmall]]

local CHAR_SUBTAB_META = {
    [1] = { key = "stats",    label = "Stats",    title = "Character Stats" },
    [2] = { key = "rep",      label = "Rep",      title = "Reputation" },
    [3] = { key = "skills",   label = "Skills",   title = "Skills" },
    [4] = { key = "pvp",      label = "PvP",      title = "Player vs. Player" },
    [5] = { key = "currency", label = "Currency", title = "Currency" },
    [6] = { key = "statslog", label = "Statist.", title = "Statistics" },
}

local CHAR_SUBFRAME_NAMES = {
    [1] = "PaperDollFrame",
    [2] = "ReputationFrame",
    [3] = "SkillsFrame",
    [4] = "PVPRankFrame",
    [5] = "TokenFrame",
    [6] = "StatisticsFrame",
}

local TAB_ORDER = { "character", "squancher", "loot", "professions", "spells" }

local TAB_SPECS = {
    character = {
        label = "Character",
        shortLabel = "Char",
        weight = 0.20,
        secure = true,
        tooltipTitle = "Character",
        tooltipBody = "Show your 3D character sheet and equipment.",
    },
    squancher = {
        label = "Squancher",
        shortLabel = "Squanch",
        weight = 0.24,
        secure = false,
        tooltipTitle = "Squancher",
        tooltipBody = "Show Squancher's live speech and recent dialogue.",
    },
    loot = {
        label = "Loot",
        shortLabel = "Loot",
        weight = 0.19,
        secure = false,
        tooltipTitle = "Loot Table",
        tooltipBody = "Toggle the right-wing loot catalog.",
    },
    professions = {
        label = "Professions",
        shortLabel = "Profs",
        weight = 0.22,
        secure = true,
        tooltipTitle = "Professions",
        tooltipBody = "Switch to your Professions Book.",
    },
    spells = {
        label = "Spells",
        shortLabel = "Spells",
        weight = 0.15,
        secure = true,
        tooltipTitle = "Spells & Talents",
        tooltipBody = "Switch to your Spellbook and Talents.",
    },
}

local State = {
    bar = nil,
    activeLeft = nil,
    switchingTab = nil,
    switchUntil = 0,
    combatPending = false,
    securePending = false,
    fitQueued = false,
    hooksReady = false,
    layoutHooked = false,
    chatHooked = false,
    themeHooked = false,
    voiceState = "idle",
    pulseElapsed = 0,
    suppressedPlates = {},
    hookedFrames = setmetatable({}, { __mode = "k" }),
}

local function nowMono()
    if _G.GetTime then
        local ok, t = pcall(_G.GetTime)
        if ok and type(t) == "number" then return t end
    end
    return 0
end

local function clamp(v, lo, hi)
    if v < lo then return lo end
    if v > hi then return hi end
    return v
end

local function safeNum(v)
    if type(v) ~= "number" or v ~= v or v == math.huge or v == -math.huge then
        return nil
    end
    return v
end

local function inCombat()
    return (_G.InCombatLockdown and _G.InCombatLockdown() == true) or false
end

local function isRestricted(frame)
    if not frame then return false end
    if frame.IsProtected and frame:IsProtected() then return true end
    if frame.IsAnchoringRestricted and frame:IsAnchoringRestricted() then return true end
    return false
end

local function clickable(button)
    if not button then return nil end
    if type(button.Click) ~= "function" then return nil end
    if button.IsEnabled and not button:IsEnabled() then return nil end
    return button
end

local function rimRGB()
    local skin = ns.DarkSkin
    if skin and type(skin.rimColor) == "table" then
        return skin.rimColor[1] or 0.90, skin.rimColor[2] or 0.684, skin.rimColor[3] or 0.378
    end
    return 0.90, 0.684, 0.378
end

local function bodyRGB()
    local skin = ns.DarkSkin
    if skin and type(skin.bodyTextColor) == "table" then
        return skin.bodyTextColor[1] or 0.90, skin.bodyTextColor[2] or 0.90, skin.bodyTextColor[3] or 0.86
    end
    return 0.90, 0.90, 0.86
end

local function bodyFontPath()
    if ns.GetFontPath then
        local ok, p = pcall(ns.GetFontPath, ns, "body")
        if ok and type(p) == "string" and p ~= "" then return p end
    end
    return _G.STANDARD_TEXT_FONT or "Fonts\\FRIZQT__.TTF"
end

local function isSwitching()
    if not State.switchingTab then return false end
    if nowMono() > (State.switchUntil or 0) then
        State.switchingTab = nil
        return false
    end
    return true
end

local function beginSwitch(targetKey)
    State.switchingTab = targetKey
    State.switchUntil = nowMono() + 0.45
end

local function endSwitchSoon()
    if _G.C_Timer and _G.C_Timer.After then
        _G.C_Timer.After(0.05, function()
            if State.switchingTab and nowMono() >= (State.switchUntil - 0.42) then
                State.switchingTab = nil
                Dock:Sync(false)
            end
        end)
    else
        State.switchingTab = nil
    end
end

local function getSpellsFrame()
    return _G.PlayerSpellsFrame or _G.SpellBookFrame
end

local function isFrameShown(f)
    return f ~= nil and type(f.IsShown) == "function" and f:IsShown() == true
end

local function getActiveProfessionsFrame()
    if isFrameShown(_G.ProfessionsFrame) then return _G.ProfessionsFrame end
    if isFrameShown(_G.ProfessionsBookFrame) then return _G.ProfessionsBookFrame end
    if isFrameShown(_G.TradeSkillFrame) then return _G.TradeSkillFrame end
    if isFrameShown(_G.CraftFrame) then return _G.CraftFrame end
    return nil
end

local function getProfessionsFrame()
    return getActiveProfessionsFrame()
        or _G.ProfessionsFrame
        or _G.ProfessionsBookFrame
        or _G.TradeSkillFrame
        or _G.CraftFrame
end

local function hideProfessionsOutOfCombat()
    if inCombat() or type(_G.HideUIPanel) ~= "function" then return end
    local frames = { _G.ProfessionsFrame, _G.ProfessionsBookFrame, _G.TradeSkillFrame, _G.CraftFrame }
    for _, f in ipairs(frames) do
        if isFrameShown(f) then
            pcall(_G.HideUIPanel, f)
        end
    end
end

local function isCharacterShown()
    return isFrameShown(_G.CharacterFrame)
end

local function isProfessionsShown()
    return getActiveProfessionsFrame() ~= nil
end

local function isSpellsShown()
    return isFrameShown(_G.PlayerSpellsFrame) or isFrameShown(_G.SpellBookFrame)
end

local function isCompanionShown()
    return ns.CompanionDrawer ~= nil and type(ns.CompanionDrawer.IsShown) == "function" and ns.CompanionDrawer:IsShown() == true
end

local function isCompanionSpeaking()
    return ns.CompanionDrawer ~= nil and type(ns.CompanionDrawer.IsSpeaking) == "function" and ns.CompanionDrawer:IsSpeaking() == true
end

local function isLootShown()
    return ns.CompanionLootDrawer ~= nil and type(ns.CompanionLootDrawer.IsShown) == "function" and ns.CompanionLootDrawer:IsShown() == true
end

local function getLootItemCount()
    if ns.CompanionLootDrawer and type(ns.CompanionLootDrawer.GetItemCount) == "function" then
        return tonumber(ns.CompanionLootDrawer:GetItemCount()) or 0
    end
    return 0
end

local function hasAnyLootCatalog()
    if ns.CompanionLootDrawer then
        if type(ns.CompanionLootDrawer.HasCatalog) == "function" and ns.CompanionLootDrawer:HasCatalog() then
            return true
        end
        if type(ns.CompanionLootDrawer.GetLastCatalog) == "function" and ns.CompanionLootDrawer:GetLastCatalog() ~= nil then
            return true
        end
    end
    return false
end

local function getCompanionVoiceState()
    if isCompanionSpeaking() then
        return "speaking"
    end
    if ns.CompanionDrawer and type(ns.CompanionDrawer.GetVoiceState) == "function" then
        local vs = ns.CompanionDrawer:GetVoiceState()
        if vs == "speaking" or vs == "listening" or vs == "thinking" then
            return vs
        end
    end
    return State.voiceState or "idle"
end

-- ---------------------------------------------------------------------------
-- Title plate suppression / restoration (mirrors CompanionReader / MapDrawer)
-- ---------------------------------------------------------------------------

local function resolveTitlePlate(frame)
    if not frame then return nil end
    local skin = ns.DarkSkin
    local plate = skin and skin.titlePlates and skin.titlePlates[frame]
    if plate then return plate end
    return frame.titlePlate
end

local function restoreTitlePlate(frame)
    local plate = State.suppressedPlates[frame]
    if plate and plate.SetAlpha then
        pcall(plate.SetAlpha, plate, 1)
    end
    State.suppressedPlates[frame] = nil
end

local function restoreAllTitlePlates()
    for frame, plate in pairs(State.suppressedPlates) do
        if plate and plate.SetAlpha then
            pcall(plate.SetAlpha, plate, 1)
        end
        State.suppressedPlates[frame] = nil
    end
    local comp = ns.CompanionDrawer and type(ns.CompanionDrawer.GetFrame) == "function" and ns.CompanionDrawer:GetFrame()
    if comp and comp.closeBtn and comp.closeBtn.Show then
        comp.closeBtn:Show()
    end
end

local function suppressTitlePlateFor(frame)
    if not frame then return end
    local plate = resolveTitlePlate(frame)
    if plate and plate.SetAlpha then
        pcall(plate.SetAlpha, plate, 0)
        State.suppressedPlates[frame] = plate
    end
end

local function syncLevelInfoOffset(docked)
    if inCombat() then return end
    local pf = _G.PaperDollFrame
    local strip = pf and pf.TopBackgroundStripHost
    if not strip then return end
    local yOff = docked and -10 or -2
    for _, info in ipairs({ _G.PaperDollLevelInfo, _G.PaperDollPetLevelInfo }) do
        if info and info.ClearAllPoints and info.SetPoint then
            pcall(function()
                info:ClearAllPoints()
                info:SetPoint("CENTER", strip, "CENTER", 0, yOff)
            end)
        end
    end
end

local function syncTitlePlates(barShown)
    if not barShown then
        restoreAllTitlePlates()
        syncLevelInfoOffset(false)
        return
    end
    local keep = {}
    local cf = _G.CharacterFrame
    local prof = getActiveProfessionsFrame()
    local spells = getSpellsFrame()
    local comp = ns.CompanionDrawer and type(ns.CompanionDrawer.GetFrame) == "function" and ns.CompanionDrawer:GetFrame()

    if isFrameShown(cf) then keep[cf] = true; suppressTitlePlateFor(cf) end
    if isFrameShown(prof) then keep[prof] = true; suppressTitlePlateFor(prof) end
    if isFrameShown(spells) then keep[spells] = true; suppressTitlePlateFor(spells) end
    if isFrameShown(comp) then keep[comp] = true; suppressTitlePlateFor(comp) end
    syncLevelInfoOffset(isFrameShown(cf))

    for frame in pairs(State.suppressedPlates) do
        if not keep[frame] then
            restoreTitlePlate(frame)
        end
    end

    if comp and comp.closeBtn then
        if isFrameShown(comp) then
            comp.closeBtn:Hide()
        else
            comp.closeBtn:Show()
        end
    end
end

-- ---------------------------------------------------------------------------
-- Geometry measurement (UIParent units; never anchors to protected frames)
-- ---------------------------------------------------------------------------

local function getUIScale()
    local s = _G.UIParent and _G.UIParent.GetEffectiveScale and safeNum(_G.UIParent:GetEffectiveScale())
    return (s and s > 0) and s or 1
end

local function measureFrameUI(frame)
    if not frame then return nil end
    local uiScale = getUIScale()
    local fScale = (frame.GetEffectiveScale and safeNum(frame:GetEffectiveScale())) or uiScale
    if not fScale or fScale <= 0 then fScale = uiScale end
    local l = frame.GetLeft and safeNum(frame:GetLeft())
    local b = frame.GetBottom and safeNum(frame:GetBottom())
    local t = frame.GetTop and safeNum(frame:GetTop())
    local r = frame.GetRight and safeNum(frame:GetRight())
    if not (l and b and t and r) then return nil end
    local k = fScale / uiScale
    local left, bottom, top, right = l * k, b * k, t * k, r * k
    local width, height = right - left, top - bottom
    if width <= 1 or height <= 1 then return nil end
    return { left = left, bottom = bottom, top = top, right = right, width = width, height = height }
end

function Dock:GetChatRectUI()
    local chat = (ns.DarkSkin and ns.DarkSkin.chatPanel) or _G.ChatFrame1
    if chat and not isRestricted(chat) then
        local r = measureFrameUI(chat)
        if r and r.width >= 180 then return r end
    end
    if chat and ns.LayoutEditor and type(ns.LayoutEditor.Rect) == "function" and type(ns.LayoutEditor.Metrics) == "function" then
        local okR, rect = pcall(ns.LayoutEditor.Rect, ns.LayoutEditor, chat)
        local okM, _, ph, ux, uy = pcall(ns.LayoutEditor.Metrics, ns.LayoutEditor)
        if okR and okM and rect and safeNum(rect.w) and safeNum(rect.h) and safeNum(ph) and safeNum(ux) and safeNum(uy) and ux > 0 and uy > 0 then
            local left = rect.x / ux
            local top = (ph - rect.y) / uy
            local width = rect.w / ux
            local height = rect.h / uy
            return {
                left = left,
                bottom = top - height,
                top = top,
                right = left + width,
                width = width,
                height = height,
            }
        end
    end
    return { left = 20, bottom = 20, top = 220, right = 370, width = 350, height = 200 }
end

local function measureCharacterLeftPaneUI()
    local cf = _G.CharacterFrame
    if not isFrameShown(cf) then return nil end
    local uiScale = getUIScale()
    local cfScale = (cf.GetEffectiveScale and safeNum(cf:GetEffectiveScale())) or uiScale
    if not cfScale or cfScale <= 0 then cfScale = uiScale end

    local full = measureFrameUI(cf)
    if not full then return nil end

    local width = nil
    local leftHost = cf.LeftPaneHost
    if leftHost and leftHost.GetWidth then
        local lw = safeNum(leftHost:GetWidth())
        local lScale = (leftHost.GetEffectiveScale and safeNum(leftHost:GetEffectiveScale())) or cfScale
        if lw and lw > 100 and lScale and lScale > 0 then
            width = lw * lScale / uiScale
        end
    end

    if not width then
        local side = _G.CharacterFrameInsetRight
        if side and side.IsShown and side:IsShown() and side.GetLeft and cf.GetLeft then
            local sl, cl = safeNum(side:GetLeft()), safeNum(cf:GetLeft())
            if sl and cl and (sl - cl) > 120 then
                width = (sl - cl) * cfScale / uiScale
            end
        end
    end

    if not width and ns.LayoutWindows and safeNum(ns.LayoutWindows.characterPane) and cf.GetWidth then
        local fw = safeNum(cf:GetWidth())
        if fw and fw > 0 then
            local pane = math.min(fw, ns.LayoutWindows.characterPane)
            width = pane * cfScale / uiScale
        end
    end

    if not width or width < 180 then
        local chatRect = Dock:GetChatRectUI()
        width = chatRect and chatRect.width or 350
    end

    return {
        left = full.left,
        bottom = full.bottom,
        top = full.top,
        right = full.left + width,
        width = width,
        height = full.height,
    }
end

function Dock:GetLeftPaneRect(preferCharacter)
    if preferCharacter and isCharacterShown() then
        local r = measureCharacterLeftPaneUI()
        if r then return r end
    end

    if State.activeLeft == "squancher" and isCompanionShown() then
        if isCharacterShown() then
            local r = measureCharacterLeftPaneUI()
            if r then return r end
        end
        local comp = ns.CompanionDrawer and ns.CompanionDrawer:GetFrame()
        local r = measureFrameUI(comp)
        if r then return r end
    end

    if isCharacterShown() then
        local r = measureCharacterLeftPaneUI()
        if r then return r end
    end

    local chatRect = self:GetChatRectUI()
    local chatW = (chatRect and chatRect.width) or 350

    if isProfessionsShown() then
        local pf = getActiveProfessionsFrame()
        local r = measureFrameUI(pf)
        if r then
            local w = clamp(math.min(r.width, chatW), 260, 460)
            return { left = r.left, bottom = r.bottom, top = r.top, right = r.left + w, width = w, height = r.height }
        end
    end

    if isSpellsShown() then
        local sf = isFrameShown(_G.PlayerSpellsFrame) and _G.PlayerSpellsFrame or _G.SpellBookFrame
        local r = measureFrameUI(sf)
        if r then
            local w = clamp(math.min(r.width, chatW), 260, 460)
            return { left = r.left, bottom = r.bottom, top = r.top, right = r.left + w, width = w, height = r.height }
        end
    end

    if isCompanionShown() then
        local comp = ns.CompanionDrawer and ns.CompanionDrawer:GetFrame()
        local r = measureFrameUI(comp)
        if r then return r end
    end

    -- Fallback skyline above chat matching CharacterFrame height
    local topUI = nil
    if _G.CharacterFrame and ns.LayoutWindows and type(ns.LayoutWindows.DrawerTop) == "function"
        and ns.LayoutEditor and type(ns.LayoutEditor.Metrics) == "function" then
        local okTop, topPx = pcall(ns.LayoutWindows.DrawerTop, ns.LayoutWindows, _G.CharacterFrame)
        local okM, _, ph, _, uy = pcall(ns.LayoutEditor.Metrics, ns.LayoutEditor)
        topPx, ph, uy = safeNum(topPx), safeNum(ph), safeNum(uy)
        if okTop and okM and topPx and ph and uy and uy > 0 then
            topUI = (ph - topPx) / uy
        end
    end
    local bottomUI = (chatRect and chatRect.top) or 220
    local h = (topUI and topUI > bottomUI + 120) and (topUI - bottomUI) or 420
    return {
        left = (chatRect and chatRect.left) or 20,
        bottom = bottomUI,
        top = bottomUI + h,
        right = ((chatRect and chatRect.left) or 20) + chatW,
        width = chatW,
        height = h,
    }
end

function Dock:GetRightWingGeom()
    local rect = self:GetLeftPaneRect(isCharacterShown())
    local geom = ns.CompanionDrawer and type(ns.CompanionDrawer.GetRightWingGeom) == "function"
        and ns.CompanionDrawer:GetRightWingGeom()
    local width = (geom and safeNum(geom.width)) or math.floor(clamp((rect and rect.width or 350) * 1.08, 350, 430))
    local botOffset = (geom and safeNum(geom.botOffset)) or 0
    local height = (rect and rect.height) or (geom and safeNum(geom.height)) or 420
    height = math.max(280, height - botOffset)
    return {
        width = width,
        height = height,
        botOffset = botOffset,
        left = rect and rect.right or 370,
        bottom = rect and rect.bottom or 220,
    }
end

-- ---------------------------------------------------------------------------
-- Character Frame right-side mode tabs bridge
-- ---------------------------------------------------------------------------

function Dock:GetCharacterSubTabs()
    local cf = _G.CharacterFrame
    if not cf then return {} end
    local out = {}
    local modeTabs = cf.ModeTabs and cf.ModeTabs.Tabs
    local hasModeTabs = type(modeTabs) == "table" and #modeTabs > 0

    for i = 1, 6 do
        local nativeTab = (hasModeTabs and modeTabs[i]) or _G["CharacterFrameModeTab" .. i]
        if not nativeTab and not hasModeTabs then
            nativeTab = _G["CharacterFrameTab" .. i]
        end
        if nativeTab then
            local shown = (type(nativeTab.IsShown) ~= "function") or (nativeTab:IsShown() == true)
            local enabled = (type(nativeTab.IsEnabled) ~= "function") or (nativeTab:IsEnabled() ~= false)
            if shown and enabled then
                local meta = CHAR_SUBTAB_META[i] or { key = "tab" .. i, label = "Tab " .. i, title = "Tab " .. i }
                out[#out + 1] = {
                    index = i,
                    key = meta.key,
                    label = meta.label,
                    title = meta.title,
                    button = nativeTab,
                }
            end
        end
    end
    return out
end

local function expandCharacterRightPane(cf)
    if not cf then return end
    local right = cf.RightPaneHost
    if right and right.IsShown and right:IsShown() then return end
    if type(cf.Expand) == "function" then
        pcall(cf.Expand, cf)
        return
    end
    if type(cf.SetExpanded) == "function" then
        pcall(cf.SetExpanded, cf, true)
        return
    end
    if type(_G.CharacterFrame_Expand) == "function" then
        pcall(_G.CharacterFrame_Expand)
        return
    end
    local btn = cf.ExpandButton or cf.StatsToggleButton or _G.CharacterFrameExpandButton
    if btn and type(btn.Click) == "function" and (not btn.IsShown or btn:IsShown()) then
        pcall(btn.Click, btn)
    end
end

local function openCharacterOutOfCombat()
    if inCombat() or isCharacterShown() then return isCharacterShown() end
    beginSwitch("character")
    hideProfessionsOutOfCombat()
    if isSpellsShown() and type(_G.HideUIPanel) == "function" then
        local sf = isFrameShown(_G.PlayerSpellsFrame) and _G.PlayerSpellsFrame or _G.SpellBookFrame
        pcall(_G.HideUIPanel, sf)
    end
    local mb = clickable(_G.CharacterMicroButton)
    if mb then
        pcall(mb.Click, mb)
    elseif type(_G.ToggleCharacter) == "function" then
        pcall(_G.ToggleCharacter, "PaperDollFrame")
    elseif type(_G.ShowUIPanel) == "function" and _G.CharacterFrame then
        pcall(_G.ShowUIPanel, _G.CharacterFrame)
    end
    endSwitchSoon()
    return isCharacterShown()
end

local function openProfessionsOutOfCombat()
    if inCombat() then return isProfessionsShown() end
    beginSwitch("professions")
    if isCharacterShown() and type(_G.HideUIPanel) == "function" then
        pcall(_G.HideUIPanel, _G.CharacterFrame)
    end
    if isSpellsShown() and type(_G.HideUIPanel) == "function" then
        local sf = isFrameShown(_G.PlayerSpellsFrame) and _G.PlayerSpellsFrame or _G.SpellBookFrame
        pcall(_G.HideUIPanel, sf)
    end
    if not isProfessionsShown() then
        local mb = clickable(_G.ProfessionMicroButton)
        if mb then
            pcall(mb.Click, mb)
        elseif type(_G.ToggleProfessionsBook) == "function" then
            pcall(_G.ToggleProfessionsBook)
        elseif getProfessionsFrame() and type(_G.ShowUIPanel) == "function" then
            pcall(_G.ShowUIPanel, getProfessionsFrame())
        end
    end
    Dock:EnsureHooks()
    endSwitchSoon()
    return isProfessionsShown()
end

local function openSpellsOutOfCombat()
    if inCombat() then return isSpellsShown() end
    beginSwitch("spells")
    if isCharacterShown() and type(_G.HideUIPanel) == "function" then
        pcall(_G.HideUIPanel, _G.CharacterFrame)
    end
    hideProfessionsOutOfCombat()
    if not isSpellsShown() then
        if _G.PlayerSpellsUtil and type(_G.PlayerSpellsUtil.ToggleSpellBookFrame) == "function" then
            pcall(_G.PlayerSpellsUtil.ToggleSpellBookFrame)
        elseif type(_G.ToggleSpellBook) == "function" then
            pcall(_G.ToggleSpellBook, _G.BOOKTYPE_SPELL or "spell")
        elseif getSpellsFrame() and type(_G.ShowUIPanel) == "function" then
            pcall(_G.ShowUIPanel, getSpellsFrame())
        else
            local mb = clickable(_G.PlayerSpellsMicroButton) or clickable(_G.SpellbookMicroButton)
            if mb then pcall(mb.Click, mb) end
        end
    end
    Dock:EnsureHooks()
    endSwitchSoon()
    return isSpellsShown()
end

function Dock:SelectCharacterSubTab(index)
    index = tonumber(index) or 1
    if isLootShown() then
        ns.CompanionLootDrawer:Hide(true)
    end
    local optFrame = ns.CompanionDrawer and type(ns.CompanionDrawer.GetOptionsFrame) == "function" and ns.CompanionDrawer:GetOptionsFrame()
    if optFrame and optFrame:IsShown() then
        optFrame:Hide()
    end

    if inCombat() then
        State.combatPending = true
        self:Sync()
        return false
    end

    openCharacterOutOfCombat()
    local cf = _G.CharacterFrame
    if not isFrameShown(cf) then
        self:Sync()
        return false
    end

    -- Sub-tabs 2..6 (Rep/Skills/PvP/Currency/Statistics) occupy the main pane,
    -- so dismiss Squancher's speech overlay (preserving audio) to reveal them.
    -- For Tab 1 (Stats), reveal Character too unless Squancher is actively talking.
    if isCompanionShown() and (index >= 2 or not isCompanionSpeaking()) then
        if ns.CompanionDrawer and type(ns.CompanionDrawer.DismissSpeechToCharacter) == "function" then
            ns.CompanionDrawer:DismissSpeechToCharacter({ keepLoot = false })
        end
    end

    local modeTabs = cf.ModeTabs and cf.ModeTabs.Tabs
    local nativeTab = (type(modeTabs) == "table" and modeTabs[index]) or _G["CharacterFrameModeTab" .. index] or _G["CharacterFrameTab" .. index]
    if nativeTab then
        if type(nativeTab.Click) == "function" then
            pcall(nativeTab.Click, nativeTab)
        elseif type(nativeTab.GetScript) == "function" then
            local onClick = nativeTab:GetScript("OnClick")
            if type(onClick) == "function" then
                pcall(onClick, nativeTab, "LeftButton", false)
            end
        end
    elseif cf.ModeTabs and type(cf.ModeTabs.SelectTab) == "function" then
        pcall(cf.ModeTabs.SelectTab, cf.ModeTabs, index)
    elseif type(_G.CharacterFrame_ShowSubFrame) == "function" and CHAR_SUBFRAME_NAMES[index] then
        pcall(_G.CharacterFrame_ShowSubFrame, CHAR_SUBFRAME_NAMES[index])
    end

    if index == 1 then
        expandCharacterRightPane(cf)
    end

    if not isCompanionShown() then
        State.activeLeft = "character"
    end
    self:Sync()
    return true
end

-- ---------------------------------------------------------------------------
-- Top Bar Construction (visual twin of CompanionReader dark-gold tab header)
-- ---------------------------------------------------------------------------

local function createDockButton(parent, label, isSecure)
    local template = isSecure and "SecureActionButtonTemplate" or nil
    local btn = CreateFrame("Button", nil, parent, template)
    btn:SetSize(56, 18)
    btn:EnableMouse(true)
    btn:RegisterForClicks("LeftButtonUp")
    if isSecure then
        btn:SetAttribute("useOnKeyDown", false)
    end

    local bg = btn:CreateTexture(nil, "BACKGROUND")
    bg:SetColorTexture(0.068, 0.072, 0.088, 0.94)
    local skin = ns.DarkSkin
    if skin and skin.SmallBox then
        local rim = skin:SmallBox(btn)
        bg:ClearAllPoints()
        bg:SetAllPoints(rim)
        btn.rim = rim
    else
        bg:SetAllPoints(btn)
    end
    btn.bg = bg

    local hi = btn:CreateTexture(nil, "ARTWORK")
    hi:SetColorTexture(1.0, 0.80, 0.42, 0.15)
    hi:SetAllPoints(bg)
    hi:Hide()
    btn.hi = hi

    local accent = btn:CreateTexture(nil, "OVERLAY")
    accent:SetHeight(2)
    accent:SetPoint("BOTTOMLEFT", bg, "BOTTOMLEFT", 1, 0)
    accent:SetPoint("BOTTOMRIGHT", bg, "BOTTOMRIGHT", -1, 0)
    local rr, rg, rb = rimRGB()
    accent:SetColorTexture(rr, rg, rb, 0.96)
    accent:Hide()
    btn.accent = accent

    local text = btn:CreateFontString(nil, "OVERLAY")
    text:SetFont(bodyFontPath(), 8.3, "")
    text:SetShadowColor(0, 0, 0, 1)
    text:SetShadowOffset(1, -1)
    text:SetJustifyH("CENTER")
    text:SetWordWrap(false)
    text:SetPoint("LEFT", btn, "LEFT", 3, 0)
    text:SetPoint("RIGHT", btn, "RIGHT", -3, 0)
    text:SetText(label or "")
    btn.text = text

    function btn:SetLabel(str)
        self.text:SetText(str or "")
    end

    function btn:SetActive(active, subtle)
        self.isActive = active == true
        local r, g, b = rimRGB()
        local br, bg2, bb = bodyRGB()
        if self.isActive then
            if subtle then
                self.bg:SetColorTexture(0.14, 0.115, 0.070, 0.96)
            else
                self.bg:SetColorTexture(0.17, 0.135, 0.075, 0.98)
            end
            self.text:SetTextColor(1.0, 0.92, 0.72, 1)
            self.accent:SetColorTexture(r, g, b, 0.98)
            self.accent:Show()
        else
            self.bg:SetColorTexture(0.068, 0.072, 0.088, 0.92)
            self.text:SetTextColor(br * 0.82, bg2 * 0.82, bb * 0.80, 1)
            self.accent:Hide()
        end
    end

    btn:SetScript("OnEnter", function(self)
        self.hi:Show()
        if self.tooltipTitle and _G.GameTooltip then
            pcall(function()
                _G.GameTooltip:SetOwner(self, "ANCHOR_TOP")
                local r, g, b = rimRGB()
                _G.GameTooltip:SetText(self.tooltipTitle, r, g, b)
                if self.tooltipBody then
                    _G.GameTooltip:AddLine(self.tooltipBody, 0.88, 0.88, 0.84, true)
                end
                _G.GameTooltip:Show()
            end)
        end
    end)
    btn:SetScript("OnLeave", function(self)
        self.hi:Hide()
        if _G.GameTooltip and _G.GameTooltip.IsOwned and _G.GameTooltip:IsOwned(self) then
            _G.GameTooltip:Hide()
        end
    end)

    btn:SetActive(false)
    return btn
end

local function updateSquancherPulse(bar, delta)
    if not bar or not bar.squancherDot then return end
    local vs = getCompanionVoiceState()
    if vs == "speaking" then
        State.pulseElapsed = State.pulseElapsed + (delta or 0)
        local a = 0.45 + 0.55 * (0.5 + 0.5 * math.sin(State.pulseElapsed * 5.8))
        bar.squancherDot:SetVertexColor(1.00, 0.78, 0.26, a)
        bar.squancherDot:Show()
    elseif vs == "listening" then
        State.pulseElapsed = State.pulseElapsed + (delta or 0)
        local a = 0.45 + 0.55 * (0.5 + 0.5 * math.sin(State.pulseElapsed * 5.2))
        bar.squancherDot:SetVertexColor(0.24, 0.90, 1.00, a)
        bar.squancherDot:Show()
    elseif vs == "thinking" then
        State.pulseElapsed = State.pulseElapsed + (delta or 0)
        local a = 0.45 + 0.55 * (0.5 + 0.5 * math.sin(State.pulseElapsed * 6.4))
        bar.squancherDot:SetVertexColor(0.56, 0.68, 1.00, a)
        bar.squancherDot:Show()
    else
        bar.squancherDot:Hide()
        bar:SetScript("OnUpdate", nil)
    end
end

local function refreshSquancherIndicator()
    local bar = State.bar
    if not bar or not bar.squancherDot then return end
    local vs = getCompanionVoiceState()
    local active = (vs == "speaking" or vs == "listening" or vs == "thinking")
    local btn = bar.tabs and bar.tabs.squancher
    if active then
        if btn and btn.text then
            btn.text:ClearAllPoints()
            btn.text:SetPoint("LEFT", btn, "LEFT", 11, 0)
            btn.text:SetPoint("RIGHT", btn, "RIGHT", -2, 0)
        end
        updateSquancherPulse(bar, 0)
        if bar:IsShown() then
            bar:SetScript("OnUpdate", updateSquancherPulse)
        else
            bar:SetScript("OnUpdate", nil)
        end
    else
        bar.squancherDot:Hide()
        bar:SetScript("OnUpdate", nil)
        if btn and btn.text then
            btn.text:ClearAllPoints()
            btn.text:SetPoint("LEFT", btn, "LEFT", 3, 0)
            btn.text:SetPoint("RIGHT", btn, "RIGHT", -3, 0)
        end
    end
end

local function layoutTabs(barW)
    local bar = State.bar
    if not bar or inCombat() then return end
    local padX = 3
    local gap = 2
    -- Native windows (Character/Professions/Spells) already have their own gold X button
    -- in their top-right corner; show the bar's X only when Squancher is open standalone.
    local showClose = not (isCharacterShown() or isProfessionsShown() or isSpellsShown())
    local closeW = showClose and 16 or 0
    local btnH = math.max(14, Dock.BAR_HEIGHT - 4)
    local compact = barW < 306

    if showClose then
        bar.closeBtn:SetSize(closeW, btnH)
        bar.closeBtn:ClearAllPoints()
        bar.closeBtn:SetPoint("RIGHT", bar, "RIGHT", -padX, 0)
        bar.closeBtn:Show()
    else
        bar.closeBtn:Hide()
    end

    local rightEdge = barW - padX - (showClose and (closeW + gap) or 0)
    local availW = math.max(180, rightEdge - padX - (gap * (#TAB_ORDER - 1)))
    local count = getLootItemCount()
    local x = padX

    for i, key in ipairs(TAB_ORDER) do
        local btn = bar.tabs[key]
        local spec = TAB_SPECS[key]
        local w
        if i == #TAB_ORDER then
            w = math.max(36, math.floor(rightEdge - x))
        else
            w = math.max(38, math.floor(availW * spec.weight + 0.5))
        end

        local label = compact and spec.shortLabel or spec.label
        if key == "loot" and count > 0 then
            label = string.format("Loot (%d)", count)
        end
        btn:SetLabel(label)
        btn:SetSize(w, btnH)
        btn:ClearAllPoints()
        btn:SetPoint("LEFT", bar, "LEFT", x, 0)
        x = x + w + gap
    end
end

local function refreshTabVisuals()
    local bar = State.bar
    if not bar then return end

    local count = getLootItemCount()
    local compact = (bar:GetWidth() or 350) < 312
    local lootLabel = count > 0 and string.format("Loot (%d)", count) or "Loot"
    if bar.tabs.loot then
        bar.tabs.loot:SetLabel(lootLabel)
    end
    for _, key in ipairs(TAB_ORDER) do
        if key ~= "loot" and bar.tabs[key] then
            local spec = TAB_SPECS[key]
            bar.tabs[key]:SetLabel(compact and spec.shortLabel or spec.label)
        end
    end

    local left = State.activeLeft
    bar.tabs.character:SetActive(left == "character")
    bar.tabs.squancher:SetActive(left == "squancher")
    bar.tabs.professions:SetActive(left == "professions")
    bar.tabs.spells:SetActive(left == "spells")
    bar.tabs.loot:SetActive(isLootShown(), true)

    refreshSquancherIndicator()
end

local function ensureBar()
    if State.bar then return State.bar end

    local bar = CreateFrame("Frame", "SquancherCharacterDockBar", _G.UIParent)
    bar:SetFrameStrata(Dock.STRATA)
    bar:SetFrameLevel(Dock.BAR_LEVEL)
    bar:SetSize(350, Dock.BAR_HEIGHT)
    bar:SetClampedToScreen(true)
    bar:EnableMouse(true)
    bar:Hide()

    local bg = bar:CreateTexture(nil, "BACKGROUND", nil, -6)
    bg:SetColorTexture(0.025, 0.028, 0.038, 0.94)
    bg:SetAllPoints(bar)
    bar.bg = bg

    local skin = ns.DarkSkin
    local rr, rg, rb = rimRGB()

    local botRule = bar:CreateTexture(nil, "ARTWORK")
    if skin and skin.SmallRule then
        skin:SmallRule(botRule)
    else
        botRule:SetHeight(1)
        botRule:SetColorTexture(rr, rg, rb, 0.55)
    end
    botRule:SetPoint("BOTTOMLEFT", bar, "BOTTOMLEFT", 2, 0)
    botRule:SetPoint("BOTTOMRIGHT", bar, "BOTTOMRIGHT", -2, 0)
    bar.botRule = botRule

    bar.tabs = {}
    for _, key in ipairs(TAB_ORDER) do
        local spec = TAB_SPECS[key]
        local btn = createDockButton(bar, spec.label, spec.secure)
        btn.tabKey = key
        btn.tooltipTitle = spec.tooltipTitle
        btn.tooltipBody = spec.tooltipBody
        bar.tabs[key] = btn
    end

    -- Live pulsing indicator dot on the Squancher tab (cyan=listening, violet=thinking, amber=speaking)
    local dot = bar.tabs.squancher:CreateTexture(nil, "OVERLAY")
    dot:SetTexture(TEX_CIRCLE)
    dot:SetSize(6, 6)
    dot:SetPoint("LEFT", bar.tabs.squancher, "LEFT", 4, 0)
    dot:Hide()
    bar.squancherDot = dot

    -- Compact close button on far right
    local closeBtn = createDockButton(bar, "×", true)
    closeBtn.tooltipTitle = "Close"
    closeBtn.tooltipBody = "Close the unified Character & Companion hub."
    bar.closeBtn = closeBtn

    -- Tab 1: Character (secure click to CharacterMicroButton when closed; safe toggle when open)
    bar.tabs.character:HookScript("PreClick", function()
        beginSwitch("character")
        if isCompanionShown() and ns.CompanionDrawer and type(ns.CompanionDrawer.DismissSpeechToCharacter) == "function" then
            ns.CompanionDrawer:DismissSpeechToCharacter({ keepLoot = true })
        end
    end)
    bar.tabs.character:SetScript("PostClick", function()
        if not inCombat() then
            hideProfessionsOutOfCombat()
            if isSpellsShown() and type(_G.HideUIPanel) == "function" then
                local sf = isFrameShown(_G.PlayerSpellsFrame) and _G.PlayerSpellsFrame or _G.SpellBookFrame
                pcall(_G.HideUIPanel, sf)
            end
        end
        if not isCharacterShown() and not inCombat() then
            openCharacterOutOfCombat()
        end
        if isCompanionShown() and ns.CompanionDrawer and type(ns.CompanionDrawer.DismissSpeechToCharacter) == "function" then
            ns.CompanionDrawer:DismissSpeechToCharacter({ keepLoot = true })
        end
        if isCharacterShown() then
            State.activeLeft = "character"
        end
        endSwitchSoon()
        Dock:Sync()
        Dock:SyncRightWing()
    end)

    -- Tab 2: Squancher (overlay Left Pane with speech / last dialogue)
    bar.tabs.squancher:SetScript("OnClick", function()
        Dock:SelectSquancherTab()
    end)

    -- Tab 3: Loot (toggle right-wing AtlasLoot drawer)
    bar.tabs.loot:SetScript("OnClick", function()
        Dock:ToggleLootTab()
    end)

    -- Tab 4: Professions (secure click to ProfessionMicroButton when closed)
    bar.tabs.professions:HookScript("PreClick", function()
        beginSwitch("professions")
        if isLootShown() then ns.CompanionLootDrawer:Hide(true) end
        if isCompanionShown() and ns.CompanionDrawer and type(ns.CompanionDrawer.DismissSpeechToCharacter) == "function" then
            ns.CompanionDrawer:DismissSpeechToCharacter({ keepLoot = false })
        end
    end)
    bar.tabs.professions:SetScript("PostClick", function()
        if not inCombat() then
            if isCharacterShown() and type(_G.HideUIPanel) == "function" then
                pcall(_G.HideUIPanel, _G.CharacterFrame)
            end
            if isSpellsShown() and type(_G.HideUIPanel) == "function" then
                local sf = isFrameShown(_G.PlayerSpellsFrame) and _G.PlayerSpellsFrame or _G.SpellBookFrame
                pcall(_G.HideUIPanel, sf)
            end
        end
        if not isProfessionsShown() and not inCombat() then
            openProfessionsOutOfCombat()
        end
        Dock:EnsureHooks()
        if isProfessionsShown() then
            State.activeLeft = "professions"
        end
        endSwitchSoon()
        Dock:Sync()
    end)

    -- Tab 5: Spells (secure click to PlayerSpellsMicroButton / SpellbookMicroButton when closed)
    bar.tabs.spells:HookScript("PreClick", function()
        beginSwitch("spells")
        if isLootShown() then ns.CompanionLootDrawer:Hide(true) end
        if isCompanionShown() and ns.CompanionDrawer and type(ns.CompanionDrawer.DismissSpeechToCharacter) == "function" then
            ns.CompanionDrawer:DismissSpeechToCharacter({ keepLoot = false })
        end
    end)
    bar.tabs.spells:SetScript("PostClick", function()
        if not inCombat() then
            if isCharacterShown() and type(_G.HideUIPanel) == "function" then
                pcall(_G.HideUIPanel, _G.CharacterFrame)
            end
            hideProfessionsOutOfCombat()
        end
        if not isSpellsShown() and not inCombat() then
            openSpellsOutOfCombat()
        end
        Dock:EnsureHooks()
        if isSpellsShown() then
            State.activeLeft = "spells"
        end
        endSwitchSoon()
        Dock:Sync()
    end)

    -- Close button (×): closes active native panel via secure click + tears down companion/loot hub
    closeBtn:HookScript("PreClick", function()
        State.switchingTab = nil
        if isLootShown() then ns.CompanionLootDrawer:Hide(true) end
        if isCompanionShown() then
            local comp = ns.CompanionDrawer and ns.CompanionDrawer:GetFrame()
            if comp then comp:Hide() end
        end
    end)
    closeBtn:SetScript("PostClick", function()
        Dock:CloseHub()
    end)

    if skin and type(skin.OnTheme) == "function" and not State.themeHooked then
        State.themeHooked = true
        skin:OnTheme(function()
            local r, g, b = rimRGB()
            if bar.topAccent then bar.topAccent:SetColorTexture(r, g, b, 0.55) end
            refreshTabVisuals()
        end)
    end

    State.bar = bar
    return bar
end

-- ---------------------------------------------------------------------------
-- Combat-safe SecureActionButton binding (exact CompanionReader pattern)
-- ---------------------------------------------------------------------------

function Dock:SyncSecureButtons()
    if inCombat() then
        State.securePending = true
        return
    end
    State.securePending = false
    local bar = State.bar
    if not bar then return end

    local charOpen = isCharacterShown()
    local profOpen = isProfessionsShown()
    local spellsOpen = isSpellsShown()

    local charBtn = bar.tabs and bar.tabs.character
    if charBtn and charBtn.SetAttribute then
        local target = (not charOpen) and clickable(_G.CharacterMicroButton) or nil
        if target then
            charBtn:SetAttribute("type", "click")
            charBtn:SetAttribute("clickbutton", target)
        else
            charBtn:SetAttribute("type", nil)
            charBtn:SetAttribute("clickbutton", nil)
        end
    end

    local profBtn = bar.tabs and bar.tabs.professions
    if profBtn and profBtn.SetAttribute then
        local target = (not profOpen) and clickable(_G.ProfessionMicroButton) or nil
        if target then
            profBtn:SetAttribute("type", "click")
            profBtn:SetAttribute("clickbutton", target)
        else
            profBtn:SetAttribute("type", nil)
            profBtn:SetAttribute("clickbutton", nil)
        end
    end

    local spellBtn = bar.tabs and bar.tabs.spells
    if spellBtn and spellBtn.SetAttribute then
        local target = (not spellsOpen) and (clickable(_G.PlayerSpellsMicroButton) or clickable(_G.SpellbookMicroButton)) or nil
        if target then
            spellBtn:SetAttribute("type", "click")
            spellBtn:SetAttribute("clickbutton", target)
        else
            spellBtn:SetAttribute("type", nil)
            spellBtn:SetAttribute("clickbutton", nil)
        end
    end

    local closeBtn = bar.closeBtn
    if closeBtn and closeBtn.SetAttribute then
        local closeTarget = nil
        if charOpen and _G.CharacterFrame then
            closeTarget = clickable(_G.CharacterFrame.CloseButton) or clickable(_G.CharacterFrameCloseButton)
        elseif profOpen then
            local pf = getActiveProfessionsFrame()
            if pf then
                closeTarget = clickable(pf.CloseButton)
                    or clickable(_G.ProfessionsFrameCloseButton)
                    or clickable(_G.ProfessionsBookFrameCloseButton)
                    or clickable(_G.TradeSkillFrameCloseButton)
                    or clickable(_G.CraftFrameCloseButton)
            end
        elseif spellsOpen then
            local sf = isFrameShown(_G.PlayerSpellsFrame) and _G.PlayerSpellsFrame or _G.SpellBookFrame
            if sf then
                closeTarget = clickable(sf.CloseButton) or clickable(_G.PlayerSpellsFrameCloseButton) or clickable(_G.SpellBookFrameCloseButton)
            end
        end
        if closeTarget then
            closeBtn:SetAttribute("type", "click")
            closeBtn:SetAttribute("clickbutton", closeTarget)
        else
            closeBtn:SetAttribute("type", nil)
            closeBtn:SetAttribute("clickbutton", nil)
        end
    end
end

-- ---------------------------------------------------------------------------
-- Tab actions & Right-wing alignment
-- ---------------------------------------------------------------------------

function Dock:SelectSquancherTab()
    if not inCombat() then
        -- Wide peer drawers (Professions/Spells) are hidden out of combat so
        -- Squancher occupies the clean Left Pane without wide pages peeking out.
        -- CharacterFrame stays open underneath for instant Character <-> Squancher switching.
        if isProfessionsShown() and type(_G.HideUIPanel) == "function" then
            beginSwitch("squancher")
            hideProfessionsOutOfCombat()
            endSwitchSoon()
        end
        if isSpellsShown() and type(_G.HideUIPanel) == "function" then
            beginSwitch("squancher")
            local sf = isFrameShown(_G.PlayerSpellsFrame) and _G.PlayerSpellsFrame or _G.SpellBookFrame
            pcall(_G.HideUIPanel, sf)
            endSwitchSoon()
        end
    end
    State.activeLeft = "squancher"
    if ns.CompanionDrawer and type(ns.CompanionDrawer.RecallSpeech) == "function" then
        ns.CompanionDrawer:RecallSpeech()
    end
    self:Sync()
    self:SyncRightWing()
end

function Dock:ToggleLootTab()
    if not ns.CompanionLootDrawer then return false end

    if isLootShown() then
        ns.CompanionLootDrawer:Hide(false)
        refreshTabVisuals()
        return false
    end

    -- Hide conflicting wide drawers (Professions/Spells) out of combat and
    -- ensure a clean left pane exists (CharacterFrame or Squancher).
    if not inCombat() and (isProfessionsShown() or isSpellsShown()) then
        openCharacterOutOfCombat()
    elseif not isCharacterShown() and not isCompanionShown() then
        if not inCombat() then
            openCharacterOutOfCombat()
        elseif ns.CompanionDrawer and type(ns.CompanionDrawer.RecallSpeech) == "function" then
            ns.CompanionDrawer:RecallSpeech()
        end
    end

    -- Hide Choices right wing if currently visible so Loot takes the right wing cleanly.
    local optFrame = ns.CompanionDrawer and type(ns.CompanionDrawer.GetOptionsFrame) == "function" and ns.CompanionDrawer:GetOptionsFrame()
    if optFrame and optFrame:IsShown() then
        optFrame:Hide()
    end

    local geom = self:GetRightWingGeom()
    local comp = isCompanionShown() and ns.CompanionDrawer and ns.CompanionDrawer:GetFrame() or nil
    local choicesCount = (ns.CompanionDrawer and type(ns.CompanionDrawer.GetActiveChoicesCount) == "function")
        and ns.CompanionDrawer:GetActiveChoicesCount() or 0

    local opts = {
        width = geom.width,
        height = geom.height,
        botOffset = geom.botOffset,
        hasChoices = choicesCount > 0,
        choicesCount = choicesCount,
        onSwitchToChoices = function()
            if ns.CompanionDrawer and type(ns.CompanionDrawer.OpenActiveChoices) == "function" then
                ns.CompanionDrawer:OpenActiveChoices()
            end
        end,
        delay = 0.02,
    }
    if not comp then
        opts.rectOverride = { left = geom.left, bottom = geom.bottom }
    end

    if type(ns.CompanionLootDrawer.ReopenLast) == "function" then
        ns.CompanionLootDrawer:ReopenLast(comp, opts)
    elseif hasAnyLootCatalog() and type(ns.CompanionLootDrawer.Show) == "function" then
        ns.CompanionLootDrawer:Show(ns.CompanionLootDrawer:GetLastCatalog(), comp, opts)
    end

    self:Sync()
    return isLootShown()
end

function Dock:SyncRightWing()
    if not isLootShown() then return end
    local geom = self:GetRightWingGeom()
    local comp = isCompanionShown() and ns.CompanionDrawer and ns.CompanionDrawer:GetFrame() or nil
    if comp then
        ns.CompanionLootDrawer:SyncGeometry(comp, geom.width, geom.height, geom.botOffset)
    elseif isCharacterShown() then
        ns.CompanionLootDrawer:SyncGeometry(nil, geom.width, geom.height, geom.botOffset, {
            left = geom.left,
            bottom = geom.bottom,
        })
    end
    if type(ns.CompanionLootDrawer.RefreshTabs) == "function" then
        ns.CompanionLootDrawer:RefreshTabs()
    end
end

function Dock:CloseHub()
    State.switchingTab = nil
    if isLootShown() then
        ns.CompanionLootDrawer:Hide(true)
    end
    local optFrame = ns.CompanionDrawer and type(ns.CompanionDrawer.GetOptionsFrame) == "function" and ns.CompanionDrawer:GetOptionsFrame()
    if optFrame and optFrame:IsShown() then
        optFrame:Hide()
    end
    if isCompanionShown() then
        local comp = ns.CompanionDrawer and ns.CompanionDrawer:GetFrame()
        if comp then comp:Hide() end
    end
    if not inCombat() and type(_G.HideUIPanel) == "function" then
        if isCharacterShown() then pcall(_G.HideUIPanel, _G.CharacterFrame) end
        hideProfessionsOutOfCombat()
        if isSpellsShown() then
            local sf = isFrameShown(_G.PlayerSpellsFrame) and _G.PlayerSpellsFrame or _G.SpellBookFrame
            pcall(_G.HideUIPanel, sf)
        end
    end
    State.activeLeft = nil
    if not inCombat() and State.bar and State.bar:IsShown() then
        State.bar:SetScript("OnUpdate", nil)
        State.bar:Hide()
    elseif inCombat() and State.bar and State.bar:IsShown() then
        State.combatPending = true
    end
    syncTitlePlates(false)
    self:SyncSecureButtons()
end

function Dock:IsShown()
    return State.bar ~= nil and State.bar:IsShown() == true
end

function Dock:GetBar()
    return State.bar
end

function Dock:GetActiveLeft()
    return State.activeLeft
end

function Dock:ShouldKeepLootWhenSpeechHides()
    return isCharacterShown() and isLootShown()
end

-- ---------------------------------------------------------------------------
-- Central Sync & Positioning
-- ---------------------------------------------------------------------------

local function resolveActiveLeft()
    if isCompanionShown() then return "squancher" end
    if isCharacterShown() then return "character" end
    if isProfessionsShown() then return "professions" end
    if isSpellsShown() then return "spells" end
    return nil
end

function Dock:PositionBar(rect)
    local bar = ensureBar()
    if inCombat() then
        State.combatPending = true
        return false
    end
    rect = rect or self:GetLeftPaneRect(State.activeLeft == "character")
    if not rect then return false end

    local sideInset = self.BAR_SIDE_INSET or 3
    local topInset = self.BAR_TOP_INSET or 2
    local barW = clamp((rect.width or 350) - (sideInset * 2), 240, 460)
    local uiH = (_G.UIParent and _G.UIParent.GetHeight and safeNum(_G.UIParent:GetHeight())) or 720
    local barBottom = clamp((rect.top or 560) - topInset - self.BAR_HEIGHT, 0, math.max(0, uiH - self.BAR_HEIGHT - 2))

    bar:SetFrameStrata(self.STRATA)
    bar:SetFrameLevel(self.BAR_LEVEL)
    bar:ClearAllPoints()
    bar:SetPoint("BOTTOMLEFT", _G.UIParent, "BOTTOMLEFT", (rect.left or 20) + sideInset, barBottom)
    bar:SetSize(barW, self.BAR_HEIGHT)
    layoutTabs(barW)
    return true
end

function Dock:Sync(revealIfNew)
    local active = resolveActiveLeft()
    State.activeLeft = active

    if not active then
        if isSwitching() then return end
        if not inCombat() then
            if State.bar and State.bar:IsShown() then
                State.bar:SetScript("OnUpdate", nil)
                State.bar:Hide()
            end
            syncTitlePlates(false)
            self:SyncSecureButtons()
        else
            State.combatPending = true
        end
        return
    end

    local bar = ensureBar()
    if inCombat() then
        State.combatPending = true
        State.securePending = true
        refreshTabVisuals()
        syncTitlePlates(bar:IsShown())
        return
    end

    local wasHidden = not bar:IsShown()
    self:PositionBar()
    bar:Show()
    if wasHidden and revealIfNew and ns.DrawerMotion and type(ns.DrawerMotion.Reveal) == "function" then
        ns.DrawerMotion:Reveal(bar, 0)
    else
        bar:SetAlpha(1)
    end

    syncTitlePlates(true)
    refreshTabVisuals()
    self:SyncSecureButtons()
    self:SyncRightWing()
end

function Dock:QueueFit()
    if State.fitQueued then return end
    State.fitQueued = true
    local function run()
        State.fitQueued = false
        if resolveActiveLeft() then
            self:Sync(false)
        end
    end
    if _G.C_Timer and _G.C_Timer.After then
        _G.C_Timer.After(0, run)
    else
        run()
    end
end

local function queueSettledFits()
    Dock:QueueFit()
    if _G.C_Timer and _G.C_Timer.After then
        _G.C_Timer.After(0.05, function()
            if resolveActiveLeft() then Dock:Sync(false) end
        end)
        _G.C_Timer.After(0.28, function()
            if resolveActiveLeft() then Dock:Sync(false) end
        end)
    end
end

-- ---------------------------------------------------------------------------
-- Lifecycle Callbacks (Native Windows, CompanionDrawer, CompanionLootDrawer)
-- ---------------------------------------------------------------------------

function Dock:OnNativeShown(kind)
    if kind == "character" then
        if not inCombat() and (isProfessionsShown() or isSpellsShown()) and _G.C_Timer and _G.C_Timer.After then
            _G.C_Timer.After(0, function()
                if inCombat() or not isCharacterShown() then return end
                beginSwitch("character")
                hideProfessionsOutOfCombat()
                if isSpellsShown() and type(_G.HideUIPanel) == "function" then
                    local sf = isFrameShown(_G.PlayerSpellsFrame) and _G.PlayerSpellsFrame or _G.SpellBookFrame
                    pcall(_G.HideUIPanel, sf)
                end
                endSwitchSoon()
                Dock:Sync()
            end)
        end
        if isCompanionShown() then
            if isCompanionSpeaking() and State.switchingTab ~= "character" then
                -- Squancher was speaking standalone when the player pressed C:
                -- keep Squancher cleanly docked on top of CharacterFrame's Left Pane
                -- at DIALOG strata, and re-align geometry to CharacterFrame.
                State.activeLeft = "squancher"
                if ns.CompanionDrawer and type(ns.CompanionDrawer.SyncLayout) == "function" then
                    ns.CompanionDrawer:SyncLayout()
                end
            else
                -- Squancher is silent or user explicitly switched to Character:
                -- hide speech overlay (preserving audio + Loot) to reveal 3D Character.
                if ns.CompanionDrawer and type(ns.CompanionDrawer.DismissSpeechToCharacter) == "function" then
                    ns.CompanionDrawer:DismissSpeechToCharacter({ keepLoot = true })
                end
                State.activeLeft = "character"
            end
        else
            State.activeLeft = "character"
        end
    elseif kind == "professions" then
        if not inCombat() and (isCharacterShown() or isSpellsShown()) and _G.C_Timer and _G.C_Timer.After then
            _G.C_Timer.After(0, function()
                if inCombat() or not isProfessionsShown() then return end
                beginSwitch("professions")
                if isCharacterShown() and type(_G.HideUIPanel) == "function" then
                    pcall(_G.HideUIPanel, _G.CharacterFrame)
                end
                if isSpellsShown() and type(_G.HideUIPanel) == "function" then
                    local sf = isFrameShown(_G.PlayerSpellsFrame) and _G.PlayerSpellsFrame or _G.SpellBookFrame
                    pcall(_G.HideUIPanel, sf)
                end
                endSwitchSoon()
                Dock:Sync()
            end)
        end
        if isCompanionShown() and ns.CompanionDrawer and type(ns.CompanionDrawer.DismissSpeechToCharacter) == "function" then
            ns.CompanionDrawer:DismissSpeechToCharacter({ keepLoot = false })
        end
        if isLootShown() then ns.CompanionLootDrawer:Hide(true) end
        State.activeLeft = "professions"
    elseif kind == "spells" then
        if not inCombat() and (isCharacterShown() or isProfessionsShown()) and _G.C_Timer and _G.C_Timer.After then
            _G.C_Timer.After(0, function()
                if inCombat() or not isSpellsShown() then return end
                beginSwitch("spells")
                if isCharacterShown() and type(_G.HideUIPanel) == "function" then
                    pcall(_G.HideUIPanel, _G.CharacterFrame)
                end
                hideProfessionsOutOfCombat()
                endSwitchSoon()
                Dock:Sync()
            end)
        end
        if isCompanionShown() and ns.CompanionDrawer and type(ns.CompanionDrawer.DismissSpeechToCharacter) == "function" then
            ns.CompanionDrawer:DismissSpeechToCharacter({ keepLoot = false })
        end
        if isLootShown() then ns.CompanionLootDrawer:Hide(true) end
        State.activeLeft = "spells"
    end

    self:Sync(true)
    queueSettledFits()
end

function Dock:OnNativeHidden(kind, frame)
    restoreTitlePlate(frame)

    if kind == "character" and not isSwitching() and not isProfessionsShown() and not isSpellsShown() then
        -- Player pressed C again (or Escape / native X) on CharacterFrame:
        -- close the entire unified hub cleanly.
        if isLootShown() then
            ns.CompanionLootDrawer:Hide(true)
        end
        local optFrame = ns.CompanionDrawer and type(ns.CompanionDrawer.GetOptionsFrame) == "function" and ns.CompanionDrawer:GetOptionsFrame()
        if optFrame and optFrame:IsShown() then
            optFrame:Hide()
        end
        if isCompanionShown() then
            local comp = ns.CompanionDrawer and ns.CompanionDrawer:GetFrame()
            if comp then comp:Hide() end
        end
    end

    self:Sync(false)
end

function Dock:OnCompanionShown()
    State.activeLeft = "squancher"
    self:Sync(true)
    queueSettledFits()
end

function Dock:OnCompanionHidden()
    if isCharacterShown() then
        State.activeLeft = "character"
        self:Sync(false)
        self:SyncRightWing()
        return
    end
    self:Sync(false)
end

function Dock:OnLootVisibilityChanged()
    refreshTabVisuals()
    if isLootShown() then
        self:SyncRightWing()
    end
end

function Dock:OnVoiceStateChanged(state)
    State.voiceState = tostring(state or "idle")
    refreshSquancherIndicator()
end

function Dock:OnSpeechStateChanged()
    refreshSquancherIndicator()
    refreshTabVisuals()
end

-- ---------------------------------------------------------------------------
-- Frame Hook Registration & Event Bootstrap
-- ---------------------------------------------------------------------------

local function hookNativeFrame(frame, kind)
    if not frame or State.hookedFrames[frame] then return end
    if frame.IsForbidden and frame:IsForbidden() then return end
    State.hookedFrames[frame] = true

    if frame.HookScript then
        frame:HookScript("OnShow", function()
            Dock:OnNativeShown(kind, frame)
        end)
        frame:HookScript("OnHide", function()
            Dock:OnNativeHidden(kind, frame)
        end)
        frame:HookScript("OnSizeChanged", function()
            if frame:IsShown() then Dock:QueueFit() end
        end)
    end
    if type(_G.hooksecurefunc) == "function" then
        if type(frame.SetPoint) == "function" then
            _G.hooksecurefunc(frame, "SetPoint", function()
                if frame:IsShown() then Dock:QueueFit() end
            end)
        end
        if type(frame.SetScale) == "function" then
            _G.hooksecurefunc(frame, "SetScale", function()
                if frame:IsShown() then Dock:QueueFit() end
            end)
        end
    end
end

function Dock:EnsureHooks()
    hookNativeFrame(_G.CharacterFrame, "character")
    hookNativeFrame(_G.ProfessionsFrame, "professions")
    hookNativeFrame(_G.ProfessionsBookFrame, "professions")
    hookNativeFrame(_G.TradeSkillFrame, "professions")
    hookNativeFrame(_G.CraftFrame, "professions")
    hookNativeFrame(_G.PlayerSpellsFrame, "spells")
    hookNativeFrame(_G.SpellBookFrame, "spells")

    if not State.layoutHooked and ns.LayoutWindows and type(ns.LayoutWindows.Apply) == "function" and type(_G.hooksecurefunc) == "function" then
        State.layoutHooked = true
        _G.hooksecurefunc(ns.LayoutWindows, "Apply", function(_, _, frame)
            if frame and (frame == _G.CharacterFrame
                or frame == _G.ProfessionsFrame or frame == _G.ProfessionsBookFrame
                or frame == _G.TradeSkillFrame or frame == _G.CraftFrame
                or frame == _G.PlayerSpellsFrame or frame == _G.SpellBookFrame) and frame:IsShown() then
                Dock:QueueFit()
            end
        end)
    end

    if not State.chatHooked and ns.DarkSkin and type(ns.DarkSkin.LayoutChat) == "function" and type(_G.hooksecurefunc) == "function" then
        State.chatHooked = true
        _G.hooksecurefunc(ns.DarkSkin, "LayoutChat", function()
            if resolveActiveLeft() then Dock:QueueFit() end
        end)
    end

    State.hooksReady = true
end

local events = CreateFrame("Frame")
events:RegisterEvent("PLAYER_LOGIN")
events:RegisterEvent("ADDON_LOADED")
events:RegisterEvent("PLAYER_REGEN_ENABLED")
events:SetScript("OnEvent", function(_, event)
    if event == "PLAYER_LOGIN" or event == "ADDON_LOADED" then
        Dock:EnsureHooks()
        if resolveActiveLeft() then
            Dock:Sync(false)
        end
    elseif event == "PLAYER_REGEN_ENABLED" then
        if State.combatPending or State.securePending then
            State.combatPending = false
            State.securePending = false
            Dock:Sync(false)
            Dock:SyncSecureButtons()
        end
    end
end)
