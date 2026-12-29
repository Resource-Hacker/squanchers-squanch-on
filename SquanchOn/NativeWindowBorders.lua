-- SPDX-License-Identifier: MIT
-- Original Squancher presentation: one shared border, native window contents.
local _, ns = ...
local events = CreateFrame("Frame")
local hooked = {}
local pending = false
local scheduled = false
local windows = {
    "CharacterFrame", "MerchantFrame", "GossipFrame", "QuestFrame",
    "PlayerSpellsFrame", "FriendsFrame", "WorldMapFrame", "BankFrame",
    "TradeFrame", "ItemTextFrame", "LootFrame", "ContainerFrameCombinedBags",
    "SettingsPanel", "AddonList", "MacroFrame", "MailFrame", "ProfessionsFrame",
    "CollectionsJournal", "PVEFrame", "AchievementFrame", "DressUpFrame",
    "ChannelFrame", "InspectFrame", "PetStableFrame", "StableFrame", "QuestLogFrame",
    -- Optional Forever windows stay lazy: absent globals are never created.
    "AuctionHouseFrame", "ClassTrainerFrame", "GuildBankFrame", "CalendarFrame",
    "TaxiFrame", "FlightMapFrame", "HelpFrame", "KeyBindingFrame", "ReadyCheckFrame",
    "DeathRecapFrame", "QuestLogPopupDetailFrame", "OpenMailFrame",
    "ProfessionsBookFrame",
    "ItemSocketingFrame", "ItemUpgradeFrame", "TabardFrame", "PetitionFrame",
    "GuildRegistrarFrame", "PVPUIFrame", "CommunitiesFrame", "ColorPickerFrame",
    "TimeManagerFrame", "LFGDungeonReadyDialog", "StaticPopup1", "StaticPopup2",
    "StaticPopup3", "StaticPopup4",
    "LFGParentFrame", "SocialUIFrame", "LegacySystemFrame", "EncounterJournal",
    -- Independent popup/window definitions in the selected Camelot client.
    "MacroPopupFrame", "ClassTalentLoadoutCreateDialog",
    "ClassTalentLoadoutEditDialog", "ClassTalentLoadoutImportDialog",
    "HeroTalentsSelectionDialog", "CalendarViewHolidayFrame",
    "CalendarViewRaidFrame", "CalendarViewEventFrame",
    "CalendarCreateEventFrame", "CalendarEventPickerFrame",
    "CalendarMassInviteFrame", "CalendarTexturePickerFrame",
    "CooldownViewerSettings", "CooldownViewerImportLayoutDialog",
    "CooldownViewerLayoutDialog", "DamageMeter",
    "ItemInteractionFrame", "PVPMatchResults",
    "PVPMatchScoreboard", "InspectRecipeFrame",
    "SideDressUpFrame", "BankCleanUpConfirmationPopup",
    "CurrencyTransferMenu", "CurrencyTransferLog",
    "GuildBankPopupFrame", "ChatConfigFrame",
    "ClickBindingFrame", "RaidInfoFrame",
    "RolePollPopup", "LFGInvitePopup",
    "PVPReadyDialog",
    -- Additional ordinary Camelot windows/modal dialogs (source-confirmed).
    "AddFriendFrame", "BattleNetInviteFrame",
    "FriendsFriendsFrame", "AddonDialog",
    "CreateChannelPopup", "CommunitiesAvatarPickerDialog",
    "CommunitiesSettingsDialog", "CommunitiesTicketManagerDialog",
    "CommunitiesGuildTextEditFrame", "CommunitiesGuildLogFrame",
    "CommunitiesGuildNewsFiltersFrame", "GuildControlUI",
    "GuildRenameFrame", "GuildInviteFrame",
    "ReportFrame", "ReportCheatingDialog",
    "TransmogFrame", "WardrobeCustomSetEditFrame",
    "EditModeManagerFrame", "EditModeLayoutDialog",
    "EditModeImportLayoutDialog", "EditModeUnsavedChangesDialog",
    "EditModeSystemSettingsDialog", "TutorialFrame",
    "GuideFrame", "BasicMessageDialog",
    "StackSplitFrame", "OpacityFrame",
    "QuickJoinRoleSelectionFrame", "GroupLootHistoryFrame",
    "ModelPreviewFrame", "SubscriptionInterstitialFrame",
}
local equipment = {
    "Head", "Neck", "Shoulder", "Back", "Chest", "Shirt", "Tabard", "Wrist",
    "Hands", "Waist", "Legs", "Feet", "Finger0", "Finger1", "Trinket0", "Trinket1",
    "MainHand", "SecondaryHand", "Ranged", "Ammo",
}
local edges = {
    "TopLeftCorner", "TopRightCorner", "BottomLeftCorner", "BottomRightCorner",
    "TopEdge", "BottomEdge", "LeftEdge", "RightEdge",
}
local nineSliceHooked = false

