--===========================================================================
-- EzWoW - Unit Frames
-- Modules/Castbar.lua : cast bars of the player, target, focus and nameplates
--                       (casts that can't be interrupted shown as such) and
--                       the warning for casts that can be interrupted
--===========================================================================
-- The fill comes from the game's own timer (SetTimerDuration with the cast's
-- duration object): it runs with secret times too and no Lua reads the clock.
-- A small OnUpdate only writes the remaining time, and only while a cast runs.
local _, ns = ...
local Kit, P = ns.Kit, ns.P
local type, pairs, ipairs, next, pcall, setmetatable = type, pairs, ipairs, next, pcall, setmetatable

local CB = {}
ns.Castbar = CB

local TEX = "Interface\\Buttons\\WHITE8X8"
local HEIGHT = 16
local TEXT_STEP = 0.05
local HOLD = 0.6

local function rgba(c) return c[1], c[2], c[3], c[4] or 1 end

-----------------------------------------------------------------------------
-- My interrupt (Classic spells; every rank, the higher ones first)
--   stance = warrior stance slot (1 battle, 2 defensive, 3 berserker)
--   forms  = druid form ids (5 bear, 8 dire bear)
--   shield = needs a shield in the off-hand; pet = a spell of the pet
-----------------------------------------------------------------------------
local BEAR = { [5] = true, [8] = true }
CB.KICK_SPELLS = {
    WARRIOR = {
        { id = 6554, stance = { [3] = true } }, { id = 6552, stance = { [3] = true } },                -- Pummel
        { id = 1672, stance = { [1] = true, [2] = true }, shield = true },                           -- Shield Bash
        { id = 1671, stance = { [1] = true, [2] = true }, shield = true },
        { id = 72, stance = { [1] = true, [2] = true }, shield = true },
    },
    ROGUE = { { id = 1769 }, { id = 1768 }, { id = 1767 }, { id = 1766 } },                          -- Kick
    MAGE = { { id = 2139 } },                                                                         -- Counterspell
    SHAMAN = { { id = 10414 }, { id = 10413 }, { id = 10412 }, { id = 8046 }, { id = 8045 },          -- Earth Shock
        { id = 8044 }, { id = 8042 } },
    PRIEST = { { id = 15487 } },                                                                      -- Silence
    WARLOCK = { { id = 19647, pet = true }, { id = 19244, pet = true } },                             -- Spell Lock (felhunter)
    DRUID = { { id = 16979, forms = BEAR },                                                           -- Feral Charge
        { id = 8983, forms = BEAR }, { id = 6798, forms = BEAR }, { id = 5211, forms = BEAR } },     -- Bash
    PALADIN = { { id = 10308 }, { id = 5589 }, { id = 5588 }, { id = 853 } },                         -- Hammer of Justice
}

local kick = { dirty = true, id = nil, known = false }
CB.kick = kick

local function usable(e)
    if e.stance and not e.stance[P.FormIndex() or 0] then return false end
    if e.forms and not e.forms[P.FormID() or 0] then return false end
    if e.shield and not P.HasShield() then return false end
    return true
end

-- the interrupt to judge by: id (or nil) and whether the class has one at all
function CB.MyKick()
    if kick.dirty then
        kick.dirty = false
        kick.id, kick.known = nil, false
        local list = CB.KICK_SPELLS[P.PlayerClass() or ""]
        if list then
            for _, e in ipairs(list) do
                if P.SpellKnown(e.id, e.pet) then
                    kick.known = true
                    if usable(e) then
                        kick.id = e.id
                        break
                    end
                end
            end
        end
    end
    return kick.id, kick.known
end

function CB.KickChanged()
    kick.dirty = true
    CB.RetintAll()
end

