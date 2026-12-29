-- SPDX-License-Identifier: MIT
-- Luxury Studio adapter for WoW Forever 1.60.1 Group Finder / Dungeon Finder (LFGParentFrame).
-- Presentation only: preserves all Blizzard LFG listing/browse/who state, secure references
-- (never calling SetText on LFGListingComment.EditBox), and out-of-combat mutual exclusivity
-- with CharacterDock and SocialDrawer above Chat.
local _, ns = ...
local Drawer = {
    initialized = false,
    pending = false,
    hookedFrames = setmetatable({}, { __mode = "k" }),
    styledChecks = setmetatable({}, { __mode = "k" }),
    styledCards = setmetatable({}, { __mode = "k" }),
    styledCats = setmetatable({}, { __mode = "k" }),
    styledBtns = setmetatable({}, { __mode = "k" }),
}
ns.GroupFinderDrawer = Drawer

local function inCombat()
    return type(_G.InCombatLockdown) == "function" and _G.InCombatLockdown() == true
end

local function fontPath()
    return (ns.Media and ns.Media.Resolve and ns.Media:Resolve("font", "PT Sans Narrow")) or "Fonts\\FRIZQT__.TTF"
end

local function isCharcoal()
    return ns.DarkSkin and ns.DarkSkin.material == "charcoal"
end

local function cardFillRGBA()
    if isCharcoal() then
        return 0.056, 0.059, 0.064, 0.94
    end
    return 0.068, 0.052, 0.038, 0.94
end

local function headerFillRGBA()
    if isCharcoal() then
        return 0.044, 0.047, 0.052, 0.94
    end
    return 0.048, 0.036, 0.026, 0.94
end

local function recessedFillRGBA()
    if isCharcoal() then
        return 0.036, 0.039, 0.044, 0.96
    end
    return 0.040, 0.030, 0.022, 0.96
end

local function suppressElement(el, keepShownForSecureClick)
    if not el then return end
    el._sqSuppressedByHeader = true
    if el.SetAlpha then pcall(el.SetAlpha, el, 0) end
    if el.EnableMouse then pcall(el.EnableMouse, el, false) end
    if not keepShownForSecureClick and not inCombat() and el.Hide then
        pcall(el.Hide, el)
    end
    local rims = ns.DarkSkin and ns.DarkSkin.byFrame and ns.DarkSkin.byFrame[el]
    if type(rims) == "table" then
        for _, r in pairs(rims) do
            if r and r.SetAlpha then r:SetAlpha(0) end
            if r and r.Hide and not inCombat() then r:Hide() end
        end
    end
end

local function hookSuppress(el, keepShownForSecureClick)
    if not el or Drawer.hookedFrames[el] then return end
    Drawer.hookedFrames[el] = true
    if el.HookScript then
        el:HookScript("OnShow", function(self)
            suppressElement(self, keepShownForSecureClick)
        end)
    end
end

local SUPPRESS_ATLAS_PATTERNS = {
    "groupfinder%-roles%-background",
    "groupfinder%-Stat%-StoneBG",
    "groupfinder%-background",
    "groupfinder%-ScrollLine",
    "common%-insideframe",
    "common%-framedivider",
    "_UI%-Frame%-TopTileStreaks",
    "UI%-Background%-Rock",
}

local function shouldSuppressTexture(tex)
    if not tex or not tex.GetObjectType or tex:GetObjectType() ~= "Texture" then return false end
    local atlas = tex.GetAtlas and tex:GetAtlas()
    if type(atlas) == "string" and atlas ~= "" then
        for _, pat in ipairs(SUPPRESS_ATLAS_PATTERNS) do
            if atlas:find(pat) then return true end
        end
    end
    local path = tex.GetTexture and tex:GetTexture()
    if type(path) == "string" then
        local lower = path:lower()
        if lower:find("ui%-background%-rock") or lower:find("toptilestreaks") then
            return true
        end
    end
    return false
end

