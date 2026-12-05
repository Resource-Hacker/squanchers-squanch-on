-- =============================================================================
-- SquanchOn/CompanionLootDrawer.lua
-- AtlasLoot-style dark-gold scrollable item catalog drawer that slides out
-- cleanly beside Squancher for mob drops, boss/dungeon loot, gear upgrades,
-- vendor goods, and craftable recipes.
-- =============================================================================

local _, ns = ...

local Loot = {}
ns.CompanionLootDrawer = Loot

local MAX_ROWS = 24
local MAX_FILTERS = 8
local ROW_HEIGHT = 50
local ROW_GAP = 4

local QUALITY_RGB = {
    [0] = { 0.62, 0.62, 0.62 }, -- Poor
    [1] = { 0.96, 0.96, 0.96 }, -- Common
    [2] = { 0.12, 1.00, 0.00 }, -- Uncommon
    [3] = { 0.00, 0.56, 1.00 }, -- Rare
    [4] = { 0.72, 0.32, 1.00 }, -- Epic
    [5] = { 1.00, 0.50, 0.00 }, -- Legendary
    [6] = { 0.90, 0.80, 0.50 }, -- Artifact
}

local QUALITY_HEX = {
    [0] = "|cff9d9d9d",
    [1] = "|cffffffff",
    [2] = "|cff1eff00",
    [3] = "|cff0070dd",
    [4] = "|cffa335ee",
    [5] = "|cffff8000",
    [6] = "|cffe6cc80",
}

local TITLE_BY_KIND = {
    dungeon  = "Dungeon Loot",
    loot     = "Loot Table",
    upgrades = "Gear Upgrades",
    vendor   = "Vendor Goods",
    recipe   = "Craftable Recipes",
}

local FALLBACK_ICON = "Interface\\Icons\\INV_Misc_QuestionMark"

local frame = nil
local currentCatalog = nil
local lastCatalog = nil
local activeGroup = "ALL"
local filteredItems = {}
local activeAnchor = nil
local hasChoicesPeer = false
local choicesCount = 0
local onSwitchToChoices = nil
local pendingItemIds = {}

local function trim(s)
    if type(s) ~= "string" then return "" end
    return (s:gsub("^%s+", ""):gsub("%s+$", ""))
end

local function clamp(v, lo, hi)
    if v < lo then return lo end
    if v > hi then return hi end
    return v
end

local function escapePipes(s)
    if type(s) ~= "string" then return "" end
    return (s:gsub("|", "||"))
end

local function getFontsAndRim()
    local bodyFont = (ns.GetFontPath and ns:GetFontPath("body")) or _G.STANDARD_TEXT_FONT or "Fonts\\FRIZQT__.TTF"
    local rR, rG, rB = 0.84, 0.68, 0.34
    if ns.DarkSkin and type(ns.DarkSkin.GetBorderRGB) == "function" then
        local ok, r, g, b = pcall(ns.DarkSkin.GetBorderRGB, ns.DarkSkin)
        if ok and r and g and b then rR, rG, rB = r, g, b end
    end
    return bodyFont, rR, rG, rB
end

local function requestItemData(itemId)
    local id = tonumber(itemId)
    if not id or id <= 0 then return end
    pendingItemIds[id] = true
    if _G.C_Item and type(_G.C_Item.RequestLoadItemDataByID) == "function" then
        pcall(_G.C_Item.RequestLoadItemDataByID, id)
    end
end

local function getItemIcon(itemId)
    local id = tonumber(itemId)
    if not id or id <= 0 then return FALLBACK_ICON end
    if ns.CompanionDrawer and type(ns.CompanionDrawer.getItemIconTexture) == "function" then
        local tex = ns.CompanionDrawer.getItemIconTexture(id)
        if tex then return tex end
    end
    if _G.C_Item and type(_G.C_Item.GetItemIconByID) == "function" then
        local ok, tex = pcall(_G.C_Item.GetItemIconByID, id)
        if ok and tex and tex ~= 0 then return tex end
    end
    if type(_G.GetItemIcon) == "function" then
        local ok, tex = pcall(_G.GetItemIcon, id)
        if ok and tex and tex ~= 0 then return tex end
    end
    return FALLBACK_ICON
end

local function formatItemLink(item)
    if type(item) ~= "table" then return nil end
    local id = tonumber(item.id)
    if not id or id <= 0 then return nil end
    if ns.CompanionDrawer and type(ns.CompanionDrawer.formatWowItemLink) == "function" then
        return ns.CompanionDrawer.formatWowItemLink(id, item.name, item.q or item.quality)
    end
    local getInfo = (_G.C_Item and _G.C_Item.GetItemInfo) or _G.GetItemInfo
    if type(getInfo) == "function" then
        local ok, _, link = pcall(getInfo, id)
        if ok and type(link) == "string" and link ~= "" then return link end
    end
    local q = tonumber(item.q or item.quality) or 1
    local hex = QUALITY_HEX[q] or "|cffffffff"
    local nm = trim(tostring(item.name or ("Item #" .. tostring(id))))
    return hex .. "|Hitem:" .. tostring(id) .. "::::::::|h[" .. nm .. "]|h|r"
end

local function setWaypoint(wp, fallbackLabel)
    if type(wp) ~= "table" then return false end
    if ns.CompanionDrawer and type(ns.CompanionDrawer.applyWaypoint) == "function" then
        return ns.CompanionDrawer.applyWaypoint(wp, fallbackLabel)
    end
    if type(ns.SetWaypoint) == "function" then
        local mapId = tonumber(wp.uiMapId or wp.uiMapID or wp.mapId)
        local x, y = tonumber(wp.x), tonumber(wp.y)
        if x and y then
            local ok, res = pcall(ns.SetWaypoint, ns, mapId or wp.zone, x, y, wp.label or fallbackLabel)
            if ok and res ~= false then return true end
        end
    end
    return false
