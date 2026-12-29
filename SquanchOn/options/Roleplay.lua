-- SPDX-License-Identifier: MIT
-- Roleplay page: active roleplay toggle, guild stance, tracked people ledger,
-- and quick launchers for the in-game Companion Knowledge Reader.
local _, ns = ...
local Options = ns.Options

local DEFAULTS = {
    roleplayActive = true,
    narrateSelfChat = true,
    rpStatus = 'ic',
    rpCurrently = '',
    rpMapScanVisible = true,
    lookingForGuild = false,
    guildDeclineStyle = 'firm',
    guildNote = '',
    trackPeople = true,
    friendAddMode = 'prompt',
    readerChatButton = true,
}

local VALID_RP_STATUSES = {
    ic = true,
    lfc = true,
    ooc = true,
}

local VALID_DECLINE_STYLES = {
    firm = true,
    casual = true,
    brief = true,
}

local VALID_FRIEND_ADD_MODES = {
    prompt = true,
    auto = true,
    off = true,
}

local sessionFallback = {}

local function trim(text)
    if type(text) ~= 'string' then return '' end
    return (text:gsub('^%s+', ''):gsub('%s+$', ''))
end

local function activeDB()
    if type(ns.db) == 'table' then return ns.db end
    if type(_G.SquanchOnDB) == 'table' then return _G.SquanchOnDB end
    return nil
end

local function readSetting(key)
    local db = activeDB()
    local store = db and type(db.roleplay) == 'table' and db.roleplay or sessionFallback
    local value = store[key]
    if value == nil then return DEFAULTS[key] end
    return value
end

local function normalizeSetting(key, value)
    if key == 'roleplayActive' or key == 'narrateSelfChat' or key == 'rpMapScanVisible'
        or key == 'lookingForGuild' or key == 'trackPeople' or key == 'readerChatButton' then
        if value == nil then return DEFAULTS[key] end
        return value == true
    elseif key == 'rpStatus' then
        local st = type(value) == 'string' and string.lower(trim(value)) or ''
        if VALID_RP_STATUSES[st] then return st end
        return DEFAULTS.rpStatus
    elseif key == 'rpCurrently' then
        if value == nil then return '' end
        local text = trim(tostring(value))
        if #text > 160 then text = string.sub(text, 1, 160) end
        return text
    elseif key == 'guildDeclineStyle' then
        local style = type(value) == 'string' and string.lower(trim(value)) or ''
        if VALID_DECLINE_STYLES[style] then return style end
        return DEFAULTS.guildDeclineStyle
    elseif key == 'friendAddMode' then
        local mode = type(value) == 'string' and string.lower(trim(value)) or ''
        if VALID_FRIEND_ADD_MODES[mode] then return mode end
        return DEFAULTS.friendAddMode
    elseif key == 'guildNote' then
        if value == nil then return '' end
        local text = trim(tostring(value))
        if #text > 160 then text = string.sub(text, 1, 160) end
        return text
    end
    return value
end

local function writeSetting(key, value)
    local normalized = normalizeSetting(key, value)
    local db = activeDB()
    local store
    if db then
        if type(db.roleplay) ~= 'table' then db.roleplay = {} end
        store = db.roleplay
        -- Migrate any pre-login edits once saved variables become available.
        if next(sessionFallback) then
            for k, v in pairs(sessionFallback) do
                if store[k] == nil then store[k] = v end
                sessionFallback[k] = nil
            end
        end
    else
        store = sessionFallback
    end
    if normalized == DEFAULTS[key] then
        store[key] = nil
    else
        store[key] = normalized
    end
    return normalized
end

local function refreshRoleplayUI(key)
    local reader = ns.CompanionReader
    if reader then
        if (key == nil or key == 'readerChatButton') and type(reader.UpdateChatButton) == 'function' then
            pcall(reader.UpdateChatButton, reader)
        end
        if type(reader.OnRoleplayChanged) == 'function' then
            pcall(reader.OnRoleplayChanged, reader, ns:GetRoleplaySettings())
        end
    end
    if ns.RoleplayProtocol and type(ns.RoleplayProtocol.OnRoleplaySettingsChanged) == 'function' then
        pcall(ns.RoleplayProtocol.OnRoleplaySettingsChanged, ns.RoleplayProtocol, ns:GetRoleplaySettings(), key)
    end
    if ns.OptionsWindow then
        ns.OptionsWindow.dirty = true
    end
end

local function notifyRoleplayChanged(key, silent)
    refreshRoleplayUI(key)
    if not silent and type(ns.NotifyCompanionBridge) == 'function' then
        ns.NotifyCompanionBridge('onRoleplayChanged', ns:GetRoleplaySettings())
    end
