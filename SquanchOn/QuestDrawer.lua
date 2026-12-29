-- SPDX-License-Identifier: MIT
-- One attached presentation owner; Blizzard retains quest rows/items and input.
local _,ns=...
local Drawer={pending=false,contentPadding=22}
ns.QuestDrawer=Drawer
local events=CreateFrame('Frame')

-- Session-only presentation state. Native methods and bookkeeping stay untouched.
local collapsedQuests={}
local entryRecords=setmetatable({},{__mode='k'})
local hiddenRegions=setmetatable({},{__mode='k'})
local function restoreRegion(region)
    local alpha=hiddenRegions[region]
    if alpha~=nil then region:SetAlpha(alpha);hiddenRegions[region]=nil end
end
function Drawer:RestoreQuestBodies()
    for region in pairs(hiddenRegions) do restoreRegion(region) end
end
function Drawer:FitPlayButtons(block)
    if not block or InCombatLockdown() then return end
    for _,child in ipairs({block:GetChildren()}) do
        if child:IsObjectType('Button') and type(child.setPlayState)=='function' and type(child.SetBox)=='function' then
            local function fitPlayBtn(btn)
                if btn._sqFitting then return end
                btn._sqFitting=true
                btn:SetScale(0.70)
                local edge=block.rightEdgeFrame
                btn:ClearAllPoints()
                if edge and edge:IsShown() then
                    btn:SetPoint('TOPRIGHT',edge,'BOTTOMRIGHT',0,-2)
                else
                    btn:SetPoint('TOPRIGHT',block,'TOPRIGHT',-1,-1)
                end
                btn._sqFitting=nil
            end
            if not child._sqPlayFitted then
                child._sqPlayFitted=true
                hooksecurefunc(child,'SetPoint',function(btn) fitPlayBtn(btn) end)
                child:HookScript('OnShow',function(btn) fitPlayBtn(btn) end)
            end
            fitPlayBtn(child)
        end
    end
end
function Drawer:InstallQuestEntries()
    if self.questEntries or not QuestObjectiveTracker then return end
    self.questEntries=QuestObjectiveTracker
    -- GetBlock calls AnchorBlock before SetHeader/AddObjective measure their
    -- strings. Use the drawer's actual content bounds at that native edge;
    -- moving blocks only after measurement leaves heights for another width.
    hooksecurefunc(self.questEntries,'AnchorBlock',function(module,block)
        if not self.ready or InCombatLockdown() then return end
        block:SetPoint('LEFT',module,'LEFT',0,0)
        if not block.fixedWidth then block:SetPoint('RIGHT',module,'RIGHT',0,0) end
    end)
    if type(self.questEntries.AddBlock)=='function' then
        hooksecurefunc(self.questEntries,'AddBlock',function(_,block)
            if not self.ready then return end
            C_Timer.After(0,function() self:FitPlayButtons(block) end)
        end)
    end
    -- Release is posthooked, never replaced: restore owned alpha before a pooled
    -- region can be acquired by another module, and hide our pooled block button.
    hooksecurefunc(ObjectiveTrackerManager,'ReleaseFrame',function(_,frame)
        restoreRegion(frame)
        local record=entryRecords[frame]
        if record then record.button:Hide(); if record.divider then record.divider:Hide() end end
    end)