local function isCharDocked(frame)
    return ns.CharacterDock ~= nil and (
        frame == CharacterFrame or frame == ProfessionsFrame or frame == ProfessionsBookFrame
        or frame == TradeSkillFrame or frame == CraftFrame
        or frame == PlayerSpellsFrame or frame == SpellBookFrame
    )
end

local function hideNativeEdges(owner)
    local slice = owner and owner.NineSlice
    if not slice then return end
    local skin = ns.DarkSkin
    local hold = isCharDocked(owner) and skin and type(skin.HoldInvisible) == "function"
    -- NineSlice can also own a Center/background. Suppress ONLY its rim.
    for _, key in ipairs(edges) do
        local texture = slice[key]
        if texture then
            texture:SetAlpha(0)
            if hold then
                skin:HoldInvisible(texture)
            end
        end
    end
    if hold and not nineSliceHooked and _G.NineSliceUtil and type(_G.NineSliceUtil.ApplyLayout) == "function" then
        nineSliceHooked = true
        hooksecurefunc(_G.NineSliceUtil, "ApplyLayout", function(container)
            local parent = container and container.GetParent and container:GetParent()
            if parent and isCharDocked(parent) then
                hideNativeEdges(parent)
            end
        end)
    end
end

-- Suppress native Camelot gear-slot frames so Studio 3D RawSlotBorder owns the bezel cleanly.
local function hideNativeGearRim(owner)
    if not owner or not owner.GetRegions then return end
    for _, region in ipairs({ owner:GetRegions() }) do
        local atlas = region.GetAtlas and region:GetAtlas()
        if atlas == "UI-Character-Info-GearSlot" or atlas == "UI-Character-Info-GearSlotSmall" then
            region:SetAlpha(0)
            if region.Hide then region:Hide() end
        end
    end
end

-- These exact native 64px empty-slot glyphs have a baked silver perimeter.
local emptySlotIcons = {
    [136512]=true,[136513]=true,[136514]=true,[136515]=true,[136516]=true,
    [136517]=true,[136518]=true,[136519]=true,[136520]=true,[136524]=true,
    [136525]=true,[136526]=true,[136527]=true,[136528]=true,[136529]=true,[136530]=true,
}
local equipSlotStates = setmetatable({}, { __mode = "k" })
local equipSlotThemeHooked = false

