-- SPDX-License-Identifier: MIT
-- Native Social UI opens upward from chat. Native tabs/list/actions own content.
local _,ns=...
local Drawer={scrollHooks=setmetatable({}, {__mode='k'})}
ns.SocialDrawer=Drawer
local contentKeys={'FriendsList','RecentAlliesList','QuickJoinFrame','RecruitAFriendFrame','RaidFrame'}
function Drawer:Owns(frame) return frame and frame==SocialUIFrame end
local function point(frame,...)
 local clear=frame.ClearAllPointsBase or frame.ClearAllPoints
 local set=frame.SetPointBase or frame.SetPoint
 clear(frame)
 set(frame,...)
end
local function extractFriendCardMeta(card)
 local ok, data = pcall(function() return card.GetElementData and card:GetElementData() or card.elementData end)
 if ok and type(data) == 'table' then
  -- Never tag Battle.net friends; only WoW character friends.
  if data.bnetAccountID or data.isBNet or data.friendType == 'bnet' then return nil, nil end
  local name = data.name or data.characterName or data.accountName
  if type(name) == 'string' and name ~= '' then
   return name, data.notes
  end
 end
 local okN, txt = pcall(function() return card.Name and card.Name.GetText and card.Name:GetText() end)
 if okN and type(txt) == 'string' and txt ~= '' then
  -- Strip color escapes to inspect plain character name.
  local clean = txt:gsub('|c%x%x%x%x%x%x%x%x', ''):gsub('|r', ''):gsub('^%s+', ''):gsub('%s+$', '')
  -- Ignore Battle.net RealID / BattleTag cards containing '#' or '(BNet)'.
  if clean ~= '' and not clean:find('#', 1, true) then
   return clean, nil
  end
 end
 return nil, nil
end

local function isTaggedCompanionFriend(name, notes)
 if type(notes) == 'string' and notes:find('[Squancher Added]', 1, true) then
  return true
 end
 if type(name) ~= 'string' or name == '' then return false end
 local short = (name:match('^([^%-]+)') or name):lower()
 if type(ns.IsCompanionAddedFriend) == 'function' then
  local ok, res = pcall(ns.IsCompanionAddedFriend, ns, short)
  if ok and res == true then return true end
 end
 local db = _G.SquanchOnDB
 if type(db) == 'table' and type(db.companionFriends) == 'table' and db.companionFriends[short] then
  return true
 end
 local api = _G.C_FriendList
 if api and type(api.GetFriendInfo) == 'function' then
  local ok, info = pcall(api.GetFriendInfo, short)
  if ok and type(info) == 'table' and type(info.notes) == 'string'
   and info.notes:find('[Squancher Added]', 1, true) then
   return true
  end
 end
 return false
end

local function updateCompanionFriendBadge(card)
 local name, notes = extractFriendCardMeta(card)
 local tagged = isTaggedCompanionFriend(name, notes)
 local badge = card.squanchAddedBadge
 if tagged then
  if not badge then
   badge = CreateFrame('Frame', nil, card)
   badge:SetHeight(13)
   badge:EnableMouse(false)
   local bg = badge:CreateTexture(nil, 'BACKGROUND')
   bg:SetColorTexture(0.08, 0.24, 0.28, 0.88)
   bg:SetAllPoints(badge)
   local border = badge:CreateTexture(nil, 'BORDER')
   border:SetColorTexture(0.28, 0.82, 0.90, 0.55)
   border:SetPoint('TOPLEFT', badge, 'TOPLEFT', 0, 0)
   border:SetPoint('BOTTOMLEFT', badge, 'BOTTOMLEFT', 0, 0)
   border:SetWidth(2)
   local label = badge:CreateFontString(nil, 'OVERLAY', 'GameFontNormal')
   local font = ns.Media and ns.Media:Resolve('font', 'PT Sans Narrow') or 'Fonts\\FRIZQT__.TTF'
   label:SetFont(font, 7.5, '')
   label:SetTextColor(0.54, 0.92, 0.98, 0.96)
   label:SetPoint('CENTER', badge, 'CENTER', 1, 0)
   label:SetText('Squancher Added')
   badge:SetWidth(math.ceil((label:GetStringWidth() or 68) + 10))
   badge:SetPoint('BOTTOMRIGHT', card, 'BOTTOMRIGHT', -36, 4)
   card.squanchAddedBadge = badge
  end
  badge:Show()
 elseif badge then
  badge:Hide()
 end