end
function Drawer:FitQuestEntries()
    if InCombatLockdown() then self.fitPending=true;return end
    local module=self.questEntries
    if not module then return end
    self:RestoreQuestBodies()
    module.Header:Hide()
    local block,previous,total=module.firstBlock,nil,0
    while block do
        local nextBlock=block.nextBlock
        if block.used and block.HeaderText and block.HeaderButton then
            local record=entryRecords[block]
            if not record then
                record={}
                entryRecords[block]=record
                local button=CreateFrame('Button',nil,block)
                record.button=button
                button:SetSize(12,12)
                button:SetPoint('TOPRIGHT',block.HeaderText,'TOPLEFT',-2,0)
                button:SetFrameLevel(block.HeaderButton:GetFrameLevel()+1)
                local text=button:CreateFontString(nil,'OVERLAY','GameFontNormal')
                text:SetAllPoints(button)
                if ns.NativeText then ns.NativeText:Header(text,'questHeader') end
                record.text=text
                button:SetScript('OnClick',function()
                    if InCombatLockdown() then return end
                    local id=button:GetParent().id
                    if not id then return end
                    collapsedQuests[id]=not collapsedQuests[id] or nil
                    module:MarkDirty()
                    self:RequestLayout()
                end)
            end
            -- A hairline gold rule between one quest and the next, fading out
            -- toward both ends (two gradient halves, one screen pixel tall).
            if not record.divider then
                local holder=CreateFrame('Frame',nil,block)
                holder.left=holder:CreateTexture(nil,'ARTWORK')
                holder.right=holder:CreateTexture(nil,'ARTWORK')
                for _,half in ipairs({holder.left,holder.right}) do half:SetTexture([[Interface\Buttons\WHITE8X8]]) end
                holder.left:SetPoint('TOPLEFT');holder.left:SetPoint('BOTTOMRIGHT',holder,'BOTTOM')
                holder.right:SetPoint('TOPRIGHT');holder.right:SetPoint('BOTTOMLEFT',holder,'BOTTOM')
                record.divider=holder
            end
            do
                local line=record.divider
                local c=ns.DarkSkin and ns.DarkSkin.rimColor or {.9,.684,.378}
                local clear,gold=CreateColor(c[1],c[2],c[3],0),CreateColor(c[1],c[2],c[3],.55)
                line.left:SetGradient('HORIZONTAL',clear,gold)
                line.right:SetGradient('HORIZONTAL',gold,clear)
                local gap=-(module.fromBlockOffsetY or 0)
                line:ClearAllPoints()
                line:SetPoint('LEFT',block,'TOPLEFT',0,gap/2)
                line:SetPoint('RIGHT',block,'TOPRIGHT',0,gap/2)
                line:SetHeight(PixelUtil.GetPixelToUIUnitFactor()/block:GetEffectiveScale())
                line:SetShown(previous~=nil)
            end
            local collapsed=collapsedQuests[block.id]
            record.text:SetText(collapsed and '+' or '-')
            record.button:Show()
            local height=block.height -- read native full height; never overwrite it
            if collapsed then
                local function conceal(region)
                    if region and hiddenRegions[region]==nil then
                        hiddenRegions[region]=region:GetAlpha();region:SetAlpha(0)
                    end
                end
                height=math.max(12,block.HeaderText:GetHeight())
                for _,line in pairs(block.usedLines or {}) do
                    if line.used then conceal(line) end
                end
                for region in pairs(block.addedRegions or {}) do
                    if region.parentLine then conceal(region)
                    elseif region.used then
                        local top,bottom=block:GetTop(),region:GetBottom()
                        height=math.max(height,top and bottom and top-bottom or region:GetHeight())
                    end
                end
            end
            block:SetHeight(height)
            block:ClearAllPoints()
            block:SetPoint('TOP',previous or module,previous and 'BOTTOM' or 'TOP',0,
                previous and module.fromBlockOffsetY or 0)
            block:SetPoint('LEFT',module,'LEFT',0,0)
            self:FitPlayButtons(block)
            if not block.fixedWidth then block:SetPoint('RIGHT',module,'RIGHT',0,0) end
            block.HeaderText:SetJustifyH('LEFT')
            for _,line in pairs(block.usedLines or {}) do
                if line.Text then line.Text:SetJustifyH('LEFT') end
            end
            total=total+height-(previous and module.fromBlockOffsetY or 0)
            previous=block
        end
        block=nextBlock
    end
    if previous then module:SetHeight(total+(module.bottomSpacing or 0)+(module.heightModifier or 0)) end
    -- Native container modules already anchor to the previous module's BOTTOM,
    -- so shortening this frame also moves every later module without scalar edits.
end

function Drawer:RequestLayout()
    if self.layouting then return end
    self.pending=true
    -- A closed drawer shows nothing: its OnShow hook lays it out when it opens.
    -- The frame and opener stay anchored to the map stack in the meantime, once placed.
    if self.ready and not self.frame:IsShown() and self.handle and self.handle:GetNumPoints() > 0 then return end
    if InCombatLockdown() or self.queued then return end
    self.queued=true
    C_Timer.After(0,function()
        self.queued=false
        if InCombatLockdown() then return end
        if not self.ready then self:Initialize() end
        if self.ready then self:Layout() end
    end)
end