local function suppressSubframeChrome(sub)
    if not sub then return end
    local skin = ns.DarkSkin
    if sub.NineSlice then
        for _, key in ipairs({
            "TopLeftCorner", "TopRightCorner", "BottomLeftCorner", "BottomRightCorner",
            "TopEdge", "BottomEdge", "LeftEdge", "RightEdge", "Center",
        }) do
            local r = sub.NineSlice[key]
            if r then
                if skin and skin.HoldInvisible then skin:HoldInvisible(r) else r:SetAlpha(0) end
            end
        end
    end
    if sub.TopTileStreaks then
        if skin and skin.HoldInvisible then skin:HoldInvisible(sub.TopTileStreaks) else sub.TopTileStreaks:SetAlpha(0) end
    end
    if sub.PortraitContainer then
        suppressElement(sub.PortraitContainer, false)
        hookSuppress(sub.PortraitContainer, false)
    end
    if sub.TitleContainer then
        suppressElement(sub.TitleContainer, true)
        if sub.TitleContainer.TitleText and skin and skin.HoldInvisible then
            skin:HoldInvisible(sub.TitleContainer.TitleText)
        end
    end
    for _, reg in ipairs({ sub:GetRegions() }) do
        if shouldSuppressTexture(reg) then
            if skin and skin.HoldInvisible then skin:HoldInvisible(reg) else reg:SetAlpha(0) end
        end
    end
    if sub.Bg and sub.Bg.GetObjectType and sub.Bg:GetObjectType() == "Texture" then
        if skin and skin.HoldInvisible then skin:HoldInvisible(sub.Bg) else sub.Bg:SetAlpha(0) end
    end
    if sub.BackgroundArt then
        if skin and skin.HoldInvisible then skin:HoldInvisible(sub.BackgroundArt) else sub.BackgroundArt:SetAlpha(0) end
    end
    if sub.headerBackground then
        if skin and skin.HoldInvisible then skin:HoldInvisible(sub.headerBackground) else sub.headerBackground:SetAlpha(0) end
    end
    if sub.insideFrame then
        if skin and skin.HoldInvisible then skin:HoldInvisible(sub.insideFrame) else sub.insideFrame:SetAlpha(0) end
    end
    if sub.Inset then
        if sub.Inset.CustomBG then
            if skin and skin.HoldInvisible then skin:HoldInvisible(sub.Inset.CustomBG) else sub.Inset.CustomBG:SetAlpha(0) end
        end
        if sub.Inset.Border then
            if skin and skin.HoldInvisible then skin:HoldInvisible(sub.Inset.Border) else sub.Inset.Border:SetAlpha(0) end
        end
        if sub.Inset.Bg then
            if skin and skin.HoldInvisible then skin:HoldInvisible(sub.Inset.Bg) else sub.Inset.Bg:SetAlpha(0) end
        end
        if skin and skin.SmallBox then skin:SmallBox(sub.Inset) end
    end
end

local function replaceWithRule(tex, parent, insetX)
    if not tex or not parent or tex._sqRuleReplaced then return end
    tex._sqRuleReplaced = true
    local skin = ns.DarkSkin
    if skin and skin.HoldInvisible then skin:HoldInvisible(tex) else tex:SetAlpha(0) end
    local rule = parent:CreateTexture(nil, "ARTWORK")
    if skin and skin.SmallRule then
        skin:SmallRule(rule)
    else
        rule:SetHeight(1)
        rule:SetColorTexture(0.62, 0.48, 0.24, 0.55)
    end
    rule:SetPoint("LEFT", tex, "LEFT", insetX or 6, 0)
    rule:SetPoint("RIGHT", tex, "RIGHT", -(insetX or 6), 0)
    tex._sqRule = rule
    if tex.HookScript then
        tex:HookScript("OnShow", function() rule:Show() end)
        tex:HookScript("OnHide", function() rule:Hide() end)
    end
    rule:SetShown(tex:IsShown())
end

local function styleCheckBox(cb)
    if not cb or not cb.GetObjectType or cb:GetObjectType() ~= "CheckButton" then return end
    local skin = ns.DarkSkin
    if not skin then return end
    local function hideNativeBox()
        local nt = cb.GetNormalTexture and cb:GetNormalTexture()
        if nt then nt:SetAlpha(0) end
        local pt = cb.GetPushedTexture and cb:GetPushedTexture()
        if pt then pt:SetAlpha(0) end
        local dt = cb.GetDisabledTexture and cb:GetDisabledTexture()
        if dt then dt:SetAlpha(0) end
    end
    local function tintChecked()
        local ct = cb.GetCheckedTexture and cb:GetCheckedTexture()
        if ct then
            ct:ClearAllPoints()
            ct:SetPoint("TOPLEFT", cb._sqCheckFace, "TOPLEFT", -2, 2)
            ct:SetPoint("BOTTOMRIGHT", cb._sqCheckFace, "BOTTOMRIGHT", 2, -2)
            skin:TintChrome(ct, not cb.IsEnabled or cb:IsEnabled())
        end
        local dct = cb.GetDisabledCheckedTexture and cb:GetDisabledCheckedTexture()
        if dct then
            dct:ClearAllPoints()
            dct:SetPoint("TOPLEFT", cb._sqCheckFace, "TOPLEFT", -2, 2)
            dct:SetPoint("BOTTOMRIGHT", cb._sqCheckFace, "BOTTOMRIGHT", 2, -2)
            skin:TintChrome(dct, false)
        end
    end
    if not Drawer.styledChecks[cb] then
        Drawer.styledChecks[cb] = true
        cb._sqCustomCheck = true
        -- Hide any oversized SmallBox attached directly to the 24-30px CheckButton frame.
        local existing = skin.byFrame and skin.byFrame[cb]
        if type(existing) == "table" then
            for _, r in pairs(existing) do
                if r and r.SetAlpha then r:SetAlpha(0) end
                if r and r.Hide then r:Hide() end
            end
        end
        local face = CreateFrame("Frame", nil, cb)
        face.ignoreInLayout = true
        face:SetSize(16, 16)
        face:SetPoint("CENTER", cb, "CENTER", 0, 0)
        face:EnableMouse(false)
        local bg = face:CreateTexture(nil, "BACKGROUND", nil, -4)
        bg:SetAllPoints(face)
        bg:SetColorTexture(recessedFillRGBA())
        face.bg = bg
        local box = skin:SmallBox(face)
        if box then box.ignoreInLayout = true end
        cb._sqCheckFace = face
        local hl = cb.GetHighlightTexture and cb:GetHighlightTexture()
        if hl then
            hl:ClearAllPoints()
            hl:SetAllPoints(face)
            hl:SetColorTexture(1.0, 0.80, 0.42, 0.16)
        end
        if type(cb.SetCheckedTexture) == "function" then
            hooksecurefunc(cb, "SetCheckedTexture", function()
                hideNativeBox()
                tintChecked()
            end)
        end
        cb:HookScript("OnShow", function()
            hideNativeBox()
            tintChecked()
        end)
        cb:HookScript("OnEnable", tintChecked)
        cb:HookScript("OnDisable", tintChecked)
    end
    if cb._sqCheckFace and cb._sqCheckFace.bg then
        cb._sqCheckFace.bg:SetColorTexture(recessedFillRGBA())
    end
    hideNativeBox()
    tintChecked()
