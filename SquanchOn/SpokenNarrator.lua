-- SPDX-License-Identifier: MIT
-- Squanch-On Native Luxury Spoken Narration Card:
-- 100% original espresso/charcoal + forged-brass narrator registered via
-- Spoken v3.13.2's Public Narrator Plugin API (`Spoken:RegisterNarrator`).
-- Features live 3D lip-synced bust with Spoken portrait fallback, source-coded
-- brass accent hairline, scenic 2:1 Spoken_Places artwork strip, word-level
-- karaoke & typewriter captions with smooth height easing, mouse-wheel scroll,
-- expandable full transcript, clickable +N queue drawer, Spoken module actions,
-- click-through combat-safe body, and morph-glide handoff from DialogueUI.
local _, ns = ...

local SN = {}
ns.SpokenNarrator = SN

local CONST = {
    CARD_W = 408,
    PAD_X = 12,
    HEADER_H = 54,
    PORTRAIT_SZ = 48,
    PROGRESS_H = 3,
    SCROLLBAR_W = 4,
    CAPTION_FONT_SZ = 13,
    CAPTION_LINE_H = 17,
    EXPANDED_MAX_H = 240,
    TICK_HZ = 0.05,            -- 20 Hz caption / progress / portrait poll while visible
    LIPSYNC_PERIOD = 2.1,
    GLIDE_DURATION = 0.36,
    DEFAULT_Y_OFFSET = -86,
    FALLBACK_ICON = [[Interface\Icons\INV_Misc_Book_09]],
    ACCENTS = {
        quests = { 0.94, 0.74, 0.34, 0.94 },
        gossip = { 0.92, 0.56, 0.24, 0.94 },
        places = { 0.36, 0.76, 0.68, 0.94 },
        readables = { 0.92, 0.87, 0.74, 0.94 },
        bosses = { 0.86, 0.28, 0.24, 0.96 },
    },
    UTF8_CHAR = "[%z\1-\127\194-\244][\128-\191]*",
}

local S = {
    initialized = false,
    registered = false,
    callbacksHooked = false,
    cbHandles = {},
    clip = nil,
    previewMode = false,
    previewIdx = 1,
    previewPlaying = true,
    previewElapsed = 0,
    previewPaused = false,
    expanded = false,
    queueOpen = false,
    manualScroll = false,
    curViewH = 54,
    targetViewH = 54,
    curScroll = 0,
    targetScroll = 0,
    artHeight = 0,
    lastRenderKey = nil,
    lastPortraitKey = nil,
    modelLoaded = false,
    modelPendingKey = nil,
    modelWaitTime = 0,
    modelRetryAccum = 0,
    modelSpeaking = false,
    lipSyncTimer = 0,
    tickAccum = 0,
    glide = nil, -- { startCX, startCY, endCX, endCY, elapsed, dur, targetScale }
    fade = nil,  -- { from, to, elapsed, dur, hideOnDone }
    dragging = false,
}

local UI = {
    queueRows = {},
}

-- ---------------------------------------------------------------------------
-- Helpers
-- ---------------------------------------------------------------------------
local function isSecret(v)
    return _G.issecretvalue and _G.issecretvalue(v) or false
end

local function safeStr(v)
    if v == nil or isSecret(v) then return "" end
    if type(v) ~= "string" then return tostring(v) end
    return v
end

local function clamp(v, lo, hi)
    if v < lo then return lo end
    if v > hi then return hi end
    return v
end

local function setting(key, fallback)
    if ns.DialogueUI and ns.DialogueUI.Setting then
        local v = ns.DialogueUI:Setting(key)
        if v ~= nil then return v end
    end
    return fallback
end

local function setSetting(key, value)
    if ns.DialogueUI and ns.DialogueUI.Set then
        ns.DialogueUI:Set(key, value)
    end
end

local function dbStore(create)
    if not ns.db then return nil end
    if type(ns.db.dialogue) ~= "table" then
        if not create then return nil end
        ns.db.dialogue = {}
    end
    return ns.db.dialogue
end

local function bodyFontPath()
    if ns.Media and ns.Media.Resolve then
        local path = ns.Media:Resolve("font", "PT Sans Narrow") or ns.Media:Resolve("font", "Expressway")
        if path then return path end
    end
    return "Fonts\\FRIZQT__.TTF"
end

local function headingFont(size)
    if ns.DarkSkin and ns.DarkSkin.HeadingFont then
        return ns.DarkSkin:HeadingFont(size)
    end
    return bodyFontPath(), size or 11, "OUTLINE"
end

local function getSpoken()
    local sp = _G.Spoken
    if sp and type(sp.IsCompatible) == "function" then
        local ok, compat = pcall(sp.IsCompatible, sp, 1)
        if ok and compat then return sp end
    end
    return nil
end

