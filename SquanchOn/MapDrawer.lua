-- SPDX-License-Identifier: MIT
-- The world map slides out sideways as a drawer beside the expanded quest list.
--
-- Blizzard keeps the map: panel management, canvas, quest pins and every way
-- of opening or closing it (M, L, Escape, its close button, quest links). This
-- file owns only where the windowed map sits and its scale; LayoutWindows.lua
-- hands the map to it (see `attached` there). The quests already show in the
-- quest list beside it, so the map opens without its own quest log panel.
--
-- Sequence: the quest list first pulls up (or unfolds, when collapsed) to at
-- least the top of the character sheet as it opens above chat, then the map
-- slides out from the list's edge at exactly the list's height. When the map
-- closes the list returns to its own height. While the list pulls up the map
-- is held invisible (DrawerMotion's delay) at the size it will have when the
-- list arrives; it is not rescaled with every step of the pull-up.
--
-- Opening and closing: an arrow on the quest list's side toward the screen
-- centre (the minimap panel's side arrow, DarkSkin:DrawerArrow) pulls the map
-- out; while the map is out that arrow is hidden and a second one, on the
-- map's edge beside the list and pointing back at it, slides the map back in.
-- The map's own title plate ("Map", NativeWindowBorders.lua) and the quest
-- drawer's close button close it too. Blizzard's quest-panel toggle on the
-- map's corner is hidden while the map is this drawer: the quests are beside it.
--
-- Taint: nothing here calls a map method, writes a map field or shows or hides
-- a UI panel (the quest-panel toggle is a plain overlay button of the map,
-- not a panel). Addon code may not show or hide panels in combat
-- (UIParentPanelManager CheckProtectedFunctionsAllowed), and a map shown from
-- addon code acquires its pins on a tainted path, where SetPassThroughButtons
-- is blocked in combat. So both arrows, the click on the Map plate and the
-- quest drawer's close button are secure action buttons that click Blizzard's
-- own buttons. Secure buttons are shown, hidden and moved only out of combat,
-- and are never anchored to the map: that would protect the map, which must
-- stay movable in combat (Fit).
local _, ns = ...
local Drawer = {}
ns.MapDrawer = Drawer

local MARGIN = 12 -- UIParent units kept clear at the screen edge toward the centre

local function enabled() return ns.LayoutWindows:Setting('mapDrawer') ~= false end

local function openMapStitched()
    local om = _G.OpenMapAPI
    if om and om.major == 1 and type(om.IsStitched) == 'function' then
        local ok, stitched = pcall(om.IsStitched)
        return ok and stitched == true
    end
    return false
end

local function syncOpenMapHold(held)
    local om = _G.OpenMapAPI
    if om and om.major == 1 and type(om.HoldWindow) == 'function' then
        pcall(om.HoldWindow, 'SquanchOn', held and true or false)
    end
end

local function wayboundX()
    local x = _G.WBMT_X
    return type(x) == 'table' and x or nil
end

local function wayboundActive()
    local x = wayboundX()
    local q = x and x.WIN
    if not (x and q and x.docked and x.frame and x.frame:IsShown()) then return false end
    if type(q.Active) == 'function' then
        local ok, on = pcall(q.Active)
        if not (ok and on == true) then return false end
    end
    return true
end

local function wayboundMapOwned(map)
    map = map or _G.WorldMapFrame
    if not (map and map == _G.WorldMapFrame and enabled()) then return false end
    if map.IsMaximized and map:IsMaximized() then return false end
    return true
end

local function wayboundDockMetrics(map, x)
    map = map or _G.WorldMapFrame
    local q = x and x.WIN
    local s = (map and map.GetScale and map:GetScale()) or 1
    if type(s) ~= 'number' or s <= 0 then s = 1 end
    local kk = (q and type(q.UiK) == 'function' and select(2, pcall(q.UiK, map))) or 1
    if type(kk) ~= 'number' or kk <= 0 then kk = 1 end
    local bf = map and map.BorderFrame
    local bfW = (bf and bf.GetWidth and bf:GetWidth() and bf:GetWidth() > 100) and bf:GetWidth()
        or (map and map.GetWidth and map:GetWidth()) or 702
    local readerScale = math.max(0.35, math.min(1.35, (bfW * s) / 780))
    return s, kk, bf, bfW, readerScale
end

local function findWayboundCoordBox(x)
    if not (x and x.ov and x.vp) then return nil, nil end
    if x._sqCoordBox then return x._sqCoordBox, x._sqCoordBg end
    for _, c in ipairs({ x.ov:GetChildren() }) do
        if c and c ~= x.zonenTitel and c.GetPoint and c.GetRegions then
            local p, rel = c:GetPoint(1)
            if p == 'BOTTOMRIGHT' and rel == x.vp then
                local bgTex, bgCount, fsCount = nil, 0, 0
                for _, r in ipairs({ c:GetRegions() }) do
                    if r and r.GetObjectType then
                        local ot = r:GetObjectType()
                        if ot == 'Texture' and not r._sqOwned and r.GetDrawLayer and r:GetDrawLayer() == 'BACKGROUND' then
                            bgCount = bgCount + 1
                            bgTex = r
                        elseif ot == 'FontString' then
                            fsCount = fsCount + 1
                        end
                    end
                end
                if bgCount == 1 and fsCount == 2 and bgTex then
                    x._sqCoordBox = c
                    x._sqCoordBg = bgTex
                    return c, bgTex
                end
            end
        end
    end
    return nil, nil
end

local function skinWayboundCoords(x, isDocked, readerScale, kk)
    local skin = ns.DarkSkin
    if not (x and skin) then return end
    local coordBox, coordBg = findWayboundCoordBox(x)
    if not coordBox then return end
    if isDocked == nil then
        isDocked = wayboundMapOwned(_G.WorldMapFrame) and x.docked == true
    end
    if isDocked then
        if not readerScale or not kk then
            local _, mkk, _, _, mrs = wayboundDockMetrics(_G.WorldMapFrame, x)
            readerScale, kk = readerScale or mrs, kk or mkk
        end
        local coordScale = math.max(0.76, math.min(0.88, (readerScale * 1.25) / kk))
        if math.abs((coordBox:GetScale() or 1) - coordScale) > 0.0005 then
            coordBox:SetScale(coordScale)
        end
        if x.vp then
            local p, rel, rp, ox, oy = coordBox:GetPoint(1)
            if p ~= 'BOTTOMRIGHT' or rel ~= x.vp or rp ~= 'BOTTOMRIGHT'
                or math.abs((ox or 0) - (-7)) > 0.1 or math.abs((oy or 0) - 7) > 0.1 then
                coordBox:ClearAllPoints()
                coordBox:SetPoint('BOTTOMRIGHT', x.vp, 'BOTTOMRIGHT', -7, 7)
            end
        end
    else
        if math.abs((coordBox:GetScale() or 1) - 1) > 0.0005 then
            coordBox:SetScale(1)
        end
        if x.vp then
            local p, rel, rp, ox, oy = coordBox:GetPoint(1)
            if p == 'BOTTOMRIGHT' and rel == x.vp and rp == 'BOTTOMRIGHT'
                and (math.abs((ox or 0) - (-4)) > 0.1 or math.abs((oy or 0) - 4) > 0.1) then
                coordBox:ClearAllPoints()
                coordBox:SetPoint('BOTTOMRIGHT', x.vp, 'BOTTOMRIGHT', -4, 4)
            end
        end
    end
    if not coordBox._sqOuterBack then
        local back = coordBox:CreateTexture(nil, 'BACKGROUND', nil, -7)
        back._sqOwned = true
        back:SetPoint('TOPLEFT', coordBox, 'TOPLEFT', -1, 1)
        back:SetPoint('BOTTOMRIGHT', coordBox, 'BOTTOMRIGHT', 1, -1)
        back:SetColorTexture(0, 0, 0, 0.78)
        coordBox._sqOuterBack = back
    end
    coordBox._sqOuterBack:Show()
    if coordBg then
        local isChar = skin.material == 'charcoal'
        local isEsp = skin.isStudio and not isChar
        if isChar then
            coordBg:SetColorTexture(0.038, 0.040, 0.045, 0.88)
        elseif isEsp then
            coordBg:SetColorTexture(0.044, 0.036, 0.028, 0.88)
        elseif skin.FillColor then
            local r, g, b = skin:FillColor()
            coordBg:SetColorTexture(r or 0.055, g or 0.055, b or 0.055, 0.86)
        end
    end
    if skin.SmallBorder then
        if not coordBox._sqBorderHost then
            if not InCombatLockdown() then
                coordBox._sqBorderHost = skin:SmallBorder(coordBox)
            end
        else
            skin:SmallBorder(coordBox)
        end
    end
end

local function syncWayboundChrome(hide)
    local map = _G.WorldMapFrame
    local x = wayboundX()
    local q = x and x.WIN
    if not (map and x and q) then return end
    if hide then
        if q.handle and q.handle.Hide then q.handle:Hide() end
        if q.gripL and q.gripL.Hide then q.gripL:Hide() end
        if q.gripR and q.gripR.Hide then q.gripR:Hide() end
        if map.GetChildren then
            for i = 1, map:GetNumChildren() do
                local c = select(i, map:GetChildren())
                if c and c.wbOwn then
                    if not c._sqWbChromeHooked and c.HookScript then
                        c._sqWbChromeHooked = true
                        c:HookScript('OnShow', function(self)
                            if wayboundMapOwned(_G.WorldMapFrame) then self:Hide() end
                        end)
                    end
                    c:Hide()
                end
            end
        end
        if type(q._sqOrigQlEcht) == 'function' then
            pcall(q._sqOrigQlEcht, false)
        elseif type(q.QlEcht) == 'function' then
            pcall(q.QlEcht, false)
        end
    else
        if x.bar and math.abs((x.bar:GetScale() or 1) - 1) > 0.0005 then
            x.bar:SetScale(1)
        end
        if x.LOOK and x.LOOK.inl then
            x.LOOK.inl:SetAlpha(1)
        end
        if x._sqCoordBox then
            skinWayboundCoords(x, false)
        end
        if x.LEISTE and type(x.LEISTE.apply) == 'function' then
            pcall(x.LEISTE.apply)
        end
        if type(q._sqOrigUpdateGrip) == 'function' then
            pcall(q._sqOrigUpdateGrip)
        end
        if type(x._sqOrigBlizzBack) == 'function' then
            pcall(x._sqOrigBlizzBack)
        end
    end
end

local function syncWorldMapNativeHeader(map)
    map = map or _G.WorldMapFrame
    local bf = map and map.BorderFrame
    if not (map and bf) then return end
    local docked = ns.CompanionReader ~= nil and wayboundMapOwned(map)
    local alpha = docked and 0 or 1
    local function setVis(obj)
        if not obj then return end
        if obj.SetAlpha then obj:SetAlpha(alpha) end
        local skin = ns.DarkSkin
        local by = skin and skin.byFrame and skin.byFrame[obj]
        if by then
            for _, border in pairs(by) do
                if border and border.SetAlpha then border:SetAlpha(alpha) end
            end
        end
    end
    -- Keep CloseButton Shown so CompanionReader's secure X button can click it;
    -- only suppress its stray native visual peeking above the unified header.
    setVis(bf.CloseButton)
    local mm = bf.MaximizeMinimizeFrame
    if mm then
        setVis(mm)
        setVis(mm.MaximizeButton)
        setVis(mm.MinimizeButton)
    end
    setVis(bf.Tutorial)
    if bf.PortraitContainer then
        setVis(bf.PortraitContainer)
        if not InCombatLockdown() then
            if docked then bf.PortraitContainer:Hide() else bf.PortraitContainer:Show() end
        end
    end
    if map.NavBar then
        local hideNav = docked and (wayboundActive() or openMapStitched())
        if map.NavBar.SetAlpha then map.NavBar:SetAlpha(hideNav and 0 or 1) end
    end
end

local function skinWayboundBar()
    local x = wayboundX()
    local skin = ns.DarkSkin
    if not (x and x.bar and skin) then return end
    skinWayboundCoords(x, wayboundMapOwned(_G.WorldMapFrame) and x.docked == true)
    local media = skin.ESPRESSO_MEDIA
    local isEsp = skin.isStudio and type(media) == 'table'
    local isChar = skin.material == 'charcoal'
    if not isEsp then
        if x.bar._sqEspBg then x.bar._sqEspBg:Hide() end
        if x.bar._sqEspRule then x.bar._sqEspRule:Hide() end
        if x.LOOK and x.LOOK.barOverlay then x.LOOK.barOverlay:SetAlpha(1) end
        if x.LOOK and x.LOOK.inl then x.LOOK.inl:SetAlpha(1) end
        if x.LEISTE and x.LEISTE.holder then
            if x.LEISTE.holder._sqEspTray then x.LEISTE.holder._sqEspTray:Hide() end
            if x.LEISTE.holder._sqEspTrayEdge then x.LEISTE.holder._sqEspTrayEdge:Hide() end
            if x.LEISTE.holder._sqEspTrayBorder then x.LEISTE.holder._sqEspTrayBorder:Hide() end
        end
        return
    end

    -- 1. Matte smoked-espresso bar backdrop + brushed antique-brass hairline bottom rule
    for _, r in ipairs({ x.bar:GetRegions() }) do
        if r and r.GetObjectType and r:GetObjectType() == 'Texture' and not r._sqOwned then
            r:SetAlpha(0)
        end
    end
    if not x.bar._sqEspBg then
        local bg = x.bar:CreateTexture(nil, 'BACKGROUND', nil, -6)
        bg._sqOwned = true
        bg:SetAllPoints(x.bar)
        x.bar._sqEspBg = bg
        local rule = x.bar:CreateTexture(nil, 'OVERLAY', nil, 4)
        rule._sqOwned = true
        rule:SetPoint('BOTTOMLEFT', x.bar, 'BOTTOMLEFT', 0, 0)
        rule:SetPoint('BOTTOMRIGHT', x.bar, 'BOTTOMRIGHT', 0, 0)
        rule:SetHeight(1)
        rule:SetColorTexture(0.72, 0.56, 0.26, 0.62)
        x.bar._sqEspRule = rule
    end
    if isChar then x.bar._sqEspBg:SetColorTexture(0.052, 0.055, 0.060, 0.96)
    else x.bar._sqEspBg:SetColorTexture(0.062, 0.050, 0.040, 0.96) end
    x.bar._sqEspBg:Show()
    x.bar._sqEspRule:Show()
    if x.LOOK then
        if x.LOOK.barOverlay then x.LOOK.barOverlay:SetAlpha(0) end
        if x.LOOK.inl then
            if isChar then x.LOOK.inl:SetColorTexture(0.036, 0.038, 0.042, 0.95)
            else x.LOOK.inl:SetColorTexture(0.04, 0.032, 0.026, 0.95) end
        end
    end

    -- 2. Breadcrumb bar (World > Kalimdor > Orgrimmar) -> sleek flat obsidian + 1px antique-brass pills
    -- matching Knowledge's Reader/Map tabs (zero gray Blizzard bevel, zero muddy olive halo, zero stray trailing chevron!)
    local nav = x.NAV
    if nav then
        local function skinCrumbButton(b, isHome, isLastVisible)
            if not b then return end
            b.xoffset = 10
            if not b._sqEspPill then
                local bg = b:CreateTexture(nil, 'BACKGROUND', nil, -4)
                bg:SetPoint('TOPLEFT', b, 'TOPLEFT', 0, -5)
                bg:SetPoint('BOTTOMRIGHT', b, 'BOTTOMRIGHT', 0, 5)
                local edges = {}
                for _, side in ipairs({'TOP','BOTTOM','LEFT','RIGHT'}) do
                    local e = b:CreateTexture(nil, 'BORDER', nil, 1)
                    if side == 'TOP' or side == 'BOTTOM' then
                        e:SetHeight(1)
                        e:SetPoint(side..'LEFT', bg, side..'LEFT')
                        e:SetPoint(side..'RIGHT', bg, side..'RIGHT')
                    else
                        e:SetWidth(1)
                        e:SetPoint('TOP'..side, bg, 'TOP'..side)
                        e:SetPoint('BOTTOM'..side, bg, 'BOTTOM'..side)
                    end
                    e:SetColorTexture(0.66, 0.52, 0.27, 0.72)
                    edges[side] = e
                end
                b._sqEspPill = bg
                b._sqEspPillEdges = edges
            else
                b._sqEspPill:ClearAllPoints()
                b._sqEspPill:SetPoint('TOPLEFT', b, 'TOPLEFT', 0, -5)
                b._sqEspPill:SetPoint('BOTTOMRIGHT', b, 'BOTTOMRIGHT', 0, 5)
            end
            if ns.DarkSkin and ns.DarkSkin.material == 'charcoal' then
                b._sqEspPill:SetColorTexture(0.044, 0.047, 0.052, 0.94)
            else
                b._sqEspPill:SetColorTexture(0.052, 0.042, 0.032, 0.94)
            end
            b._sqEspPill:Show()
            if b._sqEspPillEdges then
                for _, e in pairs(b._sqEspPillEdges) do e:Show() end
            end
            local nt = b.GetNormalTexture and b:GetNormalTexture()
            local pt = b.GetPushedTexture and b:GetPushedTexture()
            local ht = b.GetHighlightTexture and b:GetHighlightTexture()
            if nt then nt:SetColorTexture(0, 0, 0, 0) end
            if pt then
                pt:ClearAllPoints()
                pt:SetPoint('TOPLEFT', b._sqEspPill, 'TOPLEFT', 1, -1)
                pt:SetPoint('BOTTOMRIGHT', b._sqEspPill, 'BOTTOMRIGHT', -1, 1)
                pt:SetColorTexture(0.18, 0.13, 0.07, 0.40)
            end
            if ht then
                ht:ClearAllPoints()
                ht:SetPoint('TOPLEFT', b._sqEspPill, 'TOPLEFT', 1, -1)
                ht:SetPoint('BOTTOMRIGHT', b._sqEspPill, 'BOTTOMRIGHT', -1, 1)
                ht:SetColorTexture(0.84, 0.66, 0.32, 0.14)
            end
            if b.shadow then b.shadow:SetAlpha(0) end
            if b.sel then
                b.sel:ClearAllPoints()
                b.sel:SetPoint('TOPLEFT', b._sqEspPill, 'TOPLEFT', 1, -1)
                b.sel:SetPoint('BOTTOMRIGHT', b._sqEspPill, 'BOTTOMRIGHT', -1, 1)
                b.sel:SetColorTexture(0.76, 0.58, 0.28, 0.16)
            end
            if b.arrowUp then
                b.arrowUp:SetTexture(media.crumbSep)
                b.arrowUp:SetTexCoord(0, 1, 0, 1)
                b.arrowUp:SetSize(8, 8)
                b.arrowUp:ClearAllPoints()
                b.arrowUp:SetPoint('LEFT', b, 'RIGHT', 1, 0)
                b.arrowUp:SetAlpha(isLastVisible and 0 or 0.92)
            end
            if b.arrowDown then
                b.arrowDown:SetTexture(media.crumbSep)
                b.arrowDown:SetTexCoord(0, 1, 0, 1)
                b.arrowDown:SetSize(8, 8)
                b.arrowDown:ClearAllPoints()
                b.arrowDown:SetPoint('LEFT', b, 'RIGHT', 1, 0)
                b.arrowDown:SetAlpha(isLastVisible and 0 or 0.92)
            end
            local ma = b.menuArrow
            if ma then
                ma:SetSize(18, 20)
                ma:ClearAllPoints()
                ma:SetPoint('RIGHT', b, 'RIGHT', -2, 0)
                local mnt = ma.GetNormalTexture and ma:GetNormalTexture()
                local mpt = ma.GetPushedTexture and ma:GetPushedTexture()
                local mht = ma.GetHighlightTexture and ma:GetHighlightTexture()
                if mnt then
                    mnt:ClearAllPoints()
                    mnt:SetAllPoints(ma)
                    mnt:SetColorTexture(0, 0, 0, 0)
                end
                if mpt then
                    mpt:ClearAllPoints()
                    mpt:SetPoint('TOPLEFT', ma, 'TOPLEFT', 1, -1)
                    mpt:SetPoint('BOTTOMRIGHT', ma, 'BOTTOMRIGHT', -1, 1)
                    mpt:SetColorTexture(0.18, 0.13, 0.07, 0.35)
                end
                if mht then
                    mht:ClearAllPoints()
                    mht:SetPoint('TOPLEFT', ma, 'TOPLEFT', 1, -1)
                    mht:SetPoint('BOTTOMRIGHT', ma, 'BOTTOMRIGHT', -1, 1)
                    mht:SetColorTexture(0.84, 0.66, 0.32, 0.18)
                end
                if ma.art then
                    ma.art:SetSize(9, 9)
                    if ma.art.SetDesaturated then ma.art:SetDesaturated(true) end
                    ma.art:SetVertexColor(0.84, 0.68, 0.36, 0.95)
                end
            end
            if b.text then
                b.text:ClearAllPoints()
                if isHome then
                    b.text:SetPoint('LEFT', b, 'LEFT', 10, 0)
                    b.text:SetPoint('RIGHT', b, 'RIGHT', -10, 0)
                    local tw = b.text:GetStringWidth()
                    if tw and tw > 1 then
                        b:SetWidth(math.min(128, math.max(44, tw + 22)))
                    end
                else
                    b.text:SetPoint('LEFT', b, 'LEFT', 10, 0)
                end
                b.text:SetTextColor(isHome and 0.94 or 0.94, isHome and 0.80 or 0.88, isHome and 0.48 or 0.72, 1)
            end
        end

        -- Find last currently visible breadcrumb so no stray trailing '>' hangs after it
        local lastIdx = 0
        if type(nav.btn) == 'table' then
            for i = 1, (nav.maxi or #nav.btn) do
                if nav.btn[i] and nav.btn[i]:IsShown() then lastIdx = i end
            end
        end
        if nav.home then
            skinCrumbButton(nav.home, true, lastIdx == 0)
            if not nav.home._sqEspSep then
                local sep = nav.home:CreateTexture(nil, 'OVERLAY', nil, 3)
                nav.home._sqEspSep = sep
            end
            nav.home._sqEspSep:SetTexture(media.crumbSep)
            nav.home._sqEspSep:SetTexCoord(0, 1, 0, 1)
            nav.home._sqEspSep:SetSize(8, 8)
            nav.home._sqEspSep:ClearAllPoints()
            nav.home._sqEspSep:SetPoint('LEFT', nav.home, 'RIGHT', 1, 0)
            nav.home._sqEspSep:SetShown(lastIdx > 0)
            if not nav.home._sqFitHooked and type(nav.home.Fit) == 'function' then
                nav.home._sqFitHooked = true
                local origFit = nav.home.Fit
                nav.home.Fit = function(self, name)
                    origFit(self, name)
                    if ns.DarkSkin and ns.DarkSkin.isStudio then
                        skinCrumbButton(self, true, false)
                    end
                end
            end
        end
        if type(nav.btn) == 'table' then
            for i = 1, (nav.maxi or #nav.btn) do
                local b = nav.btn[i]
                if b then
                    skinCrumbButton(b, false, i == lastIdx)
                    if b:IsShown() then
                        local p, rel, rp, ox, oy = b:GetPoint(1)
                        if p == 'LEFT' and rp == 'RIGHT' and rel and math.abs((ox or 0) - 10) > 0.1 then
                            b:ClearAllPoints()
                            b:SetPoint('LEFT', rel, 'RIGHT', 10, oy or 0)
                        end
                    end
                end
            end
        end
        if nav.overflow then
            skinCrumbButton(nav.overflow, false, false)
            if not nav.overflow.text and not nav.overflow._sqOvText then
                local fs = nav.overflow:CreateFontString(nil, 'OVERLAY', 'GameFontNormal')
                fs:SetPoint('CENTER', nav.overflow, 'CENTER', 0, 0)
                fs:SetText('...')
                nav.overflow._sqOvText = fs
            end
            if nav.overflow._sqOvText then
                nav.overflow._sqOvText:SetTextColor(0.94, 0.80, 0.48, 1)
            end
            if not nav.overflow._sqEspSep then
                local sep = nav.overflow:CreateTexture(nil, 'OVERLAY', nil, 3)
                nav.overflow._sqEspSep = sep
            end
            nav.overflow._sqEspSep:SetTexture(media.crumbSep)
            nav.overflow._sqEspSep:SetTexCoord(0, 1, 0, 1)
            nav.overflow._sqEspSep:SetSize(8, 8)
            nav.overflow._sqEspSep:ClearAllPoints()
            nav.overflow._sqEspSep:SetPoint('LEFT', nav.overflow, 'RIGHT', 1, 0)
            nav.overflow._sqEspSep:SetShown(nav.overflow:IsShown() and lastIdx > 0)
        end
    end

    -- 3. Monochrome Inkscape antique-brass toolbar icons (compass, map, lock/unlock, gear)
    local kn = x.KNOEPFE
    if kn then
        local function swapBtn(btn, texPath, sz)
            if not (btn and texPath) then return end
            sz = sz or 18
            if btn.wbBild then
                btn.wbBild:SetTexture(texPath)
                btn.wbBild:SetTexCoord(0, 1, 0, 1)
                btn.wbBild:SetSize(sz, sz)
                btn.wbBild:SetVertexColor(1, 1, 1, 0.95)
            end
            if btn.wbLicht then
                btn.wbLicht:SetTexture(texPath)
                btn.wbLicht:SetTexCoord(0, 1, 0, 1)
                btn.wbLicht:SetSize(sz, sz)
                btn.wbLicht:SetVertexColor(1, 0.92, 0.72, 0.42)
            end
        end
        swapBtn(kn.ich, media.compass, 18)
        swapBtn(kn.wechsel, media.map, 18)
        swapBtn(kn.rad, media.gear, 18)
        local db = _G.WBMT_DB
        local locked = type(db) == 'table' and (
            (type(db.layers) == 'table' and db.layers.fest == true)
            or db.locked == true
        )
        swapBtn(kn.schloss, locked and media.lock or media.unlock, 18)
    end

    -- 4. Expand/collapse chevron + subtle antique-brass vertical divider
    local aus = x.AUSFAHREN
    if aus then
        if aus.linie then aus.linie:SetColorTexture(0.72, 0.56, 0.26, 0.45) end
        if aus.knopf then
            local closed = type(aus.zu) == 'function' and aus.zu() or false
            local texPath = closed and media.chevronR or media.chevronL
            for _, r in ipairs({ aus.knopf:GetRegions() }) do
                if r and r.GetObjectType and r:GetObjectType() == 'Texture' then
                    local layer = r.GetDrawLayer and r:GetDrawLayer()
                    if layer == 'OVERLAY' then
                        r:SetTexture(texPath)
                        r:SetTexCoord(0, 1, 0, 1)
                        r:SetSize(14, 14)
                        r:SetVertexColor(1, 1, 1, 0.95)
                    end
                end
            end
        end
    end

    -- 5. Round layer toggle buttons -> 3D Blender cast-brass circular ring + monochrome antique-brass icons!
    local lei = x.LEISTE
    if lei then
        if lei.holder then
            local p1, _, rp1 = lei.holder:GetPoint(1)
            local isWrapped = (p1 == 'TOPRIGHT' and rp1 == 'BOTTOMRIGHT')
                or (lei.sep ~= nil and not lei.sep:IsShown())
            if isWrapped then
                if not lei.holder._sqEspTray then
                    local tray = lei.holder:CreateTexture(nil, 'BACKGROUND', nil, -4)
                    tray:SetPoint('TOPLEFT', lei.holder, 'TOPLEFT', -4, 3)
                    tray:SetPoint('BOTTOMRIGHT', lei.holder, 'BOTTOMRIGHT', 4, -3)
                    lei.holder._sqEspTray = tray
                    local edge = lei.holder:CreateTexture(nil, 'BACKGROUND', nil, -3)
                    edge:SetPoint('TOPLEFT', tray, 'TOPLEFT', 0, 0)
                    edge:SetPoint('TOPRIGHT', tray, 'TOPRIGHT', 0, 0)
                    edge:SetHeight(1)
                    edge:SetColorTexture(0.72, 0.56, 0.26, 0.52)
                    lei.holder._sqEspTrayEdge = edge
                else
                    lei.holder._sqEspTray:ClearAllPoints()
                    lei.holder._sqEspTray:SetPoint('TOPLEFT', lei.holder, 'TOPLEFT', -4, 3)
                    lei.holder._sqEspTray:SetPoint('BOTTOMRIGHT', lei.holder, 'BOTTOMRIGHT', 4, -3)
                end
                if isChar then lei.holder._sqEspTray:SetColorTexture(0.046, 0.049, 0.054, 0.92)
                else lei.holder._sqEspTray:SetColorTexture(0.055, 0.044, 0.034, 0.92) end
                lei.holder._sqEspTray:Show()
                if skin.SmallBorder then
                    if not lei.holder._sqEspTrayBorder and not InCombatLockdown() then
                        local borderHost = skin:SmallBorder(lei.holder)
                        if borderHost then
                            borderHost:ClearAllPoints()
                            borderHost:SetPoint('TOPLEFT', lei.holder._sqEspTray, 'TOPLEFT', 0, 0)
                            borderHost:SetPoint('BOTTOMRIGHT', lei.holder._sqEspTray, 'BOTTOMRIGHT', 0, 0)
                            lei.holder._sqEspTrayBorder = borderHost
                        end
                    elseif lei.holder._sqEspTrayBorder then
                        skin:SmallBorder(lei.holder)
                    end
                end
                if lei.holder._sqEspTrayBorder then
                    lei.holder._sqEspTrayBorder:Show()
                    if lei.holder._sqEspTrayEdge then lei.holder._sqEspTrayEdge:Hide() end
                elseif lei.holder._sqEspTrayEdge then
                    lei.holder._sqEspTrayEdge:Show()
                end
            else
                if lei.holder._sqEspTray then lei.holder._sqEspTray:Hide() end
                if lei.holder._sqEspTrayEdge then lei.holder._sqEspTrayEdge:Hide() end
                if lei.holder._sqEspTrayBorder then lei.holder._sqEspTrayBorder:Hide() end
            end
        end
        local function tintLayerIcons()
            if not (ns.DarkSkin and ns.DarkSkin.isStudio) then return end
            local charMode = ns.DarkSkin.material == 'charcoal'
            for _, b in ipairs(lei.btns or {}) do
                if b.ring then
                    if b.mRing and b.ring.RemoveMaskTexture then
                        pcall(b.ring.RemoveMaskTexture, b.ring, b.mRing)
                    end
                    b.ring:SetTexture(media.ring)
                    b.ring:SetTexCoord(0, 1, 0, 1)
                    b.ring:SetVertexColor(1, 1, 1, 1)
                end
                if b.disc then
                    if charMode then b.disc:SetColorTexture(0.044, 0.046, 0.051, 0.95)
                    else b.disc:SetColorTexture(0.052, 0.042, 0.032, 0.95) end
                end
                if b.icon then
                    if b.icon.SetDesaturated then b.icon:SetDesaturated(true) end
                    local dimmed = b.strike and b.strike:IsShown()
                    if dimmed then
                        b.icon:SetVertexColor(0.52, 0.42, 0.26, 0.68)
                    else
                        b.icon:SetVertexColor(0.92, 0.76, 0.44, 0.98)
                    end
                end
                if b.strike then
                    b.strike:SetColorTexture(0.74, 0.46, 0.28, 0.85)
                end
            end
        end
        tintLayerIcons()
        if not lei._sqEspIconHooked then
            lei._sqEspIconHooked = true
            if type(lei.sync) == 'function' then
                hooksecurefunc(lei, 'sync', tintLayerIcons)
            end
            if type(lei.apply) == 'function' then
                hooksecurefunc(lei, 'apply', tintLayerIcons)
            end
        end
    end
end

local function syncWayboundDocked(map)
    map = map or _G.WorldMapFrame
    local x = wayboundX()
    local q = x and x.WIN
    local wbFrame = x and x.frame
    if not (map and x and q and wbFrame and x.docked) then return end
    if not wayboundMapOwned(map) then return end
    if InCombatLockdown() and wbFrame:IsProtected() then Drawer.pending = true; return end
    local s, kk, bf, bfW, readerScale = wayboundDockMetrics(map, x)
    local targetScale = kk / s
    if math.abs((wbFrame:GetScale() or 1) - targetScale) > 0.0005 then
        wbFrame:SetScale(targetScale)
    end
    local barScale = math.max(0.50, math.min(0.64, (readerScale * 0.90) / kk))
    if x.bar and math.abs((x.bar:GetScale() or 1) - barScale) > 0.0005 then
        x.bar:SetScale(barScale)
    end
    -- Match CompanionReader's exact 38-unit header bottom (scaled to BorderFrame)
    -- and inset 4px inside BorderFrame's carved wood border so no parchment
    -- sliver peeks above Waybound's bar and nothing clips the left/right beams.
    local padTop = (bf and map:GetTop() and bf:GetTop()) and math.max(0, bf:GetTop() - map:GetTop()) or 0
    local topOff = (ns.CompanionReader ~= nil) and (38 * (bfW / 780) - padTop) or (tonumber(q.TOP) or 24)
    local sideInset = 4 * s / kk
    local sc = map.ScrollContainer
    local leftHost = (sc and sc.GetLeft and sc:GetLeft() and map.GetLeft and map:GetLeft() and sc:GetLeft() > map:GetLeft() + 10) and sc or map
    wbFrame:ClearAllPoints()
    wbFrame:SetPoint('TOP', map, 'TOP', 0, -topOff * s / kk)
    wbFrame:SetPoint('LEFT', leftHost, 'LEFT', sideInset, 0)
    wbFrame:SetPoint('BOTTOMRIGHT', sc or map, 'BOTTOMRIGHT', -sideInset, sideInset)
    local barH = tonumber(x.BAR_H) or 34
    local insetH = (x.LOOK and x.LOOK.nav) and 3 or 0
    if type(q.Inner) == 'function' then
        pcall(q.Inner, 0, 0, barH + insetH, 0, 0)
    end
    local isEsp = ns.DarkSkin and ns.DarkSkin.isStudio and type(ns.DarkSkin.ESPRESSO_MEDIA) == 'table'
    if x.LOOK and x.LOOK.inl then
        x.LOOK.inl:SetAlpha(isEsp and 0 or 1)
    end
    if x.vp then
        local barVisualH = barH * barScale + (isEsp and 0 or insetH)
        x.vp:ClearAllPoints()
        x.vp:SetPoint('TOPLEFT', wbFrame, 'TOPLEFT', 0, -barVisualH)
        x.vp:SetPoint('BOTTOMRIGHT', wbFrame, 'BOTTOMRIGHT', 0, 0)
    end
    if bf and bf.SetFrameStrata and not (InCombatLockdown() and bf:IsProtected()) then
        local mapStrata = (map.GetFrameStrata and map:GetFrameStrata()) or 'HIGH'
        if bf:GetFrameStrata() ~= mapStrata then
            pcall(bf.SetFrameStrata, bf, mapStrata)
        end
    end
    syncWayboundChrome(true)
    syncWorldMapNativeHeader(map)
    if x.LEISTE and type(x.LEISTE.apply) == 'function' then
        pcall(x.LEISTE.apply)
    elseif x.LEISTE and type(x.LEISTE.layout) == 'function' then
        pcall(x.LEISTE.layout)
    end
    pcall(skinWayboundBar)
    pcall(skinWayboundCoords, x, true, readerScale, kk)
    if type(x.MapDirty) == 'function' then pcall(x.MapDirty) end
    if ns.CompanionReader and type(ns.CompanionReader.SyncStrata) == 'function' then
        pcall(ns.CompanionReader.SyncStrata, ns.CompanionReader)
    end
end

local function installWayboundBridge()
    local x = wayboundX()
    local q = x and x.WIN
    if not (x and q) or q._sqMapDrawerBridged then return end
    q._sqMapDrawerBridged = true

    if type(q.PlaceWindow) == 'function' then
        local origPlace = q.PlaceWindow
        q._sqOrigPlaceWindow = origPlace
        q.PlaceWindow = function(map, ...)
            if wayboundMapOwned(map) then
                if not (InCombatLockdown() and map.IsProtected and map:IsProtected()) then
                    local bw, bh = 702, 534
                    if type(q.BlizzSize) == 'function' then
                        local okB, w0, h0 = pcall(q.BlizzSize, map)
                        if okB and type(w0) == 'number' and type(h0) == 'number' and w0 > 0 and h0 > 0 then
                            bw, bh = w0, h0
                        end
                    end
                    if math.abs((map:GetWidth() or 0) - bw) > 0.5 or math.abs((map:GetHeight() or 0) - bh) > 0.5 then
                        map:SetSize(bw, bh)
                    end
                end
                if Drawer.ready and map:IsShown() then
                    Drawer:Fit()
                end
                return
            end
            return origPlace(map, ...)
        end
    end

    if type(q.ApplyCVars) == 'function' then
        local origCVars = q.ApplyCVars
        q.ApplyCVars = function(...)
            local ret = origCVars(...)
            if enabled() and Drawer.ready then
                Drawer:KeepWindowed()
            elseif enabled() and not InCombatLockdown() and SetCVar and GetCVarBool and GetCVarBool('questLogOpen') then
                pcall(SetCVar, 'questLogOpen', '0')
            end
            return ret
        end
    end

    if type(q.Dock) == 'function' then
        local origDock = q.Dock
        q._sqOrigDock = origDock
        q.Dock = function(...)
            local ret = origDock(...)
            local map = _G.WorldMapFrame
            if wayboundMapOwned(map) then
                syncWayboundDocked(map)
                if Drawer.ready then
                    Drawer:QueueCloser()
                end
                if ns.CompanionMapPins and type(ns.CompanionMapPins.Refresh) == 'function' then
                    pcall(ns.CompanionMapPins.Refresh, ns.CompanionMapPins)
                end
            else
                syncWayboundChrome(false)
            end
            return ret
        end
    end

    if type(q.UpdateGrip) == 'function' then
        local origGrip = q.UpdateGrip
        q._sqOrigUpdateGrip = origGrip
        q.UpdateGrip = function(...)
            local ret = origGrip(...)
            if wayboundMapOwned(_G.WorldMapFrame) then
                syncWayboundChrome(true)
            end
            return ret
        end
    end

    if type(q.QlEcht) == 'function' then
        local origQl = q.QlEcht
        q._sqOrigQlEcht = origQl
        q.QlEcht = function(on, ...)
            if on and wayboundMapOwned(_G.WorldMapFrame) then
                return origQl(false, ...)
            end
            return origQl(on, ...)
        end
    end

    if type(x.BorderStrata) == 'function' then
        local origBorder = x.BorderStrata
        x.BorderStrata = function(strata, ...)
            if wayboundMapOwned(_G.WorldMapFrame) then
                local map = _G.WorldMapFrame
                strata = (map and map.GetFrameStrata and map:GetFrameStrata()) or 'HIGH'
            end
            return origBorder(strata, ...)
        end
    end

    if type(x.BlizzBack) == 'function' then
        local origBack = x.BlizzBack
        x._sqOrigBlizzBack = origBack
        x.BlizzBack = function(...)
            local ret = origBack(...)
            if wayboundMapOwned(_G.WorldMapFrame) then
                syncWayboundChrome(true)
                pcall(skinWayboundBar)
            end
            return ret
        end
    end

    if type(x.SymSize) == 'function' then
        local origSymSize = x.SymSize
        x.SymSize = function(...)
            local sz = origSymSize(...)
            if wayboundMapOwned(_G.WorldMapFrame) and type(sz) == 'number' then
                return math.min(sz, 22)
            end
            return sz
        end
    end

    if type(x.ShowCrumbs) == 'function' then
        local origCrumbs = x.ShowCrumbs
        x.ShowCrumbs = function(...)
            local ret = origCrumbs(...)
            pcall(skinWayboundBar)
            return ret
        end
    end
    if type(x.LockArt) == 'function' then
        local origLock = x.LockArt
        x.LockArt = function(...)
            local ret = origLock(...)
            pcall(skinWayboundBar)
            return ret
        end
    end
    if x.KNOEPFE and x.KNOEPFE.schloss and x.KNOEPFE.schloss.HookScript then
        x.KNOEPFE.schloss:HookScript('OnClick', function() pcall(skinWayboundBar) end)
    end
    if x.AUSFAHREN and x.AUSFAHREN.knopf and x.AUSFAHREN.knopf.HookScript then
        x.AUSFAHREN.knopf:HookScript('OnClick', function() pcall(skinWayboundBar) end)
    end
    if x.LEISTE and type(x.LEISTE.layout) == 'function' then
        local origLayout = x.LEISTE.layout
        x.LEISTE.layout = function(...)
            local ret = origLayout(...)
            pcall(skinWayboundBar)
            return ret
        end
    end
    if x.LEISTE and type(x.LEISTE.apply) == 'function' then
        local origApply = x.LEISTE.apply
        x.LEISTE.apply = function(...)
            local ret = origApply(...)
            pcall(skinWayboundBar)
            return ret
        end
    end
    if x.bar and x.bar.HookScript then
        x.bar:HookScript('OnSizeChanged', function() pcall(skinWayboundBar) end)
    end
    if ns.DarkSkin and ns.DarkSkin.OnTheme and not Drawer._sqWbThemeHooked then
        Drawer._sqWbThemeHooked = true
        ns.DarkSkin:OnTheme(function()
            pcall(skinWayboundBar)
            local wx = wayboundX()
            if wx then
                pcall(skinWayboundCoords, wx, wayboundMapOwned(_G.WorldMapFrame) and wx.docked == true)
            end
        end)
    end
    if x.frame and x.frame.HookScript then
        x.frame:HookScript('OnShow', function()
            if wayboundMapOwned(_G.WorldMapFrame) then
                syncWayboundDocked(_G.WorldMapFrame)
                if Drawer.ready then Drawer:QueueCloser() end
            end
        end)
        x.frame:HookScript('OnHide', function()
            if Drawer.ready then Drawer:QueueCloser() end
        end)
    end
end

function Drawer:SyncNativeHeader(map)
    syncWorldMapNativeHeader(map)
end

function Drawer:Owns(frame)
    return self.ready and frame ~= nil and frame == WorldMapFrame and enabled() or false
end

-- The quest drawer's bottom is the minimap panel's top (the XP bar) and its
-- sides are the panel's sides. The panel is always shown, the drawer not.
-- Returned in UIParent units.
local function panelRect()
    local panel = ns.MinimapPanel and ns.MinimapPanel.frame
    local left, right, top = panel and panel:GetLeft(), panel and panel:GetRight(), panel and panel:GetTop()
    if not (left and right and top) then return end
    local k = panel:GetEffectiveScale() / UIParent:GetEffectiveScale()
    return left * k, right * k, top * k
end
-- The map opens toward the screen centre: leftward from a drawer on the right half.
local function leftward(left, right)
    return not left or left + right > UIParent:GetWidth()
end

-- The quest list's minimum height while the map is out: up to the top of the
-- character sheet as it opens above chat (LayoutWindows:DrawerTop, known even
-- while the sheet is closed), in the quest drawer's frame units. Nil when the
-- sheet is no chat drawer.
local function reachHeight()
    local lw = ns.LayoutWindows
    local top = CharacterFrame and lw and ((lw.BaselineDrawerTop and lw:BaselineDrawerTop(CharacterFrame)) or lw:DrawerTop(CharacterFrame))
    local drawer = ns.QuestDrawer and ns.QuestDrawer.frame
    local dScale = drawer and drawer:GetEffectiveScale() or 1
    local uiScale = UIParent:GetEffectiveScale()
    local dBot = drawer and drawer:GetBottom()
    local base = (dBot and dScale > 0 and uiScale > 0) and (dBot * dScale / uiScale) or select(3, panelRect())
    if not top or not base or dScale <= 0 then return end
    local _, ph, _, uy = ns.LayoutEditor:Metrics()
    local reach = ((ph - top) / uy - base) * uiScale / dScale
    if reach > 0 then return reach end
end

local function place(self)
    local map, drawer = WorldMapFrame, ns.QuestDrawer.frame
    if map:IsMaximized() then
        syncOpenMapHold(false)
        syncWayboundChrome(false)
        syncWorldMapNativeHeader(map)
        -- Blizzard sizes the full-screen map from UIParent at the panel's own scale.
        if math.abs(map:GetScale() - 1) > .0005 then map:SetScale(1) end
        return
    end
    syncOpenMapHold(true)
    -- The quest list opens first. It is protected: in combat that waits.
    if not drawer:IsShown() then
        if InCombatLockdown() then self.pending = true else drawer:Show() end
    end
    local left, right = panelRect()
    local width, height = map:GetSize()
    if not left or width <= 0 or height <= 0 then return end
    local bf = map.BorderFrame
    local padTop, padBot, padLeft, padRight = 0, 0, 0, 0
    if bf and map:GetTop() and map:GetBottom() and bf:GetTop() and bf:GetBottom() then
        padTop = math.max(0, bf:GetTop() - map:GetTop())
        padBot = math.max(0, map:GetBottom() - bf:GetBottom())
        if map:GetLeft() and bf:GetLeft() then padLeft = math.max(0, map:GetLeft() - bf:GetLeft()) end
        if map:GetRight() and bf:GetRight() then padRight = math.max(0, bf:GetRight() - map:GetRight()) end
    end
    local effWidth = width + padLeft + padRight
    local effHeight = height + padTop + padBot
    local toLeft = leftward(left, right)
    local room = toLeft and left or UIParent:GetWidth() - right
    -- Exactly the quest list's height (bottoms and tops level), at the map's own
    -- aspect, unless the room toward the centre is narrower than that width.
    -- During the pull-up before the slide (Opened) that is the height the list
    -- is growing to: the map, held invisible meanwhile, keeps one scale instead
    -- of being rescaled on every step (opened that way, the frame-buffered map
    -- showed its pins on bare parchment, without its detail tiles).
    local listHeight = drawer:GetHeight()
    if self.finalHeight then
        if InCombatLockdown() or listHeight >= self.finalHeight - .5 then self.finalHeight = nil
        else listHeight = self.finalHeight end
    end
    local tall = listHeight * drawer:GetEffectiveScale() / UIParent:GetEffectiveScale()
    local scale = math.max(.1, math.min((room - MARGIN) / effWidth, tall / effHeight))
    if math.abs(map:GetScale() - scale) > .0005 then map:SetScale(scale) end
    local skin = ns.DarkSkin
    local borderOwner = map.BorderFrame or map
    if skin and skin.MatchBorderScale then skin:MatchBorderScale(borderOwner, drawer, 'dialog') end
    local point, relativePoint = 'BOTTOMLEFT', 'BOTTOMRIGHT'
    if toLeft then point, relativePoint = 'BOTTOMRIGHT', 'BOTTOMLEFT' end
    -- Exact screen-pixel gap so WorldMapFrame.BorderFrame's proportional dialog rim
    -- and QuestDrawer's compact rim kiss flush with zero corner smash.
    local mapEff = scale * UIParent:GetEffectiveScale()
    local seamLocal = 0
    if skin and skin.RimOuterPixels then
        local gapPx = skin:RimOuterPixels(drawer, 'compact') + skin:RimOuterPixels(borderOwner, 'dialog')
        if skin.material == 'gear' then
            gapPx = math.max(0, skin:RimOuterPixels(borderOwner, 'dialog') - skin:RimOuterPixels(drawer, 'compact'))
        end
        seamLocal = mapEff > 0 and (gapPx / mapEff) or 0
    end
    local xOff = toLeft and (-padRight - seamLocal) or (padLeft + seamLocal)
    local yOff = padBot
    local current, relative, curRelPoint, curX, curY = map:GetPoint(1)
    if map:GetNumPoints() ~= 1 or current ~= point or relative ~= drawer
        or curRelPoint ~= relativePoint
        or math.abs((curX or 0) - xOff) > .05
        or math.abs((curY or 0) - yOff) > .05 then
        map:ClearAllPoints()
        map:SetPoint(point, drawer, relativePoint, xOff, yOff)
    end
    syncWorldMapNativeHeader(map)
    if wayboundActive() then
        syncWayboundDocked(map)
    end
end

function Drawer:Fit()
    local map = WorldMapFrame
    if self.fitting or not self:Owns(map) or not map:IsShown() then return end
    -- The map has no protected parts, so moving and scaling it is allowed in
    -- combat; were a client ever to protect it, that would wait for combat's end.
    if InCombatLockdown() and map:IsProtected() then self.pending = true; return end
    self.fitting = true
    local ok, err = pcall(place, self)
    self.fitting = false
    if not ok then geterrorhandler()(err) end
    self:QueueCloser()
end

function Drawer:Queue()
    if self.fitting or self.queued then return end
    self.queued = true
    C_Timer.After(0, function() self.queued = nil; self:Fit() end)
end

-- The map just showed: pull the quest list up to its minimum height (or let
-- it unfold, when collapsed), then slide the map out once that has finished.
-- In combat the list is protected and keeps its height; SetReach records the
-- pull-up for combat's end and the map slides out at once at the current height.
function Drawer:Opened()
    local map, quests = WorldMapFrame, ns.QuestDrawer
    if not self:Owns(map) then return end
    local drawer, delay = quests.frame, 0
    self.finalHeight = nil
    if not map:IsMaximized() then
        local collapsed, before, reach = not drawer:IsShown(), drawer:GetHeight(), reachHeight()
        quests:SetReach(reach)
        if not InCombatLockdown() and (collapsed or reach and reach > before + .5) then
            delay = ns.DrawerMotion:Unfold() or 0
            -- Where the pull-up ends (QuestDrawer:SetReach's target); place()
            -- sizes the held map for it.
            if delay > 0 and reach then self.finalHeight = math.max(reach, quests.naturalHeight or before) end
        end
    end
    self.openedAt, self.openDelay = GetTime(), delay
    self:Fit()
    -- Plays only when the map really sits on the drawer (DrawerMotion's anchor
    -- check). Legal in combat: an addon-owned stand-in is sized and the map gets
    -- only a render-only alpha animation and a scale restatement. A protected
    -- map would open instantly instead.
    if not (InCombatLockdown() and map:IsProtected()) then
        ns.DrawerMotion:Open(map, drawer, nil, nil, leftward(panelRect()) and 'left' or 'right', delay)
    end
    if ns.CompanionReader and type(ns.CompanionReader.OnWorldMapShown) == 'function' then
        pcall(ns.CompanionReader.OnWorldMapShown, ns.CompanionReader)
    end
    self:DockSpokenPlaces()
end

-- Move Spoken_Places's map side-tab toggle off the QuestDrawer edge onto a
-- compact square slot on the Minimap (beside the tracking magnifying glass),
-- and open its lore panel on the clear outer side of the map instead of over
-- Quests. Hooks run SYNCHRONOUSLY (never C_Timer.After(0)) so Spoken_Places's
-- Relayout/FollowMap calls never render a single flash frame on the map header
-- or strobe on the minimap.
function Drawer:DockSpokenPlaces()
    local toggle = _G.SpokenPlacesPanelToggle
    local panel = _G.SpokenPlacesPanel
    local map = WorldMapFrame
    local docked = self:Owns(map) and map and map:IsShown() and not map:IsMaximized()

    if toggle and not toggle._sqMinimapHooked then
        toggle._sqMinimapHooked = true
        local function redockToggle()
            if self._dockingSpoken then return end
            self:DockSpokenPlaces()
        end
        hooksecurefunc(toggle, 'SetPoint', redockToggle)
        hooksecurefunc(toggle, 'SetScale', redockToggle)
        if toggle.SetParent then hooksecurefunc(toggle, 'SetParent', redockToggle) end
        if toggle.SetFrameStrata then hooksecurefunc(toggle, 'SetFrameStrata', redockToggle) end
        if toggle.SetFrameLevel then hooksecurefunc(toggle, 'SetFrameLevel', redockToggle) end
        toggle:HookScript('OnShow', redockToggle)
    end
    if panel and not panel._sqMapSideHooked then
        panel._sqMapSideHooked = true
        local function redockPanel()
            if self._dockingSpoken then return end
            self:DockSpokenPlaces()
        end
        hooksecurefunc(panel, 'SetPoint', redockPanel)
        panel:HookScript('OnShow', redockPanel)
    end

    if not docked then return end
    if self._dockingSpoken then return end
    self._dockingSpoken = true
    if toggle and _G.Minimap then
        -- Style LargeSideTabButtonTemplate into a clean compact square matching
        -- the Minimap tracking magnifying glass instead of a protruding side tab.
        if not toggle._sqCleanChrome then
            toggle._sqCleanChrome = true
            if not InCombatLockdown() and toggle.SetSize then
                toggle:SetSize(36, 36)
            end
            for _, key in ipairs({ 'Background', 'SelectedTexture', 'TabGlow', 'HighlightTexture' }) do
                if toggle[key] and toggle[key].SetAlpha then
                    toggle[key]:SetAlpha(0)
                end
            end
            if toggle.Icon and toggle.Icon.SetTexCoord then
                toggle.Icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
                toggle.Icon:ClearAllPoints()
                toggle.Icon:SetPoint('TOPLEFT', toggle, 'TOPLEFT', 2, -2)
                toggle.Icon:SetPoint('BOTTOMRIGHT', toggle, 'BOTTOMRIGHT', -2, 2)
                local bg = toggle:CreateTexture(nil, 'BACKGROUND', nil, -6)
                bg:SetColorTexture(0.05, 0.04, 0.04, 0.92)
                bg:SetAllPoints(toggle)
                if ns.DarkSkin and ns.DarkSkin.SmallBorder then
                    ns.DarkSkin:SmallBorder(toggle)
                end
            end
        end
        local mmScale = _G.Minimap:GetEffectiveScale()
        local parentScale = toggle:GetParent() and toggle:GetParent():GetEffectiveScale() or mmScale
        local baseW = toggle.GetWidth and toggle:GetWidth() or 36
        if baseW <= 0 then baseW = 36 end
        -- Target exact 20x20 Minimap units (matching MinimapCluster.Tracking!)
        local desiredScale = (parentScale > 0 and mmScale > 0) and ((20 / baseW) * mmScale / parentScale) or 0.48
        if math.abs((toggle:GetScale() or 1) - desiredScale) > 0.001 then
            toggle:SetScale(desiredScale)
        end
        local toggleEff = parentScale * desiredScale
        local k = (toggleEff > 0 and mmScale > 0) and (mmScale / toggleEff) or 1
        local wantX, wantY = 25 * k, 3 * k
        local p, rel, rp, cx, cy = toggle:GetPoint(1)
        if toggle:GetNumPoints() ~= 1 or p ~= 'BOTTOMLEFT' or rel ~= _G.Minimap or rp ~= 'BOTTOMLEFT'
            or math.abs((cx or 0) - wantX) > 0.25 or math.abs((cy or 0) - wantY) > 0.25 then
            toggle:ClearAllPoints()
            toggle:SetPoint('BOTTOMLEFT', _G.Minimap, 'BOTTOMLEFT', wantX, wantY)
        end
        local wantLevel = (_G.Minimap:GetFrameLevel() or 26) + 15
        if toggle:GetFrameStrata() ~= 'MEDIUM' then toggle:SetFrameStrata('MEDIUM') end
        if toggle:GetFrameLevel() ~= wantLevel then toggle:SetFrameLevel(wantLevel) end
    end
    if panel and panel:IsShown() and leftward(panelRect()) then
        local edge = map.BorderFrame or map
        local gap = (ns.DarkSkin and ns.DarkSkin.StackedGap and ns.DarkSkin:StackedGap('dialog', 'dialog')) or 4
        local wantX = -math.max(4, gap)
        local p, rel, rp, cx = panel:GetPoint(1)
        if panel:GetNumPoints() ~= 2 or p ~= 'TOPRIGHT' or rel ~= edge or rp ~= 'TOPLEFT'
            or math.abs((cx or 0) - wantX) > 0.25 then
            panel:ClearAllPoints()
            panel:SetPoint('TOPRIGHT', edge, 'TOPLEFT', wantX, 0)
            panel:SetPoint('BOTTOMRIGHT', edge, 'BOTTOMLEFT', wantX, 0)
        end
    end
    self._dockingSpoken = nil
end

-- Only the windowed map without its quest log panel is this drawer: the
-- maximized map is Blizzard's full-screen panel with its own blackout, and the
-- quests already show beside it. Every opener reads these settings when the
-- map shows (QuestLogOwnerMixin:GetOpenDisplayState, ShouldShowQuestLogPanel;
-- WorldMapMixin:OnShow). Maximizing or opening the panel still works for the
-- map it is done on and is undone when that map closes. L and quest-detail
-- links (ToggleQuestLog, OpenQuestLog) always add the panel; that stays native.
function Drawer:KeepWindowed()
    if not self:Owns(WorldMapFrame) then return end
    if GetCVarBool('miniWorldMap') and not GetCVarBool('questLogOpen') then return end
    if InCombatLockdown() then self.pending = true; return end
    if not GetCVarBool('miniWorldMap') then SetCVar('miniWorldMap', '1') end
    if GetCVarBool('questLogOpen') then SetCVar('questLogOpen', '0') end
end

-- The secure click action refuses buttons with access constraints or that
-- forbid scripted input (SecureTemplates.lua, SECURE_ACTIONS.click).
local function clickable(button)
    if not button or not button.Click then return end
    if button.HasAccessConstraints and button:HasAccessConstraints() then return end
    local aspect = Enum.ForbiddenAspect and Enum.ForbiddenAspect.ScriptedInput
    if aspect and button.HasAnyForbiddenAspects and button:HasAnyForbiddenAspects(aspect) then return end
    return button
end

-- Measured in game (2026-11-12, /sqmap): on the first open after a reload the
-- terrain layer can stay at alpha 0 although its tiles are loaded
-- (isWaitingForLoad nil, layer and global alpha 1); only the pins and the
-- canvas background drew. The layer's own RefreshAlpha (Blizzard_MapCanvas
-- DetailLayer: loaded -> layerAlpha * globalAlpha) puts it right. For the
-- first two seconds after an open, a loaded layer still at 0 gets that call;
-- textures only, nothing protected, nothing kept running afterwards.
local watcher = CreateFrame('Frame')
watcher:Hide()
watcher:SetScript('OnUpdate', function(frame, elapsed)
    frame.left = (frame.left or 0) - elapsed
    local map = WorldMapFrame
    if frame.left <= 0 or not (map and map:IsShown() and map.detailLayerPool) then frame:Hide(); return end
    for layer in map.detailLayerPool:EnumerateActive() do
        if layer.IsFullyLoaded and layer:IsFullyLoaded() and layer:GetAlpha() < 0.01
            and (layer:GetLayerAlpha() or 0) * (layer:GetGlobalAlpha() or 0) > 0 then
            layer:RefreshAlpha()
        end
    end
end)
function Drawer:WatchTerrain()
    if openMapStitched() or wayboundActive() then
        watcher:Hide()
        return
    end
    watcher.left = 2
    watcher:Show()
end

function Drawer:Initialize()
    if self.ready then return true end
    local map, quests, skin = WorldMapFrame, ns.QuestDrawer, ns.DarkSkin
    if not (map and map.BorderFrame and quests.ready and skin) then return end
    -- The minimap's zone button runs ToggleWorldMap, exactly what M does. The
    -- theme conceals it, which does not stop Button:Click (only a disabled
    -- button ignores it). Blizzard's Map & Quest Log micro button
    -- (ToggleQuestLog, which always adds the quest panel) serves a client without it.
    self.openTarget = clickable(MinimapCluster and MinimapCluster.ZoneTextButton) or clickable(QuestLogMicroButton)
    -- On a closed map this button does nothing: HideUIPanel returns for a hidden frame.
    self.closeTarget = clickable(map.BorderFrame.CloseButton)
    quests.closeButton:SetAttribute('clickbutton', self.closeTarget)
    -- The Map arrow: the minimap panel's side arrow, here a secure action
    -- button on the quest list that clicks the map's opener (a toggle).
    local arrow = skin:DrawerArrow(quests.frame, 'Map', 'SecureActionButtonTemplate')
    arrow:SetAttribute('useOnKeyDown', false)
    arrow:SetAttribute('type', 'click')
    arrow:SetAttribute('clickbutton', self.openTarget)
    self.arrow = arrow
    -- The click on the map's title plate: a secure button with no art over the
    -- plate (which belongs to the map), a child of the quest list and placed
    -- by rectangle (PlaceCloser), so it is never anchored to the map.
    local closer = CreateFrame('Button', nil, quests.frame, 'SecureActionButtonTemplate')
    closer:Hide()
    closer:RegisterForClicks('LeftButtonUp')
    closer:SetAttribute('useOnKeyDown', false)
    closer:SetAttribute('type', 'click')
    closer:SetAttribute('clickbutton', self.closeTarget)
    -- The plate lights under the mouse like a raised button.
    local function light(hovered)
        local plate = skin.titlePlates[map.BorderFrame]
        if plate then plate.paint(true, false, hovered) end
    end
    closer:HookScript('OnEnter', function() light(true) end)
    closer:HookScript('OnLeave', function() light(false) end)
    self.closer = closer
    -- The way back: the same drawer arrow on the map's edge beside the list,
    -- pointing at the list, clicking the map's close button. Also a child of
    -- the quest list placed by rectangle (PlaceCloser), drawn above the map.
    local back = skin:DrawerArrow(quests.frame, 'Map', 'SecureActionButtonTemplate')
    back:Hide()
    back:SetAttribute('useOnKeyDown', false)
    back:SetAttribute('type', 'click')
    back:SetAttribute('clickbutton', self.closeTarget)
    -- A map closed in combat leaves it shown (it then clicks nothing) until
    -- combat ends; its art and name stay invisible meanwhile (SyncArrow).
    back:HookScript('OnEnter', function() if back.arrow:GetAlpha() == 0 then back.label:Hide() end end)
    self.back = back
    -- Panel management re-anchors the map to its native place whenever panels
    -- change; place it back at once, before a frame is drawn there.
    hooksecurefunc(map, 'SetPoint', function() self:Fit() end)
    if type(map.SynchronizeDisplayState) == 'function' then
        hooksecurefunc(map, 'SynchronizeDisplayState', function() syncWorldMapNativeHeader(map) end)
    end
    map:HookScript('OnShow', function()
        self:Opened()
        self:SyncArrow()
        self:WatchTerrain()
    end)
    map:HookScript('OnHide', function()
        self.finalHeight = nil
        self:KeepWindowed()
        ns.QuestDrawer:SetReach(nil)
        self:SyncArrow()
        self:QueueCloser()
    end)
    -- Blizzard's quest-panel toggle on the canvas corner (WorldMapMixin:
    -- AddOverlayFrames). QuestLogOwnerMixin:SynchronizeDisplayState shows it
    -- on every open of the windowed map; it stays hidden while the map is
    -- this drawer and native otherwise (the setting applies at the next open).
    -- A plain unprotected button: hiding it is allowed in combat.
    local toggle = map.SidePanelToggle
    local function hideToggle()
        if toggle:IsShown() and self:Owns(map) and not map:IsMaximized() then toggle:Hide() end
    end
    if toggle then toggle:HookScript('OnShow', hideToggle) end
    self.ready = true
    syncOpenMapHold(enabled())
    installWayboundBridge()
    if toggle then hideToggle() end
    self:KeepWindowed()
    return true
end

-- The arrow points toward the screen centre: it pulls the map out. While the
-- map is shown it is hidden; in combat, where a secure button cannot be
-- hidden, it is turned back instead (still the same toggle) until combat ends.
function Drawer:SyncArrow()
    local arrow, back = self.arrow, self.back
    if not arrow then return end
    local open = WorldMapFrame:IsShown()
    local toLeft = leftward(panelRect())
    ns.DarkSkin:PointDrawerArrow(arrow, (toLeft ~= open) and 'left' or 'right')
    -- The way back points at the list. Its art goes as the map closes: in
    -- combat it cannot be hidden, otherwise PlaceCloser hides it next frame
    -- (texture alpha is not protected). A map reopened before then finds it
    -- still in place: its art returns with the map's content.
    ns.DarkSkin:PointDrawerArrow(back, toLeft and 'right' or 'left')
    if not open then
        back.arrow:SetAlpha(0); back.label:Hide()
    elseif back:IsShown() and back.arrow:GetAlpha() == 0 then
        back.arrow:SetAlpha(1)
        ns.DrawerMotion:Reveal(back.arrow, self.openDelay)
    end
    if InCombatLockdown() then self.pending = true; return end
    arrow:SetShown(enabled() and self.openTarget ~= nil and not open)
end

-- The closer covers the map's title plate while the map is out beside the
-- list; the way-back arrow sits on the map's edge beside the list. Out of
-- combat only: a map opened in combat gets them when combat ends (M, Escape,
-- its X and the list's close button work throughout), and one closed in combat
-- leaves them, clicking nothing, until then.
function Drawer:PlaceCloser()
    local closer, back, map, drawer = self.closer, self.back, WorldMapFrame, ns.QuestDrawer.frame
    if not closer then return end
    if InCombatLockdown() then self.pending = true; return end
    local skin = ns.DarkSkin
    local plate = skin.titlePlates[map.BorderFrame]
    local unifiedReader = ns.CompanionReader ~= nil
    local open = self:Owns(map) and self.closeTarget and map:IsShown() and not map:IsMaximized()
    if plate then
        plate:SetAlpha((open and unifiedReader) and 0 or 1)
    end
    local dleft, dbottom = drawer:GetLeft(), drawer:GetBottom()
    local left, bottom, width, height
    if open and not unifiedReader and plate and plate:IsVisible() then left, bottom, width, height = plate:GetRect() end
    self:DockSpokenPlaces()
    if left and dleft and dbottom then
        local k = plate:GetEffectiveScale() / drawer:GetEffectiveScale()
        closer:ClearAllPoints()
        closer:SetPoint('BOTTOMLEFT', drawer, 'BOTTOMLEFT', left * k - dleft, bottom * k - dbottom)
        closer:SetSize(width * k, height * k)
        closer:SetFrameLevel(self.arrow:GetFrameLevel())
        closer:Show()
    else
        closer:Hide()
    end
    left, bottom, width, height = nil, nil, nil, nil
    if open then left, bottom, width, height = map:GetRect() end
    if not (left and dleft and dbottom) then back:Hide(); return end
    -- The opener's place on the list's side (Attach), mirrored onto the map:
    -- as far inside the map's edge that meets the list as the opener sits
    -- outside the list, centred on the map's height. List frame units, like
    -- the opener's offset.
    local k = map:GetEffectiveScale() / drawer:GetEffectiveScale()
    local dScale = drawer:GetEffectiveScale()
    local inset = ((skin.RimOuterPixels and dScale and dScale > 0)
        and (skin:RimOuterPixels(skin.questFrame or drawer, 'compact') / dScale)
        or (skin.RimOuterWidth and skin:RimOuterWidth('compact'))
        or (skin.styles.compact.offset - skin.styles.compact.edge * 4.5 / 13)) + 2
    local x = leftward(panelRect()) and (left + width) * k - inset or left * k + inset
    back:ClearAllPoints()
    back:SetPoint('CENTER', drawer, 'BOTTOMLEFT', x - dleft, (bottom + height / 2) * k - dbottom)
    -- Above the map and its border frame (HIGH), so it shows over the canvas.
    local rim = skin.byFrame[map.BorderFrame] and skin.byFrame[map.BorderFrame].dialog
    back:SetFrameStrata(map.BorderFrame:GetFrameStrata())
    back:SetFrameLevel((rim or map.BorderFrame):GetFrameLevel() + 3)
    back.arrow:SetAlpha(1)
    if not back:IsShown() then
        back:Show()
        -- It appears with the map's content: the open motion's remaining hold, then its fade.
        local delay = self.openedAt and (self.openDelay or 0) - (GetTime() - self.openedAt) or 0
        ns.DrawerMotion:Reveal(back.arrow, math.max(0, delay))
    end
end
-- The plate's rectangle settles with the map's placement: read it next frame.
function Drawer:QueueCloser()
    if not self.closer or self.closerQueued then return end
    self.closerQueued = true
    C_Timer.After(0, function() self.closerQueued = nil; self:PlaceCloser() end)
end

-- After every full quest drawer layout (out of combat only): the arrow's side
-- and the close button's map action.
function Drawer:Attach()
    local quests = ns.QuestDrawer
    if InCombatLockdown() or not quests.ready or not self:Initialize() then return end
    local frame, arrow, skin = quests.frame, self.arrow, ns.DarkSkin
    quests.closeButton:SetAttribute('type', enabled() and self.closeTarget and 'click' or nil)
    -- Centred on that side, 2 beyond the compact rim's painted outer edge: the
    -- meter arrow's place on the minimap panel's side.
    local fScale = frame:GetEffectiveScale()
    local out = ((skin.RimOuterPixels and fScale and fScale > 0)
        and (skin:RimOuterPixels(skin.questFrame or frame, 'compact') / fScale)
        or (skin.RimOuterWidth and skin:RimOuterWidth('compact'))
        or (skin.styles.compact.offset - skin.styles.compact.edge * 4.5 / 13)) + 2
    arrow:ClearAllPoints()
    if leftward(panelRect()) then arrow:SetPoint('CENTER', frame, 'LEFT', -out, 0)
    else arrow:SetPoint('CENTER', frame, 'RIGHT', out, 0) end
    arrow:SetFrameLevel(quests.titlePlate:GetFrameLevel() + 1)
    self:SyncArrow()
    self:QueueCloser()
    syncOpenMapHold(enabled() and not (WorldMapFrame and WorldMapFrame:IsMaximized()))
    if skin.OnTheme and not self.themeHooked then
        self.themeHooked = true
        skin:OnTheme(function()
            if not InCombatLockdown() then
                self:Attach()
                if WorldMapFrame and WorldMapFrame:IsShown() then self:Fit() end
            end
        end)
    end
end

hooksecurefunc(ns.QuestDrawer, 'Layout', function() Drawer:Attach() end)
-- The map's height follows the list's in the same frame: after each native
-- quest pass (Refit) and each step of a pull-up (FitReach) that runs while the
-- map is shown (after combat); the pull-up that precedes the slide is
-- absorbed by place()'s final height.
hooksecurefunc(ns.QuestDrawer, 'Refit', function() Drawer:Fit() end)
hooksecurefunc(ns.QuestDrawer, 'FitReach', function() Drawer:Fit() end)

local events = CreateFrame('Frame')
events:RegisterEvent('PLAYER_REGEN_ENABLED')
events:RegisterEvent('ADDON_LOADED')
events:SetScript('OnEvent', function(_, event, arg1)
    if event == 'ADDON_LOADED' then
        if arg1 == 'OpenMap' and Drawer.ready then
            syncOpenMapHold(enabled() and not (WorldMapFrame and WorldMapFrame:IsMaximized()))
        elseif arg1 == 'Waybound_Map' then
            installWayboundBridge()
            if Drawer.ready and WorldMapFrame and WorldMapFrame:IsShown() then
                Drawer:Fit()
            end
        end
        return
    end
    -- Only work that combat deferred: the quest list's show, the settings, a
    -- refit, the arrow's and closer's visibility. A held-back pull-up resumes
    -- in QuestDrawer.lua.
    if not Drawer.pending then return end
    Drawer.pending = nil
    Drawer:KeepWindowed()
    Drawer:Fit()
    Drawer:SyncArrow()
    Drawer:QueueCloser()
end)

installWayboundBridge()