end

local function styleIconActionButton(btn)
    if not btn or Drawer.styledBtns[btn] then return end
    Drawer.styledBtns[btn] = true
    local skin = ns.DarkSkin
    if not skin then return end
    for _, method in ipairs({ "GetNormalTexture", "GetPushedTexture", "GetDisabledTexture" }) do
        local t = btn[method] and btn[method](btn)
        if t then t:SetAlpha(0) end
    end
    for _, key in ipairs({ "Left", "Middle", "Right", "TopLeft", "TopRight", "BottomLeft", "BottomRight" }) do
        local t = btn[key]
        if t and t.SetAlpha then t:SetAlpha(0) end
    end
    skin:RaisedButton(btn, "inner")
    if btn.Icon then
        skin:TintChrome(btn.Icon, not btn.IsEnabled or btn:IsEnabled())
    end
end

local function styleCategoryButton(btn)
    if not btn then return end
    local skin = ns.DarkSkin
    if not skin then return end
    -- Preserve Cover, Icon, and HighlightTexture anchors/sizes because LFGListingCategoryTemplate
    -- inherits ResizeLayoutFrame and measures its banner size from Cover/HighlightTexture!
    if btn.Cover then btn.Cover:SetAlpha(0) end
    local pt = btn.GetPushedTexture and btn:GetPushedTexture()
    if pt then pt:SetAlpha(0) end
    local nativeHl = btn.HighlightTexture or (btn.GetHighlightTexture and btn:GetHighlightTexture())
    if nativeHl then nativeHl:SetAlpha(0) end
    if btn.Icon then
        btn.Icon:SetVertexColor(0.84, 0.78, 0.70, 0.90)
    end
    if btn.Cover and ((btn:GetWidth() or 0) < 100 or (btn:GetHeight() or 0) < 30) then
        local cw, ch = btn.Cover:GetSize()
        if cw and cw > 100 and ch and ch > 30 then
            btn:SetSize(cw, ch)
        end
    end
    if not Drawer.styledCats[btn] then
        Drawer.styledCats[btn] = true
        local scrim = btn:CreateTexture(nil, "ARTWORK", nil, 1)
        scrim.ignoreInLayout = true
        scrim:SetPoint("TOPLEFT", btn, "TOPLEFT", 5, -8)
        scrim:SetPoint("BOTTOMRIGHT", btn, "BOTTOMRIGHT", -5, 5)
        scrim:SetColorTexture(0.04, 0.03, 0.02, 0.34)
        btn._sqScrim = scrim
        local hl = btn:CreateTexture(nil, "HIGHLIGHT")
        hl.ignoreInLayout = true
        hl:SetPoint("TOPLEFT", btn, "TOPLEFT", 5, -8)
        hl:SetPoint("BOTTOMRIGHT", btn, "BOTTOMRIGHT", -5, 5)
        hl:SetColorTexture(1.0, 0.80, 0.42, 0.14)
        btn._sqHl = hl
        local rim = skin:SmallBox(btn)
        if rim then
            rim.ignoreInLayout = true
            rim:ClearAllPoints()
            rim:SetPoint("TOPLEFT", btn, "TOPLEFT", 4, -7)
            rim:SetPoint("BOTTOMRIGHT", btn, "BOTTOMRIGHT", -4, 4)
        end
    end
end

local function styleListingActivityRow(row)
    if not row then return end
    if row.CheckButton then styleCheckBox(row.CheckButton) end
    if row.ExpandOrCollapseButton and ns.DarkSkin then
        local nt = row.ExpandOrCollapseButton.GetNormalTexture and row.ExpandOrCollapseButton:GetNormalTexture()
        if nt then ns.DarkSkin:TintChrome(nt, true) end
    end
