-- SPDX-License-Identifier: MIT
-- One open motion for every drawer (chat-header windows, Friends, quests).
--
-- The drawer itself is never moved, scaled or resized: it sits at its final
-- place for the whole motion, so layout code that reads its rectangle sees the
-- same values with or without the motion. Two things play instead:
--   1. an addon-owned, unprotected proxy (the empty window shell: shared fill
--      and gold rim) grows upward from the drawer's bottom edge (or sideways
--      from the edge it is attached by), while a render-only Alpha animation
--      holds the drawer invisible;
--   2. the drawer's content fades in and the proxy fades out.
-- Nothing writes the drawer's own alpha, so when the animation ends or is
-- stopped for any reason the drawer shows exactly as it would without it.
-- Closing stays immediate.
--
-- The earlier slide (a zero-duration first order plus ten delayed Translation
-- pieces on the native panel) froze the client on the character sheet. Do not
-- animate the geometry of a native panel here.
local _, ns = ...
local Motion = {
    enabled = true, -- false: every drawer opens instantly
    grow = .36,     -- the shell unfolds (keystone corners -> black line -> beam sweep)
    fade = .20,     -- content fades in cleanly once the beams seat into the keystones
    lead = .74,     -- share of the unfold that passes before the content starts to appear
    minHeight = 16, -- fallback rim room for non-Espresso materials
}
ns.DrawerMotion = Motion
-- Shipped values. Edited ones live in ns.db.windows (only keys that were
-- changed) and are read each time a drawer opens.
Motion.defaults = { style = 'unfold', grow = .36, fade = .20 }
function Motion:Setting(key)
    local values = ns.db and ns.db.windows
    local value
    if type(values) == 'table' then value = values[key] end
    if value == nil then return self.defaults[key] end
    return value
end
-- Zero-length steps are avoided: see the note on the earlier slide above.
local function load()
    Motion.enabled = Motion:Setting('style') ~= 'none'
    Motion.grow = math.max(.05, tonumber(Motion:Setting('grow')) or Motion.defaults.grow)
    Motion.fade = math.max(.05, tonumber(Motion:Setting('fade')) or Motion.defaults.fade)
end
-- The unfold's easing (quartic ease-out, a long soft landing), shared with
-- motions outside this file such as the quest list's pull-up.
function Motion:Ease(progress)
    return 1 - (1 - math.max(0, math.min(1, progress))) ^ 4
end
-- The current unfold time, or nil when drawers open instantly.
function Motion:Unfold()
    load()
    return self.enabled and self.grow or nil
end

local states = setmetatable({}, { __mode = 'k' }) -- frame -> state, or false
local closeStates = setmetatable({}, { __mode = 'k' }) -- frame -> close retract state
local rimGroups = setmetatable({}, { __mode = 'k' })

-- Held at 0 for the unfold, then faded in. No SetToFinalAlpha: the region's own
-- alpha is never written, so nothing here can leave it invisible.
local function alphaGroup(region)
    local group = region:CreateAnimationGroup()
    local hold = group:CreateAnimation('Alpha')
    hold:SetOrder(1); hold:SetDuration(Motion.grow * Motion.lead); hold:SetFromAlpha(0); hold:SetToAlpha(0)
    local fade = group:CreateAnimation('Alpha')
    fade:SetOrder(2); fade:SetDuration(Motion.fade); fade:SetFromAlpha(0); fade:SetToAlpha(1)
    group:SetLooping('NONE')
    group.hold, group.fadeIn = hold, fade
    return group
end
-- Groups are kept per frame; the durations follow the current settings.
-- `delay` lengthens the hold for a motion that starts later.
local function play(group, delay)
    group:Stop()
    group.hold:SetDuration((delay or 0) + Motion.grow * Motion.lead); group.fadeIn:SetDuration(Motion.fade)
    group:Play()
end

local function within(region, frame)
    for _ = 1, 40 do
        if region == frame then return true end
        region = region and region.GetParent and region:GetParent()
        if not region then return false end
    end
    return false
end

