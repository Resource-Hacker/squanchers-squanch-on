-- SPDX-License-Identifier: MIT
-- Squancher's fixed layout, using Forever's original action buttons/controllers.
-- Do not load alongside another action-bar replacement.
local addonName, ns = ...
local Bars = { buttons = {}, frames = {}, pending = false }
ns.NativeActionBars = Bars

local layout = {
    { name = "MainActionBar", point = "BOTTOMRIGHT", x = -10.19927978515625, y = 115.1999969482422, count = 9, scale = 0.5, cellSize = 49, spacing = 0, pad = 0, fade = 1 },
    { name = "MultiBarRight", point = "BOTTOMLEFT", x = 10.199462890625, y = 115.1999969482422, count = 9, scale = 0.5, cellSize = 49, spacing = 0, pad = 0, fade = 1 },
    { name = "MultiBarLeft", point = "TOPRIGHT", relative = "MultiBarRight", relativePoint = "BOTTOMRIGHT", count = 9, scale = 0.5, cellSize = 49, spacing = 0, pad = 0, fade = 1 },
    { name = "MultiBarBottomRight", point = "TOPLEFT", relative = "MainActionBar", relativePoint = "BOTTOMLEFT", count = 9, scale = 0.5, cellSize = 49, spacing = 0, pad = 0, fade = 1 },
    { name = "PetActionBar", point = "BOTTOM", x = 8.699722290039062, y = 177, count = 10, scale = 0.5, spacing = 1, pad = 0, fade = 0.5, pet = true },
    { name = "StanceBar", point = "CENTER", relativePoint = "CENTER", count = 10, scale = 1, spacing = 2, pad = 0, stance = true },
    { name = "PossessActionBar", point = "CENTER", relativePoint = "CENTER", x = 244, count = 2, scale = 1, spacing = 4, pad = 2, stance = true },
}

-- Every write below is skipped when the value is already in place. Blizzard
-- repositions its bars up to 8 times at each combat start and end, and the
-- layout runs after each; an unconditional write makes the game recompute every
-- region under the bar, and 8 such passes froze a frame for ~100 ms.
local function near(a, b) return math.abs((a or 0) - (b or 0)) < 0.0005 end
local function point(frame, anchor, relative, relativeAnchor, x, y)
    x, y = x or 0, y or 0
    if frame:GetNumPoints() == 1 then
        local p, r, rp, px, py = frame:GetPoint(1)
        if p == anchor and r == relative and rp == relativeAnchor and near(px, x) and near(py, y) then return end
    end
    local clear = frame.ClearAllPointsBase or frame.ClearAllPoints
    local setPoint = frame.SetPointBase or frame.SetPoint
    clear(frame)
    setPoint(frame, anchor, relative, relativeAnchor, x, y)
end

local function scale(frame, value)
    if near(frame:GetScale(), value) then return end
    (frame.SetScaleBase or frame.SetScale)(frame, value)
end
local function size(frame, width, height)
    local w, h = frame:GetSize()
    if near(w, width) and near(h, height) then return end
    frame:SetSize(width, height)
end
local function alpha(region, value)
    if not near(region:GetAlpha(), value) then region:SetAlpha(value) end
end
local function mouse(frame, enabled)
    if frame:IsMouseEnabled() ~= enabled then frame:EnableMouse(enabled) end
end

-- The native right-bar writer always restores local scale 1, even for custom
-- positions. Carry only those bars' scale on a parent it does not manage.
local scaleHolders = {}
local function scaleHolder(frame)
    if frame ~= MultiBarRight and frame ~= MultiBarLeft then return end
    local receipt = ns.db and ns.db.nativeBarLayoutMigration
    if not receipt or receipt.revision ~= 1 or not frame.systemInfo or frame.systemInfo.isInDefaultPosition then return end
    local holder = scaleHolders[frame]
    if not holder then
        holder = CreateFrame("Frame", nil, UIParent)
        holder:SetSize(1, 1); holder:SetPoint("CENTER", UIParent, "CENTER")
        holder:EnableMouse(false)
        scaleHolders[frame] = holder
    end
    return holder
end

local function skin(button, kind, owner)
    if ns.DarkSkin and ns.DarkSkin.ActionButton then ns.DarkSkin:ActionButton(button, kind, owner) end
end

-- Transitions run only while a fade is actually in progress. No idle ticker.
local fades = {}
local animator = CreateFrame("Frame")
animator:Hide()
animator:SetScript("OnUpdate", function(self, elapsed)
    local active = false
    for frame, fade in pairs(fades) do
        fade.elapsed = math.min(fade.elapsed + elapsed, fade.duration)
        frame:SetAlpha(fade.from + (fade.target - fade.from) * fade.elapsed / fade.duration)
        if fade.elapsed >= fade.duration then fades[frame] = nil else active = true end
    end
    if not active then self:Hide() end
end)

function Bars:RefreshOpacity(immediate)
    local full = IsModifierKeyDown()
    for frame, config in pairs(self.frames) do
        local hovered = frame:IsMouseOver()
        local target = (full or hovered) and 1 or config.fade
        local running = fades[frame]
        if not running or running.target ~= target then
            if immediate then
                fades[frame] = nil
                frame:SetAlpha(target)
            elseif math.abs(frame:GetAlpha() - target) > 0.001 then
                fades[frame] = { from = frame:GetAlpha(), target = target, elapsed = 0, duration = target == 1 and 0.2 or 0.1 }
                animator:Show()
            end
        end
    end
end

local function observeHover(frame)
    if frame.SquancherBarHover then return end
    frame.SquancherBarHover = true
    frame:HookScript("OnEnter", function() Bars:RefreshOpacity() end)
    frame:HookScript("OnLeave", function() C_Timer.After(0, function() Bars:RefreshOpacity() end) end)
end

-- All 12 native buttons remain in actionButtons with their original IDs/parents.
-- Slots 10-12 are transparent/noninteractive; native visibility and count fields
-- remain untouched, so later protected native show/hide branches keep their owner.
local barTargets = { MainActionBar = "actions_right", MultiBarBottomRight = "actions_right",
    MultiBarRight = "actions_left", MultiBarLeft = "actions_left", PetActionBar = "pet_bar",
    StanceBar = "stance_bar", PossessActionBar = "possess_bar" }
