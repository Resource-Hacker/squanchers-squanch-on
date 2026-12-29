-- SPDX-License-Identifier: MIT
-- Chat-top Companion Option Drawer and native Player Voice Subtitle Strip.
-- Vendor-neutral public API on _G.SquanchOn for any external companion or TTS bridge.
local _, ns = ...

local Drawer = {}
ns.CompanionDrawer = Drawer

local MAX_OPTIONS = 4
local MAX_PER_SPEAKER = 4
local VOICE_STALE_TTL = 25.0
local VOICE_STALE_TTL_LEAD = 60.0
local VOICE_SKIP_HOLD = 0.45
local VOICE_FADE_IN = 0.15
local VOICE_LINGER = 4.50
local VOICE_SWITCH_LINGER = 0.40
local VOICE_FADE_OUT = 0.35
local VOICE_DEFAULT_CPS = 14.0
local VOICE_LINE_SOUND_ID = 4192839
local UTTERANCE_FORGET_TTL = 60.0
local SAID_COLOR = "|cfff4f1ea"
local UPCOMING_COLOR = "|cff8d8a84"
local PROMPT_CLICK_GUARD = 15.0
local VOICE_GAP_PLAIN = 4
local VOICE_GAP_TITLEPLATE = 18
local WAVE_PHASES = { 0.0, 2.1, 4.2 }
local PORTRAIT_SIZE = 44
local ANIM_IDLE = 0
local ANIM_TALK = 60
local TALK_RETRIGGER_INTERVAL = 2.0
local WAVE_BADGE_FADE_OUT = 0.30
local AUTOHIDE_LINGER = 10.0
local AUTOHIDE_FOLLOWUP_LINGER = 16.0
local AUTOHIDE_FADE_OUT = 0.45
local NATIVE_VOICE_NAME = "SquanchOn Voice"
local NATIVE_CHAT_MAX_TIMEOUT = 18.0
local NATIVE_COMPANION_SAFETY_MARGIN = 4.0
local NATIVE_START_TIMEOUT = 5.0

-- ---------------------------------------------------------------------------
-- Safe utility helpers (secret-value and combat safe)
-- ---------------------------------------------------------------------------

local function isSecret(v)
    return _G.issecretvalue and _G.issecretvalue(v) or false
end

local function safeStr(v)
    if isSecret(v) or type(v) ~= "string" then return nil end
    return v
end

local function safeNum(v)
    if isSecret(v) or type(v) ~= "number" then return nil end
    if v ~= v or v == math.huge or v == -math.huge then return nil end
    return v
end

local function trim(s)
    if type(s) ~= "string" then return "" end
    return (s:gsub("^%s+", ""):gsub("%s+$", ""))
end

local function clamp(v, lo, hi)
    if v < lo then return lo end
    if v > hi then return hi end
    return v
end

local function nowMono()
    return (_G.GetTime and safeNum(_G.GetTime())) or 0
end

local function isRestricted(frame)
    return frame and frame.IsAnchoringRestricted and frame:IsAnchoringRestricted() or false
end

local function chatNotice(msg)
    if _G.DEFAULT_CHAT_FRAME and _G.DEFAULT_CHAT_FRAME.AddMessage then
        _G.DEFAULT_CHAT_FRAME:AddMessage("|cffd4af37Squanch-On:|r " .. tostring(msg))
    end
end

local function shortSpeakerName(raw)
    local s = safeStr(raw)
    if not s or s == "" then return "" end
    local name = string.match(s, "^([^%-]+)%-")
    return trim(name or s)
end

local function stripChatEscapes(raw)
    local s = safeStr(raw)
    if not s or s == "" then return "" end
    s = s:gsub("|H.-|h(.-)|h", "%1")
    s = s:gsub("|T.-|t", "")
    s = s:gsub("|A:.-|a", "")
    s = s:gsub("|K.-|k", "")
    s = s:gsub("|c%x%x%x%x%x%x%x%x", "")
    s = s:gsub("|cn[^:]+:", "")
    s = s:gsub("|r", "")
    s = s:gsub("|n", " ")
    s = s:gsub("||", "|")
    s = s:gsub("[\r\n\t]+", " ")
    s = s:gsub("[%c]", "")
    return trim(s)
end

-- ---------------------------------------------------------------------------
-- Pure-Lua recursive-descent JSON decoder (pcall-guarded, UTF-16 surrogate safe)
-- ---------------------------------------------------------------------------

local function utf8Encode(cp)
    if cp < 0x80 then
        return string.char(cp)
    elseif cp < 0x800 then
        return string.char(0xC0 + math.floor(cp / 0x40), 0x80 + (cp % 0x40))
    elseif cp < 0x10000 then
        return string.char(
            0xE0 + math.floor(cp / 0x1000),
            0x80 + (math.floor(cp / 0x40) % 0x40),
            0x80 + (cp % 0x40)
        )
    elseif cp <= 0x10FFFF then
        return string.char(
            0xF0 + math.floor(cp / 0x40000),
            0x80 + (math.floor(cp / 0x1000) % 0x40),
            0x80 + (math.floor(cp / 0x40) % 0x40),
            0x80 + (cp % 0x40)
        )
    end
    return "?"
end

local JSON_SIMPLE_ESC = {
    ['"'] = '"',
    ["\\"] = "\\",
    ["/"] = "/",
    b = "\b",
    f = "\f",
    n = "\n",
    r = "\r",
    t = "\t",
}

