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

    MAX_BRANCHES = 8,
    MAX_SATELLITES = 20,
    MAX_CROSS_LINKS = 24,
    MAX_COMETS = 8,
    MAX_PULSE_RINGS = 3,
    SHELL_SEGMENTS = 24,

    CAM_DIST = 2.65,
    ROUTE_SWEEP_S = 0.55,
    ROUTE_SEG1_END = 0.48,
    ARRIVAL_BLOOM_S = 0.65,

    CORE_PLASMA_RGB = { 0.78, 0.95, 1.00 },
    CORE_EMBER_RGB  = { 0.98, 0.42, 0.20 },
    SHELL_AQUA_RGB  = { 0.78, 1.00, 0.94 },

    OP_ACCENTS = {
        search   = { 0.40, 0.91, 0.98 },
        tool     = { 0.77, 0.71, 0.99 },
        speaking = { 0.98, 0.75, 0.14 },
        done     = { 0.43, 0.91, 0.72 },
        error    = { 0.98, 0.44, 0.52 },
    },

    DEFAULT_SKILLS = {
        { id = "wow.state",           label = "Character State",    aliases = { "state", "snapshot", "world snapshot" } },
        { id = "wow.panel",           label = "Option Panel",       aliases = { "choices", "panel", "options" } },
        { id = "wow.waypoint",        label = "3D Waypoint",        aliases = { "waypoint", "pin" } },
        { id = "wow.chat",            label = "In-World Chat",      aliases = { "chat", "say", "party" } },
        { id = "observations.recall", label = "Memory Recall",      aliases = { "recall", "memory" } },
        { id = "observations.retain", label = "Memory Retain",      aliases = { "retain", "remember" } },
        { id = "mcp.call",            label = "World Lookup (MCP)", aliases = { "mcp", "lookup", "search" } },
        { id = "mcp.inspect",         label = "MCP Inspect",        aliases = { "inspect" } },
        { id = "vault.read",          label = "Read Dossier",       aliases = { "dossier", "read" } },
        { id = "vault.search",        label = "Search Knowledge",   aliases = { "knowledge search" } },
    },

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