-- Kick state: "ready" | "cooldown" (plain), or "fold", flag, readyWhenTrue
-- (a secret boolean the game turns into a colour), or "none" (no interrupt).
local function kickState()
    local id, known = CB.MyKick()
    if not id then return known and "cooldown" or "none" end
    local spell = C_Spell
    if type(spell) ~= "table" then return "ready" end
    local info = type(spell.GetSpellCooldown) == "function" and P.Raw(spell.GetSpellCooldown, id) or nil
    if type(info) == "table" and not Kit.IsSecret(info) then
        local start, duration = Kit.Num(info.startTime), Kit.Num(info.duration)
        if start and duration then
            if duration <= 1.5 or Kit.Bool(info.isOnGCD) == true then return "ready" end
            local left = start + duration - GetTime()
            if left <= 0 then return "ready" end
            return "cooldown", left
        end
        if Kit.IsSecret(info.isActive) then return "fold", info.isActive, false end
        local active = Kit.Bool(info.isActive)
        if active ~= nil then return active and "cooldown" or "ready" end
    end
    if type(spell.GetSpellCooldownDuration) == "function" then
        local dur = P.Raw(spell.GetSpellCooldownDuration, id, true) or P.Raw(spell.GetSpellCooldownDuration, id)
        if dur ~= nil and not Kit.IsSecret(dur) and type(dur.IsZero) == "function" then
            local isZero = P.Raw(dur.IsZero, dur)
            if Kit.IsSecret(isZero) then return "fold", isZero, true end
            local z = Kit.Bool(isZero)
            if z ~= nil then return z and "ready" or "cooldown" end
        end
    end
    return "ready"
end

local liveKick = setmetatable({}, { __mode = "k" })   -- cast bars showing a warning
local retintTimer = false

local function paintKick(cb, r, g, b)
    local k = cb.kick
    for i = 1, #k.inner do pcall(k.inner[i].SetVertexColor, k.inner[i], r, g, b, 1) end
    for i = 1, #k.outer do pcall(k.outer[i].SetVertexColor, k.outer[i], r, g, b, 0.35) end
    pcall(k.label.SetTextColor, k.label, r, g, b)
end

local tintKick

local function retintLater()
    retintTimer = false
    CB.RetintAll()
end

tintKick = function(cb)
    local ready, cooldown = ns.Style.kickReady, ns.Style.kickCooldown
    local kind, value, readyWhenTrue = kickState()
    if kind == "fold" and P.CanFold() then
        local a, b = cooldown, ready
        if readyWhenTrue then a, b = ready, cooldown end
        local r, g, bl = P.Fold(value, a[1], b[1]), P.Fold(value, a[2], b[2]), P.Fold(value, a[3], b[3])
        if P.Has(r) then
            paintKick(cb, r, g, bl)
            return
        end
        kind = "ready"
    end
    local c = (kind == "cooldown") and cooldown or ready
    paintKick(cb, c[1], c[2], c[3])
    -- a plain cooldown: tint back when it ends (no event may come then)
    if kind == "cooldown" and type(value) == "number" and value > 0 and not retintTimer then
        retintTimer = true
        C_Timer.After(value + 0.05, retintLater)
    end
end

function CB.RetintAll()
    for cb in pairs(liveKick) do
        if cb.kickOn and cb:IsShown() then tintKick(cb) else liveKick[cb] = nil end
    end
    if next(liveKick) == nil then Kit.Off(CB, "SPELL_UPDATE_COOLDOWN") end
end

local function hideKick(cb)
    local k = cb.kick
    if not k then return end
    cb.kickOn = false
    liveKick[cb] = nil
    k.host:SetAlpha(0)
    k.anim:Stop()
end

local KICK_SOUND_GAP = 1.5
local KICK_SOUND = (SOUNDKIT and SOUNDKIT.ALARM_CLOCK_WARNING_3) or 12889
local lastKickSound = -100
local function playKickSound()
    local now = GetTime()
    if now - lastKickSound < KICK_SOUND_GAP then return end
    lastKickSound = now
    if type(PlaySound) == "function" then pcall(PlaySound, KICK_SOUND, "Master") end
end

local function kickWanted(rec)
    local db = ns.db
    if not db.kickWarn then return false end
    local unit = rec.unit
    if P.CanAttack(unit) ~= true then return false end
    -- casts out of combat (before a pull) don't warn; unknown counts as in combat
    if P.InCombatUnit(unit) == false then return false end
    if rec.isPlate and db.kickTargetOnly then
        return P.Bool(UnitIsUnit, unit, "target") == true or P.Bool(UnitIsUnit, unit, "focus") == true
    end
    return true
end

