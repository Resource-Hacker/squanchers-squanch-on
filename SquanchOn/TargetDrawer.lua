-- SPDX-License-Identifier: MIT
-- Quest NPC dialogues (QuestFrame, GossipFrame) and Vendors (MerchantFrame)
-- open upward from the Target unit frame mover as width-matched drawers.
-- Native panels keep their content, scripts, visibility and close behavior.
local _, ns = ...
local Drawer = {
    windows = {
        QuestFrame = true,
        GossipFrame = true,
        MerchantFrame = true,
        ClassTrainerFrame = true,
        PetStableFrame = true,
        StableFrame = true,
        GuildRegistrarFrame = true,
        TabardFrame = true,
        PetitionFrame = true,
    },
    hooked = setmetatable({}, { __mode = 'k' }),
    applying = setmetatable({}, { __mode = 'k' }),
    appliedScale = setmetatable({}, { __mode = 'k' }),
    unclamped = setmetatable({}, { __mode = 'k' }),
    settleQueued = setmetatable({}, { __mode = 'k' }),
    settleTries = setmetatable({}, { __mode = 'k' }),
    textQueued = setmetatable({}, { __mode = 'k' }),
    scrollHooks = setmetatable({}, { __mode = 'k' }),
    anchorHooks = setmetatable({}, { __mode = 'k' }),
    queuedFrames = {},
}
ns.TargetDrawer = Drawer

local WINDOW_ORDER = {
    'QuestFrame',
    'GossipFrame',
    'MerchantFrame',
    'ClassTrainerFrame',
    'PetStableFrame',
    'StableFrame',
    'GuildRegistrarFrame',
    'TabardFrame',
    'PetitionFrame',
}
local FALLBACK_SIZES = {
    QuestFrame = { 338, 424 },
    GossipFrame = { 338, 424 },
    MerchantFrame = { 336, 444 },
    ClassTrainerFrame = { 338, 424 },
    PetStableFrame = { 338, 424 },
    StableFrame = { 338, 424 },
    GuildRegistrarFrame = { 338, 424 },
    TabardFrame = { 338, 424 },
    PetitionFrame = { 338, 424 },
}
local MIN_SCALE, MAX_SCALE = 0.42, 1.25
local MIN_AVAIL_HEIGHT_PX = 180
local SKYLINE_FALLBACK_PX = 12
local BAGS_GAP_PX = 2
local TOP_SCREEN_MARGIN_PX = 28
local TITLE_HEADROOM_UI = 16
local SCALE_DEADBAND = 0.0005
local POINT_DEADBAND = 0.05

local function finite(n)
    return type(n) == 'number' and n == n and n ~= math.huge and n ~= -math.huge
end

local function validRect(rect)
    return type(rect) == 'table' and finite(rect.x) and finite(rect.y)
        and finite(rect.w) and finite(rect.h) and rect.w > 0 and rect.h > 0
end

local function restricted(frame)
    return (frame.IsProtected and frame:IsProtected())
        or (frame.IsAnchoringRestricted and frame:IsAnchoringRestricted())
        or false
end

local function setPoint(frame, ...)
    local clear = frame.ClearAllPointsBase or frame.ClearAllPoints
    local set = frame.SetPointBase or frame.SetPoint
    clear(frame)
    set(frame, ...)
end

local function sameSinglePoint(frame, point, relative, relPoint, x, y)
    if not (frame.GetNumPoints and frame.GetPoint) then return false end
    if frame:GetNumPoints() ~= 1 then return false end
    local curPoint, curRel, curRelPoint, curX, curY = frame:GetPoint(1)
    return curPoint == point and curRel == relative and curRelPoint == relPoint
        and math.abs((curX or 0) - x) <= POINT_DEADBAND
        and math.abs((curY or 0) - y) <= POINT_DEADBAND
end

local function windowName(frame)
    if not frame then return nil end
    if frame == _G.QuestFrame then return 'QuestFrame' end
    if frame == _G.GossipFrame then return 'GossipFrame' end
    if frame == _G.MerchantFrame then return 'MerchantFrame' end
    local name = frame.GetName and frame:GetName()
    if type(name) == 'string' and Drawer.windows[name]
        and (_G[name] == nil or _G[name] == frame) then
        return name
    end
    return nil
