--===========================================================================
-- EzWoW - Unit Frames
-- Modules/Dev.lua : the read-only developer API (what the developer check
--                   reads) and the /ezuf mouse check
--===========================================================================
local _, ns = ...
local Kit, P = ns.Kit, ns.P
local type, pairs, ipairs, pcall, tostring = type, pairs, ipairs, pcall, tostring

local D = {}
ns.Dev = D

local function read(frame, method)
    if type(frame) ~= "table" or type(frame[method]) ~= "function" then return nil end
    local ok, v = pcall(frame[method], frame)
    if ok then return v end
    return nil
end

-- every unit frame: what it shows now
function D.Frames()
    local out = {}
    local reg = _G.ClickCastFrames
    for _, rec in ipairs(ns.viewList or {}) do
        local b = rec.button
        out[#out + 1] = {
            key = rec.key, unit = rec.unit, name = read(b, "GetName"),
            shown = read(b, "IsShown"), visible = read(b, "IsVisible"), alpha = read(b, "GetAlpha"),
            contentAlpha = rec.content and read(rec.content, "GetAlpha") or nil,
            inHeader = rec.inHeader and true or false, slot = rec.slot,
            enabled = ns.db and ns.db.enabled[rec.rootKey or rec.key] or false,
            clickCast = type(reg) == "table" and reg[b] == true or false,
            mouseWheel = read(b, "IsMouseWheelEnabled"),
            rank = rec.rankKind,
            rankBorder = rec.rankRing and read(rec.rankRing, "IsShown") or false,
        }
    end
    return out
end

-- the aura containers of every frame
function D.Auras()
    local A = ns.Auras
    local out = { supported = A.Supported(), restricted = P.AurasRestricted() }
    for _, rec in ipairs(ns.viewList or {}) do
        local row = {}
        if rec.auraRow then row.row = A.Describe(rec.auraRow) end
        if rec.partyDebuffs then row.debuffs = A.Describe(rec.partyDebuffs) end
        if rec.dispelSlots then row.dispel = A.Describe(rec.dispelSlots) end
        if rec.partyBuffs then row.buffs = A.Describe(rec.partyBuffs) end
        out[rec.key] = row
    end
    return out
end

-- the group header and who sits on its buttons
function D.Party()
    local S = ns.Secure
    local header = S and S.header
    local out = { slots = {} }
    if header then
        for _, k in ipairs(S.HEADER_KEYS) do out[k] = header:GetAttribute(k) end
        out.shown = read(header, "IsShown")
        out.holderShown = read(S.holder, "IsShown")
    end
    for slot, rec in pairs(ns.partyViews or {}) do
        out.slots[slot] = { unit = rec.unit, shown = read(rec.button, "IsShown") }
    end
    return out
end

-- the raid groups and who sits on their buttons
function D.Raid()
    local S = ns.Secure
    local out = { holderShown = S and S.raidHolder and read(S.raidHolder, "IsShown") or false, groups = {} }
    for _, rec in ipairs(ns.raidViews or {}) do
        local g = out.groups[rec.group] or {}
        out.groups[rec.group] = g
        g[rec.slot] = { unit = rec.unit, shown = read(rec.button, "IsShown") }
    end
    return out
end

function D.State()
    local S = ns.Secure
    local stats = Kit.Stats()
    local overlap = ns.Plates and ns.Plates.OverlapCVar() or nil
    return {
        started = ns.started and true or false,
        configured = S and S.configured or false,
        laidOut = S and S.laidOut or false,
        visibility = S and S.visibilityApplied or false,
        locked = ns.db and ns.db.locked,
        editing = ns.EditMode and ns.EditMode.editing or false,
        waitingAfterCombat = stats.afterCombat,
        clickCaster = S and S.ClickCasterPresent() or false,
        kick = ns.Castbar and ns.Castbar.Describe() or nil,
        blizzard = ns.Blizzard and ns.Blizzard.Describe() or nil,
        plates = ns.Plates and ns.Plates.Describe() or nil,
        overlapCVar = overlap,
        cvars = ns.db and ns.db.cvars or nil,
        flushes = ns.Events and ns.Events.flushes or 0,
    }
end

Kit.Dev.Register("EzWoW-UnitFrames", {
    api = 1,
    Windows = function() return { "EzWoWUnitFramesConfig", "EzWoWUnitFramesDonate" } end,
    Slash = function() return { "EZWOWUNITFRAMES" } end,
    Frames = D.Frames,
    Auras = D.Auras,
    Party = D.Party,
    Raid = D.Raid,
    State = D.State,
})

-----------------------------------------------------------------------------
-- /ezuf mouse : for 10 seconds, what is under the mouse and whether the game
-- sees a "mouseover" unit there (to find what blocks mouseover casting)
-----------------------------------------------------------------------------
local function frameLabel(frame)
    if not frame then return "-" end
    local parts = {}
    local cur = frame
    for _ = 1, 4 do
        if not cur then break end
        local name = Kit.Str(read(cur, "GetName"))
        local label = name or Kit.Str(read(cur, "GetObjectType")) or "?"
        if Kit.Bool(read(cur, "IsMouseEnabled")) then label = label .. "*" end
        parts[#parts + 1] = label
        cur = read(cur, "GetParent")
    end
    return table.concat(parts, " < ")
end

local function flag(fn, ...)
    if type(fn) ~= "function" then return "?" end
    local ok, v = pcall(fn, ...)
    if not ok or Kit.IsSecret(v) then return "?" end
    return tostring(v)
end

function D.WatchMouseFocus()
    local ticks, ticker = 0, nil
    ns.Print("mouse check: 10 s (* = takes the mouse)")
    ticker = C_Timer.NewTicker(1, function()
        ticks = ticks + 1
        local focus
        if type(GetMouseFoci) == "function" then
            local list = P.Raw(GetMouseFoci)
            focus = type(list) == "table" and list[1] or nil
        elseif type(GetMouseFocus) == "function" then
            focus = P.Raw(GetMouseFocus)
        end
        local over = P.Exists("mouseover") == true
        local name = over and Kit.Str(P.Raw(UnitName, "mouseover")) or ""
        local info = ""
        if over then
            info = string.format(" help=%s dead=%s visible=%s connected=%s phase=%s pvp=%s",
                flag(UnitCanAssist, "player", "mouseover"), flag(UnitIsDeadOrGhost, "mouseover"),
                flag(UnitIsVisible, "mouseover"), flag(UnitIsConnected, "mouseover"),
                flag(UnitPhaseReason, "mouseover"), flag(UnitIsPVP, "mouseover"))
        end
        ns.Print(string.format("%d) mouseover=%s %s%s | %s", ticks, tostring(over), name, info, frameLabel(focus)))
        if ticks >= 10 then ticker:Cancel() end
    end)
end
ns.WatchMouseFocus = D.WatchMouseFocus
