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
    BAR_TOP_INSET = 6,
    BAR_SIDE_INSET = 6,
    STRATA = "DIALOG",
    BAR_LEVEL = 545,
    COMPANION_LEVEL = 534,
    RIGHT_WING_LEVEL = 532,
}
ns.CharacterDock = Dock

local TEX_CIRCLE = [[Interface\CHARACTERFRAME\TempPortraitAlphaMaskSmall]]

local CHAR_SUBTAB_META = {
    [1] = { key = "stats",    label = "Stats",  title = "Character Stats" },
    [2] = { key = "rep",      label = "Rep",    title = "Reputation" },
    [3] = { key = "skills",   label = "Skills", title = "Skills" },
    [4] = { key = "pvp",      label = "PvP",    title = "Player vs. Player" },
    [5] = { key = "currency", label = "Cur",    title = "Currency" },
    [6] = { key = "statslog", label = "Log",    title = "Statistics" },
}

local MAX_CHAR_SUBTABS = 6
local MAX_PROF_SUBTABS = 8
local MAX_CHOICES_MODE_TABS = 10

local NINE_SLICE_EDGES = {
    "TopLeftCorner", "TopRightCorner", "BottomLeftCorner", "BottomRightCorner",
    "TopEdge", "BottomEdge", "LeftEdge", "RightEdge",
}

local STRATA_RANK = {
    WORLD = 0, BACKGROUND = 1, LOW = 2, MEDIUM = 3,
    HIGH = 4, DIALOG = 5, FULLSCREEN = 6, FULLSCREEN_DIALOG = 7, TOOLTIP = 8,
}

local CHAR_SUBFRAME_NAMES = {
    [1] = "PaperDollFrame",
    [2] = "ReputationFrame",
    [3] = "SkillsFrame",
    [4] = "PVPRankFrame",
    [5] = "TokenFrame",
    [6] = "StatisticsFrame",
}

local LEFT_EQUIP_SLOTS = {
    "CharacterHeadSlot", "CharacterNeckSlot", "CharacterShoulderSlot", "CharacterBackSlot",
    "CharacterChestSlot", "CharacterShirtSlot", "CharacterTabardSlot", "CharacterWristSlot",
}

local RIGHT_EQUIP_SLOTS = {
    "CharacterHandsSlot", "CharacterWaistSlot", "CharacterLegsSlot", "CharacterFeetSlot",
    "CharacterFinger0Slot", "CharacterFinger1Slot", "CharacterTrinket0Slot", "CharacterTrinket1Slot",
}

local TAB_ORDER = { "character", "squancher", "loot", "professions", "spells" }

local DOCK_BADGE_LABELS = {
    character   = "Character",
    squancher   = "Squancher",
    professions = "Professions",
    spells      = "Spells",
}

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
    rightBar = nil,
    activeLeft = nil,
    activeCharSubTab = 1,
    activeProfTab = nil,
    collapsedRightForWing = false,
    suppressedCharClose = false,
    lastLeftPaneW = nil,
    hidingInternal = false,
    switchingTab = nil,
    switchUntil = 0,
    combatPending = false,
    securePending = false,
    fitQueued = false,
    sizingChar = false,
    charHeightQueued = false,
    hooksReady = false,
    layoutHooked = false,
    chatHooked = false,
    themeHooked = false,
    mapHeightHooked = false,
    worldMapHideHooked = false,
    readerHeightHooked = false,
    readerHideHooked = false,
    questHeightHooked = false,
    questHideHooked = false,
    voiceState = "idle",
    pulseElapsed = 0,
    leftShell = nil,
    rightShell = nil,
    statsArrow = nil,
    statsClosing = false,
    splitSeamLocal = 0,
    lastStatsOpenAt = 0,
    suppressedPlates = {},
    wantedShown = setmetatable({}, { __mode = "k" }),
    suppressedSideItems = setmetatable({}, { __mode = "k" }),
    hookedSideItems = setmetatable({}, { __mode = "k" }),
    hookedCharMethods = setmetatable({}, { __mode = "k" }),
    hookedProfMethods = setmetatable({}, { __mode = "k" }),
    hookedSpellsMethods = setmetatable({}, { __mode = "k" }),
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

local function isChoicesShown()
    local opt = ns.CompanionDrawer and type(ns.CompanionDrawer.GetOptionsFrame) == "function"
        and ns.CompanionDrawer:GetOptionsFrame()
    return isFrameShown(opt)
end

local function isRightWingShown()
    return isLootShown()
end

local function getNativeCloseButton(frame)
    if not frame then return nil end
    if frame.CloseButton then return frame.CloseButton end
    if frame == _G.CharacterFrame then return _G.CharacterFrameCloseButton end
    if frame == _G.ProfessionsFrame then return _G.ProfessionsFrameCloseButton end
    if frame == _G.ProfessionsBookFrame then return _G.ProfessionsBookFrameCloseButton end
    if frame == _G.TradeSkillFrame then return _G.TradeSkillFrameCloseButton end
    if frame == _G.CraftFrame then return _G.CraftFrameCloseButton end
    if frame == _G.PlayerSpellsFrame then return _G.PlayerSpellsFrameCloseButton end
    if frame == _G.SpellBookFrame then return _G.SpellBookFrameCloseButton end
    return nil
end

local function hasVisibleNativeClose(frame)
    local btn = getNativeCloseButton(frame)
    if not btn then return false end
    return (type(btn.IsShown) ~= "function") or (btn:IsShown() == true)
end

local function hasVisibleNativeMaximize(frame)
    if not frame then return false end
    local mm = frame.MaximizeMinimizeFrame
    if mm and ((type(mm.IsShown) ~= "function") or (mm:IsShown() == true)) then
        local maxB = mm.MaximizeButton
        local minB = mm.MinimizeButton
        if (maxB and ((type(maxB.IsShown) ~= "function") or (maxB:IsShown() == true)))
            or (minB and ((type(minB.IsShown) ~= "function") or (minB:IsShown() == true)))
            or (not maxB and not minB) then
            return true
        end
    end
    local maxBtn = frame.MaximizeButton or (frame.TitleContainer and frame.TitleContainer.MaximizeButton)
    if maxBtn and ((type(maxBtn.IsShown) ~= "function") or (maxBtn:IsShown() == true)) then
        return true
    end
    local minBtn = frame.MinimizeButton or (frame.TitleContainer and frame.TitleContainer.MinimizeButton)
    if minBtn and ((type(minBtn.IsShown) ~= "function") or (minBtn:IsShown() == true)) then
        return true
    end
    return false
end

local function nativeTopRightReserve(frame, sideInset)
    if hasVisibleNativeMaximize(frame) then
        return 52
    end
    if hasVisibleNativeClose(frame) then
        return 30
    end
    return sideInset or 3
end

local suppressedNativeClose = setmetatable({}, { __mode = "k" })
local function setDockedNativeCloseSuppressed(frame, suppress)
    if not frame then return end
    local closeBtn = getNativeCloseButton(frame)
    local mm = frame.MaximizeMinimizeFrame
    if suppress then
        if closeBtn then
            closeBtn._sqSuppressedByHeader = true
            if closeBtn.SetAlpha then pcall(closeBtn.SetAlpha, closeBtn, 0) end
            if closeBtn.EnableMouse then pcall(closeBtn.EnableMouse, closeBtn, false) end
            local rims = ns.DarkSkin and ns.DarkSkin.byFrame and ns.DarkSkin.byFrame[closeBtn]
            if type(rims) == "table" then
                for _, r in pairs(rims) do if r and r.SetAlpha then r:SetAlpha(0) end end
            end
        end
        if mm then
            mm._sqSuppressedByHeader = true
            if mm.SetAlpha then pcall(mm.SetAlpha, mm, 0) end
            if mm.EnableMouse then pcall(mm.EnableMouse, mm, false) end
            for _, key in ipairs({ "MaximizeButton", "MinimizeButton" }) do
                local sub = mm[key]
                if sub then
                    sub._sqSuppressedByHeader = true
                    if sub.SetAlpha then pcall(sub.SetAlpha, sub, 0) end
                    if sub.EnableMouse then pcall(sub.EnableMouse, sub, false) end
                end
            end
        end
        suppressedNativeClose[frame] = true
        if frame == _G.CharacterFrame then State.suppressedCharClose = true end
    elseif suppressedNativeClose[frame] then
        if closeBtn then
            closeBtn._sqSuppressedByHeader = nil
            if closeBtn.SetAlpha then pcall(closeBtn.SetAlpha, closeBtn, 1) end
            if closeBtn.EnableMouse then pcall(closeBtn.EnableMouse, closeBtn, true) end
            local rims = ns.DarkSkin and ns.DarkSkin.byFrame and ns.DarkSkin.byFrame[closeBtn]
            if type(rims) == "table" then
                for _, r in pairs(rims) do if r and r.SetAlpha then r:SetAlpha(1) end end
            end
        end
        if mm then
            mm._sqSuppressedByHeader = nil
            if mm.SetAlpha then pcall(mm.SetAlpha, mm, 1) end
            if mm.EnableMouse then pcall(mm.EnableMouse, mm, true) end
            for _, key in ipairs({ "MaximizeButton", "MinimizeButton" }) do
                local sub = mm[key]
                if sub then
                    sub._sqSuppressedByHeader = nil
                    if sub.SetAlpha then pcall(sub.SetAlpha, sub, 1) end
                    if sub.EnableMouse then pcall(sub.EnableMouse, sub, true) end
                end
            end
        end
        suppressedNativeClose[frame] = nil
        if frame == _G.CharacterFrame then State.suppressedCharClose = false end
    end
end

local function setCharacterNativeCloseSuppressed(cf, suppress)
    setDockedNativeCloseSuppressed(cf or _G.CharacterFrame, suppress)
end

-- ---------------------------------------------------------------------------
-- Standalone Split Character / Stats Shells (Zero Reparenting)
-- ---------------------------------------------------------------------------

local function isCharacterRightExpanded(cf)
    cf = cf or _G.CharacterFrame
    if not isFrameShown(cf) then return false end
    if type(cf.IsRightPaneCollapsed) == "function" and cf:IsRightPaneCollapsed() == true then
        return false
    end
    if cf.RightPaneHost and type(cf.RightPaneHost.IsShown) == "function" and not cf.RightPaneHost:IsShown() then
        return false
    end
    return true
end

local function hideMonolithicCharacterChrome(cf)
    cf = cf or _G.CharacterFrame
    if not cf then return end
    local skin = ns.DarkSkin
    local by = skin and skin.byFrame and skin.byFrame[cf]
    if type(by) == "table" then
        for _, rim in pairs(by) do
            if rim then
                if rim.Hide then pcall(rim.Hide, rim) end
                if rim.cornerHost and rim.cornerHost.Hide then pcall(rim.cornerHost.Hide, rim.cornerHost) end
            end
        end
    end
    local parchment = ns.NativeParchmentSkins
    local fill = parchment and parchment.fills and parchment.fills[cf]
    if fill and fill.Hide then pcall(fill.Hide, fill) end
end

local function collectRightPaneRegions(cf)
    cf = cf or _G.CharacterFrame
    local list, seen = {}, {}
    local function add(r)
        if r and not seen[r] then
            seen[r] = true
            list[#list + 1] = r
        end
    end
    if cf then
        add(cf.RightPaneHost)
        add(_G.CharacterStatsPaneScrollBox)
        add(_G.CharacterStatsPanePetScrollBox)
        add(_G.CharacterStatsPane)
        add(_G.PaperDollSidebarTabs)
        if _G.PaperDollFrame then
            add(_G.PaperDollFrame.TitleManagerPane)
            add(_G.PaperDollFrame.EquipmentManagerPane)
        end
        for _, pane in ipairs(cf.SidePanes or {}) do
            add(pane)
        end
    end
    if State.rightBar then add(State.rightBar) end
    return list
end

local function restoreRegionsAlpha(regions)
    for _, r in ipairs(regions or {}) do
        if r and r.SetAlpha then pcall(r.SetAlpha, r, 1) end
    end
end

function Dock:IsSplitActive()
    return State.leftShell ~= nil and State.rightShell ~= nil
end

function Dock:GetSplitShells()
    return State.leftShell, State.rightShell
end

function Dock:EnsureSplitShells(cf)
    cf = cf or _G.CharacterFrame
    if not (cf and cf.LeftPaneHost and cf.RightPaneHost) then
        return State.leftShell, State.rightShell
    end
    local skin = ns.DarkSkin
    if not skin then return State.leftShell, State.rightShell end
    if State.leftShell and State.rightShell then
        hideMonolithicCharacterChrome(cf)
        return State.leftShell, State.rightShell
    end
    if inCombat() then
        State.combatPending = true
        return State.leftShell, State.rightShell
    end

    local baseLvl = math.max(1, safeNum(cf:GetFrameLevel()) or 1)

    local leftShell = CreateFrame("Frame", "SquancherCharLeftShell", cf)
    leftShell:EnableMouse(false)
    leftShell.ignoreInLayout = true
    leftShell:SetFrameLevel(baseLvl)
    local leftFill = leftShell:CreateTexture(nil, "BACKGROUND", nil, -8)
    skin:PaintFill(leftFill)
    local leftBorder = skin:Panel(leftShell, "dialog", 0)
    if leftBorder then skin:FitPanelBackground(leftFill, leftBorder) end
    leftShell.bgFill = leftFill
    leftShell.border = leftBorder

    local rightShell = CreateFrame("Frame", "SquancherCharRightShell", cf)
    rightShell:EnableMouse(false)
    rightShell.ignoreInLayout = true
    rightShell:SetFrameLevel(baseLvl)
    local rightFill = rightShell:CreateTexture(nil, "BACKGROUND", nil, -8)
    skin:PaintFill(rightFill)
    local rightBorder = skin:Panel(rightShell, "dialog", 0)
    if rightBorder then skin:FitPanelBackground(rightFill, rightBorder) end
    rightShell.bgFill = rightFill
    rightShell.border = rightBorder
    rightShell:Hide()

    -- Side reopen handle on the Character drawer's right rim (mirrors MapDrawer's arrow on QuestDrawer).
    if type(skin.DrawerArrow) == "function" and not State.statsArrow then
        local arrow = skin:DrawerArrow(leftShell, "Stats")
        skin:PointDrawerArrow(arrow, "right")
        arrow:SetFrameLevel(baseLvl + 12)
        arrow:SetScript("OnClick", function()
            Dock:ExpandStatsDrawer(0)
        end)
        arrow:Hide()
        State.statsArrow = arrow
    end

    State.leftShell = leftShell
    State.rightShell = rightShell
    hideMonolithicCharacterChrome(cf)
    self:LayoutSplitShells(cf)
    return leftShell, rightShell
