--===========================================================================
-- EzWoW - Unit Frames
-- Modules/Paint.lua : the content of a unit frame (bars, texts, icons) and the
--                     painters that draw a unit into it
--===========================================================================
-- The content is a plain frame inside the secure button (or inside an edit
-- mode preview). Nothing here is protected, so it is drawn at any time,
-- also in combat. A "view" (rec) holds the content's parts and the unit it
-- shows; nothing is written on the secure button itself.
-- Secret values go only into the game's display calls (SetValue, SetText,
-- SetFormattedText, Set...Color, SetAlphaFromBoolean); they are never
-- compared, joined or used as a key.
local _, ns = ...
local Kit, P = ns.Kit, ns.P
local type, ipairs, pcall, tostring = type, ipairs, pcall, tostring

local Paint = {}
ns.Paint = Paint

local TEX = "Interface\\Buttons\\WHITE8X8"
local FONT_BIG, FONT_SMALL = "GameFontHighlight", "GameFontHighlightSmall"

-- w = width, info = name strip height (EzWoW header look), health/power = bar
-- heights, portrait = square portrait, level = level text, powerText = power number
ns.SIZES = {
    big   = { w = 232, info = 15, health = 24, power = 10, portrait = true, level = true, powerText = true },
    focus = { w = 180, info = 13, health = 20, power = 6, level = true },
    party = { w = 84, info = 13, health = 22, power = 6, level = true },
    small = { w = 128, health = 20, power = 0 },
    pet   = { w = 128, health = 18, power = 5 },
    groupPet = { w = 80, health = 15, power = 0 },
    -- raid: the name and the health text inside the bar (no name strip), a thin power bar (option raidPower);
    -- rows inside the bar: name, health text, debuffs (left) and my heals (right)
    raid  = { w = 80, health = 36, power = 4, compact = true },
}

local function rgba(c) return c[1], c[2], c[3], c[4] or 1 end

function ns.FrameHeight(size)
    local info = (size.info or 0) > 0 and (size.info + 2) or 0
    return 2 + info + size.health + ((size.power > 0) and (size.power + 1) or 0)
end

-- width of a view's frame (portrait included), from the settings (no reads)
function ns.FrameWidth(rec)
    local size = ns.SIZES[rec.sizeKey]
    local w = size.w
    if size.portrait and ns.db.portraits then w = w + ns.FrameHeight(size) end
    return w
end

-----------------------------------------------------------------------------
-- Building
-----------------------------------------------------------------------------
local function gradient(tex, orientation, r, g, b, a1, a2)
    if type(CreateColor) == "function" and tex.SetGradient then
        if pcall(tex.SetGradient, tex, orientation, CreateColor(r, g, b, a1), CreateColor(r, g, b, a2)) then return true end
    end
    if tex.SetGradientAlpha then
        return pcall(tex.SetGradientAlpha, tex, orientation, r, g, b, a1, r, g, b, a2) and true or false
    end
    return false
end
ns.Gradient = gradient

local function makeBar(parent)
    local bar = CreateFrame("StatusBar", nil, parent)
    bar:SetStatusBarTexture(TEX)
    bar:SetMinMaxValues(0, 1)
    bar:SetValue(1)
    bar.bg = bar:CreateTexture(nil, "BACKGROUND")
    bar.bg:SetAllPoints()
    bar.bg:SetTexture(TEX)
    bar.bg:SetVertexColor(rgba(ns.Style.barBg))
    -- soft light on the top half of the filled part
    local shine = bar:CreateTexture(nil, "OVERLAY")
    shine:SetAllPoints(bar:GetStatusBarTexture())
    shine:SetColorTexture(1, 1, 1, 1)
    if not gradient(shine, "VERTICAL", 1, 1, 1, 0, 0.16) then
        shine:Hide()
        shine.ezOff = true   -- stays hidden (it would be a plain white block)
    end
    bar.shine = shine
    return bar
end
ns.MakeBar = makeBar