end

local function printChat(msg)
    if _G.DEFAULT_CHAT_FRAME and _G.DEFAULT_CHAT_FRAME.AddMessage then
        _G.DEFAULT_CHAT_FRAME:AddMessage("|cffe6c260[Squancher]:|r " .. tostring(msg or ""))
    end
end

local function linkItemToChat(item)
    local link = formatItemLink(item)
    if not link then return false end
    if type(_G.ChatEdit_InsertLink) == "function" and _G.ChatEdit_InsertLink(link) then
        return true
    end
    printChat(link)
    return true
end

local function dressUpItem(item)
    local link = formatItemLink(item)
    if not link then return false end
    if type(_G.DressUpItemLink) == "function" then
        pcall(_G.DressUpItemLink, link)
        return true
    end
    return false
end

local function styleDivider(div, r, g, b)
    if not div then return end
    if div.left and div.left.SetGradient then
        local c0 = _G.CreateColor and _G.CreateColor(r, g, b, 0.05)
        local c1 = _G.CreateColor and _G.CreateColor(r, g, b, 0.65)
        if c0 and c1 then
            div.left:SetGradient("HORIZONTAL", c0, c1)
            div.right:SetGradient("HORIZONTAL", c1, c0)
            return
        end
    end
    if div.left then div.left:SetColorTexture(r, g, b, 0.45) end
    if div.right then div.right:SetColorTexture(r, g, b, 0.45) end
end

local function createSmallButton(parent, label, width, height)
    local btn = CreateFrame("Button", nil, parent)
    btn:SetSize(width or 44, height or 19)
    btn:EnableMouse(true)
    btn:RegisterForClicks("LeftButtonUp")

    local bg = btn:CreateTexture(nil, "BACKGROUND")
    bg:SetColorTexture(0.05, 0.05, 0.06, 0.92)
    btn.bg = bg

    local skin = ns.DarkSkin
    if skin and skin.SmallBox then
        local rim = skin:SmallBox(btn)
        bg:ClearAllPoints()
        bg:SetAllPoints(rim)
        btn.rim = rim
    else
        bg:SetAllPoints(btn)
    end

    local hl = btn:CreateTexture(nil, "ARTWORK")
    hl:SetColorTexture(1, 0.80, 0.40, 0.16)
    hl:SetAllPoints(bg)
    hl:Hide()
    btn.hl = hl

    local font = getFontsAndRim()
    local text = btn:CreateFontString(nil, "OVERLAY")
    text:SetFont(font, 8.5, "")
    text:SetShadowColor(0, 0, 0, 1)
    text:SetShadowOffset(1, -1)
    text:SetTextColor(0.92, 0.84, 0.62, 1)
    text:SetPoint("CENTER", btn, "CENTER", 0, 0)
    text:SetText(label or "")
    btn.text = text

    btn:SetScript("OnEnter", function(self) self.hl:Show() end)
    btn:SetScript("OnLeave", function(self) self.hl:Hide() end)
    return btn
end

local function showRowTooltip(owner, item)
    if not owner or type(item) ~= "table" or not _G.GameTooltip then return end
    local id = tonumber(item.id)
    if not id or id <= 0 then return end
    requestItemData(id)
    pcall(function()
        _G.GameTooltip:SetOwner(owner, "ANCHOR_RIGHT", 8, 0)
        if type(_G.GameTooltip.SetItemByID) == "function" then
            _G.GameTooltip:SetItemByID(id)
        else
            _G.GameTooltip:SetHyperlink("item:" .. tostring(id))
        end
        _G.GameTooltip:AddLine(" ", 1, 1, 1)
        local src = trim(tostring(item.src or item.source or ""))
        if src ~= "" then
            _G.GameTooltip:AddDoubleLine("Source:", src, 0.72, 0.72, 0.74, 0.96, 0.82, 0.44)
        end
        local rate = tonumber(item.rate or item.drop_rate)
        if rate and rate > 0 then
            _G.GameTooltip:AddDoubleLine("Drop Rate:", string.format("%.1f%%", rate), 0.72, 0.72, 0.74, 0.36, 0.92, 0.56)
        end
        local hint = "Shift-click: link · Ctrl-click: try on"
        if type(item.wp) == "table" or (currentCatalog and type(currentCatalog.waypoint) == "table") then
            hint = "Click: pin · " .. hint
        end
        _G.GameTooltip:AddLine(hint, 0.60, 0.82, 1.00)
        _G.GameTooltip:Show()
    end)
end

local function hideRowTooltip(owner)
    if _G.GameTooltip and (not owner or _G.GameTooltip:IsOwned(owner)) then
        _G.GameTooltip:Hide()
    end
end