-- DarkSkin control rims and slot fills ignore their parent's alpha, so the
-- drawer's animation does not reach them. Returns those inside `frame`.
local function ignoringRims(frame)
    local found = {}
    local function consider(region)
        if region and region.IsIgnoringParentAlpha and region:IsIgnoringParentAlpha() then
            found[#found + 1] = region
        end
    end
    for owner, byStyle in pairs(ns.DarkSkin and ns.DarkSkin.byFrame or {}) do
        if within(owner, frame) then
            for _, border in pairs(byStyle) do
                consider(border); consider(border.slotFill); consider(border.espressoOuterBlack)
            end
        end
    end
    return found
end

-- A rim's stored alpha is derived from its control's effective alpha. One that
-- was (re)computed while the drawer was held invisible is recomputed by its
-- owner's existing SetAlpha posthook; the owner's alpha itself is unchanged.
local function refreshRims(frame)
    local seen = {}
    for owner, byStyle in pairs(ns.DarkSkin and ns.DarkSkin.byFrame or {}) do
        if within(owner, frame) then
            for _, border in pairs(byStyle) do
                local alphaOwner = border.alphaOwner
                if alphaOwner and not seen[alphaOwner] then
                    seen[alphaOwner] = true
                    alphaOwner:SetAlpha(alphaOwner:GetAlpha())
                end
            end
        end
    end
end

-- The first time a window opens under the animation, the client can leave its
-- children's anchors unresolved (measured on the character sheet: equipment
-- slots shown at full alpha with no rectangle, so nothing drew). Re-stating
-- the scale resolves them; done as the motion starts, so the content is in
-- place while it fades in, and once more when it ends.
local function settle(frame)
    if InCombatLockdown() and frame:IsProtected() then return end
    local scale = frame:GetScale()
    Motion.settling = true
    frame:SetScale(scale * 1.0001)
    frame:SetScale(scale)
    Motion.settling = nil
end

local function finish(state)
    if not state.running then return end
    state.running = nil
    state.proxy:SetScript('OnUpdate', nil)
    state.proxy:Hide()
    if state.group:IsPlaying() then state.group:Stop() end
    for _, group in ipairs(state.rims or {}) do
        if group:IsPlaying() then group:Stop() end
    end
    state.rims = nil
    if state.frame:IsVisible() then settle(state.frame) end
    if state.frame:IsVisible() then pcall(refreshRims, state.frame) end
    -- A fill created during the first show can keep an unresolved rectangle
    -- (see settle); refit it now that the window has settled.
    local parchment = ns.NativeParchmentSkins
    local splitChar = state.frame == CharacterFrame and ns.CharacterDock and ns.CharacterDock.IsSplitActive and ns.CharacterDock:IsSplitActive()
    if not splitChar and parchment and parchment.fills and parchment.fills[state.frame] and state.frame:IsVisible()
        and not InCombatLockdown() then
        pcall(parchment.Fill, parchment, state.frame)
    end
end

local function build(frame, style)
    local skin = ns.DarkSkin
    local proxy = CreateFrame('Frame', nil, UIParent)
    proxy:Hide()
    proxy:EnableMouse(false)
    proxy.ignoreInLayout = true
    local fill = proxy:CreateTexture(nil, 'BACKGROUND', nil, -8)
    -- Fixed-size corner caps: the rim does not stretch while the proxy grows.
    local border = skin:Panel(proxy, style, 0, { motionProxy = true })
    if border then border.isMotionProxy = true; skin:RefreshBorderEdges(border) end
    local state = { frame = frame, proxy = proxy, fill = fill, border = border, style = style,
        group = alphaGroup(frame) }
    state.group:SetScript('OnFinished', function() finish(state) end)
    frame:HookScript('OnHide', function()
        state.played = nil
        finish(state)
    end)
    return state
end

local function anchoredTo(frame, anchor)
    for i = 1, frame:GetNumPoints() do
        local _, relative = frame:GetPoint(i)
        if relative == anchor then return true end
    end
end