-- Incoming heals: two bars that continue the health fill to the right (mine
-- brighter, other healers' paler), each 0..max health over the bar's width,
-- inside a clip frame of the health bar's size.
local HEAL_MINE = { 0.35, 1.0, 0.45, 0.55 }
local HEAL_OTHER = { 0.35, 0.85, 1.0, 0.40 }
-- Shields (damage absorbs): a pale fill after the incoming heals (the part
-- that covers missing health), and a thin line along the top of the bar for
-- the whole shield (also at full health, where the fill has no room).
local ABSORB = { 0.85, 0.95, 1.0, 0.45 }
local ABSORB_LINE = { 0.80, 0.95, 1.0, 0.95 }

local function healBar(parent, color, anchor)
    local b = CreateFrame("StatusBar", nil, parent)
    b:SetStatusBarTexture(TEX)
    b:SetStatusBarColor(color[1], color[2], color[3], color[4])
    b:SetMinMaxValues(0, 1)
    b:SetValue(0)
    b:SetPoint("TOPLEFT", anchor, "TOPRIGHT", 0, 0)
    b:SetPoint("BOTTOMLEFT", anchor, "BOTTOMRIGHT", 0, 0)
    return b
end

local function fitHealWidth(health)
    local rec = health.ezRec
    local w = Kit.Num(health:GetWidth())
    if rec and w and w > 0 then
        rec.healMine:SetWidth(w)
        rec.healOther:SetWidth(w)
        if rec.absorbBar then rec.absorbBar:SetWidth(w) end
    end
end

local function buildHealPrediction(rec)
    local clip = CreateFrame("Frame", nil, rec.content)
    clip:SetAllPoints(rec.health)
    clip:SetFrameLevel(rec.health:GetFrameLevel())
    clip:SetClipsChildren(true)
    rec.healMine = healBar(clip, HEAL_MINE, rec.health:GetStatusBarTexture())
    rec.healOther = healBar(clip, HEAL_OTHER, rec.healMine:GetStatusBarTexture())
    rec.absorbBar = healBar(clip, ABSORB, rec.healOther:GetStatusBarTexture())
    local line = CreateFrame("StatusBar", nil, clip)
    line:SetStatusBarTexture(TEX)
    line:SetStatusBarColor(ABSORB_LINE[1], ABSORB_LINE[2], ABSORB_LINE[3], ABSORB_LINE[4])
    line:SetMinMaxValues(0, 1)
    line:SetValue(0)
    line:SetPoint("TOPLEFT", rec.health, "TOPLEFT", 0, 0)
    line:SetPoint("TOPRIGHT", rec.health, "TOPRIGHT", 0, 0)
    line:SetHeight(2)
    line:SetFrameLevel(clip:GetFrameLevel() + 2)
    rec.absorbLine = line
    rec.healClip = clip
    rec.health.ezRec = rec
    rec.health:HookScript("OnSizeChanged", fitHealWidth)
    if type(CreateUnitHealPredictionCalculator) == "function" then
        local ok, calc = pcall(CreateUnitHealPredictionCalculator)
        if ok and calc then
            local modes = Enum and Enum.UnitIncomingHealClampMode
            if calc.SetIncomingHealClampMode and modes and modes.MaximumHealth then
                pcall(calc.SetIncomingHealClampMode, calc, modes.MaximumHealth)
            end
            rec.healCalc = calc
        end
    end
end

local function outline(fs)
    local path, height = fs:GetFont()
    if path then fs:SetFont(path, height, "OUTLINE") end
    fs:SetShadowOffset(0, 0)
end

-- Builds the content of a view inside `host` (the secure button, or a preview
-- frame). rec: { key, unit, sizeKey, opts, preview }
function Paint.Build(rec, host)
    local S = ns.Style
    local size = ns.SIZES[rec.sizeKey]
    local c = CreateFrame("Frame", nil, host, "BackdropTemplate")
    c:SetAllPoints(host)
    ns.UIKit:ApplyBackdrop(c, 1, 0)
    c:SetBackdropColor(rgba(S.frameBg))
    c:SetBackdropBorderColor(rgba(S.border))
    rec.content = c

    rec.health = makeBar(c)
    -- (raid frames: no health effects; forty pulsing bars in a fight would be noise)
    rec.compact = size.compact and true or nil
    rec.noFX = rec.compact or rec.groupPet
    -- hit/heal trail bars go between the bar background and the fill
    if not rec.preview and not rec.noFX and ns.FX then ns.FX.BuildTrails(rec) end
    if not rec.preview then buildHealPrediction(rec) end
    rec.power = makeBar(c)

    -- texts on an overlay above both bars
    local overlay = CreateFrame("Frame", nil, c)
    overlay:SetAllPoints(c)
    overlay:SetFrameLevel(rec.health:GetFrameLevel() + 4)
    rec.overlay = overlay

    rec.hover = overlay:CreateTexture(nil, "ARTWORK")
    rec.hover:SetAllPoints(rec.health)
    rec.hover:SetColorTexture(1, 1, 1, 0.08)
    rec.hover:Hide()

    local font = (rec.sizeKey == "small" or rec.sizeKey == "pet" or size.compact or rec.groupPet) and FONT_SMALL or FONT_BIG
    local nameFont = (size.info or 0) > 0 and FONT_SMALL or font
    if (size.info or 0) > 0 then
        -- name strip + 2px accent line: the same header look as every EzWoW window
        rec.infoBg = c:CreateTexture(nil, "BORDER")
        rec.infoBg:SetColorTexture(S.bgSecondary[1], S.bgSecondary[2], S.bgSecondary[3], 0.95)
        rec.accentLine = c:CreateTexture(nil, "ARTWORK")
        rec.accentLine:SetColorTexture(rgba(S.accent))
    end
    rec.levelText = overlay:CreateFontString(nil, "OVERLAY", nameFont)
    rec.levelText:SetJustifyH("LEFT")
    rec.nameText = overlay:CreateFontString(nil, "OVERLAY", nameFont)
    rec.nameText:SetJustifyH("LEFT")
    rec.nameText:SetWordWrap(false)
    rec.healthText = overlay:CreateFontString(nil, "OVERLAY", font)
    rec.healthText:SetJustifyH("RIGHT")
    rec.statusText = overlay:CreateFontString(nil, "OVERLAY", FONT_SMALL)
    rec.statusText:SetTextColor(rgba(S.textMuted))
    outline(rec.levelText)
    outline(rec.nameText)
    outline(rec.healthText)
    outline(rec.statusText)
    -- the monster rank mark after the name: a little taller than the letters
    local _, nameSize = rec.nameText:GetFont()
    rec.markSize = math.floor((Kit.Num(nameSize) or 10) + 1.5)
    if size.powerText then
        rec.powerText = overlay:CreateFontString(nil, "OVERLAY", FONT_SMALL)
        rec.powerText:SetJustifyH("RIGHT")
        outline(rec.powerText)
    end

    if size.portrait then
        rec.portraitBg = c:CreateTexture(nil, "BORDER")
        rec.portraitBg:SetColorTexture(0, 0, 0, 0.6)
        rec.portrait = c:CreateTexture(nil, "ARTWORK")
        rec.portrait:SetTexCoord(0.1, 0.9, 0.1, 0.9)
    end

    rec.raidIcon = overlay:CreateTexture(nil, "OVERLAY")
    rec.raidIcon:SetTexture("Interface\\TargetingFrame\\UI-RaidTargetingIcons")
    rec.raidIcon:SetSize(16, 16)
    rec.raidIcon:Hide()
    rec.leaderIcon = overlay:CreateTexture(nil, "OVERLAY")
    rec.leaderIcon:SetTexture("Interface\\GroupFrame\\UI-Group-LeaderIcon")
    rec.leaderIcon:SetSize(12, 12)
    rec.leaderIcon:SetPoint("CENTER", c, "TOPLEFT", 8, 0)
    rec.leaderIcon:Hide()
    rec.roleIcon = overlay:CreateTexture(nil, "OVERLAY")
    rec.roleIcon:SetSize(14, 14)
    rec.roleIcon:SetPoint("CENTER", c, "TOPLEFT", 22, 0)
    rec.roleIcon:Hide()
    -- combat / resting mark: the big player frame only, not the party "me" slot
    if rec.unit == "player" and rec.sizeKey ~= "party" then
        rec.stateIcon = overlay:CreateTexture(nil, "OVERLAY")
        rec.stateIcon:SetTexture("Interface\\CharacterFrame\\UI-StateIcon")
        rec.stateIcon:SetSize(16, 16)
        rec.stateIcon:SetPoint("CENTER", c, "BOTTOMLEFT", 2, 2)
        rec.stateIcon:Hide()
    end
    -- ready check, a summon or a resurrection on its way: one mark in the
    -- middle of a party or raid member's bar
    if rec.sizeKey == "party" or rec.sizeKey == "raid" then
        local mark = overlay:CreateTexture(nil, "OVERLAY", nil, 7)
        mark:SetSize(size.compact and 15 or 18, size.compact and 15 or 18)
        mark:SetPoint("CENTER", rec.health, "CENTER", 0, 0)
        mark:Hide()
        rec.centerIcon = mark
    end
    if size.compact then
        -- raid: small marks inside the frame; my target gets a white line round it
        rec.raidIcon:SetSize(12, 12)
        rec.leaderIcon:SetSize(9, 9)
        rec.leaderIcon:ClearAllPoints()
        rec.leaderIcon:SetPoint("CENTER", c, "TOPLEFT", 5, 0)
        rec.roleIcon:SetSize(11, 11)
        rec.roleIcon:ClearAllPoints()
        rec.roleIcon:SetPoint("TOPLEFT", c, "TOPLEFT", 3, -3)
        local sel = CreateFrame("Frame", nil, c, "BackdropTemplate")
        sel:SetPoint("TOPLEFT", c, "TOPLEFT", 1, -1)
        sel:SetPoint("BOTTOMRIGHT", c, "BOTTOMRIGHT", -1, 1)
        sel:SetFrameLevel(overlay:GetFrameLevel() + 1)
        ns.UIKit:ApplyBackdrop(sel, 1, 0)
        sel:SetBackdropColor(0, 0, 0, 0)
        sel:SetBackdropBorderColor(1, 1, 1, 0.9)
        sel:Hide()
        rec.selectedBox = sel
    end
    Paint.Layout(rec)
    return c
end

-- the raid name: from the role mark to the raid mark (or the edge without one)
local function placeCompactName(rec)
    local iconOn = rec.raidIcon:IsShown() and true or false
    if rec.nameToIcon == iconOn then return end
    rec.nameToIcon = iconOn
    rec.nameText:ClearAllPoints()
    rec.nameText:SetPoint("TOPLEFT", rec.health, "TOPLEFT", 14, -3)
    if iconOn then
        rec.nameText:SetPoint("RIGHT", rec.raidIcon, "LEFT", -1, 0)
    else
        rec.nameText:SetPoint("TOPRIGHT", rec.health, "TOPRIGHT", -3, -3)
    end
end

-- Raid: the health bar takes the frame (less the power bar); the name on top,
-- the health text on the right in the middle, debuff icons bottom left and my
-- heals over time bottom right (Modules/Auras.lua).
local function layoutCompact(rec, size)
    local c = rec.content
    local powerOn = ns.db.raidPower and size.power > 0
    local barH = ns.FrameHeight(size) - 2 - (powerOn and (size.power + 1) or 0)
    rec.health:ClearAllPoints()
    rec.health:SetPoint("TOPLEFT", c, "TOPLEFT", 1, -1)
    rec.health:SetPoint("TOPRIGHT", c, "TOPRIGHT", -1, -1)
    rec.health:SetHeight(barH)
    if powerOn then
        rec.power:ClearAllPoints()
        rec.power:SetPoint("TOPLEFT", rec.health, "BOTTOMLEFT", 0, -1)
        rec.power:SetPoint("TOPRIGHT", rec.health, "BOTTOMRIGHT", 0, -1)
        rec.power:SetHeight(size.power)
        rec.power:Show()
    else
        rec.power:Hide()
    end
    rec.barWidth = ns.FrameWidth(rec) - 2
    rec.raidIcon:ClearAllPoints()
    rec.raidIcon:SetPoint("TOPRIGHT", rec.health, "TOPRIGHT", -2, -2)
    rec.nameToIcon = nil
    placeCompactName(rec)
    rec.levelText:ClearAllPoints()
    rec.levelText:SetPoint("LEFT", rec.health, "LEFT", 0, 0)
    rec.healthText:ClearAllPoints()
    rec.healthText:SetPoint("RIGHT", rec.health, "RIGHT", -2, 0)
    rec.statusText:ClearAllPoints()
    rec.statusText:SetPoint("RIGHT", rec.health, "RIGHT", -2, 0)
    if rec.healMine and rec.barWidth > 0 then
        rec.healMine:SetWidth(rec.barWidth)
        rec.healOther:SetWidth(rec.barWidth)
        rec.absorbBar:SetWidth(rec.barWidth)
    end
end

-- Places the parts inside the content (plain frames: any time).
function Paint.Layout(rec)
    local size = ns.SIZES[rec.sizeKey]
    if size.compact then return layoutCompact(rec, size) end
    local c = rec.content
    local height = ns.FrameHeight(size)
    local portraitW = (rec.portrait and ns.db.portraits) and height or 0
    local left, right = 1, -1
    if portraitW > 0 then
        local side = rec.opts and rec.opts.portraitSide or "LEFT"
        rec.portrait:ClearAllPoints()
        if side == "LEFT" then
            rec.portrait:SetPoint("TOPLEFT", c, "TOPLEFT", 1, -1)
            rec.portrait:SetPoint("BOTTOMRIGHT", c, "BOTTOMLEFT", portraitW - 1, 1)
            left = portraitW
        else
            rec.portrait:SetPoint("TOPRIGHT", c, "TOPRIGHT", -1, -1)
            rec.portrait:SetPoint("BOTTOMLEFT", c, "BOTTOMRIGHT", -portraitW + 1, 1)
            right = -portraitW
        end
        rec.portraitBg:ClearAllPoints()
        rec.portraitBg:SetAllPoints(rec.portrait)
        rec.portrait:Show()
        rec.portraitBg:Show()
    elseif rec.portrait then
        rec.portrait:Hide()
        rec.portraitBg:Hide()
    end
    -- raid target mark above the portrait, or on the top edge without one
    rec.raidIcon:ClearAllPoints()
    if portraitW > 0 then
        rec.raidIcon:SetPoint("BOTTOM", rec.portrait, "TOP", 0, 2)
    else
        rec.raidIcon:SetPoint("CENTER", c, "TOP", 0, 1)
    end

    local top = -1
    if rec.infoBg then
        rec.infoBg:ClearAllPoints()
        rec.infoBg:SetPoint("TOPLEFT", c, "TOPLEFT", left, -1)
        rec.infoBg:SetPoint("TOPRIGHT", c, "TOPRIGHT", right, -1)
        rec.infoBg:SetHeight(size.info)
        rec.accentLine:ClearAllPoints()
        rec.accentLine:SetPoint("TOPLEFT", rec.infoBg, "BOTTOMLEFT", 0, 0)
        rec.accentLine:SetPoint("TOPRIGHT", rec.infoBg, "BOTTOMRIGHT", 0, 0)
        rec.accentLine:SetHeight(2)
        top = -(1 + size.info + 2)
    end
    rec.health:ClearAllPoints()
    rec.health:SetPoint("TOPLEFT", c, "TOPLEFT", left, top)
    rec.health:SetPoint("TOPRIGHT", c, "TOPRIGHT", right, top)
    rec.health:SetHeight(size.health)
    if size.power > 0 then
        rec.power:ClearAllPoints()
        rec.power:SetPoint("TOPLEFT", rec.health, "BOTTOMLEFT", 0, -1)
        rec.power:SetPoint("TOPRIGHT", rec.health, "BOTTOMRIGHT", 0, -1)
        rec.power:SetHeight(size.power)
        rec.power:Show()
    else
        rec.power:Hide()
    end
    -- the bars' width is known from the settings (the frame may not be laid out yet)
    rec.barWidth = ns.FrameWidth(rec) - portraitW - 2

    rec.healthText:ClearAllPoints()
    rec.healthText:SetPoint("RIGHT", rec.health, "RIGHT", -4, 0)
    rec.levelText:ClearAllPoints()
    rec.levelText:SetPoint("LEFT", rec.infoBg or rec.health, "LEFT", 4, 0)
    rec.nameText:ClearAllPoints()
    if size.level then
        rec.nameText:SetPoint("LEFT", rec.levelText, "RIGHT", 3, 0)
    else
        rec.nameText:SetPoint("LEFT", rec.health, "LEFT", 4, 0)
    end
    if rec.infoBg then
        rec.nameText:SetPoint("RIGHT", rec.infoBg, "RIGHT", -4, 0)
    else
        rec.nameText:SetPoint("RIGHT", rec.healthText, "LEFT", -4, 0)
    end
    rec.statusText:ClearAllPoints()
    rec.statusText:SetPoint("RIGHT", rec.health, "RIGHT", -4, 0)
    if rec.powerText then
        rec.powerText:ClearAllPoints()
        rec.powerText:SetPoint("RIGHT", rec.power, "RIGHT", -3, 0)
        rec.powerText:SetShown(size.power >= 10)
    end
    if rec.healMine and rec.barWidth > 0 then
        rec.healMine:SetWidth(rec.barWidth)
        rec.healOther:SetWidth(rec.barWidth)
        rec.absorbBar:SetWidth(rec.barWidth)
    end
end

-----------------------------------------------------------------------------
-- Painters
-----------------------------------------------------------------------------
local function previewing(rec)
    return rec.preview and true or false
end

-- a bar's 0-100 fill from the client's percent (works with secret values).
-- The range is set only when it changes, so a running fill animation goes on.
local interpOK = Enum and Enum.StatusBarInterpolation and true or false
function ns.SetBarValue(bar, value, interp)
    if interp ~= nil and interpOK then
        if pcall(bar.SetValue, bar, value, interp) then return true end
        if pcall(bar.SetValue, bar, value) then
            interpOK = false
            return true
        end
        return false
    end
    return pcall(bar.SetValue, bar, value) and true or false
end

function ns.FillBarFromPercent(bar, pct, interp)
    if not P.Has(pct) then return false end
    if bar.ezTop ~= 100 then
        if not pcall(bar.SetMinMaxValues, bar, 0, 100) then return false end
        bar.ezTop = 100
    end
    return ns.SetBarValue(bar, pct, interp)
end

-- plain values when the client has no percent call
local function fillBarPlain(bar, value, top, interp)
    bar.ezTop = nil
    pcall(bar.SetMinMaxValues, bar, 0, top)
    ns.SetBarValue(bar, value, interp)
end

-- Missing health as "-12.3k", blank at full health. A secret value is never read back: the game's
-- TruncateWhenZero gives an empty text exactly at zero and WrapString puts the "-" only before a text
-- (reading the text back gave a secret that is always "there": "-0" at full health in combat).
local function deficitText(fs, unit)
    local missing = P.Raw(UnitHealthMissing, unit, true)
    if Kit.IsSecret(missing) then
        local text = C_StringUtil.TruncateWhenZero(missing)
        if type(C_StringUtil.WrapString) == "function" then text = C_StringUtil.WrapString(text, "-", "") end
        fs:SetText(text)
        return
    end
    local n = Kit.Num(missing)
    if not n or n <= 0 then
        fs:SetText("")
        return
    end
    fs:SetFormattedText("-%s", ns.ShortNumber(n))
end

local function setHealthText(fs, mode, unit, hp, maxhp)
    if mode == "none" then
        fs:SetText("")
        return
    end
    local h, m = Kit.Num(hp), Kit.Num(maxhp)
    if h and m then
        local pct = (m > 0) and math.floor(h / m * 100 + 0.5) or 0
        if mode == "percent" then
            fs:SetFormattedText("%.0f%%", pct)
        elseif mode == "current" then
            fs:SetText(ns.ShortNumber(h))
        elseif mode == "both" then
            fs:SetFormattedText("%s / %s", ns.ShortNumber(h), ns.ShortNumber(m))
        elseif mode == "deficit" then
            if h < m then fs:SetFormattedText("-%s", ns.ShortNumber(m - h)) else fs:SetText("") end
        else -- curpct
            fs:SetFormattedText("%s · %.0f%%", ns.ShortNumber(h), pct)
        end
        return
    end
    -- secret values (restricted combat): only forms the client formats for us
    local pct = P.HealthPercent(unit)
    local hasPct = P.Has(pct)
    local ok
    if mode == "percent" and hasPct then
        ok = pcall(fs.SetFormattedText, fs, "%.0f%%", pct)
    elseif mode == "both" then
        ok = pcall(fs.SetFormattedText, fs, "%s / %s", ns.ShortNumber(hp), ns.ShortNumber(maxhp))
    elseif mode == "curpct" and hasPct then
        ok = pcall(fs.SetFormattedText, fs, "%s · %.0f%%", ns.ShortNumber(hp), pct)
    elseif mode == "deficit" then
        ok = type(UnitHealthMissing) == "function" and C_StringUtil and type(C_StringUtil.TruncateWhenZero) == "function"
            and pcall(deficitText, fs, unit)
    else
        ok = pcall(fs.SetFormattedText, fs, "%s", ns.ShortNumber(hp))
    end
    if not ok then fs:SetText("") end
end

local function textModeFor(rec)
    if rec.groupPet then return "percent" end
    if rec.sizeKey == "small" or rec.sizeKey == "pet" then return ns.db.smallText end
    if rec.sizeKey == "party" then return ns.db.partyText end
    if rec.sizeKey == "raid" then return ns.db.raidText end
    return ns.db.healthText
end

local function setHealBars(rec, maxhp, mine, other)
    local b = rec.healMine
    if P.Has(mine) and P.Has(maxhp) then
        pcall(b.SetMinMaxValues, b, 0, maxhp)
        if not pcall(b.SetValue, b, mine) then pcall(b.SetValue, b, 0) end
    else
        pcall(b.SetValue, b, 0)
    end
    b = rec.healOther
    if P.Has(other) and P.Has(maxhp) then
        pcall(b.SetMinMaxValues, b, 0, maxhp)
        if not pcall(b.SetValue, b, other) then pcall(b.SetValue, b, 0) end
    else
        pcall(b.SetValue, b, 0)
    end
end

-- (a secret shield or maximum goes straight into the bars)
local function setAbsorb(rec, maxhp, absorb)
    for _, b in ipairs({ rec.absorbBar, rec.absorbLine }) do
        if P.Has(absorb) and P.Has(maxhp) then
            pcall(b.SetMinMaxValues, b, 0, maxhp)
            if not pcall(b.SetValue, b, absorb) then pcall(b.SetValue, b, 0) end
        else
            pcall(b.SetValue, b, 0)
        end
    end
end

function Paint.HealPrediction(rec)
    if not rec.healClip then return end
    local unit = rec.unit
    if previewing(rec) or not ns.db.healPrediction or not P.Shows(unit) then
        rec.healClip:Hide()
        return
    end
    rec.healClip:Show()
    local maxhp = P.Raw(UnitHealthMax, unit)
    local mine, other
    local calc = rec.healCalc
    if calc and type(UnitGetDetailedHealPrediction) == "function"
            and pcall(UnitGetDetailedHealPrediction, unit, "player", calc) then
        local ok, _, m, o = pcall(calc.GetIncomingHeals, calc)
        if ok then mine, other = m, o end
    end
    if not P.Has(mine) and not P.Has(other) and type(UnitGetIncomingHeals) == "function" then
        -- older call: the total and mine; the others' part only with plain values
        local all = P.Raw(UnitGetIncomingHeals, unit)
        mine = P.Raw(UnitGetIncomingHeals, unit, "player")
        local a, m = Kit.Num(all), Kit.Num(mine)
        if a then
            other = math.max(0, a - (m or 0))
        elseif P.Has(all) then
            mine, other = all, nil   -- secret total: one bar
        end
    end
    setHealBars(rec, maxhp, mine, other)
    if rec.absorbBar then setAbsorb(rec, maxhp, P.Raw(UnitGetTotalAbsorbs, unit)) end
end

function Paint.Health(rec)
    local unit = rec.unit
    local FX = ns.FX
    if previewing(rec) then
        rec.health.ezTop = nil
        rec.health:SetMinMaxValues(0, 1)
        rec.health:SetValue(0.72)
        rec.healthText:SetText("72%")
        rec.healthText:Show()
        rec.statusText:Hide()
        if FX then FX.Update(rec) end
        return
    end
    local hp, maxhp = P.Raw(UnitHealth, unit), P.Raw(UnitHealthMax, unit)
    if not Kit.IsSecret(maxhp) and (Kit.Num(maxhp) or 0) <= 0 then maxhp = 1 end
    -- eased fill (nil = plain set) and the trail bars behind it
    local interp = FX and FX.Interp(rec) or nil
    local value, top = P.HealthPercent(unit), 100
    if not ns.FillBarFromPercent(rec.health, value, interp) then
        value, top = hp, maxhp
        if not P.Has(value) then value = 0 end
        fillBarPlain(rec.health, value, top, interp)
    end
    if FX then FX.Trails(rec, top, value) end

    local status
    if P.IsOffline(unit) then
        status = ns:L("offline")
    elseif P.IsGhost(unit) then
        status = ns:L("ghost")
    elseif P.IsDead(unit) then
        status = ns:L("dead")
    end
    if status then
        rec.healthText:Hide()
        rec.statusText:SetText(status)
        rec.statusText:Show()
    else
        rec.statusText:Hide()
        rec.healthText:Show()
        setHealthText(rec.healthText, textModeFor(rec), unit, hp, maxhp)
    end
    if FX then FX.Update(rec) end
    Paint.HealPrediction(rec)
end

function Paint.Color(rec)
    local S = ns.Style
    local unit = rec.unit
    local r, g, b
    if previewing(rec) then
        r, g, b = S.accent[1], S.accent[2], S.accent[3]
    elseif P.IsDead(unit) or P.IsOffline(unit) then
        r, g, b = S.dead[1], S.dead[2], S.dead[3]
    elseif P.IsPlayer(unit) == true then
        if ns.db.classColor then r, g, b = P.ClassColor(P.ClassToken(unit)) end
        if not P.Has(r) then r, g, b = S.health[1], S.health[2], S.health[3] end
    elseif P.Bool(UnitIsTapDenied, unit) == true then
        r, g, b = S.tapped[1], S.tapped[2], S.tapped[3]
    elseif rec.unit == "pet" or rec.groupPet then
        r, g, b = S.health[1], S.health[2], S.health[3]
    else
        r, g, b = P.FactionColor(P.Reaction(unit))
        if not r then r, g, b = S.health[1], S.health[2], S.health[3] end
    end
    pcall(rec.health.SetStatusBarColor, rec.health, r, g, b)
    local pr, pg, pb = Kit.Num(r), Kit.Num(g), Kit.Num(b)
    if pr and pg and pb then
        rec.health.bg:SetVertexColor(pr * 0.22, pg * 0.22, pb * 0.22, 0.9)
    else
        -- a secret colour can't be darkened here: the same colour, faint
        if not pcall(rec.health.bg.SetVertexColor, rec.health.bg, r, g, b, 0.22) then
            rec.health.bg:SetVertexColor(rgba(S.barBg))
        end
    end
    if rec.accentLine then
        -- amber (EzWoW) normally, coral when the unit is hostile
        local hostile = not previewing(rec) and P.CanAttack(unit) == true and (P.Reaction(unit) or 4) <= 3
        rec.accentLine:SetColorTexture(rgba(hostile and S.warning or S.accent))
    end
end

function Paint.Power(rec)
    if not rec.power:IsShown() then return end
    local unit = rec.unit
    if previewing(rec) then
        rec.power.ezTop = nil
        rec.power:SetMinMaxValues(0, 1)
        rec.power:SetValue(0.55)
        rec.power:SetStatusBarColor(rgba(ns.Style.mana))
        if rec.powerText then rec.powerText:SetText("") end
        return
    end
    local pType, pToken = P.PowerType(unit)
    local c = type(PowerBarColor) == "table" and ((pToken and PowerBarColor[pToken]) or (pType and PowerBarColor[pType])) or nil
    local r, g, b = ns.Style.mana[1], ns.Style.mana[2], ns.Style.mana[3]
    if type(c) == "table" and Kit.Num(c.r) then r, g, b = c.r, c.g, c.b end
    if rec.powerR ~= r or rec.powerG ~= g or rec.powerB ~= b then
        rec.powerR, rec.powerG, rec.powerB = r, g, b
        rec.power:SetStatusBarColor(r, g, b)
        rec.power.bg:SetVertexColor(r * 0.22, g * 0.22, b * 0.22, 0.9)
    end
    if not ns.FillBarFromPercent(rec.power, P.PowerPercent(unit, pType)) then
        local pw, maxpw = P.Raw(UnitPower, unit), P.Raw(UnitPowerMax, unit)
        if not Kit.IsSecret(maxpw) and (Kit.Num(maxpw) or 0) <= 0 then maxpw = 1 end
        if not P.Has(pw) then pw = 0 end
        fillBarPlain(rec.power, pw, maxpw, nil)
    end
    if rec.powerText then
        if P.IsDead(unit) then
            rec.powerText:SetText("")
        elseif not pcall(rec.powerText.SetFormattedText, rec.powerText, "%s", ns.ShortNumber(P.Raw(UnitPower, unit))) then
            rec.powerText:SetText("")
        end
    end
end

local CLASSIFICATION_SUFFIX = { elite = "+", rare = "R", rareelite = "R+", worldboss = "B" }
ns.CLASSIFICATION_SUFFIX = CLASSIFICATION_SUFFIX

-----------------------------------------------------------------------------
-- Monster rank (elite, rare, rare elite, boss): a coloured border around the
-- frame and a small flat mark right after the name (the name itself never
-- moves: the mark is part of its text, after it). Players and their pets
-- never get one; an unknown or secret answer counts as a normal monster.
-----------------------------------------------------------------------------
local RANK_FILE = ns.MEDIA_PATH .. "Classification"
-- cells of Media/Classification.tga (64 x 64): left, right, top, bottom in texels
local RANK_CELLS = { star = { 0, 32, 0, 32 }, diamond = { 32, 64, 0, 32 }, blank = { 0, 32, 32, 64 }, skull = { 32, 64, 32, 64 } }
local SKULL_ATLAS = "DungeonSkull"   -- the game's own skull (white, red eyes); our flat one if the client lacks it
local MARK_COLOR = { star = "rankGold", diamond = "rankSilver", skull = "rankRed" }

-- band = border colour, inner = a thin line inside it, marks after the name
ns.RANK_LOOK = {
    elite     = { band = "rankGold", marks = { "star" } },
    rare      = { band = "rankSilver", marks = { "diamond" } },
    rareelite = { band = "rankSilver", inner = "rankGold", marks = { "diamond", "star" } },
    boss      = { band = "rankRed", marks = { "skull" } },
}
-- the frames that show it
local RANK_VIEWS = { target = true, focus = true, targettarget = true }
ns.RANK_VIEWS = RANK_VIEWS

-- "elite", "rare", "rareelite", "boss" (world boss or a "??" level) or nil
function ns.RankOf(unit)
    if type(unit) ~= "string" then return nil end
    if P.IsPlayer(unit) ~= false or P.IsPlayerControlled(unit) == true then return nil end
    local class = P.Str(UnitClassification, unit)
    local level = P.Num(UnitLevel, unit)
    if class == "worldboss" or (level and level < 0) then return "boss" end
    if class == "elite" or class == "rare" or class == "rareelite" then return class end
    return nil
end

local skullAtlas
local function hasSkullAtlas()
    if skullAtlas == nil then
        skullAtlas = C_Texture and type(C_Texture.GetAtlasInfo) == "function"
            and type(P.Raw(C_Texture.GetAtlasInfo, SKULL_ATLAS)) == "table" or false
    end
    return skullAtlas
end

local function cellMarkup(cell, size, color)
    local c = RANK_CELLS[cell]
    local r, g, b = 255, 255, 255
    if color then
        r, g, b = math.floor(color[1] * 255 + 0.5), math.floor(color[2] * 255 + 0.5), math.floor(color[3] * 255 + 0.5)
    end
    return string.format("|T%s:%d:%d:0:0:64:64:%d:%d:%d:%d:%d:%d:%d|t", RANK_FILE, size, size, c[1], c[2], c[3], c[4], r, g, b)
end

-- the text of a rank's mark(s) at a size (made once per rank and size);
-- spacer = blank cells of the same width (a centred name keeps its centre)
local markups = {}
function ns.RankMarkup(kind, size, spacer)
    local look = kind and ns.RANK_LOOK[kind]
    if not look then return nil end
    size = math.floor(Kit.Num(size) or 11)
    local key = (spacer and "-" or "+") .. kind .. size
    local text = markups[key]
    if text then return text end
    local parts = {}
    for i, mark in ipairs(look.marks) do
        if spacer then
            parts[i] = cellMarkup("blank", size, nil)
        elseif mark == "skull" and hasSkullAtlas() then
            parts[i] = string.format("|A:%s:%d:%d|a", SKULL_ATLAS, size, size)
        else
            parts[i] = cellMarkup(mark, size, ns.Style[MARK_COLOR[mark]])
        end
    end
    text = table.concat(parts)
    markups[key] = text
    return text
end

-- four strips around the frame (outside it, never over its content)
local function rankStrips(host, anchor, gap, size, sub)
    local list = {}
    for i = 1, 4 do list[i] = host:CreateTexture(nil, "BORDER", nil, sub) end
    local o = gap + size
    local top, bottom, left, right = list[1], list[2], list[3], list[4]
    top:SetPoint("BOTTOMLEFT", anchor, "TOPLEFT", -o, gap)
    top:SetPoint("BOTTOMRIGHT", anchor, "TOPRIGHT", o, gap)
    top:SetHeight(size)
    bottom:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", -o, -gap)
    bottom:SetPoint("TOPRIGHT", anchor, "BOTTOMRIGHT", o, -gap)
    bottom:SetHeight(size)
    left:SetPoint("TOPRIGHT", anchor, "TOPLEFT", -gap, gap)
    left:SetPoint("BOTTOMRIGHT", anchor, "BOTTOMLEFT", -gap, -gap)
    left:SetWidth(size)
    right:SetPoint("TOPLEFT", anchor, "TOPRIGHT", gap, gap)
    right:SetPoint("BOTTOMLEFT", anchor, "BOTTOMRIGHT", gap, -gap)
    right:SetWidth(size)
    return list
end

-- a 2px band right outside the frame's own 1px border (that one keeps the
-- threat colour); rare elite: a 1px gold line inside the silver band.
-- A plain frame without mouse, made the first time a ranked unit shows.
local RANK_BAND, RANK_INNER = 2, 1
local function buildRankRing(rec)
    local ring = CreateFrame("Frame", nil, rec.content)
    ring:SetAllPoints(rec.content)
    ring:SetFrameLevel(rec.overlay:GetFrameLevel() + 1)
    ring.band = rankStrips(ring, rec.content, 0, RANK_BAND, 1)
    ring.inner = rankStrips(ring, rec.content, 0, RANK_INNER, 2)
    ring:Hide()
    rec.rankRing = ring
    return ring