local function createLootRow(parent, idx)
    local row = CreateFrame("Button", nil, parent)
    row:SetHeight(ROW_HEIGHT)
    row:EnableMouse(true)
    row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    row.rowIndex = idx

    local face = row:CreateTexture(nil, "BACKGROUND")
    face:SetColorTexture(0.035, 0.036, 0.042, 0.86)
    row.face = face

    local skin = ns.DarkSkin
    if skin and skin.SmallBox then
        local rim = skin:SmallBox(row)
        face:ClearAllPoints()
        face:SetAllPoints(rim)
        row.rim = rim
    else
        face:SetAllPoints(row)
    end

    local hover = row:CreateTexture(nil, "ARTWORK")
    hover:SetColorTexture(1, 0.78, 0.40, 0.12)
    hover:SetAllPoints(face)
    hover:Hide()
    row.hover = hover

    -- Quality accent strip on the left inner edge
    local qBar = row:CreateTexture(nil, "ARTWORK", nil, 1)
    qBar:SetWidth(2.5)
    qBar:SetPoint("TOPLEFT", face, "TOPLEFT", 1, -2)
    qBar:SetPoint("BOTTOMLEFT", face, "BOTTOMLEFT", 1, 2)
    row.qBar = qBar

    -- 32x32 Item icon inside a quality-bordered box
    local iconFrame = CreateFrame("Frame", nil, row)
    iconFrame:SetSize(34, 34)
    iconFrame:SetPoint("LEFT", row, "LEFT", 9, 0)
    local iconBorder = iconFrame:CreateTexture(nil, "BACKGROUND")
    iconBorder:SetAllPoints(iconFrame)
    iconBorder:SetColorTexture(0.55, 0.55, 0.55, 0.95)
    local iconInner = iconFrame:CreateTexture(nil, "BORDER")
    iconInner:SetPoint("TOPLEFT", iconFrame, "TOPLEFT", 1.5, -1.5)
    iconInner:SetPoint("BOTTOMRIGHT", iconFrame, "BOTTOMRIGHT", -1.5, 1.5)
    iconInner:SetColorTexture(0.02, 0.02, 0.025, 1)
    local iconTex = iconFrame:CreateTexture(nil, "ARTWORK")
    iconTex:SetPoint("TOPLEFT", iconFrame, "TOPLEFT", 2, -2)
    iconTex:SetPoint("BOTTOMRIGHT", iconFrame, "BOTTOMRIGHT", -2, 2)
    iconTex:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    iconTex:SetTexture(FALLBACK_ICON)
    row.iconFrame = iconFrame
    row.iconBorder = iconBorder
    row.iconTex = iconTex

    local font = getFontsAndRim()

    -- Top-right badge (Drop % or Equip Now / Req Lv)
    local badgeFrame = CreateFrame("Frame", nil, row)
    badgeFrame:SetHeight(16)
    badgeFrame:SetWidth(54)
    badgeFrame:SetPoint("TOPRIGHT", row, "TOPRIGHT", -8, -7)
    local badgeBg = badgeFrame:CreateTexture(nil, "BACKGROUND")
    badgeBg:SetAllPoints(badgeFrame)
    badgeBg:SetColorTexture(0.08, 0.14, 0.20, 0.92)
    local badgeText = badgeFrame:CreateFontString(nil, "OVERLAY")
    badgeText:SetFont(font, 8.2, "")
    badgeText:SetShadowColor(0, 0, 0, 1)
    badgeText:SetShadowOffset(1, -1)
    badgeText:SetPoint("CENTER", badgeFrame, "CENTER", 0, 0)
    badgeText:SetWordWrap(false)
    row.badgeFrame = badgeFrame
    row.badgeBg = badgeBg
    row.badgeText = badgeText

    -- Item Name (quality colored)
    local nameFS = row:CreateFontString(nil, "OVERLAY")
    nameFS:SetFont(font, 10, "")
    nameFS:SetShadowColor(0, 0, 0, 1)
    nameFS:SetShadowOffset(1, -1)
    nameFS:SetJustifyH("LEFT")
    nameFS:SetWordWrap(false)
    nameFS:SetPoint("TOPLEFT", row, "TOPLEFT", 50, -7)
    nameFS:SetPoint("RIGHT", badgeFrame, "LEFT", -6, 0)
    row.nameFS = nameFS

    -- Line 2: Slot / Type / Stats
    local metaFS = row:CreateFontString(nil, "OVERLAY")
    metaFS:SetFont(font, 8.4, "")
    metaFS:SetShadowColor(0, 0, 0, 0.95)
    metaFS:SetShadowOffset(1, -1)
    metaFS:SetJustifyH("LEFT")
    metaFS:SetWordWrap(false)
    metaFS:SetPoint("TOPLEFT", row, "TOPLEFT", 50, -21)
    metaFS:SetPoint("RIGHT", row, "RIGHT", -8, 0)
    row.metaFS = metaFS

    -- Line 3: Source (Boss / Quest / Crafted / Drop)
    local srcFS = row:CreateFontString(nil, "OVERLAY")
    srcFS:SetFont(font, 8.0, "")
    srcFS:SetShadowColor(0, 0, 0, 0.95)
    srcFS:SetShadowOffset(1, -1)
    srcFS:SetJustifyH("LEFT")
    srcFS:SetWordWrap(false)
    srcFS:SetPoint("TOPLEFT", row, "TOPLEFT", 50, -34)
    srcFS:SetPoint("RIGHT", row, "RIGHT", -8, 0)
    row.srcFS = srcFS

    row:SetScript("OnEnter", function(self)
        self.hover:Show()
        if self.itemData then
            local tex = getItemIcon(self.itemData.id)
            if tex then self.iconTex:SetTexture(tex) end
            showRowTooltip(self, self.itemData)
        end
    end)
    row:SetScript("OnLeave", function(self)
        self.hover:Hide()
        hideRowTooltip(self)
    end)
    row:SetScript("OnClick", function(self, mouseBtn)
        local it = self.itemData
        if not it then return end
        if _G.IsModifiedClick and _G.IsModifiedClick("DRESSUP") then
            if dressUpItem(it) then return end
        end
        if _G.IsModifiedClick and _G.IsModifiedClick("CHATLINK") then
            linkItemToChat(it)
            return
        end
        if mouseBtn == "RightButton" then
            linkItemToChat(it)
            return
        end
        local wp = (type(it.wp) == "table" and it.wp) or (currentCatalog and type(currentCatalog.waypoint) == "table" and currentCatalog.waypoint) or nil
        if wp and setWaypoint(wp, it.name or (currentCatalog and currentCatalog.title)) then
            local link = formatItemLink(it) or tostring(it.name or "")
            local zone = trim(tostring(wp.zone or ""))
            printChat("Pinned waypoint for " .. link .. (zone ~= "" and (" in " .. zone) or "") .. ".")
            return
        end
        linkItemToChat(it)
    end)

    row:Hide()
    return row
