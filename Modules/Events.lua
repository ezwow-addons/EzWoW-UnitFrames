--===========================================================================
-- EzWoW - Unit Frames
-- Modules/Events.lua : which view to paint, and when
--===========================================================================
-- * Unit events are registered per unit token (RegisterUnitEvent), so the
--   game sends only the units we show.
-- * An event only marks what changed; one pass on the next frame paints
--   every marked view once, however many events came (a hidden view waits:
--   it is painted in full when it shows).
-- * Two small clocks run only while needed: the target of target (it has no
--   events) while that frame shows, and a slow check (party and raid range,
--   units coming into sight) while party, raid, target or focus frames show.
local _, ns = ...
local Kit, P = ns.Kit, ns.P
local type, pairs, ipairs, pcall = type, pairs, ipairs, pcall

local E = {}
ns.Events = E

local FLUSH_KEY = "EzWoWUF.flush"
local unitViews = {}   -- unit token -> { view, ... }
local trackers = {}    -- unit token -> our event frame for it
local dirtySet = {}    -- view -> true
E.unitViews, E.trackers, E.dirtySet = unitViews, trackers, dirtySet
E.flushes = 0

-----------------------------------------------------------------------------
-- Marking and the one paint pass
-----------------------------------------------------------------------------
local function flush()
    E.flushes = E.flushes + 1
    local Paint, CBar, Cast = ns.Paint, ns.ClassBar, ns.Castbar
    for rec in pairs(dirtySet) do
        dirtySet[rec] = nil
        local d = rec.dirty
        if rec.content and rec.content:IsVisible() and rec.unit then
            if d.full then
                Paint.Full(rec)
            else
                if d.info then Paint.Info(rec) end
                if d.color then Paint.Color(rec) end
                if d.health then
                    Paint.Health(rec)
                else
                    if d.heal then Paint.HealPrediction(rec) end
                    if d.fx and ns.FX then ns.FX.Update(rec) end
                end
                if d.power then Paint.Power(rec) end
                if d.extras then CBar.Update(rec) end
                if d.portrait then Paint.Portrait(rec) end
                if d.icons then Paint.Icons(rec) end
                if d.threat then Paint.Threat(rec) end
                if d.range then Paint.Range(rec) end
                if d.castStop then
                    Cast.Stopped(rec, d.castInt)
                elseif d.cast then
                    Cast.Update(rec, d.castStart)
                end
            end
        end
        for k in pairs(d) do d[k] = nil end
    end
end
E.Flush = flush

local function mark(rec, kind)
    rec.dirty[kind] = true
    dirtySet[rec] = true
    Kit.Defer(FLUSH_KEY, flush)
end
E.Mark = mark

local function markToken(token, kind, kind2)
    local list = unitViews[token]
    if not list then return end
    for i = 1, #list do
        local rec = list[i]
        mark(rec, kind)
        if kind2 then rec.dirty[kind2] = true end
    end
end
E.MarkToken = markToken

function E.MarkKey(key, kind)
    local rec = ns.views[key]
    if rec then mark(rec, kind) end
end

function E.MarkAll(kind)
    for _, rec in ipairs(ns.viewList) do
        if not rec.groupPet or (rec.unit and rec.button:IsVisible()) then mark(rec, kind) end
    end
end

function E.MarkParty(kind)
    for _, rec in pairs(ns.partyViews) do mark(rec, kind) end
end

-- (the shown raid views only: forty of them)
function E.MarkRaid(kind)
    for _, rec in ipairs(ns.raidViews) do
        if rec.unit and rec.button:IsVisible() then mark(rec, kind) end
    end
end