end

local function styleListingFrame()
    local f = _G.LFGListingFrame
    if not f then return end
    local skin = ns.DarkSkin
    suppressSubframeChrome(f)

    if f.RolesSection then
        for _, reg in ipairs({ f.RolesSection:GetRegions() }) do
            if shouldSuppressTexture(reg) then
                if skin and skin.HoldInvisible then skin:HoldInvisible(reg) else reg:SetAlpha(0) end
            end
        end
        if not f.RolesSection._sqBg then
            local bg = f.RolesSection:CreateTexture(nil, "BACKGROUND", nil, -6)
            bg:SetPoint("TOPLEFT", f.RolesSection, "TOPLEFT", 4, -2)
            bg:SetPoint("BOTTOMRIGHT", f.RolesSection, "BOTTOMRIGHT", -4, 4)
            f.RolesSection._sqBg = bg
        end
        f.RolesSection._sqBg:SetColorTexture(headerFillRGBA())
    end
    if f.DividerFrame and f.DividerFrame.Divider then
        replaceWithRule(f.DividerFrame.Divider, f.DividerFrame, 6)
    end

    if f.SoloRoleButtons then
        for _, key in ipairs({ "Tank", "Healer", "DPS" }) do
            local rb = f.SoloRoleButtons[key]
            if rb then
                if rb.Background then rb.Background:SetAlpha(0.42) end
                if rb.CheckButton then styleCheckBox(rb.CheckButton) end
            end
        end
    end
    if f.NewPlayerFriendlyButton then
        if f.NewPlayerFriendlyButton.CheckButton then
            styleCheckBox(f.NewPlayerFriendlyButton.CheckButton)
        end
    end

    if f.CategoryView and type(f.CategoryView.CategoryButtons) == "table" then
        for _, btn in ipairs(f.CategoryView.CategoryButtons) do
            styleCategoryButton(btn)
        end
    end
    if not Drawer.hookedCatUpdate and type(_G.LFGListingCategorySelection_UpdateCategoryButtons) == "function" then
        Drawer.hookedCatUpdate = true
        hooksecurefunc("LFGListingCategorySelection_UpdateCategoryButtons", function(catView)
            if catView and type(catView.CategoryButtons) == "table" then
                for _, btn in ipairs(catView.CategoryButtons) do
                    styleCategoryButton(btn)
                end
            end
        end)
    end

    local av = f.ActivityView
    if av then
        if av.BarTop then replaceWithRule(av.BarTop, av, 4) end
        if av.BarMiddle then replaceWithRule(av.BarMiddle, av, 4) end
        if av.LevelRangesCheckbox and av.LevelRangesCheckbox.Checkbox then
            styleCheckBox(av.LevelRangesCheckbox.Checkbox)
        end
        local scroll = av.ScrollBox
        if scroll and not Drawer.hookedFrames[scroll] then
            Drawer.hookedFrames[scroll] = true
            if scroll.RegisterCallback and _G.ScrollBoxListMixin and _G.ScrollBoxListMixin.Event then
                scroll:RegisterCallback(_G.ScrollBoxListMixin.Event.OnInitializedFrame, function(_, row)
                    styleListingActivityRow(row)
                end, Drawer)
            end
            if type(scroll.Update) == "function" then
                hooksecurefunc(scroll, "Update", function(s)
                    if s.GetView and s:GetView() and s.ForEachFrame then
                        s:ForEachFrame(styleListingActivityRow)
                    end
                end)
            end
        end
        if scroll and scroll.GetView and scroll:GetView() and scroll.ForEachFrame then
            scroll:ForEachFrame(styleListingActivityRow)
        end

        -- LFGListingComment: presentation only! Never call SetText/Insert on EditBox (StoreSecureReference).
        local comment = av.Comment or _G.LFGListingComment
        if comment then
            for _, key in ipairs({
                "TopLeftTex", "TopRightTex", "TopTex",
                "BottomLeftTex", "BottomRightTex", "BottomTex",
                "LeftTex", "RightTex", "MiddleTex",
            }) do
                local t = comment[key]
                if t and t.SetAlpha then t:SetAlpha(0) end
            end
            if not comment._sqBg then
                local bg = comment:CreateTexture(nil, "BACKGROUND", nil, -6)
                bg:SetAllPoints(comment)
                comment._sqBg = bg
                if skin and skin.SmallBox then skin:SmallBox(comment) end
            end
            comment._sqBg:SetColorTexture(recessedFillRGBA())
        end
    end
end

