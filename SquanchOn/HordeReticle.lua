-- SPDX-License-Identifier: GPL-2.0-only
-- Standalone rendering of the author's exported The Terminator aura group,
-- preserving its exact hand-tuned strata, blend modes, and glow alphas while
-- adding a subtle centered-rotating waypoint compass + chevron, smoky gold
-- interact tint, and emerald friendly mouseover glow.
-- See THIRD_PARTY_NOTICES.md and LICENSES/GPL-2.0.txt for data/media provenance.
local addonName, addon = ...
-- The target, or while the reticle's hold keeps it in the focus (Core.lua), the focus.
local function subject() return addon.ReticleSwapped and addon:ReticleSwapped() and "focus" or "target" end
local data = assert(addon.HordeReticleData, "Load HordeReticleData.lua before HordeReticle.lua")
local module = {frames = {}, source = data, enabled = true}
addon.HordeReticle = module

local media = "Interface\\AddOns\\" .. addonName .. "\\media\\horde-reticle\\"
local indicatorMedia = "Interface\\AddOns\\" .. addonName .. "\\media\\native-indicators\\"
local crosshairMedia = "Interface\\AddOns\\" .. addonName .. "\\media\\Crosshairs\\"
local WHITE_TEX = "Interface\\Buttons\\WHITE8x8"
local GOLD_NUGGET_TEX = "Interface\\Icons\\INV_Ore_Gold_01"
local strata = {[2] = "BACKGROUND", [4] = "MEDIUM", [5] = "HIGH", [9] = "TOOLTIP"}
local group, mouseAnchor, driver, interactCrest, compassCore, compassOrbit, voiceOrbit, morphCore
local elapsedState = 0
local lastCast
local tooltipFading = false
local tooltipIsUnit = false
local tooltipLastUnitTitle = nil
local lastGateOpen = false

-- Swiss-army contextual style palette:
--   crest: MEDIUM-strata Aura105 tint (bright luminous color, suppressing Target/Combat bleed)
--   glow:  HIGH-strata Aura22 additive sunburst (preserves owner's 0.35 frame alpha)
--   dot:   HIGH-strata morphing centre glyph color inside the hollow Horde socket
local SWISS_STYLES = {
  interact = { crest = {1.00, 0.85, 0.18}, glow = {1.00, 0.82, 0.16}, dot = {1.00, 0.92, 0.34}, glyph = "interact" },
  loot     = { crest = {1.00, 0.86, 0.20}, glow = {1.00, 0.82, 0.18}, dot = {1.00, 0.94, 0.40}, glyph = "loot" },
  mine     = { crest = {1.00, 0.64, 0.16}, glow = {1.00, 0.58, 0.12}, dot = {1.00, 0.82, 0.32}, glyph = "mine" },
  herb     = { crest = {0.34, 0.94, 0.38}, glow = {0.26, 0.94, 0.38}, dot = {0.56, 1.00, 0.58}, glyph = "herb" },
  skin     = { crest = {0.96, 0.56, 0.18}, glow = {0.96, 0.52, 0.14}, dot = {1.00, 0.78, 0.38}, glyph = "skin" },
  engineer = { crest = {0.88, 0.68, 0.28}, glow = {0.88, 0.64, 0.24}, dot = {0.98, 0.86, 0.46}, glyph = "engineer" },
  lock     = { crest = {0.78, 0.54, 1.00}, glow = {0.72, 0.46, 1.00}, dot = {0.90, 0.76, 1.00}, glyph = "lock" },
  fish     = { crest = {0.22, 0.88, 1.00}, glow = {0.18, 0.84, 1.00}, dot = {0.54, 0.98, 1.00}, glyph = "fish" },
  mail     = { crest = {1.00, 0.82, 0.24}, glow = {1.00, 0.78, 0.20}, dot = {1.00, 0.92, 0.44}, glyph = "mail" },
  object   = { crest = {1.00, 0.84, 0.18}, glow = {1.00, 0.80, 0.16}, dot = {1.00, 0.92, 0.36}, glyph = "object" },
}
local LOCKED_STYLE = { crest = {0.66, 0.22, 0.16}, glow = {0.72, 0.20, 0.14}, dot = {0.88, 0.36, 0.28} }

-- Exact center-diamond cutout bounds inside 128x128 Aura105.tga so the center
-- diamond can rotate cleanly inside the socket without ghosting underneath.
local HOLLOW_L, HOLLOW_R = 52 / 128, 77 / 128
local HOLLOW_T, HOLLOW_B = 33 / 128, 62 / 128
-- Tight crop of the center diamond inside 128x128 Aura104.tga.
local DIAM_L, DIAM_R = 51 / 128, 77 / 128
local DIAM_T, DIAM_B = 32 / 128, 62 / 128
local SOCKET_NORM_X = (64.5 - 64) / 128
local SOCKET_NORM_Y = (64 - 46.5) / 128
local COMPASS_ORBIT_RADIUS = 22.5
local ARRIVAL_CLEAR_YARDS = 10

local compass = {
  active = false,
  detach = 0,
  angle = 0,
  targetAngle = 0,
  hasAngle = false,
  dist = nil,
  kind = nil,
  arrivalFlashAt = 0,
  clearedAt = 0,
  userWpKey = nil,
  userWpArmed = false,
}

local VOICE_DEFAULT_TTL = {
  listening = 20.0,
  thinking = 24.0,
  speaking = 30.0,
  answered = 1.5,
}

local voice = {
  state = "idle",
  lastActiveState = "listening",
  alpha = 0,
  angle = 0,
  changedAt = 0,
  expiresAt = 0,
}

local function public(value)
  return not (_G.issecretvalue and _G.issecretvalue(value))
end
local function query(fn, ...)
  if type(fn) ~= "function" then return nil end
  local ok, value = pcall(fn, ...)
  if ok and public(value) then return value end
end
local function yes(fn, ...)
  local value = query(fn, ...)
  return value == true or value == 1
end
local function number(fn, ...)
  local value = query(fn, ...)
  return type(value) == "number" and value or nil
end
local function setting(key, default)
  if module.db and module.db[key] ~= nil then return module.db[key] end
  return default
end
local function texturePath(path)
  if type(path) ~= "string" then return path end
  if not path:find("\\PowerAurasMedia\\Auras\\", 1, true) then return path end
  local name = path:match("\\([^\\]+)$")
  return name and media .. name or path
end
local function clamp(value)
  return math.max(0, math.min(1, value))
end
local function pulse(seconds, duration)
  return (1 - math.cos(seconds * 2 * math.pi / duration)) / 2
end
local function wrapAngle(rad)
  local twoPi = math.pi * 2
  return (rad + math.pi) % twoPi - math.pi
end
local function easeOutCubic(t)
  t = clamp(t)
  return 1 - (1 - t) ^ 3
end

-- Rotate a cropped sub-rectangle of a texture around its own center using
-- WoW's 8-argument SetTexCoord (since Texture:SetRotation resets UVs to 0..1).
local function setRotatedSubTexCoord(tex, l, r, t, b, radians)
  local cx, cy = (l + r) * 0.5, (t + b) * 0.5
  local hw, hh = (r - l) * 0.5, (b - t) * 0.5
  local c, s = math.cos(radians), math.sin(radians)
  local function uv(x, y)
    return cx + x * c + y * s, cy + x * s - y * c
  end
  local ulx, uly = uv(-hw, hh)
  local llx, lly = uv(-hw, -hh)
  local urx, ury = uv(hw, hh)
  local lrx, lry = uv(hw, -hh)
  tex:SetTexCoord(ulx, uly, llx, lly, urx, ury, lrx, lry)
end

local function cooldown(spell)
  if _G.C_Spell and _G.C_Spell.GetSpellCooldown then
    local info = query(_G.C_Spell.GetSpellCooldown, spell)
    if type(info) == "table" and public(info.startTime) and public(info.duration) then
      return info.startTime or 0, info.duration or 0
    end
  end
  if _G.GetSpellCooldown then
    local ok, start, duration = pcall(_G.GetSpellCooldown, spell)
    if ok and public(start) and public(duration) then return start or 0, duration or 0 end
  end
end
local function gcdInfo()
  -- Forever's own M33 GCD watcher uses 29515, other clients use 61304.
  local interface = _G.GetBuildInfo and tonumber((select(4, _G.GetBuildInfo())))
  local isForever = (_G.WOW_PROJECT_ID ~= nil and _G.WOW_PROJECT_CAMELOT ~= nil and _G.WOW_PROJECT_ID == _G.WOW_PROJECT_CAMELOT)
    or (interface ~= nil and interface >= 16000 and interface < 20000)
  return cooldown(isForever and 29515 or 61304)
end
local function usableKillShot()
  local usable
  if _G.C_Spell and _G.C_Spell.IsSpellUsable then
    usable = yes(_G.C_Spell.IsSpellUsable, 53351)
  else
    usable = yes(_G.IsUsableSpell, 53351)
  end
  if not usable then return false end
  local start, duration = cooldown(53351)
  if not start then return false end
  if duration == 0 or start + duration <= GetTime() then return true end
  local gcdStart, gcdDuration = gcdInfo()
  -- A global cooldown alone does not make the spell's own cooldown unavailable.
  return gcdStart and math.abs(start - gcdStart) < 0.001
    and math.abs(duration - gcdDuration) < 0.001 or false
end
local function isAttackableUnit(unit)
  if not yes(_G.UnitExists, unit) then return false end
  if yes(_G.UnitIsDead, unit) or yes(_G.UnitIsDeadOrGhost, unit) then return false end
  if yes(_G.UnitCanAttack, "player", unit) then return true end
  if yes(_G.UnitIsEnemy, "player", unit) then return true end
  local reaction = number(_G.UnitReaction, "player", unit)
  if reaction and reaction <= 3 then return true end
  return false
end
local function hostile(unit)
  return yes(_G.UnitIsVisible, unit) and isAttackableUnit(unit)
end
local function autoShotRange(unit)
  local result
  if _G.IsSpellInRange then result = query(_G.IsSpellInRange, "Auto Shot", unit) end
  if result == nil and _G.C_Spell and _G.C_Spell.IsSpellInRange then
    result = query(_G.C_Spell.IsSpellInRange, 75, unit)
  end
  return result == 1 or result == true
end
local function hostileInRange(unit, class)
  if class == "HUNTER" then return autoShotRange(unit) end
  if yes(_G.CheckInteractDistance, unit, 4) then return true end
  return yes(_G.CheckInteractDistance, unit, 3)
end
local function isCursorOverWorld()
  if _G.GetMouseFoci then
    local ok, foci = pcall(_G.GetMouseFoci)
    if ok and type(foci) == "table" then
      for i = 1, #foci do
        if foci[i] ~= WorldFrame then return false end
      end
      return true
    end
  end
  if _G.GetMouseFocus then
    local ok, focus = pcall(_G.GetMouseFocus)
    if ok then return focus == nil or focus == WorldFrame end
  end
  return true
end

local function isRedText(fs)
  if not (fs and fs.GetTextColor) then return false end
  local ok, r, g, b = pcall(fs.GetTextColor, fs)
  return ok and type(r) == "number" and r > 0.82 and (g or 1) < 0.28 and (b or 1) < 0.28
end

local function isTooltipLive(tip)
  if not tip or (tip.IsForbidden and tip:IsForbidden()) or not tip:IsShown() then return false end
  if tooltipFading then return false end
  if tip.GetAlpha and tip:GetAlpha() < 0.99 then return false end
  return true
end

local function readTooltipLines(maxLines)
  local tip = _G.GameTooltip
  if not isTooltipLive(tip) then return nil end
  local lines = {}
  local count = math.min(maxLines or 4, tip.NumLines and tip:NumLines() or 4)
  for i = 1, count do
    local fs = _G["GameTooltipTextLeft" .. i]
    if fs and fs.GetText then
      local ok, text = pcall(fs.GetText, fs)
      if ok and public(text) and type(text) == "string" and text ~= "" then
        lines[#lines + 1] = { text = text, lower = string.lower(text), red = isRedText(fs) }
      end
    end
  end
  return #lines > 0 and lines or nil
end

local function classifyDeadHarvest(unit)
  -- Check dead corpse for loot first, then skinning / mining / herbalism / engineering salvage.
  local hasLoot = false
  if _G.CanLootUnit and _G.UnitGUID then
    local guid = query(_G.UnitGUID, unit)
    if type(guid) == "string" and guid ~= "" then
      local ok, lootable = pcall(_G.CanLootUnit, guid)
      if ok and public(lootable) and lootable then hasLoot = true end
    end
  end
  if hasLoot then
    local inRange = yes(_G.CheckInteractDistance, unit, 2) or yes(_G.CheckInteractDistance, unit, 3)
    return "loot", inRange, false
  end
  -- Inspect tooltip lines for profession harvest labels on dead units (Skinnable, Mining, etc.).
  local lines = readTooltipLines(4)
  if lines then
    for i = 2, #lines do
      local low, red = lines[i].lower, lines[i].red
      if string.find(low, "skinnable", 1, true) or string.find(low, "skinning", 1, true) then
        return "skin", not red, red
      elseif string.find(low, "mining", 1, true) then
        return "mine", not red, red
      elseif string.find(low, "herbalism", 1, true) then
        return "herb", not red, red
      elseif string.find(low, "engineering", 1, true) then
        return "engineer", not red, red
      end
    end
  end
  if yes(_G.UnitIsInteractable, unit) then
    local inRange = yes(_G.CheckInteractDistance, unit, 2) or yes(_G.CheckInteractDistance, unit, 3)
    return "loot", inRange, false
  end
  return nil, false, false
end

local function isUnitTooltipLine(text, low)
  if string.find(low, "^level ") or string.find(low, "level %d") or string.find(low, "level %?%?") then
    return true
  end
  if low == "pvp" or string.find(low, "%(boss%)") or string.find(low, "elite") then
    return true
  end
  if type(text) == "string" and string.match(text, "^<.+>$") then
    return true
  end
  return false
end

local function readTooltipTitle()
  local fs = _G.GameTooltipTextLeft1
  if not (fs and fs.GetText) then return nil end
  local ok, text = pcall(fs.GetText, fs)
  if ok and public(text) and type(text) == "string" and text ~= "" then
    return text
  end
  return nil
end

local function classifyWorldObject()
  if not setting("hordeReticleWorldObjects", true) then return nil, false, false end
  if not isCursorOverWorld() then return nil, false, false end
  -- Never classify a unit, attackable entity, or lingering/fading unit tooltip as a world object (gold).
  if tooltipIsUnit then return nil, false, false end
  if yes(_G.UnitExists, "mouseover") or isAttackableUnit("mouseover") then return nil, false, false end
  local tip = _G.GameTooltip
  if not isTooltipLive(tip) then return nil, false, false end
  if _G.GameTooltipStatusBar and _G.GameTooltipStatusBar.IsShown and _G.GameTooltipStatusBar:IsShown() then
    tooltipIsUnit = true
    return nil, false, false
  end
  -- Only world-object tooltips (never UI widget / unit / item / spell tooltips).
  local owner = tip.GetOwner and tip:GetOwner()
  if owner and owner ~= UIParent and owner ~= WorldFrame and owner ~= _G.GameTooltipDefaultContainer then
    return nil, false, false
  end
  if tip.GetUnit then
    local ok, uName, uToken = pcall(tip.GetUnit, tip)
    if not ok or uName ~= nil or uToken ~= nil then
      tooltipIsUnit = true
      return nil, false, false
    end
  end
  if tip.GetPrimaryTooltipData then
    local ok, tdata = pcall(tip.GetPrimaryTooltipData, tip)
    if ok and type(tdata) == "table" and public(tdata.type) then
      local unitType = _G.Enum and _G.Enum.TooltipDataType and _G.Enum.TooltipDataType.Unit or 2
      if tdata.type == unitType then
        tooltipIsUnit = true
        return nil, false, false
      end
    end
  end
  if tip.GetItem then
    local ok, iName, iLink = pcall(tip.GetItem, tip)
    if not ok or iName ~= nil or iLink ~= nil then return nil, false, false end
  end
  if tip.GetSpell then
    local ok, sName, sId = pcall(tip.GetSpell, tip)
    if not ok or sName ~= nil or sId ~= nil then return nil, false, false end
  end

  local lines = readTooltipLines(4)
  if not lines then return nil, false, false end
  -- Reject lingering unit title, hostile-red titles, or unit-metadata lines ("Level 12 Humanoid", "<Guild>", "PvP").
  if tooltipLastUnitTitle and lines[1].text == tooltipLastUnitTitle then
    return nil, false, false
  end
  if lines[1].red then return nil, false, false end
  for i = 2, #lines do
    if isUnitTooltipLine(lines[i].text, lines[i].lower) then
      tooltipIsUnit = true
      return nil, false, false
    end
  end

  local title = lines[1].lower
  local locked = false
  for i = 2, #lines do
    if lines[i].red then locked = true end
  end

  -- Check profession / requirement lines first (most accurate for veins, herbs, locks).
  for i = 2, #lines do
    local low, red = lines[i].lower, lines[i].red
    if string.find(low, "mining", 1, true) then
      return "mine", not red, red
    elseif string.find(low, "herbalism", 1, true) then
      return "herb", not red, red
    elseif string.find(low, "lockpicking", 1, true) or low == "locked" or string.find(low, "locked", 1, true) then
      return "lock", not red, red
    elseif string.find(low, "engineering", 1, true) then
      return "engineer", not red, red
    end
  end

  -- Name heuristics for nodes & classic world objects whose tooltip has only line 1.
  if string.find(title, "vein", 1, true) or string.find(title, "deposit", 1, true)
    or string.find(title, "ore", 1, true) or string.find(title, "mineral", 1, true) then
    return "mine", not locked, locked
  elseif string.find(title, "fishing bobber", 1, true) then
    return "fish", true, false
  elseif string.find(title, "mailbox", 1, true) then
    return "mail", true, false
  elseif string.find(title, "lockbox", 1, true) then
    return "lock", not locked, locked
  end

  -- Any other named interactive 3D world object (chests, crates, quest items, forges, portals, signs).
  return "object", not locked, locked
end

local function isInteractableNPC(unit)
  if not yes(_G.UnitExists, unit) then return false, false end
  if yes(_G.UnitIsPlayer, unit) then return false, false end
  if yes(_G.UnitIsDead, unit) or yes(_G.UnitIsDeadOrGhost, unit) then return false, false end
  -- Fail closed on secret/unknown values: never show gold on anything attackable.
  if query(_G.UnitCanAttack, "player", unit) ~= false then return false, false end
  if query(_G.UnitIsEnemy, "player", unit) ~= false then return false, false end
  local reaction = number(_G.UnitReaction, "player", unit)
  if reaction and reaction <= 3 then return false, false end
  if not yes(_G.UnitIsInteractable, unit) then return false, false end
  local inRange = yes(_G.CheckInteractDistance, unit, 2) or yes(_G.CheckInteractDistance, unit, 3)
  return true, inRange
end
local function isFriendlyUnit(unit)
  if not yes(_G.UnitExists, unit) or not yes(_G.UnitIsVisible, unit) then return false end
  if isAttackableUnit(unit) or yes(_G.UnitIsDead, unit) or yes(_G.UnitIsDeadOrGhost, unit) then return false end
  if query(_G.UnitCanAttack, "player", unit) ~= false then return false end
  if yes(_G.UnitCanAssist, "player", unit) then return true end
  local reaction = number(_G.UnitReaction, "player", unit)
  return reaction ~= nil and reaction >= 5
end

-- 4-strip hollow Aura105 cutout so the center diamond rotates cleanly in place.
local function attachHollowStrips(frame, blendMode)
  local strips = {}
  local coords = {
    {0, 1, 0, HOLLOW_T},
    {0, 1, HOLLOW_B, 1},
    {0, HOLLOW_L, HOLLOW_T, HOLLOW_B},
    {HOLLOW_R, 1, HOLLOW_T, HOLLOW_B},
  }
  for i = 1, 4 do
    local t = frame:CreateTexture(nil, "ARTWORK")
    t:SetTexture(media .. "Aura105", "CLAMP", "CLAMP")
    t:SetBlendMode(blendMode or "BLEND")
    t:SetTexCoord(coords[i][1], coords[i][2], coords[i][3], coords[i][4])
    t:Hide()
    strips[i] = t
  end
  frame.hollowStrips = strips
end

local function layoutHollowStrips(frame, w, h)
  local strips = frame.hollowStrips
  if not strips then return end
  local topH = h * HOLLOW_T
  local midH = h * (HOLLOW_B - HOLLOW_T)
  local botH = h * (1 - HOLLOW_B)
  local leftW = w * HOLLOW_L
  local rightW = w * (1 - HOLLOW_R)
  strips[1]:ClearAllPoints()
  strips[1]:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, 0)
  strips[1]:SetSize(w, topH)
  strips[2]:ClearAllPoints()
  strips[2]:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", 0, 0)
  strips[2]:SetSize(w, botH)
  strips[3]:ClearAllPoints()
  strips[3]:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, -topH)
  strips[3]:SetSize(leftW, midH)
  strips[4]:ClearAllPoints()
  strips[4]:SetPoint("TOPRIGHT", frame, "TOPRIGHT", 0, -topH)
  strips[4]:SetSize(rightW, midH)
