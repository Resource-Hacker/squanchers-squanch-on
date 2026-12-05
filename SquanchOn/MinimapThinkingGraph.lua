-- SPDX-License-Identifier: MIT
-- Minimap Live Thinking Knowledge Graph & Floating Action Trace Tooltip.
-- Vendor-neutral companion activity visualization styled in Squanch-On's DarkSkin aesthetic.
local addonName, ns = ...

local Mini = {}
local TraceTip = {}
local U = {}
local State = {}
local Graph = {}
local Tip = {}
local Demo = {}

ns.MinimapThinkingGraph = Mini

local ADDON_MEDIA = "Interface\\AddOns\\" .. addonName .. "\\media\\"

local CONST = {
    TEX_WHITE = [[Interface\Buttons\WHITE8X8]],
    TEX_CIRCLE = ADDON_MEDIA .. "Crosshairs\\circle.tga",
    TEX_GLOW = ADDON_MEDIA .. "horde-reticle\\Aura22.tga",
    TEX_DIAMOND = ADDON_MEDIA .. "native-indicators\\diamond.tga",

    OVERLAY_NAME = "SquanchOnMinimapThinkingGraph",
    PIP_NAME = "SquanchOnMinimapTracePip",
    TIP_NAME = "SquanchOnActionTraceTooltip",

    DEFAULT_MAP_SIZE = 174.933349609375,
    MAP_TOP_OFFSET = 10,
    HUD_TOP_H = 18,
    HUD_BOT_H = 15,

    FADE_IN_S = 0.22,
    LINGER_S = 2.40,
    FADE_OUT_S = 0.45,
    DEMO_DURATION_S = 6.0,

    MAX_BRANCHES = 6,
    MAX_SATELLITES = 14,
    MAX_CROSS_LINKS = 16,
    MAX_COMETS = 6,
    MAX_PULSE_RINGS = 3,
    ORBIT_SEGMENTS = 24,

    TIP_WIDTH = 320,
    TIP_MAX_ROWS = 8,

    STATE_COLORS = {
        idle      = { 0.62, 0.66, 0.74 },
        paused    = { 0.78, 0.60, 0.34 },
        listening = { 0.24, 0.78, 1.00 },
        thinking  = { 0.66, 0.54, 1.00 },
        running   = { 0.66, 0.54, 1.00 },
        tool      = { 0.72, 0.42, 1.00 },
        speaking  = { 1.00, 0.80, 0.34 },
        completed = { 0.30, 0.88, 0.56 },
        done      = { 0.30, 0.88, 0.56 },
        error     = { 0.96, 0.34, 0.34 },
    },

    PHASE_LABELS = {
        idle      = "IDLE",
        paused    = "PAUSED",
        listening = "LISTENING",
        thinking  = "THINKING",
        running   = "THINKING",
        tool      = "TOOL CALL",
        speaking  = "SPEAKING",
        completed = "DONE",
        done      = "DONE",
        error     = "ERROR",
    },

    PILL_LABELS = {
        idle      = "IDLE",
        paused    = "PAUSED",
        listening = "LISTENING",
        thinking  = "THINKING",
        running   = "LIVE",
        tool      = "TOOL",
        speaking  = "SPEAKING",
        completed = "DONE",
        done      = "DONE",
        error     = "ERROR",
    },

    FALLBACK_BRANCHES = {
        {
            id = "world", label = "World", r = 0.28, g = 0.78, b = 0.96,
            articles = {
                { id = "world/durotar", ref = "world/durotar", title = "Durotar", branch = "world" },
                { id = "world/orgrimmar", ref = "world/orgrimmar", title = "Orgrimmar", branch = "world" },
            },
        },
        {
            id = "quests", label = "Quests", r = 0.96, g = 0.78, b = 0.34,
            articles = {
                { id = "quests/hunter-quests", ref = "quests/hunter-quests", title = "Hunter Quests", branch = "quests" },
                { id = "quests/razor-hill", ref = "quests/razor-hill", title = "Razor Hill", branch = "quests" },
            },
        },
        {
            id = "people", label = "People", r = 0.34, g = 0.88, b = 0.58,
            articles = {
                { id = "people/allies", ref = "people/allies", title = "Allies", branch = "people" },
                { id = "people/party", ref = "people/party", title = "Party Notes", branch = "people" },
            },
        },
        {
            id = "skills", label = "Skills", r = 0.72, g = 0.48, b = 1.00,
            articles = {
                { id = "skills/wow-panel", ref = "skills/wow-panel", title = "Panel Tools", branch = "skills" },
                { id = "skills/wow-waypoint", ref = "skills/wow-waypoint", title = "Waypoints", branch = "skills" },
            },
        },
        {
            id = "lore", label = "Lore", r = 0.94, g = 0.52, b = 0.38,
            articles = {
                { id = "lore/kalimdor", ref = "lore/kalimdor", title = "Kalimdor", branch = "lore" },
                { id = "lore/horde-camps", ref = "lore/horde-camps", title = "Horde Camps", branch = "lore" },
            },
        },
        {
            id = "tactics", label = "Tactics", r = 0.42, g = 0.70, b = 1.00,
            articles = {
                { id = "tactics/pet-care", ref = "tactics/pet-care", title = "Pet Care", branch = "tactics" },
                { id = "tactics/pull-plan", ref = "tactics/pull-plan", title = "Pull Cadence", branch = "tactics" },
            },
        },
    },

    FALLBACK_LINKS = {
        { source = "world/durotar", target = "quests/razor-hill", kind = "link" },
        { source = "world/orgrimmar", target = "quests/hunter-quests", kind = "link" },
        { source = "quests/razor-hill", target = "tactics/pull-plan", kind = "link" },
        { source = "people/party", target = "skills/wow-panel", kind = "link" },
        { source = "skills/wow-waypoint", target = "world/durotar", kind = "link" },
    },
}

-- ---------------------------------------------------------------------------
-- Safe Utilities (Lua 5.1, secret-value & combat safe)
-- ---------------------------------------------------------------------------

function U.isSecret(v)
    return _G.issecretvalue and _G.issecretvalue(v) or false
end

function U.safeStr(v)
    if U.isSecret(v) or type(v) ~= "string" then return nil end
    return v
end

function U.safeNum(v)
    if U.isSecret(v) or type(v) ~= "number" then return nil end
    if v ~= v or v == math.huge or v == -math.huge then return nil end
    return v
end

function U.trim(s)
    local str = U.safeStr(s)
    if not str then return "" end
    return (str:gsub("^%s+", ""):gsub("%s+$", ""))
end

function U.cleanLine(s)
    local str = U.safeStr(s)
    if not str then return "" end
    str = str:gsub("[\r\n\t]+", " ")
    str = str:gsub("[%c]", "")
    str = str:gsub("%s%s+", " ")
    return U.trim(str)
end

function U.escapePipes(s)
    local str = U.safeStr(s)
    if not str then return "" end
    return (str:gsub("|", "||"))
end

function U.truncate(s, maxLen)
    local str = U.cleanLine(s)
    if maxLen and #str > maxLen then
        if maxLen <= 3 then
            return str:sub(1, maxLen)
        end
        return str:sub(1, maxLen - 2) .. ".."
    end
    return str
end

function U.clamp(v, lo, hi)
    if v < lo then return lo end
    if v > hi then return hi end
    return v
end

function U.nowMono()
    if type(_G.GetTime) == "function" then
        local ok, t = pcall(_G.GetTime)
        if ok then
            local n = U.safeNum(t)
            if n then return n end
        end
    end
    return 0
end

function U.wipeTable(t)
    if type(t) ~= "table" then return end
    for k in pairs(t) do
        t[k] = nil
    end
end

function U.copyList(src)
    local out = {}
    if type(src) == "table" then
        for i = 1, #src do
            out[i] = src[i]
        end
    end
    return out
end

function U.shortRefName(ref)
    local s = U.cleanLine(ref)
    if s == "" then return "" end
    -- Strip leading folder path and trailing markdown extension
    local base = s:match("([^/\\]+)$") or s
    base = base:gsub("%.[mM][dD]$", "")
    base = base:gsub("^%s+", ""):gsub("%s+$", "")
    return base ~= "" and base or s
end

function U.formatDurationMs(ms)
    local n = U.safeNum(ms)
    if not n or n < 0 then return "+0ms" end
    if n < 1000 then
        return string.format("+%dms", math.floor(n + 0.5))
    end
    if n < 60000 then
        return string.format("+%.1fs", n / 1000)
    end
    return string.format("+%ds", math.floor(n / 1000 + 0.5))
end

function U.formatHudTimer(seconds, latencyMs, isActive)
    if not isActive then
        local ms = U.safeNum(latencyMs)
        if ms and ms >= 0 then
            return U.formatDurationMs(ms)
        end
    end
    local s = U.safeNum(seconds) or 0
    if s < 0 then s = 0 end
    if s < 1.0 then
        return string.format("+%dms", math.floor(s * 1000 + 0.5))
    end
    if s < 100.0 then
        return string.format("+%.1fs", s)
    end
    return string.format("+%ds", math.floor(s + 0.5))
end

function U.bodyFontPath()
    if ns.UnitFrames and ns.UnitFrames.db and type(ns.UnitFrames.Font) == "function" then
        local ok, path = pcall(ns.UnitFrames.Font, ns.UnitFrames, ns.UnitFrames.db.font)
        if ok and type(path) == "string" and path ~= "" then return path end
    end
    if ns.Media and type(ns.Media.Resolve) == "function" then
        local ok, path = pcall(ns.Media.Resolve, ns.Media, "font", "PT Sans Narrow")
        if ok and type(path) == "string" and path ~= "" then return path end
    end
    return _G.STANDARD_TEXT_FONT or "Fonts\\FRIZQT__.TTF"
end

function U.headingFont(size)
    local skin = ns.DarkSkin
    if skin and type(skin.HeadingFont) == "function" then
        local ok, fPath, fSize, fFlags = pcall(skin.HeadingFont, skin, size)
        if ok and type(fPath) == "string" and fPath ~= "" then
            return fPath, size or fSize or 11, fFlags or "OUTLINE"
        end
    end
    return U.bodyFontPath(), size or 11, "OUTLINE"
end

function U.rimRGB()
    local c = ns.DarkSkin and ns.DarkSkin.rimColor
    return (c and c[1]) or 0.90, (c and c[2]) or 0.684, (c and c[3]) or 0.378
end

function U.createFontString(parent, size, r, g, b, isHeading, justifyH)
    local fs = parent:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    local pt = math.max(7, math.floor((size or 10) + 0.5))
    if isHeading then
        local fPath, fSize, fFlags = U.headingFont(pt)
        fs:SetFont(fPath, pt or fSize or 11, fFlags or "OUTLINE")
    else
        fs:SetFont(U.bodyFontPath(), pt, "")
    end
    fs:SetShadowColor(0, 0, 0, 1)
    fs:SetShadowOffset(1, -1)
    fs:SetTextColor(r or 0.90, g or 0.92, b or 0.95, 1)
    fs:SetJustifyH(justifyH or "LEFT")
    return fs
end

function U.chatNotice(msg)
    if _G.DEFAULT_CHAT_FRAME and type(_G.DEFAULT_CHAT_FRAME.AddMessage) == "function" then
        _G.DEFAULT_CHAT_FRAME:AddMessage("|cffd4af37Squanch-On:|r " .. tostring(msg))
    end
end

function U.frameRectInUI(frame)
    if not frame or not frame.GetLeft then return nil end
    local ok, l, r, t, b = pcall(function()
        return frame:GetLeft(), frame:GetRight(), frame:GetTop(), frame:GetBottom()
    end)
    if not ok then return nil end
    l, r, t, b = U.safeNum(l), U.safeNum(r), U.safeNum(t), U.safeNum(b)
    if not (l and r and t and b) then return nil end
    local uiScale = (_G.UIParent and U.safeNum(_G.UIParent:GetEffectiveScale())) or 1
    local fScale = U.safeNum(frame:GetEffectiveScale()) or uiScale
    if uiScale <= 0 then uiScale = 1 end
    local k = fScale / uiScale
    return l * k, r * k, t * k, b * k
end

function U.rectsOverlap(l1, r1, t1, b1, l2, r2, t2, b2, pad)
    local p = pad or 0
    return not ((r1 + p) <= l2 or (l1 - p) >= r2 or (t1 + p) <= b2 or (b1 - p) >= t2)
end

function U.stateColor(key, visualState)
    if type(visualState) == "table" and type(visualState.color) == "table" then
        local c = visualState.color
        local r, g, b = U.safeNum(c[1] or c.r), U.safeNum(c[2] or c.g), U.safeNum(c[3] or c.b)
        if r and g and b then
            return r, g, b
        end
    end
    local col = CONST.STATE_COLORS[key] or CONST.STATE_COLORS.idle
    return col[1], col[2], col[3]
end

function U.stepStateStyle(rawState)
    local s = string.lower(U.trim(rawState))
    if s == "running" or s == "active" or s == "thinking" or s == "in_progress" then
        return "Running", 0.72, 0.52, 1.00
    elseif s == "supplied" or s == "context" or s == "queued" then
        return "Supplied", 0.28, 0.78, 1.00
    elseif s == "returned" or s == "recalled" then
        return "Supplied", 0.22, 0.88, 0.96
    elseif s == "speaking" or s == "delivering" then
        return "Speaking", 1.00, 0.78, 0.34
    elseif s == "error" or s == "failed" then
        return "Error", 0.96, 0.34, 0.34
    elseif s == "done" or s == "completed" or s == "ok" or s == "success" then
        return "Done", 0.30, 0.88, 0.56
    elseif s == "" then
        return "Done", 0.30, 0.88, 0.56
    end
    return U.truncate(rawState, 10), 0.58, 0.74, 0.88
end

function U.stepKindStyle(rawKind)
    local k = string.lower(U.trim(rawKind))
    if k == "context" or k == "turn" then
        return "CONTEXT", 0.94, 0.78, 0.34
    elseif k == "knowledge" or k == "recall" or k == "packet" or k == "read" then
        return "LORE", 0.26, 0.86, 0.96
    elseif k == "memory" then
        return "MEMORY", 0.78, 0.58, 1.00
    elseif k == "search" or k == "lookup" then
        return "LOOKUP", 0.36, 0.76, 1.00
    elseif k == "tool" or k == "action" then
        return "ACTION", 1.00, 0.68, 0.28
    elseif k == "think" then
        return "THINK", 0.72, 0.60, 1.00
    elseif k == "reply" or k == "outcome" or k == "speech" then
        return "RESULT", 0.32, 0.90, 0.58
    end
    local tag = string.upper(U.truncate(k ~= "" and k or "STEP", 8))
    return tag, 0.56, 0.78, 0.96
end

-- ---------------------------------------------------------------------------
-- Edge Line Primitive (CreateLine with clean rotated-texture fallback)
-- ---------------------------------------------------------------------------

function U.createEdge(parent, layer, subLevel)
    if type(parent.CreateLine) == "function" then
        local line = parent:CreateLine(nil, layer or "ARTWORK", nil, subLevel or 0)
        if line.SetSnapToPixelGrid then
            line:SetSnapToPixelGrid(false)
            line:SetTexelSnappingBias(0)
        end
        return { kind = "line", obj = line }
    end
    local tex = parent:CreateTexture(nil, layer or "ARTWORK", nil, subLevel or 0)
    tex:SetTexture(CONST.TEX_WHITE)
    if tex.SetSnapToPixelGrid then
        tex:SetSnapToPixelGrid(false)
        tex:SetTexelSnappingBias(0)
    end
    return { kind = "tex", obj = tex }
end

function U.drawEdge(prim, anchor, x1, y1, x2, y2, thickness, r, g, b, a, additive)
    if prim.kind == "line" then
        local line = prim.obj
        line:SetStartPoint("CENTER", anchor, x1, y1)
        line:SetEndPoint("CENTER", anchor, x2, y2)
        line:SetThickness(thickness or 1.1)
        line:SetColorTexture(r, g, b, a)
        if line.SetBlendMode then
            line:SetBlendMode(additive and "ADD" or "BLEND")
        end
        line:Show()
        return
    end
    local tex = prim.obj
    local dx, dy = x2 - x1, y2 - y1
    local len = math.sqrt(dx * dx + dy * dy)
    if len < 0.5 then
        tex:Hide()
        return
    end
    tex:ClearAllPoints()
    tex:SetPoint("CENTER", anchor, "CENTER", (x1 + x2) * 0.5, (y1 + y2) * 0.5)
    tex:SetSize(len, math.max(1.0, thickness or 1.2))
    if tex.SetRotation then
        tex:SetRotation(math.atan2(dy, dx))
    end
    tex:SetVertexColor(r, g, b, a)
    if tex.SetBlendMode then
        tex:SetBlendMode(additive and "ADD" or "BLEND")
    end
    tex:Show()
end