end

local function refreshList()
    if not frame or not currentCatalog then return end
    local items = type(currentCatalog.items) == "table" and currentCatalog.items or {}
    filteredItems = {}
    for _, it in ipairs(items) do
        if type(it) == "table" then
            if activeGroup == "ALL" or tostring(it.grp or "") == activeGroup then
                filteredItems[#filteredItems + 1] = it
            end
        end
    end

    local bodyW = math.max(220, (frame.scroll:GetWidth() or 340) - 4)
    local y = 2
    for i = 1, MAX_ROWS do
        local row = frame.rows[i]
        local it = filteredItems[i]
        if it then
            row.itemData = it
            local q = tonumber(it.q or it.quality) or 1
            local rgb = QUALITY_RGB[q] or QUALITY_RGB[1]
            local hex = QUALITY_HEX[q] or "|cffffffff"

            if i % 2 == 0 then
                row.face:SetColorTexture(0.042, 0.044, 0.052, 0.88)
            else
                row.face:SetColorTexture(0.028, 0.030, 0.036, 0.82)
            end
            row.qBar:SetColorTexture(rgb[1], rgb[2], rgb[3], 0.90)
            row.iconBorder:SetColorTexture(rgb[1], rgb[2], rgb[3], 0.88)
            requestItemData(it.id)
            row.iconTex:SetTexture(getItemIcon(it.id))

            row.nameFS:SetText(hex .. "[" .. escapePipes(tostring(it.name or "Item")) .. "]|r")

            -- Right badge: Drop % > Equip Now > Req Lv > iLvl
            local rate = tonumber(it.rate or it.drop_rate)
            local badgeStr = ""
            local br, bg, bb = 0.72, 0.80, 0.90
            local bbgR, bbgG, bbgB = 0.08, 0.12, 0.18
            if rate and rate > 0 then
                badgeStr = string.format("%.1f%%", rate)
                if rate >= 20 then
                    br, bg, bb = 0.36, 0.95, 0.56
                    bbgR, bbgG, bbgB = 0.05, 0.18, 0.11
                elseif rate >= 5 then
                    br, bg, bb = 0.96, 0.82, 0.36
                    bbgR, bbgG, bbgB = 0.18, 0.14, 0.05
                else
                    br, bg, bb = 0.68, 0.82, 0.96
                    bbgR, bbgG, bbgB = 0.06, 0.12, 0.20
                end
            elseif it.now == true then
                badgeStr = "Equip Now"
                br, bg, bb = 0.36, 0.95, 0.56
                bbgR, bbgG, bbgB = 0.05, 0.18, 0.11
            elseif tonumber(it.rlvl) and tonumber(it.rlvl) > 0 then
                badgeStr = "Req " .. tostring(tonumber(it.rlvl))
                br, bg, bb = 0.96, 0.78, 0.34
                bbgR, bbgG, bbgB = 0.18, 0.13, 0.05
            elseif tonumber(it.ilvl) and tonumber(it.ilvl) > 0 then
                badgeStr = "iLvl " .. tostring(tonumber(it.ilvl))
                br, bg, bb = 0.70, 0.78, 0.88
                bbgR, bbgG, bbgB = 0.08, 0.10, 0.15
            end

            if badgeStr ~= "" then
                row.badgeText:SetText(badgeStr)
                row.badgeText:SetTextColor(br, bg, bb, 1)
                row.badgeBg:SetColorTexture(bbgR, bbgG, bbgB, 0.92)
                local bw = math.max(38, math.ceil((row.badgeText:GetStringWidth() or 32) + 12))
                row.badgeFrame:SetWidth(bw)
                row.badgeFrame:Show()
            else
                row.badgeFrame:Hide()
            end

            -- Line 2: Slot · Type · Stats
            local metaParts = {}
            local slotS = trim(tostring(it.slot or ""))
            local typeS = trim(tostring(it.type or ""))
            local statsS = trim(tostring(it.stats or ""))
            if slotS ~= "" then metaParts[#metaParts + 1] = slotS end
            if typeS ~= "" and string.lower(typeS) ~= string.lower(slotS) then
                metaParts[#metaParts + 1] = typeS
            end
            if statsS ~= "" then
                metaParts[#metaParts + 1] = "|cff72e0ff" .. escapePipes(statsS) .. "|r"
            end
            if #metaParts == 0 and tonumber(it.ilvl) and tonumber(it.ilvl) > 0 then
                metaParts[#metaParts + 1] = "Item Level " .. tostring(tonumber(it.ilvl))
            end
            row.metaFS:SetTextColor(0.80, 0.80, 0.78, 0.95)
            row.metaFS:SetText(table.concat(metaParts, " · "))

            -- Line 3: Source (+ subtle Pin hint when waypoint exists)
            local srcS = trim(tostring(it.src or it.source or ""))
            if type(it.wp) == "table" and trim(tostring(it.wp.zone or "")) ~= "" then
                if srcS ~= "" then
                    srcS = srcS .. "  |cffd8b454· Pin|r"
                else
                    srcS = "|cffd8b454Pin: " .. escapePipes(trim(tostring(it.wp.zone))) .. "|r"
                end
            end
            row.srcFS:SetTextColor(0.72, 0.66, 0.54, 0.92)
            row.srcFS:SetText(srcS)

            row:SetWidth(bodyW)
            row:ClearAllPoints()
            row:SetPoint("TOPLEFT", frame.scrollBody, "TOPLEFT", 0, -y)
            row:Show()
            y = y + ROW_HEIGHT + ROW_GAP
        else
            row.itemData = nil
            row:Hide()
        end
    end

    frame.scrollBody:SetWidth(bodyW)
    frame.scrollBody:SetHeight(math.max(40, y + 4))
    frame.scroll:SetVerticalScroll(0)
    frame.scroll:Refresh()

    if frame.countFS then
        frame.countFS:SetText(string.format("%d/%d", #filteredItems, #items))
    end
end

local function refreshFilterPills()
    if not frame or not currentCatalog then return end
    local groups = type(currentCatalog.groups) == "table" and currentCatalog.groups or {}
    local showStrip = #groups >= 2
    local pills = {}
    if showStrip then
        pills[1] = { key = "ALL", label = "All" }
        for i = 1, math.min(MAX_FILTERS - 1, #groups) do
            local g = trim(tostring(groups[i] or ""))
            if g ~= "" then
                local shortLbl = (#g > 16) and (g:sub(1, 14) .. "..") or g
                pills[#pills + 1] = { key = g, label = shortLbl }
            end
        end
    end

    local availW = math.max(220, (frame:GetWidth() or 360) - 24)
    local x, y = 0, 0
    local pillH = 18
    local gapX, gapY = 4, 4
    local maxBottom = 0

    for i = 1, MAX_FILTERS do
        local btn = frame.filterBtns[i]
        local p = pills[i]
        if p then
            btn.groupKey = p.key
            btn.text:SetText(p.label)
            local bw = clamp(math.ceil((btn.text:GetStringWidth() or 28) + 14), 34, 130)
            if x > 0 and (x + bw) > availW then
                x = 0
                y = y + pillH + gapY
            end
            btn:SetSize(bw, pillH)
            btn:ClearAllPoints()
            btn:SetPoint("TOPLEFT", frame.filterHost, "TOPLEFT", x, -y)
            local active = (activeGroup == p.key)
            if active then
                btn.bg:SetColorTexture(0.22, 0.16, 0.06, 0.96)
                btn.text:SetTextColor(1.00, 0.86, 0.44, 1)
            else
                btn.bg:SetColorTexture(0.05, 0.055, 0.065, 0.90)
                btn.text:SetTextColor(0.76, 0.78, 0.80, 0.92)
            end
            btn:Show()
            x = x + bw + gapX
            maxBottom = y + pillH
        else
            btn.groupKey = nil
            btn:Hide()
        end
    end

    if showStrip and maxBottom > 0 then
        frame.filterHost:SetHeight(maxBottom + 4)
        frame.filterHost:Show()
        frame.scroll:ClearAllPoints()
        frame.scroll:SetPoint("TOPLEFT", frame.filterHost, "BOTTOMLEFT", 0, -4)
        frame.scroll:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -14, 24)
    else
        frame.filterHost:SetHeight(1)
        frame.filterHost:Hide()
        frame.scroll:ClearAllPoints()
        frame.scroll:SetPoint("TOPLEFT", frame.headerDivider, "BOTTOMLEFT", 0, -8)
        frame.scroll:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -14, 24)
    end
end

local function ensureFrame()
    if frame then return frame end

    local f = CreateFrame("Frame", "SquancherCompanionLootDrawer", _G.UIParent)
    f:SetFrameStrata("MEDIUM")
    f:SetClampedToScreen(true)
    f:EnableMouse(true)
    f:Hide()

    local skin = ns.DarkSkin
    local fill = f:CreateTexture(nil, "BACKGROUND", nil, -8)
    if skin and skin.Panel and skin.StylePanelBackground then
        local border = skin:Panel(f, "compact", 0)
        skin:StylePanelBackground(fill, border)
        f.border = border
    else
        fill:SetColorTexture(0.055, 0.055, 0.055, 0.88)
        fill:SetAllPoints(f)
    end
    f.fill = fill

    local titleSource = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    titleSource:SetText("Loot Table")
    f.titleSource = titleSource
    if skin and skin.TitlePlate then
        f.titlePlate = skin:TitlePlate(f, titleSource)
    end

    local font, rR, rG, rB = getFontsAndRim()

    -- Top-right action buttons: [×] [Link] [Pin] [Choices (N)]
    local closeBtn = createSmallButton(f, "×", 20, 19)
    closeBtn:SetPoint("TOPRIGHT", f, "TOPRIGHT", -10, -10)
    closeBtn:SetScript("OnClick", function()
        Loot:Hide(false)
    end)
    f.closeBtn = closeBtn

    local linkBtn = createSmallButton(f, "Link", 38, 19)
    linkBtn:SetPoint("RIGHT", closeBtn, "LEFT", -4, 0)
    linkBtn:SetScript("OnClick", function()
        local links = {}
        for i = 1, math.min(4, #filteredItems) do
            local lk = formatItemLink(filteredItems[i])
            if lk then links[#links + 1] = lk end
        end
        if #links > 0 then
            local subj = currentCatalog and trim(tostring(currentCatalog.title or "")) or "Loot"
            printChat(subj .. ": " .. table.concat(links, " · "))
        end
    end)
    f.linkBtn = linkBtn

    local pinBtn = createSmallButton(f, "Pin", 34, 19)
    pinBtn:SetPoint("RIGHT", linkBtn, "LEFT", -4, 0)
    pinBtn:SetScript("OnClick", function()
        if currentCatalog and type(currentCatalog.waypoint) == "table" then
            if setWaypoint(currentCatalog.waypoint, currentCatalog.title) then
                printChat("Pinned waypoint for " .. tostring(currentCatalog.title or "location") .. ".")
            end
        end
    end)
    pinBtn:Hide()
    f.pinBtn = pinBtn

    local choicesBtn = createSmallButton(f, "Choices", 64, 19)
    choicesBtn:SetPoint("RIGHT", pinBtn, "LEFT", -4, 0)
    choicesBtn:SetScript("OnClick", function()
        if type(onSwitchToChoices) == "function" then
            onSwitchToChoices()
        end
    end)
    choicesBtn:Hide()
    f.choicesBtn = choicesBtn

    -- Subject title & subtitle
    local subjectFS = f:CreateFontString(nil, "OVERLAY")
    subjectFS:SetFont(font, 11.5, "")
    subjectFS:SetShadowColor(0, 0, 0, 1)
    subjectFS:SetShadowOffset(1, -1)
    subjectFS:SetTextColor(0.98, 0.88, 0.56, 1)
    subjectFS:SetJustifyH("LEFT")
    subjectFS:SetWordWrap(false)
    subjectFS:SetPoint("TOPLEFT", f, "TOPLEFT", 12, -10)
    subjectFS:SetPoint("RIGHT", linkBtn, "LEFT", -8, 0)
    f.subjectFS = subjectFS

    local subFS = f:CreateFontString(nil, "OVERLAY")
    subFS:SetFont(font, 8.6, "")
    subFS:SetShadowColor(0, 0, 0, 1)
    subFS:SetShadowOffset(1, -1)
    subFS:SetTextColor(0.76, 0.78, 0.80, 0.92)
    subFS:SetJustifyH("LEFT")
    subFS:SetWordWrap(false)
    subFS:SetPoint("TOPLEFT", f, "TOPLEFT", 12, -26)
    subFS:SetPoint("TOPRIGHT", f, "TOPRIGHT", -12, -26)
    f.subFS = subFS

    local headerDiv = CreateFrame("Frame", nil, f)
    headerDiv:SetHeight(1)
    headerDiv:SetPoint("TOPLEFT", f, "TOPLEFT", 12, -41)
    headerDiv:SetPoint("TOPRIGHT", f, "TOPRIGHT", -12, -41)
    headerDiv.left = headerDiv:CreateTexture(nil, "ARTWORK")
    headerDiv.right = headerDiv:CreateTexture(nil, "ARTWORK")
    if headerDiv.left.SetTexture then headerDiv.left:SetTexture([[Interface\Buttons\WHITE8X8]]) end
    if headerDiv.right.SetTexture then headerDiv.right:SetTexture([[Interface\Buttons\WHITE8X8]]) end
    headerDiv.left:SetPoint("TOPLEFT")
    headerDiv.left:SetPoint("BOTTOMRIGHT", headerDiv, "BOTTOM")
    headerDiv.right:SetPoint("TOPRIGHT")
    headerDiv.right:SetPoint("BOTTOMLEFT", headerDiv, "BOTTOM")
    styleDivider(headerDiv, rR, rG, rB)
    f.headerDivider = headerDiv

    -- Filter / Boss pill strip
    local filterHost = CreateFrame("Frame", nil, f)
    filterHost:SetPoint("TOPLEFT", headerDiv, "BOTTOMLEFT", 0, -6)
    filterHost:SetPoint("TOPRIGHT", headerDiv, "BOTTOMRIGHT", 0, -6)
    filterHost:SetHeight(22)
    filterHost:Hide()
    f.filterHost = filterHost

    f.filterBtns = {}
    for i = 1, MAX_FILTERS do
        local pbtn = createSmallButton(filterHost, "", 48, 18)
        pbtn:SetScript("OnClick", function(self)
            if self.groupKey and self.groupKey ~= activeGroup then
                activeGroup = self.groupKey
                refreshFilterPills()
                refreshList()
            end
        end)
        pbtn:Hide()
        f.filterBtns[i] = pbtn
    end

    -- Scrollable AtlasLoot list
    local scroll = CreateFrame("ScrollFrame", nil, f)
    scroll:SetPoint("TOPLEFT", headerDiv, "BOTTOMLEFT", 0, -8)
    scroll:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -14, 24)
    local body = CreateFrame("Frame", nil, scroll)
    body:SetSize(1, 1)
    scroll:SetScrollChild(body)

    local track = f:CreateTexture(nil, "ARTWORK", nil, 0)
    track:SetColorTexture(0.16, 0.16, 0.20, 0.35)
    track:SetWidth(3)
    track:SetPoint("TOPRIGHT", scroll, "TOPRIGHT", 5, -2)
    track:SetPoint("BOTTOMRIGHT", scroll, "BOTTOMRIGHT", 5, 2)
    track:Hide()

    local thumb = f:CreateTexture(nil, "OVERLAY")
    thumb:SetColorTexture(rR, rG, rB, 0.78)
    thumb:SetWidth(3)
    thumb:Hide()

    local function refreshScroll()
        local range = scroll:GetVerticalScrollRange() or 0
        local h = scroll:GetHeight() or 0
        if range <= 1 or h <= 1 then
            thumb:Hide()
            track:Hide()
            return
        end
        track:Show()
        local cur = clamp(scroll:GetVerticalScroll() or 0, 0, range)
        local thumbH = math.max(24, (h - 4) * h / (h + range))
        thumb:SetHeight(thumbH)
        thumb:ClearAllPoints()
        thumb:SetPoint("TOPRIGHT", scroll, "TOPRIGHT", 5, -2 - (h - 4 - thumbH) * (cur / range))
        thumb:Show()
    end

    scroll:EnableMouseWheel(true)
    scroll:SetScript("OnMouseWheel", function(self, delta)
        local range = self:GetVerticalScrollRange() or 0
        if range <= 0 then return end
        local nextY = clamp((self:GetVerticalScroll() or 0) - delta * (ROW_HEIGHT + ROW_GAP), 0, range)
        self:SetVerticalScroll(nextY)
        refreshScroll()
    end)
    scroll:SetScript("OnScrollRangeChanged", function(self)
        local range = self:GetVerticalScrollRange() or 0
        if (self:GetVerticalScroll() or 0) > range then
            self:SetVerticalScroll(range)
        end
        refreshScroll()
    end)
    scroll:SetScript("OnSizeChanged", function()
        refreshScroll()
        if f:IsShown() and currentCatalog then
            refreshFilterPills()
            refreshList()
        end
    end)
    scroll.Refresh = refreshScroll
    f.scroll = scroll
    f.scrollBody = body

    f.rows = {}
    for i = 1, MAX_ROWS do
        f.rows[i] = createLootRow(body, i)
    end

    -- Footer hint + item counter
    local footerFS = f:CreateFontString(nil, "OVERLAY")
    footerFS:SetFont(font, 8.2, "")
    footerFS:SetShadowColor(0, 0, 0, 1)
    footerFS:SetShadowOffset(1, -1)
    footerFS:SetTextColor(0.66, 0.66, 0.64, 0.90)
    footerFS:SetJustifyH("LEFT")
    footerFS:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 12, 7)
    footerFS:SetText("Hover: tooltip · Shift: link · Ctrl: try on")
    f.footerFS = footerFS

    local countFS = f:CreateFontString(nil, "OVERLAY")
    countFS:SetFont(font, 8.2, "")
    countFS:SetShadowColor(0, 0, 0, 1)
    countFS:SetShadowOffset(1, -1)
    countFS:SetTextColor(rR, rG, rB, 0.95)
    countFS:SetJustifyH("RIGHT")
    countFS:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -12, 7)
    f.countFS = countFS

    -- Async live icon refresh when WoW finishes streaming uncached item records
    local evFrame = CreateFrame("Frame", nil, f)
    evFrame:RegisterEvent("ITEM_DATA_LOAD_RESULT")
    evFrame:SetScript("OnEvent", function(_, _, itemID, success)
        if not success or not itemID or not pendingItemIds[itemID] then return end
        pendingItemIds[itemID] = nil
        if not (f and f:IsShown()) then return end
        local tex = getItemIcon(itemID)
        for i = 1, MAX_ROWS do
            local row = f.rows[i]
            if row and row:IsShown() and row.itemData and tonumber(row.itemData.id) == itemID then
                row.iconTex:SetTexture(tex)
            end
        end
    end)

    frame = f
    return f
end

function Loot:HasCatalog()
    return type(currentCatalog) == "table" and type(currentCatalog.items) == "table" and #currentCatalog.items > 0
end

function Loot:IsShown()
    return frame ~= nil and frame:IsShown()
end

function Loot:IsMouseOver()
    return frame ~= nil and frame:IsShown() and frame:IsMouseOver() == true
end

function Loot:SyncGeometry(anchorFrame, width, height, botOffset)
    if not frame or not anchorFrame then return end
    activeAnchor = anchorFrame
    local w = math.max(320, tonumber(width) or 370)
    local h = math.max(240, tonumber(height) or 360)
    local offY = tonumber(botOffset) or 0
    frame:SetFrameLevel(math.max(1, (anchorFrame:GetFrameLevel() or 2) - 1))
    frame:ClearAllPoints()
    frame:SetPoint("BOTTOMLEFT", anchorFrame, "BOTTOMRIGHT", 0, offY)
    frame:SetSize(w, h)
end

function Loot:Show(catalog, anchorFrame, opts)
    if type(catalog) ~= "table" or type(catalog.items) ~= "table" or #catalog.items == 0 then
        return false
    end
    local f = ensureFrame()
    opts = type(opts) == "table" and opts or {}

    local sameCatalog = (currentCatalog == catalog)
    currentCatalog = catalog
    lastCatalog = catalog
    if not sameCatalog then
        activeGroup = "ALL"
    end

    hasChoicesPeer = opts.hasChoices == true
    choicesCount = tonumber(opts.choicesCount) or 0
    onSwitchToChoices = opts.onSwitchToChoices

    local kind = string.lower(trim(tostring(catalog.kind or "loot")))
    local plateTitle = TITLE_BY_KIND[kind] or "Loot Table"
    f.titleSource:SetText(plateTitle)
    if f.titlePlate and type(f.titlePlate.Update) == "function" then
        pcall(f.titlePlate.Update, f.titlePlate)
    end

    local _, rR, rG, rB = getFontsAndRim()
    styleDivider(f.headerDivider, rR, rG, rB)

    f.subjectFS:SetText(escapePipes(tostring(catalog.title or plateTitle)))
    f.subFS:SetText(escapePipes(tostring(catalog.subtitle or "")))

    local hasWp = type(catalog.waypoint) == "table" and catalog.waypoint.x ~= nil and catalog.waypoint.y ~= nil
    f.pinBtn:SetShown(hasWp)

    local anchorRightBtn = hasWp and f.pinBtn or f.linkBtn
    if hasChoicesPeer and choicesCount > 0 then
        f.choicesBtn.text:SetText(string.format("Choices (%d)", choicesCount))
        local cw = math.max(66, math.ceil((f.choicesBtn.text:GetStringWidth() or 54) + 14))
        f.choicesBtn:SetWidth(cw)
        f.choicesBtn:ClearAllPoints()
        f.choicesBtn:SetPoint("RIGHT", anchorRightBtn, "LEFT", -4, 0)
        f.choicesBtn:Show()
        anchorRightBtn = f.choicesBtn
    else
        f.choicesBtn:Hide()
    end

    f.subjectFS:ClearAllPoints()
    f.subjectFS:SetPoint("TOPLEFT", f, "TOPLEFT", 12, -10)
    f.subjectFS:SetPoint("RIGHT", anchorRightBtn, "LEFT", -8, 0)

    if anchorFrame then
        self:SyncGeometry(anchorFrame, opts.width, opts.height, opts.botOffset)
    elseif not activeAnchor then
        f:ClearAllPoints()
        f:SetPoint("CENTER", _G.UIParent, "CENTER", 140, 0)
        f:SetSize(380, 400)
    end

    local wasShown = f:IsShown()
    if ns.DrawerMotion and ns.DrawerMotion.CancelClose then
        ns.DrawerMotion:CancelClose(f)
    end
    f:SetAlpha(1)
    f:Show()
    refreshFilterPills()
    refreshList()

    if not wasShown and anchorFrame and ns.DrawerMotion and ns.DrawerMotion.Open then
        local delay = opts.delay or 0.06
        ns.DrawerMotion:Open(f, anchorFrame, f, "compact", "right", delay)
    end
    return true
end

function Loot:Hide(immediate)
    if not (frame and frame:IsShown()) then return end
    hideRowTooltip()
    if immediate or not (ns.DrawerMotion and ns.DrawerMotion.Close and activeAnchor) then
        if ns.DrawerMotion and ns.DrawerMotion.CancelClose then
            ns.DrawerMotion:CancelClose(frame)
        end
        frame:SetAlpha(1)
        frame:Hide()
        return
    end
    ns.DrawerMotion:Close(frame, activeAnchor, frame, "compact", function()
        frame:SetAlpha(1)
        frame:Hide()
    end, nil, "right")
end

function Loot:Clear()
    currentCatalog = nil
    filteredItems = {}
    self:Hide(true)
end

-- /sqloot [demo] — reopen the last loot table or preview a live Forever dungeon showcase
_G.SLASH_SQUANCHONLOOT1 = "/sqloot"
_G.SlashCmdList["SQUANCHONLOOT"] = function(msg)
    local cmd = string.lower(trim(tostring(msg or "")))
    if cmd == "demo" then
        local demoCatalog = {
            kind = "dungeon",
            title = "Ragefire Chasm",
            subtitle = "Lv 13 - 16 Dungeon · 4 bosses · 6 drops",
            groups = { "Oggleflint", "Taragaman the Hungerer", "Jergosh the Invoker", "Bazzalan" },
            waypoint = { uiMapId = 1454, zone = "Orgrimmar", x = 52.8, y = 49.0, label = "Ragefire Chasm" },
            items = {
                { id = 272996, name = "Trogg Scepter", q = 3, slot = "Main Hand", type = "Mace", ilvl = 18, stats = "+4 Spi", src = "Oggleflint", grp = "Oggleflint" },
                { id = 272998, name = "Bone Knuckles", q = 3, slot = "Main Hand", type = "Fist Weapon", ilvl = 18, stats = "12.4 DPS", src = "Oggleflint", grp = "Oggleflint" },
                { id = 14149, name = "Subterranean Cape", q = 2, slot = "Back", type = "Cloth", ilvl = 19, rate = 32.3, stats = "+3 Str", src = "Taragaman the Hungerer", grp = "Taragaman the Hungerer" },
                { id = 14148, name = "Crystalline Cuffs", q = 3, slot = "Wrist", type = "Cloth", ilvl = 19, rate = 30.5, stats = "+2 Sta, +3 Spi", src = "Taragaman the Hungerer", grp = "Taragaman the Hungerer" },
                { id = 14147, name = "Cavedweller Bracers", q = 3, slot = "Wrist", type = "Mail", ilvl = 19, stats = "+2 Str, +3 Spi", src = "Jergosh the Invoker", grp = "Jergosh the Invoker" },
                { id = 273003, name = "Searing Dagger", q = 3, slot = "Main Hand", type = "Dagger", ilvl = 19, stats = "+4 Spi", src = "Bazzalan", grp = "Bazzalan" },
            },
        }
        Loot:Show(demoCatalog, _G.SquancherCompanionDrawer and _G.SquancherCompanionDrawer:IsShown() and _G.SquancherCompanionDrawer or nil)
        return
    end
    if Loot:IsShown() then
        Loot:Hide(false)
        return
    end
    if lastCatalog then
        local anchor = _G.SquancherCompanionDrawer and _G.SquancherCompanionDrawer:IsShown() and _G.SquancherCompanionDrawer or nil
        Loot:Show(lastCatalog, anchor)
    else
        printChat("No loot table loaded yet. Ask Squancher what a mob or dungeon drops, or run /sqloot demo.")
    end
end