end

local function readRect(frame)
    local editor = ns.LayoutEditor
    if not (frame and editor and editor.Rect) then return nil end
    local ok, rect = pcall(editor.Rect, editor, frame)
    if ok and validRect(rect) then return rect end
    return nil
end

local function rimPad(styleName, fallback)
    local skin = ns.DarkSkin
    if skin and skin.RimOuterWidth then
        return skin:RimOuterWidth(styleName)
    end
    local styles = skin and skin.styles
    local spec = styles and styles[styleName]
    if spec and finite(spec.offset) and finite(spec.edge) then
        return math.max(0, spec.offset - spec.edge * 4.5 / 13)
    end
    return fallback
end

local function measureNativeSize(frame, name)
    local fb = FALLBACK_SIZES[name] or FALLBACK_SIZES.QuestFrame
    local w = frame.GetWidth and frame:GetWidth()
    local h = frame.GetHeight and frame:GetHeight()
    if not finite(w) or w <= 1 then w = fb[1] end
    if not finite(h) or h <= 1 then h = fb[2] end
    return w, h
end

local function merchantTabOverhang(frame, name)
    if name ~= 'MerchantFrame' then return 0 end
    local fBottom = frame.GetBottom and frame:GetBottom()
    local fScale = frame.GetEffectiveScale and frame:GetEffectiveScale()
    local maxOverhang = 0
    local foundTab = false
    for i = 1, 2 do
        local tab = _G['MerchantFrameTab' .. i]
        if tab and tab.IsShown and tab:IsShown() then
            foundTab = true
            local tBottom = tab.GetBottom and tab:GetBottom()
            local tScale = (tab.GetEffectiveScale and tab:GetEffectiveScale()) or fScale
            if finite(fBottom) and finite(tBottom)
                and finite(fScale) and finite(tScale) and fScale > 0 and tScale > 0 then
                local overhang = fBottom - tBottom * (tScale / fScale)
                if overhang > maxOverhang and overhang <= 80 then
                    maxOverhang = overhang
                end
            end
        end
    end
    if maxOverhang > 0 then return maxOverhang end
    if foundTab then return 28 end
    return 0
end

local function skylineTop()
    local lw = ns.LayoutWindows
    local charFrame = _G.CharacterFrame
    if lw and charFrame then
        if lw.BaselineDrawerTop then
            local ok, top = pcall(lw.BaselineDrawerTop, lw, charFrame)
            if ok and finite(top) then return top end
        end
        if lw.DrawerTop then
            local ok, top = pcall(lw.DrawerTop, lw, charFrame)
            if ok and finite(top) then return top end
        end
    end
    return SKYLINE_FALLBACK_PX
end

local function isTabButton(button, tabs)
    if tabs[button] then return true end
    local name = button.GetName and button:GetName()
    return type(name) == 'string' and name:find('Tab%d*$') ~= nil
end

-- Unprotected, always-visible Target mover matching SquanchOnUF_Target's exact
-- size and TOPLEFT. Falls back to the unit frame only if no mover exists yet.
function Drawer:Anchor()
    local uf = ns.UnitFrames
    local mover = (uf and uf.movers and uf.movers.target) or _G.SquanchOnUF_TargetMover
    if mover then return mover end
    return (uf and uf.frames and uf.frames.target) or _G.SquanchOnUF_Target
end

function Drawer:Owns(frame)
    if ns.DialogueUI and ns.DialogueUI:IsReplacing(frame) then return false end
    local name = windowName(frame)
    if not name then return false end
    local lw = ns.LayoutWindows
    if not (lw and lw.Setting and lw:Setting('drawers')) then return false end
    local editor = ns.LayoutEditor
    if not editor then return false end
    local anchor = self:Anchor()
    if not anchor or not readRect(anchor) then return false end
    return true
end