-----------------------------------------------------------------------------
-- Unit events per token
-----------------------------------------------------------------------------
local BASE = {
    UNIT_HEALTH = "health", UNIT_MAXHEALTH = "health", UNIT_HEAL_PREDICTION = "heal",
    UNIT_ABSORB_AMOUNT_CHANGED = "heal",
    UNIT_CONNECTION = "status", UNIT_FLAGS = "status",
    UNIT_POWER_UPDATE = "power", UNIT_POWER_FREQUENT = "power", UNIT_MAXPOWER = "power",
    UNIT_DISPLAYPOWER = "displaypower",
    UNIT_NAME_UPDATE = "name", UNIT_LEVEL = "info", UNIT_CLASSIFICATION_CHANGED = "info", UNIT_FACTION = "color",
    UNIT_PORTRAIT_UPDATE = "portrait", UNIT_MODEL_CHANGED = "portrait",
    UNIT_COMBAT = "combat",
}
local RANGE = { UNIT_IN_RANGE_UPDATE = "range", UNIT_PHASE = "range" }
local CAST = {
    UNIT_SPELLCAST_START = "start", UNIT_SPELLCAST_CHANNEL_START = "start",
    UNIT_SPELLCAST_DELAYED = "cast", UNIT_SPELLCAST_CHANNEL_UPDATE = "cast",
    UNIT_SPELLCAST_INTERRUPTIBLE = "cast", UNIT_SPELLCAST_NOT_INTERRUPTIBLE = "cast",
    UNIT_SPELLCAST_STOP = "stop", UNIT_SPELLCAST_CHANNEL_STOP = "stop", UNIT_SPELLCAST_FAILED = "stop",
    UNIT_SPELLCAST_INTERRUPTED = "int",
}
E.BASE_EVENTS, E.RANGE_EVENTS, E.CAST_EVENTS = BASE, RANGE, CAST

local function onUnitEvent(token, event, action, a1, a2)
    if action == "health" then
        markToken(token, "health")
    elseif action == "power" then
        markToken(token, "power")
        if token == "player" then E.MarkKey("player", "extras") end
    elseif action == "status" then
        markToken(token, "color", "health")
    elseif action == "displaypower" then
        markToken(token, "power", "extras")
        if token == "player" then E.MarkKey("player", "extras") end
    elseif action == "name" then
        markToken(token, "info", "color")
    elseif action == "combat" then
        -- WOUND / HEAL flash (the action may be secret: then nothing)
        local what = Kit.Str(a1)
        local hurt = (what == "WOUND" and true) or (what == "HEAL" and false) or nil
        if hurt == nil or not ns.FX then return end
        local list = unitViews[token]
        if list then
            for i = 1, #list do ns.FX.Flash(list[i], hurt) end
        end
    elseif action == "start" then
        markToken(token, "cast", "castStart")
    elseif action == "stop" then
        markToken(token, "castStop")
    elseif action == "int" then
        markToken(token, "castStop", "castInt")
    elseif action == "happy" then
        markToken(token, "extras")
    elseif action == "target" then
        -- the target picked another target: target of target
        E.MarkKey("targettarget", "full")
    else
        markToken(token, action)
    end
end

-- event sets per token
local function eventsFor(token)
    local set = {}
    for ev, action in pairs(BASE) do set[ev] = action end
    if token == "player" or token == "target" or token == "focus" then
        for ev, action in pairs(CAST) do set[ev] = action end
    end
    if token == "target" then set.UNIT_TARGET = "target" end
    if token == "pet" then set.UNIT_HAPPINESS = "happy" end
    if token ~= "player" and token ~= "pet" and token ~= "target" and token ~= "focus" then
        for ev, action in pairs(RANGE) do set[ev] = action end
    end
    -- raid members' threat (party members' comes with the party list below)
    if token:find("^raid%d") then set.UNIT_THREAT_SITUATION_UPDATE = "threat" end
    return set
end

local function ensureTracker(token)
    if trackers[token] or type(token) ~= "string" or token == "targettarget" then return end
    local frame = CreateFrame("Frame")
    trackers[token] = frame
    local set = eventsFor(token)
    local function handler(_, event, _, a1, a2)
        local action = set[event]
        if action then onUnitEvent(token, event, action, a1, a2) end
    end
    for ev in pairs(set) do Kit.OnUnit(frame, ev, token, handler) end
    local group, index = token:match("^(%a+)pet(%d+)$")
    if group == "party" or group == "raid" then
        Kit.OnUnit(frame, "UNIT_PET", group .. index, function() markToken(token, "full") end)
    end
end
E.EnsureTracker = ensureTracker