local function styleBrowseRow(row)
    if not row then return end
    local skin = ns.DarkSkin
    if not skin then return end
    if row.CategoryLabel then
        -- Collapsible category grouping row
        if row.ResultBG then row.ResultBG:SetAlpha(0) end
        if not Drawer.styledCards[row] then
            Drawer.styledCards[row] = "group"
            skin:RaisedPlate(row, "inner")
            if ns.NativeText and ns.NativeText.Header then
                ns.NativeText:Header(row.CategoryLabel)
            end
        end
        if row.ExpandIcon then skin:TintChrome(row.ExpandIcon, true) end
        if row.CollapseIcon then skin:TintChrome(row.CollapseIcon, true) end
        return
    end
    if row.DataDisplay or row.ResultBG then
        if row.ResultBG then
            row.ResultBG:SetColorTexture(cardFillRGBA())
            row.ResultBG:ClearAllPoints()
            row.ResultBG:SetPoint("TOPLEFT", row, "TOPLEFT", 1, -1)
            row.ResultBG:SetPoint("BOTTOMRIGHT", row, "BOTTOMRIGHT", -1, 1)
        end
        if row.Selected then
            row.Selected:SetColorTexture(0.90, 0.68, 0.38, 0.24)
        end
        if row.Highlight then
            row.Highlight:SetColorTexture(1.0, 0.84, 0.50, 0.12)
        end
        if not Drawer.styledCards[row] then
            Drawer.styledCards[row] = "entry"
            skin:SmallBox(row)
        end
        if row.DataDisplay and row.DataDisplay.DelistButton then
            styleIconActionButton(row.DataDisplay.DelistButton)
        end
    end
end

local function styleBrowseFrame()
    local f = _G.LFGBrowseFrame
    if not f then return end
    local skin = ns.DarkSkin
    suppressSubframeChrome(f)

    if f.BarTop then replaceWithRule(f.BarTop, f, 4) end
    if f.BarMiddle then replaceWithRule(f.BarMiddle, f, 4) end

    -- Re-center filter bar cleanly now that the protruding left eye portrait is removed.
    if not inCombat() and f.CategoryDropdown and not f.CategoryDropdown._sqNudged then
        f.CategoryDropdown._sqNudged = true
        f.CategoryDropdown:ClearAllPoints()
        f.CategoryDropdown:SetPoint("TOPLEFT", f, "TOPLEFT", 18, -38)
    end
    if f.RefreshButton then styleIconActionButton(f.RefreshButton) end
    if f.OptionsButton and f.OptionsButton.Icon and skin then
        skin:TintChrome(f.OptionsButton.Icon, true)
    end

    local scroll = f.ScrollBox
    if scroll and not Drawer.hookedFrames[scroll] then
        Drawer.hookedFrames[scroll] = true
        if scroll.RegisterCallback and _G.ScrollBoxListMixin and _G.ScrollBoxListMixin.Event then
            scroll:RegisterCallback(_G.ScrollBoxListMixin.Event.OnInitializedFrame, function(_, row)
                styleBrowseRow(row)
            end, Drawer)
        end
    end
    if scroll and scroll.GetView and scroll:GetView() and scroll.ForEachFrame then
        scroll:ForEachFrame(styleBrowseRow)
    end
    if _G.LFGBrowseSearchEntryTooltip and ns.TooltipSkin and type(ns.TooltipSkin.Style) == "function" then
        pcall(ns.TooltipSkin.Style, ns.TooltipSkin, _G.LFGBrowseSearchEntryTooltip)
    end
end

local function styleWhoRow(row)
    if not row then return end
    local skin = ns.DarkSkin
    if not skin then return end
    if row.Background then
        row.Background:SetColorTexture(cardFillRGBA())
        row.Background:ClearAllPoints()
        row.Background:SetPoint("TOPLEFT", row, "TOPLEFT", 1, -1)
        row.Background:SetPoint("BOTTOMRIGHT", row, "BOTTOMRIGHT", -1, 1)
    end
    if row.Selected then row.Selected:SetColorTexture(0.90, 0.68, 0.38, 0.24) end
    local hl = row.HighlightTexture or (row.GetHighlightTexture and row:GetHighlightTexture())
    if hl then hl:SetColorTexture(1.0, 0.84, 0.50, 0.12) end
    if not Drawer.styledCards[row] then
        Drawer.styledCards[row] = "who"
        skin:SmallBox(row)
    end
    if row.InviteButton then styleIconActionButton(row.InviteButton) end
end