function Drawer:RefreshText(frame)
    local text = ns.NativeText
    if not (text and frame and frame:IsVisible()) then return end
    if not self:Owns(frame) then return end
    local tabs = {}
    for _, list in ipairs({ frame.Tabs, frame.tabs, frame.TabSystem and frame.TabSystem.tabs }) do
        if type(list) == 'table' then
            for _, tab in ipairs(list) do tabs[tab] = true end
        end
    end
    local count = 0
    local function visit(node, depth)
        if depth > 8 or count >= 1000 or not node then return end
        if node.IsForbidden and node:IsForbidden() then return end
        count = count + 1
        local isButton = node ~= frame and node.IsObjectType and node:IsObjectType('Button')
        if isButton and text.Button then
            pcall(text.Button, text, node, isTabButton(node, tabs))
        end
        if text.Frame then pcall(text.Frame, text, node) end
        if node.GetChildren then
            for _, child in ipairs({ node:GetChildren() }) do
                visit(child, depth + 1)
            end
        end
    end
    visit(frame, 0)
end

function Drawer:QueueText(frame)
    if not frame or self.textQueued[frame] then return end
    self.textQueued[frame] = true
    C_Timer.After(0, function()
        self.textQueued[frame] = nil
        if frame:IsVisible() and self:Owns(frame) then
            self:RefreshText(frame)
        end
    end)
end

function Drawer:MeasureSlot()
    local editor = ns.LayoutEditor
    if not (editor and editor.Metrics) then return nil end
    local anchor = self:Anchor()
    local moverRect = readRect(anchor)
    if not moverRect then return nil end
    local pw, ph, ux, uy = editor:Metrics()
    local uiScale = UIParent and UIParent.GetEffectiveScale and UIParent:GetEffectiveScale()
    local moverScale = anchor.GetEffectiveScale and anchor:GetEffectiveScale()
    if not (finite(pw) and pw > 0 and finite(ph) and ph > 0 and finite(ux) and finite(uy) and ux > 0 and uy > 0
        and finite(uiScale) and uiScale > 0 and finite(moverScale) and moverScale > 0) then
        return nil
    end

    local skin = ns.DarkSkin
    local unitPad = rimPad('unit', 7.5)
    local dialogPad = rimPad('dialog', 0.5)
    local moverRelScale = moverScale / uiScale

    local uf = ns.UnitFrames
    local unitFrame = (uf and uf.frames and uf.frames.target) or _G.SquanchOnUF_Target
    local ufScale = (unitFrame and unitFrame.GetEffectiveScale and unitFrame:GetEffectiveScale()) or moverScale
    if not finite(ufScale) or ufScale <= 0 then ufScale = moverScale end
    local hasUnitBorder = skin and skin.RimOuterPixels and unitFrame
        and skin.byFrame and skin.byFrame[unitFrame] and skin.byFrame[unitFrame].unit
    local unitOuterEff = hasUnitBorder and skin:RimOuterPixels(unitFrame, 'unit') or (unitPad * moverScale)
    local unitOuterX_px = unitOuterEff / uiScale * ux
    local unitOuterY_px = unitOuterEff / uiScale * uy
    local insetU = (anchor ~= unitFrame and unitFrame and finite(unitFrame.squancherExtraInset) and unitFrame.squancherExtraInset > 0)
        and unitFrame.squancherExtraInset or 0
    local insetX_px = insetU * (ufScale / uiScale) * ux
    local insetY_px = insetU * (ufScale / uiScale) * uy

    local targetOuterLeft_px  = moverRect.x + insetX_px - unitOuterX_px
    local targetOuterRight_px = moverRect.x + moverRect.w - insetX_px + unitOuterX_px
    local targetOuterW_px     = targetOuterRight_px - targetOuterLeft_px
    local targetTop_px        = moverRect.y + insetY_px - unitOuterY_px

    local anchorTop_px = targetTop_px
    local bagsFrame = ns.Bags and ns.Bags.frame
    if bagsFrame and bagsFrame:IsVisible() then
        local bagsRect = readRect(bagsFrame)
        if bagsRect then
            local bagsScale = (bagsFrame.GetEffectiveScale and bagsFrame:GetEffectiveScale()) or uiScale
            if not finite(bagsScale) or bagsScale <= 0 then bagsScale = uiScale end
            local bagsOuterEff = (skin and skin.RimOuterPixels)
                and skin:RimOuterPixels(bagsFrame, 'dialog')
                or (dialogPad * bagsScale)
            local bagsOuterX_px = bagsOuterEff / uiScale * ux
            local bagsOuterY_px = bagsOuterEff / uiScale * uy
            -- Clear Bags' floating TitlePlate (18u tall at TOP -4 -> 14u above top edge + rim).
            local bagsTitleClearY_px = math.max(bagsOuterY_px, 16 * (bagsScale / uiScale) * uy)
            if (bagsRect.x - bagsOuterX_px) < targetOuterRight_px
                and (bagsRect.x + bagsRect.w + bagsOuterX_px) > targetOuterLeft_px
                and (bagsRect.y - bagsTitleClearY_px) < anchorTop_px then
                anchorTop_px = math.min(anchorTop_px, bagsRect.y - bagsTitleClearY_px - BAGS_GAP_PX)
            end
        end
    end

    local skylineTopPx = skylineTop()
    local availH_px = math.max(MIN_AVAIL_HEIGHT_PX, anchorTop_px - skylineTopPx)
    local targetOuterW_ui = targetOuterW_px / ux
    local availH_ui = availH_px / uy

    return {
        anchor = anchor,
        unitFrame = unitFrame,
        moverRect = moverRect,
        pw = pw,
        ph = ph,
        ux = ux,
        uy = uy,
        uiScale = uiScale,
        moverScale = moverScale,
        moverRelScale = moverRelScale,
        targetOuterLeft_px = targetOuterLeft_px,
        targetOuterRight_px = targetOuterRight_px,
        targetOuterW_px = targetOuterW_px,
        targetOuterW_ui = targetOuterW_ui,
        anchorTop_px = anchorTop_px,
        skylineTopPx = skylineTopPx,
        availH_px = availH_px,
        availH_ui = availH_ui,
    }
