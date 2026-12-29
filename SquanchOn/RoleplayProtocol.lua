-- SPDX-License-Identifier: MIT
-- Interoperable WoW Roleplay Protocol adapter for SquanchOn + Obsidience.
-- Speaks Mary Sue Protocol (MSP via bundled CC0 LibMSP + ISC Chomp) and
-- Total RP 3's RPB1/C_SCAN map-scan protocol (xtensionxtooltip2 + YELL) so
-- SquanchOn sees Total RP 3, MyRolePlay, and XRP roleplayers and broadcasts
-- Squancher's live RP profile back to them. Yields cleanly if TRP3_API loads.
local _, ns = ...

local RP = {
    profiles = {},        -- [fullNameLower] = normalized profile table
    order = {},           -- LRU list of fullNameLower keys
    mapPins = {},         -- [fullNameLower] = { fullName, shortName, mapID, x, y, trpStatus, updatedAt }
    lastProbe = {},       -- [fullNameLower] = GetTime() of last MSP request
    lastDetailProbe = {}, -- [fullNameLower] = GetTime() of last DE/HI request
    callbacks = {},       -- external listeners (Obsidience, UI refreshers)
    scanCooldownUntil = 0,
    channelJoined = false,
    initialized = false,
}
ns.RoleplayProtocol = RP

local MAX_CACHED_PROFILES = 160
local PROBE_COOLDOWN_S = 45
local DETAIL_COOLDOWN_S = 120
local MAP_PIN_TTL_S = 600
local MAP_SCAN_COOLDOWN_S = 6
local RPB_PREFIX = "RPB1"
local RPB_CHANNEL = "xtensionxtooltip2"
local RPB_SCAN_CMD = "C_SCAN"

local STATUS_META = {
    LFC         = { code = "3", label = "Looking for Contact", short = "LFC", r = 0.98, g = 0.80, b = 0.28, bgR = 0.24, bgG = 0.17, bgB = 0.04, trp = 1 },
    IC          = { code = "2", label = "In Character",        short = "IC",  r = 0.34, g = 0.90, b = 0.54, bgR = 0.05, bgG = 0.20, bgB = 0.10, trp = 1 },
    STORYTELLER = { code = "4", label = "Storyteller",         short = "ST",  r = 0.78, g = 0.54, b = 0.98, bgR = 0.16, bgG = 0.08, bgB = 0.24, trp = 1 },
    OOC         = { code = "1", label = "Out of Character",    short = "OOC", r = 0.64, g = 0.68, b = 0.74, bgR = 0.12, bgG = 0.13, bgB = 0.16, trp = 2 },
}

local function isSecret(v)
    return issecretvalue and issecretvalue(v)
end

local function safeString(v)
    if v == nil or isSecret(v) then return "" end
    if type(v) ~= "string" then v = tostring(v) end
    return v
end

local function cleanText(text, maxLen)
    local s = safeString(text)
    if s == "" then return "" end
    s = s:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
    s = s:gsub("|T.-|t", ""):gsub("|A.-|a", "")
    s = s:gsub("|H.-|h(.-)|h", "%1")
    s = s:gsub("[\r\n\t]+", " "):gsub("%s+", " "):gsub("^%s+", ""):gsub("%s+$", "")
    if maxLen and #s > maxLen then
        s = string.sub(s, 1, maxLen)
    end
    return s
end

local function regionalUniqueNames()
    return _G.AddOn_Chomp and type(_G.AddOn_Chomp.RegionalUniqueNamesEnabled) == "function"
        and _G.AddOn_Chomp.RegionalUniqueNamesEnabled() == true
end

local function normalizeRealm(realm)
    local r = safeString(realm)
    if r == "" then
        r = safeString(GetNormalizedRealmName and GetNormalizedRealmName() or GetRealmName and GetRealmName() or "")
    end
    return (r:gsub("[%s%-']", ""))
end

local function chompCanonical(name, realm)
    if type(name) ~= "string" or name == "" or isSecret(name) then return nil end
    local chomp = _G.AddOn_Chomp
    if chomp and type(chomp.NameMergedRealm) == "function" then
        local ok, merged = pcall(chomp.NameMergedRealm, name, (realm and realm ~= "") and realm or nil)
        if ok and type(merged) == "string" and merged ~= "" then
            return merged
        end
        return nil
    end
    if name:find("-", 1, true) then return name end
    local r = normalizeRealm(realm)
    return r ~= "" and (name .. "-" .. r) or name
end