local function refreshEquipSlotLook(skin, button, state)
    if not (skin and button and state and state.icon) then return end
    local icon = state.icon
    local isStudio = skin.isStudio == true
    local id = button:GetID()
    local isAmmo = button == _G.CharacterAmmoSlot
    local empty = (id and id > 0 and not GetInventoryItemID("player", id))
        or (isAmmo and not GetInventoryItemID("player", 0))

    -- Reapply icon TexCoord crop (0.07..0.93 on Studio matching ActionButtonBorders; native empty crop otherwise)
    if not state.busy then
        state.busy = true
        if isStudio then
            icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
        elseif empty and emptySlotIcons[icon:GetTexture()] then
            icon:SetTexCoord(0.0625, 0.9375, 0.0625, 0.9375)
        else
            icon:SetTexCoord(unpack(state.coords))
        end
        state.busy = false
    end

    -- Update inner icon rim (matte-black Studio collar vs desaturated UI-Quickslot2 on non-Studio)
    local rim = state.iconRim
    if rim then
        if isStudio and skin.ESPRESSO_ICON_RIM then
            rim:SetTexture(skin.ESPRESSO_ICON_RIM)
            rim:SetTexCoord(0, 1, 0, 1)
            rim:SetDesaturated(false)
            rim:SetVertexColor(1, 1, 1, 0.98)
            rim:ClearAllPoints()
            rim:SetPoint("TOPLEFT", icon, "TOPLEFT", -0.5, 0.5)
            rim:SetPoint("BOTTOMRIGHT", icon, "BOTTOMRIGHT", 0.5, -0.5)
            rim:SetShown(icon:IsShown())
        else
            rim:SetTexture([[Interface\Buttons\UI-Quickslot2]])
            rim:SetTexCoord(0, 1, 0, 1)
            rim:SetDesaturated(true)
            local c = skin.innerBorderColor or { 0.85, 0.68, 0.35, 1 }
            rim:SetVertexColor(c[1], c[2], c[3], c[4] or 1)
            local iw = icon:GetWidth()
            if not iw or iw <= 0 then iw = button:GetWidth() or 37 end
            rim:ClearAllPoints()
            rim:SetPoint("CENTER", icon, "CENTER")
            rim:SetSize(iw * 64 / 37, iw * 64 / 37)
            rim:SetShown(icon:IsShown())
        end
    end

    if InCombatLockdown() then return end

    local w = button:GetWidth() or 37
    local pixel = (PixelUtil and PixelUtil.GetPixelToUIUnitFactor and button:GetEffectiveScale() > 0)
        and (PixelUtil.GetPixelToUIUnitFactor() / button:GetEffectiveScale()) or 0
    icon:ClearAllPoints()
    if isStudio then
        -- Match ActionButtonBorders Studio collar inset (34.92/37 -> 1.04u on 37u standard, 0.76u on 27u Ammo)
        local inset = math.max(0, w * (1.04 / 37) - pixel * 0.5)
        icon:SetPoint("TOPLEFT", button, "TOPLEFT", inset, -inset)
        icon:SetPoint("BOTTOMRIGHT", button, "BOTTOMRIGHT", -inset, inset)
    else
        icon:SetAllPoints(button)
    end
    icon:SetDrawLayer("ARTWORK", -1)

    for _, overlay in ipairs({
        button.IconBorder, button.IconOverlay, button.IconOverlay2,
        button.searchOverlay, button.ItemContextOverlay, button.Cooldown,
    }) do
        if overlay and overlay.ClearAllPoints then
            overlay:ClearAllPoints()
            overlay:SetAllPoints(icon)
        end
    end
    local pushed = button.GetPushedTexture and button:GetPushedTexture()
    if pushed then pushed:ClearAllPoints(); pushed:SetAllPoints(icon) end
    local hi = button.GetHighlightTexture and button:GetHighlightTexture()
    if hi then hi:ClearAllPoints(); hi:SetAllPoints(icon) end

    if button.Count and button.Count.SetDrawLayer then
        button.Count:SetDrawLayer("OVERLAY", 6)
    end
    skin:RawSlotBorder(button, button, 1, {
        sizeScale = 43 / 37,
        outerBlackInStrata = true,
        outerBlackLevelOffset = 5,
    })
end

local function styleEquipmentSlot(skin, button)
    if not (skin and button) then return end
    local icon = button.icon or button.Icon
    if not icon then return end
    hideNativeGearRim(button.BorderFrame)
    hideNativeGearRim(button)
    local normal = button.GetNormalTexture and button:GetNormalTexture()
    if normal then normal:SetAlpha(0); normal:Hide() end

    local state = equipSlotStates[button]
    if not state then
        state = { icon = icon, coords = { icon:GetTexCoord() } }
        local rim = button:CreateTexture(nil, "ARTWORK", nil, 0)
        rim:SetSnapToPixelGrid(false); rim:SetTexelSnappingBias(0)
        state.iconRim = rim
        equipSlotStates[button] = state

        local function reapply()
            refreshEquipSlotLook(ns.DarkSkin, button, state)
        end
        hooksecurefunc(icon, "SetTexCoord", function(_, ...)
            if state.busy then return end
            state.coords = { ... }
            reapply()
        end)
        hooksecurefunc(icon, "SetTexture", reapply)
        if button.SetNormalTexture then
            hooksecurefunc(button, "SetNormalTexture", function(b)
                local nt = b:GetNormalTexture()
                if nt then nt:SetAlpha(0); nt:Hide() end
            end)
        end
        if button.SetNormalAtlas then
            hooksecurefunc(button, "SetNormalAtlas", function(b)
                local nt = b:GetNormalTexture()
                if nt then nt:SetAlpha(0); nt:Hide() end
            end)
        end
        if not equipSlotThemeHooked and skin.OnTheme then
            equipSlotThemeHooked = true
            skin:OnTheme(function()
                for b, st in pairs(equipSlotStates) do
                    refreshEquipSlotLook(ns.DarkSkin, b, st)
                end
            end)
        end
    end
    refreshEquipSlotLook(skin, button, state)
