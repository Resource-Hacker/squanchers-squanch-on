-- SPDX-License-Identifier: MIT
-- Original narrow skin adapter using Blizzard-owned art and owner profile data.
-- Load after DarkSkin.lua and before NativeActionBars.lua. No Masque/M33 runtime.
local _, ns = ...
local Skin = ns.DarkSkin
if not Skin then return end
local profiles = {}
Skin.actionButtonProfiles = profiles

local SLOT_ART = { "SlotArt", "SlotBackground" }
local STATE_TEXTURES = { "GetPushedTexture", "GetCheckedTexture", "GetHighlightTexture" }
local ART_METHODS = { "SetNormalAtlas", "SetNormalTexture", "SetPushedAtlas", "SetPushedTexture", "SetCheckedAtlas",
    "SetCheckedTexture", "SetHighlightAtlas", "SetHighlightTexture", "UpdateButtonArt", "UpdateTextures" }

local function hasSlottedIcon(state)
    local icon = state and state.icon
    if not icon then return false end
    if icon.IsShown and not icon:IsShown() then return false end
    local tex = icon.GetTexture and icon:GetTexture()
    return tex ~= nil and tex ~= ""
end

local function paintIconRim(state)
    if not (state and state.iconRim and state.icon) then return end
    state.iconRim:ClearAllPoints()
    if Skin.material == "espresso" and Skin.ESPRESSO_ICON_RIM then
        -- v6: crisp matte-black inner frame directly around slotted icons
        -- (keeps unmistakable black surround inside the dark Espresso wood grid!).
        state.iconRim:SetTexture(Skin.ESPRESSO_ICON_RIM)
        state.iconRim:SetTexCoord(0, 1, 0, 1)
        state.iconRim:SetPoint("TOPLEFT", state.icon, "TOPLEFT", -0.5, 0.5)
        state.iconRim:SetPoint("BOTTOMRIGHT", state.icon, "BOTTOMRIGHT", 0.5, -0.5)
        state.iconRim:SetDesaturated(false)
        state.iconRim:SetVertexColor(1, 1, 1, 0.98)
        state.iconRim:SetShown(hasSlottedIcon(state))
    else
        state.iconRim:SetTexture([[Interface\Buttons\UI-Quickslot2]])
        state.iconRim:SetTexCoord(0, 1, 0, 1)
        state.iconRim:SetSize(state.icon:GetWidth() * 64 / 37, state.icon:GetHeight() * 64 / 37)
        state.iconRim:SetPoint("CENTER", state.icon, "CENTER", 0, -state.icon:GetHeight() / 37)
        state.iconRim:SetDesaturated(true)
        state.iconRim:SetVertexColor(unpack(Skin.innerBorderColor))
        state.iconRim:Show()
    end
end

-- Rim, fill and icon placement. They depend only on the button's size, scale,
-- level and the screen pixel, so refresh() runs this when one of those changed.
local function geometry(button, state)
    if ns.NativeText then ns.NativeText:Frame(button) end
    if state.icon then
        state.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
        state.icon:ClearAllPoints()
        if Skin.material == "espresso" and (state.kind == "action" or state.kind == "pet") then
            -- v6 Espresso: seat every action & pet icon tightly inside the 55x55
            -- matte-black inner collar (r=17.46) with dark Espresso wood between buttons!
            local pixel = PixelUtil.GetPixelToUIUnitFactor() / button:GetEffectiveScale()
            local inset = math.max(0, button:GetWidth() * (4.04 / 43) - pixel / 2)
            state.icon:SetPoint("TOPLEFT", button, "TOPLEFT", inset, -inset)
            state.icon:SetPoint("BOTTOMRIGHT", button, "BOTTOMRIGHT", -inset, inset)
            if button.HotKey and not InCombatLockdown() then
                button.HotKey:ClearAllPoints()
                button.HotKey:SetPoint("TOPRIGHT", state.icon, "TOPRIGHT", -1.5, -1.5)
                button.HotKey:SetPoint("TOPLEFT", state.icon, "TOPLEFT", 1.5, -1.5)
                button.HotKey:SetJustifyH("RIGHT")
                if state.kind == "pet" then
                    button.HotKey:SetTextColor(0.95, 0.93, 0.88, 0.96)
                end
            end
        elseif state.kind == "action" then
            -- Fit the art to the rim's visible inner edge, with half a screen
            -- pixel underlap so antialiasing cannot expose a bright hairline.
            local edge = Skin.styles.icon.edge
            local pixel = PixelUtil.GetPixelToUIUnitFactor() / button:GetEffectiveScale()
            local inset = math.max(0, edge * 3 / 13 - pixel / 2)
            state.icon:SetPoint("TOPLEFT", button, "TOPLEFT", inset, -inset)
            state.icon:SetPoint("BOTTOMRIGHT", button, "BOTTOMRIGHT", -inset, inset)
        else
            state.icon:SetAllPoints(button)
        end
        state.icon:SetDrawLayer("ARTWORK", -1)
    end
    if state.kind == "bag" then
        state.border=Skin:ControlBorder(button,"icon",state.alphaOwner,0.5)
        Skin:BagSlotFill(state.border,button)
    else
        state.border=Skin:RawSlotBorder(button,state.alphaOwner,0.5)
        if state.border then
            state.border.espressoEdgeRole = button.squancherEdgeRole
            if Skin.RefreshRawSlot then Skin:RefreshRawSlot(state.border) end
        end
        -- Native neutral equipment rim on Classic; 3D machined black frame on Espresso.
        if not state.iconRim then state.iconRim=button:CreateTexture(nil,"ARTWORK",nil,0) end
        paintIconRim(state)
    end