local function canonicalName(nameOrUnit)
    if type(nameOrUnit) ~= "string" or nameOrUnit == "" or isSecret(nameOrUnit) then
        return nil, nil
    end
    -- Try unit token first when short lowercase token without hyphen or space
    if not nameOrUnit:find("[%-%s]") and UnitExists and UnitExists(nameOrUnit) then
        local okP, isP = pcall(UnitIsPlayer, nameOrUnit)
        if not (okP and isP and not isSecret(isP)) then return nil, nil end
        local okN, n, r = pcall(UnitFullName, nameOrUnit)
        if not okN or isSecret(n) or not n or n == "" then return nil, nil end
        local full = chompCanonical(n, isSecret(r) and nil or r)
        if not full then return nil, nil end
        return full, n
    end
    if regionalUniqueNames() then
        -- WoW Forever uses "Firstname Surname" (no -Realm suffix); strip stray -Realm if present.
        local stripped = nameOrUnit:match("^([^%-]+)%-.+$") or nameOrUnit
        local full = chompCanonical(stripped, nil)
        if not full then return nil, nil end
        return full, full
    end
    local short, realm = nameOrUnit:match("^([^%-]+)%-(.+)$")
    if short then
        local full = chompCanonical(short, realm)
        if not full then return nil, nil end
        return full, short
    end
    local full = chompCanonical(nameOrUnit, nil)
    if not full then return nil, nil end
    return full, nameOrUnit
end

local function selfFullName()
    local n, r = UnitFullName("player")
    if not n or n == "" or isSecret(n) then return nil end
    return chompCanonical(n, isSecret(r) and nil or r)
end

local function statusFromMSP(fc)
    local s = safeString(fc):gsub("^%s+", ""):gsub("%s+$", "")
    if s == "3" then return "LFC"
    elseif s == "2" then return "IC"
    elseif s == "4" then return "STORYTELLER"
    elseif s == "1" then return "OOC"
    end
    return nil
end

local function statusFromSetting(rpSettings)
    if not rpSettings or rpSettings.roleplayActive == false then
        return "OOC"
    end
    local st = safeString(rpSettings.rpStatus):lower()
    if st == "lfc" then return "LFC"
    elseif st == "ooc" then return "OOC"
    elseif st == "storyteller" or st == "st" then return "STORYTELLER"
    end
    return "IC"
end

