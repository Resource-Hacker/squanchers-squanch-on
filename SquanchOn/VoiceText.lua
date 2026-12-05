-- SPDX-License-Identifier: MIT
-- Pure player-chat & companion speech text cleaning, shorthand expansion,
-- racial lore greetings/farewells, and multi-sentence splitting.
local _, ns = ...

local VoiceText = {}
ns.VoiceText = VoiceText

local MAX_SPOKEN = 260
local MAX_SEGMENTS = 6
local MIN_SEGMENT_CHARS = 18
local MAX_SEGMENT_CHARS = 135
local UTF8_ELLIPSIS = "\226\128\166"

VoiceText.MAX_SPOKEN = MAX_SPOKEN

-- ---------------------------------------------------------------------------
-- Raid target markers
-- ---------------------------------------------------------------------------

local RAID_ICONS = {
    "star", "circle", "diamond", "triangle", "moon", "square", "cross", "skull",
}

local ICON_NAMES = {
    star = 1, circle = 2, coin = 2, diamond = 3, triangle = 4,
    moon = 5, square = 6, cross = 7, x = 7, skull = 8,
}

local ICON_TEXTURE = "|TInterface\\TargetingFrame\\UI-RaidTargetingIcon_%d:0|t"

-- ---------------------------------------------------------------------------
-- WoW chat shorthand & contraction replacement table (ordered longest-first)
-- ---------------------------------------------------------------------------

local function R(find, replace)
    return { find = find, replace = replace, case = false }
end