local function decodeJsonStrict(str)
    if type(str) ~= "string" then error("expected JSON string") end
    local len, pos = #str, 1
    local parseValue

    local function skipWS()
        local _, e = string.find(str, "^[ \t\r\n]+", pos)
        if e then pos = e + 1 end
    end

    local function parseString()
        pos = pos + 1 -- opening quote
        local out, start = {}, pos
        while pos <= len do
            local b = string.byte(str, pos)
            if b == 34 then -- '"'
                if pos > start then out[#out + 1] = string.sub(str, start, pos - 1) end
                pos = pos + 1
                return table.concat(out)
            elseif b == 92 then -- '\'
                if pos > start then out[#out + 1] = string.sub(str, start, pos - 1) end
                local esc = string.sub(str, pos + 1, pos + 1)
                if esc == "" then error("unterminated escape") end
                if esc == "u" then
                    local hex = string.sub(str, pos + 2, pos + 5)
                    local cp = (#hex == 4) and tonumber(hex, 16)
                    if not cp then error("invalid unicode escape") end
                    pos = pos + 6
                    if cp >= 0xD800 and cp <= 0xDBFF and string.sub(str, pos, pos + 1) == "\\u" then
                        local loHex = string.sub(str, pos + 2, pos + 5)
                        local lo = (#loHex == 4) and tonumber(loHex, 16)
                        if lo and lo >= 0xDC00 and lo <= 0xDFFF then
                            cp = 0x10000 + (cp - 0xD800) * 0x400 + (lo - 0xDC00)
                            pos = pos + 6
                        end
                    end
                    out[#out + 1] = utf8Encode(cp)
                else
                    local repl = JSON_SIMPLE_ESC[esc]
                    if not repl then error("invalid escape: " .. esc) end
                    out[#out + 1] = repl
                    pos = pos + 2
                end
                start = pos
            elseif b < 32 then
                error("unescaped control character in string")
            else
                pos = pos + 1
            end
        end
        error("unterminated string")
    end

    local function parseNumber()
        local s, e = string.find(str, "^%-?%d+%.?%d*[eE]?[%+%-]?%d*", pos)
        if not s then error("invalid number at " .. pos) end
        local raw = string.sub(str, s, e)
        local n = tonumber(raw)
        if not n then error("malformed number: " .. raw) end
        pos = e + 1
        return n
    end

    local function parseArray(depth)
        pos = pos + 1
        local arr, idx = {}, 0
        skipWS()
        if string.byte(str, pos) == 93 then pos = pos + 1; return arr end
        while true do
            idx = idx + 1
            arr[idx] = parseValue(depth + 1)
            skipWS()
            local b = string.byte(str, pos)
            if b == 93 then pos = pos + 1; return arr end
            if b ~= 44 then error("expected ',' or ']' at " .. pos) end
            pos = pos + 1
        end
    end

    local function parseObject(depth)
        pos = pos + 1
        local obj = {}
        skipWS()
        if string.byte(str, pos) == 125 then pos = pos + 1; return obj end
        while true do
            skipWS()
            if string.byte(str, pos) ~= 34 then error("expected string key at " .. pos) end
            local k = parseString()
            skipWS()
            if string.byte(str, pos) ~= 58 then error("expected ':' at " .. pos) end
            pos = pos + 1
            obj[k] = parseValue(depth + 1)
            skipWS()
            local b = string.byte(str, pos)
            if b == 125 then pos = pos + 1; return obj end
            if b ~= 44 then error("expected ',' or '}' at " .. pos) end
            pos = pos + 1
        end
    end

    parseValue = function(depth)
        if depth > 32 then error("JSON nesting too deep") end
        skipWS()
        local b = string.byte(str, pos)
        if not b then error("unexpected end of JSON") end
        if b == 123 then return parseObject(depth)
        elseif b == 91 then return parseArray(depth)
        elseif b == 34 then return parseString()
        elseif b == 45 or (b >= 48 and b <= 57) then return parseNumber()
        elseif string.sub(str, pos, pos + 3) == "true" then pos = pos + 4; return true
        elseif string.sub(str, pos, pos + 4) == "false" then pos = pos + 5; return false
        elseif string.sub(str, pos, pos + 3) == "null" then pos = pos + 4; return nil
        else error("unexpected token at " .. pos) end
    end

    local result = parseValue(0)
    skipWS()
    if pos <= len then error("trailing JSON content at " .. pos) end
    return result
end

local function decodeSpec(specOrJson)
    if type(specOrJson) == "table" then
        return specOrJson, nil
    end
    if type(specOrJson) == "string" then
        local trimmed = trim(specOrJson)
        if trimmed == "" then return nil, "empty JSON" end
        local ok, decoded = pcall(decodeJsonStrict, trimmed)
        if not ok then return nil, tostring(decoded) end
        if type(decoded) ~= "table" then return nil, "JSON root must be an object" end
        return decoded, nil
    end
    return nil, "expected table or JSON string"
end

Drawer.DecodeJson = decodeSpec
ns.DecodeJson = decodeSpec

-- ---------------------------------------------------------------------------
-- Theme, fonts, and persistent voice preference helpers
-- ---------------------------------------------------------------------------

local function bodyFontPath()
    if ns.UnitFrames and ns.UnitFrames.db and ns.UnitFrames.Font then
        local path = ns.UnitFrames:Font(ns.UnitFrames.db.font)
        if path then return path end
    end
    if ns.Media and ns.Media.Resolve then
        return ns.Media:Resolve("font", "PT Sans Narrow")
    end
    return _G.STANDARD_TEXT_FONT or "Fonts\\FRIZQT__.TTF"
end

local function headingFont(size)
    local skin = ns.DarkSkin
    if skin and skin.HeadingFont then
        return skin:HeadingFont(size)
    end
    return bodyFontPath(), size or 10, "OUTLINE"
end

local function rimRGB()
    local c = ns.DarkSkin and ns.DarkSkin.rimColor
    return (c and c[1]) or 0.90, (c and c[2]) or 0.684, (c and c[3]) or 0.378
end

local function bodyRGB()
    local c = ns.DarkSkin and ns.DarkSkin.bodyTextColor
    return (c and c[1]) or 0.90, (c and c[2]) or 0.90, (c and c[3]) or 0.86
end

local function getDB()
    return ns.db or _G.SquanchOnDB
end

-- Bridge state (single active companion bridge; re-registration replaces cleanly)
local bridge = {
    onSelect = nil,
    onVoiceControl = nil,
    onVoiceFinished = nil,
    isSilentVoiceId = nil,
    onSpatialSpeak = nil,
    onSpatialPose = nil,
    onSpatialControl = nil,
    onRoleplayChanged = nil,
    onReaderToggle = nil,
    extra = nil,
    voiceActive = false,
}

function ns.NotifyCompanionBridge(eventName, ...)
    if type(eventName) ~= "string" or eventName == "" then return end
    local fn = bridge[eventName] or (bridge.extra and bridge.extra[eventName])
    if type(fn) == "function" then
        pcall(fn, ...)
    end
end

-- Native in-game SAPI5 voice discovery & unified FIFO utterance tracking ("SquanchOn Voice")
local nativeVoiceId = nil
local ttsPending = {}       -- FIFO list of our SpeakText requests awaiting an utterance ID
local ttsById = {}          -- [utteranceId] = req
local ttsForgotAt = 0
local activeTtsReq = nil    -- strictly 1 active TTS request at a time ("companion" or "chat")
local voiceCpsByTag = {}    -- [voiceTag] = measured chars/sec
local voiceHoldUntil = 0    -- 0.45s post-skip hold before next SpeakText

local VOICE_CHANNEL_DEFAULTS = {
    general = true,
    trade   = false,
    say     = true,
    yell    = true,
    party   = true,
    raid    = false,
    lead    = true,
    warning = true,
    whisper = true,
    guild   = false,
    emote   = false,
}

local CHANNEL_VOLUME = {
    general   = 0.72,
    trade     = 0.65,
    say       = 1.0,
    yell      = 1.0,
    party     = 1.0,
    raid      = 0.90,
    lead      = 1.0,
    warning   = 1.0,
    whisper   = 1.0,
    guild     = 0.85,
    emote     = 0.90,
    companion = 1.0,
}

local VOICE_RACE_MAP = {
    orc = "orc",
    magharorc = "orc",
    troll = "troll",
    zandalaritroll = "troll",
    tauren = "tauren",
    highmountaintauren = "tauren",
    scourge = "scourge",
    undead = "scourge",
    forsaken = "scourge",
    bloodelf = "bloodelf",
    highelf = "bloodelf",
    skyborne = "bloodelf",
    voidelf = "bloodelf",
    goblin = "goblin",
    human = "human",
    kultiran = "human",
    dwarf = "dwarf",
    darkirondwarf = "dwarf",
    earthendwarf = "dwarf",
    nightelf = "nightelf",
    nightborne = "nightelf",
    gnome = "gnome",
    mechagnome = "gnome",
}

local VOICE_FALLBACK_POOL = {
    "wow_orc_male",
    "wow_troll_male",
    "wow_tauren_male",
    "wow_scourge_male",
    "wow_orc_female",
    "wow_bloodelf_female",
}

local sessionVoiceConfig = nil

local function populateVoiceConfigDefaults(cfg, db)
    if cfg.enabled == nil then
        if type(db) == "table" and type(db.companionVoiceEnabled) == "boolean" then
            cfg.enabled = db.companionVoiceEnabled
        else
            cfg.enabled = true
        end
    end
    if type(cfg.volume) ~= "number" then
        cfg.volume = 100
    else
        cfg.volume = clamp(math.floor(cfg.volume + 0.5), 10, 100)
    end
    if cfg.greetings == nil then cfg.greetings = true end
    if cfg.skipForeign == nil then cfg.skipForeign = true end
    if cfg.knownLanguages == nil then cfg.knownLanguages = false end
    if type(cfg.channels) ~= "table" then
        cfg.channels = {}
    end
    for k, defaultVal in pairs(VOICE_CHANNEL_DEFAULTS) do
        if cfg.channels[k] == nil then
            cfg.channels[k] = defaultVal
        end
    end
    return cfg
end

local function ensureVoiceConfig()
    local db = (type(_G.SquanchOnDB) == "table" and _G.SquanchOnDB)
        or (type(ns.db) == "table" and ns.db)
        or nil
    if db then
        if type(db.companionVoice) ~= "table" then
            db.companionVoice = sessionVoiceConfig or {}
        end
        sessionVoiceConfig = db.companionVoice
        return populateVoiceConfigDefaults(db.companionVoice, db)
    end
    if not sessionVoiceConfig then
        sessionVoiceConfig = {}
    end
    return populateVoiceConfigDefaults(sessionVoiceConfig, nil)
end

local function isVoiceEnabled()
    local cfg = ensureVoiceConfig()
    return cfg.enabled ~= false
end

local function setVoiceEnabled(enabled)
    local cfg = ensureVoiceConfig()
    cfg.enabled = enabled and true or false
    if type(_G.SquanchOnDB) == "table" then
        _G.SquanchOnDB.companionVoiceEnabled = cfg.enabled
    elseif type(ns.db) == "table" then
        ns.db.companionVoiceEnabled = cfg.enabled
    end
end

local function cvarNumber(name)
    if type(_G.GetCVar) ~= "function" then return nil end
    local ok, raw = pcall(_G.GetCVar, name)
    if not ok then return nil end
    return safeNum(tonumber(raw))
end

local function computeVoiceVolume(channelKey)
    if cvarNumber("Sound_EnableAllSound") == 0 then
        return 0
    end
    local masterShare = clamp(cvarNumber("Sound_MasterVolume") or 1.0, 0, 1)
    local cfg = ensureVoiceConfig()
    local baseVol = clamp(tonumber(cfg.volume) or 100, 10, 100)
    local chanVol = CHANNEL_VOLUME[channelKey] or 1.0
    return clamp(math.floor(baseVol * masterShare * chanVol + 0.5), 1, 100)
end

local function findNativeVoice()
    if not (_G.C_VoiceChat and type(_G.C_VoiceChat.GetTtsVoices) == "function") then
        return nil
    end
    local ok, voices = pcall(_G.C_VoiceChat.GetTtsVoices)
    if not ok or type(voices) ~= "table" then return nil end
    for _, v in ipairs(voices) do
        if type(v) == "table" and safeStr(v.name) == NATIVE_VOICE_NAME and safeNum(v.voiceID) ~= nil then
            return v.voiceID
        end
    end
    return nil
end

local function refreshNativeVoice()
    nativeVoiceId = findNativeVoice()
    return nativeVoiceId
end

local function getNativeVoiceId()
    if nativeVoiceId == nil then
        nativeVoiceId = findNativeVoice()
    end
    return nativeVoiceId
end

local function removeFromList(list, target)
    for i = #list, 1, -1 do
        if list[i] == target then
            table.remove(list, i)
        end
    end
end

local function forgetOldUtterances(now)
    if now - ttsForgotAt < (UTTERANCE_FORGET_TTL * 0.5) then return end
    ttsForgotAt = now
    for id, req in pairs(ttsById) do
        if req.done and (now - (req.claimed or 0)) > UTTERANCE_FORGET_TTL then
            ttsById[id] = nil
        end
    end
end

local inOwnSpeakText = false
local speakTextHooked = false

local function ensureSpeakTextHook()
    if speakTextHooked then return end
    if type(_G.hooksecurefunc) == "function" and _G.C_VoiceChat and type(_G.C_VoiceChat.SpeakText) == "function" then
        speakTextHooked = true
        _G.hooksecurefunc(_G.C_VoiceChat, "SpeakText", function()
            if inOwnSpeakText then return end
            -- Track EVERY external SpeakText call (including silent/vol-0 telemetry)
            -- so ttsPending stays 1:1 FIFO-aligned with WoW's utterance ID events
            -- and telemetry completions never mis-claim or overlap companion speech.
            ttsPending[#ttsPending + 1] = {
                kind = "external",
                requested = nowMono(),
                done = false,
            }
            while #ttsPending > 64 do
                table.remove(ttsPending, 1)
            end
        end)
    end
end

local function claimUtterance(id)
    if type(id) ~= "number" then return nil end
    local existing = ttsById[id]
    if existing then return existing end
    local now = nowMono()
    forgetOldUtterances(now)
    -- Prune stale external TTS entries whose events never arrived before popping.
    while #ttsPending > 0 and ttsPending[1].kind == "external"
        and (now - (ttsPending[1].requested or 0)) > 8.0 do
        table.remove(ttsPending, 1)
    end
    local req = table.remove(ttsPending, 1)
    if not req then return nil end
    req.utteranceId = id
    req.claimed = now
    ttsById[id] = req
    return req
end

local function sanitizeSapiSpeechPayload(payload)
    if type(payload) ~= "string" or payload == "" then return payload end
    -- Prevent Wine's SAPI5 XML/SSML parser from truncating speech at '<', '>', or '&'.
    return (payload:gsub("&", " and "):gsub("[<>]", " "))
end

local function callNativeSpeakText(voiceId, payload, volume, queueIfBusy)
    if not (voiceId ~= nil and _G.C_VoiceChat and type(_G.C_VoiceChat.SpeakText) == "function") then
        return false
    end
    payload = sanitizeSapiSpeechPayload(payload)
    ensureSpeakTextHook()
    local vol = (type(volume) == "number") and volume or 100
    if vol <= 0 then return false end
    vol = clamp(math.floor(vol + 0.5), 1, 100)
    local enumTts = type(_G.Enum) == "table" and _G.Enum.VoiceTtsDestination or nil
    inOwnSpeakText = true
    local ok
    if type(enumTts) == "table" then
        -- Legacy clients with Enum.VoiceTtsDestination: SpeakText(voiceID, text, dest, rate, volume)
        local dest = queueIfBusy
            and (enumTts.QueuedLocalPlayback or 4)
            or (enumTts.LocalPlayback or 1)
        ok = (pcall(_G.C_VoiceChat.SpeakText, voiceId, payload, dest, 0, vol)) == true
    else
        -- Modern / Forever clients: SpeakText(voiceID, text, rate, volume [, overlap])
        ok = (pcall(_G.C_VoiceChat.SpeakText, voiceId, payload, 0, vol, true)) == true
    end
    inOwnSpeakText = false
    return ok
end

local function callNativeStopSpeaking()
    if _G.C_VoiceChat and type(_G.C_VoiceChat.StopSpeakingText) == "function" then
        local ok = pcall(_G.C_VoiceChat.StopSpeakingText)
        return ok == true
    end
    return false
end

local function hashSeed(seed)
    local s = string.lower(trim(tostring(seed or "")))
    local h = 5381
    for i = 1, #s do
        h = (h * 33 + string.byte(s, i)) % 2147483647
    end
    return h
end

local function resolveVoiceTag(race, sex, speaker)
    local normRace = nil
    if type(race) == "string" and race ~= "" then
        local key = string.lower(race):gsub("[%s_%-]+", "")
        normRace = VOICE_RACE_MAP[key]
    end
    local normGender = nil
    if sex == 2 or sex == "2" or (type(sex) == "string" and string.lower(sex) == "male") then
        normGender = "male"
    elseif sex == 3 or sex == "3" or (type(sex) == "string" and string.lower(sex) == "female") then
        normGender = "female"
    end
    if normRace and normGender then
        return "wow_" .. normRace .. "_" .. normGender
    end
    local h = hashSeed(speaker)
    if normRace then
        return "wow_" .. normRace .. ((h % 2 == 0) and "_male" or "_female")
    end
    return VOICE_FALLBACK_POOL[(h % #VOICE_FALLBACK_POOL) + 1]
end

function ns:HasNativeVoice()
    return getNativeVoiceId() ~= nil
end

local function fireSelect(evt)
    if type(bridge.onSelect) == "function" then
        pcall(bridge.onSelect, evt)
    end
end

local function fireVoiceControl(evt)
    if type(bridge.onVoiceControl) == "function" then
        pcall(bridge.onVoiceControl, evt)
    end
end

local function fireVoiceFinished(evt)
    if type(bridge.onVoiceFinished) == "function" then
        pcall(bridge.onVoiceFinished, evt)
    end
end

-- ---------------------------------------------------------------------------
-- Shared chat-top anchoring and stacking
-- ---------------------------------------------------------------------------

local companionFrame = nil
local companionOptionsFrame = nil
local voiceFrame = nil
local layoutQueued = false
local layoutDeferred = false
local hooksInstalled = { layoutChat = false, chatPanel = false, mapDrawer = false, worldMap = false, questDrawer = false, leftDrawers = {} }
local layoutCompanionDrawer
local layoutVoiceBar
local pumpVoiceQueue
local stopAllVoice
local stopDueChatSkip
local finishChatLine

local function getChatAnchor()
    local panel = ns.DarkSkin and ns.DarkSkin.chatPanel
    if panel then return panel end
    return _G.ChatFrame1
end

local function placeAboveTarget(frame, target, gapY)
    gapY = gapY or 0
    frame:SetClampedToScreen(false)
    if target and not isRestricted(target) then
        local fScale = frame:GetEffectiveScale()
        local tScale = target:GetEffectiveScale()
        local ratio = (fScale and fScale > 0 and tScale and tScale > 0) and (tScale / fScale) or 1
        local w = (target:GetWidth() or 350) * ratio
        if w < 220 then w = 350 end
        frame:SetWidth(w)
        frame:ClearAllPoints()
        frame:SetPoint("BOTTOMLEFT", target, "TOPLEFT", 0, gapY)
        return target, w
    end

    if target and ns.LayoutEditor and ns.LayoutEditor.Rect then
        local ok, rect = pcall(ns.LayoutEditor.Rect, ns.LayoutEditor, target)
        if ok and rect and rect.w and rect.w > 1 then
            local _, ph, ux, uy = ns.LayoutEditor:Metrics()
            local uiScale = _G.UIParent:GetEffectiveScale()
            local fScale = frame:GetEffectiveScale()
            local k = (fScale and fScale > 0 and uiScale and uiScale > 0) and (uiScale / fScale) or 1
            local w = math.max(220, rect.w / ux * k)
            frame:SetWidth(w)
            frame:ClearAllPoints()
            frame:SetPoint("BOTTOMLEFT", _G.UIParent, "BOTTOMLEFT", rect.x / ux * k, (ph - rect.y) / uy * k + gapY)
            layoutDeferred = true
            return nil, w
        end
    end

    local w = 350
    frame:SetWidth(w)
    frame:ClearAllPoints()
    frame:SetPoint("BOTTOMLEFT", _G.UIParent, "BOTTOMLEFT", 20, 220 + gapY)
    return nil, w
end

local function queueLayout()
    if layoutQueued then return end
    layoutQueued = true
    if _G.C_Timer and _G.C_Timer.After then
        _G.C_Timer.After(0, function()
            layoutQueued = false
            if companionFrame and companionFrame:IsShown() then
                layoutCompanionDrawer()
            end
            if voiceFrame and voiceFrame:IsShown() then
                layoutVoiceBar()
            end
        end)
    else
        layoutQueued = false
        if companionFrame and companionFrame:IsShown() then layoutCompanionDrawer() end
        if voiceFrame and voiceFrame:IsShown() then layoutVoiceBar() end
    end
end

local function queueSettledLayout()
    queueLayout()
    if _G.C_Timer and _G.C_Timer.After then
        _G.C_Timer.After(0.28, queueLayout)
    end
end

local function ensureChatHooks()
    local skin = ns.DarkSkin
    if skin then
        if not hooksInstalled.layoutChat and type(skin.LayoutChat) == "function" then
            hooksInstalled.layoutChat = true
            hooksecurefunc(skin, "LayoutChat", queueLayout)
        end
        if not hooksInstalled.chatPanel and skin.chatPanel then
            hooksInstalled.chatPanel = true
            skin.chatPanel:HookScript("OnSizeChanged", queueLayout)
        end
    end
    if not hooksInstalled.mapDrawer and ns.MapDrawer and type(ns.MapDrawer.Fit) == "function" then
        hooksInstalled.mapDrawer = true
        hooksecurefunc(ns.MapDrawer, "Fit", queueLayout)
        if type(ns.MapDrawer.Opened) == "function" then
            hooksecurefunc(ns.MapDrawer, "Opened", queueSettledLayout)
        end
    end
    if not hooksInstalled.worldMap and _G.WorldMapFrame and _G.WorldMapFrame.HookScript then
        hooksInstalled.worldMap = true
        _G.WorldMapFrame:HookScript("OnShow", queueSettledLayout)
        _G.WorldMapFrame:HookScript("OnHide", queueLayout)
    end
    if not hooksInstalled.questDrawer and ns.QuestDrawer and type(ns.QuestDrawer.Layout) == "function" then
        hooksInstalled.questDrawer = true
        hooksecurefunc(ns.QuestDrawer, "Layout", queueLayout)
    end
    local leftDrawerFrames = {
        _G.CharacterFrame,
        _G.ProfessionsFrame,
        _G.ProfessionsBookFrame,
        _G.TradeSkillFrame,
        _G.CraftFrame,
        _G.PlayerSpellsFrame,
        _G.SpellBookFrame,
        _G.SocialUIFrame,
        _G.LFGParentFrame,
    }
    for _, lf in ipairs(leftDrawerFrames) do
        if lf and not hooksInstalled.leftDrawers[lf] and lf.HookScript then
            hooksInstalled.leftDrawers[lf] = true
            lf:HookScript("OnShow", queueSettledLayout)
            lf:HookScript("OnHide", queueLayout)
            lf:HookScript("OnSizeChanged", queueLayout)
        end
    end
end

local function createMicroButton(parent, labelText, onClick, tooltipText)
    local btn = CreateFrame("Button", nil, parent)
    btn:SetSize(16, 15)
    btn:EnableMouse(true)
    btn:RegisterForClicks("LeftButtonUp")

    local bg = btn:CreateTexture(nil, "BACKGROUND")
    bg:SetColorTexture(0.03, 0.03, 0.03, 0.72)
    if ns.DarkSkin and ns.DarkSkin.SmallBox then
        local rim = ns.DarkSkin:SmallBox(btn)
        bg:ClearAllPoints()
        bg:SetAllPoints(rim)
    else
        bg:SetAllPoints(btn)
    end
    btn.bg = bg

    local hl = btn:CreateTexture(nil, "ARTWORK")
    hl:SetColorTexture(1, 0.78, 0.42, 0.14)
    hl:SetAllPoints(bg)
    hl:Hide()
    btn.hl = hl

    local lbl = btn:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    lbl:SetShadowColor(0, 0, 0, 1)
    lbl:SetShadowOffset(1, -1)
    lbl:SetPoint("CENTER", btn, "CENTER", 0, 0)
    lbl:SetText(labelText)
    btn.label = lbl

    btn:SetScript("OnEnter", function(self)
        self.hl:Show()
        if tooltipText and _G.GameTooltip then
            _G.GameTooltip:SetOwner(self, "ANCHOR_TOP")
            _G.GameTooltip:SetText(tooltipText, 1, 0.85, 0.55)
            _G.GameTooltip:Show()
        end
    end)
    btn:SetScript("OnLeave", function(self)
        self.hl:Hide()
        if _G.GameTooltip then _G.GameTooltip:Hide() end
    end)
    btn:SetScript("OnClick", onClick)
    return btn
end

-- Grouped helper table keeps CompanionDrawer.lua well under Lua 5.1's 200 file-local limit.
local M = {
    ICON_WAYPOINT = [[Interface\Icons\INV_Misc_Map_01]],
    ICON_RESEARCH = [[Interface\GossipFrame\AvailableQuestIcon]],
    ICON_CHAT     = [[Interface\Icons\INV_Misc_Note_01]],
    leftOptionLinks = {},
    cachedMapMetrics = nil,
    activeOptions = {},
    optionsListeners = {},
    hoverListeners = {},
    lastVoiceState = "idle",
    keepLootOnHide = false,
    keepAudioOnHide = false,
    _recallingSpeech = false,
    ESCAPE_PROXY_NAME = "SquanchOnCompanionSpeechEscapeProxy",
    escapeHost = nil,
    escapeProxy = nil,
    escapeProxyArmed = false,
    escapeProxySyncing = false,
    handlingEscapeStop = false,
    voiceDuck = {
        active = false,
        pausedAt = nil,
        pausedSpoken = false,
        spWrappedTable = nil,
        spOrigPump = nil,
        spHoldSet = false,
        watchdogToken = 0,
        lastNativeStopAt = 0,
        lastNativeStopWait = 0,
        retractingForTurn = false,
    },
}

function M.notifyOptionsListeners()
    for i = 1, #M.optionsListeners do
        pcall(M.optionsListeners[i], M.activeOptions)
    end
end

function M.notifyHoverListeners(idx, hovered)
    for i = 1, #M.hoverListeners do
        pcall(M.hoverListeners[i], idx, hovered)
    end
end

function M.syncDockStrata()
    local strata = (ns.CharacterDock and ns.CharacterDock.STRATA) or "DIALOG"
    local compLvl = (ns.CharacterDock and ns.CharacterDock.COMPANION_LEVEL) or 534
    local wingLvl = (ns.CharacterDock and ns.CharacterDock.RIGHT_WING_LEVEL) or 532
    if companionFrame then
        companionFrame:SetFrameStrata(strata)
        companionFrame:SetFrameLevel(compLvl)
        if companionFrame.portraitFrame then
            companionFrame.portraitFrame:SetFrameLevel(compLvl + 1)
            if companionFrame.portraitModel then
                companionFrame.portraitModel:SetFrameLevel(compLvl + 2)
                if companionFrame.portraitFrame.rim then
                    companionFrame.portraitFrame.rim:SetFrameLevel(compLvl + 4)
                end
            end
        end
    end
    if companionOptionsFrame then
        companionOptionsFrame:SetFrameStrata(strata)
        companionOptionsFrame:SetFrameLevel(wingLvl)
    end
end

function M.getOpenLeftDrawerAboveChat(chatTarget)
    local candidates = {
        _G.CharacterFrame,
        _G.ProfessionsFrame,
        _G.ProfessionsBookFrame,
        _G.TradeSkillFrame,
        _G.CraftFrame,
        _G.PlayerSpellsFrame,
        _G.SpellBookFrame,
        _G.SocialUIFrame,
        _G.LFGParentFrame,
    }
    local uiScale = (_G.UIParent and _G.UIParent.GetEffectiveScale and safeNum(_G.UIParent:GetEffectiveScale())) or 1
    if uiScale <= 0 then uiScale = 1 end
    local chatLeftUI, chatRightUI, chatTopUI = nil, nil, nil
    if chatTarget and not isRestricted(chatTarget) and chatTarget.GetLeft and chatTarget.GetRight and chatTarget.GetTop then
        local cScale = (chatTarget.GetEffectiveScale and safeNum(chatTarget:GetEffectiveScale())) or uiScale
        if cScale <= 0 then cScale = uiScale end
        local cl, cr, ct = safeNum(chatTarget:GetLeft()), safeNum(chatTarget:GetRight()), safeNum(chatTarget:GetTop())
        if cl and cr and ct then
            chatLeftUI = cl * cScale / uiScale
            chatRightUI = cr * cScale / uiScale
            chatTopUI = ct * cScale / uiScale
        end
    end
    local bestFrame, bestTopUI = nil, nil
    for _, f in ipairs(candidates) do
        if f and f.IsShown and f:IsShown() and f.GetTop and f.GetLeft and f.GetRight and f.GetBottom then
            local fScale = (f.GetEffectiveScale and safeNum(f:GetEffectiveScale())) or uiScale
            if fScale > 0 then
                local fl, fr, fb, ft = safeNum(f:GetLeft()), safeNum(f:GetRight()), safeNum(f:GetBottom()), safeNum(f:GetTop())
                if fl and fr and fb and ft and ft > fb + 20 then
                    local k = fScale / uiScale
                    local lUI, rUI, bUI, tUI = fl * k, fr * k, fb * k, ft * k
                    local overlapsX = (not chatLeftUI or not chatRightUI) or (lUI < chatRightUI - 20 and rUI > chatLeftUI + 20)
                    local aboveChat = (not chatTopUI) or (bUI >= chatTopUI - 40 and bUI <= chatTopUI + 120)
                    if overlapsX and aboveChat then
                        if not bestTopUI or tUI > bestTopUI then
                            bestFrame = f
                            bestTopUI = tUI
                        end
                    end
                end
            end
        end
    end
    if not bestFrame then
        return nil, nil, chatLeftUI, chatTopUI
    end
    -- Include visible titlePlate overhang so the compact strip clears any top badge cleanly.
    local topWithPlateUI = bestTopUI
    local plate = (ns.DarkSkin and ns.DarkSkin.titlePlates and ns.DarkSkin.titlePlates[bestFrame]) or bestFrame.titlePlate
    if not (plate and plate.IsShown and plate:IsShown() and (safeNum(plate:GetAlpha()) or 0) > 0.05) then
        local dockBar = ns.CharacterDock and type(ns.CharacterDock.GetBar) == "function" and ns.CharacterDock:GetBar()
        if dockBar and dockBar:IsShown() and dockBar.titlePlate and dockBar.titlePlate:IsShown() then
            plate = dockBar.titlePlate
        else
            plate = nil
        end
    end
    if plate and plate.GetTop then
        local pt = safeNum(plate:GetTop())
        local pScale = (plate.GetEffectiveScale and safeNum(plate:GetEffectiveScale())) or uiScale
        if pt and pScale > 0 then
            local plateTopUI = pt * pScale / uiScale
            if plateTopUI > topWithPlateUI and (plateTopUI - bestTopUI) <= 40 then
                topWithPlateUI = plateTopUI
            end
        end
    end
    return bestFrame, topWithPlateUI, chatLeftUI, chatTopUI
end

-- Exact left-side mirror of MapDrawer.lua:
--   reachH   = vertical span from Chat Box top up to the open Map's painted top rim
--              (aligned pixel-for-pixel with WorldMapFrame.BorderFrame's dialog border).
--   meetMapW = horizontal span from Chat Box right edge to the Map's left edge
--              so the options wing meets the Map with the exact same clean rim seam
--              as Squancher|Choices and Map|Quests (zero overlap, zero jump).
function M.resolveMirrorMetrics(chatFrame, frame)
    local uiParent = _G.UIParent
    local uiScale = (uiParent and uiParent.GetEffectiveScale and safeNum(uiParent:GetEffectiveScale())) or 1
    local fScale = (frame and frame.GetEffectiveScale and safeNum(frame:GetEffectiveScale())) or uiScale
    if uiScale <= 0 then uiScale = 1 end
    if fScale <= 0 then fScale = uiScale end
    local uiToFrame = uiScale / fScale

    local chatTopUI, chatRightUI = nil, nil
    if chatFrame and not isRestricted(chatFrame) then
        local cScale = (chatFrame.GetEffectiveScale and safeNum(chatFrame:GetEffectiveScale())) or uiScale
        local ct, cr = safeNum(chatFrame:GetTop()), safeNum(chatFrame:GetRight())
        if ct and cr then
            chatTopUI = ct * cScale / uiScale
            chatRightUI = cr * cScale / uiScale
        end
    end

    -- Align gold bevel centerlines directly across different panel scales:
    -- DarkSkin compact/dialog panels use edge=13, offset=5; the gold bevel runs
    -- from 4.5..9.0 inside the border frame (midpoint = 6.75 inside border,
    -- which is 1.75 local units inside the host frame).
    local targetTopUI, targetBotUI, mapLeftUI = nil, nil, nil
    local map = _G.WorldMapFrame
    local mapOwned = map ~= nil and ns.MapDrawer ~= nil and type(ns.MapDrawer.Owns) == "function" and ns.MapDrawer:Owns(map)
    local mapMaximized = map ~= nil and ((map.isMaximized == true) or (type(map.IsMaximized) == "function" and map:IsMaximized() == true))
    if map and mapOwned and map:IsShown() and not mapMaximized then
        local mapOwner = map.BorderFrame or map
        local mScale = (mapOwner.GetEffectiveScale and safeNum(mapOwner:GetEffectiveScale())) or uiScale
        local mapBorder = ns.DarkSkin and ns.DarkSkin.byFrame and ns.DarkSkin.byFrame[mapOwner] and ns.DarkSkin.byFrame[mapOwner].dialog
        local mbScale = (mapBorder and mapBorder.GetEffectiveScale and safeNum(mapBorder:GetEffectiveScale())) or mScale
        local mt, mb, ml = safeNum(mapOwner:GetTop()), safeNum(mapOwner:GetBottom()), safeNum(mapOwner:GetLeft())
        if mt and ml and mt > 0 and ml > 0 then
            local mapGoldTopUI = (mapBorder and safeNum(mapBorder:GetTop()))
                and ((mapBorder:GetTop() - 6.75) * mbScale / uiScale)
                or ((mt - 1.75) * mScale / uiScale)
            targetTopUI = mapGoldTopUI + (1.75 * fScale / uiScale)

            if mb and mb > 0 then
                local mapGoldBotUI = (mapBorder and safeNum(mapBorder:GetBottom()))
                    and ((mapBorder:GetBottom() + 6.75) * mbScale / uiScale)
                    or ((mb + 1.75) * mScale / uiScale)
                targetBotUI = mapGoldBotUI - (1.75 * fScale / uiScale)
            end

            -- Zero logical gap between Choices right edge and WorldMapFrame.BorderFrame
            -- left edge so their gold rims and corner diamonds fuse identically to
            -- Squancher|Choices and Map|Quests.
            mapLeftUI = ml * mScale / uiScale
            if not (ns.MapDrawer and ns.MapDrawer.finalHeight) then
                M.cachedMapMetrics = { topUI = targetTopUI, botUI = targetBotUI, leftUI = mapLeftUI }
            end
        end
    end

    if (not targetTopUI or not mapLeftUI) and M.cachedMapMetrics then
        targetTopUI = targetTopUI or M.cachedMapMetrics.topUI
        targetBotUI = targetBotUI or M.cachedMapMetrics.botUI
        mapLeftUI = mapLeftUI or M.cachedMapMetrics.leftUI
    end

    if not targetTopUI and _G.CharacterFrame and ns.LayoutWindows and type(ns.LayoutWindows.DrawerTop) == "function"
        and ns.LayoutEditor and type(ns.LayoutEditor.Metrics) == "function" then
        local okTop, topPx = pcall(ns.LayoutWindows.DrawerTop, ns.LayoutWindows, _G.CharacterFrame)
        local okM, _, ph, _, uy = pcall(ns.LayoutEditor.Metrics, ns.LayoutEditor)
        topPx, ph, uy = safeNum(topPx), safeNum(ph), safeNum(uy)
        if okTop and okM and topPx and ph and uy and uy > 0 then
            targetTopUI = (ph - topPx) / uy
        end
    end

    -- Fallback: if QuestDrawer is already shown and taller, mirror its top
    if not targetTopUI and ns.QuestDrawer and ns.QuestDrawer.frame and ns.QuestDrawer.frame:IsShown() then
        local qf = ns.QuestDrawer.frame
        local qt = safeNum(qf:GetTop())
        local qScale = (qf.GetEffectiveScale and safeNum(qf:GetEffectiveScale())) or uiScale
        if qt then targetTopUI = qt * qScale / uiScale end
    end

    if not mapLeftUI and ns.MinimapPanel and ns.MinimapPanel.frame and targetTopUI then
        local mp = ns.MinimapPanel.frame
        local ml, mr, mt = safeNum(mp:GetLeft()), safeNum(mp:GetRight()), safeNum(mp:GetTop())
        if ml and mr and mt then
            local mpScale = (mp.GetEffectiveScale and safeNum(mp:GetEffectiveScale())) or uiScale
            local mpLeftUI = ml * mpScale / uiScale
            local mpTopUI = mt * mpScale / uiScale
            local tall = math.max(120, targetTopUI - mpTopUI)
            -- Windowed WorldMapFrame (without quest log) uses fixed 702x535 aspect;
            -- ignore uninitialized/maximized GetSize() before first windowed open so
            -- Choices width never jumps when the player opens the Map.
            local mw, mh = 702, 535
            local mapScale = math.max(0.1, math.min((mpLeftUI - 12) / mw, tall / mh))
            mapLeftUI = mpLeftUI - (mw * mapScale)
        end
    end

    local reachH = nil
    if targetTopUI and chatTopUI and targetTopUI > chatTopUI + 90 then
        reachH = (targetTopUI - chatTopUI) * uiToFrame
    end

    local meetMapW = nil
    if mapLeftUI and chatRightUI then
        local gapUI = mapLeftUI - chatRightUI
        if gapUI >= 160 then
            meetMapW = gapUI * uiToFrame
        end
    end

    local mapBotOffsetF = 0
    if targetBotUI and chatTopUI then
        local diffF = (targetBotUI - chatTopUI) * uiToFrame
        if math.abs(diffF) <= 12 then
            mapBotOffsetF = diffF
        end
    end
    return reachH, meetMapW, mapBotOffsetF
end

-- ---------------------------------------------------------------------------
-- Waypoint helper (uses SquanchOn:SetWaypoint, falls back to native C_Map)
-- ---------------------------------------------------------------------------

local fallbackZoneCache = nil

local function resolveFallbackMap(zoneOrId)
    local mapApi = _G.C_Map
    if not mapApi then return nil end
    if not zoneOrId or zoneOrId == "" then
        return mapApi.GetBestMapForUnit and mapApi.GetBestMapForUnit("player") or nil
    end
    local num = tonumber(zoneOrId)
    if num and num > 0 then return num end
    if not fallbackZoneCache then
        fallbackZoneCache = {}
        if mapApi.GetMapChildrenInfo then
            local ok, children = pcall(mapApi.GetMapChildrenInfo, 947, nil, true)
            if ok and type(children) == "table" then
                for _, info in ipairs(children) do
                    if info and info.mapID and info.name and info.name ~= "" then
                        local k = string.lower(info.name)
                        local existing = fallbackZoneCache[k]
                        if not existing or (info.mapType == 3 and existing.mapType ~= 3) then
                            fallbackZoneCache[k] = { mapID = info.mapID, mapType = info.mapType }
                        end
                    end
                end
            end
        end
    end
    local needle = string.lower(trim(tostring(zoneOrId)))
    local exact = fallbackZoneCache[needle]
    if exact then return exact.mapID end
    for k, entry in pairs(fallbackZoneCache) do
        if string.find(k, needle, 1, true) then return entry.mapID end
    end
    return nil
end

local function applyWaypoint(wp, fallbackLabel)
    if type(wp) ~= "table" then return false end
    local mapId = wp.uiMapId or wp.uiMapID or wp.mapId or wp.mapID
    local zone = wp.zone
    local x, y = tonumber(wp.x), tonumber(wp.y)
    if not (x and y) then return false end
    local label = wp.label or fallbackLabel

    local mapApi = _G.C_Map
    local zoneStr = (type(zone) == "string") and trim(zone) or ""
    local validMapId = tonumber(mapId)
    if not (validMapId and validMapId > 0) then validMapId = nil end

    local function isPinnableMap(id)
        if not (id and id > 0) then return false end
        if mapApi and mapApi.GetMapInfo and not mapApi.GetMapInfo(id) then return false end
        if mapApi and mapApi.CanSetUserWaypointOnMap and not mapApi.CanSetUserWaypointOnMap(id) then
            return false
        end
        return true
    end

    local trustMapId = validMapId ~= nil and isPinnableMap(validMapId)

    if type(ns.SetWaypoint) == "function" then
        if trustMapId then
            local ok, res = pcall(ns.SetWaypoint, ns, validMapId, x, y, label)
            if ok and res ~= false then return true end
        end
        if not trustMapId and zoneStr ~= "" then
            local zoneMapId = resolveFallbackMap(zoneStr)
            if zoneMapId and isPinnableMap(zoneMapId) then
                local ok, res = pcall(ns.SetWaypoint, ns, zoneMapId, x, y, label)
                if ok and res ~= false then return true end
            elseif not validMapId then
                local ok, res = pcall(ns.SetWaypoint, ns, zoneStr, x, y, label)
                if ok and res ~= false then return true end
            end
        end
        if not trustMapId then
            local ok, res = pcall(ns.SetWaypoint, ns, nil, x, y, label)
            if ok and res ~= false then return true end
        end
    end

    local pointApi = _G.UiMapPoint
    if not (mapApi and pointApi and mapApi.SetUserWaypoint and pointApi.CreateFromCoordinates) then
        return false
    end
    local resolved = trustMapId and validMapId or nil
    if not resolved and zoneStr ~= "" then
        local candidate = resolveFallbackMap(zoneStr)
        if isPinnableMap(candidate) then resolved = candidate end
    end
    if not resolved then
        local candidate = resolveFallbackMap(nil)
        if isPinnableMap(candidate) then resolved = candidate end
    end
    if not isPinnableMap(resolved) then return false end
    local nx, ny = x, y
    if nx > 1.0 or ny > 1.0 then nx, ny = nx / 100.0, ny / 100.0 end
    nx = clamp(nx, 0.001, 0.999)
    ny = clamp(ny, 0.001, 0.999)
    local function clearSuperTrack(st)
        if not st then return end
        if st.ClearAllSuperTracked then
            pcall(st.ClearAllSuperTracked)
        elseif st.SetSuperTrackedQuestID then
            pcall(st.SetSuperTrackedQuestID, 0)
        end
    end
    local st = _G.C_SuperTrack
    ns._waypointSerial = (ns._waypointSerial or 0) + 1
    local serial = ns._waypointSerial
    ns._lastWaypointSetAt = (_G.GetTime and _G.GetTime()) or 0
    local ok = pcall(function()
        local point = pointApi.CreateFromCoordinates(resolved, nx, ny)
        clearSuperTrack(st)
        mapApi.SetUserWaypoint(point)
        if st and st.SetSuperTrackedUserWaypoint then
            st.SetSuperTrackedUserWaypoint(true)
        end
        if type(ns.NotifyUserWaypointChanged) == "function" then
            ns:NotifyUserWaypointChanged(point, true)
        end
    end)
    if ok then
        if ns.HordeReticle and ns.HordeReticle.Refresh and ns.HordeReticle.initialized then
            ns.HordeReticle:Refresh()
        end
        if _G.C_Timer and _G.C_Timer.After then
            local function reassertSuperTrack()
                if serial ~= ns._waypointSerial then return end
                local curMap = _G.C_Map
                local curSt = _G.C_SuperTrack
                if curMap and curMap.HasUserWaypoint and curMap.HasUserWaypoint()
                    and curSt and curSt.IsSuperTrackingUserWaypoint and not curSt.IsSuperTrackingUserWaypoint() then
                    pcall(function()
                        clearSuperTrack(curSt)
                        if curSt.SetSuperTrackedUserWaypoint then
                            curSt.SetSuperTrackedUserWaypoint(true)
                        end
                    end)
                    if ns.HordeReticle and ns.HordeReticle.Refresh and ns.HordeReticle.initialized then
                        ns.HordeReticle:Refresh()
                    end
                end
            end
            _G.C_Timer.After(0, reassertSuperTrack)
            _G.C_Timer.After(0.15, reassertSuperTrack)
        end
        if _G.DEFAULT_CHAT_FRAME and _G.DEFAULT_CHAT_FRAME.AddMessage then
            local cleanLabel = (type(label) == "string") and trim(label) or ""
            local displayLabel = (cleanLabel ~= "") and cleanLabel or "Waypoint"
            _G.DEFAULT_CHAT_FRAME:AddMessage(string.format("|cffd4af37SquanchOn:|r Waypoint set: %s (%.1f, %.1f)", displayLabel, nx * 100, ny * 100))
        end
    end
    return ok
end
M.applyWaypoint = applyWaypoint

-- ---------------------------------------------------------------------------
-- Component A: SquancherCompanionDrawer
-- ---------------------------------------------------------------------------

local currentSpec = nil
local lastSpec = nil
local promptLockUntil = 0
local optionCards = {}
local suppressOnShowRefresh = false

M._SPILL_KEYS = {
    "detail", "summary", "waypoint", "options", "query",
    "zone", "kind", "label", "prompt", "tag", "chat", "ui_map_id",
}

function M.sanitizeDisplayText(raw)
    if type(raw) ~= "string" then return "" end
    local s = raw:gsub("\r\n", "\n"):gsub("\r", "\n")
    -- Truncate accidental model JSON/code/HTML/delimiter spills such as
    -- "}},{detail:", "</td>,query:", or "<|...|>".
    local spill = s:find("}%s*,?%s*{")
        or s:find("}%s*%]%s*,?%s*[%w_]+%s*:")
        or s:find("{{")
        or s:find("}}")
        or s:find("<%|")
        or s:find("</%a[^>]*>")
        or s:find("<%a[^>]*>")
    local low = s:lower()
    for _, key in ipairs(M._SPILL_KEYS) do
        local pos = low:find("^" .. key .. "%s*:") or low:find("[%s,%[{<>]" .. key .. "%s*:")
        if pos and (not spill or pos < spill) then
            spill = pos
        end
    end
    if spill then
        s = s:sub(1, spill - 1)
    end
    s = s:gsub("^[%s{}%[%],;:\"<>']+", ""):gsub("[%s{}%[%],;:\"<>']+$", "")
    local wordChars = 0
    for _ in s:gmatch("[%w]") do wordChars = wordChars + 1 end
    if wordChars < 2 then return "" end
    return s
end

function M.optionKindOf(opt)
    if type(opt) ~= "table" then return "prompt" end
    local k = trim(tostring(opt.kind or "")):lower()
    if k == "waypoint" or k == "prompt" or k == "chat" then return k end
    if type(opt.waypoint) == "table" then return "waypoint" end
    if opt.chat ~= nil then return "chat" end
    return "prompt"
end

M.ITEM_QUALITY_COLORS = {
    [0] = "|cff9d9d9d", -- Poor
    [1] = "|cffffffff", -- Common
    [2] = "|cff1eff00", -- Uncommon
    [3] = "|cff0070dd", -- Rare
    [4] = "|cffa335ee", -- Epic
    [5] = "|cffff8000", -- Legendary
    [6] = "|cffe6cc80", -- Artifact
}

function M.itemQualityColor(quality)
    local q = tonumber(quality)
    if q and M.ITEM_QUALITY_COLORS[q] then
        return M.ITEM_QUALITY_COLORS[q]
    end
    return "|cff1eff00"
end

function M.requestItemData(itemId)
    local id = tonumber(itemId)
    if not id or id <= 0 then return end
    if _G.C_Item and type(_G.C_Item.RequestLoadItemDataByID) == "function" then
        pcall(_G.C_Item.RequestLoadItemDataByID, id)
    end
end

function M.getItemIconTexture(itemId)
    local id = tonumber(itemId)
    if not id or id <= 0 then return nil end
    if _G.C_Item and type(_G.C_Item.GetItemIconByID) == "function" then
        local ok, tex = pcall(_G.C_Item.GetItemIconByID, id)
        if ok and tex and tex ~= 0 then return tex end
    end
    if type(_G.GetItemIcon) == "function" then
        local ok, tex = pcall(_G.GetItemIcon, id)
        if ok and tex and tex ~= 0 then return tex end
    end
    return nil
end

function M.formatWowItemLink(itemId, itemName, quality)
    local id = tonumber(itemId)
    if not id or id <= 0 then return nil end
    M.requestItemData(id)
    local getInfo = (_G.C_Item and _G.C_Item.GetItemInfo) or _G.GetItemInfo
    if type(getInfo) == "function" then
        local ok, _, link = pcall(getInfo, id)
        if ok and type(link) == "string" and link ~= "" then
            return link
        end
    end
    local cleanName = M.sanitizeDisplayText(tostring(itemName or ""))
    if cleanName == "" then
        cleanName = "Item #" .. tostring(id)
    end
    return M.itemQualityColor(quality) .. "|Hitem:" .. tostring(id) .. "::::::::|h[" .. cleanName .. "]|h|r"
end

function M.showOptionItemTooltip(owner, opt)
    if not owner or type(opt) ~= "table" or not _G.GameTooltip then return end
    local id = tonumber(opt.itemId or opt.item_id)
    if not id or id <= 0 then return end
    M.requestItemData(id)
    pcall(function()
        _G.GameTooltip:SetOwner(owner, "ANCHOR_RIGHT", 8, 0)
        if type(_G.GameTooltip.SetItemByID) == "function" then
            _G.GameTooltip:SetItemByID(id)
        else
            _G.GameTooltip:SetHyperlink("item:" .. tostring(id))
        end
        _G.GameTooltip:AddLine(" ", 1, 1, 1)
        _G.GameTooltip:AddLine("Shift-click to link in chat", 0.65, 0.85, 1.0)
        _G.GameTooltip:Show()
    end)
end

function M.hideOptionItemTooltip(owner)
    if _G.GameTooltip and (not owner or _G.GameTooltip:IsOwned(owner)) then
        _G.GameTooltip:Hide()
    end
end

function M.tryShiftClickItemLink(opt)
    if type(opt) ~= "table" then return false end
    if not (_G.IsModifiedClick and _G.IsModifiedClick("CHATLINK")) then return false end
    local id = tonumber(opt.itemId or opt.item_id)
    if not id or id <= 0 then return false end
    local link = M.formatWowItemLink(id, opt.itemName or opt.item_name or opt.label, opt.itemQuality or opt.item_quality)
    if not link then return false end
    if type(_G.ChatEdit_InsertLink) == "function" and _G.ChatEdit_InsertLink(link) then
        return true
    end
    if _G.DEFAULT_CHAT_FRAME and _G.DEFAULT_CHAT_FRAME.AddMessage then
        _G.DEFAULT_CHAT_FRAME:AddMessage("|cffe6c260[Squancher]:|r " .. link)
    end
    return true
end

function M.collectChatItemCandidates(spec)
    local candidates = {}
    local seen = {}
    local function addCand(id, name, quality, explicitLink, recommended)
        local nid = tonumber(id)
        local nm = trim(tostring(name or ""))
        if not nid or nid <= 0 or #nm < 4 then return end
        local key = string.lower(nm)
        if seen[key] then
            if recommended then seen[key].recommended = true end
            return
        end
        local link = (type(explicitLink) == "string" and explicitLink ~= "") and explicitLink
            or M.formatWowItemLink(nid, nm, quality)
        if not link then return end
        local entry = {
            id = nid,
            name = nm,
            lower = key,
            link = link,
            recommended = recommended == true,
        }
        seen[key] = entry
        candidates[#candidates + 1] = entry
    end

    if type(spec) == "table" then
        if type(spec.items) == "table" then
            for _, it in ipairs(spec.items) do
                if type(it) == "table" then
                    addCand(it.id or it.itemId, it.name or it.itemName, it.quality or it.itemQuality, nil, it.recommended == true)
                end
            end
        end
        if type(spec.options) == "table" then
            for _, opt in ipairs(spec.options) do
                if type(opt) == "table" and (opt.itemId or opt.item_id) then
                    addCand(
                        opt.itemId or opt.item_id,
                        opt.itemName or opt.item_name or opt.label,
                        opt.itemQuality or opt.item_quality,
                        nil,
                        true
                    )
                end
            end
        end
    end

    -- Also index equipped items and bags so mentioning current gear produces real links too.
    if type(_G.GetInventoryItemLink) == "function" then
        for slot = 1, 19 do
            local ok, link = pcall(_G.GetInventoryItemLink, "player", slot)
            if ok and type(link) == "string" and link ~= "" then
                local idStr, nm = link:match("|Hitem:(%d+):.-|h%[(.-)%]|h")
                if idStr and nm then addCand(tonumber(idStr), nm, nil, link, false) end
            end
        end
    end
    local getBagSlots = (_G.C_Container and _G.C_Container.GetContainerNumSlots) or _G.GetContainerNumSlots
    local getBagLink = (_G.C_Container and _G.C_Container.GetContainerItemLink) or _G.GetContainerItemLink
    if type(getBagSlots) == "function" and type(getBagLink) == "function" then
        for bag = 0, 4 do
            local okN, nSlots = pcall(getBagSlots, bag)
            if okN and type(nSlots) == "number" and nSlots > 0 then
                for slot = 1, math.min(nSlots, 36) do
                    local okL, link = pcall(getBagLink, bag, slot)
                    if okL and type(link) == "string" and link ~= "" then
                        local idStr, nm = link:match("|Hitem:(%d+):.-|h%[(.-)%]|h")
                        if idStr and nm then addCand(tonumber(idStr), nm, nil, link, false) end
                    end
                end
            end
        end
    end

    table.sort(candidates, function(a, b) return #a.name > #b.name end)
    return candidates
end

function M.linkifyChatText(text, spec)
    if type(text) ~= "string" or text == "" then return text, nil end
    local candidates = M.collectChatItemCandidates(spec)
    if #candidates == 0 then return text, nil end

    -- Replace matches using unique sentinels first so earlier hyperlinks cannot be re-matched.
    local out = text
    local tokens = {}
    local linkedIds = {}

    local function isWordChar(ch)
        return ch ~= nil and ch ~= "" and ch:match("[%w]") ~= nil
    end

    for _, cand in ipairs(candidates) do
        local needle = cand.lower
        local lowerOut = string.lower(out)
        local pos = 1
        while true do
            local s, e = string.find(lowerOut, needle, pos, true)
            if not s then break end
            local beforeCh = s > 1 and out:sub(s - 1, s - 1) or ""
            local afterCh = e < #out and out:sub(e + 1, e + 1) or ""
            -- Expand across optional surrounding brackets [Item Name]
            local repStart, repEnd = s, e
            if beforeCh == "[" and afterCh == "]" then
                repStart, repEnd = s - 1, e + 1
                beforeCh = repStart > 1 and out:sub(repStart - 1, repStart - 1) or ""
                afterCh = repEnd < #out and out:sub(repEnd + 1, repEnd + 1) or ""
            end
            if not isWordChar(beforeCh) and not isWordChar(afterCh) then
                local tokIdx = #tokens + 1
                local tok = "\001ITEMTOK" .. tostring(tokIdx) .. "\002"
                tokens[tokIdx] = cand.link
                linkedIds[cand.id] = true
                out = out:sub(1, repStart - 1) .. tok .. out:sub(repEnd + 1)
                lowerOut = string.lower(out)
                pos = repStart + #tok
            else
                pos = e + 1
            end
        end
    end

    for i = 1, #tokens do
        local tok = "\001ITEMTOK" .. tostring(i) .. "\002"
        local s, e = string.find(out, tok, 1, true)
        if s then
            out = out:sub(1, s - 1) .. tokens[i] .. out:sub(e + 1)
        end
    end

    -- If recommended gear items weren't all mentioned verbatim in the short spoken line,
    -- provide a crisp companion link bar line right underneath in chat.
    local extraLinks = {}
    local seenExtra = {}
    for _, cand in ipairs(candidates) do
        if cand.recommended and not linkedIds[cand.id] and not seenExtra[cand.id] then
            seenExtra[cand.id] = true
            extraLinks[#extraLinks + 1] = cand.link
            if #extraLinks >= 4 then break end
        end
    end
    local extraLine = (#extraLinks > 0) and ("Gear links: " .. table.concat(extraLinks, " · ")) or nil
    return out, extraLine
end

function M.wowLinkStyleForOption(opt)
    local itemId = type(opt) == "table" and tonumber(opt.itemId or opt.item_id) or nil
    if itemId and itemId > 0 then
        M.requestItemData(itemId)
        local qColor = M.itemQualityColor(opt.itemQuality or opt.item_quality)
        local itemIcon = M.getItemIconTexture(itemId)
        local kind = M.optionKindOf(opt)
        local fallbackIcon = (kind == "waypoint") and M.ICON_WAYPOINT or M.ICON_RESEARCH
        local fallbackTag = (kind == "waypoint") and "Gear · Pin" or "Gear"
        return qColor, itemIcon or fallbackIcon, fallbackTag
    end
    local esp = ns.DarkSkin and ns.DarkSkin.isStudio
    local kind = M.optionKindOf(opt)
    if kind == "waypoint" then
        return esp and "|cffe8be62" or "|cffffd100", M.ICON_WAYPOINT, "Waypoint"
    elseif kind == "chat" then
        return esp and "|cff9cd688" or "|cff7cff8c", M.ICON_CHAT, "Say"
    end
    return esp and "|cffe8c170" or "|cff71d5ff", M.ICON_RESEARCH, "Ask"
end

function M.formatWaypointMeta(wp)
    if type(wp) ~= "table" then return "" end
    local zone = M.sanitizeDisplayText(tostring(wp.zone or ""))
    local x, y = tonumber(wp.x), tonumber(wp.y)
    local coords = (x and y) and string.format("%.1f, %.1f", x, y) or ""
    if zone ~= "" and coords ~= "" then
        return zone .. "  ·  " .. coords
    elseif zone ~= "" then
        return zone
    elseif coords ~= "" then
        return coords
    end
    return ""
end

function M.highlightCaseInsensitive(text, needle, replacement)
    if type(text) ~= "string" or type(needle) ~= "string" or #needle < 3 then return text end
    local lowerText = string.lower(text)
    local lowerNeedle = string.lower(needle)
    local s, e = string.find(lowerText, lowerNeedle, 1, true)
    if not s then return text end
    local before = text:sub(1, s - 1)
    if before:sub(-1) == "[" then return text end
    return before .. replacement .. text:sub(e + 1)
end

-- Split prose sentences cleanly into Reddit-style double-spaced paragraphs (\n\n)
-- while preserving decimals (54.0), abbreviations (Lv., Mr., Dr., St.), and ellipses.
function M.redditSpaceProse(line)
    if type(line) ~= "string" or #line < 24 then return line end
    -- Protect common abbreviations and ellipses before splitting sentence boundaries
    local protected = line
        :gsub("%.%.%.", "\003ELLIPSIS\004")
        :gsub("([Ll][Vv])%.", "%1\003DOT\004")
        :gsub("([Mm][Rr][Ss]?)%.", "%1\003DOT\004")
        :gsub("([Dd][Rr])%.", "%1\003DOT\004")
        :gsub("([Ss][Tt])%.", "%1\003DOT\004")
        :gsub("([Vv][Ss])%.", "%1\003DOT\004")
        :gsub("([Ee]%.?[Gg])%.", "%1\003DOT\004")
        :gsub("([Ii]%.?[Ee])%.", "%1\003DOT\004")
    -- Break after sentence-ending punctuation (. ! ?) followed by spaces and a new sentence start
    local spaced = protected:gsub("([%.!%?][\"']?)%s+([\"'%(%[]?[A-Z])", "%1\n\n%2")
    spaced = spaced:gsub("\003ELLIPSIS\004", "..."):gsub("\003DOT\004", ".")
    return spaced
end

-- Convert Squancher's prose/markdown into rich dark-fantasy Warcraft text
-- with authentic WoW bracketed link aesthetics matching the right-hand options.
function M.formatCompanionMarkdown(rawText, options, compact)
    local cleaned = M.sanitizeDisplayText(rawText)
    if cleaned == "" then return "" end

    local lines = {}
    for line in (cleaned .. "\n"):gmatch("([^\n]*)\n") do
        local t = trim(line)
        if t == "" then
            if not compact and #lines > 0 and lines[#lines] ~= "" then
                lines[#lines + 1] = ""
            end
        else
            local h = t:match("^#+%s+(.+)$")
            if h then
                t = "|cffffd100" .. h .. "|r"
            else
                local bullet = t:match("^[%-%*]%s+(.+)$")
                if bullet then
                    t = "|TInterface\\COMMON\\Indicator-Yellow:9:9:0:0|t " .. bullet
                elseif not compact then
                    t = M.redditSpaceProse(t)
                end
            end
            t = t:gsub("%*%*(.-)%*%*", "|cffffd873%1|r")
            t = t:gsub("%*([^%*]+)%*", "|cffe8d5ad%1|r")
            t = t:gsub("`([^`]+)`", "|cff71d5ff%1|r")
            local coordCol = (ns.DarkSkin and ns.DarkSkin.isStudio) and "|cffdfc07a" or "|cff70d6ff"
            t = t:gsub("%((%d+%.?%d*,%s*%d+%.?%d*)%)", coordCol .. "(%1)|r")
            if not compact and #lines > 0 and lines[#lines] ~= "" then
                lines[#lines + 1] = ""
            end
            lines[#lines + 1] = t
        end
    end
    while #lines > 0 and lines[#lines] == "" do
        table.remove(lines)
    end
    local out = table.concat(lines, "\n")

    if type(options) == "table" then
        for i = 1, MAX_OPTIONS do
            local opt = options[i]
            if type(opt) == "table" then
                local label = M.sanitizeDisplayText(tostring(opt.label or ""))
                local color = M.wowLinkStyleForOption(opt)
                if #label >= 4 then
                    local linked = color .. "[" .. label .. "]|r"
                    local nextOut = M.highlightCaseInsensitive(out, label, linked)
                    if nextOut == out and type(opt.waypoint) == "table" then
                        local zone = M.sanitizeDisplayText(tostring(opt.waypoint.zone or ""))
                        if #zone >= 4 then
                            local zoneCol = (ns.DarkSkin and ns.DarkSkin.isStudio) and "|cffdfc07a" or "|cff70d6ff"
                            nextOut = M.highlightCaseInsensitive(out, zone, zoneCol .. "[" .. zone .. "]|r")
                        end
                    end
                    out = nextOut
                end
            end
        end
    end
    return out
end

function M.tintSmallBorder(rim, active)
    if not rim then return end
    local textures = rim.unitInnerTextures
    if type(textures) ~= "table" then return end
    if active then
        local r, g, b = rimRGB()
        for _, tex in pairs(textures) do
            if tex and tex.SetVertexColor then
                tex:SetVertexColor(clamp(r * 1.15, 0, 1), clamp(g * 1.12, 0, 1), clamp(b * 1.05, 0, 1), 1)
            end
        end
    else
        local ic = ns.DarkSkin and ns.DarkSkin.innerBorderColor
        local ir, ig, ib = (ic and ic[1]) or 0.85, (ic and ic[2]) or 0.66, (ic and ic[3]) or 0.38
        for _, tex in pairs(textures) do
            if tex and tex.SetVertexColor then
                tex:SetVertexColor(ir, ig, ib, 1)
            end
        end
    end
end

function M.setOptionHoverPair(idx, hovered, fromExternal)
    local card = optionCards[idx]
    if card then
        if card.hover then
            if hovered then card.hover:Show() else card.hover:Hide() end
        end
        M.tintSmallBorder(card.rim, hovered)
        M.tintSmallBorder(card.iconBox and card.iconBox.rim, hovered)
        M.tintSmallBorder(card.tagFrame and card.tagFrame.rim, hovered)
    end
    local linkRow = M.leftOptionLinks[idx]
    if linkRow then
        if linkRow.hover then
            if hovered then linkRow.hover:Show() else linkRow.hover:Hide() end
        end
        M.tintSmallBorder(linkRow.rim, hovered)
    end
    if not fromExternal then
        M.notifyHoverListeners(idx, hovered == true)
    end
end

local companionSpeech = {
    active = false,
    nativeBound = false,
    awaitingNativeStart = false,
    awaitingSegmentStart = false,
    nativeStartDeadline = 0,
    estimatedDuration = 0,
    speakStartAt = 0,
    speakEndAt = 0,
    nextTalkAt = 0,
    elapsed = 0,
    waveAlpha = 0,
    autoHide = false,
    lingerElapsed = 0,
    fadeElapsed = 0,
    mouseOver = false,
    segments = nil,
    segmentIndex = 0,
    voiceId = nil,
    voiceTag = nil,
    volume = 100,
    panelId = nil,
    wantFollowUp = false,
    activeReq = nil,
    onsetAnimId = nil,
    talkAnimId = nil,
    onsetPlayed = false,
    currentAnimId = ANIM_IDLE,
    lastModelAlpha = 1,
    openFadeElapsed = 0,
    openFadeHold = 0,
    openFadeDur = 0,
}

function ns:IsNativeVoiceSpeaking()
    if activeTtsReq ~= nil and not activeTtsReq.done then
        return true
    end
    return companionSpeech.awaitingNativeStart == true
        or companionSpeech.awaitingSegmentStart == true
        or (companionSpeech.nativeBound == true and companionSpeech.active == true)
end

function ns:IsNativeVoicePending()
    return #ttsPending > 0
        or companionSpeech.awaitingNativeStart == true
        or companionSpeech.awaitingSegmentStart == true
end

local function defaultTagForKind(kind)
    if kind == "waypoint" then return "Waypoint"
    elseif kind == "prompt" then return "Ask"
    elseif kind == "chat" then return "Say"
    end
    return nil
end

local function normalizePortraitUnit(unit)
    local u = trim(tostring(unit or ""))
    if u == "" then return "player" end
    return u
end

local function setModelAlpha(alpha)
    local a = clamp(safeNum(alpha) or 1, 0, 1)
    companionSpeech.lastModelAlpha = a
    local model = companionFrame and companionFrame.portraitModel
    if model and model.SetModelAlpha then
        pcall(model.SetModelAlpha, model, a)
    end
end

local function applyPortraitAnimation(useOnset)
    local model = companionFrame and companionFrame.portraitModel
    if not (model and model.SetAnimation) then return end
    local anim = ANIM_IDLE
    if companionSpeech.active then
        if useOnset and not companionSpeech.onsetPlayed and companionSpeech.onsetAnimId then
            companionSpeech.onsetPlayed = true
            anim = companionSpeech.onsetAnimId
        else
            anim = companionSpeech.talkAnimId or ANIM_TALK
        end
    end
    companionSpeech.currentAnimId = anim
    pcall(model.SetAnimation, model, anim)
end

function M.applyPortraitCamera(model)
    if not model then return end
    if model.SetPortraitZoom then pcall(model.SetPortraitZoom, model, 1) end
    if model.SetModelScale then pcall(model.SetModelScale, model, 1) end
    if model.SetCamDistanceScale then pcall(model.SetCamDistanceScale, model, 1.2) end
    if model.SetPosition then pcall(model.SetPosition, model, 0, 0, 0) end
    if model.SetViewTranslation then pcall(model.SetViewTranslation, model, 0, 0) end
    if model.SetRotation then pcall(model.SetRotation, model, 0) end
    if model.SetPaused then pcall(model.SetPaused, model, false) end
end

function M.updateCompanionProgressBar(frame, prog, visible)
    if not (frame and frame.progressTrack and frame.progressBar) then return end
    if not visible then
        frame.progressTrack:Hide()
        frame.progressBar:Hide()
        frame.progressBar:SetWidth(1)
        return
    end
    frame.progressTrack:Show()
    frame.progressBar:Show()
    local trackW = frame.progressTrack:GetWidth() or 0
    if trackW <= 1 and frame.GetWidth then
        trackW = math.max(1, (frame:GetWidth() or 350) - 4)
    end
    frame.progressBar:SetWidth(math.max(1, trackW * clamp(prog or 0, 0, 1)))
end

local function refreshPortraitModel(unit)
    if not (companionFrame and companionFrame.portraitModel) then return end
    local model = companionFrame.portraitModel
    local u = normalizePortraitUnit(unit or (currentSpec and currentSpec.portraitUnit) or companionFrame.portraitUnit)
    companionFrame.portraitUnit = u
    companionFrame.portraitInitialized = true

    if model.ClearModel then pcall(model.ClearModel, model) end
    if model.SetUnit then pcall(model.SetUnit, model, u) end
    M.applyPortraitCamera(model)
    applyPortraitAnimation(true)
end

local function styleHeaderDivider(divider, rimR, rimG, rimB)
    if not divider then return end
    if _G.CreateColor and divider.left and divider.right and divider.left.SetGradient then
        local clear = _G.CreateColor(rimR, rimG, rimB, 0)
        local gold = _G.CreateColor(rimR, rimG, rimB, 0.55)
        local ok1 = pcall(divider.left.SetGradient, divider.left, "HORIZONTAL", clear, gold)
        local ok2 = pcall(divider.right.SetGradient, divider.right, "HORIZONTAL", gold, clear)
        if ok1 and ok2 then return end
    end
    if divider.left and divider.left.SetColorTexture then
        divider.left:SetColorTexture(rimR, rimG, rimB, 0.40)
    end
    if divider.right and divider.right.SetColorTexture then
        divider.right:SetColorTexture(rimR, rimG, rimB, 0.40)
    end
end

local onCompanionUpdate
local startCompanionRetract

local origSetCompanionVoiceState = ns.SetCompanionVoiceState
function ns:SetCompanionVoiceState(state, ttl, immediate)
    local norm = string.lower(trim(tostring(state or "idle")))
    M.lastVoiceState = norm
    if (norm == "thinking" or norm == "listening")
        and companionFrame and companionFrame:IsShown()
        and not companionSpeech.active
        and not companionSpeech.awaitingNativeStart
        and not companionSpeech.closing then
        local elapsedSinceDone = nowMono() - (companionSpeech.completedAt or 0)
        local optionsOpen = (companionOptionsFrame ~= nil and companionOptionsFrame:IsShown())
            or (ns.CompanionLootDrawer ~= nil and ns.CompanionLootDrawer:IsShown())
        -- On thinking (user finished speaking a new request/choice), always clear the
        -- previous completed comment/choices so stale text doesn't linger while thinking.
        -- On listening, clear any completed comment unless it just opened follow-up (<0.5s)
        -- or active Choices are still within the follow-up answer window.
        if norm == "thinking"
            or (not optionsOpen and elapsedSinceDone > 0.5)
            or (optionsOpen and elapsedSinceDone > 20.5) then
            M.voiceDuck.retractingForTurn = true
            startCompanionRetract(companionFrame)
        end
    end
    if norm == "listening" or norm == "thinking" then
        if M.pauseVoicesForCompanion then
            M.pauseVoicesForCompanion({ watchdogSec = 25.0 })
        end
    elseif norm == "idle" or norm == "answered" then
        promptLockUntil = 0
        if companionFrame and companionFrame.thinking then
            companionFrame.thinking = false
            for i = 1, MAX_OPTIONS do
                if optionCards[i] then optionCards[i]:SetAlpha(1) end
            end
        end
        local speechActive = (companionSpeech.active == true)
            or (companionSpeech.awaitingNativeStart == true)
            or (companionSpeech.awaitingSegmentStart == true)
            or (activeTtsReq ~= nil and not activeTtsReq.done and activeTtsReq.kind == "companion")
        if not speechActive and M.resumeVoicesAfterCompanion then
            M.resumeVoicesAfterCompanion(false)
        end
    end
    local res
    if type(origSetCompanionVoiceState) == "function" then
        res = origSetCompanionVoiceState(self, state, ttl, immediate)
    end
    if ns.CompanionReader and type(ns.CompanionReader.OnVoiceStateChanged) == "function" then
        pcall(ns.CompanionReader.OnVoiceStateChanged, ns.CompanionReader, state, ttl)
    end
    if ns.CharacterDock and type(ns.CharacterDock.OnVoiceStateChanged) == "function" then
        pcall(ns.CharacterDock.OnVoiceStateChanged, ns.CharacterDock, norm, ttl)
    end
    return res
end

local function setReticleVoiceState(state, ttl, immediate)
    if type(ns.SetCompanionVoiceState) == "function" then
        pcall(ns.SetCompanionVoiceState, ns, state, ttl, immediate)
    elseif ns.HordeReticle and type(ns.HordeReticle.SetVoiceState) == "function" then
        pcall(ns.HordeReticle.SetVoiceState, ns.HordeReticle, state, ttl, immediate)
    end
end

local function abortActiveCompanionReq(stopAudio)
    local req = companionSpeech.activeReq
    if req then
        req.done = true
        if req.utteranceId == nil then
            removeFromList(ttsPending, req)
        end
        if activeTtsReq == req then
            activeTtsReq = nil
        end
        companionSpeech.activeReq = nil
        if stopAudio then
            callNativeStopSpeaking()
        end
    end
end

local function completeNativeCompanionSpeech(invokeCallback, aborted)
    local panelId = companionSpeech.panelId
    local wantFollowUp = companionSpeech.wantFollowUp == true
    local wasNative = companionSpeech.nativeBound == true
    abortActiveCompanionReq(false)

    companionSpeech.awaitingNativeStart = false
    companionSpeech.awaitingSegmentStart = false
    companionSpeech.nativeBound = false
    companionSpeech.active = false
    companionSpeech.segments = nil
    companionSpeech.segmentIndex = 0
    companionSpeech.panelId = nil
    companionSpeech.wantFollowUp = false
    companionSpeech.onsetAnimId = ANIM_TALK
    companionSpeech.talkAnimId = ANIM_TALK
    companionSpeech.onsetPlayed = false
    companionSpeech.currentAnimId = ANIM_IDLE
    companionSpeech.completedAt = nowMono()
    companionSpeech.lingerElapsed = 0
    companionSpeech.fadeElapsed = 0

    if companionFrame then
        local model = companionFrame.portraitModel
        if model and model.SetAnimation then
            pcall(model.SetAnimation, model, ANIM_IDLE)
        end
        M.updateCompanionProgressBar(companionFrame, 0, false)
        if companionFrame:IsShown() and (companionSpeech.waveAlpha > 0 or companionSpeech.autoHide
            or (companionSpeech.openFadeDur and companionSpeech.openFadeDur > 0)) then
            companionFrame:SetScript("OnUpdate", onCompanionUpdate)
        end
    end

    local inCombat = (_G.UnitAffectingCombat and _G.UnitAffectingCombat("player"))
        or (_G.InCombatLockdown and _G.InCombatLockdown())
    if inCombat or aborted then
        wantFollowUp = false
    end

    if invokeCallback and wasNative then
        fireVoiceFinished({
            target = "squancher",
            panel_id = panelId or "",
            open_follow_up = wantFollowUp,
        })
    end

    if wantFollowUp then
        setReticleVoiceState("listening", 19.5)
    else
        if M.resumeVoicesAfterCompanion then
            M.resumeVoicesAfterCompanion(aborted == true)
        end
        setReticleVoiceState("idle", nil, inCombat == true)
    end

    if wasNative and not wantFollowUp and pumpVoiceQueue then
        pumpVoiceQueue()
    end
    if ns.CharacterDock and type(ns.CharacterDock.OnSpeechStateChanged) == "function" then
        pcall(ns.CharacterDock.OnSpeechStateChanged, ns.CharacterDock)
    end
    if M.syncEscapeProxy then
        M.syncEscapeProxy()
    end
end

local function buildCompanionSegments(spec, speechPayload)
    local segments = {}
    if type(spec) == "table" and type(spec.speechSegments) == "table" and #spec.speechSegments > 0 then
        for _, rawSeg in ipairs(spec.speechSegments) do
            local clean = stripChatEscapes(tostring(rawSeg or ""))
            if clean ~= "" then
                segments[#segments + 1] = clean
            end
        end
        if #segments > 0 then
            return segments
        end
    end
    if type(speechPayload) == "string" and speechPayload ~= "" then
        return { speechPayload }
    end
    return segments
end

local function speakCompanionSegment(segIndex, explicitDur)
    local segs = companionSpeech.segments
    if type(segs) ~= "table" then return false end
    local seg = segs[segIndex]
    if type(seg) ~= "string" or seg == "" then return false end

    local now = nowMono()
    local estDur
    if #segs == 1 and explicitDur and explicitDur > 0 then
        estDur = explicitDur
    else
        estDur = clamp(#seg * 0.068, 1.4, 15.0)
    end

    local req = {
        kind = "companion",
        panelId = companionSpeech.panelId or "",
        segmentIndex = segIndex,
        requested = now,
        started = nil,
        done = false,
        utteranceId = nil,
        claimed = nil,
        duration = estDur,
        hasExactDuration = false,
        deadline = now + estDur * 1.5 + 5,
        skip = false,
    }
    ttsPending[#ttsPending + 1] = req
    activeTtsReq = req
    companionSpeech.activeReq = req
    companionSpeech.segmentIndex = segIndex
    companionSpeech.estimatedDuration = estDur
    companionSpeech.nativeStartDeadline = now + NATIVE_START_TIMEOUT
    companionSpeech.speakEndAt = now + estDur + NATIVE_COMPANION_SAFETY_MARGIN

    if segIndex == 1 then
        companionSpeech.awaitingNativeStart = true
        companionSpeech.awaitingSegmentStart = false
        companionSpeech.active = false
    else
        -- Keep ANIM_TALK and waveBadge continuously active across the <1ms segment transition.
        companionSpeech.awaitingNativeStart = false
        companionSpeech.awaitingSegmentStart = true
        companionSpeech.active = true
        companionSpeech.waveAlpha = 1
    end

    local payload = "OBSSPEAK:" .. (companionSpeech.voiceTag or "wow_orc_male") .. ":" .. seg
    local ok = callNativeSpeakText(companionSpeech.voiceId, payload, companionSpeech.volume, false)
    if not ok then
        req.done = true
        removeFromList(ttsPending, req)
        if activeTtsReq == req then activeTtsReq = nil end
        if companionSpeech.activeReq == req then companionSpeech.activeReq = nil end
        return false
    end
    return true
end

onCompanionUpdate = function(self, delta)
    delta = clamp(safeNum(delta) or 0, 0, 0.25)
    companionSpeech.elapsed = companionSpeech.elapsed + delta
    local now = (_G.GetTime and safeNum(_G.GetTime())) or (companionSpeech.speakStartAt + companionSpeech.elapsed)

    if companionSpeech.openFadeDur and companionSpeech.openFadeDur > 0 then
        companionSpeech.openFadeElapsed = (companionSpeech.openFadeElapsed or 0) + delta
        local hold = companionSpeech.openFadeHold or 0
        local dur = companionSpeech.openFadeDur
        if companionSpeech.openFadeElapsed < hold then
            setModelAlpha(0)
        elseif companionSpeech.openFadeElapsed < hold + dur then
            setModelAlpha(clamp((companionSpeech.openFadeElapsed - hold) / math.max(0.01, dur), 0, 1))
        else
            companionSpeech.openFadeDur = 0
            companionSpeech.openFadeElapsed = 0
            setModelAlpha(1)
        end
    end

    if companionSpeech.awaitingNativeStart then
        if now < companionSpeech.nativeStartDeadline then
            return
        end
        -- Safety guard: VOICE_CHAT_TTS_PLAYBACK_STARTED never arrived.
        completeNativeCompanionSpeech(true, true)
    elseif companionSpeech.awaitingSegmentStart then
        if now >= companionSpeech.nativeStartDeadline then
            completeNativeCompanionSpeech(true, true)
        end
    end

    local stillSpeaking = companionSpeech.active and (now < companionSpeech.speakEndAt)

    if stillSpeaking then
        if self.portraitWaveBars then
            for i = 1, 3 do
                local barTex = self.portraitWaveBars[i]
                if barTex then
                    local h = 3 + 8 * math.abs(math.sin(companionSpeech.elapsed * 7.8 + WAVE_PHASES[i]))
                    barTex:SetHeight(h)
                end
            end
        end
        local nSegs = (type(companionSpeech.segments) == "table" and #companionSpeech.segments > 0)
            and #companionSpeech.segments or 1
        local segIdx = clamp(companionSpeech.segmentIndex or 1, 1, nSegs)
        local segDur = math.max(0.25, companionSpeech.estimatedDuration
            or ((companionSpeech.speakEndAt or now) - (companionSpeech.speakStartAt or now)))
        local segProg = clamp((now - (companionSpeech.speakStartAt or now)) / segDur, 0, companionSpeech.nativeBound and 0.98 or 1.0)
        local totalProg = ((segIdx - 1) + segProg) / nSegs
        M.updateCompanionProgressBar(self, totalProg, true)
        if now >= companionSpeech.nextTalkAt then
            companionSpeech.nextTalkAt = now + TALK_RETRIGGER_INTERVAL
            local model = self.portraitModel
            if model and model.SetAnimation then
                companionSpeech.currentAnimId = companionSpeech.talkAnimId or ANIM_TALK
                pcall(model.SetAnimation, model, companionSpeech.currentAnimId)
            end
        end
        return
    end

    if companionSpeech.active then
        if companionSpeech.nativeBound then
            -- Safety ceiling: VOICE_CHAT_TTS_PLAYBACK_FINISHED missed; clean up and notify.
            completeNativeCompanionSpeech(true, false)
        else
            companionSpeech.active = false
            companionSpeech.currentAnimId = ANIM_IDLE
            M.updateCompanionProgressBar(self, 0, false)
            local model = self.portraitModel
            if model and model.SetAnimation then
                pcall(model.SetAnimation, model, ANIM_IDLE)
            end
            local inCombat = (_G.UnitAffectingCombat and _G.UnitAffectingCombat("player"))
                or (_G.InCombatLockdown and _G.InCombatLockdown())
            if companionSpeech.wantFollowUp and not inCombat then
                companionSpeech.wantFollowUp = false
                setReticleVoiceState("listening", 19.5)
            else
                companionSpeech.wantFollowUp = false
                if M.resumeVoicesAfterCompanion then
                    M.resumeVoicesAfterCompanion(false)
                end
                setReticleVoiceState("idle", nil, inCombat == true)
            end
            if ns.CharacterDock and type(ns.CharacterDock.OnSpeechStateChanged) == "function" then
                pcall(ns.CharacterDock.OnSpeechStateChanged, ns.CharacterDock)
            end
            if M.syncEscapeProxy then
                M.syncEscapeProxy()
            end
        end
    end

    if companionSpeech.waveAlpha > 0 then
        companionSpeech.waveAlpha = math.max(0, companionSpeech.waveAlpha - delta / WAVE_BADGE_FADE_OUT)
        if self.waveBadge then
            if companionSpeech.waveAlpha <= 0.01 then
                companionSpeech.waveAlpha = 0
                self.waveBadge:SetAlpha(0)
                self.waveBadge:Hide()
            else
                self.waveBadge:SetAlpha(companionSpeech.waveAlpha)
            end
        end
    end

    if companionSpeech.autoHide then
        local hovered
        if type(self.IsMouseOver) == "function" then
            local charOpen = _G.CharacterFrame ~= nil and _G.CharacterFrame:IsShown() == true
            hovered = (self:IsMouseOver() and true or false)
                or (companionOptionsFrame ~= nil and companionOptionsFrame:IsShown() and companionOptionsFrame:IsMouseOver() and true or false)
                or ((not charOpen) and ns.CompanionLootDrawer ~= nil and ns.CompanionLootDrawer:IsMouseOver() and true or false)
        else
            hovered = companionSpeech.mouseOver == true
        end
        if hovered then
            if companionSpeech.closing then
                companionSpeech.closing = false
                if ns.DrawerMotion and ns.DrawerMotion.CancelClose then
                    ns.DrawerMotion:CancelClose(self)
                end
                self:SetAlpha(1)
                setModelAlpha(1)
                if voiceFrame and voiceFrame:IsShown() then layoutVoiceBar() end
            end
            if companionSpeech.fadeElapsed > 0 then
                companionSpeech.fadeElapsed = 0
                self:SetAlpha(1)
                setModelAlpha(1)
            end
            companionSpeech.lingerElapsed = 0
        elseif not companionSpeech.closing then
            companionSpeech.lingerElapsed = companionSpeech.lingerElapsed + delta
            local lingerLimit = companionSpeech.lingerLimit or AUTOHIDE_LINGER
            if companionSpeech.lingerElapsed >= lingerLimit then
                startCompanionRetract(self)
            end
        end
    elseif companionSpeech.waveAlpha <= 0 and not (companionSpeech.openFadeDur and companionSpeech.openFadeDur > 0) then
        self:SetScript("OnUpdate", nil)
    end
end

local function resolveDialogueText(spec)
    if type(spec) ~= "table" then return "" end
    local display = M.sanitizeDisplayText(tostring(spec.display or ""))
    if display ~= "" then return display end
    local speech = M.sanitizeDisplayText(tostring(spec.speech or ""))
    if speech ~= "" then return speech end
    local summary = M.sanitizeDisplayText(tostring(spec.summary or ""))
    if summary ~= "" then return summary end
    if type(spec.speechSegments) == "table" and #spec.speechSegments > 0 then
        local parts = {}
        for _, seg in ipairs(spec.speechSegments) do
            local s = M.sanitizeDisplayText(tostring(seg or ""))
            if s ~= "" then parts[#parts + 1] = s end
        end
        return table.concat(parts, " ")
    end
    return ""
end

local lastArchivedSpeechKey = nil

local function archiveCompanionSpeechToChat(spec)
    if type(spec) ~= "table" then return end
    -- Ensure the user's cue is echoed as [You]: right before Squancher's reply
    -- (deduped against CompanionReader:SetActivity so it never double-prints).
    local act = type(spec.activity) == "table" and spec.activity or nil
    local userPrompt = trim(tostring(spec.userPrompt or (act and act.prompt) or ""))
    if userPrompt ~= "" then
        local turnId = trim(tostring(spec.turnId or (act and (act.turnId or act.turn_id)) or spec.id or ""))
        local src = trim(tostring((act and (act.trigger or act.source)) or spec.source or ""))
        if ns.CompanionReader and type(ns.CompanionReader.EchoUserPromptToChat) == "function" then
            pcall(ns.CompanionReader.EchoUserPromptToChat, ns.CompanionReader, turnId, userPrompt, src)
        elseif _G.DEFAULT_CHAT_FRAME and _G.DEFAULT_CHAT_FRAME.AddMessage then
            local cleanCue = trim(userPrompt:gsub("[\r\n]+", " "):gsub("%s+", " "))
            if cleanCue ~= "" then
                _G.DEFAULT_CHAT_FRAME:AddMessage("|cff7fd4ff[You]:|r " .. cleanCue)
            end
        end
    end

    -- Prefer clean speech text for chat readability, falling back to markdown-stripped display text.
    local text = M.sanitizeDisplayText(tostring(spec.speech or ""))
    if text == "" then
        text = resolveDialogueText(spec)
    end
    if text == "" then return end
    text = text
        :gsub("%*%*(.-)%*%*", "%1")
        :gsub("__(.-)__", "%1")
        :gsub("`(.-)`", "%1")
        :gsub("[\r\n]+", " ")
        :gsub("%s+", " ")
    text = trim(text)
    if text == "" then return end

    local speaker = trim(tostring(spec.speaker or ""))
    if speaker == "" then
        speaker = (_G.UnitName and safeStr(_G.UnitName("player"))) or "Companion"
    end
    local key = tostring(spec.id or "") .. "|" .. speaker .. "|" .. text
    if key == lastArchivedSpeechKey then return end
    lastArchivedSpeechKey = key
    if _G.DEFAULT_CHAT_FRAME and _G.DEFAULT_CHAT_FRAME.AddMessage then
        local linkedText, extraLinkLine = M.linkifyChatText(text, spec)
        _G.DEFAULT_CHAT_FRAME:AddMessage("|cffe6c260[" .. speaker .. "]:|r " .. (linkedText or text))
        if extraLinkLine and extraLinkLine ~= "" then
            _G.DEFAULT_CHAT_FRAME:AddMessage("|cffe6c260[" .. speaker .. "]:|r " .. extraLinkLine)
        end
    end
end

local function retractOptionsDrawer(immediate, keepLoot)
    if not keepLoot and ns.CompanionLootDrawer and ns.CompanionLootDrawer:IsShown() then
        ns.CompanionLootDrawer:Hide(immediate)
    end
    local optFrame = companionOptionsFrame
    if not (optFrame and optFrame:IsShown()) then return end
    if immediate or not (ns.DrawerMotion and ns.DrawerMotion.Close) then
        if ns.DrawerMotion and ns.DrawerMotion.CancelClose then
            ns.DrawerMotion:CancelClose(optFrame)
        end
        optFrame:SetAlpha(1)
        optFrame:Hide()
        return
    end
    local optAnchor = (optFrame._anchoredToChat == true) and getChatAnchor() or nil
    ns.DrawerMotion:Close(optFrame, optAnchor, optFrame, "compact", function()
        optFrame:SetAlpha(1)
        optFrame:Hide()
    end)
end

startCompanionRetract = function(frame, opts)
    if not frame or not frame:IsShown() or companionSpeech.closing then return end
    companionSpeech.openFadeDur = 0
    companionSpeech.openFadeElapsed = 0
    local specSnapshot = currentSpec
    local keepLoot = (type(opts) == "table" and opts.keepLoot == true)
        or (M.keepLootOnHide == true)
        or (ns.CharacterDock and type(ns.CharacterDock.ShouldKeepLootWhenSpeechHides) == "function"
            and ns.CharacterDock:ShouldKeepLootWhenSpeechHides() == true)
    retractOptionsDrawer(false, keepLoot)
    if ns.DrawerMotion and ns.DrawerMotion.Close then
        companionSpeech.closing = true
        local anchor = (frame._anchoredToChat == true) and getChatAnchor() or nil
        local stackGap = (ns.DarkSkin and ns.DarkSkin.StackedGap and ns.DarkSkin:StackedGap("compact", "compact")) or 0
        ns.DrawerMotion:Close(frame, anchor, frame, "compact", function()
            companionSpeech.closing = false
            setModelAlpha(1)
            archiveCompanionSpeechToChat(specSnapshot)
            local prevKeep = M.keepLootOnHide
            M.keepLootOnHide = keepLoot
            frame:Hide()
            M.keepLootOnHide = prevKeep
        end, function(_, contentAlpha, _, proxy)
            setModelAlpha(contentAlpha)
            if voiceFrame and voiceFrame:IsShown() and proxy and proxy:IsShown() then
                placeAboveTarget(voiceFrame, proxy, stackGap)
            end
        end)
    else
        archiveCompanionSpeechToChat(specSnapshot)
        local prevKeep = M.keepLootOnHide
        M.keepLootOnHide = keepLoot
        frame:Hide()
        M.keepLootOnHide = prevKeep
    end
end

local function startCompanionSpeech(frame, spec, shownCount)
    local dialogueText = resolveDialogueText(spec)
    local explicitDur = safeNum(tonumber(spec.speakDuration))
    local rawSpeech = trim(tostring(spec.speech or ""))
    local speechPayload = stripChatEscapes(rawSpeech)
    local segments = buildCompanionSegments(spec, speechPayload)
    local voiceId = getNativeVoiceId()
    local vol = computeVoiceVolume("companion")
    local wantNative = (spec.speakInGame == true and #segments > 0 and voiceId ~= nil and vol > 0)
    local wantSpeak = (spec.speaking == true)
        or (spec.speaking ~= false and dialogueText ~= "" and explicitDur ~= nil and explicitDur > 0)

    local duration = (explicitDur and explicitDur > 0)
        and explicitDur
        or math.min(22, math.max(2.0, #dialogueText * 0.062))

    local now = nowMono()
    if M.voiceDuck then
        M.voiceDuck.retractingForTurn = false
    end
    local prevCompanionActive = (companionSpeech.active == true)
        or (companionSpeech.awaitingNativeStart == true)
        or (companionSpeech.awaitingSegmentStart == true)
    companionSpeech.elapsed = 0
    companionSpeech.lingerElapsed = 0
    companionSpeech.lingerLimit = (spec.openFollowUp == true) and AUTOHIDE_FOLLOWUP_LINGER or AUTOHIDE_LINGER
    companionSpeech.fadeElapsed = 0
    companionSpeech.closing = false
    local hasCat = type(spec.catalog) == "table" and type(spec.catalog.items) == "table" and #spec.catalog.items > 0
    local charOpen = _G.CharacterFrame ~= nil and _G.CharacterFrame:IsShown() == true
    companionSpeech.autoHide = (shownCount == 0 and (not hasCat or charOpen)
        and (spec.autoHide == true or (charOpen and hasCat and spec.autoHide ~= false)))
    if ns.DrawerMotion and ns.DrawerMotion.CancelClose then
        ns.DrawerMotion:CancelClose(frame)
    end
    companionSpeech.nativeBound = false
    companionSpeech.awaitingNativeStart = false
    companionSpeech.awaitingSegmentStart = false
    companionSpeech.nativeStartDeadline = 0
    companionSpeech.estimatedDuration = duration
    companionSpeech.segments = nil
    companionSpeech.segmentIndex = 0
    companionSpeech.panelId = nil
    companionSpeech.wantFollowUp = false
    local rawOnset = tonumber(spec.animId)
    local rawTalk = tonumber(spec.talkAnimId)
    companionSpeech.onsetAnimId = (rawOnset and rawOnset > 0) and rawOnset or ANIM_TALK
    companionSpeech.talkAnimId = (rawTalk and rawTalk > 0) and rawTalk or ANIM_TALK
    companionSpeech.onsetPlayed = false
    companionSpeech.currentAnimId = ANIM_IDLE
    companionSpeech.openFadeElapsed = 0
    companionSpeech.openFadeHold = 0
    companionSpeech.openFadeDur = 0

    frame:SetAlpha(1)
    setModelAlpha(1)
    M.updateCompanionProgressBar(frame, 0, false)

    local startedNative = false
    if wantNative then
        -- Stop any prior companion speech, then cleanly pause Spoken, SpokenPlayers,
        -- and Component B (preserving queued lines and re-queuing interrupted <85% lines).
        local stoppedNative = false
        local hadUnnamedExternal = false
        if companionSpeech.activeReq then
            abortActiveCompanionReq(true)
            stoppedNative = true
        elseif prevCompanionActive or (activeTtsReq ~= nil and not activeTtsReq.done and activeTtsReq.kind == "companion") then
            callNativeStopSpeaking()
            stoppedNative = true
        end
        if M.pauseVoicesForCompanion then
            local duckStopped, duckUnnamed = M.pauseVoicesForCompanion({ skipNativeStop = stoppedNative })
            if duckStopped then stoppedNative = true end
            if duckUnnamed then hadUnnamedExternal = true end
        end
        if stoppedNative then
            for i = #ttsPending, 1, -1 do
                local item = ttsPending[i]
                if item and item.kind == "external" and item.utteranceId == nil then
                    if (now - (item.requested or 0)) <= 8.0 then
                        hadUnnamedExternal = true
                    end
                    table.remove(ttsPending, i)
                end
            end
            if M.voiceDuck then
                M.voiceDuck.lastNativeStopAt = now
                M.voiceDuck.lastNativeStopWait = hadUnnamedExternal and 0.18 or 0.085
            end
        end

        local voiceTag = trim(tostring(spec.voice or ""))
        if voiceTag == "" or voiceTag == "squancher" then voiceTag = "wow_orc_male" end

        companionSpeech.nativeBound = true
        companionSpeech.segments = segments
        companionSpeech.voiceId = voiceId
        companionSpeech.voiceTag = voiceTag
        companionSpeech.volume = vol
        companionSpeech.panelId = tostring(spec.id or "")
        companionSpeech.wantFollowUp = (spec.openFollowUp == true)
        companionSpeech.speakStartAt = now
        companionSpeech.nextTalkAt = now + TALK_RETRIGGER_INTERVAL
        companionSpeech.waveAlpha = 0
        if frame.waveBadge then
            frame.waveBadge:SetAlpha(0)
            frame.waveBadge:Hide()
        end

        -- If StopSpeakingText() fired on this frame (or is still settling from a recent
        -- listening pause), yield 0.18s if an unnamed external utterance was stopped
        -- (else 0.085s) so WoW's async stop settles cleanly before SpeakText() starts.
        local settleDelay = 0
        if stoppedNative then
            settleDelay = hadUnnamedExternal and 0.18 or 0.085
        elseif M.voiceDuck and M.voiceDuck.lastNativeStopAt and M.voiceDuck.lastNativeStopWait then
            local rem = (M.voiceDuck.lastNativeStopAt + M.voiceDuck.lastNativeStopWait) - now
            if rem > 0.005 then
                settleDelay = rem
            end
        end

        if settleDelay > 0 and _G.C_Timer and _G.C_Timer.After then
            local wantPanelId = companionSpeech.panelId
            companionSpeech.awaitingNativeStart = true
            companionSpeech.nativeStartDeadline = now + NATIVE_START_TIMEOUT
            startedNative = true
            _G.C_Timer.After(settleDelay, function()
                if companionSpeech.nativeBound and companionSpeech.panelId == wantPanelId then
                    if not speakCompanionSegment(1, explicitDur) then
                        completeNativeCompanionSpeech(true, true)
                    end
                end
            end)
        else
            startedNative = speakCompanionSegment(1, explicitDur)
        end
        if startedNative then
            setReticleVoiceState("speaking", duration + 6.0)
        else
            companionSpeech.nativeBound = false
            companionSpeech.awaitingNativeStart = false
            companionSpeech.awaitingSegmentStart = false
            companionSpeech.nativeStartDeadline = 0
            companionSpeech.segments = nil
            companionSpeech.segmentIndex = 0
            companionSpeech.panelId = nil
            companionSpeech.wantFollowUp = false
            if M.resumeVoicesAfterCompanion then
                M.resumeVoicesAfterCompanion(true)
            end
        end
    end

    if not startedNative then
        if not wantNative and companionSpeech.activeReq then
            abortActiveCompanionReq(true)
        end
        if wantSpeak then
            if not wantNative and M.pauseVoicesForCompanion then
                M.pauseVoicesForCompanion()
            end
            companionSpeech.active = true
            companionSpeech.wantFollowUp = (spec.openFollowUp == true)
            companionSpeech.speakStartAt = now
            companionSpeech.speakEndAt = now + duration
            companionSpeech.nextTalkAt = now + TALK_RETRIGGER_INTERVAL
            companionSpeech.waveAlpha = 1
            setReticleVoiceState("speaking", duration + 4.0)
            if frame.waveBadge then
                frame.waveBadge:SetAlpha(1)
                frame.waveBadge:Show()
            end
            M.updateCompanionProgressBar(frame, 0.01, true)
        else
            companionSpeech.active = false
            companionSpeech.speakStartAt = now
            companionSpeech.speakEndAt = now
            companionSpeech.nextTalkAt = now
            companionSpeech.waveAlpha = 0
            if frame.waveBadge then
                frame.waveBadge:SetAlpha(0)
                frame.waveBadge:Hide()
            end
            M.updateCompanionProgressBar(frame, 0, false)
            if M.voiceDuck and M.voiceDuck.active and M.resumeVoicesAfterCompanion then
                M.resumeVoicesAfterCompanion(false)
            end
        end
    end

    if companionSpeech.awaitingNativeStart or companionSpeech.awaitingSegmentStart
        or companionSpeech.active or companionSpeech.autoHide then
        frame:SetScript("OnUpdate", onCompanionUpdate)
    else
        frame:SetScript("OnUpdate", nil)
    end
    if ns.CharacterDock and type(ns.CharacterDock.OnSpeechStateChanged) == "function" then
        pcall(ns.CharacterDock.OnSpeechStateChanged, ns.CharacterDock)
    end
    if M.syncEscapeProxy then
        M.syncEscapeProxy()
    end
end

local function styleCompanionTheme()
    if not companionFrame then return end
    local rimR, rimG, rimB = rimRGB()
    local bR, bG, bB = bodyRGB()
    local bodyFont = bodyFontPath()

    companionFrame.speakerName:SetFont(headingFont(10))
    companionFrame.speakerName:SetTextColor(rimR, rimG, rimB, 1)

    companionFrame.speechText:SetFont(bodyFont, 10, "")
    companionFrame.speechText:SetTextColor(bR, bG, bB, 1)
    if companionFrame.speechText.SetSpacing then
        companionFrame.speechText:SetSpacing(2)
    end

    if companionFrame.closeBtn and companionFrame.closeBtn.label then
        companionFrame.closeBtn.label:SetFont(bodyFont, 8, "")
        companionFrame.closeBtn.label:SetTextColor(bR * 0.75, bG * 0.75, bB * 0.72, 0.9)
    end

    if companionFrame.portraitWaveBars then
        for _, barTex in ipairs(companionFrame.portraitWaveBars) do
            barTex:SetColorTexture(rimR, rimG, rimB, 0.95)
        end
    end

    if companionFrame.progressBar then
        companionFrame.progressBar:SetColorTexture(rimR, rimG, rimB, 0.90)
    end

    if companionFrame.footer then
        companionFrame.footer:SetFont(bodyFont, 9, "")
        if companionFrame.thinking then
            companionFrame.footer:SetTextColor(rimR, rimG, rimB, 0.95)
        else
            companionFrame.footer:SetTextColor(bR * 0.65, bG * 0.65, bB * 0.62, 0.9)
        end
    end
    if companionOptionsFrame then
        if companionOptionsFrame.headerLabel then
            if ns.CharacterDock ~= nil then
                companionOptionsFrame.headerLabel:SetFont(bodyFont, 11, "")
                companionOptionsFrame.headerLabel:SetTextColor(0.98, 0.88, 0.56, 1)
            else
                companionOptionsFrame.headerLabel:SetFont(bodyFont, 9, "")
                companionOptionsFrame.headerLabel:SetTextColor(bR * 0.72, bG * 0.70, bB * 0.66, 0.92)
            end
        end
        if companionOptionsFrame.subHeaderLabel then
            companionOptionsFrame.subHeaderLabel:SetFont(bodyFont, 8.6, "")
            companionOptionsFrame.subHeaderLabel:SetTextColor(bR * 0.72, bG * 0.70, bB * 0.66, 0.92)
        end
        if companionOptionsFrame.lootSwitchBtn and companionOptionsFrame.lootSwitchBtn.text then
            companionOptionsFrame.lootSwitchBtn.text:SetFont(bodyFont, 8.5, "")
            companionOptionsFrame.lootSwitchBtn.text:SetTextColor(rimR, rimG, rimB, 1)
        end
        if companionOptionsFrame.headerDivider then
            styleHeaderDivider(companionOptionsFrame.headerDivider, rimR, rimG, rimB)
        end
        if companionOptionsFrame.footer then
            companionOptionsFrame.footer:SetFont(bodyFont, 9, "")
            if companionFrame.thinking then
                companionOptionsFrame.footer:SetTextColor(rimR, rimG, rimB, 0.95)
            else
                companionOptionsFrame.footer:SetTextColor(bR * 0.65, bG * 0.65, bB * 0.62, 0.9)
            end
        end
    end

    for _, card in ipairs(optionCards) do
        card.badge:SetFont(headingFont(9))
        card.badge:SetTextColor(rimR, rimG, rimB, 0.95)
        card.label:SetFont(bodyFont, 11, "")
        card.label:SetTextColor(
            clamp(bR * 0.6 + rimR * 0.48, 0, 1),
            clamp(bG * 0.55 + rimG * 0.45, 0, 1),
            clamp(bB * 0.48 + rimB * 0.36, 0, 1),
            1
        )
        card.detail:SetFont(bodyFont, 10, "")
        card.detail:SetTextColor(bR * 0.80, bG * 0.79, bB * 0.76, 0.96)
        if card.detail.SetSpacing then
            card.detail:SetSpacing(2)
        end
        if card.meta then
            card.meta:SetFont(bodyFont, 9, "")
            if ns.DarkSkin and ns.DarkSkin.isStudio then
                card.meta:SetTextColor(0.88, 0.72, 0.42, 0.94)
            else
                card.meta:SetTextColor(0.46, 0.84, 1.0, 0.92)
            end
        end
        local isChar = ns.DarkSkin and ns.DarkSkin.material == "charcoal"
        local warm = ns.DarkSkin and (ns.DarkSkin.material == "espresso" or ns.DarkSkin.panelGrain == true)
        if isChar then card.tagBg:SetColorTexture(0.044, 0.046, 0.050, 0.95)
        elseif warm then card.tagBg:SetColorTexture(0.046, 0.036, 0.028, 0.95)
        else card.tagBg:SetColorTexture(0.035, 0.035, 0.042, 0.94) end
        card.tagText:SetFont(bodyFont, 8, "")
        card.tagText:SetTextColor(clamp(rimR * 1.08, 0, 1), clamp(rimG * 1.12, 0, 1), clamp(rimB * 1.18, 0, 1), 0.98)
    end
end

local function onOptionClicked(card)
    local opt = card.optionData
    if not (opt and currentSpec) then return end
    local idx = card.optionIndex or 1
    local kind = opt.kind
    if not kind or kind == "" then
        if type(opt.waypoint) == "table" then
            kind = "waypoint"
        elseif opt.chat ~= nil then
            kind = "chat"
        else
            kind = "prompt"
        end
    end

    local panelId = currentSpec.id or ""
    local optionId = opt.id ~= nil and opt.id or idx
    local label = tostring(opt.label or "")

    if kind == "waypoint" or type(opt.waypoint) == "table" then
        local ok = applyWaypoint(type(opt.waypoint) == "table" and opt.waypoint or opt, label)
        if not ok and DEFAULT_CHAT_FRAME and DEFAULT_CHAT_FRAME.AddMessage then
            DEFAULT_CHAT_FRAME:AddMessage("|cffff9966SquanchOn:|r Could not set waypoint for " .. tostring(label ~= "" and label or "target") .. ".")
        end
        if companionFrame and companionFrame:IsShown() then startCompanionRetract(companionFrame) end
        fireSelect({
            panel_id = panelId,
            option_id = optionId,
            label = label,
            action = "waypoint",
            waypoint = opt.waypoint,
        })
        return
    end

    if kind == "chat" or opt.chat ~= nil then
        if companionFrame and companionFrame:IsShown() then startCompanionRetract(companionFrame) end
        fireSelect({
            panel_id = panelId,
            option_id = optionId,
            label = label,
            action = "chat",
            chat = opt.chat,
        })
        return
    end

    -- Prompt / follow-up action (block repeats while in flight)
    local now = nowMono()
    if (companionFrame and companionFrame.thinking) or now < promptLockUntil then return end
    promptLockUntil = now + PROMPT_CLICK_GUARD
    companionSpeech.wantFollowUp = false
    if companionFrame then
        companionFrame.thinking = true
        local rimR, rimG, rimB = rimRGB()
        if companionFrame.footer then
            companionFrame.footer:SetText("Researching: " .. label)
            companionFrame.footer:SetTextColor(rimR, rimG, rimB, 0.95)
        end
        if companionOptionsFrame and companionOptionsFrame.footer then
            companionOptionsFrame.footer:SetText("Researching...")
            companionOptionsFrame.footer:SetTextColor(rimR, rimG, rimB, 0.95)
        end
    end
    for i = 1, MAX_OPTIONS do
        local c = optionCards[i]
        if c and c:IsShown() then
            if c == card then
                c:SetAlpha(1)
                if c.tagText then c.tagText:SetText("Working...") end
            else
                c:SetAlpha(0.45)
            end
        end
    end
    fireSelect({
        panel_id = panelId,
        option_id = optionId,
        label = label,
        action = "prompt",
        prompt = tostring(opt.prompt or opt.label or ""),
    })
end

local function createOptionCard(parent, idx)
    local card = CreateFrame("Button", nil, parent)
    card:EnableMouse(true)
    card:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    card.optionIndex = idx

    local face = card:CreateTexture(nil, "BACKGROUND")
    face:SetColorTexture(0.03, 0.03, 0.035, 0.88)
    card.face = face

    local skin = ns.DarkSkin
    if skin and skin.SmallBox then
        local rim = skin:SmallBox(card)
        face:ClearAllPoints()
        face:SetAllPoints(rim)
        card.rim = rim
    else
        face:SetAllPoints(card)
    end

    local hover = card:CreateTexture(nil, "ARTWORK")
    hover:SetColorTexture(1, 0.78, 0.42, 0.11)
    hover:SetAllPoints(face)
    hover:Hide()
    card.hover = hover

    local iconBox = CreateFrame("Frame", nil, card)
    iconBox:SetSize(24, 24)
    iconBox:SetPoint("TOPLEFT", card, "TOPLEFT", 10, -10)
    local iconBg = iconBox:CreateTexture(nil, "BACKGROUND")
    iconBg:SetColorTexture(0.02, 0.02, 0.025, 0.95)
    if skin and skin.SmallBox then
        local irim = skin:SmallBox(iconBox)
        iconBg:ClearAllPoints()
        iconBg:SetAllPoints(irim)
        iconBox.rim = irim
    else
        iconBg:SetAllPoints(iconBox)
    end
    local iconTex = iconBox:CreateTexture(nil, "ARTWORK")
    iconTex:SetPoint("TOPLEFT", iconBox, "TOPLEFT", 2, -2)
    iconTex:SetPoint("BOTTOMRIGHT", iconBox, "BOTTOMRIGHT", -2, 2)
    iconTex:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    card.iconBox = iconBox
    card.iconTex = iconTex

    local badge = card:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    badge:SetShadowColor(0, 0, 0, 1)
    badge:SetShadowOffset(1, -1)
    badge:SetJustifyH("LEFT")
    badge:SetPoint("TOPLEFT", card, "TOPLEFT", 40, -10)
    badge:SetWidth(22)
    badge:SetText("[" .. tostring(idx) .. "]")
    card.badge = badge

    local tagFrame = CreateFrame("Frame", nil, card)
    tagFrame:SetPoint("TOPRIGHT", card, "TOPRIGHT", -10, -8)
    tagFrame:SetHeight(17)
    tagFrame:SetWidth(54)
    local tagBg = tagFrame:CreateTexture(nil, "BACKGROUND")
    tagBg:SetColorTexture(0.035, 0.035, 0.042, 0.94)
    if skin and skin.SmallBox then
        local trimRim = skin:SmallBox(tagFrame)
        tagBg:ClearAllPoints()
        tagBg:SetAllPoints(trimRim)
        tagFrame.rim = trimRim
    else
        tagBg:SetAllPoints(tagFrame)
    end
    card.tagFrame = tagFrame
    card.tagBg = tagBg

    local tagText = tagFrame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    tagText:SetShadowColor(0, 0, 0, 1)
    tagText:SetShadowOffset(1, -1)
    tagText:SetJustifyH("CENTER")
    tagText:SetPoint("CENTER", tagFrame, "CENTER", 0, 0)
    card.tagText = tagText

    local label = card:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    label:SetShadowColor(0, 0, 0, 1)
    label:SetShadowOffset(1, -1)
    label:SetJustifyH("LEFT")
    label:SetJustifyV("TOP")
    label:SetWordWrap(true)
    if label.SetNonSpaceWrap then label:SetNonSpaceWrap(true) end
    label:SetPoint("TOPLEFT", card, "TOPLEFT", 64, -9)
    card.label = label

    local detail = card:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    detail:SetShadowColor(0, 0, 0, 0.95)
    detail:SetShadowOffset(1, -1)
    detail:SetJustifyH("LEFT")
    detail:SetJustifyV("TOP")
    detail:SetWordWrap(true)
    if detail.SetNonSpaceWrap then detail:SetNonSpaceWrap(true) end
    detail:SetPoint("TOPLEFT", card, "TOPLEFT", 40, -28)
    card.detail = detail

    local meta = card:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    meta:SetShadowColor(0, 0, 0, 0.95)
    meta:SetShadowOffset(1, -1)
    meta:SetJustifyH("LEFT")
    meta:SetJustifyV("TOP")
    meta:SetWordWrap(false)
    card.meta = meta

    card:SetScript("OnEnter", function(self)
        companionSpeech.mouseOver = true
        M.setOptionHoverPair(self.optionIndex, true)
        if self.optionData then
            local iid = tonumber(self.optionData.itemId or self.optionData.item_id)
            if iid and iid > 0 then
                local tex = M.getItemIconTexture(iid)
                if tex then self.iconTex:SetTexture(tex) end
            end
            M.showOptionItemTooltip(self, self.optionData)
        end
    end)
    card:SetScript("OnLeave", function(self)
        companionSpeech.mouseOver = false
        M.setOptionHoverPair(self.optionIndex, false)
        M.hideOptionItemTooltip(self)
    end)
    card:SetScript("OnClick", function(self, mouseBtn)
        if mouseBtn == "RightButton" then
            if ns.CompanionMapPins and type(ns.CompanionMapPins.PreviewOptionOnMap) == "function" then
                ns.CompanionMapPins:PreviewOptionOnMap(self.optionIndex)
            end
            return
        end
        if self.optionData and M.tryShiftClickItemLink(self.optionData) then
            return
        end
        onOptionClicked(self)
    end)
    card:Hide()
    return card
end

local function ensureCompanionFrame()
    if companionFrame then return companionFrame end
    ensureChatHooks()

    local frame = CreateFrame("Frame", "SquancherCompanionDrawer", _G.UIParent)
    frame:SetFrameStrata("DIALOG")
    frame:SetFrameLevel(534)
    frame:SetClampedToScreen(false)
    frame:EnableMouse(true)
    frame:Hide()

    local fill = frame:CreateTexture(nil, "BACKGROUND", nil, -8)
    local skin = ns.DarkSkin
    if skin and skin.Panel and skin.StylePanelBackground then
        local border = skin:Panel(frame, "compact", 0)
        skin:StylePanelBackground(fill, border)
        frame.border = border
    else
        fill:SetColorTexture(0.055, 0.055, 0.055, 0.72)
        fill:SetAllPoints(frame)
    end
    frame.fill = fill

    local function onCloseClick()
        local pid = currentSpec and currentSpec.id or ""
        ns:CloseCompanionPanel()
        fireSelect({
            panel_id = pid,
            option_id = 0,
            label = "",
            action = "close",
        })
    end

    local closeBtn = createMicroButton(frame, "×", onCloseClick, "Close (Esc)")
    closeBtn:ClearAllPoints()
    closeBtn:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -9, -7)
    frame.closeBtn = closeBtn

    -- Compact 12x12 3-bar gold speaking soundwave (matches SquancherVoiceBar)
    local waveHost = CreateFrame("Frame", nil, frame)
    waveHost:SetSize(12, 12)
    waveHost:SetPoint("RIGHT", closeBtn, "LEFT", -5, 0)
    frame.portraitWaveBars = {}
    for i = 1, 3 do
        local barTex = waveHost:CreateTexture(nil, "ARTWORK")
        barTex:SetWidth(2)
        barTex:SetHeight(4)
        barTex:SetPoint("BOTTOMLEFT", waveHost, "BOTTOMLEFT", (i - 1) * 4, 0)
        frame.portraitWaveBars[i] = barTex
    end
    waveHost:SetAlpha(0)
    waveHost:Hide()
    frame.waveHost = waveHost
    frame.waveBadge = waveHost

    -- Compact 44x44 UnitFrame-style 3D talking head portrait box
    local portraitFrame = CreateFrame("Frame", nil, frame)
    portraitFrame:SetSize(PORTRAIT_SIZE, PORTRAIT_SIZE)
    portraitFrame:SetPoint("TOPLEFT", frame, "TOPLEFT", 8, -8)
    portraitFrame:EnableMouse(true)
    portraitFrame:SetScript("OnEnter", function(self)
        companionSpeech.mouseOver = true
        if ns.MinimapThinkingGraph and type(ns.MinimapThinkingGraph.ShowTraceTooltip) == "function" then
            ns.MinimapThinkingGraph:ShowTraceTooltip(self, "portrait")
        end
    end)
    portraitFrame:SetScript("OnLeave", function(self)
        companionSpeech.mouseOver = false
        if ns.MinimapThinkingGraph and type(ns.MinimapThinkingGraph.HideTraceTooltip) == "function" then
            ns.MinimapThinkingGraph:HideTraceTooltip(self)
        end
    end)
    frame.portraitFrame = portraitFrame

    local portraitBg = portraitFrame:CreateTexture(nil, "BACKGROUND", nil, -1)
    portraitBg:SetColorTexture(0.054, 0.054, 0.054, 0.85)
    portraitBg:SetPoint("TOPLEFT", portraitFrame, "TOPLEFT", 1, -1)
    portraitBg:SetPoint("BOTTOMRIGHT", portraitFrame, "BOTTOMRIGHT", -1, 1)
    frame.portraitBg = portraitBg

    local portraitModel = CreateFrame("PlayerModel", nil, portraitFrame)
    portraitModel:SetPoint("TOPLEFT", portraitFrame, "TOPLEFT", 2, -2)
    portraitModel:SetPoint("BOTTOMRIGHT", portraitFrame, "BOTTOMRIGHT", -2, 2)
    if portraitModel.SetIgnoreParentAlpha then
        portraitModel:SetIgnoreParentAlpha(true)
    end
    portraitModel:SetScript("OnModelLoaded", function(self)
        M.applyPortraitCamera(self)
        if self.SetModelAlpha and companionSpeech.lastModelAlpha ~= nil then
            pcall(self.SetModelAlpha, self, companionSpeech.lastModelAlpha)
        end
        if self.SetAnimation then
            local anim = companionSpeech.active
                and (companionSpeech.currentAnimId or companionSpeech.talkAnimId or ANIM_TALK)
                or ANIM_IDLE
            pcall(self.SetAnimation, self, anim)
        end
    end)
    frame.portraitModel = portraitModel

    if skin and skin.SmallBorder then
        local rim = skin:SmallBorder(portraitFrame)
        if rim and rim.SetFrameLevel and portraitModel.GetFrameLevel then
            rim:SetFrameLevel((portraitModel:GetFrameLevel() or (portraitFrame:GetFrameLevel() + 1)) + 2)
        end
        portraitFrame.rim = rim
    elseif skin and skin.SmallBox then
        local rim = skin:SmallBox(portraitFrame)
        if rim and rim.SetFrameLevel and portraitModel.GetFrameLevel then
            rim:SetFrameLevel((portraitModel:GetFrameLevel() or (portraitFrame:GetFrameLevel() + 1)) + 2)
        end
        portraitFrame.rim = rim
    end

    if type(_G.hooksecurefunc) == "function" then
        _G.hooksecurefunc(frame, "SetAlpha", function(_, alpha)
            local a = safeNum(alpha)
            if a ~= nil then
                setModelAlpha(a)
            end
        end)
    end

    local textLeft = 8 + PORTRAIT_SIZE + 8
    local speakerName = frame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    speakerName:SetShadowColor(0, 0, 0, 1)
    speakerName:SetShadowOffset(1, -1)
    speakerName:SetJustifyH("LEFT")
    speakerName:SetWordWrap(false)
    if speakerName.SetMaxLines then speakerName:SetMaxLines(1) end
    speakerName:SetPoint("TOPLEFT", frame, "TOPLEFT", textLeft, -7)
    frame.speakerName = speakerName

    local speechText = frame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    speechText:SetShadowColor(0, 0, 0, 1)
    speechText:SetShadowOffset(1, -1)
    speechText:SetJustifyH("LEFT")
    speechText:SetJustifyV("TOP")
    speechText:SetWordWrap(true)
    if speechText.SetNonSpaceWrap then speechText:SetNonSpaceWrap(true) end
    speechText:SetPoint("TOPLEFT", frame, "TOPLEFT", textLeft, -23)
    frame.speechText = speechText
    frame.summary = speechText

    -- Subtle 1px bottom speech progress track + bar (matches SquancherVoiceBar)
    local progressTrack = frame:CreateTexture(nil, "ARTWORK", nil, 0)
    progressTrack:SetColorTexture(0.02, 0.02, 0.02, 0.55)
    progressTrack:SetHeight(1)
    progressTrack:SetPoint("BOTTOMLEFT", fill, "BOTTOMLEFT", 2, 1)
    progressTrack:SetPoint("BOTTOMRIGHT", fill, "BOTTOMRIGHT", -2, 1)
    progressTrack:Hide()
    frame.progressTrack = progressTrack

    local progressBar = frame:CreateTexture(nil, "ARTWORK", nil, 1)
    progressBar:SetHeight(1)
    progressBar:SetPoint("BOTTOMLEFT", progressTrack, "BOTTOMLEFT", 0, 0)
    progressBar:SetWidth(1)
    progressBar:Hide()
    frame.progressBar = progressBar

    -- Side-wing options & output drawer: exact left-side mirror of WorldMapFrame,
    -- sliding RIGHT out of Squancher's drawer to meet the open Map edge-to-edge.
    local optFrame = CreateFrame("Frame", "SquancherCompanionOptionsDrawer", _G.UIParent)
    optFrame:SetFrameStrata("DIALOG")
    optFrame:SetFrameLevel(532)
    optFrame:SetClampedToScreen(true)
    optFrame:EnableMouse(true)
    optFrame:Hide()

    local optFill = optFrame:CreateTexture(nil, "BACKGROUND", nil, -8)
    if skin and skin.Panel and skin.StylePanelBackground then
        local optBorder = skin:Panel(optFrame, "compact", 0)
        skin:StylePanelBackground(optFill, optBorder)
        optFrame.border = optBorder
    else
        optFill:SetColorTexture(0.055, 0.055, 0.055, 0.72)
        optFill:SetAllPoints(optFrame)
    end
    optFrame.fill = optFill
    optFrame.opaqueBg = optFrame:CreateTexture(nil, "BACKGROUND", nil, -7)
    optFrame.opaqueBg:SetColorTexture(0.025, 0.028, 0.036, 0.96)
    optFrame.opaqueBg:SetAllPoints(optFill)

    local optTitleSource = optFrame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    optTitleSource:SetText("Choices")
    optFrame.titleSource = optTitleSource
    if skin and skin.TitlePlate then
        optFrame.titlePlate = skin:TitlePlate(optFrame, optTitleSource)
        if ns.CharacterDock ~= nil and optFrame.titlePlate then
            optFrame.titlePlate:SetAlpha(0)
            if not InCombatLockdown() and optFrame.titlePlate.Hide then
                optFrame.titlePlate:Hide()
            end
        end
    end

    local optHeader = optFrame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    optHeader:SetShadowColor(0, 0, 0, 1)
    optHeader:SetShadowOffset(1, -1)
    optHeader:SetJustifyH("LEFT")
    optHeader:SetWordWrap(false)
    optHeader:SetPoint("TOPLEFT", optFrame, "TOPLEFT", 12, ns.CharacterDock ~= nil and -26 or -12)
    optHeader:SetPoint("TOPRIGHT", optFrame, "TOPRIGHT", -12, ns.CharacterDock ~= nil and -26 or -12)
    optHeader:SetText("Select a play or speak its number")
    optFrame.headerLabel = optHeader

    local optSubHeader = optFrame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    optSubHeader:SetShadowColor(0, 0, 0, 1)
    optSubHeader:SetShadowOffset(1, -1)
    optSubHeader:SetJustifyH("LEFT")
    optSubHeader:SetWordWrap(false)
    optSubHeader:SetPoint("TOPLEFT", optFrame, "TOPLEFT", 12, -42)
    optSubHeader:SetPoint("TOPRIGHT", optFrame, "TOPRIGHT", -12, -42)
    optSubHeader:SetText("Click a choice or speak its number")
    optSubHeader:Hide()
    optFrame.subHeaderLabel = optSubHeader

    local lootSwitchBtn = CreateFrame("Button", nil, optFrame)
    lootSwitchBtn:SetSize(74, 18)
    lootSwitchBtn:SetPoint("TOPRIGHT", optFrame, "TOPRIGHT", -10, -9)
    lootSwitchBtn:EnableMouse(true)
    lootSwitchBtn:RegisterForClicks("LeftButtonUp")
    local lsBg = lootSwitchBtn:CreateTexture(nil, "BACKGROUND")
    if skin and skin.material == "charcoal" then
        lsBg:SetColorTexture(0.054, 0.056, 0.062, 0.94)
    elseif skin and (skin.material == "espresso" or skin.panelGrain == true) then
        lsBg:SetColorTexture(0.058, 0.046, 0.036, 0.94)
    else
        lsBg:SetColorTexture(0.06, 0.06, 0.075, 0.94)
    end
    if skin and skin.SmallBox then
        local lsRim = skin:SmallBox(lootSwitchBtn)
        lsBg:ClearAllPoints()
        lsBg:SetAllPoints(lsRim)
    else
        lsBg:SetAllPoints(lootSwitchBtn)
    end
    local lsHl = lootSwitchBtn:CreateTexture(nil, "ARTWORK")
    lsHl:SetColorTexture(1, 0.80, 0.40, 0.16)
    lsHl:SetAllPoints(lsBg)
    lsHl:Hide()
    local lsText = lootSwitchBtn:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    lsText:SetPoint("CENTER", lootSwitchBtn, "CENTER", 0, 0)
    lsText:SetTextColor(0.96, 0.84, 0.46, 1)
    lsText:SetText("Loot List")
    lootSwitchBtn.text = lsText
    lootSwitchBtn:SetScript("OnEnter", function()
        companionSpeech.mouseOver = true
        lsHl:Show()
    end)
    lootSwitchBtn:SetScript("OnLeave", function()
        companionSpeech.mouseOver = false
        lsHl:Hide()
    end)
    lootSwitchBtn:SetScript("OnClick", function()
        if M.openActiveLootCatalog then
            M.openActiveLootCatalog()
        end
    end)
    lootSwitchBtn:Hide()
    optFrame.lootSwitchBtn = lootSwitchBtn

    local optDiv = CreateFrame("Frame", nil, optFrame)
    optDiv:SetHeight(1)
    optDiv.left = optDiv:CreateTexture(nil, "ARTWORK")
    optDiv.right = optDiv:CreateTexture(nil, "ARTWORK")
    if optDiv.left.SetTexture then optDiv.left:SetTexture([[Interface\Buttons\WHITE8X8]]) end
    if optDiv.right.SetTexture then optDiv.right:SetTexture([[Interface\Buttons\WHITE8X8]]) end
    optDiv.left:SetPoint("TOPLEFT")
    optDiv.left:SetPoint("BOTTOMRIGHT", optDiv, "BOTTOM")
    optDiv.right:SetPoint("TOPRIGHT")
    optDiv.right:SetPoint("BOTTOMLEFT", optDiv, "BOTTOM")
    optFrame.headerDivider = optDiv

    local optFooter = optFrame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    optFooter:SetShadowColor(0, 0, 0, 1)
    optFooter:SetShadowOffset(1, -1)
    optFooter:SetJustifyH("LEFT")
    optFooter:SetPoint("BOTTOMLEFT", optFrame, "BOTTOMLEFT", 10, 7)
    optFooter:SetPoint("BOTTOMRIGHT", optFrame, "BOTTOMRIGHT", -10, 7)
    optFooter:SetText("Click an option or answer by voice")
    optFrame.footer = optFooter

    optFrame:SetScript("OnEnter", function()
        companionSpeech.mouseOver = true
    end)
    optFrame:SetScript("OnLeave", function()
        companionSpeech.mouseOver = false
    end)
    optFrame:SetScript("OnShow", function(self)
        if ns.CompanionLootDrawer and ns.CompanionLootDrawer:IsShown() then
            ns.CompanionLootDrawer:Hide(true)
        end
        if self.titlePlate then
            self.titlePlate:SetAlpha(0)
            if not InCombatLockdown() and self.titlePlate.Hide then
                self.titlePlate:Hide()
            end
        end
        if self.modeTabHost and self.modeTabHost.Hide then
            self.modeTabHost:Hide()
        end
    end)
    optFrame:SetScript("OnSizeChanged", nil)
    optFrame:SetScript("OnHide", nil)

    for i = 1, MAX_OPTIONS do
        optionCards[i] = createOptionCard(optFrame, i)
    end
    companionOptionsFrame = optFrame

    frame:SetScript("OnShow", function()
        if not suppressOnShowRefresh then
            refreshPortraitModel()
        end
        if ns.CharacterDock and type(ns.CharacterDock.OnCompanionShown) == "function" then
            pcall(ns.CharacterDock.OnCompanionShown, ns.CharacterDock)
        end
        if M.syncEscapeProxy then
            M.syncEscapeProxy()
        end
    end)

    frame:SetScript("OnHide", function(self)
        self:SetScript("OnUpdate", nil)
        companionSpeech.openFadeDur = 0
        companionSpeech.openFadeElapsed = 0
        M.updateCompanionProgressBar(self, 0, false)
        local keepLoot = M.keepLootOnHide == true
            or (ns.CharacterDock and type(ns.CharacterDock.ShouldKeepLootWhenSpeechHides) == "function"
                and ns.CharacterDock:ShouldKeepLootWhenSpeechHides() == true)
        if not keepLoot and ns.CompanionLootDrawer and ns.CompanionLootDrawer:IsShown() then
            ns.CompanionLootDrawer:Hide(true)
        end
        if companionOptionsFrame and companionOptionsFrame:IsShown() then
            if ns.DrawerMotion and ns.DrawerMotion.CancelClose then
                ns.DrawerMotion:CancelClose(companionOptionsFrame)
            end
            companionOptionsFrame:SetAlpha(1)
            companionOptionsFrame:Hide()
        end
        local wasTalking = companionSpeech.active
        local wasAwaiting = companionSpeech.awaitingNativeStart or companionSpeech.awaitingSegmentStart
        local keepAudio = M.keepAudioOnHide == true and (wasTalking or wasAwaiting)
        if keepAudio then
            companionSpeech.autoHide = false
            companionSpeech.closing = false
            companionSpeech.mouseOver = false
            if not companionSpeech.nativeBound and companionSpeech.active and _G.C_Timer and _G.C_Timer.After then
                local rem = math.max(0.05, (companionSpeech.speakEndAt or 0) - nowMono())
                local tokenEnd = companionSpeech.speakEndAt
                _G.C_Timer.After(rem, function()
                    if companionFrame and not companionFrame:IsShown()
                        and companionSpeech.active and not companionSpeech.nativeBound
                        and companionSpeech.speakEndAt == tokenEnd then
                        companionSpeech.active = false
                        if M.resumeVoicesAfterCompanion then
                            M.resumeVoicesAfterCompanion(false)
                        end
                        setReticleVoiceState("idle")
                        if ns.CharacterDock and type(ns.CharacterDock.OnSpeechStateChanged) == "function" then
                            pcall(ns.CharacterDock.OnSpeechStateChanged, ns.CharacterDock)
                        end
                        if M.syncEscapeProxy then
                            M.syncEscapeProxy()
                        end
                    end
                end)
            end
        else
            abortActiveCompanionReq(true)
            companionSpeech.active = false
            companionSpeech.nativeBound = false
            companionSpeech.awaitingNativeStart = false
            companionSpeech.awaitingSegmentStart = false
            companionSpeech.nativeStartDeadline = 0
            companionSpeech.estimatedDuration = 0
            companionSpeech.segments = nil
            companionSpeech.segmentIndex = 0
            companionSpeech.panelId = nil
            companionSpeech.wantFollowUp = false
            companionSpeech.autoHide = false
            companionSpeech.closing = false
            companionSpeech.mouseOver = false
            companionSpeech.lingerElapsed = 0
            companionSpeech.lingerLimit = AUTOHIDE_LINGER
            companionSpeech.fadeElapsed = 0
            companionSpeech.waveAlpha = 0
            local retractingForTurn = M.voiceDuck and M.voiceDuck.retractingForTurn == true
            if M.voiceDuck then
                M.voiceDuck.retractingForTurn = false
            end
            if wasTalking or wasAwaiting then
                if M.resumeVoicesAfterCompanion then
                    M.resumeVoicesAfterCompanion(true)
                end
                setReticleVoiceState("idle")
            elseif not retractingForTurn and M.voiceDuck and M.voiceDuck.active then
                if M.resumeVoicesAfterCompanion then
                    M.resumeVoicesAfterCompanion(false)
                end
            end
            if wasTalking and self.portraitModel and self.portraitModel.SetAnimation then
                companionSpeech.currentAnimId = ANIM_IDLE
                pcall(self.portraitModel.SetAnimation, self.portraitModel, ANIM_IDLE)
            end
            if self.waveBadge then
                self.waveBadge:SetAlpha(0)
                self.waveBadge:Hide()
            end
        end
        self:SetAlpha(1)
        setModelAlpha(1)
        if not keepAudio and not keepLoot then
            M.activeOptions = {}
            M.panelDismissed = true
            M.notifyOptionsListeners()
        end
        if voiceFrame and voiceFrame:IsShown() then
            layoutVoiceBar()
        end
        if ns.CharacterDock and type(ns.CharacterDock.OnCompanionHidden) == "function" then
            pcall(ns.CharacterDock.OnCompanionHidden, ns.CharacterDock)
        end
        if ns.CharacterDock and type(ns.CharacterDock.OnSpeechStateChanged) == "function" then
            pcall(ns.CharacterDock.OnSpeechStateChanged, ns.CharacterDock)
        end
        if M.syncEscapeProxy then
            M.syncEscapeProxy()
        end
    end)

    frame:SetScript("OnEnter", function()
        companionSpeech.mouseOver = true
    end)
    frame:SetScript("OnLeave", function()
        companionSpeech.mouseOver = false
    end)

    companionFrame = frame
    styleCompanionTheme()
    return frame
end

layoutCompanionDrawer = function()
    local frame = companionFrame
    if not frame or not currentSpec then return nil, 0 end
    ensureChatHooks()
    M.syncDockStrata()

    local target = getChatAnchor()
    local dockGap = (ns.DarkSkin and ns.DarkSkin.StackedGap and ns.DarkSkin:StackedGap("compact", "compact")) or 0
    local anchor, width = placeAboveTarget(frame, target, dockGap)
    frame._anchoredToChat = (anchor ~= nil)

    local dockLeftRect = nil
    if _G.CharacterFrame and _G.CharacterFrame:IsShown()
        and ns.CharacterDock and type(ns.CharacterDock.GetLeftPaneRect) == "function" then
        dockLeftRect = ns.CharacterDock:GetLeftPaneRect(true)
    end

    local textLeft = 8 + PORTRAIT_SIZE + 8
    if frame.portraitFrame then
        frame.portraitFrame:SetSize(PORTRAIT_SIZE, PORTRAIT_SIZE)
        frame.portraitFrame:ClearAllPoints()
        frame.portraitFrame:SetPoint("TOPLEFT", frame, "TOPLEFT", 8, -8)
    end
    if frame.speakerName then
        frame.speakerName:ClearAllPoints()
        frame.speakerName:SetPoint("TOPLEFT", frame, "TOPLEFT", textLeft, -7)
    end

    -- Collect sanitized, deduplicated options (never render empty/garbage code rows)
    local rawOptions = type(currentSpec.options) == "table" and currentSpec.options or {}
    local cleanOptions = {}
    local seenOptionKeys = {}
    for i = 1, #rawOptions do
        if #cleanOptions >= MAX_OPTIONS then break end
        local opt = rawOptions[i]
        if type(opt) == "table" then
            local cleanLabel = M.sanitizeDisplayText(tostring(opt.label or ""))
            if cleanLabel ~= "" then
                local dedupeKey = string.lower(cleanLabel)
                if not seenOptionKeys[dedupeKey] then
                    seenOptionKeys[dedupeKey] = true
                    cleanOptions[#cleanOptions + 1] = {
                        raw = opt,
                        label = cleanLabel,
                        detail = M.sanitizeDisplayText(tostring(opt.detail or "")),
                    }
                end
            end
        end
    end
    local shownCount = #cleanOptions

    local speaker = M.sanitizeDisplayText(tostring(currentSpec.speaker or ""))
    if speaker == "" then
        speaker = (_G.UnitName and safeStr(_G.UnitName("player"))) or "Companion"
    end
    frame.speakerName:SetWidth(math.max(80, width - textLeft - 48))
    frame.speakerName:SetText(speaker)

    local rawDialogue = resolveDialogueText(currentSpec)
    local flatOptionTables = {}
    for i = 1, shownCount do
        flatOptionTables[i] = {
            label = cleanOptions[i].label,
            kind = cleanOptions[i].raw.kind,
            waypoint = cleanOptions[i].raw.waypoint,
            chat = cleanOptions[i].raw.chat,
        }
    end
    local richDialogue = M.formatCompanionMarkdown(rawDialogue, flatOptionTables, true)

    local bodyW = math.max(120, width - textLeft - 10)
    frame.speechText:ClearAllPoints()
    frame.speechText:SetPoint("TOPLEFT", frame, "TOPLEFT", textLeft, -23)
    local textH = 0
    if richDialogue ~= "" then
        frame.speechText:SetHeight(0)
        frame.speechText:SetWidth(bodyW)
        frame.speechText:SetText(richDialogue)
        frame.speechText:Show()
        textH = math.max(14, math.ceil(frame.speechText:GetStringHeight() or 14))
    else
        frame.speechText:SetText("")
        frame.speechText:Hide()
    end

    local contentH = 23 + textH + 10
    local speechH = clamp(math.max(60, contentH), 60, 148)
    if contentH > speechH then
        frame.speechText:SetHeight(math.max(14, speechH - 31))
    end
    frame:SetHeight(speechH)

    local divH = 1
    if _G.PixelUtil and _G.PixelUtil.GetPixelToUIUnitFactor and frame.GetEffectiveScale then
        local okPx, px = pcall(_G.PixelUtil.GetPixelToUIUnitFactor)
        local scale = safeNum(frame:GetEffectiveScale())
        if okPx and safeNum(px) and scale and scale > 0 then
            divH = px / scale
        end
    end

    local screenH = (_G.UIParent and _G.UIParent:GetHeight()) or 720
    local reachH, meetMapW, mapBotOffsetF = M.resolveMirrorMetrics(target, frame)
    local rightBaseH
    if dockLeftRect and dockLeftRect.height and dockLeftRect.height >= 200 then
        local uiScale = (_G.UIParent and _G.UIParent.GetEffectiveScale and safeNum(_G.UIParent:GetEffectiveScale())) or 1
        local fScale = (frame.GetEffectiveScale and safeNum(frame:GetEffectiveScale())) or uiScale
        if uiScale > 0 and fScale > 0 then
            reachH = dockLeftRect.height * uiScale / fScale
        end
        mapBotOffsetF = 0
        rightBaseH = reachH or math.max(360, math.floor(screenH * 0.44))
    else
        mapBotOffsetF = mapBotOffsetF or 0
        rightBaseH = (reachH and reachH >= 200) and reachH or math.max(360, math.floor(screenH * 0.44))
    end

    -- Compute consistent right-wing geometry (kept for CompanionLootDrawer).
    local wingW
    if meetMapW and meetMapW >= 160 then
        wingW = math.min(meetMapW, math.max(460, width * 1.65))
    else
        wingW = math.floor(clamp(width * 1.06, 330, 420))
    end
    M._lastRightWingGeom = {
        width = wingW,
        height = dockLeftRect and math.max(240, rightBaseH) or math.max(360, rightBaseH - mapBotOffsetF),
        botOffset = dockLeftRect and 0 or mapBotOffsetF,
    }

    local openLeftDrawer, openLeftTopUI, chatLeftUI = M.getOpenLeftDrawerAboveChat(target)

    -- Option cards live inside compact companionOptionsFrame directly under the Talking Head (above Chat).
    local optFrame = companionOptionsFrame
    local exposedOptions = {}
    if optFrame and shownCount > 0 then
        local optW = width
        local innerW = math.max(140, math.floor(optW) - 24)

        local optTitle = M.sanitizeDisplayText(tostring(currentSpec.title or "Choices"))
        if optTitle == "" or string.lower(optTitle) == string.lower(speaker) then
            optTitle = "Choices"
        end
        if #optTitle > 34 then optTitle = string.sub(optTitle, 1, 31) .. "..." end
        if optFrame.titleSource then
            optFrame.titleSource:SetText(optTitle)
        end
        if optFrame.titlePlate then
            optFrame.titlePlate:SetAlpha(0)
            if not InCombatLockdown() and optFrame.titlePlate.Hide then
                optFrame.titlePlate:Hide()
            end
        end
        if optFrame.modeTabHost and optFrame.modeTabHost.Hide then
            optFrame.modeTabHost:Hide()
        end
        if optFrame.subHeaderLabel then
            optFrame.subHeaderLabel:Hide()
        end

        local catItems = type(currentSpec.catalog) == "table" and type(currentSpec.catalog.items) == "table" and currentSpec.catalog.items or nil
        local hasCatPeer = catItems ~= nil and #catItems > 0
        local headerW = innerW
        if optFrame.lootSwitchBtn then
            if hasCatPeer then
                optFrame.lootSwitchBtn.text:SetText(string.format("Loot (%d)", #catItems))
                local lw = math.max(64, math.ceil((optFrame.lootSwitchBtn.text:GetStringWidth() or 48) + 14))
                optFrame.lootSwitchBtn:SetWidth(lw)
                optFrame.lootSwitchBtn:ClearAllPoints()
                optFrame.lootSwitchBtn:SetPoint("TOPRIGHT", optFrame, "TOPRIGHT", -10, -8)
                optFrame.lootSwitchBtn:Show()
                headerW = math.max(100, innerW - lw - 8)
            else
                optFrame.lootSwitchBtn:Hide()
            end
        end
        optFrame.headerLabel:ClearAllPoints()
        optFrame.headerLabel:SetPoint("TOPLEFT", optFrame, "TOPLEFT", 12, -10)
        optFrame.headerLabel:SetWidth(headerW)
        optFrame.headerLabel:SetText(optTitle)
        local hdrH = math.max(12, math.ceil(optFrame.headerLabel:GetStringHeight() or 12))
        local divY = 10 + hdrH + 6

        optFrame.headerDivider:ClearAllPoints()
        optFrame.headerDivider:SetPoint("TOPLEFT", optFrame, "TOPLEFT", 12, -divY)
        optFrame.headerDivider:SetPoint("TOPRIGHT", optFrame, "TOPRIGHT", -12, -divY)
        optFrame.headerDivider:SetHeight(divH)
        optFrame.headerDivider:Show()

        local oy = divY + 8
        local cardGap = 6
        local textLeftCard = 40
        for i = 1, MAX_OPTIONS do
            local card = optionCards[i]
            if i <= shownCount then
                local item = cleanOptions[i]
                local opt = item.raw
                local color, iconPath, fallbackTag = M.wowLinkStyleForOption(opt)
                local displayId = opt.id ~= nil and opt.id or i
                card.optionData = opt
                card.optionIndex = i
                card.iconTex:SetTexture(iconPath)
                if ns.DarkSkin and ns.DarkSkin.isStudio and iconPath == M.ICON_RESEARCH then
                    card.iconTex:SetVertexColor(0.92, 0.76, 0.42, 0.96)
                else
                    card.iconTex:SetVertexColor(1, 1, 1, 1)
                end
                if opt.itemId and not M.getItemIconTexture(opt.itemId) and _G.C_Timer and _G.C_Timer.After then
                    local pendingId = tonumber(opt.itemId)
                    local targetCard = card
                    _G.C_Timer.After(0.5, function()
                        if targetCard.optionData and tonumber(targetCard.optionData.itemId) == pendingId then
                            local tex = M.getItemIconTexture(pendingId)
                            if tex then targetCard.iconTex:SetTexture(tex) end
                        end
                    end)
                end
                card.badge:Hide()

                local tag = M.sanitizeDisplayText(tostring(opt.tag or ""))
                if tag == "" then tag = fallbackTag end
                local rightPad = 12
                if tag ~= "" then
                    card.tagText:SetText(tag)
                    local tw = math.ceil(card.tagText:GetStringWidth() or 28) + 14
                    if card.tagFrame then
                        card.tagFrame:SetWidth(tw)
                        card.tagFrame:Show()
                    else
                        card.tagBg:SetWidth(tw)
                        card.tagBg:Show()
                    end
                    card.tagText:Show()
                    rightPad = tw + 16
                else
                    if card.tagFrame then
                        card.tagFrame:Hide()
                    else
                        card.tagBg:Hide()
                    end
                    card.tagText:Hide()
                end

                -- Inline [1] + WoW link starting right beside the 24x24 icon so it stays crisp on 1 line
                local labelLeft = textLeftCard
                local labelW = math.max(80, innerW - labelLeft - rightPad - 6)
                card.label:ClearAllPoints()
                card.label:SetPoint("TOPLEFT", card, "TOPLEFT", labelLeft, -9)
                card.label:SetWidth(labelW)
                card.label:SetText("|cffd4af37[" .. tostring(displayId) .. "]|r " .. color .. "[" .. item.label .. "]|r")
                local labelH = math.max(14, math.ceil(card.label:GetStringHeight() or 14))

                -- Strictly constrain detail width inside [textLeftCard .. innerW - 12]
                local detailW = math.max(90, innerW - textLeftCard - 12)
                local detailTop = 9 + labelH + 5
                local detailH = 0
                if item.detail ~= "" then
                    card.detail:ClearAllPoints()
                    card.detail:SetPoint("TOPLEFT", card, "TOPLEFT", textLeftCard, -detailTop)
                    card.detail:SetWidth(detailW)
                    card.detail:SetText(M.formatCompanionMarkdown(item.detail, nil))
                    card.detail:Show()
                    detailH = math.max(13, math.ceil(card.detail:GetStringHeight() or 13))
                else
                    card.detail:SetText("")
                    card.detail:Hide()
                end

                -- Clean waypoint destination / coordinates footer inside card
                local metaStr = M.formatWaypointMeta(opt.waypoint)
                local metaH = 0
                if metaStr ~= "" then
                    local metaTop = detailTop + (detailH > 0 and (detailH + 5) or 0)
                    card.meta:ClearAllPoints()
                    card.meta:SetPoint("TOPLEFT", card, "TOPLEFT", textLeftCard, -metaTop)
                    card.meta:SetWidth(detailW)
                    card.meta:SetText("|T" .. M.ICON_WAYPOINT .. ":11:11:0:0|t " .. metaStr)
                    card.meta:Show()
                    metaH = 13
                else
                    card.meta:SetText("")
                    card.meta:Hide()
                end

                local contentH = 9 + labelH
                    + (detailH > 0 and (5 + detailH) or 0)
                    + (metaH > 0 and (5 + metaH) or 0)
                    + 10
                local cardH = math.max(46, contentH)
                card:ClearAllPoints()
                card:SetPoint("TOPLEFT", optFrame, "TOPLEFT", 12, -oy)
                card:SetSize(innerW, cardH)
                card.hover:Hide()
                card:Show()
                oy = oy + cardH + cardGap

                exposedOptions[i] = {
                    index = i,
                    id = displayId,
                    label = item.label,
                    detail = item.detail,
                    kind = M.optionKindOf(opt),
                    tag = tag,
                    waypoint = type(opt.waypoint) == "table" and opt.waypoint or nil,
                    raw = opt,
                }
            else
                card.optionData = nil
                card:Hide()
            end
        end

        -- Snug compact height below Talking Head above Chat (no giant empty right-wing stretch)
        local optH = clamp(oy + 22, 92, math.max(260, math.floor(screenH * 0.44)))
        optFrame.footer:SetWidth(innerW)
        optFrame.footer:Show()

        if openLeftDrawer and openLeftTopUI then
            local uiScale = (_G.UIParent and _G.UIParent.GetEffectiveScale and safeNum(_G.UIParent:GetEffectiveScale())) or 1
            local fScale = (optFrame.GetEffectiveScale and safeNum(optFrame:GetEffectiveScale())) or uiScale
            if uiScale <= 0 then uiScale = 1 end
            if fScale <= 0 then fScale = uiScale end
            local k = uiScale / fScale
            local uiH = (_G.UIParent and _G.UIParent.GetHeight and safeNum(_G.UIParent:GetHeight())) or 720
            local gapUI = math.max(4, dockGap / k)
            local stackUI = (optH + speechH) / k + gapUI
            local bottomUI = clamp(openLeftTopUI + gapUI, 20, math.max(20, uiH - stackUI - 6))
            local leftUI = chatLeftUI or 20
            optFrame:SetSize(optW, optH)
            optFrame:ClearAllPoints()
            optFrame:SetPoint("BOTTOMLEFT", _G.UIParent, "BOTTOMLEFT", leftUI * k, bottomUI * k)
            optFrame._anchoredToChat = false

            placeAboveTarget(frame, optFrame, dockGap)
            frame:SetHeight(speechH)
            anchor = optFrame
            frame._anchoredToChat = false
        else
            local optAnchor = placeAboveTarget(optFrame, target, dockGap)
            optFrame:SetHeight(optH)
            optFrame._anchoredToChat = (optAnchor ~= nil)

            placeAboveTarget(frame, optFrame, dockGap)
            frame:SetHeight(speechH)
            anchor = optFrame
            frame._anchoredToChat = (optAnchor ~= nil)
        end
    else
        if optFrame then
            for i = 1, MAX_OPTIONS do
                optionCards[i].optionData = nil
                optionCards[i]:Hide()
            end
        end
        if openLeftDrawer and openLeftTopUI then
            local uiScale = (_G.UIParent and _G.UIParent.GetEffectiveScale and safeNum(_G.UIParent:GetEffectiveScale())) or 1
            local fScale = (frame.GetEffectiveScale and safeNum(frame:GetEffectiveScale())) or uiScale
            if uiScale <= 0 then uiScale = 1 end
            if fScale <= 0 then fScale = uiScale end
            local k = uiScale / fScale
            local uiH = (_G.UIParent and _G.UIParent.GetHeight and safeNum(_G.UIParent:GetHeight())) or 720
            local gapUI = math.max(4, dockGap / k)
            local speechUI = speechH / k
            local bottomUI = clamp(openLeftTopUI + gapUI, 20, math.max(20, uiH - speechUI - 6))
            local leftUI = chatLeftUI or 20
            frame:ClearAllPoints()
            frame:SetPoint("BOTTOMLEFT", _G.UIParent, "BOTTOMLEFT", leftUI * k, bottomUI * k)
            anchor = nil
            frame._anchoredToChat = false
        end
    end

    M.activeOptions = exposedOptions
    M.notifyOptionsListeners()

    -- Keep voice bar cleanly stacked above if shown
    if voiceFrame and voiceFrame:IsShown() then
        layoutVoiceBar()
    end
    return anchor, shownCount
end

function ns:ShowCompanionPanel(specOrJson)
    local spec, err = decodeSpec(specOrJson)
    if not spec then return false, err end

    if type(spec.activity) == "table" and ns.CompanionReader and type(ns.CompanionReader.SetActivity) == "function" then
        pcall(ns.CompanionReader.SetActivity, ns.CompanionReader, spec.activity)
    end

    if spec.deferAfterSelfChat == true
        and type(M.hasActiveSelfChatVoice) == "function"
        and M.hasActiveSelfChatVoice() then
        M.deferredPanelSeq = (M.deferredPanelSeq or 0) + 1
        local seq = M.deferredPanelSeq
        M.pendingDeferredPanel = spec
        if M.syncEscapeProxy then
            M.syncEscapeProxy()
        end
        if _G.C_Timer and _G.C_Timer.After then
            _G.C_Timer.After(10.0, function()
                if M.deferredPanelSeq == seq and M.pendingDeferredPanel == spec then
                    M.pendingDeferredPanel = nil
                    spec.deferAfterSelfChat = false
                    ns:ShowCompanionPanel(spec)
                end
            end)
        end
        return true
    end
    M.deferredPanelSeq = (M.deferredPanelSeq or 0) + 1
    M.pendingDeferredPanel = nil

    local frame = ensureCompanionFrame()
    if ns.DrawerMotion and ns.DrawerMotion.CancelClose then
        ns.DrawerMotion:CancelClose(frame)
        if companionOptionsFrame then
            ns.DrawerMotion:CancelClose(companionOptionsFrame)
        end
    end
    companionSpeech.closing = false
    local wasShown = frame:IsShown()
    local optWasShown = companionOptionsFrame ~= nil and companionOptionsFrame:IsShown()
    local prevSpec = currentSpec
    local samePanel = wasShown and prevSpec ~= nil and spec.id ~= nil and prevSpec.id == spec.id
    local isRecall = M._recallingSpeech == true
    if not isRecall and wasShown and prevSpec and not samePanel then
        archiveCompanionSpeechToChat(prevSpec)
    end
    currentSpec = spec
    M.panelDismissed = false
    if spec.id ~= "squancher-idle-greeting" then
        lastSpec = spec
    end
    if not isRecall and not samePanel then
        archiveCompanionSpeechToChat(spec)
    end
    promptLockUntil = 0
    frame.thinking = false
    for i = 1, MAX_OPTIONS do
        if optionCards[i] then optionCards[i]:SetAlpha(1) end
    end

    local hint = trim(tostring(spec.hint or ""))
    local hintText = hint ~= "" and hint or "Click an option or answer by voice"
    if frame.footer then
        frame.footer:SetText(hintText)
    end
    if companionOptionsFrame and companionOptionsFrame.footer then
        companionOptionsFrame.footer:SetText(hintText)
    end
    styleCompanionTheme()

    local anchor, shownCount = layoutCompanionDrawer()
    if isRecall then
        companionSpeech.openFadeDur = 0
        companionSpeech.openFadeElapsed = 0
        frame:SetAlpha(1)
        setModelAlpha(1)
        companionSpeech.autoHide = false
        if Drawer:IsSpeaking() then
            companionSpeech.waveAlpha = 1
            if frame.waveBadge then
                frame.waveBadge:SetAlpha(1)
                frame.waveBadge:Show()
            end
            frame:SetScript("OnUpdate", onCompanionUpdate)
        else
            companionSpeech.waveAlpha = 0
            if frame.waveBadge then
                frame.waveBadge:SetAlpha(0)
                frame.waveBadge:Hide()
            end
            M.updateCompanionProgressBar(frame, 0, false)
            frame:SetScript("OnUpdate", nil)
        end
    else
        startCompanionSpeech(frame, spec, shownCount)
    end

    local hasCatalog = type(spec.catalog) == "table" and type(spec.catalog.items) == "table" and #spec.catalog.items > 0
    local preferLootFirst = hasCatalog
    local wingDelay = wasShown and 0.04 or ((ns.DrawerMotion and ns.DrawerMotion.Unfold and ns.DrawerMotion:Unfold()) or 0.16)
    local charOpen = _G.CharacterFrame ~= nil and _G.CharacterFrame:IsShown() == true

    -- Show compact Choices underneath Talking Head BEFORE DrawerMotion:Open(frame, anchor) so anchor is live.
    if not preferLootFirst and companionOptionsFrame and shownCount > 0 then
        companionOptionsFrame:SetAlpha(1)
        if not isRecall and (not optWasShown or not samePanel) then
            if optWasShown then
                companionOptionsFrame:Hide()
            end
            companionOptionsFrame:Show()
            if ns.CompanionLootDrawer and ns.CompanionLootDrawer:IsShown() then
                ns.CompanionLootDrawer:Hide(true)
            end
            if ns.DrawerMotion and ns.DrawerMotion.Open then
                local optAnchor = companionOptionsFrame._anchoredToChat and getChatAnchor() or nil
                ns.DrawerMotion:Open(companionOptionsFrame, optAnchor, companionOptionsFrame, "compact")
            end
        else
            companionOptionsFrame:Show()
            if ns.CompanionLootDrawer and ns.CompanionLootDrawer:IsShown() then
                ns.CompanionLootDrawer:Hide(true)
            end
        end
    end

    if not wasShown then
        suppressOnShowRefresh = true
        frame:Show()
        suppressOnShowRefresh = false
        refreshPortraitModel(spec.portraitUnit)
        if not isRecall and ns.DrawerMotion and ns.DrawerMotion.Open then
            local unfold = ns.DrawerMotion.Unfold and ns.DrawerMotion:Unfold()
            if unfold and frame:IsVisible() then
                companionSpeech.openFadeElapsed = 0
                companionSpeech.openFadeHold = unfold * (ns.DrawerMotion.lead or 0.74)
                companionSpeech.openFadeDur = ns.DrawerMotion.fade or 0.20
                setModelAlpha(0)
                frame:SetScript("OnUpdate", onCompanionUpdate)
            end
            ns.DrawerMotion:Open(frame, anchor, frame, "compact")
        end
    else
        local wantUnit = normalizePortraitUnit(spec.portraitUnit)
        if (not frame.portraitInitialized) or (not samePanel) or frame.portraitUnit ~= wantUnit then
            refreshPortraitModel(wantUnit)
        else
            applyPortraitAnimation(true)
        end
    end

    -- Right-side AtlasLoot catalog drawer when applicable; otherwise hide stale Choices if empty.

    local function resolveWingAnchorAndRect()
        if frame:IsShown() and frame._anchoredToChat and not charOpen then
            return frame, nil
        end
        if ns.CharacterDock and type(ns.CharacterDock.GetRightWingGeom) == "function" then
            local wg = ns.CharacterDock:GetRightWingGeom()
            if wg and wg.left and wg.bottom then
                return nil, { left = wg.left, bottom = wg.bottom }, wg
            end
        end
        return (frame:IsShown() and frame or nil), nil
    end

    M.openActiveChoicesDrawer = function()
        Drawer:ShowActiveChoices()
    end

    M.openActiveLootCatalog = function()
        if not (ns.CompanionLootDrawer and type(currentSpec) == "table" and type(currentSpec.catalog) == "table") then return end
        local wingAnchor, rectOverride, wg = resolveWingAnchorAndRect()
        local geom = wg or M._lastRightWingGeom or {}
        ns.CompanionLootDrawer:Show(currentSpec.catalog, wingAnchor, {
            width = geom.width,
            height = geom.height,
            botOffset = geom.botOffset,
            rectOverride = rectOverride,
            hasChoices = shownCount > 0,
            choicesCount = shownCount,
            onSwitchToChoices = M.openActiveChoicesDrawer,
            delay = 0.02,
        })
    end

    if isRecall then
        if ns.CompanionLootDrawer and ns.CompanionLootDrawer:IsShown() then
            local wingAnchor, rectOverride, wg = resolveWingAnchorAndRect()
            local geom = wg or M._lastRightWingGeom or {}
            ns.CompanionLootDrawer:SyncGeometry(wingAnchor, geom.width, geom.height, geom.botOffset, rectOverride)
        end
    elseif preferLootFirst and ns.CompanionLootDrawer then
        local wingAnchor, rectOverride, wg = resolveWingAnchorAndRect()
        local geom = wg or M._lastRightWingGeom or {}
        ns.CompanionLootDrawer:Show(spec.catalog, wingAnchor, {
            width = geom.width,
            height = geom.height,
            botOffset = geom.botOffset,
            rectOverride = rectOverride,
            hasChoices = shownCount > 0,
            choicesCount = shownCount,
            onSwitchToChoices = M.openActiveChoicesDrawer,
            delay = wingDelay,
        })
    elseif shownCount <= 0 then
        if ns.CompanionLootDrawer and ns.CompanionLootDrawer:IsShown() then
            local keepLoot = ns.CharacterDock and type(ns.CharacterDock.ShouldKeepLootWhenSpeechHides) == "function"
                and ns.CharacterDock:ShouldKeepLootWhenSpeechHides() == true
            if not keepLoot then
                ns.CompanionLootDrawer:Hide(false)
            end
        end
        if companionOptionsFrame and optWasShown then
            retractOptionsDrawer(false)
        end
    end

    M.notifyOptionsListeners()

    if ns.CharacterDock and type(ns.CharacterDock.OnCompanionShown) == "function" then
        pcall(ns.CharacterDock.OnCompanionShown, ns.CharacterDock)
    end
    if voiceFrame and voiceFrame:IsShown() then
        layoutVoiceBar()
    end
    return true
end

function ns:CloseCompanionPanel()
    if companionFrame and companionFrame:IsShown() then
        startCompanionRetract(companionFrame)
    end
end

function ns:ToggleCompanionPanel()
    if companionFrame and companionFrame:IsShown() then
        companionFrame:Hide()
        return false
    end
    if lastSpec then
        return self:ShowCompanionPanel(lastSpec)
    end
    chatNotice("No companion panel active. Try /sqcompanion test.")
    return false
end

-- ---------------------------------------------------------------------------
-- Component B: SquancherVoiceBar (Native Chat-Top Player Voice Subtitle Strip)
-- ---------------------------------------------------------------------------

local CHANNEL_BY_KEY = {
    general = { key = "general", tag = "General",   chatType = "CHANNEL1",     r = 1.00, g = 0.75, b = 0.75, priority = 0 },
    trade   = { key = "trade",   tag = "Trade",     chatType = "CHANNEL2",     r = 1.00, g = 0.75, b = 0.55, priority = 0 },
    say     = { key = "say",     tag = "Say",       chatType = "SAY",          r = 1.00, g = 1.00, b = 1.00, priority = 1 },
    yell    = { key = "yell",    tag = "Yell",      chatType = "YELL",         r = 1.00, g = 0.25, b = 0.25, priority = 3 },
    party   = { key = "party",   tag = "Party",     chatType = "PARTY",        r = 0.67, g = 0.67, b = 1.00, priority = 1 },
    raid    = { key = "raid",    tag = "Raid",      chatType = "RAID",         r = 1.00, g = 0.50, b = 0.00, priority = 1 },
    lead    = { key = "lead",    tag = "Raid Lead", chatType = "RAID_LEADER",  r = 1.00, g = 0.28, b = 0.04, priority = 2 },
    warning = { key = "warning", tag = "Warning",   chatType = "RAID_WARNING", r = 1.00, g = 0.28, b = 0.00, priority = 2 },
    whisper = { key = "whisper", tag = "Whisper",   chatType = "WHISPER",      r = 1.00, g = 0.50, b = 1.00, priority = 4 },
    guild   = { key = "guild",   tag = "Guild",     chatType = "GUILD",        r = 0.25, g = 1.00, b = 0.25, priority = 1 },
    emote   = { key = "emote",   tag = "Emote",     chatType = "EMOTE",        r = 1.00, g = 0.62, b = 0.25, priority = 1 },
}

local CHANNEL_ORDER = {
    "general", "trade", "say", "yell", "party", "raid", "lead", "warning", "whisper", "guild", "emote",
}

local CHAT_EVENT_LIST = {
    "CHAT_MSG_CHANNEL",
    "CHAT_MSG_SAY",
    "CHAT_MSG_YELL",
    "CHAT_MSG_PARTY",
    "CHAT_MSG_PARTY_LEADER",
    "CHAT_MSG_RAID",
    "CHAT_MSG_RAID_LEADER",
    "CHAT_MSG_RAID_WARNING",
    "CHAT_MSG_INSTANCE_CHAT",
    "CHAT_MSG_INSTANCE_CHAT_LEADER",
    "CHAT_MSG_WHISPER",
    "CHAT_MSG_WHISPER_INFORM",
    "CHAT_MSG_GUILD",
    "CHAT_MSG_EMOTE",
}

local CHAT_EVENT_KIND = {
    CHAT_MSG_CHANNEL              = "channel",
    CHAT_MSG_SAY                  = "say",
    CHAT_MSG_YELL                 = "yell",
    CHAT_MSG_PARTY                = "party",
    CHAT_MSG_PARTY_LEADER         = "party",
    CHAT_MSG_RAID                 = "raid",
    CHAT_MSG_RAID_LEADER          = "lead",
    CHAT_MSG_RAID_WARNING         = "warning",
    CHAT_MSG_INSTANCE_CHAT        = "instance",
    CHAT_MSG_INSTANCE_CHAT_LEADER = "instanceLead",
    CHAT_MSG_WHISPER              = "whisper",
    CHAT_MSG_WHISPER_INFORM       = "whisper_out",
    CHAT_MSG_GUILD                = "guild",
    CHAT_MSG_EMOTE                = "emote",
}

local TTS_UPDATE_FINE = { [0] = true, [6] = true, [9] = true }

local mutedSpeakers = {} -- guid or lowercase short name -> lowercase short name or true
local speakerQueues = {} -- [speakerKey] = { key = speakerKey, items = { line, ... } }
local speakerCache = {}  -- [guid] = { guid, name, short, race, sex, classFile }
local speakerByName = {} -- [lowerShort] = same entry
local speakerCacheCount = 0
local checkedBlizzTts = false
local pumpingQueue = false
local pumpQueueAgain = false

local voiceState = {
    current = nil,
    elapsed = 0,
    speakDuration = 3.0,
    totalDuration = 4.0,
    nativeBound = false,
    nativeFinishedAt = nil,
    nativeMaxTimeout = NATIVE_CHAT_MAX_TIMEOUT,
    lastSaidCount = -1,
    showingLoading = false,
}

local function channelPriority(key)
    local meta = CHANNEL_BY_KEY[key]
    return meta and meta.priority or 1
end

local function isLeadOrWarning(key)
    return key == "lead" or key == "warning"
end

local function getChannelEnabled(key)
    local cfg = ensureVoiceConfig()
    if cfg.channels[key] ~= nil then
        return cfg.channels[key] == true
    end
    return VOICE_CHANNEL_DEFAULTS[key] == true
end

local function toggleChannelEnabled(key)
    local cfg = ensureVoiceConfig()
    local nextVal = not getChannelEnabled(key)
    cfg.channels[key] = nextVal
    return nextVal
end

local function totalQueuedCount()
    local total = 0
    for _, q in pairs(speakerQueues) do
        total = total + #q.items
    end
    return total
end

local function updateQueueBadge()
    if not (voiceFrame and voiceFrame.queueBadge) then return end
    local count = totalQueuedCount()
    if count > 0 then
        voiceFrame.queueBadge:SetText("+" .. tostring(count))
        voiceFrame.queueBadge:Show()
    else
        voiceFrame.queueBadge:SetText("")
        voiceFrame.queueBadge:Hide()
    end
end

-- ---------------------------------------------------------------------------
-- Expanded session speaker race/gender/class cache
-- ---------------------------------------------------------------------------

local function recordSpeakerCache(guid, name, classFile, race, sex)
    local cleanGuid = safeStr(guid)
    local short = shortSpeakerName(name)
    local lowerName = (short ~= "") and string.lower(short) or nil
    if not cleanGuid and not lowerName then return nil end

    local entry = (cleanGuid and speakerCache[cleanGuid]) or (lowerName and speakerByName[lowerName])
    if not entry then
        if speakerCacheCount >= 512 then
            speakerCache = {}
            speakerByName = {}
            speakerCacheCount = 0
        end
        entry = {}
        speakerCacheCount = speakerCacheCount + 1
    end
    if cleanGuid and cleanGuid ~= "" then
        entry.guid = cleanGuid
        speakerCache[cleanGuid] = entry
    end
    if short ~= "" then
        entry.short = short
        entry.name = name
        speakerByName[lowerName] = entry
    end
    if safeStr(classFile) and classFile ~= "" then entry.classFile = classFile end
    if safeStr(race) and race ~= "" then entry.race = race end
    local numSex = safeNum(sex)
    if numSex == 2 or numSex == 3 then entry.sex = numSex end
    return entry
end

local function cacheUnitSpeaker(unit)
    if not (_G.UnitExists and _G.UnitExists(unit)) then return end
    if _G.UnitIsPlayer then
        local okP, isPlayer = pcall(_G.UnitIsPlayer, unit)
        if not okP or not isPlayer then return end
    end
    local guid = _G.UnitGUID and safeStr(_G.UnitGUID(unit)) or nil
    local name = _G.UnitName and safeStr(_G.UnitName(unit)) or nil
    local engRace = nil
    if _G.UnitRace then
        local okR, _, rFile = pcall(_G.UnitRace, unit)
        if okR then engRace = safeStr(rFile) end
    end
    local engClass = nil
    if _G.UnitClass then
        local okC, _, cFile = pcall(_G.UnitClass, unit)
        if okC then engClass = safeStr(cFile) end
    end
    local sex = nil
    if _G.UnitSex then
        local okS, s = pcall(_G.UnitSex, unit)
        if okS then sex = safeNum(s) end
    end
    recordSpeakerCache(guid, name, engClass, engRace, sex)
end

local function cacheGroupRoster()
    cacheUnitSpeaker("player")
    if _G.IsInRaid and _G.IsInRaid() then
        for i = 1, 40 do
            cacheUnitSpeaker("raid" .. i)
        end
    else
        for i = 1, 4 do
            cacheUnitSpeaker("party" .. i)
        end
    end
end

local function resolveSpeakerMeta(guid, speakerName, classFile, chanMeta, explicitColor)
    local r, g, b
    if type(explicitColor) == "table" and tonumber(explicitColor.r or explicitColor[1]) then
        r = tonumber(explicitColor.r or explicitColor[1])
        g = tonumber(explicitColor.g or explicitColor[2]) or 0.9
        b = tonumber(explicitColor.b or explicitColor[3]) or 0.86
    end

    local cleanGuid = safeStr(guid)
    local short = shortSpeakerName(speakerName)
    local lowerName = (short ~= "") and string.lower(short) or nil
    local cached = (cleanGuid and speakerCache[cleanGuid]) or (lowerName and speakerByName[lowerName])

    local resolvedClass = safeStr(classFile) or (cached and cached.classFile) or nil
    local resolvedRace = (cached and cached.race) or nil
    local resolvedSex = (cached and cached.sex) or nil

    if cleanGuid and cleanGuid ~= "" and (not resolvedClass or not resolvedRace or not resolvedSex)
        and type(_G.GetPlayerInfoByGUID) == "function" then
        local ok, _, engClass, _, engRace, rawSex = pcall(_G.GetPlayerInfoByGUID, cleanGuid)
        if ok then
            resolvedClass = resolvedClass or safeStr(engClass)
            resolvedRace = resolvedRace or safeStr(engRace)
            local s = safeNum(rawSex)
            if (s == 2 or s == 3) and not resolvedSex then
                resolvedSex = s
            end
        end
    end

    if cleanGuid or lowerName then
        recordSpeakerCache(cleanGuid, short ~= "" and short or speakerName, resolvedClass, resolvedRace, resolvedSex)
    end

    if not r and resolvedClass and resolvedClass ~= "" then
        local cc = (_G.C_ClassColor and _G.C_ClassColor.GetClassColor and _G.C_ClassColor.GetClassColor(resolvedClass))
            or (_G.RAID_CLASS_COLORS and _G.RAID_CLASS_COLORS[resolvedClass])
        if cc and safeNum(cc.r) and safeNum(cc.g) and safeNum(cc.b) then
            r, g, b = cc.r, cc.g, cc.b
        end
    end

    if not r then
        local cti = chanMeta and chanMeta.chatType and _G.ChatTypeInfo and _G.ChatTypeInfo[chanMeta.chatType]
        if cti and safeNum(cti.r) and safeNum(cti.g) and safeNum(cti.b) then
            r, g, b = cti.r, cti.g, cti.b
        elseif chanMeta then
            r, g, b = chanMeta.r, chanMeta.g, chanMeta.b
        else
            r, g, b = rimRGB()
        end
    end

    return r, g, b, resolvedClass, resolvedRace, resolvedSex
end

local function speaksLanguage(language)
    if language == nil or isSecret(language) or language == "" then return true end
    if not (type(_G.GetNumLanguages) == "function" and type(_G.GetLanguageByIndex) == "function") then
        return true
    end
    local okN, num = pcall(_G.GetNumLanguages)
    if not okN or type(num) ~= "number" or num <= 0 then return true end
    for i = 1, num do
        local okL, lang = pcall(_G.GetLanguageByIndex, i)
        if okL and lang == language then return true end
    end
    return false
end

-- ---------------------------------------------------------------------------
-- Subtitle bar visuals, word-by-word highlight & controls
-- ---------------------------------------------------------------------------

local function paintWords(words, saidCount)
    local count = #words
    if count == 0 then return "" end
    if saidCount <= 0 then
        return UPCOMING_COLOR .. table.concat(words, " ") .. "|r"
    end
    if saidCount >= count then
        return SAID_COLOR .. table.concat(words, " ") .. "|r"
    end
    return SAID_COLOR .. table.concat(words, " ", 1, saidCount) .. "|r "
        .. UPCOMING_COLOR .. table.concat(words, " ", saidCount + 1) .. "|r"
end

local function setVoiceBarIcon(iconTex, classFile, channelKey)
    if not iconTex then return end
    iconTex:SetTexCoord(0, 1, 0, 1)
    if channelKey == "lead" then
        iconTex:SetTexture([[Interface\GroupFrame\UI-Group-LeaderIcon]])
        return
    elseif channelKey == "warning" then
        iconTex:SetTexture([[Interface\DialogFrame\UI-Dialog-Icon-AlertNew]])
        return
    end
    local coords = classFile and _G.CLASS_ICON_TCOORDS and _G.CLASS_ICON_TCOORDS[classFile]
    if coords then
        iconTex:SetTexture([[Interface\Glues\CharacterCreate\UI-CharacterCreate-Classes]])
        iconTex:SetTexCoord(coords[1], coords[2], coords[3], coords[4])
    else
        iconTex:SetTexture([[Interface\FriendsFrame\UI-Toast-ChatInviteIcon]])
    end
end

local function updateVoiceMuteVisual()
    if not (voiceFrame and voiceFrame.muteBtn) then return end
    local enabled = isVoiceEnabled()
    local rimR, rimG, rimB = rimRGB()
    local btn = voiceFrame.muteBtn
    if enabled then
        btn.label:SetText("V")
        btn.label:SetTextColor(rimR, rimG, rimB, 0.95)
    else
        btn.label:SetText("M")
        btn.label:SetTextColor(0.85, 0.35, 0.32, 0.95)
    end
end

local function styleVoiceTheme()
    if not voiceFrame then return end
    local rimR, rimG, rimB = rimRGB()
    local bR, bG, bB = bodyRGB()
    local bodyFont = bodyFontPath()

    voiceFrame.speakerText:SetFont(headingFont(10))
    voiceFrame.channelText:SetFont(bodyFont, 8, "")
    if voiceFrame.queueBadge then
        voiceFrame.queueBadge:SetFont(bodyFont, 8, "")
        voiceFrame.queueBadge:SetTextColor(rimR, rimG, rimB, 0.90)
    end
    voiceFrame.bodyText:SetFont(bodyFont, 10, "")
    voiceFrame.bodyText:SetTextColor(bR, bG, bB, 1)

    for _, barTex in ipairs(voiceFrame.waveBars) do
        barTex:SetColorTexture(rimR, rimG, rimB, 0.95)
    end
    local cur = voiceState.current
    if cur then
        voiceFrame.progressBar:SetColorTexture(cur.chanR, cur.chanG, cur.chanB, 0.90)
    else
        voiceFrame.progressBar:SetColorTexture(rimR, rimG, rimB, 0.85)
    end
    voiceFrame.closeBtn.label:SetFont(bodyFont, 8, "")
    voiceFrame.closeBtn.label:SetTextColor(bR * 0.75, bG * 0.75, bB * 0.72, 0.9)
    voiceFrame.muteBtn.label:SetFont(bodyFont, 8, "")
    updateVoiceMuteVisual()
end

local function stopVoiceAnim()
    if voiceFrame then
        if ns.DrawerMotion and ns.DrawerMotion.CancelClose then
            ns.DrawerMotion:CancelClose(voiceFrame)
        end
        voiceFrame:SetScript("OnUpdate", nil)
        voiceFrame:SetAlpha(1)
        voiceFrame:Hide()
    end
    voiceState.current = nil
    voiceState.elapsed = 0
    voiceState.lingerElapsed = 0
    voiceState.closing = false
    voiceState.usedDrawerOpen = false
    voiceState.nativeBound = false
    voiceState.nativeFinishedAt = nil
    voiceState.lastSaidCount = -1
    voiceState.showingLoading = false
    if M.syncEscapeProxy then
        M.syncEscapeProxy()
    end
end

local function cancelVoiceRetract()
    if voiceState.closing then
        voiceState.closing = false
        if voiceFrame and ns.DrawerMotion and ns.DrawerMotion.CancelClose then
            ns.DrawerMotion:CancelClose(voiceFrame)
        end
        if voiceFrame then
            voiceFrame:SetAlpha(1)
        end
    end
end

local function startVoiceRetract(bar, cur)
    if voiceState.closing then return end
    if ns.DrawerMotion and ns.DrawerMotion.Close then
        voiceState.closing = true
        local anchor = (companionFrame and companionFrame:IsShown()) and companionFrame or getChatAnchor()
        ns.DrawerMotion:Close(bar, anchor, bar, "compact", function()
            voiceState.closing = false
            if cur then cur.done = true end
            stopVoiceAnim()
            pumpVoiceQueue()
        end)
    else
        if cur then cur.done = true end
        stopVoiceAnim()
        pumpVoiceQueue()
    end
end

local function applyVoiceProgressVisuals(bar, cur, prog, speaking, t)
    local trackW = bar.progressTrack and bar.progressTrack:GetWidth() or 0
    if trackW > 1 and bar.progressBar then
        bar.progressBar:SetWidth(math.max(1, trackW * clamp(prog, 0, 1)))
    end
    if cur.words and #cur.words > 0 then
        local said
        if prog >= 1 then
            said = #cur.words
        elseif speaking then
            said = math.max(1, math.ceil(prog * #cur.words))
        elseif prog > 0 then
            said = math.ceil(prog * #cur.words)
        else
            said = 0
        end
        if said ~= voiceState.lastSaidCount then
            voiceState.lastSaidCount = said
            bar.bodyText:SetText(paintWords(cur.words, said))
        end
    end
    if bar.waveBars then
        for i = 1, 3 do
            local barTex = bar.waveBars[i]
            if speaking then
                local h = 3 + 8 * math.abs(math.sin(t * 7.8 + WAVE_PHASES[i]))
                barTex:SetHeight(h)
                barTex:SetAlpha(0.95)
            else
                barTex:SetHeight(3)
                barTex:SetAlpha(0.45)
            end
        end
    end
end

local function onVoiceUpdate(self, delta)
    local cur = voiceState.current
    if not cur then
        stopVoiceAnim()
        return
    end
    delta = clamp(safeNum(delta) or 0, 0, 0.1)
    voiceState.elapsed = voiceState.elapsed + delta
    local t = voiceState.elapsed
    local now = nowMono()

    if voiceState.nativeBound then
        if voiceState.nativeFinishedAt == nil then
            local deadline = cur.req and cur.req.deadline or 0
            local timedOut = (t >= (voiceState.nativeMaxTimeout or NATIVE_CHAT_MAX_TIMEOUT))
                or (deadline > 0 and now >= deadline)
            if timedOut then
                finishChatLine(cur, "timeout")
            else
                if voiceState.usedDrawerOpen or t >= VOICE_FADE_IN then
                    self:SetAlpha(1)
                else
                    self:SetAlpha(clamp(t / VOICE_FADE_IN, 0, 1))
                end
                local prog = 0
                local speaking = false
                if cur.started then
                    speaking = true
                    local dur = math.max(0.25, cur.estimate or voiceState.speakDuration or 2.0)
                    prog = clamp((now - cur.started) / dur, 0, 0.98)
                    if voiceState.showingLoading then
                        voiceState.showingLoading = false
                        local tag = cur.channelTag
                        if tag and tag ~= "" then
                            self.channelText:SetText("[" .. tag .. "]")
                            self.channelText:SetTextColor(cur.chanR * 0.88, cur.chanG * 0.88, cur.chanB * 0.88, 0.88)
                        end
                    end
                elseif t >= 0.5 and not voiceState.showingLoading then
                    voiceState.showingLoading = true
                    self.channelText:SetText("[loading...]")
                    self.channelText:SetTextColor(0.62, 0.62, 0.62, 0.85)
                end
                applyVoiceProgressVisuals(self, cur, prog, speaking, t)
                return
            end
        end

        local hasMore = totalQueuedCount() > 0
        local hovered = (type(self.IsMouseOver) == "function" and self:IsMouseOver()) or (voiceState.mouseOver == true)
        if hasMore then
            cancelVoiceRetract()
            local sinceEnd = t - (voiceState.nativeFinishedAt or t)
            if sinceEnd >= VOICE_SWITCH_LINGER then
                voiceState.current = nil
                pumpVoiceQueue()
                return
            end
            self:SetAlpha(1)
        elseif hovered then
            cancelVoiceRetract()
            voiceState.lingerElapsed = 0
            self:SetAlpha(1)
        elseif not voiceState.closing then
            voiceState.lingerElapsed = (voiceState.lingerElapsed or 0) + delta
            if voiceState.lingerElapsed >= VOICE_LINGER then
                startVoiceRetract(self, cur)
            else
                self:SetAlpha(1)
            end
        end
        applyVoiceProgressVisuals(self, cur, 1.0, false, t)
        return
    end

    -- Non-native (subtitle-only) timer envelope
    local speakEnd = VOICE_FADE_IN + voiceState.speakDuration
    if t < speakEnd then
        if voiceState.usedDrawerOpen or t >= VOICE_FADE_IN then
            self:SetAlpha(1)
        else
            self:SetAlpha(clamp(t / VOICE_FADE_IN, 0, 1))
        end
        local prog = clamp((t - VOICE_FADE_IN) / math.max(0.1, voiceState.speakDuration), 0, 1)
        applyVoiceProgressVisuals(self, cur, prog, true, t)
        return
    end

    if M.escapeProxyArmed and cur.isSelf and M.syncEscapeProxy then
        M.syncEscapeProxy()
    end

    local hasMore = totalQueuedCount() > 0
    local hovered = (type(self.IsMouseOver) == "function" and self:IsMouseOver()) or (voiceState.mouseOver == true)
    if hasMore then
        cancelVoiceRetract()
        if (t - speakEnd) >= VOICE_SWITCH_LINGER then
            cur.done = true
            voiceState.current = nil
            pumpVoiceQueue()
            return
        end
        self:SetAlpha(1)
    elseif hovered then
        cancelVoiceRetract()
        voiceState.lingerElapsed = 0
        self:SetAlpha(1)
    elseif not voiceState.closing then
        voiceState.lingerElapsed = (voiceState.lingerElapsed or 0) + delta
        if voiceState.lingerElapsed >= VOICE_LINGER then
            startVoiceRetract(self, cur)
        else
            self:SetAlpha(1)
        end
    end

    applyVoiceProgressVisuals(self, cur, 1.0, false, t)
end

-- ---------------------------------------------------------------------------
-- 3D spatial speaker & camera tracker (/say and /yell via optional bridge)
-- Packed into a single table to stay well within Lua 5.1's 200-local limit.
-- ---------------------------------------------------------------------------

local spatial = {
    MAX_SOURCES = 6,
    POSE_INTERVAL = 0.066,
    BUBBLE_DELAY = 0.03,
    SINGLETON_UNITS = { "target", "mouseover", "focus", "softfriend", "softenemy" },
    active = {},
    nextId = 0,
    epoch = 0,
    ticker = nil,
    accum = 0,
}

function spatial.round(v, places)
    local n = safeNum(v)
    if not n then return nil end
    local mult = 10 ^ (places or 2)
    if n >= 0 then
        return math.floor(n * mult + 0.5) / mult
    end
    return math.ceil(n * mult - 0.5) / mult
end

function spatial.unitExists(unit)
    if not (unit and type(_G.UnitExists) == "function") then return false end
    local ok, ex = pcall(_G.UnitExists, unit)
    return ok and not isSecret(ex) and (ex == true or ex == 1)
end

function spatial.unitIsUnit(u1, u2)
    if not (u1 and u2 and type(_G.UnitIsUnit) == "function") then return false end
    local ok, eq = pcall(_G.UnitIsUnit, u1, u2)
    return ok and not isSecret(eq) and (eq == true or eq == 1)
end

function spatial.unitWorldPos(unit)
    if not (unit and type(_G.UnitPosition) == "function") then return nil end
    local ok, un, uw, uz, umap = pcall(_G.UnitPosition, unit)
    if not ok then return nil end
    local n, w = safeNum(un), safeNum(uw)
    if not (n and w) then return nil end
    return n, w, safeNum(uz) or 0, safeNum(umap)
end

function spatial.getListenerPose()
    local px, py, pz, pmap = spatial.unitWorldPos("player")
    local f = nil
    if type(_G.GetPlayerFacing) == "function" then
        local okF, rawF = pcall(_G.GetPlayerFacing)
        if okF then f = safeNum(rawF) end
    end
    f = f or 0

    local swivel = 0
    if type(ns.GetCameraSwivelRadians) == "function" then
        local okSw, rawSw = pcall(ns.GetCameraSwivelRadians, ns)
        if okSw then swivel = safeNum(rawSw) or 0 end
    end
    local yaw = f + swivel

    local zoom = 0
    if type(_G.GetCameraZoom) == "function" then
        local okZ, rawZ = pcall(_G.GetCameraZoom)
        if okZ then zoom = safeNum(rawZ) or 0 end
    end
    local side = (zoom < 0.05) and 0 or ((cvarNumber("test_cameraOverShoulder") or 0) * 1.11)

    local cn, cw, cz = nil, nil, nil
    if px and py then
        cn = px + 0.5 * math.cos(f) - zoom * math.cos(yaw) + side * math.sin(yaw)
        cw = py + 0.5 * math.sin(f) - zoom * math.sin(yaw) - side * math.cos(yaw)
        cz = (pz or 0) + 1.5
    end

    local indoors = false
    if type(_G.IsIndoors) == "function" then
        local okI, vI = pcall(_G.IsIndoors)
        if okI and not isSecret(vI) and (vI == true or vI == 1) then
            indoors = true
        end
    end

    return {
        px = px,
        py = py,
        pz = pz,
        map = pmap,
        cn = cn,
        cw = cw,
        cz = cz,
        cam = (cn and cw and cz) and { spatial.round(cn, 2), spatial.round(cw, 2), spatial.round(cz, 2) } or nil,
        facing = f,
        yaw = yaw,
        yawRounded = spatial.round(yaw, 4),
        indoors = indoors,
    }
end

function spatial.checkUnitMatch(unit, guid, lowerShort)
    if not spatial.unitExists(unit) or spatial.unitIsUnit(unit, "player") then
        return false, false
    end
    local ug = nil
    if type(_G.UnitGUID) == "function" then
        local okG, rawG = pcall(_G.UnitGUID, unit)
        if okG then ug = safeStr(rawG) end
    end
    if guid and guid ~= "" then
        if ug == guid then
            return true, false
        end
        if ug ~= nil then
            return false, false
        end
    end
    if lowerShort and lowerShort ~= "" and type(_G.UnitName) == "function" then
        local okN, rawN = pcall(_G.UnitName, unit)
        if okN then
            local short = shortSpeakerName(rawN)
            if short ~= "" and string.lower(short) == lowerShort then
                return (not guid or guid == ""), true
            end
        end
    end
    return false, false
end

function spatial.resolveUnit(guid, speakerName, hintUnit)
    local short = shortSpeakerName(speakerName)
    local lowerShort = (short ~= "") and string.lower(short) or nil

    if hintUnit then
        local exact, byName = spatial.checkUnitMatch(hintUnit, guid, lowerShort)
        if exact or byName then
            return hintUnit
        end
    end

    if guid and guid ~= "" and type(_G.UnitTokenFromGUID) == "function" then
        local okT, rawTok = pcall(_G.UnitTokenFromGUID, guid)
        local tok = okT and safeStr(rawTok) or nil
        if tok and tok ~= "" and spatial.unitExists(tok) and not spatial.unitIsUnit(tok, "player") then
            return tok
        end
    end

    local nameFallback = nil
    local function tryToken(u)
        local exact, byName = spatial.checkUnitMatch(u, guid, lowerShort)
        if exact then return u end
        if byName and not nameFallback then nameFallback = u end
        return nil
    end

    for i = 1, #spatial.SINGLETON_UNITS do
        local hit = tryToken(spatial.SINGLETON_UNITS[i])
        if hit then return hit end
    end

    local inRaid = false
    if type(_G.IsInRaid) == "function" then
        local okR, r = pcall(_G.IsInRaid)
        inRaid = okR and not isSecret(r) and (r == true or r == 1)
    end
    if inRaid then
        for i = 1, 40 do
            local hit = tryToken("raid" .. i)
            if hit then return hit end
        end
    else
        for i = 1, 4 do
            local hit = tryToken("party" .. i)
            if hit then return hit end
        end
    end

    for i = 1, 40 do
        local hit = tryToken("nameplate" .. i)
        if hit then return hit end
    end

    return nameFallback
end

function spatial.measureNameplateDistance(unit)
    if not (unit and _G.C_NamePlate and type(_G.C_NamePlate.GetNamePlateForUnit) == "function") then
        return nil
    end
    if spatial.unitIsUnit(unit, "target") then
        return nil
    end
    local okP, plate = pcall(_G.C_NamePlate.GetNamePlateForUnit, unit)
    if not (okP and type(plate) == "table" and type(plate.GetScale) == "function") then
        return nil
    end
    local okS, rawScale = pcall(plate.GetScale, plate)
    local scale = okS and safeNum(rawScale) or nil
    if not scale then return nil end

    local rf = ns.Nameplates and ns.Nameplates.rangefinder
    if type(rf) == "table" and safeNum(rf.least) and safeNum(rf.far) and rf.far > 1 then
        local least = rf.least
        if scale < 0.9999 and scale > least + 0.0001 and (1 - least) > 0.001 then
            return clamp(rf.far * (1 - scale) / (1 - least), 1, 120)
        end
        return nil
    end

    local maxScale = cvarNumber("nameplateMaxScale") or 1.0
    local minScale = cvarNumber("nameplateMinScale") or 0.8
    local maxDist = cvarNumber("nameplateMaxDistance") or 45
    local minScaleDist = cvarNumber("nameplateMinScaleDistance") or 10
    local far = math.min(maxDist, 45) - minScaleDist
    if far > 1 and maxScale > minScale + 0.001 and scale < maxScale - 0.0001 and scale > minScale + 0.0001 then
        return clamp(far * (maxScale - scale) / (maxScale - minScale), 1, 120)
    end
    return nil
end

function spatial.measureOutOfCombatDistance(unit)
    if not unit then return nil end
    if type(_G.InCombatLockdown) == "function" then
        local okC, inCombat = pcall(_G.InCombatLockdown)
        if okC and (inCombat == true or inCombat == 1) then
            return nil
        end
    end

    if ns.Range and type(ns.Range.Bracket) == "function" then
        local okR, minY, maxY = pcall(ns.Range.Bracket, ns.Range, unit)
        if okR then
            minY, maxY = safeNum(minY), safeNum(maxY)
            if minY and maxY then
                return clamp((minY + maxY) * 0.5, 1, 120)
            elseif maxY then
                return clamp(maxY * 0.7, 1, 120)
            elseif minY then
                return clamp(minY + 10, 1, 120)
            end
        end
    end

    if type(_G.CheckInteractDistance) == "function" then
        local ok3, r3 = pcall(_G.CheckInteractDistance, unit, 3)
        if ok3 and not isSecret(r3) and r3 == true then return 8 end
        local ok2, r2 = pcall(_G.CheckInteractDistance, unit, 2)
        if ok2 and not isSecret(r2) and r2 == true then return 11 end
        local ok4, r4 = pcall(_G.CheckInteractDistance, unit, 4)
        if ok4 and not isSecret(r4) and r4 == true then return 26 end
    end
    return nil
end

function spatial.isBehindCamera(unit)
    if not (unit and _G.C_NamePlateManager and type(_G.C_NamePlateManager.IsNamePlateUnitBehindCamera) == "function") then
        return false
    end
    local ok, behind = pcall(_G.C_NamePlateManager.IsNamePlateUnitBehindCamera, unit)
    return ok and not isSecret(behind) and behind == true
end

function spatial.collectFontStringText(...)
    local n = select("#", ...)
    for i = 1, n do
        local reg = select(i, ...)
        if type(reg) == "table" and type(reg.GetObjectType) == "function" then
            local okT, ot = pcall(reg.GetObjectType, reg)
            if okT and ot == "FontString" and type(reg.GetText) == "function" then
                local okS, txt = pcall(reg.GetText, reg)
                if okS then
                    local s = safeStr(txt)
                    if s and s ~= "" then return s end
                end
            end
        end
    end
    return nil
end

function spatial.firstRegionText(ok, ...)
    if not ok then return nil end
    return spatial.collectFontStringText(...)
end

function spatial.collectChildText(...)
    local n = select("#", ...)
    for i = 1, n do
        local child = select(i, ...)
        if type(child) == "table" then
            if child.String and type(child.String.GetText) == "function" then
                local ok, txt = pcall(child.String.GetText, child.String)
                if ok then
                    local s = safeStr(txt)
                    if s and s ~= "" then return s end
                end
            end
            if type(child.GetRegions) == "function" then
                local txt = spatial.firstRegionText(pcall(child.GetRegions, child))
                if txt then return txt end
            end
        end
    end
    return nil
end

function spatial.firstChildText(ok, ...)
    if not ok then return nil end
    return spatial.collectChildText(...)
end

function spatial.getBubbleText(bubble)
    if type(bubble) ~= "table" then return nil end
    if bubble.String and type(bubble.String.GetText) == "function" then
        local ok, txt = pcall(bubble.String.GetText, bubble.String)
        if ok then
            local s = safeStr(txt)
            if s and s ~= "" then return s end
        end
    end
    if type(bubble.GetChildren) == "function" then
        local txt = spatial.firstChildText(pcall(bubble.GetChildren, bubble))
        if txt then return txt end
    end
    if type(bubble.GetRegions) == "function" then
        local txt = spatial.firstRegionText(pcall(bubble.GetRegions, bubble))
        if txt then return txt end
    end
    return nil
end

function spatial.bubbleMatches(bubble, needleRaw, needleClean)
    if type(bubble) ~= "table" then return false end
    if type(bubble.IsForbidden) == "function" then
        local okF, forb = pcall(bubble.IsForbidden, bubble)
        if not okF or forb == true then return false end
    end
    if type(bubble.IsShown) == "function" then
        local okSh, shown = pcall(bubble.IsShown, bubble)
        if not okSh or shown ~= true then return false end
    end
    local txt = spatial.getBubbleText(bubble)
    if not txt then return false end
    if needleRaw ~= "" and trim(txt) == needleRaw then return true end
    if needleClean ~= "" and stripChatEscapes(txt) == needleClean then return true end
    return false
end

function spatial.findBubble(rawMessage, hintBubble)
    local needleRaw = trim(rawMessage or "")
    local needleClean = stripChatEscapes(rawMessage or "")
    if needleRaw == "" and needleClean == "" then return nil end

    if hintBubble and spatial.bubbleMatches(hintBubble, needleRaw, needleClean) then
        return hintBubble
    end

    if not (_G.C_ChatBubbles and type(_G.C_ChatBubbles.GetAllChatBubbles) == "function") then
        return nil
    end
    local okB, bubbles = pcall(_G.C_ChatBubbles.GetAllChatBubbles)
    if not (okB and type(bubbles) == "table") then return nil end
    for i = 1, #bubbles do
        local b = bubbles[i]
        if spatial.bubbleMatches(b, needleRaw, needleClean) then
            return b
        end
    end
    return nil
end

function spatial.measureBubbleAngles(bubble)
    if type(bubble) ~= "table" then return nil, nil end
    local wf = _G.WorldFrame
    if not wf then return nil, nil end

    local okBC, bx, by = pcall(bubble.GetCenter, bubble)
    local okBS, bs = pcall(bubble.GetEffectiveScale, bubble)
    bx = okBC and safeNum(bx) or nil
    by = okBC and safeNum(by) or nil
    bs = okBS and safeNum(bs) or nil
    if not (bx and by and bs and bs > 0) then
        ns._chatBubbleMeasurable = false
        return nil, nil
    end

    local okWC, wcx, wcy = pcall(wf.GetCenter, wf)
    local okWH, wh = pcall(wf.GetHeight, wf)
    local okWS, ws = pcall(wf.GetEffectiveScale, wf)
    wcx = okWC and safeNum(wcx) or nil
    wcy = okWC and safeNum(wcy) or nil
    wh = okWH and safeNum(wh) or nil
    ws = okWS and safeNum(ws) or nil
    if not (wcx and wcy and wh and wh > 0 and ws and ws > 0) then
        return nil, nil
    end

    local vFovDeg = 0.6263 * (cvarNumber("cameraFov") or 90) + 0.52
    local halfTan = math.tan(math.rad(vFovDeg) * 0.5)
    if halfTan <= 1e-6 then return nil, nil end
    local focal = (wh * ws * 0.5) / halfTan
    if focal <= 1 then return nil, nil end

    local dx = bx * bs - wcx * ws
    local dy = by * bs - wcy * ws
    local az = math.atan2(dx, focal)
    local el = math.atan2(dy, math.sqrt(focal * focal + dx * dx))
    ns._chatBubbleMeasurable = true
    return az, el
end

function spatial.locateSpeaker(guid, speakerName, rawMessage, channelKey, listener, hintUnit, hintBubble)
    local unit = spatial.resolveUnit(guid, speakerName, hintUnit)

    -- Tier 1: Exact 3D world coordinates (party/raid/world units when exposed)
    if unit then
        local un, uw, uz, umap = spatial.unitWorldPos(unit)
        if un and uw and (listener.map == nil or umap == nil or umap == listener.map) then
            local sz = (uz or 0) + 1.5
            local dist
            if listener.cn and listener.cw then
                local dn = un - listener.cn
                local dw = uw - listener.cw
                dist = math.sqrt(dn * dn + dw * dw)
            else
                dist = (channelKey == "yell") and 38 or 10
            end
            return {
                tier = 1,
                pos = { spatial.round(un, 2), spatial.round(uw, 2), spatial.round(sz, 2) },
                dist = spatial.round(dist, 2),
                unit = unit,
            }
        end
    end

    -- Tier 2: Non-grouped stranger / indoor fallback (nameplate scale + range + chat bubble angles)
    local bubble = spatial.findBubble(rawMessage, hintBubble)
    local az, el = nil, nil
    if bubble then
        az, el = spatial.measureBubbleAngles(bubble)
    end
    local behind = unit and spatial.isBehindCamera(unit) or false
    local dist = nil
    if unit then
        dist = spatial.measureNameplateDistance(unit) or spatial.measureOutOfCombatDistance(unit)
    end
    if unit or bubble or dist or az then
        return {
            tier = 2,
            dist = spatial.round(dist or ((channelKey == "yell") and 38 or 10), 2),
            az = az and spatial.round(az, 4) or nil,
            el = el and spatial.round(el, 4) or nil,
            behind = behind or nil,
            unit = unit,
            bubble = bubble,
        }
    end

    -- Tier 3: Channel prior only (no unit token and no chat bubble)
    return {
        tier = 3,
        dist = (channelKey == "yell") and 45 or 10,
    }
end

function spatial.estimateDuration(item)
    if item.duration and item.duration > 0 then
        return item.duration
    end
    local chars = item.chars or #(item.speakText or item.text or "")
    local cps = (item.voice and voiceCpsByTag[item.voice]) or VOICE_DEFAULT_CPS
    return clamp(chars / cps, 1.2, 14.0)
end

function spatial.fireControl(evt)
    if type(bridge.onSpatialControl) == "function" then
        pcall(bridge.onSpatialControl, evt)
    end
end

function spatial.stopTicker()
    spatial.accum = 0
    if spatial.ticker then
        spatial.ticker:SetScript("OnUpdate", nil)
    end
end

function spatial.onPoseTick(_, elapsed)
    spatial.accum = spatial.accum + clamp(safeNum(elapsed) or 0, 0, 0.25)
    if spatial.accum < spatial.POSE_INTERVAL then return end
    spatial.accum = 0

    local now = nowMono()
    for i = #spatial.active, 1, -1 do
        if now >= (spatial.active[i].expiresAt or 0) then
            table.remove(spatial.active, i)
        end
    end

    if #spatial.active == 0 or type(bridge.onSpatialPose) ~= "function" then
        spatial.stopTicker()
        return
    end

    -- Avoid competing with an active companion utterance, native SAPI5 chat, or unclaimed SAPI5 slot.
    if M.isCompanionVoiceBlocking() or #ttsPending > 0 or voiceState.nativeBound or activeTtsReq ~= nil then
        return
    end

    local listener = spatial.getListenerPose()
    local sources = {}
    for i = 1, #spatial.active do
        local src = spatial.active[i]
        local loc = spatial.locateSpeaker(src.guid, src.speaker, src.rawMessage, src.channelKey, listener, src.unit, src.bubble)
        src.unit = loc.unit
        src.bubble = loc.bubble
        sources[#sources + 1] = {
            id = src.id,
            tier = loc.tier,
            pos = loc.pos,
            dist = loc.dist,
            az = loc.az,
            el = loc.el,
            behind = loc.behind,
        }
    end

    pcall(bridge.onSpatialPose, {
        op = "pose",
        cam = listener.cam,
        yaw = listener.yawRounded,
        indoors = listener.indoors,
        sources = sources,
    })
end

function spatial.startTicker()
    if #spatial.active == 0 then return end
    if not spatial.ticker then
        spatial.ticker = CreateFrame("Frame")
    end
    spatial.accum = 0
    spatial.ticker:SetScript("OnUpdate", spatial.onPoseTick)
end

function spatial.removeById(id)
    if id == nil then return false end
    local removed = false
    for i = #spatial.active, 1, -1 do
        if spatial.active[i].id == id then
            table.remove(spatial.active, i)
            removed = true
        end
    end
    if #spatial.active == 0 then
        spatial.stopTicker()
    end
    return removed
end

function spatial.removeBySpeaker(guid, lowerName)
    local stoppedIds = {}
    for i = #spatial.active, 1, -1 do
        local src = spatial.active[i]
        if (guid and src.guid == guid)
            or (lowerName and src.speaker and string.lower(src.speaker) == lowerName) then
            table.remove(spatial.active, i)
            stoppedIds[src.id] = true
            spatial.fireControl({ op = "skip", id = src.id, speaker = src.speaker, guid = src.guid })
        end
    end
    if #spatial.active == 0 then
        spatial.stopTicker()
    end
    return stoppedIds
end

function spatial.stopAll(forceSend)
    local hadActive = (#spatial.active > 0)
    spatial.epoch = spatial.epoch + 1
    for i = #spatial.active, 1, -1 do
        spatial.active[i] = nil
    end
    spatial.stopTicker()
    if hadActive or forceSend then
        spatial.fireControl({ op = "stop" })
    end
end

function spatial.dispatch(item, retriesLeft)
    if not item or item.done or item.spatialStopped then return end
    if item.spatialEpoch ~= spatial.epoch then return end
    if not isVoiceEnabled() or M.isCompanionVoiceBlocking() then return end
    if type(bridge.onSpatialSpeak) ~= "function" then return end

    local lowerSp = item.speaker and string.lower(item.speaker) or nil
    if (item.guid and mutedSpeakers[item.guid]) or (lowerSp and mutedSpeakers[lowerSp]) then
        return
    end

    -- Never blast OBSPOS into C_VoiceChat.SpeakText while any SAPI5 chat line is active or pending
    -- (prevents 4 ms silent OBSPOS from popping OBSSPEAK out of ttsPending early and causing voice overlap).
    if #ttsPending > 0 or voiceState.nativeBound or activeTtsReq ~= nil then
        local left = (retriesLeft ~= nil) and retriesLeft or 40
        if left > 0 and _G.C_Timer and type(_G.C_Timer.After) == "function" then
            _G.C_Timer.After(0.10, function()
                spatial.dispatch(item, left - 1)
            end)
        end
        return
    end

    local vol = computeVoiceVolume(item.channelKey or "say")
    if vol <= 0 then return end
    if type(item.speakText) ~= "string" or item.speakText == "" then return end

    local listener = spatial.getListenerPose()
    local loc = spatial.locateSpeaker(item.guid, item.speaker, item.rawMessage, item.channelKey, listener, nil, nil)

    local id = item.spatialId
    if not id then
        spatial.nextId = spatial.nextId + 1
        id = spatial.nextId
        item.spatialId = id
    end

    local now = nowMono()
    local estDur = spatial.estimateDuration(item)
    while #spatial.active >= spatial.MAX_SOURCES do
        table.remove(spatial.active, 1)
    end
    spatial.active[#spatial.active + 1] = {
        id = id,
        unit = loc.unit,
        bubble = loc.bubble,
        guid = item.guid,
        speaker = item.speaker,
        rawMessage = item.rawMessage,
        channelKey = item.channelKey,
        expiresAt = now + estDur + 2.5,
    }
    spatial.startTicker()

    pcall(bridge.onSpatialSpeak, {
        op = "speak",
        id = id,
        speaker = item.speaker,
        guid = item.guid,
        channel = item.channelKey,
        voice = item.voice,
        text = item.speakText,
        vol = vol,
        cam = listener.cam,
        yaw = listener.yawRounded,
        indoors = listener.indoors,
        tier = loc.tier,
        pos = loc.pos,
        dist = loc.dist,
        az = loc.az,
        el = loc.el,
        behind = loc.behind,
    })
end

function spatial.schedule(item)
    if not item or item.spatialDispatched or item.done or item.spatialStopped then return end
    item.spatialDispatched = true
    item.spatialPending = false
    item.spatialEpoch = spatial.epoch
    if _G.C_Timer and type(_G.C_Timer.After) == "function" then
        _G.C_Timer.After(spatial.BUBBLE_DELAY, function()
            spatial.dispatch(item, 3)
        end)
    else
        spatial.dispatch(item, 0)
    end
end

-- ---------------------------------------------------------------------------
-- Companion voice ducking (pause/overtake/resume Spoken, SpokenPlayers & Component B)
-- All state and helpers live on M to add zero file-scope locals.
-- ---------------------------------------------------------------------------

function M.isCompanionVoiceBlocking()
    if activeTtsReq ~= nil and not activeTtsReq.done and activeTtsReq.kind == "companion" then
        return true
    end
    if companionSpeech.awaitingNativeStart == true
        or companionSpeech.awaitingSegmentStart == true
        or (companionSpeech.nativeBound == true and companionSpeech.active == true) then
        return true
    end
    return M.voiceDuck ~= nil and M.voiceDuck.active == true
end

function M.ensureSpokenPlayersHook()
    local sp = _G.SpokenPlayers
    local spSpeech = type(sp) == "table" and type(sp.Speech) == "table" and sp.Speech or nil
    if not spSpeech or type(spSpeech.Pump) ~= "function" then
        return nil, nil
    end
    local duck = M.voiceDuck
    if duck.spWrappedTable ~= spSpeech then
        local origPump = spSpeech.Pump
        duck.spWrappedTable = spSpeech
        duck.spOrigPump = origPump
        spSpeech.Pump = function(...)
            if M.voiceDuck and M.voiceDuck.active then
                return
            end
            return origPump(...)
        end
    end
    return sp, spSpeech
end

function M.pauseVoicesForCompanion(opts)
    local duck = M.voiceDuck
    local now = nowMono()
    local skipNativeStop = type(opts) == "table" and opts.skipNativeStop == true
    local stoppedNative = false
    local hadUnnamedExternal = false

    if not duck.active then
        duck.active = true
        duck.pausedAt = now
    end
    duck.watchdogToken = (duck.watchdogToken or 0) + 1
    local token = duck.watchdogToken
    if type(opts) == "table" and type(opts.watchdogSec) == "number" and opts.watchdogSec > 0 then
        if _G.C_Timer and type(_G.C_Timer.After) == "function" then
            _G.C_Timer.After(opts.watchdogSec, function()
                if duck.active and duck.watchdogToken == token then
                    local speechActive = (companionSpeech.active == true)
                        or (companionSpeech.awaitingNativeStart == true)
                        or (companionSpeech.awaitingSegmentStart == true)
                        or (activeTtsReq ~= nil and not activeTtsReq.done and activeTtsReq.kind == "companion")
                    if not speechActive then
                        M.resumeVoicesAfterCompanion(false)
                    end
                end
            end)
        end
    end

    -- 1. Pause _G.Spoken (NPC quest/gossip/places voice addon) only if not already paused
    local spoken = _G.Spoken
    if type(spoken) == "table" and type(spoken.Pause) == "function" then
        local alreadyPaused = false
        if type(spoken.IsPaused) == "function" then
            local okP, paused = pcall(spoken.IsPaused, spoken)
            if okP and paused == true then
                alreadyPaused = true
            end
        end
        if not alreadyPaused then
            local okPause, didPause = pcall(spoken.Pause, spoken)
            if okPause and didPause ~= false then
                duck.pausedSpoken = true
            end
        end
    end

    -- 2. Pause _G.SpokenPlayers (no edits to SpokenPlayers files)
    local sp, spSpeech = M.ensureSpokenPlayersHook()
    local needNativeStop = false
    if spSpeech then
        spSpeech.hold = now + 120
        duck.spHoldSet = true

        if type(spSpeech.pending) == "table" and #spSpeech.pending > 0 then
            hadUnnamedExternal = true
        end

        if type(spSpeech.active) == "table" and #spSpeech.active > 0 then
            for i = #spSpeech.active, 1, -1 do
                local line = spSpeech.active[i]
                if type(line) == "table" and not line.done then
                    if line.utterance == nil then
                        hadUnnamedExternal = true
                    end
                    local prog = 0
                    if type(spSpeech.Progress) == "function" then
                        local okPr, p = pcall(spSpeech.Progress, line)
                        if okPr and type(p) == "number" then
                            prog = p
                        end
                    elseif line.started and line.estimate and line.estimate > 0 then
                        prog = clamp((now - line.started) / line.estimate, 0, 0.98)
                    end

                    line.done = true
                    needNativeStop = true

                    local q = line.queue
                    if type(q) == "table" then
                        if q.current == line then
                            q.current = nil
                        end
                        if prog < 0.85 and not line.preview and type(q.items) == "table" then
                            if q.key ~= nil and type(spSpeech.queues) == "table" and not spSpeech.queues[q.key] then
                                spSpeech.queues[q.key] = q
                            end
                            local replay = {
                                id = line.id,
                                kind = line.kind,
                                chatType = line.chatType,
                                text = line.text,
                                display = line.display,
                                secret = line.secret,
                                at = line.at or now,
                                chars = line.chars,
                                queue = q,
                            }
                            table.insert(q.items, 1, replay)
                        end
                        if type(sp.Display) == "table" and type(sp.Display.Changed) == "function" then
                            pcall(sp.Display.Changed, q)
                        end
                    end
                end
                spSpeech.active[i] = nil
            end
        end

        if type(spSpeech.pending) == "table" and #spSpeech.pending > 0 then
            for i = #spSpeech.pending, 1, -1 do
                local pLine = spSpeech.pending[i]
                if type(pLine) == "table" then
                    pLine.done = true
                    needNativeStop = true
                end
                spSpeech.pending[i] = nil
            end
        end
    end

    -- 3. Pause SquanchOn Component B (preserve speakerQueues, re-queue <85% current line, stop spatial)
    spatial.stopAll(false)

    local cur = voiceState.current
    if cur then
        local wasInterrupted = false
        local prog = 1.0
        if not cur.done and voiceState.nativeFinishedAt == nil and not voiceState.closing then
            if voiceState.nativeBound then
                if cur.started then
                    local dur = math.max(0.25, cur.estimate or voiceState.speakDuration or 2.0)
                    prog = clamp((now - cur.started) / dur, 0, 1)
                else
                    prog = 0
                end
            else
                local dur = math.max(0.1, voiceState.speakDuration or cur.estimate or 2.0)
                prog = clamp((voiceState.elapsed - VOICE_FADE_IN) / dur, 0, 1)
            end
            wasInterrupted = true
        end

        if cur.req and not cur.req.done then
            cur.req.done = true
            if cur.req.utteranceId == nil then
                removeFromList(ttsPending, cur.req)
            end
            if activeTtsReq == cur.req then
                activeTtsReq = nil
            end
            needNativeStop = true
        end

        if wasInterrupted and prog < 0.85 and not cur.isSelf then
            cur.req = nil
            cur.requested = nil
            cur.started = nil
            cur.done = false
            if cur.spatialId then
                cur.spatialPending = true
                cur.spatialDispatched = false
                cur.spatialStopped = false
            end
            local skey = cur.speakerKey or cur.guid or string.lower(cur.speaker or "?")
            cur.speakerKey = skey
            local q = speakerQueues[skey]
            if not q then
                q = { key = skey, items = {} }
                speakerQueues[skey] = q
            end
            if q.items[1] ~= cur then
                table.insert(q.items, 1, cur)
            end
        else
            cur.done = true
        end

        stopVoiceAnim()
        updateQueueBadge()
    end

    -- Never replay queued self-chat lines after companion speech takes the floor.
    for key, q in pairs(speakerQueues) do
        if q and type(q.items) == "table" then
            for i = #q.items, 1, -1 do
                if q.items[i] and q.items[i].isSelf then
                    table.remove(q.items, i)
                end
            end
            if #q.items == 0 then
                speakerQueues[key] = nil
            end
        end
    end
    updateQueueBadge()
    if M.syncEscapeProxy then
        M.syncEscapeProxy()
    end

    if needNativeStop and not skipNativeStop then
        callNativeStopSpeaking()
        stoppedNative = true
    end

    if stoppedNative then
        for i = #ttsPending, 1, -1 do
            local item = ttsPending[i]
            if item and item.kind == "external" and item.utteranceId == nil then
                if (now - (item.requested or 0)) <= 8.0 then
                    hadUnnamedExternal = true
                end
                table.remove(ttsPending, i)
            end
        end
        duck.lastNativeStopAt = now
        duck.lastNativeStopWait = hadUnnamedExternal and 0.18 or 0.085
    end

    return stoppedNative, hadUnnamedExternal
end

function M.resumeVoicesAfterCompanion(wasAborted)
    local duck = M.voiceDuck
    if not duck or not duck.active then
        return
    end

    local now = nowMono()
    local pausedAt = duck.pausedAt or now
    local pausedFor = math.max(0, now - pausedAt)

    duck.active = false
    duck.pausedAt = nil
    duck.retractingForTurn = false
    duck.watchdogToken = (duck.watchdogToken or 0) + 1

    local function shiftAt(at)
        if type(at) ~= "number" or pausedFor <= 0 then return at end
        if at <= pausedAt then
            local delta = (pausedFor > 0.002) and (pausedFor - 0.002) or pausedFor
            return at + delta
        end
        local frac = clamp((at - pausedAt) / pausedFor, 0, 1)
        return now - (1 - frac) * 0.001
    end

    -- 1. Shift Component B queued timestamps so paused lines never expire as stale
    for _, q in pairs(speakerQueues) do
        if type(q) == "table" and type(q.items) == "table" then
            for i = 1, #q.items do
                local item = q.items[i]
                if type(item) == "table" and type(item.at) == "number" then
                    item.at = shiftAt(item.at)
                end
            end
        end
    end

    -- 2. Shift _G.SpokenPlayers queued timestamps & release bounded Speech.hold
    local sp = _G.SpokenPlayers
    local spSpeech = type(sp) == "table" and type(sp.Speech) == "table" and sp.Speech or nil
    local holdSec = wasAborted and VOICE_SKIP_HOLD or 0.15
    if spSpeech then
        if type(spSpeech.queues) == "table" then
            for _, q in pairs(spSpeech.queues) do
                if type(q) == "table" and type(q.items) == "table" then
                    for i = 1, #q.items do
                        local item = q.items[i]
                        if type(item) == "table" and type(item.at) == "number" then
                            item.at = shiftAt(item.at)
                        end
                    end
                end
            end
        end
        if duck.spHoldSet then
            duck.spHoldSet = false
            spSpeech.hold = now + holdSec
        end
    else
        duck.spHoldSet = false
    end

    -- 3. Resume _G.Spoken ONLY if we were the ones who paused it
    if duck.pausedSpoken then
        duck.pausedSpoken = false
        local spoken = _G.Spoken
        if type(spoken) == "table" and type(spoken.Resume) == "function" then
            pcall(spoken.Resume, spoken)
        end
    end

    -- 4. Resume Component B & SpokenPlayers queues after the settle hold
    voiceHoldUntil = math.max(voiceHoldUntil or 0, now + holdSec)
    updateQueueBadge()

    local function doPumpResumed()
        if M.voiceDuck and M.voiceDuck.active then return end
        if M.isCompanionVoiceBlocking() then return end
        if voiceHoldUntil > 0 and nowMono() >= voiceHoldUntil then
            voiceHoldUntil = 0
        end
        if pumpVoiceQueue then
            pumpVoiceQueue()
        end
        local spNow = _G.SpokenPlayers
        local spSpeechNow = type(spNow) == "table" and type(spNow.Speech) == "table" and spNow.Speech or nil
        if spSpeechNow and type(spSpeechNow.Pump) == "function" then
            pcall(spSpeechNow.Pump)
        end
    end

    if _G.C_Timer and type(_G.C_Timer.After) == "function" then
        _G.C_Timer.After(holdSec + 0.02, doPumpResumed)
    else
        if spSpeech then spSpeech.hold = 0 end
        voiceHoldUntil = 0
        doPumpResumed()
    end
end

-- ---------------------------------------------------------------------------
-- Queue control: finish, race-free skip, mute, stop all
-- ---------------------------------------------------------------------------

function M.hasActiveSelfChatVoice()
    local cur = voiceState.current
    if cur and cur.isSelf and not cur.done and voiceState.nativeFinishedAt == nil and not voiceState.closing then
        return true
    end
    for _, q in pairs(speakerQueues) do
        if q and type(q.items) == "table" then
            for _, item in ipairs(q.items) do
                if item and item.isSelf and not item.done then
                    return true
                end
            end
        end
    end
    return false
end

function M.isSelfChatVoiceActive()
    local cur = voiceState.current
    if cur and cur.isSelf and not cur.done and not voiceState.closing then
        if voiceState.nativeBound then
            if voiceState.nativeFinishedAt == nil then
                return true
            end
        else
            local speakEnd = VOICE_FADE_IN + (voiceState.speakDuration or 0)
            if (voiceState.elapsed or 0) < speakEnd then
                return true
            end
        end
    end
    for _, q in pairs(speakerQueues) do
        if q and type(q.items) == "table" then
            for _, item in ipairs(q.items) do
                if item and item.isSelf and not item.done then
                    return true
                end
            end
        end
    end
    return false
end

function M.shouldArmEscapeProxy()
    if companionFrame and companionFrame:IsShown() then
        return true
    end
    if companionSpeech.active == true
        or companionSpeech.awaitingNativeStart == true
        or companionSpeech.awaitingSegmentStart == true
        or (companionSpeech.activeReq ~= nil and not companionSpeech.activeReq.done)
        or (activeTtsReq ~= nil and not activeTtsReq.done and activeTtsReq.kind == "companion") then
        return true
    end
    if M.pendingDeferredPanel ~= nil then
        return true
    end
    if M.isSelfChatVoiceActive() then
        return true
    end
    return false
end

function M.runEscapeStopSpeech()
    -- 1. Cancel any pending deferred companion panel first so finishing self-chat
    --    cannot flush and start Squancher speaking 0.35s after Escape.
    local deferredSpec = M.pendingDeferredPanel
    M.deferredPanelSeq = (M.deferredPanelSeq or 0) + 1
    M.pendingDeferredPanel = nil
    local hadDeferredPanel = type(deferredSpec) == "table"
    local deferredPanelId = (hadDeferredPanel and tostring(deferredSpec.id or "")) or ""

    -- 2. Snapshot active companion speech & drawer state before clearing/hiding.
    local compWasTalking = (companionSpeech.active == true)
        or (companionSpeech.awaitingNativeStart == true)
        or (companionSpeech.awaitingSegmentStart == true)
        or (companionSpeech.activeReq ~= nil and not companionSpeech.activeReq.done)
        or (activeTtsReq ~= nil and not activeTtsReq.done and activeTtsReq.kind == "companion")
    local compWasNative = companionSpeech.nativeBound == true
    local compPanelId = companionSpeech.panelId
        or (hadDeferredPanel and not compWasTalking and not compFrameShown and deferredPanelId)
        or (type(currentSpec) == "table" and tostring(currentSpec.id or ""))
        or deferredPanelId
        or ""
    local compIsShown = companionFrame ~= nil and companionFrame:IsShown() == true
    local compFrameShown = compIsShown or (companionFrame ~= nil and companionSpeech.closing == true)
    local compOptShown = companionOptionsFrame ~= nil and companionOptionsFrame:IsShown()
    local compLootShown = ns.CompanionLootDrawer ~= nil and ns.CompanionLootDrawer:IsShown()

    -- 3. Immediately drop queued self-chat items and stop active self-chat speech
    --    in SquancherVoiceBar without fade/retract delay.
    local stoppedNative = false
    local selfChatStopped = false
    local selfChatSpeaker, selfChatGuid = nil, nil

    for key, q in pairs(speakerQueues) do
        if q and type(q.items) == "table" then
            for i = #q.items, 1, -1 do
                if q.items[i] and q.items[i].isSelf then
                    table.remove(q.items, i)
                end
            end
            if #q.items == 0 then
                speakerQueues[key] = nil
            end
        end
    end

    local curVoice = voiceState.current
    if curVoice and curVoice.isSelf then
        selfChatStopped = true
        selfChatSpeaker = curVoice.speaker
        selfChatGuid = curVoice.guid
        if curVoice.spatialId and not curVoice.spatialStopped then
            curVoice.spatialStopped = true
            spatial.removeById(curVoice.spatialId)
            spatial.fireControl({ op = "skip", id = curVoice.spatialId, speaker = curVoice.speaker, guid = curVoice.guid })
        end
        if curVoice.req then
            if not curVoice.req.done then
                curVoice.req.done = true
                if curVoice.req.utteranceId == nil then
                    removeFromList(ttsPending, curVoice.req)
                end
                if activeTtsReq == curVoice.req then
                    activeTtsReq = nil
                end
                if callNativeStopSpeaking() then
                    stoppedNative = true
                end
            end
        elseif voiceState.nativeBound and voiceState.nativeFinishedAt == nil then
            if callNativeStopSpeaking() then
                stoppedNative = true
            end
        end
        curVoice.done = true
        stopVoiceAnim()
        updateQueueBadge()
        if stoppedNative then
            voiceHoldUntil = math.max(voiceHoldUntil or 0, nowMono() + VOICE_SKIP_HOLD)
            if _G.C_Timer and _G.C_Timer.After then
                _G.C_Timer.After(VOICE_SKIP_HOLD + 0.02, function()
                    pumpVoiceQueue()
                end)
            end
        else
            pumpVoiceQueue()
        end
    else
        updateQueueBadge()
    end

    -- 4. Immediately stop active CompanionDrawer speech & close CompanionDrawer / wings.
    if compWasTalking then
        if companionSpeech.activeReq then
            abortActiveCompanionReq(not stoppedNative)
            stoppedNative = true
        elseif not stoppedNative then
            if callNativeStopSpeaking() then
                stoppedNative = true
            end
        end
    end

    if M.voiceDuck then
        M.voiceDuck.retractingForTurn = false
    end

    if compFrameShown or compOptShown or compLootShown then
        retractOptionsDrawer(true, false)
    end

    if compIsShown then
        if ns.DrawerMotion and ns.DrawerMotion.CancelClose then
            ns.DrawerMotion:CancelClose(companionFrame)
        end
        companionSpeech.closing = false
        companionSpeech.wantFollowUp = false
        archiveCompanionSpeechToChat(currentSpec)
        local prevKeepAudio = M.keepAudioOnHide
        local prevKeepLoot = M.keepLootOnHide
        M.keepAudioOnHide = false
        M.keepLootOnHide = false
        companionFrame:Hide()
        M.keepAudioOnHide = prevKeepAudio
        M.keepLootOnHide = prevKeepLoot
    elseif compWasTalking or compFrameShown then
        if companionFrame and ns.DrawerMotion and ns.DrawerMotion.CancelClose then
            ns.DrawerMotion:CancelClose(companionFrame)
        end
        companionSpeech.active = false
        companionSpeech.nativeBound = false
        companionSpeech.awaitingNativeStart = false
        companionSpeech.awaitingSegmentStart = false
        companionSpeech.nativeStartDeadline = 0
        companionSpeech.estimatedDuration = 0
        companionSpeech.segments = nil
        companionSpeech.segmentIndex = 0
        companionSpeech.panelId = nil
        companionSpeech.wantFollowUp = false
        companionSpeech.autoHide = false
        companionSpeech.closing = false
        companionSpeech.mouseOver = false
        companionSpeech.lingerElapsed = 0
        companionSpeech.lingerLimit = AUTOHIDE_LINGER
        companionSpeech.fadeElapsed = 0
        companionSpeech.waveAlpha = 0
        companionSpeech.currentAnimId = ANIM_IDLE
        companionSpeech.openFadeDur = 0
        companionSpeech.openFadeElapsed = 0
        if companionFrame then
            companionFrame:SetScript("OnUpdate", nil)
            if companionFrame.portraitModel and companionFrame.portraitModel.SetAnimation then
                pcall(companionFrame.portraitModel.SetAnimation, companionFrame.portraitModel, ANIM_IDLE)
            end
            if companionFrame.waveBadge then
                companionFrame.waveBadge:SetAlpha(0)
                companionFrame.waveBadge:Hide()
            end
            M.updateCompanionProgressBar(companionFrame, 0, false)
        end
        if M.resumeVoicesAfterCompanion then
            M.resumeVoicesAfterCompanion(true)
        end
        if ns.CharacterDock and type(ns.CharacterDock.OnSpeechStateChanged) == "function" then
            pcall(ns.CharacterDock.OnSpeechStateChanged, ns.CharacterDock)
        end
    end

    if compWasTalking or compFrameShown or hadDeferredPanel then
        setReticleVoiceState("idle", nil, true)
    end

    -- 5. Notify Obsidience host bridge so pending follow-up mic, active panel state,
    --    and any host-side fallback TTS cancel immediately.
    if compWasTalking or compWasNative or hadDeferredPanel then
        fireVoiceFinished({
            target = "squancher",
            panel_id = compPanelId,
            open_follow_up = false,
            aborted = true,
        })
    end
    if compFrameShown or compWasTalking or hadDeferredPanel then
        fireSelect({
            panel_id = compPanelId,
            option_id = 0,
            label = "",
            action = "close",
        })
    end
    if selfChatStopped then
        fireVoiceControl({
            action = "skip",
            speaker = selfChatSpeaker,
            guid = selfChatGuid,
        })
    end
end

function M.handleEscapeStopSpeech()
    if M.handlingEscapeStop then return end
    M.handlingEscapeStop = true
    pcall(M.runEscapeStopSpeech)
    M.handlingEscapeStop = false
    M.syncEscapeProxy()
end

function M.ensureEscapeProxy()
    if M.escapeProxy then return M.escapeProxy end
    if type(_G.CreateFrame) ~= "function" then return nil end

    -- Park the unprotected Escape proxy under a permanently hidden parent frame:
    --   * proxy:IsShown() is true while armed so Blizzard CloseSpecialWindows()
    --     hides it and returns truthy, consuming Escape cleanly (even in combat,
    --     with zero protected keyboard calls and without opening GameMenuFrame).
    --   * proxy:IsVisible() stays false so Core.lua's RefreshMenuSuspension()
    --     never treats active character speech as a modal menu or drops mouselook.
    local host = CreateFrame("Frame", nil, _G.UIParent)
    host:Hide()
    M.escapeHost = host

    local proxy = _G[M.ESCAPE_PROXY_NAME]
    if not proxy then
        proxy = CreateFrame("Frame", M.ESCAPE_PROXY_NAME, host)
    else
        proxy:SetParent(host)
    end
    proxy:SetSize(1, 1)
    proxy:SetAlpha(0)
    proxy:EnableMouse(false)
    proxy:EnableKeyboard(false)
    proxy:Hide()

    local function onEscapeProxyHidden()
        if M.escapeProxySyncing then return end
        if not M.escapeProxyArmed then return end
        M.escapeProxyArmed = false
        M.handleEscapeStopSpeech()
    end

    proxy:SetScript("OnHide", onEscapeProxyHidden)
    if type(_G.hooksecurefunc) == "function" then
        _G.hooksecurefunc(proxy, "Hide", onEscapeProxyHidden)
    end

    if type(_G.UISpecialFrames) == "table" then
        local exists = false
        for _, name in ipairs(_G.UISpecialFrames) do
            if name == M.ESCAPE_PROXY_NAME then
                exists = true
                break
            end
        end
        if not exists then
            table.insert(_G.UISpecialFrames, M.ESCAPE_PROXY_NAME)
        end
    end

    M.escapeProxy = proxy
    return proxy
end

function M.syncEscapeProxy()
    if M.handlingEscapeStop then return end
    local want = M.shouldArmEscapeProxy() == true
    if not want and not M.escapeProxy then
        M.escapeProxyArmed = false
        return
    end
    local proxy = M.ensureEscapeProxy()
    if not proxy then
        M.escapeProxyArmed = false
        return
    end
    if want then
        M.escapeProxyArmed = true
        if not proxy:IsShown() then
            proxy:Show()
        end
    else
        M.escapeProxyArmed = false
        if proxy:IsShown() then
            M.escapeProxySyncing = true
            proxy:Hide()
            M.escapeProxySyncing = false
        end
    end
end

finishChatLine = function(line, reason)
    if not line or line.done then return end
    line.done = true
    local now = nowMono()

    if reason == "finished" and line.started and line.chars and line.chars >= 20 and line.voice then
        local secs = now - line.started
        if secs > 0.5 then
            local cps = clamp(line.chars / secs, 6.0, 30.0)
            local known = voiceCpsByTag[line.voice]
            voiceCpsByTag[line.voice] = known and (known * 0.6 + cps * 0.4) or cps
        end
    end

    if line.req then
        line.req.done = true
        removeFromList(ttsPending, line.req)
        if activeTtsReq == line.req then
            activeTtsReq = nil
        end
    end

    if voiceState.current == line then
        if reason == "skipped" then
            stopVoiceAnim()
        else
            voiceState.nativeFinishedAt = voiceState.elapsed
            if voiceFrame then
                applyVoiceProgressVisuals(voiceFrame, line, 1.0, false, voiceState.elapsed)
            end
        end
    end

    if line.isSelf and M.pendingDeferredPanel then
        local pendingSpec = M.pendingDeferredPanel
        local seq = M.deferredPanelSeq
        local function flushDeferred()
            if M.deferredPanelSeq == seq and M.pendingDeferredPanel == pendingSpec then
                if M.hasActiveSelfChatVoice() then return end
                M.pendingDeferredPanel = nil
                pendingSpec.deferAfterSelfChat = false
                ns:ShowCompanionPanel(pendingSpec)
            end
        end
        if _G.C_Timer and _G.C_Timer.After then
            _G.C_Timer.After(0.35, flushDeferred)
        else
            flushDeferred()
        end
    end
    if M.syncEscapeProxy then
        M.syncEscapeProxy()
    end
end

stopDueChatSkip = function()
    local cur = voiceState.current
    local req = cur and cur.req
    if not (req and req.kind == "chat" and req.skip and not req.done and req.utteranceId ~= nil) then
        return false
    end
    if #ttsPending > 0 then
        return false
    end
    local stopped = callNativeStopSpeaking()
    if not stopped then
        req.skip = false
        return false
    end
    voiceHoldUntil = nowMono() + VOICE_SKIP_HOLD
    finishChatLine(cur, "skipped")
    if _G.C_Timer and _G.C_Timer.After then
        _G.C_Timer.After(VOICE_SKIP_HOLD + 0.02, function()
            pumpVoiceQueue()
        end)
    end
    return true
end

local function toggleVoiceEnabled()
    local nextState = not isVoiceEnabled()
    setVoiceEnabled(nextState)
    updateVoiceMuteVisual()
    if not nextState then
        stopAllVoice(false, false)
    end
    fireVoiceControl({ action = "toggle", enabled = nextState })
    chatNotice("Player voice subtitles " .. (nextState and "enabled." or "muted."))
    return nextState
end

local function skipCurrentVoice(notify)
    local cur = voiceState.current
    if not cur then
        pumpVoiceQueue()
        return
    end
    if notify then
        fireVoiceControl({ action = "skip", speaker = cur.speaker, guid = cur.guid })
    end
    if cur.spatialId and not cur.spatialStopped then
        cur.spatialStopped = true
        spatial.removeById(cur.spatialId)
        spatial.fireControl({ op = "skip", id = cur.spatialId, speaker = cur.speaker, guid = cur.guid })
    end
    if voiceState.nativeBound and cur.req and not cur.req.done and voiceState.nativeFinishedAt == nil then
        cur.req.skip = true
        stopDueChatSkip()
        return
    end
    cur.done = true
    stopVoiceAnim()
    pumpVoiceQueue()
end

local function dropSpeakerFromQueues(guid, lowerName)
    for key, q in pairs(speakerQueues) do
        for i = #q.items, 1, -1 do
            local item = q.items[i]
            if (guid and item.guid == guid)
                or (lowerName and item.speaker and string.lower(item.speaker) == lowerName) then
                table.remove(q.items, i)
            end
        end
        if #q.items == 0 then
            speakerQueues[key] = nil
        end
    end
    updateQueueBadge()
end

local function muteSpeaker(speakerName, guid)
    local short = shortSpeakerName(speakerName)
    local lowerName = (short ~= "") and string.lower(short) or nil
    local cleanGuid = safeStr(guid)
    if not lowerName and not cleanGuid then return false end

    if cleanGuid and cleanGuid ~= "" then
        mutedSpeakers[cleanGuid] = lowerName or true
    end
    if lowerName then
        mutedSpeakers[lowerName] = lowerName
        local cached = speakerByName[lowerName]
        if cached and cached.guid then
            mutedSpeakers[cached.guid] = lowerName
            cleanGuid = cleanGuid or cached.guid
        end
    end

    dropSpeakerFromQueues(cleanGuid, lowerName)
    local stoppedSpatial = spatial.removeBySpeaker(cleanGuid, lowerName)

    local cur = voiceState.current
    if cur and ((cleanGuid and cur.guid == cleanGuid)
        or (lowerName and cur.speaker and string.lower(cur.speaker) == lowerName)) then
        if cur.spatialId and stoppedSpatial[cur.spatialId] then
            cur.spatialStopped = true
        end
        skipCurrentVoice(false)
    end

    fireVoiceControl({ action = "mute_speaker", speaker = short ~= "" and short or speakerName, guid = cleanGuid })
    chatNotice("Muted " .. tostring(short ~= "" and short or speakerName or "speaker") .. " for this session.")
    return true
end

local function muteCurrentSpeaker()
    local cur = voiceState.current
    if not cur then return end
    muteSpeaker(cur.speaker, cur.guid)
end

stopAllVoice = function(notify, immediateForCompanion)
    for k in pairs(speakerQueues) do
        speakerQueues[k] = nil
    end
    updateQueueBadge()
    spatial.stopAll(false)

    local cur = voiceState.current
    if cur then
        if cur.spatialId then
            cur.spatialStopped = true
        end
        if immediateForCompanion then
            if cur.req then
                cur.req.done = true
                if cur.req.utteranceId == nil then
                    removeFromList(ttsPending, cur.req)
                end
                if activeTtsReq == cur.req then
                    activeTtsReq = nil
                end
                callNativeStopSpeaking()
            end
            cur.done = true
            stopVoiceAnim()
        else
            skipCurrentVoice(false)
        end
    else
        stopVoiceAnim()
    end

    if notify then
        fireVoiceControl({ action = "stop_all" })
    end
    if M.syncEscapeProxy then
        M.syncEscapeProxy()
    end
end

local function ensureVoiceFrame()
    if voiceFrame then return voiceFrame end
    ensureChatHooks()

    local bar = CreateFrame("Frame", "SquancherVoiceBar", _G.UIParent)
    bar:SetFrameStrata("MEDIUM")
    bar:SetClampedToScreen(false)
    bar:EnableMouse(true)
    bar:Hide()

    local fill = bar:CreateTexture(nil, "BACKGROUND", nil, -8)
    local skin = ns.DarkSkin
    if skin and skin.Panel and skin.StylePanelBackground then
        local border = skin:Panel(bar, "compact", 0)
        skin:StylePanelBackground(fill, border)
        bar.border = border
    else
        fill:SetColorTexture(0.055, 0.055, 0.055, 0.72)
        fill:SetAllPoints(bar)
    end
    bar.fill = fill

    -- 14x14 Class / Raid-Leader icon
    local classIcon = bar:CreateTexture(nil, "ARTWORK")
    classIcon:SetSize(14, 14)
    classIcon:SetPoint("TOPLEFT", bar, "TOPLEFT", 10, -7)
    bar.classIcon = classIcon

    local speakerText = bar:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    speakerText:SetShadowColor(0, 0, 0, 1)
    speakerText:SetShadowOffset(1, -1)
    speakerText:SetJustifyH("LEFT")
    speakerText:SetWordWrap(false)
    speakerText:SetPoint("LEFT", classIcon, "RIGHT", 5, 0)
    bar.speakerText = speakerText

    local channelText = bar:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    channelText:SetShadowColor(0, 0, 0, 1)
    channelText:SetShadowOffset(1, -1)
    channelText:SetJustifyH("LEFT")
    channelText:SetWordWrap(false)
    channelText:SetPoint("LEFT", speakerText, "RIGHT", 6, 0)
    bar.channelText = channelText

    local closeBtn = createMicroButton(
        bar,
        "×",
        function()
            if _G.IsControlKeyDown and _G.IsControlKeyDown() then
                stopAllVoice(true, false)
            else
                skipCurrentVoice(true)
            end
        end,
        "Click: Skip  |  Right-Click bar: Skip  |  Shift+RClick: Mute speaker  |  Ctrl+RClick: Stop all"
    )
    closeBtn:SetPoint("TOPRIGHT", bar, "TOPRIGHT", -9, -8)
    bar.closeBtn = closeBtn

    local muteBtn = createMicroButton(
        bar,
        "V",
        function() toggleVoiceEnabled() end,
        "Toggle player voice subtitles (On / Muted)"
    )
    muteBtn:SetPoint("RIGHT", closeBtn, "LEFT", -4, 0)
    bar.muteBtn = muteBtn

    -- 3-bar gold animated soundwave
    local waveHost = CreateFrame("Frame", nil, bar)
    waveHost:SetSize(12, 12)
    waveHost:SetPoint("RIGHT", muteBtn, "LEFT", -6, 0)
    bar.waveHost = waveHost
    bar.waveBars = {}
    for i = 1, 3 do
        local tex = waveHost:CreateTexture(nil, "ARTWORK")
        tex:SetWidth(2)
        tex:SetHeight(4)
        tex:SetPoint("BOTTOMLEFT", waveHost, "BOTTOMLEFT", (i - 1) * 4, 0)
        bar.waveBars[i] = tex
    end

    -- +N queue count badge next to the soundwave
    local queueBadge = bar:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    queueBadge:SetShadowColor(0, 0, 0, 1)
    queueBadge:SetShadowOffset(1, -1)
    queueBadge:SetJustifyH("RIGHT")
    queueBadge:SetWordWrap(false)
    queueBadge:SetPoint("RIGHT", waveHost, "LEFT", -5, 0)
    queueBadge:SetText("")
    queueBadge:Hide()
    bar.queueBadge = queueBadge

    channelText:SetPoint("RIGHT", queueBadge, "LEFT", -6, 0)

    local bodyText = bar:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    bodyText:SetShadowColor(0, 0, 0, 1)
    bodyText:SetShadowOffset(1, -1)
    bodyText:SetJustifyH("LEFT")
    bodyText:SetJustifyV("TOP")
    bodyText:SetWordWrap(true)
    bodyText:SetPoint("TOPLEFT", bar, "TOPLEFT", 10, -25)
    bar.bodyText = bodyText

    -- Subtle chat-colored 1px bottom progress track + bar
    local progressTrack = bar:CreateTexture(nil, "ARTWORK", nil, 0)
    progressTrack:SetColorTexture(0.02, 0.02, 0.02, 0.55)
    progressTrack:SetHeight(1)
    progressTrack:SetPoint("BOTTOMLEFT", fill, "BOTTOMLEFT", 2, 1)
    progressTrack:SetPoint("BOTTOMRIGHT", fill, "BOTTOMRIGHT", -2, 1)
    bar.progressTrack = progressTrack

    local progressBar = bar:CreateTexture(nil, "ARTWORK", nil, 1)
    progressBar:SetHeight(1)
    progressBar:SetPoint("BOTTOMLEFT", progressTrack, "BOTTOMLEFT", 0, 0)
    progressBar:SetWidth(1)
    bar.progressBar = progressBar

    bar:SetScript("OnEnter", function(self)
        voiceState.mouseOver = true
        cancelVoiceRetract()
        local cur = voiceState.current
        if not (cur and _G.GameTooltip) then return end
        _G.GameTooltip:SetOwner(self, "ANCHOR_TOP")
        _G.GameTooltip:SetText(cur.speaker or "Speaker", cur.r, cur.g, cur.b)
        _G.GameTooltip:AddLine(cur.text or "", 1, 1, 1, true)
        _G.GameTooltip:AddLine("Right-click: Skip line", 0.65, 0.63, 0.58, true)
        _G.GameTooltip:AddLine("Shift+Right-click: Mute speaker", 0.65, 0.63, 0.58, true)
        _G.GameTooltip:AddLine("Ctrl+Right-click: Stop all", 0.65, 0.63, 0.58, true)
        _G.GameTooltip:Show()
    end)

    bar:SetScript("OnLeave", function()
        voiceState.mouseOver = false
        if _G.GameTooltip then _G.GameTooltip:Hide() end
    end)

    bar:SetScript("OnMouseUp", function(_, button)
        if button ~= "RightButton" or not voiceState.current then return end
        if _G.IsControlKeyDown and _G.IsControlKeyDown() then
            stopAllVoice(true, false)
        elseif _G.IsShiftKeyDown and _G.IsShiftKeyDown() then
            muteCurrentSpeaker()
        else
            skipCurrentVoice(true)
        end
    end)

    voiceFrame = bar
    styleVoiceTheme()
    return bar
end

layoutVoiceBar = function()
    local bar = voiceFrame
    if not bar then return end
    ensureChatHooks()

    local target, gapY
    local skin = ns.DarkSkin
    local stackGap = (skin and skin.StackedGap and skin:StackedGap("compact", "compact")) or 0
    if companionFrame and companionFrame:IsShown() then
        target = companionFrame
        gapY = stackGap
    elseif companionOptionsFrame and companionOptionsFrame:IsShown() then
        target = companionOptionsFrame
        gapY = stackGap
    else
        target = getChatAnchor()
        gapY = stackGap
    end

    local _, width = placeAboveTarget(bar, target, gapY)
    local textW = math.max(140, width - 20)
    bar.bodyText:SetWidth(textW)
    local bodyH = math.max(12, math.ceil(bar.bodyText:GetStringHeight() or 12))
    local totalH = clamp(25 + bodyH + 10, 44, 120)
    bar:SetHeight(totalH)
end

local function estimateChatDuration(item)
    if item.duration and item.duration > 0 then
        return item.duration
    end
    local chars = item.chars or #(item.speakText or item.text or "")
    local cps = (item.voice and voiceCpsByTag[item.voice]) or VOICE_DEFAULT_CPS
    return clamp(chars / cps, 1.2, 14.0)
end

local function displayVoiceItem(item)
    local bar = ensureVoiceFrame()
    cancelVoiceRetract()
    local wasShown = bar:IsShown()
    local estDur = estimateChatDuration(item)
    item.estimate = estDur
    item.words = item.words or (ns.VoiceText and ns.VoiceText.Words(item.text)) or {}

    voiceState.current = item
    voiceState.elapsed = 0
    voiceState.lingerElapsed = 0
    voiceState.closing = false
    voiceState.speakDuration = estDur
    voiceState.totalDuration = VOICE_FADE_IN + estDur + VOICE_LINGER + VOICE_FADE_OUT
    voiceState.nativeBound = false
    voiceState.nativeFinishedAt = nil
    voiceState.nativeMaxTimeout = math.max(NATIVE_CHAT_MAX_TIMEOUT, estDur * 1.5 + 6.0)
    voiceState.lastSaidCount = -1
    voiceState.showingLoading = false

    setVoiceBarIcon(bar.classIcon, item.classFile, item.channelKey)
    bar.speakerText:SetText(item.speaker or "Speaker")
    bar.speakerText:SetTextColor(item.r, item.g, item.b, 1)

    local tag = item.channelTag
    if tag and tag ~= "" then
        bar.channelText:SetText("[" .. tag .. "]")
        bar.channelText:SetTextColor(item.chanR * 0.88, item.chanG * 0.88, item.chanB * 0.88, 0.88)
        bar.channelText:Show()
    else
        bar.channelText:SetText("")
        bar.channelText:Hide()
    end

    if #item.words > 0 then
        bar.bodyText:SetText(paintWords(item.words, 0))
        voiceState.lastSaidCount = 0
    else
        bar.bodyText:SetText(item.text)
    end
    bar.progressBar:SetColorTexture(item.chanR, item.chanG, item.chanB, 0.90)
    bar.progressBar:SetWidth(1)
    updateVoiceMuteVisual()
    updateQueueBadge()
    layoutVoiceBar()

    if not wasShown and ns.DrawerMotion and ns.DrawerMotion.Open then
        voiceState.usedDrawerOpen = true
        bar:SetAlpha(1)
        bar:Show()
        local anchor = (companionFrame and companionFrame:IsShown()) and companionFrame or getChatAnchor()
        ns.DrawerMotion:Open(bar, anchor, bar, "compact")
    else
        voiceState.usedDrawerOpen = wasShown and true or false
        bar:SetAlpha(wasShown and 1 or 0)
        bar:Show()
    end
    bar:SetScript("OnUpdate", onVoiceUpdate)

    -- Serialize spatial and native SAPI5 voices cleanly: never talk over a previous speaker.
    if item.spatialPending and not item.spatialDispatched and not item.done then
        spatial.stopAll(false)
        spatial.schedule(item)
    elseif item.nativeSpeak then
        spatial.stopAll(false)
    end

    local voiceId = item.nativeSpeak and getNativeVoiceId() or nil
    local vol = computeVoiceVolume(item.channelKey or "say")
    if voiceId ~= nil and vol > 0 and not M.isCompanionVoiceBlocking() then
        local speakText = item.speakText
        if type(speakText) == "string" and speakText ~= "" then
            local voiceTag = item.voice or resolveVoiceTag(item.race, item.sex, item.speaker)
            item.voice = voiceTag
            local now = nowMono()
            local req = {
                kind = "chat",
                chatLine = item,
                requested = now,
                started = nil,
                done = false,
                utteranceId = nil,
                claimed = nil,
                duration = estDur,
                hasExactDuration = false,
                deadline = now + estDur * 1.5 + 5,
                skip = false,
            }
            item.req = req
            item.requested = now
            ttsPending[#ttsPending + 1] = req
            activeTtsReq = req
            voiceState.nativeBound = true
            voiceState.nativeFinishedAt = nil

            local ok = callNativeSpeakText(voiceId, "OBSSPEAK:" .. voiceTag .. ":" .. speakText, vol, false)
            if not ok then
                req.done = true
                removeFromList(ttsPending, req)
                if activeTtsReq == req then activeTtsReq = nil end
                item.req = nil
                voiceState.nativeBound = false
            end
        end
    end
    if M.syncEscapeProxy then
        M.syncEscapeProxy()
    end
end

local function pruneStaleQueued(now)
    for key, q in pairs(speakerQueues) do
        while q.items[1] do
            local head = q.items[1]
            local ttl = isLeadOrWarning(head.channelKey) and VOICE_STALE_TTL_LEAD or VOICE_STALE_TTL
            if (now - (head.at or now)) > ttl then
                table.remove(q.items, 1)
            else
                break
            end
        end
        if #q.items == 0 then
            speakerQueues[key] = nil
        end
    end
end

local function pumpVoiceQueueOnce()
    local now = nowMono()
    if voiceState.current ~= nil or M.isCompanionVoiceBlocking() or now < voiceHoldUntil then
        return
    end
    if activeTtsReq ~= nil and not activeTtsReq.done then
        return
    end

    pruneStaleQueued(now)
    updateQueueBadge()

    local bestQueue, bestLine = nil, nil
    for _, q in pairs(speakerQueues) do
        local first = q.items[1]
        if first then
            local p = first.priority or 1
            local bestP = bestLine and (bestLine.priority or 1) or -1
            if not bestLine or p > bestP or (p == bestP and (first.at or 0) < (bestLine.at or 0)) then
                bestQueue, bestLine = q, first
            end
        end
    end

    if not bestQueue or not bestLine then
        return
    end

    table.remove(bestQueue.items, 1)
    if #bestQueue.items == 0 then
        speakerQueues[bestQueue.key] = nil
    end
    displayVoiceItem(bestLine)
end

pumpVoiceQueue = function()
    if pumpingQueue then
        pumpQueueAgain = true
        return
    end
    pumpingQueue = true
    repeat
        pumpQueueAgain = false
        pcall(pumpVoiceQueueOnce)
    until not pumpQueueAgain
    pumpingQueue = false
end

local function enqueueVoiceItem(item, urgent)
    local now = nowMono()
    item.at = item.at or now
    item.priority = item.priority or channelPriority(item.channelKey)
    item.speakerKey = item.speakerKey or item.guid or string.lower(item.speaker or "?")
    item.chars = item.chars or #(item.speakText or item.text or "")

    if urgent then
        if voiceState.current and voiceState.current.req then
            local oldReq = voiceState.current.req
            oldReq.done = true
            if oldReq.utteranceId == nil then
                removeFromList(ttsPending, oldReq)
            end
            if activeTtsReq == oldReq then activeTtsReq = nil end
            callNativeStopSpeaking()
        end
        displayVoiceItem(item)
        return
    end

    local q = speakerQueues[item.speakerKey]
    if not q then
        q = { key = item.speakerKey, items = {} }
        speakerQueues[item.speakerKey] = q
    end

    -- Insert after items of equal or higher priority, ahead of lower-priority ones.
    local insertAt = 1
    while q.items[insertAt] and (q.items[insertAt].priority or 1) >= item.priority do
        insertAt = insertAt + 1
    end
    table.insert(q.items, insertAt, item)

    -- Cap per-speaker queue at MAX_PER_SPEAKER (4), dropping oldest lowest-priority line.
    while #q.items > MAX_PER_SPEAKER do
        local dropIdx = 1
        local dropP = q.items[1].priority or 1
        for i = 2, #q.items do
            local p = q.items[i].priority or 1
            if p < dropP then
                dropP = p
                dropIdx = i
            end
        end
        table.remove(q.items, dropIdx)
    end

    updateQueueBadge()
    pumpVoiceQueue()
    if M.syncEscapeProxy then
        M.syncEscapeProxy()
    end
end

local function cleanPlayerChatText(raw, race, chanKey, allowFallback)
    local cfg = ensureVoiceConfig()
    if ns.VoiceText and type(ns.VoiceText.Clean) == "function" then
        local spoken, display = ns.VoiceText.Clean(raw, race and { race = race } or nil, chanKey, {
            greetings = cfg.greetings ~= false,
            skipForeign = cfg.skipForeign ~= false,
        })
        if spoken and display then
            return spoken, display
        end
        if not allowFallback then
            return nil, nil
        end
    end
    local plain = stripChatEscapes(raw)
    if plain == "" then return nil, nil end
    return plain, plain
end

function ns:ShowVoiceSubtitle(specOrJson)
    local spec, err = decodeSpec(specOrJson)
    if not spec then return false, err end

    local rawText = tostring(spec.text or spec.message or "")
    if trim(rawText) == "" then return false, "empty subtitle text" end

    local speaker = shortSpeakerName(tostring(spec.speaker or spec.sender or "Speaker"))
    if speaker == "" then speaker = "Speaker" end

    local chanKey = string.lower(trim(tostring(spec.channel or "say")))
    local chanMeta = CHANNEL_BY_KEY[chanKey] or CHANNEL_BY_KEY.say
    local channelTag = trim(tostring(spec.channelTag or chanMeta.tag or spec.channel or ""))
    local guid = safeStr(spec.guid)
    local r, g, b, resolvedClass, resolvedRace, resolvedSex = resolveSpeakerMeta(guid, speaker, spec.classFile, chanMeta, spec.color)
    local finalRace = safeStr(spec.race) or resolvedRace
    local finalSex = spec.sex or resolvedSex

    local spoken, display = cleanPlayerChatText(rawText, finalRace, chanMeta.key, true)
    if not display or display == "" then return false, "empty subtitle text" end

    local duration = tonumber(spec.duration)
    if duration then duration = clamp(duration, 1.0, 20.0) end

    local wantNative = (spec.speakInGame == true) and (getNativeVoiceId() ~= nil)
    local voiceTag = safeStr(spec.voice) or (wantNative and resolveVoiceTag(finalRace, finalSex, speaker) or nil)

    enqueueVoiceItem({
        speaker = speaker,
        text = display,
        guid = guid,
        classFile = resolvedClass,
        race = finalRace,
        sex = finalSex,
        voice = voiceTag,
        speakText = wantNative and spoken or nil,
        nativeSpeak = (wantNative and spoken ~= nil and spoken ~= ""),
        channelKey = chanMeta.key,
        channelTag = channelTag,
        priority = chanMeta.priority,
        r = r, g = g, b = b,
        chanR = chanMeta.r,
        chanG = chanMeta.g,
        chanB = chanMeta.b,
        duration = duration,
    }, spec.urgent == true)
    return true
end

function ns:ClearVoiceSubtitle()
    stopAllVoice(false, false)
end

function ns:RegisterCompanionBridge(handlers)
    if handlers == nil then
        bridge.onSelect = nil
        bridge.onVoiceControl = nil
        bridge.onVoiceFinished = nil
        bridge.isSilentVoiceId = nil
        bridge.onSpatialSpeak = nil
        bridge.onSpatialPose = nil
        bridge.onSpatialControl = nil
        bridge.onRoleplayChanged = nil
        bridge.onReaderToggle = nil
        bridge.extra = nil
        bridge.voiceActive = false
        spatial.stopAll(false)
        return
    end
    if type(handlers) ~= "table" then return end
    bridge.onSelect = type(handlers.onSelect) == "function" and handlers.onSelect or nil
    bridge.onVoiceControl = type(handlers.onVoiceControl) == "function" and handlers.onVoiceControl or nil
    bridge.onVoiceFinished = type(handlers.onVoiceFinished) == "function" and handlers.onVoiceFinished or nil
    bridge.isSilentVoiceId = type(handlers.isSilentVoiceId) == "function" and handlers.isSilentVoiceId or nil
    bridge.onSpatialSpeak = type(handlers.onSpatialSpeak) == "function" and handlers.onSpatialSpeak or nil
    bridge.onSpatialPose = type(handlers.onSpatialPose) == "function" and handlers.onSpatialPose or nil
    bridge.onSpatialControl = type(handlers.onSpatialControl) == "function" and handlers.onSpatialControl or nil
    bridge.onRoleplayChanged = type(handlers.onRoleplayChanged) == "function" and handlers.onRoleplayChanged or nil
    bridge.onReaderToggle = type(handlers.onReaderToggle) == "function" and handlers.onReaderToggle or nil
    local extra = {}
    for k, v in pairs(handlers) do
        if type(k) == "string" and type(v) == "function" and bridge[k] == nil then
            extra[k] = v
        end
    end
    bridge.extra = next(extra) and extra or nil
    bridge.voiceActive = handlers.voiceActive == true
    updateVoiceMuteVisual()
end

-- ---------------------------------------------------------------------------
-- Live theme subscription & WoW event listeners
-- ---------------------------------------------------------------------------

if ns.DarkSkin and ns.DarkSkin.OnTheme then
    ns.DarkSkin:OnTheme(function()
        styleCompanionTheme()
        styleVoiceTheme()
        queueLayout()
    end)
end

local function finishTtsRequest(req, isFailed, reason)
    if not req or req.done then return end
    req.done = true
    removeFromList(ttsPending, req)
    if activeTtsReq == req then
        activeTtsReq = nil
    end

    if req.kind == "companion" then
        if companionSpeech.activeReq ~= req then
            return
        end
        companionSpeech.activeReq = nil
        if not isFailed and companionSpeech.segments and companionSpeech.segmentIndex < #companionSpeech.segments then
            if speakCompanionSegment(companionSpeech.segmentIndex + 1, nil) then
                return
            end
        end
        completeNativeCompanionSpeech(true, isFailed == true)
    elseif req.kind == "chat" then
        if req.chatLine then
            finishChatLine(req.chatLine, reason or (isFailed and "failed" or "finished"))
        end
    end
end

local function handleNativeTtsUpdate(status, id)
    local req = claimUtterance(safeNum(id))
    local st = safeNum(status)
    if req and st ~= nil and not TTS_UPDATE_FINE[st] then
        finishTtsRequest(req, true, "status " .. tostring(st))
    end
    stopDueChatSkip()
end

local function handleNativeTtsStarted(...)
    local count = select("#", ...)
    local id, durationMS = nil, nil
    if count >= 3 then
        -- WoW Forever: (consumers, id, durationMS, destination)
        id = safeNum(select(2, ...))
        durationMS = safeNum(select(3, ...))
    elseif count >= 1 then
        -- Midnight / modern: (id)
        id = safeNum((...))
    end

    local req = claimUtterance(id)
    if req and not req.done then
        if req.kind == "external" then
            return
        end
        local now = nowMono()
        req.started = now
        if durationMS and durationMS > 0 then
            req.duration = durationMS / 1000
            req.hasExactDuration = true
        end
        req.deadline = now + req.duration * 1.5 + 5

        if req.kind == "companion" and companionSpeech.activeReq == req then
            companionSpeech.awaitingNativeStart = false
            companionSpeech.awaitingSegmentStart = false
            companionSpeech.active = true
            companionSpeech.speakStartAt = now
            companionSpeech.estimatedDuration = req.duration
            companionSpeech.speakEndAt = now + req.duration + NATIVE_COMPANION_SAFETY_MARGIN
            companionSpeech.nextTalkAt = now + TALK_RETRIGGER_INTERVAL
            companionSpeech.waveAlpha = 1
            setReticleVoiceState("speaking", req.duration + 6.0)
            if companionFrame then
                if companionFrame.waveBadge then
                    companionFrame.waveBadge:SetAlpha(1)
                    companionFrame.waveBadge:Show()
                end
                local nSegs = (type(companionSpeech.segments) == "table" and #companionSpeech.segments > 0)
                    and #companionSpeech.segments or 1
                local segIdx = clamp(companionSpeech.segmentIndex or 1, 1, nSegs)
                M.updateCompanionProgressBar(companionFrame, math.max(0.01, (segIdx - 1) / nSegs), true)
                applyPortraitAnimation(true)
                if companionFrame:IsShown() then
                    companionFrame:SetScript("OnUpdate", onCompanionUpdate)
                end
            end
        elseif req.kind == "chat" and req.chatLine and voiceState.current == req.chatLine then
            req.chatLine.started = now
            req.chatLine.estimate = req.duration
            voiceState.speakDuration = req.duration
            voiceState.nativeFinishedAt = nil
            voiceState.nativeMaxTimeout = math.max(NATIVE_CHAT_MAX_TIMEOUT, req.duration * 1.5 + 6.0)
            if voiceFrame then
                applyVoiceProgressVisuals(voiceFrame, req.chatLine, 0.01, true, voiceState.elapsed)
            end
        end
    end
    stopDueChatSkip()
end

local function handleNativeTtsFinished(isFailed, ...)
    local count = select("#", ...)
    local id = nil
    if isFailed then
        -- VOICE_CHAT_TTS_PLAYBACK_FAILED: (id, status)
        id = safeNum((...))
    elseif count >= 3 then
        -- WoW Forever: (consumers, id, ...)
        id = safeNum(select(2, ...))
    elseif count >= 1 then
        id = safeNum((...))
    end

    -- Only finish an already-claimed utterance ID on normal FINISHED so a stray
    -- telemetry/overlap FINISHED event never pops and chops an unstarted request.
    local req = (type(id) == "number") and ttsById[id] or nil
    if not req and isFailed then
        req = claimUtterance(id)
    end
    if req and not req.done then
        finishTtsRequest(req, isFailed, isFailed and "failed" or "finished")
    end
    stopDueChatSkip()
end

local function muteBuiltInLineChime()
    if type(_G.MuteSoundFile) == "function" then
        pcall(_G.MuteSoundFile, VOICE_LINE_SOUND_ID)
    end
end

local function disableBlizzardChatTtsOnce()
    if checkedBlizzTts or not isVoiceEnabled() then return end
    checkedBlizzTts = true
    if type(_G.GetCVarBool) ~= "function" or type(_G.SetCVar) ~= "function" then return end
    local ok, enabled = pcall(_G.GetCVarBool, "textToSpeech")
    if ok and enabled then
        pcall(_G.SetCVar, "textToSpeech", "0")
        chatNotice("Turned off Blizzard Text to Speech to avoid double playback.")
    end
end

local function shouldNarrateSelfChat()
    if type(ns.GetRoleplaySettings) == "function" then
        local ok, rp = pcall(ns.GetRoleplaySettings, ns)
        if ok and type(rp) == "table" then
            if rp.roleplayActive == false then return false end
            if rp.narrateSelfChat == false then return false end
            return true
        end
    end
    return true
end

local function handleIncomingChat(event, msg, author, language, _, _, _, _, channelNumber, _, _, _, guid)
    if not isVoiceEnabled() then return end
    local rawKind = CHAT_EVENT_KIND[event]
    if not rawKind then return end

    local cfg = ensureVoiceConfig()
    if cfg.knownLanguages == true and not speaksLanguage(language) then
        return
    end

    local isWhisperOut = (rawKind == "whisper_out")
    local chanKey = isWhisperOut and "whisper" or rawKind
    if rawKind == "channel" then
        local num = safeNum(channelNumber)
        if num == 1 then
            chanKey = "general"
        elseif num == 2 then
            chanKey = "trade"
        else
            return
        end
    elseif rawKind == "instance" then
        chanKey = (_G.IsInRaid and _G.IsInRaid()) and "raid" or "party"
    elseif rawKind == "instanceLead" then
        chanKey = (_G.IsInRaid and _G.IsInRaid()) and "lead" or "party"
    end

    local chanMeta = CHANNEL_BY_KEY[chanKey]
    if not chanMeta or not getChannelEnabled(chanMeta.key) then return end

    local rawStr = safeStr(msg)
    if not rawStr or rawStr == "" then return end
    local strippedPreview = stripChatEscapes(rawStr)
    if strippedPreview == "" then return end
    local first = string.sub(strippedPreview, 1, 1)
    if first == "!" or first == "/" then return end

    local selfGuid = _G.UnitGUID and safeStr(_G.UnitGUID("player"))
    local selfName = _G.UnitName and safeStr(_G.UnitName("player"))
    local cleanGuid = safeStr(guid)
    local speaker = shortSpeakerName(author)
    local channelTag = chanMeta.tag
    local isSelf = false

    if isWhisperOut then
        isSelf = true
        local recipient = speaker
        speaker = (selfName and selfName ~= "") and selfName or "Player"
        cleanGuid = selfGuid
        if recipient ~= "" then
            channelTag = "To " .. recipient
        end
    else
        if speaker == "" then return end
        isSelf = (selfGuid and cleanGuid and cleanGuid == selfGuid)
            or (not cleanGuid and selfName and string.lower(speaker) == string.lower(selfName))
    end

    -- Self-messages narrate in the character's voice when Roleplay is active
    -- and the channel is enabled for voice ingestion; otherwise skip them.
    if isSelf then
        if not shouldNarrateSelfChat() then return end
        cacheUnitSpeaker("player")
    else
        -- Skip session-muted speakers
        local lowerSpeaker = string.lower(speaker)
        if (cleanGuid and mutedSpeakers[cleanGuid]) or mutedSpeakers[lowerSpeaker] then
            return
        end
    end

    local r, g, b, classFile, race, sex = resolveSpeakerMeta(cleanGuid, speaker, nil, chanMeta, nil)
    local spoken, display = cleanPlayerChatText(rawStr, race, chanMeta.key, isSelf)
    if not spoken or not display then return end

    -- Player's own /say and /yell narrate directly through centered native voice
    -- rather than distance-attenuated 3D spatial reverb.
    local isSpatial = (not isSelf)
        and (type(bridge.onSpatialSpeak) == "function")
        and (chanMeta.key == "say" or chanMeta.key == "yell")
    local hasNative = (not isSpatial) and (getNativeVoiceId() ~= nil)
    local voiceTag = (isSpatial or hasNative) and resolveVoiceTag(race, sex, speaker) or nil
    local item = {
        speaker = speaker,
        isSelf = isSelf,
        text = display,
        rawMessage = isSpatial and rawStr or nil,
        guid = cleanGuid,
        classFile = classFile,
        race = race,
        sex = sex,
        voice = voiceTag,
        speakText = (isSpatial or hasNative) and spoken or nil,
        nativeSpeak = (hasNative and spoken ~= ""),
        channelKey = chanMeta.key,
        channelTag = channelTag,
        priority = chanMeta.priority,
        r = r, g = g, b = b,
        chanR = chanMeta.r,
        chanG = chanMeta.g,
        chanB = chanMeta.b,
    }
    if isSpatial and spoken ~= "" then
        spatial.nextId = spatial.nextId + 1
        item.spatialId = spatial.nextId
        -- Always queue spatial /say & /yell through the single serialized voice queue
        -- (displayVoiceItem dispatches spatial one speaker at a time, never overrunning chat!).
        item.spatialPending = true
    end
    enqueueVoiceItem(item, false)
end

local events = CreateFrame("Frame")
events:RegisterEvent("PLAYER_LOGIN")
events:RegisterEvent("PLAYER_ENTERING_WORLD")
events:RegisterEvent("PLAYER_REGEN_DISABLED")
events:RegisterEvent("PLAYER_REGEN_ENABLED")
pcall(events.RegisterEvent, events, "PLAYER_LOGOUT")
pcall(events.RegisterEvent, events, "GROUP_ROSTER_UPDATE")
pcall(events.RegisterEvent, events, "PLAYER_TARGET_CHANGED")
pcall(events.RegisterEvent, events, "UPDATE_MOUSEOVER_UNIT")
pcall(events.RegisterEvent, events, "UNIT_MODEL_CHANGED")
pcall(events.RegisterEvent, events, "UNIT_PORTRAIT_UPDATE")
pcall(events.RegisterEvent, events, "VOICE_CHAT_TTS_VOICES_UPDATE")
pcall(events.RegisterEvent, events, "VOICE_CHAT_TTS_SPEAK_TEXT_UPDATE")
pcall(events.RegisterEvent, events, "VOICE_CHAT_TTS_PLAYBACK_STARTED")
pcall(events.RegisterEvent, events, "VOICE_CHAT_TTS_PLAYBACK_FINISHED")
pcall(events.RegisterEvent, events, "VOICE_CHAT_TTS_PLAYBACK_FAILED")
for _, evt in ipairs(CHAT_EVENT_LIST) do
    pcall(events.RegisterEvent, events, evt)
end

local watchAccum = 0
events:SetScript("OnUpdate", function(_, elapsed)
    watchAccum = watchAccum + clamp(safeNum(elapsed) or 0, 0, 0.25)
    if watchAccum < 0.20 then return end
    watchAccum = 0
    stopDueChatSkip()
    if voiceState.current or totalQueuedCount() > 0 or voiceHoldUntil > 0 then
        local now = nowMono()
        local cur = voiceState.current
        if cur and cur.req and not cur.req.done and cur.req.deadline and now >= cur.req.deadline then
            finishChatLine(cur, "timeout")
        end
        if voiceHoldUntil > 0 and now >= voiceHoldUntil then
            voiceHoldUntil = 0
        end
        pumpVoiceQueue()
    end
    if M.escapeProxyArmed and M.syncEscapeProxy then
        M.syncEscapeProxy()
    end
end)

events:SetScript("OnEvent", function(_, event, ...)
    if event == "PLAYER_LOGIN" then
        ensureVoiceConfig()
        ensureSpeakTextHook()
        M.ensureSpokenPlayersHook()
        M.ensureEscapeProxy()
        refreshNativeVoice()
        muteBuiltInLineChime()
        cacheGroupRoster()
        ensureChatHooks()
        queueLayout()
        M.syncEscapeProxy()
        return
    elseif event == "PLAYER_ENTERING_WORLD" then
        ensureVoiceConfig()
        ensureSpeakTextHook()
        M.ensureSpokenPlayersHook()
        refreshNativeVoice()
        muteBuiltInLineChime()
        disableBlizzardChatTtsOnce()
        spatial.stopAll(false)
        cacheGroupRoster()
        ensureChatHooks()
        queueLayout()
        return
    elseif event == "PLAYER_LOGOUT" then
        if M.voiceDuck and M.voiceDuck.pausedSpoken then
            M.voiceDuck.pausedSpoken = false
            local spoken = _G.Spoken
            if type(spoken) == "table" and type(spoken.Resume) == "function" then
                pcall(spoken.Resume, spoken)
            end
        end
        return
    elseif event == "GROUP_ROSTER_UPDATE" then
        cacheGroupRoster()
        return
    elseif event == "PLAYER_TARGET_CHANGED" then
        cacheUnitSpeaker("target")
        return
    elseif event == "UPDATE_MOUSEOVER_UNIT" then
        cacheUnitSpeaker("mouseover")
        return
    elseif event == "VOICE_CHAT_TTS_VOICES_UPDATE" then
        refreshNativeVoice()
        return
    elseif event == "VOICE_CHAT_TTS_SPEAK_TEXT_UPDATE" then
        pcall(handleNativeTtsUpdate, ...)
        return
    elseif event == "VOICE_CHAT_TTS_PLAYBACK_STARTED" then
        pcall(handleNativeTtsStarted, ...)
        return
    elseif event == "VOICE_CHAT_TTS_PLAYBACK_FINISHED" then
        pcall(handleNativeTtsFinished, false, ...)
        return
    elseif event == "VOICE_CHAT_TTS_PLAYBACK_FAILED" then
        pcall(handleNativeTtsFinished, true, ...)
        return
    elseif event == "PLAYER_REGEN_DISABLED" then
        -- Instantly dismiss communication blue + Squancher & Choices menus on combat entry.
        local wasTalking = companionSpeech.active
            or companionSpeech.awaitingNativeStart
            or companionSpeech.awaitingSegmentStart
            or (companionSpeech.activeReq ~= nil)
        if M.voiceDuck then
            M.voiceDuck.retractingForTurn = false
        end
        setReticleVoiceState("idle", nil, true)
        retractOptionsDrawer(true)
        if companionFrame and (companionFrame:IsShown() or companionSpeech.closing) then
            if ns.DrawerMotion and ns.DrawerMotion.CancelClose then
                ns.DrawerMotion:CancelClose(companionFrame)
            end
            companionSpeech.closing = false
            companionSpeech.wantFollowUp = false
            archiveCompanionSpeechToChat(currentSpec)
            companionFrame:Hide()
        else
            companionSpeech.wantFollowUp = false
            companionSpeech.active = false
            companionSpeech.nativeBound = false
            companionSpeech.awaitingNativeStart = false
            companionSpeech.awaitingSegmentStart = false
            if companionSpeech.activeReq then
                abortActiveCompanionReq(true)
            end
        end
        if M.resumeVoicesAfterCompanion then
            M.resumeVoicesAfterCompanion(wasTalking == true)
        end
        if M.syncEscapeProxy then
            M.syncEscapeProxy()
        end
        return
    elseif event == "PLAYER_REGEN_ENABLED" then
        ensureChatHooks()
        if layoutDeferred then
            layoutDeferred = false
            queueLayout()
        end
        return
    elseif event == "UNIT_MODEL_CHANGED" or event == "UNIT_PORTRAIT_UPDATE" then
        local unit = ...
        local targetUnit = (companionFrame and companionFrame.portraitUnit) or "player"
        if companionFrame and companionFrame:IsShown() and (unit == "player" or unit == targetUnit) then
            refreshPortraitModel(targetUnit)
        end
        return
    end
    pcall(handleIncomingChat, event, ...)
end)

Drawer.PumpVoiceQueue = pumpVoiceQueue
Drawer.getItemIconTexture = M.getItemIconTexture
Drawer.formatWowItemLink = M.formatWowItemLink
Drawer.applyWaypoint = M.applyWaypoint

function Drawer:GetFrame()
    return companionFrame
end

function Drawer:GetOptionsFrame()
    return companionOptionsFrame
end

function Drawer:IsShown()
    return companionFrame ~= nil and companionFrame:IsShown() == true
end

function Drawer:IsSpeaking()
    return (companionSpeech.active == true)
        or (companionSpeech.awaitingNativeStart == true)
        or (companionSpeech.awaitingSegmentStart == true)
end

function Drawer:GetVoiceState()
    if self:IsSpeaking() then return "speaking" end
    if companionFrame and companionFrame.thinking then return "thinking" end
    return M.lastVoiceState or "idle"
end

function Drawer:HasLastSpeech()
    return type(currentSpec) == "table" or type(lastSpec) == "table"
end

function Drawer:GetRightWingGeom()
    return M._lastRightWingGeom
end

function Drawer:GetActiveChoicesCount()
    if M.panelDismissed then return 0 end
    if type(M.activeOptions) == "table" and #M.activeOptions > 0 then
        return #M.activeOptions
    end
    if type(currentSpec) == "table" and type(currentSpec.options) == "table" and #currentSpec.options > 0 then
        return math.min(MAX_OPTIONS, #currentSpec.options)
    end
    return 0
end

function Drawer:SyncLayout()
    if companionFrame and companionFrame:IsShown() and type(layoutCompanionDrawer) == "function" then
        layoutCompanionDrawer()
    end
end

function Drawer:RecallSpeech()
    local frame = ensureCompanionFrame()
    if frame:IsShown() then
        layoutCompanionDrawer()
        return true
    end
    local spec = currentSpec or lastSpec
    if type(spec) ~= "table" then
        spec = {
            id = "squancher-idle-greeting",
            title = "Squancher",
            speaker = "Squancher",
            display = "Standing by above chat. Speak to me or ask about quests, routes, gear upgrades, or dungeon drops.",
            speaking = false,
            speakInGame = false,
            autoHide = false,
        }
    end
    M._recallingSpeech = true
    local ok = ns:ShowCompanionPanel(spec)
    M._recallingSpeech = false
    return ok == true
end

function Drawer:DismissSpeechToCharacter(opts)
    opts = type(opts) == "table" and opts or {}
    if not (companionFrame and companionFrame:IsShown()) then
        if ns.CharacterDock and type(ns.CharacterDock.SyncRightWing) == "function" then
            pcall(ns.CharacterDock.SyncRightWing, ns.CharacterDock)
        end
        return false
    end
    if ns.DrawerMotion and ns.DrawerMotion.CancelClose then
        ns.DrawerMotion:CancelClose(companionFrame)
        if companionOptionsFrame then
            ns.DrawerMotion:CancelClose(companionOptionsFrame)
        end
    end
    companionSpeech.closing = false
    local prevKeepAudio = M.keepAudioOnHide
    local prevKeepLoot = M.keepLootOnHide
    M.keepAudioOnHide = (opts.stopAudio ~= true)
    M.keepLootOnHide = (opts.keepLoot ~= false)
    companionFrame:Hide()
    M.keepAudioOnHide = prevKeepAudio
    M.keepLootOnHide = prevKeepLoot
    if ns.CharacterDock and type(ns.CharacterDock.SyncRightWing) == "function" then
        pcall(ns.CharacterDock.SyncRightWing, ns.CharacterDock)
    end
    return true
end

function Drawer:OpenActiveLoot()
    if type(M.openActiveLootCatalog) == "function"
        and type(currentSpec) == "table"
        and type(currentSpec.catalog) == "table"
        and type(currentSpec.catalog.items) == "table"
        and #currentSpec.catalog.items > 0 then
        M.openActiveLootCatalog()
        return true
    end
    if ns.CompanionLootDrawer and type(ns.CompanionLootDrawer.ReopenLast) == "function" then
        local geom = (ns.CharacterDock and type(ns.CharacterDock.GetRightWingGeom) == "function"
            and ns.CharacterDock:GetRightWingGeom()) or M._lastRightWingGeom or {}
        local anchor = (companionFrame and companionFrame:IsShown()) and companionFrame or nil
        return ns.CompanionLootDrawer:ReopenLast(anchor, {
            width = geom.width,
            height = geom.height,
            botOffset = geom.botOffset,
            rectOverride = (not anchor and geom.left and geom.bottom) and { left = geom.left, bottom = geom.bottom } or nil,
        })
    end
    return false
end

function Drawer:ShowActiveChoices()
    if self:GetActiveChoicesCount() <= 0 then return false end
    ensureCompanionFrame()
    local optFrame = companionOptionsFrame
    if not optFrame then return false end

    if type(currentSpec) == "table" then
        layoutCompanionDrawer()
    end

    if ns.DrawerMotion and ns.DrawerMotion.CancelClose then
        ns.DrawerMotion:CancelClose(optFrame)
    end

    M.syncDockStrata()
    optFrame:SetAlpha(1)
    optFrame:Show()
    if ns.CompanionLootDrawer and ns.CompanionLootDrawer:IsShown() then
        ns.CompanionLootDrawer:Hide(true)
    end
    return true
end

function Drawer:OpenActiveChoices()
    return self:ShowActiveChoices()
end

function Drawer:GetActiveOptions()
    if not self:IsShown() then return {} end
    return M.activeOptions
end

function Drawer:SetExternalHover(idx, active)
    M.setOptionHoverPair(idx, active == true, true)
end

function Drawer:InvokeOption(idx)
    local card = optionCards[idx]
    if card and card.optionData then
        onOptionClicked(card)
        return true
    end
    return false
end

function Drawer:RegisterOptionsListener(fn)
    if type(fn) ~= "function" then return end
    for i = 1, #M.optionsListeners do
        if M.optionsListeners[i] == fn then return end
    end
    M.optionsListeners[#M.optionsListeners + 1] = fn
end

function Drawer:RegisterHoverListener(fn)
    if type(fn) ~= "function" then return end
    for i = 1, #M.hoverListeners do
        if M.hoverListeners[i] == fn then return end
    end
    M.hoverListeners[#M.hoverListeners + 1] = fn
end

function Drawer:ResolveMapID(zoneOrId)
    return resolveFallbackMap(zoneOrId)
end

function Drawer:GetPortraitFrame()
    return companionFrame and companionFrame.portraitFrame or nil
end

-- ---------------------------------------------------------------------------
-- Slash commands: /sqcompanion and /sqvoice
-- ---------------------------------------------------------------------------

function ns:ShowCompanionDemo()
    ns:ShowCompanionPanel({
        id = "demo-panel",
        title = "What's the play?",
        speaker = (_G.UnitName and safeStr(_G.UnitName("player"))) or "Companion",
        speech = "Three clean moves from Razor Hill. Hit Wreckage Search along the Durotar coast, climb Thunder Ridge for Dark Storms, or ride north to Orgrimmar to check upgrades.",
        speaking = true,
        speakInGame = false,
        voice = "wow_orc_male",
        speakDuration = 5.0,
        options = {
            {
                id = 1,
                label = "Wreckage Search",
                detail = "Finish **From The Wreckage** along the Durotar coast and grab the gnomish tools.",
                kind = "waypoint",
                tag = "Waypoint",
                waypoint = { zone = "Durotar", x = 63.3, y = 57.4, label = "Wreckage Search" },
            },
            {
                id = 2,
                label = "Dark Storms",
                detail = "March up Thunder Ridge and claim **Fizzle's Claw** before the Burning Blade wakes up.",
                kind = "waypoint",
                tag = "Waypoint",
                waypoint = { zone = "Durotar", x = 41.2, y = 26.8, label = "Dark Storms" },
            },
            {
                id = 3,
                label = "Orgrimmar",
                detail = "Head north to Orgrimmar and check **Nazgrel** and the trainers for upgrades.",
                kind = "waypoint",
                tag = "Waypoint",
                waypoint = { zone = "Orgrimmar", x = 50.0, y = 50.0, label = "Orgrimmar" },
            },
        },
    })
end

_G.SLASH_SQUANCHONCOMPANION1 = "/sqcompanion"
_G.SlashCmdList["SQUANCHONCOMPANION"] = function(raw)
    local cmd = string.lower(trim(raw or ""))
    if cmd == "" or cmd == "toggle" then
        ns:ToggleCompanionPanel()
    elseif cmd == "close" or cmd == "hide" then
        ns:CloseCompanionPanel()
    elseif cmd == "test" or cmd == "demo" then
        ns:ShowCompanionDemo()
    else
        chatNotice("Usage: /sqcompanion [toggle | close | test]")
    end
end

function ns:ShowVoiceDemo()
    ns:ShowVoiceSubtitle({
        speaker = "Thrall",
        channel = "say",
        classFile = "SHAMAN",
        race = "Orc",
        sex = 2,
        speakInGame = true,
        text = "Lok'tar ogar! The road through the Barrens awaits — keep your wits sharp.",
    })
end

_G.SLASH_SQUANCHONVOICE1 = "/sqvoice"
_G.SlashCmdList["SQUANCHONVOICE"] = function(raw)
    local msg = trim(raw or "")
    local cmd, rest = string.match(msg, "^(%S+)%s*(.*)$")
    cmd = string.lower(cmd or "")
    rest = trim(rest or "")

    if cmd == "" or cmd == "toggle" then
        toggleVoiceEnabled()
    elseif cmd == "on" or cmd == "enable" then
        setVoiceEnabled(true)
        updateVoiceMuteVisual()
        fireVoiceControl({ action = "toggle", enabled = true })
        chatNotice("Player voice subtitles enabled.")
    elseif cmd == "off" or cmd == "disable" then
        setVoiceEnabled(false)
        updateVoiceMuteVisual()
        stopAllVoice(false, false)
        fireVoiceControl({ action = "toggle", enabled = false })
        chatNotice("Player voice subtitles muted.")
    elseif cmd == "skip" then
        skipCurrentVoice(true)
    elseif cmd == "stop" or cmd == "clear" then
        stopAllVoice(true, false)
    elseif cmd == "mute" then
        if rest ~= "" then
            muteSpeaker(rest, nil)
        elseif voiceState.current then
            muteCurrentSpeaker()
        else
            chatNotice("Usage: /sqvoice mute <name>")
        end
    elseif cmd == "unmute" then
        if rest ~= "" then
            local key = string.lower(shortSpeakerName(rest))
            mutedSpeakers[key] = nil
            for mk, mv in pairs(mutedSpeakers) do
                if mv == key then mutedSpeakers[mk] = nil end
            end
            fireVoiceControl({ action = "unmute", speaker = rest })
            chatNotice("Unmuted " .. rest .. ".")
        else
            for k in pairs(mutedSpeakers) do mutedSpeakers[k] = nil end
            fireVoiceControl({ action = "unmute" })
            chatNotice("Cleared all session-muted speakers.")
        end
    elseif cmd == "channel" or cmd == "channels" then
        if rest ~= "" then
            local k = string.lower(rest)
            if CHANNEL_BY_KEY[k] then
                local state = toggleChannelEnabled(k)
                chatNotice("Voice channel [" .. CHANNEL_BY_KEY[k].tag .. "] " .. (state and "enabled." or "disabled."))
            else
                chatNotice("Unknown channel. Valid: general, trade, say, yell, party, raid, lead, warning, whisper, guild, emote")
            end
        else
            local parts = {}
            for _, k in ipairs(CHANNEL_ORDER) do
                parts[#parts + 1] = CHANNEL_BY_KEY[k].tag .. "=" .. (getChannelEnabled(k) and "on" or "off")
            end
            chatNotice("Voice channels: " .. table.concat(parts, ", "))
        end
    elseif cmd == "greetings" then
        local cfg = ensureVoiceConfig()
        if rest == "on" then
            cfg.greetings = true
        elseif rest == "off" then
            cfg.greetings = false
        else
            cfg.greetings = not (cfg.greetings ~= false)
        end
        chatNotice("Racial lore greetings " .. (cfg.greetings and "enabled." or "disabled."))
    elseif cmd == "vol" or cmd == "volume" then
        local cfg = ensureVoiceConfig()
        local num = tonumber(rest)
        if num then
            cfg.volume = clamp(math.floor(num + 0.5), 10, 100)
            chatNotice("Voice volume set to " .. tostring(cfg.volume) .. "%.")
        else
            chatNotice("Voice volume: " .. tostring(cfg.volume) .. "% (use /sqvoice vol 10-100).")
        end
    elseif cmd == "status" then
        local cfg = ensureVoiceConfig()
        local activeChans = {}
        for _, k in ipairs(CHANNEL_ORDER) do
            if getChannelEnabled(k) then
                activeChans[#activeChans + 1] = k
            end
        end
        local muteCount = 0
        local seenMute = {}
        for k, v in pairs(mutedSpeakers) do
            local tag = (type(v) == "string") and v or k
            if not seenMute[tag] then
                seenMute[tag] = true
                muteCount = muteCount + 1
            end
        end
        chatNotice(string.format(
            "Voice %s | SAPI5: %s | Vol: %d%% | Greetings: %s | SkipForeign: %s | Queue: %d | Muted: %d | Channels: %s",
            isVoiceEnabled() and "ON" or "OFF",
            getNativeVoiceId() ~= nil and "ready" or "unavailable",
            cfg.volume or 100,
            cfg.greetings ~= false and "on" or "off",
            cfg.skipForeign ~= false and "on" or "off",
            totalQueuedCount(),
            muteCount,
            table.concat(activeChans, ", ")
        ))
    elseif cmd == "test" or cmd == "demo" then
        ns:ShowVoiceDemo()
    else
        chatNotice("Usage: /sqvoice [toggle|on|off|skip|stop|mute <name>|unmute [name]|channel <name>|greetings|vol <10-100>|status|test]")
    end
end