local function updateKick(rec, cb, notInterruptible, isStart)
    local k = cb.kick
    if not k then return end
    if not kickWanted(rec) then return hideKick(cb) end
    local known = false
    if Kit.IsSecret(notInterruptible) then
        -- shown when the flag is false, hidden when true: decided by the game
        if not (k.host.SetAlphaFromBoolean and pcall(k.host.SetAlphaFromBoolean, k.host, notInterruptible, 0, 1)) then
            return hideKick(cb)
        end
    elseif notInterruptible == true then
        return hideKick(cb)
    else
        k.host:SetAlpha(1)
        known = true
    end
    cb.kickOn = true
    if not next(liveKick) then Kit.On(CB, "SPELL_UPDATE_COOLDOWN", CB.RetintAll) end
    liveKick[cb] = true
    k.label:SetText(ns:L("kickLabel"))   -- follows a language change
    tintKick(cb)
    if not k.anim:IsPlaying() then k.anim:Play() end
    -- the sound needs a plain answer: a secret flag can't decide anything here
    if isStart and known and ns.db.kickSound then playKickSound() end
end

local function createKickWarning(cb, height)
    local k = {}
    k.host = CreateFrame("Frame", nil, cb)
    k.host:SetAllPoints(cb)
    k.host:SetAlpha(0)
    k.pulse = CreateFrame("Frame", nil, k.host)
    k.pulse:SetAllPoints(cb)
    local EDGE = 2
    -- four strips around the bar (never over it), from gap to gap + size outside
    local function ring(gap, size, list)
        local o = gap + size
        local top = k.pulse:CreateTexture(nil, "OVERLAY")
        top:SetTexture(TEX)
        top:SetPoint("BOTTOMLEFT", cb, "TOPLEFT", -o, gap)
        top:SetPoint("BOTTOMRIGHT", cb, "TOPRIGHT", o, gap)
        top:SetHeight(size)
        local bottom = k.pulse:CreateTexture(nil, "OVERLAY")
        bottom:SetTexture(TEX)
        bottom:SetPoint("TOPLEFT", cb, "BOTTOMLEFT", -o, -gap)
        bottom:SetPoint("TOPRIGHT", cb, "BOTTOMRIGHT", o, -gap)
        bottom:SetHeight(size)
        local left = k.pulse:CreateTexture(nil, "OVERLAY")
        left:SetTexture(TEX)
        left:SetPoint("TOPRIGHT", cb, "TOPLEFT", -gap, gap)
        left:SetPoint("BOTTOMRIGHT", cb, "BOTTOMLEFT", -gap, -gap)
        left:SetWidth(size)
        local right = k.pulse:CreateTexture(nil, "OVERLAY")
        right:SetTexture(TEX)
        right:SetPoint("TOPLEFT", cb, "TOPRIGHT", gap, gap)
        right:SetPoint("BOTTOMLEFT", cb, "BOTTOMRIGHT", gap, -gap)
        right:SetWidth(size)
        list[1], list[2], list[3], list[4] = top, bottom, left, right
    end
    k.inner, k.outer = {}, {}
    ring(0, EDGE, k.inner)
    ring(EDGE, EDGE, k.outer)
    k.label = k.host:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    local path = k.label:GetFont()
    if path then k.label:SetFont(path, height < 14 and 9 or 11, "OUTLINE") end
    k.label:SetShadowOffset(0, 0)
    k.label:SetPoint("LEFT", cb, "RIGHT", EDGE * 2 + 3, 0)
    k.label:SetText(ns:L("kickLabel"))
    k.anim = k.pulse:CreateAnimationGroup()
    k.anim:SetLooping("BOUNCE")
    local fade = k.anim:CreateAnimation("Alpha")
    fade:SetFromAlpha(1)
    fade:SetToAlpha(0.25)
    fade:SetDuration(0.35)
    cb.kick = k
end