local function utf8Prefix(text, count)
    if type(text) ~= "string" or count <= 0 then return "" end
    local parts = {}
    for ch in text:gmatch(CONST.UTF8_CHAR) do
        if #parts >= count then break end
        parts[#parts + 1] = ch
    end
    return table.concat(parts)
end

local function utf8Len(text)
    if type(text) ~= "string" then return 0 end
    local _, n = text:gsub(CONST.UTF8_CHAR, "")
    return n
end

local function stripWoWFormatting(str)
    if type(str) ~= "string" then return "" end
    return (str:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|T.-|t", ""))
end

local function tokenizePreviewText(text)
    local words = {}
    local weight = 0
    for paraIdx, para in ipairs({ strsplit("\n", text) }) do
        local firstInPara = true
        for token in para:gmatch("%S+") do
            local w = math.max(0.25, #token * 0.055)
            local lastCh = token:sub(-1)
            if lastCh == "." or lastCh == "!" or lastCh == "?" then w = w + 0.35
            elseif lastCh == "," or lastCh == ";" or lastCh == ":" then w = w + 0.18 end
            words[#words + 1] = {
                text = token,
                start = weight,
                finish = weight + w,
                count = utf8Len(token),
                joined = false,
                breakBefore = (paraIdx > 1 and firstInPara),
            }
            weight = weight + w
            firstInPara = false
        end
    end
    return words, math.max(0.1, weight)
end

local PREVIEW_SAMPLES = {
    {
        key = "preview:ironforge",
        source = { key = "quests", title = "Quests" },
        length = 14.0,
        present = {
            header = "Archmage Verath",
            label = "The Forge of Ironforge",
            bullet = "quest-accept",
            transcript = "The embers of the Great Forge have dimmed for the first time in three centuries, traveler.\nVenture beneath the Hall of Arms, recover the Runed Bellows Core from the Dark Iron saboteurs, and return before the anvils grow cold.",
            portrait = { kind = "model", previewPlayer = true },
        },
    },
    {
        key = "preview:dunmorogh",
        source = { key = "places", title = "Places" },
        length = 12.0,
        present = {
            header = "Dun Morogh",
            label = "Gates of Ironforge",
            bullet = "zone",
            transcript = "Carved directly into the granite peak of Khaz Modan, the monumental gates of Ironforge have withstood siege, frost, and dragonfire alike.\nWarm hearthlight spills onto the snowdrifts as smiths hammer steel deep within the mountain's heart.",
            portrait = { kind = "texture", texture = [[Interface\AddOns\Spoken\Textures\Zones\Ironforge]], texCoord = { 0.08, 0.92, 0.08, 0.92 } },
            picture = { file = [[Interface\AddOns\Spoken_Places\Textures\Pictures\1426-gates-of-ironforge]] },
        },
    },
}

local PREVIEW_QUEUE = {
    { speaker = "King Magni Bronzebeard", title = "Crown of the Mountain", source = "quests" },
    { speaker = "Chronicles of Khaz Modan", title = "Volume II · The Great Anvil", source = "readables" },
}

for _, sample in ipairs(PREVIEW_SAMPLES) do
    sample._words, sample._totalWeight = tokenizePreviewText(sample.present.transcript)
end

-- ---------------------------------------------------------------------------
-- Source Accent & DialogueUI Suppression Rules
-- ---------------------------------------------------------------------------
local function accentForClip(clip)
    local sk = clip and clip.source and clip.source.key or "quests"
    local bullet = clip and clip.present and clip.present.bullet
    if sk == "quests" and bullet == "gossip" then
        return CONST.ACCENTS.gossip
    end
    return CONST.ACCENTS[sk] or CONST.ACCENTS.quests
end

function SN:IsClipCoveredByDialogue(clip)
    if not clip or S.previewMode then return false end
    local dui = ns.DialogueUI
    if not (dui and dui.GetActiveContext) then return false end
    local ctx = dui:GetActiveContext()
    if not (ctx and ctx.shown and ctx.mode and ctx.mode ~= "preview") then return false end
    if dui.IsCarryingClip and dui:IsCarryingClip(clip) then return true end

    local sk = clip.source and clip.source.key
    if sk == "places" or sk == "bosses" then
        return false
    end
    if sk == "readables" then
        return ctx.mode == "book"
    end
    if sk == "quests" or sk == "gossip" then
        -- Never suppress ambient world NPC chatter.
        if clip.event == "NPCChatter" then return false end
        if ctx.mode == "detail" or ctx.mode == "progress" or ctx.mode == "complete" then
            if clip.questID and ctx.questID then
                return clip.questID == ctx.questID
            end
            if clip.story and clip.story.kind == "quest" and ctx.questID then
                return clip.story.id == ctx.questID
            end
            local lbl = clip.present and safeStr(clip.present.label) or ""
            if lbl ~= "" and ctx.headline and ctx.headline ~= "" then
                return lbl == ctx.headline
            end
            return true
        end
        if ctx.mode == "gossip" or ctx.mode == "greeting" then
            local hdr = clip.present and safeStr(clip.present.header) or ""
            if hdr ~= "" and ctx.npcName and ctx.npcName ~= "" then
                return hdr == ctx.npcName
            end
            return true
        end
    end
    return false
end

function SN:IsSuppressedByDialogue()
    if not S.clip or S.previewMode then return false end
    return self:IsClipCoveredByDialogue(S.clip)
end

-- ---------------------------------------------------------------------------
-- Spoken Registration & Profile Style Sync
-- ---------------------------------------------------------------------------
local function spokenProfileFrameTable()
    local sv = rawget(_G, "SpokenSettings")
    if type(sv) ~= "table" then return nil end
    local name = _G.UnitName and _G.UnitName("player")
    local realm = _G.GetRealmName and _G.GetRealmName()
    local charKey = (type(name) == "string" and name ~= "")
        and (name .. " - " .. (type(realm) == "string" and realm or ""))
        or nil
    local profileKey = nil
    if type(sv.profileKeys) == "table" then
        if charKey and type(sv.profileKeys[charKey]) == "string" then
            profileKey = sv.profileKeys[charKey]
        elseif type(name) == "string" and name ~= "" then
            local prefix = name .. " - "
            for k, v in pairs(sv.profileKeys) do
                if type(k) == "string" and k:sub(1, #prefix) == prefix and type(v) == "string" then
                    profileKey = v
                    break
                end
            end
        end
    end
    profileKey = profileKey or "Default"
    if type(sv.profiles) ~= "table" then sv.profiles = {} end
    if type(sv.profiles[profileKey]) ~= "table" then sv.profiles[profileKey] = {} end
    if type(sv.profiles[profileKey].Frame) ~= "table" then sv.profiles[profileKey].Frame = {} end
    return sv.profiles[profileKey].Frame
end

function SN:RegisterWithSpoken()
    if S.registered then return true end
    local sp = getSpoken()
    if not (sp and type(sp.RegisterNarrator) == "function") then return false end
    local ok = pcall(sp.RegisterNarrator, sp, "squanchon", {
        addon = "SquanchOn",
        title = "Squanch-On",
        description = "Luxury dark-wood & beaten-brass narrator card with live 3D portrait and smooth Dialogue UI handoff.",
        Update = function(clip)
            SN:OnSpokenUpdate(clip)
        end,
    })
    if ok then
        S.registered = true
        self:RegisterSpokenCallbacks()
    end
    return S.registered
end

function SN:RegisterSpokenCallbacks()
    if S.callbacksHooked then return end
    local sp = getSpoken()
    if not (sp and type(sp.RegisterCallback) == "function") then return end
    S.callbacksHooked = true
    local function onAudio()
        if S.previewMode then return end
        local cur = (sp.GetCurrent and select(2, pcall(sp.GetCurrent, sp)))
            or (sp.GetNowPlaying and select(2, pcall(sp.GetNowPlaying, sp)))
        if UI.frame and UI.frame:IsShown() then
            SN:RefreshControlsAndBadges()
            if S.queueOpen then SN:RefreshQueueDrawer() end
        end
        if cur and cur ~= S.clip and setting("narratorEnabled", true) then
            local style = sp.GetPlayerStyle and select(2, pcall(sp.GetPlayerStyle, sp))
            if style == "squanchon" then
                SN:OnSpokenUpdate(cur)
            end
        end
    end
    for _, ev in ipairs({ "AUDIO_CHANGED", "CLIP_STARTED", "CLIP_STOPPED", "QUEUE_EMPTY", "SPEAKER_CHANGED" }) do
        local ok, handle = pcall(sp.RegisterCallback, sp, ev, function(clipArg)
            if ev == "SPEAKER_CHANGED" then
                if not S.previewMode and clipArg and clipArg == S.clip and UI.frame and UI.frame:IsShown() then
                    S.lastPortraitKey = nil
                    SN:ConfigurePortrait(S.clip)
                end
            else
                onAudio()
            end
        end)
        if ok and handle then S.cbHandles[#S.cbHandles + 1] = handle end
    end
end

function SN:SyncSpokenStyle()
    local sp = getSpoken()
    if not sp then return end
    self:RegisterWithSpoken()
    local frameCfg = spokenProfileFrameTable()
    if not frameCfg then return end

    local enabled = setting("narratorEnabled", true) == true
    if enabled then
        local oldPlayer = type(sp.GetPlayerFrame) == "function" and select(2, pcall(sp.GetPlayerFrame, sp)) or nil
        local curStyle = frameCfg.Style
        if curStyle ~= "squanchon" then
            local prev = curStyle
            if not prev and type(sp.GetPlayerStyle) == "function" then
                local ok, ps = pcall(sp.GetPlayerStyle, sp)
                if ok and type(ps) == "string" then prev = ps end
            end
            if prev and prev ~= "squanchon" then
                local store = dbStore(true)
                if store then store.prevSpokenStyle = prev end
            end
            frameCfg.Style = "squanchon"
        end
        if type(sp.RefreshPlayer) == "function" then pcall(sp.RefreshPlayer, sp) end
        if oldPlayer and oldPlayer ~= UI.frame and oldPlayer.IsShown and oldPlayer:IsShown() then
            pcall(oldPlayer.Hide, oldPlayer)
        end
        if _G.SpokenSubtitleFrame and _G.SpokenSubtitleFrame.IsShown and _G.SpokenSubtitleFrame:IsShown() then
            pcall(_G.SpokenSubtitleFrame.Hide, _G.SpokenSubtitleFrame)
        end
    else
        if frameCfg.Style == "squanchon" then
            local store = dbStore(false)
            local restore = (store and type(store.prevSpokenStyle) == "string" and store.prevSpokenStyle ~= "squanchon")
                and store.prevSpokenStyle or "minimal"
            frameCfg.Style = restore
            if store then store.prevSpokenStyle = nil end
            if type(sp.RefreshPlayer) == "function" then pcall(sp.RefreshPlayer, sp) end
        end
        if not S.previewMode then
            self:HideCard(true)
        end
    end
end

-- ---------------------------------------------------------------------------
-- Frame Construction (pre-allocated at PLAYER_LOGIN for 100% combat safety)
-- ---------------------------------------------------------------------------
local function createMicroButton(parent, width, glyphText, tooltipFn, onClick)
    local btn = CreateFrame("Button", nil, parent)
    btn:SetSize(width, 18)
    btn:RegisterForClicks("LeftButtonUp")
    local bg = btn:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints(btn)
    bg:SetColorTexture(0.09, 0.07, 0.05, 0.88)
    btn.bg = bg
    local hl = btn:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints(btn)
    hl:SetColorTexture(0.95, 0.76, 0.40, 0.24)
    local fs = btn:CreateFontString(nil, "OVERLAY")
    fs:SetFont(bodyFontPath(), 10, "OUTLINE")
    fs:SetPoint("CENTER", btn, "CENTER", 0, 0)
    fs:SetText(glyphText)
    fs:SetTextColor(0.92, 0.78, 0.48, 1)
    btn.label = fs
    if ns.DarkSkin and ns.DarkSkin.SmallBox then ns.DarkSkin:SmallBox(btn) end
    btn:SetScript("OnClick", onClick)
    btn:SetScript("OnEnter", function(self)
        self.label:SetTextColor(1, 0.94, 0.68, 1)
        if tooltipFn and _G.GameTooltip then
            GameTooltip:SetOwner(self, "ANCHOR_TOP")
            if type(tooltipFn) == "function" then
                tooltipFn(GameTooltip)
            else
                GameTooltip:SetText(tostring(tooltipFn), 1, 0.86, 0.48)
            end
            GameTooltip:Show()
        end
    end)
    btn:SetScript("OnLeave", function(self)
        if self._mutedTint then
            self.label:SetTextColor(0.88, 0.42, 0.36, 1)
        else
            self.label:SetTextColor(0.92, 0.78, 0.48, 1)
        end
        if _G.GameTooltip then GameTooltip:Hide() end
    end)
    return btn
end

local function createPill(parent, clickable)
    local pill = CreateFrame(clickable and "Button" or "Frame", nil, parent)
    pill:SetHeight(15)
    if clickable then pill:RegisterForClicks("LeftButtonUp") end
    local bg = pill:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints(pill)
    bg:SetColorTexture(0.11, 0.08, 0.05, 0.92)
    pill.bg = bg
    if clickable then
        local hl = pill:CreateTexture(nil, "HIGHLIGHT")
        hl:SetAllPoints(pill)
        hl:SetColorTexture(0.96, 0.78, 0.42, 0.20)
    end
    local edge = pill:CreateTexture(nil, "BORDER")
    edge:SetPoint("BOTTOMLEFT", pill, "BOTTOMLEFT", 0, 0)
    edge:SetPoint("BOTTOMRIGHT", pill, "BOTTOMRIGHT", 0, 0)
    edge:SetHeight(1)
    edge:SetColorTexture(0.76, 0.58, 0.30, 0.65)
    pill.edge = edge
    local txt = pill:CreateFontString(nil, "OVERLAY")
    txt:SetFont(bodyFontPath(), 9, "OUTLINE")
    txt:SetPoint("CENTER", pill, "CENTER", 0, 0)
    txt:SetShadowColor(0, 0, 0, 1)
    txt:SetShadowOffset(1, -1)
    pill.text = txt
    pill:Hide()
    return pill
end

local function stylePill(pill, text, kind)
    pill.text:SetText(text)
    local w = math.max(22, math.ceil((pill.text:GetStringWidth() or 18) + 10))
    pill:SetWidth(w)
    if kind == "warn" then
        pill.bg:SetColorTexture(0.24, 0.08, 0.06, 0.94)
        pill.edge:SetColorTexture(0.95, 0.38, 0.30, 0.85)
        pill.text:SetTextColor(1.0, 0.58, 0.48, 1)
    elseif kind == "paused" then
        pill.bg:SetColorTexture(0.20, 0.14, 0.05, 0.94)
        pill.edge:SetColorTexture(0.94, 0.72, 0.30, 0.85)
        pill.text:SetTextColor(0.98, 0.84, 0.48, 1)
    elseif kind == "queue" then
        pill.bg:SetColorTexture(0.14, 0.11, 0.06, 0.94)
        pill.edge:SetColorTexture(0.88, 0.68, 0.34, 0.82)
        pill.text:SetTextColor(0.96, 0.84, 0.52, 1)
    else
        pill.bg:SetColorTexture(0.11, 0.085, 0.055, 0.92)
        pill.edge:SetColorTexture(0.72, 0.54, 0.28, 0.60)
        pill.text:SetTextColor(0.88, 0.82, 0.70, 0.96)
    end
    pill:Show()
end

local function handleCtrlScaleWheel(delta)
    if _G.IsControlKeyDown and _G.IsControlKeyDown() then
        local cur = setting("narratorScale", 1.0)
        local nextScale = math.floor((clamp(cur + delta * 0.05, 0.75, 1.40) * 20) + 0.5) / 20
        setSetting("narratorScale", nextScale)
        return true
    end
    return false
end

function SN:SavePosition()
    if not UI.frame then return end
    local l, t = UI.frame:GetLeft(), UI.frame:GetTop()
    local uiW = (UIParent and UIParent.GetWidth and UIParent:GetWidth()) or 1920
    local uiH = (UIParent and UIParent.GetHeight and UIParent:GetHeight()) or 1080
    local eff = UI.frame:GetEffectiveScale() or 1
    local uiEff = (UIParent and UIParent.GetEffectiveScale and UIParent:GetEffectiveScale()) or 1
    if not (l and t and eff > 0 and uiEff > 0) then return end
    local k = eff / uiEff
    local w = (UI.frame:GetWidth() or CONST.CARD_W) * k
    local cx = l * k + w * 0.5
    local topY = t * k
    local xOff = math.floor((cx - uiW * 0.5) + 0.5)
    if math.abs(xOff) <= 48 then
        xOff = 0
    end
    local yOff = math.floor((topY - uiH) + 0.5)
    local store = dbStore(true)
    if store then
        store.narratorPos = { point = "TOP", relPoint = "TOP", x = xOff, y = yOff }
    end
    self:ApplyPosition()
end

function SN:ApplyPosition()
    if not UI.frame then return end
    local scale = clamp(tonumber(setting("narratorScale", 1.0)) or 1.0, 0.75, 1.40)
    UI.frame:SetScale(scale)
    UI.frame:ClearAllPoints()
    local store = dbStore(false)
    local pos = store and type(store.narratorPos) == "table" and store.narratorPos or nil
    if pos and type(pos.x) == "number" and type(pos.y) == "number" then
        UI.frame:SetPoint(pos.point or "TOP", UIParent, pos.relPoint or "TOP", pos.x / scale, pos.y / scale)
    else
        UI.frame:SetPoint("TOP", UIParent, "TOP", 0, CONST.DEFAULT_Y_OFFSET / scale)
    end
end

function SN:ResetPosition()
    local store = dbStore(false)
    if store then store.narratorPos = nil end
    S.glide = nil
    self:ApplyPosition()
end

function SN:CenterHorizontally()
    local store = dbStore(true)
    if store then
        local curY = (type(store.narratorPos) == "table" and type(store.narratorPos.y) == "number")
            and store.narratorPos.y or CONST.DEFAULT_Y_OFFSET
        store.narratorPos = { point = "TOP", relPoint = "TOP", x = 0, y = curY }
    end
    S.glide = nil
    self:ApplyPosition()
end

function SN:ApplyMousePolicy()
    if not UI.frame then return end
    local locked = setting("narratorLocked", true) == true
    UI.frame:EnableMouse(not locked)
    if UI.captionScroll then
        if UI.captionScroll.SetMouseClickEnabled and UI.captionScroll.SetMouseMotionEnabled then
            UI.captionScroll:EnableMouse(true)
            UI.captionScroll:SetMouseMotionEnabled(true)
            UI.captionScroll:SetMouseClickEnabled(false)
        else
            UI.captionScroll:EnableMouse(not locked)
        end
        UI.captionScroll:EnableMouseWheel(true)
    end
end

function SN:ApplyTheme()
    if not UI.frame then return end
    local Skin = ns.DarkSkin
    local isChar = Skin and Skin.material == "charcoal"
    local hdr = (Skin and Skin.headerTextColor) or { 0.90, 0.69, 0.38 }
    local rim = (Skin and Skin.rimColor) or { 0.90, 0.68, 0.38 }

    if Skin and UI.bg and UI.border then
        Skin:StylePanelBackground(UI.bg, UI.border)
    end
    if Skin and UI.queueBg and UI.queueBorder then
        Skin:StylePanelBackground(UI.queueBg, UI.queueBorder)
    end
    if UI.topSheen then
        if isChar then
            UI.topSheen:SetColorTexture(0.14, 0.15, 0.18, 0.10)
        else
            UI.topSheen:SetColorTexture(rim[1] * 0.28, rim[2] * 0.22, rim[3] * 0.14, 0.12)
        end
    end
    if UI.speakerName then
        UI.speakerName:SetFont(headingFont(11))
        UI.speakerName:SetTextColor(math.min(1, hdr[1] * 1.08), math.min(1, hdr[2] * 1.08), math.min(1, hdr[3] * 1.08), 1)
    end
    if UI.progressFill then
        UI.progressFill:SetColorTexture(rim[1], rim[2], rim[3], 0.98)
    end
    if UI.sbThumb then
        UI.sbThumb:SetColorTexture(rim[1] * 0.85, rim[2] * 0.85, rim[3] * 0.85, 0.72)
    end
end

function SN:BuildFrame()
    if UI.frame then return UI.frame end
    local Skin = ns.DarkSkin

    local frame = CreateFrame("Frame", "SquanchOnSpokenNarratorFrame", UIParent)
    frame:SetSize(CONST.CARD_W, 138)
    frame:SetFrameStrata("MEDIUM")
    frame:SetFrameLevel(16)
    frame:SetMovable(true)
    frame:SetClampedToScreen(true)
    frame:RegisterForDrag("LeftButton")
    frame:EnableMouseWheel(true)
    frame:Hide()
    UI.frame = frame

    -- Luxury carved-wood & forged-brass shell (compact rim).
    if Skin then
        UI.border = Skin:Panel(frame, "compact", 0)
        UI.bg = frame:CreateTexture(nil, "BACKGROUND", nil, -8)
        Skin:StylePanelBackground(UI.bg, UI.border)
    else
        UI.bg = frame:CreateTexture(nil, "BACKGROUND", nil, -8)
        UI.bg:SetAllPoints(frame)
        UI.bg:SetColorTexture(0.06, 0.05, 0.04, 0.92)
    end

    -- Subtle inner warm top sheen.
    local topSheen = frame:CreateTexture(nil, "BACKGROUND", nil, -6)
    topSheen:SetPoint("TOPLEFT", frame, "TOPLEFT", 3, -3)
    topSheen:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -3, -3)
    topSheen:SetHeight(56)
    topSheen:SetColorTexture(0.26, 0.18, 0.09, 0.12)
    UI.topSheen = topSheen

    -- Source-colored top brass accent hairline (quests gold / gossip amber / places teal / readables ivory / bosses crimson).
    local accentLine = frame:CreateTexture(nil, "BORDER", nil, 2)
    accentLine:SetPoint("TOPLEFT", frame, "TOPLEFT", 4, -2)
    accentLine:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -4, -2)
    accentLine:SetHeight(2)
    accentLine:SetColorTexture(0.94, 0.74, 0.34, 0.94)
    UI.accentLine = accentLine

    -- Header bar (always draggable handle + right-click lock/options, keeps body click-through when locked).
    local header = CreateFrame("Frame", nil, frame)
    header:SetPoint("TOPLEFT", frame, "TOPLEFT", CONST.PAD_X, -8)
    header:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -CONST.PAD_X, -8)
    header:SetHeight(CONST.HEADER_H)
    header:EnableMouse(true)
    header:EnableMouseWheel(true)
    header:RegisterForDrag("LeftButton")
    header:SetScript("OnDragStart", function()
        S.glide = nil
        S.dragging = true
        UI.frame:StartMoving()
    end)
    header:SetScript("OnDragStop", function()
        if S.dragging then
            S.dragging = false
            UI.frame:StopMovingOrSizing()
            SN:SavePosition()
        end
    end)
    header:SetScript("OnMouseUp", function(_, button)
        if button == "RightButton" then
            if _G.IsShiftKeyDown and _G.IsShiftKeyDown() then
                if ns.OpenOptions then ns:OpenOptions("dialogue") end
            else
                local nextLock = not (setting("narratorLocked", true) == true)
                setSetting("narratorLocked", nextLock)
                print(("|cffd4af37Squanch-On Narrator:|r Body %s (header remains draggable; Shift+Right-Click for options)."):format(
                    nextLock and "|cff55dd55Locked & Click-Through|r" or "|cffffcc55Unlocked|r"
                ))
            end
        end
    end)
    header:SetScript("OnMouseWheel", function(_, delta)
        handleCtrlScaleWheel(delta)
    end)
    header:SetScript("OnEnter", function(self)
        if UI.actionsHost then UI.actionsHost:SetAlpha(1) end
        if _G.GameTooltip and not S.dragging then
            GameTooltip:SetOwner(self, "ANCHOR_TOP")
            GameTooltip:SetText("Squanch-On Narrator", 1, 0.86, 0.48)
            GameTooltip:AddLine("Drag header to move  ·  Ctrl+Wheel to scale", 0.88, 0.84, 0.74)
            GameTooltip:AddLine("Right-Click: toggle body lock  ·  Shift+Right-Click: options", 0.72, 0.68, 0.60)
            GameTooltip:Show()
        end
    end)
    header:SetScript("OnLeave", function()
        if UI.actionsHost then UI.actionsHost:SetAlpha(0.55) end
        if _G.GameTooltip then GameTooltip:Hide() end
    end)
    UI.header = header

    -- Main frame drag support when unlocked + Ctrl+Wheel scale.
    frame:SetScript("OnDragStart", function(self)
        if setting("narratorLocked", true) then return end
        S.glide = nil
        S.dragging = true
        self:StartMoving()
    end)
    frame:SetScript("OnDragStop", function(self)
        if S.dragging then
            S.dragging = false
            self:StopMovingOrSizing()
            SN:SavePosition()
        end
    end)
    frame:SetScript("OnMouseWheel", function(_, delta)
        handleCtrlScaleWheel(delta)
    end)

    -- 48x48 Portrait Bezel (live 3D PlayerModel + Spoken:CreatePortrait fallback)
    local portraitHost = CreateFrame("Frame", nil, header)
    portraitHost:SetSize(CONST.PORTRAIT_SZ, CONST.PORTRAIT_SZ)
    portraitHost:SetPoint("LEFT", header, "LEFT", 0, 0)
    portraitHost:SetFrameLevel(header:GetFrameLevel() + 2)
    UI.portraitHost = portraitHost

    local portraitBg = portraitHost:CreateTexture(nil, "BACKGROUND", nil, -2)
    portraitBg:SetAllPoints(portraitHost)
    portraitBg:SetColorTexture(0.054, 0.054, 0.054, 0.88)
    UI.portraitBg = portraitBg

    if Skin and Skin.SmallBox then
        Skin:SmallBox(portraitHost)
    elseif Skin and Skin.SmallBorder then
        Skin:SmallBorder(portraitHost)
    end

    local portraitGlow = portraitHost:CreateTexture(nil, "OVERLAY", nil, 3)
    portraitGlow:SetPoint("TOPLEFT", portraitHost, "TOPLEFT", -2, 2)
    portraitGlow:SetPoint("BOTTOMRIGHT", portraitHost, "BOTTOMRIGHT", 2, -2)
    portraitGlow:SetColorTexture(0.95, 0.74, 0.32, 0.0)
    portraitGlow:Hide()
    UI.portraitGlow = portraitGlow

    -- Camelot-safe 3D PlayerModel (NEVER call SetCustomCamera(0)!)
    local model = CreateFrame("PlayerModel", nil, portraitHost)
    model:SetPoint("TOPLEFT", portraitHost, "TOPLEFT", 2, -2)
    model:SetPoint("BOTTOMRIGHT", portraitHost, "BOTTOMRIGHT", -2, 2)
    model:SetScript("OnModelLoaded", function(self)
        self:SetPortraitZoom(1)
        self:SetModelScale(1)
        if self.SetFacing then pcall(self.SetFacing, self, 0.18) end
        local fid = self.GetModelFileID and self:GetModelFileID()
        if fid and fid ~= 0 and fid ~= 123 then
            S.modelLoaded = true
            S.modelPendingKey = nil
            if UI.fallbackHost then UI.fallbackHost:Hide() end
            if UI.fallbackIcon then UI.fallbackIcon:Hide() end
            self:SetAnimation(S.modelSpeaking and 60 or 0)
        end
    end)
    model:SetScript("OnHide", function(self)
        if self.ClearModel then pcall(self.ClearModel, self) end
        S.modelLoaded = false
        S.modelPendingKey = nil
        S.modelWaitTime = 0
        S.modelRetryAccum = 0
    end)
    model:Hide()
    UI.portraitModel = model

    -- Fallback portrait host (holds Spoken:CreatePortrait(holder, 44) or static icon)
    local fallbackHost = CreateFrame("Frame", nil, portraitHost)
    fallbackHost:SetSize(44, 44)
    fallbackHost:SetPoint("CENTER", portraitHost, "CENTER", 0, 0)
    fallbackHost:SetFrameLevel(portraitHost:GetFrameLevel() + 1)
    fallbackHost:Hide()
    UI.fallbackHost = fallbackHost

    local fallbackIcon = portraitHost:CreateTexture(nil, "ARTWORK")
    fallbackIcon:SetPoint("TOPLEFT", portraitHost, "TOPLEFT", 3, -3)
    fallbackIcon:SetPoint("BOTTOMRIGHT", portraitHost, "BOTTOMRIGHT", -3, 3)
    fallbackIcon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    fallbackIcon:SetTexture(CONST.FALLBACK_ICON)
    fallbackIcon:Hide()
    UI.fallbackIcon = fallbackIcon

    -- Compact right-aligned transport controls (top row of header)
    local ctrlRow = CreateFrame("Frame", nil, header)
    ctrlRow:SetHeight(20)
    ctrlRow:SetPoint("TOPRIGHT", header, "TOPRIGHT", 0, -2)
    ctrlRow:SetFrameLevel(header:GetFrameLevel() + 4)
    UI.ctrlRow = ctrlRow

    UI.btnStopAll = createMicroButton(ctrlRow, 18, "×", "Stop & Clear Queue", function()
        if S.previewMode then
            SN:ClosePreview()
            return
        end
        local sp = getSpoken()
        if sp and sp.StopAll then pcall(sp.StopAll, sp) end
        SN:HideCard(false)
    end)
    UI.btnStopAll:SetPoint("RIGHT", ctrlRow, "RIGHT", 0, 0)

    UI.btnExpand = createMicroButton(ctrlRow, 18, "v", "Expand / Collapse Transcript", function()
        S.expanded = not S.expanded
        UI.btnExpand.label:SetText(S.expanded and "^" or "v")
        S.manualScroll = false
        SN:UpdateCaptionLayout(true)
    end)
    UI.btnExpand:SetPoint("RIGHT", UI.btnStopAll, "LEFT", -3, 0)

    UI.btnMute = createMicroButton(ctrlRow, 24, "Vol", "Mute / Unmute Spoken", function()
        if S.previewMode then return end
        local sp = getSpoken()
        if sp and sp.ToggleMute then pcall(sp.ToggleMute, sp) end
        SN:RefreshControlsAndBadges()
    end)
    UI.btnMute:SetPoint("RIGHT", UI.btnExpand, "LEFT", -3, 0)

    UI.btnSkip = createMicroButton(ctrlRow, 18, "»", "Skip Line", function()
        if S.previewMode then
            S.previewIdx = (S.previewIdx % #PREVIEW_SAMPLES) + 1
            S.previewElapsed = 0
            S.previewPlaying = true
            S.previewPaused = false
            SN:PresentClip(PREVIEW_SAMPLES[S.previewIdx], true)
            return
        end
        local sp = getSpoken()
        if sp and sp.Skip then pcall(sp.Skip, sp) end
        SN:RefreshControlsAndBadges()
    end)
    UI.btnSkip:SetPoint("RIGHT", UI.btnMute, "LEFT", -3, 0)

    UI.btnPlay = createMicroButton(ctrlRow, 22, "||", "Pause / Resume", function()
        if S.previewMode then
            S.previewPlaying = not S.previewPlaying
            S.previewPaused = not S.previewPlaying
            SN:RefreshControlsAndBadges()
            return
        end
        local sp = getSpoken()
        if sp and sp.TogglePause then pcall(sp.TogglePause, sp) end
        SN:RefreshControlsAndBadges()
    end)
    UI.btnPlay:SetPoint("RIGHT", UI.btnSkip, "LEFT", -3, 0)

    UI.btnPrev = createMicroButton(ctrlRow, 18, "«", "Previous Line", function()
        if S.previewMode then
            S.previewIdx = ((S.previewIdx - 2) % #PREVIEW_SAMPLES) + 1
            S.previewElapsed = 0
            S.previewPlaying = true
            S.previewPaused = false
            SN:PresentClip(PREVIEW_SAMPLES[S.previewIdx], true)
            return
        end
        local sp = getSpoken()
        if sp and sp.Previous then pcall(sp.Previous, sp) end
        SN:RefreshControlsAndBadges()
    end)
    UI.btnPrev:SetPoint("RIGHT", UI.btnPlay, "LEFT", -3, 0)

    ctrlRow:SetWidth(18 + 18 + 24 + 18 + 22 + 18 + 3 * 5)

    -- Speaker Name & Subtitle + Status Badges (Paused, Held, +N Queue)
    local speakerName = header:CreateFontString(nil, "OVERLAY")
    speakerName:SetFont(headingFont(11))
    speakerName:SetJustifyH("LEFT")
    speakerName:SetWordWrap(false)
    speakerName:SetPoint("TOPLEFT", portraitHost, "TOPRIGHT", 10, -2)
    speakerName:SetPoint("RIGHT", ctrlRow, "LEFT", -6, 0)
    speakerName:SetShadowColor(0, 0, 0, 1)
    speakerName:SetShadowOffset(1, -1)
    UI.speakerName = speakerName

    local subLine = header:CreateFontString(nil, "OVERLAY")
    subLine:SetFont(bodyFontPath(), 10, "")
    subLine:SetJustifyH("LEFT")
    subLine:SetWordWrap(false)
    subLine:SetTextColor(0.80, 0.74, 0.62, 0.94)
    subLine:SetShadowColor(0, 0, 0, 1)
    subLine:SetShadowOffset(1, -1)
    subLine:SetPoint("TOPLEFT", speakerName, "BOTTOMLEFT", 0, -4)
    subLine:SetPoint("RIGHT", header, "RIGHT", -2, 0)
    UI.subLine = subLine

    local badgeRow = CreateFrame("Frame", nil, header)
    badgeRow:SetHeight(16)
    badgeRow:SetPoint("BOTTOMLEFT", portraitHost, "BOTTOMRIGHT", 10, 0)
    badgeRow:SetPoint("BOTTOMRIGHT", header, "BOTTOMRIGHT", 0, 0)
    badgeRow:SetFrameLevel(header:GetFrameLevel() + 4)
    UI.badgeRow = badgeRow

    UI.pausedPill = createPill(badgeRow, false)
    UI.heldPill = createPill(badgeRow, false)
    UI.queuePill = createPill(badgeRow, true)
    UI.queuePill:SetScript("OnClick", function()
        S.queueOpen = not S.queueOpen
        SN:RefreshQueueDrawer()
    end)
    UI.queuePill:SetScript("OnEnter", function(self)
        if not _G.GameTooltip then return end
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText("Up Next in Spoken Queue", 1, 0.86, 0.48)
        local list = SN:GetUpcomingQueue()
        if #list == 0 then
            GameTooltip:AddLine("No lines waiting.", 0.75, 0.72, 0.66)
        else
            for i = 1, math.min(#list, 6) do
                local item = list[i]
                GameTooltip:AddLine(("%d. |cffffdf80%s|r  ·  %s"):format(i, item.speaker, item.title), 0.92, 0.88, 0.80, true)
            end
            if #list > 6 then
                GameTooltip:AddLine(("... and %d more"):format(#list - 6), 0.68, 0.64, 0.58)
            end
        end
        GameTooltip:AddLine("Click to toggle queue drawer", 0.65, 0.60, 0.52)
        GameTooltip:Show()
    end)
    UI.queuePill:SetScript("OnLeave", function()
        if _G.GameTooltip then GameTooltip:Hide() end
    end)

    -- Header divider
    if Skin and Skin.Divider then
        UI.headerDiv = Skin:Divider(frame, CONST.CARD_W - 22)
    else
        local d = frame:CreateTexture(nil, "BORDER")
        d:SetHeight(1)
        d:SetWidth(CONST.CARD_W - 22)
        d:SetColorTexture(0.72, 0.54, 0.28, 0.45)
        UI.headerDiv = d
    end
    UI.headerDiv:SetPoint("TOP", header, "BOTTOM", 0, -5)

    -- Scenic 2:1 Artwork Strip (Spoken_Places)
    local artHost = CreateFrame("Frame", nil, frame)
    artHost:SetHeight(1)
    artHost:SetPoint("TOPLEFT", frame, "TOPLEFT", CONST.PAD_X, -(8 + CONST.HEADER_H + 10))
    artHost:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -CONST.PAD_X, -(8 + CONST.HEADER_H + 10))
    local artBg = artHost:CreateTexture(nil, "BACKGROUND", nil, -2)
    artBg:SetAllPoints(artHost)
    artBg:SetColorTexture(0.03, 0.025, 0.02, 0.92)
    local artTex = artHost:CreateTexture(nil, "ARTWORK")
    artTex:SetPoint("TOPLEFT", artHost, "TOPLEFT", 2, -2)
    artTex:SetPoint("BOTTOMRIGHT", artHost, "BOTTOMRIGHT", -2, 2)
    artTex:SetAlpha(0.96)
    if artHost.CreateMaskTexture and artTex.AddMaskTexture then
        UI.artMask = artHost:CreateMaskTexture()
        UI.artMask:SetAllPoints(artTex)
        artTex:AddMaskTexture(UI.artMask)
    end
    if Skin and Skin.SmallBox then
        Skin:SmallBox(artHost)
    elseif Skin and Skin.SmallBorder then
        Skin:SmallBorder(artHost)
    end
    artHost:Hide()
    UI.artHost = artHost
    UI.artTex = artTex

    -- Scrollable Gliding Caption Viewport
    local captionScroll = CreateFrame("ScrollFrame", nil, frame)
    captionScroll:EnableMouseWheel(true)
    UI.captionScroll = captionScroll

    local innerW = CONST.CARD_W - CONST.PAD_X * 2 - CONST.SCROLLBAR_W - 6
    local captionChild = CreateFrame("Frame", nil, captionScroll)
    captionChild:SetWidth(innerW)
    captionChild:SetHeight(40)
    captionScroll:SetScrollChild(captionChild)
    UI.captionChild = captionChild

    local captionText = captionChild:CreateFontString(nil, "OVERLAY")
    captionText:SetFont(bodyFontPath(), CONST.CAPTION_FONT_SZ, "")
    captionText:SetWidth(innerW)
    captionText:SetPoint("TOPLEFT", captionChild, "TOPLEFT", 0, 0)
    captionText:SetJustifyH("LEFT")
    captionText:SetJustifyV("TOP")
    captionText:SetWordWrap(true)
    captionText:SetSpacing(3)
    captionText:SetTextColor(0.92, 0.88, 0.80, 1)
    captionText:SetShadowColor(0, 0, 0, 0.95)
    captionText:SetShadowOffset(1, -1)
    UI.captionText = captionText

    -- Subtle brass scroll indicator on the right edge of the caption area
    local sbTrack = CreateFrame("Frame", nil, frame)
    sbTrack:SetWidth(CONST.SCROLLBAR_W)
    local sbTrackTex = sbTrack:CreateTexture(nil, "BACKGROUND")
    sbTrackTex:SetAllPoints(sbTrack)
    sbTrackTex:SetColorTexture(0.08, 0.06, 0.04, 0.55)
    local sbThumb = sbTrack:CreateTexture(nil, "ARTWORK")
    sbThumb:SetWidth(CONST.SCROLLBAR_W)
    sbThumb:SetHeight(18)
    sbThumb:SetPoint("TOP", sbTrack, "TOP", 0, 0)
    sbThumb:SetColorTexture(0.84, 0.65, 0.34, 0.72)
    sbTrack:Hide()
    UI.sbTrack = sbTrack
    UI.sbThumb = sbThumb

    captionScroll:SetScript("OnMouseWheel", function(self, delta)
        if handleCtrlScaleWheel(delta) then return end
        local range = self:GetVerticalScrollRange() or 0
        if range <= 1 then return end
        S.manualScroll = true
        local cur = self:GetVerticalScroll() or 0
        local nextScroll = clamp(cur - delta * 24, 0, range)
        S.curScroll = nextScroll
        S.targetScroll = nextScroll
        self:SetVerticalScroll(nextScroll)
        SN:UpdateScrollbar()
    end)

    -- Spoken module actions container (Report, Stop Gossip, etc. via Spoken:CreateActions)
    local actionsHost = CreateFrame("Frame", nil, frame)
    actionsHost:SetSize(80, 22)
    actionsHost:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -CONST.PAD_X, 12)
    actionsHost:SetFrameLevel(frame:GetFrameLevel() + 5)
    actionsHost:SetScale(0.82)
    actionsHost:SetAlpha(0.55)
    actionsHost:Hide()
    UI.actionsHost = actionsHost

    -- Gilded Bottom Progress Bar
    local progressTrack = frame:CreateTexture(nil, "ARTWORK", nil, 0)
    progressTrack:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", CONST.PAD_X, 7)
    progressTrack:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -CONST.PAD_X, 7)
    progressTrack:SetHeight(CONST.PROGRESS_H)
    progressTrack:SetColorTexture(0.14, 0.10, 0.06, 0.90)
    UI.progressTrack = progressTrack

    local progressFill = frame:CreateTexture(nil, "ARTWORK", nil, 1)
    progressFill:SetPoint("TOPLEFT", progressTrack, "TOPLEFT", 0, 0)
    progressFill:SetPoint("BOTTOMLEFT", progressTrack, "BOTTOMLEFT", 0, 0)
    progressFill:SetWidth(1)
    progressFill:SetColorTexture(0.92, 0.70, 0.36, 0.98)
    UI.progressFill = progressFill

    -- Clickable Popover Queue Drawer (opens cleanly below card when +N pill clicked)
    local qFrame = CreateFrame("Frame", "SquanchOnSpokenQueueDrawer", frame)
    qFrame:SetWidth(CONST.CARD_W - 12)
    qFrame:SetHeight(80)
    qFrame:SetPoint("TOP", frame, "BOTTOM", 0, -4)
    qFrame:SetFrameStrata("MEDIUM")
    qFrame:SetFrameLevel(frame:GetFrameLevel() + 8)
    qFrame:EnableMouse(true)
    qFrame:Hide()
    if Skin then
        UI.queueBorder = Skin:Panel(qFrame, "compact", 0)
        UI.queueBg = qFrame:CreateTexture(nil, "BACKGROUND", nil, -8)
        Skin:StylePanelBackground(UI.queueBg, UI.queueBorder)
    else
        UI.queueBg = qFrame:CreateTexture(nil, "BACKGROUND", nil, -8)
        UI.queueBg:SetAllPoints(qFrame)
        UI.queueBg:SetColorTexture(0.05, 0.04, 0.03, 0.94)
    end

    local qTitle = qFrame:CreateFontString(nil, "OVERLAY")
    qTitle:SetFont(headingFont(10))
    qTitle:SetPoint("TOPLEFT", qFrame, "TOPLEFT", 10, -8)
    qTitle:SetText("UP NEXT")
    qTitle:SetTextColor(0.92, 0.74, 0.38, 0.96)
    UI.queueTitle = qTitle

    UI.qStopAll = createMicroButton(qFrame, 54, "Stop All", "Clear Spoken Queue", function()
        if S.previewMode then
            S.queueOpen = false
            UI.queueFrame:Hide()
            return
        end
        local sp = getSpoken()
        if sp and sp.StopAll then pcall(sp.StopAll, sp) end
        S.queueOpen = false
        UI.queueFrame:Hide()
        SN:HideCard(false)
    end)
    UI.qStopAll:SetPoint("TOPRIGHT", qFrame, "TOPRIGHT", -8, -6)

    UI.qSkip = createMicroButton(qFrame, 42, "Skip »", "Skip Current Line", function()
        if S.previewMode then
            UI.btnSkip:Click()
            return
        end
        local sp = getSpoken()
        if sp and sp.Skip then pcall(sp.Skip, sp) end
        SN:RefreshQueueDrawer()
    end)
    UI.qSkip:SetPoint("RIGHT", UI.qStopAll, "LEFT", -4, 0)

    UI.queueFrame = qFrame

    frame:SetScript("OnHide", function()
        UI.frame:SetScript("OnUpdate", nil)
        S.glide = nil
        S.fade = nil
        S.queueOpen = false
        if UI.queueFrame then UI.queueFrame:Hide() end
        if UI.portraitModel then UI.portraitModel:Hide() end
    end)

    if Skin and Skin.OnTheme then
        Skin:OnTheme(function() SN:ApplyTheme() end)
    end

    self:ApplyPosition()
    self:ApplyMousePolicy()
    self:ApplyTheme()
    return frame
end

-- ---------------------------------------------------------------------------
-- Portrait Setup (Live 3D Bust + Spoken:CreatePortrait Fallback)
-- ---------------------------------------------------------------------------
function SN:EnsureSpokenWidgets()
    local sp = getSpoken()
    if not sp or not UI.frame then return end
    if not UI.spokenPortrait and type(sp.CreatePortrait) == "function" then
        local ok, p = pcall(sp.CreatePortrait, sp, UI.fallbackHost, 44)
        if ok and p then
            p:ClearAllPoints()
            p:SetPoint("CENTER", UI.fallbackHost, "CENTER", 0, 0)
            UI.spokenPortrait = p
        end
    end
    if not UI.spokenActions and type(sp.CreateActions) == "function" then
        local ok, row = pcall(sp.CreateActions, sp, UI.actionsHost)
        if ok and row then
            row:ClearAllPoints()
            row:SetPoint("RIGHT", UI.actionsHost, "RIGHT", 0, 0)
            UI.spokenActions = row
        end
    end
end

local function findUnitByGUID(guid)
    if type(guid) ~= "string" or guid == "" then return nil end
    if guid:find("^Creature%-0%-0%-0%-0%-") or guid:find("^GameObject%-") or guid:find("^Item%-") then
        return nil
    end
    if not _G.UnitGUID then return nil end
    for _, u in ipairs({ "npc", "target", "focus", "mouseover" }) do
        local uguid = _G.UnitGUID(u)
        if not isSecret(uguid) and uguid == guid then
            return u
        end
    end
    return nil
end

function SN:ShowFallbackPortrait(clip)
    UI.portraitModel:Hide()
    if not S.previewMode and UI.spokenPortrait and clip then
        UI.fallbackIcon:Hide()
        UI.fallbackHost:Show()
        pcall(UI.spokenPortrait.SetClip, UI.spokenPortrait, clip)
        return
    end
    UI.fallbackHost:Hide()
    local spec = clip and clip.present and clip.present.portrait
    if spec and spec.texture then
        UI.fallbackIcon:SetTexture(spec.texture)
        if type(spec.texCoord) == "table" and #spec.texCoord == 4 then
            UI.fallbackIcon:SetTexCoord(spec.texCoord[1], spec.texCoord[2], spec.texCoord[3], spec.texCoord[4])
        else
            UI.fallbackIcon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        end
    else
        UI.fallbackIcon:SetTexture(CONST.FALLBACK_ICON)
        UI.fallbackIcon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    end
    UI.fallbackIcon:Show()
end

function SN:ConfigurePortrait(clip)
    if not UI.frame then return end
    self:EnsureSpokenWidgets()
    local spec = clip and clip.present and clip.present.portrait
    local sp = getSpoken()
    local speaker = (not S.previewMode and sp and type(sp.GetSpeaker) == "function")
        and select(2, pcall(sp.GetSpeaker, sp, clip)) or nil

    local creatureID = (spec and spec.creatureID) or (speaker and speaker.creatureID)
    local displayID = spec and spec.displayID
    local guid = (spec and spec.unitGUID) or (speaker and speaker.guid) or (clip and clip.unitGUID)
    local want3D = setting("narratorPortrait3D", true) == true
        and (spec == nil or spec.kind == "model")
        and (S.previewMode and spec and spec.previewPlayer or creatureID ~= nil or displayID ~= nil or findUnitByGUID(guid) ~= nil)

    local pKey = (want3D and "3d:" or "2d:") .. tostring(clip and clip.key or "") .. ":"
        .. tostring(creatureID or "") .. ":" .. tostring(displayID or "") .. ":" .. tostring(guid or "")
    if pKey == S.lastPortraitKey and (S.modelLoaded or not want3D) then return end
    S.lastPortraitKey = pKey

    S.modelLoaded = false
    S.modelPendingKey = nil
    S.modelWaitTime = 0
    S.modelRetryAccum = 0

    -- Always prime fallback underneath so uncached creatures never show an empty black box.
    self:ShowFallbackPortrait(clip)

    if not want3D then return end

    local model = UI.portraitModel
    model:Show()
    model:ClearModel()
    local loadedCall = false
    if S.previewMode and spec and spec.previewPlayer then
        if model.SetUnit then pcall(model.SetUnit, model, "player"); loadedCall = true end
    else
        local liveUnit = findUnitByGUID(guid)
        if liveUnit and model.SetUnit then
            pcall(model.SetUnit, model, liveUnit)
            loadedCall = true
        elseif displayID and model.SetDisplayInfo then
            pcall(model.SetDisplayInfo, model, displayID)
            loadedCall = true
        elseif creatureID and model.SetCreature then
            pcall(model.SetCreature, model, creatureID)
            loadedCall = true
        end
    end

    if not loadedCall then
        model:Hide()
        return
    end

    -- Camelot-safe framing: NEVER call SetCustomCamera(0).
    model:SetPortraitZoom(1)
    model:SetModelScale(1)
    if model.SetFacing then pcall(model.SetFacing, model, 0.18) end

    local fid = model.GetModelFileID and model:GetModelFileID()
    if fid and fid ~= 0 and fid ~= 123 then
        S.modelLoaded = true
        UI.fallbackHost:Hide()
        UI.fallbackIcon:Hide()
        model:SetAnimation(S.modelSpeaking and 60 or 0)
    else
        -- Keep fallback visible while client resolves the creature model; retry briefly in OnUpdate.
        model:Hide()
        S.modelPendingKey = (type(creatureID) == "number" and creatureID) or nil
        S.modelRetryAccum = 0
    end
end

-- ---------------------------------------------------------------------------
-- Artwork Strip, Controls, Badges & Queue Drawer
-- ---------------------------------------------------------------------------
function SN:ConfigureArtwork(clip)
    local pic = setting("narratorShowArtwork", true) and clip and clip.present and clip.present.picture or nil
    local file = type(pic) == "table" and pic.file or (type(pic) == "string" and pic or nil)
    if S.previewMode and file and file:find("Spoken_Places", 1, true) then
        local loaded = (_G.C_AddOns and _G.C_AddOns.IsAddOnLoaded and _G.C_AddOns.IsAddOnLoaded("Spoken_Places"))
            or (_G.IsAddOnLoaded and _G.IsAddOnLoaded("Spoken_Places"))
        if not loaded then file = nil end
    end
    if file and file ~= "" then
        local innerW = CONST.CARD_W - CONST.PAD_X * 2
        local artH = math.min(168, math.floor(innerW / 2))
        UI.artHost:SetHeight(artH)
        UI.artTex:SetTexture(file)
        if UI.artMask then
            local mask = (type(pic) == "table" and pic.mask) or [[Interface\Buttons\WHITE8X8]]
            pcall(UI.artMask.SetTexture, UI.artMask, mask, "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
        end
        UI.artHost:Show()
        S.artHeight = artH + 8
    else
        UI.artHost:Hide()
        S.artHeight = 0
    end
end

function SN:GetUpcomingQueue()
    if S.previewMode then
        return PREVIEW_QUEUE
    end
    local sp = getSpoken()
    if not (sp and type(sp.GetQueue) == "function") then return {} end
    local ok, q = pcall(sp.GetQueue, sp)
    if not (ok and type(q) == "table" and #q > 1) then return {} end
    local out = {}
    for i = 2, #q do
        local c = q[i]
        if type(c) == "table" then
            local hdr = c.present and safeStr(c.present.header) or ""
            local lbl = c.present and safeStr(c.present.label) or ""
            out[#out + 1] = {
                speaker = hdr ~= "" and hdr or "Narrator",
                title = lbl ~= "" and lbl or (c.source and safeStr(c.source.title) or "Queued Line"),
                source = c.source and c.source.key or "quests",
            }
        end
    end
    return out
end

function SN:RefreshQueueDrawer()
    if not UI.queueFrame then return end
    if not S.queueOpen then
        UI.queueFrame:Hide()
        return
    end
    local list = self:GetUpcomingQueue()
    if #list == 0 then
        S.queueOpen = false
        UI.queueFrame:Hide()
        return
    end
    local shown = math.min(#list, 6)
    local y = 30
    for i = 1, shown do
        local row = UI.queueRows[i]
        if not row then
            row = UI.queueFrame:CreateFontString(nil, "OVERLAY")
            row:SetFont(bodyFontPath(), 11, "")
            row:SetJustifyH("LEFT")
            row:SetWordWrap(false)
            row:SetShadowColor(0, 0, 0, 1)
            row:SetShadowOffset(1, -1)
            UI.queueRows[i] = row
        end
        local item = list[i]
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", UI.queueFrame, "TOPLEFT", 10, -y)
        row:SetPoint("TOPRIGHT", UI.queueFrame, "TOPRIGHT", -10, -y)
        row:SetText(("|cff9e8c6c%d.|r |cffffdf80%s|r  |cff8c806c·|r  |cffe8e0d2%s|r"):format(i, item.speaker, item.title))
        row:Show()
        y = y + 17
    end
    for i = shown + 1, #UI.queueRows do
        UI.queueRows[i]:Hide()
    end
    if #list > shown then
        y = y + 2
    end
    UI.queueFrame:SetHeight(y + 8)
    UI.queueFrame:Show()
end

function SN:RefreshControlsAndBadges()
    if not UI.frame then return end
    local playing, paused, muted, canPrev, waiting, heldReason

    if S.previewMode then
        playing = S.previewPlaying
        paused = S.previewPaused
        muted = false
        canPrev = true
        waiting = #PREVIEW_QUEUE
        heldReason = nil
    else
        local sp = getSpoken()
        if not sp then return end
        playing = sp.IsPlaying and select(2, pcall(sp.IsPlaying, sp)) == true or false
        paused = sp.IsPaused and select(2, pcall(sp.IsPaused, sp)) == true or false
        muted = sp.IsMuted and select(2, pcall(sp.IsMuted, sp)) == true or false
        canPrev = sp.CanPrevious and select(2, pcall(sp.CanPrevious, sp)) == true or false
        waiting = (sp.GetWaitingCount and select(2, pcall(sp.GetWaitingCount, sp))) or 0
        if S.clip and sp.GetHeldReason then
            local ok, r = pcall(sp.GetHeldReason, sp, S.clip)
            if ok and type(r) == "string" and r ~= "" then heldReason = r end
        end
    end

    UI.btnPrev:SetAlpha(canPrev and 1 or 0.36)
    UI.btnPlay.label:SetText(playing and "||" or ">")
    UI.btnMute.label:SetText(muted and "M" or "Vol")
    UI.btnMute._mutedTint = muted
    if muted then
        UI.btnMute.label:SetTextColor(0.88, 0.42, 0.36, 1)
    else
        UI.btnMute.label:SetTextColor(0.92, 0.78, 0.48, 1)
    end
    UI.btnExpand.label:SetText(S.expanded and "^" or "v")

    -- Layout status pills left-to-right in badgeRow.
    local x = 0
    if paused then
        stylePill(UI.pausedPill, "Paused", "paused")
        UI.pausedPill:ClearAllPoints()
        UI.pausedPill:SetPoint("LEFT", UI.badgeRow, "LEFT", x, 0)
        x = x + UI.pausedPill:GetWidth() + 4
    else
        UI.pausedPill:Hide()
    end

    if heldReason then
        stylePill(UI.heldPill, "Held: " .. heldReason, "warn")
        UI.heldPill:ClearAllPoints()
        UI.heldPill:SetPoint("LEFT", UI.badgeRow, "LEFT", x, 0)
        x = x + UI.heldPill:GetWidth() + 4
    else
        UI.heldPill:Hide()
    end

    if type(waiting) == "number" and waiting > 0 then
        stylePill(UI.queuePill, ("+%d"):format(waiting), "queue")
        UI.queuePill:ClearAllPoints()
        UI.queuePill:SetPoint("LEFT", UI.badgeRow, "LEFT", x, 0)
    else
        UI.queuePill:Hide()
        if S.queueOpen then
            S.queueOpen = false
            UI.queueFrame:Hide()
        end
    end
end

-- ---------------------------------------------------------------------------
-- Word-Level Karaoke & Typewriter Caption Rendering + Smooth Height Easing
-- ---------------------------------------------------------------------------
function SN:GetCaptionData()
    if S.previewMode then
        local sample = PREVIEW_SAMPLES[S.previewIdx] or PREVIEW_SAMPLES[1]
        local words = sample._words
        local totalW = sample._totalWeight
        local prog = clamp(S.previewElapsed / math.max(1, sample.length), 0, 1)
        local targetWeight = prog * totalW
        local activeWord = #words
        for i, w in ipairs(words) do
            if targetWeight <= w.finish then
                activeWord = i
                break
            end
        end
        return {
            clip = sample,
            words = words,
            totalWeight = totalW,
            progress = prog,
            speaking = S.previewPlaying,
            activeWord = S.previewPlaying and activeWord or activeWord,
        }
    end
    local sp = getSpoken()
    if not (sp and type(sp.GetCaption) == "function") then return nil end
    local ok, cap = pcall(sp.GetCaption, sp)
    return ok and cap or nil
end

local function buildStyledCaption(cap, clip, typewriter)
    local words = cap and cap.words
    if type(words) ~= "table" or #words == 0 then
        local raw = (clip and clip.present and safeStr(clip.present.transcript))
            or (clip and safeStr(clip.text)) or ""
        return stripWoWFormatting(raw), "raw:" .. tostring(#raw), 0, 0
    end

    local active = (cap.activeWord and type(cap.activeWord) == "number") and cap.activeWord or nil
    local prog = type(cap.progress) == "number" and clamp(cap.progress, 0, 1) or 0
    local totalW = (type(cap.totalWeight) == "number" and cap.totalWeight > 0) and cap.totalWeight or 1

    -- Preserve highlighted word while paused mid-clip (Spoken sets activeWord = nil when not speaking).
    if not active and prog > 0 and prog < 0.99 then
        local targetWeight = prog * totalW
        for i, w in ipairs(words) do
            if type(w.finish) == "number" and targetWeight <= w.finish then
                active = i
                break
            end
        end
        active = active or #words
    end

    if typewriter then
        local maxIdx = active or (prog >= 0.99 and #words or 0)
        if maxIdx <= 0 then
            return "", "tw:0", 0, #words
        end
        local cutChars = nil
        local wActive = words[maxIdx]
        if cap.speaking and wActive and wActive.start and wActive.finish then
            local share = (prog * totalW - wActive.start) / math.max(1e-5, wActive.finish - wActive.start)
            local totalChars = wActive.count or utf8Len(wActive.text)
            cutChars = math.max(1, math.ceil(clamp(share, 0, 1) * totalChars))
        end
        local key = ("tw:%d:%d"):format(maxIdx, cutChars or -1)
        if key == S.lastRenderKey then return nil, key, maxIdx, #words end
        local parts = {}
        for i = 1, maxIdx do
            local w = words[i]
            if i > 1 then
                if w.breakBefore then parts[#parts + 1] = "\n\n"
                elseif not w.joined then parts[#parts + 1] = " " end
            end
            if i < maxIdx then
                parts[#parts + 1] = "|cfff4ece0" .. w.text .. "|r"
            else
                local slice = cutChars and utf8Prefix(w.text, cutChars) or w.text
                parts[#parts + 1] = "|cffffdf6e" .. slice .. "|r"
            end
        end
        return table.concat(parts), key, maxIdx, #words
    end

    -- Default: smooth word-level karaoke highlight (ivory read / antique gold active / muted parchment upcoming).
    local effActive = active or (prog >= 0.99 and (#words + 1) or 0)
    local key = ("kr:%d"):format(effActive)
    if key == S.lastRenderKey then return nil, key, effActive, #words end

    local parts = {}
    local curColor = nil
    for i = 1, #words do
        local w = words[i]
        local color
        if effActive > 0 and i < effActive then
            color = "|cfff4ece0"
        elseif effActive > 0 and i == effActive then
            color = "|cffffdf6e"
        else
            color = "|cff9f9380"
        end
        if i > 1 then
            if w.breakBefore then parts[#parts + 1] = "\n\n"
            elseif not w.joined then parts[#parts + 1] = " " end
        end
        if color ~= curColor then
            if curColor then parts[#parts + 1] = "|r" end
            parts[#parts + 1] = color
            curColor = color
        end
        parts[#parts + 1] = w.text
    end
    if curColor then parts[#parts + 1] = "|r" end
    return table.concat(parts), key, effActive, #words
end

function SN:UpdateScrollbar()
    if not (UI.captionScroll and UI.sbTrack) then return end
    local range = UI.captionScroll:GetVerticalScrollRange() or 0
    if range <= 2 then
        UI.sbTrack:Hide()
        return
    end
    UI.sbTrack:Show()
    local viewH = math.max(1, UI.captionScroll:GetHeight() or 40)
    local trackH = math.max(18, UI.sbTrack:GetHeight() or viewH)
    local thumbH = clamp(math.floor(trackH * (viewH / (viewH + range))), 14, trackH)
    UI.sbThumb:SetHeight(thumbH)
    local frac = clamp((UI.captionScroll:GetVerticalScroll() or 0) / range, 0, 1)
    local offset = math.floor(frac * (trackH - thumbH))
    UI.sbThumb:ClearAllPoints()
    UI.sbThumb:SetPoint("TOP", UI.sbTrack, "TOP", 0, -offset)
end

function SN:UpdateCaptionLayout(snapHeight)
    if not UI.frame then return end
    local textH = math.ceil(UI.captionText:GetStringHeight() or 0)
    if textH < CONST.CAPTION_LINE_H then textH = CONST.CAPTION_LINE_H end
    UI.captionChild:SetHeight(textH + 4)

    local lines = clamp(tonumber(setting("narratorLines", 3)) or 3, 2, 5)
    local collapsedCap = lines * CONST.CAPTION_LINE_H + 6
    local capH = S.expanded and CONST.EXPANDED_MAX_H or collapsedCap
    S.targetViewH = clamp(textH + 4, CONST.CAPTION_LINE_H + 4, capH)
    if snapHeight then
        S.curViewH = S.targetViewH
    end

    local captionTop = 8 + CONST.HEADER_H + 11 + S.artHeight
    local bottomPad = 16
    local totalH = math.ceil(captionTop + S.curViewH + bottomPad)
    UI.frame:SetHeight(totalH)

    UI.captionScroll:ClearAllPoints()
    UI.captionScroll:SetPoint("TOPLEFT", UI.frame, "TOPLEFT", CONST.PAD_X, -captionTop)
    UI.captionScroll:SetPoint("BOTTOMRIGHT", UI.frame, "BOTTOMRIGHT", -(CONST.PAD_X + CONST.SCROLLBAR_W + 4), bottomPad)

    UI.sbTrack:ClearAllPoints()
    UI.sbTrack:SetPoint("TOPRIGHT", UI.frame, "TOPRIGHT", -CONST.PAD_X, -captionTop)
    UI.sbTrack:SetPoint("BOTTOMRIGHT", UI.frame, "BOTTOMRIGHT", -CONST.PAD_X, bottomPad)

    UI.captionScroll:UpdateScrollChildRect()
    self:UpdateScrollbar()
end

-- ---------------------------------------------------------------------------
-- Presentation, Handoff Glide & Tick Loop
-- ---------------------------------------------------------------------------
function SN:StartUpdateLoop()
    if not UI.frame then return end
    UI.frame:SetScript("OnUpdate", function(_, elapsed)
        SN:OnUpdate(math.min(elapsed or 0, 0.05))
    end)
end

function SN:PresentClip(clip, snapHeight)
    self:BuildFrame()
    self:EnsureSpokenWidgets()
    S.clip = clip
    S.lastRenderKey = nil
    S.manualScroll = false
    S.curScroll = 0
    S.targetScroll = 0

    -- Source-coded accent hairline
    local ac = accentForClip(clip)
    UI.accentLine:SetColorTexture(ac[1], ac[2], ac[3], ac[4] or 0.94)

    -- Speaker & subtitle
    local hdr = clip.present and safeStr(clip.present.header) or ""
    local lbl = clip.present and safeStr(clip.present.label) or ""
    local srcTitle = clip.source and safeStr(clip.source.title) or "Spoken"
    UI.speakerName:SetText(hdr ~= "" and hdr or (lbl ~= "" and lbl or srcTitle))
    local subtitle = (hdr ~= "" and lbl ~= "") and lbl or (S.previewMode and "Spoken Preview" or srcTitle)
    UI.subLine:SetText(subtitle)

    -- Respect clip.present.font when set (e.g., CJK / Cyrillic text packs)
    local clipFont = clip.present and type(clip.present.font) == "string" and clip.present.font ~= "" and clip.present.font or nil
    UI.captionText:SetFont(clipFont or bodyFontPath(), CONST.CAPTION_FONT_SZ, "")
    UI.subLine:SetFont(clipFont or bodyFontPath(), 10, "")

    -- Artwork & Spoken module actions
    self:ConfigureArtwork(clip)
    if UI.spokenActions then
        if S.previewMode then
            pcall(UI.spokenActions.SetClip, UI.spokenActions, nil)
            UI.actionsHost:Hide()
        else
            pcall(UI.spokenActions.SetClip, UI.spokenActions, clip)
            local w = UI.spokenActions.GetWidth and UI.spokenActions:GetWidth() or 0
            UI.actionsHost:SetShown(w > 4)
        end
    end

    -- Show frame first so Camelot PlayerModel initializes cleanly.
    local wasShown = UI.frame:IsShown()
    S.fade = nil
    if not wasShown then
        if not S.glide then
            self:ApplyPosition()
            UI.frame:SetAlpha(0)
            S.fade = { from = 0, to = 1, elapsed = 0, dur = 0.16, hideOnDone = false }
        end
        UI.frame:Show()
    else
        UI.frame:SetAlpha(1)
    end

    self:ConfigurePortrait(clip)
    self:RefreshControlsAndBadges()

    -- Prime caption text & exact card height immediately.
    local cap = self:GetCaptionData()
    local styled, key = buildStyledCaption(cap, clip, setting("narratorTypewriter", false) == true)
    if styled then
        S.lastRenderKey = key
        UI.captionText:SetText(styled)
    end
    UI.captionScroll:SetVerticalScroll(0)
    self:UpdateCaptionLayout(snapHeight or not wasShown)
    self:StartUpdateLoop()
end

function SN:HideCard(instant)
    if not (UI.frame and UI.frame:IsShown()) then return end
    S.glide = nil
    S.queueOpen = false
    if UI.queueFrame then UI.queueFrame:Hide() end
    if instant then
        S.fade = nil
        if UI.portraitModel then UI.portraitModel:Hide() end
        UI.frame:Hide()
        UI.frame:SetAlpha(1)
        return
    end
    S.fade = { from = UI.frame:GetAlpha() or 1, to = 0, elapsed = 0, dur = 0.18, hideOnDone = true }
    self:StartUpdateLoop()
end

function SN:OnSpokenUpdate(clip)
    if S.previewMode then return end
    S.clip = clip
    if not setting("narratorEnabled", true) then
        self:HideCard(true)
        return
    end
    if not clip or self:IsClipCoveredByDialogue(clip) then
        self:HideCard(false)
        return
    end
    self:PresentClip(clip, not (UI.frame and UI.frame:IsShown()))
end

function SN:OnDialogueStateChanged(dialogueShown)
    if S.previewMode or not setting("narratorEnabled", true) then return end
    if dialogueShown then
        if S.clip and self:IsClipCoveredByDialogue(S.clip) then
            self:HideCard(true)
        end
        return
    end
    -- Dialogue closed without a SettleFromRect handoff: check if a clip should appear now.
    local sp = getSpoken()
    local cur = S.clip or (sp and sp.GetNowPlaying and select(2, pcall(sp.GetNowPlaying, sp)))
    if cur and not self:IsClipCoveredByDialogue(cur) then
        local style = sp and sp.GetPlayerStyle and select(2, pcall(sp.GetPlayerStyle, sp))
        if style == "squanchon" then
            self:PresentClip(cur, true)
        end
    end
end

function SN:SettleFromRect(rect)
    if S.previewMode or not setting("narratorEnabled", true) then return end
    if not (rect and rect.left and rect.bottom and rect.width and rect.height) then
        self:OnDialogueStateChanged(false)
        return
    end
    local sp = getSpoken()
    if not sp then return end
    local playing = sp.IsPlaying and select(2, pcall(sp.IsPlaying, sp)) == true
    local cur = (sp.GetNowPlaying and select(2, pcall(sp.GetNowPlaying, sp))) or S.clip
    if not (cur and playing) then return end

    self:BuildFrame()
    -- Measure resting target center directly in UIParent coordinates (works even on frame 0).
    self:ApplyPosition()
    self:PresentClip(cur, true)
    local targetScale = clamp(tonumber(setting("narratorScale", 1.0)) or 1.0, 0.75, 1.40)
    local destH = UI.frame:GetHeight() or 138
    local uiW = (UIParent and UIParent.GetWidth and UIParent:GetWidth()) or 1920
    local uiH = (UIParent and UIParent.GetHeight and UIParent:GetHeight()) or 1080
    local store = dbStore(false)
    local pos = store and type(store.narratorPos) == "table" and store.narratorPos or nil
    local xOff = (pos and type(pos.x) == "number") and pos.x or 0
    local yOff = (pos and type(pos.y) == "number") and pos.y or CONST.DEFAULT_Y_OFFSET
    local endCX = uiW * 0.5 + xOff
    local endCY = (uiH + yOff) - (destH * targetScale) * 0.5
    local startCX = rect.left + rect.width * 0.5
    local startCY = rect.bottom + rect.height * 0.5

    S.fade = nil
    S.glide = {
        startCX = startCX,
        startCY = startCY,
        endCX = endCX,
        endCY = endCY,
        elapsed = 0,
        dur = CONST.GLIDE_DURATION,
        targetScale = targetScale,
    }
    UI.frame:SetScale(targetScale)
    UI.frame:SetAlpha(0.15)
    UI.frame:ClearAllPoints()
    UI.frame:SetPoint("CENTER", UIParent, "BOTTOMLEFT", startCX / targetScale, startCY / targetScale)
    self:StartUpdateLoop()
end

function SN:OnUpdate(dt)
    if not (UI.frame and UI.frame:IsShown()) then
        if UI.frame then UI.frame:SetScript("OnUpdate", nil) end
        return
    end

    -- 1. Smooth fade in / out
    if S.fade then
        local f = S.fade
        f.elapsed = f.elapsed + dt
        local t = clamp(f.elapsed / math.max(0.01, f.dur), 0, 1)
        UI.frame:SetAlpha(f.from + (f.to - f.from) * t)
        if t >= 1 then
            S.fade = nil
            if f.hideOnDone then
                if UI.portraitModel then UI.portraitModel:Hide() end
                UI.frame:Hide()
                UI.frame:SetAlpha(1)
                return
            end
        end
    end

    -- 2. Smooth morph-glide handoff from closing DialogueUI (fixed scale to keep 3D PlayerModel safe)
    if S.glide then
        local g = S.glide
        g.elapsed = g.elapsed + dt
        local u = clamp(g.elapsed / g.dur, 0, 1)
        local ease = 1 - (1 - u) ^ 3
        local sc = g.targetScale
        local cx = g.startCX + (g.endCX - g.startCX) * ease
        local cy = g.startCY + (g.endCY - g.startCY) * ease
        UI.frame:SetScale(sc)
        UI.frame:SetAlpha(clamp(0.15 + u * 1.9, 0, 1))
        UI.frame:ClearAllPoints()
        UI.frame:SetPoint("CENTER", UIParent, "BOTTOMLEFT", cx / sc, cy / sc)
        if u >= 1 then
            S.glide = nil
            UI.frame:SetAlpha(1)
            self:ApplyPosition()
        end
    end

    -- 3. Smooth height & scroll glide every frame
    if math.abs(S.targetViewH - S.curViewH) > 0.35 then
        S.curViewH = S.curViewH + (S.targetViewH - S.curViewH) * math.min(1, dt * 12)
        if math.abs(S.targetViewH - S.curViewH) <= 0.35 then S.curViewH = S.targetViewH end
        self:UpdateCaptionLayout(false)
    end
    if not S.manualScroll and math.abs(S.targetScroll - S.curScroll) > 0.35 then
        S.curScroll = S.curScroll + (S.targetScroll - S.curScroll) * math.min(1, dt * 8)
        if math.abs(S.targetScroll - S.curScroll) <= 0.35 then S.curScroll = S.targetScroll end
        UI.captionScroll:SetVerticalScroll(S.curScroll)
        self:UpdateScrollbar()
    end

    -- 4. Preview simulation clock
    if S.previewMode and S.previewPlaying then
        local sample = PREVIEW_SAMPLES[S.previewIdx] or PREVIEW_SAMPLES[1]
        S.previewElapsed = S.previewElapsed + dt
        if S.previewElapsed >= sample.length then
            S.previewElapsed = 0
            S.manualScroll = false
        end
    end

    -- 5. Throttled ~20 Hz caption / progress / 3D portrait tick
    S.tickAccum = S.tickAccum + dt
    if S.tickAccum < CONST.TICK_HZ then return end
    local step = S.tickAccum
    S.tickAccum = 0

    local clip = S.clip
    if not clip then return end

    local cap = self:GetCaptionData()
    local speaking
    if S.previewMode then
        speaking = S.previewPlaying
    else
        local sp = getSpoken()
        speaking = sp and sp.IsPlaying and select(2, pcall(sp.IsPlaying, sp)) == true or false
    end

    -- Retry pending 3D creature portrait every 0.5s (for up to 2.5s) until cached
    if S.modelPendingKey and not S.modelLoaded and UI.portraitModel then
        S.modelWaitTime = S.modelWaitTime + step
        S.modelRetryAccum = (S.modelRetryAccum or 0) + step
        if S.modelWaitTime <= 2.5 then
            if S.modelRetryAccum >= 0.5 then
                S.modelRetryAccum = 0
                local model = UI.portraitModel
                if type(S.modelPendingKey) == "number" and model.SetCreature then
                    pcall(model.SetCreature, model, S.modelPendingKey)
                end
                local fid = model.GetModelFileID and model:GetModelFileID()
                if fid and fid ~= 0 and fid ~= 123 then
                    S.modelLoaded = true
                    S.modelPendingKey = nil
                    model:Show()
                    model:SetPortraitZoom(1)
                    model:SetModelScale(1)
                    if model.SetFacing then pcall(model.SetFacing, model, 0.18) end
                    UI.fallbackHost:Hide()
                    UI.fallbackIcon:Hide()
                    model:SetAnimation(speaking and 60 or 0)
                end
            end
        else
            S.modelPendingKey = nil
        end
    end

    -- 3D lip-sync & warm brass speaking rim pulse
    if S.modelLoaded and UI.portraitModel:IsShown() then
        if speaking then
            if not S.modelSpeaking then
                S.modelSpeaking = true
                S.lipSyncTimer = 0
                UI.portraitModel:SetAnimation(60)
            else
                S.lipSyncTimer = S.lipSyncTimer + step
                if S.lipSyncTimer >= CONST.LIPSYNC_PERIOD then
                    S.lipSyncTimer = 0
                    UI.portraitModel:SetAnimation(60)
                end
            end
        elseif S.modelSpeaking then
            S.modelSpeaking = false
            S.lipSyncTimer = 0
            UI.portraitModel:SetAnimation(0)
        end
    else
        S.modelSpeaking = speaking
    end

    if UI.portraitGlow then
        if speaking then
            local a = 0.12 + 0.08 * math.sin(GetTime() * 5.0)
            UI.portraitGlow:SetColorTexture(0.95, 0.74, 0.32, a)
            UI.portraitGlow:Show()
        else
            UI.portraitGlow:Hide()
        end
    end

    -- Update word-level karaoke / typewriter text
    local typewriter = setting("narratorTypewriter", false) == true
    local styled, key, activeIdx, totalWords = buildStyledCaption(cap, clip, typewriter)
    if styled then
        S.lastRenderKey = key
        UI.captionText:SetText(styled)
        self:UpdateCaptionLayout(false)
    end

    -- Auto-glide scroll to keep active word comfortably visible
    if not S.manualScroll and totalWords and totalWords > 0 and activeIdx and activeIdx > 0 then
        local range = UI.captionScroll:GetVerticalScrollRange() or 0
        if range > 2 then
            local textH = UI.captionChild:GetHeight() or 40
            local viewH = UI.captionScroll:GetHeight() or 40
            local frac = clamp((activeIdx - 1) / math.max(1, totalWords), 0, 1)
            S.targetScroll = clamp(frac * textH - viewH * 0.42, 0, range)
        else
            S.targetScroll = 0
        end
    end

    -- Update gilded bottom progress bar (respecting multi-page clip.span when present)
    local prog = (cap and type(cap.progress) == "number") and clamp(cap.progress, 0, 1) or 0
    if not S.previewMode and clip.span and type(clip.span.total) == "number" and clip.span.total > 0 and type(clip.length) == "number" then
        prog = clamp(((clip.span.before or 0) + prog * clip.length) / clip.span.total, 0, 1)
    end
    local trackW = math.max(10, UI.progressTrack:GetWidth() or (CONST.CARD_W - CONST.PAD_X * 2))
    UI.progressFill:SetWidth(math.max(1, trackW * prog))
end

-- ---------------------------------------------------------------------------
-- Preview Mode & Settings Sync
-- ---------------------------------------------------------------------------
function SN:OpenPreview()
    S.previewMode = true
    S.previewPlaying = true
    S.previewPaused = false
    S.previewElapsed = 0
    S.expanded = false
    S.queueOpen = false
    self:PresentClip(PREVIEW_SAMPLES[S.previewIdx] or PREVIEW_SAMPLES[1], true)
end

function SN:ClosePreview()
    if not S.previewMode then return end
    S.previewMode = false
    S.clip = nil
    self:HideCard(false)
    -- If Spoken has a real active clip right now, refresh back to it.
    local sp = getSpoken()
    if sp and setting("narratorEnabled", true) and type(sp.RefreshPlayer) == "function" then
        pcall(sp.RefreshPlayer, sp)
    end
end

function SN:OnSettingChanged(changedKey)
    if changedKey == "narratorEnabled" or changedKey == nil then
        self:SyncSpokenStyle()
    end
    if not UI.frame then return end
    if changedKey == "narratorScale" or changedKey == nil then
        self:ApplyPosition()
    end
    if changedKey == "narratorLocked" or changedKey == nil then
        self:ApplyMousePolicy()
    end
    if UI.frame:IsShown() and S.clip then
        if changedKey == "narratorPortrait3D" then
            S.lastPortraitKey = nil
            self:ConfigurePortrait(S.clip)
        elseif changedKey == "narratorShowArtwork" then
            self:ConfigureArtwork(S.clip)
            self:UpdateCaptionLayout(false)
        elseif changedKey == "narratorTypewriter" or changedKey == "narratorLines" then
            S.lastRenderKey = nil
            local cap = self:GetCaptionData()
            local styled, key = buildStyledCaption(cap, S.clip, setting("narratorTypewriter", false) == true)
            if styled then
                S.lastRenderKey = key
                UI.captionText:SetText(styled)
            end
            self:UpdateCaptionLayout(false)
        end
    end
end

-- ---------------------------------------------------------------------------
-- Immediate Registration + Lifecycle Events
-- ---------------------------------------------------------------------------
SN:RegisterWithSpoken()

local events = CreateFrame("Frame")
events:RegisterEvent("PLAYER_LOGIN")
events:RegisterEvent("ADDON_LOADED")
events:SetScript("OnEvent", function(_, event, addonName)
    if event == "ADDON_LOADED" then
        if addonName == "Spoken" or not S.registered then
            if SN:RegisterWithSpoken() and S.initialized then
                SN:SyncSpokenStyle()
            end
        end
        return
    end
    if event == "PLAYER_LOGIN" then
        S.initialized = true
        SN:BuildFrame()
        local store = dbStore(false)
        if store and type(store.narratorPos) == "table" and store.narratorCenteredV1 ~= true then
            store.narratorPos.x = 0
            store.narratorCenteredV1 = true
            SN:ApplyPosition()
        end
        SN:RegisterWithSpoken()
        SN:SyncSpokenStyle()
        if C_Timer and C_Timer.After then
            C_Timer.After(0, function()
                SN:RegisterWithSpoken()
                SN:SyncSpokenStyle()
            end)
        end
    end
end)

-- ---------------------------------------------------------------------------
-- Slash Command: /sqnarrator [test | reset | lock | unlock | on | off | close]
-- ---------------------------------------------------------------------------
SLASH_SQUANCHONNARRATOR1 = "/sqnarrator"
SlashCmdList.SQUANCHONNARRATOR = function(msg)
    local cmd = (msg or ""):match("^%s*(.-)%s*$"):lower()
    if cmd == "test" or cmd == "preview" or cmd == "" then
        SN:OpenPreview()
    elseif cmd == "reset" then
        SN:ResetPosition()
        print("|cffd4af37Squanch-On Narrator:|r Position reset to default.")
    elseif cmd == "center" then
        SN:CenterHorizontally()
        print("|cffd4af37Squanch-On Narrator:|r Centered horizontally at current height.")
    elseif cmd == "lock" then
        setSetting("narratorLocked", true)
        print("|cffd4af37Squanch-On Narrator:|r Body locked & click-through.")
    elseif cmd == "unlock" then
        setSetting("narratorLocked", false)
        print("|cffd4af37Squanch-On Narrator:|r Body unlocked.")
    elseif cmd == "on" or cmd == "enable" then
        setSetting("narratorEnabled", true)
        print("|cffd4af37Squanch-On Narrator:|r |cff55dd55ON|r")
    elseif cmd == "off" or cmd == "disable" then
        setSetting("narratorEnabled", false)
        print("|cffd4af37Squanch-On Narrator:|r |cffff6655OFF|r")
    elseif cmd == "toggle" then
        local nextState = not (setting("narratorEnabled", true) == true)
        setSetting("narratorEnabled", nextState)
        print(("|cffd4af37Squanch-On Narrator:|r %s"):format(nextState and "|cff55dd55ON|r" or "|cffff6655OFF|r"))
    elseif cmd == "close" or cmd == "hide" then
        SN:ClosePreview()
        SN:HideCard(false)
    else
        print("|cffd4af37Squanch-On Narrator:|r /sqnarrator [test | center | reset | lock | unlock | on | off | close]")
    end
end