end

function Dock:GetLeftShell(cf)
    if not State.leftShell then
        self:EnsureSplitShells(cf or _G.CharacterFrame)
    end
    return State.leftShell
end

function Dock:LayoutSplitShells(cf)
    cf = cf or _G.CharacterFrame
    if not (cf and cf.LeftPaneHost and cf.RightPaneHost) then return false end
    if inCombat() then
        State.combatPending = true
        return false
    end
    local leftShell, rightShell = self:EnsureSplitShells(cf)
    if not (leftShell and rightShell) then return false end

    hideMonolithicCharacterChrome(cf)

    local skin = ns.DarkSkin
    local chat = skin and skin.chatPanel
    if skin and skin.MatchBorderScale then
        skin:MatchBorderScale(leftShell, chat, "dialog")
        skin:MatchBorderScale(rightShell, chat, "dialog")
    end

    local leftW = safeNum(cf.LeftPaneHost:GetWidth())
    if not leftW or leftW < 100 then leftW = 398 end
    local rightW = safeNum(cf.RightPaneHost:GetWidth())
    if not rightW or rightW < 100 then rightW = 233 end

    leftShell:ClearAllPoints()
    leftShell:SetPoint("TOPLEFT", cf, "TOPLEFT", 0, 0)
    leftShell:SetPoint("BOTTOMLEFT", cf, "BOTTOMLEFT", 0, 0)
    leftShell:SetWidth(leftW)
    leftShell:Show()

    local cfEff = safeNum(cf:GetEffectiveScale()) or 1
    local gapPx = 0
    if skin and skin.RimOuterPixels then
        local lOut = skin:RimOuterPixels(leftShell, "dialog")
        local rOut = skin:RimOuterPixels(rightShell, "dialog")
        gapPx = (skin.material == "gear") and math.max(0, rOut - lOut) or (lOut + rOut)
    end
    local seamLocal = (cfEff > 0) and (gapPx / cfEff) or 0
    State.splitSeamLocal = seamLocal

    rightShell:ClearAllPoints()
    rightShell:SetPoint("TOPLEFT", leftShell, "TOPRIGHT", seamLocal, 0)
    rightShell:SetPoint("BOTTOMLEFT", leftShell, "BOTTOMRIGHT", seamLocal, 0)
    rightShell:SetWidth(rightW)

    -- Shift Blizzard's RightPaneHost by seamLocal (zero reparenting: carries all 6 tabs' right content!).
    cf.RightPaneHost:ClearAllPoints()
    cf.RightPaneHost:SetPoint("TOPLEFT", cf.LeftPaneHost, "TOPRIGHT", seamLocal, 0)
    cf.RightPaneHost:SetPoint("BOTTOMLEFT", cf.LeftPaneHost, "BOTTOMRIGHT", seamLocal, 0)

    if skin and skin.FitPanelBackground then
        local lb = skin.byFrame and skin.byFrame[leftShell] and skin.byFrame[leftShell].dialog
        local rb = skin.byFrame and skin.byFrame[rightShell] and skin.byFrame[rightShell].dialog
        if lb and leftShell.bgFill then skin:FitPanelBackground(leftShell.bgFill, lb) end
        if rb and rightShell.bgFill then skin:FitPanelBackground(rightShell.bgFill, rb) end
    end

    local expanded = isCharacterRightExpanded(cf) and not isRightWingShown()
    if expanded then
        if not State.statsClosing then
            rightShell:SetAlpha(1)
            rightShell:Show()
        end
    elseif not State.statsClosing then
        rightShell:Hide()
    end

    if State.statsArrow then
        local lOutLocal = (skin and skin.RimOuterPixels and cfEff > 0)
            and (skin:RimOuterPixels(leftShell, "dialog") / cfEff) or 4
        State.statsArrow:ClearAllPoints()
        State.statsArrow:SetPoint("LEFT", leftShell, "RIGHT", lOutLocal + 2, 0)
        State.statsArrow:SetShown(isCharacterShown() and not expanded and not isRightWingShown() and not State.statsClosing)
    end
    return true
end

function Dock:PlayStatsDrawerOpen(delay)
    local cf = _G.CharacterFrame
    if not (State.leftShell and State.rightShell and isCharacterShown()) then return false end
    if not isCharacterRightExpanded(cf) or isRightWingShown() then return false end
    local motion = ns.DrawerMotion
    if not (motion and type(motion.Open) == "function") then return false end

    delay = math.max(0, tonumber(delay) or 0)
    State.statsClosing = false
    State.lastStatsOpenAt = nowMono()
    if type(motion.CancelClose) == "function" then
        motion:CancelClose(State.rightShell)
    end

    local regions = collectRightPaneRegions(cf)
    restoreRegionsAlpha(regions)

    -- Reset rightShell shown state so DrawerMotion plays cleanly every open.
    State.rightShell:Hide()
    State.rightShell:SetAlpha(1)
    State.rightShell:Show()
    if State.statsArrow then State.statsArrow:Hide() end

    motion:Open(State.rightShell, State.leftShell, State.rightShell, "dialog", "right", delay)
    if type(motion.Reveal) == "function" then
        for _, region in ipairs(regions) do
            motion:Reveal(region, delay)
        end
    end
    return true
end

function Dock:ExpandStatsDrawer(delay)
    local cf = _G.CharacterFrame
    if not isCharacterShown() then return false end
    if inCombat() then
        State.combatPending = true
        return false
    end
    if isLootShown() then ns.CompanionLootDrawer:Hide(true) end
    local optFrame = ns.CompanionDrawer and type(ns.CompanionDrawer.GetOptionsFrame) == "function" and ns.CompanionDrawer:GetOptionsFrame()
    if optFrame and optFrame:IsShown() then optFrame:Hide() end

    State.collapsedRightForWing = false
    State.statsClosing = false
    if type(cf.SetRightPaneCollapsed) == "function" then
        pcall(cf.SetRightPaneCollapsed, cf, false)
    end
    self:LayoutSplitShells(cf)
    self:SyncRightBar()
    self:PlayStatsDrawerOpen(delay or 0)
    return true
end

function Dock:CollapseStatsDrawer()
    local cf = _G.CharacterFrame
    if not isCharacterShown() then return false end
    if inCombat() then
        State.combatPending = true
        return false
    end
    if State.statsClosing then return false end

    local rs, ls = State.rightShell, State.leftShell
    local motion = ns.DrawerMotion
    if not (rs and ls and rs:IsShown() and motion and type(motion.Close) == "function") then
        if type(cf.SetRightPaneCollapsed) == "function" then
            pcall(cf.SetRightPaneCollapsed, cf, true)
        end
        self:LayoutSplitShells(cf)
        self:SyncRightBar()
        return true
    end

    State.statsClosing = true
    if State.statsArrow then State.statsArrow:Hide() end
    local regions = collectRightPaneRegions(cf)

    motion:Close(rs, ls, rs, "dialog", function()
        State.statsClosing = false
        restoreRegionsAlpha(regions)
        if State.rightBar then State.rightBar:Hide() end
        rs:SetAlpha(1)
        rs:Hide()
        if not inCombat() and isCharacterShown() and type(cf.SetRightPaneCollapsed) == "function" then
            pcall(cf.SetRightPaneCollapsed, cf, true)
        end
        Dock:LayoutSplitShells(cf)
        Dock:SyncRightBar()
    end, function(_, contentAlpha)
        for _, r in ipairs(regions) do
            if r and r.SetAlpha then pcall(r.SetAlpha, r, contentAlpha) end
        end
    end, "right")
    return true
end