end

-- Native button-state art, rewritten by the client's own art updates.
local function stateArt(button, state, width, height)
    local pushed = button.GetPushedTexture and button:GetPushedTexture()
    if pushed then
        pushed:SetTexture([[Interface\Buttons\UI-Quickslot-Depress]])
        pushed:SetTexCoord(0, 1, 0, 1); pushed:SetVertexColor(1, 1, 1, 1)
        pushed:SetDrawLayer("ARTWORK", 1); pushed:ClearAllPoints(); pushed:SetPoint("CENTER", button, "CENTER")
        pushed:SetSize(width, height)
    end
    if state.kind == "action" and state.icon then
        -- Native checked/mouseover art is fixed at 46x45 and TOPLEFT, while
        -- this skin insets the icon. Fit only these button-state textures;
        -- native checked/hover state, alpha and spell/cooldown effects remain owned by Blizzard.
        for _, method in ipairs(STATE_TEXTURES) do
            local texture = button[method] and button[method](button)
            if texture then
                texture:ClearAllPoints()
                texture:SetAllPoints(state.icon)
            end
        end
    end
end

-- iconOnly: a native icon write (SetTexture/Show/Hide). It cannot move or
-- resize anything, so only the native rim and placeholder are suppressed again.
-- mode nil: the button's art may have changed (native art writers);
-- "icon": a native icon write; "layout": the bar re-laid out, so only a real
-- change of size, scale, level or pixel size needs work.
local function refresh(button, mode)
    local state = profiles[button]
    if not state or state.refreshing then return end
    local iconOnly = mode == "icon"
    if InCombatLockdown() then
        if not mode then state.pending = "art" elseif not state.pending then state.pending = "icon" end
        return
    end
    local artDue = not mode or state.pending == "art"
    state.pending=nil
    state.refreshing = true
    local width, height = button:GetSize()
    local scale, level, pixel = button:GetEffectiveScale(), button:GetFrameLevel(), PixelUtil.GetPixelToUIUnitFactor()
    if state.width ~= width or state.height ~= height or state.scale ~= scale or state.level ~= level
        or state.pixel ~= pixel or not state.border then
        geometry(button, state)
        state.width, state.height, state.scale, state.level, state.pixel = width, height, scale, level, pixel
        artDue = true
    end
    -- The shared cell edge owns the border. Suppress the native normal rim
    -- after art updates so it cannot add padding or a second frame.
    local nativeNormal = button.GetNormalTexture and button:GetNormalTexture()
    if nativeNormal then nativeNormal:SetAlpha(0); nativeNormal:Hide() end
    for _, key in ipairs(SLOT_ART) do
        if button[key] then button[key]:Hide() end
    end
    -- Each rim owns one chat-matched fill with independent baseline fading.
    state.backdrop:Hide()
    if artDue then stateArt(button, state, width, height) end
    if state.iconRim and Skin.material == "espresso" then
        state.iconRim:SetShown(hasSlottedIcon(state))
    end
    -- The native empty placeholder is opaque artwork, not a bag icon.
    -- Keep real bags/backpack visible as native texture updates arrive.
    if state.kind == "bag" and state.icon and button.IsBackpack and button.HasBagEquipped then
        state.icon:SetShown(button:IsBackpack() or button:HasBagEquipped())
    end
    state.refreshing = false
