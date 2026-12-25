-- SPDX-License-Identifier: MIT
-- Minimalist floating popup loot stream beside the character (inspired by
-- OneForAll's loot feed). Renders crisp square item icons with shadowed
-- "+[qty ]Item Name" rows that glide in, stack smoothly, and fade out.
-- Mouse-through by default so reticle mouselook and targeting are never blocked.
local _, ns = ...
local Stream = {}
ns.LootStream = Stream

local FRAME_NAME = 'SquanchOnLootStream'
local DEFAULT_X, DEFAULT_Y = 220, -10
local ANCHOR_W = 280
local FALLBACK_ICON = 'Interface\\Icons\\INV_Misc_QuestionMark'
local ICON_GOLD   = 'Interface\\Icons\\INV_Misc_Coin_02'
local ICON_SILVER = 'Interface\\Icons\\INV_Misc_Coin_04'
local ICON_COPPER = 'Interface\\Icons\\INV_Misc_Coin_06'

Stream.defaults = {
    enabled = true,
    showMoney = true,
    showPushed = true,
    showCrafted = true,
    showCurrency = true,
    minQuality = 0,
    mergeDuplicates = false,
    grow = 'up',
    iconSize = 24,
    fontSize = 14,
    spacing = 4,
    maxRows = 6,
    holdTime = 4.0,
    fadeTime = 0.8,
    qualityColors = true,
    qualityBorders = true,
    tooltips = false,
}

local QUALITY_COLORS = {
    [0] = { 0.62, 0.62, 0.62 }, -- Poor
    [1] = { 1.00, 1.00, 1.00 }, -- Common (crisp white)
    [2] = { 0.12, 1.00, 0.00 }, -- Uncommon
    [3] = { 0.22, 0.62, 1.00 }, -- Rare (legible over dark terrain)
    [4] = { 0.76, 0.38, 1.00 }, -- Epic
    [5] = { 1.00, 0.50, 0.00 }, -- Legendary
    [6] = { 0.90, 0.80, 0.50 }, -- Artifact
    [7] = { 0.00, 0.80, 1.00 }, -- Heirloom
}
local MONEY_COLOR = { 1.00, 0.84, 0.28 }
local CURRENCY_COLOR = { 0.96, 0.88, 0.56 }

local anchor, driver
local active = {}
local pool = {}
local previewRows = {}
local pendingIcons = {} -- itemID -> { entry, ... }
local patternsBuilt = false
local lootPatterns = {}
local currencyPatterns = {}
local moneyPatterns = {}
local layoutHooked = false
local themeHooked = false

local function isSecret(v)
    return _G.issecretvalue and _G.issecretvalue(v) or false
end

local function safeStr(v)
    if isSecret(v) or type(v) ~= 'string' then return nil end
    return v
end

local function safeNum(v)
    if isSecret(v) or type(v) ~= 'number' then return nil end
    if v ~= v or v == math.huge or v == -math.huge then return nil end
    return v
end

function Stream:Settings()
    if ns.db then
        if type(ns.db.lootStream) ~= 'table' then ns.db.lootStream = {} end
        return ns.db.lootStream
    end
    self._fallback = self._fallback or {}
    return self._fallback
end

function Stream:Setting(key)
    local db = self:Settings()
    if db[key] ~= nil then return db[key] end
    return self.defaults[key]
end

local function resolveFontPath()
    if ns.UnitFrames and ns.UnitFrames.db and ns.UnitFrames.Font then
        local path = ns.UnitFrames:Font(ns.UnitFrames.db.font)
        if path then return path end
    end
    if ns.Media and ns.Media.Resolve then
        local path = ns.Media:Resolve('font', 'PT Sans Narrow')
        if path then return path end
    end
    return _G.STANDARD_TEXT_FONT or 'Fonts\\FRIZQT__.TTF'
end

local function rowHeight()
    local icon = tonumber(Stream:Setting('iconSize')) or 24
    local font = tonumber(Stream:Setting('fontSize')) or 14
    return math.max(icon, font + 4)
end

local function rowStep()
    return rowHeight() + (tonumber(Stream:Setting('spacing')) or 4)
end

local function anchorHeight()
    local maxRows = math.max(3, tonumber(Stream:Setting('maxRows')) or 6)
    return math.max(80, maxRows * rowStep() - (tonumber(Stream:Setting('spacing')) or 4))
end

local function qualityRGB(quality)
    if not Stream:Setting('qualityColors') then
        return 1, 1, 1
    end
    local c = QUALITY_COLORS[quality]
    if c then return c[1], c[2], c[3] end
    if _G.C_Item and type(_G.C_Item.GetItemQualityColor) == 'function' and quality ~= nil then
        local ok, r, g, b = pcall(_G.C_Item.GetItemQualityColor, quality)
        if ok and safeNum(r) and safeNum(g) and safeNum(b) then
            return r, g, b
        end
    end
    return 1, 1, 1
end

local function borderRGB(quality, kind)
    if kind == 'money' then
        return 0.65, 0.52, 0.18, 0.90
    end
    if kind == 'currency' then
        return 0.60, 0.54, 0.32, 0.90
    end
    if Stream:Setting('qualityBorders') and type(quality) == 'number' and quality >= 2 then
        local r, g, b = qualityRGB(quality)
        return r, g, b, 0.95
    end
    return 0.08, 0.08, 0.08, 0.92
end

-- Convert a Blizzard global format string (e.g. "You receive loot: %sx%d.")
-- into a Lua match pattern + argument order list.
local function compileFormat(globalName)
    local fmt = _G[globalName]
    if type(fmt) ~= 'string' or fmt == '' then return nil end
    local order = {}
    local pattern = fmt:gsub('([%^%$%(%)%%%.%[%]%*%+%-%?])', function(ch)
        if ch == '%' then return '%' end
        return '%' .. ch
    end)
    -- Replace positional (%1$s, %2$d) and sequential (%s, %d) placeholders.
    pattern = pattern:gsub('%%(%d+)%$([sd])', function(idx, kind)
        order[#order + 1] = { idx = tonumber(idx), kind = kind }
        return kind == 'd' and '(%d+)' or '(.+)'
    end)
    pattern = pattern:gsub('%%([sd])', function(kind)
        order[#order + 1] = { idx = #order + 1, kind = kind }
        return kind == 'd' and '(%d+)' or '(.+)'
    end)
    -- Escape any remaining literal % signs (e.g. %%).
    pattern = pattern:gsub('%%%%', '%%%%')
    if #order == 0 then return nil end
    return '^' .. pattern .. '$', order
end

local function buildPatterns()
    if patternsBuilt then return end
    patternsBuilt = true

    local lootDefs = {
        { 'LOOT_ITEM_SELF_MULTIPLE',       'loot',    true },
        { 'LOOT_ITEM_SELF',                'loot',    false },
        { 'LOOT_ITEM_BONUS_ROLL_SELF_MULTIPLE', 'loot', true },
        { 'LOOT_ITEM_BONUS_ROLL_SELF',     'loot',    false },
        { 'LOOT_ITEM_PUSHED_SELF_MULTIPLE','pushed',  true },
        { 'LOOT_ITEM_PUSHED_SELF',         'pushed',  false },
        { 'LOOT_ITEM_CREATED_SELF_MULTIPLE','crafted', true },
        { 'LOOT_ITEM_CREATED_SELF',        'crafted', false },
    }
    for _, def in ipairs(lootDefs) do
        local pat, order = compileFormat(def[1])
        if pat then
            lootPatterns[#lootPatterns + 1] = {
                pattern = pat,
                order = order,
                source = def[2],
                multi = def[3],
            }
        end
    end

    local currDefs = {
        { 'CURRENCY_GAINED_MULTIPLE',       true },
        { 'CURRENCY_GAINED_MULTIPLE_BONUS', true },
        { 'CURRENCY_GAINED',                false },
    }
    for _, def in ipairs(currDefs) do
        local pat, order = compileFormat(def[1])
        if pat then
            currencyPatterns[#currencyPatterns + 1] = {
                pattern = pat,
                order = order,
                multi = def[2],
            }
        end
    end

    local function coinPat(globalName, fallback)
        local fmt = _G[globalName]
        if type(fmt) == 'string' and fmt ~= '' then
            local p = fmt:gsub('([%^%$%(%)%%%.%[%]%*%+%-%?])', function(ch)
                return ch == '%' and '%' or ('%' .. ch)
            end)
            p = p:gsub('%%d', '(%%d+)')
            if p:find('(%d+)', 1, true) then return p end
        end
        return fallback
    end
    moneyPatterns.gold   = coinPat('GOLD_AMOUNT', '(%d+)%s*[Gg]old')
    moneyPatterns.silver = coinPat('SILVER_AMOUNT', '(%d+)%s*[Ss]ilver')
    moneyPatterns.copper = coinPat('COPPER_AMOUNT', '(%d+)%s*[Cc]opper')
    moneyPatterns.goldTex   = coinPat('GOLD_AMOUNT_TEXTURE', '(%d+)%s*|T[^|]*Gold[^|]*|t')
    moneyPatterns.silverTex = coinPat('SILVER_AMOUNT_TEXTURE', '(%d+)%s*|T[^|]*Silver[^|]*|t')
    moneyPatterns.copperTex = coinPat('COPPER_AMOUNT_TEXTURE', '(%d+)%s*|T[^|]*Copper[^|]*|t')
end

local function parseColorQuality(hex)
    if type(hex) ~= 'string' then return nil end
    hex = hex:lower()
    if hex == 'ff9d9d9d' then return 0 end
    if hex == 'ffffffff' then return 1 end
    if hex == 'ff1eff00' then return 2 end
    if hex == 'ff0070dd' then return 3 end
    if hex == 'ffa335ee' then return 4 end
    if hex == 'ffff8000' then return 5 end
    if hex == 'ffe6cc80' then return 6 end
    if hex == 'ff00ccff' then return 7 end
    return nil
end

local function resolveItemMeta(link)
    if type(link) ~= 'string' or link == '' then return nil end
    local itemID = tonumber(link:match('|Hitem:(%d+):'))
    local colorHex, linkName = link:match('|c(%x%x%x%x%x%x%x%x)|Hitem:[^|]+|h%[(.-)%]|h|r')
    if not linkName then
        linkName = link:match('|Hitem:[^|]+|h%[(.-)%]|h')
    end

    local name, quality, icon
    if _G.C_Item and type(_G.C_Item.GetItemInfo) == 'function' then
        local ok, n, _, q, _, _, _, _, _, _, tex = pcall(_G.C_Item.GetItemInfo, link)
        if ok then
            name = safeStr(n)
            quality = safeNum(q)
            icon = (not isSecret(tex) and tex and tex ~= 0) and tex or nil
        end
    elseif type(_G.GetItemInfo) == 'function' then
        local ok, n, _, q, _, _, _, _, _, _, tex = pcall(_G.GetItemInfo, link)
        if ok then
            name = safeStr(n)
            quality = safeNum(q)
            icon = (not isSecret(tex) and tex and tex ~= 0) and tex or nil
        end
    end

    if not icon and itemID then
        if _G.C_Item and type(_G.C_Item.GetItemIconByID) == 'function' then
            local ok, tex = pcall(_G.C_Item.GetItemIconByID, itemID)
            if ok and not isSecret(tex) and tex and tex ~= 0 then icon = tex end
        elseif type(_G.GetItemIcon) == 'function' then
            local ok, tex = pcall(_G.GetItemIcon, itemID)
            if ok and not isSecret(tex) and tex and tex ~= 0 then icon = tex end
        end
    end

    if quality == nil and itemID and _G.C_Item and type(_G.C_Item.GetItemQualityByID) == 'function' then
        local ok, q = pcall(_G.C_Item.GetItemQualityByID, itemID)
        if ok and safeNum(q) ~= nil then quality = q end
    end

    name = name or linkName
    if not name or name == '' then return nil end
    if quality == nil then
        quality = parseColorQuality(colorHex) or 1
    end

    local needsLoad = false
    if not icon and itemID and _G.C_Item and type(_G.C_Item.RequestLoadItemDataByID) == 'function' then
        pcall(_G.C_Item.RequestLoadItemDataByID, itemID)
        needsLoad = true
    end

    return {
        kind = 'item',
        itemID = itemID,
        link = link,
        name = name,
        quality = quality,
        icon = icon or FALLBACK_ICON,
        needsLoad = needsLoad,
    }
end

local function styleRow(row)
    local iconSz = tonumber(Stream:Setting('iconSize')) or 24
    local fontSz = tonumber(Stream:Setting('fontSize')) or 14
    local h = rowHeight()
    row:SetSize(ANCHOR_W, h)
    row.iconBox:SetSize(iconSz, iconSz)
    row.text:SetFont(resolveFontPath(), fontSz, 'OUTLINE')
    row.text:SetShadowOffset(1.2, -1.2)
    row.text:SetShadowColor(0, 0, 0, 0.92)
    row.text:ClearAllPoints()
    row.text:SetPoint('LEFT', row.iconBox, 'RIGHT', 8, 0)
    local allowTip = Stream:Setting('tooltips') == true
    row:EnableMouse(allowTip)
end

local function createRow(parent)
    local row = CreateFrame('Frame', nil, parent)
    row:SetSize(ANCHOR_W, rowHeight())
    row:EnableMouse(false)

    local iconBox = CreateFrame('Frame', nil, row)
    iconBox:SetPoint('LEFT', row, 'LEFT', 0, 0)
    iconBox:SetSize(24, 24)
    row.iconBox = iconBox

    local outer = iconBox:CreateTexture(nil, 'BACKGROUND')
    outer:SetAllPoints()
    outer:SetColorTexture(0, 0, 0, 0.92)
    row.outer = outer

    local border = iconBox:CreateTexture(nil, 'BORDER')
    border:SetPoint('TOPLEFT', 1, -1)
    border:SetPoint('BOTTOMRIGHT', -1, 1)
    border:SetColorTexture(0.08, 0.08, 0.08, 0.92)
    row.border = border

    local icon = iconBox:CreateTexture(nil, 'ARTWORK')
    icon:SetPoint('TOPLEFT', 2, -2)
    icon:SetPoint('BOTTOMRIGHT', -2, 2)
    icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    row.icon = icon

    local text = row:CreateFontString(nil, 'OVERLAY')
    text:SetJustifyH('LEFT')
    text:SetWordWrap(false)
    row.text = text

    row:SetScript('OnEnter', function(self)
        if not Stream:Setting('tooltips') then return end
        if _G.IsMouselooking and _G.IsMouselooking() then return end
        local entry = self._entry
        if not (entry and entry.link and _G.GameTooltip) then return end
        entry.hovered = true
        _G.GameTooltip:SetOwner(self, 'ANCHOR_LEFT')
        pcall(_G.GameTooltip.SetHyperlink, _G.GameTooltip, entry.link)
        _G.GameTooltip:Show()
    end)
    row:SetScript('OnLeave', function(self)
        if self._entry then self._entry.hovered = false end
        if _G.GameTooltip and _G.GameTooltip:GetOwner() == self then
            _G.GameTooltip:Hide()
        end
    end)

    styleRow(row)
    row:Hide()
    return row
end

local function acquireRow()
    local row = table.remove(pool)
    if not row then
        row = createRow(anchor)
    else
        styleRow(row)
    end
    return row
end

local function releaseRow(row)
    if not row then return end
    if _G.GameTooltip and _G.GameTooltip:GetOwner() == row then
        _G.GameTooltip:Hide()
    end
    row._entry = nil
    row:Hide()
    pool[#pool + 1] = row
end

local function formatEntryText(entry)
    if entry.kind == 'money' then
        return '+' .. entry.name
    end
    local count = entry.count or 1
    if count > 1 then
        return string.format('+%d %s', count, entry.name)
    end
    return '+' .. entry.name
end

local function paintEntry(entry)
    local row = entry.row
    if not row then return end
    row.icon:SetTexture(entry.icon or FALLBACK_ICON)
    local br, bg, bb, ba = borderRGB(entry.quality, entry.kind)
    row.border:SetColorTexture(br, bg, bb, ba)
    local r, g, b
    if entry.kind == 'money' then
        r, g, b = MONEY_COLOR[1], MONEY_COLOR[2], MONEY_COLOR[3]
    elseif entry.kind == 'currency' then
        r, g, b = CURRENCY_COLOR[1], CURRENCY_COLOR[2], CURRENCY_COLOR[3]
    else
        r, g, b = qualityRGB(entry.quality)
    end
    row.text:SetTextColor(r, g, b, 1)
    row.text:SetText(formatEntryText(entry))
end

local function ensureAnchor()
    if anchor then return anchor end
    anchor = CreateFrame('Frame', FRAME_NAME, _G.UIParent)
    anchor:SetFrameStrata('MEDIUM')
    anchor:SetFrameLevel(20)
    anchor:SetSize(ANCHOR_W, anchorHeight())
    anchor:SetPoint('CENTER', _G.UIParent, 'CENTER', DEFAULT_X, DEFAULT_Y)
    anchor:EnableMouse(false)
    Stream.frame = anchor

    driver = CreateFrame('Frame', nil, anchor)
    return anchor
end

local function placeRow(row, xOff, yOff)
    local growDown = Stream:Setting('grow') == 'down'
    row:ClearAllPoints()
    if growDown then
        row:SetPoint('TOPLEFT', anchor, 'TOPLEFT', xOff, -yOff)
    else
        row:SetPoint('BOTTOMLEFT', anchor, 'BOTTOMLEFT', xOff, yOff)
    end
end

local function onUpdate(_, elapsed)
    local dt = math.min(math.max(elapsed or 0, 0), 0.1)
    local now = GetTime()
    local step = rowStep()
    local enterDur = 0.18
    local holdTime = tonumber(Stream:Setting('holdTime')) or 4.0
    local fadeTime = math.max(0.1, tonumber(Stream:Setting('fadeTime')) or 0.8)
    local growDown = Stream:Setting('grow') == 'down'
    local smooth = 1 - math.exp(-dt / 0.08)

    local slotIndex = 0
    for i = #active, 1, -1 do
        local entry = active[i]
        -- Newest item sits at slot 0; older items glide up (or down).
        entry.targetY = slotIndex * step
        slotIndex = slotIndex + 1

        if entry.y == nil then
            entry.y = entry.targetY
        else
            entry.y = entry.y + (entry.targetY - entry.y) * smooth
        end

        local age = now - entry.bornAt
        local alpha = 1
        local xOff = 0
        local driftY = 0

        if age < enterDur then
            local t = age / enterDur
            local inv = 1 - t
            local ease = 1 - inv * inv * inv
            alpha = ease
            xOff = 14 * (1 - ease)
        else
            if entry.hovered then
                entry.fadeAt = math.max(entry.fadeAt, now + 0.5)
            end
            local fadeStart = entry.fadeAt or (entry.bornAt + holdTime)
            if now >= fadeStart then
                local fd = entry.fastFade or fadeTime
                local ft = (now - fadeStart) / fd
                if ft >= 1 then
                    releaseRow(entry.row)
                    table.remove(active, i)
                    alpha = nil
                else
                    alpha = 1 - ft
                    driftY = 10 * ft
                end
            end
        end

        if alpha ~= nil and entry.row then
            entry.row:SetAlpha(alpha)
            local yFinal = entry.y + (growDown and driftY or driftY)
            placeRow(entry.row, xOff, yFinal)
        end
    end

    if #active == 0 then
        driver:SetScript('OnUpdate', nil)
    end
end

local function wakeDriver()
    if driver and not driver:GetScript('OnUpdate') then
        driver:SetScript('OnUpdate', onUpdate)
    end
end

function Stream:Push(meta, count)
    if not self:Setting('enabled') or type(meta) ~= 'table' or not meta.name then return end
    ensureAnchor()
    local qty = math.max(1, tonumber(count) or 1)
    local now = GetTime()
    local holdTime = tonumber(self:Setting('holdTime')) or 4.0

    -- Optional duplicate merging for rapid pickups of the same item/currency.
    if self:Setting('mergeDuplicates') and meta.kind ~= 'money' then
        local matchKey = (meta.kind or 'item') .. ':' .. tostring(meta.itemID or meta.currencyID or meta.name)
        for i = #active, 1, -1 do
            local existing = active[i]
            if existing.mergeKey == matchKey and not existing.fastFade and now < (existing.fadeAt or 0) then
                existing.count = (existing.count or 1) + qty
                existing.fadeAt = now + holdTime
                if meta.icon and meta.icon ~= FALLBACK_ICON then existing.icon = meta.icon end
                paintEntry(existing)
                return
            end
        end
    end

    -- If over max visible rows, gently accelerate fade-out of oldest live rows.
    local maxRows = math.max(1, tonumber(self:Setting('maxRows')) or 6)
    local liveCount = 0
    for i = #active, 1, -1 do
        if not active[i].fastFade then liveCount = liveCount + 1 end
    end
    local overflow = (liveCount + 1) - maxRows
    if overflow > 0 then
        for i = 1, #active do
            if overflow <= 0 then break end
            if not active[i].fastFade then
                active[i].fadeAt = math.min(active[i].fadeAt or now, now)
                active[i].fastFade = 0.25
                overflow = overflow - 1
            end
        end
    end

    local row = acquireRow()
    local entry = {
        kind = meta.kind or 'item',
        itemID = meta.itemID,
        currencyID = meta.currencyID,
        link = meta.link,
        name = meta.name,
        quality = meta.quality,
        icon = meta.icon or FALLBACK_ICON,
        count = qty,
        mergeKey = (meta.kind or 'item') .. ':' .. tostring(meta.itemID or meta.currencyID or meta.name),
        bornAt = now,
        fadeAt = now + holdTime,
        y = 0,
        targetY = 0,
        row = row,
    }
    row._entry = entry
    paintEntry(entry)
    row:SetAlpha(0)
    placeRow(row, 14, 0)
    row:Show()
    active[#active + 1] = entry

    if meta.needsLoad and meta.itemID then
        local bucket = pendingIcons[meta.itemID]
        if not bucket then bucket = {}; pendingIcons[meta.itemID] = bucket end
        bucket[#bucket + 1] = entry
    end

    wakeDriver()
end

function Stream:Clear()
    for i = #active, 1, -1 do
        releaseRow(active[i].row)
        active[i] = nil
    end
    if driver then driver:SetScript('OnUpdate', nil) end
end

local function clearPreview()
    for i = #previewRows, 1, -1 do
        previewRows[i]:Hide()
    end
end

local function showPreview()
    ensureAnchor()
    clearPreview()
    local samples = {
        { kind = 'item', name = "Invader's Scourgestone", quality = 1, count = 1, icon = 'Interface\\Icons\\INV_Jewelry_Talisman_14' },
        { kind = 'item', name = 'Runecloth',              quality = 1, count = 3, icon = 'Interface\\Icons\\INV_Fabric_PurpleFire_01' },
        { kind = 'item', name = 'Runecloth',              quality = 1, count = 1, icon = 'Interface\\Icons\\INV_Fabric_PurpleFire_01' },
    }
    local step = rowStep()
    for i = 1, #samples do
        local row = previewRows[i]
        if not row then
            row = createRow(anchor)
            previewRows[i] = row
        else
            styleRow(row)
        end
        local s = samples[i]
        s.row = row
        paintEntry(s)
        row:SetAlpha(0.95)
        placeRow(row, 0, (#samples - i) * step)
        row:Show()
    end
end

function Stream:ApplyLayout()
    ensureAnchor()
    anchor:SetSize(ANCHOR_W, anchorHeight())
    if ns.LayoutTargets and ns.LayoutTargets.ApplyScale then
        ns.LayoutTargets:ApplyScale('loot_stream', anchor)
    end
    for i = 1, #active do
        styleRow(active[i].row)
        paintEntry(active[i])
    end
    if ns.LayoutEditor and ns.LayoutEditor.active then
        showPreview()
    end
end

function Stream:Apply()
    ensureAnchor()
    if not self:Setting('enabled') then
        self:Clear()
    end
    self:ApplyLayout()
end

function Stream:ResetPosition()
    if InCombatLockdown() then return end
    ensureAnchor()
    if ns.LayoutEditor then
        ns.LayoutEditor:Store('loot_stream', nil)
    end
    anchor:SetScale(1)
    anchor:ClearAllPoints()
    anchor:SetPoint('CENTER', _G.UIParent, 'CENTER', DEFAULT_X, DEFAULT_Y)
    self:ApplyLayout()
end

function Stream:Test()
    if not self:Setting('enabled') then
        self:Settings().enabled = true
    end
    ensureAnchor()
    local demos = {
        { delay = 0.00, meta = { kind = 'item',  name = 'Runecloth',              quality = 1, icon = 'Interface\\Icons\\INV_Fabric_PurpleFire_01' }, count = 1 },
        { delay = 0.18, meta = { kind = 'item',  name = 'Runecloth',              quality = 1, icon = 'Interface\\Icons\\INV_Fabric_PurpleFire_01' }, count = 3 },
        { delay = 0.36, meta = { kind = 'item',  name = "Invader's Scourgestone", quality = 1, icon = 'Interface\\Icons\\INV_Jewelry_Talisman_14' }, count = 1 },
        { delay = 0.56, meta = { kind = 'item',  name = 'Traveler\'s Backpack',   quality = 2, icon = 'Interface\\Icons\\INV_Misc_Bag_08' }, count = 1 },
        { delay = 0.78, meta = { kind = 'money', name = '1s 42c',                 quality = 1, icon = ICON_SILVER }, count = 1 },
    }
    for _, item in ipairs(demos) do
        if item.delay == 0 then
            self:Push(item.meta, item.count)
        elseif _G.C_Timer and _G.C_Timer.After then
            _G.C_Timer.After(item.delay, function()
                self:Push(item.meta, item.count)
            end)
        end
    end
end

local function handleChatLoot(msg)
    msg = safeStr(msg)
    if not msg or msg == '' then return end
    buildPatterns()

    for _, def in ipairs(lootPatterns) do
        local a, b = msg:match(def.pattern)
        if a then
            if def.source == 'pushed' and not Stream:Setting('showPushed') then return end
            if def.source == 'crafted' and not Stream:Setting('showCrafted') then return end
            local vals = { a, b }
            local link, qty
            for idx, spec in ipairs(def.order) do
                if spec.kind == 'd' then
                    qty = tonumber(vals[idx])
                elseif not link then
                    link = vals[idx]
                end
            end
            if not link then return end
            local meta = resolveItemMeta(link)
            if not meta then return end
            local minQ = tonumber(Stream:Setting('minQuality')) or 0
            if (meta.quality or 1) < minQ then return end
            Stream:Push(meta, qty or 1)
            return
        end
    end
end

local function handleChatMoney(msg)
    if not Stream:Setting('showMoney') then return end
    msg = safeStr(msg)
    if not msg or msg == '' then return end
    buildPatterns()

    local g = tonumber(msg:match(moneyPatterns.gold) or msg:match(moneyPatterns.goldTex)) or 0
    local s = tonumber(msg:match(moneyPatterns.silver) or msg:match(moneyPatterns.silverTex)) or 0
    local c = tonumber(msg:match(moneyPatterns.copper) or msg:match(moneyPatterns.copperTex)) or 0
    if g <= 0 and s <= 0 and c <= 0 then return end

    local parts = {}
    if g > 0 then parts[#parts + 1] = g .. 'g' end
    if s > 0 then parts[#parts + 1] = s .. 's' end
    if c > 0 then parts[#parts + 1] = c .. 'c' end
    local icon = (g > 0 and ICON_GOLD) or (s > 0 and ICON_SILVER) or ICON_COPPER
    Stream:Push({
        kind = 'money',
        name = table.concat(parts, ' '),
        quality = 1,
        icon = icon,
    }, 1)
end

local function handleChatCurrency(msg)
    if not Stream:Setting('showCurrency') then return end
    msg = safeStr(msg)
    if not msg or msg == '' then return end
    buildPatterns()

    for _, def in ipairs(currencyPatterns) do
        local a, b = msg:match(def.pattern)
        if a then
            local vals = { a, b }
            local link, qty
            for idx, spec in ipairs(def.order) do
                if spec.kind == 'd' then
                    qty = tonumber(vals[idx])
                elseif not link then
                    link = vals[idx]
                end
            end
            if not link then return end
            local name, icon, currID
            currID = tonumber(link:match('|Hcurrency:(%d+)'))
            if _G.C_CurrencyInfo and type(_G.C_CurrencyInfo.GetCurrencyInfoFromLink) == 'function' then
                local ok, info = pcall(_G.C_CurrencyInfo.GetCurrencyInfoFromLink, link)
                if ok and type(info) == 'table' then
                    name = safeStr(info.name)
                    icon = (not isSecret(info.iconFileID) and info.iconFileID) or nil
                end
            end
            name = name or link:match('|h%[(.-)%]|h') or link
            if name and name ~= '' then
                Stream:Push({
                    kind = 'currency',
                    currencyID = currID,
                    link = link,
                    name = name,
                    quality = 1,
                    icon = icon or FALLBACK_ICON,
                }, qty or 1)
            end
            return
        end
    end
end

local function handleItemLoaded(itemID, success)
    itemID = safeNum(itemID)
    if not itemID or not success then return end
    local bucket = pendingIcons[itemID]
    if not bucket then return end
    pendingIcons[itemID] = nil
    local tex
    if _G.C_Item and type(_G.C_Item.GetItemIconByID) == 'function' then
        local ok, t = pcall(_G.C_Item.GetItemIconByID, itemID)
        if ok and not isSecret(t) and t and t ~= 0 then tex = t end
    end
    if not tex then return end
    for i = 1, #bucket do
        local entry = bucket[i]
        if entry and entry.row and entry.row._entry == entry then
            entry.icon = tex
            entry.row.icon:SetTexture(tex)
        end
    end
end

local function hookEditor()
    if layoutHooked or not ns.LayoutEditor then return end
    layoutHooked = true
    if type(ns.LayoutEditor.Open) == 'function' then
        hooksecurefunc(ns.LayoutEditor, 'Open', function()
            if ns.LayoutEditor.active then showPreview() end
        end)
    end
    if type(ns.LayoutEditor.Close) == 'function' then
        hooksecurefunc(ns.LayoutEditor, 'Close', clearPreview)
    end
end

local function hookTheme()
    if themeHooked or not (ns.DarkSkin and type(ns.DarkSkin.OnTheme) == 'function') then return end
    themeHooked = true
    ns.DarkSkin:OnTheme(function() Stream:Apply() end)
end

local events = CreateFrame('Frame')
events:RegisterEvent('PLAYER_LOGIN')
events:RegisterEvent('CHAT_MSG_LOOT')
events:RegisterEvent('CHAT_MSG_MONEY')
pcall(events.RegisterEvent, events, 'CHAT_MSG_CURRENCY')
pcall(events.RegisterEvent, events, 'GET_ITEM_INFO_RECEIVED')
events:SetScript('OnEvent', function(_, event, arg1, arg2)
    if event == 'PLAYER_LOGIN' then
        buildPatterns()
        ensureAnchor()
        hookEditor()
        hookTheme()
        Stream:ApplyLayout()
        return
    end
    if event == 'GET_ITEM_INFO_RECEIVED' then
        handleItemLoaded(arg1, arg2)
        return
    end
    if not Stream:Setting('enabled') then return end
    if event == 'CHAT_MSG_LOOT' then
        handleChatLoot(arg1)
    elseif event == 'CHAT_MSG_MONEY' then
        handleChatMoney(arg1)
    elseif event == 'CHAT_MSG_CURRENCY' then
        handleChatCurrency(arg1)
    end
end)

SLASH_SQUANCHERLOOT1 = '/sqloot'
SlashCmdList.SQUANCHERLOOT = function(msg)
    local cmd = (tostring(msg or ''):lower():match('^%s*(.-)%s*$'))
    if cmd == '' or cmd == 'test' or cmd == 'demo' then
        Stream:Test()
    elseif cmd == 'clear' then
        Stream:Clear()
    elseif cmd == 'reset' then
        Stream:ResetPosition()
    elseif cmd == 'options' or cmd == 'opt' or cmd == 'config' then
        if ns.OpenOptions then ns:OpenOptions('loot') end
    else
        print('|cffd4af37Squanch-On Loot Stream:|r /sqloot test | clear | reset | options')
    end
end