local function setWidth(frame,width)
    if frame and math.abs(frame:GetWidth()-width)>.01 then frame:SetWidth(width);return true end
end

local function headerWidth(header,width)
    if not header then return end
    setWidth(header,width)
    -- Native headers reserve their right-hand collapse/filter buttons.
    setWidth(header.Text,math.max(1,width-52))
end

function Drawer:Layout()
    if not self.ready or self.layouting then return end
    if InCombatLockdown() then self.pending=true;return end
    self.layouting=true
    local tracker,frame,skin=self.tracker,self.frame,ns.DarkSkin
    local map=Minimap
    local scale=frame:GetEffectiveScale()
    local mapScale=map:GetEffectiveScale()
    -- Match MinimapPanel's exact painted outer edges so Quests stands cleanly as its own
    -- 4-sided framed window directly above MinimapPanel with all 4 corners crisp and aligned
    -- (identical to how Companion Drawer slides cleanly above Chat!).
    local panel = ns.MinimapPanel and ns.MinimapPanel.frame
    local xp = ns.NativeDataBars and ns.NativeDataBars.xp
    local anchor = panel or xp or map
    local anchorScale = anchor:GetEffectiveScale()
    local anchorLeft = anchor:GetLeft()
    local anchorTop = anchor:GetTop()
    local isCustom = skin.material and skin.material ~= 'gear' and skin.RimOuterWidth
    local width, left, seamY, handleY
    if isCustom then
        if skin.questFrame and skin.MatchBorderScale then
            skin:MatchBorderScale(skin.questFrame, nil, 'compact')
        end
        local mOut = skin.RimOuterPixels and (skin:RimOuterPixels(anchor, 'minimap') / scale)
            or (skin:RimOuterWidth('minimap') * anchorScale / scale)
        local qOut = skin.RimOuterPixels and (skin:RimOuterPixels(skin.questFrame or frame, 'compact') / scale)
            or skin:RimOuterWidth('compact')
        width = (anchor:GetWidth() * anchorScale / scale) + (mOut - qOut) * 2
        left = -(mOut - qOut)
        seamY = mOut + qOut
        handleY = mOut + 1
    else
        local spec = skin.styles.minimap
        local pixel = PixelUtil.GetPixelToUIUnitFactor() / mapScale
        local outside = spec.edge * 9 / 13 - pixel / 2 - spec.edge * 5 / 13
        width = (map:GetWidth() + outside * 2) * mapScale / scale
        left = -outside * mapScale / scale
        seamY = 0
        handleY = 0
    end
    if not anchorLeft or not anchorTop or width <= 35 then
        self.layouting = false; self.pending = true; return
    end
    frame:ClearAllPoints()
    frame:SetPoint('BOTTOMLEFT', anchor, 'TOPLEFT', left, seamY)
    frame:SetWidth(width)
    self.handle:ClearAllPoints()
    self.handle:SetPoint('BOTTOM', anchor, 'TOP', 0, handleY)
    self.handle:SetSize(22, 18)
    local available=math.max(64,(UIParent:GetHeight()*UIParent:GetEffectiveScale()
        -anchorTop*anchorScale)/scale-8)
    local contentWidth=width-23 -- collapse control18 and right gutter5
    self.available,self.contentWidth=available,contentWidth
    self.viewport:SetWidth(contentWidth)
    tracker:SetClampedToScreen(false)
    tracker:SetScale(1)
    setWidth(tracker,contentWidth)
    headerWidth(tracker.Header,contentWidth)
    for _,module in ipairs(tracker.modules or {}) do
        setWidth(module,contentWidth-(module.leftMargin or 0))
        headerWidth(module.Header,module:GetWidth())
        if module==self.questEntries and module:IsCollapsed() then module:SetCollapsed(false) end
    end
    if math.abs(tracker:GetHeight()-available)>.01 then tracker:SetHeight(available) end
    -- Install the final widths and native offsets before the owner measures text.
    self:AlignNative()
    -- Reflow only through the native owner, preserving block/item scripts.
    self:RestoreQuestBodies()
    if ns.NativeText then ns.NativeText:Tracker(tracker) end
    tracker:Update()
    self:Refit()
    self.pending=false
    self.layouting=false
end