function Bars:LayoutActionBar(frame, config)
    if InCombatLockdown() then self.pending = true; return end
    if self.layingOut then return end
    self.layingOut = true
    -- This bar has a custom owner. Native ManageFramePositions otherwise resets
    -- its scale to 1 outside the edit-mode writers when panels/targets change.
    if frame == MainActionBar and not (frame:IsMovable() and frame:IsUserPlaced()) then
        -- SetUserPlaced requires a movable frame. This does not add drag handlers.
        frame:SetMovable(true)
        frame:SetUserPlaced(true)
    end
    local count = config.stance and math.min(frame.numButtonsShowable or config.count, config.count) or config.count
    if frame:GetFrameStrata() ~= "MEDIUM" then frame:SetFrameStrata("MEDIUM") end
    local holder = scaleHolder(frame)
    local rect = ns.LayoutTargets and barTargets[config.name] and ns.LayoutEditor:Read(barTargets[config.name])
    if holder then
        if frame.ludius_parentBeforeFadeOut then self.pending=true; self.layingOut=false; return end
        if frame:GetParent() ~= holder then frame:SetParent(holder) end
        -- With a saved width the final scale is fitted below, straight from the
        -- current one: no detour through the default scale.
        if not rect then scale(holder, config.scale) end
        scale(frame, 1)
    else
        if scaleHolders[frame] and frame:GetParent() == scaleHolders[frame] then frame:SetParent(UIParent) end
        if not rect then scale(frame, config.scale) end
    end
    point(frame, config.point, _G[config.relative] or UIParent, config.relativePoint or "BOTTOM", config.x, config.y)
    local pad, width, height = config.pad, 0, 0
    for index, button in ipairs(frame.actionButtons) do
        local container = button.container
        -- Native edit-mode icon size scales the container independently of the
        -- bar. Dominos reparented the button directly, so preserve that one-scale
        -- geometry here while retaining the native container/action owner.
        scale(container, 1)
        scale(button, 1)
        if index <= count then
            if config.cellSize then size(button, config.cellSize, config.cellSize) end
            local bw, bh = button:GetSize()
            local left, right, top, bottom = button:GetHitRectInsets()
            local visibleWidth, visibleHeight = bw - left - right, bh - top - bottom
            point(container, "TOPLEFT", frame, "TOPLEFT", pad + width - left, -pad + top)
            point(button, "CENTER", container, "CENTER")
            size(container, bw, bh)
            width = width + visibleWidth + config.spacing
            height = math.max(height, visibleHeight)
            alpha(button, 1)
            alpha(container, 1)
            mouse(button, true)
            if button.Name then alpha(button.Name, 0) end
            -- With a saved rectangle the bar's scale is still to change: the
            -- cells are skinned once, after it applies (below).
            if not rect then skin(button, config.pet and "pet" or nil, frame) end
            observeHover(button)
        else
            -- Keep native lifetime/action registration and key dispatch intact.
            alpha(button, 0)
            alpha(container, 0)
            mouse(button, false)
            point(container, "TOPLEFT", frame, "TOPLEFT", pad, -pad)
        end
    end
    size(frame, math.max(1, width - config.spacing + 2 * pad), math.max(1, height + 2 * pad))
    if rect then
        ns.LayoutEditor:ScaleToWidth(frame, rect.w)
        if holder then
            -- Preserve the editor's effective scale while returning the
            -- native bar to the local scale its secure manager will use.
            scale(holder, holder:GetScale() * frame:GetScale())
            scale(frame, 1)
        end
        if not config.relative then ns.LayoutEditor:Place(frame, rect) end
        -- Refit physical-pixel artwork after the saved bar scale applies.
        for index, button in ipairs(frame.actionButtons) do
            if index <= count then skin(button, config.pet and "pet" or "action", frame) end
        end
    end
    for _, key in ipairs({ "EndCaps", "BorderArt", "Background", "ActionBarPageNumber" }) do
        if frame[key] then alpha(frame[key], 0) end
    end
    if frame.HorizontalDividersPool then frame.HorizontalDividersPool:ReleaseAll() end
    if frame.VerticalDividersPool then frame.VerticalDividersPool:ReleaseAll() end
    self.layingOut = false
end

local refreshHeaderTileVisual

local function attachEspressoCradle(holder, padX, railH, sides, capW, clearance)
    local skin = ns.DarkSkin
    if not (holder and skin) then return nil end
    sides = sides or "both"
    padX = padX or 2
    railH = railH or 5
    clearance = clearance or 0.5
    local cradle = CreateFrame("Frame", nil, holder)
    cradle:EnableMouse(false); cradle.ignoreInLayout = true
    cradle:SetFrameLevel(math.max(0, holder:GetFrameLevel()))
    cradle:SetPoint("TOPLEFT", holder, "TOPLEFT", -padX, railH + clearance)
    cradle:SetPoint("BOTTOMRIGHT", holder, "BOTTOMRIGHT", padX, -(railH + clearance))

    -- Deep matte-black anodized aluminum deck bed directly behind the button rows
    local bed = cradle:CreateTexture(nil, "BACKGROUND", nil, -7)
    bed:SetPoint("TOPLEFT", cradle, "TOPLEFT", 0, -railH + 1)
    bed:SetPoint("BOTTOMRIGHT", cradle, "BOTTOMRIGHT", 0, railH - 1)
    bed:SetColorTexture(0.048, 0.046, 0.045, 0.96)

    -- Dedicated 3D Blender-rendered dark espresso walnut + bold black anodized TOP & BOTTOM planks
    local topPlank = cradle:CreateTexture(nil, "BACKGROUND", nil, -5)
    topPlank:SetPoint("TOPLEFT", cradle, "TOPLEFT", 0, 0)
    topPlank:SetPoint("TOPRIGHT", cradle, "TOPRIGHT", 0, 0)
    topPlank:SetHeight(railH + 0.5)
    if skin.ESPRESSO_CRADLE_TOP then
        topPlank:SetTexture(skin.ESPRESSO_CRADLE_TOP)
        topPlank:SetTexCoord(0, 1, 0, 1)
        topPlank:SetSnapToPixelGrid(false); topPlank:SetTexelSnappingBias(0)
        topPlank:SetVertexColor(1, 1, 1, 1)
    else
        topPlank:SetColorTexture(0.24, 0.15, 0.095, 0.98)
    end

    local botPlank = cradle:CreateTexture(nil, "BACKGROUND", nil, -5)
    botPlank:SetPoint("BOTTOMLEFT", cradle, "BOTTOMLEFT", 0, 0)
    botPlank:SetPoint("BOTTOMRIGHT", cradle, "BOTTOMRIGHT", 0, 0)
    botPlank:SetHeight(railH + 0.5)
    if skin.ESPRESSO_CRADLE_BOT then
        botPlank:SetTexture(skin.ESPRESSO_CRADLE_BOT)
        botPlank:SetTexCoord(0, 1, 0, 1)
        botPlank:SetSnapToPixelGrid(false); botPlank:SetTexelSnappingBias(0)
        botPlank:SetVertexColor(1, 1, 1, 1)
    else
        botPlank:SetColorTexture(0.22, 0.14, 0.088, 0.98)
    end

    -- Compact gap-safe satin cast antique-brass endcaps clamped cleanly to outer walnut ends
    -- (compact 8px width fits cleanly inside the gap beside Pet & TargetTarget unit frames!)
    local capL, capR
    if sides == "both" or sides == "left" then
        capL = cradle:CreateTexture(nil, "OVERLAY", nil, 3)
        capL:SetTexture(skin.ESPRESSO_CRADLE_L)
        capL:SetSnapToPixelGrid(false); capL:SetTexelSnappingBias(0)
        capL:SetVertexColor(1, 1, 1, 1)
    end
    if sides == "both" or sides == "right" then
        capR = cradle:CreateTexture(nil, "OVERLAY", nil, 3)
        capR:SetTexture(skin.ESPRESSO_CRADLE_R)
        capR:SetSnapToPixelGrid(false); capR:SetTexelSnappingBias(0)
        capR:SetVertexColor(1, 1, 1, 1)
    end

    local function syncCapSize()
        local h = cradle:GetHeight() or 40
        local cw = capW or math.max(7, math.min(10, h * 0.18))
        local ch = h + 3
        if capL then
            capL:ClearAllPoints()
            capL:SetSize(cw, ch)
            capL:SetPoint("RIGHT", holder, "LEFT", 0, 0)
        end
        if capR then
            capR:ClearAllPoints()
            capR:SetSize(cw, ch)
            capR:SetPoint("LEFT", holder, "RIGHT", 0, 0)
        end
    end
    cradle:HookScript("OnSizeChanged", syncCapSize)
    syncCapSize()
    cradle:SetShown(skin.material == "espresso")
    return cradle
