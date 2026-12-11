--===========================================================================
-- EzWoW - Unit Frames
-- Modules/Nameplates.lua : EzWoW-style enemy nameplates (threat colour, cast
--                          bar, my debuffs, target outline), friendly names
--                          (players, pets, NPCs with a kind icon and a guild /
--                          owner / title line), quest mob marks, the game's
--                          nameplate settings
--===========================================================================
-- The game's own nameplate stays (clicks, stacking, positions); only its look
-- is faded out and ours is drawn on top. If a part of it can't be faded, our
-- plates go off for the session (never two plates over each other).
-- Each widget listens to its own nameplate unit only (RegisterUnitEvent).
-- Inside instances the friendly plates are forbidden to addons: never touched.
local _, ns = ...
local Kit, P = ns.Kit, ns.P
local type, pairs, ipairs, pcall, select, setmetatable = type, pairs, ipairs, pcall, select, setmetatable

local NP = {}
ns.Plates = NP

local TEX = "Interface\\Buttons\\WHITE8X8"
local WIDTH, HEIGHT = 120, 10
local NAME_PAD = 24
local PREWARM, PREWARM_INSTANCE = 20, 28

local active = {}       -- nameplate unit token -> enemy widget
local pool = {}         -- free enemy widgets
local friends = {}      -- nameplate unit token -> friendly widget
local friendPool = {}
local all = {}          -- every enemy widget made
NP.active, NP.friends, NP.all = active, friends, all
local blocked, warned = false, false

local function rgba(c) return c[1], c[2], c[3], c[4] or 1 end

local THREAT_DPS = { [1] = { 1.0, 0.85, 0.2 }, [2] = { 1.0, 0.5, 0.1 }, [3] = { 0.95, 0.15, 0.15 } }
local THREAT_TANK_GOOD = { 0.30, 0.75, 1.00 }
local THREAT_TANK_LOSING = { 1.0, 0.6, 0.1 }
local THREAT_TANK_LOST = { 0.95, 0.15, 0.15 }

local ENEMY_EVENTS = {
    "UNIT_HEALTH", "UNIT_MAXHEALTH", "UNIT_NAME_UPDATE", "UNIT_LEVEL", "UNIT_CLASSIFICATION_CHANGED",
    "UNIT_FACTION", "UNIT_THREAT_LIST_UPDATE",
    "UNIT_SPELLCAST_START", "UNIT_SPELLCAST_CHANNEL_START", "UNIT_SPELLCAST_DELAYED",
    "UNIT_SPELLCAST_CHANNEL_UPDATE", "UNIT_SPELLCAST_INTERRUPTIBLE", "UNIT_SPELLCAST_NOT_INTERRUPTIBLE",
    "UNIT_SPELLCAST_STOP", "UNIT_SPELLCAST_CHANNEL_STOP", "UNIT_SPELLCAST_FAILED", "UNIT_SPELLCAST_INTERRUPTED",
}
local FRIEND_EVENTS = { "UNIT_HEALTH", "UNIT_MAXHEALTH", "UNIT_NAME_UPDATE", "UNIT_FACTION" }

local function listen(w, events, unit)
    for _, ev in ipairs(events) do
        if not pcall(w.RegisterUnitEvent, w, ev, unit) then pcall(w.RegisterEvent, w, ev) end
    end
end

local function unlisten(w)
    pcall(w.UnregisterAllEvents, w)
end

-----------------------------------------------------------------------------
-- Enemy widget
-----------------------------------------------------------------------------
local onEnemyEvent, updateDebuffs