end

local function styleCharacterTabs(skin, frame)
    local tabs = frame.ModeTabs and frame.ModeTabs.Tabs
    if not tabs then return end
    for _, tab in ipairs(tabs) do
        tab.squancherCleanSideTab = true
        -- The native artwork follows the icon mask's angled corners. Tint that
        -- single contoured rim; a rectangular Dialog overlay cannot fit it.
        for _, key in ipairs({ "Background", "SelectedTexture", "TabGlow", "HighlightTexture" }) do
            if tab[key] then skin:TintChrome(tab[key]) end
        end
    end
end

local portraitPlates = setmetatable({}, {__mode = "k"})
local lootFills = setmetatable({}, {__mode = "k"})
local function styleLootWindow(skin, frame, border)
    -- Forever LootFrame uses ScrollingFlatPanelTemplate: Bg is a decorative
    -- FlatPanelBackgroundTemplate FRAME, rather than the usual Bg texture.
    -- Its four native background regions otherwise stack behind our fill.
    -- Its title wears the shared title plate like every titled window.
    if frame.Bg then frame.Bg:SetAlpha(0) end
    if frame.NineSlice and frame.NineSlice.Center then frame.NineSlice.Center:SetAlpha(0) end
    local fill = lootFills[frame]
    if not fill then
        fill = frame:CreateTexture(nil, "BACKGROUND", nil, -8)
        lootFills[frame] = fill
    end
    skin:StylePanelBackground(fill, border)
end

local function fitWindowPortrait(frame)
    if isCharDocked(frame) then
        hideNativeEdges(frame)
        local container = frame and frame.PortraitContainer
        if container then
            container:SetAlpha(0)
            if InCombatLockdown() then
                pending = true
            else
                container:Hide()
            end
        end
        return
    end
    if InCombatLockdown() then pending = true; return end
    local container = frame and frame.PortraitContainer
    if not container then return end
    local portrait = container.portrait
    if not portrait then return end
    container:ClearAllPoints()
    local drawer = (ns.SocialDrawer and ns.SocialDrawer:Owns(frame))
        or (ns.TargetDrawer and ns.TargetDrawer:Owns(frame))
    local mapDocked = WorldMapFrame and frame == WorldMapFrame.BorderFrame
        and ns.MapDrawer and ns.MapDrawer:Owns(WorldMapFrame)
        and not (WorldMapFrame.IsMaximized and WorldMapFrame:IsMaximized())
    if mapDocked and ns.CompanionReader ~= nil then
        -- CompanionReader owns the unified Knowledge/Map top bar while docked;
        -- suppress the native portrait so it never peeks behind the header emblem.
        container:SetAlpha(0)
        container:Hide()
        return
    end
    container:SetAlpha(1)
    local tucked = drawer or mapDocked
    if mapDocked then
        container:SetPoint("TOPLEFT", frame, "TOPLEFT", 6, -6)
        container:SetSize(26, 26)
    else
        container:SetPoint("TOPLEFT", frame, "TOPLEFT", tucked and 3 or -7, tucked and -3 or 10)
        container:SetSize(tucked and 28 or 62, tucked and 28 or 62)
    end
    container:SetFrameLevel(frame.TitleContainer:GetFrameLevel() + 1)
    portrait:ClearAllPoints()
    portrait:SetPoint("TOPLEFT", container, "TOPLEFT", 2, -2)
    portrait:SetPoint("BOTTOMRIGHT", container, "BOTTOMRIGHT", -2, 2)
