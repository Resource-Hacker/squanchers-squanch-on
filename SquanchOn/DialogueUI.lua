-- SPDX-License-Identifier: MIT
-- Squanch-On Native Luxury Dialogue UI: 100% original carved-walnut & forged-brass
-- NPC dialogue, quest offer/progress/completion, readable book/scroll viewer,
-- live 3D lip-synced portrait, embedded Spoken voiceover bar with spoken-phrase
-- highlighting, smart upgrade/best-sell reward badges, combat-safe keyboard flow,
-- and smooth Camera + ExplorerMode coordination.
local _, ns = ...

local DUI = {}
ns.DialogueUI = DUI

local DEFAULTS = {
    enabled = true,
    replaceBooks = true,
    side = "target",
    scale = 1.0,
    fontSize = 13,
    animateOpen = true,
    keySpace = true,
    keyNumbers = true,
    keyTab = true,
    autoSelectSingle = true,
    rightClickClose = true,
    showPortrait = true,
    highlightUpgrades = true,
    markBestSell = true,
    autoCompare = true,
    cameraMode = "pan",
    cameraZoom = 4.8,
    dimHud = true,
    showSpokenBar = true,
    highlightSpoken = true,
    narratorEnabled = true,
    narratorPortrait3D = true,
    narratorShowArtwork = true,
    narratorTypewriter = false,
    narratorLines = 3,
    narratorScale = 1.0,
    narratorLocked = true,
}
DUI.defaults = DEFAULTS

local LIMITS = {
    scale = { 0.75, 1.35 },
    fontSize = { 11, 18 },
    cameraZoom = { 2.5, 10.0 },
    narratorLines = { 2, 5 },
    narratorScale = { 0.75, 1.40 },
}

local CONST = {
    PANEL_W = 472,
    DOCKED_PANEL_W = 340,
    MIN_H = 360,
    MAX_H = 640,
    PAD_X = 18,
    DOCKED_PAD_X = 12,
    HEADER_H = 68,
    SPOKEN_H = 36,
    FOOTER_H = 50,
    PORTRAIT_SZ = 58,
    SCROLLBAR_W = 8,
    SPOKEN_TICK = 0.066,
    LIPSYNC_PERIOD = 2.1,
    ICON_ACTIVE = [[Interface\GossipFrame\ActiveQuestIcon]],
    ICON_AVAILABLE = [[Interface\GossipFrame\AvailableQuestIcon]],
    ICON_INCOMPLETE = [[Interface\GossipFrame\IncompleteQuestIcon]],
    ICON_DAILY = [[Interface\GossipFrame\DailyQuestIcon]],
    ICON_DAILY_ACTIVE = [[Interface\GossipFrame\DailyActiveQuestIcon]],
    ICON_GOSSIP = [[Interface\GossipFrame\GossipGossipIcon]],
    ICON_BOOK = [[Interface\Icons\INV_Misc_Book_09]],
    ICON_SCROLL = [[Interface\Icons\INV_Misc_Note_01]],
    ICON_GOLD_COIN = [[Interface\MoneyFrame\UI-GoldIcon]],
    BLIZZ_EVENTS = {
        GossipFrame = {
            "GOSSIP_SHOW", "GOSSIP_CLOSED", "GOSSIP_CONFIRM", "GOSSIP_CONFIRM_CANCEL",
            "GOSSIP_ENTER_CODE", "QUEST_LOG_UPDATE",
        },
        QuestFrame = {
            "QUEST_GREETING", "QUEST_DETAIL", "QUEST_PROGRESS", "QUEST_COMPLETE",
            "QUEST_FINISHED", "QUEST_ITEM_UPDATE", "QUEST_LOG_UPDATE",
            "UNIT_PORTRAIT_UPDATE", "PORTRAITS_UPDATED",
            "LEARNED_SPELL_IN_TAB", "LEARNED_SPELL_IN_SKILL_LINE",
        },
        ItemTextFrame = {
            "ITEM_TEXT_BEGIN", "ITEM_TEXT_TRANSLATION", "ITEM_TEXT_READY", "ITEM_TEXT_CLOSED",
        },
    },
    EQUIP_SLOTS = {
        INVTYPE_HEAD = { 1 },
        INVTYPE_NECK = { 2 },
        INVTYPE_SHOULDER = { 3 },
        INVTYPE_BODY = { 4 },
        INVTYPE_CHEST = { 5 },
        INVTYPE_ROBE = { 5 },
        INVTYPE_WAIST = { 6 },
        INVTYPE_LEGS = { 7 },
        INVTYPE_FEET = { 8 },
        INVTYPE_WRIST = { 9 },
        INVTYPE_HAND = { 10 },
        INVTYPE_FINGER = { 11, 12 },
        INVTYPE_TRINKET = { 13, 14 },
        INVTYPE_CLOAK = { 15 },
        INVTYPE_WEAPON = { 16, 17 },
        INVTYPE_SHIELD = { 17 },
        INVTYPE_2HWEAPON = { 16 },
        INVTYPE_WEAPONMAINHAND = { 16 },
        INVTYPE_WEAPONOFFHAND = { 17 },
        INVTYPE_HOLDABLE = { 17 },
        INVTYPE_RANGED = { 18 },
        INVTYPE_RANGEDRIGHT = { 18 },
        INVTYPE_THROWN = { 18 },
        INVTYPE_RELIC = { 18 },
    },
}

-- Runtime state, UI widget handles, helpers, layout builders, and keyboard handlers.
local S = {
    initialized = false,
    mode = nil,             -- "gossip" | "greeting" | "detail" | "progress" | "complete" | "book" | "preview"
    openGen = 0,
    questID = nil,
    npcKey = nil,
    npcName = nil,
    headline = nil,
    bodyRaw = "",
    lastHighlightKey = nil,
    historyText = nil,
    historyNpcKey = nil,
    options = {},
    choices = {},
    rewards = {},
    required = {},
    numChoices = 0,
    selectedChoice = nil,
    completable = false,
    confirm = nil,          -- { kind, gossipID, text, cost, needsCode }
    mutedEvents = {},
    hookedBlizz = {},
    pendingMuteSync = false,
    spokenHooked = false,
    spokenHandles = {},
    spokenPlaying = false,
    lipSyncTimer = 0,
    spokenTickAccum = 0,
    pulseRemaining = 0,
    previewPlaying = true,
    previewProgress = 0.22,
    cameraActive = false,
    explorerActive = false,
    docked = false,
    dockAnchor = nil,
    dockByRect = false,
    dockDefaultH = nil,
    dockMaxH = nil,
    panelW = CONST.PANEL_W,
    padX = CONST.PAD_X,
    coalescedClosePending = false,
    wmCache = nil,
    activePage = nil,
    carry = nil,
    carryWmCache = nil,
}

local UI = {
    optionPool = {},
    choiceCards = {},
    rewardCards = {},
    reqCards = {},
    pills = {},
    metaPills = {},
}

local H = {}
local Layout = {}
local Keys = {}

-- ---------------------------------------------------------------------------
-- Helpers: secret guards, clamping, fonts, currency, Spoken, item comparison
-- ---------------------------------------------------------------------------
function H.IsSecret(v)
    return _G.issecretvalue and _G.issecretvalue(v) or false
end

function H.SafeStr(v)
    if v == nil or H.IsSecret(v) then return "" end
    if type(v) ~= "string" then return tostring(v) end
    return v
end

function H.SafeNum(v)
    if v == nil or H.IsSecret(v) or type(v) ~= "number" or v ~= v then return nil end
    return v
end

function H.Clamp(v, lo, hi)
    if v < lo then return lo end
    if v > hi then return hi end
    return v
end

function H.BodyFontPath()
    if ns.Media and ns.Media.Resolve then
        local path = ns.Media:Resolve("font", "PT Sans Narrow") or ns.Media:Resolve("font", "Expressway")
        if path then return path end
    end
    return "Fonts\\FRIZQT__.TTF"
end

function H.HeadingFont(size)
    if ns.DarkSkin and ns.DarkSkin.HeadingFont then
        return ns.DarkSkin:HeadingFont(size)
    end
    return H.BodyFontPath(), size or 12, "OUTLINE"
end

function H.Trim(str)
    if type(str) ~= "string" then return "" end
    return (str:gsub("^%s+", ""):gsub("%s+$", ""))
end

function H.StripColor(str)
    if type(str) ~= "string" then return "" end
    return (str:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""))
end