end

-- level colour and text for a unit; nil when unknown. noSuffix: the rank
-- shows as a mark, so no "+" / "R" after the level.
function ns.LevelLook(unit, goldForPlayers, noSuffix)
    local level = P.Num(UnitLevel, unit)
    if not level then return nil end
    local text, r, g, b
    if level <= 0 then
        text, r, g, b = "??", 1, 0.1, 0.1
    else
        text = tostring(level)
        local color = P.Raw(GetCreatureDifficultyColor, level) or P.Raw(GetQuestDifficultyColor, level)
        if type(color) == "table" and not Kit.IsSecret(color) and Kit.Num(color.r) then
            r, g, b = color.r, color.g, color.b
        else
            r, g, b = 1, 0.82, 0
        end
        if goldForPlayers and (P.IsPlayer(unit) == true or unit == "player") then r, g, b = 1, 0.82, 0 end
    end
    if P.IsPlayer(unit) ~= true and not noSuffix then
        local class = P.Str(UnitClassification, unit)
        local suffix = class and CLASSIFICATION_SUFFIX[class]
        if suffix then text = text .. suffix end
    end
    return text, r, g, b
end

-- The rank of a target / focus / target of target frame: the band around it
-- (drawn again only when the rank changes). Back: the rank or nil.
function Paint.Rank(rec)
    local kind
    if RANK_VIEWS[rec.key] and ns.db.classification and not previewing(rec) and P.Shows(rec.unit) then
        kind = ns.RankOf(rec.unit)
    end
    if kind == rec.rankKind then return kind end
    rec.rankKind = kind
    local look = kind and ns.RANK_LOOK[kind]
    local ring = rec.rankRing
    if not look then
        if ring then ring:Hide() end
        return nil
    end
    ring = ring or buildRankRing(rec)
    local S = ns.Style
    local band, inner = S[look.band], look.inner and S[look.inner]
    for i = 1, 4 do
        ring.band[i]:SetColorTexture(band[1], band[2], band[3], 1)
        if inner then ring.inner[i]:SetColorTexture(inner[1], inner[2], inner[3], 1) end
        ring.inner[i]:SetShown(inner and true or false)
    end
    ring:Show()
    return kind