end

function ns:GetRoleplaySettings()
    local friendMode = tostring(readSetting('friendAddMode') or DEFAULTS.friendAddMode)
    return {
        roleplayActive = readSetting('roleplayActive') ~= false,
        narrateSelfChat = readSetting('narrateSelfChat') ~= false,
        rpStatus = tostring(readSetting('rpStatus') or DEFAULTS.rpStatus),
        rpCurrently = tostring(readSetting('rpCurrently') or ''),
        rpMapScanVisible = readSetting('rpMapScanVisible') ~= false,
        lookingForGuild = readSetting('lookingForGuild') == true,
        guildDeclineStyle = tostring(readSetting('guildDeclineStyle') or DEFAULTS.guildDeclineStyle),
        guildNote = tostring(readSetting('guildNote') or ''),
        trackPeople = readSetting('trackPeople') ~= false,
        friendAddMode = friendMode,
        autoAddFriends = friendMode == 'auto',
        readerChatButton = readSetting('readerChatButton') ~= false,
    }
end

function ns:SetRoleplaySetting(key, value, silent)
    if DEFAULTS[key] == nil then return false end
    writeSetting(key, value)
    notifyRoleplayChanged(key, silent == true)
    return true
end

if not Options then return end

Options:Category({
    id = 'roleplay',
    title = 'Roleplay',
    order = 82,
    desc = 'Roleplay status, guild stance, people talked to, and the in-game Knowledge Reader.',
})

local function sparseOption(key, spec)
    spec.id = 'roleplay.' .. key
    spec.default = DEFAULTS[key]
    spec.combatSafe = true
    spec.get = function()
        return readSetting(key)
    end
    spec.set = function(_, value)
        writeSetting(key, value)
    end
    local extraApply = spec.apply
    spec.apply = function(ctx, value, old)
        if type(extraApply) == 'function' then
            extraApply(ctx, value, old)
        end
        notifyRoleplayChanged(key, false)
    end
    return spec
end