local function styleWhoFrame()
    local f = _G.LFGWhoListFrame
    if not f then return end
    local skin = ns.DarkSkin
    suppressSubframeChrome(f)

    if f.BarTop then replaceWithRule(f.BarTop, f, 4) end
    if f.BarMiddle then replaceWithRule(f.BarMiddle, f, 4) end

    local eb = f.EditBox or _G.WhoFrameEditBox
    if eb then
        for _, key in ipairs({ "Left", "Middle", "Right" }) do
            if eb[key] and eb[key].SetAlpha then eb[key]:SetAlpha(0) end
        end
        if not inCombat() and not eb._sqNudged then
            eb._sqNudged = true
            eb:ClearAllPoints()
            eb:SetPoint("TOPLEFT", f, "TOPLEFT", 18, -38)
        end
        if not eb._sqBg then
            local bg = eb:CreateTexture(nil, "BACKGROUND", nil, -6)
            bg:SetAllPoints(eb)
            eb._sqBg = bg
            if skin and skin.SmallBox then skin:SmallBox(eb) end
        end
        eb._sqBg:SetColorTexture(recessedFillRGBA())
        if eb.searchIcon and skin then skin:TintChrome(eb.searchIcon, true) end
    end
    if f.WhoSearch then styleIconActionButton(f.WhoSearch) end

    local scroll = f.ScrollBox
    if scroll and not Drawer.hookedFrames[scroll] then
        Drawer.hookedFrames[scroll] = true
        if scroll.RegisterCallback and _G.ScrollBoxListMixin and _G.ScrollBoxListMixin.Event then
            scroll:RegisterCallback(_G.ScrollBoxListMixin.Event.OnInitializedFrame, function(_, row)
                styleWhoRow(row)
            end, Drawer)
        end
        if not scroll._sqListBox and skin and skin.SmallBox then
            scroll._sqListBox = true
            skin:SmallBox(scroll)
        end
    end
    if scroll and scroll.GetView and scroll:GetView() and scroll.ForEachFrame then
        scroll:ForEachFrame(styleWhoRow)
    end
end