end

local function styleWindowPortrait(skin, frame)
    local container, title, close = frame.PortraitContainer, frame.TitleContainer, frame.CloseButton
    if isCharDocked(frame) then
        if not portraitPlates[frame] then
            portraitPlates[frame] = true
            if container and container.HookScript then
                container:HookScript("OnShow", function(self)
                    self:SetAlpha(0)
                    if not InCombatLockdown() then self:Hide() end
                    hideNativeEdges(frame)
                end)
            end
            if frame.UpdatePortrait then hooksecurefunc(frame, "UpdatePortrait", fitWindowPortrait) end
            if frame.SetPortraitShown then hooksecurefunc(frame, "SetPortraitShown", fitWindowPortrait) end
        end
        fitWindowPortrait(frame)
        return
    end
    if not (container and container.portrait and title and close) then return end
    if not portraitPlates[frame] then
        portraitPlates[frame] = true
        -- Keep the native portrait texture/source and close-button action.
        -- The square sits proud of the sheet like the Escape-menu title plate.
        if container.CircleMask then container.portrait:RemoveMaskTexture(container.CircleMask) end
        fitWindowPortrait(frame)
        skin:RaisedPlate(container, "compact")
        if frame.UpdatePortrait then hooksecurefunc(frame, "UpdatePortrait", fitWindowPortrait) end
        if WorldMapFrame and frame == WorldMapFrame.BorderFrame and WorldMapFrame.SynchronizeDisplayState then
            hooksecurefunc(WorldMapFrame, "SynchronizeDisplayState", function()
                fitWindowPortrait(frame)
            end)
        end
    end
    fitWindowPortrait(frame)
end

-- The window's native title: TitledPanelMixin's TitleContainer.TitleText (the
-- portrait, button and default panel templates), or SettingsFrameTemplate's,
-- which is drawn on its border.
local function titleText(owner)
    local container = owner.TitleContainer
    if container and container.TitleText then return container.TitleText end
    local slice = owner == SettingsPanel and owner.NineSlice
    return slice and slice.Text or nil
end

-- GameDialog uses one full-frame border atlas in BG.Top, not NineSlice edges.
-- Remove that exact decorative layer; native dialog controls and content stay owned.
local function styleStaticPopup(skin, frame, border)
    if frame ~= StaticPopup1 and frame ~= StaticPopup2 and frame ~= StaticPopup3 and frame ~= StaticPopup4 then return end
    local background = frame.BG
    if not background then return end
    if background.Top and background.Top.GetAtlas
        and background.Top:GetAtlas() == "UI-DiamondDialogBox-Border" then
        background.Top:SetAlpha(0)
    end
    if background.Bottom then skin:StylePanelBackground(background.Bottom, border) end
end