Options:Add('roleplay', {
    sparseOption('roleplayActive', {
        type = 'toggle',
        label = 'Roleplay active',
        section = 'Roleplay status',
        order = 10,
        desc = 'Allows your companion to talk and roleplay in world chat or voice. You can also pause or resume by voice (e.g. "stop roleplaying" / "start roleplaying").',
        keywords = 'roleplay rp active pause resume mute companion voice chat',
    }),
    sparseOption('narrateSelfChat', {
        type = 'toggle',
        label = 'Narrate own chat while roleplaying',
        section = 'Roleplay status',
        order = 15,
        desc = 'Voices your own messages (and companion in-game chat lines) in your character\'s voice whenever posted to enabled chat voice channels such as /say or /1 General while Roleplay active is on.',
        keywords = 'narrate self chat voice say general roleplay speak own lines',
        disabled = function() return readSetting('roleplayActive') == false end,
    }),
    sparseOption('rpStatus', {
        type = 'choice',
        label = 'MSP / TRP3 character status',
        section = 'Roleplay status',
        order = 20,
        values = { 'ic', 'lfc', 'ooc' },
        labels = { 'In Character (IC)', 'Looking for Contact (LFC)', 'Out of Character (OOC)' },
        desc = 'Broadcasts your roleplay status to Total RP 3, MyRolePlay, and XRP users via the Mary Sue Protocol (MSP).',
        keywords = 'msp trp3 mrp xrp ic ooc looking for contact status roleplay',
        disabled = function() return readSetting('roleplayActive') == false end,
    }),
    sparseOption('rpCurrently', {
        type = 'text',
        label = 'MSP / TRP3 "Currently" status',
        section = 'Roleplay status',
        order = 25,
        wide = true,
        allowEmpty = true,
        maxLetters = 160,
        desc = 'Short status blurb shown to TRP3 / MRP / XRP roleplayers hovering over you (leave blank for automatic zone-aware status).',
        keywords = 'currently msp trp3 status blurb roleplay profile',
    }),
    sparseOption('rpMapScanVisible', {
        type = 'toggle',
        label = 'Appear on TRP3 map scans',
        section = 'Roleplay status',
        order = 30,
        desc = 'Responds to Total RP 3 zone map scans so nearby roleplayers can see you on their map.',
        keywords = 'map scan trp3 xtensionxtooltip2 location visible roleplay',
    }),

    sparseOption('lookingForGuild', {
        type = 'toggle',
        label = 'Looking for a guild',
        section = 'Guild stance',
        order = 10,
        desc = 'When off, your companion knows you are not looking for a guild right now and will explicitly turn down guild invites or pitches in roleplay.',
        keywords = 'guild invite recruitment looking solo decline stance',
    }),
    sparseOption('guildDeclineStyle', {
        type = 'choice',
        label = 'Decline style',
        section = 'Guild stance',
        order = 20,
        values = { 'firm', 'casual', 'brief' },
        labels = { 'Gruff in-character decline', 'Casual — rolling solo for now', 'Keep it brief' },
        desc = 'Tone your companion uses when turning down guild invites or pitches.',
        keywords = 'guild decline tone gruff casual brief roleplay',
        disabled = function() return readSetting('lookingForGuild') == true end,
    }),
    sparseOption('guildNote', {
        type = 'text',
        label = 'Custom guild / RP note',
        section = 'Guild stance',
        order = 30,
        wide = true,
        allowEmpty = true,
        maxLetters = 160,
        desc = 'Optional note for your companion when guilds or recruitment come up (for example: running solo with friends for now).',
        keywords = 'guild note custom roleplay solo friends recruitment',
    }),

    sparseOption('trackPeople', {
        type = 'toggle',
        label = 'Track people talked to',
        section = 'People & Reader',
        order = 10,
        desc = 'Passively logs players you talk with into the Companion Reader People ledger.',
        keywords = 'people players chat track ledger history allies rivals',
    }),
    sparseOption('friendAddMode', {
        type = 'choice',
        label = 'Friend-add chat cue',
        section = 'People & Reader',
        order = 15,
        values = { 'prompt', 'auto', 'off' },
        labels = { 'Ask with popup', 'Add automatically', 'Off' },
        desc = 'When a player says in chat that they are adding you, ask with a popup before adding them as a character friend tagged "Squancher Added" (separate from Battle.net), add automatically, or ignore.',
        keywords = 'friend add popup prompt auto character bnet battlenet tag social',
    }),
    sparseOption('readerChatButton', {
        type = 'toggle',
        label = 'Reader button in chat header',
        section = 'People & Reader',
        order = 20,
        desc = 'Shows a quick Knowledge Reader icon button on the chat panel.',
        keywords = 'reader button chat header icon quick open',
        apply = function()
            if ns.CompanionReader and type(ns.CompanionReader.UpdateChatButton) == 'function' then
                ns.CompanionReader:UpdateChatButton()
            end
        end,
    }),
    {
        id = 'roleplay.openReader',
        type = 'action',
        label = 'Companion Knowledge Reader',
        button = 'Open Reader',
        section = 'People & Reader',
        order = 30,
        combatSafe = true,
        desc = 'Opens the in-game Knowledge Reader, People ledger, and Subagent inspector (/sqreader).',
        keywords = 'knowledge reader articles notes open sqreader',
        func = function()
            if ns.OptionsWindow and ns.OptionsWindow.frame then
                ns.OptionsWindow.frame:Hide()
            end
            if type(ns.OpenCompanionReader) == 'function' then
                ns:OpenCompanionReader('reader')
                return 'Opened Knowledge Reader.'
            end
            return false, 'Knowledge Reader is unavailable.'
        end,
    },
    {
        id = 'roleplay.openGraph',
        type = 'action',
        label = 'Visual Knowledge Graph',
        button = 'Open Graph',
        section = 'People & Reader',
        order = 40,
        combatSafe = true,
        desc = 'Opens the radial Knowledge Graph and live thinking trace visualizer.',
        keywords = 'knowledge graph tree visual thinking animation',
        func = function()
            if ns.OptionsWindow and ns.OptionsWindow.frame then
                ns.OptionsWindow.frame:Hide()
            end
            if type(ns.OpenCompanionReader) == 'function' then
                ns:OpenCompanionReader('graph')
                return 'Opened Visual Knowledge Graph.'
            end
            return false, 'Knowledge Reader is unavailable.'
        end,
    },
    {
        id = 'roleplay.clearPeople',
        type = 'action',
        label = 'Tracked people ledger',
        button = 'Clear live history',
        section = 'People & Reader',
        order = 50,
        combatSafe = true,
        confirm = 'Clears locally logged chat history for tracked people (synced memory entries remain).',
        desc = 'Removes locally recorded chat lines and pure live contacts while preserving synced memory entries and personal notes.',
        keywords = 'clear people history ledger reset contacts',
        func = function()
            if ns.CompanionReader and type(ns.CompanionReader.ClearLivePeople) == 'function' then
                local removed = ns.CompanionReader:ClearLivePeople()
                return string.format('Cleared live chat history (%d live-only contact%s removed).', removed or 0, removed == 1 and '' or 's')
            end
            return false, 'People ledger is unavailable.'
        end,
    },
})