end

function Drawer:PlaceDocked(frame, panelW, slot, opts)
    if not frame then return { ok = false } end
    slot = slot or self:MeasureSlot()
    if not slot then return { ok = false } end
    opts = opts or {}

    local combat = InCombatLockdown()
    if combat and restricted(frame) then
        self.pending = true
        return { ok = false }
    end
    local byRect = combat and restricted(slot.anchor)
    if byRect then self.pending = true end

    self:EnsureBagsHook()
    self:EnsureAnchorHook()

    local nativeW = (finite(panelW) and panelW > 1) and panelW or (frame.GetWidth and frame:GetWidth()) or 338
    local nativeH = (finite(opts.nativeH) and opts.nativeH > 1) and opts.nativeH or (frame.GetHeight and frame:GetHeight()) or 424
    local tabOverhang = (finite(opts.tabOverhang) and opts.tabOverhang > 0) and opts.tabOverhang or 0

    local skin = ns.DarkSkin
    local dialogPad = rimPad('dialog', 0.5)
    local refBorderRel = (skin and skin.isStudio) and 1 or slot.moverRelScale
    local beamOut_ui = (dialogPad + 4.0) * refBorderRel
    local scaleForWidth, scaleForHeight
    if skin and skin.RimOuterPixels and nativeW > 60 then
        scaleForWidth = (slot.targetOuterW_ui - 2 * beamOut_ui) / math.max(40, nativeW - 8.0)
        scaleForHeight = (slot.availH_ui - 2 * beamOut_ui) / math.max(40, nativeH - 8.0)
        if tabOverhang > 0 then
            scaleForHeight = math.min(scaleForHeight, (slot.availH_ui - beamOut_ui) / math.max(40, nativeH - 4.0 + tabOverhang))
        end
    else
        scaleForWidth = slot.targetOuterW_ui / (nativeW + 2 * dialogPad)
        scaleForHeight = slot.availH_ui / (nativeH + dialogPad + math.max(dialogPad, tabOverhang))
    end
    local rawScale = opts.widthOnly and scaleForWidth or math.min(scaleForWidth, scaleForHeight)
    local targetScale = math.max(MIN_SCALE, math.min(MAX_SCALE, rawScale))
    if not finite(targetScale) or targetScale <= 0 then return { ok = false } end

    local placedScale, placedRelScale, placedDefaultH, placedMaxH
    self.applying[frame] = true
    local ok, err = pcall(function()
        if frame.SetClampedToScreen then
            frame:SetClampedToScreen(false)
            self.unclamped[frame] = true
        end
        local parent = frame.GetParent and frame:GetParent()
        local parentScale = (parent and parent.GetEffectiveScale and parent:GetEffectiveScale()) or slot.uiScale
        if not finite(parentScale) or parentScale <= 0 then parentScale = slot.uiScale end
        local desiredLocalScale = targetScale * slot.uiScale / parentScale
        local currentScale = frame.GetScale and frame:GetScale() or 1
        if math.abs(currentScale - desiredLocalScale) > SCALE_DEADBAND then
            frame:SetScale(desiredLocalScale)
        end
        placedScale = frame.GetScale and frame:GetScale() or desiredLocalScale
        self.appliedScale[frame] = placedScale
        if opts.ensurePanel ~= false and skin and skin.Panel
            and not (skin.byFrame and skin.byFrame[frame] and skin.byFrame[frame].dialog) and not combat then
            skin:Panel(frame, 'dialog', 0)
        end
        if skin and skin.MatchBorderScale then
            skin:MatchBorderScale(frame, slot.anchor, 'dialog')
        end

        local effScale = (frame.GetEffectiveScale and frame:GetEffectiveScale())
            or (placedScale * parentScale)
        if not finite(effScale) or effScale <= 0 then effScale = targetScale * slot.uiScale end
        placedRelScale = effScale / slot.uiScale
        local frameScaleX_px = placedRelScale * slot.ux
        local frameScaleY_px = placedRelScale * slot.uy

        local dialogOuterEff = (skin and skin.RimOuterPixels)
            and skin:RimOuterPixels(frame, 'dialog')
            or (dialogPad * effScale)
        local dialogOuterX_px = dialogOuterEff / slot.uiScale * slot.ux
        local dialogOuterY_px = dialogOuterEff / slot.uiScale * slot.uy
        local drawerOuterW_px = nativeW * frameScaleX_px + 2 * dialogOuterX_px
        local centerShift_px = (slot.targetOuterW_px - drawerOuterW_px) / 2
        local frameLeft_px = slot.targetOuterLeft_px + centerShift_px + dialogOuterX_px
        local bottomClearance_px = math.max(dialogOuterY_px, tabOverhang * frameScaleY_px)
        local frameBottom_px = slot.anchorTop_px - bottomClearance_px

        local topCeiling_px = TOP_SCREEN_MARGIN_PX + (TITLE_HEADROOM_UI * slot.uy) + dialogOuterY_px
        local maxH_px = frameBottom_px - topCeiling_px
        placedMaxH = math.max(240, math.floor(maxH_px / frameScaleY_px))
        local defaultH_px = frameBottom_px - dialogOuterY_px - slot.skylineTopPx
        placedDefaultH = math.max(240, math.min(placedMaxH, math.floor(defaultH_px / frameScaleY_px)))

        if byRect then
            local bx = frameLeft_px / frameScaleX_px
            local by = (slot.ph - frameBottom_px) / frameScaleY_px
            if not sameSinglePoint(frame, 'BOTTOMLEFT', UIParent, 'BOTTOMLEFT', bx, by) then
                setPoint(frame, 'BOTTOMLEFT', UIParent, 'BOTTOMLEFT', bx, by)
            end
        else
            local xOff = (frameLeft_px - slot.moverRect.x) / frameScaleX_px
            local yOff = (slot.moverRect.y - frameBottom_px) / frameScaleY_px
            if not sameSinglePoint(frame, 'BOTTOMLEFT', slot.anchor, 'TOPLEFT', xOff, yOff) then
                setPoint(frame, 'BOTTOMLEFT', slot.anchor, 'TOPLEFT', xOff, yOff)
            end
        end
    end)
    self.applying[frame] = nil
    if not ok then
        if geterrorhandler then geterrorhandler()(err) end
        return { ok = false, err = err }
    end
    return {
        ok = true,
        scale = placedScale,
        frameRelScale = placedRelScale,
        anchor = slot.anchor,
        byRect = byRect,
        defaultH = placedDefaultH,
        maxH = placedMaxH,
    }
