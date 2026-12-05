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
    local styles = ns.DarkSkin and ns.DarkSkin.styles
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
    if lw and lw.DrawerTop and charFrame then
        local ok, top = pcall(lw.DrawerTop, lw, charFrame)
        if ok and finite(top) then return top end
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
    local anchor = self:Anchor()
    local moverRect = readRect(anchor)
    if not moverRect then return false end
    local combat = InCombatLockdown()
    if combat and restricted(frame) then
        self.pending = true
        return false
    end
    local byRect = combat and restricted(anchor)
    if byRect then self.pending = true end
    local editor = ns.LayoutEditor
    local _, ph, ux, uy = editor:Metrics()
    local uiScale = UIParent and UIParent.GetEffectiveScale and UIParent:GetEffectiveScale()
    local moverScale = anchor.GetEffectiveScale and anchor:GetEffectiveScale()
    if not (finite(ph) and finite(ux) and finite(uy) and ux > 0 and uy > 0
        and finite(uiScale) and uiScale > 0 and finite(moverScale) and moverScale > 0) then
        return false
    end
    local name = windowName(frame)
    local unitPad = rimPad('unit', 7.5)
    local dialogPad = rimPad('dialog', 0.5)
    local moverRelScale = moverScale / uiScale
    local moverScaleX_px = moverRelScale * ux
    local moverScaleY_px = moverRelScale * uy

    local targetOuterLeft_px = moverRect.x - unitPad * moverScaleX_px
    local targetOuterRight_px = moverRect.x + moverRect.w + unitPad * moverScaleX_px
    local targetOuterW_px = moverRect.w + 2 * unitPad * moverScaleX_px
    local targetTop_px = moverRect.y - unitPad * moverScaleY_px

    local anchorTop_px = targetTop_px
    local bagsFrame = ns.Bags and ns.Bags.frame
    if bagsFrame and bagsFrame:IsVisible() then
        local bagsRect = readRect(bagsFrame)
        if bagsRect
            and bagsRect.x < targetOuterRight_px
            and (bagsRect.x + bagsRect.w) > targetOuterLeft_px
            and bagsRect.y < anchorTop_px then
            anchorTop_px = math.min(anchorTop_px, bagsRect.y - BAGS_GAP_PX)
        end
    end

    local skylineTopPx = skylineTop()
    local availH_px = math.max(MIN_AVAIL_HEIGHT_PX, anchorTop_px - skylineTopPx)
    local targetOuterW_ui = targetOuterW_px / ux
    local availH_ui = availH_px / uy

    local nativeW, nativeH = measureNativeSize(frame, name)
    local tabOverhang = merchantTabOverhang(frame, name)
    local scaleForWidth = targetOuterW_ui / (nativeW + 2 * dialogPad)
    local scaleForHeight = availH_ui / (nativeH + tabOverhang)
    local targetScale = math.max(MIN_SCALE, math.min(MAX_SCALE, math.min(scaleForWidth, scaleForHeight)))
    if not finite(targetScale) or targetScale <= 0 then return false end

    self.applying[frame] = true
    local ok, err = pcall(function()
        if frame.SetClampedToScreen then
            frame:SetClampedToScreen(false)
            self.unclamped[frame] = true
        end
        local parent = frame.GetParent and frame:GetParent()
        local parentScale = (parent and parent.GetEffectiveScale and parent:GetEffectiveScale()) or uiScale
        if not finite(parentScale) or parentScale <= 0 then parentScale = uiScale end
        local desiredLocalScale = targetScale * uiScale / parentScale
        local currentScale = frame.GetScale and frame:GetScale() or 1
        if math.abs(currentScale - desiredLocalScale) > SCALE_DEADBAND then
            frame:SetScale(desiredLocalScale)
        end
        self.appliedScale[frame] = frame.GetScale and frame:GetScale() or desiredLocalScale

        local effScale = (frame.GetEffectiveScale and frame:GetEffectiveScale())
            or (self.appliedScale[frame] * parentScale)
        if not finite(effScale) or effScale <= 0 then effScale = targetScale * uiScale end
        local frameRelScale = effScale / uiScale
        local frameScaleX_px = frameRelScale * ux
        local frameScaleY_px = frameRelScale * uy

        local drawerOuterW_px = (nativeW + 2 * dialogPad) * frameScaleX_px
        local centerShift_px = (targetOuterW_px - drawerOuterW_px) / 2
        local frameLeft_px = targetOuterLeft_px + centerShift_px + dialogPad * frameScaleX_px
        local frameBottom_px = anchorTop_px - tabOverhang * frameScaleY_px

        if byRect then
            local bx = frameLeft_px / frameScaleX_px
            local by = (ph - frameBottom_px) / frameScaleY_px
            if not sameSinglePoint(frame, 'BOTTOMLEFT', UIParent, 'BOTTOMLEFT', bx, by) then
                setPoint(frame, 'BOTTOMLEFT', UIParent, 'BOTTOMLEFT', bx, by)
            end
        else
            local xOff = (frameLeft_px - moverRect.x) / frameScaleX_px
            local yOff = (moverRect.y - frameBottom_px) / frameScaleY_px
            if not sameSinglePoint(frame, 'BOTTOMLEFT', anchor, 'TOPLEFT', xOff, yOff) then
                setPoint(frame, 'BOTTOMLEFT', anchor, 'TOPLEFT', xOff, yOff)
            end
        end
    end)
    self.applying[frame] = nil
    if not ok then
        if geterrorhandler then geterrorhandler()(err) end
        return false, err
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
    if anchor and not self.anchorHooks[anchor] and anchor.HookScript then
        self.anchorHooks[anchor] = true
        anchor:HookScript('OnSizeChanged', function() self:QueueAll() end)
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
        if self.applying[frame] then return end
        if frame:IsVisible() and self:Owns(frame) then self:Queue(frame) end
    end)

    local function onPoint()
        if self.applying[frame] then return end
        if frame:IsVisible() and self:Owns(frame) then self:Queue(frame) end
    end
    if type(frame.SetPoint) == 'function' then hooksecurefunc(frame, 'SetPoint', onPoint) end
    if type(frame.SetPointBase) == 'function' then hooksecurefunc(frame, 'SetPointBase', onPoint) end

    if type(frame.SetScale) == 'function' then
        hooksecurefunc(frame, 'SetScale', function()
            if self.applying[frame] then return end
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