local function createWidget()
    local w = CreateFrame("Frame", nil, UIParent)
    w:SetSize(WIDTH, HEIGHT)
    w.isPlate = true
    w.health = CreateFrame("StatusBar", nil, w, "BackdropTemplate")
    w.health:SetAllPoints(w)
    w.health:SetStatusBarTexture(TEX)
    ns.UIKit:ApplyBackdrop(w.health, 1, 0)
    w.health:SetBackdropColor(rgba(ns.Style.barBg))
    w.health:SetBackdropBorderColor(0, 0, 0, 1)

    w.glow = CreateFrame("Frame", nil, w, "BackdropTemplate")
    w.glow:SetPoint("TOPLEFT", w, "TOPLEFT", -2, 2)
    w.glow:SetPoint("BOTTOMRIGHT", w, "BOTTOMRIGHT", 2, -2)
    w.glow:SetBackdrop({ edgeFile = TEX, edgeSize = 1 })
    w.glow:SetBackdropBorderColor(rgba(ns.Style.accent))
    w.glow:Hide()

    w.name = w:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    -- (a little wider than the bar: room for the rank mark after the name and
    -- the blank of the same width before it, which keep the name centred)
    w.name:SetPoint("BOTTOMLEFT", w, "TOPLEFT", -NAME_PAD, 3)
    w.name:SetPoint("BOTTOMRIGHT", w, "TOPRIGHT", NAME_PAD, 3)
    w.name:SetJustifyH("CENTER")
    w.name:SetWordWrap(false)
    w.level = w:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    w.level:SetPoint("RIGHT", w, "LEFT", -3, 0)
    w.pct = w.health:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    w.pct:SetPoint("CENTER", w.health, "CENTER", 0, 0)
    for _, fs in ipairs({ w.name, w.level, w.pct }) do
        local path, size = fs:GetFont()
        size = Kit.Num(size) or 10
        if path then fs:SetFont(path, fs == w.pct and math.max(8, size - 2) or size, "OUTLINE") end
        fs:SetShadowOffset(0, 0)
        if fs == w.name then w.markSize = math.floor(size + 1.5) end
    end

    -- the raid mark right of the bar: the debuff row above the name would cover it
    w.raidIcon = w:CreateTexture(nil, "OVERLAY")
    w.raidIcon:SetTexture("Interface\\TargetingFrame\\UI-RaidTargetingIcons")
    w.raidIcon:SetSize(22, 22)
    w.raidIcon:SetPoint("LEFT", w, "RIGHT", 4, 0)
    w.raidIcon:Hide()

    ns.Castbar.Create(w, w, false, 9)
    w.castbar:ClearAllPoints()
    w.castbar:SetPoint("TOPLEFT", w, "BOTTOMLEFT", 11, -3)
    w.castbar:SetPoint("TOPRIGHT", w, "BOTTOMRIGHT", 0, -3)
    w:SetScript("OnEvent", onEnemyEvent)
    w:Hide()
    all[#all + 1] = w
    return w
end

-- my debuffs through an engine container. Tried also in combat: plates that
-- come in a fight need one too; a refusal is tried again when combat ends.
local function ensureContainer(w)
    if w.auraContainer or w.noContainer then return end
    local c = ns.Auras.CreatePlateRow(w)
    if c then
        w.auraContainer = c
        w.needContainer = nil
    elseif Kit.InCombat() then
        w.needContainer = true
    else
        w.noContainer = true
    end
end

local function prewarm()
    if Kit.InCombat() or not ns.db or not ns.db.nameplates or blocked then return end
    local want = P.InInstance() and PREWARM_INSTANCE or PREWARM
    -- containers refused in combat: made now, and bound to their plate
    for _, w in ipairs(all) do
        local waited = w.needContainer
        w.needContainer = nil
        ensureContainer(w)
        if waited and w.unit and w.auraContainer and active[w.unit] == w then
            ns.Auras.BindPlate(w.auraContainer, w.unit)
            updateDebuffs(w)
        end
    end
    for _ = #all + 1, want do
        local w = createWidget()
        ensureContainer(w)
        pool[#pool + 1] = w
    end
end
NP.Prewarm = prewarm

-----------------------------------------------------------------------------
-- Painting an enemy widget
-----------------------------------------------------------------------------
local function reactionColor(unit)
    if P.Bool(UnitIsTapDenied, unit) == true then
        local t = ns.Style.tapped
        return t[1], t[2], t[3]
    end
    if P.IsPlayer(unit) == true and ns.db.classColor then
        local r, g, b = P.ClassColor(P.ClassToken(unit))
        if P.Has(r) then return r, g, b end
    end
    local r, g, b = P.FactionColor(P.Reaction(unit))
    if r then return r, g, b end
    return 0.9, 0.2, 0.2
end

-- a colour, or nil (+ true when the threat status is secret)
local function threatColor(unit)
    if not ns.db.plateThreat then return nil end
    if P.InCombatUnit(unit) ~= true then return nil end
    local status = P.Raw(UnitThreatSituation, "player", unit)
    if Kit.IsSecret(status) then return nil, true end
    status = Kit.Num(status)
    if ns.db.plateTankMode then
        if status == 3 then return THREAT_TANK_GOOD end
        if status == 2 then return THREAT_TANK_LOSING end
        if P.InGroup() then return THREAT_TANK_LOST end
        return nil
    end
    return status and THREAT_DPS[status] or nil
end

-- secret threat: the game says (secretly) whether I am tanking the unit and
-- picks between two colours itself
local function secretThreatColor(w, r0, g0, b0)
    if not P.CanFold() or type(UnitDetailedThreatSituation) ~= "function" then return false end
    local isTanking = P.Raw(UnitDetailedThreatSituation, "player", w.unit)
    if not P.Has(isTanking) then return false end
    local on, off
    if ns.db.plateTankMode then
        on = THREAT_TANK_GOOD
        off = P.InGroup() and THREAT_TANK_LOST or nil
    else
        on = THREAT_DPS[3]
    end
    local oR, oG, oB = r0, g0, b0
    if off then oR, oG, oB = off[1], off[2], off[3] end
    local r, g, b = P.Fold(isTanking, on[1], oR), P.Fold(isTanking, on[2], oG), P.Fold(isTanking, on[3], oB)
    if not P.Has(r) then return false end
    return pcall(w.health.SetStatusBarColor, w.health, r, g, b)
end

local function updateColor(w)
    local c, secret = threatColor(w.unit)
    if c then
        w.health:SetStatusBarColor(c[1], c[2], c[3])
        return
    end
    local r, g, b = reactionColor(w.unit)
    if secret and Kit.Num(r) and secretThreatColor(w, r, g, b) then return end
    pcall(w.health.SetStatusBarColor, w.health, r, g, b)
end

local function updateHealth(w)
    local unit = w.unit
    local pct = P.HealthPercent(unit)
    if not ns.FillBarFromPercent(w.health, pct) then
        local hp, maxhp = P.Raw(UnitHealth, unit), P.Raw(UnitHealthMax, unit)
        if not Kit.IsSecret(maxhp) and (Kit.Num(maxhp) or 0) <= 0 then maxhp = 1 end
        w.health.ezTop = nil
        pcall(w.health.SetMinMaxValues, w.health, 0, maxhp)
        if not pcall(w.health.SetValue, w.health, hp) then w.health:SetValue(0) end
    end
    local hp, maxhp = Kit.Num(P.Raw(UnitHealth, unit)), Kit.Num(P.Raw(UnitHealthMax, unit))
    if hp and maxhp and maxhp > 0 then
        local p = math.floor(hp / maxhp * 100 + 0.5)
        if p < 100 then w.pct:SetFormattedText("%.0f%%", p) else w.pct:SetText("") end
    elseif P.Has(pct) then
        if not pcall(w.pct.SetFormattedText, w.pct, "%.0f%%", pct) then w.pct:SetText("") end
    else
        w.pct:SetText("")
    end
end

-- Monster rank: a mark after the name (a blank of the same width before it
-- keeps the name centred where it was) and the bar's border in the rank's
-- colour; the border is drawn again only when the rank changes.
local function updateRank(w)
    local kind = ns.db.plateClassification and ns.RankOf(w.unit) or nil
    if kind ~= w.rankKind then
        w.rankKind = kind
        local look = kind and ns.RANK_LOOK[kind]
        local c = look and ns.Style[look.band]
        if c then
            w.health:SetBackdropBorderColor(c[1], c[2], c[3], 1)
        else
            w.health:SetBackdropBorderColor(0, 0, 0, 1)
        end
    end
    return kind
end

local function updateName(w)
    local unit = w.unit
    local rank = updateRank(w)
    local name = P.DisplayName(unit)
    local ok
    if rank and P.Has(name) then
        ok = pcall(w.name.SetFormattedText, w.name, "%s %s %s",
            ns.RankMarkup(rank, w.markSize, true), name, ns.RankMarkup(rank, w.markSize))
    else
        ok = pcall(w.name.SetText, w.name, name)
    end
    if not ok then w.name:SetText("") end
    local text, r, g, b = ns.LevelLook(unit, false, rank ~= nil)
    if text then
        w.level:SetText(text)
        w.level:SetTextColor(r, g, b)
    else
        w.level:SetText("")
    end
end

updateDebuffs = function(w)
    if w.debuffHolder then ns.Auras.SetVisible(w.debuffHolder, ns.db.plateDebuffs and true or false) end
end

local function updateTarget(w)
    local isTarget = P.Bool(UnitIsUnit, w.unit, "target") == true
    w.glow:SetShown(isTarget)
    if ns.db.plateFadeOthers and P.Exists("target") == true and not isTarget then
        w:SetAlpha(0.6)
    else
        w:SetAlpha(1)
    end
end

local function updateAll(w)
    updateName(w)
    updateColor(w)
    updateHealth(w)
    updateDebuffs(w)
    ns.SetRaidIcon(w.raidIcon, w.unit)
    updateTarget(w)
    ns.Castbar.Update(w)
end

-----------------------------------------------------------------------------
-- Quest mob marks: a small quest icon above enemies that are an objective of
-- one of my quests (kill or loot). It sits on the nameplate frame itself, so
-- it also shows on the game's own plate.
-----------------------------------------------------------------------------
local QUEST_SIZE = 18
local QUEST_CACHE_TIME = 5
local QUEST_TEXTURE = "Interface\\GossipFrame\\AvailableQuestIcon"
local questCache, questCacheSize = {}, 0   -- unit GUID (or token) -> { time, isQuest }
local markers = setmetatable({}, { __mode = "k" })   -- nameplate frame -> our texture on it
local markerPlates = {}                    -- nameplate unit token -> nameplate frame
local questAtlas

-- "3/8" -> true (open) / false (done); nil when there is no progress in it
local function progressOpen(text)
    local have, need = text:match("(%d+)%s*/%s*(%d+)")
    if have then return tonumber(have) < tonumber(need) end
    local pct = text:match("(%d+)%%")
    if pct then return tonumber(pct) < 100 end
    return nil
end

-- true / false, or nil when the tooltip can't be read now
local function scanQuestLines(unit)
    if not (C_TooltipInfo and type(C_TooltipInfo.GetUnit) == "function") then return nil end
    local data = P.Raw(C_TooltipInfo.GetUnit, unit)
    if type(data) ~= "table" or Kit.IsSecret(data) then return nil end
    local lines = data.lines
    if type(lines) ~= "table" or Kit.IsSecret(lines) then return nil end
    local types = Enum and Enum.TooltipDataLineType
    local OBJECTIVE, TITLE = types and types.QuestObjective, types and types.QuestTitle
    local found, mine = false, true
    if OBJECTIVE then
        for _, line in ipairs(lines) do
            local lineType = type(line) == "table" and Kit.Num(line.type) or nil
            if lineType and lineType == TITLE then
                -- a quest of a group member, not mine: its objectives don't count
                local qid = Kit.Num(line.id)
                mine = true
                if qid and C_QuestLog and type(C_QuestLog.IsOnQuest) == "function" then
                    mine = P.Bool(C_QuestLog.IsOnQuest, qid) ~= false
                end
            elseif lineType and lineType == OBJECTIVE and mine then
                found = true
                local done = Kit.Bool(line.completed)
                if done == false then return true end
                if done == nil then
                    local text = Kit.Str(line.leftText)
                    if text and progressOpen(text) ~= false then return true end
                end
            end
        end
    end
    if found then return false end
    -- no typed lines: an open "x/y" line below the unit's name
    for i = 2, #lines do
        local line = lines[i]
        local text = type(line) == "table" and Kit.Str(line.leftText)
        if text and progressOpen(text) == true then return true end
    end
    return false
end

local function isQuestUnit(unit)
    local key = P.GUID(unit) or unit
    local now = GetTime()
    local cached = questCache[key]
    if cached and now - cached.time < QUEST_CACHE_TIME then return cached.isQuest end
    local result = scanQuestLines(unit)
    if result == nil then return false end   -- (not kept: tried again next time)
    if questCacheSize > 300 then
        questCache, questCacheSize = {}, 0
    end
    if not cached then
        cached = {}
        questCache[key] = cached
        questCacheSize = questCacheSize + 1
    end
    cached.time, cached.isQuest = now, result
    return result
end

local function markerFor(plate)
    local tex = markers[plate]
    if tex then return tex end
    local ok
    ok, tex = pcall(plate.CreateTexture, plate, nil, "OVERLAY", nil, 7)
    if not ok or not tex then return nil end
    tex:SetSize(QUEST_SIZE, QUEST_SIZE)
    if questAtlas == nil then
        questAtlas = false
        if C_Texture and type(C_Texture.GetAtlasInfo) == "function" and P.Raw(C_Texture.GetAtlasInfo, "QuestNormal") then
            questAtlas = "QuestNormal"
        end
    end
    if not (questAtlas and tex.SetAtlas and pcall(tex.SetAtlas, tex, questAtlas)) then tex:SetTexture(QUEST_TEXTURE) end
    tex:Hide()
    markers[plate] = tex
    return tex
end

-- left of our name when the engine debuff row is above it (its size can't be
-- read), else above the name; above the game plate's name with the game's look
local function placeMarker(tex, plate, unit)
    tex:ClearAllPoints()
    local w = active[unit]
    if w and w.plate == plate and w:IsShown() then
        if w.auraContainer and ns.db.plateDebuffs then
            tex:SetPoint("BOTTOMRIGHT", w, "TOPLEFT", -2, 1)
        else
            tex:SetPoint("BOTTOM", w.name, "TOP", 0, 2)
        end
        return
    end
    local uf = plate.UnitFrame
    local anchor = type(uf) == "table" and (uf.name or uf.healthBar) or nil
    if not (anchor and pcall(tex.SetPoint, tex, "BOTTOM", anchor, "TOP", 0, 2)) then
        tex:SetPoint("BOTTOM", plate, "TOP", 0, 0)
    end
end

local function hideQuestMarker(unit)
    local plate = markerPlates[unit]
    markerPlates[unit] = nil
    if plate and markers[plate] then markers[plate]:Hide() end
end

local function plateOf(unit)
    if not (C_NamePlate and type(C_NamePlate.GetNamePlateForUnit) == "function") then return nil end
    local plate = P.Raw(C_NamePlate.GetNamePlateForUnit, unit)
    if type(plate) ~= "table" then return nil end
    if plate.IsForbidden then
        local ok, forbidden = pcall(plate.IsForbidden, plate)
        if not ok or Kit.Bool(forbidden) ~= false then return nil end
    end
    return plate
end

local function updateQuestMarker(unit)
    if type(unit) ~= "string" then return end
    local plate = plateOf(unit)
    if markerPlates[unit] ~= plate then hideQuestMarker(unit) end
    if not plate then return end
    markerPlates[unit] = plate
    local show = ns.db.plateQuest and P.CanAttack(unit) == true and not P.IsDead(unit) and isQuestUnit(unit)
    local tex = markers[plate]
    if not show then
        if tex then tex:Hide() end
        return
    end
    tex = tex or markerFor(plate)
    if not tex then return end
    placeMarker(tex, plate, unit)
    tex:Show()
end

local function repositionQuestMarker(unit)
    local plate = markerPlates[unit]
    local tex = plate and markers[plate]
    if tex and tex:IsShown() then placeMarker(tex, plate, unit) end
end

-- every visible plate (a few per frame: the tooltip reads are not free)
local function questRefreshJob()
    for i = 1, 40 do
        local unit = "nameplate" .. i
        if markerPlates[unit] or active[unit] or plateOf(unit) then updateQuestMarker(unit) end
        Kit.Pause()
    end
end

-- quest log events come in bursts: one refresh shortly after the first
local questRefreshPending = false
local function questRefresh()
    questRefreshPending = false
    questCache, questCacheSize = {}, 0
    if not Kit.JobBusy("EzWoWUF.quests") then Kit.Job("EzWoWUF.quests", questRefreshJob, { budget = 2, combatBudget = 1 }) end
    if NP.RefreshNpcIcons then NP.RefreshNpcIcons() end
end
local function scheduleQuestRefresh()
    if questRefreshPending then return end
    questRefreshPending = true
    C_Timer.After(0.5, questRefresh)
end

-----------------------------------------------------------------------------
-- Friendly plates (outside instances): "name" = a class / reaction coloured
-- name; "bar" = the name over a thin health bar. Players, their pets and
-- guardians, totems, and NPCs (pets and NPCs can be turned off). Under the name a
-- small line: a player's guild, a pet's owner, an NPC's title. Left of the
-- name a small icon tells the kind: the class, a paw, the NPC's service (the
-- game's own interaction icon) or a plain NPC mark. Group members get a
-- larger name and a group mark. A plate the game keeps for its widgets only
-- (it draws that unit's name in the world itself) stays the game's.
-- Our widget never takes the mouse: clicks reach the game's plate.
-----------------------------------------------------------------------------
local FRIEND_W, FRIEND_BAR_H = 90, 5
local PET_ATLAS, NPC_ATLAS = "paw-icon", "nameplates-icon-orb-green"
local TOTEM_CREATURE_TYPE = 11
local CLASS_TEXTURE = "Interface\\GLUES\\CHARACTERCREATE\\UI-CHARACTERCREATE-CLASSES"
local onFriendEvent

-- atlas names the client has (asked once per name)
local atlasKnown = {}
local function hasAtlas(name)
    local known = atlasKnown[name]
    if known == nil then
        known = C_Texture and type(C_Texture.GetAtlasInfo) == "function"
            and type(P.Raw(C_Texture.GetAtlasInfo, name)) == "table" or false
        atlasKnown[name] = known
    end
    return known
end

local function setAtlas(tex, name)
    return hasAtlas(name) and pcall(tex.SetAtlas, tex, name) or false
end

local classAtlas = {}   -- class file name -> the atlas of its icon
local function setClassIcon(tex, unit)
    local token = Kit.Str(P.ClassToken(unit))
    if not token or token == "" then return false end
    local atlas = classAtlas[token]
    if not atlas then
        atlas = "classicon-" .. token:lower()
        classAtlas[token] = atlas
    end
    if setAtlas(tex, atlas) then return true end
    local c = type(CLASS_ICON_TCOORDS) == "table" and CLASS_ICON_TCOORDS[token]
    if type(c) ~= "table" then return false end
    tex:SetTexture(CLASS_TEXTURE)
    tex:SetTexCoord(c[1], c[2], c[3], c[4])
    return true
end

-- the NPC's service as the game shows it for the cursor (vendor, flight
-- master, trainer, innkeeper, quest, talk ...), else a plain NPC mark
local function setNpcIcon(tex, unit)
    if type(SetUnitCursorTexture) == "function" then
        local ok, has = pcall(SetUnitCursorTexture, tex, unit, nil, true, true)
        if ok and Kit.Bool(has) == true then return true end
    end
    return setAtlas(tex, NPC_ATLAS)
end

local function friendKind(unit)
    if P.IsPlayer(unit) == true then return "player" end
    if P.IsPlayerControlled(unit) == true then return "pet" end
    local _, creatureType = P.Raw2(UnitCreatureType, unit)
    if Kit.Num(creatureType) == TOTEM_CREATURE_TYPE then return "pet" end
    return "npc"
end

-- The line under a pet's or an NPC's name: the owner line of the game's
-- tooltip data, else its second line when that is no level line. Found
-- texts are kept per unit (they don't change); a missing one is asked again
-- when the unit's name data comes (UNIT_NAME_UPDATE).
local subCache, subCacheSize = {}, 0   -- unit GUID -> text

local function unbracket(text)
    if not text then return nil end
    text = text:match("^<(.*)>$") or text
    if text == "" then return nil end
    return text
end

local function titleLine(text, name)
    if not text or text == name or text:find("%d") then return nil end   -- "레벨 60" / "Level 60"
    local level = type(LEVEL) == "string" and LEVEL ~= "" and LEVEL or nil
    if level and text:find(level, 1, true) then return nil end              -- "Level ??"
    return unbracket(text)
end

local function readSub(unit)
    local lines = P.TooltipLines(unit)
    if not lines then return nil end
    local name = type(lines[1]) == "table" and Kit.Str(lines[1].leftText) or nil
    local types = Enum and Enum.TooltipDataLineType
    local owner = types and Kit.Num(types.UnitOwner)
    if owner then
        for i = 2, math.min(#lines, 4) do
            local line = lines[i]
            if type(line) == "table" and Kit.Num(line.type) == owner then return unbracket(Kit.Str(line.leftText)) end
        end
    end
    local line = lines[2]
    return titleLine(type(line) == "table" and Kit.Str(line.leftText) or nil, name)
end

local function subText(w)
    local guid = P.GUID(w.unit)
    local text = guid and subCache[guid]
    if text then return text end
    text = readSub(w.unit)
    if text and guid then
        if subCacheSize >= 300 then subCache, subCacheSize = {}, 0 end
        subCache[guid] = text
        subCacheSize = subCacheSize + 1
    end
    return text
end

local function createFriendWidget()
    local w = CreateFrame("Frame", nil, UIParent)
    w:SetSize(FRIEND_W, 14)
    w.isFriend = true
    -- (no width: the name sizes to its text and the icon sits right of it)
    w.name = w:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    w.name:SetJustifyH("CENTER")
    w.name:SetWordWrap(false)
    w.name:SetShadowOffset(0, 0)
    local path, size = w.name:GetFont()
    w.fontPath, w.fontSize = path, Kit.Num(size) or 10
    -- guild / owner / title
    w.sub = w:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    w.sub:SetJustifyH("CENTER")
    w.sub:SetWordWrap(false)
    w.sub:SetShadowOffset(0, 0)
    w.sub:SetTextColor(rgba(ns.Style.textMuted))
    w.sub:Hide()
    -- the kind: class, pet, NPC service
    w.icon = w:CreateTexture(nil, "OVERLAY")
    w.icon:SetSize(13, 13)
    w.icon:Hide()
    w.groupIcon = w:CreateTexture(nil, "OVERLAY")
    w.groupIcon:SetSize(16, 16)
    w.groupIcon:Hide()
    -- a group member's role (tank / healer / damage), left of the group mark
    w.roleIcon = w:CreateTexture(nil, "OVERLAY")
    w.roleIcon:SetSize(16, 16)
    w.roleIcon:Hide()
    w.health = CreateFrame("StatusBar", nil, w, "BackdropTemplate")
    w.health:SetStatusBarTexture(TEX)
    w.health:SetSize(FRIEND_W, FRIEND_BAR_H)
    w.health:SetPoint("CENTER", w, "CENTER", 0, -4)
    ns.UIKit:ApplyBackdrop(w.health, 1, 0)
    w.health:SetBackdropColor(rgba(ns.Style.barBg))
    w.health:SetBackdropBorderColor(0, 0, 0, 1)
    -- raid mark above the name (the game plate that showed it is faded)
    w.raidIcon = w:CreateTexture(nil, "OVERLAY")
    w.raidIcon:SetTexture("Interface\\TargetingFrame\\UI-RaidTargetingIcons")
    w.raidIcon:SetSize(24, 24)
    w.raidIcon:SetPoint("BOTTOM", w.name, "TOP", 0, 2)
    w.raidIcon:Hide()
    w:SetScript("OnEvent", onFriendEvent)
    w:Hide()
    return w
end

local function friendColor(unit)
    if P.IsPlayer(unit) == true then
        local r, g, b = P.ClassColor(P.ClassToken(unit))
        if P.Has(r) then return r, g, b end
        return 1, 1, 1
    end
    local r, g, b = P.FactionColor(P.Reaction(unit))
    if r then return r, g, b end
    return 0.3, 0.9, 0.3
end

local GROUP_ATLAS = "socialqueuing-icon-group"
local GROUP_TEXTURE = "Interface\\FriendsFrame\\UI-Toast-ChatInviteIcon"
local LEADER_TEXTURE = "Interface\\GroupFrame\\UI-Group-LeaderIcon"

local function inGroupUnit(unit)
    return P.Bool(UnitInParty, unit) == true or Kit.Num(P.Raw(UnitInRaid, unit)) ~= nil
end

local function updateGroupIcon(w)
    local icon = w.groupIcon
    if not inGroupUnit(w.unit) or P.Bool(UnitIsUnit, w.unit, "player") == true then
        icon:Hide()
        w.roleIcon:Hide()
        return
    end
    if P.Bool(UnitIsGroupLeader, w.unit) == true then
        icon:SetTexture(LEADER_TEXTURE)
    elseif not (icon.SetAtlas and pcall(icon.SetAtlas, icon, GROUP_ATLAS)) then
        icon:SetTexture(GROUP_TEXTURE)
    end
    -- left of the kind icon, else of the name (both follow the name's width)
    icon:ClearAllPoints()
    icon:SetPoint("RIGHT", w.icon:IsShown() and w.icon or w.name, "LEFT", -2, 0)
    icon:Show()
    -- the member's role left of it, as on the party frames (the game's, else found from talents / class / its own
    -- EzWoW; 2026-12-04 user: "파티 역활이랑도 표시 해주라니깐")
    local role = ns.RoleOf and ns.RoleOf(w.unit)
    if role and ns.PaintRole then
        ns.PaintRole(w.roleIcon, role)
        w.roleIcon:ClearAllPoints()
        w.roleIcon:SetPoint("RIGHT", icon, "LEFT", -1, 0)
    else
        w.roleIcon:Hide()
    end
end

local function updateFriendIcon(w)
    local icon = w.icon
    local shown = false
    if ns.db.plateFriendlyIcons then
        icon:SetTexCoord(0, 1, 0, 1)
        if w.kind == "player" then
            shown = setClassIcon(icon, w.unit)
        elseif w.kind == "pet" then
            shown = setAtlas(icon, PET_ATLAS)
        else
            shown = setNpcIcon(icon, w.unit)
        end
    end
    icon:SetShown(shown and true or false)
end

local function layoutFriend(w)
    -- party and raid members get clearly bigger names than other friendly players
    local size = w.fontSize + (inGroupUnit(w.unit) and 5 or 0)
    if w.fontPath then
        w.name:SetFont(w.fontPath, size, "OUTLINE")
        w.sub:SetFont(w.fontPath, math.max(8, w.fontSize - 1), "OUTLINE")
    end
    local iconSize = size + 3
    w.icon:SetSize(iconSize, iconSize)
    -- the icon and the name centred together over the unit
    local shift = w.icon:IsShown() and (iconSize + 2) / 2 or 0
    w.name:ClearAllPoints()
    w.sub:ClearAllPoints()
    if ns.db.friendlyPlates == "bar" then
        w.health:Show()
        w.name:SetPoint("BOTTOM", w.health, "TOP", shift, 2)
        w.sub:SetPoint("TOP", w.health, "BOTTOM", 0, -2)
    else
        w.health:Hide()
        w.name:SetPoint("CENTER", w, "CENTER", shift, 0)
        w.sub:SetPoint("TOP", w, "CENTER", 0, -(size / 2) - 1)
    end
    w.icon:ClearAllPoints()
    w.icon:SetPoint("RIGHT", w.name, "LEFT", -2, 0)
    updateGroupIcon(w)
end

-- "<guild>" for players (option), "<owner>" for pets, "<title>" for NPCs (a
-- secret guild goes into the format as it is). The line sits below the name,
-- so the name stays in place when it comes or goes.
local function updateFriendSub(w)
    local sub = w.sub
    local value
    if w.kind == "player" then
        if ns.db.plateFriendlyGuild then value = P.Guild(w.unit) end
    else
        value = subText(w)
    end
    local shown = P.Has(value) and pcall(sub.SetFormattedText, sub, "<%s>", value) or false
    if not shown then sub:SetText("") end
    sub:SetShown(shown)
end

-- A far player's guild may come after the plate. Besides UNIT_NAME_UPDATE a
-- few looks shortly after (one shared timer while someone waits).
local guildWait = {}   -- nameplate unit -> looks left
local guildTimer = false
local function guildLook()
    guildTimer = false
    local more = false
    for unit, left in pairs(guildWait) do
        local w = friends[unit]
        if not w or w.kind ~= "player" or not ns.db.plateFriendlyGuild or w.sub:IsShown() then
            guildWait[unit] = nil
        else
            updateFriendSub(w)
            if w.sub:IsShown() or left <= 1 then
                guildWait[unit] = nil
            else
                guildWait[unit] = left - 1
                more = true
            end
        end
    end
    if more then
        guildTimer = true
        C_Timer.After(1, guildLook)
    end
end

local function waitForGuild(w)
    if w.kind ~= "player" or not ns.db.plateFriendlyGuild or w.sub:IsShown() then return end
    guildWait[w.unit] = 3
    if not guildTimer then
        guildTimer = true
        C_Timer.After(1, guildLook)
    end
end

local function updateFriendName(w)
    if not pcall(w.name.SetText, w.name, P.DisplayName(w.unit)) then w.name:SetText("") end
    local r, g, b = friendColor(w.unit)
    pcall(w.name.SetTextColor, w.name, r, g, b)
    pcall(w.health.SetStatusBarColor, w.health, r, g, b)
    updateFriendSub(w)
end

-- icon, layout, name and line under it (the name data may come later)
local function refreshFriendLook(w)
    updateFriendIcon(w)
    layoutFriend(w)
    updateFriendName(w)
end

local function updateFriendHealth(w)
    if ns.db.friendlyPlates ~= "bar" then return end
    local unit = w.unit
    if not ns.FillBarFromPercent(w.health, P.HealthPercent(unit)) then
        local hp, maxhp = P.Raw(UnitHealth, unit), P.Raw(UnitHealthMax, unit)
        if not Kit.IsSecret(maxhp) and (Kit.Num(maxhp) or 0) <= 0 then maxhp = 1 end
        w.health.ezTop = nil
        pcall(w.health.SetMinMaxValues, w.health, 0, maxhp)
        if not pcall(w.health.SetValue, w.health, hp) then w.health:SetValue(0) end
    end
end

local function updateFriend(w)
    refreshFriendLook(w)
    updateFriendHealth(w)
    ns.SetRaidIcon(w.raidIcon, w.unit)
end

-----------------------------------------------------------------------------
-- The game's nameplate settings (out of combat; Kit.CVar keeps the player's
-- own values in db.cvars and gives them back only while ours still stand)
-----------------------------------------------------------------------------
-- overlap: the client's stacking setting (older clients: nameplateMotion)
function NP.OverlapCVar()
    if Kit.CVar.Get("nameplateMotion") ~= nil then return "nameplateMotion", "0" end
    if Kit.CVar.Get("nameplateStackingTypes") ~= nil then return "nameplateStackingTypes", "0" end
    return nil
end

function NP.OnlyNamesCVar()
    if Kit.CVar.Get("nameplateShowOnlyNames") ~= nil then return "nameplateShowOnlyNames" end
    if Kit.CVar.Get("nameplateShowOnlyNameForFriendlyPlayerUnits") ~= nil then return "nameplateShowOnlyNameForFriendlyPlayerUnits" end
    return nil
end

-- the first of these settings the client has
local function knownCVar(...)
    for i = 1, select("#", ...) do
        local name = select(i, ...)
        if Kit.CVar.Get(name) ~= nil then return name end
    end
    return nil
end

-- friendly player plates (older clients: one switch for every friendly plate)
function NP.FriendsCVar()
    return knownCVar("nameplateShowFriendlyPlayers", "nameplateShowFriends")
end

-- the plates of friendly NPCs, and of players' minions / pets / guardians / totems
local NPC_PLATE_CVARS = { "nameplateShowFriendlyNpcs" }
local PET_PLATE_CVARS = {
    { "nameplateShowFriendlyPlayerMinions", "nameplateShowFriendlyMinions" },
    { "nameplateShowFriendlyPlayerPets", "nameplateShowFriendlyPets" },
    { "nameplateShowFriendlyPlayerGuardians", "nameplateShowFriendlyGuardians" },
    { "nameplateShowFriendlyPlayerTotems", "nameplateShowFriendlyTotems" },
}
-- The game's own names over units in the world. The game draws one only for
-- a unit without a (full) nameplate: too far for a plate, or a kind without
-- plates. Ours replace them for the kinds we show, so a name never shows in
-- two looks. In dungeons and raids, the game's floating companion names can be
-- shown even when their health-bar plates are disabled.
NP.PLAYER_NAME_CVARS = { "UnitNameFriendlyPlayerName" }
NP.PET_NAME_CVARS = { "UnitNameFriendlyPetName", "UnitNameFriendlyGuardianName", "UnitNameFriendlyMinionName", "UnitNameFriendlyTotemName" }
NP.NPC_NAME_CVARS = { "UnitNameFriendlySpecialNPCName", "UnitNameInteractiveNPC" }
-- the client may show player plates less far than the others
local PLAYER_DISTANCE_CVAR, DISTANCE_CVAR = "nameplatePlayerMaxDistance", "nameplateMaxDistance"

-- settings that decide which friendly plates exist (lower case, as CVAR_UPDATE may give them)
local PLATE_KIND_CVARS = { nameplateshowfriendlyplayers = true, nameplateshowfriends = true, nameplateshowfriendlynpcs = true }
for _, pair in ipairs(PET_PLATE_CVARS) do
    for _, name in ipairs(pair) do PLATE_KIND_CVARS[name:lower()] = true end
end
NP.PLATE_KIND_CVARS = PLATE_KIND_CVARS

local function manage(store, name, want, value)
    if not name then return end
    if want then
        Kit.CVar.Set(store, name, value)
    elseif type(store[name]) == "table" then
        Kit.CVar.Restore(store, name)
    end
end

local function manageAll(store, names, want, value)
    for _, name in ipairs(names) do manage(store, name, want, value) end
end

-- a friendly plate kind: shown (our names sit on it), hidden (inside
-- instances, when asked) or the player's own value
local function plateKind(store, name, show, hide)
    if not name then return end
    if show then
        Kit.CVar.Set(store, name, "1")
    elseif hide then
        Kit.CVar.Set(store, name, "0")
    elseif type(store[name]) == "table" then
        Kit.CVar.Restore(store, name)
    end
end

local function playerDistance(store, want)
    if want then
        local all = Kit.CVar.Get(DISTANCE_CVAR)
        local mine, allN = tonumber(Kit.CVar.Get(PLAYER_DISTANCE_CVAR) or ""), tonumber(all or "")
        if mine and allN and mine < allN then Kit.CVar.Set(store, PLAYER_DISTANCE_CVAR, all) end
    elseif type(store[PLAYER_DISTANCE_CVAR]) == "table" then
        Kit.CVar.Restore(store, PLAYER_DISTANCE_CVAR)
    end
end

local function inDungeonOrRaid()
    local inside, kind = P.Raw2(IsInInstance)
    if Kit.Bool(inside) ~= true then return false end
    kind = Kit.Str(kind)
    return kind == "party" or kind == "raid"
end

function NP.ApplyCVars()
    local db = ns.db
    if not db then return end
    if Kit.InCombat() then
        Kit.AfterCombat("EzWoWUF.friendlyCVars", NP.ApplyCVars)
        return
    end
    local store = db.cvars
    local mode = db.friendlyPlates
    local on = mode == "name" or mode == "bar"
    local inInstance = P.InInstance()
    local ours = on and not inInstance                     -- our friendly names are in charge
    local hide = on and inInstance and db.friendlyHideInstance and true or false
    local pets = on and db.plateFriendlyPets and not hide
    local petNamesOnly = pets and inDungeonOrRaid()
    local petPlates = pets and not petNamesOnly
    local npcs = ours and db.plateFriendlyNPCs and true or false
    manage(store, NP.OnlyNamesCVar(), on and inInstance and mode == "name", "1")
    plateKind(store, NP.FriendsCVar(), ours, hide)
    plateKind(store, knownCVar(NPC_PLATE_CVARS[1]), npcs, hide)
    for _, pair in ipairs(PET_PLATE_CVARS) do
        plateKind(store, knownCVar(pair[1], pair[2]), petPlates, hide or petNamesOnly)
    end
    manageAll(store, NP.PLAYER_NAME_CVARS, ours, "0")
    manageAll(store, NP.PET_NAME_CVARS, (ours and pets) or petNamesOnly, petNamesOnly and "1" or "0")
    manageAll(store, NP.NPC_NAME_CVARS, npcs, "0")
    playerDistance(store, ours)
    local name, value = NP.OverlapCVar()
    manage(store, name, db.plateOverlap ~= false, value)
end

-----------------------------------------------------------------------------
-- Fading the game's plate
-----------------------------------------------------------------------------
local faded = setmetatable({}, { __mode = "k" })    -- game frame -> true while we keep it at 0
local watched = setmetatable({}, { __mode = "k" })  -- game frame -> true once its SetAlpha is watched
local fading = false

local function canControl(frame)
    if type(frame) ~= "table" then return false end
    if frame.IsForbidden then
        local ok, forbidden = pcall(frame.IsForbidden, frame)
        if not ok or Kit.Bool(forbidden) ~= false then return false end
    end
    return true
end

-- the game raised a faded part again: down once more
local function onPartAlpha(frame, alpha)
    if fading or not faded[frame] then return end
    local a = Kit.Num(alpha)
    if a and a > 0 then
        fading = true
        pcall(frame.SetAlpha, frame, 0)
        fading = false
    end
end

-- What can't be seen takes no mouse: the mouse-enabled parts inside a faded
-- game part (aura icons with tooltips ...) are turned off while it is faded
-- and back on afterwards. The game's plate itself and its unit frame keep
-- theirs (clicks on our plate select the unit). Protected parts are left
-- alone in combat.
local muted = setmetatable({}, { __mode = "k" })    -- game frame -> true while we turned its mouse off
local kidLists = {}                                  -- one reused list per depth (no table per call)
local function gatherKids(frame, list)
    for i = #list, 1, -1 do list[i] = nil end
    local n = select("#", frame:GetChildren())
    for i = 1, n do list[#list + 1] = (select(i, frame:GetChildren())) end
end

local function protectedNow(frame)
    if not Kit.InCombat() then return false end
    local ok, p = pcall(frame.IsProtected, frame)
    return not ok or Kit.Bool(p) ~= false
end

local function muteMouse(frame, on, depth, self)
    if not canControl(frame) then return end
    if not self then
        if on then
            local ok, mouse = pcall(frame.IsMouseEnabled, frame)
            if ok and Kit.Bool(mouse) == true and not protectedNow(frame) and pcall(frame.EnableMouse, frame, false) then
                muted[frame] = true
            end
        elseif muted[frame] and not protectedNow(frame) then
            if pcall(frame.EnableMouse, frame, true) then muted[frame] = nil end
        end
    end
    if depth <= 0 then return end
    local list = kidLists[depth]
    if not list then
        list = {}
        kidLists[depth] = list
    end
    if not pcall(gatherKids, frame, list) then return end
    for i = 1, #list do muteMouse(list[i], on, depth - 1, false) end
end

-- keepMouse: the plate's unit frame (its own mouse stays; its insides follow the rule)
local function fadeFrame(frame, on, keepMouse)
    if not canControl(frame) then return false end
    faded[frame] = on or nil
    if on and not watched[frame] then
        watched[frame] = true
        pcall(hooksecurefunc, frame, "SetAlpha", onPartAlpha)
    end
    fading = true
    local ok = pcall(frame.SetAlpha, frame, on and 0 or 1)
    fading = false
    muteMouse(frame, on, 3, keepMouse)
    return ok
end

-- the parts of a nameplate that belong to the game (everything but our widget)
local parts = {}
local function collect(n, ...)
    for i = 1, n do parts[#parts + 1] = (select(i, ...)) end
end
local function gather(plate)
    collect(select("#", plate:GetChildren()), plate:GetChildren())
end

local function defaultParts(plate, ours)
    for i = #parts, 1, -1 do parts[i] = nil end
    local uf = plate.UnitFrame
    if not pcall(gather, plate) then
        for i = #parts, 1, -1 do parts[i] = nil end
    end
    for i = #parts, 1, -1 do
        local child = parts[i]
        if child == ours or child == uf then table.remove(parts, i) end
    end
    if type(uf) == "table" then parts[#parts + 1] = uf end
    return parts
end

local function setGameVisible(plate, visible, ours)
    local allOk = true
    local list = defaultParts(plate, ours)
    local uf = plate.UnitFrame
    for i = 1, #list do
        if not fadeFrame(list[i], not visible, list[i] == uf) then allOk = false end
    end
    return allOk
end

-- true when a game part is still to be seen
local function gameStillShown(plate, ours)
    local list = defaultParts(plate, ours)
    for i = 1, #list do
        local part = list[i]
        local okV, visible = pcall(part.IsVisible, part)
        if not canControl(part) then
            if not okV or Kit.Bool(visible) ~= false then return true end
        elseif okV and Kit.Bool(visible) == true then
            local okA, alpha = pcall(part.GetEffectiveAlpha or part.GetAlpha, part)
            alpha = okA and Kit.Num(alpha)
            if alpha and alpha > 0.05 then return true end
        end
    end
    return false
end

-----------------------------------------------------------------------------
-- Attach / detach
-----------------------------------------------------------------------------
local function detachFriend(unit)
    local w = friends[unit]
    if not w then return end
    friends[unit] = nil
    unlisten(w)
    if w.plate then setGameVisible(w.plate, true, w) end
    w:Hide()
    w:ClearAllPoints()
    w:SetParent(UIParent)
    w.plate, w.unit, w.kind = nil, nil, nil
    friendPool[#friendPool + 1] = w
end

local function detach(unit)
    detachFriend(unit)
    local w = active[unit]
    if not w then return end
    active[unit] = nil
    unlisten(w)
    if w.plate then setGameVisible(w.plate, true, w) end
    if w.auraContainer then ns.Auras.BindPlate(w.auraContainer, nil) end
    w:Hide()
    w:ClearAllPoints()
    w:SetParent(UIParent)
    w.plate, w.unit = nil, nil
    pool[#pool + 1] = w
    repositionQuestMarker(unit)
end

local function giveUp()
    if blocked then return end
    blocked = true
    for unit in pairs(active) do detach(unit) end
    for unit in pairs(friends) do detach(unit) end
    if not warned then
        warned = true
        ns.Print(ns:L("platesBlocked"))
    end
end

-- 0.3 s after attaching (or a target change): the game's plate must be gone
local checks = {}
local checkTimer = false
local function runChecks()
    checkTimer = false
    for unit, w in pairs(checks) do
        checks[unit] = nil
        if active[unit] == w and w.plate and gameStillShown(w.plate, w) then giveUp() end
    end
end

function NP.CheckPlate(unit)
    local w = active[unit]
    if not w or not w.plate then return end
    setGameVisible(w.plate, false, w)
    checks[unit] = w
    if not checkTimer then
        checkTimer = true
        C_Timer.After(0.3, runChecks)
    end
end

local attach

local function recheckFriend(unit)
    -- (the hostility can read wrong on the first frame of a plate)
    if friends[unit] and P.CanAttack(unit) == true then attach(unit) end
end
local friendRecheck = {}
local function runFriendRechecks()
    for unit in pairs(friendRecheck) do
        friendRecheck[unit] = nil
        recheckFriend(unit)
    end
end

local function attachFriend(unit, plate)
    local db = ns.db
    local mode = db.friendlyPlates
    if mode ~= "name" and mode ~= "bar" then return end
    if P.Bool(UnitIsUnit, unit, "player") == true then return end   -- my own resource plate
    -- a plate the game keeps for its widgets only: the game draws this name itself
    if P.PlateWidgetsOnly(unit) then return end
    local kind = friendKind(unit)
    if kind == "pet" and (not db.plateFriendlyPets or inDungeonOrRaid()) then return end
    if kind == "npc" and not db.plateFriendlyNPCs then return end
    local w = table.remove(friendPool) or createFriendWidget()
    w.unit, w.plate, w.kind = unit, plate, kind
    w:SetParent(plate)
    w:SetScale(ns.db.plateScale or 1)
    w:ClearAllPoints()
    w:SetPoint("CENTER", plate, "CENTER", 0, 0)
    w:SetFrameLevel((Kit.Num(plate:GetFrameLevel()) or 0) + 5)
    w:Show()
    friends[unit] = w
    -- a part that can't be faded: this plate keeps the game's look
    if not setGameVisible(plate, false, w) then
        detachFriend(unit)
        return
    end
    listen(w, FRIEND_EVENTS, unit)
    updateFriend(w)
    waitForGuild(w)
    friendRecheck[unit] = true
    Kit.Defer("EzWoWUF.friendRecheck", runFriendRechecks)
end

attach = function(unit)
    if blocked or type(unit) ~= "string" then return end
    detach(unit)
    local plate = plateOf(unit)
    if not plate then return end
    if P.CanAttack(unit) ~= true then
        attachFriend(unit, plate)
        return
    end
    if not ns.db.nameplates then return end
    local w = table.remove(pool) or createWidget()
    ensureContainer(w)
    w.unit, w.plate = unit, plate
    if w.auraContainer then ns.Auras.BindPlate(w.auraContainer, unit) end
    w:SetParent(plate)
    w:SetScale(ns.db.plateScale or 1)
    w:ClearAllPoints()
    w:SetPoint("CENTER", plate, "CENTER", 0, 0)
    w:SetFrameLevel((Kit.Num(plate:GetFrameLevel()) or 0) + 5)
    w:Show()
    active[unit] = w
    if not setGameVisible(plate, false, w) then
        giveUp()
        return
    end
    listen(w, ENEMY_EVENTS, unit)
    updateAll(w)
    NP.CheckPlate(unit)
end

-----------------------------------------------------------------------------
-- Events of a widget's own unit
-----------------------------------------------------------------------------
local CAST_START = { UNIT_SPELLCAST_START = true, UNIT_SPELLCAST_CHANNEL_START = true }
local CAST_UPDATE = { UNIT_SPELLCAST_DELAYED = true, UNIT_SPELLCAST_CHANNEL_UPDATE = true,
    UNIT_SPELLCAST_INTERRUPTIBLE = true, UNIT_SPELLCAST_NOT_INTERRUPTIBLE = true }
local CAST_STOP = { UNIT_SPELLCAST_STOP = true, UNIT_SPELLCAST_CHANNEL_STOP = true, UNIT_SPELLCAST_FAILED = true }

onEnemyEvent = function(w, event, unit)
    if not w.unit or (unit ~= nil and not Kit.IsSecret(unit) and unit ~= w.unit) then return end
    if event == "UNIT_HEALTH" or event == "UNIT_MAXHEALTH" then
        updateHealth(w)
    elseif event == "UNIT_NAME_UPDATE" or event == "UNIT_LEVEL" or event == "UNIT_CLASSIFICATION_CHANGED" then
        updateName(w)
    elseif event == "UNIT_FACTION" then
        -- turned friendly: the other kind of plate
        if P.CanAttack(w.unit) ~= true then
            local u = w.unit
            attach(u)
            updateQuestMarker(u)
        else
            updateColor(w)
        end
    elseif event == "UNIT_THREAT_LIST_UPDATE" then
        updateColor(w)
    elseif CAST_START[event] then
        ns.Castbar.Update(w, true)
    elseif CAST_UPDATE[event] then
        ns.Castbar.Update(w)
    elseif CAST_STOP[event] then
        ns.Castbar.Stopped(w, false)
    elseif event == "UNIT_SPELLCAST_INTERRUPTED" then
        ns.Castbar.Stopped(w, true)
    end
end

onFriendEvent = function(w, event, unit)
    if not w.unit or (unit ~= nil and not Kit.IsSecret(unit) and unit ~= w.unit) then return end
    if event == "UNIT_HEALTH" or event == "UNIT_MAXHEALTH" then
        updateFriendHealth(w)
    elseif event == "UNIT_NAME_UPDATE" then
        -- the name data came: name, class icon, guild / owner / title in place
        refreshFriendLook(w)
    elseif event == "UNIT_FACTION" and P.CanAttack(w.unit) == true then
        local u = w.unit
        attach(u)
        updateQuestMarker(u)
    end
end

-----------------------------------------------------------------------------
-- Shared events
-----------------------------------------------------------------------------
local function eachPlateUnit(fn)
    if not (C_NamePlate and type(C_NamePlate.GetNamePlates) == "function") then return end
    local plates = P.Raw(C_NamePlate.GetNamePlates)
    if type(plates) ~= "table" then return end
    for _, plate in ipairs(plates) do
        local unit = Kit.Str(plate.namePlateUnitToken) or (type(plate.UnitFrame) == "table" and Kit.Str(plate.UnitFrame.unit))
        if unit then fn(unit) end
    end
end

-- The settings that decide which friendly plates exist changed (ours or the
-- player's): a plate may have turned from widgets only into a full one
-- without coming again. Friendly plates are taken anew, once per frame.
local function attachFree(unit)
    if not active[unit] and not friends[unit] then attach(unit) end
end
local function refreshFriends()
    if blocked then return end
    for unit in pairs(friends) do detachFriend(unit) end
    eachPlateUnit(attachFree)
end

local function onCVar(_, _, name)
    name = Kit.Str(name)
    if name and PLATE_KIND_CVARS[name:lower()] then Kit.Defer("EzWoWUF.friendRefresh", refreshFriends) end
end

-- NPC service icons change with my quests (a quest to give or to hand in)
function NP.RefreshNpcIcons()
    for _, w in pairs(friends) do
        if w.kind == "npc" then refreshFriendLook(w) end
    end
end

function NP.Refresh()
    for unit in pairs(active) do detach(unit) end
    for unit in pairs(friends) do detach(unit) end
    if ns.db.nameplates then prewarm() end
    eachPlateUnit(attach)
    eachPlateUnit(updateQuestMarker)
end

local function onAdded(_, _, unit)
    unit = Kit.Str(unit)
    if not unit then return end
    attach(unit)
    updateQuestMarker(unit)
end

local function onRemoved(_, _, unit)
    unit = Kit.Str(unit)
    if not unit then return end
    detach(unit)
    hideQuestMarker(unit)
end

local function onTarget()
    -- the target's game plate gets new parts: fade them too
    for _, w in pairs(friends) do setGameVisible(w.plate, false, w) end
    for unit, w in pairs(active) do
        updateTarget(w)
        NP.CheckPlate(unit)
        -- the warning may be limited to my target and focus
        if ns.db.kickTargetOnly then ns.Castbar.Update(w) end
    end
end

local function onFocus()
    if not ns.db.kickTargetOnly then return end
    for _, w in pairs(active) do ns.Castbar.Update(w) end
end

local function onRaidMarks()
    for _, w in pairs(active) do ns.SetRaidIcon(w.raidIcon, w.unit) end
    for _, w in pairs(friends) do ns.SetRaidIcon(w.raidIcon, w.unit) end
end

local function onThreat()
    for _, w in pairs(active) do updateColor(w) end
end

local function onRoster()
    for _, w in pairs(friends) do layoutFriend(w) end
end

-- a role found or changed, role marks on / off: the group and role marks again
function NP.RefreshRoles()
    for _, w in pairs(friends) do updateGroupIcon(w) end
end

local function onWorld()
    if inDungeonOrRaid() then
        for unit, w in pairs(friends) do
            if w.kind == "pet" then detachFriend(unit) end
        end
    end
    NP.ApplyCVars()
    prewarm()
end

local function onCombatEnd()
    onThreat()
    prewarm()
end

function NP.Start()
    Kit.On(NP, "NAME_PLATE_UNIT_ADDED", onAdded)
    Kit.On(NP, "NAME_PLATE_UNIT_REMOVED", onRemoved)
    Kit.On(NP, "PLAYER_TARGET_CHANGED", onTarget)
    Kit.On(NP, "PLAYER_FOCUS_CHANGED", onFocus)
    Kit.On(NP, "RAID_TARGET_UPDATE", onRaidMarks)
    Kit.OnUnit(NP, "UNIT_THREAT_SITUATION_UPDATE", "player", onThreat)
    Kit.On(NP, "PLAYER_REGEN_DISABLED", onThreat)
    Kit.On(NP, "PLAYER_REGEN_ENABLED", onCombatEnd)
    Kit.On(NP, "PLAYER_ENTERING_WORLD", onWorld)
    Kit.On(NP, "ZONE_CHANGED_NEW_AREA", onWorld)
    Kit.On(NP, "GROUP_ROSTER_UPDATE", onRoster)
    Kit.On(NP, "PLAYER_ROLES_ASSIGNED", onRoster)
    Kit.On(NP, "PARTY_LEADER_CHANGED", onRoster)
    Kit.On(NP, "QUEST_LOG_UPDATE", scheduleQuestRefresh)
    Kit.On(NP, "UNIT_QUEST_LOG_CHANGED", scheduleQuestRefresh)
    Kit.On(NP, "CVAR_UPDATE", onCVar)
    C_Timer.After(1, prewarm)
    NP.ApplyCVars()
end

-----------------------------------------------------------------------------
-- /ezuf plates : what the target's nameplate is made of (to report problems)
-----------------------------------------------------------------------------
function NP.DescribeTargetPlate()
    local plate = plateOf("target")
    if not plate then return ns.Print("no nameplate for the target") end
    local function describe(frame, label)
        local okN, name = pcall(frame.GetName, frame)
        local okF, forbidden = pcall(frame.IsForbidden, frame)
        local okV, visible = pcall(frame.IsVisible, frame)
        local okA, alpha = pcall(frame.GetEffectiveAlpha or frame.GetAlpha, frame)
        ns.Print(string.format("%s %s forbidden=%s visible=%s alpha=%s", label, tostring(okN and Kit.Str(name) or "?"),
            tostring(okF and Kit.Bool(forbidden)), tostring(okV and Kit.Bool(visible)), tostring(okA and Kit.Num(alpha))))
    end
    describe(plate, "plate")
    local w = active.target
    local list = defaultParts(plate, w)
    for i = 1, #list do describe(list[i], "part" .. i) end
    if w then describe(w, "ezwow") end
    ns.Print("blocked=" .. tostring(blocked))
end

function NP.Describe()
    local n, f = 0, 0
    local kinds = { player = 0, pet = 0, npc = 0 }
    local ranks = { elite = 0, rare = 0, rareelite = 0, boss = 0 }
    for _, w in pairs(active) do
        n = n + 1
        if w.rankKind and ranks[w.rankKind] then ranks[w.rankKind] = ranks[w.rankKind] + 1 end
    end
    for _, w in pairs(friends) do
        f = f + 1
        if w.kind and kinds[w.kind] then kinds[w.kind] = kinds[w.kind] + 1 end
    end
    local withRow, waiting = 0, 0
    for _, w in ipairs(all) do
        if w.auraContainer then withRow = withRow + 1 end
        if w.needContainer then waiting = waiting + 1 end
    end
    return { enemies = n, enemyRanks = ranks, friends = f, friendKinds = kinds, friendsPooled = #friendPool, made = #all, pooled = #pool,
        withDebuffRow = withRow, waitingForRow = waiting, blocked = blocked }
end