-- the token -> views map (after a party button got another unit)
function E.UnitsChanged()
    for _, list in pairs(unitViews) do
        for i = #list, 1, -1 do list[i] = nil end
    end
    for _, rec in ipairs(ns.viewList) do
        local unit = rec.unit
        if unit then
            local list = unitViews[unit]
            if not list then
                list = {}
                unitViews[unit] = list
            end
            list[#list + 1] = rec
            if not rec.groupPet or rec.button:IsVisible() then ensureTracker(unit) end
        end
    end
end

-----------------------------------------------------------------------------
-- Clocks that run only while needed
-----------------------------------------------------------------------------
local TOT_STEP, SLOW_STEP = 0.25, 0.5
local SIGHT_KEYS = { "target", "focus" }
local totClock, slowClock
local totWait, slowWait, slowCount = 0, 0, 0

local function totTick(_, elapsed)
    totWait = totWait - elapsed
    if totWait > 0 then return end
    totWait = TOT_STEP
    local tot = ns.views.targettarget
    if not tot or not tot.button:IsVisible() then return end
    local guid = P.GUID("targettarget")
    if guid == nil or guid ~= tot.totGUID then
        tot.totGUID = guid
        ns.Paint.Full(tot)
    else
        ns.Paint.Color(tot)
        ns.Paint.Health(tot)
    end
end

local function slowTick(_, elapsed)
    slowWait = slowWait - elapsed
    if slowWait > 0 then return end
    slowWait = SLOW_STEP
    slowCount = slowCount + 1
    local A = ns.Auras
    for _, rec in pairs(ns.partyViews) do
        if rec.unit and rec.button:IsVisible() then
            ns.Paint.Range(rec)
            A.Sight(rec)
            if slowCount % 2 == 0 then A.AuditParty(rec) end
        end
    end
    for _, rec in ipairs(ns.raidViews) do
        if rec.unit and rec.button:IsVisible() then
            ns.Paint.Range(rec)
            if slowCount % 2 == 0 then A.AuditParty(rec) end
        end
    end
    for _, rec in ipairs(ns.groupPetViews) do
        if rec.unit and rec.button:IsVisible() then ns.Paint.Range(rec) end
    end
    for _, key in ipairs(SIGHT_KEYS) do
        local rec = ns.views[key]
        if rec and rec.button:IsVisible() then A.Sight(rec) end
    end
end

-- a view showed or hid: the clocks follow
function E.Shown(rec)
    if not totClock then return end
    local tot = ns.views.targettarget
    totClock:SetShown(tot ~= nil and tot.button:IsShown() and true or false)
    local any = false
    -- (IsVisible: a hidden holder's headers stop updating and their buttons stay "shown")
    for _, r in pairs(ns.partyViews) do
        if r.button:IsVisible() then any = true break end
    end
    if not any then
        for _, r in ipairs(ns.raidViews) do
            if r.button:IsVisible() then any = true break end
        end
    end
    if not any then
        for _, key in ipairs(SIGHT_KEYS) do
            local r = ns.views[key]
            if r and r.button:IsShown() then any = true end
        end
    end
    slowClock:SetShown(any)
end

-----------------------------------------------------------------------------
-- Other events
-----------------------------------------------------------------------------
local function iconsAll() E.MarkAll("icons") end
local function threatAll() E.MarkAll("threat") end

local function onTargetChanged()
    E.MarkKey("target", "full")
    E.MarkKey("targettarget", "full")
    E.MarkKey("player", "extras")
    -- (raid: the white line round my target)
    E.MarkRaid("icons")
    if ns.Blizzard then ns.Blizzard.TargetSound() end
end

local function onRoster()
    E.MarkParty("full")
    E.MarkRaid("full")
    for _, rec in ipairs(ns.groupPetViews) do
        if rec.unit and rec.button:IsVisible() then mark(rec, "full") end
    end
    iconsAll()
end

local function onRoles()
    iconsAll()
    if ns.db.partyRoleOrder then Kit.AfterCombat("EzWoWUF.resort", ns.Secure.Resort) end
end

local function onCombatStart()
    iconsAll()
    E.MarkAll("fx")
    if ns.EditMode then ns.EditMode.CombatStart() end
end

local function onCombatEnd()
    iconsAll()
    E.MarkAll("fx")
    ns.Auras.OnLift()
end

local function onWorld()
    ns.RefreshAll()
    ns.Auras.OnLift()
end

local function onPet(_, _, unit)
    if Kit.Str(unit) ~= "player" then return end
    markToken("pet", "full")
    for _, rec in ipairs(ns.groupPetViews) do
        if rec.unit and rec.unit ~= "pet" and rec.button:IsVisible() and P.Bool(UnitIsUnit, rec.unit, "pet") == true then
            mark(rec, "full")
        end
    end
    ns.Castbar.KickChanged()
end

local function onForm()
    E.MarkKey("player", "extras")
    local class = P.PlayerClass()
    if class == "WARRIOR" or class == "DRUID" then ns.Castbar.KickChanged() end
end

local function onKickSpells() ns.Castbar.KickChanged() end

-- Ready check, summons and resurrections on their way: the marks in the
-- middle of party and raid frames (Paint.Center). After the check the
-- answers stay READY_DECAY seconds.
local READY_DECAY = 11
E.ready = { active = false, decay = false, gen = 0 }
local function groupMarks()
    E.MarkParty("icons")
    E.MarkRaid("icons")
end
E.GroupMarks = groupMarks

local function onReadyCheck()
    local R = E.ready
    R.active, R.decay = true, false
    R.gen = R.gen + 1
    groupMarks()
end

local function onReadyFinished()
    local R = E.ready
    -- the last answers now (a reply and the end can come in one frame)
    for _, list in ipairs({ ns.partyViews, ns.raidViews }) do
        for _, rec in pairs(list) do
            if rec.unit and rec.centerIcon then
                local status = P.Str(GetReadyCheckStatus, rec.unit)
                if status then rec.readyStatus = status end
            end
        end
    end
    R.active, R.decay = false, true
    R.gen = R.gen + 1
    local gen = R.gen
    groupMarks()
    local after = C_Timer and C_Timer.After
    if type(after) ~= "function" or not pcall(after, READY_DECAY, function()
        if R.gen ~= gen then return end
        R.decay = false
        groupMarks()
    end) then
        R.decay = false
    end
end
local function onComboTarget() E.MarkKey("player", "extras") end
local function onBags() E.MarkKey("player", "extras") end
local function onPetUI() E.MarkKey("pet", "extras") end

function E.Start()
    for _, token in ipairs({ "player", "pet", "target", "focus", "party1", "party2", "party3", "party4" }) do
        ensureTracker(token)
    end
    E.UnitsChanged()
    Kit.On(E, "PLAYER_TARGET_CHANGED", onTargetChanged)
    Kit.On(E, "PLAYER_FOCUS_CHANGED", function() E.MarkKey("focus", "full") end)
    Kit.OnUnit(E, "UNIT_PET", "player", onPet)
    Kit.On(E, "GROUP_ROSTER_UPDATE", onRoster)
    Kit.On(E, "PARTY_LEADER_CHANGED", iconsAll)
    Kit.On(E, "PLAYER_ROLES_ASSIGNED", onRoles)
    Kit.On(E, "RAID_TARGET_UPDATE", iconsAll)
    Kit.On(E, "PLAYER_UPDATE_RESTING", iconsAll)
    Kit.On(E, "PLAYER_REGEN_DISABLED", onCombatStart)
    Kit.On(E, "PLAYER_REGEN_ENABLED", onCombatEnd)
    Kit.On(E, "PLAYER_ENTERING_WORLD", onWorld)
    Kit.On(E, "ZONE_CHANGED_NEW_AREA", function() ns.Auras.OnLift() end)
    Kit.On(E, "ENCOUNTER_END", function() ns.Auras.OnLift() end)
    Kit.OnUnit(E, "UNIT_THREAT_SITUATION_UPDATE", { "player", "pet", "party1", "party2", "party3", "party4" }, threatAll)
    Kit.OnUnit(E, "UNIT_THREAT_LIST_UPDATE", { "target", "focus" }, threatAll)
    Kit.On(E, "COMBO_TARGET_CHANGED", onComboTarget)
    Kit.On(E, "UPDATE_SHAPESHIFT_FORM", onForm)
    Kit.On(E, "SPELLS_CHANGED", onKickSpells)
    Kit.On(E, "LEARNED_SPELL_IN_TAB", onKickSpells)
    Kit.On(E, "PET_UI_UPDATE", onPetUI)
    Kit.On(E, "READY_CHECK", onReadyCheck)
    Kit.On(E, "READY_CHECK_CONFIRM", groupMarks)
    Kit.On(E, "READY_CHECK_FINISHED", onReadyFinished)
    Kit.On(E, "INCOMING_SUMMON_CHANGED", groupMarks)
    Kit.On(E, "INCOMING_RESURRECT_CHANGED", groupMarks)
    -- (a /reload during a ready check)
    if (P.Num(GetReadyCheckTimeLeft) or 0) > 0 then E.ready.active = true end
    local class = P.PlayerClass()
    if class == "WARRIOR" then Kit.On(E, "PLAYER_EQUIPMENT_CHANGED", onKickSpells) end
    if class == "WARLOCK" then Kit.On(E, "BAG_UPDATE_DELAYED", onBags) end

    totClock = CreateFrame("Frame")
    totClock:Hide()
    totClock:SetScript("OnUpdate", totTick)
    slowClock = CreateFrame("Frame")
    slowClock:Hide()
    slowClock:SetScript("OnUpdate", slowTick)
    E.totClock, E.slowClock = totClock, slowClock
    E.Shown()
end