end

function Drawer:Fit(frame)
    if not frame then return self:FitAll() end
    if self.applying[frame] then return false end
    if not self:Owns(frame) then
        if self.unclamped[frame] and not (InCombatLockdown() and restricted(frame)) then
            self.unclamped[frame] = nil
            if frame.SetClampedToScreen then frame:SetClampedToScreen(true) end
        end
        return false
    end
    if not frame:IsVisible() then return false end
    self:EnsureBagsHook()
    self:EnsureAnchorHook()
    local slot = self:MeasureSlot()
    if not slot then return false end
    local name = windowName(frame)
    local nativeW, nativeH = measureNativeSize(frame, name)
    local tabOverhang = merchantTabOverhang(frame, name)
    local res = self:PlaceDocked(frame, nativeW, slot, {
        nativeH = nativeH,
        tabOverhang = tabOverhang,
        widthOnly = false,
    })
    if not (res and res.ok) then
        return false, res and res.err
    end
    return true
end

function Drawer:FitAll()
    for _, name in ipairs(WINDOW_ORDER) do
        local frame = _G[name]
        if frame and frame:IsVisible() and self:Owns(frame) then
            self:Fit(frame)
        end
    end
    if not (ns.DrawerMotion and ns.DrawerMotion.settling)
        and ns.DialogueUI and ns.DialogueUI.RefitDocked then
        ns.DialogueUI:RefitDocked()
    end