end

local function setCrestHollow(frame, hollow)
  if not frame or not frame.hollowStrips then return end
  hollow = hollow and true or false
  if frame.isHollow == hollow then return end
  frame.isHollow = hollow
  if hollow then
    frame.texture:Hide()
    layoutHollowStrips(frame, frame:GetWidth(), frame:GetHeight())
    for i = 1, 4 do frame.hollowStrips[i]:Show() end
  else
    for i = 1, 4 do frame.hollowStrips[i]:Hide() end
    frame.texture:Show()
  end
end

local function setCrestColor(frame, r, g, b, a)
  if not frame then return end
  frame.texture:SetVertexColor(r, g, b, a)
  if frame.hollowStrips then
    for i = 1, 4 do frame.hollowStrips[i]:SetVertexColor(r, g, b, a) end
  end
end

-- Linear progress artwork is clipped geometrically. Cropping uses the exact
-- saved zoom (1 + crop) and artwork rotation, including non-square Execute UVs.
local function setProgressTexture(texture, frame, d, progress)
  progress = math.max(0.0001, clamp(progress))
  texture:ClearAllPoints()
  texture:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT")
  texture:SetSize(frame:GetWidth(), frame:GetHeight() * progress)
  local hordeFill = frame.id == "Cursor GCD "
  local radians = math.rad(d.rotation or 0)
  local cosine, sine = math.cos(radians), math.sin(radians)
  local function uv(u, v)
    -- GCD fills the existing Horde silhouette; its imported crop/23.5px
    -- rectangle otherwise renders the same art at only 71.2% of the base.
    local x = (u - 0.5) * (hordeFill and 1 or 1.4142 / (1 + (d.crop_x or 0)))
    local y = (v - 0.5) * (hordeFill and 1 or 1.4142 / (1 + (d.crop_y or 0)))
    return 0.5 + x * cosine - y * sine - (d.user_x or 0),
      0.5 + x * sine + y * cosine + (d.user_y or 0)
  end
  local ulx, uly = uv(0, 1 - progress)
  local llx, lly = uv(0, 1)
  local urx, ury = uv(1, 1 - progress)
  local lrx, lry = uv(1, 1)
  texture:SetTexCoord(ulx, uly, llx, lly, urx, ury, lrx, lry)
end

local function makeFrame(id, index)
  local d = data[id]
  local parent = d.anchorFrameType == "MOUSE" and mouseAnchor or group
  local frame = CreateFrame("Frame", nil, parent)
  frame:SetSize(d.width, d.height)
  frame:SetPoint(d.selfPoint, parent, "CENTER", d.xOffset, d.yOffset)
  -- Owner-selected foreground mouseover glow; the imported aura used BACKGROUND.
  -- Owner: the mouseover dot and glow come in BEHIND the brighter target dot
  -- (Target Range, TOOLTIP), so both sit one strata lower, still above the UI.
  local layer = strata[d.frameStrata] or "MEDIUM"
  if id == "Mouseover Glow" or id == "Mouseover Dot" then layer = "HIGH" end
  frame:SetFrameStrata(layer)
  frame:SetFrameLevel(group:GetFrameLevel() + index * 4)
  frame.baseStrata = layer
  frame.baseLevel = frame:GetFrameLevel()
  frame:EnableMouse(false)
  frame:SetAlpha(d.alpha or 1)
  frame:Hide()
  frame.id, frame.data = id, d
  if id == "Cursor GCD " then
    frame.fillWidth, frame.fillHeight = data["No Combat"].width, data["No Combat"].height
    frame:SetSize(frame.fillWidth, frame.fillHeight)
  end
  if d.regionType == "progresstexture" then
    local background = frame:CreateTexture(nil, "BACKGROUND")
    background:SetTexture(texturePath(d.sameTexture and d.foregroundTexture or d.backgroundTexture), "CLAMP", "CLAMP")
    background:SetVertexColor(unpack(d.backgroundColor))
    background:SetBlendMode(d.blendMode)
    setProgressTexture(background, frame, d, 1)
    frame.background = background
    frame.smoothedProgress = 0.667
  end
  local foreground = frame:CreateTexture(nil, "ARTWORK")
  foreground:SetTexture(texturePath(d.regionType == "progresstexture" and d.foregroundTexture or d.texture),
    d.regionType == "texture" and "CLAMPTOBLACKADDITIVE" or "CLAMP",
    d.regionType == "texture" and "CLAMPTOBLACKADDITIVE" or "CLAMP")
  foreground:SetVertexColor(unpack(d.regionType == "progresstexture" and d.foregroundColor or d.color))
  foreground:SetBlendMode(d.blendMode)
  foreground:SetAllPoints(frame)
  if d.regionType == "progresstexture" then setProgressTexture(foreground, frame, d, 1) end
  if id == "Mouseover Dot" then
    -- Aura104 supplies the central-diamond shape used by the dot. Its only
    -- nontransparent pixels occupy [51,77) x [32,62) in the 128px source.
    foreground:SetTexture(media .. "Aura104", "CLAMP", "CLAMP")
    foreground:SetTexCoord(0, 1, 0, 1)
  elseif id == "Mouseover Glow" then
    -- Owner: the soft round glow of the original aura (Aura22, additive, alpha 0.35).
    foreground:SetTexture(media .. "Aura22", "CLAMP", "CLAMP")
    foreground:SetTexCoord(0, 1, 0, 1)
  end
  frame.texture = foreground
  if id == "No Combat" or id == "Combat" or id == "Target" then
    attachHollowStrips(frame, d.blendMode)
    layoutHollowStrips(frame, d.width, d.height)
  end
  module.frames[id] = frame