local function syncHostStrata(hostBar, buttons)
    if not hostBar then return end
    local targetStrata = Dock.STRATA or "DIALOG"
    local targetRank = STRATA_RANK[targetStrata] or 5
    local maxActiveLvl = 0

    local function inspectFrame(f)
        if not f then return end
        local st = type(f.GetFrameStrata) == "function" and f:GetFrameStrata() or nil
        local rk = st and STRATA_RANK[st] or nil
        if rk and rk > targetRank then
            targetRank = rk
            targetStrata = st
        end
        local lv = type(f.GetFrameLevel) == "function" and safeNum(f:GetFrameLevel()) or nil
        if lv and lv > maxActiveLvl then
            maxActiveLvl = lv
        end
    end

    local activeHosts = {}
    if isCharacterShown() then activeHosts[#activeHosts + 1] = _G.CharacterFrame end
    local pf = getActiveProfessionsFrame()
    if pf then activeHosts[#activeHosts + 1] = pf end
    if isSpellsShown() then
        activeHosts[#activeHosts + 1] = isFrameShown(_G.PlayerSpellsFrame) and _G.PlayerSpellsFrame or _G.SpellBookFrame
    end

    for _, f in ipairs(activeHosts) do
        inspectFrame(f)
        inspectFrame(f.TitleContainer)
        inspectFrame(f.NineSlice)
        inspectFrame(f.RightPaneHost)
        local rims = ns.DarkSkin and ns.DarkSkin.byFrame and ns.DarkSkin.byFrame[f]
        if type(rims) == "table" then
            for _, rim in pairs(rims) do
                inspectFrame(rim)
            end
        end
    end

    local targetLevel = math.max(Dock.BAR_LEVEL or 540, maxActiveLvl + 40)
    if hostBar.SetFrameStrata then hostBar:SetFrameStrata(targetStrata) end
    if hostBar.SetFrameLevel then hostBar:SetFrameLevel(targetLevel) end

    if type(buttons) == "table" then
        for _, btn in ipairs(buttons) do
            if btn and btn.SetFrameLevel then
                btn:SetFrameLevel(targetLevel + 2)
                if btn.rim and btn.rim.SetFrameLevel then
                    btn.rim:SetFrameLevel(targetLevel + 3)
                end
            end
        end
    end
    if hostBar.titlePlate and hostBar.titlePlate.SetFrameLevel then
        hostBar.titlePlate:SetFrameLevel(targetLevel + 8)
    end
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
    local opt = ns.CompanionDrawer and type(ns.CompanionDrawer.GetOptionsFrame) == "function" and ns.CompanionDrawer:GetOptionsFrame()
    local loot = ns.CompanionLootDrawer and type(ns.CompanionLootDrawer.GetFrame) == "function" and ns.CompanionLootDrawer:GetFrame()

    if isFrameShown(cf) then keep[cf] = true; suppressTitlePlateFor(cf) end
    if isFrameShown(prof) then keep[prof] = true; suppressTitlePlateFor(prof) end
    if isFrameShown(spells) then keep[spells] = true; suppressTitlePlateFor(spells) end
    if isFrameShown(opt) then keep[opt] = true; suppressTitlePlateFor(opt) end
    if isFrameShown(loot) then keep[loot] = true; suppressTitlePlateFor(loot) end
    syncLevelInfoOffset(isFrameShown(cf))

    for frame in pairs(State.suppressedPlates) do
        if not keep[frame] then
            restoreTitlePlate(frame)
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

    State.lastLeftPaneW = width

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
    local dockGapUI = 0
    if ns.DarkSkin and ns.DarkSkin.StackedGap then
        local g = ns.DarkSkin:StackedGap("compact", "dialog")
        if g > 0 then
            local chat = ns.DarkSkin.chatPanel
            local cScale = (chat and chat.GetEffectiveScale and safeNum(chat:GetEffectiveScale())) or getUIScale()
            local uiScale = getUIScale()
            dockGapUI = g * cScale / (uiScale > 0 and uiScale or 1)
        end
    end
    local bottomUI = ((chatRect and chatRect.top) or 220) + dockGapUI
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
    local charShown = isCharacterShown()
    local rect = self:GetLeftPaneRect(charShown)
    local geom = ns.CompanionDrawer and type(ns.CompanionDrawer.GetRightWingGeom) == "function"
        and ns.CompanionDrawer:GetRightWingGeom()
    local width = (geom and safeNum(geom.width)) or math.floor(clamp((rect and rect.width or 350) * 1.08, 350, 430))
    local botOffset = charShown and 0 or ((geom and safeNum(geom.botOffset)) or 0)
    local height = (not charShown and geom and safeNum(geom.height)) or (rect and rect.height) or 420
    if charShown then
        height = math.max(240, height)
    else
        height = math.max(280, height)
    end
    local wingGapUI = 0
    local skin = ns.DarkSkin
    if skin and skin.RimOuterPixels then
        local uiScale = getUIScale()
        local leftRef = (charShown and (State.leftShell or _G.CharacterFrame))
            or (skin and skin.chatPanel)
            or (ns.CompanionDrawer and ns.CompanionDrawer:GetFrame())
        local leftStyle = charShown and "dialog" or "compact"
        local wingRef = (ns.CompanionLootDrawer and ns.CompanionLootDrawer.GetFrame and ns.CompanionLootDrawer:GetFrame())
            or (ns.CompanionDrawer and ns.CompanionDrawer.GetOptionsFrame and ns.CompanionDrawer:GetOptionsFrame())
            or leftRef
        local lOut = leftRef and skin:RimOuterPixels(leftRef, leftStyle) or 0
        local wOut = wingRef and skin:RimOuterPixels(wingRef, "compact") or lOut
        local gapPx = (skin.material == "gear") and math.max(0, wOut - lOut) or (lOut + wOut)
        wingGapUI = (uiScale > 0) and (gapPx / uiScale) or 0
    elseif skin and skin.StackedGap then
        local g = skin:StackedGap(charShown and "dialog" or "compact", "compact")
        if g > 0 then
            local comp = ns.CompanionDrawer and ns.CompanionDrawer:GetFrame()
            local refScale = (comp and comp.GetEffectiveScale and safeNum(comp:GetEffectiveScale())) or getUIScale()
            local uiScale = getUIScale()
            wingGapUI = g * refScale / (uiScale > 0 and uiScale or 1)
        end
    end
    return {
        width = width,
        height = height,
        botOffset = botOffset,
        left = (rect and rect.right or 370) + wingGapUI,
        bottom = rect and rect.bottom or 220,
    }
end

-- ---------------------------------------------------------------------------
-- Map-Matched Character Height & PaperDoll Slot Distribution
-- ---------------------------------------------------------------------------

function Dock:IsSizingCharacter()
    return State.sizingChar == true
end

function Dock:ResolveMapOuterTopEff()
    local skin = ns.DarkSkin
    local function rimEff(frame, style)
        if skin and type(skin.RimOuterPixels) == "function" and frame then
            return safeNum(skin:RimOuterPixels(frame, style)) or 0
        end
        return 0
    end

    -- 1. Live docked windowed WorldMapFrame
    local map = _G.WorldMapFrame
    local mapOwned = map and ns.MapDrawer and type(ns.MapDrawer.Owns) == "function" and ns.MapDrawer:Owns(map)
    local mapMax = map and ((map.isMaximized == true) or (type(map.IsMaximized) == "function" and map:IsMaximized() == true))
    if map and mapOwned and isFrameShown(map) and not mapMax then
        local mapOwner = map.BorderFrame or map
        local top = mapOwner.GetTop and safeNum(mapOwner:GetTop())
        local eff = mapOwner.GetEffectiveScale and safeNum(mapOwner:GetEffectiveScale())
        if top and eff and eff > 0 then
            return top * eff + rimEff(mapOwner, "dialog")
        end
    end

    -- 2. Live docked CompanionReader (Knowledge window)
    local reader = _G.SquanchOnCompanionReader
    if isFrameShown(reader) and ns.CompanionReader and ns.CompanionReader._docked then
        local top = reader.GetTop and safeNum(reader:GetTop())
        local eff = reader.GetEffectiveScale and safeNum(reader:GetEffectiveScale())
        if top and eff and eff > 0 then
            return top * eff + rimEff(reader, "dialog")
        end
    end

    -- 3. Open QuestDrawer: predicted docked map outer top clamped by available horizontal room
    local qd = ns.QuestDrawer
    if qd and qd.ready and qd.frame and isFrameShown(qd.frame) then
        local drawer = qd.frame
        local qEff = drawer.GetEffectiveScale and safeNum(drawer:GetEffectiveScale())
        local qBot = drawer.GetBottom and safeNum(drawer:GetBottom())
        local qTop = drawer.GetTop and safeNum(drawer:GetTop())
        if qEff and qEff > 0 and qBot and qTop and qTop > qBot then
            local predHeightEff = (qTop - qBot) * qEff
            local uiScale = getUIScale()
            local ref = (ns.MinimapPanel and ns.MinimapPanel.frame) or drawer
            local rL = ref.GetLeft and safeNum(ref:GetLeft())
            local rR = ref.GetRight and safeNum(ref:GetRight())
            local rEff = (ref.GetEffectiveScale and safeNum(ref:GetEffectiveScale())) or uiScale
            local uiW = (_G.UIParent and _G.UIParent.GetWidth and safeNum(_G.UIParent:GetWidth())) or 1920
            if rL and rR and rEff > 0 and uiScale > 0 then
                local leftUI = rL * rEff / uiScale
                local rightUI = rR * rEff / uiScale
                local toLeft = (leftUI + rightUI) > uiW
                local room = toLeft and leftUI or (uiW - rightUI)
                if room > 12 then
                    local maxMapHEff = ((room - 12) * 535 / 702) * uiScale
                    if maxMapHEff < predHeightEff then
                        predHeightEff = maxMapHEff
                    end
                end
            end
            return qBot * qEff + predHeightEff + rimEff((skin and skin.questFrame) or drawer, "compact")
        end
    end

    return nil
end

function Dock:LayoutPaperDollSlots(cf)
    if inCombat() then
        State.combatPending = true
        return false
    end
    cf = cf or _G.CharacterFrame
    local leftHost = cf and cf.LeftPaneHost
    if not leftHost then return false end
    local lh = safeNum(leftHost.GetHeight and leftHost:GetHeight())
    if not (lh and lh > 200) then
        lh = safeNum(cf.GetHeight and cf:GetHeight())
    end
    if not (lh and lh > 200) then return false end

    local headSlot = _G.CharacterHeadSlot
    local slotH = (headSlot and headSlot.GetHeight and safeNum(headSlot:GetHeight())) or 37
    if slotH <= 1 then slotH = 37 end

    local TOP_BASE = 60
    local BOT_RESERVE = 76
    local MIN_GAP = 6
    local MAX_GAP = 22
    local availSpan = math.max(8 * slotH + 7 * MIN_GAP, lh - TOP_BASE - BOT_RESERVE)
    local gap = clamp((availSpan - 8 * slotH) / 7, MIN_GAP, MAX_GAP)
    local leftover = math.max(0, availSpan - (8 * slotH + 7 * gap))
    local topY = TOP_BASE + math.floor(leftover * 0.4 + 0.5)

    local function layoutColumn(names, topPoint, topX)
        local prev = nil
        for _, slotName in ipairs(names) do
            local slot = _G[slotName]
            if slot and slot.ClearAllPoints and slot.SetPoint then
                slot:ClearAllPoints()
                if not prev then
                    slot:SetPoint(topPoint, leftHost, topPoint, topX, -topY)
                else
                    slot:SetPoint("TOPLEFT", prev, "BOTTOMLEFT", 0, -gap)
                end
                prev = slot
            end
        end
    end

    layoutColumn(LEFT_EQUIP_SLOTS, "TOPLEFT", 24)
    layoutColumn(RIGHT_EQUIP_SLOTS, "TOPRIGHT", -20)
    return true
end

function Dock:SyncCharacterHeight(cf, chat, leftShell)
    cf = cf or _G.CharacterFrame
    if not (cf and cf.LeftPaneHost) then return false end
    if inCombat() then
        State.combatPending = true
        return false
    end
    if State.sizingChar then return false end

    if not cf._sqNativeHeight then
        local nh = safeNum(_G.CHARACTER_FRAME_HEIGHT)
        if not (nh and nh > 200) then
            nh = safeNum(cf.GetHeight and cf:GetHeight())
        end
        if nh and nh > 200 then
            cf._sqNativeHeight = nh
        end
    end
    local nativeH = cf._sqNativeHeight
    if not (nativeH and nativeH > 200) then return false end

    -- Respect explicit /sqedit manual placement (do not stretch a detached CharacterFrame).
    if ns.LayoutWindows and type(ns.LayoutWindows.DrawerChat) == "function" then
        local drawerChat = ns.LayoutWindows:DrawerChat("window_CharacterFrame", cf)
        if not drawerChat then return false end
        chat = chat or drawerChat
    end

    local skin = ns.DarkSkin
    leftShell = leftShell or self:GetLeftShell(cf)
    if skin and skin.MatchBorderScale and leftShell then
        skin:MatchBorderScale(leftShell, chat, "dialog")
    end

    local rimSelfEff = 0
    if skin and type(skin.RimOuterPixels) == "function" then
        rimSelfEff = safeNum(skin:RimOuterPixels(leftShell or cf, "dialog")) or 0
    end

    local cfEff = safeNum(cf.GetEffectiveScale and cf:GetEffectiveScale()) or 0
    local charBotEff = nil
    if chat and chat.GetTop and chat.GetEffectiveScale then
        local okT, cTop = pcall(chat.GetTop, chat)
        local okE, cEff = pcall(chat.GetEffectiveScale, chat)
        cTop = okT and safeNum(cTop) or nil
        cEff = okE and safeNum(cEff) or nil
        if cTop and cEff and cEff > 0 then
            local gapPx = 0
            if skin and type(skin.RimOuterPixels) == "function" then
                local rimChat = safeNum(skin:RimOuterPixels(chat, "compact")) or 0
                if skin.material == "gear" then
                    gapPx = math.max(0, rimSelfEff - rimChat)
                else
                    gapPx = rimChat + rimSelfEff
                end
            end
            charBotEff = cTop * cEff + gapPx
        end
    end
    if not charBotEff and cfEff > 0 then
        local cfBot = safeNum(cf.GetBottom and cf:GetBottom())
        if cfBot then
            charBotEff = cfBot * cfEff
        end
    end

    local targetLocalH = nativeH
    local mapOuterTopEff = self:ResolveMapOuterTopEff()
    if mapOuterTopEff and charBotEff and cfEff > 0 then
        local uiScale = getUIScale()
        local uiH = (_G.UIParent and _G.UIParent.GetHeight and safeNum(_G.UIParent:GetHeight())) or 720
        local screenTopEff = uiH * uiScale
        local clampedOuterTopEff = math.min(mapOuterTopEff, screenTopEff - 20 * uiScale)
        local desiredLocalH = ((clampedOuterTopEff - rimSelfEff) - charBotEff) / cfEff
        if safeNum(desiredLocalH) then
            targetLocalH = math.max(targetLocalH, desiredLocalH)
        end
    end

    if math.abs((safeNum(cf:GetHeight()) or targetLocalH) - targetLocalH) > 0.5 then
        State.sizingChar = true
        local ok, err = pcall(cf.SetHeight, cf, targetLocalH)
        State.sizingChar = false
        if not ok and _G.geterrorhandler then
            _G.geterrorhandler()(err)
        end
    end

    self:LayoutSplitShells(cf)
    self:LayoutPaperDollSlots(cf)
    return true
end

function Dock:QueueCharacterHeightSync()
    if State.charHeightQueued then return end
    if inCombat() then
        if isCharacterShown() then State.combatPending = true end
        return
    end
    if not isCharacterShown() then return end
    State.charHeightQueued = true
    local function run()
        State.charHeightQueued = false
        if inCombat() then
            if isCharacterShown() then State.combatPending = true end
            return
        end
        if not isCharacterShown() then return end
        local cf = _G.CharacterFrame
        if ns.LayoutWindows and type(ns.LayoutWindows.Apply) == "function" then
            ns.LayoutWindows:Apply("window_CharacterFrame", cf)
        else
            self:SyncCharacterHeight(cf, ns.DarkSkin and ns.DarkSkin.chatPanel, State.leftShell)
        end
        self:Sync(false)
        if isCompanionShown() and ns.CompanionDrawer and type(ns.CompanionDrawer.SyncLayout) == "function" then
            ns.CompanionDrawer:SyncLayout()
        end
    end
    if _G.C_Timer and _G.C_Timer.After then
        _G.C_Timer.After(0, run)
    else
        run()
    end
end

-- ---------------------------------------------------------------------------
-- Native Protruding Tab / Portrait Suppression (CharacterFrame & ProfessionsFrame)
-- ---------------------------------------------------------------------------

local function trimStr(s)
    if type(s) ~= "string" then return "" end
    return (s:gsub("^%s+", ""):gsub("%s+$", ""))
end

local function extractProfessionLabel(tab)
    if not tab then return "" end
    if type(tab.tooltipText) == "string" and trimStr(tab.tooltipText) ~= "" then
        return trimStr(tab.tooltipText)
    end
    if type(tab.tooltip) == "string" and trimStr(tab.tooltip) ~= "" then
        return trimStr(tab.tooltip)
    end
    if type(tab.name) == "string" and trimStr(tab.name) ~= "" then
        return trimStr(tab.name)
    end
    if type(tab.label) == "string" and trimStr(tab.label) ~= "" then
        return trimStr(tab.label)
    end
    if type(tab.GetText) == "function" then
        local ok, txt = pcall(tab.GetText, tab)
        if ok and type(txt) == "string" and trimStr(txt) ~= "" then
            return trimStr(txt)
        end
    end
    if type(tab.professionInfo) == "table" then
        local nm = tab.professionInfo.professionName or tab.professionInfo.parentProfessionName
        if type(nm) == "string" and trimStr(nm) ~= "" then
            return trimStr(nm)
        end
    end
    if (tab.spellOffsetIndex ~= nil or tab.skillLine ~= nil)
        and type(_G.GetProfessions) == "function"
        and type(_G.GetProfessionInfo) == "function" then
        local okP, p1, p2, p3, p4, p5, p6 = pcall(_G.GetProfessions)
        if okP then
            local profSlots = { p1, p2, p3, p4, p5, p6 }
            for i = 1, 6 do
                local pIdx = profSlots[i]
                if pIdx then
                    local okI, pName, _, _, _, _, spellOffset, skillLine = pcall(_G.GetProfessionInfo, pIdx)
                    if okI and type(pName) == "string" and trimStr(pName) ~= "" then
                        if (tab.spellOffsetIndex ~= nil and spellOffset == tab.spellOffsetIndex)
                            or (tab.skillLine ~= nil and skillLine == tab.skillLine) then
                            return trimStr(pName)
                        end
                    end
                end
            end
        end
    end
    if tab.skillLine ~= nil and _G.C_TradeSkillUI and type(_G.C_TradeSkillUI.GetTradeSkillDisplayName) == "function" then
        local okN, nm = pcall(_G.C_TradeSkillUI.GetTradeSkillDisplayName, tab.skillLine)
        if okN and type(nm) == "string" and trimStr(nm) ~= "" then
            return trimStr(nm)
        end
    end
    return ""
end

local function shortenProfessionLabel(raw)
    local s = trimStr(raw)
    if s == "" then return "" end
    local low = string.lower(s)
    if low == "overview" or low == "professions" or low == "professions overview" or low == "professions book" then
        return "Book"
    elseif low == "mining" then
        return "Mine"
    elseif low == "engineering" then
        return "Eng"
    elseif low == "first aid" then
        return "Aid"
    elseif low == "cooking" then
        return "Cook"
    elseif low == "fishing" then
        return "Fish"
    elseif low == "alchemy" then
        return "Alch"
    elseif low == "tailoring" then
        return "Tailor"
    elseif low == "skinning" then
        return "Skin"
    elseif low == "blacksmithing" then
        return "BS"
    elseif low == "leatherworking" then
        return "LW"
    elseif low == "enchanting" then
        return "Ench"
    elseif low == "jewelcrafting" then
        return "JC"
    elseif low == "inscription" then
        return "Inscr"
    elseif low == "herbalism" then
        return "Herb"
    elseif low == "archaeology" then
        return "Arch"
    elseif #s > 8 then
        return string.sub(s, 1, 6) .. ".."
    end
    return s
end

local function suppressSideElement(elem, recordWanted, onStateChange)
    if not elem then return end
    if recordWanted and State.wantedShown[elem] == nil and type(elem.IsShown) == "function" then
        State.wantedShown[elem] = (elem:IsShown() == true)
    end
    State.suppressedSideItems[elem] = true
    if elem.SetAlpha then pcall(elem.SetAlpha, elem, 0) end
    if elem.EnableMouse then pcall(elem.EnableMouse, elem, false) end
    if not inCombat() and elem.Hide then
        State.hidingInternal = true
        pcall(elem.Hide, elem)
        State.hidingInternal = false
    end
    if not State.hookedSideItems[elem] and elem.HookScript then
        State.hookedSideItems[elem] = true
        elem:HookScript("OnShow", function(self)
            if recordWanted then State.wantedShown[self] = true end
            if self.SetAlpha then pcall(self.SetAlpha, self, 0) end
            if self.EnableMouse then pcall(self.EnableMouse, self, false) end
            if not inCombat() and self.Hide then
                State.hidingInternal = true
                pcall(self.Hide, self)
                State.hidingInternal = false
            end
            if type(onStateChange) == "function" then onStateChange() end
        end)
        if recordWanted then
            elem:HookScript("OnHide", function(self)
                if not State.hidingInternal then
                    State.wantedShown[self] = false
                    if type(onStateChange) == "function" then onStateChange() end
                end
            end)
        end
    end
end

local function collectProfessionTabs(pf)
    local list = {}
    local seen = {}
    local function add(t)
        if t and not seen[t] then
            seen[t] = true
            list[#list + 1] = t
        end
    end
    if pf.ProfessionsOverviewTab then add(pf.ProfessionsOverviewTab) end
    if type(pf.rightProfessionTabs) == "table" then
        for i = 1, #pf.rightProfessionTabs do
            add(pf.rightProfessionTabs[i])
        end
    end
    for i = 1, 7 do
        add(pf["Professions" .. i .. "Tab"] or _G["Professions" .. i .. "Tab"])
    end
    return list
end

local function suppressDockedPortraitChrome(frame)
    if not frame then return end
    if frame.PortraitContainer then
        suppressSideElement(frame.PortraitContainer, false)
    end
    local slice = frame.NineSlice
    if slice then
        local skin = ns.DarkSkin
        for _, key in ipairs(NINE_SLICE_EDGES) do
            local tex = slice[key]
            if tex then
                if tex.SetAlpha then pcall(tex.SetAlpha, tex, 0) end
                if skin and type(skin.HoldInvisible) == "function" then
                    pcall(skin.HoldInvisible, skin, tex)
                elseif tex.Hide then
                    pcall(tex.Hide, tex)
                end
            end
        end
    end
end

local function suppressCharacterChrome(cf)
    cf = cf or _G.CharacterFrame
    if not cf then return end
    local mt = cf.ModeTabs or _G.CharacterFrameModeTabs
    if mt then
        suppressSideElement(mt, false)
        local seen = {}
        if type(mt.Tabs) == "table" then
            for _, tab in ipairs(mt.Tabs) do
                if tab and not seen[tab] then
                    seen[tab] = true
                    suppressSideElement(tab, true)
                end
            end
        end
        for i = 1, MAX_CHAR_SUBTABS do
            local tab = _G["CharacterFrameModeTab" .. i]
            if tab and not seen[tab] then
                seen[tab] = true
                suppressSideElement(tab, true)
            end
        end
    end
    local rpt = cf.RightPaneToggleButton or _G.CharacterFrameRightPaneToggleButton
    if rpt then
        suppressSideElement(rpt, false)
    end
    suppressDockedPortraitChrome(cf)
    if not State.hookedCharMethods[cf] and type(_G.hooksecurefunc) == "function" then
        State.hookedCharMethods[cf] = true
        local function onCharChromeUpdate()
            suppressCharacterChrome(cf)
            State.activeCharSubTab = Dock:GetActiveCharacterSubTab()
            Dock:SyncRightBar()
        end
        for _, method in ipairs({ "SetupModeTabs", "UpdateTabLayout", "RefreshDisplay", "UpdateRightPaneToggleButton" }) do
            if type(cf[method]) == "function" then
                _G.hooksecurefunc(cf, method, onCharChromeUpdate)
            end
        end
        if type(cf.SetSelectedModeTabByFrame) == "function" then
            _G.hooksecurefunc(cf, "SetSelectedModeTabByFrame", function()
                State.activeCharSubTab = Dock:GetActiveCharacterSubTab()
                Dock:SyncRightBar()
            end)
        end
        if type(cf.SetRightPaneCollapsed) == "function" then
            _G.hooksecurefunc(cf, "SetRightPaneCollapsed", function()
                setCharacterNativeCloseSuppressed(cf, true)
                if not inCombat() then Dock:LayoutSplitShells(cf) end
                Dock:SyncRightBar()
                Dock:QueueFit()
            end)
        end
        if type(cf.UpdateSize) == "function" then
            _G.hooksecurefunc(cf, "UpdateSize", function()
                if not State.sizingChar and not inCombat() and isCharacterShown() then
                    Dock:SyncCharacterHeight(cf, ns.DarkSkin and ns.DarkSkin.chatPanel, State.leftShell)
                    Dock:SyncRightBar()
                    Dock:PositionBar()
                end
            end)
        end
    end
end

local function suppressProfessionsChrome(pf)
    pf = pf or getActiveProfessionsFrame() or _G.ProfessionsFrame
    if not pf then return end
    if not inCombat() and type(pf.SetPortraitShown) == "function" then
        pcall(pf.SetPortraitShown, pf, false)
    end
    suppressDockedPortraitChrome(pf)
    local tabs = collectProfessionTabs(pf)
    for _, tab in ipairs(tabs) do
        local isOv = (tab == pf.ProfessionsOverviewTab)
        local hasMeta = isOv or (tab.spellOffsetIndex ~= nil) or (tab.skillLine ~= nil)
            or (tab.professionInfo ~= nil) or (extractProfessionLabel(tab) ~= "")
        if hasMeta then
            State.wantedShown[tab] = true
        end
        suppressSideElement(tab, true, function()
            if isProfessionsShown() then Dock:QueueFit() end
        end)
    end
    if not State.hookedProfMethods[pf] and type(_G.hooksecurefunc) == "function" then
        State.hookedProfMethods[pf] = true
        local function onProfTabsRefresh()
            local list = collectProfessionTabs(pf)
            for _, t in ipairs(list) do
                local isOv = (t == pf.ProfessionsOverviewTab)
                local want = (type(t.IsShown) == "function" and t:IsShown() == true)
                    or isOv or (t.spellOffsetIndex ~= nil) or (t.skillLine ~= nil)
                    or (t.professionInfo ~= nil) or (extractProfessionLabel(t) ~= "")
                State.wantedShown[t] = want
            end
            suppressProfessionsChrome(pf)
            if isProfessionsShown() then Dock:QueueFit() end
        end
        for _, method in ipairs({ "RefreshRightTabs", "UpdateTabs", "SetTabsShown" }) do
            if type(pf[method]) == "function" then
                _G.hooksecurefunc(pf, method, onProfTabsRefresh)
            end
        end
        if type(pf.RightTabSelected) == "function" then
            _G.hooksecurefunc(pf, "RightTabSelected", function(_, tab)
                if tab then State.activeProfTab = tab end
                suppressProfessionsChrome(pf)
                if isProfessionsShown() then Dock:Sync(false) end
            end)
        end
        for _, method in ipairs({ "SetPortraitShown", "UpdatePortrait" }) do
            if type(pf[method]) == "function" then
                _G.hooksecurefunc(pf, method, function()
                    suppressDockedPortraitChrome(pf)
                end)
            end
        end
    end
end

local function suppressSpellsChrome(spf)
    spf = spf or getSpellsFrame()
    if not spf then return end
    suppressDockedPortraitChrome(spf)
    if not State.hookedSpellsMethods[spf] and type(_G.hooksecurefunc) == "function" then
        State.hookedSpellsMethods[spf] = true
        for _, method in ipairs({ "SetPortraitShown", "UpdatePortrait", "UpdateFrameHeader" }) do
            if type(spf[method]) == "function" then
                _G.hooksecurefunc(spf, method, function()
                    suppressDockedPortraitChrome(spf)
                end)
            end
        end
    end
end

-- ---------------------------------------------------------------------------
-- Character & Professions sub-tabs bridge
-- ---------------------------------------------------------------------------

function Dock:GetActiveCharacterSubTab()
    local cf = _G.CharacterFrame
    if not cf then return State.activeCharSubTab or 1 end

    local activeSub = cf.activeSubframe
    if type(activeSub) == "string" and activeSub ~= "" then
        local modeTabs = cf.ModeTabs and cf.ModeTabs.Tabs
        for i = 1, MAX_CHAR_SUBTABS do
            local nt = (type(modeTabs) == "table" and modeTabs[i]) or _G["CharacterFrameModeTab" .. i]
            if (nt and nt.frameName == activeSub) or CHAR_SUBFRAME_NAMES[i] == activeSub then
                return i
            end
        end
    elseif type(activeSub) == "table" then
        local subName = type(activeSub.GetName) == "function" and activeSub:GetName() or nil
        for i = 1, MAX_CHAR_SUBTABS do
            if activeSub == _G[CHAR_SUBFRAME_NAMES[i]] or (subName and subName == CHAR_SUBFRAME_NAMES[i]) then
                return i
            end
        end
    end

    local sel = tonumber(cf.selectedTab)
    if sel and sel >= 1 and sel <= MAX_CHAR_SUBTABS then
        return sel
    end

    local mtSel = cf.ModeTabs and cf.ModeTabs.selectedTab
    if type(mtSel) == "number" and mtSel >= 1 and mtSel <= MAX_CHAR_SUBTABS then
        return mtSel
    elseif type(mtSel) == "table" then
        local modeTabs = cf.ModeTabs and cf.ModeTabs.Tabs
        for i = 1, MAX_CHAR_SUBTABS do
            if (type(modeTabs) == "table" and modeTabs[i] == mtSel) or _G["CharacterFrameModeTab" .. i] == mtSel then
                return i
            end
        end
    end

    for i = 2, MAX_CHAR_SUBTABS do
        if isFrameShown(_G[CHAR_SUBFRAME_NAMES[i]]) then
            return i
        end
    end
    if isFrameShown(_G[CHAR_SUBFRAME_NAMES[1]]) then
        return 1
    end
    return State.activeCharSubTab or 1
end

function Dock:GetCharacterSubTabs()
    local cf = _G.CharacterFrame
    if not cf then return {} end
    local out = {}
    local modeTabs = cf.ModeTabs and cf.ModeTabs.Tabs
    local hasModeTabs = type(modeTabs) == "table" and #modeTabs > 0

    for i = 1, MAX_CHAR_SUBTABS do
        local nativeTab = (hasModeTabs and modeTabs[i]) or _G["CharacterFrameModeTab" .. i]
        if not nativeTab and not hasModeTabs then
            nativeTab = _G["CharacterFrameTab" .. i]
        end
        if nativeTab then
            local available
            if State.suppressedSideItems[nativeTab] then
                available = (State.wantedShown[nativeTab] ~= false)
            else
                available = (type(nativeTab.IsShown) ~= "function") or (nativeTab:IsShown() == true)
            end
            local enabled = ((type(nativeTab.IsEnabled) ~= "function") or (nativeTab:IsEnabled() ~= false))
                and (nativeTab.disabled ~= true)
            if available and enabled then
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

function Dock:GetProfessionsSubTabs()
    local pf = getActiveProfessionsFrame() or _G.ProfessionsFrame
    if not pf then return {} end
    local out = {}
    local seen = {}

    local ovShown = pf.OverviewContainer and isFrameShown(pf.OverviewContainer)
    local function isTabActive(tab, isOv)
        if ovShown then
            return isOv == true
        end
        if State.activeProfTab ~= nil then
            return State.activeProfTab == tab
        end
        if tab.isSelected == true or tab.selected == true then return true end
        if pf.selectedRightTab == tab or pf.activeRightTab == tab then return true end
        if tab.SelectedTexture and type(tab.SelectedTexture.IsShown) == "function" and tab.SelectedTexture:IsShown() then
            return true
        end
        if not isOv and type(pf.professionInfo) == "table" then
            local activeId = pf.professionInfo.professionID or pf.professionInfo.parentProfessionID
            if type(tab.professionInfo) == "table" and activeId
                and (activeId == tab.professionInfo.professionID or activeId == tab.professionInfo.parentProfessionID) then
                return true
            end
            if tab.skillLine ~= nil and activeId and activeId == tab.skillLine then
                return true
            end
        end
        return false
    end

    local ov = pf.ProfessionsOverviewTab
    if ov then
        seen[ov] = true
        local raw = extractProfessionLabel(ov)
        out[#out + 1] = {
            tab = ov,
            label = "Book",
            title = raw ~= "" and raw or "Professions Book",
            isOverview = true,
            active = isTabActive(ov, true),
        }
    end

    local hasRightList = type(pf.rightProfessionTabs) == "table"
    local candidates = {}
    if hasRightList then
        for i = 1, #pf.rightProfessionTabs do
            candidates[#candidates + 1] = pf.rightProfessionTabs[i]
        end
    else
        for i = 1, 7 do
            local t = pf["Professions" .. i .. "Tab"] or _G["Professions" .. i .. "Tab"]
            if t then candidates[#candidates + 1] = t end
        end
    end

    for _, t in ipairs(candidates) do
        if t and not seen[t] and #out < MAX_PROF_SUBTABS then
            local hasSlot = (t.spellOffsetIndex ~= nil) or (t.skillLine ~= nil) or (t.professionInfo ~= nil)
            local raw = extractProfessionLabel(t)
            local allowed
            if hasRightList then
                allowed = hasSlot
            elseif State.suppressedSideItems[t] then
                allowed = hasSlot or ((raw ~= "") and (State.wantedShown[t] ~= false))
            else
                allowed = hasSlot or ((raw ~= "") and ((type(t.IsShown) ~= "function") or (t:IsShown() == true)))
            end
            if allowed then
                seen[t] = true
                out[#out + 1] = {
                    tab = t,
                    label = shortenProfessionLabel(raw ~= "" and raw or "Prof"),
                    title = raw ~= "" and raw or "Profession",
                    isOverview = false,
                    active = isTabActive(t, false),
                }
            end
        end
    end

    local anyActive = false
    for _, entry in ipairs(out) do
        if entry.active then anyActive = true; break end
    end
    if not anyActive and #out > 0 then
        out[1].active = true
    end
    return out
end

function Dock:SelectProfessionSubTab(nativeTab)
    local pf = getActiveProfessionsFrame() or _G.ProfessionsFrame
    if not (pf and nativeTab) or inCombat() then return false end
    local ok = false
    -- Camelot's ProfessionsOverviewTab and rightProfessionTabs[1..N] are Frames
    -- whose Lua mixin method `tab:OnClick(button, upInside)` performs the actual
    -- page/tradeskill switch (`RightTabSelected` only updates tab highlight).
    if type(nativeTab.OnClick) == "function" then
        ok = pcall(nativeTab.OnClick, nativeTab, "LeftButton", true)
    end
    if not ok and type(nativeTab.GetScript) == "function" then
        local fn = nativeTab:GetScript("OnClick") or nativeTab:GetScript("OnMouseUp")
        if type(fn) == "function" then
            ok = pcall(fn, nativeTab, "LeftButton", true)
        end
    end
    if not ok and type(pf.RightTabSelected) == "function" then
        ok = pcall(pf.RightTabSelected, pf, nativeTab)
    end
    if not ok and type(pf.SetTab) == "function" and (nativeTab.tabID or pf.overviewTabID) then
        ok = pcall(pf.SetTab, pf, nativeTab.tabID or pf.overviewTabID)
    end
    if not ok and type(nativeTab.Click) == "function" then
        ok = pcall(nativeTab.Click, nativeTab)
    end
    State.activeProfTab = nativeTab
    suppressProfessionsChrome(pf)
    self:Sync(false)
    self:QueueFit()
    return ok
end

local function expandCharacterRightPane(cf)
    if not cf then return end
    setCharacterNativeCloseSuppressed(cf, false)
    if type(cf.SetRightPaneCollapsed) == "function" then
        local collapsed = type(cf.IsRightPaneCollapsed) == "function" and cf:IsRightPaneCollapsed() == true
        local rightHidden = cf.RightPaneHost and cf.RightPaneHost.IsShown and not cf.RightPaneHost:IsShown()
        if collapsed or rightHidden then
            pcall(cf.SetRightPaneCollapsed, cf, false)
        end
        return
    end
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

function Dock:SyncCharacterRightPaneCollapse()
    local cf = _G.CharacterFrame
    if not isFrameShown(cf) then
        setCharacterNativeCloseSuppressed(cf, false)
        return
    end
    local wingOpen = isRightWingShown()
    -- Character drawer has its own combat-safe close button on SquancherCharacterDockBar;
    -- keep native CharacterFrame.CloseButton visually suppressed (still shown for secure click).
    setCharacterNativeCloseSuppressed(cf, true)
    if type(cf.SetRightPaneCollapsed) ~= "function" then return end
    if inCombat() then
        State.combatPending = true
        return
    end
    local isCollapsed = type(cf.IsRightPaneCollapsed) == "function" and cf:IsRightPaneCollapsed() == true
    if wingOpen then
        if State.rightShell and ns.DrawerMotion and ns.DrawerMotion.CancelClose then
            ns.DrawerMotion:CancelClose(State.rightShell)
        end
        State.statsClosing = false
        if State.rightShell then State.rightShell:Hide() end
        if not isCollapsed then
            State.collapsedRightForWing = true
            pcall(cf.SetRightPaneCollapsed, cf, true)
        end
    elseif State.collapsedRightForWing then
        State.collapsedRightForWing = false
        if isCollapsed then
            pcall(cf.SetRightPaneCollapsed, cf, false)
        end
        self:LayoutSplitShells(cf)
        self:SyncRightBar()
        self:PlayStatsDrawerOpen(0.02)
    end
    self:LayoutSplitShells(cf)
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

    local wasCollapsed = not isCharacterRightExpanded(cf)
    State.collapsedRightForWing = false
    expandCharacterRightPane(cf)

    local modeTabs = cf.ModeTabs and cf.ModeTabs.Tabs
    local nativeTab = (type(modeTabs) == "table" and modeTabs[index]) or _G["CharacterFrameModeTab" .. index] or _G["CharacterFrameTab" .. index]
    local frameName = (nativeTab and nativeTab.frameName) or CHAR_SUBFRAME_NAMES[index]
    local switched = false

    if nativeTab and type(cf.OnModeTabClicked) == "function" then
        switched = pcall(cf.OnModeTabClicked, cf, nativeTab)
    end
    if not switched and frameName and type(_G.ToggleCharacter) == "function" then
        switched = pcall(_G.ToggleCharacter, frameName, true)
    end
    if not switched and nativeTab then
        if type(nativeTab.Click) == "function" then
            switched = pcall(nativeTab.Click, nativeTab)
        elseif type(nativeTab.GetScript) == "function" then
            local onClick = nativeTab:GetScript("OnClick")
            if type(onClick) == "function" then
                switched = pcall(onClick, nativeTab, "LeftButton", false)
            end
        end
    end
    if not switched and cf.ModeTabs and type(cf.ModeTabs.SelectTab) == "function" then
        switched = pcall(cf.ModeTabs.SelectTab, cf.ModeTabs, index)
    end
    if not switched and frameName and type(_G.CharacterFrame_ShowSubFrame) == "function" then
        pcall(_G.CharacterFrame_ShowSubFrame, frameName)
    end

    if type(cf.IsRightPaneCollapsed) == "function" and cf:IsRightPaneCollapsed() == true then
        pcall(cf.SetRightPaneCollapsed, cf, false)
    elseif index == 1 then
        expandCharacterRightPane(cf)
    end

    State.activeCharSubTab = index
    suppressCharacterChrome(cf)

    if not isCompanionShown() then
        State.activeLeft = "character"
    end
    self:LayoutSplitShells(cf)
    self:Sync()
    if wasCollapsed then
        self:PlayStatsDrawerOpen(0.02)
    end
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
    if isSecure then
        btn:RegisterForClicks("AnyUp")
        btn:SetAttribute("useOnKeyDown", false)
    else
        btn:RegisterForClicks("LeftButtonUp")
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
        local isChar = ns.DarkSkin and ns.DarkSkin.material == "charcoal"
        local warm = ns.DarkSkin and (ns.DarkSkin.material == "espresso" or ns.DarkSkin.panelGrain == true)
        if self.isActive then
            if isChar then
                if subtle then self.bg:SetColorTexture(0.105, 0.090, 0.062, 0.96)
                else self.bg:SetColorTexture(0.145, 0.116, 0.070, 0.98) end
            elseif warm then
                if subtle then self.bg:SetColorTexture(0.115, 0.086, 0.048, 0.96)
                else self.bg:SetColorTexture(0.155, 0.112, 0.058, 0.98) end
            elseif subtle then
                self.bg:SetColorTexture(0.14, 0.115, 0.070, 0.96)
            else
                self.bg:SetColorTexture(0.17, 0.135, 0.075, 0.98)
            end
            self.text:SetTextColor(1.0, 0.92, 0.72, 1)
            self.accent:SetColorTexture(r, g, b, 0.98)
            self.accent:Show()
        else
            if isChar then
                self.bg:SetColorTexture(0.048, 0.050, 0.056, 0.94)
            elseif warm then
                self.bg:SetColorTexture(0.052, 0.042, 0.034, 0.94)
            else
                self.bg:SetColorTexture(0.068, 0.072, 0.088, 0.92)
            end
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
    local tight = bar.isTight == true
    if active then
        if btn and btn.text then
            btn.text:ClearAllPoints()
            btn.text:SetPoint("LEFT", btn, "LEFT", tight and 10 or 11, 0)
            btn.text:SetPoint("RIGHT", btn, "RIGHT", tight and -1 or -2, 0)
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
            btn.text:SetPoint("LEFT", btn, "LEFT", tight and 1 or 3, 0)
            btn.text:SetPoint("RIGHT", btn, "RIGHT", tight and -1 or -3, 0)
        end
    end
end

local function collectBarButtons(bar)
    local out = {}
    if not bar then return out end
    if bar.tabs then
        for _, key in ipairs(TAB_ORDER) do
            if bar.tabs[key] then out[#out + 1] = bar.tabs[key] end
        end
    end
    if bar.profSubTabs then
        for i = 1, MAX_PROF_SUBTABS do
            if bar.profSubTabs[i] then out[#out + 1] = bar.profSubTabs[i] end
        end
    end
    if bar.closeBtn then out[#out + 1] = bar.closeBtn end
    return out
end

local function layoutTabs(barW, leftSegW, showClose, profSubTabs)
    local bar = State.bar
    if not bar or inCombat() then return end
    local segW = math.min(barW, math.max(180, leftSegW or barW))
    bar.leftSegW = segW
    local compact = segW < 306
    local tight = segW < 270
    bar.isTight = tight
    local padX = tight and 2 or 3
    local gap = tight and 1 or 2
    local closeW = showClose and 16 or 0
    local btnH = math.max(14, Dock.BAR_HEIGHT - 4)

    if showClose then
        bar.closeBtn:SetSize(closeW, btnH)
        bar.closeBtn:ClearAllPoints()
        bar.closeBtn:SetPoint("RIGHT", bar, "RIGHT", -padX, 0)
        bar.closeBtn:Show()
    else
        bar.closeBtn:Hide()
    end

    local closeInMainSeg = showClose and (segW >= barW - 1)
    local mainRightEdge = segW - padX - (closeInMainSeg and (closeW + gap) or 0)
    local availW = math.max(140, mainRightEdge - padX - (gap * (#TAB_ORDER - 1)))
    local count = getLootItemCount()
    local fontPath = bodyFontPath()
    local mainFontSz = tight and 7.6 or 8.3
    local mainTextPad = tight and 1 or 3

    local mainLabels = {}
    local mainNatW = {}
    local mainNatSum = 0
    local function measureMainTabs(sz)
        mainNatSum = 0
        for i, key in ipairs(TAB_ORDER) do
            local btn = bar.tabs[key]
            local spec = TAB_SPECS[key]
            local label = compact and spec.shortLabel or spec.label
            if key == "loot" and count > 0 then
                label = string.format("Loot (%d)", count)
            end
            mainLabels[i] = label
            if btn.text then
                btn.text:SetFont(fontPath, sz, "")
                btn.text:ClearAllPoints()
                btn.text:SetPoint("LEFT", btn, "LEFT", mainTextPad, 0)
                btn.text:SetPoint("RIGHT", btn, "RIGHT", -mainTextPad, 0)
            end
            btn:SetLabel(label)
            local sw = (btn.text and btn.text.GetStringWidth and safeNum(btn.text:GetStringWidth())) or (#label * 5.5)
            local extra = (key == "squancher") and (tight and 8 or 12) or (tight and 6 or 10)
            local nw = math.max(tight and 22 or 30, math.ceil(sw + extra))
            mainNatW[i] = nw
            mainNatSum = mainNatSum + nw
        end
    end
    measureMainTabs(mainFontSz)
    if mainNatSum > availW and mainFontSz > 7.2 then
        mainFontSz = 7.2
        measureMainTabs(mainFontSz)
    end
    if mainNatSum <= 0 then mainNatSum = 1 end

    local x = padX
    for i, key in ipairs(TAB_ORDER) do
        local btn = bar.tabs[key]
        local w
        if i == #TAB_ORDER then
            w = math.max(22, math.floor(mainRightEdge - x))
        else
            w = math.max(22, math.floor(availW * (mainNatW[i] / mainNatSum) + 0.5))
        end

        btn:SetLabel(mainLabels[i])
        btn:SetSize(w, btnH)
        btn:ClearAllPoints()
        btn:SetPoint("LEFT", bar, "LEFT", x, 0)
        x = x + w + gap
    end

    local hasProfTabs = type(profSubTabs) == "table" and #profSubTabs > 0 and (barW - segW) >= 72
    if hasProfTabs then
        local divX = segW + 2
        if bar.profDivider then
            bar.profDivider:ClearAllPoints()
            bar.profDivider:SetPoint("TOPLEFT", bar, "TOPLEFT", divX, -2)
            bar.profDivider:SetPoint("BOTTOMLEFT", bar, "BOTTOMLEFT", divX, 2)
            bar.profDivider:Show()
        end

        local subStartX = divX + 5
        local subRightEdge = barW - padX - (showClose and (closeW + gap) or 0)
        local n = math.min(MAX_PROF_SUBTABS, #profSubTabs)
        local subGap = (n >= 5) and 1 or 2
        local subAvailW = math.max(60, subRightEdge - subStartX - (subGap * math.max(0, n - 1)))

        local natW = {}
        local natSum = 0
        local function measureProfTabs(sz, tPad, padW)
            natSum = 0
            for i = 1, n do
                local st = profSubTabs[i]
                local btn = bar.profSubTabs[i]
                if btn.text then
                    btn.text:SetFont(fontPath, sz, "")
                    btn.text:ClearAllPoints()
                    btn.text:SetPoint("LEFT", btn, "LEFT", tPad, 0)
                    btn.text:SetPoint("RIGHT", btn, "RIGHT", -tPad, 0)
                end
                btn:SetLabel(st.label)
                local sw = (btn.text and btn.text.GetStringWidth and safeNum(btn.text:GetStringWidth())) or (#st.label * 5.5)
                local nw = math.max(20, math.ceil(sw + padW))
                natW[i] = nw
                natSum = natSum + nw
            end
        end

        measureProfTabs(8.0, 2, 8)
        if natSum > subAvailW then
            measureProfTabs(7.6, 1, 6)
        end
        if natSum > subAvailW then
            measureProfTabs(7.2, 1, 5)
        end
        if natSum <= 0 then natSum = 1 end

        local sx = subStartX
        for i = 1, MAX_PROF_SUBTABS do
            local btn = bar.profSubTabs[i]
            local st = profSubTabs[i]
            if st and i <= n then
                btn.nativeTab = st.tab
                btn.tooltipTitle = st.title or st.label
                btn.tooltipBody = nil
                btn:SetLabel(st.label)
                local bw
                if natSum <= subAvailW then
                    bw = natW[i]
                elseif i == n then
                    bw = math.max(20, math.floor(subRightEdge - sx))
                else
                    bw = math.max(20, math.floor(subAvailW * (natW[i] / natSum) + 0.5))
                end
                btn:SetSize(bw, btnH)
                btn:ClearAllPoints()
                btn:SetPoint("LEFT", bar, "LEFT", sx, 0)
                btn:SetActive(st.active == true)
                btn:Show()
                sx = sx + bw + subGap
            else
                btn.nativeTab = nil
                btn:Hide()
            end
        end
    else
        if bar.profDivider then bar.profDivider:Hide() end
        if bar.profSubTabs then
            for i = 1, MAX_PROF_SUBTABS do
                bar.profSubTabs[i].nativeTab = nil
                bar.profSubTabs[i]:Hide()
            end
        end
    end
end

local function fitDockTitlePlate(bar, centerOffsetX)
    if not (bar and bar.titlePlate) then return end
    local plate = bar.titlePlate
    local skin = ns.DarkSkin
    local label = plate.label
    local text = DOCK_BADGE_LABELS[State.activeLeft] or "Character"
    if label then
        if skin and type(skin.HeadingFont) == "function" then
            label:SetFont(skin:HeadingFont(8))
        end
        local c = (skin and skin.headerTextColor) or { 0.90, 0.72, 0.42, 1 }
        label:SetTextColor(c[1], c[2], c[3], c[4] or 1)
        label:SetText(text)
    end
    if centerOffsetX ~= nil then
        bar.badgeCenterOffsetX = centerOffsetX
    end
    if inCombat() then return end
    local isStudio = skin and skin.isStudio == true
    local s = (isStudio and skin and skin.StandardBorderScale and skin:StandardBorderScale()) or 1
    if not (s > 0) then s = 1 end
    plate:SetScale(s)
    local tw = (label and label.GetUnboundedStringWidth and safeNum(label:GetUnboundedStringWidth())) or (#text * 6)
    local minW = isStudio and 84 or 76
    plate:SetSize(math.max(minW, math.ceil(tw) + 24), 18)
    local cx = bar.badgeCenterOffsetX or ((safeNum(bar:GetWidth()) or 300) * 0.5)
    plate:ClearAllPoints()
    local topDelta = math.max(0, (Dock.BAR_TOP_INSET or 6) - 2)
    plate:SetPoint("BOTTOM", bar, "TOPLEFT", cx / s, isStudio and (topDelta / s) or ((topDelta - 2) / s))
    if skin and type(skin.StyleTitlePlate) == "function" then
        skin:StyleTitlePlate(plate)
    end
    plate:Show()
end

local function refreshTabVisuals()
    local bar = State.bar
    if not bar then return end

    local count = getLootItemCount()
    local compact = (bar.leftSegW or bar:GetWidth() or 350) < 306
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
    bar.tabs.squancher:SetActive(isCompanionShown())
    bar.tabs.professions:SetActive(left == "professions")
    bar.tabs.spells:SetActive(left == "spells")
    bar.tabs.loot:SetActive(isLootShown(), true)

    fitDockTitlePlate(bar)
    refreshSquancherIndicator()
end

local function ensureRightBar()
    if State.rightBar then return State.rightBar end

    local rb = CreateFrame("Frame", "SquancherCharRightBar", _G.UIParent)
    rb:SetFrameStrata(Dock.STRATA)
    rb:SetFrameLevel(Dock.BAR_LEVEL)
    rb:SetSize(300, Dock.BAR_HEIGHT)
    rb:SetClampedToScreen(true)
    rb:EnableMouse(true)
    rb:Hide()

    local bg = rb:CreateTexture(nil, "BACKGROUND", nil, -6)
    bg:SetColorTexture(0.025, 0.028, 0.038, 0.94)
    bg:SetAllPoints(rb)
    rb.bg = bg

    local skin = ns.DarkSkin
    local rr, rg, rbCol = rimRGB()

    local botRule = rb:CreateTexture(nil, "ARTWORK")
    if skin and skin.SmallRule then
        skin:SmallRule(botRule)
    else
        botRule:SetHeight(1)
        botRule:SetColorTexture(rr, rg, rbCol, 0.55)
    end
    botRule:SetPoint("BOTTOMLEFT", rb, "BOTTOMLEFT", 2, 0)
    botRule:SetPoint("BOTTOMRIGHT", rb, "BOTTOMRIGHT", -2, 0)
    rb.botRule = botRule

    rb.tabs = {}
    local rbFont = bodyFontPath()
    for i = 1, MAX_CHAR_SUBTABS do
        local btn = createDockButton(rb, "", false)
        if btn.text then
            btn.text:SetFont(rbFont, 7.5, "")
            btn.text:ClearAllPoints()
            btn.text:SetPoint("LEFT", btn, "LEFT", 1, 0)
            btn.text:SetPoint("RIGHT", btn, "RIGHT", -1, 0)
        end
        btn:SetScript("OnClick", function(self)
            if self.subIndex then
                Dock:SelectCharacterSubTab(self.subIndex)
            end
        end)
        btn:Hide()
        rb.tabs[i] = btn
    end

    local closeBtn = createDockButton(rb, "×", false)
    closeBtn.tooltipTitle = "Fold Stats"
    closeBtn.tooltipBody = "Slide the Stats drawer closed."
    closeBtn:SetScript("OnClick", function()
        Dock:CollapseStatsDrawer()
    end)
    rb.closeBtn = closeBtn

    State.rightBar = rb
    return rb
end

function Dock:SyncRightBar()
    local cf = _G.CharacterFrame
    local show = isCharacterShown() and not isRightWingShown() and not State.statsClosing
    if show then
        if type(cf.IsRightPaneCollapsed) == "function" and cf:IsRightPaneCollapsed() == true then
            show = false
        elseif cf.RightPaneHost and type(cf.RightPaneHost.IsShown) == "function" and not cf.RightPaneHost:IsShown() then
            show = false
        end
    end

    if not show then
        if State.rightBar and State.rightBar:IsShown() then
            State.rightBar:Hide()
        end
        return false
    end

    local shellRect = (State.rightShell and isFrameShown(State.rightShell) and measureFrameUI(State.rightShell)) or nil
    local fullRect = measureFrameUI(cf)
    local leftRect = measureCharacterLeftPaneUI()
    if not (shellRect or (fullRect and leftRect)) then
        if State.rightBar and State.rightBar:IsShown() then State.rightBar:Hide() end
        return false
    end

    local rpRect = shellRect or (cf.RightPaneHost and isFrameShown(cf.RightPaneHost) and measureFrameUI(cf.RightPaneHost)) or nil
    local rpLeft = (rpRect and rpRect.left) or leftRect.right
    local rpRight = (rpRect and rpRect.right) or fullRect.right
    local rpTop = (rpRect and rpRect.top) or fullRect.top
    local sideInset = self.BAR_SIDE_INSET or 3
    local topInset = self.BAR_TOP_INSET or 2
    local rbLeft = rpLeft + sideInset
    local rbW = (rpRight - sideInset) - rbLeft

    if rbW < 120 then
        if State.rightBar and State.rightBar:IsShown() then State.rightBar:Hide() end
        return false
    end

    local subTabs = self:GetCharacterSubTabs()
    if #subTabs == 0 then
        if State.rightBar and State.rightBar:IsShown() then State.rightBar:Hide() end
        return false
    end

    local rb = ensureRightBar()
    local uiH = (_G.UIParent and _G.UIParent.GetHeight and safeNum(_G.UIParent:GetHeight())) or 720
    local rbBottom = clamp(rpTop - topInset - self.BAR_HEIGHT, 0, math.max(0, uiH - self.BAR_HEIGHT - 2))

    rb:ClearAllPoints()
    rb:SetPoint("BOTTOMLEFT", _G.UIParent, "BOTTOMLEFT", rbLeft, rbBottom)
    rb:SetSize(rbW, self.BAR_HEIGHT)

    local activeIdx = self:GetActiveCharacterSubTab()
    State.activeCharSubTab = activeIdx

    local padX = 2
    local gap = 1
    local btnH = math.max(14, self.BAR_HEIGHT - 4)
    local closeW = rb.closeBtn and 16 or 0
    local closeReserve = closeW > 0 and (closeW + gap + 1) or 0
    local n = math.min(MAX_CHAR_SUBTABS, #subTabs)
    local rightEdge = rbW - padX - closeReserve
    local availW = math.max(80, rightEdge - padX - (gap * math.max(0, n - 1)))
    local fontPath = bodyFontPath()

    local natW = {}
    local natSum = 0
    for i = 1, n do
        local st = subTabs[i]
        local btn = rb.tabs[i]
        if btn.text then
            btn.text:SetFont(fontPath, 7.5, "")
            btn.text:ClearAllPoints()
            btn.text:SetPoint("LEFT", btn, "LEFT", 1, 0)
            btn.text:SetPoint("RIGHT", btn, "RIGHT", -1, 0)
        end
        btn:SetLabel(st.label)
        local sw = (btn.text and btn.text.GetStringWidth and safeNum(btn.text:GetStringWidth())) or (#st.label * 5)
        local nw = math.max(18, math.ceil(sw + 6))
        natW[i] = nw
        natSum = natSum + nw
    end
    if natSum <= 0 then natSum = 1 end

    local x = padX
    for i = 1, MAX_CHAR_SUBTABS do
        local btn = rb.tabs[i]
        local st = subTabs[i]
        if st and i <= n then
            btn.subIndex = st.index
            btn.tooltipTitle = st.title or st.label
            btn.tooltipBody = nil
            btn:SetLabel(st.label)
            local bw
            if i == n then
                bw = math.max(18, math.floor(rightEdge - x))
            else
                bw = math.max(18, math.floor(availW * (natW[i] / natSum) + 0.5))
            end
            btn:SetSize(bw, btnH)
            btn:ClearAllPoints()
            btn:SetPoint("LEFT", rb, "LEFT", x, 0)
            btn:SetActive(st.index == activeIdx)
            btn:Show()
            x = x + bw + gap
        else
            btn.subIndex = nil
            btn:Hide()
        end
    end

    if rb.closeBtn then
        rb.closeBtn:SetSize(closeW, btnH)
        rb.closeBtn:ClearAllPoints()
        rb.closeBtn:SetPoint("RIGHT", rb, "RIGHT", -padX, 0)
        rb.closeBtn:SetActive(false)
        rb.closeBtn:Show()
    end

    local rbButtons = {}
    for i = 1, MAX_CHAR_SUBTABS do rbButtons[#rbButtons + 1] = rb.tabs[i] end
    if rb.closeBtn then rbButtons[#rbButtons + 1] = rb.closeBtn end
    syncHostStrata(rb, rbButtons)
    rb:SetAlpha(1)
    rb:Show()
    return true
end

function Dock:GetRightBar()
    return State.rightBar
end

local function ensureChoicesTabBar(optFrame)
    if not optFrame then return nil end
    if optFrame.modeTabHost then return optFrame.modeTabHost end

    local host = CreateFrame("Frame", nil, optFrame)
    host:SetPoint("TOPLEFT", optFrame, "TOPLEFT", 6, -6)
    host:SetPoint("TOPRIGHT", optFrame, "TOPRIGHT", -6, -6)
    host:SetHeight(Dock.BAR_HEIGHT or 18)
    host:EnableMouse(true)

    local bg = host:CreateTexture(nil, "BACKGROUND", nil, -6)
    bg:SetColorTexture(0.025, 0.028, 0.038, 0.94)
    bg:SetAllPoints(host)
    host.bg = bg

    local skin = ns.DarkSkin
    local rr, rg, rbCol = rimRGB()
    local botRule = host:CreateTexture(nil, "ARTWORK")
    if skin and skin.SmallRule then
        skin:SmallRule(botRule)
    else
        botRule:SetHeight(1)
        botRule:SetColorTexture(rr, rg, rbCol, 0.55)
    end
    botRule:SetPoint("BOTTOMLEFT", host, "BOTTOMLEFT", 2, 0)
    botRule:SetPoint("BOTTOMRIGHT", host, "BOTTOMRIGHT", -2, 0)
    host.botRule = botRule

    local closeBtn = createDockButton(host, "×", false)
    closeBtn:SetSize(16, math.max(14, (Dock.BAR_HEIGHT or 18) - 4))
    closeBtn.tooltipTitle = "Close Choices"
    closeBtn.tooltipBody = nil
    closeBtn:SetScript("OnClick", function()
        if ns.DrawerMotion and ns.DrawerMotion.CancelClose then
            ns.DrawerMotion:CancelClose(optFrame)
        end
        optFrame:SetAlpha(1)
        optFrame:Hide()
    end)
    host.closeBtn = closeBtn

    host.tabs = {}
    for i = 1, MAX_CHOICES_MODE_TABS do
        local btn = createDockButton(host, "", false)
        btn:SetScript("OnClick", function(self)
            if self.modeKind == "choices" then
                return
            elseif self.modeKind == "loot" then
                if ns.CompanionDrawer and type(ns.CompanionDrawer.OpenActiveLoot) == "function"
                    and ns.CompanionDrawer:OpenActiveLoot() then
                    return
                end
                Dock:ToggleLootTab()
            elseif self.modeKind == "charSub" and self.subIndex then
                local idx = self.subIndex
                if ns.DrawerMotion and ns.DrawerMotion.CancelClose then
                    ns.DrawerMotion:CancelClose(optFrame)
                end
                optFrame:SetAlpha(1)
                optFrame:Hide()
                Dock:SelectCharacterSubTab(idx)
            end
        end)
        btn:Hide()
        host.tabs[i] = btn
    end

    optFrame.modeTabHost = host
    return host
end

function Dock:SyncChoicesRightBar(optFrame)
    optFrame = optFrame or (ns.CompanionDrawer and type(ns.CompanionDrawer.GetOptionsFrame) == "function"
        and ns.CompanionDrawer:GetOptionsFrame())
    if not optFrame then return false end

    local plate = resolveTitlePlate(optFrame)
    if plate then
        if plate.SetAlpha then pcall(plate.SetAlpha, plate, 0) end
        if not inCombat() and plate.Hide then pcall(plate.Hide, plate) end
    end

    local host = ensureChoicesTabBar(optFrame)
    if not host then return false end

    local choicesN = (ns.CompanionDrawer and type(ns.CompanionDrawer.GetActiveChoicesCount) == "function"
        and tonumber(ns.CompanionDrawer:GetActiveChoicesCount())) or 0
    local tabs = {
        {
            kind = "choices",
            label = (choicesN > 0 and #self:GetCharacterSubTabs() < 5) and string.format("Choices (%d)", choicesN) or "Choices",
            tooltip = "Squancher Choices",
            active = true,
        },
    }
    local lootN = getLootItemCount()
    if lootN > 0 then
        tabs[#tabs + 1] = {
            kind = "loot",
            label = string.format("Loot (%d)", lootN),
            tooltip = "Switch to Loot Table",
            active = false,
        }
    end
    local subTabs = self:GetCharacterSubTabs()
    if type(subTabs) == "table" then
        for _, st in ipairs(subTabs) do
            if #tabs >= MAX_CHOICES_MODE_TABS then break end
            tabs[#tabs + 1] = {
                kind = "charSub",
                subIndex = st.index,
                label = st.label,
                tooltip = st.title or st.label,
                active = false,
            }
        end
    end

    local n = #tabs
    local barH = self.BAR_HEIGHT or 18
    local padX = (n >= 7) and 2 or 3
    local gap = (n >= 7) and 1 or 2
    local textPad = (n >= 7) and 1 or 2
    local closeW = 16
    local btnH = math.max(14, barH - 4)
    local actualW = safeNum(host:GetWidth())
    if not actualW or actualW < 100 then
        actualW = (safeNum(optFrame:GetWidth()) or 260) - 6
    end
    local hostW = math.max(180, actualW)

    if not optFrame._sqChoicesBarSizeHook then
        optFrame._sqChoicesBarSizeHook = true
        optFrame:HookScript("OnSizeChanged", function(self)
            if self:IsShown() then Dock:SyncChoicesRightBar(self) end
        end)
    end

    host:SetHeight(barH)
    host:Show()

    host.closeBtn:SetSize(closeW, btnH)
    host.closeBtn:ClearAllPoints()
    host.closeBtn:SetPoint("RIGHT", host, "RIGHT", -padX, 0)
    host.closeBtn:Show()

    local rightEdge = hostW - padX - closeW - gap - 3
    local availW = math.max(120, rightEdge - padX - (gap * math.max(0, n - 1)))
    local fontPath = bodyFontPath()
    local fontSize = (n >= 7) and 7.4 or 8.2
    local natPad = (n >= 7) and 5 or 8
    local natW = {}
    local natSum = 0

    local function measureTabs(sz)
        natSum = 0
        for i = 1, n do
            local btn = host.tabs[i]
            local spec = tabs[i]
            if btn.text then
                btn.text:SetFont(fontPath, sz, "")
                btn.text:ClearAllPoints()
                btn.text:SetPoint("LEFT", btn, "LEFT", textPad, 0)
                btn.text:SetPoint("RIGHT", btn, "RIGHT", -textPad, 0)
            end
            btn:SetLabel(spec.label)
            local sw = (btn.text and btn.text.GetStringWidth and safeNum(btn.text:GetStringWidth())) or (#spec.label * 5.2)
            local nw = math.max(16, math.ceil(sw + natPad))
            natW[i] = nw
            natSum = natSum + nw
        end
    end

    measureTabs(fontSize)
    if natSum > availW and fontSize > 6.6 then
        fontSize = 6.6
        measureTabs(fontSize)
    end
    if natSum <= 0 then natSum = 1 end

    -- Strictly fit every tab inside [padX .. rightEdge] AND anchor final tab RIGHT to closeBtn LEFT
    -- so Log can NEVER overlap or slice the close button at any pane width!
    local scaleW = math.min(1, availW / natSum)
    local x = padX
    for i = 1, MAX_CHOICES_MODE_TABS do
        local btn = host.tabs[i]
        local spec = tabs[i]
        if spec then
            btn.modeKind = spec.kind
            btn.subIndex = spec.subIndex
            btn.tooltipTitle = spec.tooltip
            btn.tooltipBody = nil
            btn:SetLabel(spec.label)
            btn:ClearAllPoints()
            btn:SetHeight(btnH)
            if i == n then
                btn:SetPoint("LEFT", host, "LEFT", x, 0)
                btn:SetPoint("RIGHT", host.closeBtn, "LEFT", -(gap + 3), 0)
            else
                local remTabs = n - i
                local maxAllowed = math.max(14, math.floor(rightEdge - x - remTabs * (18 + gap)))
                local bw = math.min(maxAllowed, math.max(14, math.floor(natW[i] * scaleW + 0.5)))
                btn:SetWidth(bw)
                btn:SetPoint("LEFT", host, "LEFT", x, 0)
                x = x + bw + gap
            end
            btn:SetActive(spec.active == true)
            btn:Show()
        else
            btn.modeKind = nil
            btn.subIndex = nil
            btn:Hide()
        end
    end

    local lvl = (optFrame.GetFrameLevel and safeNum(optFrame:GetFrameLevel())) or (self.RIGHT_WING_LEVEL or 532)
    if host.SetFrameLevel then host:SetFrameLevel(lvl + 4) end
    if host.closeBtn and host.closeBtn.SetFrameLevel then
        host.closeBtn:SetFrameLevel(lvl + 6)
        if host.closeBtn.rim and host.closeBtn.rim.SetFrameLevel then
            host.closeBtn.rim:SetFrameLevel(lvl + 7)
        end
    end
    for i = 1, MAX_CHOICES_MODE_TABS do
        local b = host.tabs[i]
        if b and b.SetFrameLevel then
            b:SetFrameLevel(lvl + 6)
            if b.rim and b.rim.SetFrameLevel then
                b.rim:SetFrameLevel(lvl + 7)
            end
        end
    end
    return true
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

    local profDiv = bar:CreateTexture(nil, "ARTWORK")
    if skin and skin.SmallRule then
        skin:SmallRule(profDiv, true)
    else
        profDiv:SetWidth(1)
        profDiv:SetColorTexture(rr, rg, rb, 0.55)
    end
    profDiv:Hide()
    bar.profDivider = profDiv

    bar.tabs = {}
    for _, key in ipairs(TAB_ORDER) do
        local spec = TAB_SPECS[key]
        local btn = createDockButton(bar, spec.label, spec.secure)
        btn.tabKey = key
        btn.tooltipTitle = spec.tooltipTitle
        btn.tooltipBody = spec.tooltipBody
        bar.tabs[key] = btn
    end

    bar.profSubTabs = {}
    for i = 1, MAX_PROF_SUBTABS do
        local pbtn = createDockButton(bar, "", false)
        pbtn:SetScript("OnClick", function(self)
            if self.nativeTab then
                Dock:SelectProfessionSubTab(self.nativeTab)
            end
        end)
        pbtn:Hide()
        bar.profSubTabs[i] = pbtn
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

    -- Unified 3D brass title badge centered on the top wood beam (mirrors Quests/Bags/Knowledge)
    local plate = CreateFrame("Frame", nil, bar)
    plate.ignoreInLayout = true
    plate:EnableMouse(false)
    if skin and type(skin.RaisedPlate) == "function" then
        plate.paint = skin:RaisedPlate(plate, "compact")
    end
    if skin and type(skin.StyleTitlePlate) == "function" then
        skin:StyleTitlePlate(plate)
    end
    local plabel = plate:CreateFontString(nil, "OVERLAY")
    plabel:SetAllPoints(plate)
    plabel:SetJustifyH("CENTER")
    plabel:SetWordWrap(false)
    plabel:SetShadowColor(0, 0, 0, 1)
    plabel:SetShadowOffset(1, -1)
    plate.label = plabel
    bar.titlePlate = plate

    -- Tab 1: Character (secure click to CharacterMicroButton when closed; safe toggle when open)
    bar.tabs.character:HookScript("PreClick", function(_, _, down)
        if down then return end
        beginSwitch("character")
    end)
    bar.tabs.character:SetScript("PostClick", function(_, _, down)
        if down then return end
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
        if isCharacterShown() then
            State.activeLeft = "character"
        end
        endSwitchSoon()
        Dock:Sync()
        Dock:SyncRightWing()
    end)

    -- Tab 2: Squancher (toggle compact talking-head strip)
    bar.tabs.squancher:SetScript("OnClick", function()
        Dock:SelectSquancherTab()
    end)

    -- Tab 3: Loot (toggle right-wing AtlasLoot drawer)
    bar.tabs.loot:SetScript("OnClick", function()
        Dock:ToggleLootTab()
    end)

    -- Tab 4: Professions (secure click to ProfessionMicroButton when closed)
    bar.tabs.professions:HookScript("PreClick", function(_, _, down)
        if down then return end
        beginSwitch("professions")
        if isLootShown() then ns.CompanionLootDrawer:Hide(true) end
        local opt = _G.SquancherCompanionOptionsDrawer
        if opt and opt:IsShown() then opt:Hide() end
    end)
    bar.tabs.professions:SetScript("PostClick", function(_, _, down)
        if down then return end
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
            suppressProfessionsChrome(getActiveProfessionsFrame())
        end
        endSwitchSoon()
        Dock:Sync()
    end)

    -- Tab 5: Spells (secure click to PlayerSpellsMicroButton / SpellbookMicroButton when closed)
    bar.tabs.spells:HookScript("PreClick", function(_, _, down)
        if down then return end
        beginSwitch("spells")
        if isLootShown() then ns.CompanionLootDrawer:Hide(true) end
        local opt = _G.SquancherCompanionOptionsDrawer
        if opt and opt:IsShown() then opt:Hide() end
    end)
    bar.tabs.spells:SetScript("PostClick", function(_, _, down)
        if down then return end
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
            suppressSpellsChrome(isFrameShown(_G.PlayerSpellsFrame) and _G.PlayerSpellsFrame or _G.SpellBookFrame)
        end
        endSwitchSoon()
        Dock:Sync()
    end)

    -- Close button (×): closes active native panel via secure click + tears down companion/loot hub
    closeBtn:HookScript("PreClick", function(_, _, down)
        if down then return end
        State.switchingTab = nil
        if isLootShown() then ns.CompanionLootDrawer:Hide(true) end
        local opt = _G.SquancherCompanionOptionsDrawer
        if opt and opt:IsShown() then opt:Hide() end
        if isCompanionShown() then
            local comp = ns.CompanionDrawer and ns.CompanionDrawer:GetFrame()
            if comp then comp:Hide() end
        end
    end)
    closeBtn:SetScript("PostClick", function(_, _, down)
        if down then return end
        Dock:CloseHub()
    end)

    if skin and type(skin.OnTheme) == "function" and not State.themeHooked then
        State.themeHooked = true
        skin:OnTheme(function()
            local r, g, b = rimRGB()
            if bar.topAccent then bar.topAccent:SetColorTexture(r, g, b, 0.55) end
            refreshTabVisuals()
            if not inCombat() and _G.CharacterFrame then
                Dock:LayoutSplitShells(_G.CharacterFrame)
            end
            Dock:SyncRightBar()
            if isChoicesShown() then Dock:SyncChoicesRightBar() end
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
    if isCompanionShown() then
        if type(ns.CloseCompanionPanel) == "function" then
            ns:CloseCompanionPanel()
        elseif ns.CompanionDrawer and type(ns.CompanionDrawer.DismissSpeechToCharacter) == "function" then
            ns.CompanionDrawer:DismissSpeechToCharacter({ keepLoot = true })
        end
    elseif ns.CompanionDrawer and type(ns.CompanionDrawer.RecallSpeech) == "function" then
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

    -- Collapse CharacterFrame's native right pane immediately before showing Loot so zero native UI bleeds through.
    local cf = _G.CharacterFrame
    if isFrameShown(cf) then
        setCharacterNativeCloseSuppressed(cf, true)
        if not inCombat() and type(cf.SetRightPaneCollapsed) == "function" then
            local collapsed = type(cf.IsRightPaneCollapsed) == "function" and cf:IsRightPaneCollapsed() == true
            if not collapsed then
                State.collapsedRightForWing = true
                pcall(cf.SetRightPaneCollapsed, cf, true)
            end
        end
    end
    if State.rightBar and State.rightBar:IsShown() then
        State.rightBar:Hide()
    end

    local geom = self:GetRightWingGeom()
    local comp = (not isCharacterShown() and not isProfessionsShown() and not isSpellsShown())
        and isCompanionShown() and ns.CompanionDrawer and ns.CompanionDrawer:GetFrame() or nil
    if comp and not comp._anchoredToChat then
        comp = nil
    end
    local choicesCount = (ns.CompanionDrawer and type(ns.CompanionDrawer.GetActiveChoicesCount) == "function")
        and ns.CompanionDrawer:GetActiveChoicesCount() or 0

    local opts = {
        width = geom.width,
        height = geom.height,
        botOffset = geom.botOffset,
        hasChoices = choicesCount > 0,
        choicesCount = choicesCount,
        onSwitchToChoices = function()
            if ns.CompanionDrawer and type(ns.CompanionDrawer.ShowActiveChoices) == "function" then
                ns.CompanionDrawer:ShowActiveChoices()
            elseif ns.CompanionDrawer and type(ns.CompanionDrawer.OpenActiveChoices) == "function" then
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
    local comp = (not isCharacterShown() and not isProfessionsShown() and not isSpellsShown())
        and isCompanionShown() and ns.CompanionDrawer and ns.CompanionDrawer:GetFrame() or nil
    if comp and comp._anchoredToChat then
        ns.CompanionLootDrawer:SyncGeometry(comp, geom.width, geom.height, geom.botOffset)
    elseif isCharacterShown() or comp then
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
    if State.rightBar and State.rightBar:IsShown() then
        State.rightBar:Hide()
    end
    setCharacterNativeCloseSuppressed(_G.CharacterFrame, false)
    setDockedNativeCloseSuppressed(_G.ProfessionsFrame, false)
    setDockedNativeCloseSuppressed(_G.ProfessionsBookFrame, false)
    setDockedNativeCloseSuppressed(_G.PlayerSpellsFrame, false)
    setDockedNativeCloseSuppressed(_G.SpellBookFrame, false)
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

    local sideInset = self.BAR_SIDE_INSET or 3
    local topInset = self.BAR_TOP_INSET or 2
    local chatRect = self:GetChatRectUI()
    local chatW = (chatRect and chatRect.width) or 350
    local refLeftPaneW = State.lastLeftPaneW or chatW

    local barLeft, barTop, barW, leftSegW, showClose, plateCenterX
    local profSubTabs = nil

    if not rect and State.activeLeft == "professions" and isProfessionsShown() then
        local pf = getActiveProfessionsFrame()
        local full = measureFrameUI(pf)
        if full then
            setDockedNativeCloseSuppressed(pf, true)
            barLeft = full.left + sideInset
            barTop = full.top
            barW = math.max(200, full.width - (sideInset * 2))
            plateCenterX = (full.width * 0.5) - sideInset
            profSubTabs = self:GetProfessionsSubTabs()
            local nSub = type(profSubTabs) == "table" and #profSubTabs or 0
            if nSub > 0 and barW >= 290 then
                -- Balance main tabs (~55%) and live profession sub-tabs (~45%) so
                -- neither side truncates on Overview or narrower Crafting views.
                local subTarget = math.min(math.floor(barW * 0.45), nSub * 34 + 14)
                local maxLeft = math.max(185, barW - subTarget)
                leftSegW = clamp(math.min(refLeftPaneW - (sideInset * 2), maxLeft), 185, barW)
            else
                leftSegW = clamp(refLeftPaneW - (sideInset * 2), 200, barW)
            end
            showClose = true
        end
    elseif not rect and State.activeLeft == "spells" and isSpellsShown() then
        local sf = isFrameShown(_G.PlayerSpellsFrame) and _G.PlayerSpellsFrame or _G.SpellBookFrame
        local full = measureFrameUI(sf)
        if full then
            setDockedNativeCloseSuppressed(sf, true)
            barLeft = full.left + sideInset
            barTop = full.top
            barW = math.max(180, full.width - (sideInset * 2))
            plateCenterX = (full.width * 0.5) - sideInset
            leftSegW = clamp(refLeftPaneW - (sideInset * 2), 180, barW)
            showClose = true
        end
    end

    if not barW then
        rect = rect or self:GetLeftPaneRect(State.activeLeft == "character")
        if not rect then return false end
        barLeft = (rect.left or 20) + sideInset
        barTop = rect.top or 560
        barW = math.max(240, (rect.width or 350) - (sideInset * 2))
        plateCenterX = barW * 0.5
        leftSegW = barW
        showClose = true
    end

    local uiH = (_G.UIParent and _G.UIParent.GetHeight and safeNum(_G.UIParent:GetHeight())) or 720
    local barBottom = clamp(barTop - topInset - self.BAR_HEIGHT, 0, math.max(0, uiH - self.BAR_HEIGHT - 2))

    bar:ClearAllPoints()
    bar:SetPoint("BOTTOMLEFT", _G.UIParent, "BOTTOMLEFT", barLeft, barBottom)
    bar:SetSize(barW, self.BAR_HEIGHT)
    layoutTabs(barW, leftSegW, showClose, profSubTabs)
    fitDockTitlePlate(bar, plateCenterX)
    syncHostStrata(bar, collectBarButtons(bar))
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
            if State.rightBar and State.rightBar:IsShown() then
                State.rightBar:Hide()
            end
            setCharacterNativeCloseSuppressed(_G.CharacterFrame, false)
            syncTitlePlates(false)
            self:SyncSecureButtons()
        else
            State.combatPending = true
        end
        return
    end

    if isCharacterShown() then
        suppressCharacterChrome(_G.CharacterFrame)
    end
    if isProfessionsShown() then
        suppressProfessionsChrome(getActiveProfessionsFrame())
    end
    if isSpellsShown() then
        suppressSpellsChrome(isFrameShown(_G.PlayerSpellsFrame) and _G.PlayerSpellsFrame or _G.SpellBookFrame)
    end

    local bar = ensureBar()
    if inCombat() then
        State.combatPending = true
        State.securePending = true
        refreshTabVisuals()
        syncTitlePlates(bar:IsShown())
        return
    end

    self:SyncCharacterRightPaneCollapse()

    local wasHidden = not bar:IsShown()
    self:PositionBar()
    bar:Show()
    if wasHidden and revealIfNew and ns.DrawerMotion and type(ns.DrawerMotion.Reveal) == "function" then
        ns.DrawerMotion:Reveal(bar, 0)
    else
        bar:SetAlpha(1)
    end

    self:SyncRightBar()
    if isChoicesShown() then
        self:SyncChoicesRightBar()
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

function Dock:OnNativeShown(kind, frame)
    if not inCombat() and type(_G.HideUIPanel) == "function" then
        if _G.LFGParentFrame and isFrameShown(_G.LFGParentFrame) then
            pcall(_G.HideUIPanel, _G.LFGParentFrame)
        end
        if _G.SocialUIFrame and isFrameShown(_G.SocialUIFrame) then
            pcall(_G.HideUIPanel, _G.SocialUIFrame)
        end
    end
    if kind == "character" then
        local cf = frame or _G.CharacterFrame
        suppressCharacterChrome(cf)
        self:EnsureSplitShells(cf)
        if not self:SyncCharacterHeight(cf, ns.DarkSkin and ns.DarkSkin.chatPanel, State.leftShell) then
            self:LayoutSplitShells(cf)
        end
        self:SyncCharacterRightPaneCollapse()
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
        State.activeLeft = "character"
        if isCompanionShown() and ns.CompanionDrawer and type(ns.CompanionDrawer.SyncLayout) == "function" then
            ns.CompanionDrawer:SyncLayout()
        end
    elseif kind == "professions" then
        local pf = frame or getActiveProfessionsFrame()
        if pf and pf.OverviewContainer and isFrameShown(pf.OverviewContainer) then
            State.activeProfTab = nil
        end
        suppressProfessionsChrome(pf)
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
        if isLootShown() then ns.CompanionLootDrawer:Hide(true) end
        local opt = _G.SquancherCompanionOptionsDrawer
        if opt and opt:IsShown() then opt:Hide() end
        State.activeLeft = "professions"
        if isCompanionShown() and ns.CompanionDrawer and type(ns.CompanionDrawer.SyncLayout) == "function" then
            ns.CompanionDrawer:SyncLayout()
        end
    elseif kind == "spells" then
        suppressSpellsChrome(frame or getSpellsFrame())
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
        if isLootShown() then ns.CompanionLootDrawer:Hide(true) end
        local opt = _G.SquancherCompanionOptionsDrawer
        if opt and opt:IsShown() then opt:Hide() end
        State.activeLeft = "spells"
        if isCompanionShown() and ns.CompanionDrawer and type(ns.CompanionDrawer.SyncLayout) == "function" then
            ns.CompanionDrawer:SyncLayout()
        end
    end

    self:Sync(true)
    if kind == "character" and isCharacterRightExpanded(frame or _G.CharacterFrame) and not isRightWingShown() then
        local unfold = (ns.DrawerMotion and ns.DrawerMotion.Unfold and ns.DrawerMotion:Unfold()) or 0.36
        self:PlayStatsDrawerOpen(unfold * 0.68)
    end
    queueSettledFits()
end

function Dock:OnNativeHidden(kind, frame)
    restoreTitlePlate(frame)
    setDockedNativeCloseSuppressed(frame, false)

    if kind == "character" then
        local cf = frame or _G.CharacterFrame
        setCharacterNativeCloseSuppressed(cf, false)
        State.statsClosing = false
        if State.rightShell and ns.DrawerMotion and ns.DrawerMotion.CancelClose then
            ns.DrawerMotion:CancelClose(State.rightShell)
        end
        if State.rightShell then State.rightShell:Hide() end
        if State.statsArrow then State.statsArrow:Hide() end
        restoreRegionsAlpha(collectRightPaneRegions(cf))
        if State.rightBar and State.rightBar:IsShown() then
            State.rightBar:Hide()
        end
    end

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
    end

    self:Sync(false)
    if isCompanionShown() and ns.CompanionDrawer and type(ns.CompanionDrawer.SyncLayout) == "function" then
        ns.CompanionDrawer:SyncLayout()
    end
end

function Dock:OnCompanionShown()
    refreshSquancherIndicator()
    if resolveActiveLeft() then
        refreshTabVisuals()
        self:SyncRightWing()
    end
end

function Dock:OnCompanionHidden()
    refreshSquancherIndicator()
    if resolveActiveLeft() then
        refreshTabVisuals()
        self:SyncRightWing()
    end
end

function Dock:OnRightWingChanged()
    self:SyncCharacterRightPaneCollapse()
    self:SyncRightBar()
    if isChoicesShown() then
        self:SyncChoicesRightBar()
    end
    refreshTabVisuals()
    if isLootShown() then
        self:SyncRightWing()
    end
end

function Dock:OnLootVisibilityChanged()
    self:OnRightWingChanged()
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
            if frame == _G.CharacterFrame and State.sizingChar then return end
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

    if _G.CharacterFrame then suppressCharacterChrome(_G.CharacterFrame) end
    if _G.ProfessionsFrame then suppressProfessionsChrome(_G.ProfessionsFrame) end
    if _G.ProfessionsBookFrame then suppressProfessionsChrome(_G.ProfessionsBookFrame) end
    if _G.PlayerSpellsFrame then suppressSpellsChrome(_G.PlayerSpellsFrame) end
    if _G.SpellBookFrame then suppressSpellsChrome(_G.SpellBookFrame) end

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

    local function onExternalHeightChanged()
        if not isCharacterShown() then return end
        if inCombat() then
            State.combatPending = true
            return
        end
        Dock:QueueCharacterHeightSync()
    end

    local function hookReaderHide()
        local reader = _G.SquanchOnCompanionReader
        if reader and not State.readerHideHooked and reader.HookScript then
            State.readerHideHooked = true
            reader:HookScript("OnHide", onExternalHeightChanged)
        end
    end

    local function hookQuestHide()
        local qf = ns.QuestDrawer and ns.QuestDrawer.frame
        if qf and not State.questHideHooked and qf.HookScript then
            State.questHideHooked = true
            qf:HookScript("OnHide", onExternalHeightChanged)
        end
    end

    if not State.mapHeightHooked and ns.MapDrawer and type(_G.hooksecurefunc) == "function"
        and type(ns.MapDrawer.Fit) == "function" and type(ns.MapDrawer.Opened) == "function" then
        State.mapHeightHooked = true
        _G.hooksecurefunc(ns.MapDrawer, "Fit", onExternalHeightChanged)
        _G.hooksecurefunc(ns.MapDrawer, "Opened", onExternalHeightChanged)
    end

    if not State.worldMapHideHooked and _G.WorldMapFrame and _G.WorldMapFrame.HookScript then
        State.worldMapHideHooked = true
        _G.WorldMapFrame:HookScript("OnHide", onExternalHeightChanged)
    end

    if not State.readerHeightHooked and ns.CompanionReader and type(_G.hooksecurefunc) == "function"
        and type(ns.CompanionReader.FitToMapSlot) == "function" then
        State.readerHeightHooked = true
        _G.hooksecurefunc(ns.CompanionReader, "FitToMapSlot", function()
            hookReaderHide()
            onExternalHeightChanged()
        end)
    end
    hookReaderHide()

    if not State.questHeightHooked and ns.QuestDrawer and type(_G.hooksecurefunc) == "function"
        and type(ns.QuestDrawer.Refit) == "function" and type(ns.QuestDrawer.FitReach) == "function" then
        State.questHeightHooked = true
        _G.hooksecurefunc(ns.QuestDrawer, "Refit", function()
            hookQuestHide()
            onExternalHeightChanged()
        end)
        _G.hooksecurefunc(ns.QuestDrawer, "FitReach", onExternalHeightChanged)
    end
    hookQuestHide()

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
            if isCharacterShown() then
                if ns.LayoutWindows and type(ns.LayoutWindows.Apply) == "function" then
                    ns.LayoutWindows:Apply("window_CharacterFrame", _G.CharacterFrame)
                else
                    Dock:SyncCharacterHeight(_G.CharacterFrame, ns.DarkSkin and ns.DarkSkin.chatPanel, State.leftShell)
                end
            end
            Dock:Sync(false)
            Dock:SyncSecureButtons()
        end
    end
end)