VoiceText.DEFAULT_REPLACEMENTS = {
    R("123 possible?", "can you summon me?"),
    R("123?", "can you summon me?"),
    R("123", "summon me"),
    R("gn8", "good night"),
    R("gn", "good night"),
    R("n8", "night"),
    R("gr8", "great"),
    R("cya", "see ya"),
    R("wtf", "what the heck"),
    R("lol", "haha"),
    R("mb", "my bad"),
    R("afk", "away"),
    R("atm", "at the moment"),
    R("brb", "be right back"),
    R("bbl", "be back later"),
    R("gg", "good game"),
    R("gj", "good job"),
    R("gl", "good luck"),
    R("grats", "congrats"),
    R("gz", "congrats"),
    R("hf", "have fun"),
    R("idc", "I don't care"),
    R("idk", "I don't know"),
    R("imo", "in my opinion"),
    -- Apostrophe-less contractions
    R("im", "I'm"),
    R("ill", "I'll"),
    R("wont", "won't"),
    R("aint", "ain't"),
    R("arent", "aren't"),
    R("couldnt", "couldn't"),
    R("couldve", "could've"),
    R("didnt", "didn't"),
    R("doesnt", "doesn't"),
    R("dont", "don't"),
    R("hasnt", "hasn't"),
    R("havent", "haven't"),
    R("hed", "he'd"),
    R("hes", "he's"),
    R("isnt", "isn't"),
    R("itll", "it'll"),
    R("ive", "I've"),
    R("mustnt", "mustn't"),
    R("shes", "she's"),
    R("shouldnt", "shouldn't"),
    R("shouldve", "should've"),
    R("thatll", "that'll"),
    R("thats", "that's"),
    R("theres", "there's"),
    R("theyd", "they'd"),
    R("theyll", "they'll"),
    R("theyre", "they're"),
    R("theyve", "they've"),
    R("wasnt", "wasn't"),
    R("werent", "weren't"),
    R("weve", "we've"),
    R("whats", "what's"),
    R("wheres", "where's"),
    R("whos", "who's"),
    R("wouldnt", "wouldn't"),
    R("wouldve", "would've"),
    R("yall", "y'all"),
    R("youd", "you'd"),
    R("youll", "you'll"),
    R("youre", "you're"),
    R("youve", "you've"),
    -- Group & dungeon shorthand
    R("lf1m", "Looking for one person for"),
    R("lf2m", "Looking for two people for"),
    R("lf3m", "Looking for three people for"),
    R("lfg", "looking for group"),
    R("lfm", "looking for more"),
    R("lfw", "looking for work"),
    R("lf", "looking for"),
    R("mt", "main tank"),
    R("np", "no problem"),
    R("nvm", "never mind"),
    R("omw", "on my way"),
    R("otw", "on the way"),
    R("oom", "out of mana"),
    R("ot", "off tank"),
    R("pls", "please"),
    R("plz", "please"),
    R("ppl", "people"),
    R("rdy", "ready"),
    R("rn", "right now"),
    R("tbh", "to be honest"),
    R("thx", "thanks"),
    R("tyvm", "thank you very much"),
    R("tyty", "thank you"),
    R("ty", "thank you"),
    R("u", "you"),
    R("ur", "your"),
    R("wb", "welcome back"),
    R("wp", "well played"),
    R("wtb", "want to buy"),
    R("wts", "want to sell"),
    R("wtt", "want to trade"),
    R("yw", "you're welcome"),
    R("hp", "health"),
    R("aoe", "A O E"),
    R("dps", "D P S"),
    R("omfg", "oh my god"),
    R("omg", "oh my god"),
    R("sry", "sorry"),
    -- Additional chat & WoW shorthand
    R("abt", "about"),
    R("afaik", "as far as I know"),
    R("b4", "before"),
    R("btw", "by the way"),
    R("congratz", "congrats"),
    R("coz", "because"),
    R("cuz", "because"),
    R("ez", "easy"),
    R("ffs", "for goodness' sake"),
    R("g2g", "got to go"),
    R("gtg", "got to go"),
    R("gratz", "congrats"),
    R("grz", "congrats"),
    R("ikr", "I know, right"),
    R("imho", "in my humble opinion"),
    R("irl", "in real life"),
    R("jk", "just kidding"),
    R("kk", "okay"),
    R("k", "okay"),
    R("lmao", "haha"),
    R("lmk", "let me know"),
    R("m8", "mate"),
    R("ofc", "of course"),
    R("rofl", "haha"),
    R("thanx", "thanks"),
    R("thnx", "thanks"),
    R("tho", "though"),
    R("tmrw", "tomorrow"),
    R("w8", "wait"),
    R("wdym", "what do you mean"),
    R("bres", "battle res"),
    R("brez", "battle res"),
    R("dmg", "damage"),
    R("ench", "enchant"),
    R("ilvl", "item level"),
    R("inc", "incoming"),
    R("inv", "invite"),
    R("lvl", "level"),
    R("summ", "summon"),
    -- Classic / Forever Dungeons & Raids
    R("sm cath", "Scarlet Monastery Cathedral"),
    R("sm arm", "Scarlet Monastery Armory"),
    R("sm lib", "Scarlet Monastery Library"),
    R("sm gy", "Scarlet Monastery Graveyard"),
    R("rfc", "Ragefire Chasm"),
    R("wc", "Wailing Caverns"),
    R("sfk", "Shadowfang Keep"),
    R("dm", "Deadmines"),
    R("vc", "VanCleef"),
    R("bfd", "Blackfathom Deeps"),
    R("stocks", "Stockades"),
    R("gnomer", "Gnomeregan"),
    R("rfk", "Razorfen Kraul"),
    R("rfd", "Razorfen Downs"),
    R("sm", "Scarlet Monastery"),
    R("ulda", "Uldaman"),
    R("uld", "Uldaman"),
    R("zf", "Zul Farrak"),
    R("mara", "Maraudon"),
    R("st", "Sunken Temple"),
    R("brd", "Blackrock Depths"),
    R("lbrs", "Lower Blackrock Spire"),
    R("ubrs", "Upper Blackrock Spire"),
    R("strat", "Stratholme"),
    R("scholo", "Scholomance"),
    R("mc", "Molten Core"),
    R("ony", "Onyxia"),
    R("bwl", "Blackwing Lair"),
    R("zg", "Zul Gurub"),
    R("aq20", "Ahn Qiraj twenty"),
    R("aq40", "Ahn Qiraj forty"),
    R("aq", "Ahn Qiraj"),
    R("naxx", "Naxxramas"),
    -- Cities, Zones & Battlegrounds
    R("orgr", "Orgrimmar"),
    R("org", "Orgrimmar"),
    R("tb", "Thunder Bluff"),
    R("uc", "Undercity"),
    R("sw", "Stormwind"),
    R("darn", "Darnassus"),
    R("xroads", "Crossroads"),
    R("xr", "Crossroads"),
    R("bb", "Booty Bay"),
    R("stv", "Stranglethorn Vale"),
    R("epl", "Eastern Plaguelands"),
    R("wpl", "Western Plaguelands"),
    R("ungoro", "Un Goro"),
    R("ss", "Southshore"),
    R("tm", "Tarren Mill"),
    R("wsg", "Warsong Gulch"),
    R("ab", "Arathi Basin"),
    R("av", "Alterac Valley"),
    R("bgs", "battlegrounds"),
    R("bg", "battleground"),
    R("pvp", "P V P"),
    R("pve", "P V E"),
    -- Trading, Gameplay, Classes & Specs
    R("pst", "whisper me"),
    R("w/o", "without"),
    R("w/", "with"),
    R("b/c", "because"),
    R("ah", "auction house"),
    R("fp", "flight path"),
    R("hs", "hearthstone"),
    R("cds", "cooldowns"),
    R("cd", "cooldown"),
    R("cc", "crowd control"),
    R("los", "line of sight"),
    R("dots", "damage over time"),
    R("hots", "heal over time"),
    R("bis", "best in slot"),
    R("boes", "bind on equip"),
    R("boe", "bind on equip"),
    R("bop", "bind on pickup"),
    R("pugs", "pick up groups"),
    R("pug", "pick up group"),
    R("xp", "experience"),
    R("exp", "experience"),
    R("rep", "reputation"),
    R("profs", "professions"),
    R("prof", "profession"),
    R("mats", "materials"),
    R("rez", "resurrect"),
    R("res", "resurrect"),
    R("ms", "main spec"),
    R("os", "off spec"),
    R("sr", "soft reserve"),
    R("hr", "hard reserve"),
    R("dkp", "D K P"),
    R("shammy", "shaman"),
    R("sham", "shaman"),
    R("pally", "paladin"),
    R("pala", "paladin"),
    R("warr", "warrior"),
    R("lock", "warlock"),
    R("spriest", "shadow priest"),
    R("rdruid", "resto druid"),
    R("rsham", "resto shaman"),
    R("hpal", "holy paladin"),
    R("prot", "protection"),
    R("ret", "retribution"),
    R("enh", "enhancement"),
    R("elem", "elemental"),
    R("bm", "beast mastery"),
    R("mm", "marksmanship"),
    R("surv", "survival"),
    R("aff", "affliction"),
    R("destro", "destruction"),
    R("heals", "healer"),
}

