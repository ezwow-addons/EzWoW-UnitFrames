--===========================================================================
-- EzWoW - Unit Frames
-- Core/Platform.lua : the one place that reads the game's unit API
--===========================================================================
-- Every read goes through pcall and comes back in a fixed shape:
--   * Bool/Num/Str helpers give a plain value or nil ("unknown"); a secret
--     value is never compared here or anywhere else.
--   * Raw helpers give the value as it is (maybe secret) for the game's own
--     display functions (SetValue, SetText, SetStatusBarColor ...).
-- Engine features (aura containers, colour curves, duration objects) are
-- looked up once.
local _, ns = ...
local Kit = ns.Kit
local type, pcall, select = type, pcall, select

local P = {}
ns.P = P

-- first result as it is (maybe secret); nil on error or a missing function
function P.Raw(fn, ...)
    if type(fn) ~= "function" then return nil end
    local ok, a = pcall(fn, ...)
    if ok then return a end
    return nil
end

function P.Raw2(fn, ...)
    if type(fn) ~= "function" then return nil end
    local ok, a, b = pcall(fn, ...)
    if ok then return a, b end
    return nil
end

function P.Bool(fn, ...) return Kit.Bool(P.Raw(fn, ...)) end
function P.Num(fn, ...) return Kit.Num(P.Raw(fn, ...)) end
function P.Str(fn, ...) return Kit.Str(P.Raw(fn, ...)) end

-- a value that is there: secret counts as there (the test for secret comes first)
function P.Has(v)
    if Kit.IsSecret(v) then return true end
    return v ~= nil
end

-- true / false / nil (unknown, e.g. secret)
function P.Exists(unit)
    if type(unit) ~= "string" then return false end
    return Kit.Bool(P.Raw(UnitExists, unit))
end

-- false only when the game plainly says the unit is not there
function P.Shows(unit)
    return P.Exists(unit) ~= false
end

function P.IsPlayer(unit) return P.Bool(UnitIsPlayer, unit) end
function P.IsDead(unit) return P.Bool(UnitIsDeadOrGhost, unit) == true end
function P.IsGhost(unit) return P.Bool(UnitIsGhost, unit) == true end
function P.CanAttack(unit) return P.Bool(UnitCanAttack, "player", unit) end
function P.InCombatUnit(unit) return P.Bool(UnitAffectingCombat, unit) end

function P.IsOffline(unit)
    if P.IsPlayer(unit) ~= true then return false end
    return P.Bool(UnitIsConnected, unit) == false
end

-- the game's reaction (1 hostile .. 8 exalted), plain only
function P.Reaction(unit)
    local r = P.Num(UnitReaction, unit, "player")
    if r and r >= 1 and r <= 8 then return r end
    return nil
end

function P.GUID(unit)
    return Kit.Str(P.Raw(UnitGUID, unit))
end

-- a pet, guardian or minion of a player (true / false / nil unknown)
function P.IsPlayerControlled(unit) return P.Bool(UnitPlayerControlled, unit) end

-- the game keeps this unit's nameplate for its widgets only (the unit's name
-- is then drawn by the game in the world)
function P.PlateWidgetsOnly(unit)
    return P.Bool(UnitNameplateShowsWidgetsOnly, unit) == true or P.Bool(UnitIsGameObject, unit) == true
end

-- the guild of a player: a plain non-empty string, a secret (it only goes
-- into SetFormattedText), or nil
function P.Guild(unit)
    local guild = P.Raw(GetGuildInfo, unit)
    if Kit.IsSecret(guild) then return guild end
    if type(guild) == "string" and guild ~= "" then return guild end
    return nil
end

-- the lines of the game's tooltip data of a unit (a plain table), or nil
function P.TooltipLines(unit)
    if not (C_TooltipInfo and type(C_TooltipInfo.GetUnit) == "function") then return nil end
    local data = P.Raw(C_TooltipInfo.GetUnit, unit)
    if type(data) ~= "table" or Kit.IsSecret(data) then return nil end
    local lines = data.lines
    if type(lines) ~= "table" or Kit.IsSecret(lines) then return nil end
    return lines
end

-- the class file name, maybe secret (a secret one still goes into the colour API)
function P.ClassToken(unit)
    if type(UnitClass) ~= "function" then return nil end
    local ok, _, classFile = pcall(UnitClass, unit)
    if ok then return classFile end
    return nil