end

local function flushQueue()
    Drawer.queued = nil
    local all = Drawer.queuedAll
    Drawer.queuedAll = nil
    if all then
        for k in pairs(Drawer.queuedFrames) do Drawer.queuedFrames[k] = nil end
        Drawer:FitAll()
        return
    end
    local pending = {}
    for frame in pairs(Drawer.queuedFrames) do
        pending[#pending + 1] = frame
        Drawer.queuedFrames[frame] = nil
    end
    for _, frame in ipairs(pending) do
        if frame:IsVisible() and Drawer:Owns(frame) then
            Drawer:Fit(frame)
        end
    end
end

function Drawer:Queue(frame)
    if ns.DrawerMotion and ns.DrawerMotion.settling then return end
    if frame then
        if self.applying[frame] then return end
        self.queuedFrames[frame] = true
    else
        if next(self.applying) ~= nil then return end
        self.queuedAll = true
    end
    if self.queued then return end
    self.queued = true
    C_Timer.After(0, flushQueue)
end

function Drawer:QueueAll()
    self:Queue(nil)
end

function Drawer:QueueSettle(frame)
    local tries = self.settleTries[frame] or 0
    if self.settleQueued[frame] or tries >= 3 then return end
    self.settleQueued[frame] = true
    self.settleTries[frame] = tries + 1
    C_Timer.After(0, function()
        self.settleQueued[frame] = nil
        if frame:IsVisible() and self:Owns(frame) then
            self:Fit(frame)
        end
    end)
end

function Drawer:Restate()
    for _, name in ipairs(WINDOW_ORDER) do
        local frame = _G[name]
        if frame and frame:IsVisible() and self:Owns(frame) then
            self:Fit(frame)
            self.settleTries[frame] = nil
            self:QueueSettle(frame)
        end
    end
    if not (ns.DrawerMotion and ns.DrawerMotion.settling)
        and ns.DialogueUI and ns.DialogueUI.RefitDocked then
        ns.DialogueUI:RefitDocked()
    end
end

function Drawer:EnsureBagsHook()
    local bags = ns.Bags
    if not bags then return end
    if not self.bagsLayoutHooked and type(bags.Layout) == 'function' then
        self.bagsLayoutHooked = true
        hooksecurefunc(bags, 'Layout', function() self:QueueAll() end)
    end
    local bf = bags.frame
    if bf and not self.bagsFrameHooked then
        self.bagsFrameHooked = true
        bf:HookScript('OnShow', function() self:QueueAll() end)
        bf:HookScript('OnHide', function() self:QueueAll() end)
        bf:HookScript('OnSizeChanged', function() self:QueueAll() end)
    end
end

function Drawer:EnsureAnchorHook()
    local anchor = self:Anchor()
    if anchor and not self.anchorHooks[anchor] then
        self.anchorHooks[anchor] = true
        if anchor.HookScript then
            anchor:HookScript('OnSizeChanged', function() self:QueueAll() end)
        end
        local function onAnchorPoint()
            self:QueueAll()
        end
        if type(anchor.SetPoint) == 'function' then
            hooksecurefunc(anchor, 'SetPoint', onAnchorPoint)
        end
        if type(anchor.SetPointBase) == 'function' then
            hooksecurefunc(anchor, 'SetPointBase', onAnchorPoint)
        end
    end
    local uf = ns.UnitFrames
    if uf then
        if not self.ufPlaceHooked and type(uf.PlaceMover) == 'function' then
            self.ufPlaceHooked = true
            hooksecurefunc(uf, 'PlaceMover', function(_, key)
                if key == nil or key == 'target' then
                    self:EnsureAnchorHook()
                    self:QueueAll()
                end
            end)
        end
        if not self.ufUpdateHooked and type(uf.Update_AllFrames) == 'function' then
            self.ufUpdateHooked = true
            hooksecurefunc(uf, 'Update_AllFrames', function()
                self:EnsureAnchorHook()
                self:QueueAll()
            end)
        end
    end
end

function Drawer:EnsureContentHooks(frame)
    if not self.questInfoHooked and type(_G.QuestInfo_Display) == 'function' then
        self.questInfoHooked = true
        hooksecurefunc('QuestInfo_Display', function()
            local qf = _G.QuestFrame
            if qf and qf:IsVisible() and self:Owns(qf) then
                self:QueueText(qf)
            end
        end)
    end
    if not self.merchantUpdateHooked and type(_G.MerchantFrame_Update) == 'function' then
        self.merchantUpdateHooked = true
        hooksecurefunc('MerchantFrame_Update', function()
            local mf = _G.MerchantFrame
            if mf and mf:IsVisible() and self:Owns(mf) then
                self:Queue(mf)
                self:QueueText(mf)
            end
        end)
    end
    local gf = (frame == _G.GossipFrame and frame) or _G.GossipFrame
    if gf then
        local panel = gf.GreetingPanel
        local box = panel and panel.ScrollBox
        if box and not self.scrollHooks[box] then
            self.scrollHooks[box] = true
            if type(box.Update) == 'function' then
                hooksecurefunc(box, 'Update', function()
                    if gf:IsVisible() and self:Owns(gf) then self:QueueText(gf) end
                end)
            end
            if type(box.SetDataProvider) == 'function' then
                hooksecurefunc(box, 'SetDataProvider', function()
                    if gf:IsVisible() and self:Owns(gf) then self:QueueText(gf) end
                end)
            end
        end
        if type(gf.Update) == 'function' and not self.scrollHooks[gf] then
            self.scrollHooks[gf] = true
            hooksecurefunc(gf, 'Update', function()
                if gf:IsVisible() and self:Owns(gf) then self:QueueText(gf) end
            end)
        end
    end
end

function Drawer:HookWindow(frame)
    if not frame or (frame.IsForbidden and frame:IsForbidden()) or self.hooked[frame] then return end
    self.hooked[frame] = true
    if ns.NativeText and ns.NativeText.ScaledRoot then
        ns.NativeText:ScaledRoot(frame)
    end
    self:EnsureContentHooks(frame)

    frame:HookScript('OnShow', function()
        self:EnsureBagsHook()
        self:EnsureAnchorHook()
        self:EnsureContentHooks(frame)
        if not self:Owns(frame) then
            if self.unclamped[frame] and not (InCombatLockdown() and restricted(frame)) then
                self.unclamped[frame] = nil
                if frame.SetClampedToScreen then frame:SetClampedToScreen(true) end
            end
            return
        end
        if ns.DialogueUI and ns.DialogueUI.IsPreviewOrClosing and ns.DialogueUI:IsPreviewOrClosing() then
            ns.DialogueUI:HidePanel(true)
        end
        self:Fit(frame)
        local anchor = self:Anchor()
        if ns.DrawerMotion and anchor then
            ns.DrawerMotion:Open(frame, anchor, frame, 'dialog')
        end
        self.settleTries[frame] = nil
        self:QueueSettle(frame)
        self:QueueText(frame)
    end)

    frame:HookScript('OnSizeChanged', function()
        if self.applying[frame] or (ns.DrawerMotion and ns.DrawerMotion.settling) then return end
        if frame:IsVisible() and self:Owns(frame) then self:Queue(frame) end
    end)

    local function onPoint()
        if self.applying[frame] or (ns.DrawerMotion and ns.DrawerMotion.settling) then return end
        if frame:IsVisible() and self:Owns(frame) then self:Queue(frame) end
    end
    if type(frame.SetPoint) == 'function' then hooksecurefunc(frame, 'SetPoint', onPoint) end
    if type(frame.SetPointBase) == 'function' then hooksecurefunc(frame, 'SetPointBase', onPoint) end

    if type(frame.SetScale) == 'function' then
        hooksecurefunc(frame, 'SetScale', function()
            if self.applying[frame] or (ns.DrawerMotion and ns.DrawerMotion.settling) then return end
            local applied = self.appliedScale[frame]
            local current = frame.GetScale and frame:GetScale()
            if applied and current and math.abs(current - applied) <= SCALE_DEADBAND then return end
            if frame:IsVisible() and self:Owns(frame) then self:Queue(frame) end
        end)
    end

    if frame:IsVisible() and self:Owns(frame) then
        self:Fit(frame)
        self:QueueText(frame)
    end
end

function Drawer:Initialize()
    self:EnsureAnchorHook()
    self:EnsureBagsHook()
    if not self.panelsHooked then
        self.panelsHooked = true
        for _, name in ipairs({ 'ShowUIPanel', 'HideUIPanel', 'UpdateUIPanelPositions' }) do
            if type(_G[name]) == 'function' then
                hooksecurefunc(name, function() self:Restate() end)
            end
        end
    end
    if not self.chatHooked and ns.DarkSkin and type(ns.DarkSkin.LayoutChat) == 'function' then
        self.chatHooked = true
        hooksecurefunc(ns.DarkSkin, 'LayoutChat', function() self:QueueAll() end)
    end
    if not self.themeHooked and ns.DarkSkin and type(ns.DarkSkin.OnTheme) == 'function' then
        self.themeHooked = true
        ns.DarkSkin:OnTheme(function() self:QueueAll() end)
    end
    for _, name in ipairs(WINDOW_ORDER) do
        self:HookWindow(_G[name])
    end
    self:EnsureContentHooks()
    self.initialized = true
end

local events = CreateFrame('Frame')
for _, event in ipairs({
    'PLAYER_LOGIN', 'ADDON_LOADED', 'PLAYER_REGEN_ENABLED',
    'GOSSIP_SHOW', 'QUEST_DETAIL', 'QUEST_GREETING', 'QUEST_PROGRESS', 'QUEST_COMPLETE',
    'MERCHANT_SHOW', 'MERCHANT_CLOSED', 'TRAINER_SHOW', 'PET_STABLE_SHOW',
}) do
    pcall(events.RegisterEvent, events, event)
end
events:SetScript('OnEvent', function(_, event)
    if event == 'MERCHANT_SHOW' or event == 'MERCHANT_CLOSED'
        or event == 'GOSSIP_SHOW' or event == 'QUEST_DETAIL'
        or event == 'QUEST_GREETING' or event == 'QUEST_PROGRESS'
        or event == 'QUEST_COMPLETE' or event == 'TRAINER_SHOW'
        or event == 'PET_STABLE_SHOW' then
        Drawer:Initialize()
        Drawer:EnsureBagsHook()
        Drawer:QueueAll()
        for _, name in ipairs(WINDOW_ORDER) do
            local f = _G[name]
            if f and f:IsVisible() and Drawer:Owns(f) then
                Drawer:QueueText(f)
            end
        end
        return
    end
    if event == 'PLAYER_REGEN_ENABLED' then
        if not Drawer.pending then return end
        Drawer.pending = nil
        Drawer:Initialize()
        Drawer:FitAll()
        return
    end
    if event == 'ADDON_LOADED' and Drawer.initialized then
        for _, name in ipairs(WINDOW_ORDER) do Drawer:HookWindow(_G[name]) end
    end
    C_Timer.After(0, function() Drawer:Initialize() end)
end)