local function open(frame, anchor, shell, style, direction, delay)
    if not ns.DarkSkin or not frame:IsVisible() then return end
    if anchor and not anchoredTo(frame, anchor) then return end
    shell = shell or frame
    local state = states[frame]
    if state == nil then
        -- A client missing any of these methods opens instantly, every time.
        local ok, built = pcall(build, frame, style or 'dialog')
        state = ok and built or false
        states[frame] = state
    end
    if not state or state.played or state.running then return end
    state.played = true
    delay = math.max(0, tonumber(delay) or 0)

    local proxy, skin = state.proxy, ns.DarkSkin
    local useStyle = state.style or style or 'dialog'
    -- 'left' grows from the shell's right edge toward the left, 'right' the
    -- reverse; anything else is the upward unfold from the bottom edge.
    local sideways = direction == 'left' or direction == 'right'
    local extent = sideways and proxy.SetWidth or proxy.SetHeight
    local function targetProxyGeometry()
        local uiScale = UIParent:GetEffectiveScale()
        local sScale = shell:GetEffectiveScale()
        local realBorder = skin.byFrame[shell] and skin.byFrame[shell][useStyle]
        local pEffScale = (realBorder and realBorder:GetEffectiveScale())
            or (anchor and anchor.GetEffectiveScale and anchor:GetEffectiveScale())
            or sScale
        if not (pEffScale and pEffScale > 0) then pEffScale = uiScale end
        if not (sScale and sScale > 0) then sScale = pEffScale end
        local conv = sScale / pEffScale
        local fullW = (shell:GetWidth() or 0) * conv
        local fullH = (shell:GetHeight() or 0) * conv
        return pEffScale / uiScale, conv, fullW, fullH
    end
    local function syncProxyScale(pScale, conv, fullW, fullH)
        local curScale = proxy:GetScale() or 1
        if math.abs(curScale - pScale) > 0.001 then proxy:SetScale(pScale) end
        if state.border then
            local wantInner = math.abs(conv - 1) > 0.001 and conv or nil
            if state.border.innerScaleFactor ~= wantInner then
                state.border.innerScaleFactor = wantInner
                skin:FitPanelBorder(state.border, proxy, skin.styles[useStyle])
                skin:RefreshBorderEdges(state.border)
            end
        end
        if sideways then
            if fullH > 1 then proxy:SetHeight(fullH) end
        else
            if fullW > 1 then proxy:SetWidth(fullW) end
        end
    end
    -- The stand-in takes the shell's place when it starts to grow: after a
    -- delay the shell may have changed size meanwhile (the quest list's pull-up).
    local function place()
        proxy:SetFrameStrata(frame:GetFrameStrata())
        proxy:SetFrameLevel(math.max(0, frame:GetFrameLevel() - 1))
        local pScale, conv, fullW, fullH = targetProxyGeometry()
        syncProxyScale(pScale, conv, fullW, fullH)
        proxy:ClearAllPoints()
        if sideways then
            local edge = direction == 'left' and 'RIGHT' or 'LEFT'
            proxy:SetPoint('TOP' .. edge, shell, 'TOP' .. edge, 0, 0)
        else
            proxy:SetPoint('BOTTOMLEFT', shell, 'BOTTOMLEFT', 0, 0)
        end
        local minExt = (skin.MinProxyExtent and skin:MinProxyExtent(useStyle)) or Motion.minHeight
        local full0 = sideways and fullW or fullH
        local initExt = math.min(minExt, math.max(1, full0 > 0 and full0 or minExt))
        extent(proxy, initExt)
        skin:StylePanelBackground(state.fill, state.border)
        if skin.SyncKeystoneMotion and skin:SyncKeystoneMotion(proxy, state.fill, state.border, direction, 0) then
            proxy:SetAlpha(1)
        else
            if skin.SyncProxyCorners then skin:SyncProxyCorners(state.border, initExt) end
            proxy:SetAlpha(0)
        end
    end
    local placed = delay == 0
    if placed then place() else proxy:SetAlpha(0) end

    state.running = true
    state.runId = (state.runId or 0) + 1
    local myRunId = state.runId
    local hold = Motion.grow * Motion.lead
    local elapsed, total = 0, math.max(Motion.grow, hold + Motion.fade)
    local _, _, _, fillAlpha = skin:FillColor()
    fillAlpha = math.min(.98, tonumber(fillAlpha) or .66)
    proxy:SetScript('OnUpdate', function(_, delta)
        elapsed = elapsed + math.min(0.05, math.max(0, delta or 0))
        local pScale, conv, fullW, fullH = targetProxyGeometry()
        local full = sideways and fullW or fullH
        if elapsed >= delay + total or not full or full <= 0 or not frame:IsVisible() then
            finish(state)
            return
        end
        if not state.rims then
            settle(frame)
            -- First tick: every OnShow handler has run and created its rims.
            state.rims = {}
            for _, rim in ipairs(ignoringRims(frame)) do
                local group = rimGroups[rim]
                if not group then group = alphaGroup(rim); rimGroups[rim] = group end
                play(group, math.max(0, delay - elapsed))
                state.rims[#state.rims + 1] = group
            end
        end
        -- The delay: the drawer is held invisible and no stand-in shows yet.
        local t = elapsed - delay
        if t < 0 then return end
        if not placed then place(); placed = true
        else syncProxyScale(pScale, conv, fullW, fullH) end
        -- Unfold: a long, soft landing (quartic ease-out), respecting min corner-cap extent.
        local minExt = (skin.MinProxyExtent and skin:MinProxyExtent(useStyle)) or Motion.minHeight
        local u = math.max(0, math.min(1, t / Motion.grow))
        local curExt = math.max(math.min(minExt, full), full * Motion:Ease(u))
        extent(proxy, curExt)
        local shown = math.max(0, math.min(1, (t - hold) / Motion.fade))
        if skin.SyncKeystoneMotion and skin:SyncKeystoneMotion(proxy, state.fill, state.border, direction, u) then
            proxy:SetAlpha((1 - shown) / (1 - fillAlpha * shown))
        else
            if skin.SyncProxyCorners then skin:SyncProxyCorners(state.border, curExt) end
            -- Smooth fade-in over first 14% of unfold + constant-opacity hand-over as content appears.
            local intro = math.min(1, t / math.max(0.03, Motion.grow * 0.14))
            proxy:SetAlpha(intro * (1 - shown) / (1 - fillAlpha * shown))
        end
    end)
    proxy:Show()
    play(state.group, delay)
    -- The motion ends itself; this only covers one that did not.
    C_Timer.After(delay + total + .1, function()
        if state.runId == myRunId then finish(state) end
    end)
end

-- A region outside the drawer that belongs to it (the map's way-back arrow on
-- the quest list): held invisible for `delay` plus the drawer's hold, then
-- faded in with its content. Render-only, like the drawer's own animation.
function Motion:Reveal(region, delay)
    load()
    if not self.enabled or not region or not region.CreateAnimationGroup then return end
    local group = rimGroups[region]
    if not group then group = alphaGroup(region); rimGroups[region] = group end
    play(group, math.max(0, tonumber(delay) or 0))
end

-- Call from the drawer's OnShow, after its placement code. Plays at most once
-- per shown state. With `anchor`, it plays only when the drawer really sits on
-- that anchor (a drawer combat leaves unplaced keeps its native place and opens
-- instantly). `shell` is the frame whose rectangle is the painted window and
-- `style` its DarkSkin rim style; they default to the drawer and 'dialog'.
-- `direction` 'left' or 'right' slides the shell out sideways from the edge
-- the drawer is attached by, with the same timing and easing; it defaults to
-- the upward unfold. `delay` seconds hold the drawer invisible before its
-- shell starts to grow (default none). Any error means an instant open.
function Motion:Open(frame, anchor, shell, style, direction, delay)
    load()
    self:CancelClose(frame)
    if not self.enabled or not frame or not frame.CreateAnimationGroup then return end
    local ok = pcall(open, frame, anchor, shell, style, direction, delay)
    if not ok and states[frame] then pcall(finish, states[frame]) end
end

local function finishClose(cs, runDone)
    if not cs or not cs.running then return end
    cs.running = nil
    cs.proxy:SetScript('OnUpdate', nil)
    cs.proxy:Hide()
    local cb = cs.onDone
    cs.onDone = nil
    cs.onProgress = nil
    if cs.frame and cs.frame.SetAlpha then
        pcall(cs.frame.SetAlpha, cs.frame, 1)
    end
    if cs.frame and cs.frame.titlePlate and cs.frame.titlePlate.SetAlpha then
        pcall(cs.frame.titlePlate.SetAlpha, cs.frame.titlePlate, 1)
    end
    for _, rim in ipairs(cs.rims or {}) do
        if rim and rim.SetAlpha then pcall(rim.SetAlpha, rim, 1) end
    end
    cs.rims = nil
    if runDone and type(cb) == 'function' then
        pcall(cb)
    end
end

function Motion:CancelClose(frame)
    local cs = frame and closeStates[frame]
    if cs and cs.running then
        finishClose(cs, false)
    end
end

function Motion:IsClosing(frame)
    local cs = frame and closeStates[frame]
    return cs ~= nil and cs.running == true
end

local function buildClose(frame, style)
    local skin = ns.DarkSkin
    local proxy = CreateFrame('Frame', nil, UIParent)
    proxy:Hide()
    proxy:EnableMouse(false)
    proxy.ignoreInLayout = true
    local fill = proxy:CreateTexture(nil, 'BACKGROUND', nil, -8)
    local border = skin:Panel(proxy, style or 'compact', 0, { motionProxy = true })
    if border then border.isMotionProxy = true; skin:RefreshBorderEdges(border) end
    local cs = { frame = frame, proxy = proxy, fill = fill, border = border, style = style or 'compact' }
    frame:HookScript('OnHide', function()
        if cs.running and not cs.handingOff then
            finishClose(cs, false)
        end
    end)
    return cs
end

local function closeMotion(frame, anchor, shell, style, onDone, onProgress, direction)
    shell = shell or frame
    local skin = ns.DarkSkin
    if not (skin and frame and frame:IsVisible()) then
        if type(onDone) == 'function' then onDone() end
        return
    end
    if states[frame] and states[frame].running then
        finish(states[frame])
    end
    local fullH = shell:GetHeight() or 0
    local fullW = shell:GetWidth() or 0
    if fullH <= 2 or fullW <= 2 then
        if type(onDone) == 'function' then onDone() end
        return
    end
    local cs = closeStates[frame]
    if cs == nil then
        local ok, built = pcall(buildClose, frame, style or 'compact')
        cs = ok and built or false
        closeStates[frame] = cs
    end
    if not cs then
        if type(onDone) == 'function' then onDone() end
        return
    end
    if cs.running then
        finishClose(cs, false)
    end

    local sideways = direction == 'left' or direction == 'right'
    local proxy = cs.proxy
    local useStyle = cs.style or style or 'compact'
    proxy:SetFrameStrata(frame:GetFrameStrata())
    proxy:SetFrameLevel(math.max(0, frame:GetFrameLevel() + 2))
    local uiScale = UIParent:GetEffectiveScale()
    local sScale = shell:GetEffectiveScale()
    local realBorder = skin.byFrame[shell] and skin.byFrame[shell][useStyle]
    local pEffScale = (realBorder and realBorder:GetEffectiveScale())
        or (anchor and anchor.GetEffectiveScale and anchor:GetEffectiveScale())
        or sScale
    if not (pEffScale and pEffScale > 0) then pEffScale = uiScale end
    if not (sScale and sScale > 0) then sScale = pEffScale end
    local conv = sScale / pEffScale
    local ratio = (uiScale and uiScale > 0) and (pEffScale / uiScale) or 1
    fullW, fullH = fullW * conv, fullH * conv
    proxy:SetScale(ratio)
    if cs.border then
        local wantInner = math.abs(conv - 1) > 0.001 and conv or nil
        if cs.border.innerScaleFactor ~= wantInner then
            cs.border.innerScaleFactor = wantInner
            skin:FitPanelBorder(cs.border, proxy, skin.styles[useStyle])
            skin:RefreshBorderEdges(cs.border)
        end
    end
    proxy:ClearAllPoints()
    if sideways then
        local edge = direction == 'left' and 'RIGHT' or 'LEFT'
        local aEdge = direction == 'left' and 'LEFT' or 'RIGHT'
        if anchor and anchor:IsVisible() and anchor.GetRight and shell.GetLeft and anchor.GetTop and shell.GetTop then
            local aScale = anchor:GetEffectiveScale()
            local gapX, gapY = 0, 0
            if pEffScale > 0 and aScale and aScale > 0 then
                local aX = (direction == 'left') and anchor:GetLeft() or anchor:GetRight()
                local sX = (direction == 'left') and shell:GetRight() or shell:GetLeft()
                if aX and sX then gapX = (sX * sScale - aX * aScale) / pEffScale end
                local aTop, sTop = anchor:GetTop(), shell:GetTop()
                if aTop and sTop then gapY = (sTop * sScale - aTop * aScale) / pEffScale end
            end
            proxy:SetHeight(fullH)
            proxy:SetPoint('TOP' .. edge, anchor, 'TOP' .. aEdge, gapX, gapY)
        else
            proxy:SetHeight(fullH)
            proxy:SetPoint('TOP' .. edge, shell, 'TOP' .. edge, 0, 0)
        end
        proxy:SetWidth(fullW)
    elseif anchor and anchor:IsVisible() and anchor.GetTop and shell.GetBottom then
        local aScale = anchor:GetEffectiveScale()
        local aTop, aLeft = anchor:GetTop(), anchor:GetLeft()
        local sBot, sLeft = shell:GetBottom(), shell:GetLeft()
        local gapX, gapY = 0, 0
        if pEffScale > 0 and aScale and aScale > 0 then
            if aLeft and sLeft then gapX = (sLeft * sScale - aLeft * aScale) / pEffScale end
            if aTop and sBot then gapY = (sBot * sScale - aTop * aScale) / pEffScale end
        end
        proxy:SetWidth(fullW)
        proxy:SetPoint('BOTTOMLEFT', anchor, 'TOPLEFT', gapX, gapY)
        proxy:SetHeight(fullH)
    else
        proxy:SetWidth(fullW)
        proxy:SetPoint('BOTTOMLEFT', shell, 'BOTTOMLEFT', 0, 0)
        proxy:SetHeight(fullH)
    end
    proxy:SetAlpha(0)
    skin:StylePanelBackground(cs.fill, cs.border)

    cs.running = true
    cs.handingOff = false
    cs.onDone = onDone
    cs.onProgress = onProgress
    cs.rims = ignoringRims(frame)
    local duration = sideways and math.max(0.28, (Motion.grow or 0.32) * 0.95)
        or math.max(0.42, (Motion.grow or 0.32) * 1.50)
    local fadeShare = 0.22
    local slideStart = 0.20
    local _, _, _, fillAlpha = skin:FillColor()
    fillAlpha = math.min(.98, tonumber(fillAlpha) or .66)
    local elapsed = 0

    proxy:SetScript('OnUpdate', function(_, delta)
        if not cs.running then return end
        elapsed = elapsed + math.min(0.05, math.max(0, delta or 0))
        if elapsed >= duration then
            finishClose(cs, true)
            return
        end
        local p = elapsed / duration
        local contentAlpha
        if p < fadeShare then
            local fp = p / fadeShare
            contentAlpha = 1 - (fp * fp)
            frame:SetAlpha(contentAlpha)
            if frame.titlePlate and frame.titlePlate.SetAlpha then
                pcall(frame.titlePlate.SetAlpha, frame.titlePlate, contentAlpha)
            end
            for _, rim in ipairs(cs.rims or {}) do
                if rim and rim.SetAlpha then pcall(rim.SetAlpha, rim, contentAlpha) end
            end
        else
            contentAlpha = 0
            if frame:IsShown() then
                cs.handingOff = true
                frame:SetAlpha(0)
                for _, rim in ipairs(cs.rims or {}) do
                    if rim and rim.SetAlpha then pcall(rim.SetAlpha, rim, 0) end
                end
                if frame.titlePlate and frame.titlePlate.SetAlpha then
                    pcall(frame.titlePlate.SetAlpha, frame.titlePlate, 0)
                end
                cs.handingOff = false
            end
        end

        local slideP = math.max(0, math.min(1, (p - slideStart) / (1 - slideStart)))
        -- Smooth cubic ease-in-out retract into the attached edge without crushing corner caps.
        local eased = slideP * slideP * (3 - 2 * slideP)
        local minExt = (skin.MinProxyExtent and skin:MinProxyExtent(cs.style)) or 16
        local curExtent
        if sideways then
            curExtent = math.max(math.min(minExt, fullW), fullW * (1 - eased))
            proxy:SetWidth(curExtent)
        else
            curExtent = math.max(math.min(minExt, fullH), fullH * (1 - eased))
            proxy:SetHeight(curExtent)
        end
        local proxyAlpha = (1 - contentAlpha) / (1 - fillAlpha * contentAlpha)
        if skin.SyncKeystoneMotion and skin:SyncKeystoneMotion(proxy, cs.fill, cs.border, direction, 1 - slideP) then
            proxy:SetAlpha(math.max(0, math.min(1, proxyAlpha)))
        else
            if skin.SyncProxyCorners then skin:SyncProxyCorners(cs.border, curExtent) end
            -- Constant-opacity hand-over while content dissolves, then smooth fade into rim.
            if slideP > 0.72 then
                proxyAlpha = proxyAlpha * math.max(0, 1 - (slideP - 0.72) / 0.28)
            end
            proxy:SetAlpha(math.max(0, math.min(1, proxyAlpha)))
        end

        if type(cs.onProgress) == 'function' then
            pcall(cs.onProgress, p, contentAlpha, curExtent, proxy)
        end
    end)
    proxy:Show()
end

-- Reverse of Motion:Open — folds the drawer smoothly back into the chat edge
-- (or its attached horizontal anchor when `direction` is 'left' or 'right')
-- before calling `onDone` to hide it cleanly.
function Motion:Close(frame, anchor, shell, style, onDone, onProgress, direction)
    load()
    if not self.enabled or not frame or not frame:IsVisible() then
        if type(onDone) == 'function' then pcall(onDone) end
        return
    end
    local ok = pcall(closeMotion, frame, anchor, shell, style, onDone, onProgress, direction)
    if not ok then
        self:CancelClose(frame)
        if type(onDone) == 'function' then pcall(onDone) end
    end
end