end

function Paint.Info(rec)
    local size = ns.SIZES[rec.sizeKey]
    if previewing(rec) then
        rec.nameText:SetText(ns:L(rec.opts and rec.opts.label or rec.key))
        rec.levelText:SetText(size.level and "60" or "")
        rec.levelText:SetTextColor(1, 0.82, 0)
        return
    end
    local unit = rec.unit
    local rank = Paint.Rank(rec)
    local name = P.DisplayName(unit)
    local ok
    if rank and P.Has(name) then
        -- the mark goes after the name (a secret name is formatted by the game)
        ok = pcall(rec.nameText.SetFormattedText, rec.nameText, "%s %s", name, ns.RankMarkup(rank, rec.markSize))
    else
        ok = pcall(rec.nameText.SetText, rec.nameText, name)
    end
    if not ok then rec.nameText:SetText("") end
    if not size.level then
        rec.levelText:SetText("")
        return
    end
    local text, r, g, b = ns.LevelLook(unit, true, rank ~= nil)
    if not text then
        rec.levelText:SetText("")
        return
    end
    rec.levelText:SetText(text)
    rec.levelText:SetTextColor(r, g, b)
end

function Paint.Portrait(rec)
    if not rec.portrait or not rec.portrait:IsShown() then return end
    if previewing(rec) then
        rec.portrait:SetTexture("Interface\\Icons\\INV_Misc_QuestionMark")
        return
    end
    if type(SetPortraitTexture) == "function" then pcall(SetPortraitTexture, rec.portrait, rec.unit) end
