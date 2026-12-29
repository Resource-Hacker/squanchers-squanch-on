-- SPDX-License-Identifier: MIT
-- Vendor-neutral in-game Knowledge Reader, Visual Knowledge Graph with Live
-- Thinking Animation, People Talked To Ledger, and Live Companion Subagent
-- Inspector styled in Squanch-On's DarkSkin aesthetic.
local addonName, ns = ...

local Reader = {}
ns.CompanionReader = Reader

local ADDON_MEDIA = "Interface\\AddOns\\" .. addonName .. "\\media\\"
local TEX_WHITE = [[Interface\Buttons\WHITE8X8]]
local TEX_CIRCLE = ADDON_MEDIA .. "Crosshairs\\circle.tga"
local TEX_GLOW = ADDON_MEDIA .. "horde-reticle\\Aura22.tga"
local TEX_DIAMOND = ADDON_MEDIA .. "native-indicators\\diamond.tga"
local TEX_BOOK = [[Interface\Icons\INV_Misc_Book_09]]
local TEX_CLASS_ICONS = [[Interface\GLUES\CHARACTERCREATE\UI-CHARACTERCREATE-CLASSES]]
local TEX_FALLBACK_PERSON = [[Interface\Icons\INV_Misc_Head_Human_01]]

local WINDOW_NAME = "SquanchOnCompanionReader"
local WINDOW_W, WINDOW_H = 780, 594
local HEADER_H = 38
local MAX_PEOPLE = 120
local MAX_LINES_PER_PERSON = 12
local MAX_RECENT_TURNS = 15
local OPERATION_LINGER = 6.0
local OUTGOING_MATCH_WINDOW = 90.0
local ANIM_IDLE = 0
local ANIM_TALK = 60

local STATE_COLORS = {
    idle      = { 0.62, 0.60, 0.56 },
    paused    = { 0.78, 0.58, 0.30 },
    listening = { 0.24, 0.74, 1.00 },
    thinking  = { 0.58, 0.48, 1.00 },
    tool      = { 0.68, 0.44, 1.00 },
    speaking  = { 1.00, 0.80, 0.32 },
    write     = { 0.30, 0.88, 0.52 },
    error     = { 0.96, 0.34, 0.32 },
}

local OP_COLORS = {
    recall   = { 0.22, 0.86, 0.98 },
    read     = { 0.22, 0.86, 0.98 },
    tool     = { 0.68, 0.46, 1.00 },
    skill    = { 0.68, 0.46, 1.00 },
    speaking = { 1.00, 0.80, 0.32 },
    write    = { 0.30, 0.88, 0.52 },
    memory   = { 0.30, 0.88, 0.52 },
    error    = { 0.96, 0.34, 0.32 },
}

local STANCE_ORDER = { "unknown", "friendly", "ally", "rival" }
local STANCE_META = {
    unknown  = { label = "Met",      r = 0.62, g = 0.62, b = 0.60 },
    friendly = { label = "Friendly", r = 0.36, g = 0.76, b = 0.98 },
    ally     = { label = "Ally",     r = 0.32, g = 0.88, b = 0.52 },
    rival    = { label = "Rival",    r = 0.94, g = 0.34, b = 0.32 },
}

local CHANNEL_STYLE = {
    SAY          = { tag = "SAY",     r = 1.00, g = 1.00, b = 1.00 },
    YELL         = { tag = "YELL",    r = 1.00, g = 0.32, b = 0.32 },
    WHISPER      = { tag = "WHISPER", r = 1.00, g = 0.52, b = 1.00 },
    PARTY        = { tag = "PARTY",   r = 0.67, g = 0.67, b = 1.00 },
    PARTY_LEADER = { tag = "PARTY",   r = 0.52, g = 0.74, b = 1.00 },
    RAID         = { tag = "RAID",    r = 1.00, g = 0.52, b = 0.14 },
    RAID_LEADER  = { tag = "RAID",    r = 1.00, g = 0.36, b = 0.10 },
    GUILD        = { tag = "GUILD",   r = 0.28, g = 0.96, b = 0.32 },
    EMOTE        = { tag = "EMOTE",   r = 1.00, g = 0.62, b = 0.26 },
}

local TRACKED_CHAT_EVENTS = {
    CHAT_MSG_SAY            = { chan = "SAY",          outgoing = false },
    CHAT_MSG_YELL           = { chan = "YELL",         outgoing = false },
    CHAT_MSG_WHISPER        = { chan = "WHISPER",      outgoing = false },
    CHAT_MSG_WHISPER_INFORM = { chan = "WHISPER",      outgoing = true  },
    CHAT_MSG_PARTY          = { chan = "PARTY",        outgoing = false },
    CHAT_MSG_PARTY_LEADER   = { chan = "PARTY_LEADER", outgoing = false },
    CHAT_MSG_RAID           = { chan = "RAID",         outgoing = false },
    CHAT_MSG_RAID_LEADER    = { chan = "RAID_LEADER",  outgoing = false },
    CHAT_MSG_GUILD          = { chan = "GUILD",        outgoing = false },
    CHAT_MSG_EMOTE          = { chan = "EMOTE",        outgoing = false },
}

local DEFAULT_SKILLS = {
    "wow.chat",
    "wow.waypoint",
    "wow.panel",
    "wow.state",
    "observations.recall",
    "wowhead",
    "everloot",
    "roleplay.stance",
}

local DECLINE_STYLE_LABELS = {
    firm   = "Gruff decline",
    casual = "Casual solo",
    brief  = "Brief decline",
}

-- ---------------------------------------------------------------------------
-- Safe utilities (secret-value & combat safe)
-- ---------------------------------------------------------------------------

local function pcall1(fn, ...)
    if type(fn) ~= "function" then return nil end
    local ok, res = pcall(fn, ...)
    if not ok then return nil end
    return res
end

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

local function nowEpoch()
    if type(_G.time) == "function" then
        local ok, t = pcall(_G.time)
        if ok and type(t) == "number" then return t end
    end
    return math.floor(nowMono())
end

local function shortNameAndRealm(raw)
    local s = safeStr(raw)
    if not s or s == "" then return "", nil end
    local name, realm = string.match(s, "^([^%-]+)%-(.+)$")
    if name then
        return trim(name), trim(realm)
    end
    return trim(s), nil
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

local function escapePipes(str)
    if type(str) ~= "string" then return "" end
    return (str:gsub("|", "||"))
end

local function parseRGB(color, defR, defG, defB)
    if type(color) == "table" then
        local r = tonumber(color[1] or color.r)
        local g = tonumber(color[2] or color.g)
        local b = tonumber(color[3] or color.b)
        if r and g and b then
            if r > 1 or g > 1 or b > 1 then
                r, g, b = r / 255, g / 255, b / 255
            end
            return clamp(r, 0, 1), clamp(g, 0, 1), clamp(b, 0, 1)
        end
    elseif type(color) == "string" then
        local hex = color:gsub("^#", "")
        if #hex == 6 then
            local r = tonumber(hex:sub(1, 2), 16)
            local g = tonumber(hex:sub(3, 4), 16)
            local b = tonumber(hex:sub(5, 6), 16)
            if r and g and b then
                return r / 255, g / 255, b / 255
            end
        end
    end
    return defR or 0.90, defG or 0.684, defB or 0.378
end

local function hexColor(r, g, b)
    return string.format("|cff%02x%02x%02x",
        math.floor(clamp(r or 1, 0, 1) * 255 + 0.5),
        math.floor(clamp(g or 1, 0, 1) * 255 + 0.5),
        math.floor(clamp(b or 1, 0, 1) * 255 + 0.5))
end

local function formatRelativeTime(ts)
    if type(ts) ~= "number" or ts <= 0 then return "—" end
    local diff = math.max(0, nowEpoch() - ts)
    if diff < 45 then return "Just now"
    elseif diff < 3600 then return tostring(math.floor(diff / 60)) .. "m ago"
    elseif diff < 86400 then return tostring(math.floor(diff / 3600)) .. "h ago"
    elseif diff < 86400 * 7 then return tostring(math.floor(diff / 86400)) .. "d ago"
    else
        if type(_G.date) == "function" then
            local ok, s = pcall(_G.date, "%b %d", ts)
            if ok and type(s) == "string" then return s end
        end
        return tostring(math.floor(diff / 86400)) .. "d ago"
    end
end

local function formatClock(ts)
    if type(ts) ~= "number" or ts <= 0 then return "--:--" end
    if type(_G.date) == "function" then
        local ok, s = pcall(_G.date, "%H:%M", ts)
        if ok and type(s) == "string" then return s end
    end
    return "--:--"
end

local function currentZoneName()
    local zone = nil
    if type(_G.GetSubZoneText) == "function" then
        local ok, sub = pcall(_G.GetSubZoneText)
        if ok then sub = safeStr(sub) end
        if sub and trim(sub) ~= "" then zone = trim(sub) end
    end
    if type(_G.GetRealZoneText) == "function" then
        local ok, main = pcall(_G.GetRealZoneText)
        if ok then main = safeStr(main) end
        main = main and trim(main) or ""
        if main ~= "" then
            if zone and zone ~= main then
                return main .. " — " .. zone
            end
            return main
        end
    end
    return zone or ""
end

local function classRGB(classFile)
    if type(classFile) == "string" and classFile ~= "" then
        local colors = _G.CUSTOM_CLASS_COLORS or _G.RAID_CLASS_COLORS
        local c = colors and colors[string.upper(classFile)]
        if c then return c.r, c.g, c.b end
    end
    local rim = ns.DarkSkin and ns.DarkSkin.rimColor
    return (rim and rim[1]) or 0.90, (rim and rim[2]) or 0.684, (rim and rim[3]) or 0.378
end

local RACE_FALLBACK_ICONS = {
    boar = "Interface\\Icons\\Ability_Hunter_Pet_Boar",
    orc = "Interface\\Icons\\INV_Misc_Head_Orc_01",
    troll = "Interface\\Icons\\INV_Misc_Head_Troll_01",
    tauren = "Interface\\Icons\\INV_Misc_Head_Tauren_01",
    undead = "Interface\\Icons\\INV_Misc_Head_Undead_01",
    scourge = "Interface\\Icons\\INV_Misc_Head_Undead_01",
    goblin = "Interface\\Icons\\INV_Misc_Gear_01",
    gnome = "Interface\\Icons\\INV_Misc_Head_Gnome_01",
    dwarf = "Interface\\Icons\\INV_Misc_Head_Dwarf_01",
    human = "Interface\\Icons\\INV_Misc_Head_Human_01",
}

local function setClassIcon(tex, classFile, race)
    local coords = classFile and _G.CLASS_ICON_TCOORDS and _G.CLASS_ICON_TCOORDS[string.upper(classFile)]
    if coords then
        tex:SetTexture(TEX_CLASS_ICONS)
        tex:SetTexCoord(coords[1] + 0.015, coords[2] - 0.015, coords[3] + 0.015, coords[4] - 0.015)
        tex:SetVertexColor(1, 1, 1, 1)
    else
        local rKey = type(race) == "string" and string.lower(trim(race)) or ""
        local icon = RACE_FALLBACK_ICONS[rKey] or "Interface\\Icons\\INV_Misc_Book_09"
        tex:SetTexture(icon)
        tex:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        tex:SetVertexColor(0.92, 0.88, 0.78, 1)
    end
end

local function bodyFontPath()
    if ns.UnitFrames and ns.UnitFrames.db and ns.UnitFrames.Font then
        local path = ns.UnitFrames:Font(ns.UnitFrames.db.font)
        if path then return path end
    end
    if ns.Media and ns.Media.Resolve then
        local path = ns.Media:Resolve("font", "PT Sans Narrow")
        if path then return path end
    end
    return _G.STANDARD_TEXT_FONT or "Fonts\\FRIZQT__.TTF"
end

local function headingFont(size)
    local skin = ns.DarkSkin
    if skin and skin.HeadingFont then
        return skin:HeadingFont(size)
    end
    return bodyFontPath(), size or 11, "OUTLINE"
end

local function rimRGB()
    local c = ns.DarkSkin and ns.DarkSkin.rimColor
    return (c and c[1]) or 0.90, (c and c[2]) or 0.684, (c and c[3]) or 0.378
end

local function bodyRGB()
    local c = ns.DarkSkin and ns.DarkSkin.bodyTextColor
    return (c and c[1]) or 0.90, (c and c[2]) or 0.90, (c and c[3]) or 0.86
end

local function decodeInput(val)
    if type(val) == "table" then return val, nil end
    if type(val) == "string" and type(ns.DecodeJson) == "function" then
        return ns.DecodeJson(val)
    end
    return nil, "expected table or JSON string"
end

local function getRoleplay()
    if type(ns.GetRoleplaySettings) == "function" then
        local ok, cfg = pcall(ns.GetRoleplaySettings, ns)
        if ok and type(cfg) == "table" then return cfg end
    end
    return {
        roleplayActive = true,
        lookingForGuild = false,
        guildDeclineStyle = "firm",
        guildNote = "",
        trackPeople = true,
        readerChatButton = true,
    }
end

-- Every FontString in CompanionReader inherits "GameFontNormal".
local function createFontString(parent, size, r, g, b, isHeading, justifyH)
    local fs = parent:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    local pt = math.max(7, math.floor((size or 10) + 0.5))
    if isHeading then
        local fPath, fSize, fFlags = headingFont(pt)
        fs:SetFont(fPath, pt or fSize or 11, fFlags or "OUTLINE")
    else
        fs:SetFont(bodyFontPath(), pt, "")
    end
    fs:SetShadowColor(0, 0, 0, 1)
    fs:SetShadowOffset(1, -1)
    if r and g and b then
        fs:SetTextColor(r, g, b, 1)
    else
        local br, bg, bb = bodyRGB()
        fs:SetTextColor(br, bg, bb, 1)
    end
    fs:SetJustifyH(justifyH or "LEFT")
    return fs
end

local function chatNotice(msg)
    if _G.DEFAULT_CHAT_FRAME and _G.DEFAULT_CHAT_FRAME.AddMessage then
        _G.DEFAULT_CHAT_FRAME:AddMessage("|cffd4af37Squanch-On:|r " .. tostring(msg))
    end
end

-- ---------------------------------------------------------------------------
-- Core Module State
-- ---------------------------------------------------------------------------

local State = {
    activeTab = "reader",
    searchText = "",
    feed = nil,
    feedIsSeed = true,
    branches = {},
    branchById = {},
    articles = {},
    articleById = {},
    links = {},
    outgoingById = {},
    incomingById = {},
    collapsedBranches = {},
    selectedArticleId = nil,
    history = {},
    historyIdx = 0,

    peopleFilter = "players",
    selectedPersonKey = nil,
    sessionPeople = {},
    unitMetaCache = {},
    lastSpokeByChannel = {},

    voiceState = "idle",
    voiceExpiresAt = 0,
    activityExpiresAt = 0,
    lastUserEchoKey = nil,
    lastUserEchoAt = 0,
    activity = {
        turnId = nil,
        status = "idle",
        phase = "IDLE",
        prompt = "",
        trigger = "",
        latencyMs = nil,
        reply = "",
        sentChat = {},
        activeRefs = {},
        activePeople = {},
        activeSkills = {},
        activeOp = "recall",
        suppliedRefs = {},
        steps = {},
        updatedAt = 0,
    },
    lingerUntil = 0,
    recentTurns = {},

    demoActive = false,
    demoStartAt = 0,
    demoStage = 0,

    animTime = 0,
    portraitAnim = ANIM_IDLE,
    portraitNextTalk = 0,
}

local Graph = {
    nodes = {},
    nodeById = {},
    aliasToId = {},
    searchableAliases = {},
    edges = {},
    -- 3D perspective orbit camera
    yaw = 0.45,
    pitch = 0.28,
    dolly = 2.65,
    targetYaw = 0.45,
    targetPitch = 0.28,
    targetDolly = 2.65,
    defaultYaw = 0.45,
    defaultPitch = 0.28,
    defaultDolly = 2.65,
    autoOrbitSpeed = 0.09,
    cosYaw = math.cos(0.45),
    sinYaw = math.sin(0.45),
    cosPitch = math.cos(0.28),
    sinPitch = math.sin(0.28),
    lastZoomPct = -1,
    dragging = false,
    dragStartX = 0,
    dragStartY = 0,
    dragOriginYaw = 0.45,
    dragOriginPitch = 0.28,
    hoveredId = nil,
    selectedId = "__core__",
    showTrace = true,
    dirtyLayout = true,
    dirtyTransform = true,
    orbitLines = {},
    edgeLines = {},
    crossLines = {},
    beamLines = {},
    nodeButtons = {},
    comets = {},
    callouts = {},
    activeTurnKey = nil,
    routeStartAt = {},
    routeOrder = {},
    sortedNodes = {},
    projCache = {},
}

local UI = {
    frame = nil,
    chatBtn = nil,
    tabs = {},
    tabFrames = {},
    treeRows = {},
    mdFonts = {},
    mdRules = {},
    mdBgs = {},
    linkChips = {},
    peopleCards = {},
    logLines = {},
    traceRows = {},
    subTraceRows = {},
    subRecentRows = {},
    subPacketChips = {},
    subSkillPills = {},
}

-- Forward declarations for refresh functions
local rebuildReaderTree
local renderArticle
local rebuildGraphModel
local renderGraphStatic
local updateGraphAnimation
local refreshGraphTraceOverlay
local refreshPeopleList
local renderPersonDossier
local refreshSubagentTab
local refreshHeaderStatus
local refreshChatButtonVisual
local selectTab
local ensureWindow

-- ---------------------------------------------------------------------------
-- Fallback Knowledge Seed (works cleanly standalone without any bridge)
-- ---------------------------------------------------------------------------

local function buildFallbackSeed()
    local playerName = (_G.UnitName and safeStr(_G.UnitName("player"))) or "Companion"
    return {
        companionName = playerName,
        subtitle = "Companion Knowledge Base",
        skills = DEFAULT_SKILLS,
        branches = {
            { id = "identity", label = "Agent & Identity",     color = { 0.92, 0.72, 0.36 } },
            { id = "lore",     label = "Lore & Backstory",     color = { 0.88, 0.48, 0.34 } },
            { id = "racing",   label = "Racing & Engineering", color = { 0.34, 0.78, 0.94 } },
            { id = "journal",  label = "Campaign Journal",     color = { 0.42, 0.84, 0.56 } },
            { id = "people",   label = "People & Allies",      color = { 0.76, 0.54, 0.96 } },
            { id = "guides",   label = "World & Guides",       color = { 0.95, 0.64, 0.28 } },
        },
        articles = {
            {
                id = "identity/companion-profile",
                title = "Companion Profile & Voice",
                branch = "identity",
                folder = "Identity",
                description = "Core voice cadence, roleplay posture, and live in-game tool habits.",
                tags = { "identity", "voice", "roleplay" },
                kind = "article",
                links = { "lore/origins", "identity/guild-stance", "journal/current-campaign" },
                body = table.concat({
                    "# Companion Profile & Voice",
                    "",
                    "Your in-game companion keeps dialogue grounded in Azeroth while tracking quests, zones, and the players you meet.",
                    "",
                    "## Core Habits",
                    "- Keep spoken lines **concise**, punchy, and *in-character*.",
                    "- Respect the active **Roleplay** and **Guild stance** toggles from `/squanchon` -> `Roleplay`.",
                    "- Use live waypoints (`wow.waypoint`) and chat tools (`wow.chat`) only when helpful.",
                    "",
                    "## Quick Shortcuts",
                    "| Command | Action |",
                    "| --- | --- |",
                    "| `/sqreader` | Open or toggle the Knowledge Reader |",
                    "| `/sqreader graph` | Jump straight to the Visual Knowledge Graph |",
                    "| `/sqpeople` | Open the People Talked To ledger |",
                    "| `/sqreader demo` | Preview the live thinking animation |",
                }, "\n"),
            },
            {
                id = "identity/guild-stance",
                title = "Guild & Recruitment Stance",
                branch = "identity",
                folder = "Identity",
                description = "How your companion responds to guild invites and recruitment pitches.",
                tags = { "guild", "roleplay", "stance" },
                kind = "article",
                links = { "identity/companion-profile", "people/allies-and-rivals" },
                body = table.concat({
                    "# Guild & Recruitment Stance",
                    "",
                    "Configure guild behavior anytime under `/squanchon` -> **Roleplay** or on the **Subagent** tab.",
                    "",
                    "## Decline Styles",
                    "- **Gruff in-character decline**: Firm Horde veteran refusal without breaking character.",
                    "- **Casual solo**: Friendly nod while keeping your own schedule.",
                    "- **Keep it brief**: Short, polite pass with zero chatter.",
                    "",
                    "> Tip: Use the custom guild / RP note field for situational context like *running dungeons with friends tonight*.",
                }, "\n"),
            },
            {
                id = "lore/origins",
                title = "Road Across Kalimdor",
                branch = "lore",
                folder = "Backstory",
                description = "Dusty beginnings from Durotar to the wide savannah of the Barrens.",
                tags = { "lore", "kalimdor", "horde" },
                kind = "article",
                links = { "identity/companion-profile", "racing/goblin-tuning", "journal/current-campaign" },
                body = table.concat({
                    "# Road Across Kalimdor",
                    "",
                    "Red rock, hot wind, and a steady bowstring — every trail out of Orgrimmar teaches you to travel light and keep an eye on the horizon.",
                    "",
                    "## Key Landmarks",
                    "- **Razor Hill**: First forge, warm stew, and reliable flight paths.",
                    "- **The Crossroads**: Heart of Horde traffic across the central savannah.",
                    "- **Ratchet**: Goblin docks, loud engines, and shady bargains.",
                }, "\n"),
            },
            {
                id = "racing/goblin-tuning",
                title = "Goblin Engineering & Speed Tuning",
                branch = "racing",
                folder = "Engineering",
                description = "Field notes on nitro contraptions, target dummies, and explosive shortcuts.",
                tags = { "engineering", "gadgets", "speed" },
                kind = "guide",
                links = { "lore/origins", "guides/travel-routes" },
                body = table.concat({
                    "# Goblin Engineering & Speed Tuning",
                    "",
                    "If it rattles, smokes, and cuts two minutes off a corpse run, it probably came out of a Ratchet workshop.",
                    "",
                    "## Workshop Checklist",
                    "1. Inspect casing rivets before lighting the fuse.",
                    "2. Keep spare **Bronze Tubes** and **Coarse Blasting Powder** in pack slot 2.",
                    "3. Never test rocket boots pointing directly at a cliff edge.",
                }, "\n"),
            },
            {
                id = "journal/current-campaign",
                title = "Active Campaign Log",
                branch = "journal",
                folder = "Journal",
                description = "Rolling log of current objectives, dungeon plans, and open threads.",
                tags = { "journal", "quests", "campaign" },
                kind = "journal",
                links = { "identity/companion-profile", "guides/travel-routes", "people/allies-and-rivals" },
                body = table.concat({
                    "# Active Campaign Log",
                    "",
                    "When a live companion bridge connects via `SquanchOn:LoadCompanionKnowledge(feed)`, your real vault articles and campaign journal entries replace this starter seed automatically.",
                    "",
                    "## Standing Priorities",
                    "- Clear clustered zone quests before turning in.",
                    "- Track dungeon pre-quests so no trip goes wasted.",
                    "- Remember helpful travelers in the **People** ledger.",
                }, "\n"),
            },
            {
                id = "people/allies-and-rivals",
                title = "Allies, Contacts & Rivals",
                branch = "people",
                folder = "People",
                description = "Shared dossier notes on memorable players encountered across Azeroth.",
                tags = { "people", "allies", "social" },
                kind = "article",
                links = { "identity/guild-stance", "journal/current-campaign" },
                body = table.concat({
                    "# Allies, Contacts & Rivals",
                    "",
                    "Players you speak with in **Say**, **Yell**, **Whisper**, **Party**, **Raid**, **Guild**, or **Emote** are passively logged in the **People** tab.",
                    "",
                    "## Stance Tags",
                    "- **Ally**: Trusted groupmates and regulars.",
                    "- **Friendly**: Good conversations and helpful strangers.",
                    "- **Rival**: Worth remembering the next time paths cross.",
                }, "\n"),
            },
            {
                id = "guides/travel-routes",
                title = "Fast Travel & Hub Connections",
                branch = "guides",
                folder = "Guides",
                description = "Zeppelins, boat routes, and hearthstone anchor points.",
                tags = { "travel", "guide", "routes" },
                kind = "guide",
                links = { "racing/goblin-tuning", "journal/current-campaign" },
                body = table.concat({
                    "# Fast Travel & Hub Connections",
                    "",
                    "| Route | Departure | Arrival |",
                    "| --- | --- | --- |",
                    "| Zeppelin North | Orgrimmar | Brill (Tirisfal) |",
                    "| Zeppelin South | Orgrimmar | Grom'gol Base Camp |",
                    "| Goblin Ferry | Ratchet | Booty Bay |",
                    "",
                    "Keep your hearthstone bound near your active quest cluster to minimize downtime.",
                }, "\n"),
            },
        },
        links = {},
        people = {},
    }
end

-- ---------------------------------------------------------------------------
-- SavedVariables People Talked To Ledger (SquanchOnDB.companionPeople)
-- ---------------------------------------------------------------------------

local function getPeopleStore()
    local db = (type(_G.SquanchOnDB) == "table" and _G.SquanchOnDB)
        or (type(ns.db) == "table" and ns.db)
        or nil
    if db then
        if type(db.companionPeople) ~= "table" then
            db.companionPeople = {}
        end
        if next(State.sessionPeople) then
            for k, v in pairs(State.sessionPeople) do
                if db.companionPeople[k] == nil then
                    db.companionPeople[k] = v
                end
                State.sessionPeople[k] = nil
            end
        end
        return db.companionPeople
    end
    return State.sessionPeople
end

local function prunePeopleStore(store)
    local count = 0
    local candidates = {}
    for k, entry in pairs(store) do
        count = count + 1
        local hasNote = type(entry.note) == "string" and trim(entry.note) ~= ""
        local isMemory = entry.source == "memory" or entry.source == "both"
        local hasStance = entry.stance and entry.stance ~= "unknown"
        if not hasNote and not isMemory and not hasStance then
            candidates[#candidates + 1] = {
                key = k,
                score = (entry.lastSeen or 0) + math.min(entry.interactions or 0, 10) * 1800,
            }
        end
    end
    if count <= MAX_PEOPLE then return end
    table.sort(candidates, function(a, b) return a.score < b.score end)
    local idx = 1
    while count > MAX_PEOPLE and candidates[idx] do
        store[candidates[idx].key] = nil
        count = count - 1
        idx = idx + 1
    end
end

local function normalizeStance(raw)
    if type(raw) ~= "string" then return nil end
    local s = string.lower(trim(raw))
    if STANCE_META[s] then return s end
    if s == "friend" or s == "trusted" then return "ally" end
    if s == "enemy" or s == "hostile" then return "rival" end
    return nil
end

function Reader:IsNpcEntry(entry)
    if type(entry) ~= "table" then return false end
    local k = string.lower(trim(tostring(entry.kind or "")))
    if k == "npc" or k == "lore" or k == "faction" or k == "creature" then
        return true
    end
    if k == "player" then
        return false
    end
    local guid = safeStr(entry.guid)
    if guid and guid ~= "" then
        return not string.find(guid, "^Player%-")
    end
    local name = safeStr(entry.name) or ""
    if name ~= "" and string.find(name, "%s") then
        -- Real WoW player character names never contain spaces; NPCs & factions do.
        return true
    end
    if entry.addedFriend == true then
        return false
    end
    local src = string.lower(tostring(entry.source or ""))
    if src == "memory" and (entry.interactions or 0) == 0 and (not entry.realm or entry.realm == "") then
        return true
    end
    return false
end

local function upsertPersonInternal(rawEntry, fromBridge)
    if type(rawEntry) ~= "table" then return nil end
    local name, realm = shortNameAndRealm(rawEntry.name or rawEntry.speaker or rawEntry.player)
    if name == "" then return nil end
    local key = string.lower(name)
    local store = getPeopleStore()
    local existing = store[key]
    local ts = nowEpoch()

    if not existing then
        existing = {
            name = name,
            realm = realm or safeStr(rawEntry.realm),
            guid = safeStr(rawEntry.guid),
            classFile = nil,
            className = nil,
            race = nil,
            sex = nil,
            level = nil,
            guild = nil,
            faction = nil,
            zone = nil,
            stance = "unknown",
            summary = "",
            note = "",
            source = fromBridge and "memory" or (safeStr(rawEntry.source) or "live"),
            articleId = nil,
            firstSeen = tonumber(rawEntry.firstSeen) or ts,
            lastSeen = tonumber(rawEntry.lastSeen) or ts,
            lastChannel = safeStr(rawEntry.lastChannel),
            interactions = tonumber(rawEntry.interactions) or 0,
            recentLines = {},
        }
        store[key] = existing
    else
        existing.name = name
        if realm and realm ~= "" then existing.realm = realm end
        if fromBridge then
            if existing.source == "live" or existing.source == "both" then
                existing.source = "both"
            else
                existing.source = "memory"
            end
        elseif existing.source == "memory" then
            existing.source = "both"
        end
    end

    -- Apply cached live unit metadata if available
    local cached = State.unitMetaCache[key]
    if cached then
        if not existing.guid and cached.guid then existing.guid = cached.guid end
        if not existing.classFile and cached.classFile then existing.classFile = cached.classFile end
        if not existing.className and cached.className then existing.className = cached.className end
        if not existing.race and cached.race then existing.race = cached.race end
        if not existing.sex and cached.sex then existing.sex = cached.sex end
        if cached.level and cached.level > 0 then existing.level = cached.level end
        if cached.guild and cached.guild ~= "" then existing.guild = cached.guild end
        if cached.faction and cached.faction ~= "" then existing.faction = cached.faction end
    end

    if safeStr(rawEntry.guid) then existing.guid = rawEntry.guid end
    if safeStr(rawEntry.kind) and rawEntry.kind ~= "" then
        local rk = string.lower(trim(rawEntry.kind))
        if rk == "player" then
            existing.kind = "player"
        elseif (rk == "npc" or rk == "lore" or rk == "faction") and existing.kind ~= "player" then
            existing.kind = "npc"
        end
    end
    if not fromBridge and ((existing.guid and string.find(existing.guid, "^Player%-")) or (not string.find(existing.name or "", "%s"))) then
        existing.kind = "player"
    end
    if safeStr(rawEntry.classFile) and rawEntry.classFile ~= "" then
        existing.classFile = string.upper(rawEntry.classFile)
    end
    if safeStr(rawEntry.className) and rawEntry.className ~= "" then
        existing.className = rawEntry.className
    end
    if safeStr(rawEntry.race) and rawEntry.race ~= "" then existing.race = rawEntry.race end
    if safeNum(rawEntry.sex) then existing.sex = rawEntry.sex end
    if safeNum(rawEntry.level) and rawEntry.level > 0 then existing.level = rawEntry.level end
    if safeStr(rawEntry.guild) and rawEntry.guild ~= "" then existing.guild = rawEntry.guild end
    if safeStr(rawEntry.faction) and rawEntry.faction ~= "" then existing.faction = rawEntry.faction end
    if safeStr(rawEntry.zone) and rawEntry.zone ~= "" then existing.zone = rawEntry.zone end
    if safeStr(rawEntry.articleId) and rawEntry.articleId ~= "" then existing.articleId = rawEntry.articleId end
    if safeStr(rawEntry.summary) and rawEntry.summary ~= "" then existing.summary = rawEntry.summary end
    if rawEntry.addedFriend == true then
        existing.addedFriend = true
        existing.friendTag = safeStr(rawEntry.friendTag) or existing.friendTag or "Squancher Added"
    end

    local incomingStance = normalizeStance(rawEntry.stance)
    if incomingStance then
        if not fromBridge or existing.stance == nil or existing.stance == "unknown" then
            existing.stance = incomingStance
        end
    end

    -- Never overwrite an existing user personal note from bridge sync
    local incomingNote = safeStr(rawEntry.note)
    if incomingNote and trim(incomingNote) ~= "" then
        if not fromBridge or trim(existing.note or "") == "" then
            existing.note = trim(incomingNote)
        end
    end

    if safeNum(rawEntry.lastSeen) and rawEntry.lastSeen > (existing.lastSeen or 0) then
        existing.lastSeen = rawEntry.lastSeen
    end
    if safeStr(rawEntry.lastChannel) and rawEntry.lastChannel ~= "" then
        existing.lastChannel = rawEntry.lastChannel
    end

    if type(rawEntry.recentLines) == "table" and #rawEntry.recentLines > 0 then
        if type(existing.recentLines) ~= "table" then existing.recentLines = {} end
        if #existing.recentLines == 0 then
            for _, ln in ipairs(rawEntry.recentLines) do
                if type(ln) == "table" and type(ln.text) == "string" and trim(ln.text) ~= "" then
                    existing.recentLines[#existing.recentLines + 1] = {
                        ts = tonumber(ln.ts) or ts,
                        dir = (ln.dir == "out") and "out" or "in",
                        channel = tostring(ln.channel or "SAY"),
                        text = trim(ln.text),
                        zone = tostring(ln.zone or ""),
                    }
                end
            end
            while #existing.recentLines > MAX_LINES_PER_PERSON do
                table.remove(existing.recentLines, 1)
            end
        end
    end

    prunePeopleStore(store)
    return existing, key
end

local function enrichFromGUID(entry, guid)
    if not (entry and guid and type(_G.GetPlayerInfoByGUID) == "function") then return end
    if not string.find(guid, "^Player%-") then return end
    local ok, localizedClass, engClass, localizedRace, _, sex = pcall(_G.GetPlayerInfoByGUID, guid)
    if not ok then return end
    if safeStr(engClass) and engClass ~= "" then entry.classFile = string.upper(engClass) end
    if safeStr(localizedClass) and localizedClass ~= "" then entry.className = localizedClass end
    if safeStr(localizedRace) and localizedRace ~= "" then entry.race = localizedRace end
    if safeNum(sex) then entry.sex = sex end
end

local function inspectPlayerUnit(unit)
    if not unit or type(_G.UnitExists) ~= "function" then return nil end
    local okEx, exists = pcall(_G.UnitExists, unit)
    if not okEx or not exists or isSecret(exists) then return nil end
    local okPl, isPlayer = pcall(_G.UnitIsPlayer, unit)
    if not okPl or not isPlayer or isSecret(isPlayer) then return nil end
    local okSelf, isSelf = pcall(_G.UnitIsUnit, unit, "player")
    if okSelf and not isSecret(isSelf) and isSelf then return nil end

    local okN, rawName, rawRealm = pcall(_G.UnitName, unit)
    if not okN then return nil end
    local name = safeStr(rawName)
    if not name or name == "" then return nil end
    local realm = safeStr(rawRealm)

    local meta = {
        name = name,
        realm = (realm and realm ~= "") and realm or nil,
    }
    if type(_G.UnitGUID) == "function" then
        local ok, g = pcall(_G.UnitGUID, unit)
        if ok and safeStr(g) then meta.guid = g end
    end
    if type(_G.UnitClass) == "function" then
        local ok, locC, engC = pcall(_G.UnitClass, unit)
        if ok then
            if safeStr(locC) then meta.className = locC end
            if safeStr(engC) then meta.classFile = string.upper(engC) end
        end
    end
    if type(_G.UnitRace) == "function" then
        local ok, locR = pcall(_G.UnitRace, unit)
        if ok and safeStr(locR) then meta.race = locR end
    end
    if type(_G.UnitSex) == "function" then
        local ok, sex = pcall(_G.UnitSex, unit)
        if ok and safeNum(sex) then meta.sex = sex end
    end
    if type(_G.UnitLevel) == "function" then
        local ok, lvl = pcall(_G.UnitLevel, unit)
        if ok and safeNum(lvl) and lvl > 0 then meta.level = lvl end
    end
    if type(_G.GetGuildInfo) == "function" then
        local ok, gName = pcall(_G.GetGuildInfo, unit)
        if ok and safeStr(gName) and gName ~= "" then meta.guild = gName end
    end
    if type(_G.UnitFactionGroup) == "function" then
        local ok, _, facLoc = pcall(_G.UnitFactionGroup, unit)
        if ok and safeStr(facLoc) and facLoc ~= "" then meta.faction = facLoc end
    end

    local key = string.lower(name)
    State.unitMetaCache[key] = meta

    -- If already tracked, enrich live metadata in place.
    local store = getPeopleStore()
    local existing = store[key]
    if existing then
        if meta.guid then existing.guid = meta.guid end
        if meta.classFile then existing.classFile = meta.classFile end
        if meta.className then existing.className = meta.className end
        if meta.race then existing.race = meta.race end
        if meta.sex then existing.sex = meta.sex end
        if meta.level then existing.level = meta.level end
        if meta.guild then existing.guild = meta.guild end
        if meta.faction then existing.faction = meta.faction end
        local z = currentZoneName()
        if z ~= "" then existing.zone = z end
        if UI.frame and UI.frame:IsShown() and State.activeTab == "people" then
            refreshPeopleList()
            if State.selectedPersonKey == key then
                renderPersonDossier(key)
            end
        end
    end
    return meta, key
end

local function enrichGroupRoster()
    local isRaid = pcall1(_G.IsInRaid) == true
    local isGroup = pcall1(_G.IsInGroup) == true
    if not isRaid and not isGroup then return end
    local count = safeNum(pcall1(_G.GetNumGroupMembers)) or 0
    local prefix = isRaid and "raid" or "party"
    local limit = math.min(count, isRaid and 40 or 4)
    for i = 1, limit do
        inspectPlayerUnit(prefix .. tostring(i))
    end
end

local function appendPersonChatLine(targetName, realm, guid, dir, chanKey, cleanText)
    if not targetName or targetName == "" or not cleanText or cleanText == "" then return end
    local zone = currentZoneName()
    local ts = nowEpoch()
    local entry, key = upsertPersonInternal({
        name = targetName,
        realm = realm,
        guid = guid,
        zone = zone,
        lastSeen = ts,
        lastChannel = chanKey,
        source = "live",
    }, false)
    if not entry then return end

    if guid then enrichFromGUID(entry, guid) end
    entry.lastSeen = ts
    entry.lastChannel = chanKey
    if zone ~= "" then entry.zone = zone end
    entry.interactions = (entry.interactions or 0) + 1
    if type(entry.recentLines) ~= "table" then entry.recentLines = {} end
    entry.recentLines[#entry.recentLines + 1] = {
        ts = ts,
        dir = dir,
        channel = chanKey,
        text = cleanText,
        zone = zone,
    }
    while #entry.recentLines > MAX_LINES_PER_PERSON do
        table.remove(entry.recentLines, 1)
    end

    if dir == "in" then
        State.lastSpokeByChannel[chanKey] = { key = key, name = entry.name, mono = nowMono() }
    end

    Graph.dirtyLayout = true
    if UI.frame and UI.frame:IsShown() then
        if State.activeTab == "people" then
            refreshPeopleList()
            if State.selectedPersonKey == key then
                renderPersonDossier(key)
            end
        elseif State.activeTab == "reader" then
            rebuildReaderTree()
        elseif State.activeTab == "graph" then
            rebuildGraphModel()
            renderGraphStatic()
        end
    end
end

local FRIEND_TAG = "Squancher Added"
local FRIEND_NOTE_PREFIX = "[Squancher Added]"

local function getFriendsStore()
    if type(_G.SquanchOnDB) ~= "table" then _G.SquanchOnDB = {} end
    if type(_G.SquanchOnDB.companionFriends) ~= "table" then
        _G.SquanchOnDB.companionFriends = {}
    end
    return _G.SquanchOnDB.companionFriends
end

local function looksLikeFriendAddMessage(text)
    if type(text) ~= "string" or text == "" or #text > 240 then return false end
    local low = string.lower(text)
    low = low:gsub("[^%w%s'%-]", " "):gsub("%s+", " ")
    low = " " .. low .. " "
    -- Exclude guild/party/raid/ignore/BNet mentions so we never misfire.
    if string.find(low, " guild ", 1, true)
        or string.find(low, " party ", 1, true)
        or string.find(low, " group ", 1, true)
        or string.find(low, " raid ", 1, true)
        or string.find(low, " ignore ", 1, true)
        or string.find(low, " blacklist ", 1, true)
        or string.find(low, " bnet ", 1, true)
        or string.find(low, " battlenet ", 1, true)
        or string.find(low, " battle net ", 1, true)
        or string.find(low, " realid ", 1, true) then
        return false
    end
    local selfLow = string.lower(safeStr(pcall1(_G.UnitName, "player")) or "")
    local targets = { "you", "u", "ya" }
    if selfLow ~= "" then targets[#targets + 1] = selfLow end
    for _, tgt in ipairs(targets) do
        if string.find(low, " adding " .. tgt .. " ", 1, true)
            or string.find(low, " added " .. tgt .. " ", 1, true)
            or string.find(low, " add " .. tgt .. " ", 1, true)
            or string.find(low, " gonna add " .. tgt .. " ", 1, true)
            or string.find(low, " ill add " .. tgt .. " ", 1, true)
            or string.find(low, " i'll add " .. tgt .. " ", 1, true)
            or string.find(low, " im adding " .. tgt .. " ", 1, true)
            or string.find(low, " i'm adding " .. tgt .. " ", 1, true) then
            return true
        end
    end
    if string.find(low, " friend request ", 1, true)
        or string.find(low, " my friends list ", 1, true)
        or string.find(low, " my friend list ", 1, true)
        or string.find(low, " add me as ", 1, true)
        or string.find(low, " add me to friend", 1, true)
        or string.find(low, " added as friend", 1, true) then
        return true
    end
    return false
end

local function isAlreadyCharacterFriend(shortName)
    local api = _G.C_FriendList
    if api and type(api.GetFriendInfo) == "function" then
        local ok, info = pcall(api.GetFriendInfo, shortName)
        if ok and type(info) == "table" and type(info.name) == "string" and info.name ~= "" then
            return true, info
        end
    end
    return false, nil
end

local function addTaggedCharacterFriend(speaker, realm, guid, channel, triggerText, customNote)
    local shortName = trim(speaker or "")
    if shortName == "" then return false, "missing_name" end
    local key = string.lower(shortName)
    local friends = getFriendsStore()
    local alreadyTracked = friends[key] ~= nil
    local zone = safeStr(pcall1(_G.GetRealZoneText)) or safeStr(pcall1(_G.GetZoneText)) or ""
    local noteText = trim(customNote or "")
    if noteText == "" then
        noteText = zone ~= "" and (FRIEND_NOTE_PREFIX .. " Met in " .. zone) or FRIEND_NOTE_PREFIX
    elseif not string.find(noteText, FRIEND_NOTE_PREFIX, 1, true) then
        noteText = FRIEND_NOTE_PREFIX .. " " .. noteText
    end
    if #noteText > 120 then noteText = string.sub(noteText, 1, 120) end

    local fullTarget = (realm and realm ~= "") and (shortName .. "-" .. realm) or shortName
    local alreadyFriend, existingInfo = isAlreadyCharacterFriend(shortName)
    local api = _G.C_FriendList
    if not alreadyFriend then
        if api and type(api.AddFriend) == "function" then
            local ok = pcall(api.AddFriend, fullTarget, noteText)
            if not ok then
                pcall(api.AddFriend, shortName)
                if type(api.SetFriendNotes) == "function" then
                    pcall(api.SetFriendNotes, shortName, noteText)
                end
            end
        elseif type(_G.AddFriend) == "function" then
            pcall(_G.AddFriend, fullTarget)
            if type(_G.SetFriendNotes) == "function" then
                pcall(_G.SetFriendNotes, shortName, noteText)
            end
        end
    elseif existingInfo and (type(existingInfo.notes) ~= "string" or not string.find(existingInfo.notes, FRIEND_NOTE_PREFIX, 1, true)) then
        if api and type(api.SetFriendNotes) == "function" then
            local merged = trim(existingInfo.notes or "")
            local nextNote = merged ~= "" and (FRIEND_NOTE_PREFIX .. " " .. merged) or noteText
            pcall(api.SetFriendNotes, shortName, string.sub(nextNote, 1, 120))
        end
    end

    local ts = nowEpoch()
    local entry = upsertPersonInternal({
        name = shortName,
        realm = realm,
        guid = guid,
        zone = zone,
        addedFriend = true,
        friendTag = FRIEND_TAG,
        stance = "friendly",
        lastSeen = ts,
        lastChannel = channel,
    }, false)

    friends[key] = {
        name = shortName,
        realm = realm,
        addedAt = (friends[key] and friends[key].addedAt) or ts,
        updatedAt = ts,
        zone = zone,
        channel = channel or "SAY",
        triggerText = triggerText or "",
        tag = FRIEND_TAG,
    }

    if ns.SocialDrawer and type(ns.SocialDrawer.StyleFriendCards) == "function" then
        pcall(ns.SocialDrawer.StyleFriendCards, ns.SocialDrawer)
    end

    if not alreadyTracked then
        chatNotice(string.format("Added %s as a character friend (tagged: %s).", shortName, FRIEND_TAG))
        if type(ns.NotifyCompanionBridge) == "function" then
            ns.NotifyCompanionBridge("onFriendAdded", {
                name = shortName,
                realm = realm or "",
                race = entry and entry.race or "",
                classFile = entry and entry.classFile or "",
                className = entry and entry.className or "",
                guild = entry and entry.guild or "",
                zone = zone,
                channel = channel or "SAY",
                triggerText = triggerText or "",
                friendTag = FRIEND_TAG,
                addedAt = ts,
            })
        end
    end

    if UI.frame and UI.frame:IsShown() and State.activeTab == "people" then
        refreshPeopleList()
        if State.selectedPersonKey == key then
            renderPersonDossier(key)
        end
    end
    return true
end

local createFlatButton
local FRIEND_PROMPT_DISMISS_COOLDOWN = 600
local FRIEND_PROMPT_TTL = 35.0
local friendPromptDismissedAt = {}
local friendPromptFrame = nil
local friendPromptData = nil
local friendPromptElapsed = 0

local function hideFriendAddPrompt()
    if friendPromptFrame then
        friendPromptFrame:SetScript("OnUpdate", nil)
        friendPromptFrame:Hide()
    end
    friendPromptData = nil
    friendPromptElapsed = 0
end

local function ensureFriendPromptFrame()
    if friendPromptFrame then return friendPromptFrame end

    local f = CreateFrame("Frame", "SquanchOnFriendPromptFrame", _G.UIParent)
    f:SetSize(348, 128)
    f:SetFrameStrata("DIALOG")
    f:SetFrameLevel(50)
    f:SetToplevel(true)
    f:EnableMouse(true)
    f:SetMovable(true)
    f:SetClampedToScreen(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", function(self) self:StartMoving() end)
    f:SetScript("OnDragStop", function(self) self:StopMovingOrSizing() end)
    f:Hide()

    local skin = ns.DarkSkin
    if skin and skin.Panel and skin.StylePanelBackground then
        local border = skin:Panel(f, "compact", 0)
        local fill = f:CreateTexture(nil, "BACKGROUND", nil, -7)
        skin:StylePanelBackground(fill, border)
        f.border = border
        f.fill = fill
    else
        local fill = f:CreateTexture(nil, "BACKGROUND", nil, -7)
        fill:SetColorTexture(0.055, 0.055, 0.06, 0.92)
        fill:SetAllPoints(f)
        f.fill = fill
    end

    local header = createFontString(f, 10, 0.92, 0.72, 0.38, true, "LEFT")
    header:SetPoint("TOPLEFT", f, "TOPLEFT", 12, -9)
    header:SetText("Add Character Friend?")
    f.header = header

    local closeBtn = createFlatButton(f, "×", 20, 20, function()
        if friendPromptData and friendPromptData.key then
            friendPromptDismissedAt[friendPromptData.key] = nowMono()
        end
        hideFriendAddPrompt()
    end, 9.5)
    closeBtn:SetPoint("TOPRIGHT", f, "TOPRIGHT", -10, -9)

    local icon = f:CreateTexture(nil, "ARTWORK")
    icon:SetSize(30, 30)
    icon:SetPoint("TOPLEFT", f, "TOPLEFT", 12, -30)
    f.icon = icon

    local nameText = createFontString(f, 10.8, 0.96, 0.94, 0.88, true, "LEFT")
    nameText:SetPoint("TOPLEFT", icon, "TOPRIGHT", 8, 1)
    nameText:SetPoint("TOPRIGHT", f, "TOPRIGHT", -12, -29)
    nameText:SetWordWrap(false)
    f.nameText = nameText

    local quoteText = createFontString(f, 8.8, 0.82, 0.82, 0.78, false, "LEFT")
    quoteText:SetPoint("TOPLEFT", nameText, "BOTTOMLEFT", 0, -2)
    quoteText:SetPoint("RIGHT", f, "RIGHT", -12, 0)
    quoteText:SetHeight(24)
    quoteText:SetJustifyV("TOP")
    quoteText:SetWordWrap(true)
    f.quoteText = quoteText

    local tagNote = createFontString(f, 8.2, 0.42, 0.86, 0.94, false, "LEFT")
    tagNote:SetPoint("TOPLEFT", f, "TOPLEFT", 12, -72)
    tagNote:SetPoint("TOPRIGHT", f, "TOPRIGHT", -12, -72)
    tagNote:SetWordWrap(false)
    tagNote:SetText("Tag: Squancher Added  ·  Separate from Battle.net")
    f.tagNote = tagNote

    local addBtn = createFlatButton(f, "Add Friend", 156, 24, function()
        local d = friendPromptData
        hideFriendAddPrompt()
        if d then
            pcall(addTaggedCharacterFriend, d.speaker, d.realm, d.guid, d.channel, d.triggerText)
        end
    end, 9.2)
    addBtn:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 12, 10)
    addBtn:SetActive(true)
    f.addBtn = addBtn

    local skipBtn = createFlatButton(f, "Not Now", 156, 24, function()
        if friendPromptData and friendPromptData.key then
            friendPromptDismissedAt[friendPromptData.key] = nowMono()
        end
        hideFriendAddPrompt()
    end, 9.2)
    skipBtn:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -12, 10)
    f.skipBtn = skipBtn

    friendPromptFrame = f
    return f
end

local function showFriendAddPrompt(speaker, realm, guid, channel, cleanText, forceDemo)
    local shortName = trim(speaker or "")
    if shortName == "" then return false end
    local key = string.lower(shortName)
    if not forceDemo then
        local friends = getFriendsStore()
        if friends[key] then return false end
        local already = isAlreadyCharacterFriend(shortName)
        if already then return false end
        local dismissed = friendPromptDismissedAt[key]
        if dismissed and (nowMono() - dismissed) < FRIEND_PROMPT_DISMISS_COOLDOWN then
            return false
        end
    end

    local f = ensureFriendPromptFrame()
    local store = getPeopleStore()
    local entry = store[key] or State.unitMetaCache[key]
    local classFile = entry and entry.classFile
    local race = entry and entry.race
    local cr, cg, cb = classRGB(classFile)

    setClassIcon(f.icon, classFile, race)
    local zone = safeStr(pcall1(_G.GetRealZoneText)) or safeStr(pcall1(_G.GetZoneText)) or ""
    local displayWho = shortName
    if race and race ~= "" then
        displayWho = displayWho .. "  |cff9aa0a8(" .. race .. ")|r"
    elseif zone ~= "" then
        displayWho = displayWho .. "  |cff9aa0a8(" .. zone .. ")|r"
    end
    f.nameText:SetText(displayWho)
    f.nameText:SetTextColor(cr, cg, cb, 1)

    local preview = trim(cleanText or "")
    if #preview > 92 then preview = string.sub(preview, 1, 89) .. "..." end
    f.quoteText:SetText(preview ~= "" and ('"' .. preview .. '"') or "Said they are adding you in chat.")

    friendPromptData = {
        key = key,
        speaker = shortName,
        realm = realm,
        guid = guid,
        channel = channel or "SAY",
        triggerText = cleanText or "",
    }
    friendPromptElapsed = 0

    f:ClearAllPoints()
    local chatPanel = ns.DarkSkin and ns.DarkSkin.chatPanel
    local compDrawer = _G.SquancherCompanionDrawer
    if compDrawer and compDrawer:IsShown() then
        f:SetPoint("BOTTOMLEFT", compDrawer, "TOPLEFT", 0, 10)
    elseif chatPanel and chatPanel:IsShown() then
        f:SetPoint("BOTTOMLEFT", chatPanel, "TOPLEFT", 0, 12)
    else
        f:SetPoint("CENTER", _G.UIParent, "CENTER", 0, -140)
    end
    f:Show()
    f:SetScript("OnUpdate", function(self, dt)
        if self.IsMouseOver and self:IsMouseOver() then
            friendPromptElapsed = 0
            return
        end
        friendPromptElapsed = friendPromptElapsed + (dt or 0.016)
        if friendPromptElapsed >= FRIEND_PROMPT_TTL then
            hideFriendAddPrompt()
        end
    end)
    return true
end

local function handleTrackedChatEvent(event, msg, author, _, _, _, _, _, _, _, _, _, guid)
    local rp = getRoleplay()
    local friendMode = rp.friendAddMode or (rp.autoAddFriends and "auto" or "prompt")
    if rp.trackPeople == false and friendMode == "off" then return end
    local spec = TRACKED_CHAT_EVENTS[event]
    if not spec then return end

    local cleanText = stripChatEscapes(msg)
    if cleanText == "" then return end
    if string.sub(cleanText, 1, 1) == "/" then return end

    local speaker, realm = shortNameAndRealm(author)
    if speaker == "" then return end
    local cleanGuid = safeStr(guid)

    local selfGuid = safeStr(pcall1(_G.UnitGUID, "player"))
    local selfName = safeStr(pcall1(_G.UnitName, "player"))

    if spec.outgoing then
        -- CHAT_MSG_WHISPER_INFORM: author argument is the whisper recipient
        if rp.trackPeople ~= false then
            appendPersonChatLine(speaker, realm, cleanGuid, "out", spec.chan, cleanText)
        end
        return
    end

    local isSelf = false
    if selfGuid and cleanGuid and cleanGuid == selfGuid then
        isSelf = true
    elseif selfName and string.lower(speaker) == string.lower(selfName) then
        isSelf = true
    end

    if isSelf then
        if rp.trackPeople == false then return end
        -- Attach outgoing non-whisper chat to targeted player or recent channel partner (<90s)
        local tMeta = inspectPlayerUnit("target")
        if tMeta and tMeta.name then
            appendPersonChatLine(tMeta.name, tMeta.realm, tMeta.guid, "out", spec.chan, cleanText)
            return
        end
        local recent = State.lastSpokeByChannel[spec.chan]
        if recent and (nowMono() - (recent.mono or 0)) <= OUTGOING_MATCH_WINDOW then
            local store = getPeopleStore()
            local existing = store[recent.key]
            if existing then
                appendPersonChatLine(existing.name, existing.realm, existing.guid, "out", spec.chan, cleanText)
            end
        end
        return
    end

    -- Ignore non-player entities (non-Player GUIDs or multi-word NPC names with spaces)
    if cleanGuid and cleanGuid ~= "" and not string.find(cleanGuid, "^Player%-") then
        return
    end
    if string.find(speaker, "%s") then
        return
    end

    if rp.trackPeople ~= false then
        appendPersonChatLine(speaker, realm, cleanGuid, "in", spec.chan, cleanText)
    end
    if friendMode ~= "off" and spec.chan ~= "EMOTE" and looksLikeFriendAddMessage(cleanText) then
        if friendMode == "auto" then
            pcall(addTaggedCharacterFriend, speaker, realm, cleanGuid, spec.chan, cleanText)
        else
            pcall(showFriendAddPrompt, speaker, realm, cleanGuid, spec.chan, cleanText, false)
        end
    end
end

local function getSortedPeople(limit)
    local store = getPeopleStore()
    local list = {}
    for key, entry in pairs(store) do
        if type(entry) == "table" and type(entry.name) == "string" and entry.name ~= "" then
            list[#list + 1] = { key = key, data = entry }
        end
    end
    table.sort(list, function(a, b)
        local la, lb = a.data.lastSeen or 0, b.data.lastSeen or 0
        if la ~= lb then return la > lb end
        local ia, ib = a.data.interactions or 0, b.data.interactions or 0
        if ia ~= ib then return ia > ib end
        return string.lower(a.data.name) < string.lower(b.data.name)
    end)
    if limit and #list > limit then
        local trimmed = {}
        for i = 1, limit do trimmed[i] = list[i] end
        return trimmed
    end
    return list
end

function Reader:ClearLivePeople()
    local store = getPeopleStore()
    local removed = 0
    for key, entry in pairs(store) do
        if type(entry) == "table" then
            local hasNote = type(entry.note) == "string" and trim(entry.note) ~= ""
            if entry.source == "memory" or entry.source == "both" or hasNote then
                entry.recentLines = {}
                entry.interactions = 0
                if entry.source == "both" then entry.source = "memory" end
            else
                store[key] = nil
                removed = removed + 1
            end
        end
    end
    State.lastSpokeByChannel = {}
    if State.selectedPersonKey and not store[State.selectedPersonKey] then
        State.selectedPersonKey = nil
    end
    Graph.dirtyLayout = true
    if UI.frame and UI.frame:IsShown() then
        refreshPeopleList()
        renderPersonDossier(State.selectedPersonKey)
        rebuildReaderTree()
        if State.activeTab == "graph" then
            rebuildGraphModel()
            renderGraphStatic()
        end
    end
    return removed
end

-- ---------------------------------------------------------------------------
-- Knowledge Feed Loading & Indexing
-- ---------------------------------------------------------------------------

local function indexFeed(feed, isSeed)
    State.feed = feed
    State.feedIsSeed = isSeed == true
    State.branches = {}
    State.branchById = {}
    State.articles = {}
    State.articleById = {}
    State.links = {}
    State.outgoingById = {}
    State.incomingById = {}

    local defaultPalette = {
        { 0.92, 0.72, 0.36 },
        { 0.88, 0.48, 0.34 },
        { 0.34, 0.78, 0.94 },
        { 0.42, 0.84, 0.56 },
        { 0.76, 0.54, 0.96 },
        { 0.95, 0.64, 0.28 },
    }

    local rawBranches = type(feed.branches) == "table" and feed.branches or {}
    for idx, br in ipairs(rawBranches) do
        if type(br) == "table" then
            local id = trim(tostring(br.id or br.key or ("branch_" .. idx)))
            if id ~= "" and not State.branchById[id] then
                local fallback = defaultPalette[((idx - 1) % #defaultPalette) + 1]
                local r, g, b = parseRGB(br.color, fallback[1], fallback[2], fallback[3])
                local rec = {
                    id = id,
                    label = trim(tostring(br.label or br.title or id)),
                    r = r, g = g, b = b,
                    articles = {},
                }
                State.branches[#State.branches + 1] = rec
                State.branchById[id] = rec
            end
        end
    end

    local function ensureBranch(branchId)
        local id = trim(tostring(branchId or "general"))
        if id == "" then id = "general" end
        local existing = State.branchById[id]
        if existing then return existing end
        local idx = #State.branches + 1
        local fallback = defaultPalette[((idx - 1) % #defaultPalette) + 1]
        local label = id:sub(1, 1):upper() .. id:sub(2)
        local rec = {
            id = id,
            label = label,
            r = fallback[1], g = fallback[2], b = fallback[3],
            articles = {},
        }
        State.branches[idx] = rec
        State.branchById[id] = rec
        return rec
    end

    local rawArticles = type(feed.articles) == "table" and feed.articles or {}
    for idx, art in ipairs(rawArticles) do
        if type(art) == "table" then
            local id = trim(tostring(art.id or art.ref or art.path or ("article_" .. idx)))
            if id ~= "" and not State.articleById[id] then
                local branchId = trim(tostring(art.branch or art.category or "general"))
                local br = ensureBranch(branchId)
                local tags = {}
                if type(art.tags) == "table" then
                    for _, t in ipairs(art.tags) do
                        local ts = trim(tostring(t or ""))
                        if ts ~= "" then tags[#tags + 1] = ts end
                    end
                end
                local rec = {
                    id = id,
                    ref = trim(tostring(art.ref or id)),
                    title = trim(tostring(art.title or id)),
                    branch = br.id,
                    folder = trim(tostring(art.folder or br.label)),
                    description = trim(tostring(art.description or art.summary or "")),
                    tags = tags,
                    kind = trim(tostring(art.kind or "article")),
                    updatedAt = trim(tostring(art.updatedAt or "")),
                    body = tostring(art.body or art.content or ""),
                    links = type(art.links) == "table" and art.links or {},
                }
                State.articles[#State.articles + 1] = rec
                State.articleById[id] = rec
                if rec.ref ~= id and not State.articleById[rec.ref] then
                    State.articleById[rec.ref] = rec
                end
                br.articles[#br.articles + 1] = rec
            end
        end
    end

    -- Collect unique cross-links from both article.links and feed.links
    local seenEdge = {}
    local function addLink(srcId, dstId, kind)
        local s = State.articleById[srcId]
        local d = State.articleById[dstId]
        if not (s and d) or s.id == d.id then return end
        local key = s.id .. "->" .. d.id
        if seenEdge[key] then return end
        seenEdge[key] = true
        State.links[#State.links + 1] = { source = s.id, target = d.id, kind = kind or "reference" }
        State.outgoingById[s.id] = State.outgoingById[s.id] or {}
        State.outgoingById[s.id][#State.outgoingById[s.id] + 1] = d.id
        State.incomingById[d.id] = State.incomingById[d.id] or {}
        State.incomingById[d.id][#State.incomingById[d.id] + 1] = s.id
    end

    for _, art in ipairs(State.articles) do
        for _, targetRef in ipairs(art.links) do
            if type(targetRef) == "string" then
                addLink(art.id, targetRef, "reference")
            elseif type(targetRef) == "table" and targetRef.target then
                addLink(art.id, tostring(targetRef.target), tostring(targetRef.kind or "reference"))
            end
        end
    end
    if type(feed.links) == "table" then
        for _, edge in ipairs(feed.links) do
            if type(edge) == "table" then
                local src = edge.source or edge.from
                local dst = edge.target or edge.to
                if src and dst then
                    addLink(tostring(src), tostring(dst), tostring(edge.kind or "reference"))
                end
            end
        end
    end

    -- Merge memory people without clobbering user notes or live chat history
    if type(feed.people) == "table" then
        for _, p in ipairs(feed.people) do
            if type(p) == "table" then
                upsertPersonInternal(p, true)
            end
        end
    end

    if not State.selectedArticleId or not State.articleById[State.selectedArticleId] then
        State.selectedArticleId = State.articles[1] and State.articles[1].id or nil
        if State.selectedArticleId then
            State.history = { State.selectedArticleId }
            State.historyIdx = 1
        else
            State.history = {}
            State.historyIdx = 0
        end
    end

    Graph.dirtyLayout = true
    if UI.frame and UI.frame:IsShown() then
        refreshHeaderStatus()
        rebuildReaderTree()
        renderArticle(State.selectedArticleId)
        rebuildGraphModel()
        renderGraphStatic()
        refreshPeopleList()
        renderPersonDossier(State.selectedPersonKey)
        refreshSubagentTab()
    end
    if type(Reader._notifyActivityListeners) == "function" then
        Reader:_notifyActivityListeners()
    end
end

-- ---------------------------------------------------------------------------
-- Reusable DarkSkin UI Primitives
-- ---------------------------------------------------------------------------

local insetChromes = setmetatable({}, { __mode = "k" })
local trackedButtons = setmetatable({}, { __mode = "k" })
local function paintInsetBg(bg, defR, defG, defB, defA)
    local skin = ns.DarkSkin
    if skin and skin.material == "charcoal" then
        local shift = (defR or 0.028) - 0.028
        bg:SetColorTexture(
            math.max(0.022, math.min(0.14, 0.040 + shift)),
            math.max(0.022, math.min(0.14, 0.042 + shift)),
            math.max(0.024, math.min(0.15, 0.046 + shift)),
            defA or 0.88
        )
    elseif skin and (skin.material == "espresso" or skin.panelGrain == true) then
        local shift = (defR or 0.028) - 0.028
        bg:SetColorTexture(
            math.max(0.022, math.min(0.14, 0.042 + shift)),
            math.max(0.018, math.min(0.11, 0.034 + shift * 0.85)),
            math.max(0.015, math.min(0.09, 0.028 + shift * 0.72)),
            defA or 0.88
        )
    else
        bg:SetColorTexture(defR or 0.028, defG or 0.032, defB or 0.042, defA or 0.84)
    end
end

local function applyInsetChrome(frame, bgR, bgG, bgB, bgA)
    local bg = frame:CreateTexture(nil, "BACKGROUND", nil, -6)
    insetChromes[bg] = { bgR or 0.028, bgG or 0.032, bgB or 0.042, bgA or 0.84 }
    paintInsetBg(bg, bgR, bgG, bgB, bgA)
    local skin = ns.DarkSkin
    if skin and skin.SmallBox then
        local rim = skin:SmallBox(frame)
        bg:ClearAllPoints()
        bg:SetAllPoints(rim)
        frame.rim = rim
    else
        bg:SetAllPoints(frame)
    end
    frame.bg = bg
    return bg
end

createFlatButton = function(parent, label, width, height, onClick, fontSize, template)
    local btn = CreateFrame("Button", nil, parent, template)
    btn:SetSize(width or 72, height or 22)
    btn:EnableMouse(true)
    btn:RegisterForClicks("LeftButtonUp")
    if template then
        btn:SetAttribute("useOnKeyDown", false)
    end

    local bg = btn:CreateTexture(nil, "BACKGROUND")
    bg:SetColorTexture(0.075, 0.080, 0.095, 0.94)
    local skin = ns.DarkSkin
    if skin and skin.SmallBox then
        local rim = skin:SmallBox(btn)
        bg:ClearAllPoints()
        bg:SetAllPoints(rim)
        btn.rim = rim
    else
        bg:SetAllPoints(btn)
    end
    btn.bg = bg

    local hi = btn:CreateTexture(nil, "ARTWORK")
    hi:SetColorTexture(1.0, 0.80, 0.42, 0.14)
    hi:SetAllPoints(bg)
    hi:Hide()
    btn.hi = hi

    local accent = btn:CreateTexture(nil, "OVERLAY")
    accent:SetHeight(2)
    accent:SetPoint("BOTTOMLEFT", bg, "BOTTOMLEFT", 1, 0)
    accent:SetPoint("BOTTOMRIGHT", bg, "BOTTOMRIGHT", -1, 0)
    local rr, rg, rb = rimRGB()
    accent:SetColorTexture(rr, rg, rb, 0.95)
    accent:Hide()
    btn.accent = accent

    local text = createFontString(btn, fontSize or 9.5, nil, nil, nil, false, "CENTER")
    text:SetPoint("LEFT", btn, "LEFT", 4, 0)
    text:SetPoint("RIGHT", btn, "RIGHT", -4, 0)
    text:SetWordWrap(false)
    text:SetText(label or "")
    btn.text = text

    function btn:SetLabel(str)
        self.text:SetText(str or "")
    end

    function btn:SetActive(active)
        self.isActive = active == true
        local r, g, b = rimRGB()
        local br, bg2, bb = bodyRGB()
        local isEspresso = ns.DarkSkin and ns.DarkSkin.isStudio
        local isCharcoal = ns.DarkSkin and ns.DarkSkin.material == "charcoal"
        if self.isActive then
            if isCharcoal then
                self.bg:SetColorTexture(0.175, 0.140, 0.088, 0.98)
            elseif isEspresso then
                self.bg:SetColorTexture(0.22, 0.155, 0.085, 0.98)
            else
                self.bg:SetColorTexture(0.14, 0.125, 0.095, 0.98)
            end
            self.text:SetTextColor(1.0, 0.93, 0.74, 1)
            self.accent:SetColorTexture(r, g, b, 0.98)
            self.accent:Show()
        else
            if isCharcoal then
                self.bg:SetColorTexture(0.050, 0.052, 0.058, 0.94)
            elseif isEspresso then
                self.bg:SetColorTexture(0.055, 0.046, 0.038, 0.94)
            else
                self.bg:SetColorTexture(0.075, 0.080, 0.095, 0.92)
            end
            self.text:SetTextColor(br * 0.84, bg2 * 0.84, bb * 0.80, 1)
            self.accent:Hide()
        end
    end

    btn:SetScript("OnEnter", function(self)
        self.hi:Show()
        if self.tooltipTitle and _G.GameTooltip then
            _G.GameTooltip:SetOwner(self, "ANCHOR_TOP")
            local r, g, b = rimRGB()
            _G.GameTooltip:SetText(self.tooltipTitle, r, g, b)
            if self.tooltipBody then
                _G.GameTooltip:AddLine(self.tooltipBody, 0.88, 0.88, 0.84, true)
            end
            _G.GameTooltip:Show()
        end
    end)
    btn:SetScript("OnLeave", function(self)
        self.hi:Hide()
        if self.tooltipTitle and _G.GameTooltip then
            _G.GameTooltip:Hide()
        end
    end)
    btn:SetScript("OnMouseDown", function(self)
        self.text:SetPoint("LEFT", self, "LEFT", 5, -1)
        self.text:SetPoint("RIGHT", self, "RIGHT", -3, -1)
    end)
    btn:SetScript("OnMouseUp", function(self)
        self.text:SetPoint("LEFT", self, "LEFT", 4, 0)
        self.text:SetPoint("RIGHT", self, "RIGHT", -4, 0)
    end)
    if type(onClick) == "function" then
        if template then
            btn:SetScript("PostClick", onClick)
        else
            btn:SetScript("OnClick", onClick)
        end
    end
    btn:SetActive(false)
    trackedButtons[btn] = true
    return btn
end

local function createScrollArea(parent, stepPx)
    local scroll = CreateFrame("ScrollFrame", nil, parent)
    local body = CreateFrame("Frame", nil, scroll)
    body:SetSize(1, 1)
    scroll:SetScrollChild(body)

    local track = parent:CreateTexture(nil, "ARTWORK", nil, 0)
    track:SetColorTexture(0.15, 0.16, 0.20, 0.35)
    track:SetWidth(3)
    track:SetPoint("TOPRIGHT", scroll, "TOPRIGHT", 4, -2)
    track:SetPoint("BOTTOMRIGHT", scroll, "BOTTOMRIGHT", 4, 2)
    track:Hide()

    local thumb = parent:CreateTexture(nil, "OVERLAY")
    local rr, rg, rb = rimRGB()
    thumb:SetColorTexture(rr, rg, rb, 0.72)
    thumb:SetWidth(3)
    thumb:Hide()

    local function refresh()
        local range = scroll:GetVerticalScrollRange() or 0
        local h = scroll:GetHeight() or 0
        if range <= 1 or h <= 1 then
            thumb:Hide()
            track:Hide()
            return
        end
        track:Show()
        local cur = clamp(scroll:GetVerticalScroll() or 0, 0, range)
        local thumbH = math.max(22, (h - 4) * h / (h + range))
        thumb:SetHeight(thumbH)
        thumb:ClearAllPoints()
        thumb:SetPoint("TOPRIGHT", scroll, "TOPRIGHT", 4, -2 - (h - 4 - thumbH) * (cur / range))
        thumb:Show()
    end

    scroll:EnableMouseWheel(true)
    scroll:SetScript("OnMouseWheel", function(self, delta)
        local range = self:GetVerticalScrollRange() or 0
        if range <= 0 then return end
        local nextY = clamp((self:GetVerticalScroll() or 0) - delta * (stepPx or 48), 0, range)
        self:SetVerticalScroll(nextY)
        refresh()
    end)
    scroll:SetScript("OnScrollRangeChanged", function(self)
        local range = self:GetVerticalScrollRange() or 0
        if (self:GetVerticalScroll() or 0) > range then
            self:SetVerticalScroll(range)
        end
        refresh()
    end)
    scroll:SetScript("OnSizeChanged", refresh)
    scroll.Refresh = refresh
    scroll.thumb = thumb
    return scroll, body
end

local function createInputBox(parent, width, height, placeholder)
    local box = CreateFrame("EditBox", nil, parent)
    box:SetSize(width or 160, height or 22)
    box:SetAutoFocus(false)
    box:SetFont(bodyFontPath(), 9.5, "")
    local br, bg, bb = bodyRGB()
    box:SetTextColor(br, bg, bb, 1)
    box:SetTextInsets(6, 18, 0, 0)
    applyInsetChrome(box, 0.03, 0.035, 0.048, 0.94)

    local hint = createFontString(box, 9, 0.56, 0.56, 0.54, false, "LEFT")
    hint:SetPoint("LEFT", box, "LEFT", 7, 0)
    hint:SetText(placeholder or "")
    box.hint = hint

    local clear = CreateFrame("Button", nil, box)
    clear:SetSize(14, 14)
    clear:SetPoint("RIGHT", box, "RIGHT", -3, 0)
    clear.text = createFontString(clear, 9, 0.65, 0.64, 0.60, false, "CENTER")
    clear.text:SetPoint("CENTER", 0, 0)
    clear.text:SetText("x")
    clear:Hide()
    clear:SetScript("OnClick", function()
        box:SetText("")
        box:ClearFocus()
    end)
    box.clear = clear

    box:SetScript("OnEscapePressed", function(self)
        if self:GetText() ~= "" then
            self:SetText("")
        else
            self:ClearFocus()
        end
    end)
    box:SetScript("OnEnterPressed", function(self)
        self:ClearFocus()
        if self.onCommit then self.onCommit(self, self:GetText()) end
    end)
    box:SetScript("OnTextChanged", function(self)
        local t = self:GetText() or ""
        self.hint:SetShown(t == "")
        self.clear:SetShown(t ~= "")
        if self.onChanged then self.onChanged(self, t) end
    end)
    return box
end

-- ---------------------------------------------------------------------------
-- Live Companion Thinking & Voice State Logic
-- ---------------------------------------------------------------------------

local function computeEffectiveVisualState()
    local now = nowMono()
    local rp = getRoleplay()

    if State.demoActive then
        local elapsed = now - State.demoStartAt
        if elapsed < 1.0 then
            return "listening", "LISTENING", STATE_COLORS.listening
        elseif elapsed < 2.8 then
            return "thinking", "THINKING", STATE_COLORS.thinking
        elseif elapsed < 4.4 then
            return "tool", "TOOL CALL", STATE_COLORS.tool
        elseif elapsed < 6.0 then
            return "speaking", "SPEAKING", STATE_COLORS.speaking
        end
    end

    local act = State.activity
    local actStatus = string.lower(tostring(act.status or "idle"))
    if (actStatus == "thinking" or actStatus == "running" or actStatus == "recall"
        or actStatus == "tool" or actStatus == "speaking" or actStatus == "listening")
        and State.activityExpiresAt > 0 and now >= State.activityExpiresAt then
        Reader:_settleActiveActivity("completed")
        actStatus = string.lower(tostring(act.status or "idle"))
    end
    if actStatus == "thinking" or actStatus == "running" or actStatus == "recall" then
        return "thinking", act.phase ~= "" and string.upper(act.phase) or "THINKING", STATE_COLORS.thinking
    elseif actStatus == "tool" then
        return "tool", act.phase ~= "" and string.upper(act.phase) or "TOOL CALL", STATE_COLORS.tool
    elseif actStatus == "speaking" then
        return "speaking", "SPEAKING", STATE_COLORS.speaking
    elseif actStatus == "listening" then
        return "listening", "LISTENING", STATE_COLORS.listening
    elseif actStatus == "error" and now < State.lingerUntil then
        return "error", "ERROR", STATE_COLORS.error
    end

    local vs = State.voiceState
    if vs ~= "idle" and (State.voiceExpiresAt == 0 or now < State.voiceExpiresAt) then
        if vs == "listening" then return "listening", "LISTENING", STATE_COLORS.listening end
        if vs == "thinking" then return "thinking", "THINKING", STATE_COLORS.thinking end
        if vs == "speaking" then return "speaking", "SPEAKING", STATE_COLORS.speaking end
    end

    if rp.roleplayActive == false then
        return "paused", "RP PAUSED", STATE_COLORS.paused
    end
    return "idle", "IDLE", STATE_COLORS.idle
end

local function computeLingerIntensity()
    local now = nowMono()
    local stateKey = computeEffectiveVisualState()
    if stateKey == "listening" or stateKey == "thinking" or stateKey == "tool" or stateKey == "speaking" then
        return 1.0
    end
    if State.lingerUntil > now then
        local rem = State.lingerUntil - now
        if rem > 2.5 then return 1.0 end
        return clamp(rem / 2.5, 0, 1)
    end
    return 0.0
end

local function getActiveOpColor()
    local op = string.lower(tostring(State.activity.activeOp or "recall"))
    local c = OP_COLORS[op]
    if c then return c[1], c[2], c[3] end
    local _, _, sc = computeEffectiveVisualState()
    return sc[1], sc[2], sc[3]
end

local function archiveTurn(act)
    if type(act) ~= "table" then return end
    local prompt = trim(tostring(act.prompt or ""))
    local reply = trim(tostring(act.reply or ""))
    if prompt == "" and reply == "" and #(act.steps or {}) == 0 then return end
    local entry = {
        turnId = act.turnId or tostring(nowEpoch()),
        prompt = prompt ~= "" and prompt or "(companion turn)",
        reply = reply,
        status = tostring(act.status or "completed"),
        latencyMs = act.latencyMs,
        ts = nowEpoch(),
        refsCount = #(act.suppliedRefs or act.activeRefs or {}),
        stepsCount = #(act.steps or {}),
    }
    -- Update existing matching turnId or insert at front
    for i, existing in ipairs(State.recentTurns) do
        if existing.turnId == entry.turnId then
            State.recentTurns[i] = entry
            return
        end
    end
    table.insert(State.recentTurns, 1, entry)
    while #State.recentTurns > MAX_RECENT_TURNS do
        table.remove(State.recentTurns)
    end
end

function Reader:_settleActiveActivity(targetStatus)
    local act = State.activity
    if type(act) ~= "table" then return end
    local cur = string.lower(tostring(act.status or "idle"))
    if cur == "thinking" or cur == "running" or cur == "recall" or cur == "tool" or cur == "speaking" or cur == "listening" then
        local hasBody = (trim(tostring(act.prompt or "")) ~= "")
            or (trim(tostring(act.reply or "")) ~= "")
            or (type(act.steps) == "table" and #act.steps > 0)
        local finalStatus = (hasBody and targetStatus == "completed") and "completed" or "idle"
        act.status = finalStatus
        act.phase = (finalStatus == "completed") and "COMPLETED" or "IDLE"
        if type(act.steps) == "table" then
            for _, st in ipairs(act.steps) do
                if type(st) == "table" then
                    local ss = string.lower(tostring(st.state or ""))
                    if ss == "running" or ss == "active" or ss == "pending" or ss == "" then
                        st.state = "done"
                    end
                end
            end
        end
        archiveTurn(act)
    end
    State.activityExpiresAt = 0
end

function Reader:EchoUserPromptToChat(turnId, prompt, source)
    if State.demoActive then return false end
    local src = string.lower(trim(tostring(source or "")))
    if src:find("proactive", 1, true) or src:find("idle_scheme", 1, true)
        or src == "demo" or src == "system" or src == "background" then
        return false
    end
    local clean = trim(tostring(prompt or ""):gsub("[\r\n]+", " "):gsub("%s+", " "))
    if clean == "" then return false end
    local lowerClean = string.lower(clean)
    if lowerClean:sub(1, 10) == "[proactive" or lowerClean:sub(1, 7) == "[system" then
        return false
    end
    local now = nowMono()
    local tid = trim(tostring(turnId or ""))
    local key = (tid ~= "" and ("id:" .. tid)) or ("txt:" .. string.lower(clean))
    if State.lastUserEchoKey == key then
        return false
    end
    -- Also dedupe identical consecutive prompts within 15s when one source omitted turnId
    if State.lastUserEchoText == string.lower(clean) and (now - (State.lastUserEchoAt or 0)) < 15 then
        State.lastUserEchoKey = key
        return false
    end
    State.lastUserEchoKey = key
    State.lastUserEchoText = string.lower(clean)
    State.lastUserEchoAt = now
    if _G.DEFAULT_CHAT_FRAME and _G.DEFAULT_CHAT_FRAME.AddMessage then
        _G.DEFAULT_CHAT_FRAME:AddMessage("|cff7fd4ff[You]:|r " .. clean)
        return true
    end
    return false
end

function Reader:SetActivity(payloadOrJson)
    local data, err = decodeInput(payloadOrJson)
    if not data then return false, err end

    local prev = State.activity
    local newTurnId = data.turnId or data.turn_id or prev.turnId
    if prev.turnId and newTurnId and prev.turnId ~= newTurnId then
        archiveTurn(prev)
    end

    local rawStatus = string.lower(trim(tostring(data.status or data.state or data.phase or "idle")))
    if rawStatus == "tool call" or rawStatus == "tool_call" then
        rawStatus = "tool"
    end
    local status = rawStatus
    local prevStatus = string.lower(tostring(prev.status or "idle"))
    local phase = trim(tostring(data.phase or ""))
    if phase == "" or string.lower(phase) == status then
        if status == "tool" then phase = "TOOL CALL"
        elseif status == "thinking" or status == "running" then phase = "THINKING"
        elseif status == "speaking" then phase = "SPEAKING"
        elseif status == "listening" then phase = "LISTENING"
        elseif status == "completed" or status == "done" then phase = "COMPLETED"
        elseif status == "error" then phase = "ERROR"
        else phase = "IDLE" end
    end

    local function toList(v)
        local out = {}
        if type(v) == "table" then
            for _, item in ipairs(v) do
                if type(item) == "string" and trim(item) ~= "" then
                    out[#out + 1] = trim(item)
                end
            end
        end
        return out
    end

    local steps = {}
    if type(data.steps) == "table" then
        for i, st in ipairs(data.steps) do
            if type(st) == "table" then
                local stTitle = trim(tostring(st.title or st.label or ""))
                local stDetail = trim(tostring(st.detail or ""))
                local stLabel = stTitle ~= "" and stTitle or trim(tostring(st.detail or st.text or ""))
                steps[#steps + 1] = {
                    index = tonumber(st.index or st.n) or i,
                    kind = string.upper(trim(tostring(st.kind or st.stage or "STEP"))),
                    title = stTitle,
                    label = stLabel,
                    detail = stDetail,
                    state = trim(tostring(st.state or st.status or "Running")),
                    ms = tonumber(st.ms or st.elapsedMs or st.elapsed_ms),
                    refs = toList(st.refs),
                    skill = safeStr(st.skill),
                }
            end
        end
    end

    local activeRefs = toList(data.activeRefs or data.active_refs)
    local suppliedRefs = toList(data.suppliedRefs or data.supplied_refs)
    if #suppliedRefs == 0 and #activeRefs > 0 then
        suppliedRefs = activeRefs
    end

    local now = nowMono()
    local sameTurn = (prev.turnId ~= nil and newTurnId ~= nil and prev.turnId == newTurnId)
    local isPartial = (data.partial == true)
    State.activity = {
        turnId = newTurnId,
        status = status,
        phase = phase,
        partial = isPartial,
        prompt = trim(tostring(data.prompt or (sameTurn and prev.prompt) or "")),
        trigger = trim(tostring(data.trigger or data.source or (sameTurn and prev.trigger) or "")),
        latencyMs = tonumber(data.latencyMs or data.latency_ms),
        reply = trim(tostring(data.reply or data.speech or "")),
        sentChat = toList(data.sentChat or data.sent_chat),
        activeRefs = activeRefs,
        activePeople = toList(data.activePeople or data.active_people),
        activeSkills = toList(data.activeSkills or data.active_skills),
        activeOp = trim(tostring(data.activeOp or data.active_op or (status == "tool" and "tool" or status == "speaking" and "speaking" or status == "error" and "error" or "recall"))),
        suppliedRefs = suppliedRefs,
        steps = steps,
        updatedAt = now,
    }

    if State.activity.prompt ~= "" and not isPartial and status ~= "listening" then
        Reader:EchoUserPromptToChat(newTurnId, State.activity.prompt, State.activity.trigger)
    end

    if status == "completed" or status == "done" or status == "idle" or status == "error" then
        State.activityExpiresAt = 0
        if prevStatus == "thinking" or prevStatus == "running" or prevStatus == "tool" or prevStatus == "speaking" or #activeRefs > 0 then
            State.lingerUntil = now + OPERATION_LINGER
        end
        archiveTurn(State.activity)
    else
        local actTtl
        if status == "speaking" then
            local sd = tonumber(data.speakDuration or data.speak_duration)
            actTtl = (sd and sd > 0) and clamp(sd + 8, 6, 45) or 32
        elseif status == "listening" then
            actTtl = 25
        else
            actTtl = 45
        end
        State.activityExpiresAt = now + actTtl
        State.lingerUntil = now + OPERATION_LINGER
    end

    refreshHeaderStatus()
    refreshChatButtonVisual()
    if UI.frame and UI.frame:IsShown() then
        if State.activeTab == "graph" then
            refreshGraphTraceOverlay()
            updateGraphAnimation(0)
        elseif State.activeTab == "subagent" then
            refreshSubagentTab()
        end
    end
    if type(Reader._notifyActivityListeners) == "function" then
        Reader:_notifyActivityListeners()
    end
    return true
end

function Reader:OnVoiceStateChanged(state, ttl)
    local norm = string.lower(trim(tostring(state or "idle")))
    if norm ~= "listening" and norm ~= "thinking" and norm ~= "speaking" then
        norm = "idle"
    end
    local prev = State.voiceState
    local now = nowMono()
    State.voiceState = norm
    if norm == "idle" then
        State.voiceExpiresAt = 0
        -- Settle any active speaking/thinking/listening activity so Action Trace
        -- and the Minimap Thinking Graph never stay stuck open after speech ends.
        self:_settleActiveActivity("completed")
        if prev == "thinking" or prev == "speaking" or prev == "listening" then
            State.lingerUntil = math.max(State.lingerUntil, now + OPERATION_LINGER)
        end
    else
        local dur = tonumber(ttl) or (norm == "speaking" and 30 or norm == "thinking" and 24 or 20)
        State.voiceExpiresAt = now + clamp(dur, 1, 120)
        local actObj = State.activity
        local curAct = string.lower(tostring(actObj and actObj.status or "idle"))
        local curTrig = string.lower(trim(tostring(actObj and actObj.trigger or "")))
        local curPrompt = trim(tostring(actObj and actObj.prompt or ""))
        local isOldProactive = curTrig:sub(1, 9) == "proactive" or string.lower(curPrompt):sub(1, 10) == "[proactive"
        local actAge = (actObj and type(actObj.updatedAt) == "number" and actObj.updatedAt > 0) and (now - actObj.updatedAt) or 999
        if norm == "listening" then
            -- New voice trigger/listening: always archive any prior turn and clear
            -- previous completed/proactive activity immediately.
            if actObj then
                if curAct == "speaking" then
                    self:_settleActiveActivity("completed")
                elseif actObj.turnId or curPrompt ~= "" or (type(actObj.steps) == "table" and #actObj.steps > 0) then
                    archiveTurn(actObj)
                end
            end
            State.activity = {
                turnId = nil,
                status = "listening",
                phase = "LISTENING",
                partial = false,
                prompt = "",
                trigger = "voice",
                latencyMs = nil,
                reply = "",
                sentChat = {},
                activeRefs = {},
                activePeople = {},
                activeSkills = {},
                activeOp = "listening",
                suppliedRefs = {},
                steps = {},
                updatedAt = now,
            }
            State.activityExpiresAt = State.voiceExpiresAt
        elseif norm == "thinking" then
            -- Preserve an already-arrived fresh voice activity packet, otherwise clear
            -- stale/proactive state so Action Trace never replays an older proactive turn.
            local hasFreshVoiceTurn = (not isOldProactive)
                and (curAct == "thinking" or curAct == "running" or curAct == "tool")
                and actAge < 10
                and (curPrompt ~= "" or (type(actObj and actObj.steps) == "table" and #actObj.steps > 0))
            if not hasFreshVoiceTurn then
                local preservedPrompt = (not isOldProactive and curAct == "listening" and actAge < 15 and curPrompt ~= "")
                    and curPrompt or ""
                if actObj and actObj.turnId then
                    archiveTurn(actObj)
                end
                State.activity = {
                    turnId = nil,
                    status = "thinking",
                    phase = "THINKING",
                    partial = false,
                    prompt = preservedPrompt,
                    trigger = "voice",
                    latencyMs = nil,
                    reply = "",
                    sentChat = {},
                    activeRefs = {},
                    activePeople = {},
                    activeSkills = {},
                    activeOp = "recall",
                    suppliedRefs = {},
                    steps = {},
                    updatedAt = now,
                }
                State.activityExpiresAt = State.voiceExpiresAt
            end
        elseif norm == "speaking" and curAct == "speaking" then
            State.activityExpiresAt = State.voiceExpiresAt
        end
        State.lingerUntil = math.max(State.lingerUntil, now + OPERATION_LINGER)
    end
    refreshHeaderStatus()
    refreshChatButtonVisual()
    if UI.frame and UI.frame:IsShown() then
        if State.activeTab == "graph" then
            refreshGraphTraceOverlay()
            updateGraphAnimation(0)
        elseif State.activeTab == "subagent" then
            refreshSubagentTab()
        end
    end
    if type(Reader._notifyActivityListeners) == "function" then
        Reader:_notifyActivityListeners()
    end
end

function Reader:_notifyActivityListeners()
    if type(State.activityListeners) ~= "table" then return end
    for i = 1, #State.activityListeners do
        pcall(State.activityListeners[i])
    end
end

function Reader:RegisterActivityListener(fn)
    if type(fn) ~= "function" then return end
    State.activityListeners = State.activityListeners or {}
    for i = 1, #State.activityListeners do
        if State.activityListeners[i] == fn then return end
    end
    State.activityListeners[#State.activityListeners + 1] = fn
end

function Reader:GetMinimapGraphSnapshot()
    local stateKey, stateLabel, stateCol = computeEffectiveVisualState()
    local compName = (State.feed and (State.feed.companionName or State.feed.companion))
        or safeStr(pcall1(_G.UnitName, "player"))
        or "Companion"
    return {
        branches = State.branches,
        articles = State.articles,
        links = State.links,
        graph = State.feed and State.feed.graph or nil,
        skills = State.feed and State.feed.skills or nil,
        people = State.feed and State.feed.people or nil,
        generatedAt = State.feed and State.feed.generatedAt or nil,
        feed = State.feed,
        activity = State.activity,
        activityExpiresAt = State.activityExpiresAt,
        voiceState = State.voiceState,
        voiceExpiresAt = State.voiceExpiresAt,
        lingerUntil = State.lingerUntil,
        demoActive = State.demoActive == true,
        companionName = compName,
        visualState = { key = stateKey, label = stateLabel, color = stateCol },
    }
end

function Reader:GetChatButton()
    return UI.chatBtn
end

function Reader:OnRoleplayChanged()
    refreshHeaderStatus()
    refreshChatButtonVisual()
    if UI.frame and UI.frame:IsShown() and State.activeTab == "subagent" then
        refreshSubagentTab()
    end
end

-- ---------------------------------------------------------------------------
-- 6-Second Choreographed Demo Animation (Preview Thinking Wave Anytime)
-- ---------------------------------------------------------------------------

local function pickDemoTargets()
    local refs = {}
    local seenBranch = {}
    for _, art in ipairs(State.articles) do
        if not seenBranch[art.branch] and #refs < 3 then
            seenBranch[art.branch] = true
            refs[#refs + 1] = art.id
        end
    end
    for _, art in ipairs(State.articles) do
        if #refs >= 3 then break end
        local exists = false
        for _, r in ipairs(refs) do if r == art.id then exists = true break end end
        if not exists then refs[#refs + 1] = art.id end
    end
    local people = getSortedPeople(1)
    local activePeople = people[1] and { people[1].data.name } or {}
    return refs, activePeople
end

function Reader:StartDemoAnimation()
    State.demoActive = true
    State.demoStartAt = nowMono()
    State.demoStage = 0
    State.lingerUntil = State.demoStartAt + 6.0 + OPERATION_LINGER
    local refs, people = pickDemoTargets()
    State.demoRefs = refs
    State.demoPeople = people
    self:SetActivity({
        turnId = "demo-" .. tostring(nowEpoch()),
        status = "listening",
        phase = "LISTENING",
        trigger = "demo",
        prompt = "Where should we head next, and have we met anyone nearby?",
        activeRefs = {},
        activePeople = {},
        activeSkills = {},
        activeOp = "recall",
        steps = {
            { index = 1, kind = "TURN", label = "Voice prompt captured", state = "Completed", ms = 0 },
            { index = 2, kind = "CONTEXT", label = "Zone: " .. (currentZoneName() ~= "" and currentZoneName() or "Azeroth"), state = "Supplied", ms = 14 },
        },
    })
end

local function stepDemoAnimation(now)
    if not State.demoActive then return end
    local elapsed = now - State.demoStartAt
    local refs = State.demoRefs or {}
    local people = State.demoPeople or {}
    if elapsed >= 6.0 then
        State.demoActive = false
        Reader:SetActivity({
            turnId = State.activity.turnId,
            status = "completed",
            phase = "COMPLETED",
            trigger = "demo",
            latencyMs = 740,
            prompt = "Where should we head next, and have we met anyone nearby?",
            reply = "Crossroads road is clear ahead — pin set and notes refreshed.",
            sentChat = { "[SAY] Trail's clear toward the Crossroads. Let's move." },
            activeRefs = refs,
            suppliedRefs = refs,
            activePeople = people,
            activeSkills = { "observations.recall", "wow.waypoint" },
            activeOp = "speaking",
            steps = {
                { index = 1, kind = "TURN",    label = "Voice prompt captured",          state = "Completed", ms = 0 },
                { index = 2, kind = "CONTEXT", label = "World & party snapshot read",    state = "Supplied",  ms = 14 },
                { index = 3, kind = "MEMORY",  label = "Recalled " .. #refs .. " knowledge notes", state = "Returned", ms = 165, refs = refs },
                { index = 4, kind = "TOOL",    label = "wow.waypoint -> route plotted",  state = "Completed", ms = 420, skill = "wow.waypoint" },
                { index = 5, kind = "OUTCOME", label = "Spoke reply + updated pin",      state = "Completed", ms = 740 },
            },
        })
        return
    end
    if elapsed >= 4.4 and State.demoStage < 3 then
        State.demoStage = 3
        Reader:SetActivity({
            turnId = State.activity.turnId,
            status = "speaking",
            phase = "SPEAKING",
            trigger = "demo",
            latencyMs = 610,
            prompt = "Where should we head next, and have we met anyone nearby?",
            reply = "Crossroads road is clear ahead — pin set and notes refreshed.",
            activeRefs = refs,
            suppliedRefs = refs,
            activePeople = people,
            activeSkills = { "wow.chat" },
            activeOp = "speaking",
            steps = {
                { index = 1, kind = "TURN",    label = "Voice prompt captured",          state = "Completed", ms = 0 },
                { index = 2, kind = "CONTEXT", label = "World & party snapshot read",    state = "Supplied",  ms = 14 },
                { index = 3, kind = "MEMORY",  label = "Recalled " .. #refs .. " knowledge notes", state = "Returned", ms = 165, refs = refs },
                { index = 4, kind = "TOOL",    label = "wow.waypoint -> route plotted",  state = "Completed", ms = 420, skill = "wow.waypoint" },
                { index = 5, kind = "OUTCOME", label = "Delivering spoken response",     state = "Running",   ms = 610 },
            },
        })
    elseif elapsed >= 2.8 and State.demoStage < 2 then
        State.demoStage = 2
        Reader:SetActivity({
            turnId = State.activity.turnId,
            status = "tool",
            phase = "TOOL CALL",
            trigger = "demo",
            latencyMs = 420,
            prompt = "Where should we head next, and have we met anyone nearby?",
            activeRefs = refs,
            suppliedRefs = refs,
            activePeople = people,
            activeSkills = { "wow.waypoint", "observations.recall" },
            activeOp = "tool",
            steps = {
                { index = 1, kind = "TURN",    label = "Voice prompt captured",          state = "Completed", ms = 0 },
                { index = 2, kind = "CONTEXT", label = "World & party snapshot read",    state = "Supplied",  ms = 14 },
                { index = 3, kind = "MEMORY",  label = "Recalled " .. #refs .. " knowledge notes", state = "Returned", ms = 165, refs = refs },
                { index = 4, kind = "TOOL",    label = "wow.waypoint -> plotting pin",   state = "Running",   ms = 420, skill = "wow.waypoint" },
            },
        })
    elseif elapsed >= 1.0 and State.demoStage < 1 then
        State.demoStage = 1
        local firstTwo = { refs[1], refs[2] }
        Reader:SetActivity({
            turnId = State.activity.turnId,
            status = "thinking",
            phase = "THINKING",
            trigger = "demo",
            latencyMs = 165,
            prompt = "Where should we head next, and have we met anyone nearby?",
            activeRefs = firstTwo,
            suppliedRefs = firstTwo,
            activePeople = people,
            activeSkills = { "observations.recall" },
            activeOp = "recall",
            steps = {
                { index = 1, kind = "TURN",    label = "Voice prompt captured",       state = "Completed", ms = 0 },
                { index = 2, kind = "CONTEXT", label = "World & party snapshot read", state = "Supplied",  ms = 14 },
                { index = 3, kind = "MEMORY",  label = "Recalling knowledge notes",   state = "Running",   ms = 165, refs = firstTwo },
            },
        })
    end
end

-- ---------------------------------------------------------------------------
-- Tab 1: Reader (Collapsible Tree + Pooled Markdown Viewer + Links Bar)
-- ---------------------------------------------------------------------------

local function formatInlineMarkdown(line)
    local s = escapePipes(line)
    local esp = ns.DarkSkin and ns.DarkSkin.isStudio
    local codeCol = esp and "|cffdcc28a" or "|cff7dd3fc"
    local linkCol = esp and "|cffe8c170" or "|cff7cc4fa"
    -- Code spans first so markdown characters inside code stay clean
    local codeTokens = {}
    s = s:gsub("`([^`]+)`", function(inner)
        local idx = #codeTokens + 1
        codeTokens[idx] = codeCol .. inner .. "|r"
        return "\001CODE" .. idx .. "\002"
    end)
    -- Links [label](url)
    s = s:gsub("%[([^%]]+)%]%(([^%)]+)%)", linkCol .. "%1|r")
    -- Bold **text**
    s = s:gsub("%*%*(.-)%*%*", "|cfffff3d1%1|r")
    -- Italic *text*
    s = s:gsub("%*([^%*]+)%*", "|cffd8c6a0%1|r")
    -- Restore code spans
    s = s:gsub("\001CODE(%d+)\002", function(i)
        return codeTokens[tonumber(i)] or ""
    end)
    return s
end

local function splitTableCells(line)
    local trimmed = trim(line)
    if trimmed:sub(1, 1) == "|" then trimmed = trimmed:sub(2) end
    if trimmed:sub(-1) == "|" then trimmed = trimmed:sub(1, -2) end
    local cells = {}
    for cell in (trimmed .. "|"):gmatch("([^|]*)|") do
        cells[#cells + 1] = trim(cell)
    end
    return cells
end

local function isTableSeparator(line)
    local s = trim(line)
    if not s:find("|", 1, true) then return false end
    local stripped = s:gsub("[|%-%:%s]", "")
    return stripped == ""
end

local function acquireMdFont(parent, poolIdx)
    local fs = UI.mdFonts[poolIdx]
    if not fs then
        fs = createFontString(parent, 10, nil, nil, nil, false, "LEFT")
        fs:SetJustifyV("TOP")
        fs:SetWordWrap(true)
        if fs.SetSpacing then fs:SetSpacing(3) end
        UI.mdFonts[poolIdx] = fs
    end
    return fs
end

local function acquireMdRule(parent, poolIdx)
    local tex = UI.mdRules[poolIdx]
    if not tex then
        tex = parent:CreateTexture(nil, "ARTWORK")
        UI.mdRules[poolIdx] = tex
    end
    return tex
end

local function acquireMdBg(parent, poolIdx)
    local tex = UI.mdBgs[poolIdx]
    if not tex then
        tex = parent:CreateTexture(nil, "BACKGROUND")
        UI.mdBgs[poolIdx] = tex
    end
    return tex
end

local function openArticleById(articleId, skipHistory)
    local art = articleId and State.articleById[articleId]
    if not art then return false end
    State.selectedArticleId = art.id
    if not skipHistory then
        if State.history[State.historyIdx] ~= art.id then
            for i = #State.history, State.historyIdx + 1, -1 do
                State.history[i] = nil
            end
            State.history[#State.history + 1] = art.id
            State.historyIdx = #State.history
        end
    end
    rebuildReaderTree()
    renderArticle(art.id)
    return true
end

renderArticle = function(articleId)
    local pane = UI.readerPane
    if not pane then return end
    local art = articleId and State.articleById[articleId] or State.articles[1]
    State.selectedArticleId = art and art.id or nil

    -- Hide pooled widgets
    for _, fs in ipairs(UI.mdFonts) do fs:Hide() end
    for _, tex in ipairs(UI.mdRules) do tex:Hide() end
    for _, tex in ipairs(UI.mdBgs) do tex:Hide() end
    for _, chip in ipairs(UI.linkChips) do chip:Hide() end

    pane.backBtn:SetAlpha(State.historyIdx > 1 and 1.0 or 0.40)
    pane.fwdBtn:SetAlpha(State.historyIdx < #State.history and 1.0 or 0.40)

    if not art then
        pane.breadcrumb:SetText("")
        pane.title:SetText("No Knowledge Articles Loaded")
        pane.desc:SetText("Load articles via SquanchOn:LoadCompanionKnowledge(feed) or explore tracked people.")
        pane.tagsText:SetText("")
        pane.body:SetHeight(40)
        pane.scroll:SetVerticalScroll(0)
        pane.scroll:Refresh()
        pane.linksEmpty:SetText("No related links.")
        pane.linksEmpty:Show()
        return
    end

    local br = State.branchById[art.branch]
    local brR, brG, brB = br and br.r or 0.90, br and br.g or 0.68, br and br.b or 0.38
    pane.breadcrumb:SetText((br and br.label or art.branch) .. (art.folder ~= "" and ("  /  " .. art.folder) or ""))
    pane.breadcrumb:SetTextColor(brR, brG, brB, 0.95)
    pane.title:SetText(art.title)

    local rr, rg, rb = rimRGB()
    pane.title:SetTextColor(rr, rg, rb, 1)
    pane.desc:SetText(art.description ~= "" and art.description or art.ref)

    if #art.tags > 0 then
        local tagParts = {}
        for _, t in ipairs(art.tags) do
            tagParts[#tagParts + 1] = hexColor(brR, brG, brB) .. "#" .. escapePipes(t) .. "|r"
        end
        pane.tagsText:SetText(table.concat(tagParts, "  "))
    else
        pane.tagsText:SetText("")
    end

    -- Parse and render Markdown body into pooled regions
    local bodyFrame = pane.body
    local availW = math.max(240, (pane.scroll:GetWidth() or 620) - 20)
    bodyFrame:SetWidth(availW + 16)

    local rawLines = {}
    local rawBody = tostring(art.body or "")
    for line in (rawBody .. "\n"):gmatch("([^\r\n]*)\r?\n") do
        rawLines[#rawLines + 1] = line
    end

    local y = 4
    local fIdx, rIdx, bIdx = 0, 0, 0
    local inCode = false
    local codeLines = {}
    local i = 1
    local bR, bG, bB = bodyRGB()

    local function flushCodeBlock()
        if #codeLines == 0 then return end
        fIdx = fIdx + 1
        local fs = acquireMdFont(bodyFrame, fIdx)
        fs:SetFont(bodyFontPath(), 9.5, "")
        fs:SetTextColor(0.55, 0.86, 1.00, 1)
        fs:SetWidth(availW - 20)
        fs:ClearAllPoints()
        fs:SetPoint("TOPLEFT", bodyFrame, "TOPLEFT", 14, -(y + 6))
        fs:SetText(escapePipes(table.concat(codeLines, "\n")))
        fs:Show()
        local h = math.max(16, math.ceil(fs:GetStringHeight() or 16))

        bIdx = bIdx + 1
        local bg = acquireMdBg(bodyFrame, bIdx)
        bg:SetColorTexture(0.05, 0.08, 0.13, 0.85)
        bg:ClearAllPoints()
        bg:SetPoint("TOPLEFT", bodyFrame, "TOPLEFT", 6, -y)
        bg:SetSize(availW - 4, h + 12)
        bg:Show()

        y = y + h + 18
        codeLines = {}
    end

    while i <= #rawLines do
        local line = rawLines[i]
        local trimmed = trim(line)

        if trimmed:sub(1, 3) == "```" then
            if inCode then
                inCode = false
                flushCodeBlock()
            else
                inCode = true
                codeLines = {}
            end
            i = i + 1
        elseif inCode then
            codeLines[#codeLines + 1] = line
            i = i + 1
        elseif trimmed == "" then
            y = y + 7
            i = i + 1
        elseif trimmed:sub(1, 1) == "|" and trimmed:find("|", 2, true) then
            -- Collect full markdown table
            local tableRows = {}
            while i <= #rawLines and trim(rawLines[i]):sub(1, 1) == "|" do
                local tLine = trim(rawLines[i])
                if not isTableSeparator(tLine) then
                    tableRows[#tableRows + 1] = splitTableCells(tLine)
                end
                i = i + 1
            end
            if #tableRows > 0 then
                local colCount = 0
                local colMax = {}
                for _, row in ipairs(tableRows) do
                    if #row > colCount then colCount = #row end
                    for c = 1, #row do
                        local cleanLen = #row[c]:gsub("[%*%`]", "")
                        colMax[c] = math.max(colMax[c] or 6, math.min(cleanLen, 32))
                    end
                end
                for rowIdx, row in ipairs(tableRows) do
                    local isHead = (rowIdx == 1)
                    local rowParts = {}
                    for c = 1, colCount do
                        local cell = row[c] or ""
                        local cleanLen = #cell:gsub("[%*%`]", "")
                        local pad = math.max(2, (colMax[c] or 8) - cleanLen + 3)
                        rowParts[#rowParts + 1] = formatInlineMarkdown(cell) .. string.rep(" ", c < colCount and pad or 0)
                    end
                    fIdx = fIdx + 1
                    local fs = acquireMdFont(bodyFrame, fIdx)
                    fs:SetFont(bodyFontPath(), isHead and 9.5 or 9.2, "")
                    if isHead then
                        fs:SetTextColor(rr, rg, rb, 1)
                    else
                        fs:SetTextColor(bR, bG, bB, 0.96)
                    end
                    fs:SetWidth(availW - 16)
                    fs:ClearAllPoints()
                    fs:SetPoint("TOPLEFT", bodyFrame, "TOPLEFT", 12, -(y + 3))
                    fs:SetText(table.concat(rowParts, "  "))
                    fs:Show()
                    local h = math.max(15, math.ceil(fs:GetStringHeight() or 15))

                    bIdx = bIdx + 1
                    local bg = acquireMdBg(bodyFrame, bIdx)
                    if isHead then
                        bg:SetColorTexture(rr * 0.22, rg * 0.20, rb * 0.16, 0.42)
                    elseif rowIdx % 2 == 0 then
                        bg:SetColorTexture(0.08, 0.09, 0.12, 0.40)
                    else
                        bg:SetColorTexture(0.05, 0.06, 0.08, 0.30)
                    end
                    bg:ClearAllPoints()
                    bg:SetPoint("TOPLEFT", bodyFrame, "TOPLEFT", 6, -y)
                    bg:SetSize(availW - 4, h + 6)
                    bg:Show()
                    y = y + h + 6
                end
                y = y + 6
            end
        else
            local h1 = trimmed:match("^#%s+(.+)$")
            local h2 = trimmed:match("^##%s+(.+)$")
            local h3 = trimmed:match("^###%s+(.+)$")
            local quote = trimmed:match("^>%s*(.+)$")
            local bullet = line:match("^%s*[%-%*]%s+(.+)$")
            local numIdx, numText = line:match("^%s*(%d+%.)%s+(.+)$")

            fIdx = fIdx + 1
            local fs = acquireMdFont(bodyFrame, fIdx)

            if h1 then
                local fPath, _, fFlags = headingFont(14)
                fs:SetFont(fPath, 14, fFlags or "OUTLINE")
                fs:SetTextColor(rr, rg, rb, 1)
                fs:SetWidth(availW - 8)
                fs:ClearAllPoints()
                fs:SetPoint("TOPLEFT", bodyFrame, "TOPLEFT", 6, -y)
                fs:SetText(formatInlineMarkdown(h1))
                fs:Show()
                local h = math.max(20, math.ceil(fs:GetStringHeight() or 20))
                y = y + h + 6
            elseif h2 then
                y = y + 4
                local fPath, _, fFlags = headingFont(12)
                fs:SetFont(fPath, 12, fFlags or "OUTLINE")
                fs:SetTextColor(rr * 1.02, rg * 1.02, rb * 1.02, 0.98)
                fs:SetWidth(availW - 8)
                fs:ClearAllPoints()
                fs:SetPoint("TOPLEFT", bodyFrame, "TOPLEFT", 6, -y)
                fs:SetText(formatInlineMarkdown(h2))
                fs:Show()
                local h = math.max(17, math.ceil(fs:GetStringHeight() or 17))
                rIdx = rIdx + 1
                local rule = acquireMdRule(bodyFrame, rIdx)
                rule:SetColorTexture(rr, rg, rb, 0.28)
                rule:ClearAllPoints()
                rule:SetPoint("TOPLEFT", bodyFrame, "TOPLEFT", 6, -(y + h + 2))
                rule:SetSize(availW - 12, 1)
                rule:Show()
                y = y + h + 8
            elseif h3 then
                y = y + 2
                fs:SetFont(bodyFontPath(), 11, "")
                fs:SetTextColor(0.95, 0.82, 0.54, 1)
                fs:SetWidth(availW - 8)
                fs:ClearAllPoints()
                fs:SetPoint("TOPLEFT", bodyFrame, "TOPLEFT", 6, -y)
                fs:SetText(formatInlineMarkdown(h3))
                fs:Show()
                local h = math.max(15, math.ceil(fs:GetStringHeight() or 15))
                y = y + h + 4
            elseif quote then
                fs:SetFont(bodyFontPath(), 9.8, "")
                fs:SetTextColor(0.84, 0.78, 0.64, 0.96)
                fs:SetWidth(availW - 26)
                fs:ClearAllPoints()
                fs:SetPoint("TOPLEFT", bodyFrame, "TOPLEFT", 18, -(y + 3))
                fs:SetText(formatInlineMarkdown(quote))
                fs:Show()
                local h = math.max(15, math.ceil(fs:GetStringHeight() or 15))
                rIdx = rIdx + 1
                local bar = acquireMdRule(bodyFrame, rIdx)
                bar:SetColorTexture(rr, rg, rb, 0.72)
                bar:ClearAllPoints()
                bar:SetPoint("TOPLEFT", bodyFrame, "TOPLEFT", 10, -(y + 2))
                bar:SetSize(2, h + 4)
                bar:Show()
                y = y + h + 8
            elseif bullet then
                local indent = line:match("^(%s*)") or ""
                local extraIndent = (#indent >= 2) and 14 or 0
                fs:SetFont(bodyFontPath(), 10, "")
                fs:SetTextColor(bR, bG, bB, 0.96)
                fs:SetWidth(availW - 22 - extraIndent)
                fs:ClearAllPoints()
                fs:SetPoint("TOPLEFT", bodyFrame, "TOPLEFT", 14 + extraIndent, -y)
                fs:SetText(hexColor(rr, rg, rb) .. "•|r  " .. formatInlineMarkdown(bullet))
                fs:Show()
                local h = math.max(15, math.ceil(fs:GetStringHeight() or 15))
                y = y + h + 4
            elseif numIdx and numText then
                fs:SetFont(bodyFontPath(), 10, "")
                fs:SetTextColor(bR, bG, bB, 0.96)
                fs:SetWidth(availW - 22)
                fs:ClearAllPoints()
                fs:SetPoint("TOPLEFT", bodyFrame, "TOPLEFT", 14, -y)
                fs:SetText(hexColor(rr, rg, rb) .. numIdx .. "|r  " .. formatInlineMarkdown(numText))
                fs:Show()
                local h = math.max(15, math.ceil(fs:GetStringHeight() or 15))
                y = y + h + 4
            else
                fs:SetFont(bodyFontPath(), 10, "")
                fs:SetTextColor(bR, bG, bB, 0.96)
                fs:SetWidth(availW - 10)
                fs:ClearAllPoints()
                fs:SetPoint("TOPLEFT", bodyFrame, "TOPLEFT", 6, -y)
                fs:SetText(formatInlineMarkdown(trimmed))
                fs:Show()
                local h = math.max(15, math.ceil(fs:GetStringHeight() or 15))
                y = y + h + 5
            end
            i = i + 1
        end
    end
    if inCode then flushCodeBlock() end

    bodyFrame:SetHeight(math.max(60, y + 12))
    pane.scroll:SetVerticalScroll(0)
    pane.scroll:Refresh()

    -- Populate bottom Related Links & Backlinks chips
    local chipItems = {}
    local seenChip = {}
    for _, dstId in ipairs(State.outgoingById[art.id] or {}) do
        if not seenChip[dstId] and State.articleById[dstId] then
            seenChip[dstId] = true
            chipItems[#chipItems + 1] = { id = dstId, dir = "out", art = State.articleById[dstId] }
        end
    end
    for _, srcId in ipairs(State.incomingById[art.id] or {}) do
        if not seenChip[srcId] and State.articleById[srcId] then
            seenChip[srcId] = true
            chipItems[#chipItems + 1] = { id = srcId, dir = "in", art = State.articleById[srcId] }
        end
    end

    if #chipItems == 0 then
        pane.linksEmpty:SetText("No linked articles.")
        pane.linksEmpty:Show()
        return
    end
    pane.linksEmpty:Hide()

    local x = 48
    local maxX = (pane.linksBar:GetWidth() or 630) - 8
    for idx, item in ipairs(chipItems) do
        local chip = UI.linkChips[idx]
        if not chip then
            chip = createFlatButton(pane.linksBar, "", 90, 20, function(self)
                if self.targetArticleId then
                    openArticleById(self.targetArticleId, false)
                end
            end, 8.5)
            UI.linkChips[idx] = chip
        end
        local prefix = item.dir == "in" and "<- " or "-> "
        local shortTitle = item.art.title
        if #shortTitle > 22 then shortTitle = shortTitle:sub(1, 20) .. ".." end
        chip.targetArticleId = item.id
        chip.tooltipTitle = item.art.title
        chip.tooltipBody = (item.dir == "in" and "Backlink from " or "Links to ") .. (item.art.folder or item.art.branch)
        chip:SetLabel(prefix .. shortTitle)
        local rawW = (chip.text.GetUnboundedStringWidth and chip.text:GetUnboundedStringWidth()) or chip.text:GetStringWidth() or 70
        local w = clamp(math.ceil(rawW + 16), 64, 156)
        if x + w > maxX then break end
        chip:SetWidth(w)
        chip:ClearAllPoints()
        chip:SetPoint("LEFT", pane.linksBar, "LEFT", x, 0)
        chip:Show()
        x = x + w + 5
    end
end

local function acquireTreeRow(parent, idx)
    local row = UI.treeRows[idx]
    if not row then
        row = CreateFrame("Button", nil, parent)
        row:SetHeight(22)
        row:EnableMouse(true)
        row:RegisterForClicks("LeftButtonUp")

        row.bg = row:CreateTexture(nil, "BACKGROUND")
        row.bg:SetAllPoints(row)
        row.bg:SetColorTexture(1, 0.80, 0.42, 0.12)
        row.bg:Hide()

        row.hi = row:CreateTexture(nil, "ARTWORK")
        row.hi:SetAllPoints(row)
        row.hi:SetColorTexture(1, 0.82, 0.46, 0.08)
        row.hi:Hide()

        row.bar = row:CreateTexture(nil, "OVERLAY")
        row.bar:SetWidth(2)
        row.bar:SetPoint("TOPLEFT", row, "TOPLEFT", 0, -2)
        row.bar:SetPoint("BOTTOMLEFT", row, "BOTTOMLEFT", 0, 2)
        local rr, rg, rb = rimRGB()
        row.bar:SetColorTexture(rr, rg, rb, 0.95)
        row.bar:Hide()

        row.glyph = createFontString(row, 9, 0.72, 0.70, 0.65, false, "CENTER")
        row.glyph:SetWidth(12)
        row.glyph:SetPoint("LEFT", row, "LEFT", 4, 0)

        row.dot = row:CreateTexture(nil, "ARTWORK")
        row.dot:SetTexture(TEX_CIRCLE)
        row.dot:SetSize(7, 7)
        row.dot:SetPoint("LEFT", row, "LEFT", 18, 0)

        row.label = createFontString(row, 9.5, nil, nil, nil, false, "LEFT")
        row.label:SetWordWrap(false)

        row.count = createFontString(row, 8.5, 0.62, 0.62, 0.60, false, "RIGHT")
        row.count:SetPoint("RIGHT", row, "RIGHT", -6, 0)

        row:SetScript("OnEnter", function(self) self.hi:Show() end)
        row:SetScript("OnLeave", function(self) self.hi:Hide() end)
        row:SetScript("OnClick", function(self)
            if self.rowKind == "branch" then
                State.collapsedBranches[self.branchId] = not State.collapsedBranches[self.branchId]
                rebuildReaderTree()
            elseif self.rowKind == "article" and self.articleId then
                openArticleById(self.articleId, false)
            elseif self.rowKind == "person" and self.personKey then
                State.selectedPersonKey = self.personKey
                selectTab("people")
            end
        end)
        UI.treeRows[idx] = row
    end
    return row
end

rebuildReaderTree = function()
    local tree = UI.readerTree
    if not tree then return end
    for _, r in ipairs(UI.treeRows) do r:Hide() end

    local needle = string.lower(trim(State.searchText or ""))
    local rowW = math.max(180, (tree.scroll:GetWidth() or 236) - 4)
    local y = 4
    local idx = 0
    local rr, rg, rb = rimRGB()
    local bR, bG, bB = bodyRGB()

    local function articleMatches(art)
        if needle == "" then return true end
        if string.find(string.lower(art.title), needle, 1, true) then return true end
        if string.find(string.lower(art.description), needle, 1, true) then return true end
        for _, tag in ipairs(art.tags) do
            if string.find(string.lower(tag), needle, 1, true) then return true end
        end
        return false
    end

    for _, br in ipairs(State.branches) do
        local matching = {}
        for _, art in ipairs(br.articles) do
            if articleMatches(art) then
                matching[#matching + 1] = art
            end
        end
        if #matching > 0 or needle == "" then
            local collapsed = (needle == "") and (State.collapsedBranches[br.id] == true)
            idx = idx + 1
            local row = acquireTreeRow(tree.body, idx)
            row:SetSize(rowW, 24)
            row:ClearAllPoints()
            row:SetPoint("TOPLEFT", tree.body, "TOPLEFT", 2, -y)
            row.rowKind = "branch"
            row.branchId = br.id
            row.articleId = nil
            row.personKey = nil
            row.bg:Hide()
            row.bar:Hide()
            row.glyph:SetText(collapsed and ">" or "v")
            row.glyph:Show()
            row.dot:SetSize(8, 8)
            row.dot:ClearAllPoints()
            row.dot:SetPoint("LEFT", row, "LEFT", 18, 0)
            row.dot:SetVertexColor(br.r, br.g, br.b, 0.95)
            row.dot:Show()
            row.label:ClearAllPoints()
            row.label:SetPoint("LEFT", row, "LEFT", 31, 0)
            row.label:SetPoint("RIGHT", row, "RIGHT", -28, 0)
            row.label:SetFont(bodyFontPath(), 9.8, "")
            row.label:SetTextColor(rr * 0.96, rg * 0.96, rb * 0.96, 1)
            row.label:SetText(br.label)
            row.count:SetText(tostring(#matching))
            row.count:Show()
            row:Show()
            y = y + 25

            if not collapsed then
                for _, art in ipairs(matching) do
                    idx = idx + 1
                    local aRow = acquireTreeRow(tree.body, idx)
                    aRow:SetSize(rowW, 22)
                    aRow:ClearAllPoints()
                    aRow:SetPoint("TOPLEFT", tree.body, "TOPLEFT", 2, -y)
                    aRow.rowKind = "article"
                    aRow.articleId = art.id
                    aRow.branchId = nil
                    aRow.personKey = nil
                    local isSelected = (State.selectedArticleId == art.id)
                    aRow.bg:SetShown(isSelected)
                    aRow.bar:SetShown(isSelected)
                    aRow.glyph:Hide()
                    aRow.dot:SetSize(5, 5)
                    aRow.dot:ClearAllPoints()
                    aRow.dot:SetPoint("LEFT", aRow, "LEFT", 20, 0)
                    aRow.dot:SetVertexColor(br.r, br.g, br.b, isSelected and 1.0 or 0.65)
                    aRow.dot:Show()
                    aRow.label:ClearAllPoints()
                    aRow.label:SetPoint("LEFT", aRow, "LEFT", 30, 0)
                    aRow.label:SetPoint("RIGHT", aRow, "RIGHT", -8, 0)
                    aRow.label:SetFont(bodyFontPath(), 9.3, "")
                    if isSelected then
                        aRow.label:SetTextColor(1.0, 0.94, 0.78, 1)
                    else
                        aRow.label:SetTextColor(bR * 0.86, bG * 0.86, bB * 0.84, 1)
                    end
                    aRow.label:SetText(art.title)
                    aRow.count:Hide()
                    aRow:Show()
                    y = y + 22
                end
            end
        end
    end

    -- People Talked To virtual branch in tree sidebar
    local allPeople = getSortedPeople(30)
    local matchedPeople = {}
    for _, item in ipairs(allPeople) do
        if needle == ""
            or string.find(string.lower(item.data.name), needle, 1, true)
            or string.find(string.lower(item.data.guild or ""), needle, 1, true)
            or string.find(string.lower(item.data.zone or ""), needle, 1, true) then
            matchedPeople[#matchedPeople + 1] = item
        end
    end

    if #matchedPeople > 0 or needle == "" then
        local pCollapsed = (needle == "") and (State.collapsedBranches["__people__"] == true)
        idx = idx + 1
        local pHead = acquireTreeRow(tree.body, idx)
        pHead:SetSize(rowW, 24)
        pHead:ClearAllPoints()
        pHead:SetPoint("TOPLEFT", tree.body, "TOPLEFT", 2, -y)
        pHead.rowKind = "branch"
        pHead.branchId = "__people__"
        pHead.articleId = nil
        pHead.personKey = nil
        pHead.bg:Hide()
        pHead.bar:Hide()
        pHead.glyph:SetText(pCollapsed and ">" or "v")
        pHead.glyph:Show()
        pHead.dot:SetSize(8, 8)
        pHead.dot:ClearAllPoints()
        pHead.dot:SetPoint("LEFT", pHead, "LEFT", 18, 0)
        pHead.dot:SetVertexColor(0.76, 0.54, 0.96, 0.95)
        pHead.dot:Show()
        pHead.label:ClearAllPoints()
        pHead.label:SetPoint("LEFT", pHead, "LEFT", 31, 0)
        pHead.label:SetPoint("RIGHT", pHead, "RIGHT", -28, 0)
        pHead.label:SetFont(bodyFontPath(), 9.8, "")
        pHead.label:SetTextColor(rr * 0.96, rg * 0.96, rb * 0.96, 1)
        pHead.label:SetText("People Talked To")
        pHead.count:SetText(tostring(#matchedPeople))
        pHead.count:Show()
        pHead:Show()
        y = y + 25

        if not pCollapsed then
            for _, item in ipairs(matchedPeople) do
                idx = idx + 1
                local pRow = acquireTreeRow(tree.body, idx)
                pRow:SetSize(rowW, 21)
                pRow:ClearAllPoints()
                pRow:SetPoint("TOPLEFT", tree.body, "TOPLEFT", 2, -y)
                pRow.rowKind = "person"
                pRow.personKey = item.key
                pRow.articleId = nil
                pRow.branchId = nil
                pRow.bg:Hide()
                pRow.bar:Hide()
                pRow.glyph:Hide()
                local cr, cg, cb = classRGB(item.data.classFile)
                pRow.dot:SetSize(6, 6)
                pRow.dot:ClearAllPoints()
                pRow.dot:SetPoint("LEFT", pRow, "LEFT", 20, 0)
                pRow.dot:SetVertexColor(cr, cg, cb, 0.95)
                pRow.dot:Show()
                pRow.label:ClearAllPoints()
                pRow.label:SetPoint("LEFT", pRow, "LEFT", 30, 0)
                pRow.label:SetPoint("RIGHT", pRow, "RIGHT", -28, 0)
                pRow.label:SetFont(bodyFontPath(), 9.2, "")
                pRow.label:SetTextColor(cr, cg, cb, 0.95)
                pRow.label:SetText(item.data.name)
                pRow.count:SetText(tostring(item.data.interactions or 0))
                pRow.count:SetShown((item.data.interactions or 0) > 0)
                pRow:Show()
                y = y + 21
            end
        end
    end

    tree.body:SetWidth(rowW)
    tree.body:SetHeight(math.max(40, y + 8))
    tree.scroll:Refresh()

    local totalPeople = #getSortedPeople()
    tree.stats:SetText(string.format("%d articles  ·  %d links  ·  %d people", #State.articles, #State.links, totalPeople))
end

-- ---------------------------------------------------------------------------
-- Tab 2: 3D Perspective Spherical Knowledge Graph + Live Action Trace
-- ---------------------------------------------------------------------------

local function createEdgePrimitive(canvas, layer, subLevel)
    if type(canvas.CreateLine) == "function" then
        local line = canvas:CreateLine(nil, layer or "ARTWORK", nil, subLevel or 0)
        if line.SetSnapToPixelGrid then
            line:SetSnapToPixelGrid(false)
            line:SetTexelSnappingBias(0)
        end
        return { kind = "line", obj = line }
    end
    local tex = canvas:CreateTexture(nil, layer or "ARTWORK", nil, subLevel or 0)
    tex:SetTexture(TEX_WHITE)
    if tex.SetSnapToPixelGrid then
        tex:SetSnapToPixelGrid(false)
        tex:SetTexelSnappingBias(0)
    end
    return { kind = "tex", obj = tex }
end

local function drawEdgePrimitive(prim, canvas, x1, y1, x2, y2, thickness, r, g, b, a, additive)
    local dx, dy = x2 - x1, y2 - y1
    if (dx * dx + dy * dy) < 0.25 or (a or 0) <= 0.004 then
        if prim and prim.obj then prim.obj:Hide() end
        return
    end
    if prim.kind == "line" then
        local line = prim.obj
        line:SetStartPoint("CENTER", canvas, x1, y1)
        line:SetEndPoint("CENTER", canvas, x2, y2)
        line:SetThickness(math.max(0.6, thickness or 1.2))
        line:SetColorTexture(r, g, b, clamp(a, 0, 1))
        if line.SetBlendMode then line:SetBlendMode(additive and "ADD" or "BLEND") end
        line:Show()
        return
    end
    -- Fallback if CreateLine is unavailable on a custom client build
    local tex = prim.obj
    tex:ClearAllPoints()
    tex:SetPoint("CENTER", canvas, "CENTER", (x1 + x2) * 0.5, (y1 + y2) * 0.5)
    tex:SetSize(math.max(thickness or 1.5, math.abs(dx)), math.max(thickness or 1.5, math.abs(dy)))
    tex:SetVertexColor(r, g, b, clamp(a * 0.35, 0, 1))
    tex:Show()
end

local function hideEdgePrimitive(prim)
    if prim and prim.obj then prim.obj:Hide() end
end

Graph._OP_ACCENTS = {
    cyan   = { 0.40, 0.91, 0.98 }, -- search / read / lore / recall
    violet = { 0.77, 0.71, 0.99 }, -- tool / skill / action
    amber  = { 0.98, 0.75, 0.14 }, -- speaking / pending / turn
    mint   = { 0.43, 0.91, 0.72 }, -- done / result / reply
    rose   = { 0.98, 0.44, 0.52 }, -- error / failed
}

-- 3D Glass Shell great circles (1 equatorial + 2 tilted meridians)
do
    local a1, t1 = 0.48, 0.34
    local a2, t2 = 0.48 + math.pi * 0.5, -0.34
    Graph._SHELL_RINGS = {
        {
            ux = 1, uy = 0, uz = 0,
            vx = 0, vy = 0, vz = 1,
            weight = 1.00,
        },
        {
            ux = math.cos(a1), uy = 0, uz = math.sin(a1),
            vx = -math.sin(a1) * math.sin(t1), vy = math.cos(t1), vz = math.cos(a1) * math.sin(t1),
            weight = 0.78,
        },
        {
            ux = math.cos(a2), uy = 0, uz = math.sin(a2),
            vx = -math.sin(a2) * math.sin(t2), vy = math.cos(t2), vz = math.cos(a2) * math.sin(t2),
            weight = 0.78,
        },
    }
end

function Graph._normKey(raw)
    if type(raw) ~= "string" then
        raw = tostring(raw or "")
    end
    local s = string.lower(trim(raw))
    if s == "" then return "" end
    if s:sub(1, 2) == "[[" and s:sub(-2) == "]]" then
        s = trim(s:sub(3, -3))
    end
    s = s:gsub("\\", "/")
    s = s:gsub("^/+", "")
    if s:sub(-3) == ".md" then
        s = s:sub(1, -4)
    end
    return trim(s)
end

function Graph._putAlias(key, nodeId, overwrite)
    if not key or key == "" or not nodeId then return end
    if overwrite or not Graph.aliasToId[key] then
        Graph.aliasToId[key] = nodeId
    end
end

function Graph._registerNodeAliases(node, allowSearchable)
    if not node or not node.id then return end
    local id = node.id
    local idNorm = Graph._normKey(id)
    Graph._putAlias(idNorm, id, true)

    local function addCand(raw, overwrite)
        local k = Graph._normKey(raw)
        if k == "" then return end
        Graph._putAlias(k, id, overwrite)
        local spaced = k:gsub("[_%-]+", " ")
        if spaced ~= k then Graph._putAlias(spaced, id, false) end
        local slash = k:match("([^/]+)$")
        if slash and slash ~= k then
            Graph._putAlias(slash, id, false)
            local slashSp = slash:gsub("[_%-]+", " ")
            if slashSp ~= slash then Graph._putAlias(slashSp, id, false) end
        end
        local colon = k:match(":(.+)$")
        if colon and colon ~= k then
            Graph._putAlias(colon, id, false)
            local colonSp = colon:gsub("[_%-]+", " ")
            if colonSp ~= colon then Graph._putAlias(colonSp, id, false) end
        end
    end

    if node.ref and node.ref ~= "" then addCand(node.ref, false) end
    if node.label and node.label ~= "" then addCand(node.label, false) end
    if node.title and node.title ~= "" and node.title ~= node.label then addCand(node.title, false) end
    if node.skillId and node.skillId ~= "" then
        addCand(node.skillId, false)
        addCand("skill:" .. node.skillId, true)
    end
    if node.personKey and node.personKey ~= "" then
        addCand(node.personKey, false)
        addCand("person:" .. node.personKey, true)
    end
    if type(node.aliases) == "table" then
        for _, al in ipairs(node.aliases) do
            if type(al) == "string" and al ~= "" then
                addCand(al, false)
            end
        end
    end

    if allowSearchable then
        local seenLocal = {}
        local function addSearch(raw)
            local k = Graph._normKey(raw)
            if #k < 4 or seenLocal[k] then return end
            seenLocal[k] = true
            Graph.searchableAliases[#Graph.searchableAliases + 1] = { key = k, id = id }
            local tail = k:match("([^/:]+)$")
            if tail and #tail >= 4 and not seenLocal[tail] then
                seenLocal[tail] = true
                Graph.searchableAliases[#Graph.searchableAliases + 1] = { key = tail, id = id }
            end
        end
        addSearch(id)
        if node.label then addSearch(node.label) end
        if node.title then addSearch(node.title) end
        if node.skillId then addSearch(node.skillId) end
        if node.personKey then addSearch(node.personKey) end
        if type(node.aliases) == "table" then
            for _, al in ipairs(node.aliases) do
                if type(al) == "string" then addSearch(al) end
            end
        end
    end
end

function Graph._resolveNode(raw)
    if not raw then return nil end
    local s = trim(tostring(raw))
    if s == "" then return nil end
    local direct = Graph.nodeById[s]
    if direct then return direct end
    local k = Graph._normKey(s)
    if k == "" then return nil end
    local mapped = Graph.aliasToId[k]
    if mapped and Graph.nodeById[mapped] then return Graph.nodeById[mapped] end
    local prefixed = Graph.aliasToId["skill:" .. k]
        or Graph.aliasToId["person:" .. k]
        or Graph.aliasToId["branch:" .. k]
    if prefixed and Graph.nodeById[prefixed] then return Graph.nodeById[prefixed] end
    local sp = k:gsub("[_%-]+", " ")
    mapped = Graph.aliasToId[sp]
    if mapped and Graph.nodeById[mapped] then return Graph.nodeById[mapped] end
    local tail = k:match("([^/]+)$")
    if tail and tail ~= k then
        mapped = Graph.aliasToId[tail] or Graph.aliasToId[tail:gsub("[_%-]+", " ")]
        if mapped and Graph.nodeById[mapped] then return Graph.nodeById[mapped] end
    end
    return nil
end

function Graph._getOpAccent(rawKind, rawState)
    local acc = Graph._OP_ACCENTS
    local s = string.lower(trim(tostring(rawState or "")))
    local k = string.lower(trim(tostring(rawKind or "")))
    if s == "error" or s == "failed" or k == "error" or k == "failed" then
        return acc.rose[1], acc.rose[2], acc.rose[3]
    end
    if k == "tool" or k == "skill" or k == "action" or k == "think" then
        return acc.violet[1], acc.violet[2], acc.violet[3]
    end
    if k == "search" or k == "lookup" or k == "read" or k == "lore"
        or k == "knowledge" or k == "recall" or k == "memory" or k == "packet" then
        return acc.cyan[1], acc.cyan[2], acc.cyan[3]
    end
    if k == "speaking" or k == "pending" or k == "listening" or k == "turn" or k == "context"
        or s == "pending" then
        return acc.amber[1], acc.amber[2], acc.amber[3]
    end
    if k == "done" or k == "result" or k == "completed" or k == "reply"
        or k == "outcome" or k == "speech" or k == "write"
        or s == "done" or s == "completed" or s == "returned" then
        return acc.mint[1], acc.mint[2], acc.mint[3]
    end
    return acc.cyan[1], acc.cyan[2], acc.cyan[3]
end

function Graph._resolveStepNodes(st)
    local found = {}
    local seen = {}
    local function push(node)
        if node and node.id ~= "__core__" and not seen[node.id] then
            seen[node.id] = true
            found[#found + 1] = node
        end
    end

    if type(st.refs) == "table" then
        for _, ref in ipairs(st.refs) do
            push(Graph._resolveNode(ref))
        end
    end
    if st.skill and st.skill ~= "" then
        push(Graph._resolveNode("skill:" .. st.skill) or Graph._resolveNode(st.skill))
    end

    local titleTxt = trim(tostring((st.title and st.title ~= "" and st.title) or st.label or ""))
    if titleTxt ~= "" then
        push(Graph._resolveNode(titleTxt))
        local headTok = titleTxt:match("^([%w%._%-%/:]+)")
        if headTok and #headTok >= 3 then
            push(Graph._resolveNode(headTok))
        end
        if #found == 0 then
            local lowTitle = string.lower(titleTxt)
            local hits = 0
            for _, entry in ipairs(Graph.searchableAliases) do
                if string.find(lowTitle, entry.key, 1, true) then
                    push(Graph.nodeById[entry.id])
                    hits = hits + 1
                    if hits >= 3 then break end
                end
            end
        end
    end

    if #found == 0 then
        local k = string.lower(trim(tostring(st.kind or "")))
        if k == "tool" or k == "action" or k == "skill" then
            push(Graph._resolveNode("branch:skills"))
        elseif k == "knowledge" or k == "recall" or k == "read" or k == "lore" or k == "packet" then
            push(Graph._resolveNode("branch:lore") or Graph._resolveNode("branch:agent") or Graph._resolveNode("branch:identity"))
        elseif k == "memory" then
            push(Graph._resolveNode("branch:journal") or Graph._resolveNode("branch:people"))
        elseif k == "search" or k == "lookup" then
            push(Graph._resolveNode("branch:world") or Graph._resolveNode("branch:guides"))
        end
    end
    return found
end

function Graph._syncCameraTrig()
    local yaw = Graph.yaw or 0.45
    local pitch = Graph.pitch or 0.28
    Graph.cosYaw = math.cos(yaw)
    Graph.sinYaw = math.sin(yaw)
    Graph.cosPitch = math.cos(pitch)
    Graph.sinPitch = math.sin(pitch)
end

function Graph._project3D(nx, ny, nz, cx, cy, scalePx)
    local x1 = nx * Graph.cosYaw + nz * Graph.sinYaw
    local z1 = -nx * Graph.sinYaw + nz * Graph.cosYaw
    local yRot = ny * Graph.cosPitch - z1 * Graph.sinPitch
    local zRot = ny * Graph.sinPitch + z1 * Graph.cosPitch
    local camDist = Graph.dolly or 2.65
    local persp = camDist / math.max(0.45, camDist - zRot)
    local sx = cx + x1 * scalePx * persp
    local sy = cy + yRot * scalePx * persp
    local depthFactor = math.exp(-math.max(0, -zRot + 0.35) * 0.95)
    return sx, sy, zRot, persp, depthFactor
end

function Graph._unitVec(x, y, z)
    local len = math.sqrt(x * x + y * y + z * z)
    if len < 1e-6 then return 0, 1, 0 end
    return x / len, y / len, z / len
end

function Graph._tangentBasis(ux, uy, uz)
    local rx, ry, rz = 0, 1, 0
    if math.abs(uy) > 0.88 then rx, ry, rz = 1, 0, 0 end
    -- t1 = normalize(cross(ref, u))
    local t1x = ry * uz - rz * uy
    local t1y = rz * ux - rx * uz
    local t1z = rx * uy - ry * ux
    t1x, t1y, t1z = Graph._unitVec(t1x, t1y, t1z)
    -- t2 = cross(u, t1)
    local t2x = uy * t1z - uz * t1y
    local t2y = uz * t1x - ux * t1z
    local t2z = ux * t1y - uy * t1x
    return t1x, t1y, t1z, t2x, t2y, t2z
end

function Graph._acquirePoolLine(pool, idx, canvas, layer, subLevel)
    local prim = pool[idx]
    if not prim then
        prim = createEdgePrimitive(canvas, layer, subLevel)
        pool[idx] = prim
    end
    return prim
end

function Graph._drawCrossArc3D(canvas, lineIdx, a, b, cx, cy, scalePx, r, g, bCol, baseAlpha, thick, addMode)
    local ax, ay, az = a.x or 0, a.y or 0, a.z or 0
    local bx, by, bz = b.x or 0, b.y or 0, b.z or 0
    local mx, my, mz = ax + bx, ay + by, az + bz
    local mLen = math.sqrt(mx * mx + my * my + mz * mz)
    local ux, uy, uz
    if mLen < 0.08 then
        -- Antipodal fallback: arch smoothly orthogonal to endpoint axis
        local rx, ry, rz = 0, 1, 0
        if math.abs(ay) > 0.85 then rx, ry, rz = 1, 0, 0 end
        ux, uy, uz = Graph._unitVec(ay * rz - az * ry, az * rx - ax * rz, ax * ry - ay * rx)
    else
        ux, uy, uz = mx / mLen, my / mLen, mz / mLen
    end

    -- Control apex pushed radially outward to r = 1.08 around the glass shell
    local arcR = 1.08
    local cx3, cy3, cz3 = ux * arcR, uy * arcR, uz * arcR
    -- Two smooth interior points along the outer spherical arch (3 segments total)
    local p1x, p1y, p1z = Graph._unitVec(ax * 0.52 + cx3 * 0.48, ay * 0.52 + cy3 * 0.48, az * 0.52 + cz3 * 0.48)
    local p2x, p2y, p2z = Graph._unitVec(bx * 0.52 + cx3 * 0.48, by * 0.52 + cy3 * 0.48, bz * 0.52 + cz3 * 0.48)
    p1x, p1y, p1z = p1x * arcR, p1y * arcR, p1z * arcR
    p2x, p2y, p2z = p2x * arcR, p2y * arcR, p2z * arcR

    local sx0, sy0, _, _, d0 = Graph._project3D(ax, ay, az, cx, cy, scalePx)
    local sx1, sy1, _, _, d1 = Graph._project3D(p1x, p1y, p1z, cx, cy, scalePx)
    local sx2, sy2, _, _, d2 = Graph._project3D(p2x, p2y, p2z, cx, cy, scalePx)
    local sx3, sy3, _, _, d3 = Graph._project3D(bx, by, bz, cx, cy, scalePx)

    lineIdx = lineIdx + 1
    drawEdgePrimitive(
        Graph._acquirePoolLine(Graph.crossLines, lineIdx, canvas, "ARTWORK", 0),
        canvas, sx0, sy0, sx1, sy1, thick, r, g, bCol, baseAlpha * ((d0 + d1) * 0.5), addMode
    )
    lineIdx = lineIdx + 1
    drawEdgePrimitive(
        Graph._acquirePoolLine(Graph.crossLines, lineIdx, canvas, "ARTWORK", 0),
        canvas, sx1, sy1, sx2, sy2, thick, r, g, bCol, baseAlpha * ((d1 + d2) * 0.5), addMode
    )
    lineIdx = lineIdx + 1
    drawEdgePrimitive(
        Graph._acquirePoolLine(Graph.crossLines, lineIdx, canvas, "ARTWORK", 0),
        canvas, sx2, sy2, sx3, sy3, thick, r, g, bCol, baseAlpha * ((d2 + d3) * 0.5), addMode
    )
    return lineIdx
end

rebuildGraphModel = function()
    Graph.nodes = {}
    Graph.nodeById = {}
    Graph.aliasToId = {}
    Graph.searchableAliases = {}
    Graph.edges = {}
    Graph.projCache = {}
    Graph.dirtyLayout = false
    Graph.dirtyTransform = true

    local compName = (State.feed and (State.feed.companionName or State.feed.companion))
        or safeStr(pcall1(_G.UnitName, "player"))
        or "Companion"
    local topPeople = getSortedPeople(10)
    local peopleStore = getPeopleStore()
    local goldenAngle = math.pi * (3 - math.sqrt(5))
    local seenEdge = {}

    local function pushEdge(fromId, toId, kind, er, eg, eb)
        if not fromId or not toId or fromId == toId then return end
        local a, b = fromId, toId
        local canon = (a < b) and (a .. "|" .. b .. "|" .. kind) or (b .. "|" .. a .. "|" .. kind)
        if seenEdge[canon] then return end
        seenEdge[canon] = true
        Graph.edges[#Graph.edges + 1] = {
            from = fromId,
            to = toId,
            kind = kind,
            isCoreSpoke = (fromId == "__core__" or toId == "__core__"),
            r = er or 0.56,
            g = eg or 0.72,
            b = eb or 0.92,
        }
    end

    local feedGraph = State.feed
        and type(State.feed.graph) == "table"
        and type(State.feed.graph.nodes) == "table"
        and #State.feed.graph.nodes > 0
        and State.feed.graph
        or nil

    if feedGraph then
        -- Exact 3D spherical layout exported by feed.graph
        local fallbackIdx = 0
        for _, raw in ipairs(feedGraph.nodes) do
            if type(raw) == "table" then
                local id = trim(tostring(raw.id or ""))
                if id ~= "" and not Graph.nodeById[id] then
                    local kind = string.lower(trim(tostring(raw.kind or "article")))
                    local depth = tonumber(raw.depth)
                    if depth == nil then
                        depth = (kind == "core" or id == "__core__") and 0 or (kind == "branch" and 1 or 2)
                    end
                    local branch = trim(tostring(raw.branch or (depth == 0 and "core" or "general")))
                    local nx = safeNum(raw.x) or 0
                    local ny = safeNum(raw.y) or 0
                    local nz = safeNum(raw.z) or 0
                    if depth > 0 and (nx * nx + ny * ny + nz * nz) < 1e-6 then
                        fallbackIdx = fallbackIdx + 1
                        local fy = 1 - ((fallbackIdx % 19) + 0.5) / 19 * 2
                        local fr = math.sqrt(math.max(0, 1 - fy * fy))
                        local fa = fallbackIdx * goldenAngle
                        local shell = (depth == 1) and 0.56 or 0.94
                        nx, ny, nz = math.cos(fa) * fr * shell, fy * shell, math.sin(fa) * fr * shell
                    end

                    local brRec = State.branchById[branch]
                    local rawCol = type(raw.color) == "table" and raw.color or nil
                    local nr = clamp(safeNum(raw.r) or (rawCol and safeNum(rawCol[1])) or (brRec and brRec.r) or 0.72, 0, 1)
                    local ng = clamp(safeNum(raw.g) or (rawCol and safeNum(rawCol[2])) or (brRec and brRec.g) or 0.78, 0, 1)
                    local nb = clamp(safeNum(raw.b) or (rawCol and safeNum(rawCol[3])) or (brRec and brRec.b) or 0.94, 0, 1)
                    local rad = clamp(
                        safeNum(raw.radius) or (depth == 0 and 1.0 or depth == 1 and 0.74 or 0.44),
                        0.30, 1.25
                    )
                    local parentId = trim(tostring(raw.parent or ""))
                    if parentId == "" then
                        parentId = (depth == 1) and "__core__" or nil
                    end

                    local label = trim(tostring(raw.label or id))
                    local title = label
                    local branchLabel = brRec and brRec.label or branch
                    local desc = trim(tostring(raw.description or ""))
                    local ref, personKey, skillId

                    if kind == "core" or id == "__core__" then
                        id = "__core__"
                        kind = "core"
                        depth = 0
                        parentId = nil
                        label = string.upper(label ~= "" and label or compName)
                        title = compName .. " Core"
                        branchLabel = "Companion"
                        if desc == "" then
                            desc = "Central companion identity, memory router, and live tool orchestrator."
                        end
                    elseif kind == "branch" then
                        branchLabel = "Branch Hub"
                        if desc == "" then
                            if brRec then
                                desc = string.format("%d knowledge note%s in this branch.", #brRec.articles, #brRec.articles == 1 and "" or "s")
                            elseif branch == "skills" or id == "branch:skills" then
                                desc = "Equipped companion tools and live capabilities."
                            else
                                desc = "Knowledge constellation branch hub."
                            end
                        end
                    elseif kind == "article" then
                        local art = State.articleById[id]
                        if not art and type(raw.aliases) == "table" then
                            for _, al in ipairs(raw.aliases) do
                                if type(al) == "string" and State.articleById[al] then
                                    art = State.articleById[al]
                                    break
                                end
                            end
                        end
                        if art then
                            ref = art.ref
                            title = art.title ~= "" and art.title or label
                            if desc == "" then
                                desc = art.description ~= "" and art.description or art.folder
                            end
                        end
                    elseif kind == "person" then
                        personKey = (id:sub(1, 7) == "person:") and string.lower(trim(id:sub(8))) or string.lower(trim(label))
                        local pEntry = peopleStore[personKey]
                        if pEntry then
                            title = pEntry.name or label
                            branchLabel = "Person · " .. (STANCE_META[pEntry.stance or "unknown"] or STANCE_META.unknown).label
                            if desc == "" then
                                desc = (pEntry.summary and pEntry.summary ~= "" and pEntry.summary)
                                    or ((pEntry.zone or "Azeroth") .. " · " .. tostring(pEntry.interactions or 0) .. " msgs")
                            end
                        else
                            branchLabel = "Person"
                        end
                    elseif kind == "skill" then
                        skillId = (id:sub(1, 6) == "skill:") and trim(id:sub(7)) or id
                        branchLabel = "Equipped Skill"
                        if desc == "" then
                            desc = "Equipped companion capability (" .. skillId .. ")."
                        end
                    end

                    local node = {
                        id = id,
                        ref = ref,
                        personKey = personKey,
                        skillId = skillId,
                        kind = kind,
                        depth = depth,
                        label = label,
                        title = title,
                        branch = branch,
                        branchLabel = branchLabel,
                        description = desc,
                        x = nx, y = ny, z = nz,
                        radius = rad,
                        r = nr, g = ng, b = nb,
                        parentId = parentId,
                        aliases = type(raw.aliases) == "table" and raw.aliases or {},
                    }
                    Graph.nodes[#Graph.nodes + 1] = node
                    Graph.nodeById[id] = node
                    if ref and ref ~= id and not Graph.nodeById[ref] then
                        Graph.nodeById[ref] = node
                    end
                end
            end
        end

        -- Guarantee core node exists
        if not Graph.nodeById["__core__"] then
            local core = {
                id = "__core__",
                kind = "core",
                depth = 0,
                label = string.upper(compName),
                title = compName .. " Core",
                branch = "core",
                branchLabel = "Companion",
                description = "Central companion identity, memory router, and live tool orchestrator.",
                x = 0, y = 0, z = 0,
                radius = 1.0,
                r = 0.78, g = 0.95, b = 1.00,
                parentId = nil,
                aliases = { compName, "core", "__core__" },
            }
            table.insert(Graph.nodes, 1, core)
            Graph.nodeById["__core__"] = core
        end

        -- Append any live talked-to players not yet present in feed.graph
        local peopleHub = Graph.nodeById["branch:people"]
        if peopleHub then
            local ux, uy, uz = Graph._unitVec(peopleHub.x, peopleHub.y, peopleHub.z)
            local t1x, t1y, t1z, t2x, t2y, t2z = Graph._tangentBasis(ux, uy, uz)
            local extraIdx = 0
            for _, pItem in ipairs(topPeople) do
                local pNodeId = "person:" .. pItem.key
                if not Graph.nodeById[pNodeId] then
                    extraIdx = extraIdx + 1
                    local ang = (extraIdx + 3) * goldenAngle
                    local cone = 0.24 + 0.04 * (extraIdx % 4)
                    local dirX = ux * math.cos(cone) + (t1x * math.cos(ang) + t2x * math.sin(ang)) * math.sin(cone)
                    local dirY = uy * math.cos(cone) + (t1y * math.cos(ang) + t2y * math.sin(ang)) * math.sin(cone)
                    local dirZ = uz * math.cos(cone) + (t1z * math.cos(ang) + t2z * math.sin(ang)) * math.sin(cone)
                    local cr, cg, cb = classRGB(pItem.data.classFile)
                    local pNode = {
                        id = pNodeId,
                        personKey = pItem.key,
                        kind = "person",
                        depth = 2,
                        label = pItem.data.name,
                        title = pItem.data.name,
                        branch = "people",
                        branchLabel = "Person · " .. (STANCE_META[pItem.data.stance or "unknown"] or STANCE_META.unknown).label,
                        description = (pItem.data.summary ~= "" and pItem.data.summary)
                            or ((pItem.data.zone or "Azeroth") .. " · " .. tostring(pItem.data.interactions or 0) .. " msgs"),
                        x = dirX * 0.95, y = dirY * 0.95, z = dirZ * 0.95,
                        radius = 0.44,
                        r = cr, g = cg, b = cb,
                        parentId = peopleHub.id,
                        aliases = { pItem.data.name, pItem.key, pNodeId },
                    }
                    Graph.nodes[#Graph.nodes + 1] = pNode
                    Graph.nodeById[pNodeId] = pNode
                    pushEdge(peopleHub.id, pNodeId, "taxonomy", cr, cg, cb)
                end
            end
        end

        -- Ingest exported edges
        if type(feedGraph.edges) == "table" then
            for _, rawEdge in ipairs(feedGraph.edges) do
                if type(rawEdge) == "table" then
                    local aId = trim(tostring(rawEdge.a or rawEdge.from or ""))
                    local bId = trim(tostring(rawEdge.b or rawEdge.to or ""))
                    local na = Graph.nodeById[aId]
                    local nb = Graph.nodeById[bId]
                    if na and nb then
                        local rawKind = string.lower(trim(tostring(rawEdge.kind or "taxonomy")))
                        local eKind = (rawKind == "cross" or rawKind == "link" or rawKind == "reference") and "cross" or "taxonomy"
                        if eKind == "taxonomy" then
                            if na.depth < nb.depth and not nb.parentId then
                                nb.parentId = na.id
                            elseif nb.depth < na.depth and not na.parentId then
                                na.parentId = nb.id
                            end
                            local child = (na.depth >= nb.depth) and na or nb
                            pushEdge(na.id, nb.id, "taxonomy", child.r, child.g, child.b)
                        else
                            pushEdge(
                                na.id, nb.id, "cross",
                                (na.r + nb.r) * 0.38 + 0.24 * 0.46,
                                (na.g + nb.g) * 0.38 + 0.24 * 0.72,
                                (na.b + nb.b) * 0.38 + 0.24 * 0.94
                            )
                        end
                    end
                end
            end
        end

        -- Ensure every non-core node with parentId has its taxonomy edge
        for _, node in ipairs(Graph.nodes) do
            if node.parentId and Graph.nodeById[node.parentId] then
                pushEdge(node.parentId, node.id, "taxonomy", node.r, node.g, node.b)
            end
        end
    else
        -- Graceful fallback: deterministic 3D Fibonacci spherical layout
        local core = {
            id = "__core__",
            kind = "core",
            depth = 0,
            label = string.upper(compName),
            title = compName .. " Core",
            branch = "core",
            branchLabel = "Companion",
            description = "Central companion identity, memory router, and live tool orchestrator.",
            x = 0, y = 0, z = 0,
            radius = 1.0,
            r = 0.78, g = 0.95, b = 1.00,
            parentId = nil,
            aliases = { compName, "core", "__core__" },
        }
        Graph.nodes[#Graph.nodes + 1] = core
        Graph.nodeById[core.id] = core

        -- Build ordered branch specs + synthetic Skills branch
        local branchSpecs = {}
        local hasSkillsBranch = false
        for _, br in ipairs(State.branches) do
            if br.id == "skills" then hasSkillsBranch = true end
            branchSpecs[#branchSpecs + 1] = {
                id = br.id,
                label = br.label,
                r = br.r, g = br.g, b = br.b,
                articles = br.articles,
                isSkills = (br.id == "skills"),
            }
        end

        local rawSkills = (State.feed and type(State.feed.skills) == "table" and #State.feed.skills > 0)
            and State.feed.skills
            or DEFAULT_SKILLS
        if not hasSkillsBranch and #rawSkills > 0 then
            branchSpecs[#branchSpecs + 1] = {
                id = "skills",
                label = "Skills & Tools",
                r = 0.77, g = 0.71, b = 0.99,
                articles = {},
                isSkills = true,
            }
        end

        local peopleBranchId = State.branchById["people"] and "people" or nil
        if not peopleBranchId and #State.branches > 0 then
            peopleBranchId = State.branches[#State.branches].id
        end

        local numBranches = math.max(1, #branchSpecs)
        local hubShellR = 0.56

        for bIdx, br in ipairs(branchSpecs) do
            local fy = (1 - ((bIdx - 0.5) / numBranches) * 2) * 0.84
            local fr = math.sqrt(math.max(0, 1 - fy * fy))
            local theta = (bIdx - 1) * goldenAngle + 0.35
            local ux, uy, uz = math.cos(theta) * fr, fy, math.sin(theta) * fr
            local hubId = "branch:" .. br.id

            local children = {}
            for _, art in ipairs(br.articles or {}) do
                children[#children + 1] = {
                    kind = "article",
                    id = art.id,
                    ref = art.ref,
                    label = art.title,
                    title = art.title,
                    branch = br.id,
                    branchLabel = br.label,
                    description = art.description ~= "" and art.description or art.folder,
                    radius = 0.48,
                    r = br.r, g = br.g, b = br.b,
                    aliases = { art.id, art.ref, art.title },
                }
            end

            if br.isSkills then
                for _, sk in ipairs(rawSkills) do
                    local skId, skLabel
                    if type(sk) == "table" then
                        skId = trim(tostring(sk.id or sk.name or ""))
                        skLabel = trim(tostring(sk.label or sk.title or skId))
                    else
                        skId = trim(tostring(sk or ""))
                        skLabel = skId
                    end
                    if skId ~= "" then
                        local nodeId = "skill:" .. skId
                        children[#children + 1] = {
                            kind = "skill",
                            id = nodeId,
                            skillId = skId,
                            label = skLabel,
                            title = skLabel,
                            branch = br.id,
                            branchLabel = "Equipped Skill",
                            description = "Equipped companion capability (" .. skId .. ").",
                            radius = 0.45,
                            r = 0.77, g = 0.71, b = 0.99,
                            aliases = { skId, skLabel, nodeId },
                        }
                    end
                end
            end

            if br.id == peopleBranchId then
                for _, pItem in ipairs(topPeople) do
                    local cr, cg, cb = classRGB(pItem.data.classFile)
                    local pNodeId = "person:" .. pItem.key
                    children[#children + 1] = {
                        kind = "person",
                        id = pNodeId,
                        personKey = pItem.key,
                        label = pItem.data.name,
                        title = pItem.data.name,
                        branch = br.id,
                        branchLabel = "Person · " .. (STANCE_META[pItem.data.stance or "unknown"] or STANCE_META.unknown).label,
                        description = pItem.data.summary ~= "" and pItem.data.summary
                            or ((pItem.data.zone or "Azeroth") .. " · " .. tostring(pItem.data.interactions or 0) .. " msgs"),
                        radius = 0.44,
                        r = cr, g = cg, b = cb,
                        aliases = { pItem.data.name, pItem.key, pNodeId },
                    }
                end
            end

            local hub = {
                id = hubId,
                kind = "branch",
                depth = 1,
                branchId = br.id,
                label = br.label,
                title = br.label,
                branch = br.id,
                branchLabel = "Branch Hub",
                description = br.isSkills
                    and string.format("%d equipped companion skill%s.", #children, #children == 1 and "" or "s")
                    or string.format("%d knowledge item%s in this branch.", #children, #children == 1 and "" or "s"),
                x = ux * hubShellR,
                y = uy * hubShellR,
                z = uz * hubShellR,
                radius = 0.74,
                r = br.r, g = br.g, b = br.b,
                parentId = "__core__",
                aliases = { hubId, br.id, br.label },
            }
            Graph.nodes[#Graph.nodes + 1] = hub
            Graph.nodeById[hubId] = hub
            pushEdge("__core__", hubId, "taxonomy", br.r, br.g, br.b)

            local count = #children
            local t1x, t1y, t1z, t2x, t2y, t2z = Graph._tangentBasis(ux, uy, uz)
            local coneMax = clamp(0.24 + math.sqrt(math.max(1, count)) * 0.085, 0.24, 0.50)
            for cIdx, child in ipairs(children) do
                if not Graph.nodeById[child.id] then
                    local frac = (count == 1) and 0.18 or math.sqrt((cIdx - 0.5) / count)
                    local ang = (cIdx - 1) * goldenAngle + bIdx * 0.7
                    local cone = frac * coneMax
                    local sc = math.sin(cone)
                    local cc = math.cos(cone)
                    local tx = t1x * math.cos(ang) + t2x * math.sin(ang)
                    local ty = t1y * math.cos(ang) + t2y * math.sin(ang)
                    local tz = t1z * math.cos(ang) + t2z * math.sin(ang)
                    local dx, dy, dz = Graph._unitVec(ux * cc + tx * sc, uy * cc + ty * sc, uz * cc + tz * sc)
                    local leafR = 0.90 + 0.08 * ((cIdx % 3) / 2)

                    local node = {
                        id = child.id,
                        ref = child.ref,
                        personKey = child.personKey,
                        skillId = child.skillId,
                        kind = child.kind,
                        depth = 2,
                        label = child.label,
                        title = child.title,
                        branch = child.branch,
                        branchLabel = child.branchLabel,
                        description = child.description,
                        x = dx * leafR,
                        y = dy * leafR,
                        z = dz * leafR,
                        radius = child.radius or 0.45,
                        r = child.r, g = child.g, b = child.b,
                        parentId = hubId,
                        aliases = child.aliases or {},
                    }
                    Graph.nodes[#Graph.nodes + 1] = node
                    Graph.nodeById[node.id] = node
                    if node.ref and node.ref ~= node.id and not Graph.nodeById[node.ref] then
                        Graph.nodeById[node.ref] = node
                    end
                    pushEdge(hubId, node.id, "taxonomy", node.r, node.g, node.b)
                end
            end
        end

        -- Cross-link threads between articles
        for _, lnk in ipairs(State.links) do
            local s = Graph.nodeById[lnk.source]
            local t = Graph.nodeById[lnk.target]
            if s and t then
                pushEdge(
                    s.id, t.id, "cross",
                    (s.r + t.r) * 0.38 + 0.24 * 0.46,
                    (s.g + t.g) * 0.38 + 0.24 * 0.72,
                    (s.b + t.b) * 0.38 + 0.24 * 0.94
                )
            end
        end
    end

    -- Build Graph.aliasToId (leaves & core first so specific nodes take priority over broad branch labels)
    for _, node in ipairs(Graph.nodes) do
        if node.kind ~= "branch" then
            Graph._registerNodeAliases(node, node.kind ~= "core")
        end
    end
    for _, node in ipairs(Graph.nodes) do
        if node.kind == "branch" then
            Graph._registerNodeAliases(node, false)
        end
    end
    table.sort(Graph.searchableAliases, function(a, b)
        return #a.key > #b.key
    end)

    if not Graph.nodeById[Graph.selectedId] then
        Graph.selectedId = "__core__"
    end
end

local function updateGraphInspector()
    local card = UI.graphInspector
    if not card then return end
    local node = Graph.nodeById[Graph.selectedId or "__core__"] or Graph.nodeById["__core__"]
    if not node then
        card:Hide()
        return
    end
    card:Show()
    card.title:SetText(node.title or node.label or "")
    card.title:SetTextColor(node.r or 0.90, node.g or 0.68, node.b or 0.38, 1)
    card.meta:SetText(string.upper(node.branchLabel or node.kind or ""))
    card.desc:SetText(node.description or "")

    local linkCount = 0
    for _, edge in ipairs(Graph.edges) do
        if edge.from == node.id or edge.to == node.id then
            linkCount = linkCount + 1
        end
    end
    card.links:SetText(string.format("%d connection%s", linkCount, linkCount == 1 and "" or "s"))

    if node.kind == "article" then
        card.actionBtn:SetLabel("Open Article")
        card.actionBtn:Show()
    elseif node.kind == "person" then
        card.actionBtn:SetLabel("View Person")
        card.actionBtn:Show()
    elseif node.kind == "core" or node.kind == "skill" then
        card.actionBtn:SetLabel("Open Subagent")
        card.actionBtn:Show()
    else
        card.actionBtn:Hide()
    end
end

function Reader._stepKindStyle(rawKind, isError)
    local k = string.lower(trim(tostring(rawKind or "step")))
    if isError then
        return string.upper(k ~= "" and k or "ERROR"), 0.96, 0.34, 0.34
    end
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
    return string.upper(k ~= "" and k or "STEP"), 0.56, 0.78, 0.96
end

refreshGraphTraceOverlay = function()
    local drawer = UI.graphTrace
    if not drawer then return end
    drawer:SetShown(Graph.showTrace)
    if not Graph.showTrace then return end

    local stateKey, stateLabel, stateCol = computeEffectiveVisualState()
    local act = State.activity
    if stateKey == "thinking" or stateKey == "tool" or stateKey == "speaking" or stateKey == "listening" then
        drawer.badge:SetText("[LIVE]")
        drawer.badge:SetTextColor(stateCol[1], stateCol[2], stateCol[3], 1)
    elseif act.status == "completed" then
        drawer.badge:SetText("[DONE]")
        drawer.badge:SetTextColor(0.32, 0.88, 0.54, 1)
    else
        drawer.badge:SetText("[" .. stateLabel .. "]")
        drawer.badge:SetTextColor(stateCol[1], stateCol[2], stateCol[3], 0.9)
    end

    local promptText = act.prompt ~= "" and act.prompt or "Awaiting live companion turn... Click Animate to preview."
    drawer.prompt:SetText(promptText)

    for _, row in ipairs(UI.traceRows) do row:Hide() end
    local steps = act.steps or {}
    local y = 4
    local rowW = math.max(180, (drawer.scroll:GetWidth() or 230) - 6)
    for idx, st in ipairs(steps) do
        local row = UI.traceRows[idx]
        if not row then
            row = CreateFrame("Frame", nil, drawer.body)
            row:SetHeight(42)
            row.bg = row:CreateTexture(nil, "BACKGROUND")
            row.bg:SetAllPoints(row)
            row.accent = row:CreateTexture(nil, "ARTWORK")
            row.accent:SetPoint("TOPLEFT", row, "TOPLEFT", 0, -1)
            row.accent:SetPoint("BOTTOMLEFT", row, "BOTTOMLEFT", 0, 1)
            row.accent:SetWidth(2.5)
            row.num = createFontString(row, 8.0, 0.56, 0.72, 0.94, false, "LEFT")
            row.num:SetPoint("TOPLEFT", row, "TOPLEFT", 7, -4)
            row.state = createFontString(row, 7.6, 0.40, 0.88, 0.60, false, "RIGHT")
            row.state:SetPoint("TOPRIGHT", row, "TOPRIGHT", -6, -4)
            row.label = createFontString(row, 8.8, 0.95, 0.95, 0.92, false, "LEFT")
            row.label:SetPoint("TOPLEFT", row, "TOPLEFT", 7, -15)
            row.label:SetPoint("RIGHT", row, "RIGHT", -46, 0)
            row.label:SetWordWrap(false)
            row.detail = createFontString(row, 7.8, 0.72, 0.80, 0.88, false, "LEFT")
            row.detail:SetPoint("TOPLEFT", row, "TOPLEFT", 7, -27)
            row.detail:SetPoint("RIGHT", row, "RIGHT", -46, 0)
            row.detail:SetWordWrap(false)
            row.ms = createFontString(row, 7.6, 0.58, 0.64, 0.72, false, "RIGHT")
            row.ms:SetPoint("BOTTOMRIGHT", row, "BOTTOMRIGHT", -6, 4)
            UI.traceRows[idx] = row
        end
        local sLow = string.lower(st.state or "")
        local isErr = (sLow == "error" or sLow == "failed")
        local kindLabel, kr, kg, kb = Reader._stepKindStyle(st.kind, isErr)
        if idx % 2 == 0 then
            row.bg:SetColorTexture(0.068, 0.095, 0.148, 0.76)
        else
            row.bg:SetColorTexture(0.048, 0.072, 0.116, 0.62)
        end
        row.accent:SetColorTexture(kr, kg, kb, 0.96)
        row.num:SetTextColor(kr, kg, kb, 1)

        local headTxt = (st.title and st.title ~= "") and st.title or (st.label ~= "" and st.label or st.detail or "")
        local subTxt = (st.detail and st.detail ~= "" and st.detail ~= headTxt) and st.detail or ""
        local rH = (subTxt ~= "") and 42 or 31
        row:SetHeight(rH)
        row:SetWidth(rowW)
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", drawer.body, "TOPLEFT", 2, -y)
        row.num:SetText(string.format("%02d %s", st.index or idx, kindLabel))
        row.label:SetText(escapePipes(headTxt))
        if subTxt ~= "" then
            row.detail:SetText(escapePipes(subTxt))
            row.detail:Show()
        else
            row.detail:Hide()
        end
        row.state:SetText(st.state or "")
        if sLow == "running" then row.state:SetTextColor(0.68, 0.48, 1.00, 1)
        elseif sLow == "supplied" then row.state:SetTextColor(0.28, 0.76, 1.00, 1)
        elseif sLow == "returned" then row.state:SetTextColor(0.24, 0.88, 0.94, 1)
        elseif isErr then row.state:SetTextColor(0.96, 0.34, 0.32, 1)
        else row.state:SetTextColor(0.32, 0.88, 0.52, 1) end
        row.ms:SetText(st.ms and ("+" .. tostring(math.floor(st.ms)) .. "ms") or "")
        row:Show()
        y = y + rH + 3
    end
    drawer.body:SetWidth(rowW)
    drawer.body:SetHeight(math.max(40, y + 6))
    drawer.scroll:Refresh()
end

local function acquireGraphNodeButton(canvas, idx)
    local btn = Graph.nodeButtons[idx]
    if not btn then
        btn = CreateFrame("Button", nil, canvas)
        btn:SetSize(24, 24)
        btn:EnableMouse(true)
        btn:EnableMouseWheel(false)
        btn:RegisterForClicks("LeftButtonUp")

        btn.glow = btn:CreateTexture(nil, "BACKGROUND", nil, 0)
        btn.glow:SetTexture(TEX_GLOW)
        if btn.glow.SetBlendMode then btn.glow:SetBlendMode("ADD") end
        btn.glow:SetPoint("CENTER", btn, "CENTER", 0, 0)

        btn.body = btn:CreateTexture(nil, "ARTWORK", nil, 1)
        btn.body:SetTexture(TEX_GLOW)
        btn.body:SetPoint("CENTER", btn, "CENTER", 0, 0)

        btn.ring = btn:CreateTexture(nil, "ARTWORK", nil, 2)
        btn.ring:SetTexture(TEX_CIRCLE)
        btn.ring:SetPoint("CENTER", btn, "CENTER", 0, 0)

        btn.halo = btn:CreateTexture(nil, "OVERLAY", nil, 0)
        btn.halo:SetTexture(TEX_CIRCLE)
        if btn.halo.SetBlendMode then btn.halo:SetBlendMode("ADD") end
        btn.halo:SetPoint("CENTER", btn, "CENTER", 0, 0)
        btn.halo:Hide()

        btn.spec = btn:CreateTexture(nil, "OVERLAY", nil, 2)
        btn.spec:SetTexture(TEX_DIAMOND)
        if btn.spec.SetBlendMode then btn.spec:SetBlendMode("ADD") end
        btn.spec:SetPoint("CENTER", btn, "CENTER", 0, 0)

        btn.label = createFontString(btn, 8.5, 0.90, 0.92, 0.96, false, "CENTER")
        btn.label:SetPoint("TOP", btn, "CENTER", 0, -12)
        btn.label:SetWordWrap(false)

        btn:SetScript("OnEnter", function(self)
            Graph.hoveredId = self.nodeId
            updateGraphAnimation(0)
        end)
        btn:SetScript("OnLeave", function(self)
            if Graph.hoveredId == self.nodeId then
                Graph.hoveredId = nil
                updateGraphAnimation(0)
            end
        end)
        btn:SetScript("OnClick", function(self)
            if not self.nodeId then return end
            local now = nowMono()
            local isDouble = (self.lastClickNode == self.nodeId) and ((now - (self.lastClickAt or 0)) < 0.35)
            self.lastClickNode = self.nodeId
            self.lastClickAt = now

            Graph.selectedId = self.nodeId
            updateGraphInspector()
            updateGraphAnimation(0)

            if isDouble then
                local node = Graph.nodeById[self.nodeId]
                if not node then return end
                if node.kind == "article" then
                    openArticleById(node.id, false)
                    selectTab("reader")
                elseif node.kind == "person" and node.personKey then
                    State.selectedPersonKey = node.personKey
                    selectTab("people")
                elseif node.kind == "core" or node.kind == "skill" then
                    selectTab("subagent")
                end
            end
        end)

        Graph.nodeButtons[idx] = btn
    end
    return btn
end

local function acquireGraphCallout(canvas, idx)
    local tag = Graph.callouts[idx]
    if not tag then
        tag = CreateFrame("Frame", nil, canvas)
        tag:EnableMouse(false)
        tag:SetFrameLevel(canvas:GetFrameLevel() + 152)

        tag.bg = tag:CreateTexture(nil, "BACKGROUND")
        tag.bg:SetAllPoints(tag)
        tag.bg:SetColorTexture(0.018, 0.028, 0.048, 0.94)

        tag.borderTop = tag:CreateTexture(nil, "BORDER")
        tag.borderBot = tag:CreateTexture(nil, "BORDER")
        tag.borderRgt = tag:CreateTexture(nil, "BORDER")
        tag.accent = tag:CreateTexture(nil, "ARTWORK")

        tag.borderTop:SetPoint("TOPLEFT", tag, "TOPLEFT", 0, 0)
        tag.borderTop:SetPoint("TOPRIGHT", tag, "TOPRIGHT", 0, 0)
        tag.borderTop:SetHeight(1)

        tag.borderBot:SetPoint("BOTTOMLEFT", tag, "BOTTOMLEFT", 0, 0)
        tag.borderBot:SetPoint("BOTTOMRIGHT", tag, "BOTTOMRIGHT", 0, 0)
        tag.borderBot:SetHeight(1)

        tag.borderRgt:SetPoint("TOPRIGHT", tag, "TOPRIGHT", 0, 0)
        tag.borderRgt:SetPoint("BOTTOMRIGHT", tag, "BOTTOMRIGHT", 0, 0)
        tag.borderRgt:SetWidth(1)

        tag.accent:SetPoint("TOPLEFT", tag, "TOPLEFT", 0, 0)
        tag.accent:SetPoint("BOTTOMLEFT", tag, "BOTTOMLEFT", 0, 0)
        tag.accent:SetWidth(3)

        tag.title = createFontString(tag, 8.8, 0.96, 0.97, 0.99, false, "LEFT")
        tag.title:SetPoint("TOPLEFT", tag, "TOPLEFT", 8, -4)
        tag.title:SetWordWrap(false)

        tag.sub = createFontString(tag, 7.6, 0.64, 0.74, 0.86, false, "LEFT")
        tag.sub:SetPoint("TOPLEFT", tag, "TOPLEFT", 8, -16)
        tag.sub:SetWordWrap(false)

        Graph.callouts[idx] = tag
    end
    return tag
end

local function acquireGraphComet(canvas, idx)
    local comet = Graph.comets[idx]
    if not comet then
        local holder = CreateFrame("Frame", nil, canvas)
        holder:SetSize(24, 24)
        holder:EnableMouse(false)
        holder:SetFrameLevel(canvas:GetFrameLevel() + 148)

        holder.halo = holder:CreateTexture(nil, "ARTWORK", nil, 0)
        holder.halo:SetTexture(TEX_GLOW)
        if holder.halo.SetBlendMode then holder.halo:SetBlendMode("ADD") end
        holder.halo:SetSize(24, 24)
        holder.halo:SetPoint("CENTER")

        holder.core = holder:CreateTexture(nil, "OVERLAY", nil, 2)
        holder.core:SetTexture(TEX_DIAMOND)
        if holder.core.SetBlendMode then holder.core:SetBlendMode("ADD") end
        holder.core:SetSize(8, 8)
        holder.core:SetPoint("CENTER")

        Graph.comets[idx] = holder
        comet = holder
    end
    return comet
end

renderGraphStatic = function()
    local canvas = UI.graphCanvas
    if not canvas then return end
    if Graph.dirtyLayout then rebuildGraphModel() end
    Graph.dirtyTransform = false
    updateGraphInspector()
    refreshGraphTraceOverlay()
    updateGraphAnimation(0)
end

updateGraphAnimation = function(delta)
    local canvas = UI.graphCanvas
    if not canvas then return end
    if Graph.dirtyLayout then
        rebuildGraphModel()
        renderGraphStatic()
        return
    end
    if Graph.dirtyTransform then
        renderGraphStatic()
        return
    end

    local dt = clamp(safeNum(delta) or 0, 0, 0.1)
    local now = nowMono()
    local linger = computeLingerIntensity()
    local stateKey, _, stateCol = computeEffectiveVisualState()
    local isLive = (stateKey == "listening" or stateKey == "thinking" or stateKey == "tool" or stateKey == "speaking")
    local opR, opG, opB = Graph._getOpAccent(State.activity.activeOp or stateKey, State.activity.status)
    local pulse = 0.5 + 0.5 * math.sin(State.animTime * 4.2)
    local slowPulse = 0.5 + 0.5 * math.sin(State.animTime * 2.0)

    -- 1. Smooth 3D Perspective Orbit Camera + Gentle Auto-Orbit
    local inspectingNode = (Graph.selectedId ~= nil and Graph.selectedId ~= "__core__")
    local pauseOrbit = Graph.dragging or (Graph.hoveredId ~= nil) or inspectingNode
    if dt > 0 then
        if not pauseOrbit then
            Graph.targetYaw = (Graph.targetYaw or Graph.defaultYaw) + (Graph.autoOrbitSpeed or 0.09) * dt
        end
        local ease = 1 - math.exp(-dt * 10.0)
        Graph.yaw = Graph.yaw + (Graph.targetYaw - Graph.yaw) * ease
        Graph.pitch = clamp(Graph.pitch + (Graph.targetPitch - Graph.pitch) * ease, -1.15, 1.15)
        Graph.dolly = clamp(Graph.dolly + (Graph.targetDolly - Graph.dolly) * ease, 1.45, 4.40)
    end
    Graph._syncCameraTrig()

    local zoomRatio = Graph.defaultDolly / math.max(0.5, Graph.dolly or 2.65)
    local zoomPct = math.floor(zoomRatio * 100 + 0.5)
    if UI.graphZoomLabel and zoomPct ~= Graph.lastZoomPct then
        Graph.lastZoomPct = zoomPct
        UI.graphZoomLabel:SetText(string.format("%d%%", zoomPct))
    end

    local canvasW = safeNum(canvas:GetWidth()) or 756
    local canvasH = safeNum(canvas:GetHeight()) or 528
    local cx = Graph.showTrace and 96 or 0
    local cy = 2
    local availW = math.max(240, canvasW - (Graph.showTrace and 220 or 20))
    local availH = math.max(240, canvasH - 24)
    local baseScalePx = clamp(math.min(availW, availH) * 0.34, 110, 215)
    local scalePx = baseScalePx * zoomRatio

    -- Soft central blue-slate obsidian vignette
    if canvas.centerGlow then
        local vigSize = scalePx * 2.85
        canvas.centerGlow:SetSize(vigSize, vigSize)
        canvas.centerGlow:ClearAllPoints()
        canvas.centerGlow:SetPoint("CENTER", canvas, "CENTER", cx, cy)
        if isLive then
            canvas.centerGlow:SetVertexColor(
                0.10 * 0.65 + stateCol[1] * 0.35,
                0.16 * 0.65 + stateCol[2] * 0.35,
                0.28 * 0.65 + stateCol[3] * 0.35,
                0.22 + 0.07 * pulse
            )
        else
            canvas.centerGlow:SetVertexColor(0.10, 0.16, 0.28, 0.22)
        end
    end

    -- 2. Draw 3D Projected Glass Shell Rings (1 equatorial + 2 tilted meridians)
    local shellR = 1.06
    local shellSegs = 36
    local orbitIdx = 0
    for _, ring in ipairs(Graph._SHELL_RINGS) do
        local pX, pY, pZ
        for s = 0, shellSegs do
            local ang = (s / shellSegs) * math.pi * 2
            local ca, sa = math.cos(ang), math.sin(ang)
            local rx = (ring.ux * ca + ring.vx * sa) * shellR
            local ry = (ring.uy * ca + ring.vy * sa) * shellR
            local rz = (ring.uz * ca + ring.vz * sa) * shellR
            local sx, sy, zRot = Graph._project3D(rx, ry, rz, cx, cy, scalePx)
            if s > 0 then
                orbitIdx = orbitIdx + 1
                local prim = Graph._acquirePoolLine(Graph.orbitLines, orbitIdx, canvas, "BACKGROUND", 2)
                local zMid = (pZ + zRot) * 0.5
                local frontF = clamp((zMid + 1.05) / 2.1, 0, 1)
                local alpha = (0.045 + 0.115 * frontF * frontF) * ring.weight
                local thick = 0.85 + 0.45 * frontF
                drawEdgePrimitive(prim, canvas, pX, pY, sx, sy, thick, 0.78, 1.00, 0.94, alpha, false)
            end
            pX, pY, pZ = sx, sy, zRot
        end
    end
    for k = orbitIdx + 1, #Graph.orbitLines do
        hideEdgePrimitive(Graph.orbitLines[k])
    end

    -- 3. Project all 3D nodes & sort back-to-front
    local sorted = Graph.sortedNodes
    for i = #sorted, 1, -1 do sorted[i] = nil end
    local projCache = Graph.projCache
    for idx, node in ipairs(Graph.nodes) do
        local sx, sy, zRot, persp, depthFactor = Graph._project3D(node.x or 0, node.y or 0, node.z or 0, cx, cy, scalePx)
        local p = projCache[node.id]
        if not p then
            p = {}
            projCache[node.id] = p
        end
        p.node = node
        p.idx = idx
        p.sx = sx
        p.sy = sy
        p.zRot = zRot
        p.persp = persp
        p.depthFactor = depthFactor
        sorted[#sorted + 1] = p
    end
    table.sort(sorted, function(a, b)
        if a.zRot == b.zRot then return a.idx < b.idx end
        return a.zRot < b.zRot
    end)

    -- 4. Resolve Real Action Trace Routes (refs, skills, people, and every step)
    local act = State.activity
    local turnKey = tostring(act.turnId or "") .. "|" .. tostring(act.prompt or "") .. "|" .. tostring(act.trigger or "")
    if linger <= 0.01 then
        Graph.activeTurnKey = nil
        Graph.routeStartAt = {}
        Graph.routeOrder = {}
    elseif turnKey ~= Graph.activeTurnKey then
        Graph.activeTurnKey = turnKey
        Graph.routeStartAt = {}
        Graph.routeOrder = {}
    end

    local activeNodeSet = {}
    local activeBranchSet = {}
    local activeRoutes = {}
    local routeById = {}

    local function registerRoute(node, ar, ag, ab)
        if not node or node.id == "__core__" then return end
        activeNodeSet[node.id] = true
        if node.parentId and node.parentId ~= "__core__" then
            activeBranchSet[node.parentId] = true
            activeNodeSet[node.parentId] = true
        elseif node.kind == "branch" then
            activeBranchSet[node.id] = true
        end
        local existing = routeById[node.id]
        if existing then
            existing.r, existing.g, existing.b = ar, ag, ab
            return
        end
        local startAt = Graph.routeStartAt[node.id]
        if not startAt then
            local orderIdx = #Graph.routeOrder
            Graph.routeOrder[orderIdx + 1] = node.id
            local stagger = math.min(orderIdx, 6) * 0.14
            startAt = now + stagger
            Graph.routeStartAt[node.id] = startAt
        end
        local rec = {
            node = node,
            r = ar, g = ag, b = ab,
            startAt = startAt,
        }
        routeById[node.id] = rec
        activeRoutes[#activeRoutes + 1] = rec
    end

    if linger > 0.01 then
        activeNodeSet["__core__"] = true
        local acc = Graph._OP_ACCENTS
        -- Step-ordered trace resolution first so stagger follows exact step sequence
        for _, st in ipairs(act.steps or {}) do
            local sr, sg, sb = Graph._getOpAccent(st.kind, st.state)
            local stepNodes = Graph._resolveStepNodes(st)
            for _, node in ipairs(stepNodes) do
                registerRoute(node, sr, sg, sb)
            end
        end
        for _, ref in ipairs(act.activeRefs or {}) do
            local node = Graph._resolveNode(ref)
            if node then registerRoute(node, acc.cyan[1], acc.cyan[2], acc.cyan[3]) end
        end
        for _, sk in ipairs(act.activeSkills or {}) do
            local node = Graph._resolveNode("skill:" .. sk) or Graph._resolveNode(sk)
            if node then registerRoute(node, acc.violet[1], acc.violet[2], acc.violet[3]) end
        end
        for _, personName in ipairs(act.activePeople or {}) do
            local node = Graph._resolveNode("person:" .. personName) or Graph._resolveNode(personName)
            if node then registerRoute(node, acc.cyan[1], acc.cyan[2], acc.cyan[3]) end
        end
    end

    -- Hover focus neighborhood
    local focusId = Graph.hoveredId
    local focusNodes = {}
    local focusEdges = {}
    if focusId and Graph.nodeById[focusId] then
        local cur = Graph.nodeById[focusId]
        focusNodes[cur.id] = true
        while cur and cur.parentId do
            focusNodes[cur.parentId] = true
            focusEdges[cur.parentId .. "->" .. cur.id] = true
            focusEdges[cur.id .. "->" .. cur.parentId] = true
            cur = Graph.nodeById[cur.parentId]
        end
        for _, edge in ipairs(Graph.edges) do
            if edge.from == focusId or edge.to == focusId then
                focusNodes[edge.from] = true
                focusNodes[edge.to] = true
                focusEdges[edge.from .. "->" .. edge.to] = true
                focusEdges[edge.to .. "->" .. edge.from] = true
            end
        end
    end

    -- 5. Draw Resting Edges (Taxonomy spokes/arms + Curved 3D Spherical Cross-Arcs)
    local taxIdx = 0
    local crossIdx = 0
    for _, edge in ipairs(Graph.edges) do
        local a = Graph.nodeById[edge.from]
        local b = Graph.nodeById[edge.to]
        local pa = a and projCache[a.id]
        local pb = b and projCache[b.id]
        if a and b and pa and pb then
            local ek = edge.from .. "->" .. edge.to
            local isFocusEdge = (focusEdges[ek] == true)
            local dAvg = (pa.depthFactor + pb.depthFactor) * 0.5

            if edge.kind == "cross" then
                -- Cross edges ONLY light up when BOTH endpoints are active (never a or b!)
                local bothActive = (linger > 0.05) and (activeNodeSet[a.id] == true) and (activeNodeSet[b.id] == true)
                local r, g, bCol = edge.r, edge.g, edge.b
                local alpha, thick, addMode
                if bothActive then
                    r, g, bCol = opR, opG, opB
                    alpha = (0.48 + 0.34 * pulse) * linger
                    thick = 1.85
                    addMode = true
                elseif isFocusEdge then
                    alpha = 0.46
                    thick = 1.35
                    addMode = true
                elseif focusId then
                    alpha = 0.04
                    thick = 0.8
                    addMode = false
                else
                    alpha = 0.10
                    thick = 0.85
                    addMode = false
                end
                crossIdx = Graph._drawCrossArc3D(
                    canvas, crossIdx, a, b, cx, cy, scalePx,
                    r, g, bCol, alpha, thick, addMode
                )
            else
                -- Taxonomy edges: core->branch spokes whisper-dim (0.05..0.08) at rest;
                -- branch->leaf arms subtle depth-faded (0.13..0.22) at rest.
                taxIdx = taxIdx + 1
                local prim = Graph._acquirePoolLine(Graph.edgeLines, taxIdx, canvas, "ARTWORK", 0)
                local isSpoke = edge.isCoreSpoke == true
                local spokeBranchActive = isSpoke and (activeBranchSet[edge.to] == true or activeBranchSet[edge.from] == true) and (linger > 0.05)
                local r, g, bCol = edge.r, edge.g, edge.b
                local alpha, thick, addMode

                if isFocusEdge then
                    alpha = isSpoke and (0.18 + 0.62 * dAvg) or (0.16 + 0.66 * dAvg)
                    thick = isSpoke and 1.9 or 1.65
                    addMode = true
                elseif spokeBranchActive then
                    alpha = (0.28 + 0.24 * dAvg) * linger + 0.06 * (1 - linger)
                    thick = 1.55
                    addMode = true
                elseif focusId then
                    alpha = isSpoke and 0.035 or (0.06 + 0.05 * dAvg)
                    thick = 0.9
                    addMode = false
                else
                    if isSpoke then
                        alpha = 0.05 + 0.03 * dAvg
                        thick = 0.95
                    else
                        alpha = 0.13 + 0.09 * dAvg
                        thick = 1.05
                    end
                    addMode = false
                end
                drawEdgePrimitive(prim, canvas, pa.sx, pa.sy, pb.sx, pb.sy, thick, r, g, bCol, alpha, addMode)
            end
        end
    end
    for k = taxIdx + 1, #Graph.edgeLines do
        hideEdgePrimitive(Graph.edgeLines[k])
    end
    for k = crossIdx + 1, #Graph.crossLines do
        hideEdgePrimitive(Graph.crossLines[k])
    end

    -- 6. Progressive Desktop Active Beams (Core -> Branch -> Leaf over 0.8s) + Pilot Comets
    local beamIdx = 0
    local cometIdx = 0
    local arrivedInfo = {}
    local coreNode = Graph.nodeById["__core__"]
    local pCore = coreNode and projCache["__core__"]
    local cometLevel = canvas:GetFrameLevel() + 148

    local function pushBeamSeg(x1, y1, x2, y2, perspAvg, r, g, bCol, alphaCore)
        beamIdx = beamIdx + 1
        drawEdgePrimitive(
            Graph._acquirePoolLine(Graph.beamLines, beamIdx, canvas, "ARTWORK", 3),
            canvas, x1, y1, x2, y2, clamp(5.2 * perspAvg, 3.0, 8.5), r, g, bCol, alphaCore * 0.28, true
        )
        beamIdx = beamIdx + 1
        drawEdgePrimitive(
            Graph._acquirePoolLine(Graph.beamLines, beamIdx, canvas, "ARTWORK", 4),
            canvas, x1, y1, x2, y2, clamp(2.35 * perspAvg, 1.5, 4.0), r, g, bCol, alphaCore, true
        )
    end

    if linger > 0.03 and coreNode and pCore and #activeRoutes > 0 then
        local split = 0.44
        local beamDur = 0.80
        local maxRoutes = math.min(#activeRoutes, 14)
        for rIdx = 1, maxRoutes do
            local rt = activeRoutes[rIdx]
            local target = rt.node
            local pTarget = projCache[target.id]
            local elapsed = now - rt.startAt
            if pTarget and elapsed >= 0 then
                local progress = clamp(elapsed / beamDur, 0, 1)
                local branch = (target.parentId and target.parentId ~= "__core__") and Graph.nodeById[target.parentId] or nil
                local pBranch = branch and projCache[branch.id] or nil
                local ar, ag, ab = rt.r, rt.g, rt.b
                local beamAlpha = (0.64 + 0.28 * pulse) * linger
                local cometX, cometY, cometPersp, cometAlpha

                if branch and pBranch then
                    local u1 = clamp(progress / split, 0, 1)
                    if u1 > 0.005 then
                        local ex1 = coreNode.x + (branch.x - coreNode.x) * u1
                        local ey1 = coreNode.y + (branch.y - coreNode.y) * u1
                        local ez1 = coreNode.z + (branch.z - coreNode.z) * u1
                        local sx1, sy1, _, p1 = Graph._project3D(ex1, ey1, ez1, cx, cy, scalePx)
                        pushBeamSeg(pCore.sx, pCore.sy, sx1, sy1, (pCore.persp + p1) * 0.5, ar, ag, ab, beamAlpha)
                        if progress <= split then
                            cometX, cometY, cometPersp, cometAlpha = sx1, sy1, p1, 0.98 * linger
                        end
                    end

                    if progress >= split then
                        local bBloom = math.exp(-math.max(0, elapsed - beamDur * split) * 3.0)
                        local prevB = arrivedInfo[branch.id]
                        if not prevB or bBloom > prevB.bloom then
                            arrivedInfo[branch.id] = { r = ar, g = ag, b = ab, bloom = bBloom, arrived = true }
                        end
                        local u2 = clamp((progress - split) / (1 - split), 0, 1)
                        if u2 > 0.005 then
                            local ex2 = branch.x + (target.x - branch.x) * u2
                            local ey2 = branch.y + (target.y - branch.y) * u2
                            local ez2 = branch.z + (target.z - branch.z) * u2
                            local sx2, sy2, _, p2 = Graph._project3D(ex2, ey2, ez2, cx, cy, scalePx)
                            pushBeamSeg(pBranch.sx, pBranch.sy, sx2, sy2, (pBranch.persp + p2) * 0.5, ar, ag, ab, beamAlpha)
                            if progress < 1.0 then
                                cometX, cometY, cometPersp, cometAlpha = sx2, sy2, p2, 1.0 * linger
                            end
                        end
                    end

                    if progress >= 1.0 then
                        local tBloom = math.exp(-math.max(0, elapsed - beamDur) * 2.2)
                        arrivedInfo[target.id] = { r = ar, g = ag, b = ab, bloom = tBloom, arrived = true }
                        -- Gentle recurring live pulse comet along established route
                        if isLive then
                            local cyc = ((elapsed - beamDur) * 0.68) % 1.0
                            local cx3, cy3, cz3
                            if cyc < split then
                                local u = cyc / split
                                cx3 = coreNode.x + (branch.x - coreNode.x) * u
                                cy3 = coreNode.y + (branch.y - coreNode.y) * u
                                cz3 = coreNode.z + (branch.z - coreNode.z) * u
                            else
                                local u = (cyc - split) / (1 - split)
                                cx3 = branch.x + (target.x - branch.x) * u
                                cy3 = branch.y + (target.y - branch.y) * u
                                cz3 = branch.z + (target.z - branch.z) * u
                            end
                            local csx, csy, _, cp = Graph._project3D(cx3, cy3, cz3, cx, cy, scalePx)
                            cometX, cometY, cometPersp, cometAlpha = csx, csy, cp, 0.78 * linger
                        end
                    end
                else
                    -- Direct 1-hop Core -> Branch route
                    local ex = coreNode.x + (target.x - coreNode.x) * progress
                    local ey = coreNode.y + (target.y - coreNode.y) * progress
                    local ez = coreNode.z + (target.z - coreNode.z) * progress
                    local sx1, sy1, _, p1 = Graph._project3D(ex, ey, ez, cx, cy, scalePx)
                    pushBeamSeg(pCore.sx, pCore.sy, sx1, sy1, (pCore.persp + p1) * 0.5, ar, ag, ab, beamAlpha)
                    if progress < 1.0 then
                        cometX, cometY, cometPersp, cometAlpha = sx1, sy1, p1, 0.98 * linger
                    else
                        local tBloom = math.exp(-math.max(0, elapsed - beamDur) * 2.4)
                        arrivedInfo[target.id] = { r = ar, g = ag, b = ab, bloom = tBloom, arrived = true }
                    end
                end

                if cometX and cometY and cometIdx < 12 then
                    cometIdx = cometIdx + 1
                    local comet = acquireGraphComet(canvas, cometIdx)
                    local cScale = clamp((cometPersp or 1) * zoomRatio, 0.65, 1.8)
                    comet:SetFrameLevel(cometLevel)
                    comet:ClearAllPoints()
                    comet:SetPoint("CENTER", canvas, "CENTER", cometX, cometY)
                    comet.halo:SetSize(24 * cScale, 24 * cScale)
                    comet.halo:SetVertexColor(ar, ag, ab, clamp((cometAlpha or 0.85) * 0.82, 0, 1))
                    comet.core:SetSize(8.5 * cScale, 8.5 * cScale)
                    comet.core:SetVertexColor(1.0, 0.99, 0.96, clamp(cometAlpha or 0.95, 0, 1))
                    comet:Show()
                end
            end
        end
    end
    for k = beamIdx + 1, #Graph.beamLines do
        hideEdgePrimitive(Graph.beamLines[k])
    end
    for k = cometIdx + 1, #Graph.comets do
        Graph.comets[k]:Hide()
    end

    -- 7. Render Depth-Sorted Desktop Glass-Marble / Jewel-Star Nodes (Back-to-Front!)
    local needle = string.lower(trim(State.searchText or ""))
    local baseLevel = canvas:GetFrameLevel() + 2
    local calloutNodes = {}

    for rank, item in ipairs(sorted) do
        local node = item.node
        local btn = acquireGraphNodeButton(canvas, item.idx)
        btn.nodeId = node.id

        local sx, sy = item.sx, item.sy
        local zRot = item.zRot
        local persp = item.persp
        local depthFactor = item.depthFactor
        local nodeScale = clamp(persp * zoomRatio, 0.45, 2.25)

        local isCore = (node.kind == "core")
        local isBranch = (node.kind == "branch")
        local isHovered = (Graph.hoveredId == node.id)
        local isSelected = (Graph.selectedId == node.id)
        local arr = arrivedInfo[node.id]
        local isArrived = (arr ~= nil and arr.arrived == true and linger > 0.05)
        local arrivalBloom = isArrived and (arr.bloom or 0) or 0
        local accR = arr and arr.r or opR
        local accG = arr and arr.g or opG
        local accB = arr and arr.b or opB

        local matchesSearch = (needle ~= "") and (
            string.find(string.lower(node.label or ""), needle, 1, true)
            or string.find(string.lower(node.description or ""), needle, 1, true)
            or string.find(string.lower(node.id or ""), needle, 1, true)
        )

        local dimFactor = 1.0
        if focusId and not focusNodes[node.id] and not isArrived and not isCore then
            dimFactor = 0.28
        elseif needle ~= "" and not matchesSearch and not isCore and not isBranch then
            dimFactor = 0.22
        end

        btn:ClearAllPoints()
        btn:SetPoint("CENTER", canvas, "CENTER", sx, sy)
        btn:SetFrameLevel(baseLevel + math.min(rank, 144))

        local rPx
        if isCore then
            local speakBreath = (stateKey == "speaking") and (0.16 * (0.5 + 0.5 * math.sin(State.animTime * 6.0)))
                or (isLive and (0.09 * pulse) or (0.035 * slowPulse))
            rPx = (17.0 * (node.radius or 1.0)) * nodeScale * (1.0 + speakBreath)
            local hitS = math.max(28, rPx * 2.2)
            btn:SetSize(hitS, hitS)

            -- Warm Squancher ember outer glow (0.98, 0.42, 0.20)
            local er, eg, eb = 0.98, 0.42, 0.20
            if isLive and stateKey ~= "speaking" then
                er = er * 0.55 + stateCol[1] * 0.45
                eg = eg * 0.55 + stateCol[2] * 0.45
                eb = eb * 0.55 + stateCol[3] * 0.45
            end
            btn.glow:SetSize(rPx * 5.2, rPx * 5.2)
            btn.glow:SetVertexColor(er, eg, eb, stateKey == "speaking" and (0.52 + 0.22 * pulse) or (isLive and 0.46 or 0.34))
            btn.glow:Show()

            -- Translucent cyan-white plasma core (0.78, 0.95, 1.00)
            if btn.body.SetBlendMode then btn.body:SetBlendMode("ADD") end
            btn.body:SetSize(rPx * 2.8, rPx * 2.8)
            btn.body:SetVertexColor(0.78, 0.95, 1.00, 0.94)
            btn.body:Show()

            btn.ring:SetSize(rPx * 2.65, rPx * 2.65)
            btn.ring:SetVertexColor(0.78, 0.95, 1.00, isLive and 0.68 or 0.46)
            btn.ring:Show()

            btn.spec:ClearAllPoints()
            btn.spec:SetPoint("CENTER", btn, "CENTER", 0, 0)
            btn.spec:SetSize(rPx * 0.95, rPx * 0.95)
            btn.spec:SetVertexColor(0.95, 0.99, 1.00, 0.96)
            btn.spec:Show()

            if isLive then
                local haloS = rPx * (2.9 + 0.75 * pulse)
                btn.halo:SetSize(haloS, haloS)
                btn.halo:SetVertexColor(stateCol[1], stateCol[2], stateCol[3], 0.52 + 0.30 * pulse)
                btn.halo:Show()
            elseif isHovered then
                btn.halo:SetSize(rPx * 3.0, rPx * 3.0)
                btn.halo:SetVertexColor(0.98, 0.56, 0.28, 0.58)
                btn.halo:Show()
            else
                btn.halo:Hide()
            end
        elseif isBranch then
            -- Desktop Glass Marble Branch Hub
            local pop = (isHovered and 1.14 or 1.0) + (arrivalBloom * 0.22)
            rPx = (13.0 * (node.radius or 0.74)) * nodeScale * pop
            local hitS = math.max(22, rPx * 2.2)
            btn:SetSize(hitS, hitS)

            local nr, ng, nb = node.r, node.g, node.b
            if isArrived then
                local mix = clamp(0.45 * linger + 0.35 * arrivalBloom, 0, 0.8)
                nr = nr * (1 - mix) + accR * mix
                ng = ng * (1 - mix) + accG * mix
                nb = nb * (1 - mix) + accB * mix
            end

            local vis = clamp(depthFactor * dimFactor, 0.14, 1.0)
            -- Soft radial branch glow (2.6x)
            local glowMul = isArrived and (2.9 + 0.7 * arrivalBloom) or 2.6
            btn.glow:SetSize((rPx * 2) * glowMul, (rPx * 2) * glowMul)
            btn.glow:SetVertexColor(
                isArrived and accR or nr,
                isArrived and accG or ng,
                isArrived and accB or nb,
                isArrived and clamp((0.46 + 0.32 * arrivalBloom) * linger * depthFactor, 0.12, 0.92)
                    or ((isHovered or isSelected) and 0.42 * depthFactor or 0.24 * vis)
            )
            btn.glow:Show()

            -- Tinted glass orb body
            if btn.body.SetBlendMode then btn.body:SetBlendMode("BLEND") end
            btn.body:SetSize(rPx * 2.65, rPx * 2.65)
            btn.body:SetVertexColor(nr, ng, nb, clamp((isArrived or isHovered) and (0.90 * depthFactor) or (0.76 * vis), 0.18, 0.95))
            btn.body:Show()

            -- Crisp outer ring (circle.tga, 0.42 alpha at rest)
            local rimR = nr * 0.62 + 0.38
            local rimG = ng * 0.62 + 0.38
            local rimB = nb * 0.62 + 0.38
            btn.ring:SetSize(rPx * 2.75, rPx * 2.75)
            btn.ring:SetVertexColor(
                rimR, rimG, rimB,
                isArrived and clamp(0.84 * depthFactor, 0.28, 0.96)
                    or (isHovered and clamp(0.76 * depthFactor, 0.28, 0.92) or (0.42 * vis))
            )
            btn.ring:Show()

            -- Subtle white specular highlight crystal (diamond.tga, top-left marble reflection)
            btn.spec:ClearAllPoints()
            btn.spec:SetPoint("CENTER", btn, "CENTER", -rPx * 0.24, rPx * 0.24)
            btn.spec:SetSize(rPx * 0.64, rPx * 0.64)
            btn.spec:SetVertexColor(1.0, 0.99, 0.98, clamp((isArrived or isHovered) and (0.90 * depthFactor) or (0.66 * vis), 0.16, 0.96))
            btn.spec:Show()

            if isArrived and (arrivalBloom > 0.04 or isLive) then
                local ringExpand = rPx * (2.9 + 2.2 * (1 - arrivalBloom) + 0.35 * pulse)
                btn.halo:SetSize(ringExpand, ringExpand)
                btn.halo:SetVertexColor(accR, accG, accB, clamp((0.36 + 0.58 * arrivalBloom) * linger, 0, 0.95))
                btn.halo:Show()
            elseif isSelected then
                btn.halo:SetSize(rPx * 3.1, rPx * 3.1)
                btn.halo:SetVertexColor(1.0, 0.86, 0.48, 0.74 * depthFactor)
                btn.halo:Show()
            else
                btn.halo:Hide()
            end
        else
            -- Desktop Jewel Star Leaf (article / skill / person)
            local ignite = isArrived or isHovered or isSelected or matchesSearch
            local pop = 1.0 + (isHovered and 0.32 or 0) + (isArrived and (0.28 + 0.34 * arrivalBloom) or 0)
            rPx = (10.2 * (node.radius or 0.45)) * nodeScale * pop
            local hitS = math.max(16, rPx * 2.4)
            btn:SetSize(hitS, hitS)

            local nr, ng, nb = node.r, node.g, node.b
            if isArrived then
                local mix = clamp(0.55 * linger + 0.35 * arrivalBloom, 0, 0.88)
                nr = nr * (1 - mix) + accR * mix
                ng = ng * (1 - mix) + accG * mix
                nb = nb * (1 - mix) + accB * mix
            end

            -- Resting leaves softly dimmed (0.38..0.68 * depthFactor); ignite brilliantly on arrival or hover
            local restBase = clamp(0.38 + ((node.radius or 0.45) - 0.38) * 0.48 + (node.kind == "skill" and 0.08 or 0), 0.38, 0.68)
            local restAlpha = clamp(restBase * depthFactor * dimFactor, 0.12, 0.72)

            local glowMul = isArrived and (3.6 + 1.5 * arrivalBloom) or (isHovered and 3.2 or 2.2)
            btn.glow:SetSize((rPx * 2) * glowMul, (rPx * 2) * glowMul)
            btn.glow:SetVertexColor(
                isArrived and accR or nr,
                isArrived and accG or ng,
                isArrived and accB or nb,
                isArrived and clamp((0.52 + 0.42 * arrivalBloom) * linger, 0.15, 0.96)
                    or (isHovered and 0.56 or (matchesSearch and 0.44 or restAlpha * 0.46))
            )
            btn.glow:Show()

            if btn.body.SetBlendMode then btn.body:SetBlendMode("ADD") end
            btn.body:SetSize(rPx * 2.25, rPx * 2.25)
            btn.body:SetVertexColor(nr, ng, nb, ignite and clamp(0.92 * math.max(depthFactor, 0.65), 0.55, 0.98) or (restAlpha * 0.88))
            btn.body:Show()

            -- Crisp bright star core (diamond.tga)
            btn.spec:ClearAllPoints()
            btn.spec:SetPoint("CENTER", btn, "CENTER", 0, 0)
            btn.spec:SetSize(rPx * (ignite and 1.32 or 0.92), rPx * (ignite and 1.32 or 0.92))
            local coreR = 0.82 + 0.18 * nr
            local coreG = 0.82 + 0.18 * ng
            local coreB = 0.82 + 0.18 * nb
            btn.spec:SetVertexColor(coreR, coreG, coreB, ignite and 0.98 or clamp(restAlpha * 1.15, 0.22, 0.78))
            btn.spec:Show()

            if isHovered or isSelected or isArrived then
                btn.ring:SetSize(rPx * 2.75, rPx * 2.75)
                btn.ring:SetVertexColor(
                    isArrived and accR or nr,
                    isArrived and accG or ng,
                    isArrived and accB or nb,
                    isArrived and clamp(0.75 * linger, 0.2, 0.9) or 0.55
                )
                btn.ring:Show()
            else
                btn.ring:Hide()
            end

            if isArrived and (arrivalBloom > 0.03 or isLive) then
                local bloomS = rPx * (2.8 + 3.2 * (1 - arrivalBloom) + 0.4 * pulse)
                btn.halo:SetSize(bloomS, bloomS)
                btn.halo:SetVertexColor(accR, accG, accB, clamp((0.35 + 0.62 * arrivalBloom) * linger, 0, 0.98))
                btn.halo:Show()
            elseif isSelected then
                btn.halo:SetSize(rPx * 3.1, rPx * 3.1)
                btn.halo:SetVertexColor(1.0, 0.86, 0.48, 0.78)
                btn.halo:Show()
            else
                btn.halo:Hide()
            end
        end

        -- Zero resting label clutter: Core, hovered, selected, active arrived, search matches,
        -- and front-hemisphere branch hubs (zRot > -0.15, smoothly depth-faded).
        local frontBranch = isBranch and (zRot > -0.15)
        local showLabel = isCore or isHovered or isSelected or isArrived or matchesSearch or frontBranch
        if showLabel then
            local shortLbl = node.label or ""
            if not isCore and #shortLbl > 18 then shortLbl = shortLbl:sub(1, 16) .. ".." end
            btn.label:SetText(shortLbl)
            btn.label:ClearAllPoints()
            btn.label:SetPoint("TOP", btn, "CENTER", 0, -(rPx + 4))
            if isCore then
                btn.label:SetTextColor(0.92, 0.96, 1.00, 0.96)
            elseif isArrived or isHovered or isSelected then
                btn.label:SetTextColor(0.98, 0.97, 0.92, 1.0)
            elseif matchesSearch then
                btn.label:SetTextColor(0.40, 0.91, 0.98, 0.98)
            else
                local hemiFade = clamp((zRot + 0.15) / 0.55, 0, 1)
                local lblAlpha = clamp(hemiFade * depthFactor * dimFactor * 0.92, 0.05, 0.92)
                btn.label:SetTextColor(0.84, 0.90, 0.96, lblAlpha)
            end
            btn.label:Show()
        else
            btn.label:Hide()
        end

        btn:Show()

        if isHovered or (isArrived and not isCore and not isBranch and linger > 0.15) then
            calloutNodes[#calloutNodes + 1] = {
                node = node, sx = sx, sy = sy, zRot = zRot,
                r = isArrived and accR or node.r,
                g = isArrived and accG or node.g,
                b = isArrived and accB or node.b,
                alpha = isHovered and 1.0 or clamp(linger, 0.22, 1.0),
                priority = isHovered and 2 or 1,
            }
        end
    end
    for k = #Graph.nodes + 1, #Graph.nodeButtons do
        Graph.nodeButtons[k]:Hide()
    end

    -- 8. Render Crisp Bordered Callout Tags (up to 4, prioritized by hover & front depth)
    table.sort(calloutNodes, function(a, b)
        if a.priority ~= b.priority then return a.priority > b.priority end
        return (a.zRot or 0) > (b.zRot or 0)
    end)
    local halfW = canvasW * 0.5
    local halfH = canvasH * 0.5
    local minLeft = Graph.showTrace and (-halfW + 232) or (-halfW + 10)
    local shownCallouts = math.min(#calloutNodes, 4)
    for idx = 1, shownCallouts do
        local info = calloutNodes[idx]
        local tag = acquireGraphCallout(canvas, idx)
        local titleStr = string.upper(info.node.title or info.node.label or "")
        if #titleStr > 26 then titleStr = titleStr:sub(1, 24) .. ".." end
        local subStr = string.upper((info.node.branchLabel or info.node.branch or "") .. "  ·  " .. (info.node.kind or "NOTE"))
        tag.title:SetText(titleStr)
        tag.sub:SetText(subStr)
        local tw = (tag.title.GetUnboundedStringWidth and tag.title:GetUnboundedStringWidth()) or tag.title:GetStringWidth() or 80
        local sw = (tag.sub.GetUnboundedStringWidth and tag.sub:GetUnboundedStringWidth()) or tag.sub:GetStringWidth() or 80
        local w = clamp(math.ceil(math.max(tw, sw) + 18), 96, 196)
        tag:SetSize(w, 30)
        tag.accent:SetColorTexture(info.r, info.g, info.b, 0.95)
        tag.borderTop:SetColorTexture(info.r, info.g, info.b, 0.45)
        tag.borderBot:SetColorTexture(info.r, info.g, info.b, 0.45)
        tag.borderRgt:SetColorTexture(info.r, info.g, info.b, 0.45)
        tag:SetAlpha(info.alpha)
        tag:ClearAllPoints()
        local ox = (info.sx + w + 20 > halfW - 12) and -(w + 14) or 14
        local oy = (info.sy + 48 > halfH - 12) and -38 or 14
        local px = clamp(info.sx + ox, minLeft, halfW - w - 12)
        local py = clamp(info.sy + oy, -halfH + 12, halfH - 44)
        tag:SetPoint("BOTTOMLEFT", canvas, "CENTER", px, py)
        tag:Show()
    end
    for k = shownCallouts + 1, #Graph.callouts do
        Graph.callouts[k]:Hide()
    end
end

-- ---------------------------------------------------------------------------
-- Tab 3: People Talked To Ledger & Character Dossier
-- ---------------------------------------------------------------------------

local function personMatchesFilter(entry)
    local f = State.peopleFilter or "players"
    local isNpc = Reader:IsNpcEntry(entry)
    if f == "players" then
        return not isNpc
    elseif f == "npcs" then
        return isNpc
    elseif f == "recent" then
        return (not isNpc) and (entry.interactions or 0) > 0 and (nowEpoch() - (entry.lastSeen or 0)) <= 86400 * 3
    elseif f == "friends" then
        return (not isNpc) and entry.addedFriend == true
    elseif f == "allies" then
        return entry.stance == "ally" or entry.stance == "friendly"
    elseif f == "rivals" then
        return entry.stance == "rival"
    elseif f == "guilds" then
        return (not isNpc) and type(entry.guild) == "string" and trim(entry.guild) ~= ""
    end
    return true
end

renderPersonDossier = function(personKey)
    local d = UI.peopleDossier
    if not d then return end
    local store = getPeopleStore()
    local entry = personKey and store[personKey]
    for _, ln in ipairs(UI.logLines) do ln:Hide() end

    if not entry then
        d.content:Hide()
        d.empty:Show()
        return
    end
    d.empty:Hide()
    d.content:Show()
    State.selectedPersonKey = personKey

    local cr, cg, cb = classRGB(entry.classFile)
    setClassIcon(d.icon, entry.classFile, entry.race)
    d.name:SetText(entry.name or "")
    d.name:SetTextColor(cr, cg, cb, 1)

    local isNpc = Reader:IsNpcEntry(entry)
    local subParts = {}
    subParts[#subParts + 1] = isNpc and "|cffe6b355[NPC / Lore]|r" or "|cff6be3f5[Player]|r"
    if entry.race and entry.race ~= "" then subParts[#subParts + 1] = entry.race end
    if entry.className and entry.className ~= "" then subParts[#subParts + 1] = entry.className end
    if entry.level and entry.level > 0 then subParts[#subParts + 1] = "Lv " .. tostring(entry.level) end
    if entry.guild and entry.guild ~= "" then subParts[#subParts + 1] = "<" .. entry.guild .. ">" end
    if entry.faction and entry.faction ~= "" then subParts[#subParts + 1] = entry.faction end
    if entry.addedFriend == true then
        subParts[#subParts + 1] = "|cff6be3f5[" .. (entry.friendTag or FRIEND_TAG) .. "]|r"
    end
    d.subtitle:SetText(#subParts > 0 and table.concat(subParts, "  ·  ") or (isNpc and "NPC / Lore" or "Adventurer"))

    local zoneStr = (entry.zone and entry.zone ~= "") and entry.zone or "Unknown zone"
    d.stats:SetText(string.format(
        "Last seen: %s (%s)  ·  First met: %s  ·  %d msg%s",
        zoneStr,
        formatRelativeTime(entry.lastSeen),
        formatRelativeTime(entry.firstSeen),
        entry.interactions or 0,
        (entry.interactions or 0) == 1 and "" or "s"
    ))

    local stanceKey = entry.stance or "unknown"
    local sm = STANCE_META[stanceKey] or STANCE_META.unknown
    d.stanceBtn:SetLabel("Stance: " .. sm.label)
    d.stanceBtn.text:SetTextColor(sm.r, sm.g, sm.b, 1)

    if entry.articleId and State.articleById[entry.articleId] then
        d.loreBtn.targetArticleId = entry.articleId
        d.loreBtn:Show()
    else
        d.loreBtn:Hide()
    end

    -- Companion Memory Summary block (dynamic vertical layout)
    local topY = -88
    if type(entry.summary) == "string" and trim(entry.summary) ~= "" then
        d.memoryBox:ClearAllPoints()
        d.memoryBox:SetPoint("TOPLEFT", d.content, "TOPLEFT", 10, topY)
        d.memoryBox:SetPoint("TOPRIGHT", d.content, "TOPRIGHT", -10, topY)
        local memW = math.max(200, (d.content:GetWidth() or 570) - 36)
        d.memoryText:SetWidth(memW)
        d.memoryText:SetText(entry.summary)
        local mh = math.max(18, math.ceil(d.memoryText:GetStringHeight() or 18))
        d.memoryBox:SetHeight(mh + 26)
        d.memoryBox:Show()
        topY = topY - (mh + 34)
    else
        d.memoryBox:Hide()
    end

    -- Personal Note Editor
    d.noteHolder:ClearAllPoints()
    d.noteHolder:SetPoint("TOPLEFT", d.content, "TOPLEFT", 10, topY)
    d.noteHolder:SetPoint("TOPRIGHT", d.content, "TOPRIGHT", -10, topY)
    if not d.noteEdit:HasFocus() then
        d.noteEdit:SetText(entry.note or "")
        d.noteEdit:SetCursorPosition(0)
    end
    topY = topY - 46

    -- Recent Conversation Log
    d.logHeader:ClearAllPoints()
    d.logHeader:SetPoint("TOPLEFT", d.content, "TOPLEFT", 12, topY)
    local lines = type(entry.recentLines) == "table" and entry.recentLines or {}
    d.logHeader:SetText(string.format("Conversation History (%d)", #lines))

    d.logScroll:ClearAllPoints()
    d.logScroll:SetPoint("TOPLEFT", d.content, "TOPLEFT", 10, topY - 18)
    d.logScroll:SetPoint("BOTTOMRIGHT", d.content, "BOTTOMRIGHT", -16, 10)

    local logW = math.max(260, (d.logScroll:GetWidth() or 540) - 10)
    local y = 4
    local rr, rg, rb = rimRGB()
    local bR, bG, bB = bodyRGB()

    if #lines == 0 then
        local fs = UI.logLines[1]
        if not fs then
            fs = createFontString(d.logBody, 9.5, 0.58, 0.58, 0.56, false, "LEFT")
            fs:SetWordWrap(true)
            UI.logLines[1] = fs
        end
        fs:SetWidth(logW - 8)
        fs:ClearAllPoints()
        fs:SetPoint("TOPLEFT", d.logBody, "TOPLEFT", 4, -4)
        fs:SetText("No recent chat lines logged yet for " .. (entry.name or "this player") .. ".")
        fs:Show()
        y = 28
    else
        -- Show newest at bottom (chronological)
        for idx, ln in ipairs(lines) do
            local fs = UI.logLines[idx]
            if not fs then
                fs = createFontString(d.logBody, 9.5, bR, bG, bB, false, "LEFT")
                fs:SetWordWrap(true)
                fs:SetJustifyV("TOP")
                if fs.SetSpacing then fs:SetSpacing(2) end
                UI.logLines[idx] = fs
            end
            local cs = CHANNEL_STYLE[ln.channel or "SAY"] or CHANNEL_STYLE.SAY
            local clockStr = "|cff7c808a[" .. formatClock(ln.ts) .. "]|r "
            local chanStr = hexColor(cs.r, cs.g, cs.b) .. "[" .. cs.tag .. "]|r "
            local dirStr
            if ln.dir == "out" then
                dirStr = hexColor(rr, rg, rb) .. "You ->|r "
            else
                dirStr = hexColor(cr, cg, cb) .. "<- " .. escapePipes(entry.name or "") .. ":|r "
            end
            fs:SetWidth(logW - 10)
            fs:ClearAllPoints()
            fs:SetPoint("TOPLEFT", d.logBody, "TOPLEFT", 4, -y)
            fs:SetText(clockStr .. chanStr .. dirStr .. escapePipes(ln.text or ""))
            fs:Show()
            local h = math.max(15, math.ceil(fs:GetStringHeight() or 15))
            y = y + h + 6
        end
    end

    d.logBody:SetWidth(logW)
    d.logBody:SetHeight(math.max(40, y + 6))
    d.logScroll:Refresh()
    local range = d.logScroll:GetVerticalScrollRange() or 0
    if range > 0 then
        d.logScroll:SetVerticalScroll(range)
        d.logScroll:Refresh()
    end
end

refreshPeopleList = function()
    local list = UI.peopleList
    if not list then return end
    for _, card in ipairs(UI.peopleCards) do card:Hide() end

    local all = getSortedPeople()
    local needle = string.lower(trim(State.searchText or ""))
    local filtered = {}
    for _, item in ipairs(all) do
        local e = item.data
        local matchSearch = (needle == "")
            or string.find(string.lower(e.name or ""), needle, 1, true)
            or string.find(string.lower(e.guild or ""), needle, 1, true)
            or string.find(string.lower(e.zone or ""), needle, 1, true)
            or string.find(string.lower(e.note or ""), needle, 1, true)
            or string.find(string.lower(e.summary or ""), needle, 1, true)
        if matchSearch and personMatchesFilter(e) then
            filtered[#filtered + 1] = item
        end
    end

    if UI.peopleCountLabel then
        UI.peopleCountLabel:SetText(string.format("Showing %d of %d tracked", #filtered, #all))
    end

    if #filtered > 0 then
        local selectedValid = false
        for _, item in ipairs(filtered) do
            if item.key == State.selectedPersonKey then selectedValid = true; break end
        end
        if not selectedValid then
            State.selectedPersonKey = filtered[1].key
        end
    end

    local cardW = math.max(240, (list.scroll:GetWidth() or 294) - 6)
    local y = 4
    local rr, rg, rb = rimRGB()
    for idx, item in ipairs(filtered) do
        local card = UI.peopleCards[idx]
        if not card then
            card = CreateFrame("Button", nil, list.body)
            card:SetHeight(56)
            card:EnableMouse(true)
            card:RegisterForClicks("LeftButtonUp")
            applyInsetChrome(card, 0.048, 0.052, 0.066, 0.90)

            card.accent = card:CreateTexture(nil, "ARTWORK")
            card.accent:SetWidth(3)
            card.accent:SetPoint("TOPLEFT", card, "TOPLEFT", 2, -2)
            card.accent:SetPoint("BOTTOMLEFT", card, "BOTTOMLEFT", 2, 2)

            card.hi = card:CreateTexture(nil, "ARTWORK")
            card.hi:SetColorTexture(1, 0.80, 0.42, 0.08)
            card.hi:SetAllPoints(card.bg)
            card.hi:Hide()

            card.icon = card:CreateTexture(nil, "ARTWORK")
            card.icon:SetSize(28, 28)
            card.icon:SetPoint("LEFT", card, "LEFT", 10, 0)

            card.name = createFontString(card, 10.5, nil, nil, nil, false, "LEFT")
            card.name:SetPoint("TOPLEFT", card, "TOPLEFT", 44, -6)
            card.name:SetPoint("RIGHT", card, "RIGHT", -56, 0)
            card.name:SetWordWrap(false)

            card.msgs = createFontString(card, 8.2, rr, rg, rb, false, "RIGHT")
            card.msgs:SetPoint("TOPRIGHT", card, "TOPRIGHT", -7, -7)

            card.line2 = createFontString(card, 8.5, 0.78, 0.78, 0.74, false, "LEFT")
            card.line2:SetPoint("TOPLEFT", card, "TOPLEFT", 44, -22)
            card.line2:SetPoint("RIGHT", card, "RIGHT", -8, 0)
            card.line2:SetWordWrap(false)

            card.line3 = createFontString(card, 8, 0.56, 0.58, 0.62, false, "LEFT")
            card.line3:SetPoint("TOPLEFT", card, "TOPLEFT", 44, -37)
            card.line3:SetPoint("RIGHT", card, "RIGHT", -60, 0)
            card.line3:SetWordWrap(false)

            card.stance = createFontString(card, 8, 0.62, 0.62, 0.60, false, "RIGHT")
            card.stance:SetPoint("BOTTOMRIGHT", card, "BOTTOMRIGHT", -7, 7)

            card:SetScript("OnEnter", function(self) self.hi:Show() end)
            card:SetScript("OnLeave", function(self) self.hi:Hide() end)
            card:SetScript("OnClick", function(self)
                if self.personKey then
                    State.selectedPersonKey = self.personKey
                    refreshPeopleList()
                    renderPersonDossier(self.personKey)
                end
            end)
            UI.peopleCards[idx] = card
        end

        local e = item.data
        local cr, cg, cb = classRGB(e.classFile)
        local isSelected = (State.selectedPersonKey == item.key)
        card.personKey = item.key
        card:SetWidth(cardW)
        card:ClearAllPoints()
        card:SetPoint("TOPLEFT", list.body, "TOPLEFT", 2, -y)
        card.accent:SetColorTexture(cr, cg, cb, 0.92)
        if isSelected then
            card.bg:SetColorTexture(0.12, 0.11, 0.085, 0.96)
        else
            card.bg:SetColorTexture(0.048, 0.052, 0.066, 0.88)
        end
        setClassIcon(card.icon, e.classFile, e.race)
        card.name:SetText(e.name or "")
        card.name:SetTextColor(cr, cg, cb, 1)
        card.msgs:SetText(string.format("%d msg%s", e.interactions or 0, (e.interactions or 0) == 1 and "" or "s"))

        local isNpc = Reader:IsNpcEntry(e)
        local metaParts = {}
        metaParts[#metaParts + 1] = isNpc and "|cffe6b355NPC|r" or "|cff6be3f5Player|r"
        if e.race and e.race ~= "" then metaParts[#metaParts + 1] = e.race end
        if e.level and e.level > 0 then metaParts[#metaParts + 1] = "Lv " .. tostring(e.level) end
        if e.guild and e.guild ~= "" then metaParts[#metaParts + 1] = "<" .. e.guild .. ">" end
        card.line2:SetText(table.concat(metaParts, " · "))

        local z = (e.zone and e.zone ~= "") and e.zone or "Azeroth"
        card.line3:SetText(z .. " · " .. formatRelativeTime(e.lastSeen))

        local sm = STANCE_META[e.stance or "unknown"] or STANCE_META.unknown
        if e.addedFriend == true then
            card.stance:SetText(e.friendTag or FRIEND_TAG)
            card.stance:SetTextColor(0.42, 0.88, 0.96, 1)
        else
            card.stance:SetText(sm.label)
            card.stance:SetTextColor(sm.r, sm.g, sm.b, 1)
        end
        card:Show()
        y = y + 60
    end

    list.empty:SetShown(#filtered == 0)
    list.body:SetWidth(cardW)
    list.body:SetHeight(math.max(40, y + 6))
    list.scroll:Refresh()
    renderPersonDossier(State.selectedPersonKey)
end

-- ---------------------------------------------------------------------------
-- Tab 4: Live Companion Subagent Inspector
-- ---------------------------------------------------------------------------

local function refreshSubagentPortrait()
    local sub = UI.subagent
    if not (sub and sub.model) then return end
    local model = sub.model
    if model.SetUnit then pcall(model.SetUnit, model, "player") end
    if model.SetPortraitZoom then pcall(model.SetPortraitZoom, model, 0.65) end
    if model.SetCamDistanceScale then pcall(model.SetCamDistanceScale, model, 1.08) end
    if model.SetPosition then pcall(model.SetPosition, model, 0, 0, -0.04) end
    if model.SetFacing then pcall(model.SetFacing, model, 0.16) end
    local stateKey = computeEffectiveVisualState()
    local wantAnim = (stateKey == "speaking") and ANIM_TALK or ANIM_IDLE
    State.portraitAnim = wantAnim
    if model.SetAnimation then pcall(model.SetAnimation, model, wantAnim) end
end

refreshSubagentTab = function()
    local sub = UI.subagent
    if not sub then return end

    local stateKey, stateLabel, stateCol = computeEffectiveVisualState()
    local rp = getRoleplay()
    local act = State.activity
    local rr, rg, rb = rimRGB()

    local compName = (State.feed and State.feed.companionName)
        or safeStr(pcall1(_G.UnitName, "player"))
        or "Companion"
    sub.nameText:SetText(compName)

    local friendlyStatus = (stateKey == "listening" and "Listening for voice...")
        or (stateKey == "thinking" and "Reasoning & recalling...")
        or (stateKey == "tool" and "Running companion tool...")
        or (stateKey == "speaking" and "Speaking response...")
        or (stateKey == "paused" and "Roleplay Paused")
        or (stateKey == "error" and "Turn encountered an error")
        or "Standing By"
    sub.stateText:SetText(friendlyStatus)
    sub.stateText:SetTextColor(stateCol[1], stateCol[2], stateCol[3], 1)

    -- Update portrait animation if speaking state toggled
    local wantAnim = (stateKey == "speaking") and ANIM_TALK or ANIM_IDLE
    if wantAnim ~= State.portraitAnim and sub.model and sub.model.SetAnimation then
        State.portraitAnim = wantAnim
        pcall(sub.model.SetAnimation, sub.model, wantAnim)
    end

    -- Roleplay Stance card (includes Roleplay ACTIVE/PAUSED + Guild stance + quick toggle buttons)
    local rpActive = rp.roleplayActive ~= false
    sub.rpLine:SetText(
        "Roleplay:  " .. (rpActive and "|cff4ce080ACTIVE|r" or "|cffd49b4aPAUSED|r")
    )
    sub.rpToggleBtn:SetLabel(rpActive and "Pause RP" or "Resume RP")

    local lfg = rp.lookingForGuild == true
    local styleLabel = DECLINE_STYLE_LABELS[rp.guildDeclineStyle] or "Gruff decline"
    sub.guildLine:SetText(
        "Looking for Guild:  " .. (lfg and "|cff4ce080YES (Open)|r" or ("|cffe8a84aNO (" .. styleLabel .. ")|r"))
    )
    sub.guildNote:SetText(
        (rp.guildNote and trim(rp.guildNote) ~= "")
            and ("Note: " .. rp.guildNote)
            or "No custom guild or RP note set."
    )

    -- Capabilities / Skills grid
    local skillList = (State.feed and type(State.feed.skills) == "table" and #State.feed.skills > 0)
        and State.feed.skills or DEFAULT_SKILLS
    local activeSkillMap = {}
    if computeLingerIntensity() > 0.05 then
        for _, s in ipairs(act.activeSkills or {}) do
            activeSkillMap[string.lower(s)] = true
        end
    end
    for _, pill in ipairs(UI.subSkillPills) do pill:Hide() end
    local maxSkills = math.min(#skillList, 10)
    for idx = 1, maxSkills do
        local rawSkill = skillList[idx]
        local skillId, skillName
        if type(rawSkill) == "table" then
            skillId = trim(tostring(rawSkill.id or rawSkill.name or rawSkill.label or ""))
            skillName = trim(tostring(rawSkill.label or rawSkill.id or rawSkill.name or ""))
        else
            skillId = trim(tostring(rawSkill or ""))
            skillName = skillId
        end
        local pill = UI.subSkillPills[idx]
        if not pill then
            pill = CreateFrame("Frame", nil, sub.skillsBox)
            pill:SetSize(120, 22)
            applyInsetChrome(pill, 0.045, 0.050, 0.068, 0.90)
            pill.glow = pill:CreateTexture(nil, "BORDER")
            pill.glow:SetAllPoints(pill.bg)
            pill.glow:SetColorTexture(0.58, 0.36, 0.98, 0.24)
            pill.glow:Hide()
            pill.text = createFontString(pill, 8.4, 0.80, 0.82, 0.86, false, "CENTER")
            pill.text:SetPoint("LEFT", pill, "LEFT", 4, 0)
            pill.text:SetPoint("RIGHT", pill, "RIGHT", -4, 0)
            pill.text:SetWordWrap(false)
            UI.subSkillPills[idx] = pill
        end
        local col = (idx - 1) % 2
        local row = math.floor((idx - 1) / 2)
        pill:ClearAllPoints()
        pill:SetPoint("TOPLEFT", sub.skillsBox, "TOPLEFT", 10 + col * 128, -28 - row * 26)
        local isLit = (activeSkillMap[string.lower(skillId)] == true) or (activeSkillMap[string.lower(skillName)] == true)
        pill.glow:SetShown(isLit)
        if isLit then
            pill.text:SetTextColor(0.88, 0.78, 1.00, 1)
        else
            pill.text:SetTextColor(0.76, 0.78, 0.82, 0.92)
        end
        pill.text:SetText(skillName)
        pill:Show()
    end

    -- Active / Last Turn card
    sub.turnPhase:SetText("[" .. stateLabel .. "]")
    sub.turnPhase:SetTextColor(stateCol[1], stateCol[2], stateCol[3], 1)
    sub.turnMeta:SetText(
        (act.trigger ~= "" and ("via " .. act.trigger) or "")
        .. (act.latencyMs and ("  ·  " .. tostring(math.floor(act.latencyMs)) .. " ms") or "")
    )
    sub.turnPrompt:SetText(act.prompt ~= "" and act.prompt or "No companion turn recorded yet. Speak to your companion or click Demo.")

    -- Supplied Knowledge Packet chips (clickable -> Reader!)
    for _, chip in ipairs(UI.subPacketChips) do chip:Hide() end
    local refs = act.suppliedRefs or {}
    if #refs == 0 then
        sub.packetEmpty:Show()
    else
        sub.packetEmpty:Hide()
        local x = 104
        local maxX = (sub.turnCard:GetWidth() or 620) - 10
        for idx, ref in ipairs(refs) do
            local chip = UI.subPacketChips[idx]
            if not chip then
                chip = createFlatButton(sub.turnCard, "", 96, 19, function(self)
                    if self.targetRef and openArticleById(self.targetRef, false) then
                        selectTab("reader")
                    end
                end, 8.2)
                UI.subPacketChips[idx] = chip
            end
            local art = State.articleById[ref]
            local label = art and art.title or ref
            if #label > 20 then label = label:sub(1, 18) .. ".." end
            chip.targetRef = art and art.id or ref
            chip:SetLabel(label)
            local rawW = (chip.text.GetUnboundedStringWidth and chip.text:GetUnboundedStringWidth()) or chip.text:GetStringWidth() or 68
            local w = clamp(math.ceil(rawW + 14), 60, 146)
            if x + w > maxX then break end
            chip:SetWidth(w)
            chip:ClearAllPoints()
            chip:SetPoint("TOPLEFT", sub.turnCard, "TOPLEFT", x, -74)
            chip:Show()
            x = x + w + 5
        end
    end

    local replyLines = {}
    if act.reply ~= "" then replyLines[#replyLines + 1] = act.reply end
    for _, line in ipairs(act.sentChat or {}) do
        replyLines[#replyLines + 1] = hexColor(rr, rg, rb) .. escapePipes(line) .. "|r"
    end
    sub.turnReply:SetText(#replyLines > 0 and table.concat(replyLines, "\n") or "Awaiting companion reply...")

    -- Live Action Trace Timeline
    for _, row in ipairs(UI.subTraceRows) do row:Hide() end
    local steps = act.steps or {}
    sub.traceTitle:SetText(string.format("Action Trace Timeline (%d step%s)", #steps, #steps == 1 and "" or "s"))
    local tW = math.max(300, (sub.traceScroll:GetWidth() or 596) - 6)
    local ty = 4
    for idx, st in ipairs(steps) do
        local row = UI.subTraceRows[idx]
        if not row then
            row = CreateFrame("Frame", nil, sub.traceBody)
            row:SetHeight(26)
            row.bg = row:CreateTexture(nil, "BACKGROUND")
            row.bg:SetAllPoints(row)
            row.accent = row:CreateTexture(nil, "ARTWORK")
            row.accent:SetPoint("TOPLEFT", row, "TOPLEFT", 0, -1)
            row.accent:SetPoint("BOTTOMLEFT", row, "BOTTOMLEFT", 0, 1)
            row.accent:SetWidth(2.5)
            row.num = createFontString(row, 8.2, 0.58, 0.76, 0.98, false, "LEFT")
            row.num:SetPoint("LEFT", row, "LEFT", 9, 0)
            row.num:SetWidth(86)
            row.label = createFontString(row, 8.8, 0.94, 0.94, 0.91, false, "LEFT")
            row.label:SetPoint("LEFT", row, "LEFT", 98, 0)
            row.label:SetPoint("RIGHT", row, "RIGHT", -124, 0)
            row.label:SetWordWrap(false)
            row.state = createFontString(row, 8.2, 0.36, 0.88, 0.56, false, "RIGHT")
            row.state:SetPoint("RIGHT", row, "RIGHT", -56, 0)
            row.state:SetWidth(64)
            row.ms = createFontString(row, 8.0, 0.60, 0.64, 0.70, false, "RIGHT")
            row.ms:SetPoint("RIGHT", row, "RIGHT", -8, 0)
            row.ms:SetWidth(46)
            UI.subTraceRows[idx] = row
        end
        local sLow = string.lower(st.state or "")
        local isErr = (sLow == "error" or sLow == "failed")
        local kindLabel, kr, kg, kb = Reader._stepKindStyle(st.kind, isErr)
        if idx % 2 == 0 then
            row.bg:SetColorTexture(0.064, 0.082, 0.118, 0.76)
        else
            row.bg:SetColorTexture(0.048, 0.062, 0.092, 0.60)
        end
        row.accent:SetColorTexture(kr, kg, kb, 0.96)
        row.num:SetTextColor(kr, kg, kb, 1)

        row:SetWidth(tW)
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", sub.traceBody, "TOPLEFT", 2, -ty)
        row.num:SetText(string.format("%02d  %s", st.index or idx, kindLabel))
        local headTxt = (st.title and st.title ~= "") and st.title or (st.label ~= "" and st.label or "")
        local subTxt = (st.detail and st.detail ~= "" and st.detail ~= headTxt) and st.detail or ""
        if headTxt ~= "" and subTxt ~= "" then
            row.label:SetText(escapePipes(headTxt) .. "  |cff9ab4cc· " .. escapePipes(subTxt) .. "|r")
        else
            row.label:SetText(escapePipes(headTxt ~= "" and headTxt or subTxt))
        end
        row.state:SetText(st.state or "")
        if sLow == "running" then row.state:SetTextColor(0.68, 0.48, 1.00, 1)
        elseif sLow == "supplied" then row.state:SetTextColor(0.28, 0.76, 1.00, 1)
        elseif sLow == "returned" then row.state:SetTextColor(0.24, 0.88, 0.94, 1)
        elseif isErr then row.state:SetTextColor(0.96, 0.34, 0.32, 1)
        else row.state:SetTextColor(0.32, 0.88, 0.52, 1) end
        row.ms:SetText(st.ms and ("+" .. tostring(math.floor(st.ms)) .. "ms") or "")
        row:Show()
        ty = ty + 29
    end
    sub.traceBody:SetWidth(tW)
    sub.traceBody:SetHeight(math.max(36, ty + 6))
    sub.traceScroll:Refresh()

    -- Recent Turns History
    for _, row in ipairs(UI.subRecentRows) do row:Hide() end
    sub.recentTitle:SetText(string.format("Recent Turns (%d)", #State.recentTurns))
    local rW = math.max(300, (sub.recentScroll:GetWidth() or 596) - 6)
    local ry = 2
    for idx, turn in ipairs(State.recentTurns) do
        local row = UI.subRecentRows[idx]
        if not row then
            row = CreateFrame("Frame", nil, sub.recentBody)
            row:SetHeight(20)
            row.clock = createFontString(row, 8.2, 0.56, 0.58, 0.62, false, "LEFT")
            row.clock:SetPoint("LEFT", row, "LEFT", 6, 0)
            row.clock:SetWidth(42)
            row.prompt = createFontString(row, 8.8, 0.86, 0.86, 0.84, false, "LEFT")
            row.prompt:SetPoint("LEFT", row, "LEFT", 50, 0)
            row.prompt:SetPoint("RIGHT", row, "RIGHT", -116, 0)
            row.prompt:SetWordWrap(false)
            row.meta = createFontString(row, 8.2, 0.62, 0.70, 0.82, false, "RIGHT")
            row.meta:SetPoint("RIGHT", row, "RIGHT", -6, 0)
            row.meta:SetWidth(108)
            UI.subRecentRows[idx] = row
        end
        row:SetWidth(rW)
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", sub.recentBody, "TOPLEFT", 2, -ry)
        row.clock:SetText("[" .. formatClock(turn.ts) .. "]")
        row.prompt:SetText(turn.prompt or "")
        row.meta:SetText(string.format("%d refs · %s", turn.refsCount or 0, turn.latencyMs and (math.floor(turn.latencyMs) .. "ms") or turn.status))
        row:Show()
        ry = ry + 22
    end
    sub.recentBody:SetWidth(rW)
    sub.recentBody:SetHeight(math.max(24, ry + 4))
    sub.recentScroll:Refresh()
end

-- ---------------------------------------------------------------------------
-- Header Thinking Pill & Chat Header Quick Button
-- ---------------------------------------------------------------------------

refreshHeaderStatus = function()
    local f = UI.frame
    if not f then return end
    local stateKey, label, col = computeEffectiveVisualState()
    f.pillLabel:SetText(label)
    f.pillLabel:SetTextColor(col[1], col[2], col[3], 1)
    f.pillDot:SetVertexColor(col[1], col[2], col[3], 1)
    for _, bar in ipairs(f.pillWaves) do
        bar:SetColorTexture(col[1], col[2], col[3], 0.90)
    end
    local compName = (State.feed and State.feed.companionName)
        or safeStr(pcall1(_G.UnitName, "player"))
        or "Companion"
    f.subtitle:SetText(string.format("%s  ·  %d notes", compName, #State.articles))
end

local CHAT_ICON_DIR = "Interface\\AddOns\\" .. addonName .. "\\media\\chat-icons\\"
local TEX_RP_CHAT = CHAT_ICON_DIR .. "roleplay.tga"
local TEX_READER_HEADER = CHAT_ICON_DIR .. "reader.tga"

refreshChatButtonVisual = function()
    local btn = UI.chatBtn
    if btn then
        local stateKey, _, col = computeEffectiveVisualState()
        if stateKey == "idle" then
            btn.statusDot:Hide()
            if btn.dotBg then btn.dotBg:Hide() end
        else
            if btn.dotBg then btn.dotBg:Show() end
            btn.statusDot:SetVertexColor(col[1], col[2], col[3], 0.98)
            btn.statusDot:Show()
        end
    end

    local rpBtn = UI.rpChatBtn
    if rpBtn then
        local rp = getRoleplay()
        local active = rp.roleplayActive ~= false
        if active then
            if rpBtn.icon.SetDesaturated then rpBtn.icon:SetDesaturated(false) end
            rpBtn.icon:SetVertexColor(1, 1, 1, 1)
            if rpBtn.activeGlow then rpBtn.activeGlow:Show() end
            if rpBtn.slash then rpBtn.slash:Hide() end
            if rpBtn.dotBg then rpBtn.dotBg:Show() end
            if rpBtn.statusDot then
                rpBtn.statusDot:SetVertexColor(0.22, 0.96, 0.48, 1.0)
                rpBtn.statusDot:Show()
            end
        else
            if rpBtn.icon.SetDesaturated then rpBtn.icon:SetDesaturated(true) end
            rpBtn.icon:SetVertexColor(0.58, 0.56, 0.54, 0.36)
            if rpBtn.activeGlow then rpBtn.activeGlow:Hide() end
            if rpBtn.slash then rpBtn.slash:Show() end
            if rpBtn.dotBg then rpBtn.dotBg:Hide() end
            if rpBtn.statusDot then
                rpBtn.statusDot:Hide()
            end
        end
    end
end

local chatHooksInstalled = false
local lastChatBtnLayoutSig = nil

local function buildHeaderTileFrame(button, skin)
    local art = CreateFrame("Frame", nil, button)
    art:EnableMouse(false)
    art:SetPoint("CENTER", button, "CENTER", 0, 0)

    local bg = art:CreateTexture(nil, "BACKGROUND", nil, -1)
    bg:SetAllPoints(art)
    bg:SetColorTexture(0.05, 0.04, 0.03, 0.95)
    art.bg = bg

    if skin and type(skin.SmallBorder) == "function" then
        art.rim = skin:SmallBorder(art)
    end
    button.artFrame = art
    return art
end

local function applyHeaderStripMetrics(self, artW, artH, seam, _, px)
    local art = self.artFrame
    if not art then return end
    local p = px or 1
    local inset = math.max(1, p)
    art:SetSize(math.max(4, artW), math.max(4, artH))
    art:ClearAllPoints()
    art:SetPoint("CENTER", self, "CENTER", (seam or 0) * 0.5, 0.5 * p)
    if self.icon then
        local iconSz = math.max(4, math.min(artW, artH) - 2 * inset)
        self.icon:ClearAllPoints()
        self.icon:SetSize(iconSz, iconSz)
        self.icon:SetPoint("CENTER", art, "CENTER", 0, 0)
    end
    if self.activeGlow then
        self.activeGlow:ClearAllPoints()
        self.activeGlow:SetPoint("TOPLEFT", art, "TOPLEFT", inset, -inset)
        self.activeGlow:SetPoint("BOTTOMRIGHT", art, "BOTTOMRIGHT", -inset, inset)
    end
    if self.slash then
        self.slash:SetSize(math.max(6, math.min(artW, artH) * 0.82), math.max(1.4, p * 1.8))
    end
    if self.dotBg and self.statusDot then
        local bgSz = math.max(3.5, p * 4.5)
        local dotSz = math.max(2.2, p * 2.8)
        self.dotBg:SetSize(bgSz, bgSz)
        self.dotBg:ClearAllPoints()
        self.dotBg:SetPoint("BOTTOMRIGHT", art, "BOTTOMRIGHT", -inset, inset)
        self.statusDot:SetSize(dotSz, dotSz)
        self.statusDot:ClearAllPoints()
        self.statusDot:SetPoint("CENTER", self.dotBg, "CENTER", 0, 0)
    end
end

local function findLeftHeaderAnchor(panel)
    local tts = _G.TextToSpeechButton
    if tts and tts:IsShown() and tts:GetParent() == panel then
        return tts, 2
    end
    local voice = _G.ChatFrameChannelButton
    if voice and voice:IsShown() and voice:GetParent() == panel then
        return voice, 2
    end
    local dock = _G.GeneralDockManager
    if dock then
        if dock.overflowButton and dock.overflowButton:IsShown() then
            return dock.overflowButton, 4
        end
        local lastTab = nil
        for _, chat in ipairs(dock.DOCKED_CHAT_FRAMES or {}) do
            local tab = _G[chat:GetName() .. "Tab"]
            if tab and tab:IsShown() then lastTab = tab end
        end
        if lastTab then return lastTab, 4 end
    end
    return nil, 0
end

function Reader:UpdateChatButton()
    local rp = getRoleplay()
    local skin = ns.DarkSkin
    local panel = skin and skin.chatPanel
    if not panel then return end

    if not chatHooksInstalled then
        chatHooksInstalled = true
        if type(skin.LayoutChat) == "function" then
            hooksecurefunc(skin, "LayoutChat", function() Reader:UpdateChatButton() end)
        end
        if type(skin.FitChatIconStrip) == "function" then
            hooksecurefunc(skin, "FitChatIconStrip", function() refreshChatButtonVisual() end)
        end
    end

    local tabH = (skin.ChatSetting and tonumber(skin:ChatSetting("tabHeight"))) or 18
    local sz = clamp(math.floor(tabH + 0.5), 16, 26)
    local showReaderBtn = rp.readerChatButton ~= false
    local inStrip = skin.chatIconStrip and skin.chatIconStrip:IsShown()
        and ns.NativeActionBars and type(ns.NativeActionBars.LayoutMicroMenu) == "function"
    local anchor, anchorGap = findLeftHeaderAnchor(panel)

    -- 1. Proactive Roleplay Toggle Button (matches micro-menu tile cells in chatIconStrip)
    local rpBtn = UI.rpChatBtn
    if not rpBtn then
        rpBtn = CreateFrame("Button", "SquanchOnRoleplayChatButton", panel)
        rpBtn:EnableMouse(true)
        rpBtn:RegisterForClicks("LeftButtonUp", "RightButtonUp")

        local art = buildHeaderTileFrame(rpBtn, skin)

        local activeGlow = art:CreateTexture(nil, "BACKGROUND", nil, 0)
        activeGlow:SetColorTexture(0.14, 0.52, 0.28, 0.14)
        rpBtn.activeGlow = activeGlow

        local icon = art:CreateTexture(nil, "ARTWORK")
        icon:SetTexture(TEX_RP_CHAT)
        icon:SetTexCoord(0, 1, 0, 1)
        rpBtn.icon = icon

        local slash = art:CreateTexture(nil, "OVERLAY", nil, 1)
        slash:SetTexture(TEX_WHITE)
        slash:SetVertexColor(0.96, 0.24, 0.24, 0.96)
        slash:SetPoint("CENTER", art, "CENTER", 0, 0)
        if slash.SetRotation then slash:SetRotation(-math.pi / 4) end
        slash:Hide()
        rpBtn.slash = slash

        local dotBg = art:CreateTexture(nil, "OVERLAY", nil, 2)
        dotBg:SetTexture(TEX_WHITE)
        dotBg:SetVertexColor(0.02, 0.04, 0.03, 0.94)
        rpBtn.dotBg = dotBg

        local dot = art:CreateTexture(nil, "OVERLAY", nil, 3)
        dot:SetTexture(TEX_WHITE)
        rpBtn.statusDot = dot

        local hi = art:CreateTexture(nil, "OVERLAY", nil, 4)
        hi:SetColorTexture(1, 0.86, 0.50, 0.22)
        hi:SetAllPoints(art)
        hi:Hide()
        rpBtn.hi = hi

        rpBtn.ApplyStripMetrics = applyHeaderStripMetrics

        rpBtn:SetScript("OnEnter", function(self)
            self.hi:Show()
            if _G.GameTooltip then
                local r, g, b = rimRGB()
                local cfg = getRoleplay()
                local on = cfg.roleplayActive ~= false
                _G.GameTooltip:SetOwner(self, "ANCHOR_TOP")
                _G.GameTooltip:SetText(
                    on and "Proactive Roleplay: ON" or "Proactive Roleplay: PAUSED",
                    on and 0.32 or 0.94,
                    on and 0.92 or 0.36,
                    on and 0.56 or 0.34
                )
                _G.GameTooltip:AddLine(
                    on and "Companion will talk, react, and roleplay proactively."
                        or "Companion roleplay and proactive chatter are paused.",
                    0.88, 0.88, 0.84, true
                )
                _G.GameTooltip:AddLine("Left-click: Toggle  |  Right-click: Roleplay Settings", r, g, b, true)
                _G.GameTooltip:Show()
            end
        end)
        rpBtn:SetScript("OnLeave", function(self)
            self.hi:Hide()
            if _G.GameTooltip then _G.GameTooltip:Hide() end
        end)
        rpBtn:SetScript("OnClick", function(_, mouseBtn)
            if mouseBtn == "RightButton" then
                if ns.OptionsWindow and type(ns.OptionsWindow.Open) == "function" then
                    ns.OptionsWindow:Open("roleplay")
                end
                return
            end
            local cfg = getRoleplay()
            local nextState = not (cfg.roleplayActive ~= false)
            if type(ns.SetRoleplaySetting) == "function" then
                ns:SetRoleplaySetting("roleplayActive", nextState, false)
            end
            chatNotice(nextState and "Proactive roleplay ENABLED." or "Proactive roleplay PAUSED.")
        end)
        UI.rpChatBtn = rpBtn
    end

    rpBtn:SetParent(panel)
    rpBtn:SetFrameStrata("LOW")
    rpBtn:SetFrameLevel(panel:GetFrameLevel() + 10)
    if not inStrip then
        rpBtn:SetSize(sz, sz)
        rpBtn:ApplyStripMetrics(sz - 4, sz - 4, 0, 1, 1)
        rpBtn:ClearAllPoints()
        if anchor then
            rpBtn:SetPoint("LEFT", anchor, "RIGHT", anchorGap, 0)
        else
            rpBtn:SetPoint("TOPLEFT", panel, "TOPLEFT", 120, -1)
        end
    end
    rpBtn:Show()

    -- 2. Knowledge Reader Button (matches micro-menu tile cells in chatIconStrip)
    local btn = UI.chatBtn
    if showReaderBtn then
        if not btn then
            btn = CreateFrame("Button", "SquanchOnReaderChatButton", panel)
            btn:EnableMouse(true)
            btn:RegisterForClicks("LeftButtonUp", "RightButtonUp")

            local art = buildHeaderTileFrame(btn, skin)

            local icon = art:CreateTexture(nil, "ARTWORK")
            icon:SetTexture(TEX_READER_HEADER)
            icon:SetTexCoord(0, 1, 0, 1)
            icon:SetVertexColor(1, 1, 1, 1)
            btn.icon = icon

            local dotBg = art:CreateTexture(nil, "OVERLAY", nil, 2)
            dotBg:SetTexture(TEX_WHITE)
            dotBg:SetVertexColor(0.02, 0.04, 0.03, 0.94)
            dotBg:Hide()
            btn.dotBg = dotBg

            local dot = art:CreateTexture(nil, "OVERLAY", nil, 3)
            dot:SetTexture(TEX_WHITE)
            dot:Hide()
            btn.statusDot = dot

            local hi = art:CreateTexture(nil, "OVERLAY", nil, 4)
            hi:SetColorTexture(1, 0.86, 0.50, 0.22)
            hi:SetAllPoints(art)
            hi:Hide()
            btn.hi = hi

            btn.ApplyStripMetrics = applyHeaderStripMetrics

            btn:SetScript("OnEnter", function(self)
                self.hi:Show()
                if _G.GameTooltip then
                    local r, g, b = rimRGB()
                    local _, stateLabel = computeEffectiveVisualState()
                    local cfg = getRoleplay()
                    _G.GameTooltip:SetOwner(self, "ANCHOR_TOP")
                    _G.GameTooltip:SetText("Knowledge Reader (/sqreader)", r, g, b)
                    _G.GameTooltip:AddLine("Left-click: Reader  |  Right-click: Graph  |  Shift-click: People", 0.88, 0.88, 0.84, true)
                    _G.GameTooltip:AddLine(
                        string.format("Status: %s  ·  RP: %s  ·  Guild: %s",
                            stateLabel,
                            cfg.roleplayActive ~= false and "Active" or "Paused",
                            cfg.lookingForGuild and "Looking" or "Solo"
                        ),
                        0.66, 0.72, 0.80, true
                    )
                    _G.GameTooltip:Show()
                end
            end)
            btn:SetScript("OnLeave", function(self)
                self.hi:Hide()
                if _G.GameTooltip then _G.GameTooltip:Hide() end
            end)
            btn:SetScript("OnClick", function(_, mouseBtn)
                if _G.IsShiftKeyDown and _G.IsShiftKeyDown() then
                    ns:OpenCompanionReader("people")
                elseif mouseBtn == "RightButton" then
                    ns:OpenCompanionReader("graph")
                else
                    ns:ToggleCompanionReader("reader")
                end
            end)
            UI.chatBtn = btn
        end

        btn:SetParent(panel)
        btn:SetFrameStrata("LOW")
        btn:SetFrameLevel(panel:GetFrameLevel() + 10)
        if not inStrip then
            btn:SetSize(sz, sz)
            btn:ApplyStripMetrics(sz - 4, sz - 4, 0, 1, 1)
            btn:ClearAllPoints()
            btn:SetPoint("LEFT", rpBtn, "RIGHT", 2, 0)
        end
        btn:Show()
    elseif btn then
        btn:Hide()
    end

    refreshChatButtonVisual()

    -- Reflow the unified micro-menu icon strip cleanly around our buttons.
    local sig = tostring(sz) .. ":" .. tostring(showReaderBtn) .. ":" .. tostring(inStrip) .. ":" .. tostring(anchor)
    if sig ~= lastChatBtnLayoutSig then
        lastChatBtnLayoutSig = sig
        if ns.NativeActionBars and type(ns.NativeActionBars.LayoutMicroMenu) == "function" then
            if _G.C_Timer and _G.C_Timer.After then
                _G.C_Timer.After(0, function()
                    pcall(ns.NativeActionBars.LayoutMicroMenu, ns.NativeActionBars)
                end)
            else
                pcall(ns.NativeActionBars.LayoutMicroMenu, ns.NativeActionBars)
            end
        end
    end
end

-- ---------------------------------------------------------------------------
-- Main Window Construction (SquanchOnCompanionReader, 940x600)
-- ---------------------------------------------------------------------------

local function onWindowUpdate(_, elapsed)
    local dt = clamp(safeNum(elapsed) or 0, 0, 0.1)
    State.animTime = State.animTime + dt
    local now = nowMono()

    if State.demoActive then
        stepDemoAnimation(now)
    end

    -- Expire voice TTL gracefully
    if State.voiceState ~= "idle" and State.voiceExpiresAt > 0 and now >= State.voiceExpiresAt then
        Reader:OnVoiceStateChanged("idle", 0)
    end

    local stateKey, _, stateCol = computeEffectiveVisualState()
    local isLive = (stateKey == "listening" or stateKey == "thinking" or stateKey == "tool" or stateKey == "speaking")

    -- Animate Header Thinking Pill dot & wave bars
    local f = UI.frame
    if f and f:IsShown() then
        local pulse = 0.5 + 0.5 * math.sin(State.animTime * 5.0)
        f.pillDot:SetAlpha(isLive and (0.55 + 0.45 * pulse) or 0.75)
        for i, bar in ipairs(f.pillWaves) do
            if isLive then
                local h = 3 + 8 * (0.5 + 0.5 * math.sin(State.animTime * 7.5 + (i - 1) * 1.9))
                bar:SetHeight(h)
                bar:SetAlpha(0.95)
            else
                bar:SetHeight(3)
                bar:SetAlpha(0.28)
            end
        end

        if State.activeTab == "graph" then
            updateGraphAnimation(dt)
        elseif State.activeTab == "subagent" and UI.subagent then
            local sub = UI.subagent
            local ringAlpha = isLive and (0.45 + 0.45 * pulse) or 0.25
            for _, edge in ipairs(sub.ringEdges) do
                edge:SetColorTexture(stateCol[1], stateCol[2], stateCol[3], ringAlpha)
            end
            if stateKey == "speaking" and now >= State.portraitNextTalk and sub.model and sub.model.SetAnimation then
                State.portraitNextTalk = now + 2.0
                pcall(sub.model.SetAnimation, sub.model, ANIM_TALK)
            end
        end
    end
end

local function buildReaderTab(parent)
    local skin = ns.DarkSkin

    -- Left Knowledge Tree Sidebar (210px)
    local sidebar = CreateFrame("Frame", nil, parent)
    sidebar:SetPoint("TOPLEFT", parent, "TOPLEFT", 6, -4)
    sidebar:SetPoint("BOTTOMLEFT", parent, "BOTTOMLEFT", 6, 4)
    sidebar:SetWidth(210)
    applyInsetChrome(sidebar, 0.024, 0.028, 0.038, 0.88)

    local treeScroll, treeBody = createScrollArea(sidebar, 44)
    treeScroll:SetPoint("TOPLEFT", sidebar, "TOPLEFT", 4, -4)
    treeScroll:SetPoint("BOTTOMRIGHT", sidebar, "BOTTOMRIGHT", -10, 26)

    local statsRule = sidebar:CreateTexture(nil, "ARTWORK")
    if skin and skin.SmallRule then skin:SmallRule(statsRule) else statsRule:SetColorTexture(0.5, 0.4, 0.2, 0.4); statsRule:SetHeight(1) end
    statsRule:SetPoint("BOTTOMLEFT", sidebar, "BOTTOMLEFT", 6, 23)
    statsRule:SetPoint("BOTTOMRIGHT", sidebar, "BOTTOMRIGHT", -6, 23)

    local stats = createFontString(sidebar, 8.3, 0.62, 0.62, 0.60, false, "CENTER")
    stats:SetPoint("BOTTOMLEFT", sidebar, "BOTTOMLEFT", 6, 6)
    stats:SetPoint("BOTTOMRIGHT", sidebar, "BOTTOMRIGHT", -6, 6)

    UI.readerTree = { frame = sidebar, scroll = treeScroll, body = treeBody, stats = stats }

    -- Right Article Reader Pane
    local pane = CreateFrame("Frame", nil, parent)
    pane:SetPoint("TOPLEFT", sidebar, "TOPRIGHT", 8, 0)
    pane:SetPoint("BOTTOMRIGHT", parent, "BOTTOMRIGHT", -6, 4)
    applyInsetChrome(pane, 0.022, 0.026, 0.035, 0.88)

    -- Top Metadata Banner (height 84)
    local backBtn = createFlatButton(pane, "<", 22, 20, function()
        if State.historyIdx > 1 then
            State.historyIdx = State.historyIdx - 1
            openArticleById(State.history[State.historyIdx], true)
        end
    end, 9.5)
    backBtn:SetPoint("TOPLEFT", pane, "TOPLEFT", 10, -8)

    local fwdBtn = createFlatButton(pane, ">", 22, 20, function()
        if State.historyIdx < #State.history then
            State.historyIdx = State.historyIdx + 1
            openArticleById(State.history[State.historyIdx], true)
        end
    end, 9.5)
    fwdBtn:SetPoint("LEFT", backBtn, "RIGHT", 4, 0)

    local showGraphBtn = createFlatButton(pane, "Show in Graph", 92, 20, function()
        if State.selectedArticleId then
            Graph.selectedId = State.selectedArticleId
        end
        selectTab("graph")
    end, 8.8)
    showGraphBtn:SetPoint("TOPRIGHT", pane, "TOPRIGHT", -10, -8)

    local breadcrumb = createFontString(pane, 9, 0.88, 0.72, 0.42, false, "LEFT")
    breadcrumb:SetPoint("LEFT", fwdBtn, "RIGHT", 10, 0)
    breadcrumb:SetPoint("RIGHT", showGraphBtn, "LEFT", -10, 0)
    breadcrumb:SetWordWrap(false)

    local title = createFontString(pane, 15, 0.92, 0.72, 0.38, true, "LEFT")
    title:SetPoint("TOPLEFT", pane, "TOPLEFT", 12, -33)
    title:SetPoint("TOPRIGHT", pane, "TOPRIGHT", -12, -33)
    title:SetWordWrap(false)

    local desc = createFontString(pane, 9.2, 0.74, 0.74, 0.70, false, "LEFT")
    desc:SetPoint("TOPLEFT", pane, "TOPLEFT", 12, -55)
    desc:SetPoint("TOPRIGHT", pane, "TOPRIGHT", -160, -55)
    desc:SetWordWrap(false)

    local tagsText = createFontString(pane, 8.6, 0.74, 0.74, 0.70, false, "RIGHT")
    tagsText:SetPoint("TOPRIGHT", pane, "TOPRIGHT", -12, -56)
    tagsText:SetWidth(148)
    tagsText:SetWordWrap(false)

    local headRule = pane:CreateTexture(nil, "ARTWORK")
    if skin and skin.SmallRule then skin:SmallRule(headRule) else headRule:SetColorTexture(0.5, 0.4, 0.2, 0.4); headRule:SetHeight(1) end
    headRule:SetPoint("TOPLEFT", pane, "TOPLEFT", 10, -78)
    headRule:SetPoint("TOPRIGHT", pane, "TOPRIGHT", -10, -78)

    -- Scrollable Markdown Body (extra bottom clearance prevents mid-glyph clipping above Links bar)
    local scroll, body = createScrollArea(pane, 52)
    scroll:SetPoint("TOPLEFT", pane, "TOPLEFT", 10, -84)
    scroll:SetPoint("BOTTOMRIGHT", pane, "BOTTOMRIGHT", -16, 48)

    -- Bottom Related Links & Backlinks Chip Bar
    local linksBar = CreateFrame("Frame", nil, pane)
    linksBar:SetPoint("BOTTOMLEFT", pane, "BOTTOMLEFT", 10, 6)
    linksBar:SetPoint("BOTTOMRIGHT", pane, "BOTTOMRIGHT", -10, 6)
    linksBar:SetHeight(28)

    local linksRule = pane:CreateTexture(nil, "ARTWORK")
    if skin and skin.SmallRule then skin:SmallRule(linksRule) else linksRule:SetColorTexture(0.5, 0.4, 0.2, 0.4); linksRule:SetHeight(1) end
    linksRule:SetPoint("BOTTOMLEFT", linksBar, "TOPLEFT", 0, 2)
    linksRule:SetPoint("BOTTOMRIGHT", linksBar, "TOPRIGHT", 0, 2)

    local linksLbl = createFontString(linksBar, 8.6, 0.68, 0.66, 0.60, false, "LEFT")
    linksLbl:SetPoint("LEFT", linksBar, "LEFT", 2, 0)
    linksLbl:SetText("Links:")

    local linksEmpty = createFontString(linksBar, 8.6, 0.54, 0.54, 0.52, false, "LEFT")
    linksEmpty:SetPoint("LEFT", linksLbl, "RIGHT", 8, 0)
    linksEmpty:SetText("No linked articles.")

    UI.readerPane = {
        frame = pane,
        backBtn = backBtn,
        fwdBtn = fwdBtn,
        showGraphBtn = showGraphBtn,
        breadcrumb = breadcrumb,
        title = title,
        desc = desc,
        tagsText = tagsText,
        scroll = scroll,
        body = body,
        linksBar = linksBar,
        linksEmpty = linksEmpty,
    }
end

local function buildGraphTab(parent)
    -- Obsidian Void 3D Stage Viewport
    local canvas = CreateFrame("Frame", nil, parent)
    canvas:SetPoint("TOPLEFT", parent, "TOPLEFT", 4, -4)
    canvas:SetPoint("BOTTOMRIGHT", parent, "BOTTOMRIGHT", -4, 4)
    canvas:SetClipsChildren(true)
    canvas:EnableMouse(true)
    canvas:EnableMouseWheel(true)
    applyInsetChrome(canvas, 0.012, 0.014, 0.020, 0.96)

    -- Soft central blue-slate radial vignette (Aura22.tga)
    local centerGlow = canvas:CreateTexture(nil, "BACKGROUND", nil, 1)
    centerGlow:SetTexture(TEX_GLOW)
    if centerGlow.SetBlendMode then centerGlow:SetBlendMode("ADD") end
    centerGlow:SetSize(460, 460)
    centerGlow:SetPoint("CENTER", canvas, "CENTER", 0, 0)
    centerGlow:SetVertexColor(0.10, 0.16, 0.28, 0.22)
    canvas.centerGlow = centerGlow

    -- Orbit 3D yaw & pitch with left-drag, ease 3D dolly zoom with mousewheel
    canvas:SetScript("OnMouseDown", function(_, button)
        if button == "LeftButton" and _G.GetCursorPosition then
            local cx, cy = _G.GetCursorPosition()
            local scale = canvas:GetEffectiveScale() or 1
            Graph.dragging = true
            Graph.dragStartX = cx / scale
            Graph.dragStartY = cy / scale
            Graph.dragOriginYaw = Graph.targetYaw or Graph.yaw or Graph.defaultYaw
            Graph.dragOriginPitch = Graph.targetPitch or Graph.pitch or Graph.defaultPitch
        end
    end)
    canvas:SetScript("OnMouseUp", function()
        Graph.dragging = false
    end)
    canvas:SetScript("OnHide", function()
        Graph.dragging = false
    end)
    canvas:SetScript("OnUpdate", function()
        if not Graph.dragging or not _G.GetCursorPosition then return end
        local cx, cy = _G.GetCursorPosition()
        local scale = canvas:GetEffectiveScale() or 1
        local dx = (cx / scale) - Graph.dragStartX
        local dy = (cy / scale) - Graph.dragStartY
        Graph.targetYaw = Graph.dragOriginYaw + dx * 0.0085
        Graph.targetPitch = clamp(Graph.dragOriginPitch - dy * 0.0075, -1.15, 1.15)
    end)
    canvas:SetScript("OnMouseWheel", function(_, delta)
        Graph.targetDolly = clamp((Graph.targetDolly or Graph.defaultDolly) - delta * 0.28, 1.45, 4.40)
    end)
    UI.graphCanvas = canvas

    -- Top-Right Mini Controls Overlay
    local ctrlHost = CreateFrame("Frame", nil, canvas)
    ctrlHost:SetPoint("TOPRIGHT", canvas, "TOPRIGHT", -10, -10)
    ctrlHost:SetSize(276, 24)
    ctrlHost:SetFrameLevel(canvas:GetFrameLevel() + 165)

    local animBtn = createFlatButton(ctrlHost, "Animate", 64, 22, function()
        Reader:StartDemoAnimation()
    end, 8.8)
    animBtn:SetPoint("RIGHT", ctrlHost, "RIGHT", 0, 0)
    animBtn.tooltipTitle = "Preview Thinking Wave"
    animBtn.tooltipBody = "Runs a 6-second live thinking, recall, tool-call, and speaking animation across your 3D knowledge sphere."

    local traceBtn = createFlatButton(ctrlHost, "Trace", 52, 22, function(self)
        Graph.showTrace = not Graph.showTrace
        self:SetActive(Graph.showTrace)
        Graph.dirtyTransform = true
        refreshGraphTraceOverlay()
    end, 8.8)
    traceBtn:SetPoint("RIGHT", animBtn, "LEFT", -5, 0)
    traceBtn:SetActive(Graph.showTrace)

    local resetBtn = createFlatButton(ctrlHost, "Reset View", 74, 22, function()
        Graph.targetYaw = Graph.defaultYaw
        Graph.targetPitch = Graph.defaultPitch
        Graph.targetDolly = Graph.defaultDolly
        Graph.selectedId = "__core__"
        updateGraphInspector()
    end, 8.8)
    resetBtn:SetPoint("RIGHT", traceBtn, "LEFT", -5, 0)
    resetBtn.tooltipTitle = "Reset 3D View"
    resetBtn.tooltipBody = "Eases the camera back to default 3D orbit angle and zoom, and resumes gentle idle rotation."

    local zoomLbl = createFontString(ctrlHost, 8.5, 0.62, 0.70, 0.82, false, "RIGHT")
    zoomLbl:SetPoint("RIGHT", resetBtn, "LEFT", -8, 0)
    zoomLbl:SetText("100%")
    UI.graphZoomLabel = zoomLbl

    -- Collapsible Left Action Trace [LIVE] Overlay Drawer (215px)
    local drawer = CreateFrame("Frame", nil, canvas)
    drawer:SetPoint("TOPLEFT", canvas, "TOPLEFT", 10, -10)
    drawer:SetPoint("BOTTOMLEFT", canvas, "BOTTOMLEFT", 10, 10)
    drawer:SetWidth(215)
    drawer:SetFrameLevel(canvas:GetFrameLevel() + 160)
    drawer:EnableMouse(true)
    applyInsetChrome(drawer, 0.022, 0.032, 0.054, 0.90)

    local dTitle = createFontString(drawer, 10.5, 0.92, 0.74, 0.40, true, "LEFT")
    dTitle:SetPoint("TOPLEFT", drawer, "TOPLEFT", 10, -10)
    dTitle:SetText("Action Trace")

    local dBadge = createFontString(drawer, 8.5, 0.30, 0.84, 1.00, false, "LEFT")
    dBadge:SetPoint("LEFT", dTitle, "RIGHT", 6, 0)
    dBadge:SetText("[IDLE]")

    local dClose = createFlatButton(drawer, "x", 18, 18, function()
        Graph.showTrace = false
        traceBtn:SetActive(false)
        Graph.dirtyTransform = true
        refreshGraphTraceOverlay()
    end, 8.5)
    dClose:SetPoint("TOPRIGHT", drawer, "TOPRIGHT", -7, -7)

    local promptBox = CreateFrame("Frame", nil, drawer)
    promptBox:SetPoint("TOPLEFT", drawer, "TOPLEFT", 8, -32)
    promptBox:SetPoint("TOPRIGHT", drawer, "TOPRIGHT", -8, -32)
    promptBox:SetHeight(42)
    applyInsetChrome(promptBox, 0.032, 0.044, 0.072, 0.86)

    local promptTxt = createFontString(promptBox, 8.6, 0.86, 0.88, 0.92, false, "LEFT")
    promptTxt:SetPoint("TOPLEFT", promptBox, "TOPLEFT", 7, -5)
    promptTxt:SetPoint("BOTTOMRIGHT", promptBox, "BOTTOMRIGHT", -7, 5)
    promptTxt:SetJustifyV("TOP")
    promptTxt:SetWordWrap(true)

    local tScroll, tBody = createScrollArea(drawer, 40)
    tScroll:SetPoint("TOPLEFT", drawer, "TOPLEFT", 6, -80)
    tScroll:SetPoint("BOTTOMRIGHT", drawer, "BOTTOMRIGHT", -12, 8)

    UI.graphTrace = {
        frame = drawer,
        badge = dBadge,
        prompt = promptTxt,
        scroll = tScroll,
        body = tBody,
        SetShown = function(_, shown) drawer:SetShown(shown) end,
    }

    -- Bottom-Right Inspector Card (210x122)
    local insp = CreateFrame("Frame", nil, canvas)
    insp:SetPoint("BOTTOMRIGHT", canvas, "BOTTOMRIGHT", -10, 10)
    insp:SetSize(210, 122)
    insp:SetFrameLevel(canvas:GetFrameLevel() + 160)
    insp:EnableMouse(true)
    applyInsetChrome(insp, 0.022, 0.032, 0.054, 0.92)

    local iMeta = createFontString(insp, 7.8, 0.62, 0.72, 0.86, false, "LEFT")
    iMeta:SetPoint("TOPLEFT", insp, "TOPLEFT", 10, -8)
    iMeta:SetPoint("TOPRIGHT", insp, "TOPRIGHT", -10, -8)
    iMeta:SetWordWrap(false)

    local iTitle = createFontString(insp, 11.5, 0.92, 0.74, 0.40, true, "LEFT")
    iTitle:SetPoint("TOPLEFT", insp, "TOPLEFT", 10, -21)
    iTitle:SetPoint("TOPRIGHT", insp, "TOPRIGHT", -10, -21)
    iTitle:SetWordWrap(false)

    local iDesc = createFontString(insp, 8.8, 0.82, 0.84, 0.86, false, "LEFT")
    iDesc:SetPoint("TOPLEFT", insp, "TOPLEFT", 10, -40)
    iDesc:SetPoint("TOPRIGHT", insp, "TOPRIGHT", -10, -40)
    iDesc:SetHeight(48)
    iDesc:SetJustifyV("TOP")
    iDesc:SetWordWrap(true)

    local iLinks = createFontString(insp, 8.2, 0.58, 0.64, 0.72, false, "LEFT")
    iLinks:SetPoint("BOTTOMLEFT", insp, "BOTTOMLEFT", 10, 11)

    local iBtn = createFlatButton(insp, "Open Article", 96, 22, function()
        local node = Graph.nodeById[Graph.selectedId]
        if not node then return end
        if node.kind == "article" then
            openArticleById(node.id, false)
            selectTab("reader")
        elseif node.kind == "person" and node.personKey then
            State.selectedPersonKey = node.personKey
            selectTab("people")
        elseif node.kind == "core" or node.kind == "skill" then
            selectTab("subagent")
        end
    end, 8.8)
    iBtn:SetPoint("BOTTOMRIGHT", insp, "BOTTOMRIGHT", -8, 8)

    UI.graphInspector = {
        frame = insp,
        meta = iMeta,
        title = iTitle,
        desc = iDesc,
        links = iLinks,
        actionBtn = iBtn,
        Show = function() insp:Show() end,
        Hide = function() insp:Hide() end,
    }
end

local function buildPeopleTab(parent)
    local skin = ns.DarkSkin

    -- Top Filter Strip
    local strip = CreateFrame("Frame", nil, parent)
    strip:SetPoint("TOPLEFT", parent, "TOPLEFT", 6, -4)
    strip:SetPoint("TOPRIGHT", parent, "TOPRIGHT", -6, -4)
    strip:SetHeight(26)

    local filters = {
        { id = "players", label = "Players", w = 58 },
        { id = "npcs",    label = "NPCs",    w = 48 },
        { id = "friends", label = "Friends", w = 56 },
        { id = "recent",  label = "Recent",  w = 54 },
        { id = "allies",  label = "Allies",  w = 48 },
        { id = "rivals",  label = "Rivals",  w = 48 },
        { id = "all",     label = "All",     w = 38 },
    }
    local filterBtns = {}
    local fx = 0
    for _, fSpec in ipairs(filters) do
        local btn = createFlatButton(strip, fSpec.label, fSpec.w, 22, function()
            State.peopleFilter = fSpec.id
            for _, b in ipairs(filterBtns) do
                b:SetActive(b.filterId == State.peopleFilter)
            end
            refreshPeopleList()
        end, 8.8)
        btn.filterId = fSpec.id
        btn:SetPoint("LEFT", strip, "LEFT", fx, 0)
        btn:SetActive(fSpec.id == State.peopleFilter)
        filterBtns[#filterBtns + 1] = btn
        fx = fx + fSpec.w + 5
    end

    local countLbl = createFontString(strip, 8.8, 0.64, 0.64, 0.62, false, "RIGHT")
    countLbl:SetPoint("RIGHT", strip, "RIGHT", -4, 0)
    UI.peopleCountLabel = countLbl

    -- Left Scrollable People Cards (240px)
    local listPane = CreateFrame("Frame", nil, parent)
    listPane:SetPoint("TOPLEFT", parent, "TOPLEFT", 6, -34)
    listPane:SetPoint("BOTTOMLEFT", parent, "BOTTOMLEFT", 6, 4)
    listPane:SetWidth(240)
    applyInsetChrome(listPane, 0.024, 0.028, 0.038, 0.88)

    local pScroll, pBody = createScrollArea(listPane, 56)
    pScroll:SetPoint("TOPLEFT", listPane, "TOPLEFT", 4, -4)
    pScroll:SetPoint("BOTTOMRIGHT", listPane, "BOTTOMRIGHT", -10, 4)

    local listEmpty = createFontString(listPane, 9.5, 0.58, 0.58, 0.56, false, "CENTER")
    listEmpty:SetPoint("LEFT", listPane, "LEFT", 16, 0)
    listEmpty:SetPoint("RIGHT", listPane, "RIGHT", -16, 0)
    listEmpty:SetWordWrap(true)
    listEmpty:SetText("No matching people yet.\nPlayers you talk with appear here automatically.")
    listEmpty:Hide()

    UI.peopleList = { frame = listPane, scroll = pScroll, body = pBody, empty = listEmpty }

    -- Right Character Dossier & Conversation Log
    local dos = CreateFrame("Frame", nil, parent)
    dos:SetPoint("TOPLEFT", listPane, "TOPRIGHT", 8, 0)
    dos:SetPoint("BOTTOMRIGHT", parent, "BOTTOMRIGHT", -6, 4)
    applyInsetChrome(dos, 0.022, 0.026, 0.035, 0.88)

    local emptyTxt = createFontString(dos, 10, 0.60, 0.60, 0.58, false, "CENTER")
    emptyTxt:SetPoint("LEFT", dos, "LEFT", 36, 0)
    emptyTxt:SetPoint("RIGHT", dos, "RIGHT", -36, 0)
    emptyTxt:SetWordWrap(true)
    emptyTxt:SetText("Talk with players in Say, Whisper, Party, Raid, or Guild — they appear here with class, zone, personal notes, and conversation history.")

    local content = CreateFrame("Frame", nil, dos)
    content:SetAllPoints(dos)
    content:Hide()

    local iconFrame = CreateFrame("Frame", nil, content)
    iconFrame:SetSize(44, 44)
    iconFrame:SetPoint("TOPLEFT", content, "TOPLEFT", 12, -12)
    applyInsetChrome(iconFrame, 0.03, 0.03, 0.04, 0.95)
    local icon = iconFrame:CreateTexture(nil, "ARTWORK")
    icon:SetPoint("TOPLEFT", iconFrame, "TOPLEFT", 3, -3)
    icon:SetPoint("BOTTOMRIGHT", iconFrame, "BOTTOMRIGHT", -3, 3)

    local pName = createFontString(content, 15, 0.92, 0.74, 0.40, true, "LEFT")
    pName:SetPoint("TOPLEFT", content, "TOPLEFT", 66, -12)
    pName:SetPoint("RIGHT", content, "RIGHT", -140, 0)
    pName:SetWordWrap(false)

    local pSub = createFontString(content, 9.5, 0.84, 0.84, 0.80, false, "LEFT")
    pSub:SetPoint("TOPLEFT", content, "TOPLEFT", 66, -34)
    pSub:SetPoint("RIGHT", content, "RIGHT", -140, 0)
    pSub:SetWordWrap(false)

    local pStats = createFontString(content, 8.6, 0.62, 0.64, 0.68, false, "LEFT")
    pStats:SetPoint("TOPLEFT", content, "TOPLEFT", 12, -64)
    pStats:SetPoint("RIGHT", content, "RIGHT", -12, 0)
    pStats:SetWordWrap(false)

    local stanceBtn = createFlatButton(content, "Stance: Met", 112, 22, function()
        local key = State.selectedPersonKey
        local store = getPeopleStore()
        local entry = key and store[key]
        if not entry then return end
        local cur = entry.stance or "unknown"
        local nextStance = STANCE_ORDER[1]
        for i, s in ipairs(STANCE_ORDER) do
            if s == cur then
                nextStance = STANCE_ORDER[(i % #STANCE_ORDER) + 1]
                break
            end
        end
        entry.stance = nextStance
        refreshPeopleList()
        renderPersonDossier(key)
    end, 8.8)
    stanceBtn:SetPoint("TOPRIGHT", content, "TOPRIGHT", -12, -12)

    local loreBtn = createFlatButton(content, "Open Lore", 112, 20, function(self)
        if self.targetArticleId and openArticleById(self.targetArticleId, false) then
            selectTab("reader")
        end
    end, 8.6)
    loreBtn:SetPoint("TOPRIGHT", stanceBtn, "BOTTOMRIGHT", 0, -5)
    loreBtn:Hide()

    local hRule = content:CreateTexture(nil, "ARTWORK")
    if skin and skin.SmallRule then skin:SmallRule(hRule) else hRule:SetColorTexture(0.5, 0.4, 0.2, 0.4); hRule:SetHeight(1) end
    hRule:SetPoint("TOPLEFT", content, "TOPLEFT", 10, -82)
    hRule:SetPoint("TOPRIGHT", content, "TOPRIGHT", -10, -82)

    -- Companion Memory Box
    local memBox = CreateFrame("Frame", nil, content)
    applyInsetChrome(memBox, 0.042, 0.056, 0.090, 0.84)
    local memTitle = createFontString(memBox, 8.5, 0.56, 0.78, 0.98, false, "LEFT")
    memTitle:SetPoint("TOPLEFT", memBox, "TOPLEFT", 8, -6)
    memTitle:SetText("Companion Memory")
    local memText = createFontString(memBox, 9.2, 0.88, 0.90, 0.92, false, "LEFT")
    memText:SetPoint("TOPLEFT", memBox, "TOPLEFT", 8, -20)
    memText:SetPoint("RIGHT", memBox, "RIGHT", -8, 0)
    memText:SetWordWrap(true)
    memBox:Hide()

    -- Personal Note Holder
    local noteHolder = CreateFrame("Frame", nil, content)
    noteHolder:SetHeight(40)
    local noteLbl = createFontString(noteHolder, 8.6, 0.72, 0.70, 0.64, false, "LEFT")
    noteLbl:SetPoint("TOPLEFT", noteHolder, "TOPLEFT", 2, -1)
    noteLbl:SetText("Personal Note (persisted):")

    local noteEdit = createInputBox(noteHolder, 480, 22, "Add a reminder about this player...")
    noteEdit:SetPoint("TOPLEFT", noteHolder, "TOPLEFT", 0, -16)
    noteEdit:SetPoint("RIGHT", noteHolder, "RIGHT", -64, 0)

    local function saveCurrentNote()
        local key = State.selectedPersonKey
        local store = getPeopleStore()
        local entry = key and store[key]
        if not entry then return end
        entry.note = trim(noteEdit:GetText() or "")
        noteEdit:ClearFocus()
        refreshPeopleList()
    end
    noteEdit.onCommit = saveCurrentNote

    local saveBtn = createFlatButton(noteHolder, "Save", 58, 22, saveCurrentNote, 8.8)
    saveBtn:SetPoint("RIGHT", noteHolder, "RIGHT", 0, -8)

    local logHeader = createFontString(content, 9.2, 0.90, 0.72, 0.40, false, "LEFT")
    logHeader:SetText("Conversation History")

    local logScroll, logBody = createScrollArea(content, 42)

    UI.peopleDossier = {
        frame = dos,
        empty = emptyTxt,
        content = content,
        icon = icon,
        name = pName,
        subtitle = pSub,
        stats = pStats,
        stanceBtn = stanceBtn,
        loreBtn = loreBtn,
        memoryBox = memBox,
        memoryText = memText,
        noteHolder = noteHolder,
        noteEdit = noteEdit,
        logHeader = logHeader,
        logScroll = logScroll,
        logBody = logBody,
    }
end

local function buildSubagentTab(parent)
    -- Left Column (236px)
    local leftCol = CreateFrame("Frame", nil, parent)
    leftCol:SetPoint("TOPLEFT", parent, "TOPLEFT", 6, -4)
    leftCol:SetPoint("BOTTOMLEFT", parent, "BOTTOMLEFT", 6, 4)
    leftCol:SetWidth(236)

    -- 1. Portrait & Live State Card (height 188)
    local portCard = CreateFrame("Frame", nil, leftCol)
    portCard:SetPoint("TOPLEFT", leftCol, "TOPLEFT", 0, 0)
    portCard:SetPoint("TOPRIGHT", leftCol, "TOPRIGHT", 0, 0)
    portCard:SetHeight(188)
    applyInsetChrome(portCard, 0.024, 0.028, 0.038, 0.88)

    local modelFrame = CreateFrame("Frame", nil, portCard)
    modelFrame:SetSize(116, 116)
    modelFrame:SetPoint("TOP", portCard, "TOP", 0, -14)
    applyInsetChrome(modelFrame, 0.018, 0.022, 0.030, 0.96)

    -- Animated State Ring (4 crisp glowing edge lines around portrait)
    local ringEdges = {}
    local specs = {
        { "TOPLEFT", "TOPRIGHT", 2, true },
        { "BOTTOMLEFT", "BOTTOMRIGHT", 2, true },
        { "TOPLEFT", "BOTTOMLEFT", 2, false },
        { "TOPRIGHT", "BOTTOMRIGHT", 2, false },
    }
    for i, sp in ipairs(specs) do
        local e = modelFrame:CreateTexture(nil, "OVERLAY")
        e:SetPoint(sp[1], modelFrame, sp[1], 0, 0)
        e:SetPoint(sp[2], modelFrame, sp[2], 0, 0)
        if sp[4] then e:SetHeight(sp[3]) else e:SetWidth(sp[3]) end
        e:SetColorTexture(0.90, 0.68, 0.38, 0.35)
        ringEdges[i] = e
    end

    local model = CreateFrame("PlayerModel", nil, modelFrame)
    model:SetPoint("TOPLEFT", modelFrame, "TOPLEFT", 3, -3)
    model:SetPoint("BOTTOMRIGHT", modelFrame, "BOTTOMRIGHT", -3, 3)

    local nameText = createFontString(portCard, 13, 0.92, 0.72, 0.38, true, "CENTER")
    nameText:SetPoint("TOP", modelFrame, "BOTTOM", 0, -8)
    nameText:SetWidth(212)

    local stateText = createFontString(portCard, 9.2, 0.72, 0.74, 0.78, false, "CENTER")
    stateText:SetPoint("TOP", nameText, "BOTTOM", 0, -3)
    stateText:SetWidth(212)

    -- 2. Roleplay & Guild Stance Card (height 162)
    local rpCard = CreateFrame("Frame", nil, leftCol)
    rpCard:SetPoint("TOPLEFT", portCard, "BOTTOMLEFT", 0, -8)
    rpCard:SetPoint("TOPRIGHT", portCard, "BOTTOMRIGHT", 0, -8)
    rpCard:SetHeight(162)
    applyInsetChrome(rpCard, 0.024, 0.028, 0.038, 0.88)

    local rpHead = createFontString(rpCard, 10, 0.92, 0.72, 0.38, true, "LEFT")
    rpHead:SetPoint("TOPLEFT", rpCard, "TOPLEFT", 10, -10)
    rpHead:SetText("Roleplay Stance")

    local rpSettingsBtn = createFlatButton(rpCard, "Settings", 60, 19, function()
        if ns.OptionsWindow and type(ns.OptionsWindow.Open) == "function" then
            ns.OptionsWindow:Open("roleplay")
        end
    end, 8.4)
    rpSettingsBtn:SetPoint("TOPRIGHT", rpCard, "TOPRIGHT", -8, -7)

    local rpLine = createFontString(rpCard, 9.4, 0.90, 0.90, 0.86, false, "LEFT")
    rpLine:SetPoint("TOPLEFT", rpCard, "TOPLEFT", 10, -34)
    rpLine:SetPoint("RIGHT", rpCard, "RIGHT", -10, 0)

    local guildLine = createFontString(rpCard, 9.4, 0.90, 0.90, 0.86, false, "LEFT")
    guildLine:SetPoint("TOPLEFT", rpCard, "TOPLEFT", 10, -54)
    guildLine:SetPoint("RIGHT", rpCard, "RIGHT", -10, 0)

    local guildNote = createFontString(rpCard, 8.6, 0.68, 0.68, 0.64, false, "LEFT")
    guildNote:SetPoint("TOPLEFT", rpCard, "TOPLEFT", 10, -76)
    guildNote:SetPoint("TOPRIGHT", rpCard, "TOPRIGHT", -10, -76)
    guildNote:SetHeight(42)
    guildNote:SetJustifyV("TOP")
    guildNote:SetWordWrap(true)

    local rpToggleBtn = createFlatButton(rpCard, "Pause RP", 124, 22, function()
        local cfg = getRoleplay()
        if type(ns.SetRoleplaySetting) == "function" then
            ns:SetRoleplaySetting("roleplayActive", not (cfg.roleplayActive ~= false), false)
        end
    end, 8.8)
    rpToggleBtn:SetPoint("BOTTOMLEFT", rpCard, "BOTTOMLEFT", 10, 10)

    local guildToggleBtn = createFlatButton(rpCard, "Toggle Guild", 124, 22, function()
        local cfg = getRoleplay()
        if type(ns.SetRoleplaySetting) == "function" then
            ns:SetRoleplaySetting("lookingForGuild", not (cfg.lookingForGuild == true), false)
        end
    end, 8.8)
    guildToggleBtn:SetPoint("BOTTOMRIGHT", rpCard, "BOTTOMRIGHT", -10, 10)

    -- 3. Capabilities / Skills Grid (fills remaining bottom left)
    local skillsBox = CreateFrame("Frame", nil, leftCol)
    skillsBox:SetPoint("TOPLEFT", rpCard, "BOTTOMLEFT", 0, -8)
    skillsBox:SetPoint("BOTTOMRIGHT", leftCol, "BOTTOMRIGHT", 0, 0)
    applyInsetChrome(skillsBox, 0.024, 0.028, 0.038, 0.88)

    local skHead = createFontString(skillsBox, 10, 0.92, 0.72, 0.38, true, "LEFT")
    skHead:SetPoint("TOPLEFT", skillsBox, "TOPLEFT", 10, -9)
    skHead:SetText("Capabilities & Skills")

    -- Right Column
    local rightCol = CreateFrame("Frame", nil, parent)
    rightCol:SetPoint("TOPLEFT", leftCol, "TOPRIGHT", 8, 0)
    rightCol:SetPoint("BOTTOMRIGHT", parent, "BOTTOMRIGHT", -6, 4)

    -- 1. Active / Last Turn Card (height 180)
    local turnCard = CreateFrame("Frame", nil, rightCol)
    turnCard:SetPoint("TOPLEFT", rightCol, "TOPLEFT", 0, 0)
    turnCard:SetPoint("TOPRIGHT", rightCol, "TOPRIGHT", 0, 0)
    turnCard:SetHeight(180)
    applyInsetChrome(turnCard, 0.022, 0.026, 0.036, 0.88)

    local tHead = createFontString(turnCard, 10.5, 0.92, 0.72, 0.38, true, "LEFT")
    tHead:SetPoint("TOPLEFT", turnCard, "TOPLEFT", 12, -10)
    tHead:SetText("Active / Last Turn")

    local tPhase = createFontString(turnCard, 9, 0.62, 0.62, 0.60, false, "LEFT")
    tPhase:SetPoint("LEFT", tHead, "RIGHT", 8, 0)

    local tMeta = createFontString(turnCard, 8.6, 0.62, 0.66, 0.72, false, "RIGHT")
    tMeta:SetPoint("TOPRIGHT", turnCard, "TOPRIGHT", -12, -11)

    local pLbl = createFontString(turnCard, 8.6, 0.66, 0.66, 0.64, false, "LEFT")
    pLbl:SetPoint("TOPLEFT", turnCard, "TOPLEFT", 12, -32)
    pLbl:SetText("Prompt:")

    local tPrompt = createFontString(turnCard, 9.6, 0.94, 0.94, 0.90, false, "LEFT")
    tPrompt:SetPoint("TOPLEFT", turnCard, "TOPLEFT", 62, -31)
    tPrompt:SetPoint("TOPRIGHT", turnCard, "TOPRIGHT", -12, -31)
    tPrompt:SetHeight(34)
    tPrompt:SetJustifyV("TOP")
    tPrompt:SetWordWrap(true)

    local pktLbl = createFontString(turnCard, 8.6, 0.66, 0.66, 0.64, false, "LEFT")
    pktLbl:SetPoint("TOPLEFT", turnCard, "TOPLEFT", 12, -76)
    pktLbl:SetText("Knowledge Packet:")

    local pktEmpty = createFontString(turnCard, 8.6, 0.52, 0.54, 0.58, false, "LEFT")
    pktEmpty:SetPoint("LEFT", pktLbl, "RIGHT", 8, 0)
    pktEmpty:SetText("None supplied on current turn.")

    local rLbl = createFontString(turnCard, 8.6, 0.66, 0.66, 0.64, false, "LEFT")
    rLbl:SetPoint("TOPLEFT", turnCard, "TOPLEFT", 12, -104)
    rLbl:SetText("Reply / Chat:")

    local tReply = createFontString(turnCard, 9.4, 0.88, 0.86, 0.78, false, "LEFT")
    tReply:SetPoint("TOPLEFT", turnCard, "TOPLEFT", 86, -103)
    tReply:SetPoint("BOTTOMRIGHT", turnCard, "BOTTOMRIGHT", -12, 8)
    tReply:SetJustifyV("TOP")
    tReply:SetWordWrap(true)

    -- 2. Action Trace Timeline (height 194)
    local traceCard = CreateFrame("Frame", nil, rightCol)
    traceCard:SetPoint("TOPLEFT", turnCard, "BOTTOMLEFT", 0, -8)
    traceCard:SetPoint("TOPRIGHT", turnCard, "BOTTOMRIGHT", 0, -8)
    traceCard:SetHeight(194)
    applyInsetChrome(traceCard, 0.022, 0.026, 0.036, 0.88)

    local traceTitle = createFontString(traceCard, 10, 0.92, 0.72, 0.38, true, "LEFT")
    traceTitle:SetPoint("TOPLEFT", traceCard, "TOPLEFT", 12, -9)
    traceTitle:SetText("Action Trace Timeline")

    local demoBtn = createFlatButton(traceCard, "Demo Wave", 72, 19, function()
        Reader:StartDemoAnimation()
    end, 8.4)
    demoBtn:SetPoint("TOPRIGHT", traceCard, "TOPRIGHT", -10, -6)

    local traceScroll, traceBody = createScrollArea(traceCard, 36)
    traceScroll:SetPoint("TOPLEFT", traceCard, "TOPLEFT", 8, -30)
    traceScroll:SetPoint("BOTTOMRIGHT", traceCard, "BOTTOMRIGHT", -14, 8)

    -- 3. Recent Turns History (fills bottom right)
    local recentCard = CreateFrame("Frame", nil, rightCol)
    recentCard:SetPoint("TOPLEFT", traceCard, "BOTTOMLEFT", 0, -8)
    recentCard:SetPoint("BOTTOMRIGHT", rightCol, "BOTTOMRIGHT", 0, 0)
    applyInsetChrome(recentCard, 0.022, 0.026, 0.036, 0.88)

    local recentTitle = createFontString(recentCard, 10, 0.92, 0.72, 0.38, true, "LEFT")
    recentTitle:SetPoint("TOPLEFT", recentCard, "TOPLEFT", 12, -9)
    recentTitle:SetText("Recent Turns (0)")

    local recentScroll, recentBody = createScrollArea(recentCard, 32)
    recentScroll:SetPoint("TOPLEFT", recentCard, "TOPLEFT", 8, -28)
    recentScroll:SetPoint("BOTTOMRIGHT", recentCard, "BOTTOMRIGHT", -14, 8)

    UI.subagent = {
        model = model,
        ringEdges = ringEdges,
        nameText = nameText,
        stateText = stateText,
        rpLine = rpLine,
        rpToggleBtn = rpToggleBtn,
        guildLine = guildLine,
        guildNote = guildNote,
        skillsBox = skillsBox,
        turnCard = turnCard,
        turnPhase = tPhase,
        turnMeta = tMeta,
        turnPrompt = tPrompt,
        packetEmpty = pktEmpty,
        turnReply = tReply,
        traceTitle = traceTitle,
        traceScroll = traceScroll,
        traceBody = traceBody,
        recentTitle = recentTitle,
        recentScroll = recentScroll,
        recentBody = recentBody,
    }
end

selectTab = function(tabId)
    local norm = string.lower(trim(tostring(tabId or "reader")))
    if norm == "agent" then norm = "subagent" end
    if norm ~= "map" and norm ~= "reader" and norm ~= "graph" and norm ~= "people" and norm ~= "subagent" then
        norm = "reader"
    end
    State.activeTab = norm

    local isMapTab = (norm == "map")
    local frame = UI.frame
    if frame then
        -- Standardize the Map tab to share the exact same full-width header,
        -- Knowledge title plate, Filter/Roleplay/X bar, and divider rule as
        -- Reader/Graph/People/Subagent, while keeping everything below headerRule
        -- completely transparent & mouse pass-through for Blizzard's live Map.
        frame:EnableMouse(not isMapTab)
        if frame.border then frame.border:SetShown(not isMapTab) end
        if frame.fill then frame.fill:SetShown(not isMapTab) end
        if frame.obsidian then frame.obsidian:SetShown(not isMapTab) end
        if frame.contentHost then frame.contentHost:SetShown(not isMapTab) end
        if frame.titlePlate then frame.titlePlate:Show() end
        if frame.headerHost then
            frame.headerHost:Show()
            frame.headerHost:SetAlpha(1)
            frame.headerHost:ClearAllPoints()
            frame.headerHost:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, 0)
            frame.headerHost:SetPoint("TOPRIGHT", frame, "TOPRIGHT", 0, 0)
        end
        if frame.headerBg then frame.headerBg:SetShown(isMapTab) end
        if frame.headerBgBase then frame.headerBgBase:SetShown(isMapTab) end
        if frame.headerRule then frame.headerRule:Show() end
        if frame.searchBox then
            frame.searchBox:SetShown(not isMapTab)
            if isMapTab then frame.searchBox:ClearFocus() end
        end
        if frame.scanRpBtn then
            frame.scanRpBtn:SetShown(isMapTab)
            if isMapTab and frame.UpdateScanRpButton then
                frame:UpdateScanRpButton()
            end
        end
        if frame.rpBtn then frame.rpBtn:Show() end
        if frame.closeBtn then frame.closeBtn:Show() end
        Reader:SyncStrata()
    end

    for id, tabFrame in pairs(UI.tabFrames) do
        tabFrame:SetShown((not isMapTab) and (id == norm))
    end
    for id, btn in pairs(UI.tabs) do
        btn:SetActive(id == norm)
    end

    if ns.MapDrawer and type(ns.MapDrawer.QueueCloser) == "function" then
        ns.MapDrawer:QueueCloser()
    end

    if norm == "reader" then
        rebuildReaderTree()
        renderArticle(State.selectedArticleId)
    elseif norm == "graph" then
        if Graph.dirtyLayout then rebuildGraphModel() end
        renderGraphStatic()
    elseif norm == "people" then
        refreshPeopleList()
    elseif norm == "subagent" then
        refreshSubagentPortrait()
        refreshSubagentTab()
    end

    if frame and frame:IsShown() and type(ns.NotifyCompanionBridge) == "function" then
        ns.NotifyCompanionBridge("onReaderToggle", { open = not isMapTab, tab = norm })
    end
end

function Reader:_mapSlotRect()
    local panel = ns.MinimapPanel and ns.MinimapPanel.frame
    local drawer = ns.QuestDrawer and ns.QuestDrawer.frame
    if not (panel and drawer and ns.QuestDrawer.ready) then return nil end
    local uiScale = (_G.UIParent and safeNum(_G.UIParent:GetEffectiveScale())) or 1
    if uiScale <= 0 then uiScale = 1 end
    local pLeft, pRight, pTop = safeNum(panel:GetLeft()), safeNum(panel:GetRight()), safeNum(panel:GetTop())
    if not (pLeft and pRight and pTop) then return nil end
    local pk = (safeNum(panel:GetEffectiveScale()) or uiScale) / uiScale
    local leftUI, rightUI, topUI = pLeft * pk, pRight * pk, pTop * pk
    local uiW = (_G.UIParent and safeNum(_G.UIParent:GetWidth())) or 1920
    local toLeft = (leftUI + rightUI) > uiW

    -- Compute QuestDrawer baseline reach height (avoiding ratchet from tall CharacterFrame
    -- and measuring from drawer's actual bottom so reach never overshoots by seamY).
    local reach = nil
    local lw = ns.LayoutWindows
    if _G.CharacterFrame and lw
        and (type(lw.BaselineDrawerTop) == "function" or type(lw.DrawerTop) == "function")
        and ns.LayoutEditor and type(ns.LayoutEditor.Metrics) == "function" then
        local okTop, topPx
        if type(lw.BaselineDrawerTop) == "function" then
            okTop, topPx = pcall(lw.BaselineDrawerTop, lw, _G.CharacterFrame)
        end
        if (not okTop or not safeNum(topPx)) and type(lw.DrawerTop) == "function" then
            okTop, topPx = pcall(lw.DrawerTop, lw, _G.CharacterFrame)
        end
        local okM, _, ph, _, uy = pcall(ns.LayoutEditor.Metrics, ns.LayoutEditor)
        topPx, ph, uy = safeNum(topPx), safeNum(ph), safeNum(uy)
        local dScale = safeNum(drawer:GetEffectiveScale()) or uiScale
        local dBot = drawer.GetBottom and safeNum(drawer:GetBottom())
        local bottomUI = (dBot and dScale > 0) and (dBot * dScale / uiScale) or topUI
        if okTop and okM and topPx and ph and uy and uy > 0 and dScale > 0 then
            local r = ((ph - topPx) / uy - bottomUI) * uiScale / dScale
            if r > 0 then reach = r end
        end
    end
    return panel, drawer, leftUI, rightUI, topUI, toLeft, reach
end

function Reader:SyncStrata()
    local frame = UI.frame
    if not frame then return end
    local strataRank = {
        WORLD = 0, BACKGROUND = 1, LOW = 2, MEDIUM = 3,
        HIGH = 4, DIALOG = 5, FULLSCREEN = 6, FULLSCREEN_DIALOG = 7, TOOLTIP = 8,
    }
    local targetStrata = "DIALOG"
    local targetLevel = 10

    local map = _G.WorldMapFrame
    local mapMax = map and ((map.isMaximized == true) or (type(map.IsMaximized) == "function" and map:IsMaximized() == true))
    if map and map:IsShown() and not mapMax then
        local bf = map.BorderFrame or map
        local mStrata = (type(map.GetFrameStrata) == "function" and map:GetFrameStrata()) or "HIGH"
        local bStrata = (type(bf.GetFrameStrata) == "function" and bf:GetFrameStrata()) or mStrata
        local mRank = strataRank[mStrata] or 4
        local bRank = strataRank[bStrata] or mRank
        local topStrata = (bRank >= mRank) and bStrata or mStrata
        local topRank = math.max(mRank, bRank)
        if topRank >= strataRank.DIALOG then
            local bLvl = (type(bf.GetFrameLevel) == "function" and bf:GetFrameLevel()) or 1
            local rim = ns.DarkSkin and ns.DarkSkin.byFrame and ns.DarkSkin.byFrame[bf] and ns.DarkSkin.byFrame[bf].dialog
            local rLvl = (rim and type(rim.GetFrameLevel) == "function" and rim:GetFrameLevel()) or bLvl
            targetStrata = topStrata
            targetLevel = math.max(10, math.max(bLvl, rLvl) + 20)
        end
    end

    frame:SetFrameStrata(targetStrata)
    frame:SetFrameLevel(targetLevel)
    if frame.border and frame.border.SetFrameLevel then
        frame.border:SetFrameLevel(targetLevel + 1)
        if frame.border.cornerHost and frame.border.cornerHost.SetFrameLevel then
            frame.border.cornerHost:SetFrameLevel(targetLevel + 5)
        end
    end
    if frame.headerHost then
        frame.headerHost:SetFrameLevel(targetLevel + 6)
    end
    if frame.titlePlate and frame.titlePlate.SetFrameLevel then
        frame.titlePlate:SetFrameLevel(targetLevel + 12)
    end
end

function Reader:SyncSecureButtons()
    if _G.InCombatLockdown and _G.InCombatLockdown() then
        self._securePending = true
        return
    end
    self._securePending = false
    local mapShown = _G.WorldMapFrame ~= nil and _G.WorldMapFrame:IsShown() == true
    local md = ns.MapDrawer

    local mapBtn = UI.tabs and UI.tabs.map
    if mapBtn and mapBtn.SetAttribute then
        if not mapShown and md and md.openTarget then
            mapBtn:SetAttribute("type", "click")
            mapBtn:SetAttribute("clickbutton", md.openTarget)
        else
            mapBtn:SetAttribute("type", nil)
            mapBtn:SetAttribute("clickbutton", nil)
        end
    end

    local closeBtn = UI.frame and UI.frame.closeBtn
    if closeBtn and closeBtn.SetAttribute then
        if mapShown and md and md.closeTarget then
            closeBtn:SetAttribute("type", "click")
            closeBtn:SetAttribute("clickbutton", md.closeTarget)
        else
            closeBtn:SetAttribute("type", nil)
            closeBtn:SetAttribute("clickbutton", nil)
        end
    end
end

function Reader:OnWorldMapShown()
    local map = _G.WorldMapFrame
    if not map then return end
    local owned = ns.MapDrawer and type(ns.MapDrawer.Owns) == "function" and ns.MapDrawer:Owns(map)
    local maximized = (map.isMaximized == true) or (type(map.IsMaximized) == "function" and map:IsMaximized() == true)
    if not owned or maximized then
        self:SyncSecureButtons()
        return
    end
    self._hiddenForMaximize = false
    if not State.feed then
        indexFeed(buildFallbackSeed(), true)
    end
    local frame = ensureWindow()
    if self._closing and ns.DrawerMotion and type(ns.DrawerMotion.CancelClose) == "function" then
        ns.DrawerMotion:CancelClose(frame)
        self._closing = false
    end
    State.activeTab = "map"
    local wasHidden = not frame:IsShown()
    self:FitToMapSlot(false)
    if wasHidden then
        frame:Show()
    else
        selectTab("map")
    end
    self:SyncStrata()
    local delay = (ns.MapDrawer and ns.MapDrawer.openDelay) or 0
    if wasHidden and delay > 0 and ns.DrawerMotion and type(ns.DrawerMotion.Reveal) == "function" then
        if frame.headerHost then ns.DrawerMotion:Reveal(frame.headerHost, delay) end
        if frame.titlePlate then ns.DrawerMotion:Reveal(frame.titlePlate, delay) end
    else
        if frame.headerHost then frame.headerHost:SetAlpha(1) end
        if frame.titlePlate then frame.titlePlate:SetAlpha(1) end
    end
    self:SyncSecureButtons()
    if _G.C_Timer and _G.C_Timer.After then
        _G.C_Timer.After(0.05, function() self:QueueMapSlotFit() end)
        _G.C_Timer.After(0.28, function() self:QueueMapSlotFit() end)
    end
end

function Reader:OnWorldMapHidden()
    if not self._hiddenForMaximize and UI.frame and UI.frame:IsShown() then
        if ns.DrawerMotion and type(ns.DrawerMotion.CancelClose) == "function" then
            ns.DrawerMotion:CancelClose(UI.frame)
        end
        self._closing = false
        UI.frame:SetAlpha(1)
        UI.frame:Hide()
    end
    self:SyncSecureButtons()
end

function Reader:EnsureMapSlotHooks()
    if not self._mapSlotHooked then
        self._mapSlotHooked = true
        local function refit()
            if UI.frame and UI.frame:IsShown() and not self._closing then
                self:QueueMapSlotFit()
            end
        end
        if ns.QuestDrawer then
            if type(ns.QuestDrawer.FitReach) == "function" then hooksecurefunc(ns.QuestDrawer, "FitReach", refit) end
            if type(ns.QuestDrawer.Refit) == "function" then hooksecurefunc(ns.QuestDrawer, "Refit", refit) end
        end
        if ns.MapDrawer and type(ns.MapDrawer.Fit) == "function" then
            hooksecurefunc(ns.MapDrawer, "Fit", refit)
        end
        if ns.MinimapPanel and type(ns.MinimapPanel.LayoutStack) == "function" then
            hooksecurefunc(ns.MinimapPanel, "LayoutStack", refit)
        end
    end
    if not self._worldMapHooked and _G.WorldMapFrame and _G.WorldMapFrame.HookScript then
        self._worldMapHooked = true
        _G.WorldMapFrame:HookScript("OnShow", function()
            if _G.C_Timer and _G.C_Timer.After then
                _G.C_Timer.After(0, function()
                    if _G.WorldMapFrame and _G.WorldMapFrame:IsShown() and not (UI.frame and UI.frame:IsShown()) then
                        self:OnWorldMapShown()
                    end
                end)
            end
        end)
        _G.WorldMapFrame:HookScript("OnHide", function()
            self:OnWorldMapHidden()
        end)
        if type(_G.WorldMapFrame.SynchronizeDisplayState) == "function" then
            hooksecurefunc(_G.WorldMapFrame, "SynchronizeDisplayState", function()
                local map = _G.WorldMapFrame
                if not map then return end
                local maxNow = (map.isMaximized == true) or (type(map.IsMaximized) == "function" and map:IsMaximized() == true)
                if maxNow then
                    if UI.frame and UI.frame:IsShown() then
                        self._hiddenForMaximize = true
                        UI.frame:Hide()
                    end
                elseif self._hiddenForMaximize and map:IsShown() then
                    self._hiddenForMaximize = false
                    self:OnWorldMapShown()
                end
            end)
        end
    end
end

function Reader:QueueMapSlotFit()
    if self._fitQueued then return end
    self._fitQueued = true
    if _G.C_Timer and _G.C_Timer.After then
        _G.C_Timer.After(0, function()
            self._fitQueued = nil
            if UI.frame and UI.frame:IsShown() and not self._closing then
                self:FitToMapSlot(false)
            end
        end)
    else
        self._fitQueued = nil
        if UI.frame and UI.frame:IsShown() and not self._closing then
            self:FitToMapSlot(false)
        end
    end
end

function Reader:FitToMapSlot(withMotion)
    local frame = UI.frame
    if not frame then return false end
    self:EnsureMapSlotHooks()

    local panel, drawer, leftUI, rightUI, _, toLeft, reach = self:_mapSlotRect()
    if not (panel and drawer) then
        -- Clean centered fallback if QuestDrawer is unavailable
        self._docked = false
        frame:SetFrameStrata("DIALOG")
        frame:SetFrameLevel(10)
        frame:SetToplevel(true)
        frame:SetScale(1)
        frame:SetSize(WINDOW_W, WINDOW_H)
        frame:SetMovable(true)
        frame:ClearAllPoints()
        frame:SetPoint("CENTER", _G.UIParent, "CENTER", 0, 20)
        self:SyncStrata()
        return false
    end

    local inCombat = _G.InCombatLockdown and _G.InCombatLockdown() or false
    local delay = 0
    if withMotion then
        self._finalHeight = nil
        if not inCombat then
            local collapsed = not drawer:IsShown()
            if collapsed then drawer:Show() end
            local before = safeNum(drawer:GetHeight()) or 0
            if reach and ns.QuestDrawer and type(ns.QuestDrawer.SetReach) == "function" then
                ns.QuestDrawer:SetReach(reach)
            end
            if (collapsed or (reach and reach > before + 0.5)) and ns.DrawerMotion and type(ns.DrawerMotion.Unfold) == "function" then
                delay = ns.DrawerMotion:Unfold() or 0
                if delay > 0 and reach then
                    self._finalHeight = math.max(reach, (ns.QuestDrawer and ns.QuestDrawer.naturalHeight) or before)
                end
            end
        end
    end

    local uiScale = (_G.UIParent and safeNum(_G.UIParent:GetEffectiveScale())) or 1
    if uiScale <= 0 then uiScale = 1 end
    local uiW = (_G.UIParent and safeNum(_G.UIParent:GetWidth())) or 1920
    local dScale = safeNum(drawer:GetEffectiveScale()) or uiScale

    local listHeight = safeNum(drawer:GetHeight()) or 300
    if self._finalHeight then
        if inCombat or listHeight >= self._finalHeight - 0.5 then
            self._finalHeight = nil
        else
            listHeight = self._finalHeight
        end
    end

    local targetW_UI, targetH_UI = nil, nil
    local map = _G.WorldMapFrame
    local mapOwned = map and ns.MapDrawer and type(ns.MapDrawer.Owns) == "function" and ns.MapDrawer:Owns(map)
    local mapMax = map and ((map.isMaximized == true) or (type(map.IsMaximized) == "function" and map:IsMaximized() == true))
    if map and mapOwned and map:IsShown() and not mapMax then
        local bf = map.BorderFrame or map
        local bScale = safeNum(bf:GetEffectiveScale()) or uiScale
        local bw, bh = safeNum(bf:GetWidth()), safeNum(bf:GetHeight())
        if bw and bh and bw > 100 and bh > 100 then
            targetW_UI = bw * bScale / uiScale
            targetH_UI = bh * bScale / uiScale
        end
    end

    if not (targetW_UI and targetH_UI) then
        local room = toLeft and leftUI or (uiW - rightUI)
        local tall = listHeight * dScale / uiScale
        -- Windowed WorldMapFrame aspect (702x535) matching MapDrawer.lua
        local mw, mh = 702, 535
        local mapScale = math.max(0.1, math.min((room - 12) / mw, tall / mh))
        targetW_UI = mw * mapScale
        targetH_UI = mh * mapScale
    end

    local readerScale = clamp(targetW_UI / WINDOW_W, 0.35, 1.35)
    local localH = clamp(targetH_UI / readerScale, 360, 1100)
    self._docked = true
    self._dockSide = toLeft and "left" or "right"
    self._dockDrawer = drawer

    self:SyncStrata()
    frame:SetToplevel(false)
    frame:SetMovable(false)
    if math.abs((safeNum(frame:GetScale()) or 1) - readerScale) > 0.0005 then
        frame:SetScale(readerScale)
    end
    frame:SetSize(WINDOW_W, localH)

    local point = toLeft and "BOTTOMRIGHT" or "BOTTOMLEFT"
    local relPoint = toLeft and "BOTTOMLEFT" or "BOTTOMRIGHT"
    local skin = ns.DarkSkin
    if skin and skin.MatchBorderScale then skin:MatchBorderScale(frame, drawer, "dialog") end
    local seamLocal = 0
    if skin and skin.RimOuterPixels then
        local gapPx = skin:RimOuterPixels(drawer, "compact") + skin:RimOuterPixels(frame, "dialog")
        if skin.material == "gear" then
            gapPx = math.max(0, skin:RimOuterPixels(frame, "dialog") - skin:RimOuterPixels(drawer, "compact"))
        end
        seamLocal = (readerScale * uiScale) > 0 and (gapPx / (readerScale * uiScale)) or 0
    end
    local gapX = toLeft and -seamLocal or seamLocal
    frame:ClearAllPoints()
    frame:SetPoint(point, drawer, relPoint, gapX, 0)
    -- Keep headerBg & headerRule cleanly inside WorldMapFrame.BorderFrame's
    -- carved wood inner edge (4 BorderFrame units converted to readerScale).
    if frame.headerBg then
        local bInset = 4.5
        if map and mapOwned and map:IsShown() and not mapMax then
            local bf = map.BorderFrame or map
            local bScale = safeNum(bf:GetEffectiveScale()) or uiScale
            if bScale > 0 and readerScale > 0 then
                bInset = 4.0 * bScale / (readerScale * uiScale)
            end
        end
        frame.headerBg:ClearAllPoints()
        frame.headerBg:SetPoint("TOPLEFT", frame.headerHost, "TOPLEFT", bInset, -bInset)
        frame.headerBg:SetPoint("BOTTOMRIGHT", frame.headerHost, "BOTTOMRIGHT", -bInset, 0)
        if frame.headerBgBase then
            frame.headerBgBase:ClearAllPoints()
            frame.headerBgBase:SetAllPoints(frame.headerBg)
        end
        if frame.headerRule then
            frame.headerRule:ClearAllPoints()
            frame.headerRule:SetPoint("BOTTOMLEFT", frame.headerHost, "BOTTOMLEFT", bInset, 0)
            frame.headerRule:SetPoint("BOTTOMRIGHT", frame.headerHost, "BOTTOMRIGHT", -bInset, 0)
        end
    end
    self:SyncStrata()

    if withMotion and State.activeTab ~= "map" and ns.DrawerMotion and type(ns.DrawerMotion.Open) == "function" then
        if type(ns.DrawerMotion.CancelClose) == "function" then
            ns.DrawerMotion:CancelClose(frame)
        end
        frame:SetAlpha(1)
        ns.DrawerMotion:Open(frame, drawer, frame, "dialog", self._dockSide, delay)
    end
    Graph.dirtyTransform = true
    return true
end

function Reader:CloseWithMotion()
    local frame = UI.frame
    if not (frame and frame:IsShown()) then return false end
    if self._closing then return true end
    local drawer = self._dockDrawer or (ns.QuestDrawer and ns.QuestDrawer.frame)
    if self._docked and State.activeTab ~= "map" and drawer and ns.DrawerMotion and type(ns.DrawerMotion.Close) == "function" then
        self._closing = true
        ns.DrawerMotion:Close(frame, drawer, frame, "dialog", function()
            self._closing = false
            frame:SetAlpha(1)
            frame:Hide()
        end, nil, self._dockSide or "left")
        return true
    end
    frame:Hide()
    return true
end

ensureWindow = function()
    if UI.frame then return UI.frame end

    local frame = CreateFrame("Frame", WINDOW_NAME, _G.UIParent)
    frame:SetSize(WINDOW_W, WINDOW_H)
    frame:SetPoint("CENTER", _G.UIParent, "CENTER", 0, 20)
    frame:SetFrameStrata("DIALOG")
    frame:SetFrameLevel(10)
    frame:SetToplevel(false)
    frame:EnableMouse(true)
    frame:SetMovable(false)
    frame:SetClampedToScreen(true)
    frame:Hide()

    local skin = ns.DarkSkin
    if skin and skin.Panel and skin.StylePanelBackground then
        local border = skin:Panel(frame, "dialog", 0)
        local fill = frame:CreateTexture(nil, "BACKGROUND", nil, -7)
        fill:SetTexture(TEX_WHITE)
        skin:StylePanelBackground(fill, border)
        local obsidian = frame:CreateTexture(nil, "BACKGROUND", nil, -8)
        obsidian:SetAllPoints(fill)
        obsidian:SetColorTexture(0.025, 0.030, 0.042, 0.94)
        frame.border = border
        frame.fill = fill
        frame.obsidian = obsidian
    else
        local fill = frame:CreateTexture(nil, "BACKGROUND", nil, -8)
        fill:SetAllPoints(frame)
        fill:SetColorTexture(0.03, 0.035, 0.048, 0.96)
        frame.fill = fill
    end

    -- Single matching raised TitlePlate on top rim ("Knowledge") for Reader/Graph/People/Subagent
    -- (hidden on Map tab where WorldMapFrame's own "Map" plate owns the top rim).
    if skin and type(skin.TitlePlate) == "function" then
        frame.titlePlate = skin:TitlePlate(frame, nil, "Knowledge")
    end

    -- Classic Interior Header Bar (38 high: fits cleanly inside WorldMapFrame's top black strip)
    local headerHost = CreateFrame("Frame", nil, frame)
    headerHost:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, 0)
    headerHost:SetPoint("TOPRIGHT", frame, "TOPRIGHT", 0, 0)
    headerHost:SetHeight(HEADER_H)
    headerHost:EnableMouse(true)
    headerHost:RegisterForDrag("LeftButton")
    headerHost:SetScript("OnDragStart", function() if frame:IsMovable() then frame:StartMoving() end end)
    headerHost:SetScript("OnDragStop", function() if frame:IsMovable() then frame:StopMovingOrSizing() end end)
    frame.headerHost = headerHost
    if frame.titlePlate then
        frame.titlePlate.levelAnchor = headerHost
        frame.titlePlate.levelOffset = 6
        frame.titlePlate.yLift = -0.5
        if skin and type(skin.TitlePlate) == "function" then
            skin:TitlePlate(frame, nil, "Knowledge")
        end
    end

    -- Full-width theme-matched backing shown on the Map tab so WorldMapFrame's
    -- old top chrome never bleeds through and the header blends seamlessly with
    -- the active carved wood / burgundy / walnut / classic theme.
    local headerBgBase = headerHost:CreateTexture(nil, "BACKGROUND", nil, -7)
    headerBgBase:SetPoint("TOPLEFT", headerHost, "TOPLEFT", 4.5, -4.5)
    headerBgBase:SetPoint("BOTTOMRIGHT", headerHost, "BOTTOMRIGHT", -4.5, 0)
    headerBgBase:SetColorTexture(0.03, 0.025, 0.025, 0.98)
    headerBgBase:Hide()
    frame.headerBgBase = headerBgBase

    local headerBg = headerHost:CreateTexture(nil, "BACKGROUND", nil, -6)
    headerBg:SetPoint("TOPLEFT", headerHost, "TOPLEFT", 4.5, -4.5)
    headerBg:SetPoint("BOTTOMRIGHT", headerHost, "BOTTOMRIGHT", -4.5, 0)
    if skin and skin.PaintFill then
        skin:PaintFill(headerBg)
    else
        headerBg:SetColorTexture(0.04, 0.035, 0.035, 0.98)
    end
    headerBg:Hide()
    frame.headerBg = headerBg

    -- Left Header: Emblem + Title + Subtitle + Live Thinking Pill
    local emblemBox = CreateFrame("Frame", nil, headerHost)
    emblemBox:SetSize(24, 24)
    emblemBox:SetPoint("TOPLEFT", headerHost, "TOPLEFT", 10, -7)
    applyInsetChrome(emblemBox, 0.04, 0.045, 0.06, 0.94)
    local emblem = emblemBox:CreateTexture(nil, "ARTWORK")
    emblem:SetTexture(TEX_BOOK)
    emblem:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    emblem:SetPoint("TOPLEFT", emblemBox, "TOPLEFT", 3, -3)
    emblem:SetPoint("BOTTOMRIGHT", emblemBox, "BOTTOMRIGHT", -3, 3)

    local rr, rg, rb = rimRGB()
    local title = createFontString(headerHost, 11.5, rr, rg, rb, true, "LEFT")
    title:SetPoint("TOPLEFT", headerHost, "TOPLEFT", 40, -6)
    title:SetText("Knowledge")
    frame.headerTitle = title
    local function paintReaderSurfaces()
        local hr, hg, hb = rimRGB()
        if skin and skin.headerTextColor then
            hr, hg, hb = skin.headerTextColor[1] or hr, skin.headerTextColor[2] or hg, skin.headerTextColor[3] or hb
        end
        title:SetTextColor(hr, hg, hb, 1)
        local isChar = skin and skin.material == "charcoal"
        local warm = skin and (skin.material == "espresso" or skin.panelGrain == true)
        if frame.obsidian then
            if isChar then frame.obsidian:SetColorTexture(0.034, 0.036, 0.040, 0.94)
            elseif warm then frame.obsidian:SetColorTexture(0.034, 0.028, 0.024, 0.94)
            else frame.obsidian:SetColorTexture(0.025, 0.030, 0.042, 0.94) end
        end
        if frame.headerBgBase then
            if isChar then frame.headerBgBase:SetColorTexture(0.032, 0.034, 0.038, 0.98)
            elseif warm then frame.headerBgBase:SetColorTexture(0.032, 0.026, 0.022, 0.98)
            else frame.headerBgBase:SetColorTexture(0.025, 0.030, 0.042, 0.98) end
        end
        for bgTex, spec in pairs(insetChromes) do
            paintInsetBg(bgTex, spec[1], spec[2], spec[3], spec[4])
        end
        for b in pairs(trackedButtons) do
            if b.SetActive then b:SetActive(b.isActive) end
        end
    end
    paintReaderSurfaces()
    if skin and skin.OnTheme then
        skin:OnTheme(function()
            paintReaderSurfaces()
            if frame:IsShown() then Reader:QueueMapSlotFit() end
        end)
    end

    local subtitle = createFontString(headerHost, 8.0, 0.66, 0.66, 0.62, false, "LEFT")
    subtitle:SetPoint("TOPLEFT", headerHost, "TOPLEFT", 40, -21)
    subtitle:SetText("Companion")
    frame.subtitle = subtitle

    -- Live Companion Thinking Pill
    local pill = CreateFrame("Frame", nil, headerHost)
    pill:SetSize(90, 20)
    pill:SetPoint("TOPLEFT", headerHost, "TOPLEFT", 134, -9)
    applyInsetChrome(pill, 0.032, 0.040, 0.056, 0.95)

    local pillDot = pill:CreateTexture(nil, "ARTWORK")
    pillDot:SetTexture(TEX_CIRCLE)
    pillDot:SetSize(7, 7)
    pillDot:SetPoint("LEFT", pill, "LEFT", 6, 0)
    frame.pillDot = pillDot

    local waveHost = CreateFrame("Frame", nil, pill)
    waveHost:SetSize(11, 12)
    waveHost:SetPoint("LEFT", pillDot, "RIGHT", 4, 0)
    frame.pillWaves = {}
    for i = 1, 3 do
        local bar = waveHost:CreateTexture(nil, "ARTWORK")
        bar:SetWidth(2)
        bar:SetHeight(4)
        bar:SetPoint("BOTTOMLEFT", waveHost, "BOTTOMLEFT", (i - 1) * 4, 0)
        frame.pillWaves[i] = bar
    end

    local pillLabel = createFontString(pill, 8.0, 0.72, 0.72, 0.70, false, "LEFT")
    pillLabel:SetPoint("LEFT", waveHost, "RIGHT", 4, 0)
    pillLabel:SetPoint("RIGHT", pill, "RIGHT", -4, 0)
    pillLabel:SetWordWrap(false)
    pillLabel:SetText("IDLE")
    frame.pillLabel = pillLabel

    -- Center: Classic 5 Interior DarkSkin Buttons ([Reader] [Graph] [People] [Subagent] [Map])
    local tabSpecs = {
        { id = "reader",   label = "Reader",   w = 56 },
        { id = "graph",    label = "Graph",    w = 52 },
        { id = "people",   label = "People",   w = 54 },
        { id = "subagent", label = "Subagent", w = 64 },
        { id = "map",      label = "Map",      w = 46, secure = true },
    }
    local tx = 232
    for _, spec in ipairs(tabSpecs) do
        local btn
        if spec.secure then
            btn = createFlatButton(headerHost, spec.label, spec.w, 20, function()
                if _G.WorldMapFrame and _G.WorldMapFrame:IsShown() then
                    selectTab("map")
                end
            end, 8.8, "SecureActionButtonTemplate")
        else
            btn = createFlatButton(headerHost, spec.label, spec.w, 20, function()
                selectTab(spec.id)
            end, 8.8)
        end
        btn:SetPoint("TOPLEFT", headerHost, "TOPLEFT", tx, -9)
        UI.tabs[spec.id] = btn
        tx = tx + spec.w + 3
    end

    -- Right Header: Search Box + Roleplay Settings Button + Secure Close X
    local closeBtn = createFlatButton(headerHost, "X", 20, 20, function()
        if not (_G.WorldMapFrame and _G.WorldMapFrame:IsShown()) then
            Reader:CloseWithMotion()
        end
    end, 9, "SecureActionButtonTemplate")
    closeBtn:SetPoint("TOPRIGHT", headerHost, "TOPRIGHT", -10, -9)
    frame.closeBtn = closeBtn

    local rpBtn = createFlatButton(headerHost, "Roleplay", 58, 20, function()
        if ns.OptionsWindow and type(ns.OptionsWindow.Open) == "function" then
            ns.OptionsWindow:Open("roleplay")
        end
    end, 8.6)
    rpBtn:SetPoint("RIGHT", closeBtn, "LEFT", -5, 0)
    rpBtn.tooltipTitle = "Roleplay Options"
    rpBtn.tooltipBody = "Opens /squanchon directly to Roleplay status, Guild stance, and People tracking settings."
    frame.rpBtn = rpBtn

    local updateScanRpButton
    local scanRpBtn = createFlatButton(headerHost, "Scan RP", 74, 20, function()
        local rp = ns.RoleplayProtocol
        if not (rp and type(rp.ScanMap) == "function") then return end
        local sent, waitSec = rp:ScanMap()
        if sent then
            frame.scanRpBtn._scanningUntil = (GetTime and GetTime() or 0) + 1.5
            frame.scanRpBtn._showPinDuringCooldown = false
        elseif waitSec and waitSec > 0 then
            frame.scanRpBtn._scanningUntil = 0
            frame.scanRpBtn._showPinDuringCooldown = false
        end
        if updateScanRpButton then updateScanRpButton() end
    end, 8.6)
    scanRpBtn:SetPoint("RIGHT", rpBtn, "LEFT", -6, 0)
    scanRpBtn.tooltipTitle = "Scan Zone for Roleplayers"
    scanRpBtn.tooltipBody = "Broadcasts an MSP/TRP3-compatible zone map scan for nearby roleplayers and displays responding IC/LFC/ST/OOC pins on the map."
    scanRpBtn:Hide()
    frame.scanRpBtn = scanRpBtn

    updateScanRpButton = function()
        local btn = frame.scanRpBtn
        if not btn then return end
        local rp = ns.RoleplayProtocol
        local now = GetTime and GetTime() or 0
        local rem = 0
        local count = 0
        if rp then
            if type(rp.scanCooldownUntil) == "number" and rp.scanCooldownUntil > now then
                rem = math.ceil(rp.scanCooldownUntil - now)
            end
            if type(rp.GetMapScanPins) == "function" then
                local okP, pins = pcall(rp.GetMapScanPins, rp)
                if okP and type(pins) == "table" then
                    count = #pins
                end
            end
        end

        local scanning = (btn._scanningUntil and now < btn._scanningUntil) and true or false
        if scanning then
            btn:SetLabel("Scanning...")
            btn:SetActive(true)
        elseif rem > 0 and not (btn._showPinDuringCooldown and count > 0) then
            btn:SetLabel("Scan (" .. rem .. "s)")
            btn:SetActive(false)
        elseif count > 0 then
            btn:SetLabel("Scan RP (" .. count .. ")")
            btn:SetActive(false)
        else
            btn:SetLabel("Scan RP")
            btn:SetActive(false)
        end

        if (rem > 0 or scanning) and frame:IsShown() and _G.C_Timer and _G.C_Timer.After then
            local token = (btn._timerToken or 0) + 1
            btn._timerToken = token
            local delay = scanning and math.max(0.25, math.min(1.0, btn._scanningUntil - now)) or 1.0
            _G.C_Timer.After(delay, function()
                if btn._timerToken == token then
                    updateScanRpButton()
                end
            end)
        else
            btn._timerToken = (btn._timerToken or 0) + 1
        end
    end
    frame.UpdateScanRpButton = updateScanRpButton

    if ns.RoleplayProtocol and type(ns.RoleplayProtocol.RegisterCallback) == "function" then
        ns.RoleplayProtocol:RegisterCallback(function(kind)
            if kind == "map_scan_started" and frame.scanRpBtn then
                frame.scanRpBtn._scanningUntil = (GetTime and GetTime() or 0) + 1.5
                frame.scanRpBtn._showPinDuringCooldown = false
                updateScanRpButton()
            elseif kind == "map_pin" and frame.scanRpBtn then
                frame.scanRpBtn._scanningUntil = 0
                frame.scanRpBtn._showPinDuringCooldown = true
                updateScanRpButton()
            end
        end)
    end

    local searchBox = createInputBox(headerHost, 152, 20, "Filter...")
    searchBox:SetPoint("RIGHT", rpBtn, "LEFT", -6, 0)
    searchBox.onChanged = function(_, text)
        State.searchText = text or ""
        if State.activeTab == "reader" then
            rebuildReaderTree()
        elseif State.activeTab == "people" then
            refreshPeopleList()
        elseif State.activeTab == "graph" then
            updateGraphAnimation(0)
        end
    end
    frame.searchBox = searchBox

    -- Header Divider Rule
    local headerRule = headerHost:CreateTexture(nil, "ARTWORK")
    if skin and skin.SmallRule then skin:SmallRule(headerRule) else headerRule:SetColorTexture(0.5, 0.4, 0.2, 0.5); headerRule:SetHeight(1) end
    headerRule:SetPoint("BOTTOMLEFT", headerHost, "BOTTOMLEFT", 10, 0)
    headerRule:SetPoint("BOTTOMRIGHT", headerHost, "BOTTOMRIGHT", -10, 0)
    frame.headerRule = headerRule

    -- Tab Content Host
    local contentHost = CreateFrame("Frame", nil, frame)
    contentHost:SetPoint("TOPLEFT", frame, "TOPLEFT", 8, -(HEADER_H + 2))
    contentHost:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -8, 8)
    frame.contentHost = contentHost

    for _, spec in ipairs(tabSpecs) do
        if spec.id ~= "map" then
            local tabFrame = CreateFrame("Frame", nil, contentHost)
            tabFrame:SetAllPoints(contentHost)
            tabFrame:Hide()
            UI.tabFrames[spec.id] = tabFrame
        end
    end

    buildReaderTab(UI.tabFrames.reader)
    buildGraphTab(UI.tabFrames.graph)
    buildPeopleTab(UI.tabFrames.people)
    buildSubagentTab(UI.tabFrames.subagent)

    if _G.UISpecialFrames then
        local exists = false
        for _, name in ipairs(_G.UISpecialFrames) do
            if name == WINDOW_NAME then exists = true; break end
        end
        if not exists then table.insert(_G.UISpecialFrames, WINDOW_NAME) end
    end
    if type(ns.TrackMenuFrame) == "function" then
        ns:TrackMenuFrame(frame)
    end

    frame:SetScript("OnShow", function(self)
        self:SetScript("OnUpdate", onWindowUpdate)
        refreshHeaderStatus()
        Reader:SyncStrata()
        Reader:SyncSecureButtons()
        selectTab(State.activeTab)
    end)
    frame:SetScript("OnHide", function(self)
        self:SetScript("OnUpdate", nil)
        Reader._closing = false
        Reader._finalHeight = nil
        Graph.dragging = false
        if self.searchBox then self.searchBox:ClearFocus() end
        if self.scanRpBtn then self.scanRpBtn._timerToken = (self.scanRpBtn._timerToken or 0) + 1 end
        if UI.peopleDossier and UI.peopleDossier.noteEdit then
            UI.peopleDossier.noteEdit:ClearFocus()
        end
        -- Release QuestDrawer reach only if WorldMapFrame isn't holding it open
        local mapShown = _G.WorldMapFrame and _G.WorldMapFrame:IsShown()
        if Reader._docked and not mapShown and ns.QuestDrawer and type(ns.QuestDrawer.SetReach) == "function" then
            ns.QuestDrawer:SetReach(nil)
        end
        if type(ns.NotifyCompanionBridge) == "function" then
            ns.NotifyCompanionBridge("onReaderToggle", { open = false, tab = State.activeTab })
        end
    end)

    UI.frame = frame
    Reader:SyncStrata()
    Reader:SyncSecureButtons()
    return frame
end

-- ---------------------------------------------------------------------------
-- Public Vendor-Neutral API on _G.SquanchOn (ns)
-- ---------------------------------------------------------------------------

function ns:LoadCompanionKnowledge(feedOrJson)
    local feed, err = decodeInput(feedOrJson)
    if not feed then return false, err end
    indexFeed(feed, false)
    return true
end

function ns:SetCompanionActivity(payloadOrJson)
    return Reader:SetActivity(payloadOrJson)
end

function ns:OpenCompanionReader(tab, targetId)
    if not State.feed then
        indexFeed(buildFallbackSeed(), true)
    end
    local frame = ensureWindow()
    if Reader._closing and ns.DrawerMotion and type(ns.DrawerMotion.CancelClose) == "function" then
        ns.DrawerMotion:CancelClose(frame)
        Reader._closing = false
    end
    local targetTab = tab or State.activeTab or "reader"
    if targetId and type(targetId) == "string" and trim(targetId) ~= "" then
        local t = trim(targetId)
        if State.articleById[t] then
            openArticleById(t, false)
            if targetTab == "graph" then
                Graph.selectedId = State.articleById[t].id
            end
        else
            local pKey = string.lower(t)
            if getPeopleStore()[pKey] then
                State.selectedPersonKey = pKey
                if not tab then targetTab = "people" end
            end
        end
    end
    local norm = string.lower(trim(tostring(targetTab)))
    if norm == "agent" then norm = "subagent" end
    if norm == "map" and not (_G.WorldMapFrame and _G.WorldMapFrame:IsShown()) then
        norm = "reader"
    end
    State.activeTab = norm
    if frame:IsShown() then
        Reader:FitToMapSlot(false)
        selectTab(State.activeTab)
    else
        Reader:FitToMapSlot(false)
        frame:Show()
        Reader:FitToMapSlot(true)
    end
    if not Reader._docked and frame.Raise then frame:Raise() end
    return true
end

function ns:CloseCompanionReader()
    if UI.frame and UI.frame:IsShown() then
        return Reader:CloseWithMotion()
    end
    return false
end

function ns:ToggleCompanionReader(tab)
    if UI.frame and UI.frame:IsShown() and not Reader._closing then
        if tab then
            local norm = string.lower(trim(tostring(tab)))
            if norm == "agent" then norm = "subagent" end
            if norm ~= State.activeTab then
                selectTab(norm)
                return true
            end
        end
        if _G.WorldMapFrame and _G.WorldMapFrame:IsShown() and State.activeTab ~= "map" then
            selectTab("map")
            return false
        end
        Reader:CloseWithMotion()
        return false
    end
    return self:OpenCompanionReader(tab or State.activeTab or "reader")
end

function ns:IsCompanionReaderOpen()
    return UI.frame ~= nil and UI.frame:IsShown() and State.activeTab ~= "map" and true or false
end

function ns:GetCompanionPeople(limit)
    local sorted = getSortedPeople(tonumber(limit) or 50)
    local out = {}
    for _, item in ipairs(sorted) do
        local e = item.data
        local lines = {}
        for _, ln in ipairs(type(e.recentLines) == "table" and e.recentLines or {}) do
            lines[#lines + 1] = {
                ts = ln.ts,
                dir = ln.dir,
                channel = ln.channel,
                text = ln.text,
                zone = ln.zone,
            }
        end
        out[#out + 1] = {
            name = e.name,
            realm = e.realm,
            guid = e.guid,
            classFile = e.classFile,
            className = e.className,
            race = e.race,
            sex = e.sex,
            level = e.level,
            guild = e.guild,
            faction = e.faction,
            zone = e.zone,
            stance = e.stance or "unknown",
            addedFriend = e.addedFriend == true or nil,
            friendTag = e.addedFriend == true and (e.friendTag or FRIEND_TAG) or nil,
            summary = e.summary or "",
            note = e.note or "",
            source = e.source or "live",
            articleId = e.articleId,
            firstSeen = e.firstSeen,
            lastSeen = e.lastSeen,
            lastChannel = e.lastChannel,
            interactions = e.interactions or 0,
            recentLines = lines,
        }
    end
    return out
end

function ns:UpsertCompanionPerson(entryOrJson)
    local entry, err = decodeInput(entryOrJson)
    if not entry then return false, err end
    local saved, key = upsertPersonInternal(entry, true)
    if not saved then return false, "missing player name" end
    Graph.dirtyLayout = true
    if UI.frame and UI.frame:IsShown() then
        if State.activeTab == "people" then
            refreshPeopleList()
            if State.selectedPersonKey == key then
                renderPersonDossier(key)
            end
        elseif State.activeTab == "reader" then
            rebuildReaderTree()
        elseif State.activeTab == "graph" then
            rebuildGraphModel()
            renderGraphStatic()
        end
    end
    return true
end

function ns:AddCompanionFriend(name, note)
    local shortName, realm = shortNameAndRealm(name)
    if shortName == "" then return false, "missing_name" end
    return addTaggedCharacterFriend(shortName, realm, nil, "COMMAND", "", note)
end

function ns:IsCompanionAddedFriend(name)
    local shortName = shortNameAndRealm(name)
    if shortName == "" then return false end
    local friends = getFriendsStore()
    return friends[string.lower(shortName)] ~= nil
end

-- ---------------------------------------------------------------------------
-- Live Theme Subscription & Event Listeners
-- ---------------------------------------------------------------------------

if ns.DarkSkin and type(ns.DarkSkin.OnTheme) == "function" then
    ns.DarkSkin:OnTheme(function()
        refreshHeaderStatus()
        if UI.chatBtn and UI.chatBtn.icon then
            UI.chatBtn.icon:SetVertexColor(1, 1, 1, 1)
        end
        if UI.frame and UI.frame:IsShown() then
            selectTab(State.activeTab)
        end
    end)
end

local eventFrame = CreateFrame("Frame")
eventFrame:RegisterEvent("PLAYER_LOGIN")
eventFrame:RegisterEvent("PLAYER_ENTERING_WORLD")
eventFrame:RegisterEvent("PLAYER_REGEN_ENABLED")
pcall(eventFrame.RegisterEvent, eventFrame, "PLAYER_TARGET_CHANGED")
pcall(eventFrame.RegisterEvent, eventFrame, "UPDATE_MOUSEOVER_UNIT")
pcall(eventFrame.RegisterEvent, eventFrame, "GROUP_ROSTER_UPDATE")
pcall(eventFrame.RegisterEvent, eventFrame, "UNIT_MODEL_CHANGED")
pcall(eventFrame.RegisterEvent, eventFrame, "UNIT_PORTRAIT_UPDATE")
for evt in pairs(TRACKED_CHAT_EVENTS) do
    pcall(eventFrame.RegisterEvent, eventFrame, evt)
end

eventFrame:SetScript("OnEvent", function(_, event, ...)
    if event == "PLAYER_LOGIN" or event == "PLAYER_ENTERING_WORLD" then
        getPeopleStore()
        if not State.feed then
            indexFeed(buildFallbackSeed(), true)
        end
        enrichGroupRoster()
        Reader:EnsureMapSlotHooks()
        if _G.C_Timer and _G.C_Timer.After then
            _G.C_Timer.After(0.25, function()
                Reader:UpdateChatButton()
                Reader:EnsureMapSlotHooks()
                Reader:SyncSecureButtons()
                if _G.WorldMapFrame and _G.WorldMapFrame:IsShown() then
                    Reader:OnWorldMapShown()
                end
            end)
        else
            Reader:UpdateChatButton()
            Reader:SyncSecureButtons()
        end
        return
    elseif event == "PLAYER_REGEN_ENABLED" then
        if Reader._securePending then
            Reader:SyncSecureButtons()
        end
        return
    elseif event == "PLAYER_TARGET_CHANGED" then
        pcall(inspectPlayerUnit, "target")
        return
    elseif event == "UPDATE_MOUSEOVER_UNIT" then
        pcall(inspectPlayerUnit, "mouseover")
        return
    elseif event == "GROUP_ROSTER_UPDATE" then
        pcall(enrichGroupRoster)
        return
    elseif event == "UNIT_MODEL_CHANGED" or event == "UNIT_PORTRAIT_UPDATE" then
        local unit = ...
        if unit == "player" and UI.frame and UI.frame:IsShown() and State.activeTab == "subagent" then
            refreshSubagentPortrait()
        end
        return
    end
    pcall(handleTrackedChatEvent, event, ...)
end)

-- ---------------------------------------------------------------------------
-- Slash Commands: /sqreader, /sqknowledge, /sqpeople
-- ---------------------------------------------------------------------------

_G.SLASH_SQUANCHONREADER1 = "/sqreader"
_G.SLASH_SQUANCHONREADER2 = "/sqknowledge"
_G.SlashCmdList["SQUANCHONREADER"] = function(raw)
    local cmd = string.lower(trim(raw or ""))
    if cmd == "" or cmd == "toggle" then
        ns:ToggleCompanionReader()
    elseif cmd == "close" or cmd == "hide" then
        ns:CloseCompanionReader()
    elseif cmd == "map" then
        ns:OpenCompanionReader("map")
    elseif cmd == "reader" or cmd == "articles" then
        ns:OpenCompanionReader("reader")
    elseif cmd == "graph" or cmd == "tree" then
        ns:OpenCompanionReader("graph")
    elseif cmd == "people" or cmd == "allies" then
        ns:OpenCompanionReader("people")
    elseif cmd == "agent" or cmd == "subagent" then
        ns:OpenCompanionReader("subagent")
    elseif cmd == "demo" or cmd == "animate" then
        ns:OpenCompanionReader("graph")
        Reader:StartDemoAnimation()
    elseif cmd == "testfriend" or cmd == "friendprompt" then
        showFriendAddPrompt("Kargath", "Forever", nil, "SAY", "Hey Squancher, I'm adding you so we can run Ragefire Chasm later!", true)
    elseif cmd == "closefriend" then
        hideFriendAddPrompt()
    else
        chatNotice("Usage: /sqreader [toggle | map | reader | graph | people | subagent | demo | testfriend | close]")
    end
end

_G.SLASH_SQUANCHONPEOPLE1 = "/sqpeople"
_G.SlashCmdList["SQUANCHONPEOPLE"] = function()
    ns:OpenCompanionReader("people")
end