end

local function rgbOf(c) return c.r, c.g, c.b end

-- class colour r, g, b (maybe secret: they only go into Set...Color), or nil
function P.ClassColor(classFile)
    if not P.Has(classFile) then return nil end
    if C_ClassColor and type(C_ClassColor.GetClassColor) == "function" then
        local ok, color = pcall(C_ClassColor.GetClassColor, classFile)
        if ok and color ~= nil and not Kit.IsSecret(color) then
            local okRGB, r, g, b = pcall(rgbOf, color)
            if okRGB and P.Has(r) then return r, g, b end
        end
    end
    local token = Kit.Str(classFile)
    local c = token and type(RAID_CLASS_COLORS) == "table" and RAID_CLASS_COLORS[token]
    if type(c) == "table" then return c.r, c.g, c.b end
    return nil
end

function P.FactionColor(reaction)
    local fc = reaction and type(FACTION_BAR_COLORS) == "table" and FACTION_BAR_COLORS[reaction]
    if type(fc) == "table" then return fc.r, fc.g, fc.b end
    return nil
end

-- 0-100 percent of health / power, maybe secret; nil when the client has no such call
function P.HealthPercent(unit)
    if type(UnitHealthPercent) ~= "function" or not (CurveConstants and CurveConstants.ScaleTo100) then return nil end
    return P.Raw(UnitHealthPercent, unit, true, CurveConstants.ScaleTo100)
end

function P.PowerPercent(unit, powerType)
    if type(UnitPowerPercent) ~= "function" or not (CurveConstants and CurveConstants.ScaleTo100) then return nil end
    return P.Raw(UnitPowerPercent, unit, powerType, true, CurveConstants.ScaleTo100)
end

-- power type: number and token, plain only
function P.PowerType(unit)
    if type(UnitPowerType) ~= "function" then return nil end
    local ok, pType, pToken = pcall(UnitPowerType, unit)
    if not ok then return nil end
    return Kit.Num(pType), Kit.Str(pToken)
end

P.POWER_MANA, P.POWER_RAGE, P.POWER_ENERGY, P.POWER_COMBO = 0, 1, 3, 4
if Enum and Enum.PowerType then
    P.POWER_MANA = Enum.PowerType.Mana or P.POWER_MANA
    P.POWER_RAGE = Enum.PowerType.Rage or P.POWER_RAGE
    P.POWER_ENERGY = Enum.PowerType.Energy or P.POWER_ENERGY
    P.POWER_COMBO = Enum.PowerType.ComboPoints or P.POWER_COMBO
end