end

local function makeSwissArmyLayers()
  local base = module.frames["No Combat"]
  local targetFrame = module.frames.Target
  if not base then return end
  local d = base.data

  -- Bright gold interact crest tint sitting at MEDIUM strata cleanly BELOW
  -- Mouseover Glow / Mouseover Dot / Target Range (while suppressing Target's
  -- red bleed underneath so dead lootable corpses are pure gold, never red+gold).
  interactCrest = CreateFrame("Frame", "SquancherHordeReticleInteract", group)
  interactCrest:SetSize(d.width, d.height)
  interactCrest:SetPoint("CENTER", base, "CENTER", 0, 0)
  interactCrest:SetFrameStrata("MEDIUM")
  interactCrest:SetFrameLevel((targetFrame and targetFrame:GetFrameLevel() or base:GetFrameLevel()) + 2)
  interactCrest.baseStrata = "MEDIUM"
  interactCrest.baseLevel = interactCrest:GetFrameLevel()
  interactCrest:SetAlpha(0.92)
  interactCrest:EnableMouse(false)
  local accTex = interactCrest:CreateTexture(nil, "ARTWORK")
  accTex:SetTexture(media .. "Aura105", "CLAMP", "CLAMP")
  accTex:SetBlendMode("BLEND")
  accTex:SetAllPoints(interactCrest)
  interactCrest.texture = accTex
  attachHollowStrips(interactCrest, "BLEND")
  layoutHollowStrips(interactCrest, d.width, d.height)
  interactCrest:Hide()

  -- Centered rotating diamond core at MEDIUM strata (same plane as the Horde crest,
  -- cleanly BEHIND Mouseover Glow / Mouseover Dot / Target Range so it never clashes
  -- with range dots or adds a heavy outline blob).
  compassCore = CreateFrame("Frame", "SquancherHordeReticleCompassCore", group)
  compassCore:SetSize(d.width, d.height)
  compassCore:SetPoint("CENTER", base, "CENTER", 0, 0)
  compassCore:SetFrameStrata("MEDIUM")
  compassCore:SetFrameLevel((targetFrame and targetFrame:GetFrameLevel() or base:GetFrameLevel()) + 3)
  compassCore.baseStrata = "MEDIUM"
  compassCore.baseLevel = compassCore:GetFrameLevel()
  compassCore:EnableMouse(false)

  local voiceHalo = compassCore:CreateTexture(nil, "BACKGROUND", nil, -2)
  voiceHalo:SetTexture(media .. "Aura22", "CLAMP", "CLAMP")
  voiceHalo:SetBlendMode("ADD")
  voiceHalo:SetSize(32, 32)
  voiceHalo:Hide()
  compassCore.voiceHalo = voiceHalo

  local coreDark = compassCore:CreateTexture(nil, "BORDER")
  coreDark:SetTexture(media .. "Aura104", "CLAMP", "CLAMP")
  coreDark:SetBlendMode("BLEND")
  compassCore.dark = coreDark

  local coreTint = compassCore:CreateTexture(nil, "ARTWORK")
  coreTint:SetTexture(media .. "Aura104", "CLAMP", "CLAMP")
  coreTint:SetBlendMode("BLEND")
  compassCore.tint = coreTint

  local coreGlow = compassCore:CreateTexture(nil, "OVERLAY", nil, 0)
  coreGlow:SetTexture(media .. "Aura104", "CLAMP", "CLAMP")
  coreGlow:SetBlendMode("ADD")
  compassCore.glow = coreGlow

  local coreHot = compassCore:CreateTexture(nil, "OVERLAY", nil, 2)
  coreHot:SetTexture(media .. "Aura104", "CLAMP", "CLAMP")
  coreHot:SetBlendMode("ADD")
  coreHot:Hide()
  compassCore.hot = coreHot
  compassCore:Hide()

  -- Delicate orbiting chevron + quiet yard readout (HIGH strata, below Mouseover Dot).
  compassOrbit = CreateFrame("Frame", "SquancherHordeReticleCompassOrbit", group)
  compassOrbit:SetSize(d.width, d.height)
  compassOrbit:SetPoint("CENTER", base, "CENTER", 0, 0)
  compassOrbit:SetFrameStrata("HIGH")
  local glowFrame = module.frames["Mouseover Glow"]
  compassOrbit:SetFrameLevel((glowFrame and glowFrame:GetFrameLevel() or base:GetFrameLevel() + 30) + 1)
  compassOrbit.baseStrata = "HIGH"
  compassOrbit.baseLevel = compassOrbit:GetFrameLevel()
  compassOrbit:EnableMouse(false)

  local halo = compassOrbit:CreateTexture(nil, "BACKGROUND")
  halo:SetTexture(media .. "Aura22", "CLAMP", "CLAMP")
  halo:SetBlendMode("ADD")
  halo:SetSize(18, 18)
  compassOrbit.halo = halo

  local tipShadow = compassOrbit:CreateTexture(nil, "BORDER")
  tipShadow:SetTexture(indicatorMedia .. "chevron", "CLAMP", "CLAMP")
  tipShadow:SetSize(10.5, 10.5)
  compassOrbit.tipShadow = tipShadow

  local tip = compassOrbit:CreateTexture(nil, "ARTWORK")
  tip:SetTexture(indicatorMedia .. "chevron", "CLAMP", "CLAMP")
  tip:SetSize(8.8, 8.8)
  compassOrbit.tip = tip

  local distText = compassOrbit:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  local fontPath = (GameFontNormalSmall and GameFontNormalSmall:GetFont()) or STANDARD_TEXT_FONT
  distText:SetFont(fontPath, 8, "OUTLINE")
  distText:SetTextColor(0.94, 0.84, 0.50, 0.80)
  distText:SetShadowOffset(1, -1)
  distText:SetShadowColor(0, 0, 0, 0.75)
  distText:SetPoint("TOP", compassOrbit, "CENTER", 0, -22)
  distText:Hide()
  compassOrbit.distText = distText
  compassOrbit:Hide()

  -- High-strata companion voice glow + breathing sonar ring centered on
  -- mouseAnchor so it sits dead-center in the Horde diamond during mouselook
  -- and glides smoothly with the free cursor when maps/menus are open.
  voiceOrbit = CreateFrame("Frame", "SquancherHordeReticleVoiceOrbit", mouseAnchor)
  voiceOrbit:SetSize(d.width, d.height)
  voiceOrbit:SetPoint("CENTER", mouseAnchor, "CENTER", 0, 0)
  voiceOrbit:SetFrameStrata("HIGH")
  voiceOrbit:SetFrameLevel(math.max(1, compassOrbit:GetFrameLevel() - 1))
  voiceOrbit.baseStrata = "HIGH"
  voiceOrbit.baseLevel = voiceOrbit:GetFrameLevel()
  voiceOrbit:EnableMouse(false)

  local vHalo = voiceOrbit:CreateTexture(nil, "BACKGROUND")
  vHalo:SetTexture(media .. "Aura22", "CLAMP", "CLAMP")
  vHalo:SetBlendMode("ADD")
  vHalo:SetSize(48, 48)
  voiceOrbit.halo = vHalo

  local vInner = voiceOrbit:CreateTexture(nil, "ARTWORK")
  vInner:SetTexture(crosshairMedia .. "circle", "CLAMP", "CLAMP")
  vInner:SetBlendMode("ADD")
  vInner:SetSize(14, 14)
  voiceOrbit.innerRing = vInner

  local vWave = voiceOrbit:CreateTexture(nil, "OVERLAY")
  vWave:SetTexture(crosshairMedia .. "circle", "CLAMP", "CLAMP")
  vWave:SetBlendMode("ADD")
  vWave:SetSize(22, 22)
  voiceOrbit.waveRing = vWave
  voiceOrbit:Hide()

  -- Custom morphing core sitting DEAD-CENTER inside the hollow Horde crest
  -- socket (HIGH strata, right at Mouseover Dot's plane, lit by Aura22).
  -- Supports both textured Aura104 center swaps (gold ore nugget for mining)
  -- and custom geometric silhouettes (leaf, dagger, loot star, ring, padlock, etc.).
  morphCore = CreateFrame("Frame", "SquancherHordeReticleMorphCore", group)
  morphCore:SetSize(d.width, d.height)
  morphCore:SetPoint("CENTER", base, "CENTER", 0, 0)
  morphCore:SetFrameStrata("HIGH")
  local dotFrame = module.frames["Mouseover Dot"]
  morphCore:SetFrameLevel((dotFrame and dotFrame:GetFrameLevel() or base:GetFrameLevel() + 40) + 1)
  morphCore.baseStrata = "HIGH"
  morphCore.baseLevel = morphCore:GetFrameLevel()
  morphCore:EnableMouse(false)
  morphCore.parts = {}
  for i = 1, 5 do
    local sh = morphCore:CreateTexture(nil, "BORDER")
    sh:Hide()
    local fg = morphCore:CreateTexture(nil, "ARTWORK")
    fg:Hide()
    morphCore.parts[i] = { shadow = sh, fg = fg }
  end
  local coreMask = morphCore:CreateMaskTexture()
  coreMask:SetTexture(media .. "Aura104", "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
  morphCore.coreMask = coreMask

  local coreOutline = morphCore:CreateTexture(nil, "BORDER")
  coreOutline:SetTexture(media .. "Aura104", "CLAMP", "CLAMP")
  coreOutline:SetBlendMode("BLEND")
  coreOutline:Hide()
  morphCore.coreOutline = coreOutline

  local coreFill = morphCore:CreateTexture(nil, "ARTWORK")
  coreFill:SetBlendMode("BLEND")
  coreFill:AddMaskTexture(coreMask)
  coreFill:Hide()
  morphCore.coreFill = coreFill

  local coreLuster = morphCore:CreateTexture(nil, "OVERLAY")
  coreLuster:SetBlendMode("ADD")
  coreLuster:AddMaskTexture(coreMask)
  coreLuster:Hide()
  morphCore.coreLuster = coreLuster
  morphCore:Hide()
end

local questMapCache = { mapID = nil, at = 0, list = nil }

local function validUnitCoord(v)
  return type(v) == "number" and public(v) and v == v and v >= 0 and v <= 1
end

local function makeMapPos(x, y)
  if not (validUnitCoord(x) and validUnitCoord(y) and (x > 0 or y > 0)) then return nil end
  if _G.CreateVector2D then
    local ok, vec = pcall(_G.CreateVector2D, x, y)
    if ok and vec then return vec end
  end
  return { x = x, y = y }
end

local function readVecXY(v)
  if type(v) ~= "table" then return nil, nil end
  local x, y
  if type(v.GetXY) == "function" then
    local ok, vx, vy = pcall(v.GetXY, v)
    if ok then x, y = vx, vy end
  else
    x, y = v.x, v.y
  end
  if type(x) == "number" and public(x) and x == x
    and type(y) == "number" and public(y) and y == y then
    return x, y
  end
  return nil, nil
end

local function extractVecPos(v)
  local x, y = readVecXY(v)
  return makeMapPos(x, y)
end

local function resolveQuestWaypoint(qid, pMap, now)
  if not (qid and qid > 0) then return nil, nil end
  local qLog = _G.C_QuestLog
  if qLog and type(qLog.GetNextWaypoint) == "function" then
    local ok, mapID, qx, qy = pcall(qLog.GetNextWaypoint, qid)
    if ok and public(mapID) and type(mapID) == "number" and mapID > 0 then
      local pos = makeMapPos(qx, qy)
      if pos then return mapID, pos end
    end
  end
  if pMap and pMap > 0 and qLog and type(qLog.GetNextWaypointForMap) == "function" then
    local ok, r1, r2, r3 = pcall(qLog.GetNextWaypointForMap, qid, pMap)
    if ok then
      if public(r3) and type(r3) == "number" and public(r1) and type(r1) == "number" and r1 > 0 then
        local pos = makeMapPos(r2, r3)
        if pos then return r1, pos end
      end
      local pos = makeMapPos(r1, r2)
      if pos then return pMap, pos end
    end
  end
  if type(_G.QuestPOIGetIconInfo) == "function" then
    local ok, _, posX, posY = pcall(_G.QuestPOIGetIconInfo, qid)
    if ok then
      local pos = makeMapPos(posX, posY)
      if pos then
        local taskMap = _G.C_TaskQuest and query(_G.C_TaskQuest.GetQuestZoneID, qid)
        local destMap = (type(taskMap) == "number" and taskMap > 0) and taskMap or pMap
        if destMap then return destMap, pos end
      end
    end
  end
  if pMap and pMap > 0 and qLog and type(qLog.GetQuestsOnMap) == "function" then
    if questMapCache.mapID ~= pMap or (now - questMapCache.at) >= 0.25 then
      questMapCache.mapID = pMap
      questMapCache.at = now
      questMapCache.list = query(qLog.GetQuestsOnMap, pMap)
    end
    local list = questMapCache.list
    if type(list) == "table" then
      for i = 1, #list do
        local entry = list[i]
        if type(entry) == "table" and public(entry.questID) and entry.questID == qid then
          local pos = makeMapPos(entry.x, entry.y)
          if pos then return pMap, pos end
        end
      end
    end
  end
  return nil, nil
end

local function resolveSuperTrackedObjective(pMap, now)
  local st = _G.C_SuperTrack
  if not st then return nil, nil end

  if st.IsSuperTrackingCorpse and yes(st.IsSuperTrackingCorpse)
    and pMap and _G.C_DeathInfo and _G.C_DeathInfo.GetCorpseMapPosition then
    local pos = extractVecPos(query(_G.C_DeathInfo.GetCorpseMapPosition, pMap))
    if pos then return pMap, pos end
  end

  if st.GetSuperTrackedQuestID then
    local qid = query(st.GetSuperTrackedQuestID)
    if type(qid) == "number" and qid > 0 then
      local qMap, qPos = resolveQuestWaypoint(qid, pMap, now)
      if qMap and qPos then return qMap, qPos end
    end
  end

  if pMap and st.GetNextWaypointForMap then
    local ok, r1, r2, r3 = pcall(st.GetNextWaypointForMap, pMap)
    if ok then
      if public(r3) and type(r3) == "number" and public(r1) and type(r1) == "number" and r1 > 0 then
        local pos = makeMapPos(r2, r3)
        if pos then return r1, pos end
      end
      local pos = makeMapPos(r1, r2)
      if pos then return pMap, pos end
    end
  end

  if pMap and _G.C_AreaPoiInfo and _G.C_AreaPoiInfo.GetAreaPOIInfo then
    if st.GetSuperTrackedMapPin then
      local ok, _, poiID = pcall(st.GetSuperTrackedMapPin)
      if ok and public(poiID) and type(poiID) == "number" and poiID > 0 then
        local info = query(_G.C_AreaPoiInfo.GetAreaPOIInfo, pMap, poiID)
        local pos = info and extractVecPos(info.position)
        if pos then return pMap, pos end
      end
    end
    if st.GetSuperTrackedContent then
      local ok, _, contentID = pcall(st.GetSuperTrackedContent)
      if ok and public(contentID) and type(contentID) == "number" and contentID > 0 then
        local info = query(_G.C_AreaPoiInfo.GetAreaPOIInfo, pMap, contentID)
        local pos = info and extractVecPos(info.position)
        if pos then return pMap, pos end
      end
    end
  end

  return nil, nil
end

local function computeCompassTarget(now)
  if module.testMode == "compass" or module.testMode == "all" then
    local sweep = wrapAngle((now % 8) / 8 * math.pi * 2)
    return sweep, 142, "user"
  end
  if not setting("hordeReticleCompass", true) then return nil end
  -- Keep combat and active reticle mouseover completely uncluttered: hide the
  -- waypoint compass in combat or while the mouseover gate is open.
  local gateOpen = addon.IsNativeMouseoverOpen and addon:IsNativeMouseoverOpen() or false
  if gateOpen or (module.inCombat and setting("hordeReticleCompassCombatDim", true)) then
    return nil
  end
  if module.testMode == "red" or module.testMode == "gold" or module.testMode == "green"
    or SWISS_STYLES[module.testMode or ""] or module.testMode == "mine_locked" or module.test then
    return nil
  end
  local mapApi = _G.C_Map
  if not mapApi then return nil end

  local pMap = query(mapApi.GetBestMapForUnit, "player")
  if not pMap then return nil end

  local wp = addon.GetOwnerUserWaypoint and addon:GetOwnerUserWaypoint()
    or (mapApi.HasUserWaypoint and mapApi.HasUserWaypoint() and mapApi.GetUserWaypoint())
  local userPos = wp and wp.uiMapID and extractVecPos(wp.position) or nil
  local hasUserWp = (wp and wp.uiMapID and userPos) and true or false
  local trackQuests = setting("hordeReticleCompassQuests", true)
  local st = _G.C_SuperTrack
  local superAny = st and st.IsSuperTrackingAnything and yes(st.IsSuperTrackingAnything) or false

  local wpMapID, wpPos, kind
  if hasUserWp then
    wpMapID, wpPos, kind = wp.uiMapID, userPos, "user"
  else
    compass.userWpKey = nil
    compass.userWpArmed = false
    if trackQuests and superAny then
      local qMap, qPos = resolveSuperTrackedObjective(pMap, now)
      if qMap and qPos then
        wpMapID, wpPos, kind = qMap, qPos, "quest"
      end
    end
    if not wpMapID and trackQuests then
      local qMap, qPos = resolveSuperTrackedObjective(pMap, now)
      if qMap and qPos then
        wpMapID, wpPos, kind = qMap, qPos, "quest"
      end
    end
  end
  if not (wpMapID and wpPos) then return nil end

  local pPos = extractVecPos(query(mapApi.GetPlayerMapPosition, pMap, "player"))
  local px, py = readVecXY(pPos)
  local wx, wy = readVecXY(wpPos)
  if not (px and py and wx and wy) then return nil end

  local toNorth, toWest
  if pMap == wpMapID then
    local ok, w, h = pcall(mapApi.GetMapWorldSize, pMap)
    if ok and type(w) == "number" and type(h) == "number" and w > 0 and h > 0 then
      toWest = -(wx - px) * w
      toNorth = -(wy - py) * h
    end
  end
  if not toNorth and mapApi.GetWorldPosFromMapPos then
    local ok1, c1, w1 = pcall(mapApi.GetWorldPosFromMapPos, pMap, pPos)
    local ok2, c2, w2 = pcall(mapApi.GetWorldPosFromMapPos, wpMapID, wpPos)
    local x1, y1 = readVecXY(w1)
    local x2, y2 = readVecXY(w2)
    if ok1 and ok2 and c1 and c1 == c2 and x1 and x2 then
      toNorth = x2 - x1
      toWest = y2 - y1
    end
  end
  if not (toNorth and toWest) then return nil end

  local dist = math.sqrt(toNorth * toNorth + toWest * toWest)
  if kind == "user" then
    local wpKey = string.format("%d:%d:%.4f:%.4f", addon._waypointSerial or 0, wpMapID, wx, wy)
    if wpKey ~= compass.userWpKey then
      compass.userWpKey = wpKey
      compass.userWpArmed = (dist ~= nil and dist > (ARRIVAL_CLEAR_YARDS + 6))
    elseif not compass.userWpArmed and dist ~= nil and dist > (ARRIVAL_CLEAR_YARDS + 6) then
      compass.userWpArmed = true
    end
    if compass.userWpArmed and dist ~= nil and dist <= ARRIVAL_CLEAR_YARDS
      and setting("hordeReticleCompassAutoClear", true)
      and (not addon._lastWaypointSetAt or (now - addon._lastWaypointSetAt) > 2.5)
      and (now - (compass.clearedAt or 0)) > 2.0 then
      compass.clearedAt = now
      compass.arrivalFlashAt = now
      if addon.ClearWaypoint then addon:ClearWaypoint(true) end
      return nil
    end
  end

  local facing = number(_G.GetPlayerFacing)
  if not facing then return nil end
  local swivel = addon.GetCameraSwivelRadians and addon:GetCameraSwivelRadians() or 0
  local targetHeading = math.atan2(toWest, toNorth)
  local rel = wrapAngle(targetHeading - (facing + swivel))
  return rel, dist, kind
end

local function active(frame, show)
  show = show and true or false
  if frame.active == show then return end
  frame.active = show
  local now = GetTime()
  if show then
    frame.shownAt = now
    frame.finishedAt = nil
    frame:Show()
    if frame.id == "Execute" and _G.PlaySoundFile then
      _G.PlaySoundFile(media .. "throwknife.ogg", "Master")
    end
  elseif frame:IsShown() then
    local finish = frame.data.animation.finish
    if finish and finish.type ~= "none" then frame.finishedAt = now else frame:Hide() end
  end
end

local function updatePet()
  local frame = module.frames["Pet Tracker"]
  local plate, petUnit
  if _G.C_NamePlate and _G.C_NamePlate.GetNamePlates then
    for _, candidate in ipairs(_G.C_NamePlate.GetNamePlates()) do
      local unit = candidate.namePlateUnitToken
        or (candidate.UnitFrame and candidate.UnitFrame.unit)
      local reaction = unit and number(_G.UnitReaction, "player", unit)
      if unit and yes(_G.UnitIsUnit, unit, "pet") and not yes(_G.UnitIsPlayer, unit)
        and reaction and reaction >= 5 then
        plate, petUnit = candidate, unit
        break
      end
    end
  end
  if frame.plate ~= plate then
    frame.plate = plate
    frame:SetParent(plate or group)
    frame:ClearAllPoints()
    frame:SetPoint("CENTER", plate or group, "CENTER", 0, 40)
  end
  frame.unit = petUnit
  -- Owner: half the imported 50px claw; white at rest, then by the pet's
  -- threat on its mob (the pet's target, else mine): red while it holds
  -- aggro, orange while it is losing it, pulsing yellow at 1.25 size once the
  -- mob is on me, pulsing orange for any other pet combat.
  local state
  if plate and yes(_G.UnitAffectingCombat, "pet") then
    local mob = yes(_G.UnitCanAttack, "pet", "pettarget") and "pettarget" or subject()
    local pet = number(_G.UnitThreatSituation, "pet", mob)
    local me = number(_G.UnitThreatSituation, "player", mob)
    state = pet == 3 and "holds" or pet == 2 and "losing" or me and me >= 2 and "onMe" or "combat"
  end
  frame.petState = state
  local size = frame.data.width * 0.5 * (state == "onMe" and 1.25 or 1)
  frame.fillWidth, frame.fillHeight = size, size
  active(frame, plate ~= nil)
end

function module:Refresh()
  if not self.initialized then return end
  questMapCache.at = 0
  questMapCache.list = nil
  local combat = yes(_G.UnitAffectingCombat, "player")
  self.inCombat = combat
  local _, class = _G.UnitClass("player")
  active(self.frames["No Combat"], self.enabled)
  active(self.frames.Combat, self.enabled and combat)
  active(self.frames.Target, self.enabled and yes(_G.UnitExists, subject()))
  active(self.frames["Cursor GCD "], self.enabled and combat)
  local power = number(_G.UnitPower, "player")
  local maximum = number(_G.UnitPowerMax, "player")
  self.powerProgress = power and maximum and maximum > 0 and power / maximum or 0
  active(self.frames["Low Mana"], self.enabled and combat and power ~= nil
    and maximum ~= nil and maximum > 0 and power / maximum * 100 < 15)
  -- Explicit correction: the saved Conditions trigger ignored its raw HP <20
  -- filter. Honor that stored filter, without inventing a percentage threshold.
  local health = number(_G.UnitHealth, "player")
  active(self.frames["Low Health"], self.enabled and combat and health ~= nil and health < 20)
  active(self.frames.Execute, self.enabled and combat and usableKillShot())
  if self.frames["Low Mana"].active or self.frames["Low Health"].active or self.frames.Execute.active then
    self.warningPulseStart = self.warningPulseStart or GetTime() + 0.25
  else
    self.warningPulseStart = nil
  end

  -- Unified Swiss-army context classification:
  --   1. Preview test modes (gold, green, red, mine, mine_locked, herb, skin, loot, lock, fish, mail, object)
  --   2. Dead corpse under reticle -> loot / skin / mine / herb / engineer salvage
  --   3. Interactable friendly/neutral NPC -> interact (+ dynamic native NPC cursor icon)
  --   4. Living hostile mob -> owner's exact original crimson glow + ruby center dot
  --   5. Friendly unit while reticle open -> silky emerald twin of the original glow + dot
  --   6. 3D World GameObject (no unit, GameTooltip on WorldFrame) -> mining vein, herb, chest, lockbox, mailbox, bobber, quest object!
  local gateOpen = addon.IsNativeMouseoverOpen and addon:IsNativeMouseoverOpen() or false
  local overWorld = isCursorOverWorld()
  local rawMouseUnit = yes(_G.UnitExists, "mouseover")
  if rawMouseUnit and _G.GameTooltip and _G.GameTooltip.IsShown and _G.GameTooltip:IsShown() then
    tooltipIsUnit = true
    local title = readTooltipTitle()
    if title then tooltipLastUnitTitle = title end
  end
  local ctx, ctxInRange, ctxLocked, ctxUnit = nil, false, false, nil
  if self.enabled then
    if self.testMode == "gold" then
      ctx, ctxInRange = "interact", true
    elseif self.testMode == "mine_locked" then
      ctx, ctxInRange, ctxLocked = "mine", false, true
    elseif self.testMode and SWISS_STYLES[self.testMode] then
      ctx, ctxInRange = self.testMode, true
    elseif self.testMode == "green" then
      ctx, ctxInRange = "friendly", true
    elseif self.testMode == "red" or self.test then
      ctx, ctxInRange = "hostile", true
    elseif gateOpen and overWorld then
      -- Track strictly via the 3D world model (never 2D nameplates or UI frames).
      if rawMouseUnit then
        if yes(_G.UnitIsDead, "mouseover") or yes(_G.UnitIsDeadOrGhost, "mouseover") then
          if setting("hordeReticleInteractGold", true) or setting("hordeReticleWorldObjects", true) then
            local hCtx, hRange, hLock = classifyDeadHarvest("mouseover")
            if hCtx then
              ctx, ctxInRange, ctxLocked, ctxUnit = hCtx, hRange, hLock, "mouseover"
            end
          end
        elseif isAttackableUnit("mouseover") then
          -- Never allow any living attackable unit to fall through to gold; follow normal red.
          if hostile("mouseover") then
            ctx, ctxInRange = "hostile", hostileInRange("mouseover", class)
          end
        elseif setting("hordeReticleInteractGold", true) then
          local canInt, intClose = isInteractableNPC("mouseover")
          if canInt then
            ctx, ctxInRange, ctxUnit = "interact", intClose, "mouseover"
          end
        end
        if not ctx and not isAttackableUnit("mouseover") then
          if setting("hordeReticleFriendlyGlow", true) and isFriendlyUnit("mouseover") then
            ctx, ctxInRange = "friendly", true
          end
        end
      else
        -- No unit under open reticle: check 3D world GameObject (mining node, herb, chest, mailbox, bobber, quest object).
        local wCtx, wRange, wLock = classifyWorldObject()
        if wCtx then
          ctx, ctxInRange, ctxLocked = wCtx, wRange, wLock
        end
      end
    elseif not (_G.IsMouselooking and _G.IsMouselooking()) and overWorld and hostile("mouseover") then
      -- Reticle closed: preserve only original free-cursor hostile hover over 3D world models.
      ctx, ctxInRange = "hostile", hostileInRange("mouseover", class)
    end
  end
  self.mouseoverAttackable = self.enabled and overWorld and isAttackableUnit("mouseover") or false
  self.mouseoverContext = ctx
  self.mouseoverInRange = ctxInRange
  self.mouseoverLocked = ctxLocked
  self.mouseoverUnit = ctxUnit

  local showCue = ctx ~= nil
  active(self.frames["Mouseover Glow"], showCue)
  active(self.frames["Mouseover Dot"], showCue)
  self.frames["Mouseover Glow"].inRange = ctxInRange
  self.frames["Mouseover Dot"].inRange = ctxInRange

  local targetHostile = self.enabled and hostile(subject())
  local targetInRange = targetHostile and hostileInRange(subject(), class)
  if self.test or self.testMode == "red" then targetHostile, targetInRange = true, true end
  active(self.frames["Target Range"], targetHostile)
  self.frames["Target Range"].inRange = targetInRange
  self.targetAttackable = yes(_G.UnitCanAttack, "player", subject())
  if self.enabled then updatePet() else active(self.frames["Pet Tracker"], false) end
end

local function transition(frame, now)
  local d = frame.data
  local alpha, scale = d.alpha or 1, 1
  local start = d.animation.start
  local age = now - (frame.shownAt or now)
  if start and start.type == "preset" and age < 0.25 then
    local progress = age / 0.25
    if start.preset == "shrink" then scale = math.max(0.0001, progress) end
    alpha = alpha * progress
  elseif frame.active and d.animation.main.type == "preset"
    and d.animation.main.preset == "pulse" then
    scale = 1 + 0.05 * pulse(math.max(0, now - (module.warningPulseStart or frame.shownAt + 0.25)), 0.75)
  end
  if frame.finishedAt then
    local finish = d.animation.finish
    local duration = finish.type == "custom" and (tonumber(finish.duration) or 1) or 0.25
    local progress = (now - frame.finishedAt) / duration
    if progress >= 1 then frame:Hide(); return end
    if finish.type == "custom" and finish.easeType == "easeOut" then
      progress = 1 - (1 - progress) ^ (finish.easeStrength or 3)
    end
    alpha = (d.alpha or 1) * (1 - progress)
    if finish.preset == "shrink" and finish.type == "preset" then
      scale = math.max(0.0001, 1 - progress)
    end
  end
  -- Keep the progress silhouette registered to its base during fades too.
  if frame.id == "Cursor GCD " then scale = 1 end
  local w, h = (frame.fillWidth or d.width) * scale, (frame.fillHeight or d.height) * scale
  frame:SetSize(w, h)
  if frame.hollowStrips then layoutHollowStrips(frame, w, h) end
  frame:SetAlpha(alpha)
end

function module:GetMouseoverDotOpacity()
  return self.mouseoverDotOpacity or 0
end

local function publishMouseoverDot(opacity)
  module.mouseoverDotOpacity = opacity
  local range = module.frames["Target Range"]
  -- Preserve target-range activation, suppressing its duplicate while any
  -- mouseover jewel (hostile/friendly/interact/gathering/world object) is active.
  local suppressRange = opacity > 0 or (module.mouseoverContext ~= nil and module.mouseoverContext ~= "hostile")
  if range then range.texture:SetAlpha(module.enabled and not suppressRange and 1 or 0) end
  if addon.NameplateIndicators and addon.NameplateIndicators.SetMouseoverDotOpacity then
    addon.NameplateIndicators:SetMouseoverDotOpacity(opacity)
  end
end

local activeSwissStyle, morphGlyphActive

local function effectiveVoiceState(now)
  if module.testMode == "listening" or module.testMode == "thinking" or module.testMode == "speaking" then
    return module.testMode
  end
  if voice.state ~= "idle" and voice.expiresAt > 0 and now >= voice.expiresAt then
    voice.state = "idle"
    voice.expiresAt = 0
  end
  return voice.state
end

function module:SetVoiceState(state, ttl, immediate)
  local norm = type(state) == "string" and string.lower(state) or "idle"
  if norm ~= "listening" and norm ~= "thinking" and norm ~= "speaking" and norm ~= "answered" then
    norm = "idle"
  end
  local now = GetTime()
  voice.state = norm
  voice.changedAt = now
  if norm == "idle" then
    voice.expiresAt = 0
    if immediate then
      voice.alpha = 0
      if compassCore then
        if compassCore.voiceHalo then compassCore.voiceHalo:Hide() end
        if compassCore.hot then compassCore.hot:Hide() end
        if compass.detach <= 0.001 then
          compassCore:Hide()
          if compassOrbit then compassOrbit:Hide() end
        end
      end
      if voiceOrbit then voiceOrbit:Hide() end
    end
  else
    voice.lastActiveState = norm
    -- Snap initial alpha high on first frame so visual chirps feel instantaneous.
    voice.alpha = math.max(voice.alpha, 0.78)
    local dur = tonumber(ttl)
    if not (dur and dur > 0) then
      dur = VOICE_DEFAULT_TTL[norm] or 20.0
    end
    voice.expiresAt = now + math.min(60.0, math.max(0.6, dur))
  end
  return voice.state
end

function module:GetVoiceState()
  return effectiveVoiceState(GetTime())
end

local function renderCompass(now, elapsed, noCombatAlpha, targetTintR, targetTintG, targetTintB, targetTintA)
  if not (compassCore and compassOrbit) then return end
  local dt = elapsed or 0.016
  local rel, dist, kind = nil, nil, nil
  if module.enabled then
    rel, dist, kind = computeCompassTarget(now)
  end
  compass.active = rel ~= nil
  compass.dist = dist
  compass.kind = kind

  local step = math.min(1, dt * 5.5)
  if compass.active then
    compass.detach = math.min(1, compass.detach + step)
    compass.targetAngle = rel
    if not compass.hasAngle then
      compass.angle = rel
      compass.hasAngle = true
    else
      local diff = wrapAngle(rel - compass.angle)
      local follow = math.min(1, dt * 18)
      compass.angle = wrapAngle(compass.angle + diff * follow)
    end
  else
    compass.detach = math.max(0, compass.detach - step)
    if compass.detach <= 0.001 then
      compass.hasAngle = false
    end
  end

  -- Companion voice activity on the center yellow wayfinder diamond.
  local vState = module.enabled and effectiveVoiceState(now) or "idle"
  if vState ~= "idle" then
    voice.lastActiveState = vState
    voice.alpha = math.min(1, voice.alpha + math.min(1, dt * 24.0))
  else
    voice.alpha = math.max(0, voice.alpha - math.min(1, dt * 5.0))
  end

  local visualState = (vState ~= "idle") and vState or voice.lastActiveState
  if voice.alpha > 0.001 then
    local spinRate = 1.45
    if visualState == "thinking" then
      spinRate = 4.60
    elseif visualState == "speaking" or visualState == "answered" then
      spinRate = 0.95
    end
    voice.angle = wrapAngle(voice.angle + dt * spinRate * (0.35 + 0.65 * voice.alpha))
  end

  local hasCompass = compass.detach > 0.001
  local hasVoice = voice.alpha > 0.001
  local hollow = module.enabled and (compass.detach > 0.04 or voice.alpha > 0.04 or morphGlyphActive())
  setCrestHollow(module.frames["No Combat"], hollow)
  setCrestHollow(module.frames.Combat, hollow)
  setCrestHollow(module.frames.Target, hollow)
  if interactCrest then setCrestHollow(interactCrest, hollow) end

  if not module.enabled or (not hasCompass and not hasVoice) then
    if compassCore.voiceHalo then compassCore.voiceHalo:Hide() end
    if compassCore.hot then compassCore.hot:Hide() end
    compassCore:Hide()
    compassOrbit:Hide()
    if voiceOrbit then voiceOrbit:Hide() end
    return
  end

  local base = module.frames["No Combat"]
  local bw, bh = base and base.data.width or 35, base and base.data.height or 35
  local socketX, socketY = bw * SOCKET_NORM_X, bh * SOCKET_NORM_Y
  local t = hasCompass and easeOutCubic(compass.detach) or 0
  local vt = hasVoice and easeOutCubic(voice.alpha) or 0
  local angle = compass.angle
  local sinA, cosA = math.sin(angle), math.cos(angle)
  local dirX, dirY = -sinA, cosA
  local orbitX, orbitY = dirX * COMPASS_ORBIT_RADIUS, dirY * COMPASS_ORBIT_RADIUS
  local compassRot = wrapAngle(angle + math.pi) * t
  local voiceRot = voice.angle

  -- Centered rotating Horde diamond: inherits the EXACT smoky silhouette & tint
  -- of the Horde crest so it looks like the real center gem rotating smoothly in place!
  -- When a mouseover/target jewel is actively lit on top, hold coreRot=0 so no
  -- rotated corner ever peeks out behind the owner's crisp Mouseover Dot / Target Range.
  local baseDW = bw * (DIAM_R - DIAM_L)
  local baseDH = bh * (DIAM_B - DIAM_T)
  local boxSize = math.max(baseDW, baseDH) * 1.14
  local padU = (DIAM_R - DIAM_L) * 0.14
  local padV = (DIAM_B - DIAM_T) * 0.14
  local jewelActive = (module.mouseoverContext ~= nil)
    or module.mouseoverAttackable
    or (module.frames["Target Range"] and module.frames["Target Range"].active and module.frames["Target Range"].inRange)
  local activeRot = hasCompass and compassRot or voiceRot
  local coreRot = jewelActive and 0 or activeRot

  -- Compute companion visual-chirp pulse & color palette:
  --   listening (activated & hearing):   radiant electric azure-blue (BLEND so orange sand stays vivid blue)
  --   thinking  (understood/processing): original warm Horde solar-gold fire (fast processing spin)
  --   speaking / answered (replied):     crisp luminous pure white star-shimmer
  local vR, vG, vB = 0.10, 0.68, 1.00
  local hotR, hotG, hotB = 0.50, 0.90, 1.00
  local ringR, ringG, ringB = 0.30, 0.86, 1.00
  local vPulse = 1.0
  local haloBase = 0.88
  local hotBase = 0.90
  local flareScale = 1.0
  local isBlueState = (visualState == "listening")
  local isWhiteState = (visualState == "speaking" or visualState == "answered")
  if hasVoice then
    if visualState == "thinking" then
      -- Understood & processing: original Horde solar-gold glow
      vR, vG, vB = 1.00, 0.86, 0.22
      hotR, hotG, hotB = 1.00, 0.98, 0.72
      ringR, ringG, ringB = 1.00, 0.94, 0.46
      vPulse = 0.70 + 0.30 * pulse(now, 0.55)
      haloBase = 0.86
      hotBase = 0.92
      flareScale = 1.18 + 0.14 * vPulse
    elseif isWhiteState then
      -- Answered / speaking: crisp luminous pure white glow
      vR, vG, vB = 0.97, 0.99, 1.00
      hotR, hotG, hotB = 1.00, 1.00, 1.00
      ringR, ringG, ringB = 0.94, 0.98, 1.00
      local wave = 0.5 + 0.30 * math.sin(now * 10.5) + 0.20 * math.sin(now * 17.3)
      vPulse = 0.74 + 0.26 * clamp(wave)
      haloBase = 0.86
      hotBase = 0.96
      flareScale = 1.16 + 0.12 * vPulse
    else
      -- Activated & listening: unmistakable radiant breathing azure-blue wayfinder beacon
      vR, vG, vB = 0.10, 0.68, 1.00
      hotR, hotG, hotB = 0.50, 0.90, 1.00
      ringR, ringG, ringB = 0.30, 0.86, 1.00
      vPulse = 0.72 + 0.28 * pulse(now, 1.15)
      haloBase = 0.88
      hotBase = 0.90
      flareScale = 1.16 + 0.14 * vPulse
    end
  end

  if compassCore.voiceHalo then
    if hasVoice and not (module.IsCursorFollowing and module:IsCursorFollowing()) then
      compassCore.voiceHalo:SetBlendMode(isBlueState and "BLEND" or "ADD")
      local haloSize = (38 + 10 * vPulse) * (0.86 + 0.14 * vt)
      local haloAlpha = haloBase * 0.68 * vt * vPulse * (jewelActive and 0.50 or 1.0)
      compassCore.voiceHalo:ClearAllPoints()
      compassCore.voiceHalo:SetPoint("CENTER", compassCore, "CENTER", socketX, socketY)
      compassCore.voiceHalo:SetSize(haloSize, haloSize)
      compassCore.voiceHalo:SetVertexColor(vR, vG, vB, haloAlpha)
      compassCore.voiceHalo:Show()
    else
      compassCore.voiceHalo:Hide()
    end
  end

  if voiceOrbit then
    if hasVoice then
      local dim = jewelActive and 0.45 or 1.0
      local bm = isBlueState and "BLEND" or "ADD"
      voiceOrbit.halo:SetBlendMode(bm)
      voiceOrbit.innerRing:SetBlendMode(bm)
      voiceOrbit.waveRing:SetBlendMode(bm)

      local hSize = (44 + 10 * vPulse) * (0.85 + 0.15 * vt)
      voiceOrbit.halo:ClearAllPoints()
      voiceOrbit.halo:SetPoint("CENTER", voiceOrbit, "CENTER", 0, 0)
      voiceOrbit.halo:SetSize(hSize, hSize)
      voiceOrbit.halo:SetVertexColor(vR, vG, vB, (isBlueState and 0.78 or haloBase) * vt * vPulse * dim)

      local innerSize = (13.5 + 2.4 * vPulse) * (0.90 + 0.10 * vt)
      voiceOrbit.innerRing:ClearAllPoints()
      voiceOrbit.innerRing:SetPoint("CENTER", voiceOrbit, "CENTER", 0, 0)
      voiceOrbit.innerRing:SetSize(innerSize, innerSize)
      voiceOrbit.innerRing:SetVertexColor(ringR, ringG, ringB, 0.94 * vt * vPulse * dim)

      local wavePeriod = (visualState == "thinking") and 0.65 or (isWhiteState and 0.85 or 1.25)
      local phase = ((now - (voice.changedAt or 0)) % wavePeriod) / wavePeriod
      local eased = easeOutCubic(phase)
      local waveSize = 13.0 + eased * ((visualState == "thinking") and 15.0 or 20.0)
      local waveAlpha = math.sin(phase * math.pi) * 0.92 * vt * dim
      voiceOrbit.waveRing:ClearAllPoints()
      voiceOrbit.waveRing:SetPoint("CENTER", voiceOrbit, "CENTER", 0, 0)
      voiceOrbit.waveRing:SetSize(waveSize, waveSize)
      voiceOrbit.waveRing:SetVertexColor(ringR, ringG, ringB, waveAlpha)
      voiceOrbit:Show()
    else
      voiceOrbit:Hide()
    end
  end

  local glowBox = boxSize * (1 + (flareScale - 1) * vt)

  compassCore.dark:ClearAllPoints()
  compassCore.dark:SetPoint("CENTER", compassCore, "CENTER", socketX, socketY)
  compassCore.dark:SetSize(glowBox, glowBox)
  setRotatedSubTexCoord(compassCore.dark, DIAM_L - padU, DIAM_R + padU, DIAM_T - padV, DIAM_B + padV, coreRot)
  -- Match No Combat's exact effective alpha; deepen under blue/white glow so bright Durotar sand gives crisp contrast.
  local darkAlpha = (noCombatAlpha or 0.75) * 0.75
  if hasVoice and (isBlueState or isWhiteState) then
    darkAlpha = math.max(darkAlpha, (isBlueState and 0.94 or 0.86) * vt)
  end
  compassCore.dark:SetVertexColor(0, 0, 0, darkAlpha)

  compassCore.tint:ClearAllPoints()
  compassCore.tint:SetPoint("CENTER", compassCore, "CENTER", socketX, socketY)
  compassCore.tint:SetSize(boxSize, boxSize)
  setRotatedSubTexCoord(compassCore.tint, DIAM_L - padU, DIAM_R + padU, DIAM_T - padV, DIAM_B + padV, coreRot)
  if targetTintA and targetTintA > 0 then
    compassCore.tint:SetVertexColor(targetTintR, targetTintG, targetTintB, targetTintA * 0.5)
    compassCore.tint:Show()
  else
    compassCore.tint:Hide()
  end

  -- Bright luminous center diamond (suppressed while a mouseover/target jewel is active).
  local closePulse = (compass.dist and compass.dist < 30) and (0.88 + 0.12 * pulse(now, 0.9)) or 1
  local r, g, b = 1.0, 0.86, 0.22
  if compass.kind == "quest" then r, g, b = 0.98, 0.88, 0.48 end
  local compassGlowA = hasCompass and (0.82 * t * closePulse) or 0
  local voiceGlowA = hasVoice and (0.98 * vt * vPulse) or 0
  local useVoiceColor = (voiceGlowA >= compassGlowA and hasVoice)
  local glowR = useVoiceColor and vR or r
  local glowG = useVoiceColor and vG or g
  local glowB = useVoiceColor and vB or b
  local glowA = math.max(compassGlowA, voiceGlowA)
  local useBlendDiamond = useVoiceColor and (isBlueState or isWhiteState)

  compassCore.glow:SetBlendMode(useBlendDiamond and "BLEND" or "ADD")
  compassCore.glow:ClearAllPoints()
  compassCore.glow:SetPoint("CENTER", compassCore, "CENTER", socketX, socketY)
  compassCore.glow:SetSize(glowBox, glowBox)
  setRotatedSubTexCoord(compassCore.glow, DIAM_L - padU, DIAM_R + padU, DIAM_T - padV, DIAM_B + padV, coreRot)
  compassCore.glow:SetVertexColor(glowR, glowG, glowB, jewelActive and 0 or glowA)

  if compassCore.hot then
    if hasVoice and not jewelActive then
      compassCore.hot:ClearAllPoints()
      compassCore.hot:SetPoint("CENTER", compassCore, "CENTER", socketX, socketY)
      compassCore.hot:SetSize(glowBox * (isBlueState and 0.92 or 1.08), glowBox * (isBlueState and 0.92 or 1.08))
      setRotatedSubTexCoord(compassCore.hot, DIAM_L - padU, DIAM_R + padU, DIAM_T - padV, DIAM_B + padV, coreRot)
      compassCore.hot:SetVertexColor(hotR, hotG, hotB, (isBlueState and 0.42 or hotBase) * vt * vPulse)
      compassCore.hot:Show()
    else
      compassCore.hot:Hide()
    end
  end
  compassCore:Show()

  if not hasCompass then
    compassOrbit:Hide()
    return
  end

  -- Crisp luminous gold orbiting chevron + warm Aura22 gleam around the crest rim.
  local tx = socketX + (orbitX - socketX) * t
  local ty = socketY + (orbitY - socketY) * t
  local orbitAlpha = clamp(t)

  compassOrbit.tipShadow:ClearAllPoints()
  compassOrbit.tipShadow:SetPoint("CENTER", compassOrbit, "CENTER", tx, ty)
  compassOrbit.tipShadow:SetRotation(compassRot)
  compassOrbit.tipShadow:SetVertexColor(0, 0, 0, orbitAlpha * t * 0.65)

  compassOrbit.tip:ClearAllPoints()
  compassOrbit.tip:SetPoint("CENTER", compassOrbit, "CENTER", tx, ty)
  compassOrbit.tip:SetRotation(compassRot)
  compassOrbit.tip:SetVertexColor(1.0 * closePulse, 0.90 * closePulse, 0.30 * closePulse, orbitAlpha * t * 0.98)

  compassOrbit.halo:ClearAllPoints()
  compassOrbit.halo:SetPoint("CENTER", compassOrbit, "CENTER", tx, ty)
  compassOrbit.halo:SetVertexColor(r, g, b, orbitAlpha * 0.32 * closePulse)

  if compass.dist and setting("hordeReticleCompassDistance", true) and t > 0.35 then
    local label = compass.dist >= 1000
      and string.format("%.1fk", compass.dist / 1000)
      or string.format("%dy", math.floor(compass.dist + 0.5))
    compassOrbit.distText:SetText(label)
    local distY = cosA < -0.55 and -33 or -22
    compassOrbit.distText:ClearAllPoints()
    compassOrbit.distText:SetPoint("TOP", compassOrbit, "CENTER", 0, distY)
    compassOrbit.distText:SetTextColor(1.0, 0.90, 0.44, orbitAlpha * 0.92)
    compassOrbit.distText:Show()
  else
    compassOrbit.distText:Hide()
  end

  compassOrbit:Show()
end

function activeSwissStyle()
  if not module.testMode and (module.mouseoverAttackable or isAttackableUnit("mouseover")) then
    return nil
  end
  local ctx = module.mouseoverContext
  local style = ctx and SWISS_STYLES[ctx]
  if not style then return nil end
  if module.mouseoverLocked then
    return LOCKED_STYLE, style
  end
  return style, style
end

local function renderInteractCrest(now)
  if not interactCrest then return nil, nil, nil, 0 end
  local style = activeSwissStyle()
  local inRange = module.mouseoverInRange
  local arrivalAge = now - (compass.arrivalFlashAt or 0)
  local baseShownAt = module.frames["No Combat"] and module.frames["No Combat"].shownAt or now
  if module.enabled and style then
    local c = style.crest
    local p = inRange and (0.12 * pulse(now - baseShownAt, 1.4)) or 0.16
    local r, g, b = c[1] * (1 - p), c[2] * (1 - p), c[3] * (1 - p)
    local a = module.mouseoverLocked and 0.72 or (inRange and 0.96 or 0.80)
    setCrestColor(interactCrest, r, g, b, a)
    interactCrest:Show()
    return r, g, b, a
  elseif module.enabled and not module.mouseoverAttackable and module.mouseoverContext ~= "hostile"
    and arrivalAge >= 0 and arrivalAge < 0.55 then
    local fade = 1 - (arrivalAge / 0.55)
    setCrestColor(interactCrest, 1.0, 0.85, 0.22, fade * 0.90)
    interactCrest:Show()
    return 1.0, 0.85, 0.22, fade * 0.90
  else
    interactCrest:Hide()
    return nil, nil, nil, 0
  end
end

function morphGlyphActive()
  if not module.enabled or not setting("hordeReticleContextIcon", true) then return false end
  local _, baseStyle = activeSwissStyle()
  return baseStyle ~= nil and baseStyle.glyph ~= nil
end

local function setMorphPart(index, tex, sx, sy, ox, oy, w, h, rot, r, g, b, a, noShadow)
  local slot = morphCore.parts[index]
  if not slot then return end
  local fg, sh = slot.fg, slot.shadow
  fg:SetTexture(tex, "CLAMP", "CLAMP")
  fg:SetTexCoord(0, 1, 0, 1)
  fg:ClearAllPoints()
  fg:SetPoint("CENTER", morphCore, "CENTER", sx + ox, sy + oy)
  fg:SetSize(w, h)
  fg:SetRotation(rot or 0)
  fg:SetVertexColor(r, g, b, a)
  fg:Show()
  if noShadow then
    sh:Hide()
  else
    sh:SetTexture(tex, "CLAMP", "CLAMP")
    sh:SetTexCoord(0, 1, 0, 1)
    sh:ClearAllPoints()
    sh:SetPoint("CENTER", morphCore, "CENTER", sx + ox, sy + oy)
    sh:SetSize(w + 1.8, h + 1.8)
    sh:SetRotation(rot or 0)
    sh:SetVertexColor(0, 0, 0, a * 0.72)
    sh:Show()
  end
end

local function hideMorphParts(fromIndex)
  for i = fromIndex, #morphCore.parts do
    morphCore.parts[i].fg:Hide()
    morphCore.parts[i].shadow:Hide()
  end
end

local function hideTexturedCore()
  if morphCore.coreOutline then morphCore.coreOutline:Hide() end
  if morphCore.coreFill then morphCore.coreFill:Hide() end
  if morphCore.coreLuster then morphCore.coreLuster:Hide() end
end

local function setTexturedCore(tex, bw, bh, sx, sy, a, locked, now)
  local outline = morphCore.coreOutline
  local mask = morphCore.coreMask
  local fill = morphCore.coreFill
  local luster = morphCore.coreLuster
  if not (outline and mask and fill and luster) then return end

  local outerScale = 1.12
  local maskScale = outerScale * 0.86
  local fillSize = math.max(bw * (DIAM_R - DIAM_L), bh * (DIAM_B - DIAM_T)) * outerScale * 1.04

  if morphCore.coreTex ~= tex then
    fill:SetTexture(tex, "CLAMP", "CLAMP")
    luster:SetTexture(tex, "CLAMP", "CLAMP")
    morphCore.coreTex = tex
  end

  outline:ClearAllPoints()
  outline:SetPoint("CENTER", morphCore, "CENTER", sx * (1 - outerScale), sy * (1 - outerScale))
  outline:SetSize(bw * outerScale, bh * outerScale)
  outline:SetTexCoord(0, 1, 0, 1)
  outline:SetVertexColor(0, 0, 0, a * 0.96)
  outline:Show()

  mask:ClearAllPoints()
  mask:SetPoint("CENTER", morphCore, "CENTER", sx * (1 - maskScale), sy * (1 - maskScale))
  mask:SetSize(bw * maskScale, bh * maskScale)

  fill:ClearAllPoints()
  fill:SetPoint("CENTER", morphCore, "CENTER", sx, sy)
  fill:SetSize(fillSize, fillSize)
  fill:SetTexCoord(0.16, 0.84, 0.16, 0.84)
  if fill.SetDesaturated then fill:SetDesaturated(locked and true or false) end
  if locked then
    fill:SetVertexColor(0.95, 0.30, 0.22, a)
    luster:Hide()
  else
    fill:SetVertexColor(1.00, 0.96, 0.86, a)
    local glint = 0.28 + 0.24 * pulse(now, 1.5)
    luster:ClearAllPoints()
    luster:SetPoint("CENTER", morphCore, "CENTER", sx, sy)
    luster:SetSize(fillSize, fillSize)
    luster:SetTexCoord(0.16, 0.84, 0.16, 0.84)
    if luster.SetDesaturated then luster:SetDesaturated(false) end
    luster:SetVertexColor(1.00, 0.88, 0.42, a * glint)
    luster:Show()
  end
  fill:Show()
end

local function renderMorphCore(now)
  if not morphCore then return end
  if not morphGlyphActive() then
    hideTexturedCore()
    morphCore:Hide()
    return
  end
  local style, baseStyle = activeSwissStyle()
  local glyph = baseStyle.glyph
  local c = style.dot
  local r, g, b = c[1], c[2], c[3]
  local a = module.mouseoverLocked and 0.86 or (module.mouseoverInRange and 1.0 or 0.85)
  local base = module.frames["No Combat"]
  local bw, bh = base and base.data.width or 35, base and base.data.height or 35
  local sx, sy = bw * SOCKET_NORM_X, bh * SOCKET_NORM_Y
  local diamTex = indicatorMedia .. "diamond"
  local chevTex = indicatorMedia .. "chevron"
  local ptrTex  = indicatorMedia .. "pointer"
  local circTex = crosshairMedia .. "circle"
  local arrTex  = crosshairMedia .. "arrows"
  local used = 0

  if glyph == "mine" then
    -- Swap the center piece's texture directly to a gleaming raw gold ore nugget
    -- masked to the Horde diamond socket (crimson-tinted when skill is too low).
    setTexturedCore(GOLD_NUGGET_TEX, bw, bh, sx, sy, a, module.mouseoverLocked, now)
  else
    hideTexturedCore()
  end

  if glyph == "mine" then
    used = 0
  elseif glyph == "herb" then
    -- Symmetrical botanical twin-leaf sprout with central bud.
    setMorphPart(1, WHITE_TEX, sx, sy,  0.0, -1.6, 1.3, 6.2,  0.0,            r * 0.85, g * 0.90, b * 0.80, a)
    setMorphPart(2, diamTex,   sx, sy, -2.2,  0.5, 4.2, 6.6,  math.pi * 0.22, r, g, b, a)
    setMorphPart(3, diamTex,   sx, sy,  2.2,  0.5, 4.2, 6.6, -math.pi * 0.22, r, g, b, a)
    setMorphPart(4, diamTex,   sx, sy,  0.0,  2.8, 2.6, 3.6,  0.0,            math.min(1, r + 0.25), 1, math.min(1, b + 0.25), a)
    used = 4
  elseif glyph == "skin" then
    -- Razor-sharp angled skinning dagger + crossguard + grip.
    setMorphPart(1, ptrTex,    sx, sy,  1.2,  1.2, 4.8, 8.8,  math.pi * 0.75, r, g, b, a)
    setMorphPart(2, WHITE_TEX, sx, sy, -1.3, -1.3, 5.4, 1.5,  math.pi * 0.25, r * 0.90, g * 0.85, b * 0.75, a)
    setMorphPart(3, WHITE_TEX, sx, sy, -2.5, -2.5, 1.8, 2.8, -math.pi * 0.25, r * 0.80, g * 0.75, b * 0.65, a)
    used = 3
  elseif glyph == "loot" then
    -- Radiant 4-point loot sparkle star pulsing cleanly in the socket.
    local s = 0.94 + 0.12 * pulse(now, 1.1)
    setMorphPart(1, diamTex, sx, sy, 0, 0, 4.4 * s, 10.6 * s, 0, r, g, b, a)
    setMorphPart(2, diamTex, sx, sy, 0, 0, 10.6 * s, 4.4 * s, 0, r, g, b, a)
    setMorphPart(3, diamTex, sx, sy, 0, 0, 3.4 * s,  3.4 * s, 0, 1, 1, 0.85, a, true)
    used = 3
  elseif glyph == "interact" then
    -- Precision golden interact ring with glowing inner Horde gem.
    local s = module.mouseoverInRange and (0.96 + 0.08 * pulse(now, 1.2)) or 1
    setMorphPart(1, circTex, sx, sy, 0, 0, 10.6 * s, 10.6 * s, 0, r, g, b, a)
    setMorphPart(2, diamTex, sx, sy, 0, 0,  4.2,      5.0,     0, 1, math.min(1, g + 0.06), math.min(1, b + 0.25), a)
    used = 2
  elseif glyph == "object" then
    -- 4 inward precision brackets around a solid treasure core (chests, crates, quest objects).
    local spin = (now * 0.55) % (math.pi * 2)
    setMorphPart(1, arrTex,  sx, sy, 0, 0, 11.4, 11.4, spin, r, g, b, a)
    setMorphPart(2, diamTex, sx, sy, 0, 0,  4.2,  4.2, 0,    1, math.min(1, g + 0.08), math.min(1, b + 0.25), a)
    used = 2
  elseif glyph == "lock" then
    -- Crisp minimalist padlock (shackle ring + solid body + dark keyhole).
    setMorphPart(1, circTex,   sx, sy, 0,  1.8, 6.2, 6.2, 0, r, g, b, a)
    setMorphPart(2, WHITE_TEX, sx, sy, 0, -1.7, 6.8, 5.2, 0, r, g, b, a)
    setMorphPart(3, diamTex,   sx, sy, 0, -1.7, 2.0, 2.6, 0, 0.08, 0.05, 0.14, a * 0.92, true)
    used = 3
  elseif glyph == "fish" then
    -- Rippling water ring + vertical fishing bobber needle + floating bead.
    local s = 0.92 + 0.14 * pulse(now, 1.3)
    setMorphPart(1, circTex,   sx, sy, 0,  0.0, 10.6 * s, 10.6 * s, 0, r, g, b, a * 0.85)
    setMorphPart(2, WHITE_TEX, sx, sy, 0,  0.6,  1.5,      7.2,     0, 1, 1, 1, a)
    setMorphPart(3, diamTex,   sx, sy, 0, -0.6,  4.0,      4.0,     0, r, g, b, a)
    used = 3
  elseif glyph == "mail" then
    -- Minimalist sealed letter envelope.
    setMorphPart(1, WHITE_TEX, sx, sy, 0, 0.0, 8.4, 5.8, 0, r, g, b, a)
    setMorphPart(2, chevTex,   sx, sy, 0, 0.8, 7.2, 5.2, 0, 0.12, 0.08, 0.02, a * 0.80, true)
    used = 2
  elseif glyph == "engineer" then
    -- Precision brass cogwheel (ring + 4 angled teeth).
    local spin = (now * 0.8) % (math.pi * 2)
    setMorphPart(1, circTex, sx, sy, 0, 0,  8.2,  8.2, 0,               r, g, b, a)
    setMorphPart(2, arrTex,  sx, sy, 0, 0, 11.4, 11.4, spin,            r, g, b, a)
    setMorphPart(3, diamTex, sx, sy, 0, 0,  3.2,  3.2, 0,               1, 0.95, 0.72, a)
    used = 3
  end

  hideMorphParts(used + 1)
  morphCore:Show()
end

local STRATA_RANK = { BACKGROUND = 1, LOW = 1, MEDIUM = 2, HIGH = 3, DIALOG = 4, TOOLTIP = 5 }
local cursorFollowStrataApplied = false

function module:IsCursorFollowing()
  if self.test or self.testMode then return false end
  if addon.IsNativeLockCentered and addon:IsNativeLockCentered() then return false end
  if _G.IsMouselooking and _G.IsMouselooking() then return false end
  return true
end

local function applyLayerStrata(frame, lifted)
  if not (frame and frame.baseStrata) then return end
  if lifted then
    local rank = STRATA_RANK[frame.baseStrata] or 2
    frame:SetFrameStrata("DIALOG")
    frame:SetFrameLevel(rank * 60 + (frame.baseLevel or 1))
  else
    frame:SetFrameStrata(frame.baseStrata)
    frame:SetFrameLevel(frame.baseLevel or 1)
  end
end

local function syncCursorFollowStrata(lifted)
  if cursorFollowStrataApplied == lifted then return end
  cursorFollowStrataApplied = lifted
  -- Keep the Horde emblem fixed at screen center; lift only cursor-following
  -- glows and companion comms indicators above open panels/map (below tooltips).
  applyLayerStrata(module.frames["Mouseover Glow"], lifted)
  applyLayerStrata(module.frames["Mouseover Dot"], lifted)
  applyLayerStrata(voiceOrbit, lifted)
end

local function render(now, elapsed)
  local x, y = GetCursorPosition()
  local followCursor = module:IsCursorFollowing()
  if not followCursor and addon.IsNativeLockCentered and addon:IsNativeLockCentered() and _G.GetCursorCenterPosition then
    x, y = GetCursorCenterPosition()
  end
  local scale = UIParent:GetEffectiveScale()
  mouseAnchor:ClearAllPoints()
  if (module.test or module.testMode) and _G.GetCursorCenterPosition then x, y = GetCursorCenterPosition() end
  mouseAnchor:SetPoint("CENTER", UIParent, "BOTTOMLEFT", x / scale, y / scale)

  syncCursorFollowStrata(followCursor)

  local ctx = module.mouseoverContext
  local inRange = module.mouseoverInRange
  local swissStyle = activeSwissStyle()
  local noCombatAlpha = 0.75
  local tintR, tintG, tintB, tintA = 0, 0, 0, 0

  for id, frame in pairs(module.frames) do
    if frame:IsShown() then
      transition(frame, now)
      local d = frame.data
      if d.regionType == "progresstexture" then
        setProgressTexture(frame.background, frame, d, 1)
        local target = 1
        if id == "Low Mana" then
          target = module.powerProgress
        elseif id == "Cursor GCD " then
          local start, duration = gcdInfo()
          target = start and duration > 0 and lastCast
            and clamp((start + duration - now) / duration) or 1
        end
        local current = frame.smoothedProgress or target
        local value = _G.FrameDeltaLerp and _G.FrameDeltaLerp(current, target, 0.25)
          or current + (target - current) * math.min(1, elapsed * 15)
        frame.smoothedProgress = math.abs(value - target) < 0.00001 and target or value
        setProgressTexture(frame.texture, frame, d, frame.smoothedProgress)
      end
      if id == "No Combat" then
        local p = pulse(now - (frame.shownAt or now), 2)
        noCombatAlpha = d.color[4] + (1 - d.color[4]) * p
        setCrestColor(frame, 0, 0, 0, noCombatAlpha)
      elseif id == "Combat" then
        if swissStyle then
          setCrestColor(frame, 0, 0, 0, 0)
        else
          setCrestColor(frame, d.color[1], d.color[2], d.color[3], d.color[4])
        end
      elseif id == "Target" then
        if swissStyle then
          -- Suppress Target's red/green tint while hovering an interactable,
          -- gathering node, world object, or dead lootable corpse.
          setCrestColor(frame, 0, 0, 0, 0)
        else
          local color = module.targetAttackable and d.conditions[1].changes[1].value
            or d.conditions[2].changes[1].value
          local p = pulse(now - (module.frames["No Combat"].shownAt or now), 2)
          local r, g, b, a = color[1] * (1 - p), color[2] * (1 - p), color[3] * (1 - p), color[4] + (1 - color[4]) * p
          setCrestColor(frame, r, g, b, a)
          tintR, tintG, tintB, tintA = r, g, b, a
        end
      elseif id == "Pet Tracker" then
        local state, color = frame.petState, d.color
        local red, green, blue, alpha = color[1], color[2], color[3], color[4]
        if state then
          red, green, blue, alpha = 1, 0.5, 0, 1
          if state == "holds" then green = 0.08 elseif state == "onMe" then green = 0.9 end
          if state == "combat" or state == "onMe" then alpha = 0.45 + 0.55 * pulse(now, 0.8) end
        end
        frame.texture:SetVertexColor(red, green, blue, alpha)
      elseif id == "Mouseover Glow" then
        -- Preserves the owner's exact frame alpha (0.35) and additive Aura22 softness.
        if swissStyle then
          local c = swissStyle.glow
          frame.texture:SetVertexColor(c[1], c[2], c[3], module.mouseoverLocked and 0.62 or (inRange and 1.0 or 0.68))
        elseif ctx == "friendly" then
          frame.texture:SetVertexColor(0.06, 0.78, 0.28, 1.0)
        elseif ctx == "hostile" then
          local color = d.color
          local visible = frame.active and frame.inRange
          frame.texture:SetVertexColor(color[1], color[2], color[3], visible and color[4] or 0)
        else
          frame.texture:SetVertexColor(0, 0, 0, 0)
        end
      elseif id == "Mouseover Dot" then
        -- Owner's exact 28x31 jewel-like diamond; hidden while the center is
        -- morphed into a bespoke Swiss-army glyph so they never double-stack.
        if swissStyle then
          if morphGlyphActive() then
            frame.texture:SetVertexColor(0, 0, 0, 0)
          else
            local c = swissStyle.dot
            frame.texture:SetVertexColor(c[1], c[2], c[3], module.mouseoverLocked and 0.78 or (inRange and 1.0 or 0.82))
          end
        elseif ctx == "friendly" then
          frame.texture:SetVertexColor(0.10, 0.80, 0.30, 1.0)
        else
          local targetColor = data["Target Range"].color
          local red, green, blue = targetColor[1] * 0.75, targetColor[2] * 0.75, targetColor[3] * 0.75
          local visible = frame.active and frame.inRange
          frame.texture:SetVertexColor(red, green, blue, visible and d.color[4] or 0)
        end
      elseif id == "Target Range" then
        local color = d.color
        local visible = not frame.active or frame.inRange
        frame.texture:SetVertexColor(color[1], color[2], color[3], visible and color[4] or 0)
      end
    end
  end

  local ir, ig, ib, ia = renderInteractCrest(now)
  if ia and ia > 0 then
    tintR, tintG, tintB, tintA = ir, ig, ib, ia
  end
  renderCompass(now, elapsed, noCombatAlpha, tintR, tintG, tintB, tintA)
  renderMorphCore(now)

  local dot = module.frames["Mouseover Dot"]
  local opacity = 0
  if module.enabled and ctx == "hostile" and dot and dot:IsShown() then
    local _, _, _, alpha = dot.texture:GetVertexColor()
    opacity = dot:GetEffectiveAlpha() * alpha
  end
  publishMouseoverDot(opacity)
end

-- Owner: the dot is the centre. The aim point (where the engine rests the
-- locked cursor and picks mouseover) holds the dot; Core's UpdateAimPoint
-- places the emblem so its diamond, texel (64.5, 46.5) of the 128-texel art,
-- surrounds it. This is that diamond's offset from the emblem's middle, in
-- scale-1 screen units.
function module:DiamondOffset()
  local shadow = self.frames["No Combat"]
  if not shadow then return 0, 0 end
  local size, art = shadow.data.height, shadow:GetEffectiveScale()
  return size * (64.5 - 64) / 128 * art, size * (64 - 46.5) / 128 * art
end

function module:ApplyReticleScale()
  local scale = tonumber(self.db and self.db.hordeReticleScale) or (2 / 3)
  scale = math.max(0.1, math.min(2, scale))
  -- Two-thirds of the original displayed size, independent of global UI scaling.
  -- Pet Tracker belongs to a nameplate, not the center Horde reticle.
  for id, frame in pairs(self.frames) do
    if id ~= "Pet Tracker" then
      local parentScale = frame:GetParent():GetEffectiveScale()
      frame:SetScale(scale / parentScale)
      if id == "Mouseover Dot" or id == "Mouseover Glow" then
        frame.fillWidth, frame.fillHeight = nil, nil
        local targetX, targetY = 0, 0
        local d = frame.data
        local ownX, ownY
        if id == "Mouseover Dot" then ownX, ownY = d.width * (63.9 - 64) / 128, d.height * (64 - 46.1) / 128
        else ownX, ownY = d.width * (64.6 - 64) / 128, d.height * (64 - 60.3) / 128 end
        frame:ClearAllPoints()
        frame:SetPoint("CENTER", mouseAnchor, "CENTER", targetX - ownX, targetY - ownY)
        frame:SetSize(d.width, d.height)
      end
    end
  end
  if interactCrest then
    interactCrest:SetScale(scale / interactCrest:GetParent():GetEffectiveScale())
  end
  if compassCore then
    compassCore:SetScale(scale / compassCore:GetParent():GetEffectiveScale())
  end
  if compassOrbit then
    compassOrbit:SetScale(scale / compassOrbit:GetParent():GetEffectiveScale())
  end
  if voiceOrbit then
    voiceOrbit:SetScale(scale / voiceOrbit:GetParent():GetEffectiveScale())
  end
  if morphCore then
    morphCore:SetScale(scale / morphCore:GetParent():GetEffectiveScale())
  end
  addon:UpdateAimPoint()
end

function module:Initialize()
  if self.initialized then return end
  group = CreateFrame("Frame", "SquancherHordeReticleGroup", UIParent)
  group:SetSize(2, 2)
  -- M33's groupOffset=true anchors this exact two-unit group by BOTTOMLEFT.
  -- Centered exactly on the screen centre, where the locked cursor rests.
  group:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
  group:SetScale(data["The Terminator"].scale)
  group:EnableMouse(false)
  mouseAnchor = CreateFrame("Frame", nil, UIParent)
  mouseAnchor:SetSize(1, 1)
  mouseAnchor:EnableMouse(false)
  for index, id in ipairs(data["The Terminator"].controlledChildren) do makeFrame(id, index) end
  makeSwissArmyLayers()
  if _G.GameTooltip and _G.GameTooltip.HookScript and not self.tooltipHooked then
    self.tooltipHooked = true
    _G.GameTooltip:HookScript("OnShow", function()
      tooltipFading = false
      if yes(_G.UnitExists, "mouseover") then
        tooltipIsUnit = true
        local title = readTooltipTitle()
        if title then tooltipLastUnitTitle = title end
      end
      if module.enabled then module:Refresh() end
    end)
    _G.GameTooltip:HookScript("OnHide", function()
      tooltipFading = false
      tooltipIsUnit = false
      tooltipLastUnitTitle = nil
      if module.enabled then module:Refresh() end
    end)
    if _G.hooksecurefunc then
      if _G.GameTooltip.FadeOut then
        _G.hooksecurefunc(_G.GameTooltip, "FadeOut", function()
          tooltipFading = true
          if module.enabled then module:Refresh() end
        end)
      end
      if type(_G.GameTooltip.SetUnit) == "function" then
        _G.hooksecurefunc(_G.GameTooltip, "SetUnit", function()
          tooltipFading = false
          tooltipIsUnit = true
          local title = readTooltipTitle()
          if title then tooltipLastUnitTitle = title end
        end)
      end
      if type(_G.GameTooltip.SetWorldCursor) == "function" then
        _G.hooksecurefunc(_G.GameTooltip, "SetWorldCursor", function()
          tooltipFading = false
          tooltipIsUnit = false
          tooltipLastUnitTitle = nil
        end)
      end
      if type(_G.GameTooltip.SetText) == "function" then
        _G.hooksecurefunc(_G.GameTooltip, "SetText", function(_, text)
          tooltipFading = false
          if not yes(_G.UnitExists, "mouseover") and public(text) and type(text) == "string" and text ~= ""
            and text ~= tooltipLastUnitTitle then
            tooltipIsUnit = false
            tooltipLastUnitTitle = nil
          end
        end)
      end
      for _, method in ipairs({"SetOwner", "ClearLines"}) do
        if type(_G.GameTooltip[method]) == "function" then
          _G.hooksecurefunc(_G.GameTooltip, method, function()
            tooltipFading = false
          end)
        end
      end
    end
    if _G.TooltipDataProcessor and type(_G.TooltipDataProcessor.AddTooltipPostCall) == "function"
      and _G.Enum and _G.Enum.TooltipDataType then
      if _G.Enum.TooltipDataType.Unit then
        pcall(_G.TooltipDataProcessor.AddTooltipPostCall, _G.Enum.TooltipDataType.Unit, function(tooltip)
          if tooltip == _G.GameTooltip then
            tooltipIsUnit = true
            local title = readTooltipTitle()
            if title then tooltipLastUnitTitle = title end
          end
        end)
      end
      if _G.Enum.TooltipDataType.Object then
        pcall(_G.TooltipDataProcessor.AddTooltipPostCall, _G.Enum.TooltipDataType.Object, function(tooltip)
          if tooltip == _G.GameTooltip then
            tooltipIsUnit = false
            tooltipLastUnitTitle = nil
          end
        end)
      end
    end
  end
  self.initialized = true
  self.group = group
  self:ApplyReticleScale()
  self:Refresh()
  self.onUpdate = function(_, elapsed)
    local gateNow = addon.IsNativeMouseoverOpen and addon:IsNativeMouseoverOpen() or false
    local tipAlphaDrop = module.mouseoverContext and SWISS_STYLES[module.mouseoverContext]
      and not module.mouseoverUnit and not module.testMode
      and not isTooltipLive(_G.GameTooltip)
    elapsedState = elapsedState + elapsed
    if gateNow ~= lastGateOpen or tipAlphaDrop or elapsedState >= 0.05 then
      lastGateOpen = gateNow
      elapsedState = 0
      module:Refresh()
      addon:UpdateAimPoint()
    end
    render(GetTime(), elapsed)
  end
  driver:SetScript("OnUpdate", self.enabled and self.onUpdate or nil)
end

function module:SetEnabled(enabled)
  self.enabled = enabled and true or false
  if self.db then self.db.hordeReticleEnabled = self.enabled end
  self:Refresh()
  if self.initialized then
    driver:SetScript("OnUpdate", self.enabled and self.onUpdate or nil)
    if not self.enabled then
      voice.alpha = 0
      for _, frame in pairs(self.frames) do frame:Hide() end
      if interactCrest then interactCrest:Hide() end
      if compassCore then
        if compassCore.voiceHalo then compassCore.voiceHalo:Hide() end
        if compassCore.hot then compassCore.hot:Hide() end
        compassCore:Hide()
      end
      if compassOrbit then compassOrbit:Hide() end
      if voiceOrbit then voiceOrbit:Hide() end
      if morphCore then morphCore:Hide() end
      publishMouseoverDot(0)
    end
  end
end

module.Update = module.Refresh
function module:Hide()
  self:SetEnabled(false)
end

function addon:SetCompanionVoiceState(state, ttl, immediate)
  return module:SetVoiceState(state, ttl, immediate)
end

function addon:GetCompanionVoiceState()
  return module:GetVoiceState()
end

function addon:InitializeHordeReticle(db)
  module.db = db
  if db then
    if db.hordeReticleEnabled == nil then db.hordeReticleEnabled = true end
    if db.hordeReticleScale == nil then db.hordeReticleScale = 2 / 3 end
    if db.hordeReticleCompass == nil then db.hordeReticleCompass = true end
    if db.hordeReticleCompassDistance == nil then db.hordeReticleCompassDistance = true end
    if db.hordeReticleCompassAutoClear == nil then db.hordeReticleCompassAutoClear = true end
    if db.hordeReticleCompassQuests == nil then db.hordeReticleCompassQuests = true end
    if db.hordeReticleCompassQuests == false and not db.hordeReticleCompassQuestsMigrated then
      db.hordeReticleCompassQuests = true
    end
    db.hordeReticleCompassQuestsMigrated = true
    if db.hordeReticleCompassCombatDim == nil then db.hordeReticleCompassCombatDim = true end
    if db.hordeReticleInteractGold == nil then db.hordeReticleInteractGold = true end
    if db.hordeReticleFriendlyGlow == nil then db.hordeReticleFriendlyGlow = true end
    if db.hordeReticleWorldObjects == nil then db.hordeReticleWorldObjects = true end
    if db.hordeReticleContextIcon == nil then db.hordeReticleContextIcon = true end
    module.enabled = db.hordeReticleEnabled and true or false
  end
  module:Initialize()
  module:SetEnabled(module.enabled)
  return module
end

driver = CreateFrame("Frame")
driver:SetScript("OnEvent", function(_, event, unit, ...)
  if not module.initialized then return end
  if event == "UI_SCALE_CHANGED" then module:ApplyReticleScale() end
  if (event == "UNIT_SPELLCAST_START" or event == "UNIT_SPELLCAST_CHANNEL_START"
    or event == "UNIT_SPELLCAST_SUCCEEDED") and unit == "player" then lastCast = GetTime() end
  module:Refresh()
end)
for _, event in ipairs({"PLAYER_LOGIN", "PLAYER_ENTERING_WORLD", "UI_SCALE_CHANGED", "PLAYER_TARGET_CHANGED",
  "UPDATE_MOUSEOVER_UNIT", "PLAYER_SOFT_INTERACT_CHANGED", "PLAYER_REGEN_ENABLED", "PLAYER_REGEN_DISABLED",
  "USER_WAYPOINT_UPDATED", "SUPER_TRACKING_CHANGED", "WAYPOINT_UPDATE",
  "QUEST_LOG_UPDATE", "QUEST_WATCH_LIST_CHANGED",
  "UNIT_HEALTH", "UNIT_MAXHEALTH", "UNIT_POWER_FREQUENT", "UNIT_MAXPOWER", "UNIT_DISPLAYPOWER",
  "UNIT_FACTION", "UNIT_PET", "SPELL_UPDATE_COOLDOWN", "SPELL_UPDATE_USABLE",
  "UNIT_SPELLCAST_START", "UNIT_SPELLCAST_CHANNEL_START", "UNIT_SPELLCAST_SUCCEEDED",
  "NAME_PLATE_UNIT_ADDED", "NAME_PLATE_UNIT_REMOVED"}) do
  pcall(driver.RegisterEvent, driver, event)
end

function module:Test(mode)
  if mode == "off" or mode == false then
    self.test, self.testMode = nil, nil
  elseif type(mode) == "string" and mode ~= "" then
    local m = string.lower(mode)
    if self.testMode == m then
      self.test, self.testMode = nil, nil
    else
      self.test = nil
      self.testMode = m
    end
  else
    self.testMode = nil
    self.test = not self.test or nil
  end
  self:Refresh()
  local label = self.testMode or (self.test and "red" or "off")
  print("Squanch-On reticle preview: " .. label)
end