end

-- The raid target index reads secret on this client: its presence decides,
-- and the game's texture function takes the secret index as it is.
function ns.SetRaidIcon(texture, unit)
    local index = unit and P.Raw(GetRaidTargetIndex, unit)
    if (Kit.IsSecret(index) or Kit.Num(index)) and type(SetRaidTargetIconTexture) == "function"
            and pcall(SetRaidTargetIconTexture, texture, index) then
        texture:Show()
    else
        texture:Hide()
    end
end

local ROLE_ATLAS = { TANK = "roleicon-tiny-tank", HEALER = "roleicon-tiny-healer", DAMAGER = "roleicon-tiny-dps" }
local SECRET_ROLE_MAP = { TANK = ROLE_ATLAS.TANK, HEALER = ROLE_ATLAS.HEALER, DAMAGER = ROLE_ATLAS.DAMAGER, VEHICLE = "" }
-- (a client without these atlases: the small role circles)
local ROLE_FILE = "Interface\\LFGFrame\\UI-LFG-ICON-PORTRAITROLES"
local ROLE_COORDS = {
    TANK = { 0, 19 / 64, 22 / 64, 41 / 64 },
    HEALER = { 20 / 64, 39 / 64, 1 / 64, 20 / 64 },
    DAMAGER = { 20 / 64, 39 / 64, 22 / 64, 41 / 64 },
}