end

function Skin:ActionButton(button, kind, alphaOwner)
    if not button then return end
    if profiles[button] then refresh(button, "layout"); return end
    local icon = button.icon or button.Icon
    if not icon and button:GetName() then icon = _G[button:GetName() .. "Icon"] or _G[button:GetName() .. "IconTexture"] end
    kind = kind or (button.bar == PetActionBar and "pet" or "action")
    -- Clean up the former approximate implementation if this file is integrated
    -- into a staged build that already created its extra edge/backdrop.
    if self.buttons[button] then self.buttons[button]:Hide() end
    local oldPanel = self.byFrame[button] and self.byFrame[button].inner
    if oldPanel then oldPanel:Hide() end
    local state = { kind = kind, icon = icon, alphaOwner = alphaOwner or button.bar or button }
    state.backdrop = button:CreateTexture(nil, "BACKGROUND", nil, -1)
    state.backdrop:SetPoint("CENTER", button, "CENTER")
    profiles[button] = state
    self.buttons[button] = state.backdrop
    -- Icons fitted to their painted rim, shared cell edges and native pressed art.
    local function full() refresh(button) end
    local function iconWrite() refresh(button, "icon") end
    for _, method in ipairs(ART_METHODS) do
        if type(button[method]) == "function" then hooksecurefunc(button, method, full) end
    end
    button:HookScript("OnSizeChanged", full)
    if icon then
        hooksecurefunc(icon, "SetTexture", iconWrite)
        hooksecurefunc(icon, "Show", iconWrite)
        hooksecurefunc(icon, "Hide", iconWrite)
    end
    refresh(button)
end

-- Unavailable features keep their native disabled icon and interaction state.
-- Their whole-cell alpha must match the rest of the row, including its frame.
local microOpacityHooks = {}
local MICRO_ART = { "Background", "PushedBackground" }
local function uniformMicroOpacity(button)
    button:SetAlpha(1)
end

-- Micro buttons are plain cells of the chat header strip. The chat panel owns
-- their top/right rim, divider and fill; DarkSkin draws one seam per cell.
function Skin:BarControls()
    -- Owner, 2026-11-12: the menu icons stay as the game draws them.
    if true then return end
    if not CharacterMicroButton then return end
    if MicroMenu and MicroMenu.GenerateButtonInfos then
        for _, info in ipairs(MicroMenu:GenerateButtonInfos()) do
            local button = info.button
            if button then
                if not microOpacityHooks[button] then
                    microOpacityHooks[button] = true
                    button:HookScript("OnDisable", uniformMicroOpacity)
                end
                uniformMicroOpacity(button)
                -- Retire the per-cell diamond rim and fill of the former layout.
                local rim = self.byFrame[button] and self.byFrame[button].icon
                if rim then
                    rim:Hide()
                    if rim.slotFill then rim.slotFill:Hide() end
                end
                for _, key in ipairs(MICRO_ART) do
                    local texture = button[key]
                    if texture then
                        -- Native SetNormal shows Background again; keep its pixel
                        -- transparent so only the chat fill darkens the resting cell.
                        texture:SetColorTexture(0, 0, 0, key == "PushedBackground" and 0.65 or 0)
                        texture:ClearAllPoints()
                        texture:SetAllPoints(button)
                    end
                end
            end
        end
    end
end

-- Swap / retint inner rims & icon insets on theme change; safe in combat for non-protected regions.
Skin:OnTheme(function()
    for button, state in pairs(profiles) do
        if not InCombatLockdown() then
            geometry(button, state)
        elseif state.iconRim then
            paintIconRim(state)
        end
    end
end)

-- Native icon changes remain free of addon geometry while combat-locked.
local pendingSkins=CreateFrame("Frame")
pendingSkins:RegisterEvent("PLAYER_REGEN_ENABLED")
pendingSkins:SetScript("OnEvent",function()
    for button,state in pairs(profiles) do
        if state.pending then refresh(button, state.pending == "icon" and "icon" or nil) end
    end
end)