end

-- Native FriendsListSocialView mixes headers/spacers with recycled cards.
-- Decorate only FriendsListSocialCardTemplate; keep its native art and input.
function Drawer:StyleFriendCard(card)
 if not card or not card.PartyButton or not card.InitializeBackground then return end
 local rim=ns.DarkSkin:SmallBox(card)
 local function tintCardBg()
  if not card.Background then return end
  card.Background:ClearAllPoints();card.Background:SetAllPoints(rim)
  if ns.DarkSkin and ns.DarkSkin.isStudio then
   if ns.DarkSkin.material=='charcoal' then
    card.Background:SetColorTexture(0.056,0.059,0.064,0.94)
   else
    card.Background:SetColorTexture(0.068,0.052,0.038,0.94)
   end
  end
 end
 tintCardBg()
 if not card._sqEspBgHooked then
  card._sqEspBgHooked=true
  hooksecurefunc(card,'InitializeBackground',tintCardBg)
 end
 updateCompanionFriendBadge(card)
end
function Drawer:StyleFriendCards()
 local list=SocialUIFrame and SocialUIFrame.FriendsList
 local scroll=list and list.ScrollBox
 if not scroll or not scroll.GetView or not scroll:GetView() then return end
 if self.friendScroll~=scroll then
  self.friendScroll=scroll
  scroll:RegisterCallback(ScrollBoxListMixin.Event.OnInitializedFrame,function(_,card)
   self:StyleFriendCard(card)
  end,self)
 end
 scroll:ForEachFrame(function(card) self:StyleFriendCard(card) end)