local function paintRole(icon, role)
    local atlas = ROLE_ATLAS[role]
    if not atlas then
        icon:Hide()
        return
    end
    local known = true
    if C_Texture and type(C_Texture.GetAtlasInfo) == "function" then
        local ok, info = pcall(C_Texture.GetAtlasInfo, atlas)
        known = ok and info ~= nil
    end
    if not (known and pcall(icon.SetAtlas, icon, atlas)) then
        local c = ROLE_COORDS[role]
        icon:SetTexture(ROLE_FILE)
        icon:SetTexCoord(c[1], c[2], c[3], c[4])
    end
    icon:Show()
end

-- Tank / healer / damage mark of a group member (option roleIcons). The game's
-- role first; a secret one is painted by the game's secret-safe role painter
-- onto a texture of our own (through a small stand-in table). Without a game
-- role (most groups outside dungeons) the role Roles found: talents, what the
-- member's own copy of this addon says, class (2026-12-04).
local function setRoleIcon(rec, unit)
    local icon, secretIcon = rec.roleIcon, rec.roleIconSecret
    if not (ns.db and ns.db.roleIcons ~= false) then unit = nil end
    local role = unit and P.Raw(UnitGroupRolesAssigned, unit)
    -- (a secret role: the game gave none when it could last be read -> ours)
    if Kit.IsSecret(role) and ns.Roles.GameRole(unit) == "NONE" then role = "NONE" end
    if Kit.IsSecret(role) then
        icon:Hide()
        local paint = UnitFrameUtil and UnitFrameUtil.UpdateUnitFrameRoleIcon
        if type(paint) ~= "function" then
            if secretIcon then secretIcon:Hide() end
            return
        end
        if not secretIcon then
            secretIcon = rec.overlay:CreateTexture(nil, "OVERLAY")
            secretIcon:SetAllPoints(icon)
            rec.roleIconSecret = secretIcon
            rec.roleProxy = { roleIcon = secretIcon,
                optionTable = { displayRoleIcon = true, displayRaidRoleIcon = false, textureMap = SECRET_ROLE_MAP } }
        end
        rec.roleProxy.unit = unit
        if not pcall(paint, rec.roleProxy) then secretIcon:Hide() end
        return
    end
    if secretIcon then secretIcon:Hide() end
    role = Kit.Str(role)
    if unit and role then ns.Roles.NoteGameRole(unit, role) end
    if unit and not ROLE_ATLAS[role or ""] then role = ns.Roles.Of(unit) end
    paintRole(icon, role)