local patternCache = {}

local function buildFindPattern(find, caseSensitive)
    local parts = {}
    for ch in find:gmatch(".") do
        if not caseSensitive and ch:match("%a") then
            parts[#parts + 1] = "[" .. ch:lower() .. ch:upper() .. "]"
        else
            parts[#parts + 1] = (ch:gsub("[%^%$%(%)%%%.%[%]%*%+%-%?]", "%%%0"))
        end
    end
    local pat = table.concat(parts)
    if find:match("^%w") then pat = "%f[%w]" .. pat end
    if find:match("%w$") then pat = pat .. "%f[%W]" end
    return pat
end

function VoiceText.Replace(text, list)
    for _, entry in ipairs(list or VoiceText.DEFAULT_REPLACEMENTS) do
        local raw = entry.find
        if type(raw) == "string" and raw ~= "" then
            local key = (entry.case and "1" or "0") .. raw
            local pat = patternCache[key]
            if pat == nil then
                local trimmed = raw:match("^%s*(.-)%s*$")
                pat = trimmed ~= "" and buildFindPattern(trimmed, entry.case) or false
                patternCache[key] = pat
            end
            if pat then
                local repl = (entry.replace or ""):gsub("%%", "%%%%")
                text = text:gsub(pat, repl)
            end
        end
    end
    return text
end

-- ---------------------------------------------------------------------------
-- Racial lore greetings & farewells
-- ---------------------------------------------------------------------------

local RACE_ALIASES = {
    orc = "Orc",
    magharorc = "Orc",
    tauren = "Tauren",
    highmountaintauren = "Tauren",
    troll = "Troll",
    zandalaritroll = "Troll",
    scourge = "Scourge",
    undead = "Scourge",
    forsaken = "Scourge",
    bloodelf = "BloodElf",
    highelf = "BloodElf",
    skyborne = "BloodElf",
    voidelf = "BloodElf",
    goblin = "Goblin",
    human = "Human",
    kultiran = "Human",
    dwarf = "Dwarf",
    darkirondwarf = "Dwarf",
    earthendwarf = "Dwarf",
    nightelf = "NightElf",
    nightborne = "NightElf",
    gnome = "Gnome",
    mechagnome = "Gnome",
}

function VoiceText.NormalizeRace(race)
    if type(race) ~= "string" or race == "" then return nil end
    local key = race:lower():gsub("[%s_%-]+", "")
    return RACE_ALIASES[key]
end

local GREETINGS = {
    Orc = { "Lok'tar!", "Throm-ka!", "Lok'tar, friend!", "Strength and honor!" },
    Tauren = { "Earth Mother guide you.", "Greetings, friend.", "Peace be upon you.", "Hail, friend of the earth." },
    Troll = { "Hey, mon!", "How ya doin', mon?", "Welcome, mon!", "Good to see ya, mon!" },
    Scourge = { "Dark Lady watch over you.", "Greetings.", "What do you want?", "The living... how quaint." },
    BloodElf = { "Bal'a dash, malanore.", "Anu beloré delah'ná.", "Greetings, traveler.", "Well met." },
    Goblin = { "Time is money, friend!", "Hey there, pal!", "Got the best deals anywhere!", "Pleasure doin' business!" },
    Human = { "Greetings!", "Well met!", "Light be with you.", "Hail, friend!", "Good day!" },
    Dwarf = { "Hail!", "Well met!", "Ho there!", "Mornin', lad!", "Aye, hello there!" },
    NightElf = { "Ishnu-ahláh.", "Greetings.", "Greetings, friend.", "Ishnu-dal-dieb." },
    Gnome = { "Salutations!", "Hello there!", "Greetings and salutations!", "Well, hello!" },
}

local FAREWELLS = {
    Orc = { "Lok'tar ogar!", "Victory or death!", "Lok'tar!", "Strength and honor!" },
    Tauren = { "Walk with the Earth Mother.", "May the eternal sun shine upon you.", "Winds be at your back." },
    Troll = { "Stay away from de voodoo.", "Later, mon.", "Walk with the loa, mon.", "Don't forget to stretch, mon." },
    Scourge = { "Victory for Sylvanas!", "Watch your back.", "Remember the Forsaken.", "Dark Lady watch over you." },
    BloodElf = { "Shorelle ahrán.", "Shorelle ahrán, friend.", "May the sun light your path.", "Farewell, traveler." },
    Goblin = { "Time is money, friend!", "Don't spend it all in one place!", "Catch ya later, pal!", "Keep it real, pal!" },
    Human = { "Farewell!", "Light be with you.", "Safe travels!", "Until next time!" },
    Dwarf = { "Keep yer feet on the ground.", "Farewell, lad!", "Off with ye!", "Mind yer step!" },
    NightElf = { "Elune be with you.", "May the stars guide you.", "Shorelle ahrán.", "Walk in the light of the moon." },
    Gnome = { "Keep your gears greased!", "Farewell!", "Mind the cogs!", "See you around!" },
}

local GREETINGS_TO = {
    Orc = { "Lok'tar, %s!", "Throm-ka, %s!" },
    Tauren = { "Greetings, %s.", "Peace be upon you, %s." },
    Troll = { "Hey, %s, mon!", "How ya doin', %s?" },
    Scourge = { "Greetings, %s.", "Ah, %s." },
    BloodElf = { "Bal'a dash, %s.", "Well met, %s." },
    Goblin = { "Time is money, %s!", "Hey there, %s!" },
    Human = { "Well met, %s!", "Hail, %s!", "Good day, %s!" },
    Dwarf = { "Hail, %s!", "Well met, %s!", "Aye, hello there, %s!" },
    NightElf = { "Ishnu-ahláh, %s.", "Greetings, %s." },
    Gnome = { "Salutations, %s!", "Hello there, %s!" },
}

local FAREWELLS_TO = {
    Orc = { "Lok'tar ogar, %s!", "Strength and honor, %s!" },
    Tauren = { "Walk with the Earth Mother, %s.", "Winds be at your back, %s." },
    Troll = { "Later, %s, mon.", "Walk with the loa, %s." },
    Scourge = { "Watch your back, %s.", "Farewell, %s." },
    BloodElf = { "Shorelle ahrán, %s.", "Farewell, %s." },
    Goblin = { "Catch ya later, %s!", "Pleasure doin' business, %s!" },
    Human = { "Farewell, %s!", "Safe travels, %s!" },
    Dwarf = { "Farewell, %s!", "Mind yer step, %s!" },
    NightElf = { "Elune be with you, %s.", "Shorelle ahrán, %s." },
    Gnome = { "See you around, %s!", "Keep your gears greased, %s!" },
}

VoiceText.GREETINGS = GREETINGS
VoiceText.FAREWELLS = FAREWELLS
VoiceText.GREETINGS_TO = GREETINGS_TO
VoiceText.FAREWELLS_TO = FAREWELLS_TO

local SALUTE_TABLES = {
    greet = GREETINGS,
    part = FAREWELLS,
    greetTo = GREETINGS_TO,
    partTo = FAREWELLS_TO,
}

local ASKING = {}
for word in ([[who what where when why how which whose whom can could would should will shall is are
    am was were do does did has have had anyone anybody someone somebody any wanna need]]):gmatch("%a+") do
    ASKING[word] = true
end

local CALLING = {}
for word in ([[go pull run stop help wait stack move kill focus now out back lust bloodlust heroism kick
    interrupt taunt heal dispel spread careful watch incoming hurry ready]]):gmatch("%a+") do
    CALLING[word] = true
end

local HELLO = {}
for word in ([[hi hello hey heya hiya hallo yo sup howdy greetings hail hai helo hellow heyo oi
    o/ \o]]):gmatch("%S+") do
    HELLO[word] = true
end

local BYE = {}
for word in ([[bye byebye cya cu gn gnight goodnight later laters cheers farewell ciao bb ttyl
    o/ \o]]):gmatch("%S+") do
    BYE[word] = true
end

local AUDIENCE_FILLER = {
    all = true, everyone = true, everybody = true, guys = true, folks = true, peeps = true,
    team = true, group = true, ppl = true, again = true, there = true, yall = true,
    ["y'all"] = true, night = true, now = true, all2 = true,
}

local SALUTE_NOISE = {
    lol = true, lul = true, haha = true, hehe = true, xd = true,
    [":)"] = true, [":d"] = true, ["<3"] = true,
}

local function detectSalutation(text)
    local words, typed = {}, {}
    for token in text:gmatch("%S+") do
        local word = token:lower():gsub("[,!%.%?]", "")
        if word ~= "" and not SALUTE_NOISE[word] then
            words[#words + 1] = word
            typed[#typed + 1] = (token:gsub("^[,!%.%?]+", ""):gsub("[,!%.%?]+$", ""))
        end
    end
    if #words == 0 or #words > 4 then return nil end

    local first, start = words[1], 2
    local kind = HELLO[first] and "greet" or BYE[first] and "part" or nil
    if first == "good" and (words[2] == "night" or words[2] == "bye") then
        kind, start = "part", 3
    elseif first == "see" and (words[2] == "ya" or words[2] == "you") then
        kind, start = "part", 3
    end
    if not kind then return nil end

    local targetName = nil
    for i = start, #words do
        local w = words[i]
        if not (AUDIENCE_FILLER[w] or HELLO[w] or BYE[w]
            or w == "ya" or w == "you" or w == "night" or w == "bye") then
            local validName = (i == #words) and (targetName == nil)
                and (#w <= 12) and (not w:find("%d"))
                and not (ASKING[w] or CALLING[w])
            if not validName then return nil end
            targetName = typed[i]
        end
    end
    return kind, targetName
end

function VoiceText.Salute(kind, race, targetName)
    local canonical = VoiceText.NormalizeRace(race)
    if not canonical then return nil end
    local bucket = (kind == "part" and "part" or "greet") .. (targetName and "To" or "")
    local list = SALUTE_TABLES[bucket] and SALUTE_TABLES[bucket][canonical]
    if not (list and #list > 0) then return nil end
    local picked = list[math.random(#list)]
    if picked and targetName then
        picked = picked:gsub("%%s", function() return targetName end)
    end
    return picked
end

-- ---------------------------------------------------------------------------
-- Addon announcement filter, punctuation, shouting, foreign script detection
-- ---------------------------------------------------------------------------

local ADDON_ANNOUNCEMENTS = {
    "^%s*{[^}]*}%s*Questie%s?:",
    "^%s*|T[^|]*|t%s*Questie%s?:",
    "^%s*Questie%s?:",
}

function VoiceText.IsAddonAnnouncement(text)
    if type(text) ~= "string" then return false end
    for _, pat in ipairs(ADDON_ANNOUNCEMENTS) do
        if text:find(pat) then return true end
    end
    return false
end

function VoiceText.AllCaps(text)
    local letters = text:gsub("[^%a]", "")
    return #letters >= 3 and letters == letters:upper()
end

function VoiceText.Unshout(text)
    text = text:lower()
    text = text:gsub("^(%s*)(%a)", function(space, letter) return space .. letter:upper() end)
    text = text:gsub("([%.!%?]%s+)(%a)", function(stop, letter) return stop .. letter:upper() end)
    text = text:gsub("%f[%a]i%f[%A]", "I")
    return text
end

function VoiceText.Exclaim(text)
    text = text:gsub("([^%.%d])%.(%s)", "%1!%2"):gsub("([^%.%d])%.$", "%1!")
    if not text:find("[!%?]%s*$") and not text:find("%.%.%.%s*$") and not text:find(UTF8_ELLIPSIS .. "%s*$") then
        text = text .. "!"
    end
    return text
end

function VoiceText.Punctuate(text)
    if text:find("[%.!%?:;]%s*$") or text:find(UTF8_ELLIPSIS .. "%s*$") or text:find("%)%s*$") then
        return text
    end
    local first = (text:match("^%s*([%a']+)") or ""):lower()
    local letters = text:gsub("[^%a]", "")
    local shouted = #letters >= 3 and letters == letters:upper()
    if ASKING[first] then return text .. "?" end
    if shouted or CALLING[first] then return text .. "!" end
    return text .. "."
end

function VoiceText.MostlyForeign(text)
    local latin, foreign = 0, 0
    for ch in text:gmatch("[%z\1-\127\194-\244][\128-\191]*") do
        local lead = ch:byte()
        if ch:find("^%a$") then
            latin = latin + 1
        elseif #ch == 2 and lead >= 0xC3 and lead <= 0xC9 then
            latin = latin + 1
        elseif #ch == 2 and lead >= 0xD0 and lead <= 0xD4 then
            foreign = foreign + 1
        elseif #ch == 3 and lead >= 0xE3 and lead <= 0xED then
            foreign = foreign + 1
        end
    end
    return foreign > latin
end

-- ---------------------------------------------------------------------------
-- WoW escape stripping, hyperlink name resolution, tidying & sanitization
-- ---------------------------------------------------------------------------

local function safeCall(fn, ...)
    if type(fn) ~= "function" then return nil end
    local ok, a, b = pcall(fn, ...)
    if ok then return a, b end
    return nil
end

local function nonEmptyStr(v)
    return type(v) == "string" and v ~= "" and v or nil
end

local function itemLinkName(id)
    local name = nonEmptyStr(_G.C_Item and safeCall(_G.C_Item.GetItemNameByID, id))
        or nonEmptyStr(safeCall(_G.GetItemInfo, id))
    if not name and _G.C_Item and _G.C_Item.RequestLoadItemDataByID then
        safeCall(_G.C_Item.RequestLoadItemDataByID, id)
    end
    return name
end

local function questLinkName(id)
    local log = _G.C_QuestLog
    local name = log and (
        nonEmptyStr(safeCall(log.GetTitleForQuestID, id))
        or nonEmptyStr(safeCall(log.GetQuestInfo, id))
    )
    if not name and log and log.RequestLoadQuestByID then
        safeCall(log.RequestLoadQuestByID, id)
    end
    return name
end

local function spellLinkName(id)
    return nonEmptyStr(_G.C_Spell and safeCall(_G.C_Spell.GetSpellName, id))
        or nonEmptyStr(safeCall(_G.GetSpellInfo, id))
end

local function achievementLinkName(id)
    local _, name = safeCall(_G.GetAchievementInfo, id)
    return nonEmptyStr(name)
end

local function currencyLinkName(id)
    local info = _G.C_CurrencyInfo and safeCall(_G.C_CurrencyInfo.GetCurrencyInfo, id)
    return type(info) == "table" and nonEmptyStr(info.name) or nil
end

local LINK_RESOLVERS = {
    item = itemLinkName,
    quest = questLinkName,
    spell = spellLinkName,
    enchant = spellLinkName,
    achievement = achievementLinkName,
    currency = currencyLinkName,
}

local function resolveLinkName(link, fallbackName)
    local kind, rawId = link:match("^(%a+):(%d+)")
    local fn = kind and LINK_RESOLVERS[kind:lower()]
    if fn then
        local resolved = fn(tonumber(rawId))
        if resolved then return resolved end
    end
    return fallbackName
end

local function squeeze(text)
    return (text:gsub("[\r\n\t]+", " "):gsub("[%c]", ""):gsub("%s+", " "):match("^%s*(.-)%s*$"))
end

function VoiceText.Plain(text, asIcons)
    if type(text) ~= "string" then return "" end
    text = text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|cn[^:]+:", ""):gsub("|r", "")
    if asIcons then
        text = text:gsub("|H.-|h%[?(.-)%]?|h", "%1")
    else
        text = text:gsub("|H(.-)|h%[?(.-)%]?|h", resolveLinkName)
    end
    text = text:gsub("|T.-|t", ""):gsub("|A.-|a", ""):gsub("|K.-|k", "")
    text = text:gsub("|n", " "):gsub("||", "|")

    local function formatIcon(idx)
        if not idx or not RAID_ICONS[idx] then return nil end
        return asIcons and ICON_TEXTURE:format(idx) or (" " .. RAID_ICONS[idx] .. " ")
    end

    text = text:gsub("{[rR][tT](%d)}", function(n) return formatIcon(tonumber(n)) end)
    text = text:gsub("{(%a+)}", function(name) return formatIcon(ICON_NAMES[name:lower()]) end)
    return text
end

function VoiceText.ProfanityFilterOn()
    if type(_G.GetCVarBool) ~= "function" then return false end
    local ok, on = pcall(_G.GetCVarBool, "profanityFilter")
    return ok and on and true or false
end

function VoiceText.Censor(text, sayWord)
    return (text:gsub("[!@#$%%^&*]+", function(run)
        if #run < 3 or not run:find("[@#$%%^&*]") then return nil end
        local first = run:sub(1, 1)
        if not run:find("[^" .. first:gsub("%p", "%%%0") .. "]") then return nil end
        return sayWord and " nasty word " or " "
    end))
end

local EMOTICONS = {
    ":)", ":-)", ":(", ":-(", ":D", ":-D", ":P", ":p", ":-P", ";)", ";-)", ";D",
    ":o", ":O", ":3", ":/", ":|", ":'(", "=)", "=D", "=(", "xD", "XD", "xd",
    "<3", "</3", "^^", "^_^", "-_-", "T_T", ";_;", "o/", "\\o/", "o7",
}

function VoiceText.Tidy(text)
    text = " " .. text .. " "
    for _, face in ipairs(EMOTICONS) do
        local pat = "(%s)" .. face:gsub("%p", "%%%0") .. "(%s)"
        for _ = 1, 2 do
            text = text:gsub(pat, "%1%2")
        end
    end
    text = text:gsub("[!?][!?1]*", function(run)
        if #run == 1 then return nil end
        return run:find("?", 1, true) and "?" or "!"
    end)
    text = text:gsub("([!?])[.,]+", "%1"):gsub("[.,]+([!?])", "%1")
    text = text:gsub("%.%.%.+", "\001"):gsub("%.%.", "."):gsub("\001", "..."):gsub(",,+", ",")
    text = text:gsub("[~*^_]", " ")

    local symbols = {}
    for sym in text:gmatch("[^%w%s.!?\128-\255]") do
        symbols[sym] = true
    end
    for sym in pairs(symbols) do
        local one = "%" .. sym
        local repl = (sym:gsub("%%", "%%%%"))
        text = text:gsub(one .. one .. one .. "+", " "):gsub(one .. one, repl)
    end
    return text
end

function VoiceText.Unmarked(text)
    return (text:gsub("[<>]", " "):gsub("&", " and "))
end

function VoiceText.Words(display)
    local words = {}
    if type(display) ~= "string" then return words end
    for word in display:gmatch("%S+") do
        words[#words + 1] = word
    end
    return words
end

-- ---------------------------------------------------------------------------
-- Full chat-cleaning pipeline
-- ---------------------------------------------------------------------------

function VoiceText.Clean(raw, speaker, kind, opts)
    if type(raw) ~= "string" or raw == "" then return nil end
    if VoiceText.IsAddonAnnouncement(raw) then return nil end

    opts = type(opts) == "table" and opts or {}
    local display = squeeze(VoiceText.Plain(raw, true))
    local spoken = VoiceText.Plain(raw, false)
    if display == "" or spoken == "" then return nil end

    if opts.skipForeign ~= false and VoiceText.MostlyForeign(spoken) then
        return nil
    end

    local shoutEnabled = opts.shout ~= false
    local capitals = shoutEnabled and VoiceText.AllCaps(spoken)
    local shout = capitals or (shoutEnabled and kind == "yell")

    if opts.greetings ~= false then
        local race = type(speaker) == "table" and speaker.race
            or (type(speaker) == "string" and speaker)
            or nil
        if race then
            local saluteKind, targetName = detectSalutation(squeeze(spoken))
            if saluteKind then
                local salute = VoiceText.Salute(saluteKind, race, targetName)
                if salute then
                    return squeeze(VoiceText.Unmarked(salute)), display
                end
            end
        end
    end

    spoken = spoken:gsub("https?://%S+", " a link "):gsub("www%.%S+", " a link ")

    local censoredMode = opts.censored or "auto"
    local sayNasty = (censoredMode == "say")
        or (censoredMode == "auto" and VoiceText.ProfanityFilterOn())
    spoken = VoiceText.Censor(spoken, sayNasty)

    if opts.tidy ~= false then
        spoken = VoiceText.Tidy(spoken)
    else
        spoken = spoken:gsub("([!?.,])[!?.,]+", "%1")
    end

    spoken = VoiceText.Replace(spoken, opts.replacements)
    -- Expand compact WoW numbers/currency/level tokens (e.g. 5g, 10s, 20c, lv12, 5k, x3).
    spoken = spoken:gsub("%f[%w][Ll][Vv][Ll]?(%d+)%f[%W]", "level %1")
    spoken = spoken:gsub("%f[%w](%d+)[Gg]%f[%W]", "%1 gold")
    spoken = spoken:gsub("%f[%w](%d+)[Ss]%f[%W]", "%1 silver")
    spoken = spoken:gsub("%f[%w](%d+)[Cc]%f[%W]", "%1 copper")
    spoken = spoken:gsub("%f[%w](%d+)[Kk]%f[%W]", "%1 thousand")
    spoken = spoken:gsub("%f[%w][Xx](%d+)%f[%W]", "times %1")
    if capitals then
        spoken = VoiceText.Unshout(spoken)
    end
    spoken = VoiceText.Unmarked(spoken)

    local before
    repeat
        before = spoken
        spoken = spoken:gsub("(%a)%1%1", "%1%1")
    until spoken == before

    spoken = squeeze(spoken):gsub("%s+([!?.,;:])", "%1")
    if spoken == "" or not spoken:find("[%w\128-\255]") then
        return nil
    end

    if #spoken > MAX_SPOKEN then
        local cut = spoken:sub(1, MAX_SPOKEN)
        local trimmed = cut:gsub("%s+%S*$", "")
        if #trimmed >= 60 then cut = trimmed end
        spoken = cut:gsub("[,;:%-%s]+$", "") .. "..."
    end

    if opts.punctuation ~= false then
        spoken = VoiceText.Punctuate(spoken)
    end
    if shout then
        spoken = VoiceText.Exclaim(spoken)
    end

    return spoken, display
end

-- ---------------------------------------------------------------------------
-- Multi-sentence splitter for fast companion speech playback
-- ---------------------------------------------------------------------------

local ABBREV = {
    mr = true, mrs = true, ms = true, dr = true, st = true, lv = true,
    vs = true, jr = true, sr = true, prof = true, etc = true,
}

local function splitLongClause(seg, out)
    local cur = seg
    while #cur > MAX_SEGMENT_CHARS do
        local bestPos = nil
        local bestScore = 999999
        local target = math.min(105, math.floor(#cur / 2))

        -- Prefer splitting after ', ' or '; ' or ': ' within a comfortable window
        local searchStart = 1
        while true do
            local s, e = cur:find("[,;:]%s+", searchStart)
            if not s then break end
            local leftLen = s
            local rightLen = #cur - e
            if leftLen >= 30 and leftLen <= MAX_SEGMENT_CHARS and rightLen >= MIN_SEGMENT_CHARS then
                local score = math.abs(leftLen - target)
                if cur:sub(s, s) == ";" then score = score - 12 end
                if score < bestScore then
                    bestScore = score
                    bestPos = e
                end
            end
            searchStart = e + 1
        end

        if bestPos then
            local left = squeeze(cur:sub(1, bestPos))
            local right = squeeze(cur:sub(bestPos + 1))
            if left ~= "" and right ~= "" then
                out[#out + 1] = left
                cur = right
            else
                break
            end
        else
            -- Fallback: break on the last space <= 130 chars
            local cut = cur:sub(1, 130)
            local sp = cut:match("^.*()%s")
            if sp and sp >= 40 and (#cur - sp) >= MIN_SEGMENT_CHARS then
                out[#out + 1] = squeeze(cur:sub(1, sp - 1))
                cur = squeeze(cur:sub(sp + 1))
            else
                break
            end
        end
    end
    if cur ~= "" then
        out[#out + 1] = cur
    end
end

function VoiceText.SplitSentences(text)
    if type(text) ~= "string" then return {} end
    local clean = squeeze(text)
    if clean == "" then return {} end
    -- Keep natural 1-2 sentence replies as one smooth utterance so TTS keeps
    -- continuous prosody with zero stop/start seam between sentences.
    if #clean <= 175 then
        return { clean }
    end

    -- Protect common abbreviations so "Lv. 15" or "Dr. Boom" does not split.
    local protected = clean:gsub("(%a+)%.(%s+)", function(word, sp)
        if #word == 1 or ABBREV[word:lower()] then
            return word .. "\002" .. sp
        end
        return word .. "." .. sp
    end)

    -- Mark sentence boundaries on ASCII [.!?] and UTF-8 ellipsis.
    protected = protected:gsub("([%.!%?][\"'%)%]]*)%s+", "%1\001")
    protected = protected:gsub("(" .. UTF8_ELLIPSIS .. "[\"'%)%]]*)%s+", "%1\001")
    protected = protected:gsub("\002", ".")

    local rawSegs = {}
    for chunk in (protected .. "\001"):gmatch("(.-)\001") do
        local s = squeeze(chunk)
        if s ~= "" then
            rawSegs[#rawSegs + 1] = s
        end
    end

    if #rawSegs == 0 then
        return { clean }
    end

    -- Break overly long run-on segments at clause boundaries.
    local segs = {}
    for _, seg in ipairs(rawSegs) do
        if #seg > MAX_SEGMENT_CHARS then
            splitLongClause(seg, segs)
        else
            segs[#segs + 1] = seg
        end
    end

    -- Merge tiny (<18 char) fragments with a neighbor.
    local i = 1
    while i <= #segs and #segs > 1 do
        if #segs[i] < MIN_SEGMENT_CHARS then
            if i == 1 then
                segs[2] = segs[1] .. " " .. segs[2]
                table.remove(segs, 1)
            elseif i == #segs then
                segs[i - 1] = segs[i - 1] .. " " .. segs[i]
                table.remove(segs, i)
                i = i - 1
            else
                local prevCombined = #segs[i - 1] + 1 + #segs[i]
                local nextCombined = #segs[i] + 1 + #segs[i + 1]
                if prevCombined <= MAX_SEGMENT_CHARS and prevCombined <= nextCombined then
                    segs[i - 1] = segs[i - 1] .. " " .. segs[i]
                    table.remove(segs, i)
                else
                    segs[i + 1] = segs[i] .. " " .. segs[i + 1]
                    table.remove(segs, i)
                end
            end
        else
            i = i + 1
        end
    end

    -- Cap at MAX_SEGMENTS (6), preserving segment 1 for fast initial playback.
    while #segs > MAX_SEGMENTS do
        local bestIdx = 2
        local bestLen = #segs[2] + #segs[3]
        for j = 2, #segs - 1 do
            local combined = #segs[j] + #segs[j + 1]
            if combined < bestLen then
                bestLen = combined
                bestIdx = j
            end
        end
        segs[bestIdx] = segs[bestIdx] .. " " .. segs[bestIdx + 1]
        table.remove(segs, bestIdx + 1)
    end

    return segs
end