-- Native passes put the first module topModulePadding below the tracker's top
-- (room for the hidden All Objectives header), and quest blocks blockOffsetX
-- right of and fromHeaderOffsetY below ContentsFrame (room for the hidden
-- Quests header). Offsetting the tracker and ContentsFrame by exactly those
-- native reservations, instead of moving modules and blocks after each pass,
-- makes every native pass place rows where the drawer does: also in combat,
-- when nothing here may move them, and with no frame drawn in between.
-- Only native values are read; no native field is written.
function Drawer:AlignNative()
    local tracker,module=self.tracker,self.questEntries
    local reserve=tracker.topModulePadding or 0
    -- Blizzard's UpdateHeight (default position) sets the parent's height plus
    -- this anchor's offset: the viewport keeps that sum at the available space.
    if self.available then self.viewport:SetHeight(math.max(1,self.available-reserve)) end
    tracker:ClearAllPoints()
    tracker:SetPoint('TOPLEFT',self.viewport,'TOPLEFT',0,reserve)
    local contents=module and module.ContentsFrame
    if contents then
        contents:ClearAllPoints()
        contents:SetPoint('TOPLEFT',module,'TOPLEFT',-(module.blockOffsetX or 0),-(module.fromHeaderOffsetY or 0))
        contents:SetPoint('BOTTOMRIGHT',module,'BOTTOMRIGHT',0,0)
    end
end

-- What only the drawer owns after a native pass: collapsed quests, dividers,
-- the painted shell and the drawer's height. Runs at the end of each native
-- pass, before that frame is drawn; combat defers it to PLAYER_REGEN_ENABLED.
-- True when a native pass measured text at another width than the drawer's:
-- a module that lost the drawer's width, or a quest line wider than its block
-- (seen after turning quests in: text no longer wrapped and ran past the rim).
local function measuredElsewhere(self)
    local width=self.contentWidth
    if not width then return false end
    local tracker=self.tracker
    if math.abs(tracker:GetWidth()-width)>.5 then return true end
    for _,module in ipairs(tracker.modules or {}) do
        if module:IsShown() and math.abs(module:GetWidth()-(width-(module.leftMargin or 0)))>.5 then return true end
        local block=module.firstBlock
        while block do
            if block.used then
                for _,line in pairs(block.usedLines or {}) do
                    local text=line.used and line.Text
                    if text and text:IsShown() and text:GetLeft() and line:GetRight() and text:GetRight()>line:GetRight()+.5 then return true end
                end
                if block.HeaderText and block.HeaderText:GetRight() and block:GetRight() and block.HeaderText:GetRight()>block:GetRight()+.5 then return true end
            end
            block=block.nextBlock
        end
    end
    return false
end
function Drawer:Refit()
    if not self.ready then return end
    if InCombatLockdown() then self.fitPending=true;return end
    -- Measured at a wrong width: one full layout re-measures through the
    -- native owner (at most twice a second, so it can never loop).
    if measuredElsewhere(self) and (not self.healedAt or GetTime()-self.healedAt>.5) then
        self.healedAt=GetTime()
        self:RequestLayout()
    end
    local tracker,frame,skin=self.tracker,self.frame,ns.DarkSkin
    -- Also after native managed-frame/header update callbacks.
    self:AlignNative()
    tracker.Header:Hide()
    self:FitQuestEntries()
    self.fitting=true
    skin:FitTracker()
    self.fitting=false
    local shell=skin.questFrame
    local rim=skin.byFrame[shell] and skin.byFrame[shell].compact
    if rim then
        self.titlePlate:SetFrameLevel(rim:GetFrameLevel()+2)
        self.closeButton:SetFrameLevel(self.titlePlate:GetFrameLevel()+1)
    end
    local top,bottom=shell and shell:GetTop(),shell and shell:GetBottom()
    local shellScale=shell and shell:GetEffectiveScale()
    local scale=frame:GetEffectiveScale()
    local height=top and bottom and math.max(20,(top-bottom)*shellScale/scale) or 20
    -- The painted shell ends on the frame's bottom, so a pull-up (SetReach)
    -- extends it; at the natural height that is the same edge.
    self.naturalHeight=height
    if shell then shell:SetPoint('BOTTOM',frame,'BOTTOM',0,0) end
    frame:SetHeight(math.max(height,self.reachShown or 0))
    self.fitPending=false
end