end
function Drawer:FitTabSpine(tabs)
 if #tabs==0 then if self.tabSpine then self.tabSpine:Hide() end;return end
 local host=self.tabSpine
 if not host then
  host=CreateFrame('Frame',nil,SocialUIFrame)
  host:EnableMouse(false)
  host:EnableMouseWheel(false)
  host.ignoreInLayout=true
  host:SetWidth(5)
  -- One small-border rule where the thin rim's left edge was painted.
  local edge=host:CreateTexture(nil,'BORDER')
  ns.DarkSkin:SmallRule(edge,true)
  local outer=ns.DarkSkin.styles.inner.edge*4.5/13
  edge:SetPoint('TOPLEFT',host,'TOPLEFT',outer,0)
  edge:SetPoint('BOTTOMLEFT',host,'BOTTOMLEFT',outer,0)
  self.tabSpine=host
 end
 point(host,'TOPLEFT',tabs[1],'TOPLEFT',-2,0)
 host:SetPoint('BOTTOMLEFT',tabs[#tabs],'BOTTOMLEFT',-2,0)
 host:Show()
end
function Drawer:Queue()
 if self.fitting or self.queued or (ns.DrawerMotion and ns.DrawerMotion.settling) then return end
 self.queued=true
 C_Timer.After(0,function() self.queued=nil;self:Fit() end)
end
local SOCIAL_SCALE = 0.80
local SOCIAL_MAX_HEIGHT_UI = 350
local SOCIAL_MIN_HEIGHT_UI = 250
function Drawer:Fit()
 local frame,chat=SocialUIFrame,ns.DarkSkin and ns.DarkSkin.chatPanel
 if not frame or not chat or self.fitting then return end
 if InCombatLockdown() then self.pending=true;return end
 self.pending=nil;self.fitting=true
 local skin=ns.DarkSkin
 if math.abs((frame:GetScale() or 1) - SOCIAL_SCALE) > 0.001 then
  frame:SetScale(SOCIAL_SCALE)
 end
 if skin and skin.MatchBorderScale then skin:MatchBorderScale(frame, chat, 'dialog') end
 local scale=frame:GetEffectiveScale()
 local cScale=chat:GetEffectiveScale()
 local rimChat=(skin and skin.material~='gear' and skin.RimOuterPixels and skin:RimOuterPixels(chat,'compact') or 0)
 local rimSelf=(skin and skin.material~='gear' and skin.RimOuterPixels and skin:RimOuterPixels(frame,'dialog') or 0)
 local width=(chat:GetWidth()*cScale+2*rimChat-2*rimSelf)/scale
 local xOff=(rimSelf-rimChat)/scale
 local gap=(rimChat+rimSelf)/scale
 local available=(UIParent:GetHeight()*UIParent:GetEffectiveScale()-chat:GetTop()*cScale)/scale-12-gap
 local maxH=math.min(available, SOCIAL_MAX_HEIGHT_UI*cScale/scale)
 local minH=math.min(maxH, SOCIAL_MIN_HEIGHT_UI*cScale/scale)
 local column=frame.GetTabColumnWidth and frame:GetTabColumnWidth() or 48
 -- This attached owner already bounds height to the room above chat. Native
 -- screen clamping can translate the root away from its requested chat anchor.
 frame:SetClampedToScreen(false)
 frame:SetWidth(width)
 point(frame,'BOTTOMLEFT',chat,'TOPLEFT',xOff,gap)
 local bar=frame.BattleNetBar
 if bar then
  point(bar,'TOPLEFT',frame,'TOPLEFT',4,-30)
  bar:SetPoint('TOPRIGHT',frame,'TOPRIGHT',-4,-30)
  if bar.Background then
   -- Native friends-frame-infobg is an atlas-sized centered413px texture.
   -- The bar starts four units inside the root; retain a physical-pixel inset
   -- so its fill also clears the root rim's inward rounding.
   local pixel=PixelUtil.GetPixelToUIUnitFactor()/bar:GetEffectiveScale()
   bar.Background:ClearAllPoints()
   bar.Background:SetPoint('TOPLEFT',bar,'TOPLEFT',pixel,0)
   bar.Background:SetPoint('BOTTOMRIGHT',bar,'BOTTOMRIGHT',-pixel,0)
   if ns.DarkSkin and ns.DarkSkin.isStudio then
    if ns.DarkSkin.material=='charcoal' then
     bar.Background:SetColorTexture(0.046,0.048,0.053,0.96)
    else
     bar.Background:SetColorTexture(0.052,0.040,0.030,0.96)
    end
   end
  end
  -- Skin cold Battle.net blue BattleTag header strip into smoked espresso/charcoal + antique brass
  if ns.DarkSkin and ns.DarkSkin.isStudio then
   local isChar = ns.DarkSkin.material=='charcoal'
   for _, child in ipairs({bar:GetChildren()}) do
    for _, reg in ipairs({child:GetRegions()}) do
     if reg and reg.GetObjectType and reg:GetObjectType()=='Texture' then
      local layer = reg.GetDrawLayer and reg:GetDrawLayer()
      if layer == 'BACKGROUND' or layer == 'BORDER' then
       if isChar then reg:SetColorTexture(0.056, 0.059, 0.064, 0.94)
       else reg:SetColorTexture(0.068, 0.052, 0.038, 0.94) end
      end
     end
    end
   end
   for _, reg in ipairs({bar:GetRegions()}) do
    if reg and reg ~= bar.Background and reg.GetObjectType and reg:GetObjectType()=='Texture' then
     local layer = reg.GetDrawLayer and reg:GetDrawLayer()
     if layer == 'BACKGROUND' then
      if isChar then reg:SetColorTexture(0.046, 0.048, 0.053, 0.94)
      else reg:SetColorTexture(0.052, 0.040, 0.030, 0.94) end
     end
    end
   end
  end
 end
 local active
 for _,key in ipairs(contentKeys) do
  local content=frame[key]
  if content then
   point(content,'TOPLEFT',bar,'BOTTOMLEFT',0,5)
   content:SetPoint('BOTTOMRIGHT',frame,'BOTTOMRIGHT',-column-5,2)
   if content.BottomDivider then
    local divider=content.BottomDivider
    point(divider,'BOTTOMLEFT',content,'BOTTOMLEFT',5,42)
    divider:SetPoint('BOTTOMRIGHT',content,'BOTTOMRIGHT',-5,42)
   end
   if content:IsShown() then active=content end
   local scroll=content.ScrollBox
   if scroll and not self.scrollHooks[scroll] then
    self.scrollHooks[scroll]=true
    if scroll.Update then hooksecurefunc(scroll,'Update',function() self:Queue() end) end
    if scroll.SetDataProvider then hooksecurefunc(scroll,'SetDataProvider',function() self:Queue() end) end
   end
  end
 end
 local desired=maxH
 local scroll=active and active.ScrollBox
 local view=scroll and scroll.GetView and scroll:GetView()
 local extent=view and view.GetExtent and view:GetExtent()
 if type(extent)=='number' and extent>0 and scroll:GetHeight()>0 then
  desired=frame:GetHeight()-scroll:GetHeight()+extent
 end
 local height=math.min(math.max(minH,desired),math.max(180,maxH))
 if math.abs(frame:GetHeight()-height)>.1 then frame:SetHeight(height) end
 -- Reassert after native resize callbacks, not before the final root height.
 point(frame,'BOTTOMLEFT',chat,'TOPLEFT',xOff,gap)
 if frame.EnumerateTabs then
  local tabs={}
  for tab in frame:EnumerateTabs() do tabs[#tabs+1]=tab end
  table.sort(tabs,function(a,b) return (a.tabData.tabOrder or a.tabData.tabType or 0)<(b.tabData.tabOrder or b.tabData.tabType or 0) end)
  for i,tab in ipairs(tabs) do
   point(tab,'TOPRIGHT',frame,'TOPRIGHT',-4,-122-(i-1)*(tab:GetHeight()+3))
  end
  self:FitTabSpine(tabs)
 end
 for _,key in ipairs({'TopFade','BottomFade'}) do if frame[key] then frame[key]:Hide() end end
 self:StyleFriendCards()
 self.fitting=nil
end
function Drawer:Initialize()
 local frame=SocialUIFrame
 if not frame or not ns.DarkSkin.chatPanel or self.initialized then return end
 if InCombatLockdown() then self.pending=true;return end
 self.initialized=true;self.scrollHooks=setmetatable({}, {__mode='k'})
 -- Same on-screen text sizes as the other chat drawers: header 10, body 8.
 if ns.NativeText then ns.NativeText:ScaledRoot(frame) end
 -- Fit in the same frame as the show so the drawer is already on the chat when
 -- its open motion checks the anchor; a later queued fit settles list heights.
 frame:HookScript('OnShow',function()
  if not InCombatLockdown() then
   if _G.LFGParentFrame and _G.LFGParentFrame:IsShown() and type(_G.HideUIPanel)=='function' then
    pcall(_G.HideUIPanel,_G.LFGParentFrame)
   end
   if ns.CharacterDock and type(ns.CharacterDock.CloseHub)=='function' and ns.CharacterDock:IsShown() then
    pcall(ns.CharacterDock.CloseHub,ns.CharacterDock)
   end
   pcall(self.Fit,self);self.fitting=nil
  end
  self:Queue();ns.DrawerMotion:Open(frame,ns.DarkSkin.chatPanel)
 end)
 frame:HookScript('OnSizeChanged',function() self:Queue() end)
 for _,method in ipairs({'SetPoint','SetScale','RefreshTabs','SelectTab','TryRefreshUIPanelPositions'}) do
  if frame[method] then hooksecurefunc(frame,method,function() self:Queue() end) end
 end
 if frame.SetPointBase then hooksecurefunc(frame,'SetPointBase',function() self:Queue() end) end
 ns.DarkSkin.chatPanel:HookScript('OnSizeChanged',function() self:Queue() end)
 hooksecurefunc(ns.DarkSkin,'LayoutChat',function() self:Queue() end)
 if ns.DarkSkin.OnTheme then ns.DarkSkin:OnTheme(function() self:Queue() end) end
 self:Fit()
end
local events=CreateFrame('Frame')
for _,event in ipairs({'PLAYER_LOGIN','ADDON_LOADED','PLAYER_REGEN_ENABLED'}) do events:RegisterEvent(event) end
events:SetScript('OnEvent',function()
 -- Once built, a fit is repeated only when combat deferred one.
 if Drawer.initialized and not Drawer.pending then return end
 C_Timer.After(0,function() Drawer:Initialize();if Drawer.initialized and Drawer.pending then Drawer:Fit() end end)
end)