function U.hideEdge(prim)
    if prim and prim.obj then
        prim.obj:Hide()
    end
end

-- ---------------------------------------------------------------------------
-- Module State
-- ---------------------------------------------------------------------------

State = {
    phase = "hidden",       -- "hidden" | "fading_in" | "active" | "lingering" | "fading_out"
    alpha = 0,
    fadeStartAlpha = 1,
    fadeProgress = 0,
    lingerRemaining = 0,
    animTime = 0,
    lastTimerRefresh = 0,

    minimapHovered = false,
    traceHovered = false,
    dismissedTurnKey = nil,
    wasLiveActive = false,
    currentTurnKey = nil,
    turnStartAt = 0,

    snapshot = nil,
    lastActivity = nil,
    lastVisualState = nil,
    lastCompanionName = "Squancher",
    hasCachedTrace = false,
    graphSignature = "",

    tipPinned = false,
    tipHoverOwner = nil,
    tipHoverSide = nil,
    tipVisible = false,
    tipDirty = true,
    tipLastRefresh = 0,

    listenerRegistered = false,
    layoutHooked = false,
    portraitHooked = false,
    hookedPortraits = setmetatable({}, { __mode = "k" }),
    portraitTicker = nil,
    driver = nil,
}

Graph = {
    overlay = nil,
    pip = nil,
    canvas = nil,
    size = CONST.DEFAULT_MAP_SIZE,
    centerOffsetY = -1.5,

    nodes = {},
    nodeByKey = {},
    edges = {},
    nodeSprites = {},
    edgePrims = {},
    orbitPrims = {},
    comets = {},
    pulseRings = {},

    -- Reusable per-frame scratch tables (zero GC churn)
    activeNodeSet = {},
    activeEdgeSet = {},
    activeTargets = {},
    satNodes = {},
}

Tip = {
    frame = nil,
    content = nil,
    border = nil,
    rows = {},
}

Demo = {
    active = false,
    startAt = 0,
    stage = 0,
    turnId = nil,
    refs = {},
    activity = nil,
    voiceState = "idle",
}

-- ---------------------------------------------------------------------------
-- Upstream Snapshot Reading & Trace Caching
-- ---------------------------------------------------------------------------

local function copyActivity(act)
    if type(act) ~= "table" then return nil end
    local steps = {}
    if type(act.steps) == "table" then
        for i = 1, #act.steps do
            local s = act.steps[i]
            if type(s) == "table" then
                steps[#steps + 1] = {
                    index = s.index or i,
                    kind = s.kind,
                    title = s.title,
                    label = s.label,
                    detail = s.detail,
                    state = s.state,
                    ms = s.ms,
                    refs = U.copyList(s.refs),
                    skill = s.skill,
                }
            end
        end
    end
    return {
        turnId = act.turnId,
        status = act.status,
        phase = act.phase,
        partial = act.partial == true,
        prompt = act.prompt,
        trigger = act.trigger,
        latencyMs = act.latencyMs,
        reply = act.reply,
        activeRefs = U.copyList(act.activeRefs),
        suppliedRefs = U.copyList(act.suppliedRefs),
        activePeople = U.copyList(act.activePeople),
        activeSkills = U.copyList(act.activeSkills),
        activeOp = act.activeOp,
        updatedAt = act.updatedAt,
        steps = steps,
    }
end

local function fetchUpstreamSnapshot()
    local reader = ns.CompanionReader
    if reader and type(reader.GetMinimapGraphSnapshot) == "function" then
        local ok, snap = pcall(reader.GetMinimapGraphSnapshot, reader)
        if ok and type(snap) == "table" then
            return snap
        end
    end
    return nil
end

local function resolveEffectiveState(snap, now)
    local act = type(snap.activity) == "table" and snap.activity or {}
    local actStatus = string.lower(U.trim(act.status or act.phase or "idle"))
    if actStatus == "tool call" or actStatus == "tool_call" then
        actStatus = "tool"
    end
    local voiceState = string.lower(U.trim(snap.voiceState or "idle"))
    local voiceExp = U.safeNum(snap.voiceExpiresAt) or 0
    if voiceState ~= "idle" and voiceExp > 0 and now > voiceExp then
        voiceState = "idle"
    end
    local actExp = U.safeNum(snap.activityExpiresAt) or 0
    if (actStatus == "listening" or actStatus == "thinking" or actStatus == "running" or actStatus == "tool" or actStatus == "speaking")
        and actExp > 0 and now > actExp then
        actStatus = "completed"
    end

    local isVoiceActive = (voiceState == "listening" or voiceState == "thinking" or voiceState == "speaking")
    local isActActive = (actStatus == "listening" or actStatus == "thinking" or actStatus == "running" or actStatus == "tool" or actStatus == "speaking")
    local isLive = isVoiceActive or isActActive or (snap.demoActive == true) or Demo.active

    local key = "idle"
    if actStatus == "error" then
        key = "error"
    elseif actStatus == "tool" then
        key = "tool"
    elseif voiceState == "speaking" or (actStatus == "speaking" and voiceState ~= "listening") then
        key = "speaking"
    elseif voiceState == "thinking" or actStatus == "thinking" or actStatus == "running" then
        key = "thinking"
    elseif voiceState == "listening" or actStatus == "listening" then
        key = "listening"
    elseif actStatus == "completed" or actStatus == "done" then
        key = "completed"
    elseif type(snap.visualState) == "table" and U.trim(snap.visualState.key) ~= "" then
        key = string.lower(U.trim(snap.visualState.key))
    end

    local phaseLabel = U.trim(act.phase)
    if phaseLabel == "" or (key ~= "idle" and phaseLabel == "IDLE") then
        phaseLabel = CONST.PHASE_LABELS[key] or string.upper(key)
    end
    if key == "completed" or key == "done" then
        phaseLabel = "DONE"
    end

    local r, g, b = U.stateColor(key, (key == (snap.visualState and snap.visualState.key)) and snap.visualState or nil)
    return isLive, key, phaseLabel, r, g, b
end