end

function Bars:GroupBorders()
    if self.groupsReady or InCombatLockdown() then return end
    self.groupsReady = true
    self.borderGroups = {}
    self.espressoCradles = {}
    -- Keep exact 2 layout-editor borderGroups for Classic & /sqedit bounds
    for _, pair in ipairs({{MainActionBar, MultiBarBottomRight}, {MultiBarRight, MultiBarLeft}}) do
        local top, bottom = pair[1], pair[2]
        local holder = CreateFrame("Frame", nil, UIParent)
        holder:EnableMouse(false); holder.ignoreInLayout = true
        holder:SetFrameStrata("LOW"); holder:SetFrameLevel(1)
        holder:SetPoint("TOPLEFT", top, "TOPLEFT")
        holder:SetPoint("BOTTOMRIGHT", bottom, "BOTTOMRIGHT")
        holder:SetAlpha(top:GetAlpha())
        hooksecurefunc(top, "SetAlpha", function(_, alpha) holder:SetAlpha(alpha) end)
        local function visibility() holder:SetShown(top:IsVisible() and bottom:IsVisible()) end
        top:HookScript("OnShow", visibility); top:HookScript("OnHide", visibility)
        bottom:HookScript("OnShow", visibility); bottom:HookScript("OnHide", visibility)
        visibility()
        holder.layoutBoundsBars = { top, bottom }
        self.borderGroups[#self.borderGroups + 1] = holder
    end

    -- Unified Dual-Deck Espresso Action Console spanning cleanly across BOTH 2x9 clusters
    -- (continuous top/bottom bold-black-framed walnut planks + machined center divider post
    -- + compact gap-safe outer satin brass endcaps that never collide with Pet/ToT/PetBar!)
    local leftH, rightH = self.borderGroups[1], self.borderGroups[2]
    if leftH and rightH then
        local consoleHolder = CreateFrame("Frame", nil, UIParent)
        consoleHolder:EnableMouse(false); consoleHolder.ignoreInLayout = true
        consoleHolder:SetFrameStrata("LOW"); consoleHolder:SetFrameLevel(1)
        consoleHolder:SetPoint("TOPLEFT", MainActionBar, "TOPLEFT")
        consoleHolder:SetPoint("BOTTOMRIGHT", MultiBarLeft, "BOTTOMRIGHT")
        local function syncConsole()
            local both = MainActionBar:IsVisible() and MultiBarBottomRight:IsVisible()
                and MultiBarRight:IsVisible() and MultiBarLeft:IsVisible()
            consoleHolder:SetShown(both)
            consoleHolder:SetAlpha(MainActionBar:GetAlpha() or 1)
        end
        hooksecurefunc(MainActionBar, "SetAlpha", syncConsole)
        for _, f in ipairs({ MainActionBar, MultiBarBottomRight, MultiBarRight, MultiBarLeft }) do
            f:HookScript("OnShow", syncConsole); f:HookScript("OnHide", syncConsole)
        end
        syncConsole()
        local consoleCradle = attachEspressoCradle(consoleHolder, 2, 4.8, "both", 8, 0.5)
        if consoleCradle then
            -- Machined matte-black anodized + brushed antique-brass center divider bridging Left & Right decks
            local div = CreateFrame("Frame", nil, consoleCradle)
            div:EnableMouse(false); div.ignoreInLayout = true
            div:SetPoint("TOPLEFT", MainActionBar, "TOPRIGHT", 0, 0)
            div:SetPoint("BOTTOMRIGHT", MultiBarLeft, "BOTTOMLEFT", 0, 0)
            local divBg = div:CreateTexture(nil, "BACKGROUND", nil, -3)
            divBg:SetAllPoints(div)
            divBg:SetColorTexture(0.085, 0.084, 0.088, 0.98)
            local divPin = div:CreateTexture(nil, "ARTWORK", nil, 0)
            divPin:SetWidth(1)
            divPin:SetPoint("TOP", div, "TOP", 0, -3)
            divPin:SetPoint("BOTTOM", div, "BOTTOM", 0, 3)
            divPin:SetColorTexture(0.62, 0.48, 0.24, 0.72)
            self.espressoCradles[#self.espressoCradles + 1] = consoleCradle
        end
    end

    -- Slim gap-safe Espresso cradle for PetActionBar (clean breathing room above Main Console)
    if PetActionBar then
        local petHolder = CreateFrame("Frame", nil, UIParent)
        petHolder:EnableMouse(false); petHolder.ignoreInLayout = true
        petHolder:SetFrameStrata("LOW"); petHolder:SetFrameLevel(1)
        petHolder:SetPoint("TOPLEFT", PetActionBar, "TOPLEFT")
        petHolder:SetPoint("BOTTOMRIGHT", PetActionBar, "BOTTOMRIGHT")
        local function syncPetAlpha(_, a)
            a = a or PetActionBar:GetAlpha() or 1
            petHolder:SetAlpha(a > 0.05 and math.max(0.88, a) or 0)
        end
        syncPetAlpha()
        hooksecurefunc(PetActionBar, "SetAlpha", syncPetAlpha)
        local function petVis() petHolder:SetShown(PetActionBar:IsVisible()) end
        PetActionBar:HookScript("OnShow", petVis); PetActionBar:HookScript("OnHide", petVis)
        petVis()
        local petCradle = attachEspressoCradle(petHolder, 2, 3.5, "both", 7, 0.5)
        if petCradle then self.espressoCradles[#self.espressoCradles + 1] = petCradle end
    end
    if ns.DarkSkin and ns.DarkSkin.OnTheme then
        ns.DarkSkin:OnTheme(function()
            local show = ns.DarkSkin.material == "espresso"
            for _, c in ipairs(Bars.espressoCradles or {}) do c:SetShown(show) end
            for _, btn in ipairs(Bars.headerTileButtons or {}) do
                refreshHeaderTileVisual(btn)
            end
        end)
    end
end

local function shouldShowMicro(info)
    local button = info.button
    if not button or button == GuildMicroButton then return false end
    if info.gameRule and C_GameRules.IsGameRuleActive(info.gameRule) then return false end
    if info.callback and info.callback() then return false end
    if button == StoreMicroButton then return C_StorePublic.IsEnabled() end
    if button == HelpMicroButton then return not C_StorePublic.IsEnabled() end
    return true
end

-- Micro buttons, their menu/container and Friends are plain native frames, so
-- their placement also holds in combat. Defer only when a secure frame depends
-- on one of them (explicit/implicit protection or a secure anchor chain).
local function combatLocked(...)
    if not InCombatLockdown() then return false end
    for index = 1, select("#", ...) do
        local frame = select(index, ...)
        if frame and (frame:IsProtected() or frame:IsAnchoringRestricted()) then return true end
    end
    return false
end

local CHAT_ICON_DIR = "Interface\\AddOns\\" .. addonName .. "\\media\\chat-icons\\"
local HEADER_ICON_BY_NAME = {
    ChatFrameChannelButton = "voice.tga",
    CharacterMicroButton = "character.tga",
    ProfessionMicroButton = "professions.tga",
    SpellbookMicroButton = "spellbook.tga",
    PlayerSpellsMicroButton = "spellbook.tga",
    TalentMicroButton = "talents.tga",
    LegacyMicroButton = "legacy.tga",
    AchievementMicroButton = "legacy.tga",
    QuestLogMicroButton = "quests.tga",
    LFDMicroButton = "lfg.tga",
    CollectionsMicroButton = "collections.tga",
    StoreMicroButton = "shop.tga",
    MainMenuMicroButton = "menu.tga",
    HelpMicroButton = "menu.tga",
    GuildMicroButton = "guild.tga",
    SocialsMicroButton = "guild.tga",
    QuickJoinToastButton = "friends.tga",
}

local function hideNativeHeaderArt(button, isFriends)
    if not button then return end
    for _, region in ipairs({ button:GetRegions() }) do
        if region ~= button.sqTileBg and region ~= button.sqTileIcon and region ~= button.sqTileHi and region ~= button.sqTilePush then
            if isFriends and region == button.FriendCount then
                region:SetAlpha(1)
            elseif region.GetObjectType and region:GetObjectType() == "Texture" then
                region:SetAlpha(0)
            end
        end
    end
    for _, key in ipairs({
        "Icon", "Background", "PushedBackground", "FlashBorder", "FlashContent",
        "MicroButtonPortrait", "Portrait", "MainMenuBarPerformanceBar",
        "Emblem", "HighlightEmblem", "FriendsButton", "Highlight",
        "NotificationOverlay", "NewFeatureIcon", "Badge",
    }) do
        local part = button[key]
        if part then
            if part.SetAlpha then part:SetAlpha(0) end
            if key == "FlashBorder" or key == "FlashContent" or key == "MainMenuBarPerformanceBar" then
                if part.Hide then part:Hide() end
            end
        end
    end
    for _, method in ipairs({ "GetNormalTexture", "GetPushedTexture", "GetDisabledTexture", "GetHighlightTexture" }) do
        local tex = button[method] and button[method](button)
        if tex and tex.SetAlpha then tex:SetAlpha(0) end
    end
    for _, child in ipairs({ button:GetChildren() }) do
        if child ~= button.sqHeaderTile and child ~= button.Toast and child ~= button.Toast2 then
            local name = child.GetName and child:GetName() or ""
            if not name:find("Toast") then
                if child.SetAlpha then child:SetAlpha(0) end
            end
        end
    end
end

refreshHeaderTileVisual = function(button)
    local icon = button and button.sqTileIcon
    if not icon then return end
    local enabled = (not button.IsEnabled) or button:IsEnabled()
    if button.SetAlpha and not button.squancherVoiceHidden then
        button.sqAlphaGuard = true
        button:SetAlpha(1)
        button.sqAlphaGuard = nil
    end
    if enabled then
        if ns.DarkSkin and ns.DarkSkin.material == "espresso" then
            -- Calm velvety antique-brass monochrome chat header micro icons (HUD Concept match)
            if icon.SetDesaturated then icon:SetDesaturated(true) end
            icon:SetVertexColor(0.84, 0.68, 0.42, 0.94)
        else
            if icon.SetDesaturated then icon:SetDesaturated(false) end
            icon:SetVertexColor(1, 1, 1, 1)
        end
    else
        if icon.SetDesaturated then icon:SetDesaturated(true) end
        icon:SetVertexColor(0.58, 0.56, 0.54, 0.36)
    end
end

local function ensureHeaderTile(button, skin)
    if not button then return nil end
    local name = button.GetName and button:GetName() or ""
    local iconFile = HEADER_ICON_BY_NAME[name]
    if not iconFile then return nil end
    local isFriends = (button == QuickJoinToastButton)

    if not button.sqHeaderTile then
        Bars.headerTileButtons = Bars.headerTileButtons or {}
        Bars.headerTileButtons[#Bars.headerTileButtons + 1] = button
        local tile = CreateFrame("Frame", nil, button)
        tile:EnableMouse(false)
        tile:SetPoint("CENTER", button, "CENTER", 0, 0)
        button.sqHeaderTile = tile

        -- Friends keeps its native FriendCount FontString on button's OVERLAY layer,
        -- so paint bg/icon on button itself beneath FriendCount while SmallBorder frames the perimeter.
        local texOwner = isFriends and button or tile
        local bg = texOwner:CreateTexture(nil, "BACKGROUND", nil, -2)
        bg:SetAllPoints(tile)
        bg:SetColorTexture(0.05, 0.04, 0.03, 0.96)
        button.sqTileBg = bg

        local icon = texOwner:CreateTexture(nil, "ARTWORK", nil, 2)
        icon:SetTexture(CHAT_ICON_DIR .. iconFile)
        icon:SetTexCoord(0, 1, 0, 1)
        button.sqTileIcon = icon

        local push = texOwner:CreateTexture(nil, "OVERLAY", nil, 1)
        push:SetAllPoints(tile)
        push:SetColorTexture(0, 0, 0, 0.32)
        push:Hide()
        button.sqTilePush = push

        local hi = texOwner:CreateTexture(nil, "OVERLAY", nil, 2)
        hi:SetAllPoints(tile)
        hi:SetColorTexture(1, 0.86, 0.50, 0.22)
        hi:Hide()
        button.sqTileHi = hi

        if skin and type(skin.SmallBorder) == "function" then
            tile.rim = skin:SmallBorder(tile)
        end

        button:HookScript("OnEnter", function() if button.sqTileHi then button.sqTileHi:Show() end end)
        button:HookScript("OnLeave", function()
            if button.sqTileHi then button.sqTileHi:Hide() end
            if button.sqTilePush then button.sqTilePush:Hide() end
        end)
        button:HookScript("OnMouseDown", function() if button.sqTilePush then button.sqTilePush:Show() end end)
        button:HookScript("OnMouseUp", function() if button.sqTilePush then button.sqTilePush:Hide() end end)
        button:HookScript("OnEnable", function()
            hideNativeHeaderArt(button, isFriends)
            refreshHeaderTileVisual(button)
        end)
        button:HookScript("OnDisable", function()
            hideNativeHeaderArt(button, isFriends)
            refreshHeaderTileVisual(button)
        end)
        button:HookScript("OnShow", function()
            hideNativeHeaderArt(button, isFriends)
            refreshHeaderTileVisual(button)
        end)
        for _, fn in ipairs({
            "SetNormalAtlas", "SetNormalTexture", "SetPushedAtlas", "SetPushedTexture",
            "SetDisabledAtlas", "SetDisabledTexture", "SetHighlightAtlas", "SetHighlightTexture",
        }) do
            if type(button[fn]) == "function" then
                hooksecurefunc(button, fn, function() hideNativeHeaderArt(button, isFriends) end)
            end
        end
        hooksecurefunc(button, "SetAlpha", function(self, a)
            if self.sqAlphaGuard or self.squancherVoiceHidden then return end
            if a and a > 0 and a < 0.99 then
                self.sqAlphaGuard = true
                self:SetAlpha(1)
                self.sqAlphaGuard = nil
                refreshHeaderTileVisual(self)
            end
        end)
    end

    hideNativeHeaderArt(button, isFriends)
    refreshHeaderTileVisual(button)
    return button.sqHeaderTile
end

local function applyUniformTile(button, skin, artW, artH, seam, px)
    local tile = ensureHeaderTile(button, skin)
    if not tile then return end
    local p = px or 1
    local inset = math.max(1, p)
    local isFriends = (button == QuickJoinToastButton)
    tile:SetSize(math.max(4, artW), math.max(4, artH))
    tile:ClearAllPoints()
    tile:SetPoint("CENTER", button, "CENTER", (seam or 0) * 0.5, 0.5 * p)
    tile:SetFrameLevel(button:GetFrameLevel() + 1)
    if button.sqTileIcon then
        local iconSz = math.max(4, math.min(artW, artH) - 2 * inset)
        button.sqTileIcon:ClearAllPoints()
        button.sqTileIcon:SetSize(iconSz, iconSz)
        if isFriends then
            -- Lift Friends bust slightly so the numeric count sits cleanly in the bottom-right corner.
            button.sqTileIcon:SetPoint("CENTER", tile, "CENTER", 0, 0.5 * p)
        else
            button.sqTileIcon:SetPoint("CENTER", tile, "CENTER", 0, 0)
        end
    end
    if isFriends and button.FriendCount then
        local fc = button.FriendCount
        fc:SetDrawLayer("OVERLAY", 7)
        if ns.Media and ns.Media.Resolve then
            fc:SetFont(ns.Media:Resolve("font", skin and skin.ChatSetting and skin:ChatSetting("tabFont") or "Bui Homizio"), 7.0, "OUTLINE")
        end
        fc:SetTextColor(1, 0.96, 0.84, 1)
        if not fc.sqCountPinned then
            fc.sqCountPinned = true
            hooksecurefunc(fc, "SetPoint", function(self)
                if self.sqPinning or not button.sqHeaderTile then return end
                self.sqPinning = true
                self:ClearAllPoints()
                self:SetPoint("BOTTOMRIGHT", button.sqHeaderTile, "BOTTOMRIGHT", -1, 0.5)
                self.sqPinning = nil
            end)
        end
        fc.sqPinning = true
        fc:ClearAllPoints()
        fc:SetPoint("BOTTOMRIGHT", tile, "BOTTOMRIGHT", -1, 0.5)
        fc.sqPinning = nil
    end
end

-- The micro menu lives in the chat header strip, flush against the panel's
-- inner right rim with Friends as its last cell. Every header icon (Voice,
-- Roleplay, Reader, micro buttons, and Friends) shares one uniform forged-gold
-- square tile and gold-seamed cell geometry at scale 1.
function Bars:LayoutMicroMenu()
    if combatLocked(MicroMenuContainer, MicroMenu, QuickJoinToastButton) then self.pending = true; return end
    local skin = ns.DarkSkin
    local panel, strip = skin and skin.chatPanel, skin and skin.chatIconStrip
    if self.menuLayout or not panel or not strip or not strip:GetRight() or not MicroMenu then return end
    -- DynamicCam temporarily owns parentage while hiding the UI.
    if MicroMenuContainer.ludius_parentBeforeFadeOut then self.pending = true; return end
    self.menuLayout = true
    -- Vehicle and pet-battle bars borrow the menu (OverrideMicroMenuPosition);
    -- it stays in the chat header, inside its native container.
    if MicroMenu:GetParent() ~= MicroMenuContainer then MicroMenu:SetParent(MicroMenuContainer) end
    local friends = QuickJoinToastButton
    if friends and not (friends:GetParent() == panel and friends:IsShown()) then friends = nil end
    if MicroMenuContainer:GetParent() ~= panel then MicroMenuContainer:SetParent(panel) end
    scale(MicroMenuContainer, 1)
    scale(MicroMenu, 1)
    local strata, level = "LOW", panel:GetFrameLevel() + 8
    MicroMenuContainer:SetFrameStrata(strata); MicroMenuContainer:SetFrameLevel(level)
    MicroMenu:SetFrameStrata(strata); MicroMenu:SetFrameLevel(level + 1)
    local buttons = {}
    for _, info in ipairs(MicroMenu:GenerateButtonInfos()) do
        local button = info.button
        if button then
            if shouldShowMicro(info) then
                buttons[#buttons + 1] = button
                button:Show()
                scale(button, 1)
                button:SetFrameStrata(strata); button:SetFrameLevel(level + 2)
                observeHover(button)
            else
                button:Hide()
            end
        end
    end
    -- Room between the left chat tabs and the panel's inner right rim, in panel units.
    local unit = panel:GetEffectiveScale()
    local leftRight = panel:GetLeft() * unit
    local function reach(frame)
        if frame and frame:IsShown() and frame:GetRight() then
            leftRight = math.max(leftRight, frame:GetRight() * frame:GetEffectiveScale())
        end
    end
    for _, chat in ipairs(GeneralDockManager and GeneralDockManager.DOCKED_CHAT_FRAMES or {}) do
        reach(_G[chat:GetName() .. "Tab"])
    end
    if GeneralDockManager and GeneralDockManager.overflowButton and GeneralDockManager.overflowButton:IsShown() then
        reach(GeneralDockManager.overflowButton)
    end
    local extraButtons = {}
    local voice = ChatFrameChannelButton
    if voice and voice:GetParent() == panel and voice:IsShown() and not voice.squancherVoiceHidden then
        extraButtons[#extraButtons + 1] = voice
    end
    for _, extra in ipairs({ _G.SquanchOnRoleplayChatButton, _G.SquanchOnReaderChatButton }) do
        if extra and extra:GetParent() == panel and extra:IsShown() then
            extraButtons[#extraButtons + 1] = extra
        end
    end
    local header = strip:GetHeight()
    if not header or header < 1 then header = 16 end
    local MARGIN = 1 -- screen pixels of space around each tile inside its cell
    local px = PixelUtil.GetPixelToUIUnitFactor() / unit
    local seam = 2 * px
    -- Fill the entire remaining header bar snugly from the last chat tab's right
    -- seam flush to the panel's right rim (overlap by 1 seam so the junction with
    -- the last tab's right edge stays a single crisp 2px gold seam, zero gap!).
    local cellCount = #extraButtons + #buttons + (friends and 1 or 0)
    local spanUnits = (strip:GetRight() * strip:GetEffectiveScale() - leftRight) / unit + seam
    local spanPx = math.max(cellCount * (10 + 2 * MARGIN + 2), math.floor(spanUnits / px + 0.5))
    local baseCellPx = cellCount > 0 and math.floor(spanPx / cellCount) or 24
    local remPx = cellCount > 0 and (spanPx - baseCellPx * cellCount) or 0
    -- Distribute any remainder pixels evenly across the strip (1px difference max)
    -- so total cell width matches spanPx to the exact physical pixel.
    local allCellWidths = {}
    local err = 0
    for i = 1, cellCount do
        local wPx = baseCellPx
        err = err + remPx
        if err >= cellCount then
            wPx = wPx + 1
            err = err - cellCount
        end
        allCellWidths[i] = wPx * px
    end
    local artHeight = math.max(8 * px, header - (2 * MARGIN + 1) * px)

    local x, cells = 0, {}
    local microStart = #extraButtons
    for index, button in ipairs(buttons) do
        local w = allCellWidths[microStart + index] or (baseCellPx * px)
        local artW = math.max(4 * px, w - seam - 2 * MARGIN * px)
        button:SetSize(w, header)
        point(button, "LEFT", MicroMenu, "LEFT", x, 0)
        applyUniformTile(button, skin, artW, artHeight, seam, px)
        cells[index] = w
        x = x + w
    end
    MicroMenu:SetSize(math.max(1, x), header)
    MicroMenuContainer:SetSize(math.max(1, x), header)
    point(MicroMenu, "CENTER", MicroMenuContainer, "CENTER")

    -- Cell widths in panel units, from the right rim leftward.
    local widths = {}
    if friends then
        local fw = allCellWidths[cellCount] or (baseCellPx * px)
        local artW = math.max(4 * px, fw - seam - 2 * MARGIN * px)
        skin:PinChatFriends(fw, header, 1, 0, 0)
        friends:SetFrameStrata(strata)
        friends:SetFrameLevel(level + 2)
        applyUniformTile(friends, skin, artW, artHeight, seam, px)
        widths[1] = fw
    end
    point(MicroMenuContainer, "RIGHT", strip, "RIGHT", -(widths[1] or 0), 0)
    for index = #cells, 1, -1 do widths[#widths + 1] = cells[index] end
    if #extraButtons > 0 then
        local rightEdge = (widths[1] or 0) + x
        for index = #extraButtons, 1, -1 do
            local extra = extraButtons[index]
            local ew = allCellWidths[index] or (baseCellPx * px)
            local artW = math.max(4 * px, ew - seam - 2 * MARGIN * px)
            scale(extra, 1)
            extra:SetFrameStrata(strata)
            extra:SetFrameLevel(level + 2)
            extra:SetSize(ew, header)
            extra:ClearAllPoints()
            extra:SetPoint("RIGHT", strip, "RIGHT", -rightEdge, 0)
            if type(extra.ApplyStripMetrics) == "function" then
                extra:ApplyStripMetrics(artW, artHeight, seam, MARGIN * px, px)
            else
                applyUniformTile(extra, skin, artW, artHeight, seam, px)
            end
            widths[#widths + 1] = ew
            rightEdge = rightEdge + ew
        end
    end
    skin:FitChatIconStrip(widths)
    for _, key in ipairs({"BorderArt", "BackgroundArt"}) do if MicroMenu[key] then MicroMenu[key]:SetAlpha(0) end end
    self.menuLayout = false
    if skin.BarControls then skin:BarControls() end
end

function Bars:QueueMicroMenu()
    if self.menuQueued then return end
    self.menuQueued = true
    C_Timer.After(0, function() self.menuQueued = nil; self:LayoutMicroMenu() end)
end

function Bars:LayoutBags()
    if InCombatLockdown() then self.pending = true; return end
    if self.bagLayout or not BagsBar then return end
    self.bagLayout = true
    local buttons = {}
    if CharacterReagentBag0Slot then buttons[#buttons + 1] = CharacterReagentBag0Slot end
    for slot = NUM_BAG_SLOTS - 1, 0, -1 do
        local button = _G["CharacterBag" .. slot .. "Slot"]
        if button then buttons[#buttons + 1] = button end
    end
    buttons[#buttons + 1] = MainMenuBarBackpackButton
    ns.MinimapPanel:LayoutBags(buttons)
    for _, button in ipairs(buttons) do
        button:Show()
        skin(button, "bag", BagsBar)
        observeHover(button)
    end
    if BagBarExpandToggle then BagBarExpandToggle:Hide() end
    if KeyRingButton then KeyRingButton:Hide() end
    self.bagLayout = false
    if ns.DarkSkin and ns.DarkSkin.BarControls then ns.DarkSkin:BarControls() end
end

function Bars:LayoutCastAndExtras()
    if InCombatLockdown() then self.pending = true; return end
    local ownCast = ns.CastBars and ns.CastBars:OwnsBlizzardPlayer()
    local cast = PlayerCastingBarFrame or CastingBarFrame
    if cast and not ownCast then
        scale(cast, 0.75)
        point(cast, "BOTTOM", UIParent, "BOTTOM", 0, 147.1999816894531)
        cast:SetSize(300, 20)
    end
    local leave = MainMenuBarVehicleLeaveButton
    if leave then
        leave:SetParent(UIParent)
        scale(leave, 1)
        point(leave, "BOTTOMRIGHT", UIParent, "BOTTOM", -441.5999526977539, 88.00006866455078)
    end
    local extra = ExtraAbilityContainer or ExtraActionBarFrame
    if extra then point(extra, "TOP", UIParent, "CENTER", -3.1998291015625, -74.39997863769531) end
    if ns.LayoutTargets then
        if ownCast then
            ns.CastBars:ApplyLayout()
        else
            ns.LayoutTargets:ApplyScale("cast_bar", cast)
        end
        ns.LayoutTargets:ApplyScale("vehicle_leave", leave)
        ns.LayoutTargets:ApplyScale("extra_action", extra)
    end
end

function Bars:Apply()
    if InCombatLockdown() then self.pending = true; return end
    for _, config in ipairs(layout) do
        local frame = _G[config.name]
        if frame and frame.actionButtons then self:LayoutActionBar(frame, config) end
    end
    self:LayoutMicroMenu()
    self:LayoutBags()
    self:GroupBorders()
    self:LayoutCastAndExtras()
    -- The imported XP bar was 1x1 at scale0.5, with no labels. Keep it invisible.
    if StatusTrackingBarManager then StatusTrackingBarManager:SetAlpha(0); StatusTrackingBarManager:EnableMouse(false) end
    self.pending = false
    self:RefreshOpacity(true)
end

-- Persist a copied DTO only. Never call manager Lua movement/save helpers:
-- their writes would taint the metadata read by secure combat positioning.
local nativeLayoutRevision = 1
local ownedBarNames = { "MainActionBar", "MultiBarRight", "MultiBarLeft", "MultiBarBottomRight" }
function Bars:MigrateNativeLayout()
    if InCombatLockdown() or self.nativeLayoutSaving or not ns.db then return end
    local migration = ns.db.nativeBarLayoutMigration
    if migration and migration.revision == nativeLayoutRevision then return end
    if not C_EditMode or not C_EditMode.GetLayouts or not C_EditMode.SaveLayouts then return end
    local original = C_EditMode.GetLayouts()
    local presetCount = Enum.EditModePresetLayoutsMeta.NumValues
    local managerLayouts = EditModeManagerFrame and EditModeManagerFrame.layoutInfo and EditModeManagerFrame.layoutInfo.layouts
    if not original or not original.layouts or not original.activeLayout or not managerLayouts then return end
    if migration and migration.submitted then
        local saved = original.layouts[migration.targetIndex - presetCount]
        local matches = original.activeLayout == migration.targetIndex and saved and saved.systems
        for _, expected in ipairs(migration.systems) do
            local found
            for _, info in ipairs(saved and saved.systems or {}) do
                if info.system == expected.system and info.systemIndex == expected.systemIndex then
                    local a, b = info.anchorInfo, expected.anchorInfo
                    found = not info.isInDefaultPosition and a and a.point == b.point and a.relativeTo == b.relativeTo
                        and a.relativePoint == b.relativePoint and math.abs(a.offsetX-b.offsetX)<0.1 and math.abs(a.offsetY-b.offsetY)<0.1
                    break
                end
            end
            matches = matches and found
        end
        -- The live native reload must also own the false flags before holders activate.
        for _, name in ipairs(ownedBarNames) do
            local frame = _G[name]
            matches = matches and frame and frame.systemInfo and not frame.systemInfo.isInDefaultPosition
                and issecurevariable(frame.systemInfo, "isInDefaultPosition")
        end
        if matches then
            migration.revision=nativeLayoutRevision; migration.status="verified"; migration.error=nil
            return
        end
        if migration.schema == 2 then
            migration.status="not_applied"
            migration.error="Native layout readback did not match; scale holders remain disabled."
            return
        end
        -- One bounded schema amendment for the old compact-only submission.
        -- Reuse its exact target/anchors/backup, never append a duplicate layout.
        if not saved then migration.error="Original migration target is missing."; return end
    elseif migration and migration.error then return end
    local dto = CopyTable(original)
    local index = migration and migration.targetIndex - presetCount or dto.activeLayout - presetCount
    local selected = dto.layouts[index]
    local added = not migration and index <= 0
    if added then
        local preset = managerLayouts[dto.activeLayout]
        if not preset or preset.layoutType ~= Enum.EditModeLayoutType.Preset then return end
        selected = CopyTable(preset)
        local count = 0
        for _, info in ipairs(dto.layouts) do if info.layoutType == Enum.EditModeLayoutType.Character then count=count+1 end end
        if count >= Constants.EditModeConsts.EditModeMaxLayoutsPerType then return end
        selected.layoutType=Enum.EditModeLayoutType.Character; selected.layoutName="Squancher Native Bars"
        dto.layouts[#dto.layouts+1]=selected; index=#dto.layouts
    end
    if not selected or not selected.systems then return end
    local expected = migration and migration.systems or {}
    for i, name in ipairs(ownedBarNames) do
        local frame = _G[name]
        if not frame or frame.ludius_parentBeforeFadeOut then return end
        local system
        for _, info in ipairs(selected.systems) do
            if info.system == frame.system and info.systemIndex == frame.systemIndex then system=info; break end
        end
        if not system then return end
        if not migration then
            local left, bottom, width, height = frame:GetRect()
            if not left or not bottom or not width or not height then return end
            -- Side bars will use holder scale + native local 1 after verification.
            local localScale = (frame == MultiBarRight or frame == MultiBarLeft) and 1 or frame:GetScale()
            expected[i] = {system=system.system,systemIndex=system.systemIndex,anchorInfo={point="TOPLEFT",
                relativeTo="UIParent",relativePoint="BOTTOMLEFT",offsetX=left*localScale,offsetY=(bottom+height)*localScale}}
        end
        system.anchorInfo=CopyTable(expected[i].anchorInfo)
        system.anchorInfo2=nil; system.isInDefaultPosition=false
    end
    -- Ordinary native SaveLayouts passes preset slots followed by saved slots.
    -- Match that full indexed payload, preserving each preset without editing it.
    local savedLayouts=dto.layouts; dto.layouts={}
    for i=1,presetCount do
        local preset=managerLayouts[i]
        if not preset or preset.layoutType~=Enum.EditModeLayoutType.Preset then return end
        dto.layouts[i]=CopyTable(preset)
    end
    for _, saved in ipairs(savedLayouts) do dto.layouts[#dto.layouts+1]=saved end
    local targetIndex=index+presetCount
    migration=migration or {backup=CopyTable(original),targetIndex=targetIndex,systems=expected}
    migration.schema=2; migration.submitted=true; migration.status="submitted"; migration.error=nil
    ns.db.nativeBarLayoutMigration=migration
    self.nativeLayoutSaving=true
    local ok,err=pcall(function()
        C_EditMode.SaveLayouts(dto)
        if added then
            C_EditMode.OnLayoutAdded(targetIndex,true,false)
        else
            -- Saving alone need not reload an already active layout. Use native
            -- selection events to reload it, without invoking manager Lua methods.
            if original.activeLayout==targetIndex then C_EditMode.SetActiveLayout(1) end
            C_EditMode.SetActiveLayout(targetIndex)
        end
    end)
    self.nativeLayoutSaving=nil
    if not ok then
        migration.error=tostring(err); migration.status="failed"
        pcall(C_EditMode.SetActiveLayout,original.activeLayout)
    end
end

function Bars:Initialize()
    if self.ready then return end
    -- Initialization must be atomic with respect to combat: no hooks, settings,
    -- frame references or protected attributes are installed while combat-locked.
    if InCombatLockdown() then self.initializationPending = true; return end
    self.initializationPending = nil
    -- Fail closed if a bar replacement remains enabled; never compete for buttons.
    if Dominos or ElvUI and ElvUI[1] and ElvUI[1].private and ElvUI[1].private.actionbar and ElvUI[1].private.actionbar.enable then
        self.blocked = "Disable Dominos/ElvUI action bars before loading Squancher native bars."
        return
    end
    if not MainActionBar or not MainActionBar.actionButtons then self.blocked = "Forever native action bars not loaded"; return end
    for _, config in ipairs(layout) do
        local frame = _G[config.name]
        if frame and frame.actionButtons then
            if config.fade then self.frames[frame] = config; observeHover(frame) end
            hooksecurefunc(frame, "UpdateGridLayout", function() self:LayoutActionBar(frame, config) end)
            hooksecurefunc(frame, "Layout", function() self:LayoutActionBar(frame, config) end)
            hooksecurefunc(frame, "UpdateShownButtons", function() self:LayoutActionBar(frame, config) end)
            if frame.ApplySystemAnchor then hooksecurefunc(frame, "ApplySystemAnchor", function() self:LayoutActionBar(frame, config) end) end
        end
    end
    -- Native manager layout is a later writer than ApplySystemAnchor: it can
    -- restore local scale1 and default bottom/right anchors after our first apply.
    -- Post-hook that event boundary, without changing its native state tables.
    if EditModeManagerFrame then
        -- These are the actual writers. UpdateActionBarPositions, manager events
        -- and OverrideActionBar also call them without UpdateActionBarLayout.
        for _, method in ipairs({ "UpdateBottomActionBarPositions", "UpdateRightActionBarPositions" }) do
            if EditModeManagerFrame[method] then
                hooksecurefunc(EditModeManagerFrame, method, function()
                    if self.layingOut then return end
                    for _, config in ipairs(layout) do
                        local frame = _G[config.name]
                        if frame and frame.actionButtons then self:LayoutActionBar(frame, config) end
                    end
                end)
            end
        end
    end
    if BagsBar then
        self.frames[BagsBar] = { fade = 0.5 }
        hooksecurefunc(BagsBar, "Layout", function() self:LayoutBags() end)
        if BagsBar.ApplySystemAnchor then
            hooksecurefunc(BagsBar,"ApplySystemAnchor",function() self:LayoutBags() end)
        end
        -- Native OnLoad captures the original Layout callback before our
        -- method hook. Its late SetSize includes the hidden keyring and can
        -- overwrite the fitted row. Reflow once after that layout completes.
        BagsBar:HookScript("OnSizeChanged",function()
            if self.bagLayout or self.bagReflowQueued then return end
            self.bagReflowQueued=true
            C_Timer.After(0,function()
                self.bagReflowQueued=nil
                self:LayoutBags()
            end)
        end)
        observeHover(BagsBar)
    end
    if MicroMenuContainer and MicroMenu then
        self.frames[MicroMenuContainer] = { fade = 0.9 }
        hooksecurefunc(MicroMenu, "Layout", function() self:LayoutMicroMenu() end)
        hooksecurefunc(MicroMenu, "ResetMicroMenuPosition", function() self:LayoutMicroMenu() end)
        hooksecurefunc(MicroMenu, "OverrideMicroMenuPosition", function() self:LayoutMicroMenu() end)
        hooksecurefunc(MicroMenuContainer, "Layout", function() self:LayoutMicroMenu() end)
        if MicroMenuContainer.ApplySystemAnchor then hooksecurefunc(MicroMenuContainer, "ApplySystemAnchor", function() self:LayoutMicroMenu() end) end
        if MicroMenu.UpdateScale then hooksecurefunc(MicroMenu, "UpdateScale", function() self:LayoutMicroMenu() end) end
        observeHover(MicroMenuContainer)
        -- The game menu button's latency bar rides the header's bottom rim; the
        -- button's tooltip still reports latency.
        local latency = MainMenuMicroButton and MainMenuMicroButton.MainMenuBarPerformanceBar or MainMenuBarPerformanceBar
        if latency then
            latency:Hide()
            hooksecurefunc(latency, "Show", latency.Hide)
        end
        -- Chat geometry and tab changes move the room this row may use.
        if ns.DarkSkin then
            hooksecurefunc(ns.DarkSkin, "LayoutChat", function() self:QueueMicroMenu() end)
            hooksecurefunc(ns.DarkSkin, "AlignChatTabs", function() self:QueueMicroMenu() end)
        end
    end
    for _, frame in ipairs({ PlayerCastingBarFrame or CastingBarFrame, MainMenuBarVehicleLeaveButton, ExtraAbilityContainer or ExtraActionBarFrame }) do
        if frame and frame.ApplySystemAnchor then hooksecurefunc(frame, "ApplySystemAnchor", function() self:LayoutCastAndExtras() end) end
    end
    -- Keep the saved native bar-visibility choices. Settings.SetValue dispatches
    -- ActionBarController's MultiActionBar_Update callback in addon context,
    -- tainting native snap metadata later read by protected combat positioning.
    -- Native initialization/events apply those choices without an addon callback.
    self:Apply()
    -- Use a restricted controller for permanent show-empty and right-click
    -- attributes. Do not write native Lua visibility/count/grid fields: those
    -- values are later read by protected Blizzard SetShown branches in combat.
    self.secure = CreateFrame("Frame", nil, UIParent, "SecureHandlerBaseTemplate")
    for _, config in ipairs(layout) do
        local frame = _G[config.name]
        if frame and frame.actionButtons and not config.stance and not config.pet then
            for _, button in ipairs(frame.actionButtons) do
                self.secure:SetFrameRef("button", button)
                self.secure:Execute([[
                    local target = self:GetFrameRef("button")
                    local grid = target:GetAttribute("showgrid") or 0
                    if grid % 64 < 32 then grid = grid + 32 end
                    target:SetAttribute("showgrid", grid)
                    target:SetAttribute("*unit2", "player")
                ]])
            end
        end
    end
    -- Native events and the secure attribute handlers own visibility updates.
    -- Calling UpdateShownButtons/MultiActionBar_Update here taints their cached
    -- native visibility tables before later protected combat/target updates.
    self:Apply()
    self.ready = true
    self:MigrateNativeLayout()
end

local events = CreateFrame("Frame")
events:RegisterEvent("PLAYER_LOGIN")
events:RegisterEvent("PLAYER_REGEN_ENABLED")
events:RegisterEvent("PLAYER_REGEN_DISABLED")
events:RegisterEvent("MODIFIER_STATE_CHANGED")
events:RegisterEvent("PLAYER_ENTERING_WORLD")
events:RegisterEvent("EDIT_MODE_LAYOUTS_UPDATED")
events:SetScript("OnEvent", function(_, event)
    if event == "EDIT_MODE_LAYOUTS_UPDATED" then
        C_Timer.After(0, function()
            if Bars.ready then
                Bars:MigrateNativeLayout()
                if InCombatLockdown() then Bars.pending=true else Bars:Apply() end
            end
        end)
    elseif event == "PLAYER_LOGIN" then C_Timer.After(0, function() Bars:Initialize() end)
    elseif event == "PLAYER_REGEN_ENABLED" and Bars.initializationPending then Bars:Initialize()
    elseif Bars.ready then
        if event == "PLAYER_REGEN_ENABLED" and Bars.pending or event == "PLAYER_ENTERING_WORLD" then Bars:Apply() end
        if event == "PLAYER_REGEN_ENABLED" or event == "PLAYER_ENTERING_WORLD" then Bars:MigrateNativeLayout() end
        Bars:RefreshOpacity()
    end
end)