-- Pull-up: while the world map is out beside the drawer (MapDrawer.lua) the
-- drawer is at least `height` tall (frame units, nil releases it). It grows
-- and returns with the drawer motion's timing and easing, upward from its
-- fixed bottom. The frame is protected, so combat holds this back; it resumes
-- from where it stopped when combat ends.
function Drawer:SetReach(height,instant)
    self.reach=height
    if not self.ready then return end
    if InCombatLockdown() then self.reachPending=true;return end
    self.reachPending=nil
    local natural=self.naturalHeight or self.frame:GetHeight()
    local from=self.reachShown or natural
    local to=height and math.max(height,natural) or natural
    local time=not instant and self.frame:IsShown() and ns.DrawerMotion:Unfold()
    local ticker=self.reachTicker or CreateFrame('Frame')
    self.reachTicker=ticker
    ticker:SetScript('OnUpdate',nil)
    if not time or math.abs(to-from)<.5 then
        self.reachShown=height and to or nil
        self:FitReach()
        return
    end
    local elapsed=0
    ticker:SetScript('OnUpdate',function(_,delta)
        if InCombatLockdown() then ticker:SetScript('OnUpdate',nil);self.reachPending=true;return end
        elapsed=elapsed+delta
        if elapsed>=time then
            ticker:SetScript('OnUpdate',nil)
            self.reachShown=height and to or nil
        else
            self.reachShown=from+(to-from)*ns.DrawerMotion:Ease(elapsed/time)
        end
        self:FitReach()
    end)
end
function Drawer:FitReach()
    if not self.ready or InCombatLockdown() then return end
    local height=math.max(self.naturalHeight or 20,self.reachShown or 0)
    if math.abs(self.frame:GetHeight()-height)>.01 then self.frame:SetHeight(height) end
end

-- The drawer title wears the shared heading look (the unselected chat tab's
-- label): heading gold at the tab's opacity. NativeText keeps owning its font
-- size; only the colour is set here and again on theme changes.
local headings={}
function Drawer:HeadingLook(region)
    local skin=ns.DarkSkin
    if not skin or not skin.headerTextColor then return end
    local function paint()
        local color=skin.headerTextColor
        region:SetTextColor(color[1],color[2],color[3],color[4] or 1)
    end
    if not headings[region] then
        headings[region]=true
        if skin.OnTheme then skin:OnTheme(paint) end
    end
    paint()
end