local fillRefitQueued
local function applyWindow(frame)
    if ns.DialogueUI and ns.DialogueUI:IsReplacing(frame) then return end
    if InCombatLockdown() then pending = true; return end
    local skin = ns.DarkSkin
    if not skin then return end
    hideNativeEdges(frame)
    -- WorldMap's border host also owns title/close controls; keep that host.
    local owner = frame == WorldMapFrame and frame.BorderFrame or frame
    hideNativeEdges(owner)
    local splitChar = frame == CharacterFrame and ns.CharacterDock and ns.CharacterDock.EnsureSplitShells
    local border
    if splitChar then
        local leftShell = ns.CharacterDock:EnsureSplitShells(frame)
        border = leftShell and skin.byFrame[leftShell] and skin.byFrame[leftShell].dialog
    else
        border = skin:Panel(owner, "dialog", 0)
    end
    styleStaticPopup(skin, frame, border)
    if frame==LootFrame then styleLootWindow(skin,frame,border) end
    -- Shared native panel Bg is decorative rock/marble, never the map/model
    -- content. Keep one chat-matched fill while child insets remain transparent.
    if owner.Bg and owner.Bg.IsObjectType and owner.Bg:IsObjectType("Texture") then
        if border then skin:StylePanelBackground(owner.Bg, border) end
    elseif frame == CharacterFrame and not splitChar and ns.NativeParchmentSkins then
        -- Camelot uses PortraitFrameBaseTemplate, with no root Bg texture.
        -- Its removed pane/race art must reveal one shared translucent underlay.
        ns.NativeParchmentSkins:Fill(frame)
        -- The first open showed no fill until the sheet was reopened: restate
        -- its anchors once the frame's first-show layout has resolved.
        if not fillRefitQueued then
            fillRefitQueued = true
            C_Timer.After(0, function()
                fillRefitQueued = false
                if frame:IsVisible() and not InCombatLockdown() then ns.NativeParchmentSkins:Fill(frame) end
            end)
        end
    end
    -- Any native portrait window gets the same offset square portrait. The
    -- helper is a no-op for ordinary windows without a portrait header.
    styleWindowPortrait(skin, owner)
    -- Every titled window wears the drawers' title plate on its top rim, in
    -- place of its title bar text. The map's says Map, not "Map & Quest Log";
    -- MapDrawer.lua makes it close the attached map.
    local title = titleText(owner)
    if title then skin:TitlePlate(owner, title, frame == WorldMapFrame and "Map" or nil) end
    -- The character sheet also prints the name in its own name line.
    if frame == CharacterFrame then skin:HoldInvisible(_G.CharacterNameText or frame.NameText) end
    if frame == CharacterFrame then
        for _, slot in ipairs(equipment) do
            local button = _G["Character" .. slot .. "Slot"]
            if button then
                styleEquipmentSlot(skin, button)
            end
        end
        styleCharacterTabs(skin, frame)
    end
    if ns.NativeControlSkins then
        ns.NativeControlSkins:Scan(frame)
        ns.NativeControlSkins:FinishWindow(frame)
    end
    if frame == WorldMapFrame and ns.MapDrawer and type(ns.MapDrawer.SyncNativeHeader) == "function" then
        ns.MapDrawer:SyncNativeHeader(frame)
    end
end

local function registerWindow(frame)
    if not frame or frame.IsForbidden and frame:IsForbidden() then return end
    if ns.DialogueUI and ns.DialogueUI:IsReplacing(frame) then return end
    if not hooked[frame] then
        hooked[frame] = true
        frame:HookScript("OnShow", applyWindow)
        -- A drawer's rim and fill exist before its first show, so that show
        -- (under the open motion) only refits regions that already resolved.
        local drawers = ns.LayoutWindows and ns.LayoutWindows.drawers
        local targetDrawers = ns.TargetDrawer and ns.TargetDrawer.windows
        local name = type(frame.GetName) == "function" and frame:GetName()
        if type(name) ~= "string" then name = "" end
        local skin = ns.DarkSkin
        if skin and ((drawers and drawers[name]) or (targetDrawers and targetDrawers[name])
            or name == "QuestFrame" or name == "GossipFrame" or name == "MerchantFrame") then
            if frame == CharacterFrame and ns.CharacterDock and ns.CharacterDock.EnsureSplitShells then
                ns.CharacterDock:EnsureSplitShells(frame)
            else
                skin:Panel(frame, "dialog", 0)
                if frame == CharacterFrame and ns.NativeParchmentSkins then ns.NativeParchmentSkins:Fill(frame) end
            end
        end
    end
    if frame:IsVisible() then applyWindow(frame) end
end

local function apply()
    if InCombatLockdown() then pending = true; return end
    pending = false
    for _, name in ipairs(windows) do registerWindow(_G[name]) end
    -- Native XML supplies these named bags; no global frame enumeration.
    for i = 1, NUM_CONTAINER_FRAMES or 7 do
        registerWindow(_G["ContainerFrame" .. i])
    end
end

events:RegisterEvent("PLAYER_LOGIN")
events:RegisterEvent("ADDON_LOADED")
events:RegisterEvent("PLAYER_REGEN_ENABLED")
events:SetScript("OnEvent", function(_, event)
    if (event ~= "PLAYER_REGEN_ENABLED" or pending) and not scheduled then
        scheduled = true
        C_Timer.After(0, function() scheduled = false; apply() end)
    end
end)