function U.setEdgeLayer(prim, layer, subLevel)
    if prim and prim.obj and prim.obj.SetDrawLayer then
        local sub = subLevel or 0
        if prim.layer ~= layer or prim.subLevel ~= sub then
            prim.obj:SetDrawLayer(layer, sub)
            prim.layer = layer
            prim.subLevel = sub
        end
    end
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
    nodeLayer = nil,
    fxLayer = nil,
    size = CONST.DEFAULT_MAP_SIZE,
    sphereR = 56,
    centerOffsetY = -1.5,

    nodes = {},
    nodeById = {},
    nodeByKey = {},
    aliasToId = {},
    edges = {},
    nodeSprites = {},
    edgePrims = {},
    beamPrims = {},
    orbitPrims = {},
    comets = {},
    pulseRings = {},

    -- Chronological Action Trace route sweep timestamps (cleared per turn / listening reset)
    routeStartAt = {},
    lastRouteTurnId = nil,
    lastRouteStateKey = nil,

    -- Reusable per-frame scratch tables (zero GC churn)
    depthOrder = {},
    activeRoutes = {},
    activeRouteKeys = {},
    activeNodeIgnite = {},
    activeNodeAccent = {},
    activeNodeArrivalAt = {},
    activeTrunkBeams = {},
    activeTrunkOrder = {},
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
        graph = base.graph,
        feed = base.feed,
        skills = base.skills,
        people = base.people,
        generatedAt = base.generatedAt,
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
    local feedGraph = snap and ((type(snap.graph) == "table" and snap.graph)
        or (type(snap.feed) == "table" and type(snap.feed.graph) == "table" and snap.feed.graph)) or nil
    if feedGraph and type(feedGraph.nodes) == "table" then
        for i = 1, #feedGraph.nodes do
            local n = feedGraph.nodes[i]
            if type(n) == "table" and n.kind == "article" and n.id and #refs < 4 then
                local bKey = n.branch or n.parent or ""
                if not seenBranch[bKey] then
                    seenBranch[bKey] = true
                    refs[#refs + 1] = n.id
                end
            end
        end
    end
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
    U.wipeTable(Graph.routeStartAt)
    Graph.lastRouteTurnId = Demo.turnId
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

local GOLDEN_ANGLE = 2.399963229728653

local function fibonacciSphereDir(index, total)
    local n = math.max(1, total)
    local y = 1.0 - ((index - 0.5) / n) * 2.0
    local r = math.sqrt(math.max(0, 1.0 - y * y))
    local theta = (index - 1) * GOLDEN_ANGLE
    return math.cos(theta) * r, y, math.sin(theta) * r
end

local function fibonacciConePoint(ux, uy, uz, index, total, shellR)
    -- Orthonormal tangent basis (t1, t2) around unit axis (ux, uy, uz)
    local rx, ry, rz = 0, 1, 0
    if math.abs(uy) > 0.88 then
        rx, ry, rz = 1, 0, 0
    end
    local t1x = ry * uz - rz * uy
    local t1y = rz * ux - rx * uz
    local t1z = rx * uy - ry * ux
    local t1Len = math.sqrt(t1x * t1x + t1y * t1y + t1z * t1z)
    if t1Len < 1e-6 then t1Len = 1 end
    t1x, t1y, t1z = t1x / t1Len, t1y / t1Len, t1z / t1Len

    local t2x = uy * t1z - uz * t1y
    local t2y = uz * t1x - ux * t1z
    local t2z = ux * t1y - uy * t1x

    local frac = (total <= 1) and 0.35 or ((index - 0.5) / total)
    local spread = 0.24 + 0.34 * math.sqrt(frac)
    local angle = (index - 1) * GOLDEN_ANGLE
    local cosS, sinS = math.cos(spread), math.sin(spread)
    local cosA, sinA = math.cos(angle), math.sin(angle)

    local dx = ux * cosS + (t1x * cosA + t2x * sinA) * sinS
    local dy = uy * cosS + (t1y * cosA + t2y * sinA) * sinS
    local dz = uz * cosS + (t1z * cosA + t2z * sinA) * sinS
    local dLen = math.sqrt(dx * dx + dy * dy + dz * dz)
    if dLen < 1e-6 then dLen = 1 end
    local rad = shellR or 0.95
    return (dx / dLen) * rad, (dy / dLen) * rad, (dz / dLen) * rad
end

local function computeCrossArcMidpoint(a, b)
    local ax, ay, az = a.x or 0, a.y or 0, a.z or 0
    local bx, by, bz = b.x or 0, b.y or 0, b.z or 0
    local rA = math.sqrt(ax * ax + ay * ay + az * az)
    local rB = math.sqrt(bx * bx + by * by + bz * bz)
    local targetR = math.max(0.72, math.max(rA, rB) * 1.04)

    local mx, my, mz = (ax + bx) * 0.5, (ay + by) * 0.5, (az + bz) * 0.5
    local mLen = math.sqrt(mx * mx + my * my + mz * mz)
    if mLen < 0.08 then
        -- Nearly antipodal: lift along a deterministic orthogonal direction
        mx, my, mz = -ay, ax, 0.35
        mLen = math.sqrt(mx * mx + my * my + mz * mz)
        if mLen < 1e-6 then
            mx, my, mz, mLen = 0, 1, 0, 1
        end
    end
    local s = targetR / mLen
    return mx * s, my * s, mz * s
end

local function extractGraphData(snap)
    if type(snap) ~= "table" then return nil end
    if type(snap.graph) == "table" and type(snap.graph.nodes) == "table" and #snap.graph.nodes > 0 then
        return snap.graph
    end
    if type(snap.feed) == "table" and type(snap.feed.graph) == "table"
        and type(snap.feed.graph.nodes) == "table" and #snap.feed.graph.nodes > 0 then
        return snap.feed.graph
    end
    return nil
end

local function extractBranchRGB(br)
    local r = U.safeNum(br.r)
    local g = U.safeNum(br.g)
    local b = U.safeNum(br.b)
    if not (r and g and b) and type(br.color) == "table" then
        r = U.safeNum(br.color[1] or br.color.r)
        g = U.safeNum(br.color[2] or br.color.g)
        b = U.safeNum(br.color[3] or br.color.b)
    end
    return r or 0.42, g or 0.78, b or 0.96
end

local function computeGraphSignature(snap, feedGraph, size)
    local sizeKey = tostring(math.floor((size or CONST.DEFAULT_MAP_SIZE) + 0.5))
    if feedGraph then
        local nodes = feedGraph.nodes
        local edges = type(feedGraph.edges) == "table" and feedGraph.edges or {}
        local firstId = nodes[1] and tostring(nodes[1].id or "") or ""
        local lastId = nodes[#nodes] and tostring(nodes[#nodes].id or "") or ""
        local genAt = type(snap) == "table" and tostring(snap.generatedAt or (snap.feed and snap.feed.generatedAt) or "") or ""
        return table.concat({ "G3D", sizeKey, tostring(#nodes), tostring(#edges), firstId, lastId, genAt }, "|")
    end
    local branches = (type(snap) == "table" and type(snap.branches) == "table" and #snap.branches > 0)
        and snap.branches or CONST.FALLBACK_BRANCHES
    local links = (type(snap) == "table" and type(snap.links) == "table" and #snap.links > 0)
        and snap.links or ((branches == CONST.FALLBACK_BRANCHES) and CONST.FALLBACK_LINKS or {})
    local skills = type(snap) == "table" and (snap.skills or (snap.feed and snap.feed.skills)) or nil
    local people = type(snap) == "table" and (snap.people or (snap.feed and snap.feed.people)) or nil
    local parts = { "F3D", sizeKey }
    local bCount = math.min(#branches, CONST.MAX_BRANCHES)
    for i = 1, bCount do
        local br = branches[i]
        parts[#parts + 1] = tostring(br.id or i) .. ":" .. tostring(type(br.articles) == "table" and #br.articles or 0)
    end
    parts[#parts + 1] = "S" .. tostring(type(skills) == "table" and #skills or 0)
    parts[#parts + 1] = "P" .. tostring(type(people) == "table" and #people or 0)
    parts[#parts + 1] = "L" .. tostring(type(links) == "table" and #links or 0)
    return table.concat(parts, "|")
end

local function addAlias(rawKey, nodeId, preferOverride)
    local k = string.lower(U.trim(rawKey))
    if k == "" then return end
    if preferOverride or not Graph.aliasToId[k] then
        Graph.aliasToId[k] = nodeId
    end
    local norm = k:gsub("[_%-%.]+", " "):gsub("%s+", " ")
    norm = U.trim(norm)
    if norm ~= "" and norm ~= k and not Graph.aliasToId[norm] then
        Graph.aliasToId[norm] = nodeId
    end
end

local function registerNodeLookup(node)
    if not node or not node.id then return end
    local id = tostring(node.id)
    Graph.nodeById[id] = node
    Graph.nodeByKey[id] = node
    Graph.nodeByKey[string.lower(id)] = node

    addAlias(id, id, true)
    local prefixStripped = id:match("^[%a]+:(.+)$")
    if prefixStripped and prefixStripped ~= "" then
        addAlias(prefixStripped, id, false)
    end
    if node.label and node.label ~= "" then
        addAlias(node.label, id, false)
    end
    if node.ref and node.ref ~= "" then
        Graph.nodeByKey[node.ref] = node
        addAlias(node.ref, id, false)
        addAlias(U.shortRefName(node.ref), id, false)
    end
    if node.depth and node.depth >= 2 then
        local shortId = U.shortRefName(id)
        if shortId ~= "" then
            addAlias(shortId, id, false)
        end
    end
    if type(node.aliases) == "table" then
        for i = 1, #node.aliases do
            addAlias(node.aliases[i], id, false)
        end
    end
end

local function resolveTargetNode(rawKey)
    local trimmed = U.trim(rawKey)
    if trimmed == "" then return nil end
    local direct = Graph.nodeById[trimmed] or Graph.nodeByKey[trimmed]
    if direct and direct.id ~= "__core__" then
        return direct
    end
    local low = string.lower(trimmed)
    local mappedId = Graph.aliasToId[low]
        or Graph.aliasToId["skill:" .. low]
        or Graph.aliasToId["person:" .. low]
        or Graph.aliasToId["branch:" .. low]
    if not mappedId then
        local stripped = low:gsub("%.md$", "")
        local short = string.lower(U.shortRefName(stripped))
        mappedId = Graph.aliasToId[stripped] or Graph.aliasToId[short]
        if not mappedId and short ~= "" then
            local shortNorm = U.trim(short:gsub("[_%-%.]+", " "):gsub("%s+", " "))
            mappedId = Graph.aliasToId[shortNorm]
        end
    end
    if not mappedId then
        local norm = U.trim(low:gsub("[_%-%.]+", " "):gsub("%s+", " "))
        mappedId = Graph.aliasToId[norm]
    end
    local node = mappedId and Graph.nodeById[mappedId] or nil
    if node and node.id ~= "__core__" then
        return node
    end
    return nil
end

local function minimapNodeSize(kind, depth, rawRadius)
    if kind == "core" or depth == 0 then
        return 14.5
    end
    local r = U.safeNum(rawRadius)
    if kind == "branch" or depth == 1 then
        if r then
            if r <= 2.2 then
                return U.clamp(7.8 * r, 6.4, 9.4)
            end
            return U.clamp(r * 0.62, 6.4, 9.4)
        end
        return 7.8
    end
    local base = (kind == "skill" or kind == "person") and 5.0 or 4.6
    if r then
        if r <= 2.2 then
            return U.clamp(base * r, 3.6, 6.0)
        end
        return U.clamp(r * 0.56, 3.6, 6.0)
    end
    return base
end

local function loadMiniGraphFromSpec(feedGraph, snap)
    local rawNodes = feedGraph.nodes
    local rawEdges = type(feedGraph.edges) == "table" and feedGraph.edges or {}
    local hasCore = false
    local missingPosIdx = 0
    local totalRaw = math.max(1, #rawNodes)

    for i = 1, #rawNodes do
        local rn = rawNodes[i]
        if type(rn) == "table" and rn.id then
            local id = tostring(rn.id)
            local kind = string.lower(U.trim(rn.kind or ""))
            if id == "__core__" or kind == "core" then
                kind = "core"
                hasCore = true
            elseif kind == "" then
                kind = (rn.depth == 1) and "branch" or "article"
            end
            local depth = U.safeNum(rn.depth)
            if not depth then
                depth = (kind == "core") and 0 or ((kind == "branch") and 1 or 2)
            end

            local x, y, z = U.safeNum(rn.x), U.safeNum(rn.y), U.safeNum(rn.z)
            if kind == "core" then
                x, y, z = 0, 0, 0
            elseif not (x and y and z) then
                missingPosIdx = missingPosIdx + 1
                local dx, dy, dz = fibonacciSphereDir(missingPosIdx, totalRaw)
                local rad = (depth == 1) and 0.54 or 0.94
                x, y, z = dx * rad, dy * rad, dz * rad
            else
                local len = math.sqrt(x * x + y * y + z * z)
                if len > 1.04 then
                    local inv = 1.0 / len
                    x, y, z = x * inv, y * inv, z * inv
                end
            end

            local cr, cg, cb = U.safeNum(rn.r), U.safeNum(rn.g), U.safeNum(rn.b)
            if kind == "core" then
                cr = cr or CONST.CORE_PLASMA_RGB[1]
                cg = cg or CONST.CORE_PLASMA_RGB[2]
                cb = cb or CONST.CORE_PLASMA_RGB[3]
            else
                cr, cg, cb = cr or 0.44, cg or 0.80, cb or 0.96
            end

            local parentId = rn.parent or rn.parentId
            if kind ~= "core" and (not parentId or parentId == "") then
                if depth == 1 then
                    parentId = "__core__"
                elseif rn.branch and rn.branch ~= "" then
                    parentId = "branch:" .. tostring(rn.branch)
                end
            end

            local node = {
                id = id,
                ref = rn.ref or ((kind == "article") and id or nil),
                label = U.cleanLine(rn.label) ~= "" and U.cleanLine(rn.label) or U.shortRefName(id),
                kind = kind,
                branch = rn.branch,
                depth = depth,
                x = x,
                y = y,
                z = z,
                r = cr,
                g = cg,
                b = cb,
                size = minimapNodeSize(kind, depth, rn.radius),
                parentId = parentId,
                aliases = type(rn.aliases) == "table" and rn.aliases or nil,
            }
            Graph.nodes[#Graph.nodes + 1] = node
            registerNodeLookup(node)
        end
    end

    if not hasCore then
        local compName = (type(snap) == "table" and U.trim(snap.companionName)) or State.lastCompanionName or "Squancher"
        local core = {
            id = "__core__",
            label = compName,
            kind = "core",
            depth = 0,
            x = 0,
            y = 0,
            z = 0,
            r = CONST.CORE_PLASMA_RGB[1],
            g = CONST.CORE_PLASMA_RGB[2],
            b = CONST.CORE_PLASMA_RGB[3],
            size = 14.5,
            parentId = nil,
            aliases = { "core", string.lower(compName) },
        }
        table.insert(Graph.nodes, 1, core)
        registerNodeLookup(core)
    end

    -- Edges from feed.graph
    local seenEdge = {}
    local crossCount = 0
    for i = 1, #rawEdges do
        local re = rawEdges[i]
        if type(re) == "table" then
            local aKey = re.a or re.source or re.from
            local bKey = re.b or re.target or re.to
            local na = aKey and (Graph.nodeById[aKey] or Graph.nodeByKey[aKey]) or nil
            local nb = bKey and (Graph.nodeById[bKey] or Graph.nodeByKey[bKey]) or nil
            if na and nb and na ~= nb then
                local ek = string.lower(U.trim(re.kind or "taxonomy"))
                if ek == "cross" then
                    if crossCount < CONST.MAX_CROSS_LINKS and na.kind ~= "core" and nb.kind ~= "core" then
                        local k1 = (na.id < nb.id) and (na.id .. "~" .. nb.id) or (nb.id .. "~" .. na.id)
                        if not seenEdge[k1] then
                            seenEdge[k1] = true
                            crossCount = crossCount + 1
                            local mx, my, mz = computeCrossArcMidpoint(na, nb)
                            Graph.edges[#Graph.edges + 1] = {
                                from = na.id,
                                to = nb.id,
                                kind = "cross",
                                subkind = "cross",
                                r = 0.42,
                                g = 0.74,
                                b = 0.90,
                                mx = mx,
                                my = my,
                                mz = mz,
                            }
                        end
                    end
                else
                    local fromNode, toNode = na, nb
                    if (nb.depth or 2) < (na.depth or 2) then
                        fromNode, toNode = nb, na
                    end
                    local kTax = fromNode.id .. "->" .. toNode.id
                    if not seenEdge[kTax] then
                        seenEdge[kTax] = true
                        Graph.edges[#Graph.edges + 1] = {
                            from = fromNode.id,
                            to = toNode.id,
                            kind = "taxonomy",
                            subkind = (fromNode.kind == "core") and "core_branch" or "branch_leaf",
                            r = toNode.r,
                            g = toNode.g,
                            b = toNode.b,
                        }
                    end
                end
            end
        end
    end

    -- Ensure every non-core node with a parentId has its taxonomy spoke connected
    for i = 1, #Graph.nodes do
        local node = Graph.nodes[i]
        if node.kind ~= "core" and node.parentId then
            local parent = Graph.nodeById[node.parentId]
            if parent and parent ~= node then
                local kTax = parent.id .. "->" .. node.id
                if not seenEdge[kTax] then
                    seenEdge[kTax] = true
                    Graph.edges[#Graph.edges + 1] = {
                        from = parent.id,
                        to = node.id,
                        kind = "taxonomy",
                        subkind = (parent.kind == "core") and "core_branch" or "branch_leaf",
                        r = node.r,
                        g = node.g,
                        b = node.b,
                    }
                end
            end
        end
    end
end

local function buildMiniGraphFromFeed(snap)
    local rawBranches = (type(snap) == "table" and type(snap.branches) == "table" and #snap.branches > 0)
        and snap.branches or CONST.FALLBACK_BRANCHES
    local rawLinks = (type(snap) == "table" and type(snap.links) == "table" and #snap.links > 0)
        and snap.links or ((rawBranches == CONST.FALLBACK_BRANCHES) and CONST.FALLBACK_LINKS or {})
    local rawSkills = (type(snap) == "table" and (
        (type(snap.skills) == "table" and #snap.skills > 0 and snap.skills)
        or (type(snap.feed) == "table" and type(snap.feed.skills) == "table" and #snap.feed.skills > 0 and snap.feed.skills)
    )) or CONST.DEFAULT_SKILLS
    local rawPeople = (type(snap) == "table" and (
        (type(snap.people) == "table" and #snap.people > 0 and snap.people)
        or (type(snap.feed) == "table" and type(snap.feed.people) == "table" and #snap.feed.people > 0 and snap.feed.people)
    )) or {}

    local compName = (type(snap) == "table" and U.trim(snap.companionName)) or State.lastCompanionName or "Squancher"

    -- Core node at origin
    local core = {
        id = "__core__",
        label = compName,
        kind = "core",
        depth = 0,
        x = 0,
        y = 0,
        z = 0,
        r = CONST.CORE_PLASMA_RGB[1],
        g = CONST.CORE_PLASMA_RGB[2],
        b = CONST.CORE_PLASMA_RGB[3],
        size = 14.5,
        parentId = nil,
        aliases = { "core", string.lower(compName) },
    }
    Graph.nodes[#Graph.nodes + 1] = core
    registerNodeLookup(core)

    -- Collect branches and guarantee branch:skills (and branch:people when people exist)
    local branchList = {}
    local hasSkillsBranch = false
    local hasPeopleBranch = false
    for i = 1, math.min(#rawBranches, CONST.MAX_BRANCHES) do
        local br = rawBranches[i]
        if type(br) == "table" then
            local bid = tostring(br.id or i)
            if bid == "skills" then hasSkillsBranch = true end
            if bid == "people" then hasPeopleBranch = true end
            branchList[#branchList + 1] = br
        end
    end
    if not hasSkillsBranch then
        branchList[#branchList + 1] = { id = "skills", label = "Skills", r = 0.72, g = 0.52, b = 1.00, articles = {} }
    end
    if not hasPeopleBranch and #rawPeople > 0 then
        branchList[#branchList + 1] = { id = "people", label = "People & Allies", r = 0.44, g = 0.70, b = 0.98, articles = {} }
    end

    -- Place branch hubs evenly on a 3D Fibonacci sphere shell (radius 0.54)
    local numBranches = #branchList
    local branchEntries = {}
    local entryByBranchId = {}
    for i = 1, numBranches do
        local br = branchList[i]
        local bid = tostring(br.id or i)
        local ux, uy, uz = fibonacciSphereDir(i, numBranches)
        local brR, brG, brB = extractBranchRGB(br)
        local hubId = "branch:" .. bid
        local hub = {
            id = hubId,
            branch = bid,
            kind = "branch",
            depth = 1,
            label = U.cleanLine(br.label) ~= "" and U.cleanLine(br.label) or bid,
            x = ux * 0.54,
            y = uy * 0.54,
            z = uz * 0.54,
            ux = ux,
            uy = uy,
            uz = uz,
            r = brR,
            g = brG,
            b = brB,
            size = 7.8,
            parentId = "__core__",
            aliases = { bid, br.label },
        }
        Graph.nodes[#Graph.nodes + 1] = hub
        registerNodeLookup(hub)
        Graph.edges[#Graph.edges + 1] = {
            from = "__core__",
            to = hubId,
            kind = "taxonomy",
            subkind = "core_branch",
            r = brR,
            g = brG,
            b = brB,
        }
        local entry = {
            hub = hub,
            source = br,
            leaves = {},
            cursor = 1,
        }
        branchEntries[i] = entry
        entryByBranchId[bid] = entry
    end

    -- Gather article leaves via round-robin across non-skills branches
    local totalArts = 0
    local progressed = true
    while totalArts < CONST.MAX_SATELLITES and progressed do
        progressed = false
        for i = 1, numBranches do
            if totalArts >= CONST.MAX_SATELLITES then break end
            local entry = branchEntries[i]
            if entry.hub.branch ~= "skills" then
                local arts = type(entry.source.articles) == "table" and entry.source.articles or nil
                if arts and entry.cursor <= #arts then
                    local art = arts[entry.cursor]
                    entry.cursor = entry.cursor + 1
                    if type(art) == "table" then
                        local aid = tostring(art.id or art.ref or (entry.hub.id .. ":art:" .. entry.cursor))
                        entry.leaves[#entry.leaves + 1] = {
                            id = aid,
                            ref = art.ref or art.id,
                            label = U.cleanLine(art.title) ~= "" and U.cleanLine(art.title) or U.shortRefName(aid),
                            kind = "article",
                            aliases = { U.shortRefName(aid), art.title },
                        }
                        totalArts = totalArts + 1
                        progressed = true
                    end
                end
            end
        end
    end

    -- Fallback: bucket top-level snap.articles if branches carried no nested .articles
    if totalArts == 0 and type(snap) == "table" and type(snap.articles) == "table" then
        for i = 1, #snap.articles do
            if totalArts >= CONST.MAX_SATELLITES then break end
            local art = snap.articles[i]
            if type(art) == "table" then
                local entry = (art.branch and entryByBranchId[art.branch]) or branchEntries[(totalArts % numBranches) + 1]
                if entry then
                    local aid = tostring(art.id or art.ref or (entry.hub.id .. ":art:" .. i))
                    entry.leaves[#entry.leaves + 1] = {
                        id = aid,
                        ref = art.ref or art.id,
                        label = U.cleanLine(art.title) ~= "" and U.cleanLine(art.title) or U.shortRefName(aid),
                        kind = "article",
                        aliases = { U.shortRefName(aid), art.title },
                    }
                    totalArts = totalArts + 1
                end
            end
        end
    end

    -- Attach equipped skills under branch:skills
    local skillsEntry = entryByBranchId["skills"]
    if skillsEntry and type(rawSkills) == "table" then
        local seenSkill = {}
        for i = 1, math.min(#rawSkills, 12) do
            local sk = rawSkills[i]
            local skId = (type(sk) == "table" and U.trim(sk.id or sk.name)) or U.trim(sk)
            if skId ~= "" and not seenSkill[skId] then
                seenSkill[skId] = true
                local skLabel = (type(sk) == "table" and U.cleanLine(sk.label)) or skId
                local aliases = { skId, skLabel }
                if type(sk) == "table" and type(sk.aliases) == "table" then
                    for j = 1, #sk.aliases do
                        aliases[#aliases + 1] = sk.aliases[j]
                    end
                end
                skillsEntry.leaves[#skillsEntry.leaves + 1] = {
                    id = "skill:" .. skId,
                    label = skLabel ~= "" and skLabel or skId,
                    kind = "skill",
                    aliases = aliases,
                }
            end
        end
    end

    -- Attach top people under branch:people
    local peopleEntry = entryByBranchId["people"]
    if peopleEntry and type(rawPeople) == "table" and #rawPeople > 0 then
        local seenPerson = {}
        local added = 0
        for i = 1, #rawPeople do
            if added >= 8 then break end
            local p = rawPeople[i]
            local name = (type(p) == "table" and U.cleanLine(p.name)) or U.cleanLine(p)
            if name ~= "" and not seenPerson[string.lower(name)] then
                seenPerson[string.lower(name)] = true
                added = added + 1
                peopleEntry.leaves[#peopleEntry.leaves + 1] = {
                    id = "person:" .. name,
                    label = name,
                    kind = "person",
                    aliases = { name },
                }
            end
        end
    end

    -- Project each branch's leaves onto a 3D spherical cone around its branch hub
    for i = 1, numBranches do
        local entry = branchEntries[i]
        local hub = entry.hub
        local count = #entry.leaves
        for j = 1, count do
            local item = entry.leaves[j]
            local shellR = (j % 2 == 0) and 0.91 or 0.98
            local lx, ly, lz = fibonacciConePoint(hub.ux, hub.uy, hub.uz, j, count, shellR)
            local leaf = {
                id = item.id,
                ref = item.ref,
                label = item.label,
                kind = item.kind,
                branch = hub.branch,
                depth = 2,
                x = lx,
                y = ly,
                z = lz,
                r = hub.r,
                g = hub.g,
                b = hub.b,
                size = minimapNodeSize(item.kind, 2, nil),
                parentId = hub.id,
                aliases = item.aliases,
            }
            Graph.nodes[#Graph.nodes + 1] = leaf
            registerNodeLookup(leaf)
            Graph.edges[#Graph.edges + 1] = {
                from = hub.id,
                to = leaf.id,
                kind = "taxonomy",
                subkind = "branch_leaf",
                r = hub.r,
                g = hub.g,
                b = hub.b,
            }
        end
    end

    -- Cross-links as 3D spherical arcs between non-core nodes
    local crossCount = 0
    local seenCross = {}
    for i = 1, #rawLinks do
        if crossCount >= CONST.MAX_CROSS_LINKS then break end
        local lnk = rawLinks[i]
        if type(lnk) == "table" then
            local s = resolveTargetNode(lnk.source or lnk.a or lnk.from)
            local t = resolveTargetNode(lnk.target or lnk.b or lnk.to)
            if s and t and s ~= t and s.depth >= 2 and t.depth >= 2 then
                local ck = (s.id < t.id) and (s.id .. "~" .. t.id) or (t.id .. "~" .. s.id)
                if not seenCross[ck] then
                    seenCross[ck] = true
                    crossCount = crossCount + 1
                    local mx, my, mz = computeCrossArcMidpoint(s, t)
                    Graph.edges[#Graph.edges + 1] = {
                        from = s.id,
                        to = t.id,
                        kind = "cross",
                        subkind = "cross",
                        r = 0.42,
                        g = 0.74,
                        b = 0.90,
                        mx = mx,
                        my = my,
                        mz = mz,
                    }
                end
            end
        end
    end
end

local function rebuildMiniGraphLayout(snap)
    local size = Graph.size or CONST.DEFAULT_MAP_SIZE
    local half = size * 0.5
    local availHalfH = math.max(36, (size - CONST.HUD_TOP_H - CONST.HUD_BOT_H) * 0.5)
    Graph.sphereR = math.max(28, (math.min(half, availHalfH) - 7.5) / 1.08)

    local feedGraph = extractGraphData(snap)
    local sig = computeGraphSignature(snap, feedGraph, size)
    if sig == State.graphSignature and #Graph.nodes > 0 then
        return
    end
    State.graphSignature = sig

    U.wipeTable(Graph.nodes)
    U.wipeTable(Graph.nodeById)
    U.wipeTable(Graph.nodeByKey)
    U.wipeTable(Graph.aliasToId)
    U.wipeTable(Graph.edges)
    U.wipeTable(Graph.depthOrder)

    if feedGraph then
        loadMiniGraphFromSpec(feedGraph, snap)
    else
        buildMiniGraphFromFeed(snap)
    end
end

local function acquireEdgePrim(idx)
    local prim = Graph.edgePrims[idx]
    if prim then return prim end
    prim = U.createEdge(Graph.canvas, "ARTWORK", -3)
    Graph.edgePrims[idx] = prim
    return prim
end

local function acquireBeamPrim(idx)
    local prim = Graph.beamPrims[idx]
    if prim then return prim end
    prim = U.createEdge(Graph.canvas, "OVERLAY", 2)
    Graph.beamPrims[idx] = prim
    return prim
end

local function acquireOrbitPrim(idx)
    local prim = Graph.orbitPrims[idx]
    if prim then return prim end
    prim = U.createEdge(Graph.canvas, "BACKGROUND", 3)
    Graph.orbitPrims[idx] = prim
    return prim
end

local function setSpriteDepthBand(sp, band)
    if sp.band == band then return end
    sp.band = band
    local layer = (band >= 4) and "OVERLAY" or "ARTWORK"
    local baseSub = ((band % 4) * 4) - 8
    if sp.glow.SetDrawLayer then
        sp.glow:SetDrawLayer(layer, baseSub)
        sp.halo:SetDrawLayer(layer, baseSub + 1)
        sp.orb:SetDrawLayer(layer, baseSub + 2)
        sp.crystal:SetDrawLayer(layer, baseSub + 3)
    end
end

local function acquireNodeSprite(idx)
    local sp = Graph.nodeSprites[idx]
    if sp then return sp end
    local host = Graph.nodeLayer or Graph.canvas
    sp = {
        band = nil,
        glow = host:CreateTexture(nil, "ARTWORK", nil, 0),
        halo = host:CreateTexture(nil, "ARTWORK", nil, 1),
        orb = host:CreateTexture(nil, "ARTWORK", nil, 2),
        crystal = host:CreateTexture(nil, "ARTWORK", nil, 3),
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
    local host = Graph.fxLayer or Graph.canvas
    c = {
        halo = host:CreateTexture(nil, "OVERLAY", nil, 2),
        tail = host:CreateTexture(nil, "OVERLAY", nil, 3),
        head = host:CreateTexture(nil, "OVERLAY", nil, 4),
    }
    c.halo:SetTexture(CONST.TEX_GLOW)
    if c.halo.SetBlendMode then c.halo:SetBlendMode("ADD") end
    c.halo:SetSize(16, 16)

    c.tail:SetTexture(CONST.TEX_CIRCLE)
    if c.tail.SetBlendMode then c.tail:SetBlendMode("ADD") end
    c.tail:SetSize(3.2, 3.2)

    c.head:SetTexture(CONST.TEX_CIRCLE)
    if c.head.SetBlendMode then c.head:SetBlendMode("ADD") end
    c.head:SetSize(4.8, 4.8)

    Graph.comets[idx] = c
    return c
end

local function acquirePulseRing(idx)
    local ring = Graph.pulseRings[idx]
    if ring then return ring end
    local host = Graph.fxLayer or Graph.canvas
    local tex = host:CreateTexture(nil, "ARTWORK", nil, 2)
    tex:SetTexture(CONST.TEX_CIRCLE)
    if tex.SetBlendMode then tex:SetBlendMode("ADD") end
    tex:SetPoint("CENTER", host, "CENTER", 0, Graph.centerOffsetY)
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

    -- Inner canvas frame (holds radial glow, glass shell, edges, progressive beams)
    local canvas = CreateFrame("Frame", nil, overlay)
    canvas:SetAllPoints(overlay)
    canvas:EnableMouse(false)
    canvas:SetClipsChildren(true)
    canvas:SetFrameLevel(overlay:GetFrameLevel() + 1)
    Graph.canvas = canvas

    -- Depth-sorted node sprite layer (cleanly above resting edges & beams, below comets/HUD)
    local nodeLayer = CreateFrame("Frame", nil, overlay)
    nodeLayer:SetAllPoints(overlay)
    nodeLayer:EnableMouse(false)
    nodeLayer:SetClipsChildren(true)
    nodeLayer:SetFrameLevel(overlay:GetFrameLevel() + 3)
    Graph.nodeLayer = nodeLayer

    -- Foreground FX layer (pulse rings + real-route comets)
    local fxLayer = CreateFrame("Frame", nil, overlay)
    fxLayer:SetAllPoints(overlay)
    fxLayer:EnableMouse(false)
    fxLayer:SetClipsChildren(true)
    fxLayer:SetFrameLevel(overlay:GetFrameLevel() + 4)
    Graph.fxLayer = fxLayer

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
    topBar.bg = topBg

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
    botBar.bg = botBg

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
    if Graph.nodeLayer then
        Graph.nodeLayer:SetFrameLevel(overlay:GetFrameLevel() + 3)
    end
    if Graph.fxLayer then
        Graph.fxLayer:SetFrameLevel(overlay:GetFrameLevel() + 4)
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

local function rotate3D(x, y, z, cosY, sinY, cosP, sinP)
    local x1 = x * cosY + z * sinY
    local z1 = -x * sinY + z * cosY
    local y2 = y * cosP - z1 * sinP
    local z2 = y * sinP + z1 * cosP
    return x1, y2, z2
end

local function projectRotated(rx, ry, rz, sphereR, camDist)
    local persp = camDist / math.max(0.5, camDist - rz)
    local sx = rx * sphereR * persp
    local sy = ry * sphereR * persp
    local depthFade = 0.28 + 0.72 * U.clamp((rz + 1.0) * 0.5, 0, 1)
    return sx, sy, persp, depthFade
end

local function sortNodesByDepth(a, b)
    local za = a.zRot or 0
    local zb = b.zRot or 0
    if za ~= zb then
        return za < zb
    end
    return tostring(a.id) < tostring(b.id)
end

local function stepAccentRGB(st, stateKey)
    local stState = string.lower(U.trim(st and st.state or ""))
    local kind = string.lower(U.trim(st and st.kind or ""))
    if stState == "error" or stState == "failed" or kind == "error" then
        local c = CONST.OP_ACCENTS.error
        return c[1], c[2], c[3]
    elseif stState == "speaking" or stState == "delivering" or kind == "speak" or kind == "speech" or kind == "speaking" then
        local c = CONST.OP_ACCENTS.speaking
        return c[1], c[2], c[3]
    elseif kind == "search" or kind == "read" or kind == "knowledge" or kind == "recall" or kind == "packet" or kind == "lookup" then
        local c = CONST.OP_ACCENTS.search
        return c[1], c[2], c[3]
    elseif kind == "tool" or kind == "action" or kind == "memory" or kind == "think" or kind == "context" or kind == "turn" then
        local c = CONST.OP_ACCENTS.tool
        return c[1], c[2], c[3]
    elseif kind == "reply" or kind == "outcome" or kind == "done" or kind == "completed" then
        local c = CONST.OP_ACCENTS.done
        return c[1], c[2], c[3]
    end
    if stateKey == "error" then
        local c = CONST.OP_ACCENTS.error
        return c[1], c[2], c[3]
    elseif stateKey == "speaking" then
        local c = CONST.OP_ACCENTS.speaking
        return c[1], c[2], c[3]
    elseif stateKey == "completed" or stateKey == "done" then
        local c = CONST.OP_ACCENTS.done
        return c[1], c[2], c[3]
    end
    local c = CONST.OP_ACCENTS.tool
    return c[1], c[2], c[3]
end

local function resolveStepFallbackTarget(st)
    local titleClean = U.cleanLine(st.title)
    if titleClean ~= "" then
        local direct = resolveTargetNode(titleClean)
        if direct then return direct end
    end
    local labelClean = U.cleanLine(st.label)
    if labelClean ~= "" then
        local directLbl = resolveTargetNode(labelClean)
        if directLbl then return directLbl end
    end

    local kind = string.lower(U.trim(st.kind))
    local textLow = string.lower(titleClean .. " " .. labelClean)

    -- Smart title/label keyword mapping to exact skill or branch nodes
    if textLow:find("choice", 1, true) or textLow:find("panel", 1, true) then
        local n = resolveTargetNode("skill:wow.panel")
        if n then return n end
    end
    if textLow:find("waypoint", 1, true) or textLow:find("pin", 1, true) then
        local n = resolveTargetNode("skill:wow.waypoint")
        if n then return n end
    end
    if textLow:find("chat", 1, true) or textLow:find("whisper", 1, true) then
        local n = resolveTargetNode("skill:wow.chat")
        if n then return n end
    end
    if textLow:find("snapshot", 1, true) or textLow:find("world state", 1, true) or textLow:find("character state", 1, true) then
        local n = resolveTargetNode("skill:wow.state")
        if n then return n end
    end
    if textLow:find("recall", 1, true) or textLow:find("memory", 1, true) then
        local n = resolveTargetNode("skill:observations.recall")
        if n then return n end
    end
    if textLow:find("retain", 1, true) or textLow:find("remember", 1, true) then
        local n = resolveTargetNode("skill:observations.retain")
        if n then return n end
    end
    if textLow:find("mcp", 1, true) or textLow:find("lookup", 1, true) then
        local n = resolveTargetNode("skill:mcp.call")
        if n then return n end
    end
    if textLow:find("dossier", 1, true) then
        local n = resolveTargetNode("skill:vault.read")
        if n then return n end
    end
    if textLow:find("knowledge", 1, true) or textLow:find("lore", 1, true) then
        return "ACTIVE_REFS"
    end

    -- Smart kind fallback mapping
    if kind == "memory" then
        return resolveTargetNode("skill:observations.recall")
    elseif kind == "search" or kind == "lookup" then
        return resolveTargetNode("skill:mcp.call") or resolveTargetNode("skill:vault.search")
    elseif kind == "context" then
        return resolveTargetNode("skill:wow.state")
    elseif kind == "knowledge" or kind == "recall" or kind == "packet" or kind == "read" then
        return "ACTIVE_REFS"
    elseif kind == "tool" or kind == "action" then
        return resolveTargetNode("branch:skills")
    end
    return nil
end

local function recordNodeActivation(nodeId, ignite, arrivalAt, r, g, b)
    if ignite <= 0 then return end
    local prev = Graph.activeNodeIgnite[nodeId] or 0
    if ignite >= prev then
        Graph.activeNodeIgnite[nodeId] = ignite
        local acc = Graph.activeNodeAccent[nodeId]
        if not acc then
            Graph.activeNodeAccent[nodeId] = { r, g, b }
        else
            acc[1], acc[2], acc[3] = r, g, b
        end
    end
    local prevArr = Graph.activeNodeArrivalAt[nodeId]
    if not prevArr or arrivalAt > prevArr then
        Graph.activeNodeArrivalAt[nodeId] = arrivalAt
    end
end

local function collectActiveRoutes(act, stateKey, now)
    -- Clear route timing state whenever turnId changes or voice resets to listening
    local actTurnId = U.trim(act.turnId)
    if (actTurnId ~= "" and actTurnId ~= Graph.lastRouteTurnId)
        or (stateKey == "listening" and Graph.lastRouteStateKey ~= "listening") then
        U.wipeTable(Graph.routeStartAt)
    end
    if actTurnId ~= "" then
        Graph.lastRouteTurnId = actTurnId
    end
    Graph.lastRouteStateKey = stateKey

    local routes = Graph.activeRoutes
    local routeKeys = Graph.activeRouteKeys
    local nodeIgnite = Graph.activeNodeIgnite
    local nodeArrival = Graph.activeNodeArrivalAt
    local trunkBeams = Graph.activeTrunkBeams
    local trunkOrder = Graph.activeTrunkOrder
    U.wipeTable(routes)
    U.wipeTable(routeKeys)
    U.wipeTable(nodeIgnite)
    U.wipeTable(nodeArrival)
    U.wipeTable(trunkBeams)
    U.wipeTable(trunkOrder)

    local function pushRoute(targetNode, stepIdx, ar, ag, ab)
        if not targetNode or targetNode.id == "__core__" then return end
        local hub = nil
        if (targetNode.depth or 2) >= 2 then
            if targetNode.parentId and targetNode.parentId ~= "__core__" then
                hub = Graph.nodeById[targetNode.parentId]
            elseif targetNode.branch then
                hub = Graph.nodeById["branch:" .. tostring(targetNode.branch)]
            end
        end
        local key = hub and ("__core__->" .. hub.id .. "->" .. targetNode.id) or ("__core__->" .. targetNode.id)
        if routeKeys[key] then return end
        routeKeys[key] = true
        routes[#routes + 1] = {
            key = key,
            hub = hub,
            target = targetNode,
            stepIdx = stepIdx,
            r = ar,
            g = ag,
            b = ab,
        }
    end

    -- 1. Walk act.steps in strict chronological order (1..N)
    local steps = type(act.steps) == "table" and act.steps or nil
    local stepCount = steps and #steps or 0
    for i = 1, stepCount do
        local st = steps[i]
        if type(st) == "table" then
            local ar, ag, ab = stepAccentRGB(st, stateKey)
            local resolvedAny = false

            if type(st.refs) == "table" then
                for j = 1, #st.refs do
                    local n = resolveTargetNode(st.refs[j])
                    if n then
                        pushRoute(n, i, ar, ag, ab)
                        resolvedAny = true
                    end
                end
            end

            if U.trim(st.skill) ~= "" then
                local sk = U.trim(st.skill)
                local n = resolveTargetNode(sk) or resolveTargetNode("skill:" .. sk)
                if n then
                    pushRoute(n, i, ar, ag, ab)
                    resolvedAny = true
                end
            end

            if type(st.people) == "table" then
                for j = 1, #st.people do
                    local p = U.trim(st.people[j])
                    local n = resolveTargetNode(p) or resolveTargetNode("person:" .. p)
                    if n then
                        pushRoute(n, i, ar, ag, ab)
                        resolvedAny = true
                    end
                end
            elseif U.trim(st.person) ~= "" then
                local p = U.trim(st.person)
                local n = resolveTargetNode(p) or resolveTargetNode("person:" .. p)
                if n then
                    pushRoute(n, i, ar, ag, ab)
                    resolvedAny = true
                end
            end

            if not resolvedAny then
                local fallback = resolveStepFallbackTarget(st)
                if fallback == "ACTIVE_REFS" then
                    local refList = (type(act.activeRefs) == "table" and #act.activeRefs > 0) and act.activeRefs
                        or (type(act.suppliedRefs) == "table" and act.suppliedRefs) or nil
                    local addedRef = false
                    if refList then
                        for j = 1, #refList do
                            local n = resolveTargetNode(refList[j])
                            if n then
                                pushRoute(n, i, ar, ag, ab)
                                addedRef = true
                            end
                        end
                    end
                    if not addedRef then
                        local loreHub = resolveTargetNode("branch:lore") or resolveTargetNode("lore")
                        if loreHub then
                            pushRoute(loreHub, i, ar, ag, ab)
                        end
                    end
                elseif fallback then
                    pushRoute(fallback, i, ar, ag, ab)
                end
            end
        end
    end

    -- 2. Append any active skills, recalled refs, and active people not yet covered by step rows
    local toolCol = CONST.OP_ACCENTS.tool
    local searchCol = CONST.OP_ACCENTS.search
    if type(act.activeSkills) == "table" then
        for i = 1, #act.activeSkills do
            local sk = U.trim(act.activeSkills[i])
            local n = resolveTargetNode(sk) or resolveTargetNode("skill:" .. sk)
            if n then
                pushRoute(n, stepCount + 1, toolCol[1], toolCol[2], toolCol[3])
            end
        end
    end

    local topRefs = (type(act.activeRefs) == "table" and #act.activeRefs > 0) and act.activeRefs
        or ((stateKey ~= "listening" or stepCount > 0) and type(act.suppliedRefs) == "table" and act.suppliedRefs) or nil
    if topRefs then
        for i = 1, #topRefs do
            local n = resolveTargetNode(topRefs[i])
            if n then
                pushRoute(n, stepCount + 2, searchCol[1], searchCol[2], searchCol[3])
            end
        end
    end

    if type(act.activePeople) == "table" then
        for i = 1, #act.activePeople do
            local p = U.trim(act.activePeople[i])
            local n = resolveTargetNode(p) or resolveTargetNode("person:" .. p)
            if n then
                pushRoute(n, stepCount + 3, searchCol[1], searchCol[2], searchCol[3])
            end
        end
    end

    -- 3. Compute progressive desktop beam sweeps (Core -> Branch 0..0.48, Branch -> Leaf 0.48..1.0)
    local newCount = 0
    local sweepDur = CONST.ROUTE_SWEEP_S
    local seg1End = CONST.ROUTE_SEG1_END
    local seg2Span = 1.0 - seg1End

    for i = 1, #routes do
        local route = routes[i]
        local startAt = Graph.routeStartAt[route.key]
        if not startAt then
            local stagger = math.min(0.44, newCount * 0.11)
            startAt = now + stagger
            Graph.routeStartAt[route.key] = startAt
            newCount = newCount + 1
        end
        route.activatedAt = startAt
        local sweep = U.clamp((now - startAt) / sweepDur, 0, 1)
        route.sweep = sweep

        if route.hub then
            local seg1P = U.clamp(sweep / seg1End, 0, 1)
            local seg2P = U.clamp((sweep - seg1End) / seg2Span, 0, 1)
            route.seg1P = seg1P
            route.seg2P = seg2P

            local hubIgnite = U.clamp((sweep - 0.36) / 0.16, 0, 1)
            local leafIgnite = U.clamp((sweep - 0.86) / 0.14, 0, 1)
            recordNodeActivation(route.hub.id, hubIgnite, startAt + sweepDur * seg1End, route.r, route.g, route.b)
            recordNodeActivation(route.target.id, leafIgnite, startAt + sweepDur, route.r, route.g, route.b)

            -- Deduplicate shared Core -> Branch trunk beams so additive overlays stay crisp
            local trunk = trunkBeams[route.hub.id]
            if not trunk then
                trunk = { node = route.hub, p = seg1P, r = route.r, g = route.g, b = route.b }
                trunkBeams[route.hub.id] = trunk
                trunkOrder[#trunkOrder + 1] = trunk
            elseif seg1P >= trunk.p then
                trunk.p = seg1P
                trunk.r, trunk.g, trunk.b = route.r, route.g, route.b
            end
        else
            local seg1P = U.clamp(sweep / 0.65, 0, 1)
            route.seg1P = seg1P
            route.seg2P = 0
            local branchIgnite = U.clamp((sweep - 0.50) / 0.16, 0, 1)
            recordNodeActivation(route.target.id, branchIgnite, startAt + sweepDur * 0.65, route.r, route.g, route.b)

            local trunk = trunkBeams[route.target.id]
            if not trunk then
                trunk = { node = route.target, p = seg1P, r = route.r, g = route.g, b = route.b }
                trunkBeams[route.target.id] = trunk
                trunkOrder[#trunkOrder + 1] = trunk
            elseif seg1P >= trunk.p then
                trunk.p = seg1P
                trunk.r, trunk.g, trunk.b = route.r, route.g, route.b
            end
        end
    end
end

local function renderGlassShell(canvas, cosY, sinY, cosP, sinP, sphereR, camDist, cyOff)
    local segs = CONST.SHELL_SEGMENTS
    local rShell = 1.02
    local sr, sg, sb = CONST.SHELL_AQUA_RGB[1], CONST.SHELL_AQUA_RGB[2], CONST.SHELL_AQUA_RGB[3]
    local twoPi = math.pi * 2
    local lineIdx = 0

    -- 3 rotating 3D great-circle glass rings: Equator + Prime Meridian + Cross Meridian
    for ring = 1, 3 do
        local baseAlpha = (ring == 1) and 0.16 or ((ring == 2) and 0.11 or 0.095)
        for s = 0, segs - 1 do
            local a1 = (s / segs) * twoPi
            local a2 = ((s + 1) / segs) * twoPi
            local c1, sn1 = math.cos(a1) * rShell, math.sin(a1) * rShell
            local c2, sn2 = math.cos(a2) * rShell, math.sin(a2) * rShell
            local x1, y1, z1, x2, y2, z2
            if ring == 1 then
                x1, y1, z1 = c1, 0, sn1
                x2, y2, z2 = c2, 0, sn2
            elseif ring == 2 then
                x1, y1, z1 = c1, sn1, 0
                x2, y2, z2 = c2, sn2, 0
            else
                x1, y1, z1 = 0, sn1, c1
                x2, y2, z2 = 0, sn2, c2
            end

            local rx1, ry1, rz1 = rotate3D(x1, y1, z1, cosY, sinY, cosP, sinP)
            local rx2, ry2, rz2 = rotate3D(x2, y2, z2, cosY, sinY, cosP, sinP)
            local sx1, sy1, _, df1 = projectRotated(rx1, ry1, rz1, sphereR, camDist)
            local sx2, sy2, _, df2 = projectRotated(rx2, ry2, rz2, sphereR, camDist)
            local midZ = (rz1 + rz2) * 0.5
            local segFade = (df1 + df2) * 0.5
            local alpha = baseAlpha * segFade
            local thick = 0.70 + 0.42 * segFade

            lineIdx = lineIdx + 1
            local prim = acquireOrbitPrim(lineIdx)
            U.setEdgeLayer(prim, "BACKGROUND", (midZ >= 0) and 4 or 3)
            U.drawEdge(prim, canvas, sx1, sy1 + cyOff, sx2, sy2 + cyOff, thick, sr, sg, sb, alpha, false)
        end
    end

    for k = lineIdx + 1, #Graph.orbitPrims do
        U.hideEdge(Graph.orbitPrims[k])
    end
end

local function renderGraphEdgesAndBeams(canvas, core, cosY, sinY, cosP, sinP, sphereR, camDist, cyOff, pulse)
    local nodeIgnite = Graph.activeNodeIgnite
    local nodeAccent = Graph.activeNodeAccent
    local edgeIdx = 0

    -- 1. Resting spokes (core->branch 0.05, branch->leaf 0.11*depthFade) + 2-segment curved cross-links
    for i = 1, #Graph.edges do
        local edge = Graph.edges[i]
        local a = Graph.nodeById[edge.from]
        local b = Graph.nodeById[edge.to]
        if a and b then
            local avgFade = ((a.depthFade or 0.6) + (b.depthFade or 0.6)) * 0.5
            if edge.kind == "cross" then
                local rxm, rym, rzm = rotate3D(edge.mx or 0, edge.my or 0, edge.mz or 0, cosY, sinY, cosP, sinP)
                local msx, msy, _, mFade = projectRotated(rxm, rym, rzm, sphereR, camDist)
                local arcFade = (avgFade + mFade) * 0.5

                -- STRICT: light cross-link ONLY when BOTH endpoints are genuinely active in the current trace
                local igA = nodeIgnite[a.id] or 0
                local igB = nodeIgnite[b.id] or 0
                local bothLit = (igA > 0.05) and (igB > 0.05)

                local r, g, bl, alpha, thick, additive, subLvl
                if bothLit then
                    local strength = math.min(igA, igB)
                    local accA = nodeAccent[a.id]
                    local accB = nodeAccent[b.id]
                    if accA and accB then
                        r = (accA[1] + accB[1]) * 0.5
                        g = (accA[2] + accB[2]) * 0.5
                        bl = (accA[3] + accB[3]) * 0.5
                    else
                        r, g, bl = CONST.OP_ACCENTS.search[1], CONST.OP_ACCENTS.search[2], CONST.OP_ACCENTS.search[3]
                    end
                    alpha = (0.30 + 0.22 * pulse) * strength * arcFade
                    thick = 1.15
                    additive = true
                    subLvl = 2
                else
                    r, g, bl = edge.r, edge.g, edge.b
                    alpha = (0.05 + 0.04 * arcFade) * arcFade
                    thick = 0.68
                    additive = false
                    subLvl = -4
                end

                edgeIdx = edgeIdx + 1
                local p1 = acquireEdgePrim(edgeIdx)
                U.setEdgeLayer(p1, "ARTWORK", subLvl)
                U.drawEdge(p1, canvas, a.sx, a.sy + cyOff, msx, msy + cyOff, thick, r, g, bl, alpha, additive)

                edgeIdx = edgeIdx + 1
                local p2 = acquireEdgePrim(edgeIdx)
                U.setEdgeLayer(p2, "ARTWORK", subLvl)
                U.drawEdge(p2, canvas, msx, msy + cyOff, b.sx, b.sy + cyOff, thick, r, g, bl, alpha, additive)
            else
                local alpha = (edge.subkind == "core_branch") and 0.05 or (0.11 * avgFade)
                local thick = (edge.subkind == "core_branch") and 0.80 or 0.74
                edgeIdx = edgeIdx + 1
                local prim = acquireEdgePrim(edgeIdx)
                U.setEdgeLayer(prim, "ARTWORK", (edge.subkind == "core_branch") and -3 or -2)
                U.drawEdge(prim, canvas, a.sx, a.sy + cyOff, b.sx, b.sy + cyOff, thick, edge.r, edge.g, edge.b, alpha, false)
            end
        end
    end
    for k = edgeIdx + 1, #Graph.edgePrims do
        U.hideEdge(Graph.edgePrims[k])
    end

    -- 2. Progressive luminous desktop beam sweeps along ONLY real active routes
    local beamIdx = 0
    if core then
        local function drawGlowBeam(x1, y1, x2, y2, r, g, b, fade, strength)
            local aGlow = (0.24 + 0.14 * pulse) * strength * (0.45 + 0.55 * fade)
            local aCore = (0.68 + 0.26 * pulse) * strength * (0.55 + 0.45 * fade)
            beamIdx = beamIdx + 1
            local bg = acquireBeamPrim(beamIdx)
            U.setEdgeLayer(bg, "OVERLAY", 1)
            U.drawEdge(bg, canvas, x1, y1, x2, y2, 3.0, r, g, b, aGlow, true)

            beamIdx = beamIdx + 1
            local bc = acquireBeamPrim(beamIdx)
            U.setEdgeLayer(bc, "OVERLAY", 2)
            U.drawEdge(bc, canvas, x1, y1, x2, y2, 1.45, r * 0.65 + 0.35, g * 0.65 + 0.35, b * 0.65 + 0.35, aCore, true)
        end

        -- Segment 1 trunks (Core -> Branch)
        local trunks = Graph.activeTrunkOrder
        for i = 1, #trunks do
            local tr = trunks[i]
            if tr.p > 0.01 and tr.node then
                local u = tr.p
                local qx = core.rx + (tr.node.rx - core.rx) * u
                local qy = core.ry + (tr.node.ry - core.ry) * u
                local qz = core.rz + (tr.node.rz - core.rz) * u
                local ex, ey, _, ef = projectRotated(qx, qy, qz, sphereR, camDist)
                drawGlowBeam(core.sx, core.sy + cyOff, ex, ey + cyOff, tr.r, tr.g, tr.b, (core.depthFade + ef) * 0.5, 1.0)
            end
        end

        -- Segment 2 leaf beams (Branch -> Leaf)
        local routes = Graph.activeRoutes
        for i = 1, #routes do
            local route = routes[i]
            if route.hub and route.seg2P and route.seg2P > 0.01 then
                local u = route.seg2P
                local h = route.hub
                local t = route.target
                local qx = h.rx + (t.rx - h.rx) * u
                local qy = h.ry + (t.ry - h.ry) * u
                local qz = h.rz + (t.rz - h.rz) * u
                local ex, ey, _, ef = projectRotated(qx, qy, qz, sphereR, camDist)
                drawGlowBeam(h.sx, h.sy + cyOff, ex, ey + cyOff, route.r, route.g, route.b, (h.depthFade + ef) * 0.5, 1.0)
            end
        end
    end
    for k = beamIdx + 1, #Graph.beamPrims do
        U.hideEdge(Graph.beamPrims[k])
    end
end

local function renderNodes3D(nodeHost, isLive, stateKey, sr, sg, sb, cyOff, pulse, now)
    local depthOrder = Graph.depthOrder
    local count = #Graph.nodes
    for i = 1, count do
        depthOrder[i] = Graph.nodes[i]
    end
    for i = count + 1, #depthOrder do
        depthOrder[i] = nil
    end
    table.sort(depthOrder, sortNodesByDepth)

    local nodeIgnite = Graph.activeNodeIgnite
    local nodeAccent = Graph.activeNodeAccent
    local nodeArrival = Graph.activeNodeArrivalAt
    local hasRoutes = #Graph.activeRoutes > 0

    for drawSlot = 1, count do
        local node = depthOrder[drawSlot]
        local sp = acquireNodeSprite(drawSlot)
        local nx, ny = node.sx, node.sy + cyOff
        local persp = node.persp or 1.0
        local depthFade = node.depthFade or 1.0
        local band = U.clamp(math.floor(((node.zRot or 0) + 1.0) * 0.5 * 8), 0, 7)
        setSpriteDepthBand(sp, band)

        sp.glow:ClearAllPoints()
        sp.glow:SetPoint("CENTER", nodeHost, "CENTER", nx, ny)
        sp.halo:ClearAllPoints()
        sp.halo:SetPoint("CENTER", nodeHost, "CENTER", nx, ny)
        sp.orb:ClearAllPoints()
        sp.orb:SetPoint("CENTER", nodeHost, "CENTER", nx, ny)
        sp.crystal:ClearAllPoints()

        if node.kind == "core" then
            local pr, pg, pb = CONST.CORE_PLASMA_RGB[1], CONST.CORE_PLASMA_RGB[2], CONST.CORE_PLASMA_RGB[3]
            local er, eg, eb = CONST.CORE_EMBER_RGB[1], CONST.CORE_EMBER_RGB[2], CONST.CORE_EMBER_RGB[3]
            local calmListening = (stateKey == "listening" and not hasRoutes)
            local breath = calmListening and (0.5 + 0.5 * math.sin(State.animTime * 2.4)) or pulse
            local orbSz = node.size * (1.0 + (isLive and (calmListening and 0.06 * breath or 0.08 * pulse) or 0.02 * pulse))

            -- Luminous plasma core center + sharp diamond star glint
            sp.orb:SetSize(orbSz, orbSz)
            sp.orb:SetVertexColor(pr, pg, pb, 0.98)
            sp.orb:Show()

            sp.crystal:SetPoint("CENTER", nodeHost, "CENTER", nx, ny)
            sp.crystal:SetSize(orbSz * 0.56, orbSz * 0.56)
            sp.crystal:SetVertexColor(0.96, 0.99, 1.00, 0.96)
            sp.crystal:Show()

            -- Warm companion ember halo wrapping the plasma Core
            local haloSz = orbSz * (1.46 + 0.28 * breath)
            sp.halo:SetSize(haloSz, haloSz)
            if calmListening then
                sp.halo:SetVertexColor(er * 0.45 + 0.40 * 0.55, eg * 0.45 + 0.91 * 0.55, eb * 0.45 + 0.98 * 0.55, 0.34 + 0.22 * breath)
            else
                sp.halo:SetVertexColor(er, eg, eb, isLive and (0.44 + 0.28 * pulse) or 0.28)
            end
            sp.halo:Show()

            -- Outer plasma glow aura (calm cyan during listening; blended ember + state accent otherwise)
            local glowSz = orbSz * (2.6 + 0.55 * breath)
            sp.glow:SetSize(glowSz, glowSz)
            if calmListening then
                local c = CONST.OP_ACCENTS.search
                sp.glow:SetVertexColor(c[1], c[2], c[3], 0.42 + 0.26 * breath)
            else
                local gr = er * 0.45 + sr * 0.55
                local gg = eg * 0.45 + sg * 0.55
                local gb = eb * 0.45 + sb * 0.55
                sp.glow:SetVertexColor(gr, gg, gb, isLive and (0.46 + 0.30 * pulse) or 0.30)
            end
            sp.glow:Show()
        else
            local ignite = nodeIgnite[node.id] or 0
            local acc = nodeAccent[node.id]
            local ar, ag, ab = (acc and acc[1]) or sr, (acc and acc[2]) or sg, (acc and acc[3]) or sb
            local nr, ng, nb = node.r, node.g, node.b
            if ignite > 0 then
                local mix = 0.56 * ignite
                nr = nr * (1.0 - mix) + ar * mix
                ng = ng * (1.0 - mix) + ag * mix
                nb = nb * (1.0 - mix) + ab * mix
            end

            local isBranch = (node.kind == "branch" or node.depth == 1)
            local scaleBoost = 1.0 + ((isBranch and 0.22 or 0.34) + 0.12 * pulse) * ignite
            local orbSz = node.size * persp * scaleBoost
            local baseAlpha = isBranch and (0.34 + 0.62 * depthFade) or (0.28 + 0.62 * depthFade)
            local orbAlpha = U.clamp(baseAlpha + (1.0 - baseAlpha) * ignite, 0.22, 0.99)

            sp.orb:SetSize(orbSz, orbSz)
            sp.orb:SetVertexColor(nr, ng, nb, orbAlpha)
            sp.orb:Show()

            -- Glass Marble specular highlight for branch hubs; crisp centered jewel star for leaves
            if isBranch then
                sp.crystal:SetPoint("CENTER", nodeHost, "CENTER", nx - orbSz * 0.13, ny + orbSz * 0.13)
                sp.crystal:SetSize(orbSz * 0.44, orbSz * 0.44)
                sp.crystal:SetVertexColor(0.94, 0.98, 1.00, U.clamp((0.46 + 0.48 * ignite) * depthFade, 0.20, 0.98))
            else
                sp.crystal:SetPoint("CENTER", nodeHost, "CENTER", nx, ny)
                sp.crystal:SetSize(orbSz * (0.58 + 0.18 * ignite), orbSz * (0.58 + 0.18 * ignite))
                sp.crystal:SetVertexColor(0.96, 0.99, 1.00, U.clamp((0.48 + 0.50 * ignite) * depthFade, 0.18, 0.98))
            end
            sp.crystal:Show()

            if ignite > 0.02 then
                local glowSz = orbSz * (2.5 + 0.65 * pulse)
                sp.glow:SetSize(glowSz, glowSz)
                sp.glow:SetVertexColor(ar, ag, ab, (0.44 + 0.30 * pulse) * ignite * (0.45 + 0.55 * depthFade))
                sp.glow:Show()

                -- Arrival bloom ring when beam first hits the node, settling to steady jewel halo
                local arrAt = nodeArrival[node.id]
                local arrAge = arrAt and (now - arrAt) or 99
                if arrAge >= 0 and arrAge < CONST.ARRIVAL_BLOOM_S then
                    local u = arrAge / CONST.ARRIVAL_BLOOM_S
                    local bloomSz = orbSz * (1.25 + u * 2.05)
                    local bloomAlpha = ((1.0 - u) * (1.0 - u)) * 0.72 * (0.45 + 0.55 * depthFade)
                    sp.halo:SetSize(bloomSz, bloomSz)
                    sp.halo:SetVertexColor(ar * 0.65 + 0.35, ag * 0.65 + 0.35, ab * 0.65 + 0.35, bloomAlpha)
                    sp.halo:Show()
                else
                    local haloSz = orbSz * (1.48 + 0.28 * pulse)
                    sp.halo:SetSize(haloSz, haloSz)
                    sp.halo:SetVertexColor(ar, ag, ab, (0.30 + 0.22 * pulse) * ignite * (0.45 + 0.55 * depthFade))
                    sp.halo:Show()
                end
            else
                sp.glow:SetSize(orbSz * (isBranch and 2.1 or 1.75), orbSz * (isBranch and 2.1 or 1.75))
                sp.glow:SetVertexColor(nr, ng, nb, (isBranch and 0.18 or 0.09) * depthFade)
                sp.glow:Show()

                if isBranch then
                    -- Subtle translucent glass-marble rim at rest
                    sp.halo:SetSize(orbSz * 1.34, orbSz * 1.34)
                    sp.halo:SetVertexColor(nr * 0.65 + 0.35, ng * 0.65 + 0.35, nb * 0.65 + 0.35, 0.17 * depthFade)
                    sp.halo:Show()
                else
                    sp.halo:Hide()
                end
            end
        end
    end

    for k = count + 1, #Graph.nodeSprites do
        local sp = Graph.nodeSprites[k]
        sp.glow:Hide()
        sp.halo:Hide()
        sp.orb:Hide()
        sp.crystal:Hide()
    end
end

local function sampleRoute3D(core, route, t)
    local h = route.hub
    local target = route.target
    local seg1End = CONST.ROUTE_SEG1_END
    if h and h ~= core then
        if t < seg1End then
            local u = t / seg1End
            return core.rx + (h.rx - core.rx) * u,
                   core.ry + (h.ry - core.ry) * u,
                   core.rz + (h.rz - core.rz) * u
        end
        local u = (t - seg1End) / (1.0 - seg1End)
        return h.rx + (target.rx - h.rx) * u,
               h.ry + (target.ry - h.ry) * u,
               h.rz + (target.rz - h.rz) * u
    end
    return core.rx + (target.rx - core.rx) * t,
           core.ry + (target.ry - core.ry) * t,
           core.rz + (target.rz - core.rz) * t
end

local function renderActiveRouteComets(fxHost, core, sphereR, camDist, cyOff, isLive, stateKey)
    local cometIdx = 0
    local routes = Graph.activeRoutes
    local routeCount = #routes

    -- STRICT: ZERO comets when no real route is active
    if core and routeCount > 0 then
        local allowContinuous = isLive and (
            stateKey == "thinking" or stateKey == "running" or stateKey == "tool"
            or stateKey == "speaking" or stateKey == "listening"
        )
        local limit = math.min(routeCount, CONST.MAX_COMETS)
        for i = 1, limit do
            local route = routes[i]
            local p, fadeEdge = nil, 1.0
            if route.sweep > 0.01 and route.sweep < 0.99 then
                -- Bright leading spark riding the tip of the progressive desktop beam sweep
                p = route.hub and route.sweep or U.clamp(route.sweep / 0.65, 0, 1)
                fadeEdge = 0.85 + 0.15 * math.sin(p * math.pi)
            elseif allowContinuous and route.sweep >= 0.99 then
                -- Steady pulse comet gliding ONLY along this real active route
                local speed = 0.72 + ((i % 3) * 0.10)
                p = (State.animTime * speed + (i - 1) / math.max(1, limit)) % 1.0
                fadeEdge = math.sin(p * math.pi)
            end

            if p then
                local pTail = U.clamp(p - 0.065, 0, 1)
                local rx, ry, rz = sampleRoute3D(core, route, p)
                local trx, try, trz = sampleRoute3D(core, route, pTail)
                local cx, cy, cPersp, cFade = projectRotated(rx, ry, rz, sphereR, camDist)
                local tx, ty = projectRotated(trx, try, trz, sphereR, camDist)
                local cAlpha = (0.38 + 0.62 * fadeEdge) * (0.40 + 0.60 * cFade)

                cometIdx = cometIdx + 1
                local comet = acquireComet(cometIdx)

                comet.halo:ClearAllPoints()
                comet.halo:SetPoint("CENTER", fxHost, "CENTER", cx, cy + cyOff)
                comet.halo:SetSize(14 * cPersp, 14 * cPersp)
                comet.halo:SetVertexColor(route.r, route.g, route.b, cAlpha * 0.78)
                comet.halo:Show()

                comet.tail:ClearAllPoints()
                comet.tail:SetPoint("CENTER", fxHost, "CENTER", tx, ty + cyOff)
                comet.tail:SetSize(3.0 * cPersp, 3.0 * cPersp)
                comet.tail:SetVertexColor(route.r, route.g, route.b, cAlpha * 0.55)
                comet.tail:Show()

                comet.head:ClearAllPoints()
                comet.head:SetPoint("CENTER", fxHost, "CENTER", cx, cy + cyOff)
                comet.head:SetSize(4.4 * cPersp, 4.4 * cPersp)
                comet.head:SetVertexColor(1.0, 0.99, 0.94, cAlpha)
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

    -- Collect ONLY real chronological Action Trace routes (ZERO random-scan fallback)
    collectActiveRoutes(act, stateKey, now)

    -- Ambient central radial glow aura
    if canvas.centerGlow then
        local calmListening = (stateKey == "listening" and #Graph.activeRoutes == 0)
        local gPulse = calmListening and (0.5 + 0.5 * math.sin(State.animTime * 2.4)) or pulse
        local gSize = 104 + 18 * gPulse
        canvas.centerGlow:SetSize(gSize, gSize)
        if calmListening then
            local c = CONST.OP_ACCENTS.search
            canvas.centerGlow:SetVertexColor(c[1], c[2], c[3], 0.18 + 0.12 * gPulse)
        else
            canvas.centerGlow:SetVertexColor(sr, sg, sb, isLive and (0.18 + 0.12 * pulse) or 0.14)
        end
    end

    -- Continuous gentle 3D perspective auto-orbit projection
    local yaw = State.animTime * 0.16
    local pitch = 0.30 + 0.08 * math.sin(State.animTime * 0.25)
    local cosY, sinY = math.cos(yaw), math.sin(yaw)
    local cosP, sinP = math.cos(pitch), math.sin(pitch)
    local camDist = CONST.CAM_DIST
    local sphereR = Graph.sphereR

    for i = 1, #Graph.nodes do
        local node = Graph.nodes[i]
        local rx, ry, rz = rotate3D(node.x or 0, node.y or 0, node.z or 0, cosY, sinY, cosP, sinP)
        local sx, sy, persp, depthFade = projectRotated(rx, ry, rz, sphereR, camDist)
        node.rx, node.ry, node.rz = rx, ry, rz
        node.sx, node.sy = sx, sy
        node.zRot = rz
        node.persp = persp
        node.depthFade = depthFade
    end

    local core = Graph.nodeById["__core__"]

    -- 1. Translucent 3D pale-aqua Glass Shell (equator + meridians)
    renderGlassShell(canvas, cosY, sinY, cosP, sinP, sphereR, camDist, cyOff)

    -- 2. Resting spokes + 2-segment curved cross-links + progressive real-route beams
    renderGraphEdgesAndBeams(canvas, core, cosY, sinY, cosP, sinP, sphereR, camDist, cyOff, pulse)

    -- 3. Soft expanding listening sonar ring / concentric speaking waveform rings
    local ringIdx = 0
    if stateKey == "speaking" then
        local spCol = CONST.OP_ACCENTS.speaking
        for i = 1, CONST.MAX_PULSE_RINGS do
            ringIdx = ringIdx + 1
            local tex = acquirePulseRing(ringIdx)
            local p = (State.animTime * 0.78 + (i - 1) / CONST.MAX_PULSE_RINGS) % 1.0
            local sz = 18 + p * (sphereR * 1.75)
            local alpha = ((1.0 - p) * (1.0 - p)) * 0.52
            tex:SetSize(sz, sz)
            tex:SetVertexColor(spCol[1], spCol[2], spCol[3], alpha)
            tex:Show()
        end
    elseif stateKey == "listening" then
        local lsCol = CONST.OP_ACCENTS.search
        for i = 1, 2 do
            ringIdx = ringIdx + 1
            local tex = acquirePulseRing(ringIdx)
            local p = (State.animTime * 0.52 + (i - 1) * 0.5) % 1.0
            -- Soft outward expanding cyan listening sonar ring
            local sz = 16 + p * (sphereR * 1.58)
            local alpha = ((1.0 - p) * (1.0 - p)) * 0.42
            tex:SetSize(sz, sz)
            tex:SetVertexColor(lsCol[1], lsCol[2], lsCol[3], alpha)
            tex:Show()
        end
    end
    for k = ringIdx + 1, #Graph.pulseRings do
        Graph.pulseRings[k]:Hide()
    end

    -- 4. Back-to-front depth-sorted Glass Marble / Jewel Star nodes
    renderNodes3D(Graph.nodeLayer or canvas, isLive, stateKey, sr, sg, sb, cyOff, pulse, now)

    -- 5. Active route comets (strictly ZERO comets when no real route is active)
    renderActiveRouteComets(Graph.fxLayer or canvas, core, sphereR, camDist, cyOff, isLive, stateKey)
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

    -- Theme-adaptive DarkSkin frame matching QuestDrawer: midnight-slate on Classic,
    -- smoked espresso-obsidian + antique brass rules on Espresso & Brass / wood themes.
    local bgBase = frame:CreateTexture(nil, "BACKGROUND", nil, -7)
    bgBase:SetColorTexture(0.020, 0.048, 0.082, 0.98)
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
                bgBase:SetAllPoints(bg)
            else
                bg:SetAllPoints(frame)
                bgBase:SetAllPoints(frame)
            end
        else
            bg:SetAllPoints(frame)
            bgBase:SetAllPoints(frame)
        end
    else
        bg:SetAllPoints(frame)
        bgBase:SetAllPoints(frame)
    end
    Tip.bgBase = bgBase
    Tip.bg = bg

    -- Raised top-rim title plate covering QuestDrawer's "Quests" plate cleanly
    local plate = CreateFrame("Frame", nil, frame)
    plate:SetSize(96, 18)
    plate:SetPoint("BOTTOM", frame, "TOP", 0, -4)
    plate:SetFrameLevel((border and border:GetFrameLevel() or frame:GetFrameLevel()) + 2)
    plate:EnableMouse(false)
    if ns.DarkSkin and type(ns.DarkSkin.RaisedPlate) == "function" then
        ns.DarkSkin:RaisedPlate(plate, "compact")
        if type(ns.DarkSkin.StyleTitlePlate) == "function" then
            ns.DarkSkin:StyleTitlePlate(plate)
        end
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
    local function applyTraceTheme()
        local skin = ns.DarkSkin
        local warm = skin and (skin.isStudio or skin.panelGrain == true)
        local rc = (skin and skin.rimColor) or { 0.82, 0.64, 0.30 }
        if warm then
            local isChar = skin.material == "charcoal"
            local isEsp = skin.material == "espresso"
            if Tip.bgBase then
                if isChar then Tip.bgBase:SetColorTexture(0.036, 0.038, 0.042, 0.98)
                else Tip.bgBase:SetColorTexture(isEsp and 0.036 or 0.045, isEsp and 0.028 or 0.035, isEsp and 0.024 or 0.028, 0.98) end
            end
            if Tip.bg and skin.PaintPooledFill then
                skin:PaintPooledFill(Tip.bg, 0.96)
            end
            if Tip.header then
                if isChar then Tip.header.bg:SetColorTexture(0.060, 0.063, 0.069, 0.92)
                else Tip.header.bg:SetColorTexture(isEsp and 0.068 or 0.075, isEsp and 0.052 or 0.058, isEsp and 0.040 or 0.044, 0.92) end
                Tip.header.rule:SetColorTexture(rc[1], rc[2], rc[3], 0.42)
            end
            if Tip.promptBox then
                if isChar then Tip.promptBox.bg:SetColorTexture(0.040, 0.042, 0.047, 0.78)
                else Tip.promptBox.bg:SetColorTexture(0.042, 0.034, 0.028, 0.78) end
                Tip.promptBox.botRule:SetColorTexture(rc[1], rc[2], rc[3], 0.32)
            end
            if Tip.heardBox then
                if isChar then Tip.heardBox.bg:SetColorTexture(0.049, 0.051, 0.056, 0.88)
                else Tip.heardBox.bg:SetColorTexture(0.055, 0.042, 0.034, 0.88) end
                Tip.heardBox.rightRule:SetColorTexture(rc[1], rc[2], rc[3], 0.32)
                Tip.heardBox.botRule:SetColorTexture(rc[1], rc[2], rc[3], 0.32)
                Tip.heardBox.kickerRule:SetColorTexture(rc[1], rc[2], rc[3], 0.30)
            end
            if Tip.footer then
                if isChar then Tip.footer.bg:SetColorTexture(0.052, 0.054, 0.060, 0.94)
                else Tip.footer.bg:SetColorTexture(0.058, 0.045, 0.036, 0.94) end
                Tip.footer.topRule:SetColorTexture(rc[1], rc[2], rc[3], 0.40)
            end
            if Tip.metaStrip then
                if isChar then Tip.metaStrip.bg:SetColorTexture(0.044, 0.046, 0.051, 0.92)
                else Tip.metaStrip.bg:SetColorTexture(0.048, 0.038, 0.030, 0.92) end
                Tip.metaStrip.topRule:SetColorTexture(rc[1], rc[2], rc[3], 0.36)
            end
            for _, row in ipairs(Tip.rows or {}) do
                if row.botRule then row.botRule:SetColorTexture(rc[1], rc[2], rc[3], 0.24) end
            end
            if Graph.overlay then
                if Graph.overlay.bg then
                    if isChar then Graph.overlay.bg:SetColorTexture(0.036, 0.038, 0.042, 0.95)
                    else Graph.overlay.bg:SetColorTexture(0.036, 0.028, 0.024, 0.95) end
                end
                if Graph.overlay.topBar and Graph.overlay.topBar.bg then
                    if isChar then Graph.overlay.topBar.bg:SetColorTexture(0.052, 0.054, 0.060, 0.90)
                    else Graph.overlay.topBar.bg:SetColorTexture(0.058, 0.045, 0.036, 0.90) end
                    Graph.overlay.topBar.rule:SetColorTexture(rc[1], rc[2], rc[3], 0.36)
                end
                if Graph.overlay.botBar and Graph.overlay.botBar.bg then
                    if isChar then Graph.overlay.botBar.bg:SetColorTexture(0.052, 0.054, 0.060, 0.88)
                    else Graph.overlay.botBar.bg:SetColorTexture(0.058, 0.045, 0.036, 0.88) end
                    Graph.overlay.botBar.rule:SetColorTexture(rc[1], rc[2], rc[3], 0.32)
                end
            end
            if Graph.pip and Graph.pip.bg then
                if isChar then Graph.pip.bg:SetColorTexture(0.049, 0.051, 0.056, 0.92)
                else Graph.pip.bg:SetColorTexture(0.055, 0.042, 0.034, 0.92) end
            end
        else
            if Tip.bgBase then Tip.bgBase:SetColorTexture(0.020, 0.048, 0.082, 0.98) end
            if Tip.bg then Tip.bg:SetColorTexture(0.020, 0.048, 0.082, 0.98) end
            if Tip.header then
                Tip.header.bg:SetColorTexture(0.036, 0.092, 0.148, 0.90)
                Tip.header.rule:SetColorTexture(0.24, 0.46, 0.66, 0.45)
            end
            if Tip.promptBox then
                Tip.promptBox.bg:SetColorTexture(0.016, 0.040, 0.068, 0.72)
                Tip.promptBox.botRule:SetColorTexture(0.22, 0.42, 0.60, 0.36)
            end
            if Tip.heardBox then
                Tip.heardBox.bg:SetColorTexture(0.024, 0.068, 0.112, 0.86)
                Tip.heardBox.rightRule:SetColorTexture(0.20, 0.48, 0.68, 0.36)
                Tip.heardBox.botRule:SetColorTexture(0.20, 0.48, 0.68, 0.36)
                Tip.heardBox.kickerRule:SetColorTexture(0.22, 0.54, 0.76, 0.30)
            end
            if Tip.footer then
                Tip.footer.bg:SetColorTexture(0.032, 0.082, 0.134, 0.94)
                Tip.footer.topRule:SetColorTexture(0.24, 0.46, 0.66, 0.44)
            end
            if Tip.metaStrip then
                Tip.metaStrip.bg:SetColorTexture(0.022, 0.056, 0.094, 0.92)
                Tip.metaStrip.topRule:SetColorTexture(0.22, 0.42, 0.60, 0.40)
            end
            for _, row in ipairs(Tip.rows or {}) do
                if row.botRule then row.botRule:SetColorTexture(0.16, 0.30, 0.44, 0.28) end
            end
            if Graph.overlay then
                if Graph.overlay.bg then Graph.overlay.bg:SetColorTexture(0.020, 0.039, 0.071, 0.94) end
                if Graph.overlay.topBar and Graph.overlay.topBar.bg then
                    Graph.overlay.topBar.bg:SetColorTexture(0.024, 0.055, 0.095, 0.88)
                    Graph.overlay.topBar.rule:SetColorTexture(0.26, 0.52, 0.74, 0.36)
                end
                if Graph.overlay.botBar and Graph.overlay.botBar.bg then
                    Graph.overlay.botBar.bg:SetColorTexture(0.024, 0.055, 0.095, 0.86)
                    Graph.overlay.botBar.rule:SetColorTexture(0.26, 0.52, 0.74, 0.28)
                end
            end
            if Graph.pip and Graph.pip.bg then
                Graph.pip.bg:SetColorTexture(0.027, 0.062, 0.102, 0.90)
            end
        end
    end
    Tip.applyTheme = applyTraceTheme
    applyTraceTheme()
    if ns.DarkSkin and ns.DarkSkin.OnTheme and not Tip.themeHooked then
        Tip.themeHooked = true
        ns.DarkSkin:OnTheme(function()
            applyTraceTheme()
            if Tip.frame and Tip.frame:IsShown() then
                TraceTip:Anchor()
            end
        end)
    end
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
        -- Match QuestDrawer's exact outer carved-rim alignment above MinimapPanel:
        -- standalone 4-sided window lined up flush on left/right edges with clean vertical gap!
        local skin = ns.DarkSkin
        if skin and skin.material and skin.material ~= "gear" and skin.RimOuterWidth then
            if skin.MatchBorderScale then skin:MatchBorderScale(tip, nil, "compact") end
            local tipScale = tip:GetEffectiveScale()
            local mOut = (skin.RimOuterPixels and tipScale and tipScale > 0)
                and (skin:RimOuterPixels(mapPanel, "minimap") / tipScale)
                or skin:RimOuterWidth("minimap")
            local qOut = (skin.RimOuterPixels and tipScale and tipScale > 0)
                and (skin:RimOuterPixels(tip, "compact") / tipScale)
                or skin:RimOuterWidth("compact")
            local outside = mOut - qOut
            local seamY = mOut + qOut
            tip:SetPoint("BOTTOMLEFT", mapPanel, "TOPLEFT", -outside, seamY)
            tip:SetPoint("BOTTOMRIGHT", mapPanel, "TOPRIGHT", outside, seamY)
        else
            local spec = skin and skin.styles and skin.styles.minimap
            local outside = spec and (spec.edge * 9 / 13 - spec.edge * 5 / 13) or 4
            tip:SetPoint("BOTTOMLEFT", mapPanel, "TOPLEFT", -outside, 0)
            tip:SetPoint("BOTTOMRIGHT", mapPanel, "TOPRIGHT", outside, 0)
        end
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

    local skin = ns.DarkSkin
    local spec = skin and skin.styles and skin.styles.minimap
    local outside = spec and (spec.edge * 9 / 13 - spec.edge * 5 / 13) or 4
    local panelW = ((ns.MinimapPanel and U.safeNum(ns.MinimapPanel.width)) or CONST.DEFAULT_MAP_SIZE) + outside * 2
    local innerW = math.max(120, panelW - 8)

    local promptRaw = U.cleanLine(act.prompt)
    local triggerLow = string.lower(U.trim(act.trigger))
    local isProactive = (string.sub(triggerLow, 1, 9) == "proactive")
        or (string.sub(string.lower(promptRaw), 1, 10) == "[proactive")
    if isProactive and string.sub(promptRaw, 1, 1) == "[" then
        promptRaw = ""
    end
    local isStreaming = isLive and (stateKey == "listening")
    -- Keep heard text compactly inside the top prompt strip while thinking
    -- instead of popping a separate full-height HEARD/HEARD LIVE box.
    local showHeardBox = false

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
    if isProactive then
        if stateKey == "speaking" then
            promptDisplay = (promptRaw ~= "") and ("Speaking · " .. U.escapePipes(U.truncate(promptRaw, 48))) or "Speaking..."
            Tip.promptBox.text:SetTextColor(1.00, 0.84, 0.42, 1)
        elseif stateKey == "thinking" or stateKey == "tool" then
            promptDisplay = (promptRaw ~= "") and ("Thinking · " .. U.escapePipes(U.truncate(promptRaw, 48))) or "Thinking..."
            Tip.promptBox.text:SetTextColor(0.76, 0.64, 0.98, 1)
        elseif promptRaw ~= "" then
            promptDisplay = U.escapePipes(U.truncate(promptRaw, 64))
            Tip.promptBox.text:SetTextColor(0.86, 0.88, 0.94, 1)
        else
            promptDisplay = "Thinking..."
            Tip.promptBox.text:SetTextColor(0.76, 0.64, 0.98, 1)
        end
    elseif showHeardBox then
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
            U.wipeTable(Graph.routeStartAt)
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