function H.FormatCopper(copper)
    copper = H.SafeNum(copper) or 0
    if copper <= 0 then return "" end
    if _G.GetCoinTextureString then
        local ok, txt = pcall(_G.GetCoinTextureString, copper)
        if ok and type(txt) == "string" and txt ~= "" then return txt end
    end
    local g = math.floor(copper / 10000)
    local s = math.floor((copper % 10000) / 100)
    local c = copper % 100
    local parts = {}
    if g > 0 then parts[#parts + 1] = ("|cffffd700%dg|r"):format(g) end
    if s > 0 then parts[#parts + 1] = ("|cffd8d8e0%ds|r"):format(s) end
    if c > 0 or #parts == 0 then parts[#parts + 1] = ("|cffd98c54%dc|r"):format(c) end
    return table.concat(parts, " ")
end

function H.FormatCompactCopper(copper)
    copper = H.SafeNum(copper) or 0
    if copper <= 0 then return "" end
    local g = math.floor(copper / 10000)
    local s = math.floor((copper % 10000) / 100)
    local c = copper % 100
    if g > 0 then
        return s > 0 and ("%dg %ds"):format(g, s) or ("%dg"):format(g)
    elseif s > 0 then
        return ("%ds"):format(s)
    end
    return ("%dc"):format(c)
end

function H.QualityColor(q)
    if type(q) == "number" and _G.ITEM_QUALITY_COLORS and _G.ITEM_QUALITY_COLORS[q] then
        local c = _G.ITEM_QUALITY_COLORS[q]
        return c.r or 1, c.g or 1, c.b or 1
    end
    return 0.93, 0.90, 0.84
end

function H.GetItemInfoSafe(linkOrID)
    if not linkOrID then return nil end
    if _G.C_Item and _G.C_Item.GetItemInfo then
        local ok, a, b, c, d, e, f, g, h, i, j, k = pcall(_G.C_Item.GetItemInfo, linkOrID)
        if ok and a then return a, b, c, d, e, f, g, h, i, j, k end
    end
    if _G.GetItemInfo then
        local ok, a, b, c, d, e, f, g, h, i, j, k = pcall(_G.GetItemInfo, linkOrID)
        if ok and a then return a, b, c, d, e, f, g, h, i, j, k end
    end
    return nil
end

function H.GetDetailedItemLevel(link)
    if not link then return nil end
    if _G.C_Item and _G.C_Item.GetDetailedItemLevelInfo then
        local ok, ilvl = pcall(_G.C_Item.GetDetailedItemLevelInfo, link)
        if ok and H.SafeNum(ilvl) then return ilvl end
    end
    if _G.GetDetailedItemLevelInfo then
        local ok, ilvl = pcall(_G.GetDetailedItemLevelInfo, link)
        if ok and H.SafeNum(ilvl) then return ilvl end
    end
    local _, _, _, ilvl = H.GetItemInfoSafe(link)
    return H.SafeNum(ilvl)
end

function H.GetItemCountSafe(itemID, name)
    if _G.C_Item and _G.C_Item.GetItemCount and itemID then
        local ok, n = pcall(_G.C_Item.GetItemCount, itemID)
        if ok and H.SafeNum(n) then return n end
    end
    if _G.GetItemCount then
        local key = itemID or name
        if key then
            local ok, n = pcall(_G.GetItemCount, key)
            if ok and H.SafeNum(n) then return n end
        end
    end
    return 0
end

function H.ComputeUpgradeDelta(link, isUsable)
    if not DUI:Setting("highlightUpgrades") then return nil end
    if isUsable == false or not link then return nil end
    local _, _, _, _, _, _, _, _, equipLoc = H.GetItemInfoSafe(link)
    local slots = equipLoc and CONST.EQUIP_SLOTS[equipLoc]
    if not slots then return nil end
    local newIlvl = H.GetDetailedItemLevel(link)
    if not newIlvl or newIlvl <= 0 then return nil end

    local lowest = nil
    for _, slotId in ipairs(slots) do
        local eqLink = _G.GetInventoryItemLink and _G.GetInventoryItemLink("player", slotId)
        local eqIlvl
        if eqLink then
            eqIlvl = H.GetDetailedItemLevel(eqLink) or 0
        elseif slotId == 17 then
            -- If a two-hander occupies main hand, compare offhand candidates against main hand.
            local mhLink = _G.GetInventoryItemLink and _G.GetInventoryItemLink("player", 16)
            if mhLink then
                local _, _, _, _, _, _, _, _, mhLoc = H.GetItemInfoSafe(mhLink)
                if mhLoc == "INVTYPE_2HWEAPON" then
                    eqIlvl = H.GetDetailedItemLevel(mhLink) or 0
                else
                    eqIlvl = 0
                end
            else
                eqIlvl = 0
            end
        else
            eqIlvl = 0
        end
        if lowest == nil or eqIlvl < lowest then lowest = eqIlvl end
    end
    if lowest ~= nil and newIlvl > lowest then
        return math.floor(newIlvl - lowest + 0.5)
    end
    return nil
end

function H.GetSpoken()
    local sp = _G.Spoken
    if sp and type(sp.IsCompatible) == "function" then
        local ok, compat = pcall(sp.IsCompatible, sp, 1)
        if ok and compat then return sp end
    end
    return nil
end

function H.SpokenIsPlaying()
    if S.mode == "preview" then return S.previewPlaying end
    local sp = H.GetSpoken()
    if not sp or type(sp.IsPlaying) ~= "function" then return false end
    local ok, playing = pcall(sp.IsPlaying, sp)
    return ok and playing == true or false
end

function H.SpokenHasQuestStory(questID)
    local sp = H.GetSpoken()
    if not (sp and questID and type(sp.HasStory) == "function") then return false end
    local ok, has = pcall(sp.HasStory, sp, "quest", questID)
    return ok and has == true or false
end

function H.SpokenNowPlaying()
    local sp = H.GetSpoken()
    if not (sp and type(sp.GetNowPlaying) == "function") then return nil end
    local ok, clip = pcall(sp.GetNowPlaying, sp)
    return ok and clip or nil
end

function H.SpokenCaption()
    local sp = H.GetSpoken()
    if not (sp and type(sp.GetCaption) == "function") then return nil end
    local ok, cap = pcall(sp.GetCaption, sp)
    return ok and cap or nil
end

function H.SpokenPaused()
    local sp = H.GetSpoken()
    if not (sp and type(sp.IsPaused) == "function") then return false end
    local ok, paused = pcall(sp.IsPaused, sp)
    return ok and paused == true or false
end

local function normalizeClipPrefix(str)
    if type(str) ~= "string" then return "" end
    local s = H.StripColor(str):lower():gsub("%s+", " "):gsub("^%s+", "")
    return s:sub(1, 32)
end

function H.ClipMatchesText(clip, rawText)
    if type(clip) ~= "table" or type(rawText) ~= "string" or rawText == "" then return false end
    local tr = (clip.present and clip.present.transcript) or clip.text
    local cp = normalizeClipPrefix(tr)
    local tp = normalizeClipPrefix(rawText)
    if cp == "" or tp == "" then return false end
    local cmpLen = math.min(#cp, #tp, 18)
    if cmpLen < 8 then return false end
    return cp:sub(1, cmpLen) == tp:sub(1, cmpLen)
end

function H.ClipBelongsToNewPage(clip, mode, questID, newBody, prevPage)
    if type(clip) ~= "table" then return false end
    if questID and prevPage and prevPage.questID ~= questID then
        if clip.questID == questID then return true end
        if clip.story and clip.story.kind == "quest" and clip.story.id == questID then return true end
    end
    if H.ClipMatchesText(clip, newBody) and not (prevPage and H.ClipMatchesText(clip, prevPage.bodyRaw)) then
        return true
    end
    return false
end

function H.NpcUnitName()
    if _G.UnitExists and _G.UnitExists("npc") then
        local name = H.SafeStr(_G.UnitName and _G.UnitName("npc"))
        if name ~= "" then return name end
    end
    return ""
end

function H.NpcUnitKey()
    if _G.UnitExists and _G.UnitExists("npc") then
        local guid = H.SafeStr(_G.UnitGUID and _G.UnitGUID("npc"))
        if guid ~= "" then return guid end
    end
    return H.NpcUnitName()
end

function H.QuestLevelAndTags()
    local tags = {}
    local level = _G.GetQuestLevel and H.SafeNum(_G.GetQuestLevel())
    if level and level > 0 then
        tags[#tags + 1] = { text = ("Lv %d"):format(level), kind = "neutral" }
    end
    local tagID, tagName
    if _G.C_QuestLog and _G.C_QuestLog.GetQuestTagInfo and S.questID then
        local ok, info = pcall(_G.C_QuestLog.GetQuestTagInfo, S.questID)
        if ok and type(info) == "table" then
            tagID, tagName = info.tagID, H.SafeStr(info.tagName)
        end
    elseif _G.GetQuestTagInfo and S.questID then
        local ok, id, name = pcall(_G.GetQuestTagInfo, S.questID)
        if ok then tagID, tagName = id, H.SafeStr(name) end
    end
    if tagName and tagName ~= "" then
        tags[#tags + 1] = { text = tagName, kind = "accent" }
    elseif tagID == 1 then
        tags[#tags + 1] = { text = "Group", kind = "accent" }
    elseif tagID == 81 then
        tags[#tags + 1] = { text = "Dungeon", kind = "accent" }
    elseif tagID == 62 then
        tags[#tags + 1] = { text = "Raid", kind = "accent" }
    end
    if _G.QuestIsDaily and _G.QuestIsDaily() then
        tags[#tags + 1] = { text = "Daily", kind = "daily" }
    elseif _G.QuestIsWeekly and _G.QuestIsWeekly() then
        tags[#tags + 1] = { text = "Weekly", kind = "daily" }
    end
    if _G.C_QuestLog and _G.C_QuestLog.IsRepeatableQuest and S.questID then
        local ok, rep = pcall(_G.C_QuestLog.IsRepeatableQuest, S.questID)
        if ok and rep then tags[#tags + 1] = { text = "Repeatable", kind = "daily" } end
    end
    return tags
end

-- Splits text into paragraphs while keeping exact newline separators so WordMarks
-- can highlight word pairs across multi-paragraph quest descriptions without altering layout.
local function splitParagraphsForWordMarks(rawText, sp, wm)
    local paragraphs, seps = {}, {}
    local pos, len = 1, #rawText
    while pos <= len do
        local nlStart, nlEnd = rawText:find("\n+", pos)
        local seg = nlStart and rawText:sub(pos, nlStart - 1) or rawText:sub(pos)
        local words = sp:SplitCaption(seg) or {}
        if wm.MarkLinks then wm.MarkLinks(seg, words) end
        paragraphs[#paragraphs + 1] = { text = seg, words = words }
        seps[#seps + 1] = nlStart and rawText:sub(nlStart, nlEnd) or ""
        if not nlEnd then break end
        pos = nlEnd + 1
    end
    return paragraphs, seps
end

-- Highlights Spoken's currently read words in warm gold, preferring Spoken:WordMarks()
-- for exact word-level karaoke tracking and falling back cleanly to sentence matching.
function H.HighlightSpokenSentence(rawText, cap, cacheKey)
    if not rawText or rawText == "" or not cap or not cap.speaking then
        return rawText, nil
    end
    local words = cap.words
    local idx = cap.activeWord
    if type(words) ~= "table" or type(idx) ~= "number" or not words[idx] then
        return rawText, nil
    end

    local keyName = cacheKey or "wmCache"
    local sp = H.GetSpoken()
    local wm = sp and type(sp.WordMarks) == "function" and sp:WordMarks() or nil
    if wm and type(sp.SplitCaption) == "function" and wm.Align and wm.Pick and wm.Spans and wm.Want then
        local cache = S[keyName]
        if not cache or cache.clip ~= cap.clip or cache.rawText ~= rawText then
            local okP, paragraphs, seps = pcall(splitParagraphsForWordMarks, rawText, sp, wm)
            if okP and paragraphs and #paragraphs > 0 then
                local okA, map, span = pcall(wm.Align, words, paragraphs)
                cache = {
                    clip = cap.clip,
                    rawText = rawText,
                    paragraphs = paragraphs,
                    seps = seps,
                    map = okA and map or nil,
                    span = okA and span or nil,
                }
            else
                cache = { clip = cap.clip, rawText = rawText, map = nil }
            end
            S[keyName] = cache
        end
        if cache and cache.map then
            local okPick, lit, neighbor = pcall(wm.Pick, cache.map, idx)
            if okPick and lit then
                local okSpans, spans = pcall(wm.Spans, cache.map, cache.paragraphs, lit, neighbor)
                if okSpans and spans then
                    local parts = {}
                    for p, para in ipairs(cache.paragraphs) do
                        local okW, rendered = pcall(wm.Want, para, p, cache.span, nil, nil, spans, "|cffffdf80")
                        parts[#parts + 1] = (okW and rendered) or para.text
                        if cache.seps[p] and cache.seps[p] ~= "" then
                            parts[#parts + 1] = cache.seps[p]
                        end
                    end
                    return table.concat(parts), "wm:" .. tostring(lit) .. ":" .. tostring(neighbor or 0)
                end
            end
        end
    end

    -- Fallback: build a short 3-word probe around the active word to locate the spoken sentence.
    local probeParts = {}
    local lo = math.max(1, idx - 1)
    local hi = math.min(#words, idx + 1)
    for i = lo, hi do
        local w = words[i] and words[i].text
        if type(w) == "string" and w ~= "" then
            probeParts[#probeParts + 1] = (w:gsub("^%p+", ""):gsub("%p+$", ""))
        end
    end
    local probe = table.concat(probeParts, " ")
    if #probe < 3 then
        local single = words[idx].text
        probe = type(single) == "string" and (single:gsub("^%p+", ""):gsub("%p+$", "")) or ""
    end
    if #probe < 3 then return rawText, nil end

    -- Split rawText into sentence spans while preserving exact whitespace/newlines.
    local lowerProbe = probe:lower()
    local pos = 1
    local len = #rawText
    local sentIdx = 0
    while pos <= len do
        local sEnd = rawText:find("[%.%!%?\n]", pos)
        if not sEnd then sEnd = len else
            while sEnd < len and rawText:sub(sEnd + 1, sEnd + 1):match("[%.\"%'%)%]%!%?]") do
                sEnd = sEnd + 1
            end
        end
        sentIdx = sentIdx + 1
        local seg = rawText:sub(pos, sEnd)
        local cleanSeg = H.StripColor(seg):lower()
        if cleanSeg:find(lowerProbe, 1, true) then
            -- Never wrap segments containing pre-existing WoW escape sequences cleanly broken.
            local lead, core, trail = seg:match("^(%s*)(.-)(%s*)$")
            if core and core ~= "" and not core:find("|c", 1, true) then
                local out = rawText:sub(1, pos - 1) .. lead .. "|cffffdf80" .. core .. "|r" .. trail .. rawText:sub(sEnd + 1)
                return out, sentIdx
            end
            return rawText, sentIdx
        end
        pos = sEnd + 1
    end
    return rawText, nil
end

-- ---------------------------------------------------------------------------
-- Sparse settings in ns.db.dialogue
-- ---------------------------------------------------------------------------
function DUI:Default(key)
    return DEFAULTS[key]
end

function DUI:Setting(key)
    local store = ns.db and type(ns.db.dialogue) == "table" and ns.db.dialogue or nil
    local val = store and store[key]
    if val == nil then val = DEFAULTS[key] end
    local lim = LIMITS[key]
    if lim and type(val) == "number" then
        return H.Clamp(val, lim[1], lim[2])
    end
    return val
end

function DUI:Set(key, value)
    if not ns.db then return end
    local lim = LIMITS[key]
    if lim and type(value) == "number" then
        value = H.Clamp(value, lim[1], lim[2])
    end
    local def = DEFAULTS[key]
    local store = type(ns.db.dialogue) == "table" and ns.db.dialogue or nil
    local equal = (type(value) == "number" and type(def) == "number")
        and (math.abs(value - def) < 1e-6) or (value == def)
    if value == nil or equal then
        if store then
            store[key] = nil
            if next(store) == nil then ns.db.dialogue = nil end
        end
    else
        if not store then store = {}; ns.db.dialogue = store end
        store[key] = value
    end
    self:RefreshSettings(key)
end

function DUI:IsReplacing(frame)
    if not frame or not self:Setting("enabled") then return false end
    if frame == _G.GossipFrame or frame == _G.QuestFrame then return true end
    if frame == _G.ItemTextFrame then return self:Setting("replaceBooks") == true end
    return false
end

function DUI:SetEnabled(on)
    self:Set("enabled", on and true or false)
end

function DUI:RefreshSettings(changedKey)
    if type(changedKey) == "string" and changedKey:sub(1, 8) == "narrator" then
        if ns.SpokenNarrator and ns.SpokenNarrator.OnSettingChanged then
            ns.SpokenNarrator:OnSettingChanged(changedKey)
        end
        return
    end
    H.SyncBlizzardFrames()
    if not self:Setting("enabled") then
        if UI.frame and UI.frame:IsShown() and S.mode ~= "preview" then
            self:Close()
        end
    end
    if UI.frame then
        Layout.Anchor(true)
        Layout.ApplyFonts()
        Layout.ApplyTheme()
        if UI.frame:IsShown() then
            if changedKey == "dimHud" then
                H.SyncExplorerMode(true)
            elseif changedKey == "cameraMode" or changedKey == "cameraZoom" or changedKey == "side" then
                if S.mode ~= "preview" then H.SyncCameraFocus(true) end
            end
            Layout.RefreshActiveView()
        end
    end
    if ns.SpokenNarrator and ns.SpokenNarrator.OnSettingChanged then
        ns.SpokenNarrator:OnSettingChanged(changedKey)
    end
end

function DUI:RefitDocked()
    if not (UI.frame and UI.frame:IsShown() and S.docked) then return end
    if ns.DrawerMotion and ns.DrawerMotion.settling then return end
    local prevDefaultH, prevMaxH = S.dockDefaultH, S.dockMaxH
    Layout.Anchor(false)
    if S.dockDefaultH ~= prevDefaultH or S.dockMaxH ~= prevMaxH then
        Layout.UpdateLayoutAnchors()
    end
end

function DUI:IsPreviewOrClosing()
    if not (UI.frame and UI.frame:IsShown()) then return false end
    return S.mode == "preview" or S.coalescedClosePending == true or S.mode == nil
end

function DUI:GetActiveContext()
    local shown = UI.frame and UI.frame:IsShown() and true or false
    return {
        shown = shown,
        mode = S.mode,
        questID = S.questID,
        npcName = S.npcName,
        headline = S.headline,
        bodyRaw = S.bodyRaw,
    }
end

function DUI:IsCarryingClip(clip)
    if not (clip and S.carry and UI.frame and UI.frame:IsShown()) then return false end
    return S.carry.clip == clip
end

-- ---------------------------------------------------------------------------
-- Blizzard Frame Muter (instant, zero-reload toggleable)
-- ---------------------------------------------------------------------------
function H.EnsureHiddenHost()
    if not S.hiddenHost then
        S.hiddenHost = CreateFrame("Frame", "SquanchOnDialogueHiddenHost", UIParent)
        S.hiddenHost:Hide()
    end
    return S.hiddenHost
end

function H.MuteBlizzardFrame(name, mute)
    local frame = _G[name]
    if not frame or (frame.IsForbidden and frame:IsForbidden()) then return end
    local eventList = CONST.BLIZZ_EVENTS[name]
    if not eventList then return end

    if not S.hookedBlizz[frame] then
        S.hookedBlizz[frame] = true
        frame:HookScript("OnShow", function(f)
            if DUI:IsReplacing(f) and not InCombatLockdown() then
                local host = H.EnsureHiddenHost()
                if f:GetParent() ~= host then
                    f:SetParent(host)
                end
            end
        end)
    end

    if mute then
        local saved = S.mutedEvents[frame]
        if not saved then
            saved = {}
            S.mutedEvents[frame] = saved
        end
        for _, ev in ipairs(eventList) do
            if frame.IsEventRegistered and frame:IsEventRegistered(ev) then
                saved[ev] = true
                pcall(frame.UnregisterEvent, frame, ev)
            end
        end
        if InCombatLockdown() then
            S.pendingMuteSync = true
        else
            local host = H.EnsureHiddenHost()
            if frame:GetParent() ~= host then
                frame:SetParent(host)
            end
        end
    else
        local saved = S.mutedEvents[frame]
        if saved then
            for ev in pairs(saved) do
                pcall(frame.RegisterEvent, frame, ev)
            end
            S.mutedEvents[frame] = nil
        end
        if InCombatLockdown() then
            S.pendingMuteSync = true
        elseif S.hiddenHost and frame:GetParent() == S.hiddenHost then
            frame:SetParent(UIParent)
        end
    end
end

function H.SyncBlizzardFrames()
    local on = DUI:Setting("enabled") == true
    local books = on and DUI:Setting("replaceBooks") == true
    H.MuteBlizzardFrame("GossipFrame", on)
    H.MuteBlizzardFrame("QuestFrame", on)
    H.MuteBlizzardFrame("ItemTextFrame", books)
end

-- ---------------------------------------------------------------------------
-- Camera & ExplorerMode Coordination
-- ---------------------------------------------------------------------------
function H.SyncCameraFocus(active)
    local cam = ns.Camera
    if not (cam and cam.SetDialogueFocus) then return end
    if active and S.mode ~= "preview" and S.mode ~= "book" then
        local mode = DUI:Setting("cameraMode")
        if mode and mode ~= "off" then
            local side = DUI:Setting("side")
            if side == "target" then
                side = "right"
                local td = ns.TargetDrawer
                local slot = td and td.MeasureSlot and td:MeasureSlot()
                if slot and slot.moverRect and slot.pw and slot.pw > 0 then
                    local centerX = slot.moverRect.x + slot.moverRect.w * 0.5
                    side = (centerX < slot.pw * 0.5) and "left" or "right"
                end
            end
            S.cameraActive = true
            cam:SetDialogueFocus(true, {
                mode = mode,
                zoom = DUI:Setting("cameraZoom"),
                side = side,
                duration = 0.55,
            })
            return
        end
    end
    if S.cameraActive then
        S.cameraActive = false
        cam:SetDialogueFocus(false)
    end
end

function H.SyncExplorerMode(active)
    local exp = ns.ExplorerMode
    if not (exp and exp.SetDialogueMode) then return end
    local want = active and DUI:Setting("dimHud") == true and true or false
    if S.explorerActive ~= want then
        S.explorerActive = want
        exp:SetDialogueMode(want)
    end
end

-- ---------------------------------------------------------------------------
-- Frame Construction (pre-allocated at PLAYER_LOGIN for 100% combat safety)
-- ---------------------------------------------------------------------------
function Layout.StyleCloseButton(btn)
    local Skin = ns.DarkSkin
    btn:SetSize(20, 20)
    btn:RegisterForClicks("LeftButtonUp")
    local bg = btn:CreateTexture(nil, "BACKGROUND", nil, -6)
    bg:SetAllPoints(btn)
    btn._bg = bg

    local hl = btn:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints(btn)
    hl:SetColorTexture(1.0, 0.80, 0.42, 0.18)

    local glyph = btn:CreateFontString(nil, "OVERLAY")
    glyph:SetFont(H.BodyFontPath(), 12, "")
    glyph:SetPoint("CENTER", btn, "CENTER", 0, 0.5)
    glyph:SetText("×")
    glyph:SetTextColor(0.88, 0.78, 0.58, 0.96)
    glyph:SetShadowColor(0, 0, 0, 1)
    glyph:SetShadowOffset(1, -1)
    btn._glyph = glyph

    btn:SetScript("OnEnter", function(self) self._glyph:SetTextColor(1.0, 0.92, 0.66, 1) end)
    btn:SetScript("OnLeave", function(self) self._glyph:SetTextColor(0.88, 0.78, 0.58, 0.96) end)
    if Skin and Skin.SmallBox then Skin:SmallBox(btn) end
end

function Layout.CreatePill(parent)
    local pill = CreateFrame("Frame", nil, parent)
    pill:SetHeight(16)
    local bg = pill:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints(pill)
    bg:SetColorTexture(0.11, 0.08, 0.05, 0.90)
    pill.bg = bg
    local edge = pill:CreateTexture(nil, "BORDER")
    edge:SetPoint("BOTTOMLEFT", pill, "BOTTOMLEFT", 0, 0)
    edge:SetPoint("BOTTOMRIGHT", pill, "BOTTOMRIGHT", 0, 0)
    edge:SetHeight(1)
    edge:SetColorTexture(0.72, 0.54, 0.28, 0.55)
    pill.edge = edge
    local text = pill:CreateFontString(nil, "OVERLAY")
    text:SetFont(H.BodyFontPath(), 10, "OUTLINE")
    text:SetPoint("CENTER", pill, "CENTER", 0, 0)
    text:SetShadowColor(0, 0, 0, 1)
    text:SetShadowOffset(1, -1)
    pill.text = text
    pill:Hide()
    return pill
end

function Layout.CreateSmallTransportButton(parent, glyphText, tooltipText, onClick)
    local btn = CreateFrame("Button", nil, parent)
    btn:SetSize(22, 20)
    btn:RegisterForClicks("LeftButtonUp")
    local bg = btn:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints(btn)
    bg:SetColorTexture(0.10, 0.08, 0.06, 0.85)
    btn.bg = bg
    local hl = btn:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints(btn)
    hl:SetColorTexture(0.95, 0.76, 0.40, 0.22)
    local fs = btn:CreateFontString(nil, "OVERLAY")
    fs:SetFont(H.BodyFontPath(), 11, "OUTLINE")
    fs:SetPoint("CENTER", btn, "CENTER", 0, 0)
    fs:SetText(glyphText)
    fs:SetTextColor(0.92, 0.78, 0.48, 1)
    btn.label = fs
    if ns.DarkSkin and ns.DarkSkin.SmallBox then ns.DarkSkin:SmallBox(btn) end
    btn:SetScript("OnClick", onClick)
    btn:SetScript("OnEnter", function(self)
        self.label:SetTextColor(1, 0.92, 0.65, 1)
        if tooltipText and _G.GameTooltip then
            GameTooltip:SetOwner(self, "ANCHOR_TOP")
            GameTooltip:SetText(tooltipText, 1, 0.86, 0.48)
            GameTooltip:Show()
        end
    end)
    btn:SetScript("OnLeave", function(self)
        self.label:SetTextColor(0.92, 0.78, 0.48, 1)
        if _G.GameTooltip then GameTooltip:Hide() end
    end)
    return btn
end

function Layout.CreateActionButton(parent, width, height)
    local btn = CreateFrame("Button", nil, parent)
    btn:SetSize(width, height)
    btn:RegisterForClicks("LeftButtonUp")
    local label = btn:CreateFontString(nil, "OVERLAY")
    label:SetFont(H.HeadingFont(11))
    label:SetPoint("CENTER", btn, "CENTER", 0, 0)
    label:SetShadowColor(0, 0, 0, 1)
    label:SetShadowOffset(1, -1)
    btn.label = label
    if ns.DarkSkin and ns.DarkSkin.RaisedButton then
        ns.DarkSkin:RaisedButton(btn, "compact")
    end
    return btn
end

function Layout.BuildFrame()
    if UI.frame then return UI.frame end
    local Skin = ns.DarkSkin

    local frame = CreateFrame("Frame", "SquanchOnDialogueFrame", UIParent)
    frame:SetSize(CONST.PANEL_W, 440)
    frame:SetFrameStrata("DIALOG")
    frame:SetFrameLevel(20)
    frame:SetClampedToScreen(true)
    frame:EnableMouse(true)
    frame:EnableKeyboard(true)
    frame:Hide()
    UI.frame = frame

    -- Allow native Escape handling in combat without calling SetPropagateKeyboardInput.
    if type(_G.UISpecialFrames) == "table" then
        local exists = false
        for _, n in ipairs(_G.UISpecialFrames) do
            if n == "SquanchOnDialogueFrame" then exists = true; break end
        end
        if not exists then table.insert(_G.UISpecialFrames, "SquanchOnDialogueFrame") end
    end
    if ns.TrackMenuFrame then ns:TrackMenuFrame(frame) end

    -- Carved-walnut + forged-brass panel shell + hammered-brass TitlePlate.
    if Skin then
        UI.border = Skin:Panel(frame, "dialog", 0)
        UI.bg = frame:CreateTexture(nil, "BACKGROUND", nil, -8)
        Skin:StylePanelBackground(UI.bg, UI.border)
    else
        UI.bg = frame:CreateTexture(nil, "BACKGROUND", nil, -8)
        UI.bg:SetAllPoints(frame)
        UI.bg:SetColorTexture(0.06, 0.05, 0.04, 0.90)
    end

    -- Subtle warm brass upper sheen inside the carved-walnut interior.
    local topSheen = frame:CreateTexture(nil, "BACKGROUND", nil, -6)
    topSheen:SetPoint("TOPLEFT", frame, "TOPLEFT", 4, -4)
    topSheen:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -4, -4)
    topSheen:SetHeight(76)
    topSheen:SetColorTexture(0.28, 0.19, 0.09, 0.11)
    UI.topSheen = topSheen

    -- TitlePlate source FontString (DarkSkin conceals it and mirrors every SetText onto the v3 plaque).
    local titleSource = frame:CreateFontString(nil, "OVERLAY")
    titleSource:SetFont(H.HeadingFont(11))
    titleSource:SetText("Dialogue")
    UI.titleSource = titleSource
    if Skin and Skin.TitlePlate then
        UI.titlePlate = Skin:TitlePlate(frame, titleSource)
        frame.titlePlate = UI.titlePlate
    end

    -- Close button (inset flat brass-rimmed '×').
    local closeBtn = CreateFrame("Button", nil, frame)
    Layout.StyleCloseButton(closeBtn)
    closeBtn:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -12, -12)
    closeBtn:SetFrameLevel(frame:GetFrameLevel() + 6)
    closeBtn:SetScript("OnClick", function() DUI:Close() end)
    UI.closeBtn = closeBtn

    -- Header container -------------------------------------------------------
    local header = CreateFrame("Frame", nil, frame)
    header:SetPoint("TOPLEFT", frame, "TOPLEFT", CONST.PAD_X, -18)
    header:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -CONST.PAD_X, -18)
    header:SetHeight(CONST.HEADER_H)
    UI.header = header

    -- 58x58 3D animated NPC Portrait (framed inside DarkSkin:RawSlotBorder).
    local portraitHost = CreateFrame("Frame", nil, header)
    portraitHost:SetSize(CONST.PORTRAIT_SZ, CONST.PORTRAIT_SZ)
    portraitHost:SetPoint("LEFT", header, "LEFT", 2, 0)
    portraitHost:SetFrameLevel(header:GetFrameLevel() + 3)
    UI.portraitHost = portraitHost

    if Skin and Skin.RawSlotBorder then
        UI.portraitBorder = Skin:RawSlotBorder(portraitHost, frame, 1)
    end

    local portraitBg = portraitHost:CreateTexture(nil, "BACKGROUND", nil, -2)
    portraitBg:SetAllPoints(portraitHost)
    portraitBg:SetColorTexture(0.04, 0.03, 0.025, 0.96)
    UI.portraitBg = portraitBg

    local portraitSpeakGlow = portraitHost:CreateTexture(nil, "OVERLAY", nil, 2)
    portraitSpeakGlow:SetPoint("TOPLEFT", portraitHost, "TOPLEFT", -2, 2)
    portraitSpeakGlow:SetPoint("BOTTOMRIGHT", portraitHost, "BOTTOMRIGHT", 2, -2)
    portraitSpeakGlow:SetColorTexture(0.95, 0.74, 0.32, 0.0)
    portraitSpeakGlow:Hide()
    UI.portraitSpeakGlow = portraitSpeakGlow

    local model = CreateFrame("PlayerModel", nil, portraitHost)
    model:SetPoint("TOPLEFT", portraitHost, "TOPLEFT", 2, -2)
    model:SetPoint("BOTTOMRIGHT", portraitHost, "BOTTOMRIGHT", -2, 2)
    model:SetScript("OnModelLoaded", function(self)
        -- Camelot rule: NEVER call SetCustomCamera(0); always SetPortraitZoom(1) + SetModelScale(1).
        self:SetPortraitZoom(1)
        self:SetModelScale(1)
        self:SetFacing(0.18)
        self:SetAnimation(S.spokenPlaying and 60 or 0)
    end)
    model:Hide()
    UI.portraitModel = model

    local iconTex = portraitHost:CreateTexture(nil, "ARTWORK")
    iconTex:SetPoint("TOPLEFT", portraitHost, "TOPLEFT", 2, -2)
    iconTex:SetPoint("BOTTOMRIGHT", portraitHost, "BOTTOMRIGHT", -2, 2)
    iconTex:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    iconTex:Hide()
    UI.portraitIcon = iconTex

    -- Headline & subtitle to the right of portrait
    local headline = header:CreateFontString(nil, "OVERLAY")
    headline:SetFont(H.HeadingFont(15))
    headline:SetJustifyH("LEFT")
    headline:SetJustifyV("TOP")
    headline:SetWordWrap(true)
    headline:SetMaxLines(2)
    headline:SetShadowColor(0, 0, 0, 1)
    headline:SetShadowOffset(1, -1)
    UI.headline = headline

    local subtitle = header:CreateFontString(nil, "OVERLAY")
    subtitle:SetFont(H.BodyFontPath(), 11, "")
    subtitle:SetJustifyH("LEFT")
    subtitle:SetWordWrap(false)
    subtitle:SetTextColor(0.76, 0.69, 0.56, 0.95)
    subtitle:SetShadowColor(0, 0, 0, 1)
    subtitle:SetShadowOffset(1, -1)
    UI.subtitle = subtitle

    local metaRow = CreateFrame("Frame", nil, header)
    metaRow:SetHeight(18)
    UI.metaRow = metaRow

    -- Header divider
    if Skin and Skin.Divider then
        UI.headerDivider = Skin:Divider(frame, CONST.PANEL_W - 24)
    else
        local d = frame:CreateTexture(nil, "BORDER")
        d:SetHeight(2)
        d:SetColorTexture(0.72, 0.54, 0.28, 0.55)
        UI.headerDivider = d
    end
    UI.headerDivider:SetPoint("TOP", header, "BOTTOM", 0, -4)

    -- Embedded Spoken Voiceover Bar ------------------------------------------
    local spokenBar = CreateFrame("Frame", nil, frame)
    spokenBar:SetHeight(CONST.SPOKEN_H)
    spokenBar:SetPoint("TOPLEFT", frame, "TOPLEFT", CONST.PAD_X, -(18 + CONST.HEADER_H + 10))
    spokenBar:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -CONST.PAD_X, -(18 + CONST.HEADER_H + 10))
    local spBg = spokenBar:CreateTexture(nil, "BACKGROUND", nil, -2)
    spBg:SetAllPoints(spokenBar)
    spBg:SetColorTexture(0.05, 0.04, 0.03, 0.86)
    spokenBar.bg = spBg
    if Skin and Skin.SmallBox then Skin:SmallBox(spokenBar) end

    UI.spPrev = Layout.CreateSmallTransportButton(spokenBar, "«", "Previous Voice Line", function()
        local sp = H.GetSpoken()
        if sp and sp.Previous then pcall(sp.Previous, sp) end
        Layout.UpdateSpokenBar()
    end)
    UI.spPrev:SetPoint("LEFT", spokenBar, "LEFT", 6, 2)

    UI.spPlay = Layout.CreateSmallTransportButton(spokenBar, ">", "Play / Pause Voice [R]", function()
        Layout.ToggleSpoken()
    end)
    UI.spPlay:SetSize(26, 20)
    UI.spPlay:SetPoint("LEFT", UI.spPrev, "RIGHT", 4, 0)

    UI.spSkip = Layout.CreateSmallTransportButton(spokenBar, "»", "Skip Voice Line", function()
        local sp = H.GetSpoken()
        if sp and sp.Skip then pcall(sp.Skip, sp) end
        Layout.UpdateSpokenBar()
    end)
    UI.spSkip:SetPoint("LEFT", UI.spPlay, "RIGHT", 4, 0)

    UI.spMute = Layout.CreateSmallTransportButton(spokenBar, "Vol", "Mute / Unmute Spoken", function()
        local sp = H.GetSpoken()
        if sp and sp.ToggleMute then pcall(sp.ToggleMute, sp) end
        Layout.UpdateSpokenBar()
    end)
    UI.spMute:SetSize(32, 20)
    UI.spMute:SetPoint("LEFT", UI.spSkip, "RIGHT", 4, 0)

    local spStatus = spokenBar:CreateFontString(nil, "OVERLAY")
    spStatus:SetFont(H.BodyFontPath(), 11, "")
    spStatus:SetJustifyH("LEFT")
    spStatus:SetWordWrap(false)
    spStatus:SetPoint("LEFT", UI.spMute, "RIGHT", 6, 0)
    spStatus:SetPoint("RIGHT", spokenBar, "RIGHT", -6, 2)
    spStatus:SetTextColor(0.88, 0.82, 0.70, 0.96)
    spStatus:SetShadowColor(0, 0, 0, 1)
    spStatus:SetShadowOffset(1, -1)
    UI.spStatus = spStatus

    UI.spQueueBadge = Layout.CreatePill(spokenBar)
    UI.spQueueBadge:SetPoint("RIGHT", spokenBar, "RIGHT", -6, 2)

    UI.spHeldBadge = Layout.CreatePill(spokenBar)
    UI.spHeldBadge:SetPoint("RIGHT", UI.spQueueBadge, "LEFT", -4, 0)

    -- Progress groove along the bottom of Spoken bar
    local spTrack = spokenBar:CreateTexture(nil, "ARTWORK", nil, 0)
    spTrack:SetPoint("BOTTOMLEFT", spokenBar, "BOTTOMLEFT", 4, 3)
    spTrack:SetPoint("BOTTOMRIGHT", spokenBar, "BOTTOMRIGHT", -4, 3)
    spTrack:SetHeight(4)
    spTrack:SetColorTexture(0.14, 0.10, 0.06, 0.92)
    UI.spTrack = spTrack

    local spFill = spokenBar:CreateTexture(nil, "ARTWORK", nil, 1)
    spFill:SetPoint("TOPLEFT", spTrack, "TOPLEFT", 0, 0)
    spFill:SetPoint("BOTTOMLEFT", spTrack, "BOTTOMLEFT", 0, 0)
    spFill:SetWidth(1)
    spFill:SetColorTexture(0.90, 0.68, 0.36, 0.98)
    UI.spFill = spFill

    spokenBar:Hide()
    UI.spokenBar = spokenBar

    -- Inline Confirmation / Gossip Code Banner -------------------------------
    local confirmBar = CreateFrame("Frame", nil, frame)
    confirmBar:SetHeight(76)
    local cfBg = confirmBar:CreateTexture(nil, "BACKGROUND", nil, -2)
    cfBg:SetAllPoints(confirmBar)
    cfBg:SetColorTexture(0.13, 0.09, 0.04, 0.94)
    confirmBar.bg = cfBg
    if Skin and Skin.SmallBox then Skin:SmallBox(confirmBar) end

    local cfText = confirmBar:CreateFontString(nil, "OVERLAY")
    cfText:SetFont(H.BodyFontPath(), 12, "")
    cfText:SetJustifyH("LEFT")
    cfText:SetWordWrap(true)
    cfText:SetPoint("TOPLEFT", confirmBar, "TOPLEFT", 10, -8)
    cfText:SetPoint("TOPRIGHT", confirmBar, "TOPRIGHT", -10, -8)
    cfText:SetTextColor(0.98, 0.90, 0.72, 1)
    cfText:SetShadowColor(0, 0, 0, 1)
    cfText:SetShadowOffset(1, -1)
    UI.cfText = cfText

    local cfEdit = CreateFrame("EditBox", nil, confirmBar)
    cfEdit:SetSize(200, 22)
    cfEdit:SetAutoFocus(false)
    cfEdit:SetFont(H.BodyFontPath(), 12, "")
    cfEdit:SetTextColor(1, 0.96, 0.86, 1)
    cfEdit:SetTextInsets(6, 6, 0, 0)
    local cfEditBg = cfEdit:CreateTexture(nil, "BACKGROUND")
    cfEditBg:SetAllPoints(cfEdit)
    cfEditBg:SetColorTexture(0.04, 0.03, 0.02, 0.95)
    if Skin and Skin.SmallBox then Skin:SmallBox(cfEdit) end
    cfEdit:SetScript("OnEnterPressed", function() Layout.ConfirmInline() end)
    cfEdit:SetScript("OnEscapePressed", function(self) self:ClearFocus(); Layout.CancelInline() end)
    cfEdit:Hide()
    UI.cfEdit = cfEdit

    UI.cfConfirmBtn = Layout.CreateActionButton(confirmBar, 128, 24)
    UI.cfConfirmBtn:SetPoint("BOTTOMLEFT", confirmBar, "BOTTOMLEFT", 10, 8)
    UI.cfConfirmBtn.label:SetText("Confirm  |cffd4af37[Space]|r")
    UI.cfConfirmBtn:SetScript("OnClick", function() Layout.ConfirmInline() end)

    UI.cfCancelBtn = Layout.CreateActionButton(confirmBar, 110, 24)
    UI.cfCancelBtn:SetPoint("LEFT", UI.cfConfirmBtn, "RIGHT", 8, 0)
    UI.cfCancelBtn.label:SetText("Cancel  |cff999082[Esc]|r")
    UI.cfCancelBtn:SetScript("OnClick", function() Layout.CancelInline() end)

    confirmBar:Hide()
    UI.confirmBar = confirmBar

    -- Carried-over Spoken Dialogue Banner (clipped upward retraction) -------
    local carryClip = CreateFrame("Frame", nil, frame)
    carryClip:SetClipsChildren(true)
    carryClip:SetHeight(1)
    carryClip:Hide()
    UI.carryClip = carryClip

    local carryInner = CreateFrame("Frame", nil, carryClip)
    carryInner:SetPoint("BOTTOMLEFT", carryClip, "BOTTOMLEFT", 0, 0)
    carryInner:SetPoint("BOTTOMRIGHT", carryClip, "BOTTOMRIGHT", 0, 0)
    carryInner:SetHeight(48)
    UI.carryInner = carryInner

    local carryBg = carryInner:CreateTexture(nil, "BACKGROUND", nil, -2)
    carryBg:SetAllPoints(carryInner)
    carryBg:SetColorTexture(0.055, 0.042, 0.030, 0.90)
    UI.carryBg = carryBg

    local carryAccent = carryInner:CreateTexture(nil, "BORDER")
    carryAccent:SetPoint("TOPLEFT", carryInner, "TOPLEFT", 0, 0)
    carryAccent:SetPoint("BOTTOMLEFT", carryInner, "BOTTOMLEFT", 0, 0)
    carryAccent:SetWidth(2)
    carryAccent:SetColorTexture(0.86, 0.66, 0.30, 0.88)
    UI.carryAccent = carryAccent

    local carryDivider = carryInner:CreateTexture(nil, "BORDER")
    carryDivider:SetPoint("BOTTOMLEFT", carryInner, "BOTTOMLEFT", 2, 0)
    carryDivider:SetPoint("BOTTOMRIGHT", carryInner, "BOTTOMRIGHT", 0, 0)
    carryDivider:SetHeight(1)
    carryDivider:SetColorTexture(0.72, 0.54, 0.28, 0.45)
    UI.carryDivider = carryDivider

    local carryTag = carryInner:CreateFontString(nil, "OVERLAY")
    carryTag:SetFont(H.HeadingFont(10))
    carryTag:SetJustifyH("LEFT")
    carryTag:SetWordWrap(false)
    carryTag:SetPoint("TOPLEFT", carryInner, "TOPLEFT", 10, -6)
    carryTag:SetPoint("TOPRIGHT", carryInner, "TOPRIGHT", -10, -6)
    carryTag:SetTextColor(0.90, 0.69, 0.38, 0.96)
    carryTag:SetShadowColor(0, 0, 0, 1)
    carryTag:SetShadowOffset(1, -1)
    UI.carryTag = carryTag

    local carryScroll = CreateFrame("ScrollFrame", nil, carryInner)
    carryScroll:EnableMouseWheel(true)
    carryScroll:EnableMouse(true)
    carryScroll:SetPoint("TOPLEFT", carryInner, "TOPLEFT", 10, -21)
    carryScroll:SetPoint("BOTTOMRIGHT", carryInner, "BOTTOMRIGHT", -8, 6)
    carryScroll:SetScript("OnMouseWheel", function(self, delta)
        local range = self:GetVerticalScrollRange() or 0
        if range <= 0 then return end
        local cur = self:GetVerticalScroll() or 0
        self:SetVerticalScroll(H.Clamp(cur - delta * 26, 0, range))
        if S.carry then
            S.carry.manualScroll = true
            S.carry.targetScroll = nil
        end
    end)
    carryScroll:SetScript("OnMouseUp", function(_, button)
        if button == "RightButton" and DUI:Setting("rightClickClose") then
            DUI:Close()
        end
    end)
    UI.carryScroll = carryScroll

    local carryChild = CreateFrame("Frame", nil, carryScroll)
    carryChild:SetWidth(CONST.PANEL_W - CONST.PAD_X * 2 - 18)
    carryChild:SetHeight(24)
    carryScroll:SetScrollChild(carryChild)
    UI.carryChild = carryChild

    local carryText = carryChild:CreateFontString(nil, "OVERLAY")
    carryText:SetFont(H.BodyFontPath(), math.max(10, DUI:Setting("fontSize") - 1), "")
    carryText:SetJustifyH("LEFT")
    carryText:SetJustifyV("TOP")
    carryText:SetWordWrap(true)
    carryText:SetSpacing(2)
    carryText:SetPoint("TOPLEFT", carryChild, "TOPLEFT", 0, 0)
    carryText:SetTextColor(0.84, 0.79, 0.70, 0.96)
    carryText:SetShadowColor(0, 0, 0, 0.85)
    carryText:SetShadowOffset(1, -1)
    UI.carryText = carryText

    -- Scrollable Content Area ------------------------------------------------
    local scroll = CreateFrame("ScrollFrame", nil, frame)
    scroll:EnableMouseWheel(true)
    scroll:EnableMouse(true)
    UI.scroll = scroll

    local content = CreateFrame("Frame", nil, scroll)
    content:SetWidth(CONST.PANEL_W - CONST.PAD_X * 2 - CONST.SCROLLBAR_W - 6)
    content:SetHeight(100)
    scroll:SetScrollChild(content)
    UI.content = content

    -- Custom Dark-Brass Scrollbar
    local sbTrack = CreateFrame("Frame", nil, frame)
    sbTrack:SetWidth(CONST.SCROLLBAR_W)
    local sbTrackTex = sbTrack:CreateTexture(nil, "BACKGROUND")
    sbTrackTex:SetAllPoints(sbTrack)
    sbTrackTex:SetColorTexture(0.08, 0.06, 0.04, 0.65)
    UI.sbTrack = sbTrack

    local sbThumb = CreateFrame("Button", nil, sbTrack)
    sbThumb:SetWidth(CONST.SCROLLBAR_W - 2)
    sbThumb:SetHeight(36)
    sbThumb:SetPoint("TOP", sbTrack, "TOP", 0, 0)
    local sbThumbTex = sbThumb:CreateTexture(nil, "ARTWORK")
    sbThumbTex:SetAllPoints(sbThumb)
    sbThumbTex:SetColorTexture(0.76, 0.58, 0.30, 0.78)
    sbThumb.tex = sbThumbTex
    sbThumb:SetScript("OnEnter", function(self) self.tex:SetColorTexture(0.95, 0.76, 0.42, 0.95) end)
    sbThumb:SetScript("OnLeave", function(self) self.tex:SetColorTexture(0.76, 0.58, 0.30, 0.78) end)
    sbThumb:EnableMouse(true)
    sbThumb:RegisterForDrag("LeftButton")
    sbThumb:SetScript("OnDragStart", function(self)
        self._dragging = true
        local _, cy = GetCursorPosition()
        self._startY = cy / (self:GetEffectiveScale() or 1)
        self._startScroll = UI.scroll:GetVerticalScroll()
    end)
    sbThumb:SetScript("OnDragStop", function(self) self._dragging = false end)
    sbThumb:SetScript("OnUpdate", function(self)
        if not self._dragging then return end
        local range = UI.scroll:GetVerticalScrollRange() or 0
        if range <= 0 then return end
        local trackH = math.max(1, (UI.sbTrack:GetHeight() or 100) - (self:GetHeight() or 30))
        local _, cy = GetCursorPosition()
        local dy = self._startY - (cy / (self:GetEffectiveScale() or 1))
        local nextScroll = H.Clamp(self._startScroll + (dy / trackH) * range, 0, range)
        UI.scroll:SetVerticalScroll(nextScroll)
        Layout.UpdateScrollbar()
    end)
    UI.sbThumb = sbThumb

    scroll:SetScript("OnMouseWheel", function(self, delta)
        local range = self:GetVerticalScrollRange() or 0
        if range <= 0 then return end
        local cur = self:GetVerticalScroll() or 0
        self:SetVerticalScroll(H.Clamp(cur - delta * 38, 0, range))
        Layout.UpdateScrollbar()
    end)
    scroll:SetScript("OnMouseUp", function(_, button)
        if button == "RightButton" and DUI:Setting("rightClickClose") then
            DUI:Close()
        end
    end)

    -- Content elements inside UI.content -------------------------------------
    local historyText = content:CreateFontString(nil, "OVERLAY")
    historyText:SetFont(H.BodyFontPath(), 12, "")
    historyText:SetJustifyH("LEFT")
    historyText:SetWordWrap(true)
    historyText:SetTextColor(0.64, 0.59, 0.50, 0.85)
    historyText:SetSpacing(2)
    historyText:Hide()
    UI.historyText = historyText

    local historyDiv
    if Skin and Skin.Divider then
        historyDiv = Skin:Divider(content, content:GetWidth())
    else
        historyDiv = content:CreateTexture(nil, "BORDER")
        historyDiv:SetHeight(1)
        historyDiv:SetColorTexture(0.60, 0.46, 0.24, 0.35)
    end
    historyDiv:Hide()
    UI.historyDiv = historyDiv

    local bodyText = content:CreateFontString(nil, "OVERLAY")
    bodyText:SetFont(H.BodyFontPath(), DUI:Setting("fontSize"), "")
    bodyText:SetJustifyH("LEFT")
    bodyText:SetWordWrap(true)
    bodyText:SetSpacing(3)
    bodyText:SetTextColor(0.93, 0.90, 0.84, 1)
    bodyText:SetShadowColor(0, 0, 0, 0.85)
    bodyText:SetShadowOffset(1, -1)
    UI.bodyText = bodyText

    local objHeader = content:CreateFontString(nil, "OVERLAY")
    objHeader:SetFont(H.HeadingFont(11))
    objHeader:SetJustifyH("LEFT")
    objHeader:SetText("OBJECTIVES")
    objHeader:Hide()
    UI.objHeader = objHeader

    local objText = content:CreateFontString(nil, "OVERLAY")
    objText:SetFont(H.BodyFontPath(), DUI:Setting("fontSize"), "")
    objText:SetJustifyH("LEFT")
    objText:SetWordWrap(true)
    objText:SetSpacing(3)
    objText:SetTextColor(0.89, 0.85, 0.76, 1)
    objText:SetShadowColor(0, 0, 0, 0.85)
    objText:SetShadowOffset(1, -1)
    objText:Hide()
    UI.objText = objText

    local reqHeader = content:CreateFontString(nil, "OVERLAY")
    reqHeader:SetFont(H.HeadingFont(11))
    reqHeader:SetJustifyH("LEFT")
    reqHeader:SetText("REQUIRED ITEMS")
    reqHeader:Hide()
    UI.reqHeader = reqHeader

    local choiceHeader = content:CreateFontString(nil, "OVERLAY")
    choiceHeader:SetFont(H.HeadingFont(11))
    choiceHeader:SetJustifyH("LEFT")
    choiceHeader:SetText("CHOOSE ONE REWARD")
    choiceHeader:Hide()
    UI.choiceHeader = choiceHeader

    local choiceHint = content:CreateFontString(nil, "OVERLAY")
    choiceHint:SetFont(H.BodyFontPath(), 11, "")
    choiceHint:SetJustifyH("RIGHT")
    choiceHint:SetTextColor(0.84, 0.72, 0.44, 0.92)
    choiceHint:Hide()
    UI.choiceHint = choiceHint

    local rewardHeader = content:CreateFontString(nil, "OVERLAY")
    rewardHeader:SetFont(H.HeadingFont(11))
    rewardHeader:SetJustifyH("LEFT")
    rewardHeader:SetText("YOU WILL RECEIVE")
    rewardHeader:Hide()
    UI.rewardHeader = rewardHeader

    local currencyRow = CreateFrame("Frame", nil, content)
    currencyRow:SetHeight(22)
    currencyRow:Hide()
    UI.currencyRow = currencyRow

    -- Footer -----------------------------------------------------------------
    local footer = CreateFrame("Frame", nil, frame)
    footer:SetHeight(CONST.FOOTER_H)
    footer:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", CONST.PAD_X, 6)
    footer:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -CONST.PAD_X, 6)
    UI.footer = footer

    if Skin and Skin.Divider then
        UI.footerDivider = Skin:Divider(frame, CONST.PANEL_W - 24)
    else
        local d = frame:CreateTexture(nil, "BORDER")
        d:SetHeight(2)
        d:SetColorTexture(0.72, 0.54, 0.28, 0.55)
        UI.footerDivider = d
    end
    UI.footerDivider:SetPoint("BOTTOM", footer, "TOP", 0, 2)

    UI.footerHint = footer:CreateFontString(nil, "OVERLAY")
    UI.footerHint:SetFont(H.BodyFontPath(), 10, "")
    UI.footerHint:SetJustifyH("LEFT")
    UI.footerHint:SetWordWrap(false)
    UI.footerHint:SetPoint("LEFT", footer, "LEFT", 0, 0)
    UI.footerHint:SetTextColor(0.68, 0.62, 0.52, 0.88)
    UI.footerHint:SetShadowColor(0, 0, 0, 1)
    UI.footerHint:SetShadowOffset(1, -1)

    UI.pageLabel = footer:CreateFontString(nil, "OVERLAY")
    UI.pageLabel:SetFont(H.HeadingFont(11))
    UI.pageLabel:SetPoint("CENTER", footer, "CENTER", -18, 0)
    UI.pageLabel:Hide()

    UI.prevPageBtn = Layout.CreateActionButton(footer, 92, 28)
    UI.prevPageBtn:SetPoint("LEFT", footer, "LEFT", 0, 0)
    UI.prevPageBtn.label:SetText("Prev Page")
    UI.prevPageBtn:SetScript("OnClick", function()
        if S.mode == "book" and _G.ItemTextPrevPage then _G.ItemTextPrevPage() end
    end)
    UI.prevPageBtn:Hide()

    UI.primaryBtn = Layout.CreateActionButton(footer, 148, 30)
    UI.primaryBtn:SetPoint("RIGHT", footer, "RIGHT", 0, 0)
    UI.primaryBtn:SetScript("OnClick", function() Layout.OnPrimaryClick() end)

    UI.secondaryBtn = Layout.CreateActionButton(footer, 108, 30)
    UI.secondaryBtn:SetPoint("RIGHT", UI.primaryBtn, "LEFT", -8, 0)
    UI.secondaryBtn:SetScript("OnClick", function() Layout.OnSecondaryClick() end)

    -- Frame mouse/keyboard/update scripts ------------------------------------
    frame:SetScript("OnMouseUp", function(_, button)
        if button == "RightButton" and DUI:Setting("rightClickClose") then
            DUI:Close()
        end
    end)

    frame:SetScript("OnKeyDown", function(self, key)
        local consumed = Keys.Handle(key)
        if not InCombatLockdown() then
            self:SetPropagateKeyboardInput(not consumed)
            if consumed and C_Timer and C_Timer.After then
                -- Immediately restore pass-through next tick so combat never traps keys.
                C_Timer.After(0, function()
                    if UI.frame and not InCombatLockdown() then
                        UI.frame:SetPropagateKeyboardInput(true)
                    end
                end)
            end
        end
    end)

    frame:SetScript("OnShow", function(self)
        if not InCombatLockdown() then
            self:SetPropagateKeyboardInput(true)
        end
    end)

    frame:SetScript("OnHide", function()
        if _G.GameTooltip and GameTooltip:IsOwned(UI.frame) then GameTooltip:Hide() end
        -- If closed via UISpecialFrames (Escape in combat), cleanly end NPC interaction & leases.
        if S.mode and not S.closingInternally then
            local rect = H.CaptureFrameRect(UI.frame)
            local wasCovering = ns.SpokenNarrator and ns.SpokenNarrator.IsSuppressedByDialogue
                and ns.SpokenNarrator:IsSuppressedByDialogue() or false
            local mode = S.mode
            S.mode = nil
            S.questID = nil
            S.activePage = nil
            S.coalescedClosePending = false
            Layout.ClearCarry(false)
            H.SyncCameraFocus(false)
            H.SyncExplorerMode(false)
            H.CloseNativeInteraction(mode)
            if ns.SpokenNarrator then
                if wasCovering and rect and ns.SpokenNarrator.SettleFromRect then
                    ns.SpokenNarrator:SettleFromRect(rect)
                elseif ns.SpokenNarrator.OnDialogueStateChanged then
                    ns.SpokenNarrator:OnDialogueStateChanged(false)
                end
            end
        elseif not S.closingInternally then
            S.activePage = nil
            Layout.ClearCarry(false)
        end
    end)

    frame:SetScript("OnUpdate", function(_, elapsed)
        local dt = math.min(elapsed or 0, 0.1)
        if S.pulseRemaining > 0 then
            S.pulseRemaining = math.max(0, S.pulseRemaining - dt)
            Layout.StepChoicePulse()
        end
        if S.carry then
            Layout.StepCarryAnimation(dt)
        end
        S.spokenTickAccum = S.spokenTickAccum + dt
        if S.spokenTickAccum >= CONST.SPOKEN_TICK then
            local step = S.spokenTickAccum
            S.spokenTickAccum = 0
            Layout.TickSpokenAndPortrait(step)
        end
    end)

    if Skin and Skin.OnTheme then
        Skin:OnTheme(function() Layout.ApplyTheme() end)
    end

    Layout.Anchor(true)
    Layout.ApplyTheme()
    return frame
end

function H.CaptureFrameRect(frame)
    if not (frame and frame.GetLeft and frame.GetBottom and frame.GetWidth and frame.GetHeight) then return nil end
    local l, b, w, h = frame:GetLeft(), frame:GetBottom(), frame:GetWidth(), frame:GetHeight()
    local eff = frame.GetEffectiveScale and frame:GetEffectiveScale() or 1
    local uiEff = (UIParent and UIParent.GetEffectiveScale and UIParent:GetEffectiveScale()) or 1
    if l and b and w and h and w > 0 and h > 0 and eff > 0 and uiEff > 0 then
        local k = eff / uiEff
        return { left = l * k, bottom = b * k, width = w * k, height = h * k }
    end
    return nil
end

function Layout.ContentWidth()
    local panelW = S.panelW or CONST.PANEL_W
    local padX = S.padX or CONST.PAD_X
    return math.max(180, panelW - padX * 2 - CONST.SCROLLBAR_W - 6)
end

function Layout.ShouldDockToTarget()
    if DUI:Setting("side") ~= "target" then return false, nil end
    local lw = ns.LayoutWindows
    if lw and lw.Setting and lw:Setting("drawers") == false then return false, nil end
    local td = ns.TargetDrawer
    if not (td and td.MeasureSlot) then return false, nil end
    local slot = td:MeasureSlot()
    if not slot then return false, nil end
    local uf = slot.unitFrame
    if uf and uf.IsShown and uf:IsShown() then
        return true, slot
    end
    if S.mode ~= "book" and S.mode ~= "preview" and _G.UnitExists and _G.UnitExists("target") and uf then
        return true, slot
    end
    return false, nil
end

function Layout.ApplyPanelWidth(panelW, padX)
    if not UI.frame then return end
    local Skin = ns.DarkSkin
    S.panelW = panelW
    S.padX = padX
    UI.frame:SetWidth(panelW)
    UI.header:ClearAllPoints()
    UI.header:SetPoint("TOPLEFT", UI.frame, "TOPLEFT", padX, -18)
    UI.header:SetPoint("TOPRIGHT", UI.frame, "TOPRIGHT", -padX, -18)
    UI.footer:ClearAllPoints()
    UI.footer:SetPoint("BOTTOMLEFT", UI.frame, "BOTTOMLEFT", padX, 6)
    UI.footer:SetPoint("BOTTOMRIGHT", UI.frame, "BOTTOMRIGHT", -padX, 6)

    local divW = math.max(100, panelW - 24)
    if Skin and Skin.SizeDivider then
        if UI.headerDivider then Skin:SizeDivider(UI.headerDivider, divW) end
        if UI.footerDivider then Skin:SizeDivider(UI.footerDivider, divW) end
    else
        if UI.headerDivider then UI.headerDivider:SetWidth(divW) end
        if UI.footerDivider then UI.footerDivider:SetWidth(divW) end
    end

    if UI.content then
        UI.content:SetWidth(Layout.ContentWidth())
    end
    if UI.primaryBtn and UI.secondaryBtn then
        if S.docked then
            UI.primaryBtn:SetSize(132, 30)
            UI.secondaryBtn:SetSize(96, 30)
        else
            UI.primaryBtn:SetSize(148, 30)
            UI.secondaryBtn:SetSize(108, 30)
        end
    end
end

function Layout.Anchor(reevaluate)
    if not UI.frame then return end
    local Skin = ns.DarkSkin
    local wantDock, slot
    if reevaluate ~= false then
        wantDock, slot = Layout.ShouldDockToTarget()
    elseif S.docked then
        wantDock = true
        slot = ns.TargetDrawer and ns.TargetDrawer.MeasureSlot and ns.TargetDrawer:MeasureSlot()
        if not slot then return end
    else
        wantDock = false
    end

    if wantDock and slot and ns.TargetDrawer and ns.TargetDrawer.PlaceDocked then
        S.docked = true
        Layout.ApplyPanelWidth(CONST.DOCKED_PANEL_W, CONST.DOCKED_PAD_X)
        local placed = ns.TargetDrawer:PlaceDocked(UI.frame, CONST.DOCKED_PANEL_W, slot, { widthOnly = true })
        if placed and placed.ok then
            S.dockAnchor = placed.anchor
            S.dockByRect = placed.byRect and true or false
            S.dockDefaultH = placed.defaultH
            S.dockMaxH = placed.maxH
            return
        end
    end

    S.docked = false
    S.dockAnchor = nil
    S.dockByRect = false
    S.dockDefaultH = nil
    S.dockMaxH = nil
    Layout.ApplyPanelWidth(CONST.PANEL_W, CONST.PAD_X)
    UI.frame:SetClampedToScreen(true)
    UI.frame:SetScale(DUI:Setting("scale"))
    if Skin and Skin.MatchBorderScale then
        Skin:MatchBorderScale(UI.frame, UIParent, "dialog")
    end
    UI.frame:ClearAllPoints()
    local side = DUI:Setting("side")
    if side == "left" then
        UI.frame:SetPoint("LEFT", UIParent, "LEFT", 90, 20)
    elseif side == "center" then
        UI.frame:SetPoint("CENTER", UIParent, "CENTER", 0, 20)
    else
        UI.frame:SetPoint("RIGHT", UIParent, "RIGHT", -90, 20)
    end
end

function Layout.ApplyFonts()
    if not UI.frame then return end
    local size = DUI:Setting("fontSize")
    local bodyPath = H.BodyFontPath()
    UI.bodyText:SetFont(bodyPath, size, "")
    UI.objText:SetFont(bodyPath, size, "")
    UI.historyText:SetFont(bodyPath, math.max(10, size - 1), "")
    if UI.carryText then UI.carryText:SetFont(bodyPath, math.max(10, size - 1), "") end
    if UI.carryTag then UI.carryTag:SetFont(H.HeadingFont(10)) end
    for _, row in ipairs(UI.optionPool) do
        row.label:SetFont(bodyPath, size, "")
    end
end

function Layout.ApplyTheme()
    if not UI.frame then return end
    local Skin = ns.DarkSkin
    local isChar = Skin and Skin.material == "charcoal"
    local hdr = (Skin and Skin.headerTextColor) or { 0.90, 0.69, 0.38 }
    local rim = (Skin and Skin.rimColor) or { 0.90, 0.68, 0.38 }
    local body = (Skin and Skin.bodyTextColor) or { 0.92, 0.90, 0.84 }

    if Skin and UI.bg and UI.border then
        Skin:StylePanelBackground(UI.bg, UI.border)
    end
    if UI.topSheen then
        if isChar then
            UI.topSheen:SetColorTexture(0.14, 0.15, 0.18, 0.10)
        else
            UI.topSheen:SetColorTexture(rim[1] * 0.30, rim[2] * 0.24, rim[3] * 0.16, 0.11)
        end
    end
    if UI.closeBtn and UI.closeBtn._bg then
        UI.closeBtn._bg:SetColorTexture(isChar and 0.052 or 0.062, isChar and 0.055 or 0.048, isChar and 0.062 or 0.036, 0.94)
    end
    if UI.carryBg then
        if isChar then
            UI.carryBg:SetColorTexture(0.048, 0.052, 0.058, 0.90)
        else
            UI.carryBg:SetColorTexture(0.055, 0.042, 0.030, 0.90)
        end
    end
    if UI.carryAccent then UI.carryAccent:SetColorTexture(rim[1], rim[2], rim[3], 0.88) end
    if UI.carryDivider then UI.carryDivider:SetColorTexture(rim[1] * 0.78, rim[2] * 0.78, rim[3] * 0.78, 0.45) end
    if UI.carryTag then
        UI.carryTag:SetFont(H.HeadingFont(10))
        UI.carryTag:SetTextColor(hdr[1], hdr[2], hdr[3], 0.96)
    end
    if UI.carryText then
        UI.carryText:SetTextColor(body[1] * 0.90, body[2] * 0.88, body[3] * 0.83, 0.96)
    end
    if UI.headline then
        UI.headline:SetFont(H.HeadingFont(15))
        UI.headline:SetTextColor(math.min(1, hdr[1] * 1.08), math.min(1, hdr[2] * 1.08), math.min(1, hdr[3] * 1.08), 1)
    end
    for _, h in ipairs({ UI.objHeader, UI.reqHeader, UI.choiceHeader, UI.rewardHeader, UI.pageLabel }) do
        if h then
            h:SetFont(H.HeadingFont(11))
            h:SetTextColor(hdr[1], hdr[2], hdr[3], 0.96)
        end
    end
    if UI.bodyText then UI.bodyText:SetTextColor(body[1], body[2], body[3], 1) end
    if UI.objText then UI.objText:SetTextColor(body[1] * 0.95, body[2] * 0.94, body[3] * 0.89, 1) end
    if UI.spFill then UI.spFill:SetColorTexture(rim[1], rim[2], rim[3], 0.96) end
    if UI.sbThumb and UI.sbThumb.tex then UI.sbThumb.tex:SetColorTexture(rim[1] * 0.85, rim[2] * 0.85, rim[3] * 0.85, 0.78) end
    for _, btn in ipairs({ UI.primaryBtn, UI.secondaryBtn, UI.prevPageBtn, UI.cfConfirmBtn, UI.cfCancelBtn }) do
        if btn and btn.label then
            btn.label:SetFont(H.HeadingFont(11))
            btn.label:SetTextColor(hdr[1], hdr[2], hdr[3], 1)
        end
    end
end

-- ---------------------------------------------------------------------------
-- Pooled Option Rows & Reward Cards
-- ---------------------------------------------------------------------------
function Layout.AcquireOptionRow(idx)
    local row = UI.optionPool[idx]
    if row then return row end

    row = CreateFrame("Button", nil, UI.content)
    row:RegisterForClicks("LeftButtonUp")
    row:SetHeight(30)

    local bg = row:CreateTexture(nil, "BACKGROUND", nil, -2)
    bg:SetAllPoints(row)
    bg:SetColorTexture(0.08, 0.06, 0.04, 0.62)
    row.bg = bg

    local hover = row:CreateTexture(nil, "HIGHLIGHT")
    hover:SetAllPoints(row)
    hover:SetColorTexture(0.95, 0.74, 0.36, 0.16)
    row.hover = hover

    local accent = row:CreateTexture(nil, "BORDER")
    accent:SetPoint("TOPLEFT", row, "TOPLEFT", 0, 0)
    accent:SetPoint("BOTTOMLEFT", row, "BOTTOMLEFT", 0, 0)
    accent:SetWidth(2)
    accent:SetColorTexture(0.86, 0.66, 0.34, 0.75)
    row.accent = accent

    if ns.DarkSkin and ns.DarkSkin.SmallBox then ns.DarkSkin:SmallBox(row) end

    local keycap = CreateFrame("Frame", nil, row)
    keycap:SetSize(18, 18)
    keycap:SetPoint("LEFT", row, "LEFT", 7, 0)
    local kBg = keycap:CreateTexture(nil, "BACKGROUND")
    kBg:SetAllPoints(keycap)
    kBg:SetColorTexture(0.14, 0.10, 0.06, 0.92)
    local kBorder = keycap:CreateTexture(nil, "BORDER")
    kBorder:SetPoint("BOTTOMLEFT", keycap, "BOTTOMLEFT", 0, 0)
    kBorder:SetPoint("BOTTOMRIGHT", keycap, "BOTTOMRIGHT", 0, 0)
    kBorder:SetHeight(1)
    kBorder:SetColorTexture(0.85, 0.66, 0.35, 0.75)
    local kText = keycap:CreateFontString(nil, "OVERLAY")
    kText:SetFont(H.BodyFontPath(), 10, "OUTLINE")
    kText:SetPoint("CENTER", keycap, "CENTER", 0, 0)
    kText:SetTextColor(0.95, 0.80, 0.48, 1)
    keycap.text = kText
    row.keycap = keycap

    local icon = row:CreateTexture(nil, "ARTWORK")
    icon:SetSize(16, 16)
    icon:SetPoint("LEFT", keycap, "RIGHT", 6, 0)
    row.icon = icon

    local badge = Layout.CreatePill(row)
    badge:SetPoint("RIGHT", row, "RIGHT", -8, 0)
    row.badge = badge

    local label = row:CreateFontString(nil, "OVERLAY")
    label:SetFont(H.BodyFontPath(), DUI:Setting("fontSize"), "")
    label:SetJustifyH("LEFT")
    label:SetWordWrap(true)
    label:SetShadowColor(0, 0, 0, 0.95)
    label:SetShadowOffset(1, -1)
    row.label = label

    row:SetScript("OnClick", function(self)
        if self._optIndex then Layout.InvokeOption(self._optIndex) end
    end)

    UI.optionPool[idx] = row
    return row
end

function Layout.AcquireItemCard(pool, idx)
    local card = pool[idx]
    if card then return card end

    card = CreateFrame("Button", nil, UI.content)
    card:RegisterForClicks("LeftButtonUp")
    card:SetHeight(52)

    local bg = card:CreateTexture(nil, "BACKGROUND", nil, -2)
    bg:SetAllPoints(card)
    bg:SetColorTexture(0.07, 0.055, 0.04, 0.78)
    card.bg = bg

    local selectFill = card:CreateTexture(nil, "BACKGROUND", nil, -1)
    selectFill:SetAllPoints(card)
    selectFill:SetColorTexture(0.95, 0.74, 0.30, 0.18)
    selectFill:Hide()
    card.selectFill = selectFill

    local pulseFill = card:CreateTexture(nil, "OVERLAY", nil, 4)
    pulseFill:SetAllPoints(card)
    pulseFill:SetColorTexture(1.0, 0.82, 0.34, 0.0)
    pulseFill:Hide()
    card.pulseFill = pulseFill

    local hover = card:CreateTexture(nil, "HIGHLIGHT")
    hover:SetAllPoints(card)
    hover:SetColorTexture(0.96, 0.78, 0.42, 0.12)

    if ns.DarkSkin and ns.DarkSkin.SmallBox then ns.DarkSkin:SmallBox(card) end

    -- Selection gold outline (4 crisp 1.5px edges).
    local sel = {}
    for _, side in ipairs({ "TOP", "BOTTOM", "LEFT", "RIGHT" }) do
        local t = card:CreateTexture(nil, "OVERLAY", nil, 3)
        t:SetColorTexture(1.0, 0.82, 0.34, 0.95)
        if side == "TOP" then
            t:SetPoint("TOPLEFT", card, "TOPLEFT", 1, -1)
            t:SetPoint("TOPRIGHT", card, "TOPRIGHT", -1, -1)
            t:SetHeight(1.5)
        elseif side == "BOTTOM" then
            t:SetPoint("BOTTOMLEFT", card, "BOTTOMLEFT", 1, 1)
            t:SetPoint("BOTTOMRIGHT", card, "BOTTOMRIGHT", -1, 1)
            t:SetHeight(1.5)
        elseif side == "LEFT" then
            t:SetPoint("TOPLEFT", card, "TOPLEFT", 1, -1)
            t:SetPoint("BOTTOMLEFT", card, "BOTTOMLEFT", 1, 1)
            t:SetWidth(1.5)
        else
            t:SetPoint("TOPRIGHT", card, "TOPRIGHT", -1, -1)
            t:SetPoint("BOTTOMRIGHT", card, "BOTTOMRIGHT", -1, 1)
            t:SetWidth(1.5)
        end
        t:Hide()
        sel[#sel + 1] = t
    end
    card.selEdges = sel

    local iconHost = CreateFrame("Frame", nil, card)
    iconHost:SetSize(36, 36)
    iconHost:SetPoint("LEFT", card, "LEFT", 8, 0)
    iconHost:SetFrameLevel(card:GetFrameLevel() + 2)
    if ns.DarkSkin and ns.DarkSkin.RawSlotBorder then
        ns.DarkSkin:RawSlotBorder(iconHost, card, 1)
    end
    local icon = iconHost:CreateTexture(nil, "ARTWORK")
    icon:SetAllPoints(iconHost)
    icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    card.icon = icon
    card.iconHost = iconHost

    local count = iconHost:CreateFontString(nil, "OVERLAY")
    count:SetFont(H.BodyFontPath(), 11, "OUTLINE")
    count:SetPoint("BOTTOMRIGHT", iconHost, "BOTTOMRIGHT", -1, 1)
    count:SetTextColor(1, 1, 1, 1)
    card.count = count

    local keycap = CreateFrame("Frame", nil, card)
    keycap:SetSize(16, 16)
    keycap:SetPoint("TOPRIGHT", card, "TOPRIGHT", -4, -4)
    local kBg = keycap:CreateTexture(nil, "BACKGROUND")
    kBg:SetAllPoints(keycap)
    kBg:SetColorTexture(0.14, 0.10, 0.05, 0.92)
    local kText = keycap:CreateFontString(nil, "OVERLAY")
    kText:SetFont(H.BodyFontPath(), 10, "OUTLINE")
    kText:SetPoint("CENTER", keycap, "CENTER", 0, 0)
    kText:SetTextColor(0.95, 0.80, 0.48, 1)
    keycap.text = kText
    keycap:Hide()
    card.keycap = keycap

    local name = card:CreateFontString(nil, "OVERLAY")
    name:SetFont(H.BodyFontPath(), 12, "")
    name:SetJustifyH("LEFT")
    name:SetJustifyV("TOP")
    name:SetWordWrap(true)
    name:SetMaxLines(2)
    name:SetPoint("TOPLEFT", iconHost, "TOPRIGHT", 8, 1)
    name:SetPoint("TOPRIGHT", card, "TOPRIGHT", -22, -5)
    name:SetShadowColor(0, 0, 0, 0.95)
    name:SetShadowOffset(1, -1)
    card.name = name

    local badge1 = Layout.CreatePill(card)
    badge1:SetPoint("BOTTOMLEFT", iconHost, "BOTTOMRIGHT", 8, -2)
    card.badge1 = badge1

    local badge2 = Layout.CreatePill(card)
    badge2:SetPoint("LEFT", badge1, "RIGHT", 4, 0)
    card.badge2 = badge2

    card:SetScript("OnEnter", function(self) Layout.ShowItemTooltip(self) end)
    card:SetScript("OnLeave", function()
        if _G.GameTooltip then GameTooltip:Hide() end
        if _G.ShoppingTooltip1 then ShoppingTooltip1:Hide() end
        if _G.ShoppingTooltip2 then ShoppingTooltip2:Hide() end
    end)
    card:SetScript("OnClick", function(self)
        if self._selectable and self._choiceIndex then
            Layout.SelectChoice(self._choiceIndex)
        end
    end)

    pool[idx] = card
    return card
end

function Layout.SetCardSelected(card, selected)
    card.selectFill:SetShown(selected)
    for _, edge in ipairs(card.selEdges) do edge:SetShown(selected) end
end

function Layout.ShowItemTooltip(card)
    if not _G.GameTooltip then return end
    local data = card._data
    if not data then return end
    GameTooltip:SetOwner(card, "ANCHOR_RIGHT")
    if data.preview then
        local r, g, b = H.QualityColor(data.quality)
        GameTooltip:AddLine(data.name, r, g, b)
        if data.subline then GameTooltip:AddLine(data.subline, 0.92, 0.88, 0.78, true) end
        if data.upgradeDelta and data.upgradeDelta > 0 then
            GameTooltip:AddLine(("+%d Item Level Upgrade"):format(data.upgradeDelta), 0.25, 0.95, 0.45)
        end
        if data.sellPrice and data.sellPrice > 0 then
            GameTooltip:AddLine("Vendor Value: " .. H.FormatCopper(data.sellPrice), 1, 0.85, 0.35)
        end
        GameTooltip:Show()
        return
    end
    if data.isSpell and data.spellID and GameTooltip.SetSpellByID then
        pcall(GameTooltip.SetSpellByID, GameTooltip, data.spellID)
        GameTooltip:Show()
        return
    end
    if data.rewardType and data.index then
        if data.isCurrency and GameTooltip.SetQuestCurrency then
            pcall(GameTooltip.SetQuestCurrency, GameTooltip, data.rewardType, data.index)
        elseif GameTooltip.SetQuestItem then
            pcall(GameTooltip.SetQuestItem, GameTooltip, data.rewardType, data.index)
        elseif data.link and GameTooltip.SetHyperlink then
            pcall(GameTooltip.SetHyperlink, GameTooltip, data.link)
        end
        GameTooltip:Show()
        if DUI:Setting("autoCompare") and not data.isCurrency and not data.isSpell and _G.GameTooltip_ShowCompareItem then
            pcall(_G.GameTooltip_ShowCompareItem, GameTooltip)
        end
    end
end

function Layout.ConfigurePill(pill, text, kind)
    pill.text:SetText(text)
    local w = math.max(24, math.ceil((pill.text:GetStringWidth() or 20) + 12))
    pill:SetWidth(w)
    if kind == "upgrade" then
        pill.bg:SetColorTexture(0.06, 0.22, 0.11, 0.94)
        pill.edge:SetColorTexture(0.28, 0.92, 0.48, 0.85)
        pill.text:SetTextColor(0.38, 1.0, 0.56, 1)
    elseif kind == "sell" then
        pill.bg:SetColorTexture(0.22, 0.15, 0.04, 0.94)
        pill.edge:SetColorTexture(1.0, 0.80, 0.28, 0.85)
        pill.text:SetTextColor(1.0, 0.86, 0.36, 1)
    elseif kind == "warn" then
        pill.bg:SetColorTexture(0.24, 0.08, 0.06, 0.94)
        pill.edge:SetColorTexture(0.95, 0.38, 0.30, 0.85)
        pill.text:SetTextColor(1.0, 0.54, 0.46, 1)
    elseif kind == "daily" then
        pill.bg:SetColorTexture(0.06, 0.14, 0.24, 0.92)
        pill.edge:SetColorTexture(0.36, 0.72, 1.0, 0.80)
        pill.text:SetTextColor(0.56, 0.84, 1.0, 1)
    elseif kind == "accent" then
        pill.bg:SetColorTexture(0.18, 0.12, 0.05, 0.92)
        pill.edge:SetColorTexture(0.92, 0.70, 0.34, 0.80)
        pill.text:SetTextColor(0.98, 0.82, 0.46, 1)
    else
        pill.bg:SetColorTexture(0.11, 0.085, 0.055, 0.90)
        pill.edge:SetColorTexture(0.72, 0.54, 0.28, 0.55)
        pill.text:SetTextColor(0.86, 0.80, 0.68, 0.96)
    end
    pill:Show()
end

-- ---------------------------------------------------------------------------
-- Portrait & Spoken Bar Live Updates
-- ---------------------------------------------------------------------------
function Layout.SetupPortrait(mode)
    local show = DUI:Setting("showPortrait") == true
    UI.portraitHost:SetShown(show)

    UI.headline:ClearAllPoints()
    UI.subtitle:ClearAllPoints()
    UI.metaRow:ClearAllPoints()
    if show then
        UI.headline:SetPoint("TOPLEFT", UI.portraitHost, "TOPRIGHT", 12, -2)
        UI.headline:SetPoint("TOPRIGHT", UI.header, "TOPRIGHT", -24, -2)
        UI.subtitle:SetPoint("TOPLEFT", UI.headline, "BOTTOMLEFT", 0, -2)
        UI.subtitle:SetPoint("TOPRIGHT", UI.headline, "BOTTOMRIGHT", 0, -2)
        UI.metaRow:SetPoint("BOTTOMLEFT", UI.portraitHost, "BOTTOMRIGHT", 12, 0)
        UI.metaRow:SetPoint("BOTTOMRIGHT", UI.header, "BOTTOMRIGHT", -4, 0)
    else
        UI.headline:SetPoint("TOPLEFT", UI.header, "TOPLEFT", 0, -2)
        UI.headline:SetPoint("TOPRIGHT", UI.header, "TOPRIGHT", -24, -2)
        UI.subtitle:SetPoint("TOPLEFT", UI.headline, "BOTTOMLEFT", 0, -2)
        UI.subtitle:SetPoint("TOPRIGHT", UI.headline, "BOTTOMRIGHT", 0, -2)
        UI.metaRow:SetPoint("BOTTOMLEFT", UI.header, "BOTTOMLEFT", 0, 0)
        UI.metaRow:SetPoint("BOTTOMRIGHT", UI.header, "BOTTOMRIGHT", -4, 0)
    end

    if not show then return end

    if mode == "book" then
        UI.portraitModel:Hide()
        UI.portraitIcon:SetTexture(CONST.ICON_BOOK)
        UI.portraitIcon:Show()
        return
    end

    local unit = nil
    if mode == "preview" then
        unit = "player"
    elseif _G.UnitExists and _G.UnitExists("npc") then
        unit = "npc"
    end

    if unit then
        UI.portraitIcon:Hide()
        UI.portraitModel:Show()
        UI.portraitModel:ClearModel()
        UI.portraitModel:SetUnit(unit)
        -- Camelot constraint: SetPortraitZoom(1) + SetModelScale(1), NEVER SetCustomCamera(0).
        UI.portraitModel:SetPortraitZoom(1)
        UI.portraitModel:SetModelScale(1)
        UI.portraitModel:SetFacing(0.18)
        S.spokenPlaying = H.SpokenIsPlaying()
        S.lipSyncTimer = 0
        UI.portraitModel:SetAnimation(S.spokenPlaying and 60 or 0)
    else
        UI.portraitModel:Hide()
        UI.portraitIcon:SetTexture(CONST.ICON_SCROLL)
        UI.portraitIcon:Show()
    end
end

function Layout.ToggleSpoken()
    if S.mode == "preview" then
        S.previewPlaying = not S.previewPlaying
        Layout.UpdateSpokenBar()
        return
    end
    local sp = H.GetSpoken()
    if not sp then return end
    local cur = H.SpokenNowPlaying()
    local paused = sp.IsPaused and pcall(sp.IsPaused, sp) and sp:IsPaused()
    if cur or paused then
        if sp.TogglePause then pcall(sp.TogglePause, sp) end
    elseif S.questID and H.SpokenHasQuestStory(S.questID) and sp.PlayStory then
        pcall(sp.PlayStory, sp, "quest", S.questID)
    end
    Layout.UpdateSpokenBar()
end

function Layout.ShouldShowSpokenBar()
    if not DUI:Setting("showSpokenBar") then return false end
    if S.mode == "preview" then return true end
    local sp = H.GetSpoken()
    if not sp then return false end
    if H.SpokenNowPlaying() then return true end
    if sp.GetQueueSize then
        local ok, qn = pcall(sp.GetQueueSize, sp)
        if ok and type(qn) == "number" and qn > 0 then return true end
    end
    if S.questID and H.SpokenHasQuestStory(S.questID) then return true end
    return false
end

local function anchorSpokenStatus()
    if not UI.spStatus then return end
    UI.spStatus:ClearAllPoints()
    UI.spStatus:SetPoint("LEFT", UI.spMute, "RIGHT", 6, 0)
    if UI.spHeldBadge and UI.spHeldBadge:IsShown() then
        UI.spStatus:SetPoint("RIGHT", UI.spHeldBadge, "LEFT", -4, 0)
    elseif UI.spQueueBadge and UI.spQueueBadge:IsShown() then
        UI.spStatus:SetPoint("RIGHT", UI.spQueueBadge, "LEFT", -4, 0)
    else
        UI.spStatus:SetPoint("RIGHT", UI.spokenBar, "RIGHT", -6, 2)
    end
end

function Layout.UpdateSpokenBar()
    if not UI.spokenBar then return end
    local show = Layout.ShouldShowSpokenBar()
    local wasShown = UI.spokenBar:IsShown()
    UI.spokenBar:SetShown(show)
    if show ~= wasShown and UI.frame and UI.frame:IsShown() then
        Layout.UpdateLayoutAnchors()
    end
    if not show then return end

    local padX = S.padX or CONST.PAD_X
    local fallbackTrackW = math.max(10, (S.panelW or CONST.PANEL_W) - padX * 2 - 8)
    local trackW = math.max(10, (UI.spTrack:GetWidth() or fallbackTrackW))
    if S.mode == "preview" then
        UI.spPlay.label:SetText(S.previewPlaying and "||" or ">")
        UI.spMute.label:SetText("Vol")
        UI.spStatus:SetText(S.previewPlaying and "Spoken Voiceover  ·  Archmage Verath  [R]" or "Voiceover Paused  [R]")
        UI.spFill:SetWidth(math.max(2, trackW * H.Clamp(S.previewProgress, 0, 1)))
        Layout.ConfigurePill(UI.spQueueBadge, "+2", "neutral")
        UI.spHeldBadge:Hide()
        anchorSpokenStatus()
        return
    end

    local sp = H.GetSpoken()
    if not sp then return end
    local cur = H.SpokenNowPlaying()
    local playing = H.SpokenIsPlaying()
    local muted = sp.IsMuted and select(2, pcall(sp.IsMuted, sp)) == true
    local waiting = (sp.GetWaitingCount and select(2, pcall(sp.GetWaitingCount, sp))) or 0
    local cap = H.SpokenCaption()

    local canPrev = sp.CanPrevious and select(2, pcall(sp.CanPrevious, sp)) == true
    UI.spPrev:SetAlpha(canPrev and 1 or 0.40)
    UI.spPlay.label:SetText(playing and "||" or ">")
    UI.spMute.label:SetText(muted and "Mute" or "Vol")
    UI.spMute.label:SetTextColor(muted and 0.85 or 0.92, muted and 0.42 or 0.78, muted and 0.36 or 0.48, 1)

    local heldReason = nil
    if cur and sp.GetHeldReason then
        local ok, r = pcall(sp.GetHeldReason, sp, cur)
        if ok and type(r) == "string" and r ~= "" then heldReason = r end
    end

    if cur and cur.present then
        local lbl = H.SafeStr(cur.present.label)
        local hdr = H.SafeStr(cur.present.header)
        local title = (lbl ~= "" and lbl) or (hdr ~= "" and hdr) or "Voiceover"
        UI.spStatus:SetText((playing and "Speaking: " or "Paused: ") .. title .. "  [R]")
    elseif S.questID and H.SpokenHasQuestStory(S.questID) then
        UI.spStatus:SetText("Voice Story Available  [R]")
    else
        UI.spStatus:SetText("Spoken Voiceover  [R]")
    end

    if type(waiting) == "number" and waiting > 0 then
        Layout.ConfigurePill(UI.spQueueBadge, ("+%d"):format(waiting), "neutral")
    else
        UI.spQueueBadge:Hide()
    end

    if heldReason then
        Layout.ConfigurePill(UI.spHeldBadge, heldReason, "warn")
        UI.spHeldBadge:ClearAllPoints()
        if UI.spQueueBadge:IsShown() then
            UI.spHeldBadge:SetPoint("RIGHT", UI.spQueueBadge, "LEFT", -4, 0)
        else
            UI.spHeldBadge:SetPoint("RIGHT", UI.spokenBar, "RIGHT", -6, 2)
        end
    else
        UI.spHeldBadge:Hide()
    end

    anchorSpokenStatus()

    local prog = (cap and type(cap.progress) == "number") and H.Clamp(cap.progress, 0, 1) or 0
    UI.spFill:SetWidth(math.max(1, trackW * prog))
end

function Layout.IsDialogueClip(clip)
    if type(clip) ~= "table" then return false end
    local sk = clip.source and clip.source.key
    if sk ~= "quests" and sk ~= "gossip" and sk ~= "readables" then
        return false
    end
    if clip.event == "NPCChatter" then
        return false
    end
    return true
end

function Layout.IsSkippedIntermediateClip(clip)
    local skipped = S.carry and S.carry.skippedPages
    if not (clip and skipped and #skipped > 0) then return false end
    if S.activePage and H.ClipMatchesText(clip, S.activePage.bodyRaw) then
        return false
    end
    for _, spPage in ipairs(skipped) do
        if (spPage.questID and clip.questID == spPage.questID and spPage.questID ~= (S.activePage and S.activePage.questID))
            or H.ClipMatchesText(clip, spPage.bodyRaw) then
            return true
        end
    end
    return false
end

function Layout.UpdateCarryScroll(cap)
    if not (S.carry and UI.carryScroll and UI.carryChild) then return end
    if S.carry.manualScroll then return end
    local range = UI.carryScroll:GetVerticalScrollRange() or 0
    if range <= 1 then
        S.carry.targetScroll = nil
        return
    end
    local words = cap and cap.words
    local idx = cap and cap.activeWord
    local frac
    if type(words) == "table" and type(idx) == "number" and #words > 1 then
        frac = H.Clamp((idx - 1) / (#words - 1), 0, 1)
    elseif cap and type(cap.progress) == "number" then
        frac = H.Clamp(cap.progress, 0, 1)
    else
        return
    end
    local viewH = UI.carryScroll:GetHeight() or 80
    local totalH = UI.carryChild:GetHeight() or viewH
    S.carry.targetScroll = H.Clamp(frac * totalH - viewH * 0.42, 0, range)
end

function Layout.UpdateCarryHighlight(playing, cap)
    if not (S.carry and UI.carryText) then return end
    if S.carry.state ~= "active" then return end
    if playing and cap and cap.clip == S.carry.clip then
        if DUI:Setting("highlightSpoken") then
            local highlighted, key = H.HighlightSpokenSentence(S.carry.text, cap, "carryWmCache")
            if S.carry.lastHighlightKey ~= key then
                S.carry.lastHighlightKey = key
                UI.carryText:SetText(highlighted)
            end
        elseif S.carry.lastHighlightKey ~= nil then
            S.carry.lastHighlightKey = nil
            UI.carryText:SetText(S.carry.text)
        end
        Layout.UpdateCarryScroll(cap)
    elseif S.carry.lastHighlightKey ~= nil then
        S.carry.lastHighlightKey = nil
        UI.carryText:SetText(S.carry.text)
    end
end

function Layout.StartCarry(clip, text, label)
    if not UI.carryClip then return false end
    local trimmed = H.Trim(text or "")
    if trimmed == "" then
        Layout.BeginCarryCollapse(false)
        return false
    end
    S.carryWmCache = nil

    local panelW = S.panelW or CONST.PANEL_W
    local padX = S.padX or CONST.PAD_X
    local bannerW = math.max(120, panelW - padX * 2)
    local textW = math.max(80, bannerW - 18)

    local cleanLabel = H.Trim(label or "")
    local tagStr = cleanLabel ~= "" and ("STILL SPEAKING  ·  " .. cleanLabel) or "STILL SPEAKING"
    UI.carryTag:SetText(tagStr)

    UI.carryChild:SetWidth(textW)
    UI.carryText:SetWidth(textW)
    UI.carryText:SetText(trimmed)
    local textH = math.ceil(UI.carryText:GetStringHeight() or 18)
    UI.carryChild:SetHeight(math.max(18, textH))

    local fullH = math.max(42, math.min(textH + 28, 132))
    UI.carryInner:SetHeight(fullH)
    UI.carryClip:SetHeight(fullH)
    UI.carryClip:SetAlpha(1)
    UI.carryClip:Show()
    UI.carryScroll:SetVerticalScroll(0)
    UI.carryScroll:UpdateScrollChildRect()

    S.carry = {
        clip = clip,
        text = trimmed,
        label = cleanLabel,
        state = "active",
        fullH = fullH,
        curH = fullH,
        startH = fullH,
        elapsed = 0,
        duration = 0.38,
        lastHighlightKey = nil,
        manualScroll = false,
        targetScroll = nil,
        skippedPages = nil,
    }
    Layout.UpdateCarryHighlight(H.SpokenIsPlaying(), H.SpokenCaption())
    return true
end

function Layout.BeginCarryCollapse(instant)
    if not S.carry then return end
    if instant then
        Layout.ClearCarry(true)
        return
    end
    if S.carry.state == "collapsing" then return end
    local startH = S.carry.curH or S.carry.fullH or (UI.carryClip and UI.carryClip:GetHeight()) or 0
    if startH <= 1 then
        Layout.ClearCarry(true)
        return
    end
    S.carry.state = "collapsing"
    S.carry.elapsed = 0
    S.carry.duration = 0.38
    S.carry.startH = startH
    S.carry.targetScroll = nil
end

function Layout.StepCarryAnimation(dt)
    local c = S.carry
    if not c then return end
    if c.state == "active" then
        if c.targetScroll ~= nil and not c.manualScroll and UI.carryScroll then
            local cur = UI.carryScroll:GetVerticalScroll() or 0
            local diff = c.targetScroll - cur
            if math.abs(diff) > 0.3 then
                local range = UI.carryScroll:GetVerticalScrollRange() or 0
                local nextS = H.Clamp(cur + diff * math.min(1, dt * 8.5), 0, range)
                UI.carryScroll:SetVerticalScroll(nextS)
            end
        end
        return
    end
    if c.state == "collapsing" then
        c.elapsed = c.elapsed + dt
        local t = H.Clamp(c.elapsed / (c.duration or 0.38), 0, 1)
        if t >= 1 then
            Layout.ClearCarry(true)
            return
        end
        local eased = t * t * (3 - 2 * t)
        local curH = math.max(0.5, (c.startH or 0) * (1 - eased))
        c.curH = curH
        if UI.carryClip then
            UI.carryClip:SetHeight(curH)
            local alpha = 1
            if t > 0.62 then
                alpha = H.Clamp(1 - (t - 0.62) / 0.38, 0, 1)
            end
            UI.carryClip:SetAlpha(alpha)
        end
        Layout.UpdateLayoutAnchors()
    end
end

function Layout.ClearCarry(relayout)
    S.carry = nil
    S.carryWmCache = nil
    if UI.carryClip then
        UI.carryClip:SetAlpha(1)
        UI.carryClip:SetHeight(1)
        UI.carryClip:Hide()
    end
    if UI.carryText then
        UI.carryText:SetText("")
    end
    if UI.carryScroll then
        UI.carryScroll:SetVerticalScroll(0)
    end
    if relayout and UI.frame and UI.frame:IsShown() then
        Layout.UpdateLayoutAnchors()
    end
end

function Layout.TickSpokenAndPortrait(dt)
    if not (UI.frame and UI.frame:IsShown()) then return end

    if S.mode == "preview" and S.previewPlaying then
        S.previewProgress = S.previewProgress + dt * 0.08
        if S.previewProgress > 1 then S.previewProgress = 0 end
    end

    local playing = H.SpokenIsPlaying()
    if UI.portraitModel:IsShown() then
        if playing then
            if not S.spokenPlaying then
                S.spokenPlaying = true
                S.lipSyncTimer = 0
                UI.portraitModel:SetAnimation(60)
            else
                S.lipSyncTimer = S.lipSyncTimer + dt
                if S.lipSyncTimer >= CONST.LIPSYNC_PERIOD then
                    S.lipSyncTimer = 0
                    UI.portraitModel:SetAnimation(60)
                end
            end
        elseif S.spokenPlaying then
            S.spokenPlaying = false
            S.lipSyncTimer = 0
            UI.portraitModel:SetAnimation(0)
        end
    else
        S.spokenPlaying = playing
    end

    -- Subtle warm speaking rim glow around portrait
    if UI.portraitSpeakGlow then
        if playing and DUI:Setting("showPortrait") then
            local a = 0.10 + 0.08 * math.sin(GetTime() * 5.0)
            UI.portraitSpeakGlow:SetColorTexture(0.95, 0.74, 0.32, a)
            UI.portraitSpeakGlow:Show()
        else
            UI.portraitSpeakGlow:Hide()
        end
    end

    if UI.spokenBar:IsShown() then
        Layout.UpdateSpokenBar()
    end

    local cap = (S.mode ~= "preview") and H.SpokenCaption() or nil
    local cur = (S.mode ~= "preview") and H.SpokenNowPlaying() or nil
    local paused = (S.mode ~= "preview") and H.SpokenPaused() or false

    if S.activePage and not S.activePage.clip and Layout.IsDialogueClip(cur)
        and (not S.carry or S.carry.clip ~= cur)
        and not Layout.IsSkippedIntermediateClip(cur) then
        S.activePage.clip = cur
    end

    if S.carry and S.carry.state == "active" then
        if cur ~= S.carry.clip
            or (not paused and cap and cap.clip == S.carry.clip and not cap.speaking and (cap.progress or 0) >= 0.999) then
            Layout.BeginCarryCollapse(false)
        else
            Layout.UpdateCarryHighlight(playing, cap)
        end
    end

    -- Live spoken phrase highlight in body text (kept unhighlighted while carry banner owns narration)
    if DUI:Setting("highlightSpoken") and S.bodyRaw and S.bodyRaw ~= "" then
        if S.mode == "preview" then
            local idx = S.previewPlaying and (S.previewProgress < 0.5 and 1 or 2) or 0
            if S.lastHighlightKey ~= idx then
                S.lastHighlightKey = idx
                if idx == 1 then
                    UI.bodyText:SetText("|cffffdf80The embers of the Great Forge have dimmed for the first time in three centuries, traveler.|r\n\nVenture beneath the Hall of Arms, recover the Runed Bellows Core from the Dark Iron saboteurs, and return before the anvils grow cold.")
                elseif idx == 2 then
                    UI.bodyText:SetText("The embers of the Great Forge have dimmed for the first time in three centuries, traveler.\n\n|cffffdf80Venture beneath the Hall of Arms, recover the Runed Bellows Core from the Dark Iron saboteurs, and return before the anvils grow cold.|r")
                else
                    UI.bodyText:SetText(S.bodyRaw)
                end
            end
        else
            local trimmed = H.Trim(S.bodyRaw)
            if S.carry then
                if S.lastHighlightKey ~= nil then
                    S.lastHighlightKey = nil
                    UI.bodyText:SetText(trimmed)
                end
            elseif playing and cap and not Layout.IsSkippedIntermediateClip(cap.clip) then
                local highlighted, key = H.HighlightSpokenSentence(trimmed, cap, "wmCache")
                if S.lastHighlightKey ~= key then
                    S.lastHighlightKey = key
                    UI.bodyText:SetText(highlighted)
                end
            elseif S.lastHighlightKey ~= nil then
                S.lastHighlightKey = nil
                UI.bodyText:SetText(trimmed)
            end
        end
    end
end

function Layout.RegisterSpokenCallbacks()
    if S.spokenHooked then return end
    local sp = H.GetSpoken()
    if not (sp and type(sp.RegisterCallback) == "function") then return end
    S.spokenHooked = true
    local function onSpokenEvent(ev, clipArg)
        if not (UI.frame and UI.frame:IsShown()) then return end
        Layout.UpdateSpokenBar()
        if ev == "CLIP_STARTED" and clipArg and S.activePage and not S.activePage.clip
            and Layout.IsDialogueClip(clipArg)
            and (not S.carry or S.carry.clip ~= clipArg)
            and not Layout.IsSkippedIntermediateClip(clipArg) then
            S.activePage.clip = clipArg
        end
        if S.carry and S.carry.state == "active" then
            if ev == "QUEUE_EMPTY" then
                Layout.BeginCarryCollapse(false)
            elseif ev == "CLIP_STOPPED" and (not clipArg or clipArg == S.carry.clip) then
                Layout.BeginCarryCollapse(false)
            elseif ev == "CLIP_STARTED" and clipArg and clipArg ~= S.carry.clip then
                Layout.BeginCarryCollapse(false)
            end
        end
    end
    for _, ev in ipairs({ "AUDIO_CHANGED", "CLIP_STARTED", "CLIP_STOPPED", "QUEUE_EMPTY" }) do
        local ok, handle = pcall(sp.RegisterCallback, sp, ev, function(clipArg)
            onSpokenEvent(ev, clipArg)
        end)
        if ok and handle then S.spokenHandles[#S.spokenHandles + 1] = handle end
    end
end

-- ---------------------------------------------------------------------------
-- Scrollbar & Dynamic Vertical Frame Sizing
-- ---------------------------------------------------------------------------
function Layout.UpdateScrollbar()
    local scroll = UI.scroll
    if not scroll then return end
    local range = scroll:GetVerticalScrollRange() or 0
    if range <= 1 then
        UI.sbTrack:Hide()
        return
    end
    UI.sbTrack:Show()
    local viewH = math.max(1, scroll:GetHeight() or 200)
    local totalH = viewH + range
    local trackH = math.max(24, UI.sbTrack:GetHeight() or viewH)
    local thumbH = H.Clamp(math.floor(trackH * (viewH / totalH)), 24, trackH)
    UI.sbThumb:SetHeight(thumbH)
    local frac = H.Clamp((scroll:GetVerticalScroll() or 0) / range, 0, 1)
    local offset = math.floor(frac * (trackH - thumbH))
    UI.sbThumb:ClearAllPoints()
    UI.sbThumb:SetPoint("TOP", UI.sbTrack, "TOP", 0, -offset)
end

function Layout.UpdateLayoutAnchors(contentH)
    if not UI.frame then return end
    local padX = S.padX or CONST.PAD_X
    local topY = 18 + CONST.HEADER_H + 10
    if UI.spokenBar:IsShown() then
        UI.spokenBar:ClearAllPoints()
        UI.spokenBar:SetPoint("TOPLEFT", UI.frame, "TOPLEFT", padX, -topY)
        UI.spokenBar:SetPoint("TOPRIGHT", UI.frame, "TOPRIGHT", -padX, -topY)
        topY = topY + CONST.SPOKEN_H + 8
    end
    if UI.confirmBar:IsShown() then
        local cfH = UI.cfEdit:IsShown() and 100 or 74
        UI.confirmBar:SetHeight(cfH)
        UI.confirmBar:ClearAllPoints()
        UI.confirmBar:SetPoint("TOPLEFT", UI.frame, "TOPLEFT", padX, -topY)
        UI.confirmBar:SetPoint("TOPRIGHT", UI.frame, "TOPRIGHT", -padX, -topY)
        topY = topY + cfH + 8
    end
    if UI.carryClip and UI.carryClip:IsShown() then
        UI.carryClip:ClearAllPoints()
        UI.carryClip:SetPoint("TOPLEFT", UI.frame, "TOPLEFT", padX, -topY)
        UI.carryClip:SetPoint("TOPRIGHT", UI.frame, "TOPRIGHT", -padX, -topY)
        local carryH = UI.carryClip:GetHeight() or 0
        local gap = 8
        if S.carry and S.carry.state == "collapsing" and (S.carry.startH or 0) > 0 then
            gap = 8 * H.Clamp(carryH / S.carry.startH, 0, 1)
        end
        topY = topY + carryH + gap
    end

    local bottomReserve = CONST.FOOTER_H + 16
    local measuredContent = contentH or UI.content:GetHeight() or 180
    local minH, maxH
    if S.docked and S.dockMaxH and S.dockMaxH > 0 then
        maxH = S.dockMaxH
        minH = (S.dockDefaultH and S.dockDefaultH > 0) and math.min(S.dockDefaultH, maxH) or math.min(360, maxH)
    else
        local screenCap = math.max(CONST.MIN_H, math.floor(((UIParent:GetHeight() or 900) / (UI.frame:GetScale() or 1)) - 120))
        maxH = math.min(CONST.MAX_H, screenCap)
        minH = CONST.MIN_H
    end
    local idealH = topY + measuredContent + bottomReserve + 14
    local finalH = H.Clamp(math.ceil(idealH), minH, maxH)
    UI.frame:SetHeight(finalH)

    UI.scroll:ClearAllPoints()
    UI.scroll:SetPoint("TOPLEFT", UI.frame, "TOPLEFT", padX, -topY)
    UI.scroll:SetPoint("BOTTOMRIGHT", UI.frame, "BOTTOMRIGHT", -(padX + CONST.SCROLLBAR_W + 4), bottomReserve)

    UI.sbTrack:ClearAllPoints()
    UI.sbTrack:SetPoint("TOPRIGHT", UI.frame, "TOPRIGHT", -padX + 2, -topY)
    UI.sbTrack:SetPoint("BOTTOMRIGHT", UI.frame, "BOTTOMRIGHT", -padX + 2, bottomReserve)

    UI.scroll:UpdateScrollChildRect()
    Layout.UpdateScrollbar()
end

-- ---------------------------------------------------------------------------
-- Content Section Reset & Rendering
-- ---------------------------------------------------------------------------
function Layout.HideDynamicSections()
    UI.historyText:Hide()
    UI.historyDiv:Hide()
    UI.objHeader:Hide()
    UI.objText:Hide()
    UI.reqHeader:Hide()
    UI.choiceHeader:Hide()
    UI.choiceHint:Hide()
    UI.rewardHeader:Hide()
    UI.currencyRow:Hide()
    for _, r in ipairs(UI.optionPool) do r:Hide() end
    for _, c in ipairs(UI.choiceCards) do c:Hide(); Layout.SetCardSelected(c, false) end
    for _, c in ipairs(UI.rewardCards) do c:Hide() end
    for _, c in ipairs(UI.reqCards) do c:Hide() end
    for _, p in ipairs(UI.pills) do p:Hide() end
    for _, p in ipairs(UI.metaPills) do p:Hide() end
end

function Layout.RenderMetaPills(tags)
    local x = 0
    for i, tag in ipairs(tags or {}) do
        local pill = UI.metaPills[i]
        if not pill then
            pill = Layout.CreatePill(UI.metaRow)
            UI.metaPills[i] = pill
        end
        Layout.ConfigurePill(pill, tag.text, tag.kind)
        pill:ClearAllPoints()
        pill:SetPoint("LEFT", UI.metaRow, "LEFT", x, 0)
        x = x + pill:GetWidth() + 5
    end
end

function Layout.SelectChoice(idx)
    if not idx or idx < 1 or idx > S.numChoices then return end
    S.selectedChoice = idx
    for i = 1, S.numChoices do
        local card = UI.choiceCards[i]
        if card then Layout.SetCardSelected(card, i == idx) end
    end
    if UI.choiceHint:IsShown() then
        UI.choiceHint:SetText(("Selected [%d]  ·  Tab to cycle"):format(idx))
        UI.choiceHint:SetTextColor(0.45, 0.94, 0.56, 0.95)
    end
    Layout.UpdateFooter()
end

function Layout.PulseChoices()
    S.pulseRemaining = 0.75
    UI.choiceHint:SetText("Choose a reward first  [1-" .. tostring(S.numChoices) .. " / Tab]")
    UI.choiceHint:SetTextColor(1.0, 0.74, 0.30, 1)
    UI.choiceHint:Show()
end

function Layout.StepChoicePulse()
    local alpha = S.pulseRemaining > 0 and (0.28 * math.abs(math.sin(S.pulseRemaining * 14))) or 0
    for i = 1, S.numChoices do
        local card = UI.choiceCards[i]
        if card and card.pulseFill then
            if alpha > 0.01 then
                card.pulseFill:SetColorTexture(1.0, 0.80, 0.28, alpha)
                card.pulseFill:Show()
            else
                card.pulseFill:Hide()
            end
        end
    end
end

-- Builds Smart Reward Grid (choices, guaranteed rewards, XP/Money/Honor/Title/Currencies).
function Layout.CollectQuestRewards(isComplete, isDetail)
    S.choices = {}
    S.rewards = {}
    S.numChoices = 0
    S.selectedChoice = nil

    local rawChoices = (_G.GetNumQuestChoices and H.SafeNum(_G.GetNumQuestChoices())) or 0
    local singleChoiceAsGuaranteed = (rawChoices == 1)
    local bestSellIdx, bestSellVal = nil, 0

    for i = 1, rawChoices do
        local name, texture, numItems, quality, isUsable, itemID = _G.GetQuestItemInfo("choice", i)
        name = H.SafeStr(name)
        local link = _G.GetQuestItemLink and _G.GetQuestItemLink("choice", i)
        local _, _, linkQuality, _, _, _, _, _, _, _, sellPrice = H.GetItemInfoSafe(link or itemID)
        quality = H.SafeNum(quality) or H.SafeNum(linkQuality) or 1
        numItems = H.SafeNum(numItems) or 1
        sellPrice = (H.SafeNum(sellPrice) or 0) * math.max(1, numItems)
        local upgrade = H.ComputeUpgradeDelta(link, isUsable)
        local entry = {
            name = name ~= "" and name or "Loading item...",
            texture = texture or CONST.ICON_SCROLL,
            count = numItems,
            quality = quality,
            isUsable = isUsable,
            itemID = itemID,
            link = link,
            rewardType = "choice",
            index = i,
            sellPrice = sellPrice,
            upgradeDelta = upgrade,
        }
        if singleChoiceAsGuaranteed then
            S.rewards[#S.rewards + 1] = entry
        else
            S.choices[#S.choices + 1] = entry
            if sellPrice > bestSellVal then
                bestSellVal = sellPrice
                bestSellIdx = #S.choices
            end
        end
    end
    S.numChoices = #S.choices
    if bestSellIdx and S.numChoices > 1 and DUI:Setting("markBestSell") and bestSellVal > 0 then
        S.choices[bestSellIdx].isBestSell = true
    end

    local numRewards = (_G.GetNumQuestRewards and H.SafeNum(_G.GetNumQuestRewards())) or 0
    for i = 1, numRewards do
        local name, texture, numItems, quality, isUsable, itemID = _G.GetQuestItemInfo("reward", i)
        name = H.SafeStr(name)
        local link = _G.GetQuestItemLink and _G.GetQuestItemLink("reward", i)
        local _, _, linkQuality, _, _, _, _, _, _, _, sellPrice = H.GetItemInfoSafe(link or itemID)
        quality = H.SafeNum(quality) or H.SafeNum(linkQuality) or 1
        numItems = H.SafeNum(numItems) or 1
        S.rewards[#S.rewards + 1] = {
            name = name ~= "" and name or "Loading item...",
            texture = texture or CONST.ICON_SCROLL,
            count = numItems,
            quality = quality,
            isUsable = isUsable,
            itemID = itemID,
            link = link,
            rewardType = "reward",
            index = i,
            sellPrice = (H.SafeNum(sellPrice) or 0) * math.max(1, numItems),
            upgradeDelta = H.ComputeUpgradeDelta(link, isUsable),
        }
    end

    -- Reward spells (if any)
    if _G.GetNumRewardSpells then
        local numSpells = H.SafeNum(_G.GetNumRewardSpells()) or 0
        for i = 1, numSpells do
            local ok, tex, sName, _, _, _, _, _, spellID = pcall(_G.GetRewardSpell, i)
            if ok and sName and not H.IsSecret(sName) and sName ~= "" then
                S.rewards[#S.rewards + 1] = {
                    name = sName,
                    texture = tex or CONST.ICON_SCROLL,
                    count = 1,
                    quality = 3,
                    isSpell = true,
                    spellID = spellID,
                    rewardType = "spell",
                    index = i,
                }
            end
        end
    end

    -- Pills: XP, Money, Honor, Title, Currencies
    local pills = {}
    local xp = _G.GetRewardXP and H.SafeNum(_G.GetRewardXP()) or 0
    if xp > 0 then
        pills[#pills + 1] = { text = ("+%d XP"):format(xp), kind = "daily" }
    end
    local money = _G.GetRewardMoney and H.SafeNum(_G.GetRewardMoney()) or 0
    if money > 0 then
        pills[#pills + 1] = { text = H.FormatCopper(money), kind = "sell" }
    end
    local honor = _G.GetRewardHonor and H.SafeNum(_G.GetRewardHonor()) or 0
    if honor > 0 then
        pills[#pills + 1] = { text = ("+%d Honor"):format(honor), kind = "accent" }
    end
    local title = _G.GetRewardTitle and H.SafeStr(_G.GetRewardTitle()) or ""
    if title ~= "" then
        pills[#pills + 1] = { text = "Title: " .. title, kind = "accent" }
    end
    local numCurr = (_G.GetNumRewardCurrencies and H.SafeNum(_G.GetNumRewardCurrencies())) or 0
    for i = 1, numCurr do
        local ok, cName, cTex, cCount = pcall(_G.GetQuestCurrencyInfo, "reward", i)
        if ok and cName and not H.IsSecret(cName) then
            local prefix = cTex and ("|T%s:12:12|t "):format(tostring(cTex)) or ""
            pills[#pills + 1] = { text = ("%s%d %s"):format(prefix, H.SafeNum(cCount) or 1, cName), kind = "neutral" }
        end
    end
    S.rewardPills = pills
    S._choiceSingleAuto = singleChoiceAsGuaranteed
    S._isCompleteRewards = isComplete
    S._isDetailRewards = isDetail
end

function Layout.CollectRequiredItems()
    S.required = {}
    local count = (_G.GetNumQuestItems and H.SafeNum(_G.GetNumQuestItems())) or 0
    for i = 1, count do
        local hidden = _G.IsQuestItemHidden and _G.IsQuestItemHidden(i)
        if not hidden or hidden == 0 then
            local name, texture, needed, quality, isUsable, itemID = _G.GetQuestItemInfo("required", i)
            name = H.SafeStr(name)
            needed = H.SafeNum(needed) or 1
            local owned = H.GetItemCountSafe(itemID, name)
            S.required[#S.required + 1] = {
                name = name ~= "" and name or "Required Item",
                texture = texture or CONST.ICON_SCROLL,
                count = needed,
                owned = owned,
                quality = H.SafeNum(quality) or 1,
                isUsable = isUsable,
                itemID = itemID,
                rewardType = "required",
                index = i,
            }
        end
    end
    local reqMoney = _G.GetQuestMoneyToGet and H.SafeNum(_G.GetQuestMoneyToGet()) or 0
    S.requiredMoney = reqMoney
end

function Layout.RenderCardGrid(pool, items, startY, selectable)
    local contentW = UI.content:GetWidth()
    local gap = 8
    local cols = (#items == 1 or contentW < 340) and 1 or 2
    local cardW = (cols == 1) and contentW or math.floor((contentW - gap) / 2)
    local y = startY

    for i, data in ipairs(items) do
        local card = Layout.AcquireItemCard(pool, i)
        card:SetWidth(cardW)
        card._data = data
        card._selectable = selectable == true
        card._choiceIndex = selectable and i or nil

        local col = (i - 1) % cols
        local row = math.floor((i - 1) / cols)
        local cx = col * (cardW + gap)
        local cy = y + row * (52 + 6)
        card:ClearAllPoints()
        card:SetPoint("TOPLEFT", UI.content, "TOPLEFT", cx, -cy)

        card.icon:SetTexture(data.texture)
        if data.owned ~= nil then
            local ok = data.owned >= (data.count or 1)
            card.count:SetText(("%d/%d"):format(data.owned, data.count or 1))
            card.count:SetTextColor(ok and 0.35 or 1.0, ok and 0.96 or 0.42, ok and 0.48 or 0.38, 1)
            card.count:Show()
        elseif data.count and data.count > 1 then
            card.count:SetText(tostring(data.count))
            card.count:SetTextColor(1, 1, 1, 1)
            card.count:Show()
        else
            card.count:Hide()
        end

        local r, g, b = H.QualityColor(data.quality)
        card.name:SetText(data.name)
        card.name:SetTextColor(r, g, b, 1)

        card.name:ClearAllPoints()
        card.name:SetPoint("TOPLEFT", card.iconHost, "TOPRIGHT", 8, 1)
        if selectable and DUI:Setting("keyNumbers") and i <= 9 then
            card.keycap.text:SetText(tostring(i))
            card.keycap:Show()
            card.name:SetPoint("TOPRIGHT", card, "TOPRIGHT", -24, -5)
        else
            card.keycap:Hide()
            card.name:SetPoint("TOPRIGHT", card, "TOPRIGHT", -6, -5)
        end

        -- Badges: +X ilvl upgrade (green) and Best Sell (gold)
        card.badge1:Hide()
        card.badge2:Hide()
        local bSlot = 1
        if data.owned ~= nil then
            local met = data.owned >= (data.count or 1)
            Layout.ConfigurePill(card.badge1, met and "Ready" or ("Need %d"):format(math.max(0, (data.count or 1) - data.owned)), met and "upgrade" or "warn")
            bSlot = 2
        end
        if data.upgradeDelta and data.upgradeDelta > 0 then
            local p = (bSlot == 1) and card.badge1 or card.badge2
            Layout.ConfigurePill(p, ("+%d ilvl"):format(data.upgradeDelta), "upgrade")
            bSlot = bSlot + 1
        end
        if data.isBestSell and bSlot <= 2 then
            local p = (bSlot == 1) and card.badge1 or card.badge2
            local priceTxt = H.FormatCompactCopper(data.sellPrice)
            Layout.ConfigurePill(p, priceTxt ~= "" and ("Best " .. priceTxt) or "Best Sell", "sell")
        end

        Layout.SetCardSelected(card, selectable and S.selectedChoice == i)
        card:Show()
    end

    local totalRows = math.ceil(#items / cols)
    return y + totalRows * 52 + math.max(0, totalRows - 1) * 6
end

function Layout.ReflowContent(opts)
    local content = UI.content
    local contentW = Layout.ContentWidth()
    content:SetWidth(contentW)
    Layout.HideDynamicSections()

    local y = 2

    -- 1. Chained Gossip History (if same NPC chained gossip, suppressed while carry banner displays it)
    if S.mode == "gossip" and S.historyText and S.historyText ~= "" and not S.carry then
        UI.historyText:ClearAllPoints()
        UI.historyText:SetPoint("TOPLEFT", content, "TOPLEFT", 0, -y)
        UI.historyText:SetWidth(contentW)
        UI.historyText:SetText(S.historyText)
        UI.historyText:Show()
        y = y + math.ceil(UI.historyText:GetStringHeight() or 18) + 8

        UI.historyDiv:ClearAllPoints()
        UI.historyDiv:SetPoint("TOPLEFT", content, "TOPLEFT", 0, -y)
        if ns.DarkSkin and ns.DarkSkin.SizeDivider then
            ns.DarkSkin:SizeDivider(UI.historyDiv, contentW)
        else
            UI.historyDiv:SetWidth(contentW)
        end
        UI.historyDiv:Show()
        y = y + 10
    end

    -- 2. Main Body Text
    S.lastHighlightKey = nil
    local bodyStr = H.Trim(S.bodyRaw or "")
    if bodyStr ~= "" then
        UI.bodyText:ClearAllPoints()
        UI.bodyText:SetPoint("TOPLEFT", content, "TOPLEFT", 0, -y)
        UI.bodyText:SetWidth(contentW)
        UI.bodyText:SetText(bodyStr)
        UI.bodyText:Show()
        y = y + math.ceil(UI.bodyText:GetStringHeight() or 20) + 14
    else
        UI.bodyText:Hide()
    end

    -- 3. Objectives Section (Quest Detail / Preview)
    if opts and opts.objective and opts.objective ~= "" then
        UI.objHeader:ClearAllPoints()
        UI.objHeader:SetPoint("TOPLEFT", content, "TOPLEFT", 0, -y)
        UI.objHeader:SetText("OBJECTIVES")
        UI.objHeader:Show()
        y = y + 18

        UI.objText:ClearAllPoints()
        UI.objText:SetPoint("TOPLEFT", content, "TOPLEFT", 0, -y)
        UI.objText:SetWidth(contentW)
        UI.objText:SetText(opts.objective)
        UI.objText:Show()
        y = y + math.ceil(UI.objText:GetStringHeight() or 18) + 14
    end

    -- 4. Gossip / Quest Greeting Options
    if (S.mode == "gossip" or S.mode == "greeting") and #S.options > 0 then
        local showNums = DUI:Setting("keyNumbers") == true
        for i, opt in ipairs(S.options) do
            local row = Layout.AcquireOptionRow(i)
            row._optIndex = i
            row:SetWidth(contentW)
            row:ClearAllPoints()
            row:SetPoint("TOPLEFT", content, "TOPLEFT", 0, -y)

            if showNums and i <= 9 then
                row.keycap.text:SetText(tostring(i))
                row.keycap:Show()
                row.icon:ClearAllPoints()
                row.icon:SetPoint("LEFT", row.keycap, "RIGHT", 7, 0)
            else
                row.keycap:Hide()
                row.icon:ClearAllPoints()
                row.icon:SetPoint("LEFT", row, "LEFT", 8, 0)
            end

            row.icon:SetTexture(opt.icon or CONST.ICON_GOSSIP)
            local rightPad = 10
            if opt.badge then
                Layout.ConfigurePill(row.badge, opt.badge, opt.badgeKind or "neutral")
                rightPad = row.badge:GetWidth() + 16
            else
                row.badge:Hide()
            end

            local leftPad = (showNums and i <= 9) and 56 or 32
            row.label:ClearAllPoints()
            row.label:SetPoint("LEFT", row.icon, "RIGHT", 8, 0)
            row.label:SetPoint("RIGHT", row, "RIGHT", -rightPad, 0)
            row.label:SetWidth(math.max(80, contentW - leftPad - rightPad))
            row.label:SetText(opt.label)

            if opt.priority == 1 then
                row.label:SetTextColor(1.0, 0.88, 0.42, 1)
                row.accent:SetColorTexture(1.0, 0.80, 0.28, 0.92)
            elseif opt.priority == 2 then
                row.label:SetTextColor(0.98, 0.92, 0.72, 1)
                row.accent:SetColorTexture(0.92, 0.70, 0.32, 0.82)
            elseif opt.priority == 3 then
                row.label:SetTextColor(0.72, 0.70, 0.66, 0.92)
                row.accent:SetColorTexture(0.54, 0.52, 0.48, 0.65)
            else
                row.label:SetTextColor(0.92, 0.89, 0.82, 1)
                row.accent:SetColorTexture(0.68, 0.52, 0.28, 0.55)
            end

            local textH = math.ceil(row.label:GetStringHeight() or 16)
            local rowH = math.max(30, textH + 12)
            row:SetHeight(rowH)
            row:Show()
            y = y + rowH + 5
        end
        y = y + 4
    end

    -- 5. Required Items (Quest Progress)
    if S.mode == "progress" and (#S.required > 0 or (S.requiredMoney and S.requiredMoney > 0)) then
        UI.reqHeader:ClearAllPoints()
        UI.reqHeader:SetPoint("TOPLEFT", content, "TOPLEFT", 0, -y)
        UI.reqHeader:Show()
        y = y + 20
        if #S.required > 0 then
            y = Layout.RenderCardGrid(UI.reqCards, S.required, y, false) + 10
        end
        if S.requiredMoney and S.requiredMoney > 0 then
            local pill = UI.pills[1] or Layout.CreatePill(UI.currencyRow)
            UI.pills[1] = pill
            UI.currencyRow:ClearAllPoints()
            UI.currencyRow:SetPoint("TOPLEFT", content, "TOPLEFT", 0, -y)
            UI.currencyRow:SetWidth(contentW)
            local myMoney = (_G.GetMoney and H.SafeNum(_G.GetMoney())) or 0
            Layout.ConfigurePill(pill, "Required: " .. H.FormatCopper(S.requiredMoney), myMoney >= S.requiredMoney and "upgrade" or "warn")
            pill:ClearAllPoints()
            pill:SetPoint("LEFT", UI.currencyRow, "LEFT", 0, 0)
            UI.currencyRow:Show()
            y = y + 26
        end
    end

    -- 6. Choose One Rewards (Quest Detail / Complete / Preview)
    if (S.mode == "detail" or S.mode == "complete" or S.mode == "preview") and S.numChoices > 1 then
        local selectable = (S.mode == "complete" or S.mode == "preview")
        UI.choiceHeader:ClearAllPoints()
        UI.choiceHeader:SetPoint("TOPLEFT", content, "TOPLEFT", 0, -y)
        UI.choiceHeader:SetText(selectable and "CHOOSE ONE REWARD" or "YOU WILL BE ABLE TO CHOOSE ONE")
        UI.choiceHeader:Show()

        if selectable then
            UI.choiceHint:ClearAllPoints()
            UI.choiceHint:SetPoint("TOPRIGHT", content, "TOPRIGHT", 0, -y)
            if S.selectedChoice then
                UI.choiceHint:SetText(("Selected [%d]  ·  Tab to cycle"):format(S.selectedChoice))
                UI.choiceHint:SetTextColor(0.45, 0.94, 0.56, 0.95)
            else
                UI.choiceHint:SetText(("[1-%d / Tab]"):format(S.numChoices))
                UI.choiceHint:SetTextColor(0.84, 0.72, 0.44, 0.92)
            end
            UI.choiceHint:Show()
        end
        y = y + 20
        y = Layout.RenderCardGrid(UI.choiceCards, S.choices, y, selectable) + 12
    end

    -- 7. Guaranteed Rewards + XP / Money / Honor / Title / Currency Pills
    local hasGuaranteed = (S.mode == "detail" or S.mode == "complete" or S.mode == "preview")
        and (#S.rewards > 0 or (S.rewardPills and #S.rewardPills > 0))
    if hasGuaranteed then
        UI.rewardHeader:ClearAllPoints()
        UI.rewardHeader:SetPoint("TOPLEFT", content, "TOPLEFT", 0, -y)
        UI.rewardHeader:Show()
        y = y + 20

        if #S.rewards > 0 then
            y = Layout.RenderCardGrid(UI.rewardCards, S.rewards, y, false) + 8
        end

        if S.rewardPills and #S.rewardPills > 0 then
            UI.currencyRow:ClearAllPoints()
            UI.currencyRow:SetPoint("TOPLEFT", content, "TOPLEFT", 0, -y)
            UI.currencyRow:SetWidth(contentW)
            local px, py = 0, 0
            for i, pInfo in ipairs(S.rewardPills) do
                local pill = UI.pills[i]
                if not pill then
                    pill = Layout.CreatePill(UI.currencyRow)
                    UI.pills[i] = pill
                end
                Layout.ConfigurePill(pill, pInfo.text, pInfo.kind)
                if px > 0 and px + pill:GetWidth() > contentW then
                    px = 0
                    py = py + 20
                end
                pill:ClearAllPoints()
                pill:SetPoint("TOPLEFT", UI.currencyRow, "TOPLEFT", px, -py)
                px = px + pill:GetWidth() + 6
            end
            UI.currencyRow:SetHeight(py + 18)
            UI.currencyRow:Show()
            y = y + py + 24
        end
    end

    content:SetHeight(math.max(60, y + 6))
    UI.scroll:SetVerticalScroll(0)
    Layout.UpdateSpokenBar()
    Layout.UpdateLayoutAnchors(y + 6)
end

-- ---------------------------------------------------------------------------
-- Footer & Inline Confirmation Handling
-- ---------------------------------------------------------------------------
function Layout.UpdateFooter()
    local mode = S.mode
    local spaceHint = DUI:Setting("keySpace") and "  |cffd4af37[Space]|r" or ""
    local escHint = "  |cff9a9080[Esc]|r"
    local docked = S.docked == true
    local footerW = (S.panelW or CONST.PANEL_W) - (S.padX or CONST.PAD_X) * 2

    if mode == "book" and docked then
        UI.prevPageBtn:SetSize(68, 28)
        UI.primaryBtn:SetSize(104, 30)
        UI.secondaryBtn:SetSize(68, 30)
    else
        UI.prevPageBtn:SetSize(92, 28)
        UI.primaryBtn:SetSize(docked and 132 or 148, 30)
        UI.secondaryBtn:SetSize(docked and 96 or 108, 30)
    end

    UI.prevPageBtn:Hide()
    UI.pageLabel:Hide()
    UI.footerHint:Show()

    if mode == "detail" then
        UI.primaryBtn:Show()
        UI.primaryBtn:Enable()
        UI.primaryBtn:SetAlpha(1)
        UI.primaryBtn.label:SetText("Accept Quest" .. spaceHint)
        UI.secondaryBtn:Show()
        UI.secondaryBtn.label:SetText("Decline" .. escHint)
        UI.footerHint:SetText("R: Voice  ·  Right-Click: Close")
    elseif mode == "progress" then
        UI.primaryBtn:Show()
        local ok = S.completable == true
        if ok then UI.primaryBtn:Enable() else UI.primaryBtn:Disable() end
        UI.primaryBtn:SetAlpha(ok and 1 or 0.45)
        UI.primaryBtn.label:SetText("Continue" .. (ok and spaceHint or ""))
        UI.secondaryBtn:Show()
        UI.secondaryBtn.label:SetText("Goodbye" .. escHint)
        UI.footerHint:SetText(ok and "Ready to turn in" or "Objectives incomplete")
    elseif mode == "complete" or mode == "preview" then
        UI.primaryBtn:Show()
        UI.primaryBtn:Enable()
        local needsChoice = S.numChoices > 1 and not S.selectedChoice
        UI.primaryBtn:SetAlpha(needsChoice and 0.65 or 1)
        UI.primaryBtn.label:SetText("Complete Quest" .. spaceHint)
        UI.secondaryBtn:Show()
        UI.secondaryBtn.label:SetText((mode == "preview" and "Close" or "Goodbye") .. escHint)
        UI.footerHint:SetText(needsChoice and "Pick a reward [1-" .. S.numChoices .. " / Tab]" or "R: Voice  ·  Right-Click: Close")
    elseif mode == "book" then
        local page = (_G.ItemTextGetPage and H.SafeNum(_G.ItemTextGetPage())) or 1
        local hasNext = (_G.ItemTextHasNextPage and _G.ItemTextHasNextPage()) and true or false
        UI.footerHint:Hide()
        UI.prevPageBtn:SetShown(page > 1)
        UI.pageLabel:SetText(("Page %d"):format(page))
        UI.pageLabel:ClearAllPoints()
        if docked then
            UI.pageLabel:SetPoint("LEFT", UI.prevPageBtn, "RIGHT", 6, 0)
        else
            UI.pageLabel:SetPoint("CENTER", UI.footer, "CENTER", -18, 0)
        end
        UI.pageLabel:Show()
        UI.primaryBtn:Show()
        UI.primaryBtn:Enable()
        UI.primaryBtn:SetAlpha(1)
        UI.primaryBtn.label:SetText((hasNext and "Next Page" or "Finish") .. (docked and "" or spaceHint))
        UI.secondaryBtn:Show()
        UI.secondaryBtn.label:SetText("Close" .. (docked and "" or escHint))
    else
        -- gossip / greeting
        UI.primaryBtn:Hide()
        UI.secondaryBtn:Show()
        UI.secondaryBtn:ClearAllPoints()
        UI.secondaryBtn:SetPoint("RIGHT", UI.footer, "RIGHT", 0, 0)
        UI.secondaryBtn.label:SetText("Goodbye" .. escHint)
        UI.footerHint:ClearAllPoints()
        UI.footerHint:SetPoint("LEFT", UI.footer, "LEFT", 0, 0)
        UI.footerHint:SetPoint("RIGHT", UI.secondaryBtn, "LEFT", -8, 0)
        UI.footerHint:SetText(#S.options > 0 and "1-9: Choose  ·  R: Voice" or "R: Voice  ·  Right-Click: Close")
        return
    end

    UI.secondaryBtn:ClearAllPoints()
    UI.secondaryBtn:SetPoint("RIGHT", UI.primaryBtn, "LEFT", -8, 0)

    if UI.primaryBtn:IsShown() and footerW < 360 then
        UI.footerHint:Hide()
    elseif UI.footerHint:IsShown() then
        UI.footerHint:ClearAllPoints()
        UI.footerHint:SetPoint("LEFT", UI.footer, "LEFT", 0, 0)
        UI.footerHint:SetPoint("RIGHT", UI.secondaryBtn, "LEFT", -8, 0)
    end
end

function Layout.ShowInlineConfirm(kind, gossipID, text, cost, needsCode)
    S.confirm = { kind = kind, gossipID = gossipID, text = text, cost = cost, needsCode = needsCode }
    local line = H.Trim(H.SafeStr(text))
    if line == "" then
        line = needsCode and "Enter confirmation code:" or "Confirm this action?"
    end
    if cost and cost > 0 then
        line = line .. "\nCost: " .. H.FormatCopper(cost)
    end
    UI.cfText:SetText(line)
    if needsCode then
        UI.cfEdit:SetText("")
        UI.cfEdit:ClearAllPoints()
        UI.cfEdit:SetPoint("TOPLEFT", UI.cfText, "BOTTOMLEFT", 0, -6)
        UI.cfEdit:Show()
        UI.cfEdit:SetFocus()
    else
        UI.cfEdit:Hide()
    end
    UI.confirmBar:Show()
    Layout.UpdateLayoutAnchors()
end

function Layout.ClearInlineConfirm()
    S.confirm = nil
    if UI.cfEdit then UI.cfEdit:ClearFocus(); UI.cfEdit:Hide() end
    if UI.confirmBar then UI.confirmBar:Hide() end
end

function Layout.ConfirmInline()
    local cf = S.confirm
    if not cf then return end
    local code = cf.needsCode and (UI.cfEdit:GetText() or "") or ""
    Layout.ClearInlineConfirm()
    if cf.kind == "gossip" and _G.C_GossipInfo and _G.C_GossipInfo.SelectOption then
        pcall(_G.C_GossipInfo.SelectOption, cf.gossipID, code, true)
    elseif cf.kind == "talentWipe" and _G.ConfirmTalentWipe then
        pcall(_G.ConfirmTalentWipe)
    end
    if UI.frame and UI.frame:IsShown() then Layout.UpdateLayoutAnchors() end
end

function Layout.CancelInline()
    Layout.ClearInlineConfirm()
    if UI.frame and UI.frame:IsShown() then Layout.UpdateLayoutAnchors() end
end

function Layout.OnPrimaryClick()
    if S.confirm then
        Layout.ConfirmInline()
        return
    end
    local mode = S.mode
    if mode == "detail" then
        if _G.AcceptQuest then _G.AcceptQuest() end
    elseif mode == "progress" then
        if S.completable and _G.CompleteQuest then _G.CompleteQuest() end
    elseif mode == "complete" then
        if S.numChoices > 1 then
            if S.selectedChoice then
                if _G.GetQuestReward then _G.GetQuestReward(S.selectedChoice) end
            else
                Layout.PulseChoices()
            end
        else
            if _G.GetQuestReward then
                _G.GetQuestReward(S._choiceSingleAuto and 1 or nil)
            end
        end
    elseif mode == "book" then
        if _G.ItemTextHasNextPage and _G.ItemTextHasNextPage() then
            if _G.ItemTextNextPage then _G.ItemTextNextPage() end
        else
            DUI:Close()
        end
    elseif mode == "preview" then
        if S.numChoices > 1 and not S.selectedChoice then
            Layout.PulseChoices()
        else
            DUI:Close()
        end
    end
end

function Layout.OnSecondaryClick()
    if S.confirm then
        Layout.CancelInline()
        return
    end
    if S.mode == "detail" and _G.DeclineQuest then
        S.closingInternally = true
        _G.DeclineQuest()
        S.closingInternally = nil
        DUI:HidePanel(true)
        return
    end
    DUI:Close()
end

function Layout.InvokeOption(idx)
    local opt = S.options[idx]
    if not opt then return end
    if opt.kind == "gossip_active" then
        if _G.C_GossipInfo and _G.C_GossipInfo.SelectActiveQuest then
            _G.C_GossipInfo.SelectActiveQuest(opt.id)
        end
    elseif opt.kind == "gossip_available" then
        if _G.C_GossipInfo and _G.C_GossipInfo.SelectAvailableQuest then
            _G.C_GossipInfo.SelectAvailableQuest(opt.id)
        end
    elseif opt.kind == "gossip_option" then
        if _G.C_GossipInfo then
            if opt.id and _G.C_GossipInfo.SelectOption then
                _G.C_GossipInfo.SelectOption(opt.id)
            elseif opt.index and _G.C_GossipInfo.SelectOptionByIndex then
                _G.C_GossipInfo.SelectOptionByIndex(opt.index)
            end
        end
    elseif opt.kind == "greeting_active" then
        if _G.SelectActiveQuest then _G.SelectActiveQuest(opt.index) end
    elseif opt.kind == "greeting_available" then
        if _G.SelectAvailableQuest then _G.SelectAvailableQuest(opt.index) end
    end
end

-- ---------------------------------------------------------------------------
-- Mode Renderers: Gossip, Greeting, Detail, Progress, Complete, Book, Preview
-- ---------------------------------------------------------------------------
function Layout.PresentPanel(plateTitle, headline, subtitle, tags, mode, reflowOpts)
    Layout.BuildFrame()
    Layout.RegisterSpokenCallbacks()
    local wasShown = UI.frame:IsShown()
    local prevPage = S.activePage

    S.openGen = S.openGen + 1
    S.coalescedClosePending = false
    S.mode = mode
    S.npcName = H.NpcUnitName()
    S.headline = headline ~= "" and headline or plateTitle
    S.pulseRemaining = 0
    S.wmCache = nil

    local newBody = H.Trim(S.bodyRaw or "")
    local isSamePage = prevPage
        and prevPage.mode == mode
        and prevPage.questID == S.questID
        and prevPage.headline == S.headline
        and prevPage.bodyRaw == newBody

    local cur = H.SpokenNowPlaying()
    if mode == "preview" then
        Layout.ClearCarry(false)
    elseif isSamePage then
        -- Same-page refresh (e.g. QUEST_ITEM_UPDATE): keep existing carry state untouched.
    elseif wasShown and prevPage and prevPage.bodyRaw ~= "" and Layout.IsDialogueClip(cur) then
        if S.carry and S.carry.clip == cur then
            if S.carry.state == "active" then
                S.carry.skippedPages = S.carry.skippedPages or {}
                S.carry.skippedPages[#S.carry.skippedPages + 1] = {
                    mode = prevPage.mode,
                    questID = prevPage.questID,
                    bodyRaw = prevPage.bodyRaw,
                }
            end
        elseif (prevPage.clip == cur) or not H.ClipBelongsToNewPage(cur, mode, S.questID, newBody, prevPage) then
            local label = (prevPage.headline and prevPage.headline ~= "" and prevPage.headline)
                or (cur.present and H.SafeStr(cur.present.label))
                or prevPage.npcName
                or ""
            Layout.StartCarry(cur, prevPage.bodyRaw, label)
        elseif S.carry then
            Layout.BeginCarryCollapse(false)
        end
    elseif S.carry then
        Layout.BeginCarryCollapse(false)
    end

    UI.titleSource:SetText(plateTitle ~= "" and plateTitle or "Dialogue")
    UI.headline:SetText(S.headline)
    UI.subtitle:SetText(subtitle or "")
    UI.subtitle:SetShown(subtitle ~= nil and subtitle ~= "")

    if not wasShown then
        Layout.Anchor(true)
        UI.frame:Show()
    end

    -- Set up 3D PlayerModel after frame is shown so Camelot initializes the model immediately,
    -- then reflow content to compute exact finalH BEFORE triggering DrawerMotion:Open.
    Layout.SetupPortrait(mode)
    Layout.RenderMetaPills(tags)
    Layout.UpdateFooter()
    Layout.ReflowContent(reflowOpts)

    if mode ~= "preview" then
        local activeClip = (Layout.IsDialogueClip(cur) and (not S.carry or S.carry.clip ~= cur)) and cur or nil
        S.activePage = {
            mode = mode,
            questID = S.questID,
            npcKey = H.NpcUnitKey(),
            npcName = S.npcName,
            headline = S.headline,
            bodyRaw = newBody,
            clip = activeClip,
        }
    else
        S.activePage = nil
    end

    if not wasShown and DUI:Setting("animateOpen") and ns.DrawerMotion and ns.DrawerMotion.Open then
        local motionAnchor = (S.docked and not S.dockByRect) and S.dockAnchor or nil
        ns.DrawerMotion:Open(UI.frame, motionAnchor, UI.frame, "dialog")
    end

    H.SyncCameraFocus(true)
    H.SyncExplorerMode(true)
    if ns.SpokenNarrator and ns.SpokenNarrator.OnDialogueStateChanged then
        ns.SpokenNarrator:OnDialogueStateChanged(true)
    end
    if ns.RefreshMenuSuspension then ns:RefreshMenuSuspension() end
end

function Layout.OpenGossip()
    Layout.ClearInlineConfirm()
    local npcName = H.NpcUnitName()
    local npcKey = H.NpcUnitKey()
    local text = ""
    if _G.C_GossipInfo and _G.C_GossipInfo.GetText then
        text = H.SafeStr(_G.C_GossipInfo.GetText())
    elseif _G.GetGossipText then
        text = H.SafeStr(_G.GetGossipText())
    end

    local activeQ = (_G.C_GossipInfo and _G.C_GossipInfo.GetActiveQuests and _G.C_GossipInfo.GetActiveQuests()) or {}
    local availQ = (_G.C_GossipInfo and _G.C_GossipInfo.GetAvailableQuests and _G.C_GossipInfo.GetAvailableQuests()) or {}
    local gossipOpts = (_G.C_GossipInfo and _G.C_GossipInfo.GetOptions and _G.C_GossipInfo.GetOptions()) or {}

    -- Auto-select single non-quest gossip when configured and allowed.
    if DUI:Setting("autoSelectSingle")
        and #activeQ == 0 and #availQ == 0 and #gossipOpts == 1
        and gossipOpts[1] and gossipOpts[1].selectOptionWhenOnlyOption
        and not (_G.C_GossipInfo and _G.C_GossipInfo.ForceGossip and _G.C_GossipInfo.ForceGossip())
        and not (_G.IsShiftKeyDown and _G.IsShiftKeyDown()) then
        if gossipOpts[1].gossipOptionID and _G.C_GossipInfo.SelectOption then
            _G.C_GossipInfo.SelectOption(gossipOpts[1].gossipOptionID)
            return
        end
    end

    -- Track chained gossip history for the same NPC.
    if S.mode == "gossip" and S.historyNpcKey == npcKey and S.bodyRaw and S.bodyRaw ~= "" and S.bodyRaw ~= text then
        local prev = H.Trim(S.bodyRaw)
        if #prev > 220 then prev = prev:sub(1, 217) .. "..." end
        S.historyText = prev
    elseif S.historyNpcKey ~= npcKey then
        S.historyText = nil
    end
    S.historyNpcKey = npcKey

    -- Sort cleanly: Turn-in (?) > Available (!) > In-progress (? silver) > Gossip options
    local list = {}
    for _, q in ipairs(activeQ) do
        local done = q.isComplete == true
        local freq = q.frequency
        local badge, bKind
        if done then badge, bKind = "Turn In", "accent"
        elseif freq == 2 then badge, bKind = "Daily", "daily"
        elseif q.repeatable then badge, bKind = "Repeatable", "daily"
        elseif q.isTrivial then badge, bKind = "Low", "neutral" end
        list[#list + 1] = {
            _ord = #list + 1,
            kind = "gossip_active",
            id = q.questID,
            priority = done and 1 or 3,
            icon = done and (freq == 2 and CONST.ICON_DAILY_ACTIVE or CONST.ICON_ACTIVE) or CONST.ICON_INCOMPLETE,
            label = H.SafeStr(q.title),
            badge = badge,
            badgeKind = bKind,
        }
    end
    for _, q in ipairs(availQ) do
        local freq = q.frequency
        local badge, bKind
        if freq == 2 then badge, bKind = "Daily", "daily"
        elseif q.repeatable then badge, bKind = "Repeatable", "daily"
        elseif q.isTrivial then badge, bKind = "Low", "neutral" end
        list[#list + 1] = {
            _ord = #list + 1,
            kind = "gossip_available",
            id = q.questID,
            priority = 2,
            icon = freq == 2 and CONST.ICON_DAILY or CONST.ICON_AVAILABLE,
            label = H.SafeStr(q.title),
            badge = badge,
            badgeKind = bKind,
        }
    end
    for i, o in ipairs(gossipOpts) do
        list[#list + 1] = {
            _ord = #list + 1,
            kind = "gossip_option",
            id = o.gossipOptionID,
            index = o.orderIndex or i,
            priority = 4,
            icon = o.icon or CONST.ICON_GOSSIP,
            label = H.SafeStr(o.name),
        }
    end
    table.sort(list, function(a, b)
        if a.priority ~= b.priority then return a.priority < b.priority end
        return (a._ord or 0) < (b._ord or 0)
    end)

    S.questID = nil
    S.options = list
    S.bodyRaw = text
    Layout.PresentPanel(npcName ~= "" and npcName or "Conversation", npcName ~= "" and npcName or "Conversation", "Speaking with NPC", nil, "gossip")
end

function Layout.OpenQuestGreeting()
    Layout.ClearInlineConfirm()
    local npcName = H.NpcUnitName()
    local text = _G.GetGreetingText and H.SafeStr(_G.GetGreetingText()) or ""
    local list = {}

    local numAct = (_G.GetNumActiveQuests and H.SafeNum(_G.GetNumActiveQuests())) or 0
    for i = 1, numAct do
        local title, isComplete = _G.GetActiveTitle(i)
        list[#list + 1] = {
            kind = "greeting_active",
            index = i,
            priority = isComplete and 1 or 3,
            icon = isComplete and CONST.ICON_ACTIVE or CONST.ICON_INCOMPLETE,
            label = H.SafeStr(title),
            badge = isComplete and "Turn In" or nil,
            badgeKind = "accent",
        }
    end
    local numAvail = (_G.GetNumAvailableQuests and H.SafeNum(_G.GetNumAvailableQuests())) or 0
    for i = 1, numAvail do
        local title = _G.GetAvailableTitle(i)
        local isTrivial, frequency, isRepeatable = false, nil, false
        if _G.GetAvailableQuestInfo then
            isTrivial, frequency, isRepeatable = _G.GetAvailableQuestInfo(i)
        end
        local badge, bKind
        if frequency == 2 then badge, bKind = "Daily", "daily"
        elseif isRepeatable then badge, bKind = "Repeatable", "daily"
        elseif isTrivial then badge, bKind = "Low", "neutral" end
        list[#list + 1] = {
            kind = "greeting_available",
            index = i,
            priority = 2,
            icon = frequency == 2 and CONST.ICON_DAILY or CONST.ICON_AVAILABLE,
            label = H.SafeStr(title),
            badge = badge,
            badgeKind = bKind,
        }
    end
    table.sort(list, function(a, b)
        if a.priority ~= b.priority then return a.priority < b.priority end
        return a.index < b.index
    end)

    S.questID = nil
    S.historyText = nil
    S.options = list
    S.bodyRaw = text
    Layout.PresentPanel(npcName ~= "" and npcName or "Quests", npcName ~= "" and npcName or "Available Quests", "Select a quest", nil, "greeting")
end

function Layout.OpenQuestDetail()
    Layout.ClearInlineConfirm()
    S.questID = _G.GetQuestID and H.SafeNum(_G.GetQuestID()) or nil
    S.historyText = nil
    S.options = {}
    local npcName = H.NpcUnitName()
    local title = H.SafeStr(_G.GetTitleText and _G.GetTitleText())
    local desc = H.SafeStr(_G.GetQuestText and _G.GetQuestText())
    local obj = H.Trim(H.SafeStr(_G.GetObjectiveText and _G.GetObjectiveText()))
    S.bodyRaw = desc
    Layout.CollectQuestRewards(false, true)
    local plate = npcName ~= "" and npcName or (title ~= "" and title or "Quest")
    Layout.PresentPanel(plate, title ~= "" and title or "Quest Offer", npcName ~= "" and ("Offered by " .. npcName) or "Quest Offer", H.QuestLevelAndTags(), "detail", { objective = obj })
end

function Layout.OpenQuestProgress()
    Layout.ClearInlineConfirm()
    S.questID = _G.GetQuestID and H.SafeNum(_G.GetQuestID()) or nil
    S.historyText = nil
    S.options = {}
    S.completable = (_G.IsQuestCompletable and _G.IsQuestCompletable()) and true or false
    local npcName = H.NpcUnitName()
    local title = H.SafeStr(_G.GetTitleText and _G.GetTitleText())
    local prog = H.SafeStr(_G.GetProgressText and _G.GetProgressText())
    S.bodyRaw = prog
    Layout.CollectRequiredItems()
    local plate = npcName ~= "" and npcName or (title ~= "" and title or "Quest Progress")
    Layout.PresentPanel(plate, title ~= "" and title or "In Progress", npcName ~= "" and npcName or "Quest Progress", H.QuestLevelAndTags(), "progress")
end

function Layout.OpenQuestComplete()
    Layout.ClearInlineConfirm()
    S.questID = _G.GetQuestID and H.SafeNum(_G.GetQuestID()) or nil
    S.historyText = nil
    S.options = {}
    local npcName = H.NpcUnitName()
    local title = H.SafeStr(_G.GetTitleText and _G.GetTitleText())
    local rewardTxt = H.SafeStr(_G.GetRewardText and _G.GetRewardText())
    S.bodyRaw = rewardTxt
    Layout.CollectQuestRewards(true, false)
    local plate = npcName ~= "" and npcName or (title ~= "" and title or "Quest Complete")
    Layout.PresentPanel(plate, title ~= "" and title or "Quest Complete", npcName ~= "" and ("Turn in to " .. npcName) or "Quest Complete", H.QuestLevelAndTags(), "complete")
end

function Layout.OpenBook()
    Layout.ClearInlineConfirm()
    S.questID = nil
    S.historyText = nil
    S.options = {}
    local title = H.Trim(H.SafeStr(_G.ItemTextGetTitle and _G.ItemTextGetTitle()))
    local creator = H.Trim(H.SafeStr(_G.ItemTextGetCreator and _G.ItemTextGetCreator()))
    local body = H.SafeStr(_G.ItemTextGetText and _G.ItemTextGetText())
    S.bodyRaw = body
    local plate = title ~= "" and title or "Book"
    local sub = creator ~= "" and ("Written by " .. creator) or "Readable Volume"
    Layout.PresentPanel(plate, plate, sub, { { text = "Book", kind = "neutral" } }, "book")
end

function DUI:OpenPreview()
    Layout.ClearInlineConfirm()
    S.questID = nil
    S.historyText = nil
    S.options = {}
    S.previewPlaying = true
    S.previewProgress = 0.18
    S.bodyRaw = "The embers of the Great Forge have dimmed for the first time in three centuries, traveler.\n\nVenture beneath the Hall of Arms, recover the Runed Bellows Core from the Dark Iron saboteurs, and return before the anvils grow cold."
    S.choices = {
        {
            name = "Emberforged Signet of the Anvil",
            texture = [[Interface\Icons\INV_Jewelry_Ring_36]],
            count = 1,
            quality = 3,
            upgradeDelta = 8,
            sellPrice = 14250,
            preview = true,
            subline = "Finger  ·  +14 Strength  ·  +12 Stamina",
        },
        {
            name = "Gilded Runesmith's Greataxe",
            texture = [[Interface\Icons\INV_Axe_11]],
            count = 1,
            quality = 3,
            isBestSell = true,
            sellPrice = 48500,
            preview = true,
            subline = "Two-Hand Axe  ·  Highest vendor value",
        },
    }
    S.numChoices = #S.choices
    S.selectedChoice = nil
    S.rewards = {
        {
            name = "Vial of Forgemaster's Oil",
            texture = [[Interface\Icons\INV_Potion_102]],
            count = 3,
            quality = 2,
            preview = true,
            subline = "Use: Coat your blade with molten hearthfire for 30 min.",
        },
    }
    S.rewardPills = {
        { text = "+6,450 XP", kind = "daily" },
        { text = H.FormatCopper(24500), kind = "sell" },
        { text = "+250 Ironforge Rep", kind = "accent" },
    }
    Layout.PresentPanel("Archmage Verath", "The Forge of Ironforge", "Preview Mode  ·  Click choices or press 1 / 2 / Tab / R / Esc", {
        { text = "Lv 58", kind = "neutral" },
        { text = "Elite", kind = "accent" },
        { text = "Preview", kind = "daily" },
    }, "preview", { objective = "Recover the Runed Bellows Core from the Dark Iron saboteurs beneath the Great Forge." })
end

function Layout.RefreshActiveView()
    if not (UI.frame and UI.frame:IsShown()) then return end
    if S.mode == "gossip" then Layout.OpenGossip()
    elseif S.mode == "greeting" then Layout.OpenQuestGreeting()
    elseif S.mode == "detail" then Layout.OpenQuestDetail()
    elseif S.mode == "progress" then Layout.OpenQuestProgress()
    elseif S.mode == "complete" then Layout.OpenQuestComplete()
    elseif S.mode == "book" then Layout.OpenBook()
    elseif S.mode == "preview" then DUI:OpenPreview() end
end

-- ---------------------------------------------------------------------------
-- Closing & 1-Frame Coalesced Close
-- ---------------------------------------------------------------------------
function H.CloseNativeInteraction(mode)
    if mode == "gossip" then
        if _G.C_GossipInfo and _G.C_GossipInfo.CloseGossip then pcall(_G.C_GossipInfo.CloseGossip)
        elseif _G.CloseGossip then pcall(_G.CloseGossip) end
    elseif mode == "greeting" or mode == "detail" or mode == "progress" or mode == "complete" then
        if _G.CloseQuest then pcall(_G.CloseQuest) end
    elseif mode == "book" then
        if _G.CloseItemText then pcall(_G.CloseItemText) end
    end
end

function DUI:HidePanel(skipNativeClose)
    local wasShown = UI.frame and UI.frame:IsShown()
    local closingRect = wasShown and H.CaptureFrameRect(UI.frame) or nil
    local wasCovering = wasShown and ns.SpokenNarrator and ns.SpokenNarrator.IsSuppressedByDialogue
        and ns.SpokenNarrator:IsSuppressedByDialogue() or false
    local prevMode = S.mode
    S.mode = nil
    S.questID = nil
    S.npcName = nil
    S.headline = nil
    S.selectedChoice = nil
    S.historyText = nil
    S.historyNpcKey = nil
    S.coalescedClosePending = false
    S.wmCache = nil
    S.activePage = nil
    Layout.ClearCarry(false)
    Layout.ClearInlineConfirm()
    H.SyncCameraFocus(false)
    H.SyncExplorerMode(false)
    if wasShown then
        S.closingInternally = true
        UI.frame:Hide()
        S.closingInternally = nil
    end
    if not skipNativeClose and prevMode and prevMode ~= "preview" then
        H.CloseNativeInteraction(prevMode)
    end
    if ns.SpokenNarrator then
        if wasCovering and closingRect and ns.SpokenNarrator.SettleFromRect then
            ns.SpokenNarrator:SettleFromRect(closingRect)
        elseif ns.SpokenNarrator.OnDialogueStateChanged then
            ns.SpokenNarrator:OnDialogueStateChanged(false)
        end
    end
    if ns.RefreshMenuSuspension then ns:RefreshMenuSuspension() end
end

function DUI:Close()
    self:HidePanel(false)
end

function H.ScheduleCoalescedClose()
    if not (UI.frame and UI.frame:IsShown()) then return end
    if S.mode == "preview" or S.mode == "book" then return end
    S.coalescedClosePending = true
    local gen = S.openGen
    if not (C_Timer and C_Timer.After) then
        DUI:HidePanel(true)
        return
    end
    C_Timer.After(0, function()
        if S.openGen ~= gen or not S.mode or S.mode == "preview" or S.mode == "book" then return end
        S.coalescedClosePending = false
        local pim = _G.C_PlayerInteractionManager
        local pit = _G.Enum and _G.Enum.PlayerInteractionType
        if pim and pim.IsInteractingWithNpcOfType and pit then
            local okG, inG = pcall(pim.IsInteractingWithNpcOfType, pit.Gossip)
            local okQ, inQ = pcall(pim.IsInteractingWithNpcOfType, pit.QuestGiver)
            if (okG and inG) or (okQ and inQ) then return end
        end
        DUI:HidePanel(true)
    end)
end

-- ---------------------------------------------------------------------------
-- Combat-Safe Keyboard Flow
-- ---------------------------------------------------------------------------
function Keys.Handle(key)
    if not (UI.frame and UI.frame:IsShown()) then return false end
    -- Never intercept or mutate propagation in combat lockdown (UISpecialFrames handles Escape).
    if InCombatLockdown() then return false end
    if _G.GetCurrentKeyBoardFocus and _G.GetCurrentKeyBoardFocus() ~= nil then return false end
    if (_G.IsControlKeyDown and _G.IsControlKeyDown()) or (_G.IsAltKeyDown and _G.IsAltKeyDown()) then
        return false
    end

    if key == "ESCAPE" then
        if S.confirm then
            Layout.CancelInline()
            return true
        end
        local shouldClearTarget = (S.mode ~= "preview" and S.mode ~= "book")
            and (_G.UnitExists and _G.UnitExists("target") == true)
            and not (_G.UnitCanAttack and _G.UnitCanAttack("player", "target"))
        DUI:Close()
        -- Propagate Escape to WoW's secure ToggleGameMenu() when a friendly/neutral
        -- NPC target is still selected so WoW clears the target in the same keypress
        -- with zero taint (never opens GameMenuFrame while a target exists).
        if shouldClearTarget then
            return false
        end
        return true
    end

    if key == "R" then
        Layout.ToggleSpoken()
        return true
    end

    if key == "SPACE" and DUI:Setting("keySpace") then
        if S.confirm then
            Layout.ConfirmInline()
            return true
        end
        -- Scroll long bodies smoothly before confirming.
        local range = UI.scroll and UI.scroll:GetVerticalScrollRange() or 0
        local cur = UI.scroll and UI.scroll:GetVerticalScroll() or 0
        if range > 8 and cur + 8 < range then
            local step = math.max(80, math.floor((UI.scroll:GetHeight() or 200) * 0.75))
            UI.scroll:SetVerticalScroll(H.Clamp(cur + step, 0, range))
            Layout.UpdateScrollbar()
            return true
        end
        if S.mode == "gossip" or S.mode == "greeting" then
            if #S.options == 1 or (#S.options > 0 and S.options[1].priority == 1) then
                Layout.InvokeOption(1)
                return true
            end
            return false
        end
        Layout.OnPrimaryClick()
        return true
    end

    if key == "TAB" and DUI:Setting("keyTab") then
        if (S.mode == "complete" or S.mode == "preview") and S.numChoices > 1 then
            local nextIdx = S.selectedChoice and ((S.selectedChoice % S.numChoices) + 1) or 1
            Layout.SelectChoice(nextIdx)
            return true
        end
        return false
    end

    if DUI:Setting("keyNumbers") then
        local num = tonumber(key)
        if not num and type(key) == "string" then
            num = tonumber(key:match("^NUMPAD(%d)$"))
        end
        if num and num >= 1 and num <= 9 then
            if S.mode == "gossip" or S.mode == "greeting" then
                if S.options[num] then
                    Layout.InvokeOption(num)
                    return true
                end
            elseif (S.mode == "complete" or S.mode == "preview") and num <= S.numChoices then
                Layout.SelectChoice(num)
                return true
            end
        end
    end

    return false
end

-- ---------------------------------------------------------------------------
-- Event Router
-- ---------------------------------------------------------------------------
local events = CreateFrame("Frame")
for _, ev in ipairs({
    "PLAYER_LOGIN", "ADDON_LOADED", "PLAYER_REGEN_ENABLED",
    "GOSSIP_SHOW", "GOSSIP_CLOSED", "GOSSIP_CONFIRM", "GOSSIP_CONFIRM_CANCEL", "GOSSIP_ENTER_CODE",
    "QUEST_GREETING", "QUEST_DETAIL", "QUEST_PROGRESS", "QUEST_COMPLETE", "QUEST_FINISHED", "QUEST_ITEM_UPDATE",
    "ITEM_TEXT_BEGIN", "ITEM_TEXT_READY", "ITEM_TEXT_CLOSED",
    "CONFIRM_TALENT_WIPE",
}) do
    pcall(events.RegisterEvent, events, ev)
end

events:SetScript("OnEvent", function(_, event, a1, a2, a3)
    if event == "PLAYER_LOGIN" then
        S.initialized = true
        Layout.BuildFrame()
        H.SyncBlizzardFrames()
        Layout.RegisterSpokenCallbacks()
        return
    end

    if event == "ADDON_LOADED" then
        if S.initialized and (
            (_G.GossipFrame and not S.hookedBlizz[_G.GossipFrame])
            or (_G.QuestFrame and not S.hookedBlizz[_G.QuestFrame])
            or (_G.ItemTextFrame and not S.hookedBlizz[_G.ItemTextFrame])
        ) then
            H.SyncBlizzardFrames()
        end
        return
    end

    if event == "PLAYER_REGEN_ENABLED" then
        if S.pendingMuteSync then
            S.pendingMuteSync = false
            H.SyncBlizzardFrames()
        end
        return
    end

    if not DUI:Setting("enabled") then return end

    if event == "GOSSIP_SHOW" then
        Layout.OpenGossip()
    elseif event == "GOSSIP_CONFIRM" then
        if UI.frame and UI.frame:IsShown() then
            Layout.ShowInlineConfirm("gossip", a1, a2, H.SafeNum(a3), false)
        end
    elseif event == "GOSSIP_CONFIRM_CANCEL" then
        Layout.CancelInline()
    elseif event == "GOSSIP_ENTER_CODE" then
        if UI.frame and UI.frame:IsShown() then
            Layout.ShowInlineConfirm("gossip", a1, "Enter the required code:", 0, true)
        end
    elseif event == "CONFIRM_TALENT_WIPE" then
        if UI.frame and UI.frame:IsShown() then
            Layout.ShowInlineConfirm("talentWipe", nil, "Unlearn your talents?", H.SafeNum(a1), false)
        end
    elseif event == "QUEST_GREETING" then
        Layout.OpenQuestGreeting()
    elseif event == "QUEST_DETAIL" then
        Layout.OpenQuestDetail()
    elseif event == "QUEST_PROGRESS" then
        Layout.OpenQuestProgress()
    elseif event == "QUEST_COMPLETE" then
        Layout.OpenQuestComplete()
    elseif event == "QUEST_ITEM_UPDATE" then
        if UI.frame and UI.frame:IsShown() and (S.mode == "detail" or S.mode == "progress" or S.mode == "complete") then
            Layout.RefreshActiveView()
        end
    elseif event == "GOSSIP_CLOSED" or event == "QUEST_FINISHED" then
        H.ScheduleCoalescedClose()
    elseif event == "ITEM_TEXT_BEGIN" or event == "ITEM_TEXT_READY" then
        if DUI:Setting("replaceBooks") then
            Layout.OpenBook()
        end
    elseif event == "ITEM_TEXT_CLOSED" then
        if S.mode == "book" then
            DUI:HidePanel(true)
        end
    end
end)

-- ---------------------------------------------------------------------------
-- Slash Command: /sqdialogue [on | off | toggle | test | narrator ... | options]
-- ---------------------------------------------------------------------------
SLASH_SQUANCHONDIALOGUE1 = "/sqdialogue"
SlashCmdList.SQUANCHONDIALOGUE = function(msg)
    local cmd = H.Trim((msg or ""):lower())
    local sub = cmd:match("^narrator%s*(.*)$")
    if sub ~= nil then
        local sn = ns.SpokenNarrator
        if sub == "test" or sub == "preview" or sub == "" then
            if sn and sn.OpenPreview then sn:OpenPreview() end
        elseif sub == "reset" then
            if sn and sn.ResetPosition then sn:ResetPosition() end
            print("|cffd4af37Squanch-On Narrator:|r Position reset to default.")
        elseif sub == "on" or sub == "enable" then
            DUI:Set("narratorEnabled", true)
            print("|cffd4af37Squanch-On Narrator:|r |cff55dd55ON|r")
        elseif sub == "off" or sub == "disable" then
            DUI:Set("narratorEnabled", false)
            print("|cffd4af37Squanch-On Narrator:|r |cffff6655OFF|r")
        elseif sub == "toggle" then
            local nextState = not DUI:Setting("narratorEnabled")
            DUI:Set("narratorEnabled", nextState)
            print(("|cffd4af37Squanch-On Narrator:|r %s"):format(nextState and "|cff55dd55ON|r" or "|cffff6655OFF|r"))
        elseif sub == "close" or sub == "hide" then
            if sn and sn.ClosePreview then sn:ClosePreview() end
        else
            print("|cffd4af37Squanch-On Narrator:|r /sqdialogue narrator [test | reset | on | off | toggle | close]")
        end
        return
    end
    if cmd == "on" or cmd == "enable" then
        DUI:SetEnabled(true)
        print("|cffd4af37Squanch-On Dialogue UI:|r |cff55dd55ON|r")
    elseif cmd == "off" or cmd == "disable" then
        DUI:SetEnabled(false)
        print("|cffd4af37Squanch-On Dialogue UI:|r |cffff6655OFF|r (Blizzard quest/gossip frames restored)")
    elseif cmd == "toggle" then
        local nextState = not DUI:Setting("enabled")
        DUI:SetEnabled(nextState)
        print(("|cffd4af37Squanch-On Dialogue UI:|r %s"):format(nextState and "|cff55dd55ON|r" or "|cffff6655OFF|r"))
    elseif cmd == "test" or cmd == "preview" then
        DUI:OpenPreview()
    elseif cmd == "options" or cmd == "config" then
        if ns.OpenOptions then ns:OpenOptions("dialogue") end
    else
        local st = DUI:Setting("enabled") and "|cff55dd55ON|r" or "|cffff6655OFF|r"
        print(("|cffd4af37Squanch-On Dialogue UI:|r %s — /sqdialogue [on | off | toggle | test | narrator test | narrator reset | options]"):format(st))
    end
end