local function touchOrder(key)
    for i = #RP.order, 1, -1 do
        if RP.order[i] == key then
            table.remove(RP.order, i)
            break
        end
    end
    RP.order[#RP.order + 1] = key
    while #RP.order > MAX_CACHED_PROFILES do
        local old = table.remove(RP.order, 1)
        if old then RP.profiles[old] = nil end
    end
end

local function notifyListeners(kind, payload)
    for i = 1, #RP.callbacks do
        pcall(RP.callbacks[i], kind, payload)
    end
end

function RP:RegisterCallback(fn)
    if type(fn) == "function" then
        self.callbacks[#self.callbacks + 1] = fn
    end
end

function RP:HasExternalTRP3()
    return type(_G.TRP3_API) == "table" and type(_G.TRP3_API.register) == "table"
end

-- ---------------------------------------------------------------------------
-- Profile Parsing (LibMSP + optional TRP3_API interop)
-- ---------------------------------------------------------------------------

local function readFromTRP3(fullName, shortName)
    if not RP:HasExternalTRP3() then return nil end
    local ok, profile = pcall(function()
        local reg = _G.TRP3_API.register
        if type(reg.isUnitIDKnown) == "function" and not reg.isUnitIDKnown(fullName) then
            return nil
        end
        local char = type(reg.getUnitIDCharacter) == "function" and reg.getUnitIDCharacter(fullName)
        local pid = char and char.profileID
        if not pid or type(reg.getProfile) ~= "function" then return nil end
        return reg.getProfile(pid)
    end)
    if not (ok and type(profile) == "table") then return nil end
    local ch = profile.characteristics or (profile.player and profile.player.characteristics) or {}
    local cInfo = profile.character or (profile.player and profile.player.character) or {}
    local about = profile.about or (profile.player and profile.player.about) or {}
    local fn = cleanText(ch.FN, 48)
    local ln = cleanText(ch.LN, 48)
    local rpName = (fn ~= "" and ln ~= "") and (fn .. " " .. ln) or (fn ~= "" and fn or shortName)
    local trpRp = tonumber(cInfo.RP)
    local status = (trpRp == 2) and "OOC" or "IC"
    local desc = ""
    if type(about.T1) == "table" and about.T1.TX then
        desc = cleanText(about.T1.TX, 260)
    elseif type(about.T3) == "table" and type(about.T3.PH) == "table" and about.T3.PH.TX then
        desc = cleanText(about.T3.PH.TX, 260)
    end
    return {
        fullName = fullName,
        shortName = shortName,
        name = rpName,
        title = cleanText(ch.FT or ch.TI, 80),
        nickname = cleanText(ch.NI, 40),
        race = cleanText(ch.RA, 40),
        class = cleanText(ch.CL, 40),
        status = status,
        statusCode = (STATUS_META[status] and STATUS_META[status].code) or "2",
        currently = cleanText(cInfo.CU, 180),
        oocNote = cleanText(cInfo.CO, 140),
        description = desc,
        addon = "TRP3",
        updatedAt = GetTime(),
    }
end

local function ingestMSPFields(fullName)
    local full, short = canonicalName(fullName)
    if not full or not _G.msp or type(_G.msp.char) ~= "table" then return nil end
    local okEntry, entry = pcall(function() return _G.msp.char[full] end)
    if not okEntry or not entry or type(entry.field) ~= "table" then return nil end
    local f = entry.field
    local va = cleanText(f.VA, 64)
    local na = cleanText(f.NA, 64)
    local nt = cleanText(f.NT, 80)
    local ni = cleanText(f.NI, 40)
    local ra = cleanText(f.RA, 40)
    local rc = cleanText(f.RC, 40)
    local cu = cleanText(f.CU, 180)
    local co = cleanText(f.CO, 140)
    local de = cleanText(f.DE, 260)
    local hi = cleanText(f.HI, 220)
    local status = statusFromMSP(f.FC)
    local hasAny = (va ~= "" or na ~= "" or nt ~= "" or cu ~= "" or status ~= nil or de ~= "")
    if not hasAny then return nil end
    status = status or "IC"
    local desc = de ~= "" and de or hi
    local key = full:lower()
    local prev = RP.profiles[key]
    local prof = {
        fullName = full,
        shortName = short,
        name = na ~= "" and na or short,
        title = nt,
        nickname = ni,
        race = ra,
        class = rc,
        status = status,
        statusCode = (STATUS_META[status] and STATUS_META[status].code) or "2",
        currently = cu,
        oocNote = co,
        description = desc ~= "" and desc or (prev and prev.description or ""),
        addon = va ~= "" and va or (prev and prev.addon or "MSP"),
        updatedAt = GetTime(),
    }
    RP.profiles[key] = prof
    touchOrder(key)
    return prof
end

function RP:GetProfile(nameOrUnit)
    local full, short = canonicalName(nameOrUnit)
    if not full then return nil end
    local key = full:lower()
    local cached = self.profiles[key]
    if cached then return cached end
    local fromMsp = ingestMSPFields(full)
    if fromMsp then return fromMsp end
    local fromTrp = readFromTRP3(full, short)
    if fromTrp then
        self.profiles[key] = fromTrp
        touchOrder(key)
        return fromTrp
    end
    return nil
end

function RP:GetStatusMeta(status)
    return STATUS_META[status or ""] or STATUS_META.IC
end

function RP:RequestProfile(nameOrUnit, includeDetail)
    if not (_G.msp and type(_G.msp.Request) == "function") then return false end
    local full = canonicalName(nameOrUnit)
    if not full then return false end
    local me = selfFullName()
    if me and full:lower() == me:lower() then return false end
    local key = full:lower()
    local now = GetTime()
    local last = self.lastProbe[key] or 0
    if (now - last) >= PROBE_COOLDOWN_S then
        self.lastProbe[key] = now
        pcall(_G.msp.Request, _G.msp, full, "TT")
    end
    if includeDetail then
        local lastD = self.lastDetailProbe[key] or 0
        if (now - lastD) >= DETAIL_COOLDOWN_S then
            self.lastDetailProbe[key] = now
            pcall(_G.msp.Request, _G.msp, full, { "DE", "HI", "CO", "RC" })
        end
    end
    return true
end

function RP:GetNearbyRoleplayers(limit)
    local maxCount = limit or 12
    local out = {}
    local me = selfFullName()
    local meKey = me and me:lower() or ""
    local now = GetTime()
    -- Walk newest-first; prioritize active IC/LFC/ST ahead of OOC
    for _, passIC in ipairs({ true, false }) do
        for i = #self.order, 1, -1 do
            if #out >= maxCount then break end
            local key = self.order[i]
            local prof = self.profiles[key]
            if prof and key ~= meKey and (now - (prof.updatedAt or 0)) < 1800 then
                local isIC = (prof.status ~= "OOC")
                if isIC == passIC then
                    out[#out + 1] = prof
                end
            end
        end
    end
    return out
end

function RP:GetSelfProfile()
    local settings = (type(ns.GetRoleplaySettings) == "function" and ns:GetRoleplaySettings()) or {}
    local status = statusFromSetting(settings)
    local meta = STATUS_META[status] or STATUS_META.IC
    local meName = safeString(UnitName("player"))
    local isSquancher = meName:lower() == "squancher"
    local zone = safeString(GetRealZoneText and GetRealZoneText() or GetZoneText and GetZoneText() or "")
    local subzone = safeString(GetSubZoneText and GetSubZoneText() or "")
    local customCU = cleanText(settings.rpCurrently, 160)
    local defaultCU = isSquancher
        and (subzone ~= "" and ("Dodging unpaid Steamwheedle repair tabs in " .. subzone) or (zone ~= "" and ("Scouting " .. zone .. " with Squanchy") or "Wrenching goblin hardware"))
        or (zone ~= "" and ("Exploring " .. zone) or "")
    local raceName = safeString(UnitRace("player"))
    local className = safeString(UnitClass("player"))
    return {
        name = isSquancher and "Squancher" or meName,
        title = isSquancher and "Swamp-Born Bog-Guerrilla & Ex-Mirage Raceway Wrench" or "",
        race = isSquancher and "Swamp-Born Orc" or raceName,
        class = isSquancher and "Bog-Guerrilla Hunter" or className,
        status = status,
        statusCode = meta.code,
        trpStatus = meta.trp,
        currently = customCU ~= "" and customCU or defaultCU,
        description = isSquancher
            and "Weathered swamp-born Orc Hunter from the Swamp of Sorrows with a grey braided beard, Mirage Raceway grease stains, and a battle-scarred Durotar boar named Squanchy at his heels."
            or "",
        history = isSquancher
            and "Fled west from the Black Morass after lashing two Sawtooth Crocolisks to a goblin skiff. Former Mirage Raceway rocket-car wrench with Pozzik's crew, now scraping by in Durotar and Orgrimmar."
            or "",
        oocNote = isSquancher
            and "(( Live AI-driven RP companion powered by Obsidience + SquanchOn — say hi IC or ask OOC! ))"
            or "",
        addon = "SquanchOn/1.1.0",
    }
end

function RP:SyncSelfProfile()
    if self:HasExternalTRP3() then return end
    if not (_G.msp and type(_G.msp.my) == "table" and type(_G.msp.Update) == "function") then return end
    local sp = self:GetSelfProfile()
    local my = _G.msp.my
    my.VA = sp.addon
    my.NA = sp.name
    my.NT = sp.title
    my.RA = sp.race
    my.RC = sp.class
    my.FC = sp.statusCode
    my.CU = sp.currently
    my.DE = sp.description
    my.HI = sp.history
    my.CO = sp.oocNote
    pcall(_G.msp.Update, _G.msp)
end

function RP:SetCurrently(text)
    local cleaned = cleanText(text, 160)
    if type(ns.SetRoleplaySetting) == "function" then
        ns:SetRoleplaySetting("rpCurrently", cleaned, false)
    end
    self:SyncSelfProfile()
    return cleaned
end

function RP:SetStatus(status)
    local norm = safeString(status):lower()
    if norm ~= "ic" and norm ~= "lfc" and norm ~= "ooc" then
        norm = "ic"
    end
    if type(ns.SetRoleplaySetting) == "function" then
        ns:SetRoleplaySetting("rpStatus", norm, false)
    end
    self:SyncSelfProfile()
    return norm
end

function RP:OnRoleplaySettingsChanged()
    self:SyncSelfProfile()
    notifyListeners("self_updated", self:GetSelfProfile())
end

-- ---------------------------------------------------------------------------
-- TRP3-Compatible Map Scanner (RPB1 / C_SCAN over xtensionxtooltip2 + YELL)
-- ---------------------------------------------------------------------------

local function currentPlayerMapPos()
    if not (C_Map and C_Map.GetBestMapForUnit and C_Map.GetPlayerMapPosition) then return nil, nil, nil end
    local mapID = C_Map.GetBestMapForUnit("player")
    if not mapID then return nil, nil, nil end
    local pos = C_Map.GetPlayerMapPosition(mapID, "player")
    if not pos or not pos.GetXY then return mapID, nil, nil end
    local x, y = pos:GetXY()
    if not (x and y and (x > 0 or y > 0)) then return mapID, nil, nil end
    return mapID, x, y
end

local function isMapScanVisible()
    if type(ns.GetRoleplaySettings) ~= "function" then return true end
    local s = ns:GetRoleplaySettings()
    if s.rpMapScanVisible == false then return false end
    return true
end

local function ensureBroadcastChannel()
    if RP.channelJoined or RP:HasExternalTRP3() then return end
    if type(_G.GetChannelName) == "function" then
        local id = _G.GetChannelName(RPB_CHANNEL)
        if id and id > 0 then
            RP.channelJoined = true
            return
        end
    end
    if type(_G.JoinTemporaryChannel) == "function" then
        pcall(_G.JoinTemporaryChannel, RPB_CHANNEL)
        RP.channelJoined = true
    elseif type(_G.JoinChannelByName) == "function" then
        pcall(_G.JoinChannelByName, RPB_CHANNEL)
        RP.channelJoined = true
    end
end

local function installChannelSpamFilter()
    if RP._spamFilterInstalled or type(_G.ChatFrame_AddMessageEventFilter) ~= "function" then return end
    RP._spamFilterInstalled = true
    local function filter(_, _, msg, _, _, chanString, _, _, _, _, chanBaseName)
        local base = safeString(chanBaseName):lower()
        local full = safeString(chanString):lower()
        if base == RPB_CHANNEL or full:find(RPB_CHANNEL, 1, true) then
            return true
        end
        if safeString(msg):lower():find(RPB_CHANNEL, 1, true) then
            return true
        end
        return false
    end
    for _, ev in ipairs({ "CHAT_MSG_CHANNEL_JOIN", "CHAT_MSG_CHANNEL_LEAVE", "CHAT_MSG_CHANNEL_NOTICE", "CHAT_MSG_CHANNEL_NOTICE_USER" }) do
        _G.ChatFrame_AddMessageEventFilter(ev, filter)
    end
end

function RP:GetMapScanPins(mapID)
    local now = GetTime()
    local out = {}
    for key, pin in pairs(self.mapPins) do
        if (now - (pin.updatedAt or 0)) > MAP_PIN_TTL_S then
            self.mapPins[key] = nil
        elseif not mapID or pin.mapID == mapID then
            local prof = self.profiles[key]
            out[#out + 1] = {
                fullName = pin.fullName,
                shortName = pin.shortName,
                mapID = pin.mapID,
                x = pin.x,
                y = pin.y,
                status = (prof and prof.status) or (pin.trpStatus == 2 and "OOC" or "IC"),
                rpName = (prof and prof.name) or pin.shortName,
                title = (prof and prof.title) or "",
                currently = (prof and prof.currently) or "",
                addon = (prof and prof.addon) or "TRP3",
                updatedAt = pin.updatedAt,
            }
        end
    end
    table.sort(out, function(a, b) return (a.updatedAt or 0) > (b.updatedAt or 0) end)
    return out
end

function RP:PushPinsToMap()
    if ns.CompanionMapPins and type(ns.CompanionMapPins.SetRoleplayPins) == "function" then
        pcall(ns.CompanionMapPins.SetRoleplayPins, ns.CompanionMapPins, self:GetMapScanPins())
    end
end

function RP:ScanMap(targetMapID)
    local now = GetTime()
    if now < self.scanCooldownUntil then
        return false, math.ceil(self.scanCooldownUntil - now)
    end
    local playerMapID = C_Map and C_Map.GetBestMapForUnit and C_Map.GetBestMapForUnit("player")
    local mapID = tonumber(targetMapID)
        or (WorldMapFrame and WorldMapFrame.GetMapID and WorldMapFrame:GetMapID())
        or playerMapID
    if not mapID then return false, 0 end

    self.scanCooldownUntil = now + MAP_SCAN_COOLDOWN_S
    ensureBroadcastChannel()

    local payload = RPB_PREFIX .. "~" .. RPB_SCAN_CMD .. "~" .. tostring(mapID)
    local sent = false
    local sendFn = (_G.AddOn_Chomp and _G.AddOn_Chomp.SendAddonMessage)
        or (C_ChatInfo and C_ChatInfo.SendAddonMessage)
    if type(sendFn) == "function" then
        local chanID = type(_G.GetChannelName) == "function" and _G.GetChannelName(RPB_CHANNEL) or 0
        if chanID and chanID > 0 then
            pcall(sendFn, RPB_PREFIX, payload, "CHANNEL", chanID)
            sent = true
        end
        if playerMapID and mapID == playerMapID then
            pcall(sendFn, RPB_PREFIX, payload, "YELL")
            sent = true
        end
        if IsInGuild and IsInGuild() then
            pcall(sendFn, RPB_PREFIX, payload, "GUILD")
        end
        if IsInGroup and IsInGroup() then
            pcall(sendFn, RPB_PREFIX, payload, IsInRaid and IsInRaid() and "RAID" or "PARTY")
        end
    end

    -- Also seed scan pins immediately with any party/raid members whose positions & RP profiles we already know
    if IsInGroup and IsInGroup() and C_Map and C_Map.GetPlayerMapPosition then
        local n = GetNumGroupMembers and GetNumGroupMembers() or 0
        local prefix = IsInRaid and IsInRaid() and "raid" or "party"
        for i = 1, n do
            local unit = prefix .. i
            if UnitExists(unit) and not UnitIsUnit(unit, "player") then
                local full, short = canonicalName(unit)
                if full then
                    self:RequestProfile(full, false)
                    local uMap = C_Map.GetBestMapForUnit(unit)
                    if uMap == mapID then
                        local pos = C_Map.GetPlayerMapPosition(mapID, unit)
                        if pos and pos.GetXY then
                            local ux, uy = pos:GetXY()
                            if ux and uy and (ux > 0 or uy > 0) then
                                local prof = self:GetProfile(full)
                                if prof then
                                    self.mapPins[full:lower()] = {
                                        fullName = full,
                                        shortName = short,
                                        mapID = mapID,
                                        x = ux,
                                        y = uy,
                                        trpStatus = prof.status == "OOC" and 2 or 1,
                                        updatedAt = now,
                                    }
                                end
                            end
                        end
                    end
                end
            end
        end
    end

    self:PushPinsToMap()
    notifyListeners("map_scan_started", { mapID = mapID, sent = sent })
    return sent, 0
end

local function handleRPBMessage(prefix, message, channel, sender)
    if prefix ~= RPB_PREFIX or isSecret(message) or isSecret(sender) then return end
    if type(message) ~= "string" or type(sender) ~= "string" then return end
    local full, short = canonicalName(sender)
    if not full then return end
    local me = selfFullName()
    if me and full:lower() == me:lower() then return end

    if channel == "WHISPER" then
        -- P2P response: C_SCAN~x~y~hasWarMode~roleplayStatus
        local cmd, xs, ys, _, st = strsplit("~", message)
        if cmd == RPB_SCAN_CMD then
            local x, y = tonumber(xs), tonumber(ys)
            if x and y and x > 0 and x < 1 and y > 0 and y < 1 then
                local mapID = (WorldMapFrame and WorldMapFrame.GetMapID and WorldMapFrame:GetMapID())
                    or (C_Map and C_Map.GetBestMapForUnit and C_Map.GetBestMapForUnit("player"))
                if mapID then
                    RP.mapPins[full:lower()] = {
                        fullName = full,
                        shortName = short,
                        mapID = mapID,
                        x = x,
                        y = y,
                        trpStatus = tonumber(st) or 1,
                        updatedAt = GetTime(),
                    }
                    RP:RequestProfile(full, false)
                    RP:PushPinsToMap()
                    notifyListeners("map_pin", RP.mapPins[full:lower()])
                end
            end
        end
        return
    end

    -- Broadcast scan request: RPB1~C_SCAN~<mapID>
    if RP:HasExternalTRP3() then return end
    local hdr, cmd, reqMapStr = strsplit("~", message)
    if hdr == RPB_PREFIX and cmd == RPB_SCAN_CMD and isMapScanVisible() then
        local reqMapID = tonumber(reqMapStr)
        if not reqMapID then return end
        local inInst = IsInInstance and IsInInstance()
        if inInst then return end
        local myMapID, mx, my = currentPlayerMapPos()
        if myMapID and myMapID == reqMapID and mx and my then
            local sp = RP:GetSelfProfile()
            local reply = string.format("%s~%.3f~%.3f~false~%d", RPB_SCAN_CMD, mx, my, sp.trpStatus or 1)
            local sendFn = (_G.AddOn_Chomp and _G.AddOn_Chomp.SendAddonMessage)
                or (C_ChatInfo and C_ChatInfo.SendAddonMessage)
            if type(sendFn) == "function" then
                pcall(sendFn, RPB_PREFIX, reply, "WHISPER", full)
            end
        end
    end
end

-- ---------------------------------------------------------------------------
-- UI Presentation: Tooltips, Nameplate IC/LFC Pills, Target UnitFrame Pill
-- ---------------------------------------------------------------------------

local tooltipInjected = setmetatable({}, { __mode = "k" })

local function appendTooltipRP(tt, unit)
    if not tt or tt ~= _G.GameTooltip or (tt.IsForbidden and tt:IsForbidden()) then return end
    if tooltipInjected[tt] then return end
    if not unit or isSecret(unit) then return end
    local okP, isP = pcall(UnitIsPlayer, unit)
    if not (okP and isP and not isSecret(isP)) then return end
    local full, short = canonicalName(unit)
    if not full then return end

    RP:RequestProfile(full, false)
    local prof = RP:GetProfile(full)
    if not prof then return end

    tooltipInjected[tt] = full:lower()
    local meta = RP:GetStatusMeta(prof.status)
    tt:AddLine(" ")
    local headRight = prof.addon ~= "" and ("|cff8a8274" .. prof.addon .. "|r") or ""
    tt:AddDoubleLine(
        string.format("|cff%02x%02x%02x[%s]|r |cfff2e8d4%s|r",
            math.floor(meta.r * 255), math.floor(meta.g * 255), math.floor(meta.b * 255),
            meta.label, prof.name ~= "" and prof.name or short),
        headRight
    )
    if prof.title ~= "" then
        tt:AddLine("  " .. prof.title, 0.86, 0.74, 0.48, true)
    end
    local sub = {}
    if prof.race ~= "" then sub[#sub + 1] = prof.race end
    if prof.class ~= "" then sub[#sub + 1] = prof.class end
    if #sub > 0 then
        tt:AddLine("  " .. table.concat(sub, " · "), 0.76, 0.74, 0.68)
    end
    if prof.currently ~= "" then
        tt:AddLine("  Currently: " .. prof.currently, 0.90, 0.88, 0.80, true)
    end
    if prof.oocNote ~= "" then
        tt:AddLine("  OOC: " .. prof.oocNote, 0.62, 0.66, 0.72, true)
    end
end

local function installTooltipHook()
    if RP._tooltipHooked then return end
    RP._tooltipHooked = true
    if _G.GameTooltip then
        _G.GameTooltip:HookScript("OnTooltipCleared", function(self) tooltipInjected[self] = nil end)
        _G.GameTooltip:HookScript("OnHide", function(self) tooltipInjected[self] = nil end)
    end
    if _G.TooltipDataProcessor and _G.TooltipDataProcessor.AddTooltipPostCall and _G.Enum and _G.Enum.TooltipDataType then
        _G.TooltipDataProcessor.AddTooltipPostCall(_G.Enum.TooltipDataType.Unit, function(tt)
            if tt ~= _G.GameTooltip or (tt.IsForbidden and tt:IsForbidden()) then return end
            local ok, _, unit = pcall(tt.GetUnit, tt)
            if ok and unit and not isSecret(unit) then
                appendTooltipRP(tt, unit)
            end
        end)
    end
end

local function createPill(parent, height, fontSize, enableHover)
    local pill = CreateFrame("Frame", nil, parent)
    pill:SetHeight(height)
    pill:EnableMouse(enableHover == true)
    local bg = pill:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints(pill)
    bg:SetColorTexture(0.05, 0.20, 0.10, 0.88)
    pill.bg = bg
    local rim = pill:CreateTexture(nil, "BORDER")
    rim:SetPoint("TOPLEFT", pill, "TOPLEFT", -1, 1)
    rim:SetPoint("BOTTOMRIGHT", pill, "BOTTOMRIGHT", 1, -1)
    rim:SetColorTexture(0.34, 0.90, 0.54, 0.55)
    pill.rim = rim
    local fs = pill:CreateFontString(nil, "OVERLAY")
    local fpath = (ns.Media and ns.Media.Resolve and ns.Media:Resolve("font", "PT Sans Narrow")) or "Fonts\\FRIZQT__.TTF"
    fs:SetFont(fpath, fontSize, "OUTLINE")
    fs:SetPoint("CENTER", pill, "CENTER", 0, 0)
    pill.text = fs
    pill:Hide()
    return pill
end

local function paintPill(pill, prof, showShort)
    if not (pill and prof) then
        if pill then pill:Hide() end
        return
    end
    local meta = RP:GetStatusMeta(prof.status)
    pill.bg:SetColorTexture(meta.bgR, meta.bgG, meta.bgB, 0.90)
    pill.rim:SetColorTexture(meta.r, meta.g, meta.b, 0.65)
    local label = showShort and meta.short or meta.label
    pill.text:SetText(label)
    pill.text:SetTextColor(meta.r, meta.g, meta.b, 1)
    local w = math.max(showShort and 20 or 54, math.ceil((pill.text:GetStringWidth() or 18) + 8))
    pill:SetWidth(w)
    pill._rpProfile = prof
    pill:Show()
end

function RP:UpdateNameplate(frame)
    if not frame or not frame.TextLayer then return end
    local unit = frame.unit
    if not unit or isSecret(unit) then
        if frame.sqRpPill then frame.sqRpPill:Hide() end
        return
    end
    local okP, isP = pcall(UnitIsPlayer, unit)
    if not (okP and isP and not isSecret(isP)) then
        if frame.sqRpPill then frame.sqRpPill:Hide() end
        return
    end
    local full = canonicalName(unit)
    if not full then
        if frame.sqRpPill then frame.sqRpPill:Hide() end
        return
    end
    -- Silently probe visible player nameplates so IC badges light up naturally
    self:RequestProfile(full, false)
    local prof = self:GetProfile(full)
    if not prof or prof.status == "OOC" then
        if frame.sqRpPill then frame.sqRpPill:Hide() end
        return
    end
    local pill = frame.sqRpPill
    if not pill then
        pill = createPill(frame.TextLayer, 12, 8, false)
        if pill.bg.SetSnapToPixelGrid then
            pill.bg:SetSnapToPixelGrid(false); pill.bg:SetTexelSnappingBias(0)
            pill.rim:SetSnapToPixelGrid(false); pill.rim:SetTexelSnappingBias(0)
        end
        frame.sqRpPill = pill
    end
    pill:ClearAllPoints()
    if frame.Name and frame.Name:IsShown() then
        pill:SetPoint("LEFT", frame.Name, "RIGHT", 4, 0)
    else
        pill:SetPoint("BOTTOM", frame.TextLayer, "TOP", 0, 2)
    end
    paintPill(pill, prof, true)
end

function RP:RefreshAllNameplates()
    local np = ns.Nameplates
    if not (np and type(np.active) == "table") then return end
    for frame in pairs(np.active) do
        self:UpdateNameplate(frame)
    end
end

function RP:UpdateTargetFrame()
    local uf = _G.SquanchOnUF_Target or (ns.UnitFrames and ns.UnitFrames.frames and ns.UnitFrames.frames.target)
    if not uf then return end
    local unit = uf.__unit or ((ns.ReticleSwapped and ns:ReticleSwapped()) and "focus" or "target")
    if not unit or not UnitExists(unit) then
        if uf.sqRpPill then uf.sqRpPill:Hide() end
        return
    end
    local okP, isP = pcall(UnitIsPlayer, unit)
    if not (okP and isP and not isSecret(isP)) then
        if uf.sqRpPill then uf.sqRpPill:Hide() end
        return
    end
    local full = canonicalName(unit)
    if not full then
        if uf.sqRpPill then uf.sqRpPill:Hide() end
        return
    end
    self:RequestProfile(full, true)
    local prof = self:GetProfile(full)
    if not prof then
        if uf.sqRpPill then uf.sqRpPill:Hide() end
        return
    end
    local pill = uf.sqRpPill
    if not pill then
        local host = uf.TextOverlay or uf
        pill = createPill(host, 14, 8.5, true)
        pill:SetFrameLevel((host:GetFrameLevel() or 100) + 2)
        pill:SetPoint("TOPRIGHT", uf, "BOTTOMRIGHT", -2, -3)
        pill:SetScript("OnEnter", function(selfPill)
            local p = selfPill._rpProfile
            if not p or not _G.GameTooltip then return end
            _G.GameTooltip:SetOwner(selfPill, "ANCHOR_BOTTOMRIGHT")
            local meta = RP:GetStatusMeta(p.status)
            _G.GameTooltip:AddLine(p.name .. "  [" .. meta.label .. "]", meta.r, meta.g, meta.b)
            if p.title ~= "" then _G.GameTooltip:AddLine(p.title, 0.88, 0.76, 0.48, true) end
            if p.currently ~= "" then _G.GameTooltip:AddLine("Currently: " .. p.currently, 0.92, 0.90, 0.84, true) end
            if p.description ~= "" then _G.GameTooltip:AddLine(p.description, 0.78, 0.76, 0.72, true) end
            if p.oocNote ~= "" then _G.GameTooltip:AddLine("OOC: " .. p.oocNote, 0.62, 0.66, 0.72, true) end
            _G.GameTooltip:Show()
        end)
        pill:SetScript("OnLeave", function()
            if _G.GameTooltip then _G.GameTooltip:Hide() end
        end)
        uf.sqRpPill = pill
    end
    paintPill(pill, prof, true)
end

-- ---------------------------------------------------------------------------
-- Async MSP Arrival Handler & Event Wiring
-- ---------------------------------------------------------------------------

local function onMSPReceived(sender)
    local prof = ingestMSPFields(sender)
    if not prof then return end
    local key = prof.fullName:lower()

    -- Refresh GameTooltip if hovering this player
    if _G.GameTooltip and _G.GameTooltip:IsShown() and not (_G.GameTooltip.IsForbidden and _G.GameTooltip:IsForbidden()) then
        local ok, _, unit = pcall(_G.GameTooltip.GetUnit, _G.GameTooltip)
        if ok and unit and not isSecret(unit) then
            local full = canonicalName(unit)
            if full and full:lower() == key and tooltipInjected[_G.GameTooltip] ~= key then
                appendTooltipRP(_G.GameTooltip, unit)
                _G.GameTooltip:Show()
            end
        end
    end

    RP:RefreshAllNameplates()
    RP:UpdateTargetFrame()
    if RP.mapPins[key] then
        RP:PushPinsToMap()
    end
    notifyListeners("profile_received", prof)
end

installTooltipHook()

local events = CreateFrame("Frame")
events:RegisterEvent("PLAYER_LOGIN")
events:RegisterEvent("PLAYER_ENTERING_WORLD")
events:RegisterEvent("ZONE_CHANGED_NEW_AREA")
events:RegisterEvent("ZONE_CHANGED_INDOORS")
events:RegisterEvent("ZONE_CHANGED")
events:RegisterEvent("UPDATE_MOUSEOVER_UNIT")
events:RegisterEvent("PLAYER_TARGET_CHANGED")
events:RegisterEvent("PLAYER_FOCUS_CHANGED")
events:RegisterEvent("CHAT_MSG_ADDON")
for _, chatEv in ipairs({
    "CHAT_MSG_SAY", "CHAT_MSG_YELL", "CHAT_MSG_EMOTE", "CHAT_MSG_TEXT_EMOTE",
    "CHAT_MSG_WHISPER", "CHAT_MSG_PARTY", "CHAT_MSG_PARTY_LEADER", "CHAT_MSG_RAID",
}) do
    events:RegisterEvent(chatEv)
end

events:SetScript("OnEvent", function(_, event, arg1, arg2, arg3, arg4)
    if event == "PLAYER_LOGIN" then
        if C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix then
            pcall(C_ChatInfo.RegisterAddonMessagePrefix, RPB_PREFIX)
        end
        installChannelSpamFilter()
        if _G.msp and type(_G.msp.callback) == "table" and type(_G.msp.callback.received) == "table" then
            table.insert(_G.msp.callback.received, onMSPReceived)
        end
        RP:SyncSelfProfile()
        RP.initialized = true
        -- Publish clean public API on _G.SquanchOn for Obsidience & slash/macro callers
        if type(_G.SquanchOn) == "table" then
            _G.SquanchOn.GetRoleplayProfile = function(_, nameOrUnit) return RP:GetProfile(nameOrUnit) end
            _G.SquanchOn.GetSelfRoleplayProfile = function() return RP:GetSelfProfile() end
            _G.SquanchOn.GetNearbyRoleplayers = function(_, limit) return RP:GetNearbyRoleplayers(limit) end
            _G.SquanchOn.GetRoleplayMapPins = function(_, mapID) return RP:GetMapScanPins(mapID) end
            _G.SquanchOn.ScanMapForRoleplayers = function(_, mapID) return RP:ScanMap(mapID) end
            _G.SquanchOn.SetRoleplayCurrently = function(_, txt) return RP:SetCurrently(txt) end
            _G.SquanchOn.SetRoleplayStatus = function(_, st) return RP:SetStatus(st) end
            _G.SquanchOn.RegisterRoleplayCallback = function(_, fn) return RP:RegisterCallback(fn) end
        end
    elseif event == "PLAYER_ENTERING_WORLD" then
        C_Timer.After(4, function()
            ensureBroadcastChannel()
            RP:SyncSelfProfile()
        end)
    elseif event == "ZONE_CHANGED_NEW_AREA" or event == "ZONE_CHANGED_INDOORS" or event == "ZONE_CHANGED" then
        RP:SyncSelfProfile()
    elseif event == "UPDATE_MOUSEOVER_UNIT" then
        RP:RequestProfile("mouseover", false)
    elseif event == "PLAYER_TARGET_CHANGED" or event == "PLAYER_FOCUS_CHANGED" then
        RP:UpdateTargetFrame()
    elseif event == "CHAT_MSG_ADDON" then
        handleRPBMessage(arg1, arg2, arg3, arg4)
    else
        -- Incoming player chat -> silently probe speaker's MSP profile so Squancher knows IC/OOC & RP Name
        if type(arg2) == "string" and arg2 ~= "" and not isSecret(arg2) then
            RP:RequestProfile(arg2, false)
        end
    end
end)