local function buildEffectiveSnapshot(now)
    local base = fetchUpstreamSnapshot() or {}
    if not Demo.active then
        return base
    end
    local vsKey = Demo.activity and Demo.activity.status or Demo.voiceState or "thinking"
    local r, g, b = U.stateColor(vsKey, nil)
    return {
        branches = (type(base.branches) == "table" and #base.branches > 0) and base.branches or CONST.FALLBACK_BRANCHES,
        articles = (type(base.articles) == "table" and #base.articles > 0) and base.articles or nil,
        links = (type(base.links) == "table" and #base.links > 0) and base.links or CONST.FALLBACK_LINKS,
        activity = Demo.activity,
        voiceState = Demo.voiceState,
        voiceExpiresAt = now + 10,
        lingerUntil = Demo.startAt + CONST.DEMO_DURATION_S + CONST.LINGER_S,
        demoActive = true,
        companionName = base.companionName or State.lastCompanionName or "Squancher",
        visualState = {
            key = vsKey,
            label = CONST.PHASE_LABELS[vsKey] or "THINKING",
            color = { r, g, b },
        },
    }
end

local function recordCachedTrace(snap)
    if type(snap) ~= "table" then return end
    if U.trim(snap.companionName) ~= "" then
        State.lastCompanionName = U.trim(snap.companionName)
    end
    local act = snap.activity
    if type(act) == "table" then
        local hasSteps = type(act.steps) == "table" and #act.steps > 0
        local hasRefs = (type(act.activeRefs) == "table" and #act.activeRefs > 0)
            or (type(act.suppliedRefs) == "table" and #act.suppliedRefs > 0)
        local hasPrompt = U.trim(act.prompt) ~= ""
        if act.partial == true and not hasSteps and not hasRefs then
            return
        end
        if hasSteps or hasRefs or hasPrompt then
            State.lastActivity = copyActivity(act)
            State.lastVisualState = type(snap.visualState) == "table" and {
                key = snap.visualState.key,
                label = snap.visualState.label,
                color = snap.visualState.color,
            } or nil
            if hasSteps then
                State.hasCachedTrace = true
            end
        end
    end
end

-- ---------------------------------------------------------------------------
-- 6-Second Choreographed Demo Simulation (/sqtrace demo)
-- ---------------------------------------------------------------------------

local function pickDemoRefs()
    local snap = fetchUpstreamSnapshot()
    local refs = {}
    local seenBranch = {}
    local branches = (snap and type(snap.branches) == "table" and #snap.branches > 0) and snap.branches or CONST.FALLBACK_BRANCHES
    for i = 1, #branches do
        local br = branches[i]
        if type(br) == "table" and type(br.articles) == "table" and #br.articles > 0 and not seenBranch[br.id] then
            local art = br.articles[1]
            local id = art and (art.id or art.ref)
            if id and #refs < 4 then
                seenBranch[br.id] = true
                refs[#refs + 1] = id
            end
        end
    end
    if #refs < 4 then
        for i = 1, #branches do
            local br = branches[i]
            if type(br) == "table" and type(br.articles) == "table" then
                for j = 1, #br.articles do
                    if #refs >= 4 then break end
                    local art = br.articles[j]
                    local id = art and (art.id or art.ref)
                    if id then
                        local dup = false
                        for k = 1, #refs do
                            if refs[k] == id then dup = true; break end
                        end
                        if not dup then refs[#refs + 1] = id end
                    end
                end
            end
        end
    end
    if #refs == 0 then
        refs = { "world/durotar", "world/orgrimmar", "quests/hunter-quests", "skills/wow-panel" }
    end
    return refs
end

local function demoShortRefsList(refs, maxCount)
    local out = {}
    local limit = math.min(#refs, maxCount or 3)
    for i = 1, limit do
        out[#out + 1] = U.shortRefName(refs[i])
    end
    return table.concat(out, ", ")
end

local function applyDemoStage(stage, now)
    local refs = Demo.refs
    local prompt = "What's the play from Razor Hill, and should we clear the quillboar camp?"
    local zoneText = "Durotar · Razor Hill"
    if type(_G.GetRealZoneText) == "function" then
        local ok, z = pcall(_G.GetRealZoneText)
        z = ok and U.trim(z) or ""
        if z ~= "" then
            local sub = ""
            if type(_G.GetSubZoneText) == "function" then
                local ok2, sz = pcall(_G.GetSubZoneText)
                sub = ok2 and U.trim(sz) or ""
            end
            zoneText = (sub ~= "" and sub ~= z) and (z .. " · " .. sub) or z
        end
    end

    local twoRefs = {}
    if refs[1] then twoRefs[#twoRefs + 1] = refs[1] end
    if refs[2] then twoRefs[#twoRefs + 1] = refs[2] end
    local refSummary = string.format("%d articles · %s", #refs, demoShortRefsList(refs, 3))

    if stage == 1 then
        Demo.voiceState = "listening"
        Demo.activity = {
            turnId = Demo.turnId,
            status = "listening",
            phase = "LISTENING",
            trigger = "voice",
            prompt = prompt,
            latencyMs = nil,
            activeRefs = {},
            suppliedRefs = {},
            activePeople = {},
            activeSkills = {},
            activeOp = "recall",
            updatedAt = now,
            steps = {
                { index = 1, kind = "TURN", title = "Owner Cue", detail = prompt, state = "Done", ms = 0 },
                { index = 2, kind = "CONTEXT", title = "World Snapshot", detail = zoneText, state = "Supplied", ms = 18 },
            },
        }
    elseif stage == 2 then
        Demo.voiceState = "thinking"
        Demo.activity = {
            turnId = Demo.turnId,
            status = "thinking",
            phase = "THINKING",
            trigger = "voice",
            prompt = prompt,
            latencyMs = nil,
            activeRefs = twoRefs,
            suppliedRefs = twoRefs,
            activePeople = {},
            activeSkills = {},
            activeOp = "recall",
            updatedAt = now,
            steps = {
                { index = 1, kind = "TURN", title = "Owner Cue", detail = prompt, state = "Done", ms = 0 },
                { index = 2, kind = "CONTEXT", title = "World Snapshot", detail = zoneText, state = "Supplied", ms = 18 },
                { index = 3, kind = "KNOWLEDGE", title = "Knowledge Packet", detail = "Searching zone & quest notes...", state = "Running", ms = 112 },
            },
        }
    elseif stage == 3 then
        Demo.voiceState = "thinking"
        Demo.activity = {
            turnId = Demo.turnId,
            status = "thinking",
            phase = "THINKING",
            trigger = "voice",
            prompt = prompt,
            latencyMs = nil,
            activeRefs = refs,
            suppliedRefs = refs,
            activePeople = {},
            activeSkills = { "observations.recall" },
            activeOp = "recall",
            updatedAt = now,
            steps = {
                { index = 1, kind = "TURN", title = "Owner Cue", detail = prompt, state = "Done", ms = 0 },
                { index = 2, kind = "CONTEXT", title = "World Snapshot", detail = zoneText, state = "Supplied", ms = 18 },
                { index = 3, kind = "KNOWLEDGE", title = "Knowledge Packet", detail = refSummary, state = "Supplied", ms = 168, refs = refs },
                { index = 4, kind = "THINK", title = "Tactical Plan", detail = "Weighing ridge pull vs. Razor Hill turn-ins", state = "Running", ms = 248 },
            },
        }
    elseif stage == 4 then
        Demo.voiceState = "thinking"
        Demo.activity = {
            turnId = Demo.turnId,
            status = "tool",
            phase = "TOOL CALL",
            trigger = "voice",
            prompt = prompt,
            latencyMs = nil,
            activeRefs = refs,
            suppliedRefs = refs,
            activePeople = {},
            activeSkills = { "wow.panel", "wow.waypoint" },
            activeOp = "tool",
            updatedAt = now,
            steps = {
                { index = 1, kind = "TURN", title = "Owner Cue", detail = prompt, state = "Done", ms = 0 },
                { index = 2, kind = "CONTEXT", title = "World Snapshot", detail = zoneText, state = "Supplied", ms = 18 },
                { index = 3, kind = "KNOWLEDGE", title = "Knowledge Packet", detail = refSummary, state = "Supplied", ms = 168, refs = refs },
                { index = 4, kind = "THINK", title = "Tactical Plan", detail = "Clear ridge camp first, then turn in south", state = "Done", ms = 294 },
                { index = 5, kind = "TOOL", title = "wow.panel", detail = "3 options staged + ridge waypoint pinned", state = "Running", ms = 412, skill = "wow.panel" },
            },
        }
    elseif stage == 5 then
        Demo.voiceState = "speaking"
        Demo.activity = {
            turnId = Demo.turnId,
            status = "speaking",
            phase = "SPEAKING",
            trigger = "voice",
            prompt = prompt,
            latencyMs = 640,
            reply = "Hit the quillboar ridge camp first while our ammo is full, then swing back to Razor Hill.",
            activeRefs = refs,
            suppliedRefs = refs,
            activePeople = {},
            activeSkills = { "wow.panel", "wow.waypoint" },
            activeOp = "speaking",
            updatedAt = now,
            steps = {
                { index = 1, kind = "TURN", title = "Owner Cue", detail = prompt, state = "Done", ms = 0 },
                { index = 2, kind = "CONTEXT", title = "World Snapshot", detail = zoneText, state = "Supplied", ms = 18 },
                { index = 3, kind = "KNOWLEDGE", title = "Knowledge Packet", detail = refSummary, state = "Supplied", ms = 168, refs = refs },
                { index = 4, kind = "THINK", title = "Tactical Plan", detail = "Clear ridge camp first, then turn in south", state = "Done", ms = 294 },
                { index = 5, kind = "TOOL", title = "wow.panel", detail = "3 options staged + ridge waypoint pinned", state = "Done", ms = 468, skill = "wow.panel" },
                { index = 6, kind = "SPEAK", title = "Voice Reply", detail = "Clear the ridge camp first, then turn in south.", state = "Speaking", ms = 640 },
            },
        }
    else
        Demo.voiceState = "idle"
        Demo.activity = {
            turnId = Demo.turnId,
            status = "completed",
            phase = "COMPLETED",
            trigger = "voice",
            prompt = prompt,
            latencyMs = 785,
            reply = "Hit the quillboar ridge camp first while our ammo is full, then swing back to Razor Hill.",
            activeRefs = refs,
            suppliedRefs = refs,
            activePeople = {},
            activeSkills = { "wow.panel", "wow.waypoint" },
            activeOp = "speaking",
            updatedAt = now,
            steps = {
                { index = 1, kind = "TURN", title = "Owner Cue", detail = prompt, state = "Done", ms = 0 },
                { index = 2, kind = "CONTEXT", title = "World Snapshot", detail = zoneText, state = "Supplied", ms = 18 },
                { index = 3, kind = "KNOWLEDGE", title = "Knowledge Packet", detail = refSummary, state = "Supplied", ms = 168, refs = refs },
                { index = 4, kind = "THINK", title = "Tactical Plan", detail = "Clear ridge camp first, then turn in south", state = "Done", ms = 294 },
                { index = 5, kind = "TOOL", title = "wow.panel", detail = "3 options staged + ridge waypoint pinned", state = "Done", ms = 468, skill = "wow.panel" },
                { index = 6, kind = "SPEAK", title = "Voice Reply", detail = "Clear the ridge camp first, then turn in south.", state = "Done", ms = 785 },
            },
        }
    end
end

function Demo.start()
    local now = U.nowMono()
    Demo.active = true
    Demo.startAt = now
    Demo.stage = 1
    Demo.turnId = "sqtrace-demo-" .. tostring(math.floor(now * 100))
    Demo.refs = pickDemoRefs()
    State.dismissedTurnKey = nil
    State.turnStartAt = now
    applyDemoStage(1, now)
    Mini:OnSnapshotChanged()
end

function Demo.stop(silent)
    if not Demo.active then return end
    Demo.active = false
    Demo.stage = 0
    if not silent then
        Mini:OnSnapshotChanged()
    end
end

function Demo.step(now)
    if not Demo.active then return end
    local elapsed = now - Demo.startAt
    if elapsed >= CONST.DEMO_DURATION_S then
        applyDemoStage(6, now)
        local finalSnap = buildEffectiveSnapshot(now)
        finalSnap.demoActive = false
        finalSnap.voiceState = "idle"
        Demo.active = false
        Demo.stage = 6
        recordCachedTrace(finalSnap)
        State.snapshot = finalSnap
        State.tipDirty = true
        State.wasLiveActive = false
        if State.phase == "fading_in" or State.phase == "active" then
            State.phase = "lingering"
            State.lingerRemaining = CONST.LINGER_S
        end
        Mini:RefreshHudText()
        return
    end
    local targetStage = 1
    if elapsed >= 4.7 then
        targetStage = 5
    elseif elapsed >= 3.4 then
        targetStage = 4
    elseif elapsed >= 2.2 then
        targetStage = 3
    elseif elapsed >= 1.0 then
        targetStage = 2
    end
    if targetStage ~= Demo.stage then
        Demo.stage = targetStage
        applyDemoStage(targetStage, now)
        Mini:OnSnapshotChanged()
    end
end

-- ---------------------------------------------------------------------------
-- Part A: Minimap Live Thinking Knowledge Graph UI & Layout
-- ---------------------------------------------------------------------------

local function computeGraphSignature(branches, links, size)
    local parts = { tostring(math.floor((size or CONST.DEFAULT_MAP_SIZE) + 0.5)) }
    local bCount = math.min(#branches, CONST.MAX_BRANCHES)
    for i = 1, bCount do
        local br = branches[i]
        parts[#parts + 1] = tostring(br.id or i) .. ":" .. tostring(type(br.articles) == "table" and #br.articles or 0)
    end
    parts[#parts + 1] = "L" .. tostring(type(links) == "table" and #links or 0)
    return table.concat(parts, "|")
end

local function registerNodeLookup(node)
    if not node then return end
    if node.id then
        Graph.nodeByKey[node.id] = node
        Graph.nodeByKey[string.lower(tostring(node.id))] = node
    end
    if node.ref and node.ref ~= "" then
        Graph.nodeByKey[node.ref] = node
        Graph.nodeByKey[string.lower(tostring(node.ref))] = node
        local short = string.lower(U.shortRefName(node.ref))
        if short ~= "" and not Graph.nodeByKey[short] then
            Graph.nodeByKey[short] = node
        end
    end
    if node.id and node.kind == "sat" then
        local shortId = string.lower(U.shortRefName(node.id))
        if shortId ~= "" and not Graph.nodeByKey[shortId] then
            Graph.nodeByKey[shortId] = node
        end
    end
end

local function rebuildMiniGraphLayout(snap)
    local branches = (type(snap) == "table" and type(snap.branches) == "table" and #snap.branches > 0)
        and snap.branches or CONST.FALLBACK_BRANCHES
    local links = (type(snap) == "table" and type(snap.links) == "table" and #snap.links > 0)
        and snap.links or ((branches == CONST.FALLBACK_BRANCHES) and CONST.FALLBACK_LINKS or {})

    local size = Graph.size or CONST.DEFAULT_MAP_SIZE
    local sig = computeGraphSignature(branches, links, size)
    if sig == State.graphSignature and #Graph.nodes > 0 then
        return
    end
    State.graphSignature = sig

    U.wipeTable(Graph.nodes)
    U.wipeTable(Graph.nodeByKey)
    U.wipeTable(Graph.edges)
    U.wipeTable(Graph.satNodes)

    local half = size * 0.5
    local availHalfH = math.max(36, (size - CONST.HUD_TOP_H - CONST.HUD_BOT_H) * 0.5)
    local innerR = math.min(half * 0.36, availHalfH * 0.48)
    local outerR = math.min(half * 0.72, availHalfH - 7)
    local rr, rg, rb = U.rimRGB()

    -- Center Core Node
    local core = {
        id = "__core__",
        kind = "core",
        x = 0,
        y = 0,
        r = rr,
        g = rg,
        b = rb,
        size = 15,
    }
    Graph.nodes[#Graph.nodes + 1] = core
    Graph.nodeByKey["__core__"] = core

    local numBranches = math.min(#branches, CONST.MAX_BRANCHES)
    local branchEntries = {}
    for i = 1, numBranches do
        local br = branches[i]
        local angle = (math.pi * 0.5) - ((i - 1) / numBranches) * (math.pi * 2)
        local bx = math.cos(angle) * innerR
        local by = math.sin(angle) * innerR
        local brR = U.safeNum(br.r) or 0.42
        local brG = U.safeNum(br.g) or 0.76
        local brB = U.safeNum(br.b) or 0.96
        local hubId = "branch:" .. tostring(br.id or i)
        local hub = {
            id = hubId,
            branchId = br.id,
            kind = "branch",
            label = br.label or tostring(br.id or i),
            x = bx,
            y = by,
            r = brR,
            g = brG,
            b = brB,
            size = 8.5,
            parentId = "__core__",
            angle = angle,
        }
        Graph.nodes[#Graph.nodes + 1] = hub
        registerNodeLookup(hub)
        Graph.edges[#Graph.edges + 1] = {
            from = "__core__",
            to = hubId,
            kind = "core_branch",
            r = brR,
            g = brG,
            b = brB,
        }
        branchEntries[i] = {
            hub = hub,
            source = br,
            picked = {},
            cursor = 1,
        }
    end

    -- Distribute up to MAX_SATELLITES evenly across branches via round-robin
    local totalSats = 0
    local progressed = true
    while totalSats < CONST.MAX_SATELLITES and progressed do
        progressed = false
        for i = 1, numBranches do
            if totalSats >= CONST.MAX_SATELLITES then break end
            local entry = branchEntries[i]
            local arts = type(entry.source.articles) == "table" and entry.source.articles or nil
            if arts and entry.cursor <= #arts then
                entry.picked[#entry.picked + 1] = arts[entry.cursor]
                entry.cursor = entry.cursor + 1
                totalSats = totalSats + 1
                progressed = true
            end
        end
    end

    -- Fallback: if branches had no nested .articles array, bucket snap.articles by branch
    if totalSats == 0 and type(snap) == "table" and type(snap.articles) == "table" then
        local byBranch = {}
        for i = 1, numBranches do
            local bid = branchEntries[i].hub.branchId
            if bid then byBranch[bid] = branchEntries[i] end
        end
        for i = 1, #snap.articles do
            if totalSats >= CONST.MAX_SATELLITES then break end
            local art = snap.articles[i]
            if type(art) == "table" then
                local entry = (art.branch and byBranch[art.branch]) or branchEntries[((totalSats) % numBranches) + 1]
                if entry then
                    entry.picked[#entry.picked + 1] = art
                    totalSats = totalSats + 1
                end
            end
        end
    end

    -- Place satellite nodes along outer constellation ring
    local sectorSpan = (math.pi * 2 / math.max(1, numBranches)) * 0.76
    for i = 1, numBranches do
        local entry = branchEntries[i]
        local hub = entry.hub
        local count = #entry.picked
        for j = 1, count do
            local art = entry.picked[j]
            local frac = (count == 1) and 0.5 or ((j - 1) / (count - 1))
            local angle = hub.angle + (frac - 0.5) * sectorSpan
            local stagger = (count >= 3 and (j % 2 == 0)) and 0.93 or 1.0
            local rad = outerR * stagger
            local satId = tostring(art.id or art.ref or (hub.id .. ":sat:" .. j))
            local sat = {
                id = satId,
                ref = art.ref or art.id,
                kind = "sat",
                label = art.title or U.shortRefName(satId),
                x = math.cos(angle) * rad,
                y = math.sin(angle) * rad,
                r = hub.r,
                g = hub.g,
                b = hub.b,
                size = 6.2,
                parentId = hub.id,
            }
            Graph.nodes[#Graph.nodes + 1] = sat
            Graph.satNodes[#Graph.satNodes + 1] = sat
            registerNodeLookup(sat)
            Graph.edges[#Graph.edges + 1] = {
                from = hub.id,
                to = sat.id,
                kind = "branch_sat",
                r = hub.r,
                g = hub.g,
                b = hub.b,
            }
        end
    end

    -- Subtle cross-link threads between visible satellites
    local crossCount = 0
    for i = 1, #links do
        if crossCount >= CONST.MAX_CROSS_LINKS then break end
        local lnk = links[i]
        if type(lnk) == "table" then
            local s = lnk.source and (Graph.nodeByKey[lnk.source] or Graph.nodeByKey[string.lower(tostring(lnk.source))])
            local t = lnk.target and (Graph.nodeByKey[lnk.target] or Graph.nodeByKey[string.lower(tostring(lnk.target))])
            if s and t and s ~= t and s.kind == "sat" and t.kind == "sat" then
                crossCount = crossCount + 1
                Graph.edges[#Graph.edges + 1] = {
                    from = s.id,
                    to = t.id,
                    kind = "cross",
                    r = 0.36,
                    g = 0.58,
                    b = 0.84,
                }
            end
        end
    end

    -- Refresh static orbital guide rings
    if Graph.canvas then
        local segs = CONST.ORBIT_SEGMENTS
        local lineIdx = 0
        local rings = { innerR, outerR }
        local alphas = { 0.12, 0.08 }
        for rIdx = 1, 2 do
            local rad = rings[rIdx]
            local alpha = alphas[rIdx]
            for s = 0, segs - 1 do
                local a1 = (s / segs) * math.pi * 2
                local a2 = ((s + 1) / segs) * math.pi * 2
                lineIdx = lineIdx + 1
                local prim = Graph.orbitPrims[lineIdx]
                if not prim then
                    prim = U.createEdge(Graph.canvas, "BACKGROUND", 3)
                    Graph.orbitPrims[lineIdx] = prim
                end
                U.drawEdge(
                    prim, Graph.canvas,
                    math.cos(a1) * rad, math.sin(a1) * rad + Graph.centerOffsetY,
                    math.cos(a2) * rad, math.sin(a2) * rad + Graph.centerOffsetY,
                    0.9, 0.30, 0.54, 0.80, alpha, false
                )
            end
        end
        for k = lineIdx + 1, #Graph.orbitPrims do
            U.hideEdge(Graph.orbitPrims[k])
        end
    end
end

local function acquireNodeSprite(idx)
    local sp = Graph.nodeSprites[idx]
    if sp then return sp end
    local canvas = Graph.canvas
    sp = {
        glow = canvas:CreateTexture(nil, "ARTWORK", nil, 0),
        halo = canvas:CreateTexture(nil, "ARTWORK", nil, 1),
        orb = canvas:CreateTexture(nil, "ARTWORK", nil, 3),
        crystal = canvas:CreateTexture(nil, "OVERLAY", nil, 1),
    }
    sp.glow:SetTexture(CONST.TEX_GLOW)
    if sp.glow.SetBlendMode then sp.glow:SetBlendMode("ADD") end

    sp.halo:SetTexture(CONST.TEX_CIRCLE)
    if sp.halo.SetBlendMode then sp.halo:SetBlendMode("ADD") end
    sp.halo:Hide()

    sp.orb:SetTexture(CONST.TEX_CIRCLE)
    sp.crystal:SetTexture(CONST.TEX_DIAMOND)

    Graph.nodeSprites[idx] = sp
    return sp
end

local function acquireComet(idx)
    local c = Graph.comets[idx]
    if c then return c end
    local canvas = Graph.canvas
    c = {
        halo = canvas:CreateTexture(nil, "OVERLAY", nil, 2),
        tail = canvas:CreateTexture(nil, "OVERLAY", nil, 3),
        head = canvas:CreateTexture(nil, "OVERLAY", nil, 4),
    }
    c.halo:SetTexture(CONST.TEX_GLOW)
    if c.halo.SetBlendMode then c.halo:SetBlendMode("ADD") end
    c.halo:SetSize(18, 18)

    c.tail:SetTexture(CONST.TEX_CIRCLE)
    if c.tail.SetBlendMode then c.tail:SetBlendMode("ADD") end
    c.tail:SetSize(3.6, 3.6)

    c.head:SetTexture(CONST.TEX_CIRCLE)
    if c.head.SetBlendMode then c.head:SetBlendMode("ADD") end
    c.head:SetSize(5.4, 5.4)

    Graph.comets[idx] = c
    return c
end

local function acquirePulseRing(idx)
    local ring = Graph.pulseRings[idx]
    if ring then return ring end
    local canvas = Graph.canvas
    local tex = canvas:CreateTexture(nil, "ARTWORK", nil, 2)
    tex:SetTexture(CONST.TEX_CIRCLE)
    if tex.SetBlendMode then tex:SetBlendMode("ADD") end
    tex:SetPoint("CENTER", canvas, "CENTER", 0, Graph.centerOffsetY)
    tex:Hide()
    Graph.pulseRings[idx] = tex
    return tex
end

local function ensureMinimapOverlay()
    if Graph.overlay then return Graph.overlay end
    local panel = ns.MinimapPanel and ns.MinimapPanel.frame
    local parent = panel or _G.UIParent
    local size = (ns.MinimapPanel and ns.MinimapPanel.width) or CONST.DEFAULT_MAP_SIZE
    Graph.size = size

    local overlay = CreateFrame("Button", CONST.OVERLAY_NAME, parent)
    overlay:SetFrameStrata("MEDIUM")
    overlay:SetFrameLevel(((_G.Minimap and _G.Minimap:GetFrameLevel()) or 11) + 25)
    overlay:SetClipsChildren(true)
    overlay.ignoreInLayout = true
    overlay:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    overlay:EnableMouse(false)
    overlay:SetAlpha(0)
    overlay:Hide()

    if panel then
        overlay:SetPoint("TOPLEFT", panel, "TOPLEFT", 0, -CONST.MAP_TOP_OFFSET)
        overlay:SetSize(size, size)
    else
        overlay:SetPoint("TOPRIGHT", _G.UIParent, "TOPRIGHT", -18, -18)
        overlay:SetSize(size, size)
    end

    -- Deep midnight-obsidian backdrop (#050a12 @ 0.94 alpha)
    local bg = overlay:CreateTexture(nil, "BACKGROUND", nil, 0)
    bg:SetAllPoints(overlay)
    bg:SetColorTexture(0.020, 0.039, 0.071, 0.94)
    overlay.bg = bg

    -- Inner canvas frame (holds radial glow, rings, edges, nodes, comets)
    local canvas = CreateFrame("Frame", nil, overlay)
    canvas:SetAllPoints(overlay)
    canvas:EnableMouse(false)
    canvas:SetClipsChildren(true)
    canvas:SetFrameLevel(overlay:GetFrameLevel() + 1)
    Graph.canvas = canvas

    local centerGlow = canvas:CreateTexture(nil, "BACKGROUND", nil, 2)
    centerGlow:SetTexture(CONST.TEX_GLOW)
    if centerGlow.SetBlendMode then centerGlow:SetBlendMode("ADD") end
    centerGlow:SetPoint("CENTER", canvas, "CENTER", 0, Graph.centerOffsetY)
    centerGlow:SetSize(116, 116)
    centerGlow:SetVertexColor(0.24, 0.52, 0.88, 0.24)
    canvas.centerGlow = centerGlow

    -- Top HUD strip (~18px): pulsing live dot + phase + live elapsed timer
    local topBar = CreateFrame("Frame", nil, overlay)
    topBar:SetPoint("TOPLEFT", overlay, "TOPLEFT", 0, 0)
    topBar:SetPoint("TOPRIGHT", overlay, "TOPRIGHT", 0, 0)
    topBar:SetHeight(CONST.HUD_TOP_H)
    topBar:EnableMouse(false)
    topBar:SetFrameLevel(overlay:GetFrameLevel() + 6)
    overlay.topBar = topBar

    local topBg = topBar:CreateTexture(nil, "BACKGROUND")
    topBg:SetAllPoints(topBar)
    topBg:SetColorTexture(0.024, 0.055, 0.095, 0.88)

    local topRule = topBar:CreateTexture(nil, "BORDER")
    topRule:SetPoint("BOTTOMLEFT", topBar, "BOTTOMLEFT", 0, 0)
    topRule:SetPoint("BOTTOMRIGHT", topBar, "BOTTOMRIGHT", 0, 0)
    topRule:SetHeight(1)
    topRule:SetColorTexture(0.26, 0.52, 0.74, 0.36)
    topBar.rule = topRule

    local dotGlow = topBar:CreateTexture(nil, "ARTWORK", nil, 0)
    dotGlow:SetTexture(CONST.TEX_GLOW)
    if dotGlow.SetBlendMode then dotGlow:SetBlendMode("ADD") end
    dotGlow:SetSize(13, 13)
    dotGlow:SetPoint("LEFT", topBar, "LEFT", 3, 0)
    topBar.dotGlow = dotGlow

    local dot = topBar:CreateTexture(nil, "OVERLAY", nil, 1)
    dot:SetTexture(CONST.TEX_CIRCLE)
    dot:SetSize(5.5, 5.5)
    dot:SetPoint("CENTER", dotGlow, "CENTER", 0, 0)
    topBar.dot = dot

    local phaseText = U.createFontString(topBar, 8.5, 0.90, 0.96, 1.00, true, "LEFT")
    phaseText:SetPoint("LEFT", topBar, "LEFT", 16, 0)
    phaseText:SetPoint("RIGHT", topBar, "RIGHT", -46, 0)
    phaseText:SetWordWrap(false)
    topBar.phaseText = phaseText

    local timerText = U.createFontString(topBar, 8, 0.68, 0.82, 0.94, false, "RIGHT")
    timerText:SetPoint("RIGHT", topBar, "RIGHT", -5, 0)
    timerText:SetWordWrap(false)
    topBar.timerText = timerText

    -- Bottom HUD strip (~15px): active summary or hover hint
    local botBar = CreateFrame("Frame", nil, overlay)
    botBar:SetPoint("BOTTOMLEFT", overlay, "BOTTOMLEFT", 0, 0)
    botBar:SetPoint("BOTTOMRIGHT", overlay, "BOTTOMRIGHT", 0, 0)
    botBar:SetHeight(CONST.HUD_BOT_H)
    botBar:EnableMouse(false)
    botBar:SetFrameLevel(overlay:GetFrameLevel() + 6)
    overlay.botBar = botBar

    local botBg = botBar:CreateTexture(nil, "BACKGROUND")
    botBg:SetAllPoints(botBar)
    botBg:SetColorTexture(0.024, 0.055, 0.095, 0.86)

    local botRule = botBar:CreateTexture(nil, "BORDER")
    botRule:SetPoint("TOPLEFT", botBar, "TOPLEFT", 0, 0)
    botRule:SetPoint("TOPRIGHT", botBar, "TOPRIGHT", 0, 0)
    botRule:SetHeight(1)
    botRule:SetColorTexture(0.26, 0.52, 0.74, 0.28)
    botBar.rule = botRule

    local summaryText = U.createFontString(botBar, 8, 0.74, 0.86, 0.96, false, "CENTER")
    summaryText:SetPoint("LEFT", botBar, "LEFT", 4, 0)
    summaryText:SetPoint("RIGHT", botBar, "RIGHT", -4, 0)
    summaryText:SetWordWrap(false)
    botBar.summaryText = summaryText

    overlay:SetScript("OnEnter", function(self)
        State.minimapHovered = true
        if self.botBar and self.botBar.summaryText then
            self.botBar.summaryText:SetText("Click: Knowledge Graph")
            self.botBar.summaryText:SetTextColor(0.96, 0.82, 0.46, 1)
        end
        Mini:ShowTraceTooltip(self, "minimap")
    end)

    overlay:SetScript("OnLeave", function(self)
        State.minimapHovered = false
        Mini:HideTraceTooltip(self)
        Mini:RefreshHudText()
    end)

    overlay:SetScript("OnClick", function(_, button)
        if button == "RightButton" then
            Mini:DismissEarly()
        else
            if type(ns.OpenCompanionReader) == "function" then
                ns:OpenCompanionReader("graph")
            end
        end
    end)

    Graph.overlay = overlay
    return overlay
end

local function ensureIdlePip()
    if Graph.pip then return Graph.pip end
    local panel = ns.MinimapPanel and ns.MinimapPanel.frame
    local parent = panel or _G.UIParent

    local pip = CreateFrame("Button", CONST.PIP_NAME, parent)
    pip:SetSize(16, 16)
    pip:SetFrameStrata("MEDIUM")
    pip:SetFrameLevel(((_G.Minimap and _G.Minimap:GetFrameLevel()) or 11) + 28)
    pip.ignoreInLayout = true
    pip:EnableMouse(true)
    pip:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    pip:Hide()

    if panel then
        pip:SetPoint("TOPRIGHT", panel, "TOPRIGHT", -4, -(CONST.MAP_TOP_OFFSET + 4))
    else
        pip:SetPoint("TOPRIGHT", _G.UIParent, "TOPRIGHT", -22, -22)
    end

    local bg = pip:CreateTexture(nil, "BACKGROUND")
    bg:SetColorTexture(0.027, 0.062, 0.102, 0.90)
    if ns.DarkSkin and type(ns.DarkSkin.SmallBox) == "function" then
        local rim = ns.DarkSkin:SmallBox(pip)
        if rim then
            bg:SetAllPoints(rim)
            pip.rim = rim
        else
            bg:SetAllPoints(pip)
        end
    else
        bg:SetAllPoints(pip)
    end
    pip.bg = bg

    local glow = pip:CreateTexture(nil, "ARTWORK", nil, 0)
    glow:SetTexture(CONST.TEX_GLOW)
    if glow.SetBlendMode then glow:SetBlendMode("ADD") end
    glow:SetSize(16, 16)
    glow:SetPoint("CENTER", pip, "CENTER", 0, 0)
    glow:SetVertexColor(0.32, 0.80, 0.96, 0.25)
    pip.glow = glow

    local icon = pip:CreateTexture(nil, "OVERLAY", nil, 1)
    icon:SetTexture(CONST.TEX_DIAMOND)
    icon:SetSize(8, 8)
    icon:SetPoint("CENTER", pip, "CENTER", 0, 0)
    local rr, rg, rb = U.rimRGB()
    icon:SetVertexColor(rr, rg, rb, 0.92)
    pip.icon = icon

    pip:SetScript("OnEnter", function(self)
        self.icon:SetVertexColor(0.42, 0.90, 1.00, 1)
        self.glow:SetVertexColor(0.36, 0.86, 1.00, 0.65)
        Mini:ShowTraceTooltip(self, "minimap")
    end)

    pip:SetScript("OnLeave", function(self)
        local r, g, b = U.rimRGB()
        self.icon:SetVertexColor(r, g, b, 0.92)
        self.glow:SetVertexColor(0.32, 0.80, 0.96, 0.25)
        Mini:HideTraceTooltip(self)
    end)

    pip:SetScript("OnClick", function(_, button)
        if button == "RightButton" then
            Mini:TogglePinnedTooltip()
        else
            if type(ns.OpenCompanionReader) == "function" then
                ns:OpenCompanionReader("graph")
            end
        end
    end)

    Graph.pip = pip
    return pip
end

function Mini:SyncToMinimapPanel()
    local panel = ns.MinimapPanel and ns.MinimapPanel.frame
    if not panel then return end
    local size = ns.MinimapPanel.width or CONST.DEFAULT_MAP_SIZE
    local mapLevel = (_G.Minimap and _G.Minimap:GetFrameLevel()) or 11

    local overlay = ensureMinimapOverlay()
    if overlay:GetParent() ~= panel then
        overlay:SetParent(panel)
    end
    overlay:SetFrameStrata("MEDIUM")
    overlay:SetFrameLevel(mapLevel + 25)
    overlay:ClearAllPoints()
    overlay:SetPoint("TOPLEFT", panel, "TOPLEFT", 0, -CONST.MAP_TOP_OFFSET)
    overlay:SetSize(size, size)
    if Graph.canvas then
        Graph.canvas:SetFrameLevel(overlay:GetFrameLevel() + 1)
    end
    if overlay.topBar then
        overlay.topBar:SetFrameLevel(overlay:GetFrameLevel() + 6)
    end
    if overlay.botBar then
        overlay.botBar:SetFrameLevel(overlay:GetFrameLevel() + 6)
    end

    local pip = ensureIdlePip()
    if pip:GetParent() ~= panel then
        pip:SetParent(panel)
    end
    pip:SetFrameStrata("MEDIUM")
    pip:SetFrameLevel(mapLevel + 28)
    pip:ClearAllPoints()
    pip:SetPoint("TOPRIGHT", panel, "TOPRIGHT", -4, -(CONST.MAP_TOP_OFFSET + 4))

    if math.abs((Graph.size or 0) - size) > 0.25 then
        Graph.size = size
        State.graphSignature = ""
        if State.snapshot then
            rebuildMiniGraphLayout(State.snapshot)
        end
    end
end

local function updateIdlePipVisibility()
    if not State.hasCachedTrace then
        if Graph.pip then Graph.pip:Hide() end
        return
    end
    local pip = ensureIdlePip()
    if State.phase == "hidden" and State.alpha <= 0.01 then
        pip:Show()
    else
        pip:Hide()
    end
end

local function effectiveActivity(snap, isLive)
    local act = type(snap) == "table" and type(snap.activity) == "table" and snap.activity or nil
    if isLive then
        return act or {}
    end
    if State.lastActivity then
        local hasSteps = act and type(act.steps) == "table" and #act.steps > 0
        local hasRefs = act and ((type(act.activeRefs) == "table" and #act.activeRefs > 0)
            or (type(act.suppliedRefs) == "table" and #act.suppliedRefs > 0))
        if not hasSteps and not hasRefs then
            return State.lastActivity
        end
    end
    return act or State.lastActivity or {}
end

function Mini:RefreshHudText()
    local overlay = Graph.overlay
    if not overlay then return end
    local snap = State.snapshot or {}
    local now = U.nowMono()
    local isLive, stateKey, phaseLabel, sr, sg, sb = resolveEffectiveState(snap, now)
    local act = effectiveActivity(snap, isLive)
    if not isLive and stateKey == "idle" and State.lastActivity then
        stateKey = "completed"
        phaseLabel = "DONE"
        sr, sg, sb = U.stateColor(stateKey, nil)
    end

    if overlay.topBar then
        overlay.topBar.phaseText:SetText(phaseLabel)
        overlay.topBar.phaseText:SetTextColor(sr, sg, sb, 1)
        overlay.topBar.dot:SetVertexColor(sr, sg, sb, 1)
        overlay.topBar.dotGlow:SetVertexColor(sr, sg, sb, 0.72)

        local elapsedS = (State.turnStartAt > 0) and math.max(0, now - State.turnStartAt) or 0
        overlay.topBar.timerText:SetText(U.formatHudTimer(elapsedS, act.latencyMs, isLive))
    end

    if overlay.botBar then
        if State.minimapHovered then
            overlay.botBar.summaryText:SetText("Click: Knowledge Graph")
            overlay.botBar.summaryText:SetTextColor(0.96, 0.82, 0.46, 1)
        else
            local refs = (type(act.activeRefs) == "table" and #act.activeRefs > 0) and act.activeRefs
                or (type(act.suppliedRefs) == "table" and act.suppliedRefs) or {}
            local skills = type(act.activeSkills) == "table" and act.activeSkills or {}
            local parts = {}
            if #refs > 0 then
                parts[#parts + 1] = string.format("%d %s", #refs, #refs == 1 and "ref" or "refs")
            end
            if #skills > 0 then
                parts[#parts + 1] = U.truncate(skills[1], 16)
            end
            local summary
            if #parts > 0 then
                summary = table.concat(parts, " · ")
            elseif stateKey == "listening" then
                summary = "Listening for cue..."
            elseif stateKey == "speaking" then
                summary = "Speaking response"
            elseif stateKey == "tool" then
                summary = "Invoking tool..."
            elseif stateKey == "thinking" or stateKey == "running" then
                summary = "Scanning knowledge..."
            else
                summary = "Click: Knowledge Graph"
            end
            overlay.botBar.summaryText:SetText(U.truncate(summary, 28))
            overlay.botBar.summaryText:SetTextColor(0.74, 0.86, 0.96, 0.95)
        end
    end
end

local function sampleCometPath(core, hub, target, t)
    if hub and hub ~= core then
        if t < 0.44 then
            local u = t / 0.44
            return core.x + (hub.x - core.x) * u, core.y + (hub.y - core.y) * u
        end
        local u = (t - 0.44) / 0.56
        return hub.x + (target.x - hub.x) * u, hub.y + (target.y - hub.y) * u
    end
    return core.x + (target.x - core.x) * t, core.y + (target.y - core.y) * t
end

local function markActiveRef(rawRef, activeNodeSet, activeEdgeSet, activeTargets)
    local key = U.trim(rawRef)
    if key == "" then return end
    local node = Graph.nodeByKey[key]
        or Graph.nodeByKey[string.lower(key)]
        or Graph.nodeByKey[string.lower(U.shortRefName(key))]
    if node and node.id ~= "__core__" then
        if not activeNodeSet[node.id] then
            activeNodeSet[node.id] = true
            activeTargets[#activeTargets + 1] = node
        end
        if node.parentId then
            activeNodeSet[node.parentId] = true
            activeEdgeSet["__core__->" .. node.parentId] = true
            activeEdgeSet[node.parentId .. "->" .. node.id] = true
        else
            activeEdgeSet["__core__->" .. node.id] = true
        end
    end
end

local function renderMiniGraphFrame(now)
    local overlay = Graph.overlay
    local canvas = Graph.canvas
    if not (overlay and canvas and overlay:IsShown()) then return end

    local snap = State.snapshot or {}
    rebuildMiniGraphLayout(snap)

    local isLive, stateKey, _, sr, sg, sb = resolveEffectiveState(snap, now)
    local act = effectiveActivity(snap, isLive)
    if not isLive and stateKey == "idle" and State.lastActivity then
        stateKey = "completed"
        sr, sg, sb = U.stateColor(stateKey, nil)
    end
    local pulse = 0.5 + 0.5 * math.sin(State.animTime * 4.6)
    local fastPulse = 0.5 + 0.5 * math.sin(State.animTime * 7.2)
    local cyOff = Graph.centerOffsetY

    -- Pulse live status dot in top HUD bar
    if overlay.topBar then
        local dotAlpha = isLive and (0.45 + 0.55 * fastPulse) or 0.78
        overlay.topBar.dot:SetAlpha(dotAlpha)
        overlay.topBar.dotGlow:SetAlpha(isLive and (0.35 + 0.55 * pulse) or 0.25)
    end

    -- Ambient central radial glow aura
    if canvas.centerGlow then
        local gSize = 108 + 20 * pulse
        canvas.centerGlow:SetSize(gSize, gSize)
        canvas.centerGlow:SetVertexColor(sr, sg, sb, isLive and (0.20 + 0.14 * pulse) or 0.16)
    end

    -- Gather active/recalled nodes & active edges
    local activeNodeSet = Graph.activeNodeSet
    local activeEdgeSet = Graph.activeEdgeSet
    local activeTargets = Graph.activeTargets
    U.wipeTable(activeNodeSet)
    U.wipeTable(activeEdgeSet)
    U.wipeTable(activeTargets)
    activeNodeSet["__core__"] = true

    if type(act.activeRefs) == "table" then
        for i = 1, #act.activeRefs do
            markActiveRef(act.activeRefs[i], activeNodeSet, activeEdgeSet, activeTargets)
        end
    end
    if #activeTargets == 0 and type(act.suppliedRefs) == "table" then
        for i = 1, #act.suppliedRefs do
            markActiveRef(act.suppliedRefs[i], activeNodeSet, activeEdgeSet, activeTargets)
        end
    end

    -- If thinking/tool/listening without resolved refs yet, pick rotating scanning targets
    if #activeTargets == 0 and isLive and #Graph.satNodes > 0 then
        local total = #Graph.satNodes
        local stepShift = math.floor(State.animTime * 0.55)
        local pickCount = math.min(4, total)
        for i = 1, pickCount do
            local idx = ((stepShift + (i - 1) * math.max(1, math.floor(total / pickCount))) % total) + 1
            local sat = Graph.satNodes[idx]
            if sat and not activeNodeSet[sat.id] then
                activeNodeSet[sat.id] = true
                activeTargets[#activeTargets + 1] = sat
                if sat.parentId then
                    activeNodeSet[sat.parentId] = true
                    activeEdgeSet["__core__->" .. sat.parentId] = true
                    activeEdgeSet[sat.parentId .. "->" .. sat.id] = true
                end
            end
        end
    end

    -- Draw edges (core->branch, branch->sat, cross-links)
    for i = 1, #Graph.edges do
        local edge = Graph.edges[i]
        local prim = Graph.edgePrims[i]
        if not prim then
            prim = U.createEdge(canvas, "ARTWORK", 0)
            Graph.edgePrims[i] = prim
        end
        local a = Graph.nodeByKey[edge.from]
        local b = Graph.nodeByKey[edge.to]
        if a and b then
            local ek = edge.from .. "->" .. edge.to
            local isActiveEdge = activeEdgeSet[ek] == true
            if edge.kind == "cross" then
                local lit = activeNodeSet[a.id] or activeNodeSet[b.id]
                local alpha = lit and (0.28 + 0.18 * pulse) or 0.11
                U.drawEdge(prim, canvas, a.x, a.y + cyOff, b.x, b.y + cyOff, lit and 1.0 or 0.75,
                    lit and sr or edge.r, lit and sg or edge.g, lit and sb or edge.b, alpha, lit)
            elseif isActiveEdge then
                local alpha = 0.52 + 0.40 * pulse
                U.drawEdge(prim, canvas, a.x, a.y + cyOff, b.x, b.y + cyOff, 1.85, sr, sg, sb, alpha, true)
            else
                local alpha = (edge.kind == "core_branch") and 0.28 or 0.20
                local thick = (edge.kind == "core_branch") and 1.1 or 0.85
                U.drawEdge(prim, canvas, a.x, a.y + cyOff, b.x, b.y + cyOff, thick, edge.r, edge.g, edge.b, alpha, false)
            end
        else
            U.hideEdge(prim)
        end
    end
    for k = #Graph.edges + 1, #Graph.edgePrims do
        U.hideEdge(Graph.edgePrims[k])
    end

    -- Speaking concentric golden waveform pulse rings / Listening sonar ring
    local ringIdx = 0
    if stateKey == "speaking" then
        for i = 1, CONST.MAX_PULSE_RINGS do
            ringIdx = ringIdx + 1
            local tex = acquirePulseRing(ringIdx)
            local p = (State.animTime * 0.78 + (i - 1) / CONST.MAX_PULSE_RINGS) % 1.0
            local sz = 18 + p * (Graph.size * 0.64)
            local alpha = ((1.0 - p) * (1.0 - p)) * 0.55
            tex:SetSize(sz, sz)
            tex:SetVertexColor(1.00, 0.80, 0.34, alpha)
            tex:Show()
        end
    elseif stateKey == "listening" then
        for i = 1, 2 do
            ringIdx = ringIdx + 1
            local tex = acquirePulseRing(ringIdx)
            local p = (State.animTime * 0.65 + (i - 1) * 0.5) % 1.0
            -- Inward contracting sky-blue capture ripple
            local inv = 1.0 - p
            local sz = 18 + inv * (Graph.size * 0.56)
            local alpha = math.sin(p * math.pi) * 0.42
            tex:SetSize(sz, sz)
            tex:SetVertexColor(0.24, 0.78, 1.00, alpha)
            tex:Show()
        end
    end
    for k = ringIdx + 1, #Graph.pulseRings do
        Graph.pulseRings[k]:Hide()
    end

    -- Draw nodes (Core orb + Inner branch hubs + Outer constellation satellites)
    for i = 1, #Graph.nodes do
        local node = Graph.nodes[i]
        local sp = acquireNodeSprite(i)
        local nx, ny = node.x, node.y + cyOff

        sp.glow:ClearAllPoints()
        sp.glow:SetPoint("CENTER", canvas, "CENTER", nx, ny)
        sp.halo:ClearAllPoints()
        sp.halo:SetPoint("CENTER", canvas, "CENTER", nx, ny)
        sp.orb:ClearAllPoints()
        sp.orb:SetPoint("CENTER", canvas, "CENTER", nx, ny)
        sp.crystal:ClearAllPoints()
        sp.crystal:SetPoint("CENTER", canvas, "CENTER", nx, ny)

        if node.kind == "core" then
            local orbSz = node.size * (1.0 + (isLive and 0.08 * pulse or 0.02 * pulse))
            sp.orb:SetSize(orbSz, orbSz)
            sp.orb:SetVertexColor(sr, sg, sb, 0.98)
            sp.orb:Show()

            sp.crystal:SetSize(orbSz * 0.54, orbSz * 0.54)
            sp.crystal:SetVertexColor(1.0, 0.97, 0.88, 0.96)
            sp.crystal:Show()

            local glowSz = orbSz * (2.5 + 0.65 * pulse)
            sp.glow:SetSize(glowSz, glowSz)
            sp.glow:SetVertexColor(sr, sg, sb, isLive and (0.48 + 0.34 * pulse) or 0.34)
            sp.glow:Show()

            local haloSz = orbSz * (1.42 + 0.38 * pulse)
            sp.halo:SetSize(haloSz, haloSz)
            sp.halo:SetVertexColor(sr, sg, sb, isLive and (0.42 + 0.32 * pulse) or 0.22)
            sp.halo:Show()
        else
            local isActive = activeNodeSet[node.id] == true
            local nr, ng, nb = node.r, node.g, node.b
            if isActive then
                nr = nr * 0.42 + sr * 0.58
                ng = ng * 0.42 + sg * 0.58
                nb = nb * 0.42 + sb * 0.58
            end
            local orbSz = node.size * (isActive and (1.18 + 0.14 * pulse) or 1.0)
            sp.orb:SetSize(orbSz, orbSz)
            sp.orb:SetVertexColor(nr, ng, nb, isActive and 0.98 or 0.82)
            sp.orb:Show()

            sp.crystal:SetSize(orbSz * 0.52, orbSz * 0.52)
            sp.crystal:SetVertexColor(1.0, 0.98, 0.92, isActive and 0.95 or 0.48)
            sp.crystal:Show()

            if isActive then
                local glowSz = orbSz * (2.7 + 0.6 * pulse)
                sp.glow:SetSize(glowSz, glowSz)
                sp.glow:SetVertexColor(sr, sg, sb, 0.44 + 0.34 * pulse)
                sp.glow:Show()

                sp.halo:SetSize(orbSz * (1.55 + 0.40 * pulse), orbSz * (1.55 + 0.40 * pulse))
                sp.halo:SetVertexColor(sr, sg, sb, 0.36 + 0.30 * pulse)
                sp.halo:Show()
            else
                sp.glow:SetSize(orbSz * 1.9, orbSz * 1.9)
                sp.glow:SetVertexColor(nr, ng, nb, (node.kind == "branch") and 0.22 or 0.11)
                sp.glow:Show()
                sp.halo:Hide()
            end
        end
    end
    for k = #Graph.nodes + 1, #Graph.nodeSprites do
        local sp = Graph.nodeSprites[k]
        sp.glow:Hide()
        sp.halo:Hide()
        sp.orb:Hide()
        sp.crystal:Hide()
    end

    -- Animated Thinking Comets along Core -> Branch -> Active Satellite paths
    local cometIdx = 0
    local showComets = (stateKey == "thinking" or stateKey == "running" or stateKey == "tool" or stateKey == "listening")
        and #activeTargets > 0
    if showComets then
        local core = Graph.nodeByKey["__core__"]
        local desired = U.clamp(math.max(4, #activeTargets), 4, CONST.MAX_COMETS)
        local inward = (stateKey == "listening")
        for c = 1, desired do
            local target = activeTargets[((c - 1) % #activeTargets) + 1]
            local hub = target and target.parentId and Graph.nodeByKey[target.parentId]
            if core and target then
                cometIdx = cometIdx + 1
                local comet = acquireComet(cometIdx)
                local speed = 0.78 + ((c % 3) * 0.11)
                local rawP = (State.animTime * speed + (c - 1) * (1.0 / desired)) % 1.0
                local p = inward and (1.0 - rawP) or rawP
                local pTail = inward and U.clamp(p + 0.06, 0, 1) or U.clamp(p - 0.06, 0, 1)

                local cx, cy = sampleCometPath(core, hub, target, p)
                local tx, ty = sampleCometPath(core, hub, target, pTail)
                local fadeEdge = math.sin(rawP * math.pi)
                local cAlpha = 0.35 + 0.65 * fadeEdge

                comet.halo:ClearAllPoints()
                comet.halo:SetPoint("CENTER", canvas, "CENTER", cx, cy + cyOff)
                comet.halo:SetVertexColor(sr, sg, sb, cAlpha * 0.78)
                comet.halo:Show()

                comet.tail:ClearAllPoints()
                comet.tail:SetPoint("CENTER", canvas, "CENTER", tx, ty + cyOff)
                comet.tail:SetVertexColor(sr, sg, sb, cAlpha * 0.55)
                comet.tail:Show()

                comet.head:ClearAllPoints()
                comet.head:SetPoint("CENTER", canvas, "CENTER", cx, cy + cyOff)
                comet.head:SetVertexColor(1.0, 0.98, 0.92, cAlpha)
                comet.head:Show()
            end
        end
    end
    for k = cometIdx + 1, #Graph.comets do
        local comet = Graph.comets[k]
        comet.halo:Hide()
        comet.tail:Hide()
        comet.head:Hide()
    end
end

-- ---------------------------------------------------------------------------
-- Part B: Quest-Drawer-Takeover Action Trace Panel (SquanchOnActionTraceTooltip)
-- Takes over the QuestDrawer area directly above the Minimap Thinking Graph
-- while thinking/listening/speaking or inspecting a trace (zero combat taint
-- on QuestDrawer.frame; sits cleanly above it in HIGH strata).
-- ---------------------------------------------------------------------------

local function createPillFrame(parent, fontSize)
    local pill = CreateFrame("Frame", nil, parent)
    pill:EnableMouse(false)
    pill:SetHeight(13)

    pill.bg = pill:CreateTexture(nil, "BACKGROUND")
    pill.bg:SetAllPoints(pill)

    pill.top = pill:CreateTexture(nil, "BORDER")
    pill.top:SetPoint("TOPLEFT", pill, "TOPLEFT", 0, 0)
    pill.top:SetPoint("TOPRIGHT", pill, "TOPRIGHT", 0, 0)
    pill.top:SetHeight(1)

    pill.bot = pill:CreateTexture(nil, "BORDER")
    pill.bot:SetPoint("BOTTOMLEFT", pill, "BOTTOMLEFT", 0, 0)
    pill.bot:SetPoint("BOTTOMRIGHT", pill, "BOTTOMRIGHT", 0, 0)
    pill.bot:SetHeight(1)

    pill.left = pill:CreateTexture(nil, "BORDER")
    pill.left:SetPoint("TOPLEFT", pill, "TOPLEFT", 0, 0)
    pill.left:SetPoint("BOTTOMLEFT", pill, "BOTTOMLEFT", 0, 0)
    pill.left:SetWidth(1)

    pill.right = pill:CreateTexture(nil, "BORDER")
    pill.right:SetPoint("TOPRIGHT", pill, "TOPRIGHT", 0, 0)
    pill.right:SetPoint("BOTTOMRIGHT", pill, "BOTTOMRIGHT", 0, 0)
    pill.right:SetWidth(1)

    pill.text = U.createFontString(pill, fontSize or 7, 0.92, 0.96, 1.00, false, "CENTER")
    pill.text:SetPoint("CENTER", pill, "CENTER", 0, 0)
    pill.text:SetWordWrap(false)

    function pill:SetBadge(label, r, g, b, maxW)
        self.text:SetText(label)
        self.text:SetTextColor(r, g, b, 1)
        self.bg:SetColorTexture(r, g, b, 0.16)
        self.top:SetColorTexture(r, g, b, 0.55)
        self.bot:SetColorTexture(r, g, b, 0.55)
        self.left:SetColorTexture(r, g, b, 0.55)
        self.right:SetColorTexture(r, g, b, 0.55)
        local sw = U.safeNum(self.text:GetStringWidth()) or (#label * 4.5)
        local w = math.max(26, math.ceil(sw) + 8)
        if maxW and w > maxW then w = maxW end
        self:SetWidth(w)
    end

    return pill
end

local function ensureTraceTooltip()
    local panel = ns.MinimapPanel and ns.MinimapPanel.frame
    if Tip.frame then
        if panel and Tip.frame:GetParent() ~= panel then
            Tip.frame:SetParent(panel)
            Tip.frame:SetFrameStrata("HIGH")
            Tip.frame:SetFrameLevel(50)
        end
        return Tip.frame
    end

    local host = panel or _G.UIParent
    local initW = (ns.MinimapPanel and U.safeNum(ns.MinimapPanel.width)) or CONST.DEFAULT_MAP_SIZE

    local frame = CreateFrame("Button", CONST.TIP_NAME, host)
    frame:SetFrameStrata("HIGH")
    frame:SetFrameLevel(50)
    frame:SetWidth(initW)
    frame:SetHeight(240)
    frame:SetClampedToScreen(true)
    frame:EnableMouse(false)
    frame:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    frame.ignoreInLayout = true
    frame:Hide()

    frame:SetScript("OnEnter", function()
        State.traceHovered = true
    end)
    frame:SetScript("OnLeave", function()
        State.traceHovered = false
    end)
    frame:SetScript("OnClick", function(_, mouseBtn)
        if mouseBtn == "RightButton" then
            if State.tipPinned then
                State.tipPinned = false
                TraceTip:UpdateVisibility(U.nowMono())
            else
                Mini:DismissEarly()
            end
            return
        end
        if type(ns.OpenCompanionReader) == "function" then
            pcall(ns.OpenCompanionReader, ns, "graph")
        end
    end)

    -- Exact compact forged-gold DarkSkin frame matching QuestDrawer + opaque midnight-slate fill
    local bg = frame:CreateTexture(nil, "BACKGROUND", nil, -6)
    bg:SetColorTexture(0.020, 0.048, 0.082, 0.98)

    local border = nil
    if ns.DarkSkin and type(ns.DarkSkin.Panel) == "function" then
        border = ns.DarkSkin:Panel(frame, "compact", 0)
        Tip.border = border
        if border then
            border:SetFrameLevel(frame:GetFrameLevel() + 10)
            if type(ns.DarkSkin.FitPanelBackground) == "function" then
                ns.DarkSkin:FitPanelBackground(bg, border)
            else
                bg:SetAllPoints(frame)
            end
        else
            bg:SetAllPoints(frame)
        end
    else
        bg:SetAllPoints(frame)
    end
    Tip.bg = bg

    -- Raised top-rim title plate covering QuestDrawer's "Quests" plate cleanly
    local plate = CreateFrame("Frame", nil, frame)
    plate:SetSize(96, 18)
    plate:SetPoint("BOTTOM", frame, "TOP", 0, -4)
    plate:SetFrameLevel((border and border:GetFrameLevel() or frame:GetFrameLevel()) + 2)
    plate:EnableMouse(false)
    if ns.DarkSkin and type(ns.DarkSkin.RaisedPlate) == "function" then
        ns.DarkSkin:RaisedPlate(plate, "compact")
    end
    local plateText = U.createFontString(plate, 9, 0.92, 0.86, 0.68, true, "CENTER")
    plateText:SetAllPoints(plate)
    plateText:SetText("Action Trace")
    if ns.QuestDrawer and type(ns.QuestDrawer.HeadingLook) == "function" then
        pcall(ns.QuestDrawer.HeadingLook, ns.QuestDrawer, plateText)
    end
    Tip.titlePlate = plate
    Tip.titleText = plateText

    -- Clipped inner content host inset inside the compact gold rim
    local content = CreateFrame("Frame", nil, frame)
    content:SetPoint("TOPLEFT", frame, "TOPLEFT", 4, -4)
    content:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -4, 4)
    content:SetClipsChildren(true)
    content:EnableMouse(false)
    content:SetFrameLevel(frame:GetFrameLevel() + 1)
    Tip.content = content

    -- 1. Live status strip (22px, sits below top title plate clearance)
    local header = CreateFrame("Frame", nil, content)
    header:SetPoint("TOPLEFT", content, "TOPLEFT", 0, -8)
    header:SetPoint("TOPRIGHT", content, "TOPRIGHT", 0, -8)
    header:SetHeight(22)
    header:EnableMouse(false)

    header.bg = header:CreateTexture(nil, "BACKGROUND")
    header.bg:SetAllPoints(header)
    header.bg:SetColorTexture(0.036, 0.092, 0.148, 0.90)

    header.accent = header:CreateTexture(nil, "ARTWORK")
    header.accent:SetPoint("TOPLEFT", header, "TOPLEFT", 0, 0)
    header.accent:SetPoint("TOPRIGHT", header, "TOPRIGHT", 0, 0)
    header.accent:SetHeight(1.5)
    header.accent:SetColorTexture(0.28, 0.78, 1.00, 0.80)

    header.rule = header:CreateTexture(nil, "BORDER")
    header.rule:SetPoint("BOTTOMLEFT", header, "BOTTOMLEFT", 0, 0)
    header.rule:SetPoint("BOTTOMRIGHT", header, "BOTTOMRIGHT", 0, 0)
    header.rule:SetHeight(1)
    header.rule:SetColorTexture(0.24, 0.46, 0.66, 0.45)

    header.pill = createPillFrame(header, 7)
    header.pill:SetPoint("LEFT", header, "LEFT", 5, 0)

    header.stepsCount = U.createFontString(header, 7.2, 0.56, 0.70, 0.84, false, "RIGHT")
    header.stepsCount:SetPoint("RIGHT", header, "RIGHT", -5, 0)
    header.stepsCount:SetWordWrap(false)

    header.latency = U.createFontString(header, 7.6, 0.84, 0.94, 1.00, false, "RIGHT")
    header.latency:SetPoint("RIGHT", header.stepsCount, "LEFT", -5, 0)
    header.latency:SetWordWrap(false)
    Tip.header = header

    -- 2. Prompt / Objective strip (wraps up to 3 crisp lines)
    local promptBox = CreateFrame("Frame", nil, content)
    promptBox:SetPoint("TOPLEFT", header, "BOTTOMLEFT", 0, 0)
    promptBox:SetPoint("TOPRIGHT", header, "BOTTOMRIGHT", 0, 0)
    promptBox:SetHeight(26)
    promptBox:EnableMouse(false)

    promptBox.bg = promptBox:CreateTexture(nil, "BACKGROUND")
    promptBox.bg:SetAllPoints(promptBox)
    promptBox.bg:SetColorTexture(0.016, 0.040, 0.068, 0.72)

    promptBox.bar = promptBox:CreateTexture(nil, "ARTWORK")
    promptBox.bar:SetPoint("TOPLEFT", promptBox, "TOPLEFT", 5, -4)
    promptBox.bar:SetPoint("BOTTOMLEFT", promptBox, "BOTTOMLEFT", 5, 4)
    promptBox.bar:SetWidth(2)
    promptBox.bar:SetColorTexture(0.36, 0.72, 0.94, 0.82)

    promptBox.botRule = promptBox:CreateTexture(nil, "BORDER")
    promptBox.botRule:SetPoint("BOTTOMLEFT", promptBox, "BOTTOMLEFT", 0, 0)
    promptBox.botRule:SetPoint("BOTTOMRIGHT", promptBox, "BOTTOMRIGHT", 0, 0)
    promptBox.botRule:SetHeight(1)
    promptBox.botRule:SetColorTexture(0.22, 0.42, 0.60, 0.36)

    promptBox.text = U.createFontString(promptBox, 8, 0.90, 0.93, 0.97, false, "LEFT")
    promptBox.text:SetPoint("TOPLEFT", promptBox, "TOPLEFT", 11, -4)
    promptBox.text:SetPoint("TOPRIGHT", promptBox, "TOPRIGHT", -5, -4)
    promptBox.text:SetWordWrap(true)
    if promptBox.text.SetMaxLines then
        promptBox.text:SetMaxLines(3)
    end
    Tip.promptBox = promptBox

    -- 3. Vertical Action Trace Step Cards (up to 8 compact cards tailored for QuestDrawer width)
    local rowsHost = CreateFrame("Frame", nil, content)
    rowsHost:SetPoint("TOPLEFT", promptBox, "BOTTOMLEFT", 0, 0)
    rowsHost:SetPoint("TOPRIGHT", promptBox, "BOTTOMRIGHT", 0, 0)
    rowsHost:SetHeight(24)
    rowsHost:EnableMouse(false)

    rowsHost.emptyText = U.createFontString(rowsHost, 8, 0.58, 0.68, 0.78, false, "CENTER")
    rowsHost.emptyText:SetPoint("CENTER", rowsHost, "CENTER", 0, 0)
    rowsHost.emptyText:SetText("Awaiting trace · /sqtrace demo")
    rowsHost.emptyText:Hide()
    Tip.rowsHost = rowsHost

    -- Prominent live heard-speech transcript card (fills open area underneath during listening / pre-step)
    local heardBox = CreateFrame("Frame", nil, rowsHost)
    heardBox:SetPoint("TOPLEFT", rowsHost, "TOPLEFT", 4, -4)
    heardBox:SetPoint("TOPRIGHT", rowsHost, "TOPRIGHT", -4, -4)
    heardBox:SetHeight(64)
    heardBox:SetClipsChildren(true)
    heardBox:EnableMouse(false)
    heardBox:Hide()

    heardBox.bg = heardBox:CreateTexture(nil, "BACKGROUND")
    heardBox.bg:SetAllPoints(heardBox)
    heardBox.bg:SetColorTexture(0.024, 0.068, 0.112, 0.86)

    heardBox.topAccent = heardBox:CreateTexture(nil, "ARTWORK")
    heardBox.topAccent:SetPoint("TOPLEFT", heardBox, "TOPLEFT", 0, 0)
    heardBox.topAccent:SetPoint("TOPRIGHT", heardBox, "TOPRIGHT", 0, 0)
    heardBox.topAccent:SetHeight(1.5)
    heardBox.topAccent:SetColorTexture(0.24, 0.82, 1.00, 0.88)

    heardBox.leftAccent = heardBox:CreateTexture(nil, "ARTWORK")
    heardBox.leftAccent:SetPoint("TOPLEFT", heardBox, "TOPLEFT", 0, 0)
    heardBox.leftAccent:SetPoint("BOTTOMLEFT", heardBox, "BOTTOMLEFT", 0, 0)
    heardBox.leftAccent:SetWidth(2.5)
    heardBox.leftAccent:SetColorTexture(0.24, 0.82, 1.00, 0.94)

    heardBox.rightRule = heardBox:CreateTexture(nil, "BORDER")
    heardBox.rightRule:SetPoint("TOPRIGHT", heardBox, "TOPRIGHT", 0, -1.5)
    heardBox.rightRule:SetPoint("BOTTOMRIGHT", heardBox, "BOTTOMRIGHT", 0, 0)
    heardBox.rightRule:SetWidth(1)
    heardBox.rightRule:SetColorTexture(0.20, 0.48, 0.68, 0.36)

    heardBox.botRule = heardBox:CreateTexture(nil, "BORDER")
    heardBox.botRule:SetPoint("BOTTOMLEFT", heardBox, "BOTTOMLEFT", 2.5, 0)
    heardBox.botRule:SetPoint("BOTTOMRIGHT", heardBox, "BOTTOMRIGHT", 0, 0)
    heardBox.botRule:SetHeight(1)
    heardBox.botRule:SetColorTexture(0.20, 0.48, 0.68, 0.36)

    heardBox.dot = heardBox:CreateTexture(nil, "ARTWORK")
    heardBox.dot:SetSize(4, 4)
    heardBox.dot:SetPoint("TOPLEFT", heardBox, "TOPLEFT", 8, -8)
    heardBox.dot:SetColorTexture(0.32, 0.90, 1.00, 1.0)

    heardBox.kicker = U.createFontString(heardBox, 7.2, 0.34, 0.88, 1.00, false, "LEFT")
    heardBox.kicker:SetPoint("TOPLEFT", heardBox, "TOPLEFT", 16, -6)
    heardBox.kicker:SetPoint("TOPRIGHT", heardBox, "TOPRIGHT", -6, -6)
    heardBox.kicker:SetWordWrap(false)
    heardBox.kicker:SetText("HEARD LIVE")

    heardBox.kickerRule = heardBox:CreateTexture(nil, "BORDER")
    heardBox.kickerRule:SetPoint("TOPLEFT", heardBox, "TOPLEFT", 8, -17)
    heardBox.kickerRule:SetPoint("TOPRIGHT", heardBox, "TOPRIGHT", -6, -17)
    heardBox.kickerRule:SetHeight(1)
    heardBox.kickerRule:SetColorTexture(0.22, 0.54, 0.76, 0.30)

    heardBox.text = U.createFontString(heardBox, 10, 0.95, 0.97, 1.00, false, "LEFT")
    heardBox.text:SetPoint("TOPLEFT", heardBox, "TOPLEFT", 8, -22)
    heardBox.text:SetPoint("TOPRIGHT", heardBox, "TOPRIGHT", -6, -22)
    if heardBox.text.SetJustifyV then
        heardBox.text:SetJustifyV("TOP")
    end
    heardBox.text:SetWordWrap(true)
    if heardBox.text.SetMaxLines then
        heardBox.text:SetMaxLines(7)
    end
    if heardBox.text.SetSpacing then
        heardBox.text:SetSpacing(2)
    end
    Tip.heardBox = heardBox

    for i = 1, CONST.TIP_MAX_ROWS do
        local row = CreateFrame("Frame", nil, rowsHost)
        row:SetHeight(34)
        row:EnableMouse(false)
        row:Hide()

        row.bg = row:CreateTexture(nil, "BACKGROUND")
        row.bg:SetAllPoints(row)

        row.accent = row:CreateTexture(nil, "ARTWORK")
        row.accent:SetPoint("TOPLEFT", row, "TOPLEFT", 0, -1)
        row.accent:SetPoint("BOTTOMLEFT", row, "BOTTOMLEFT", 0, 1)
        row.accent:SetWidth(2.5)

        row.botRule = row:CreateTexture(nil, "BORDER")
        row.botRule:SetPoint("BOTTOMLEFT", row, "BOTTOMLEFT", 2, 0)
        row.botRule:SetPoint("BOTTOMRIGHT", row, "BOTTOMRIGHT", 0, 0)
        row.botRule:SetHeight(1)
        row.botRule:SetColorTexture(0.16, 0.30, 0.44, 0.28)

        -- Top row: "01 KIND" left, [State] +ms right
        row.num = U.createFontString(row, 7.2, 0.48, 0.78, 0.98, false, "LEFT")
        row.num:SetPoint("TOPLEFT", row, "TOPLEFT", 6, -3)
        row.num:SetWordWrap(false)

        row.time = U.createFontString(row, 7, 0.60, 0.72, 0.84, false, "RIGHT")
        row.time:SetPoint("TOPRIGHT", row, "TOPRIGHT", -5, -3)
        row.time:SetWordWrap(false)

        row.pill = createPillFrame(row, 6.6)
        row.pill:SetHeight(11)
        row.pill:SetPoint("RIGHT", row.time, "LEFT", -4, 0)

        -- Line 2: Step title
        row.head = U.createFontString(row, 8.2, 0.94, 0.95, 0.98, false, "LEFT")
        row.head:SetPoint("TOPLEFT", row, "TOPLEFT", 6, -14)
        row.head:SetPoint("TOPRIGHT", row, "TOPRIGHT", -5, -14)
        row.head:SetWordWrap(false)

        -- Line 3: Compact evidence/detail (optional, wraps cleanly up to 2 lines)
        row.detail = U.createFontString(row, 7.5, 0.72, 0.80, 0.88, false, "LEFT")
        row.detail:SetPoint("TOPLEFT", row, "TOPLEFT", 6, -24.5)
        row.detail:SetPoint("TOPRIGHT", row, "TOPRIGHT", -5, -24.5)
        row.detail:SetWordWrap(true)
        if row.detail.SetMaxLines then
            row.detail:SetMaxLines(2)
        end

        Tip.rows[i] = row
    end

    -- 4. Footer bar (18px, anchored to bottom of content)
    local footer = CreateFrame("Frame", nil, content)
    footer:SetPoint("BOTTOMLEFT", content, "BOTTOMLEFT", 0, 0)
    footer:SetPoint("BOTTOMRIGHT", content, "BOTTOMRIGHT", 0, 0)
    footer:SetHeight(18)
    footer:EnableMouse(false)

    footer.bg = footer:CreateTexture(nil, "BACKGROUND")
    footer.bg:SetAllPoints(footer)
    footer.bg:SetColorTexture(0.032, 0.082, 0.134, 0.94)

    footer.topRule = footer:CreateTexture(nil, "BORDER")
    footer.topRule:SetPoint("TOPLEFT", footer, "TOPLEFT", 0, 0)
    footer.topRule:SetPoint("TOPRIGHT", footer, "TOPRIGHT", 0, 0)
    footer.topRule:SetHeight(1)
    footer.topRule:SetColorTexture(0.24, 0.46, 0.66, 0.44)

    footer.left = U.createFontString(footer, 7.4, 0.88, 0.86, 0.78, false, "LEFT")
    footer.left:SetPoint("LEFT", footer, "LEFT", 6, 0)
    footer.left:SetPoint("RIGHT", footer, "RIGHT", -64, 0)
    footer.left:SetWordWrap(false)

    footer.right = U.createFontString(footer, 7.2, 0.62, 0.78, 0.90, false, "RIGHT")
    footer.right:SetPoint("RIGHT", footer, "RIGHT", -5, 0)
    footer.right:SetText("Click -> Graph")
    footer.right:SetWordWrap(false)
    Tip.footer = footer

    -- 5. Packet Refs & Tools strip (anchored directly above footer)
    local metaStrip = CreateFrame("Frame", nil, content)
    metaStrip:SetPoint("BOTTOMLEFT", footer, "TOPLEFT", 0, 0)
    metaStrip:SetPoint("BOTTOMRIGHT", footer, "TOPRIGHT", 0, 0)
    metaStrip:SetHeight(20)
    metaStrip:EnableMouse(false)
    metaStrip:Hide()

    metaStrip.bg = metaStrip:CreateTexture(nil, "BACKGROUND")
    metaStrip.bg:SetAllPoints(metaStrip)
    metaStrip.bg:SetColorTexture(0.022, 0.056, 0.094, 0.92)

    metaStrip.topRule = metaStrip:CreateTexture(nil, "BORDER")
    metaStrip.topRule:SetPoint("TOPLEFT", metaStrip, "TOPLEFT", 0, 0)
    metaStrip.topRule:SetPoint("TOPRIGHT", metaStrip, "TOPRIGHT", 0, 0)
    metaStrip.topRule:SetHeight(1)
    metaStrip.topRule:SetColorTexture(0.22, 0.42, 0.60, 0.40)

    metaStrip.line1 = U.createFontString(metaStrip, 7.4, 0.38, 0.86, 0.98, false, "LEFT")
    metaStrip.line1:SetPoint("TOPLEFT", metaStrip, "TOPLEFT", 6, -3)
    metaStrip.line1:SetPoint("TOPRIGHT", metaStrip, "TOPRIGHT", -5, -3)
    metaStrip.line1:SetWordWrap(false)

    metaStrip.line2 = U.createFontString(metaStrip, 7.4, 0.78, 0.64, 1.00, false, "LEFT")
    metaStrip.line2:SetPoint("TOPLEFT", metaStrip, "TOPLEFT", 6, -14)
    metaStrip.line2:SetPoint("TOPRIGHT", metaStrip, "TOPRIGHT", -5, -14)
    metaStrip.line2:SetWordWrap(false)
    metaStrip.line2:Hide()
    Tip.metaStrip = metaStrip

    Tip.frame = frame
    return frame
end

local function splitStepText(st)
    local kind = string.upper(U.truncate(st.kind or "STEP", 9))
    local title = U.cleanLine(st.title)
    local label = U.cleanLine(st.label)
    local detail = U.cleanLine(st.detail)
    local head, sub = "", ""

    if title ~= "" then
        head = title
        if detail ~= "" and detail ~= title then
            sub = detail
        elseif label ~= "" and label ~= title then
            sub = label
        end
    elseif label ~= "" then
        if detail ~= "" and detail ~= label then
            head = label
            sub = detail
        else
            local a, b = label:match("^(.-)%s+·%s+(.+)$")
            if not a then
                a, b = label:match("^(.-)%s+%->%s+(.+)$")
            end
            if a and b and #a <= 24 then
                head, sub = a, b
            else
                head = label
            end
        end
    elseif detail ~= "" then
        head = detail
    end

    if sub == "" then
        if type(st.refs) == "table" and #st.refs > 0 then
            local names = {}
            for i = 1, math.min(3, #st.refs) do
                names[#names + 1] = U.shortRefName(st.refs[i])
            end
            sub = table.concat(names, " · ")
        elseif U.cleanLine(st.skill) ~= "" and head ~= U.cleanLine(st.skill) then
            sub = U.cleanLine(st.skill)
        end
    end

    return kind, head, sub
end

function TraceTip:Anchor(_, _)
    local tip = ensureTraceTooltip()
    local mapPanel = ns.MinimapPanel and ns.MinimapPanel.frame
    tip:ClearAllPoints()
    if mapPanel then
        if tip:GetParent() ~= mapPanel then
            tip:SetParent(mapPanel)
            tip:SetFrameStrata("HIGH")
            tip:SetFrameLevel(50)
        end
        -- Exact QuestDrawer takeover: flush on MinimapPanel's top & left/right edges!
        tip:SetPoint("BOTTOMLEFT", mapPanel, "TOPLEFT", 0, 0)
        tip:SetPoint("BOTTOMRIGHT", mapPanel, "TOPRIGHT", 0, 0)
        return
    end
    tip:SetWidth(CONST.DEFAULT_MAP_SIZE)
    tip:SetPoint("BOTTOMRIGHT", _G.UIParent, "BOTTOMRIGHT", -24, 210)
end

function TraceTip:RefreshContent(now)
    local tip = ensureTraceTooltip()
    local snap = State.snapshot or {}
    local isLive, stateKey, _, sr, sg, sb = resolveEffectiveState(snap, now)

    local act = type(snap.activity) == "table" and snap.activity or nil
    local useCached = false
    local inspectingIdle = (not isLive) and (State.tipHoverOwner ~= nil or State.tipPinned)
    if inspectingIdle and (not act or (type(act.steps) ~= "table" or #act.steps == 0) and U.trim(act.prompt) == "") and State.lastActivity then
        act = State.lastActivity
        useCached = true
    end
    act = act or {}

    if useCached and not isLive then
        local cStatus = string.lower(U.trim(act.status or act.phase or "completed"))
        if cStatus == "error" then
            stateKey = "error"
        elseif cStatus == "completed" or cStatus == "done" or (type(act.steps) == "table" and #act.steps > 0) then
            stateKey = "completed"
        else
            stateKey = "idle"
        end
        sr, sg, sb = U.stateColor(stateKey, nil)
    end

    local steps = type(act.steps) == "table" and act.steps or {}
    local stepCount = #steps
    local compName = U.trim(snap.companionName)
    if compName == "" then compName = State.lastCompanionName or "Squancher" end

    local panelW = (ns.MinimapPanel and U.safeNum(ns.MinimapPanel.width)) or CONST.DEFAULT_MAP_SIZE
    local innerW = math.max(120, panelW - 8)

    local promptRaw = U.cleanLine(act.prompt)
    local isStreaming = isLive and (stateKey == "listening" or act.partial == true)
    local showHeardBox = (promptRaw ~= "") and (stepCount == 0) and (
        isStreaming or stateKey == "thinking" or stateKey == "tool" or stateKey == "speaking"
    )

    -- 1. Live status strip
    Tip.header.accent:SetColorTexture(sr, sg, sb, 0.85)
    local pillLabel = CONST.PILL_LABELS[stateKey] or "IDLE"
    if stateKey == "thinking" and isLive then
        pillLabel = "THINKING"
    end
    Tip.header.pill:SetBadge(pillLabel, sr, sg, sb, 68)

    local elapsedS = (State.turnStartAt > 0) and math.max(0, now - State.turnStartAt) or 0
    local latText = ""
    if isLive then
        latText = U.formatHudTimer(elapsedS, act.latencyMs, true)
    elseif U.safeNum(act.latencyMs) then
        latText = U.formatDurationMs(act.latencyMs)
    elseif stepCount > 0 and type(steps[stepCount]) == "table" and U.safeNum(steps[stepCount].ms) then
        latText = U.formatDurationMs(steps[stepCount].ms)
    end
    Tip.header.latency:SetText(latText)
    if showHeardBox and isStreaming then
        Tip.header.stepsCount:SetText("live")
        Tip.header.stepsCount:SetTextColor(0.36, 0.88, 1.00, 1.0)
    else
        Tip.header.stepsCount:SetText(string.format("%d %s", stepCount, stepCount == 1 and "step" or "steps"))
        Tip.header.stepsCount:SetTextColor(0.56, 0.70, 0.84, 1.0)
    end

    -- 2. Prompt / Objective strip
    local promptDisplay
    if showHeardBox then
        if isStreaming then
            promptDisplay = "Listening · live words"
            Tip.promptBox.text:SetTextColor(0.46, 0.86, 1.00, 1)
        elseif stateKey == "speaking" then
            promptDisplay = "Speaking response..."
            Tip.promptBox.text:SetTextColor(1.00, 0.84, 0.42, 1)
        else
            promptDisplay = "Gathering context & tools..."
            Tip.promptBox.text:SetTextColor(0.76, 0.64, 0.98, 1)
        end
    elseif promptRaw ~= "" then
        promptDisplay = '"' .. U.escapePipes(U.truncate(promptRaw, 110)) .. '"'
        Tip.promptBox.text:SetTextColor(0.90, 0.93, 0.97, 1)
    elseif stateKey == "listening" then
        promptDisplay = "Listening for voice cue..."
        Tip.promptBox.text:SetTextColor(0.56, 0.84, 0.98, 1)
    elseif stateKey == "thinking" or stateKey == "tool" then
        promptDisplay = "Thinking on voice request..."
        Tip.promptBox.text:SetTextColor(0.76, 0.64, 0.98, 1)
    else
        promptDisplay = "Ready · ask Squancher anything"
        Tip.promptBox.text:SetTextColor(0.60, 0.72, 0.84, 0.95)
    end
    Tip.promptBox.bar:SetColorTexture(sr, sg, sb, 0.82)
    Tip.promptBox.text:SetWidth(innerW - 16)
    Tip.promptBox.text:SetText(promptDisplay)
    local measuredPromptH = U.safeNum(Tip.promptBox.text:GetStringHeight()) or 0
    if measuredPromptH < 10 then
        measuredPromptH = (#promptDisplay > 28) and 22 or 12
    end
    local promptH = showHeardBox and 20 or U.clamp(math.ceil(measuredPromptH) + 8, 22, 42)
    Tip.promptBox:SetHeight(promptH)

    -- 3. Vertical Action Trace Step Cards (up to 8 most recent steps)
    local startIdx = math.max(1, stepCount - CONST.TIP_MAX_ROWS + 1)
    local shownRows = 0
    local rowsY = 0
    local latestStepSummary = nil

    for idx = startIdx, stepCount do
        shownRows = shownRows + 1
        local st = steps[idx]
        local row = Tip.rows[shownRows]
        local kind, head, sub = splitStepText(st)
        local stateText, pr, pg, pb = U.stepStateStyle(st.state)
        local kindLabel, kr, kg, kb = U.stepKindStyle(st.kind or kind)
        local isErr = string.lower(U.trim(st.state)) == "error" or string.lower(U.trim(st.state)) == "failed"
        local ar, ag, ab = kr, kg, kb
        if isErr then
            ar, ag, ab = 0.96, 0.34, 0.34
        end

        if shownRows % 2 == 0 then
            row.bg:SetColorTexture(0.036, 0.080, 0.128, 0.74)
        else
            row.bg:SetColorTexture(0.022, 0.052, 0.088, 0.52)
        end
        row.accent:SetColorTexture(ar, ag, ab, 0.96)
        row.num:SetTextColor(ar, ag, ab, 1.0)

        row.num:SetText(string.format("%02d %s", tonumber(st.index) or idx, kindLabel))
        row.time:SetText(U.safeNum(st.ms) and U.formatDurationMs(st.ms) or "")
        row.pill:SetBadge(stateText, pr, pg, pb, 48)

        row.head:SetTextColor(0.96, 0.95, 0.92, 1.0)
        row.head:SetText(U.escapePipes(U.truncate(head ~= "" and head or kindLabel, 34)))

        local rowH
        if sub ~= "" then
            row.detail:SetTextColor(0.74, 0.83, 0.92, 0.96)
            row.detail:SetWidth(innerW - 12)
            row.detail:SetText(U.escapePipes(U.truncate(sub, 92)))
            row.detail:Show()
            local dh = U.safeNum(row.detail:GetStringHeight()) or 10
            rowH = math.max(38, 26 + math.min(24, math.ceil(dh)) + 4)
        else
            row.detail:Hide()
            rowH = 28
        end

        row:SetHeight(rowH)
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", Tip.rowsHost, "TOPLEFT", 0, -rowsY)
        row:SetPoint("TOPRIGHT", Tip.rowsHost, "TOPRIGHT", 0, -rowsY)
        row:Show()
        rowsY = rowsY + rowH

        latestStepSummary = (head ~= "" and head) or (sub ~= "" and sub) or kindLabel
    end

    for k = shownRows + 1, CONST.TIP_MAX_ROWS do
        Tip.rows[k]:Hide()
    end

    if shownRows == 0 and showHeardBox and Tip.heardBox then
        Tip.rowsHost.emptyText:Hide()
        local hb = Tip.heardBox
        local pulse = 0.5 + 0.5 * math.sin((State.animTime or now) * 6.4)
        if isStreaming then
            local ar, ag, ab = 0.24, 0.82, 1.00
            hb.topAccent:SetColorTexture(ar, ag, ab, 0.88)
            hb.leftAccent:SetColorTexture(ar, ag, ab, 0.94)
            hb.rightRule:SetColorTexture(0.20, 0.48, 0.68, 0.36)
            hb.botRule:SetColorTexture(0.20, 0.48, 0.68, 0.36)
            hb.kickerRule:SetColorTexture(0.22, 0.54, 0.76, 0.30)
            hb.dot:SetColorTexture(0.32, 0.90, 1.00, 0.40 + 0.60 * pulse)
            hb.kicker:SetText("HEARD LIVE")
            hb.kicker:SetTextColor(0.34, 0.88, 1.00, 1.0)
        else
            local gr, gg, gb = 0.94, 0.76, 0.34
            hb.topAccent:SetColorTexture(gr, gg, gb, 0.82)
            hb.leftAccent:SetColorTexture(gr, gg, gb, 0.88)
            hb.rightRule:SetColorTexture(0.56, 0.46, 0.24, 0.34)
            hb.botRule:SetColorTexture(0.56, 0.46, 0.24, 0.34)
            hb.kickerRule:SetColorTexture(0.62, 0.50, 0.26, 0.28)
            hb.dot:SetColorTexture(0.94, 0.78, 0.36, 0.92)
            hb.kicker:SetText("HEARD")
            hb.kicker:SetTextColor(0.94, 0.78, 0.36, 1.0)
        end

        local heardTextW = math.max(90, innerW - 22)
        local heardBody = U.escapePipes(U.truncate(promptRaw, 280))
        if isStreaming then
            local cr = math.floor((0.16 + 0.24 * pulse) * 255 + 0.5)
            local cg = math.floor((0.42 + 0.52 * pulse) * 255 + 0.5)
            local cb = math.floor((0.56 + 0.44 * pulse) * 255 + 0.5)
            heardBody = heardBody .. string.format(" |cff%02x%02x%02x|| |r", cr, cg, cb)
        end
        hb.text:SetWidth(heardTextW)
        hb.text:SetTextColor(0.95, 0.97, 1.00, 1.0)
        hb.text:SetText(heardBody)

        local measuredHeardH = U.safeNum(hb.text:GetStringHeight()) or 0
        if measuredHeardH < 12 then
            local approxLines = U.clamp(math.ceil(#promptRaw / math.max(12, math.floor(heardTextW / 6))), 1, 7)
            measuredHeardH = approxLines * 13
        end
        local heardMinH = math.max(54, 22 + math.min(104, math.ceil(measuredHeardH)) + 10)
        rowsY = heardMinH + 8
        hb:Show()
    elseif shownRows == 0 then
        if Tip.heardBox then Tip.heardBox:Hide() end
        if stateKey == "listening" then
            Tip.rowsHost.emptyText:SetText("Listening for your voice...")
        elseif stateKey == "thinking" or stateKey == "tool" then
            Tip.rowsHost.emptyText:SetText("Gathering context & tools...")
        else
            Tip.rowsHost.emptyText:SetText("Ready · hover after any turn")
        end
        Tip.rowsHost.emptyText:Show()
        rowsY = 26
    else
        if Tip.heardBox then Tip.heardBox:Hide() end
        Tip.rowsHost.emptyText:Hide()
    end
    Tip.rowsHost:SetHeight(rowsY)

    -- 4. Packet Refs & Tools strip
    local refs = (type(act.activeRefs) == "table" and #act.activeRefs > 0) and act.activeRefs
        or (type(act.suppliedRefs) == "table" and act.suppliedRefs) or {}
    local skills = type(act.activeSkills) == "table" and act.activeSkills or {}

    local refText = ""
    if #refs > 0 then
        local shortNames = {}
        local seen = {}
        for i = 1, math.min(4, #refs) do
            local nm = U.shortRefName(refs[i])
            if nm ~= "" and not seen[nm] then
                seen[nm] = true
                shortNames[#shortNames + 1] = nm
            end
        end
        if #shortNames > 0 then
            refText = table.concat(shortNames, " · ")
        end
    end

    local skillText = ""
    if #skills > 0 then
        local skNames = {}
        local seen = {}
        for i = 1, math.min(3, #skills) do
            local sk = U.cleanLine(skills[i])
            if sk ~= "" and not seen[sk] then
                seen[sk] = true
                skNames[#skNames + 1] = sk
            end
        end
        if #skNames > 0 then
            skillText = table.concat(skNames, " · ")
        end
    end

    local metaH = 0
    if refText ~= "" or skillText ~= "" then
        if refText ~= "" and skillText ~= "" then
            Tip.metaStrip.line1:SetText("|cff588ca8REFS|r |cff62dcef" .. U.escapePipes(U.truncate(refText, 32)) .. "|r")
            Tip.metaStrip.line2:SetText("|cff8874b8TOOLS|r |cffd4b8ff" .. U.escapePipes(U.truncate(skillText, 32)) .. "|r")
            Tip.metaStrip.line2:Show()
            metaH = 26
        elseif refText ~= "" then
            Tip.metaStrip.line1:SetText("|cff588ca8REFS|r |cff62dcef" .. U.escapePipes(U.truncate(refText, 34)) .. "|r")
            Tip.metaStrip.line2:Hide()
            metaH = 16
        else
            Tip.metaStrip.line1:SetText("|cff8874b8TOOLS|r |cffd4b8ff" .. U.escapePipes(U.truncate(skillText, 34)) .. "|r")
            Tip.metaStrip.line2:Hide()
            metaH = 16
        end
        Tip.metaStrip:SetHeight(metaH)
        Tip.metaStrip:Show()
    else
        Tip.metaStrip:Hide()
    end

    -- 5. Footer status bar
    local botSummary
    if #skills > 0 and (stateKey == "tool" or stateKey == "thinking" or stateKey == "completed") then
        botSummary = compName .. " · " .. U.cleanLine(skills[1])
    elseif latestStepSummary then
        botSummary = compName .. " · " .. latestStepSummary
    elseif stateKey == "listening" then
        botSummary = compName .. " · Listening"
    elseif stateKey == "thinking" or stateKey == "tool" then
        botSummary = compName .. " · Thinking"
    elseif stateKey == "speaking" then
        botSummary = compName .. " · Speaking"
    else
        botSummary = compName .. " · Standby"
    end
    Tip.footer.left:SetText(U.escapePipes(U.truncate(botSummary, 18)))

    -- Match QuestDrawer height cleanly (or grow upward cleanly if QuestDrawer is collapsed)
    local neededH = 8 + 8 + 22 + promptH + rowsY + metaH + 18 + 6
    local qFrame = ns.QuestDrawer and ns.QuestDrawer.frame
    local qH = (qFrame and qFrame:IsShown() and U.safeNum(qFrame:GetHeight())) or 0
    local finalH = math.max(neededH, qH > 32 and qH or 170)
    tip:SetHeight(finalH)

    if shownRows == 0 and showHeardBox and Tip.heardBox then
        local availRowsH = math.max(rowsY, (finalH - 8) - (8 + 22 + promptH) - (metaH + 18) - 4)
        Tip.rowsHost:SetHeight(availRowsH)
        Tip.heardBox:ClearAllPoints()
        Tip.heardBox:SetPoint("TOPLEFT", Tip.rowsHost, "TOPLEFT", 4, -4)
        Tip.heardBox:SetPoint("TOPRIGHT", Tip.rowsHost, "TOPRIGHT", -4, -4)
        Tip.heardBox:SetHeight(math.max(48, availRowsH - 8))
    end
    State.tipDirty = false
    State.tipLastRefresh = now
end

function TraceTip:UpdateVisibility(now)
    -- Drop stale hover if the hovered frame was hidden
    if State.tipHoverOwner and State.tipHoverOwner.IsVisible then
        local ok, vis = pcall(State.tipHoverOwner.IsVisible, State.tipHoverOwner)
        if not ok or not vis then
            State.tipHoverOwner = nil
            State.tipHoverSide = nil
        end
    end

    local snap = State.snapshot or {}
    local isLive, stateKey = resolveEffectiveState(snap, now)
    local act = type(snap.activity) == "table" and snap.activity or {}
    local hasHeardPrompt = U.cleanLine(act.prompt) ~= ""
    local liveWantsTrace = isLive and (
        (stateKey == "listening" and hasHeardPrompt)
        or stateKey == "thinking"
        or stateKey == "tool"
        or stateKey == "speaking"
    )

    local wantShow = false
    local anchorFrame = nil
    local side = "minimap"
    local targetAlpha = 1.0

    if State.tipHoverOwner then
        wantShow = true
        anchorFrame = State.tipHoverOwner
        side = State.tipHoverSide or "minimap"
        targetAlpha = 1.0
    elseif State.tipPinned then
        wantShow = true
        anchorFrame = ns.MinimapPanel and ns.MinimapPanel.frame
        side = "minimap"
        targetAlpha = 1.0
    elseif liveWantsTrace and State.wasLiveActive then
        wantShow = true
        anchorFrame = ns.MinimapPanel and ns.MinimapPanel.frame
        side = "minimap"
        targetAlpha = 1.0
    elseif (State.phase == "lingering" or (State.phase == "fading_out" and State.tipVisible)) and State.alpha > 0.01 then
        wantShow = true
        anchorFrame = ns.MinimapPanel and ns.MinimapPanel.frame
        side = "minimap"
        targetAlpha = State.alpha
    end

    if wantShow then
        local tip = ensureTraceTooltip()
        if State.tipDirty or not State.tipVisible or (now - State.tipLastRefresh) >= 0.12 then
            TraceTip:RefreshContent(now)
        end
        TraceTip:Anchor(anchorFrame, side)
        local alpha = U.clamp(targetAlpha, 0, 1)
        tip:SetAlpha(alpha)
        tip:EnableMouse(alpha > 0.15)
        if not tip:IsShown() then
            tip:Show()
        end
        State.tipVisible = true
    else
        State.traceHovered = false
        if Tip.frame and Tip.frame:IsShown() then
            Tip.frame:EnableMouse(false)
            Tip.frame:Hide()
            Tip.frame:SetAlpha(0)
        end
        State.tipVisible = false
    end
end

-- ---------------------------------------------------------------------------
-- Driver Loop & State Machine
-- ---------------------------------------------------------------------------

local function ensureDriver()
    if State.driver then return State.driver end
    local drv = CreateFrame("Frame", nil, _G.UIParent)
    drv:Hide()
    drv:SetScript("OnUpdate", function(_, elapsed)
        local dt = math.min(U.safeNum(elapsed) or 0.016, 0.1)
        Mini:OnUpdate(dt)
    end)
    State.driver = drv
    return drv
end

local function syncDriverRunning()
    local drv = ensureDriver()
    local needed = Demo.active or (State.phase ~= "hidden") or State.tipVisible
    if needed then
        if not drv:IsShown() then drv:Show() end
    else
        if drv:IsShown() then drv:Hide() end
    end
end

function Mini:OnSnapshotChanged()
    local now = U.nowMono()
    local snap = buildEffectiveSnapshot(now)
    State.snapshot = snap
    recordCachedTrace(snap)
    State.tipDirty = true

    local isLive, stateKey = resolveEffectiveState(snap, now)
    local act = type(snap.activity) == "table" and snap.activity or {}
    local turnKey = tostring(act.turnId or "") .. "|" .. tostring(act.prompt or "")
    if turnKey == "|" then
        turnKey = stateKey
    end

    -- Clear early-dismiss flag if turn changed or activity went idle
    if not isLive then
        State.dismissedTurnKey = nil
    elseif State.dismissedTurnKey and State.dismissedTurnKey ~= turnKey then
        State.dismissedTurnKey = nil
    end

    if isLive and State.dismissedTurnKey ~= turnKey then
        local isStreamingPartial = (stateKey == "listening" or act.partial == true)
        if not State.wasLiveActive then
            State.currentTurnKey = turnKey
            State.turnStartAt = now
        elseif State.currentTurnKey ~= turnKey then
            State.currentTurnKey = turnKey
            if not isStreamingPartial or State.turnStartAt <= 0 then
                State.turnStartAt = now
            end
        end
        State.wasLiveActive = true
        self:SyncToMinimapPanel()
        local overlay = ensureMinimapOverlay()
        if State.phase == "hidden" or State.phase == "fading_out" or State.phase == "lingering" then
            if State.alpha >= 0.99 then
                State.phase = "active"
                State.alpha = 1
            else
                State.phase = "fading_in"
                -- Reverse quadratic ease-out so resuming mid-fade has zero jump
                local t = 1.0 - math.sqrt(math.max(0, 1.0 - State.alpha))
                State.fadeProgress = t * CONST.FADE_IN_S
            end
        end
        overlay:EnableMouse(true)
        if not overlay:IsShown() then
            overlay:Show()
        end
        self:RefreshHudText()
        renderMiniGraphFrame(now)
    else
        if State.wasLiveActive then
            State.wasLiveActive = false
            if State.phase == "fading_in" or State.phase == "active" then
                local hasBody = (type(act.steps) == "table" and #act.steps > 0) or U.trim(act.prompt) ~= ""
                if hasBody then
                    State.phase = "lingering"
                    State.lingerRemaining = CONST.LINGER_S
                else
                    -- Cancelled/empty wake trigger: fade out immediately instead of
                    -- lingering and resurfacing the prior completed trace.
                    State.phase = "fading_out"
                    State.fadeProgress = (1.0 - U.clamp(State.alpha, 0, 1)) * CONST.FADE_OUT_S
                end
            end
        end
        if Graph.overlay and Graph.overlay:IsShown() then
            self:RefreshHudText()
        end
    end

    updateIdlePipVisibility()
    TraceTip:UpdateVisibility(now)
    syncDriverRunning()
end

function Mini:OnUpdate(dt)
    local now = U.nowMono()
    State.animTime = State.animTime + dt

    if Demo.active then
        Demo.step(now)
    else
        -- Catch voice or activity TTL expiry cleanly even without a push callback
        local snap = State.snapshot
        if snap and State.wasLiveActive then
            local voiceExp = U.safeNum(snap.voiceExpiresAt) or 0
            local actExp = U.safeNum(snap.activityExpiresAt) or 0
            if (voiceExp > 0 and now > voiceExp) or (actExp > 0 and now > actExp) then
                self:OnSnapshotChanged()
            end
        end
    end

    local overlay = Graph.overlay
    if State.phase == "fading_in" then
        State.fadeProgress = State.fadeProgress + dt
        local t = U.clamp(State.fadeProgress / CONST.FADE_IN_S, 0, 1)
        -- Quadratic ease-out
        State.alpha = 1.0 - (1.0 - t) * (1.0 - t)
        if t >= 1.0 then
            State.alpha = 1.0
            State.phase = "active"
        end
        if overlay then
            overlay:SetAlpha(State.alpha)
            overlay:EnableMouse(true)
            if not overlay:IsShown() then overlay:Show() end
        end
    elseif State.phase == "active" then
        State.alpha = 1.0
        if overlay then
            overlay:SetAlpha(1.0)
        end
    elseif State.phase == "lingering" then
        State.alpha = 1.0
        if overlay then
            overlay:SetAlpha(1.0)
        end
        -- Pause linger countdown while the user hovers either the minimap graph or the Action Trace panel
        -- Verify live IsMouseOver so right-click camera drags that skip OnLeave cannot freeze linger.
        if State.minimapHovered and overlay and type(overlay.IsMouseOver) == "function" and not overlay:IsMouseOver() then
            State.minimapHovered = false
        end
        if State.traceHovered and Tip.frame and type(Tip.frame.IsMouseOver) == "function" and not Tip.frame:IsMouseOver() then
            State.traceHovered = false
        end
        if not State.minimapHovered and not State.traceHovered then
            State.lingerRemaining = State.lingerRemaining - dt
            if State.lingerRemaining <= 0 then
                State.phase = "fading_out"
                State.fadeStartAlpha = State.alpha
                State.fadeProgress = 0
            end
        end
    elseif State.phase == "fading_out" then
        State.fadeProgress = State.fadeProgress + dt
        local t = U.clamp(State.fadeProgress / CONST.FADE_OUT_S, 0, 1)
        State.alpha = (State.fadeStartAlpha or 1.0) * (1.0 - t) * (1.0 - t)
        if State.alpha <= 0.01 or t >= 1.0 then
            State.alpha = 0
            State.phase = "hidden"
            State.minimapHovered = false
            if overlay then
                overlay:SetAlpha(0)
                overlay:EnableMouse(false)
                overlay:Hide()
            end
            updateIdlePipVisibility()
        elseif overlay then
            overlay:SetAlpha(State.alpha)
        end
    end

    if overlay and overlay:IsShown() and State.alpha > 0.01 then
        renderMiniGraphFrame(now)
        if (now - State.lastTimerRefresh) >= 0.10 then
            State.lastTimerRefresh = now
            self:RefreshHudText()
        end
    end

    TraceTip:UpdateVisibility(now)
    syncDriverRunning()
end

-- ---------------------------------------------------------------------------
-- Public API & External Triggers
-- ---------------------------------------------------------------------------

function Mini:ShowTraceTooltip(anchorFrame, side)
    local now = U.nowMono()
    if not State.snapshot then
        State.snapshot = buildEffectiveSnapshot(now)
        recordCachedTrace(State.snapshot)
    end
    State.tipHoverOwner = anchorFrame or (ns.MinimapPanel and ns.MinimapPanel.frame)
    State.tipHoverSide = side or "minimap"
    State.tipDirty = true
    TraceTip:UpdateVisibility(now)
    syncDriverRunning()
end

function Mini:HideTraceTooltip(anchorFrame)
    if not anchorFrame or State.tipHoverOwner == anchorFrame then
        State.tipHoverOwner = nil
        State.tipHoverSide = nil
    end
    TraceTip:UpdateVisibility(U.nowMono())
    syncDriverRunning()
end

function Mini:TogglePinnedTooltip()
    local now = U.nowMono()
    State.tipPinned = not State.tipPinned
    if State.tipPinned then
        State.snapshot = buildEffectiveSnapshot(now)
        recordCachedTrace(State.snapshot)
        State.tipDirty = true
    else
        State.tipHoverOwner = nil
        State.tipHoverSide = nil
    end
    TraceTip:UpdateVisibility(now)
    syncDriverRunning()
    return State.tipPinned
end

function Mini:DismissEarly()
    if Demo.active then
        Demo.stop(true)
    end
    State.dismissedTurnKey = State.currentTurnKey or "__dismissed__"
    State.wasLiveActive = false
    State.minimapHovered = false
    if State.tipHoverOwner == Graph.overlay then
        State.tipHoverOwner = nil
        State.tipHoverSide = nil
    end
    if Graph.overlay then
        Graph.overlay:EnableMouse(false)
    end
    if State.phase ~= "hidden" then
        State.phase = "fading_out"
        State.fadeStartAlpha = State.alpha
        State.fadeProgress = 0
    end
    syncDriverRunning()
end

function Mini:HideAll()
    Demo.stop(true)
    State.tipPinned = false
    State.tipHoverOwner = nil
    State.tipHoverSide = nil
    State.minimapHovered = false
    State.dismissedTurnKey = State.currentTurnKey or "__dismissed__"
    State.wasLiveActive = false
    State.phase = "hidden"
    State.alpha = 0
    if Graph.overlay then
        Graph.overlay:SetAlpha(0)
        Graph.overlay:EnableMouse(false)
        Graph.overlay:Hide()
    end
    if Tip.frame then
        Tip.frame:SetAlpha(0)
        Tip.frame:Hide()
    end
    State.tipVisible = false
    updateIdlePipVisibility()
    syncDriverRunning()
end

function Mini:StartDemo()
    Demo.start()
end

function Mini:ToggleDemo()
    if Demo.active then
        self:DismissEarly()
        return false
    end
    Demo.start()
    return true
end

function ns:ShowActionTraceTooltip(anchorFrame, side)
    if self ~= ns then
        side = anchorFrame
        anchorFrame = self
    end
    return Mini:ShowTraceTooltip(anchorFrame, side)
end

function ns:HideActionTraceTooltip(anchorFrame)
    if self ~= ns then
        anchorFrame = self
    end
    return Mini:HideTraceTooltip(anchorFrame)
end

function ns:ToggleActionTraceDemo()
    return Mini:ToggleDemo()
end

-- ---------------------------------------------------------------------------
-- Upstream Hooks: CompanionReader, MinimapPanel, CompanionDrawer Portrait
-- ---------------------------------------------------------------------------

local function tryHookPortrait()
    if State.portraitHooked then return true end
    local drawer = ns.CompanionDrawer
    if not (drawer and type(drawer.GetPortraitFrame) == "function") then
        return false
    end
    local ok, pf = pcall(drawer.GetPortraitFrame, drawer)
    if not ok or not pf then return false end

    if not State.hookedPortraits[pf] then
        State.hookedPortraits[pf] = true
        if type(pf.EnableMouse) == "function" then
            pcall(pf.EnableMouse, pf, true)
        end
        if type(pf.HookScript) == "function" then
            pf:HookScript("OnEnter", function(self)
                Mini:ShowTraceTooltip(self, "portrait")
            end)
            pf:HookScript("OnLeave", function(self)
                Mini:HideTraceTooltip(self)
            end)
            pf:HookScript("OnHide", function(self)
                Mini:HideTraceTooltip(self)
            end)
        end
    end
    State.portraitHooked = true
    if State.portraitTicker and type(State.portraitTicker.Cancel) == "function" then
        pcall(State.portraitTicker.Cancel, State.portraitTicker)
        State.portraitTicker = nil
    end
    return true
end

local function installHooks()
    if not State.listenerRegistered and ns.CompanionReader and type(ns.CompanionReader.RegisterActivityListener) == "function" then
        State.listenerRegistered = true
        pcall(ns.CompanionReader.RegisterActivityListener, ns.CompanionReader, function()
            tryHookPortrait()
            Mini:OnSnapshotChanged()
        end)
    end

    if not State.layoutHooked and ns.MinimapPanel and type(ns.MinimapPanel.LayoutStack) == "function" and type(_G.hooksecurefunc) == "function" then
        State.layoutHooked = true
        _G.hooksecurefunc(ns.MinimapPanel, "LayoutStack", function()
            Mini:SyncToMinimapPanel()
            if State.tipVisible then
                State.tipDirty = true
                TraceTip:UpdateVisibility(U.nowMono())
            end
        end)
    end
    if not State.questHooked and ns.QuestDrawer and type(ns.QuestDrawer.FitReach) == "function" and type(_G.hooksecurefunc) == "function" then
        State.questHooked = true
        local function syncQuestHeight()
            if State.tipVisible then
                State.tipDirty = true
                TraceTip:UpdateVisibility(U.nowMono())
            end
        end
        _G.hooksecurefunc(ns.QuestDrawer, "FitReach", syncQuestHeight)
        if type(ns.QuestDrawer.Refit) == "function" then
            _G.hooksecurefunc(ns.QuestDrawer, "Refit", syncQuestHeight)
        end
    end

    Mini:SyncToMinimapPanel()
    tryHookPortrait()
end

if ns.DarkSkin and type(ns.DarkSkin.OnTheme) == "function" then
    ns.DarkSkin:OnTheme(function()
        State.graphSignature = ""
        if Graph.pip and Graph.pip.icon then
            local r, g, b = U.rimRGB()
            Graph.pip.icon:SetVertexColor(r, g, b, 0.92)
        end
        if State.snapshot then
            rebuildMiniGraphLayout(State.snapshot)
        end
    end)
end

local initFrame = CreateFrame("Frame")
initFrame:RegisterEvent("PLAYER_LOGIN")
initFrame:RegisterEvent("PLAYER_ENTERING_WORLD")
initFrame:SetScript("OnEvent", function()
    installHooks()
    Mini:OnSnapshotChanged()
    if _G.C_Timer and type(_G.C_Timer.After) == "function" then
        _G.C_Timer.After(0.4, function()
            installHooks()
            Mini:OnSnapshotChanged()
        end)
    end
    if not State.portraitHooked and not State.portraitTicker and _G.C_Timer and type(_G.C_Timer.NewTicker) == "function" then
        State.portraitTicker = _G.C_Timer.NewTicker(2.0, function()
            tryHookPortrait()
        end)
    end
end)

-- ---------------------------------------------------------------------------
-- Slash Commands: /sqtrace, /sqminigraph
-- ---------------------------------------------------------------------------

_G.SLASH_SQUANCHONTRACE1 = "/sqtrace"
_G.SLASH_SQUANCHONTRACE2 = "/sqminigraph"
_G.SlashCmdList["SQUANCHONTRACE"] = function(raw)
    local cmd = string.lower(U.trim(raw or ""))
    if cmd == "" or cmd == "toggle" then
        local shown = Mini:TogglePinnedTooltip()
        U.chatNotice(shown and "Action Trace tooltip pinned. (/sqtrace hide to dismiss)" or "Action Trace tooltip hidden.")
    elseif cmd == "demo" or cmd == "animate" or cmd == "preview" then
        Mini:StartDemo()
        U.chatNotice("Running 6-second Minimap Thinking Graph & Action Trace demo.")
    elseif cmd == "hide" or cmd == "close" or cmd == "off" then
        Mini:HideAll()
    else
        U.chatNotice("Usage: /sqtrace [toggle | demo | hide]")
    end
end