local function ensureHeaderBar(root)
    if Drawer.headerBar then return Drawer.headerBar end
    local skin = ns.DarkSkin

    local bar = CreateFrame("Frame", "SquancherLFGHeaderBar", root)
    bar:SetPoint("TOPLEFT", root, "TOPLEFT", 8, -6)
    bar:SetPoint("TOPRIGHT", root, "TOPRIGHT", -8, -6)
    bar:SetHeight(20)
    bar:SetFrameLevel(520)
    bar:EnableMouse(true)

    local bg = bar:CreateTexture(nil, "BACKGROUND", nil, -6)
    bg:SetAllPoints(bar)
    bg:SetColorTexture(headerFillRGBA())
    bar.bg = bg

    local botRule = bar:CreateTexture(nil, "ARTWORK")
    if skin and skin.SmallRule then
        skin:SmallRule(botRule)
    else
        botRule:SetHeight(1)
        botRule:SetColorTexture(0.62, 0.48, 0.24, 0.55)
    end
    botRule:SetPoint("BOTTOMLEFT", bar, "BOTTOMLEFT", 2, 0)
    botRule:SetPoint("BOTTOMRIGHT", bar, "BOTTOMRIGHT", -2, 0)
    bar.botRule = botRule

    local function makeHeaderBtn(text, isSecure)
        local b = CreateFrame("Button", nil, bar, isSecure and "SecureActionButtonTemplate" or nil)
        b:SetHeight(16)
        local bBg = b:CreateTexture(nil, "BACKGROUND", nil, -4)
        bBg:SetAllPoints(b)
        bBg:SetColorTexture(cardFillRGBA())
        b.bg = bBg
        local bHl = b:CreateTexture(nil, "HIGHLIGHT")
        bHl:SetAllPoints(b)
        bHl:SetColorTexture(1.0, 0.80, 0.42, 0.16)
        local actBar = b:CreateTexture(nil, "OVERLAY")
        actBar:SetHeight(2)
        actBar:SetPoint("BOTTOMLEFT", b, "BOTTOMLEFT", 2, 1)
        actBar:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", -2, 1)
        actBar:SetColorTexture(0.92, 0.72, 0.34, 0.95)
        actBar:Hide()
        b.activeBar = actBar
        local fs = b:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        fs:SetFont(fontPath(), 9, "")
        fs:SetPoint("CENTER", b, "CENTER", 0, 0.5)
        fs:SetText(text)
        fs:SetTextColor(0.86, 0.78, 0.62, 0.96)
        fs:SetShadowColor(0, 0, 0, 1)
        fs:SetShadowOffset(1, -1)
        b.label = fs
        if skin and skin.SmallBox then skin:SmallBox(b) end
        return b
    end

    local closeBtn = makeHeaderBtn("×", true)
    closeBtn:SetSize(18, 16)
    closeBtn:SetPoint("RIGHT", bar, "RIGHT", -2, 0)
    closeBtn:RegisterForClicks("LeftButtonUp")
    closeBtn:SetAttribute("useOnKeyDown", false)
    if not inCombat() and _G.LFGParentFrameCloseButton then
        closeBtn:SetAttribute("type", "click")
        closeBtn:SetAttribute("clickbutton", _G.LFGParentFrameCloseButton)
    end
    closeBtn:HookScript("PostClick", function()
        if not inCombat() and root:IsShown() and type(_G.HideUIPanel) == "function" then
            pcall(_G.HideUIPanel, root)
        end
    end)
    closeBtn:HookScript("OnEnter", function(self) self.label:SetTextColor(1.0, 0.90, 0.62, 1) end)
    closeBtn:HookScript("OnLeave", function(self) self.label:SetTextColor(0.88, 0.78, 0.58, 0.96) end)
    bar.closeBtn = closeBtn

    local tabSpecs = {
        { id = 1, label = _G.LFG_LIST_TAB_1 or "Create Listing", fn = function() if type(_G.LFGParentFrameTab1_OnClick) == "function" then _G.LFGParentFrameTab1_OnClick() end end },
        { id = 2, label = _G.LFG_LIST_TAB_2 or "Group Browser",  fn = function() if type(_G.LFGParentFrameTab2_OnClick) == "function" then _G.LFGParentFrameTab2_OnClick() end end },
        { id = 3, label = _G.LFG_LIST_TAB_3 or "Who List",       fn = function() if type(_G.LFGParentFrameTab3_OnClick) == "function" then _G.LFGParentFrameTab3_OnClick() end end },
    }
    bar.tabs = {}
    for idx, spec in ipairs(tabSpecs) do
        local tb = makeHeaderBtn(spec.label, false)
        tb.tabID = spec.id
        tb:SetScript("OnClick", function()
            spec.fn()
            Drawer:SyncTabs()
        end)
        if idx == 1 then
            local dot = tb:CreateTexture(nil, "OVERLAY")
            dot:SetSize(6, 6)
            dot:SetPoint("LEFT", tb, "LEFT", 6, 0)
            dot:SetColorTexture(0.28, 0.88, 0.44, 0.95)
            dot:Hide()
            tb.activeDot = dot
        end
        bar.tabs[idx] = tb
    end

    local function layoutHeaderTabs()
        local w = bar:GetWidth() or 400
        local pad = 2
        local gap = 3
        local closeReserve = 18 + pad + gap
        local avail = math.max(120, w - (pad * 2) - closeReserve - (gap * (#bar.tabs - 1)))
        local eachW = math.floor(avail / #bar.tabs)
        local x = pad
        for _, tb in ipairs(bar.tabs) do
            tb:ClearAllPoints()
            tb:SetSize(eachW, 16)
            tb:SetPoint("LEFT", bar, "LEFT", x, 0)
            x = x + eachW + gap
        end
    end
    bar:HookScript("OnSizeChanged", layoutHeaderTabs)
    layoutHeaderTabs()

    Drawer.headerBar = bar
    return bar
end

function Drawer:SyncTabs()
    local root = _G.LFGParentFrame
    local bar = self.headerBar
    if not (root and bar) then return end
    local activeID = 1
    if _G.LFGBrowseFrame and _G.LFGBrowseFrame:IsShown() then
        activeID = 2
    elseif _G.LFGWhoListFrame and _G.LFGWhoListFrame:IsShown() then
        activeID = 3
    end
    local hasActiveEntry = _G.C_LFGList and type(_G.C_LFGList.HasActiveEntryInfo) == "function"
        and _G.C_LFGList.HasActiveEntryInfo() == true
    for _, tb in ipairs(bar.tabs) do
        local isAct = (tb.tabID == activeID)
        if tb.tabID == 1 then
            tb.label:SetText(hasActiveEntry and (_G.LFG_LIST_EDIT or "Edit Listing") or (_G.LFG_LIST_TAB_1 or "Create Listing"))
            if tb.activeDot then tb.activeDot:SetShown(hasActiveEntry) end
        end
        if tb.activeBar then tb.activeBar:SetShown(isAct) end
        if isAct then
            tb.bg:SetColorTexture(isCharcoal() and 0.11 or 0.14, isCharcoal() and 0.12 or 0.10, isCharcoal() and 0.13 or 0.06, 0.96)
            tb.label:SetTextColor(1.0, 0.88, 0.56, 1.0)
        else
            tb.bg:SetColorTexture(cardFillRGBA())
            tb.label:SetTextColor(0.82, 0.76, 0.64, 0.90)
        end
    end
end

function Drawer:SuppressRootChrome()
    local root = _G.LFGParentFrame
    if not root then return end
    if _G.LFGParentFramePortrait then
        suppressElement(_G.LFGParentFramePortrait, false)
        hookSuppress(_G.LFGParentFramePortrait, false)
    end
    if _G.LFGParentFrameCloseButton then
        suppressElement(_G.LFGParentFrameCloseButton, true)
        hookSuppress(_G.LFGParentFrameCloseButton, true)
    end
    for _, key in ipairs({ "ListingTab", "BrowsingTab", "WhoListingTab", "Tab1", "Tab2", "Tab3" }) do
        local t = root[key]
        if t then
            suppressElement(t, false)
            hookSuppress(t, false)
        end
    end
end

function Drawer:SyncTheme()
    local root = _G.LFGParentFrame
    if not root then return end
    local skin = ns.DarkSkin
    if root._sqRootFill and skin and skin.StylePanelBackground then
        local border = skin.byFrame and skin.byFrame[root] and skin.byFrame[root].dialog
        if border then skin:StylePanelBackground(root._sqRootFill, border) end
    end
    if self.headerBar and self.headerBar.bg then
        self.headerBar.bg:SetColorTexture(headerFillRGBA())
        self.headerBar.closeBtn.bg:SetColorTexture(cardFillRGBA())
    end
    styleListingFrame()
    styleBrowseFrame()
    styleWhoFrame()
    self:SyncTabs()
end

function Drawer:EnsureInitialized()
    local root = _G.LFGParentFrame
    if not root then return end
    if inCombat() then self.pending = true; return end
    self.pending = false

    local skin = ns.DarkSkin
    if not self.initialized then
        self.initialized = true

        -- Single smoked Studio panel underlay on LFGParentFrame (which has no root Bg).
        local border = skin and skin:Panel(root, "dialog", 0)
        if not root._sqRootFill then
            local fill = root:CreateTexture(nil, "BACKGROUND", nil, -8)
            root._sqRootFill = fill
            if skin and border and skin.StylePanelBackground then
                skin:StylePanelBackground(fill, border)
            end
        end

        local bar = ensureHeaderBar(root)

        -- Keep border & cornerHost cleanly above LFG subframes, and TitlePlate above headerBar (zero clipping!).
        if border then
            local targetBorderLevel = math.max((border:GetFrameLevel() or 1), 512)
            border:SetFrameLevel(targetBorderLevel)
            if border.cornerHost then
                border.cornerHost:SetFrameLevel(targetBorderLevel + 4)
            end
        end

        -- 3D beaten-brass top plaque centered on the walnut beam.
        if skin and type(skin.TitlePlate) == "function" then
            local plate = skin:TitlePlate(root, nil, "Group Finder")
            if plate then
                plate.levelAnchor = bar
                plate.levelOffset = 6
                plate.yLift = -0.5
                if plate.SetFrameLevel then
                    plate:SetFrameLevel(bar:GetFrameLevel() + 6)
                end
            end
        end

        if type(root.UpdateEyePortrait) == "function" then
            hooksecurefunc(root, "UpdateEyePortrait", function()
                Drawer:SuppressRootChrome()
            end)
        end
        if type(root.UpdateTabs) == "function" then
            hooksecurefunc(root, "UpdateTabs", function()
                Drawer:SuppressRootChrome()
                Drawer:SyncTabs()
            end)
        end
        root:HookScript("OnShow", function()
            Drawer:SuppressRootChrome()
            if not inCombat() then
                if Drawer.headerBar and Drawer.headerBar.closeBtn and _G.LFGParentFrameCloseButton then
                    Drawer.headerBar.closeBtn:SetAttribute("type", "click")
                    Drawer.headerBar.closeBtn:SetAttribute("clickbutton", _G.LFGParentFrameCloseButton)
                end
                C_Timer.After(0, function()
                    if inCombat() or not root:IsShown() then return end
                    if ns.CharacterDock and type(ns.CharacterDock.CloseHub) == "function" and ns.CharacterDock:IsShown() then
                        pcall(ns.CharacterDock.CloseHub, ns.CharacterDock)
                    end
                    if _G.SocialUIFrame and _G.SocialUIFrame:IsShown() and type(_G.HideUIPanel) == "function" then
                        pcall(_G.HideUIPanel, _G.SocialUIFrame)
                    end
                    local chat = skin and skin.chatPanel
                    if chat and skin.MatchBorderScale then
                        skin:MatchBorderScale(root, chat, "dialog")
                    end
                    if ns.LayoutWindows and type(ns.LayoutWindows.Restate) == "function" then
                        ns.LayoutWindows:Restate()
                    end
                    Drawer:SuppressRootChrome()
                    Drawer:SyncTheme()
                end)
            end
            Drawer:SyncTheme()
        end)
        for _, sub in ipairs({ _G.LFGListingFrame, _G.LFGBrowseFrame, _G.LFGWhoListFrame }) do
            if sub and sub.HookScript then
                sub:HookScript("OnShow", function()
                    Drawer:SuppressRootChrome()
                    Drawer:SyncTabs()
                end)
            end
        end
        if skin and skin.OnTheme then
            skin:OnTheme(function() Drawer:SyncTheme() end)
        end
    end

    self:SuppressRootChrome()
    self:SyncTheme()
end

local events = CreateFrame("Frame")
events:RegisterEvent("PLAYER_LOGIN")
events:RegisterEvent("ADDON_LOADED")
events:RegisterEvent("PLAYER_REGEN_ENABLED")
events:RegisterEvent("LFG_LIST_ACTIVE_ENTRY_UPDATE")
events:SetScript("OnEvent", function(_, event, arg1)
    if event == "LFG_LIST_ACTIVE_ENTRY_UPDATE" then
        Drawer:SyncTabs()
        return
    end
    if event == "ADDON_LOADED" and arg1 ~= "Blizzard_GroupFinder_VanillaStyle" and not _G.LFGParentFrame then
        return
    end
    if _G.LFGParentFrame and (not Drawer.initialized or Drawer.pending or event == "ADDON_LOADED") then
        C_Timer.After(0, function() Drawer:EnsureInitialized() end)
    end
end)