end

-- A group member's role for other parts (friendly names, 2026-12-04 user: "파티 역활이랑도 표시"): the game's role
-- when it can be read (a secret one: the one last read for that character), else the one Roles found; nil for none
-- or with role marks off.
function ns.RoleOf(unit)
    if not (ns.db and ns.db.roleIcons ~= false) or type(unit) ~= "string" then return nil end
    local role = P.Raw(UnitGroupRolesAssigned, unit)
    if Kit.IsSecret(role) then
        role = ns.Roles.GameRole(unit)
    else
        role = Kit.Str(role)
        if role then ns.Roles.NoteGameRole(unit, role) end
    end
    if ROLE_ATLAS[role or ""] then return role end
    return ns.Roles.Of(unit)
end
ns.PaintRole = paintRole

-- The mark in the middle of a party / raid member's bar: the ready check
-- (its answer stays a few seconds after the check; no answer = not ready),
-- else a summon on its way (pending / accepted / declined), else a
-- resurrection on its way.
local READY_TEX = {
    ready = "Interface\\RaidFrame\\ReadyCheck-Ready",
    notready = "Interface\\RaidFrame\\ReadyCheck-NotReady",
    waiting = "Interface\\RaidFrame\\ReadyCheck-Waiting",
}
local REZ_TEX = "Interface\\RaidFrame\\Raid-Icon-Rez"
local SUMMON_ATLAS = { "Raid-Icon-SummonPending", "Raid-Icon-SummonAccepted", "Raid-Icon-SummonDeclined" }

local function summonAtlas(unit)
    local IS = C_IncomingSummon
    if type(IS) ~= "table" or P.Bool(IS.HasIncomingSummon, unit) ~= true then return nil end
    local status = P.Num(IS.IncomingSummonStatus, unit)
    local S = Enum and Enum.SummonStatus
    if S then
        if status == S.Pending then return SUMMON_ATLAS[1] end
        if status == S.Accepted then return SUMMON_ATLAS[2] end
        if status == S.Declined then return SUMMON_ATLAS[3] end
        return nil
    end
    return status and SUMMON_ATLAS[status] or nil
end

local function showFile(icon, path)
    icon:SetTexture(path)
    icon:SetTexCoord(0, 1, 0, 1)
    icon:Show()
end