-----------------------------------------------------------------------------
-- The bar
-----------------------------------------------------------------------------
-- drops whatever drives the bar (the game's timer or our own clock), so a
-- reused bar never keeps the previous cast
local function clearTimer(cb)
    if cb.ClearTimerDuration then pcall(cb.ClearTimerDuration, cb) end
    cb.dur, cb.startTime, cb.endTime, cb.channel = nil, nil, nil, nil
    cb:SetScript("OnUpdate", nil)
    cb:SetMinMaxValues(0, 1)
    cb:SetValue(0)
end

-- remaining time text (and the fill when the game has no timer for it)
local function onUpdate(cb, elapsed)
    cb.textWait = (cb.textWait or 0) - (elapsed or 0)
    local now = GetTime()
    if cb.startTime then
        if now >= cb.endTime then
            cb:Hide()
            return
        end
        cb:SetValue(cb.channel and (cb.endTime - now) or (now - cb.startTime))
    end
    if cb.textWait > 0 or not cb.time:IsShown() then return end
    cb.textWait = TEXT_STEP
    if cb.dur then
        local ok, rem = pcall(cb.dur.GetRemainingDuration, cb.dur)
        if not (ok and P.Has(rem) and pcall(cb.time.SetFormattedText, cb.time, "%.1f", rem)) then cb.time:SetText("") end
    elseif cb.endTime then
        cb.time:SetFormattedText("%.1f", cb.endTime - now)
    end
end

-- above = over the frame (target: the auras use the space below);
-- height = bar height (nameplates use a thin one, without the time)
function CB.Create(rec, host, above, height)
    local S = ns.Style
    height = height or HEIGHT
    local cb = CreateFrame("StatusBar", nil, host, "BackdropTemplate")
    cb:SetStatusBarTexture(TEX)
    cb:SetHeight(height)
    if above then
        cb:SetPoint("BOTTOMLEFT", host, "TOPLEFT", height + 2, 4)
        cb:SetPoint("BOTTOMRIGHT", host, "TOPRIGHT", 0, 4)
    else
        cb:SetPoint("TOPLEFT", host, "BOTTOMLEFT", height + 2, -4)
        cb:SetPoint("TOPRIGHT", host, "BOTTOMRIGHT", 0, -4)
    end
    ns.UIKit:ApplyBackdrop(cb, 1, 0)
    cb:SetBackdropColor(rgba(S.frameBg))
    cb:SetBackdropBorderColor(rgba(S.border))

    cb.iconFrame = CreateFrame("Frame", nil, cb, "BackdropTemplate")
    cb.iconFrame:SetSize(height, height)
    cb.iconFrame:SetPoint("RIGHT", cb, "LEFT", -2, 0)
    ns.UIKit:ApplyBackdrop(cb.iconFrame, 1, 0)
    cb.iconFrame:SetBackdropBorderColor(rgba(S.border))
    cb.icon = cb.iconFrame:CreateTexture(nil, "ARTWORK")
    cb.icon:SetPoint("TOPLEFT", cb.iconFrame, "TOPLEFT", 1, -1)
    cb.icon:SetPoint("BOTTOMRIGHT", cb.iconFrame, "BOTTOMRIGHT", -1, 1)
    cb.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)

    cb.text = cb:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    if height < 14 then
        local path, size = cb.text:GetFont()
        if path then cb.text:SetFont(path, math.max(8, (Kit.Num(size) or 10) - 2), "OUTLINE") end
    end
    cb.text:SetPoint("LEFT", cb, "LEFT", 4, 0)
    cb.text:SetPoint("RIGHT", cb, "RIGHT", -36, 0)
    cb.text:SetJustifyH("LEFT")
    cb.text:SetWordWrap(false)
    cb.time = cb:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    cb.time:SetPoint("RIGHT", cb, "RIGHT", -4, 0)
    if height < 14 then cb.time:Hide() end

    -- the shield on its own frame: a secret "not interruptible" flag can only be
    -- applied with SetAlphaFromBoolean, which works on frames
    cb.shieldHost = CreateFrame("Frame", nil, cb)
    cb.shieldHost:SetAllPoints(cb.iconFrame)
    cb.shieldHost:SetFrameLevel(cb.iconFrame:GetFrameLevel() + 1)
    cb.shieldHost:SetAlpha(0)
    cb.shield = cb.shieldHost:CreateTexture(nil, "OVERLAY")
    cb.shield:SetTexture("Interface\\CastingBar\\UI-CastingBar-Small-Shield")
    cb.shield:SetSize(height * 2, height * 2)
    cb.shield:SetPoint("CENTER", cb.iconFrame, "CENTER", 0, -1)

    createKickWarning(cb, height)
    cb.cast = {}
    -- the end of the "interrupted" notice (one callback per bar, made now)
    cb.holdDone = function()
        if cb.holdUntil and GetTime() >= cb.holdUntil - 0.01 then
            cb.holdUntil = nil
            CB.Update(rec)
        end
    end
    cb:SetScript("OnHide", function(self)
        clearTimer(self)
        self.holdUntil = nil
        hideKick(self)
    end)
    cb:Hide()
    rec.castbar = cb
    return cb