function Drawer:Initialize()
    if self.ready then return true end
    if InCombatLockdown() then self.pending=true;return end
    local panel=ns.MinimapPanel and (ns.MinimapPanel.frame or (ns.MinimapPanel.Ensure and ns.MinimapPanel:Ensure()))
    local tracker,skin=ObjectiveTrackerFrame,ns.DarkSkin
    if skin and not skin.questFrame and tracker and tracker.Header and skin.Tracker then
        self.fitting=true
        skin:Tracker()
        self.fitting=false
    end
    if not panel or not tracker or not tracker.Header or not skin or not skin.questFrame then return end
    if skin.OnTheme and not self.themeLayoutHooked then
        self.themeLayoutHooked = true
        skin:OnTheme(function()
            if not InCombatLockdown() then self:RequestLayout() end
        end)
    end
    local frame=CreateFrame('Frame',nil,panel,'SecureHandlerShowHideTemplate')
    frame:Hide()
    frame.ignoreInLayout=true
    frame:SetSize(ns.MinimapPanel.width,32)
    frame:SetFrameStrata(tracker:GetFrameStrata())
    local handle=CreateFrame('Button',nil,panel,'SecureHandlerClickTemplate')
    handle.ignoreInLayout=true
    handle:EnableMouse(true)
    handle:SetSize(22,18)
    handle:RegisterForClicks('LeftButtonUp')
    local arrow=handle:CreateTexture(nil,'ARTWORK')
    arrow:SetTexture([[Interface\Buttons\UI-ScrollBar-ScrollUpButton-Up]])
    arrow:SetAllPoints(handle)
    skin:TintChrome(arrow)
    local title=handle:CreateFontString(nil,'OVERLAY','GameFontNormal')
    title:SetPoint('BOTTOM',handle,'TOP',0,2)
    title:SetText(QUESTS_LABEL or 'Quests')
    if ns.NativeText then ns.NativeText:Header(title,'questHeader') end
    Drawer:HeadingLook(title)
    title:Hide()
    -- Hover is presentation only. It never changes secure drawer visibility.
    handle:HookScript('OnEnter',function() title:Show() end)
    handle:HookScript('OnLeave',function() title:Hide() end)
    handle:HookScript('OnHide',function() title:Hide() end)
    handle:SetFrameRef('drawer',frame)
    handle:SetAttribute('_onclick',[[
        if button == 'LeftButton' then self:GetFrameRef('drawer'):Show();self:Hide() end
    ]])
    frame:SetFrameRef('handle',handle)
    frame:SetAttribute('_onshow',[[self:GetFrameRef('handle'):Hide()]])
    -- Same half-second open as the chat drawers; the painted window is the compact quest shell.
    frame:HookScript('OnShow',function() ns.DrawerMotion:Open(frame,nil,skin.questFrame,'compact') end)
    frame:SetAttribute('_onhide',[[self:GetFrameRef('handle'):Show()]])
    local content=CreateFrame('Frame',nil,frame)
    content:SetPoint('TOPLEFT',frame,'TOPLEFT',0,-self.contentPadding)
    content:SetPoint('TOPRIGHT',frame,'TOPRIGHT',0,-self.contentPadding)
    content:SetHeight(1)
    local viewport=CreateFrame('Frame',nil,frame)
    viewport:SetPoint('TOPLEFT',content,'TOPLEFT',18,0)
    viewport:SetSize(math.max(1,ns.MinimapPanel.width-23),800)
    -- Ordinary frames do not clip children; its extent is never painted or hit.
    viewport:EnableMouse(false)
    tracker:SetParent(viewport)
    local plate=CreateFrame('Frame',nil,frame)
    plate:SetSize(76,18)
    -- Centred, between the bag title on the left and the meter title on the right.
    plate:SetPoint('BOTTOM',frame,'TOP',0,-4)
    plate:SetFrameLevel(tracker:GetFrameLevel()+3)
    skin:RaisedPlate(plate,'compact')
    if skin.StyleTitlePlate then skin:StyleTitlePlate(plate) end
    local label=plate:CreateFontString(nil,'OVERLAY','GameFontNormal')
    label:SetAllPoints(plate)
    label:SetText(QUESTS_LABEL or 'Quests')
    if ns.NativeText then ns.NativeText:Header(label,'questHeader') end
    Drawer:HeadingLook(label)
    -- A secure action button so MapDrawer.lua can give it a click action on the
    -- world map's own close button (collapsing the quests closes an attached
    -- map, in combat too). The wrapped snippet below still owns the drawer.
    local close=CreateFrame('Button',nil,frame,'SecureActionButtonTemplate')
    close:SetSize(16,16)
    close:SetPoint('TOPRIGHT',frame,'TOPRIGHT',-7,-7)
    close:SetFrameLevel(plate:GetFrameLevel()+1)
    close:RegisterForClicks('LeftButtonUp')
    -- Any action happens on this same release, whatever ActionButtonUseKeyDown says.
    close:SetAttribute('useOnKeyDown',false)
    local closeBg=close:CreateTexture(nil,'BACKGROUND',nil,-6)
    closeBg:SetAllPoints(close)
    local isChar=skin and skin.material=='charcoal'
    closeBg:SetColorTexture(isChar and 0.052 or 0.062,isChar and 0.055 or 0.048,isChar and 0.062 or 0.036,0.94)
    close.bg=closeBg
    local closeHl=close:CreateTexture(nil,'HIGHLIGHT')
    closeHl:SetAllPoints(close)
    closeHl:SetColorTexture(1.0,0.80,0.42,0.18)
    local closeGlyph=close:CreateFontString(nil,'OVERLAY','GameFontNormal')
    local qFont=(ns.Media and ns.Media.Resolve and ns.Media:Resolve('font','PT Sans Narrow')) or 'Fonts\\FRIZQT__.TTF'
    closeGlyph:SetFont(qFont,10,'')
    closeGlyph:SetPoint('CENTER',close,'CENTER',0,0.5)
    closeGlyph:SetText('×')
    closeGlyph:SetTextColor(0.88,0.78,0.58,0.96)
    closeGlyph:SetShadowColor(0,0,0,1)
    closeGlyph:SetShadowOffset(1,-1)
    close.glyph=closeGlyph
    close:SetScript('OnEnter',function() closeGlyph:SetTextColor(1.0,0.90,0.62,1) end)
    close:SetScript('OnLeave',function() closeGlyph:SetTextColor(0.88,0.78,0.58,0.96) end)
    if skin and skin.SmallBox then skin:SmallBox(close) end
    if skin and skin.OnTheme then
        skin:OnTheme(function()
            local ch=skin.material=='charcoal'
            closeBg:SetColorTexture(ch and 0.052 or 0.062,ch and 0.055 or 0.048,ch and 0.062 or 0.036,0.94)
        end)
    end
    SecureHandlerSetFrameRef(close,'drawer',frame)
    SecureHandlerSetFrameRef(close,'opener',handle)
    SecureHandlerWrapScript(close,'OnClick',frame,[[
        if button == 'LeftButton' then
            self:GetFrameRef('drawer'):Hide()
            self:GetFrameRef('opener'):Show()
        end
    ]])
    self.frame,self.handle,self.tracker=frame,handle,tracker
    self.titlePlate,self.contentAnchor,self.closeButton=plate,content,close
    self.viewport=viewport
    self.ready=true
    events:UnregisterEvent('QUEST_LOG_UPDATE')
    self:InstallQuestEntries()
    -- Native Update explicitly calls Header:Show(), including updates arriving
    -- after our pass. Suppress that obsolete presentation at its actual owner.
    tracker.Header:SetAlpha(0)
    tracker.Header:Hide()
    hooksecurefunc(tracker.Header,'Show',function(header)
        if not InCombatLockdown() then header:Hide() end
    end)
    -- Refit once after native child show scripts run. UpdateHeight now reads
    -- the available-height viewport, independent of our compact painted shell.
    frame:HookScript('OnShow',function()
        if self.questEntries and not InCombatLockdown() then self.questEntries:MarkDirty() end
        self:RequestLayout()
    end)
    -- Keep native root/module state expanded behind the hidden secure parent.
    if tracker:IsCollapsed() then tracker:SetCollapsed(false) end
    tracker:Show()
    -- The native dirty callback captured Update before addon posthooks existed.
    -- Every pass, dirty or direct, ends in the dynamically looked-up
    -- UpdateHeaderPosition (ObjectiveTrackerFrameMixin:Update): refit there,
    -- in the same frame, without tainting native padding/bookkeeping fields.
    hooksecurefunc(tracker,'UpdateHeaderPosition',function()
        if not self.layouting and self.frame:IsShown() then self:Refit() end
    end)
    hooksecurefunc(tracker,'UpdateHeight',function() self:RequestLayout() end)
    hooksecurefunc(ns.MinimapPanel,'LayoutStack',function() self:RequestLayout() end)
    panel:HookScript('OnDragStop',function() self:RequestLayout() end)
    panel:HookScript('OnSizeChanged',function() self:RequestLayout() end)
    self:Layout()
    return true