function Paint.Center(rec)
    local icon = rec.centerIcon
    if not icon then return end
    local unit = rec.unit
    if previewing(rec) or not unit or not P.Shows(unit) then
        rec.readyStatus = nil
        icon:Hide()
        return
    end
    local R = ns.Events and ns.Events.ready
    local status
    if R and R.active then
        status = P.Str(GetReadyCheckStatus, unit)
        rec.readyStatus = status
    elseif R and R.decay then
        status = rec.readyStatus
        if status == "waiting" then status = "notready" end
    else
        rec.readyStatus = nil
    end
    if status and READY_TEX[status] then
        showFile(icon, READY_TEX[status])
        return
    end
    local atlas = summonAtlas(unit)
    if atlas and type(icon.SetAtlas) == "function" and pcall(icon.SetAtlas, icon, atlas) then
        icon:Show()
        return
    end
    if P.Bool(UnitHasIncomingResurrection, unit) == true then
        showFile(icon, REZ_TEX)
        return
    end
    icon:Hide()
end

function Paint.Icons(rec)
    local unit = rec.unit
    Paint.Center(rec)
    if previewing(rec) then
        rec.raidIcon:Hide()
        rec.leaderIcon:Hide()
        rec.roleIcon:Hide()
        if rec.roleIconSecret then rec.roleIconSecret:Hide() end
        if rec.stateIcon then rec.stateIcon:Hide() end
        if rec.selectedBox then rec.selectedBox:Hide() end
        if rec.compact then placeCompactName(rec) end
        return
    end
    local exists = P.Shows(unit)
    ns.SetRaidIcon(rec.raidIcon, exists and unit or nil)
    if rec.compact then placeCompactName(rec) end
    -- (raid) my target
    if rec.selectedBox then
        rec.selectedBox:SetShown(exists and P.Bool(UnitIsUnit, unit, "target") == true)
    end
    local grouped = P.InGroup()
    rec.leaderIcon:SetShown(exists and grouped and P.Bool(UnitIsGroupLeader, unit) == true)
    setRoleIcon(rec, (exists and grouped) and unit or nil)
    if rec.stateIcon then
        if Kit.InCombat() or P.Bool(UnitAffectingCombat, "player") == true then
            rec.stateIcon:SetTexCoord(0.5, 1, 0, 0.49)
            rec.stateIcon:Show()
        elseif P.Bool(IsResting) == true then
            rec.stateIcon:SetTexCoord(0, 0.5, 0, 0.421875)
            rec.stateIcon:Show()
        else
            rec.stateIcon:Hide()
        end
    end
end

-- Secret threat: the client still says (as a secret boolean) whether `who`
-- is tanking `mob`; the colour is picked by the game, not compared here.
local function secretThreatBorder(rec, who, mob)
    if not P.CanFold() or type(UnitDetailedThreatSituation) ~= "function" then return false end
    local isTanking = P.Raw(UnitDetailedThreatSituation, who, mob)
    if not P.Has(isTanking) then return false end
    local hot, cold = ns.Style.threat[3], ns.Style.border
    local r, g, b = P.Fold(isTanking, hot[1], cold[1]), P.Fold(isTanking, hot[2], cold[2]), P.Fold(isTanking, hot[3], cold[3])
    if not P.Has(r) then return false end
    return pcall(rec.content.SetBackdropBorderColor, rec.content, r, g, b, 1)
end

function Paint.Threat(rec)
    local status, who, mob
    local unit = rec.unit
    if ns.db.threatBorder and not previewing(rec) and P.Shows(unit) then
        if unit == "target" or unit == "focus" or unit == "targettarget" then
            if P.CanAttack(unit) == true then
                status, who, mob = P.Raw(UnitThreatSituation, "player", unit), "player", unit
            end
        else
            status = P.Raw(UnitThreatSituation, unit)
            -- secret: judged against my target only
            if P.CanAttack("target") == true then who, mob = unit, "target" end
        end
    end
    if Kit.IsSecret(status) then
        if who and secretThreatBorder(rec, who, mob) then return end
        status = nil
    end
    status = Kit.Num(status)
    local c = status and status > 0 and ns.Style.threat[status]
    if c then
        rec.content:SetBackdropBorderColor(c[1], c[2], c[3], 1)
    else
        rec.content:SetBackdropBorderColor(rgba(ns.Style.border))
    end
end

-- Party and raid fade by range (on the secure button: alpha is allowed in combat).
-- The in-range answer may be secret: SetAlphaFromBoolean applies it.
local REZ_SPELLS = { PRIEST = 2006, SHAMAN = 2008, PALADIN = 7328, DRUID = 20484 }
local FADED = 0.45

function Paint.Range(rec)
    if (rec.sizeKey ~= "party" and rec.sizeKey ~= "raid" and not rec.groupPet) or not rec.button then return end
    local b = rec.button
    local unit = rec.unit
    -- (my own raid button has a raid unit: never faded, also while I am dead)
    if previewing(rec) or not ns.db.rangeFade or not unit or P.Exists(unit) == false or unit == "player"
        or P.Bool(UnitIsUnit, unit, "player") == true then
        b:SetAlpha(1)
        return
    end
    if P.IsOffline(unit) then
        b:SetAlpha(1)   -- (offline is not "out of range")
        return
    end
    local phase = P.Raw(UnitPhaseReason, unit)
    if not Kit.IsSecret(phase) and phase ~= nil then
        b:SetAlpha(FADED)   -- in another phase: can't be helped
        return
    end
    if P.IsDead(unit) then
        -- a corpse: the range of my resurrection spell (UnitInRange measures the ghost)
        local rez = REZ_SPELLS[P.PlayerClass() or ""]
        if rez and C_Spell and type(C_Spell.IsSpellInRange) == "function" then
            local inRange = P.Raw(C_Spell.IsSpellInRange, rez, unit)
            if P.Has(inRange) and pcall(b.SetAlphaFromBoolean, b, inRange, 1, FADED) then return end
        end
    end
    local ok, inRange, checked = pcall(UnitInRange, unit)
    if not ok then
        b:SetAlpha(1)
        return
    end
    -- not checked (plain false): the client can't tell, so no fading
    if not Kit.IsSecret(checked) and checked == false then
        b:SetAlpha(1)
        return
    end
    if b.SetAlphaFromBoolean and P.Has(inRange) and pcall(b.SetAlphaFromBoolean, b, inRange, 1, FADED) then return end
    local yes = Kit.Bool(inRange)
    b:SetAlpha((yes == false) and FADED or 1)
end

-- Everything (shown, new unit, settings).
function Paint.Full(rec)
    if not ns.db then return end
    if not previewing(rec) and P.Exists(rec.unit) == false then return end
    if rec.trails then rec.trails.forceSnap = true end
    Paint.Info(rec)
    Paint.Color(rec)
    Paint.Health(rec)
    Paint.Power(rec)
    Paint.Portrait(rec)
    Paint.Icons(rec)
    Paint.Threat(rec)
    Paint.Range(rec)
    if not previewing(rec) then
        if ns.Auras then ns.Auras.Follow(rec) end
        if ns.Castbar then ns.Castbar.Update(rec) end
    end
    if ns.ClassBar then ns.ClassBar.Update(rec) end
end