end

local function castbarEnabled(rec)
    if rec.isPlate then return ns.db.plateCastbar end
    if rec.key == "player" then return ns.db.playerCastbar end
    if rec.unit == "target" then return ns.db.targetCastbar end
    if rec.unit == "focus" then return ns.db.focusCastbar end
    return false
end

-- secret "not interruptible": the colour and the shield come from the flag
local function applySecretLock(cb, flag, normal)
    if not P.CanFold() or not cb.shieldHost.SetAlphaFromBoolean then return false end
    local locked = ns.Style.castLocked
    local r, g, b = P.Fold(flag, locked[1], normal[1]), P.Fold(flag, locked[2], normal[2]), P.Fold(flag, locked[3], normal[3])
    if not P.Has(r) then return false end
    if not pcall(cb.SetStatusBarColor, cb, r, g, b) then return false end
    return pcall(cb.shieldHost.SetAlphaFromBoolean, cb.shieldHost, flag, 1, 0)
end

local DIR = Enum and Enum.StatusBarTimerDirection

-- isStart = a cast that just began (the warning sound plays then)
function CB.Update(rec, isStart)
    local cb = rec.castbar
    if not cb then return end
    if not castbarEnabled(rec) or P.Exists(rec.unit) == false then
        cb:Hide()
        return
    end
    local cast = cb.cast
    if not P.ReadCast(rec.unit, cast) then
        if not cb.holdUntil or GetTime() > cb.holdUntil then cb:Hide() end
        return
    end
    cb.holdUntil = nil
    if not pcall(cb.text.SetText, cb.text, cast.name) then cb.text:SetText("") end
    pcall(cb.icon.SetTexture, cb.icon, cast.texture)

    local normal = cast.channel and ns.Style.castChannel or ns.Style.castbar
    local flag = cast.notInterruptible
    if not (Kit.IsSecret(flag) and applySecretLock(cb, flag, normal)) then
        local locked = Kit.Bool(flag) == true
        local color = locked and ns.Style.castLocked or normal
        cb:SetStatusBarColor(color[1], color[2], color[3])
        cb.shieldHost:SetAlpha(locked and 1 or 0)
    end
    updateKick(rec, cb, flag, isStart)

    clearTimer(cb)
    local dur = cb.SetTimerDuration and P.CastDuration(rec.unit, cast.channel) or nil
    if dur ~= nil then
        local direction = DIR and (cast.channel and DIR.RemainingTime or DIR.ElapsedTime) or nil
        if pcall(cb.SetTimerDuration, cb, dur, nil, direction) then
            cb.dur = dur
            cb.time:SetText("")
            cb.textWait = 0
            cb:SetScript("OnUpdate", onUpdate)
            cb:Show()
            return
        end
    end
    local startMS, endMS = Kit.Num(cast.startMS), Kit.Num(cast.endMS)
    if startMS and endMS then
        cb.startTime, cb.endTime, cb.channel = startMS / 1000, endMS / 1000, cast.channel
        cb:SetMinMaxValues(0, math.max(0.01, cb.endTime - cb.startTime))
        cb.textWait = 0
        cb:SetScript("OnUpdate", onUpdate)
        onUpdate(cb, 0)
        if cb.startTime then cb:Show() end
        return
    end
    cb:Hide()
end

-- stopped / failed: read again (hides); interrupted: a short notice, then read again
function CB.Stopped(rec, interrupted)
    local cb = rec.castbar
    if not cb or not cb:IsShown() then return end
    if interrupted and not P.ReadCast(rec.unit, cb.cast) then
        clearTimer(cb)
        cb:SetValue(1)
        cb:SetStatusBarColor(rgba(ns.Style.warning))
        cb.shieldHost:SetAlpha(0)
        hideKick(cb)
        cb.text:SetText(ns:L("interrupted"))
        cb.time:SetText("")
        cb.holdUntil = GetTime() + HOLD
        C_Timer.After(HOLD + 0.05, cb.holdDone)
    else
        CB.Update(rec)
    end
end

-- for the developer check
function CB.Describe()
    local id, known = CB.MyKick()
    local live = 0
    for _ in pairs(liveKick) do live = live + 1 end
    return { kickSpell = id, kickKnown = known, liveWarnings = live }
end