end

events:RegisterEvent('PLAYER_LOGIN')
events:RegisterEvent('PLAYER_ENTERING_WORLD')
events:RegisterEvent('ADDON_LOADED')
events:RegisterEvent('QUEST_LOG_UPDATE')
events:RegisterEvent('PLAYER_REGEN_ENABLED')
events:SetScript('OnEvent',function(_,event)
    if event=='PLAYER_LOGIN' then Drawer.loggedIn=true end
    if not Drawer.loggedIn then return end
    if not Drawer.ready then Drawer:RequestLayout();return end
    if event=='QUEST_LOG_UPDATE' then events:UnregisterEvent('QUEST_LOG_UPDATE');return end
    if event=='PLAYER_ENTERING_WORLD' and Drawer.pending then Drawer:RequestLayout();return end
    -- A pull-up or its release that combat held back runs now.
    if event=='PLAYER_REGEN_ENABLED' and Drawer.reachPending then Drawer:SetReach(Drawer.reach) end
    -- Once built, only work that combat deferred is repeated: a requested
    -- layout, or the refit after native passes in combat. Those passes already
    -- placed rows at the drawer's widths, so no further native pass is forced.
    if event~='PLAYER_REGEN_ENABLED' or not Drawer.frame:IsShown() then return end
    if Drawer.pending then Drawer:RequestLayout()
    elseif Drawer.fitPending then Drawer:Refit() end
end)
