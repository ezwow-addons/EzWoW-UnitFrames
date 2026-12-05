--===========================================================================
-- EzWoW - Unit Frames
-- Modules/ClassBar.lua : class resources on the player and pet frames
--   rogue / druid (cat) : combo points (one bar per point: the game decides
--                         which are lit, also from a secret count)
--   druid               : mana bar while in a form that shows rage or energy
--   warlock             : soul shards (count of the item)
--   energy users        : the 2-second energy tick
--   mana users          : the five-second rule after a spell
--   hunter              : pet happiness on the pet frame
-- (shaman totems: the game's totem bar, kept in Modules/Blizzard.lua)
--===========================================================================
local _, ns = ...
local Kit, P = ns.Kit, ns.P
local type, ipairs, pcall = type, ipairs, pcall

local CB = {}
ns.ClassBar = CB

local TEX = "Interface\\Buttons\\WHITE8X8"
local SPARK_TEX = "Interface\\CastingBar\\UI-CastingBar-Spark"
local SHARD_ITEM = 6265
local PIPS = 5

local function rgba(c) return c[1], c[2], c[3], c[4] or 1 end

-----------------------------------------------------------------------------
-- Extras under the player frame (also on its edit mode preview)
-----------------------------------------------------------------------------
function CB.BuildExtras(rec)
    local c = rec.content
    local holder = CreateFrame("Frame", nil, c)
    holder:SetPoint("TOPLEFT", rec.health, "BOTTOMLEFT", 0, -16)
    holder:SetPoint("TOPRIGHT", c, "BOTTOMRIGHT", 0, -4)
    holder:SetHeight(18)
    rec.extras = holder
    holder.pips = {}
    for i = 1, PIPS do
        local pip = CreateFrame("StatusBar", nil, holder)
        pip:SetStatusBarTexture(TEX)
        pip:SetStatusBarColor(1, 0.82 - i * 0.08, 0.2, 1)
        pip:SetHeight(6)
        pip:SetMinMaxValues(i - 1, i)
        pip:SetValue(0)
        pip.bg = pip:CreateTexture(nil, "BACKGROUND")
        pip.bg:SetAllPoints(pip)
        pip.bg:SetColorTexture(0.15, 0.17, 0.2, 0.9)
        pip:Hide()
        holder.pips[i] = pip
    end
    holder.mana = CreateFrame("StatusBar", nil, holder, "BackdropTemplate")
    holder.mana:SetStatusBarTexture(TEX)
    holder.mana:SetStatusBarColor(rgba(ns.Style.mana))
    holder.mana:SetHeight(5)
    ns.UIKit:ApplyBackdrop(holder.mana, 1, 0)
    holder.mana:SetBackdropColor(rgba(ns.Style.frameBg))
    holder.mana:SetBackdropBorderColor(rgba(ns.Style.border))
    holder.mana:Hide()
    -- soul shards: icon + count where the points would be
    holder.shard = holder:CreateTexture(nil, "ARTWORK")
    holder.shard:SetSize(12, 12)
    holder.shard:SetPoint("TOPLEFT", holder, "TOPLEFT", 0, 2)
    holder.shard:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    holder.shard:Hide()
    holder.shardText = holder:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    holder.shardText:SetPoint("LEFT", holder.shard, "RIGHT", 3, 0)
    holder.shardText:Hide()
    CB.LayoutExtras(rec)
end

function CB.LayoutExtras(rec)
    local holder = rec.extras
    if not holder then return end
    local width = rec.barWidth or (ns.SIZES.big.w - 2)
    local pipW = (width - (PIPS - 1) * 3) / PIPS
    for i, pip in ipairs(holder.pips) do
        pip:ClearAllPoints()
        pip:SetPoint("TOPLEFT", holder, "TOPLEFT", (i - 1) * (pipW + 3), 0)
        pip:SetWidth(pipW)
    end
    holder.mana:ClearAllPoints()
    holder.mana:SetPoint("TOPLEFT", holder, "TOPLEFT", 0, -9)
    holder.mana:SetWidth(width)
end

-- combo points for the target: GetComboPoints first (UnitPower may still hold
-- the last target's count when the target changes); maybe secret
local function comboPoints()
    local pts = P.Raw(GetComboPoints, "player", "target")
    if P.Has(pts) then return pts end
    return P.Raw(UnitPower, "player", P.POWER_COMBO)
end

local function showsPips()
    if not ns.db.comboPoints then return false end
    local class = P.PlayerClass()
    if class == "ROGUE" then return true end
    if class ~= "DRUID" then return false end
    -- druids: in cat form only
    local pType = P.PowerType("player")
    return pType == P.POWER_ENERGY or P.FormID() == 1
end

local function updatePips(rec, holder)
    local on = showsPips() or (rec.preview and ns.db.comboPoints and (P.PlayerClass() == "ROGUE" or P.PlayerClass() == "DRUID"))
    if not on then
        for _, pip in ipairs(holder.pips) do pip:Hide() end
        return
    end
    local points
    if rec.preview then
        points = 3
    else
        points = comboPoints()
        local n = Kit.Num(points)
        if n then
            if n <= 0 then on = false end
        elseif Kit.IsSecret(points) then
            -- a secret count: the pips show while I have an enemy target
            on = P.Exists("target") ~= false and P.CanAttack("target") ~= false
        else
            on = false
        end
    end
    for _, pip in ipairs(holder.pips) do
        if on then
            if not pcall(pip.SetValue, pip, points) then pip:SetValue(0) end
            pip:Show()
        else
            pip:Hide()
        end
    end
end

local function updateDruidMana(rec, holder)
    local bar = holder.mana
    local show = false
    if ns.db.druidMana and P.PlayerClass() == "DRUID" and not rec.preview then
        local pType = P.PowerType("player")
        show = pType ~= nil and pType ~= P.POWER_MANA
    end
    if not show then
        bar:Hide()
        return
    end
    if not ns.FillBarFromPercent(bar, P.PowerPercent("player", P.POWER_MANA)) then
        local mana, maxMana = P.Raw(UnitPower, "player", P.POWER_MANA), P.Raw(UnitPowerMax, "player", P.POWER_MANA)
        bar.ezTop = nil
        if not P.Has(maxMana) then maxMana = 1 end
        pcall(bar.SetMinMaxValues, bar, 0, maxMana)
        if not pcall(bar.SetValue, bar, mana) then bar:SetValue(0) end
    end
    bar:Show()
end

local function itemCount(id)
    local fn = (C_Item and C_Item.GetItemCount) or _G.GetItemCount
    return P.Num(fn, id)
end

local function updateShards(rec, holder)
    if P.PlayerClass() ~= "WARLOCK" or rec.preview then
        holder.shard:Hide()
        holder.shardText:Hide()
        return
    end
    local n = itemCount(SHARD_ITEM)
    if not n then
        holder.shard:Hide()
        holder.shardText:Hide()
        return
    end
    if not holder.shardIcon then
        local fn = (C_Item and C_Item.GetItemIconByID) or _G.GetItemIcon
        holder.shardIcon = P.Raw(fn, SHARD_ITEM) or 134075
        pcall(holder.shard.SetTexture, holder.shard, holder.shardIcon)
    end
    holder.shardText:SetText(n)
    holder.shard:Show()
    holder.shardText:Show()
end

function CB.UpdateExtras(rec)
    local holder = rec.extras
    if not holder then return end
    updatePips(rec, holder)
    updateDruidMana(rec, holder)
    updateShards(rec, holder)
end

-----------------------------------------------------------------------------
-- Power ticks on the player's power bar (no Lua per frame: the spark rides an
-- animation; events only set where it starts)
--   energy : every 2 seconds, kept in step with the regeneration events
--   mana   : one gold sweep over 5 seconds after a spell that costs mana (the
--            five-second rule); a new spell starts it again. WoW Forever
--            refills mana in small steps several times a second, not in
--            2-second ticks, so regeneration never moves the spark (12-04: a
--            tick spark restarted by every step jittered at the bar's left end).
-- Mana and energy may be secret: then the timing of the events decides (a
-- power change right after my own cast is the spell, not a tick).
-----------------------------------------------------------------------------
local TICK, FIVE = 2, 5
local CAST_GAP = 0.3
local TICK_MIN = 1.8   -- energy gains closer than this are not the 2-second tick

local ticker = { mode = nil }
CB.ticker = ticker

local function sparkTo(color, duration, loop)
    local t = ticker
    local width = t.rec and t.rec.barWidth or 0
    if width <= 0 then return end
    t.anim:Stop()
    t.move:SetOffset(width, 0)
    t.move:SetDuration(duration)
    t.anim:SetLooping(loop and "REPEAT" or "NONE")
    t.spark:SetVertexColor(color[1], color[2], color[3], 1)
    t.holder:Show()
    t.anim:Play()
    t.phase = loop and "tick" or "five"
end

local function sparkOff()
    local t = ticker
    if not t.anim then return end
    t.anim:Stop()
    t.holder:Hide()
    t.phase = nil
end

local WHITE, GOLD = { 1, 1, 1 }, { 1, 0.85, 0.4 }

local function powerMode()
    local rec = ticker.rec
    if not rec or not ns.db.powerTicks or not rec.power:IsShown() then return nil end
    local pType = P.PowerType("player")
    if pType == P.POWER_ENERGY then return "energy" end
    if pType == P.POWER_MANA then return "mana" end
    return nil
end

local function powerNow()
    return Kit.Num(P.Raw(UnitPower, "player", ticker.mode == "energy" and P.POWER_ENERGY or P.POWER_MANA))
end

function CB.ResetTicker()
    local t = ticker
    if not t.anim then return end
    t.mode = powerMode()
    t.fiveStart, t.castAt, t.dropAt, t.tickAt = nil, nil, nil, nil
    t.last = t.mode and powerNow() or nil
    sparkOff()
end

-- true when the spell costs mana (a secret amount counts as a cost)
local function costsMana(spellID)
    spellID = Kit.Num(spellID)
    if not spellID or not (C_Spell and type(C_Spell.GetSpellPowerCost) == "function") then return nil end
    local costs = P.Raw(C_Spell.GetSpellPowerCost, spellID)
    if type(costs) ~= "table" or Kit.IsSecret(costs) then return nil end
    for _, cost in ipairs(costs) do
        if type(cost) == "table" and Kit.Num(cost.type) == P.POWER_MANA then return true end
    end
    return false
end

local function onPower(_, _, unit, token)
    local t = ticker
    if t.mode == nil then
        if not powerMode() then return end
        CB.ResetTicker()
    end
    local now = GetTime()
    local value = powerNow()
    local last = t.last
    t.last = value
    local nearCast = t.castAt and now - t.castAt <= CAST_GAP
    if t.mode == "energy" then
        if token ~= nil and Kit.Str(token) ~= "ENERGY" then return end
        local regen
        if value and last then regen = (value - last) >= 15 else regen = not nearCast end
        -- (a secret amount or small steps must not restart it again and again)
        if regen and t.phase == "tick" and t.tickAt and now - t.tickAt < TICK_MIN then regen = false end
        if regen then
            t.tickAt = now
            sparkTo(WHITE, TICK, true)
        end
        return
    end
    if token ~= nil and Kit.Str(token) ~= "MANA" then return end
    -- only a drop right after a cast whose cost could not be read starts the
    -- rule (once per cast); regeneration leaves the spark alone
    if value and last and value < last then t.dropAt = now end
    if value and last and value < last and nearCast and t.unknownCost
        and not (t.fiveStart and t.castAt and t.fiveStart >= t.castAt) then
        t.fiveStart = now
        sparkTo(GOLD, FIVE, false)
    end
end

local function onCast(_, _, unit, _, spellID)
    local t = ticker
    if t.mode ~= "mana" then
        t.castAt = GetTime()
        return
    end
    local now = GetTime()
    t.castAt = now
    local cost = costsMana(spellID)
    t.unknownCost = cost == nil
    -- (the mana may have dropped just before the cast event came)
    if cost or (cost == nil and t.dropAt and now - t.dropAt <= CAST_GAP) then
        t.fiveStart = now
        sparkTo(GOLD, FIVE, false)
    end
end

local function onFiveDone()
    local t = ticker
    if t.phase == "five" then
        t.phase = nil
        t.holder:Hide()
    end
end

function CB.BuildTicker(rec)
    local t = ticker
    t.rec = rec
    local holder = CreateFrame("Frame", nil, rec.overlay)
    holder:SetSize(12, 12)
    holder:SetPoint("CENTER", rec.power, "LEFT", 0, 0)
    holder:Hide()
    local spark = holder:CreateTexture(nil, "OVERLAY")
    spark:SetTexture(SPARK_TEX)
    spark:SetBlendMode("ADD")
    spark:SetSize(12, ns.SIZES.big.power * 2.2)
    spark:SetPoint("CENTER", holder, "CENTER", 0, 0)
    t.holder, t.spark = holder, spark
    t.anim = holder:CreateAnimationGroup()
    t.move = t.anim:CreateAnimation("Translation")
    t.anim:SetScript("OnFinished", onFiveDone)
    t.events = CreateFrame("Frame")
    CB.WatchTicker()
end

-- the ticker's events only while the option is on
function CB.WatchTicker()
    local t = ticker
    if not t.events then return end
    if ns.db.powerTicks and P.PlayerClass() ~= "WARRIOR" then
        Kit.OnUnit(t.events, "UNIT_POWER_FREQUENT", "player", onPower)
        Kit.OnUnit(t.events, "UNIT_SPELLCAST_SUCCEEDED", "player", onCast)
        Kit.OnUnit(t.events, "UNIT_DISPLAYPOWER", "player", CB.ResetTicker)
        Kit.On(t.events, "PLAYER_ENTERING_WORLD", CB.ResetTicker)
    else
        Kit.Off(t.events, "UNIT_POWER_FREQUENT")
        Kit.Off(t.events, "UNIT_SPELLCAST_SUCCEEDED")
        Kit.Off(t.events, "UNIT_DISPLAYPOWER")
        Kit.Off(t.events, "PLAYER_ENTERING_WORLD")
    end
    CB.ResetTicker()
end

-----------------------------------------------------------------------------
-- Pet happiness (hunter pets): an icon left of the pet frame and two lines in
-- its tooltip. The default pet frame that showed it may be hidden.
-----------------------------------------------------------------------------
local HAPPY_TEX = "Interface\\PetPaperDollFrame\\UI-PetHappiness"
local HAPPY_COORDS = {
    [1] = { 0.375, 0.5625, 0, 0.359375 },  -- unhappy
    [2] = { 0.1875, 0.375, 0, 0.359375 },  -- content
    [3] = { 0, 0.1875, 0, 0.359375 },      -- happy
}

local function happiness()
    local hasUI, isHunterPet = P.Raw2(HasPetUI)
    if Kit.Bool(hasUI) ~= true or Kit.Bool(isHunterPet) ~= true then return nil end
    local fn = (C_PetInfo and C_PetInfo.GetPetHappiness) or _G.GetPetHappiness
    if type(fn) ~= "function" then return nil end
    local ok, level, damage, loyalty = pcall(fn)
    if not ok then return nil end
    level = Kit.Num(level)
    if not level or not HAPPY_COORDS[level] then return nil end
    return level, Kit.Num(damage), Kit.Num(loyalty)
end

function CB.BuildHappiness(rec)
    local icon = rec.overlay:CreateTexture(nil, "OVERLAY")
    icon:SetSize(16, 16)
    icon:SetPoint("RIGHT", rec.content, "LEFT", -2, 0)   -- (the player frame sits right of the pet frame)
    icon:SetTexture(HAPPY_TEX)
    icon:Hide()
    rec.happyIcon = icon
end

function CB.UpdateHappiness(rec)
    local icon = rec.happyIcon
    if not icon then return end
    local level = not rec.preview and happiness() or nil
    if not level then
        icon:Hide()
        return
    end
    local tc = HAPPY_COORDS[level]
    icon:SetTexCoord(tc[1], tc[2], tc[3], tc[4])
    icon:Show()
end

-- lines for the pet frame's tooltip (game texts; nothing when unknown)
function CB.AddHappinessLines(tip)
    local level, damage = happiness()
    if not level then return false end
    local text = Kit.Str(_G["PET_HAPPINESS" .. level])
    if not text then return false end
    tip:AddLine(text, 1, 0.82, 0)
    local fmt = Kit.Str(_G.PET_DAMAGE_PERCENTAGE)
    if fmt and damage then pcall(function() tip:AddLine(fmt:format(damage), 1, 1, 1) end) end
    return true
end

-----------------------------------------------------------------------------
-- Called from the full paint of a view
-----------------------------------------------------------------------------
function CB.Update(rec)
    if rec.extras then CB.UpdateExtras(rec) end
    if rec.happyIcon then CB.UpdateHappiness(rec) end
end