-- Cast of a unit in named fields (out is a table kept by the caller).
-- name/texture/times/flag may be secret. Back: true while the unit casts.
function P.ReadCast(unit, out)
    out.name, out.texture, out.startMS, out.endMS, out.notInterruptible, out.channel = nil, nil, nil, nil, nil, false
    if type(UnitCastingInfo) == "function" then
        local ok, name, _, texture, startMS, endMS, _, _, notInterruptible = pcall(UnitCastingInfo, unit)
        if ok and P.Has(name) then
            out.name, out.texture, out.startMS, out.endMS, out.notInterruptible = name, texture, startMS, endMS, notInterruptible
            return true
        end
    end
    if type(UnitChannelInfo) == "function" then
        -- (the first value is the spell's name; the second is a generic "Channeling" on this client)
        local ok, name, _, texture, startMS, endMS, _, notInterruptible = pcall(UnitChannelInfo, unit)
        if ok and P.Has(name) then
            out.name, out.texture, out.startMS, out.endMS, out.notInterruptible = name, texture, startMS, endMS, notInterruptible
            out.channel = true
            return true
        end
    end
    return false
end

-- the duration object of the cast (maybe secret inside); nil when unsupported
function P.CastDuration(unit, channel)
    local fn = channel and _G.UnitChannelDuration or _G.UnitCastingDuration
    return P.Raw(fn, unit)
end

-- The game picks one of two numbers by a (maybe secret) boolean.
function P.Fold(flag, ifTrue, ifFalse)
    local fold = C_CurveUtil and C_CurveUtil.EvaluateColorValueFromBoolean
    if type(fold) ~= "function" then return nil end
    local ok, v = pcall(fold, flag, ifTrue, ifFalse)
    if ok then return v end
    return nil
end

function P.CanFold()
    return C_CurveUtil and type(C_CurveUtil.EvaluateColorValueFromBoolean) == "function" or false
end

-- auras are hidden from addon code now (combat; instances also out of combat)
local restrictedAt
function P.AurasRestricted()
    local now = GetTime and GetTime() or 0
    if restrictedAt == now then return true end
    local secret
    if C_Secrets and type(C_Secrets.ShouldAurasBeSecret) == "function" then
        local ok, v = pcall(C_Secrets.ShouldAurasBeSecret)
        if ok then secret = Kit.Bool(v) end
    end
    if secret == nil and C_UnitAuras and type(C_UnitAuras.GetAuraDataByIndex) == "function" then
        secret = not pcall(C_UnitAuras.GetAuraDataByIndex, "player", 1, "HELPFUL")
    end
    if secret then
        restrictedAt = now   -- (only the restricted answer is kept for this moment)
        return true
    end
    return false
end

function P.InInstance()
    return P.Bool(IsInInstance) == true
end

function P.InGroup()
    return P.Bool(IsInGroup) == true
end

-- Sustained food buffs (not the act of eating) and flask effects in the Forever spell table.
local food = {}
for _, id in ipairs({15852,18125,18141,18191,18192,18193,18194,18222,19705,19706,19708,19709,
    19710,19711,22730,24799,24870,25661,25694,25941,1225778,1225779,1225780,1225782,1248406,
    1248420,1248421,1248422,1248688,1249519,1249520,1249521,1249523,1249907,1249926,1249927,
    1283082,1294007,1302064,1319310}) do food[id] = true end
local flask = {}
for _, id in ipairs({17624,17626,17627,17628,17629,1213886,1213892,1213897,1213901,
    1293740,1293741,1293742,1293743}) do flask[id] = true end
local function auraID(aura) return aura.spellId end
local function auraExpiry(aura) return aura.expirationTime end

-- nil means no live match, 0 means active without a reliable end time.
-- With multiple timed effects, this category stays active until the last one ends.
local function buffEnd(current, aura, now)
    local expiry = P.Num(auraExpiry, aura)
    if not expiry or expiry <= 0 then return 0 end
    if expiry <= now or current == 0 then return current end
    return math.max(current or 0, expiry)
end

-- Return false only after a complete, readable list. A late error keeps any positive evidence.
function P.RaidBuffs(unit)
    local get = C_UnitAuras and C_UnitAuras.GetAuraDataByIndex
    if Kit.InCombat() or type(get) ~= "function" then return nil, nil end
    if C_Secrets and type(C_Secrets.ShouldAurasBeSecret) == "function" then
        if P.Bool(C_Secrets.ShouldAurasBeSecret) ~= false then return nil, nil end
    elseif P.AurasRestricted() then return nil, nil end
    local foodEnd, flaskEnd
    local now, complete = GetTime(), true
    for index = 1, 255 do
        local ok, aura = pcall(get, unit, index, "HELPFUL")
        if not ok or Kit.IsSecret(aura) then break end
        if aura == nil then
            if complete then return foodEnd ~= nil, flaskEnd ~= nil, foodEnd, flaskEnd end
            break
        end
        if type(aura) ~= "table" then break end
        local id = P.Num(auraID, aura)
        if not id or id <= 0 then complete = false
        elseif food[id] then foodEnd = buffEnd(foodEnd, aura, now)
        elseif flask[id] then flaskEnd = buffEnd(flaskEnd, aura, now) end
        if foodEnd == 0 and flaskEnd == 0 then break end
    end
    return foodEnd ~= nil or nil, flaskEnd ~= nil or nil, foodEnd, flaskEnd
end

P.raidEnchantSlots = {
    {1, "readyHead"}, {3, "readyShoulders"}, {15, "readyBack"}, {5, "readyChest"},
    {9, "readyWrists"}, {10, "readyHands"}, {7, "readyLegs"}, {8, "readyFeet"}, {16, "readyMainHand"},
}
function P.RaidEnchants(unit, own)
    if Kit.InCombat() or type(GetInventoryItemLink) ~= "function" then return nil end
    local count, worn, incomplete = 0, 0, false
    local details = {}
    for _, entry in ipairs(P.raidEnchantSlots) do
        local slot = entry[1]
        local ok, link = pcall(GetInventoryItemLink, unit, slot)
        local text = ok and Kit.Str(link)
        local item, enchant
        if text then item, enchant = text:match("item:(%d+):(%d*):") end
        local checked, id, unknown = false, nil, nil
        if type(GetInventoryItemID) == "function" then
            checked, id, unknown = pcall(GetInventoryItemID, unit, slot)
        end
        local readableID = checked and not Kit.IsSecret(id) and not Kit.IsSecret(unknown) and unknown ~= true
        if item and tonumber(item) > 0 and (type(GetInventoryItemID) ~= "function"
            or (readableID and (id == nil or id == tonumber(item)))) then
            worn = worn + 1
            if (tonumber(enchant) or 0) > 0 then
                count = count + 1
            else
                details[slot] = "missing"
            end
        else
            -- nil links can be empty slots or data still loading. Only a known empty
            -- slot is exempt. Never mark an unreadable link as unenchanted.
            if not (ok and not Kit.IsSecret(link) and link == nil and readableID and id == nil
                and (unknown == false or (own and unknown == nil))) then
                details[slot] = "unknown"
                incomplete = true
            end
        end
    end
    if worn == 0 and incomplete then return nil, nil, true, details end
    return count, worn, incomplete, details
end

-- Display name. WoW Forever names have a surname ("드라이브 쓰랄"): the
-- game's display formatter first, else UnitName's two values joined (the
-- second is left out when it is my own realm). A secret name goes to SetText
-- as it is.
local realmName
function P.DisplayName(unit)
    if NameUtil and type(NameUtil.FormatUnitNameForDisplay) == "function" then
        local ok, full = pcall(NameUtil.FormatUnitNameForDisplay, unit)
        if ok then
            if Kit.IsSecret(full) then return full end
            if type(full) == "string" and full ~= "" then return full end
        end
    end
    local first, second = P.Raw2(UnitName, unit)
    if Kit.IsSecret(first) or Kit.IsSecret(second) then return first end
    if type(first) ~= "string" then return nil end
    if type(second) == "string" and second ~= "" then
        if realmName == nil then realmName = Kit.Str(P.Raw(GetRealmName)) or "" end
        if second ~= realmName then return first .. " " .. second end
    end
    return first
end

-- the class of the player (plain; read once it is known)
local playerClass
function P.PlayerClass()
    if not playerClass then
        local token = P.ClassToken("player")
        playerClass = Kit.Str(token)
    end
    return playerClass
end

-- shapeshift form id (cat 1, bear 5, dire bear 8; warrior stances 17-19), plain only
function P.FormID()
    return P.Num(GetShapeshiftFormID)
end

-- stance / form slot (warrior: 1 battle, 2 defensive, 3 berserker), plain only
function P.FormIndex()
    return P.Num(GetShapeshiftForm)
end

-- a spell known to the player (pet = the pet's spell book)
function P.SpellKnown(id, pet)
    local book = C_SpellBook
    local banks = Enum and Enum.SpellBookSpellBank
    local bank = banks and (pet and banks.Pet or banks.Player)
    if type(book) == "table" and bank ~= nil then
        if type(book.IsSpellKnownOrInSpellBook) == "function" and P.Bool(book.IsSpellKnownOrInSpellBook, id, bank) then return true end
        if type(book.IsSpellInSpellBook) == "function" and P.Bool(book.IsSpellInSpellBook, id, bank) then return true end
        if type(book.IsSpellKnown) == "function" and P.Bool(book.IsSpellKnown, id, bank) then return true end
    end
    if pet then return P.Bool(IsSpellKnown, id, true) == true end
    return P.Bool(IsPlayerSpell, id) == true or P.Bool(IsSpellKnown, id) == true
end

-- the off-hand holds a shield (item class 4, subclass 6)
function P.HasShield()
    local id = P.Num(GetInventoryItemID, "player", 17)
    if not id then return false end
    local fn = (C_Item and C_Item.GetItemInfoInstant) or _G.GetItemInfoInstant
    if type(fn) ~= "function" then return false end
    local ok, _, _, _, _, _, classID, subClassID = pcall(fn, id)
    return ok and Kit.Num(classID) == 4 and Kit.Num(subClassID) == 6 or false
end

-- How many values a call gives back (to tell a missing value from a nil one).
function P.Count(...) return select("#", ...) end
