--===========================================================================
-- EzWoW - Unit Frames
-- Modules/Roles.lua : tank / healer / damage of the members of my group, in and out of dungeons
--===========================================================================
-- The game gives roles only in groups of its dungeon finder, after a role check or when they were set in the
-- party menu; most groups made outside have none (2026-12-04 user: "파장 표시 탱커 힐러 표시 딜 표시 던전
-- 안이나 밖에서 파티원들"). The role mark of a group member (Paint.Icons), the first that knows:
--   1. the game's role (painted by Paint, also when it is secret)
--   2. what the member's own EzWoW - Unit Frames says in the group (addon message: its game role, else the
--      role of its talents)
--   3. its talents: the tree with the most points gives the role. Mine are read directly; another member's
--      come from an inspect request: never in combat, never while an inspect window is open, one request at
--      a time and at least 1.1 s after anyone's request; the answer is read only when the last request and the
--      last answer are both that member's (the tooltip addon and the inspect window ask too)
--   4. its class alone: rogues, hunters, mages and warlocks deal damage
-- Feral druids tank while their power is rage (bear form) and deal damage while it is energy; the last one
-- seen stays. Roles learned are kept per character (GUID) for 7 days, so a /reload shows them at once.
local _, ns = ...
local Kit, P = ns.Kit, ns.P
local type, pairs, ipairs, pcall, tostring, next = type, pairs, ipairs, pcall, tostring, next
local max, min, floor = math.max, math.min, math.floor

local R = {}
ns.Roles = R

R.PREFIX = "EzWoWUFRole"   -- (16 characters at most)
R.MIN_GAP = 1.1            -- seconds between two inspect requests of anyone (the server drops faster ones)
R.WAIT = 3                 -- seconds an answer may take
R.RETRY = 30               -- a member whose answer did not come is asked again after this
R.TRIES = 3                -- requests per member and session at most
R.KEEP = 7 * 24 * 3600     -- seconds a learned role is kept
R.MAX_KEPT = 300
R.SAY_GAP = 10             -- seconds between two of my messages with the same role

local PURE_DAMAGE = { ROGUE = true, HUNTER = true, MAGE = true, WARLOCK = true }
-- the three talent trees, left to right -> role ("FERAL": by form)
local TREE_ROLES = {
    WARRIOR = { "DAMAGER", "DAMAGER", "TANK" },
    PALADIN = { "HEALER", "TANK", "DAMAGER" },
    PRIEST  = { "HEALER", "HEALER", "DAMAGER" },
    SHAMAN  = { "DAMAGER", "DAMAGER", "HEALER" },
    DRUID   = { "DAMAGER", "FERAL", "HEALER" },
}
R.TREE_ROLES = TREE_ROLES
local SHORT = { TANK = "T", HEALER = "H", DAMAGER = "D", FERAL = "F" }
local LONG = { T = "TANK", H = "HEALER", D = "DAMAGER", F = "FERAL" }
local GAME_ROLES = { TANK = true, HEALER = true, DAMAGER = true }

local S = {
    queue = {},        -- guid -> unit token: talents wanted
    tries = {},        -- guid -> requests sent this session
    askedAt = {},      -- guid -> time of our last request that got no answer
    pending = nil,     -- { guid, unit, sentAt }: our request on its way
    lastSend = -100,   -- the last request (anyone's)
    reqGUID = nil,     -- whose data the last request asked for
    readyGUID = nil,   -- whose data the last answer brought
    timerAt = nil,     -- when the next R.Pump timer fires
    gameRole = {},     -- guid -> the game's role when it was last readable
    byToken = {},      -- unit token -> role shown last (while the GUID can't be read)
    members = {},      -- guid -> true: the group when I last spoke
    said = nil, saidAt = -100,
    own = nil, ownAt = -100,
    sends = 0,         -- requests sent from here (tests, developer check)
}
R.state = S

local function now() return GetTime() end

local function epoch()
    local t = type(GetServerTime) == "function" and Kit.Num(GetServerTime()) or nil
    if not t and type(time) == "function" then t = Kit.Num(time()) end
    return t or 0
end

local function field(t, k)
    local ok, v = pcall(function() return t[k] end)
    if ok then return v end
    return nil
end

local function clear(t) for k in pairs(t) do t[k] = nil end end

local function refresh()
    if ns.Events and ns.Events.MarkAll then ns.Events.MarkAll("icons") end
    if ns.Plates and ns.Plates.RefreshRoles then ns.Plates.RefreshRoles() end
end

local function enabled()
    return ns.db ~= nil and ns.db.roleIcons ~= false
end

-----------------------------------------------------------------------------
-- Kept roles (EzWoW_UnitFramesDB.roles: guid -> { r = role, t = when, f = feral form role })
-----------------------------------------------------------------------------
local function store()
    local db = ns.db
    if not db then return nil end
    if type(db.roles) ~= "table" then db.roles = {} end
    return db.roles
end

local function kept(guid)
    local list = store()
    local e = list and guid and list[guid]
    if type(e) ~= "table" or not LONG[SHORT[e.r] or ""] then return nil end
    if epoch() - (Kit.Num(e.t) or 0) > R.KEEP then
        list[guid] = nil
        return nil
    end
    return e
end

local function keep(guid, role)
    local list = store()
    if not (list and guid and SHORT[role]) then return end
    local e = list[guid]
    if type(e) ~= "table" then
        local n = 0
        for _ in pairs(list) do n = n + 1 end
        if n >= R.MAX_KEPT then
            -- the oldest go first
            local oldest, at
            for g, x in pairs(list) do
                local t = type(x) == "table" and Kit.Num(x.t) or 0
                if not at or t < at then oldest, at = g, t end
            end
            if oldest then list[oldest] = nil end
        end
        e = {}
        list[guid] = e
    end
    local changed = e.r ~= role
    e.r, e.t = role, epoch()
    return changed
end

-- (load) old and broken entries go
function R.Prune()
    local list = store()
    if not list then return end
    local limit = epoch() - R.KEEP
    for g, e in pairs(list) do
        if type(g) ~= "string" or type(e) ~= "table" or not SHORT[e.r] or (Kit.Num(e.t) or 0) < limit then
            list[g] = nil
        end
    end
end

-----------------------------------------------------------------------------
-- Talents: the points in the three trees (Forever: one trait tree per class holding the three Classic trees
-- side by side; clients without trait trees: the Classic talent tabs)
-----------------------------------------------------------------------------
local MAX_POINTS = 51

local function maxPoints(unit)
    local level = unit and P.Num(UnitLevel, unit)
    if level and level > 0 then return max(0, min(MAX_POINTS, level - 9)) end
    return MAX_POINTS
end

local function readTabs(isInspect)
    if type(GetNumTalentTabs) ~= "function" or type(GetTalentTabInfo) ~= "function" then return nil end
    local tabs = P.Num(GetNumTalentTabs, isInspect)
    if not tabs or tabs < 1 then return nil end
    local pts, names = { 0, 0, 0 }, {}
    for tab = 1, min(tabs, 3) do
        local ok, a1, a2, a3, _, a5 = pcall(GetTalentTabInfo, tab, isInspect)
        if ok and a1 ~= nil and not (Kit.IsSecret(a1) or Kit.IsSecret(a2) or Kit.IsSecret(a3) or Kit.IsSecret(a5)) then
            local name, spent
            if type(a1) == "number" then
                name, spent = a2, Kit.Num(a5) or 0
            else
                name, spent = a1, Kit.Num(a3) or 0
            end
            if spent == 0 and type(GetNumTalents) == "function" and type(GetTalentInfo) == "function" then
                local n = P.Num(GetNumTalents, tab, isInspect) or 0
                for i = 1, n do
                    local okI, r1, _, _, _, r5 = pcall(GetTalentInfo, tab, i, isInspect)
                    if okI then
                        if type(r1) == "table" then
                            spent = spent + (Kit.Num(field(r1, "rank")) or 0)
                        else
                            spent = spent + (Kit.Num(r5) or 0)
                        end
                    end
                end
            end
            pts[tab] = spent
            names[tab] = Kit.Str(name)
        end
    end
    return pts, names
end

local function rankSpent(configID, nodeID, info, isInspect)
    if Kit.Bool(info.isVisible) ~= true then return 0 end
    local enum = Enum and Enum.TraitNodeType
    if enum and info.type == enum.SubTreeSelection then return 0 end
    if Kit.Bool(info.isFree) then return 0 end
    local bought = Kit.Num(info.ranksPurchased)
    if bought then return max(0, bought) end
    local rank = 0
    local committed = info.entryIDsWithCommittedRanks
    if type(committed) == "table" and committed[1] ~= nil then
        rank = Kit.Num(info.activeRank) or Kit.Num(info.currentRank) or 0
    elseif isInspect then
        rank = Kit.Num(info.currentRank) or Kit.Num(info.activeRank)
            or (type(info.activeEntry) == "table" and Kit.Num(info.activeEntry.rank)) or 0
    end
    if rank > 0 and C_Traits.GetNodeCost then
        local ok, costs = pcall(C_Traits.GetNodeCost, configID, nodeID)
        if ok and type(costs) == "table" and costs[1] == nil then return 0 end
    end
    return rank
end

-- column positions -> the two splits between the three trees (the wide gaps)
local function splits(xs)
    if #xs < 3 then
        local lo, hi = xs[1], xs[#xs]
        local span = max(1, hi - lo)
        return lo + span / 3, lo + 2 * span / 3
    end
    local gaps, sorted = {}, {}
    for i = 1, #xs - 1 do
        gaps[i] = xs[i + 1] - xs[i]
        sorted[i] = gaps[i]
    end
    table.sort(sorted)
    local typical = sorted[max(1, floor((#sorted + 1) / 2))]
    local cut = {}
    if typical and typical > 0 then
        for i = 1, #gaps do
            if gaps[i] >= typical * 2.5 then
                cut[#cut + 1] = xs[i]
                if #cut == 2 then break end
            end
        end
    end
    if #cut == 2 then return cut[1], cut[2] end
    return xs[max(1, floor(#xs / 3))], xs[max(2, floor(2 * #xs / 3))]
end

local function treePoints(configID, treeID, isInspect)
    local ok, nodes = pcall(C_Traits.GetTreeNodes, treeID)
    if not ok or type(nodes) ~= "table" or nodes[1] == nil then return nil end
    local list, seen, xs = {}, {}, {}
    for _, nodeID in ipairs(nodes) do
        local okI, info = pcall(C_Traits.GetNodeInfo, configID, nodeID)
        if okI and type(info) == "table" and Kit.Bool(info.isVisible) == true and not info.subTreeID then
            local x = Kit.Num(info.posX) or 0
            if x > 0 then
                list[#list + 1] = { x = x, spent = rankSpent(configID, nodeID, info, isInspect) }
                if not seen[x] then
                    seen[x] = true
                    xs[#xs + 1] = x
                end
            end
        end
    end
    if not list[1] then return nil end
    table.sort(xs)
    local s1, s2 = splits(xs)
    local pts = { 0, 0, 0 }
    for _, node in ipairs(list) do
        local t = (node.x <= s1 and 1) or (node.x <= s2 and 2) or 3
        pts[t] = pts[t] + node.spent
    end
    return pts, #list
end

local function hasTraits()
    return type(C_Traits) == "table" and C_Traits.GetConfigInfo and C_Traits.GetTreeNodes and C_Traits.GetNodeInfo
end

-- one trait config -> points and the trees it holds (the class tree is the largest)
local function readConfig(configID, isInspect)
    if not configID or not hasTraits() then return nil end
    local ok, info = pcall(C_Traits.GetConfigInfo, configID)
    local trees = ok and type(info) == "table" and info.treeIDs
    if type(trees) ~= "table" or trees[1] == nil then return nil end
    local best, bestN = nil, 0
    for _, treeID in ipairs(trees) do
        local pts, n = treePoints(configID, treeID, isInspect)
        if pts and n > bestN then best, bestN = pts, n end
    end
    if not best then return nil end
    local key = {}
    for i, t in ipairs(trees) do key[i] = tostring(t) end
    return best, table.concat(key, ",")
end

local function ownConfigID()
    if type(C_ClassTalents) ~= "table" then return nil end
    return P.Num(C_ClassTalents.GetActiveConfigID)
end

-- my points, read now
function R.ReadOwn()
    if hasTraits() then
        local pts = readConfig(ownConfigID(), false)
        if pts and pts[1] + pts[2] + pts[3] <= maxPoints("player") then return pts end
    end
    local pts = readTabs(false)
    if pts and pts[1] + pts[2] + pts[3] <= maxPoints("player") then return pts end
    return nil
end

-- another player's points from the inspect data the client holds now (not ours sent back)
function R.ReadInspect(unit, class)
    local ownClass = Kit.Str(P.ClassToken("player"))
    local mine = R.ReadOwn()
    local function plausible(pts)
        local total = pts[1] + pts[2] + pts[3]
        if total <= 0 or total > maxPoints(unit) then return false end
        -- (some clients answer with the asking player's own talents)
        return not (class == ownClass and mine and mine[1] == pts[1] and mine[2] == pts[2] and mine[3] == pts[3])
    end
    if hasTraits() then
        local ownID = ownConfigID()
        local _, ownTrees = readConfig(ownID, false)
        local tc = Constants and Constants.TraitConsts
        local candidates = { (tc and tc.INSPECT_TRAIT_CONFIG_ID) or -1 }
        if type(C_ClassTalents) == "table" then
            local id = P.Num(C_ClassTalents.GetInspectConfigID)
            if id then candidates[#candidates + 1] = id end
        end
        local tried = {}
        for _, id in ipairs(candidates) do
            if not tried[id] and id ~= ownID then
                tried[id] = true
                local pts, trees = readConfig(id, true)
                if pts and plausible(pts) and not (class ~= ownClass and trees ~= nil and trees == ownTrees) then
                    return pts
                end
            end
        end
    end
    local pts, names = readTabs(true)
    if pts and plausible(pts) then
        if class ~= ownClass then
            local _, ownNames = readTabs(false)
            if ownNames and names[1] and ownNames[1] == names[1] and ownNames[2] == names[2] then return nil end
        end
        return pts
    end
    return nil
end

-- the tree with the most points (ties: the left one)
local function primary(a, b, c)
    if b > a and b >= c then return 2 end
    if c > a and c > b then return 3 end
    return 1
end

function R.TreeRole(class, pts)
    if PURE_DAMAGE[class] then return "DAMAGER" end
    local roles = TREE_ROLES[class]
    if not roles or not pts or pts[1] + pts[2] + pts[3] <= 0 then return nil end
    return roles[primary(pts[1], pts[2], pts[3])]
end

-- a feral druid's role now (rage: bear, energy: cat), else the last one seen
local function feral(unit, e)
    local pType = P.PowerType(unit)
    local role
    if pType == P.POWER_RAGE then role = "TANK" elseif pType == P.POWER_ENERGY then role = "DAMAGER" end
    if role then
        if e then e.f = role end
        return role
    end
    return e and GAME_ROLES[e.f or ""] and e.f or nil
end

-- my role from my talents (FERAL as it is), read again after 2 s
local function ownTalentRole()
    local t = now()
    if t - S.ownAt >= 2 then
        S.ownAt = t
        local class = Kit.Str(P.ClassToken("player"))
        S.own = class and R.TreeRole(class, R.ReadOwn()) or nil
    end
    return S.own
end

-----------------------------------------------------------------------------
-- Members
-----------------------------------------------------------------------------
local function isMe(unit) return P.Bool(UnitIsUnit, unit, "player") == true end

local function member(unit)
    if type(unit) ~= "string" or not P.InGroup() then return false end
    if isMe(unit) then return true end
    if P.Bool(UnitInParty, unit) == true then return true end
    return P.Num(UnitInRaid, unit) ~= nil
end

local GROUP_TOKENS = { "party1", "party2", "party3", "party4" }
for i = 1, 40 do GROUP_TOKENS[#GROUP_TOKENS + 1] = "raid" .. i end

-- the unit token of a member's GUID now
local function unitOf(guid, hint)
    if not guid then return nil end
    if hint and P.GUID(hint) == guid then return hint end
    local u = P.Str(UnitTokenFromGUID, guid)
    if u and P.GUID(u) == guid then return u end
    local raid = P.Bool(IsInRaid) == true
    for i, token in ipairs(GROUP_TOKENS) do
        if (i <= 4) ~= raid and P.GUID(token) == guid then return token end
    end
    if P.GUID("player") == guid then return "player" end
    return nil
end

-----------------------------------------------------------------------------
-- Inspect requests (one at a time, never in combat)
-----------------------------------------------------------------------------
local function canAsk(unit)
    if Kit.InCombat() then return false end
    if type(NotifyInspect) ~= "function" or type(CanInspect) ~= "function" then return false end
    local frame = _G.InspectFrame
    if frame and type(frame.IsShown) == "function" then
        local ok, shown = pcall(frame.IsShown, frame)
        if ok and Kit.Bool(shown) then return false end
    end
    local spells = _G.PlayerSpellsFrame
    if spells and type(spells.IsInspecting) == "function" then
        local ok, inspecting = pcall(spells.IsInspecting, spells)
        if ok and Kit.Bool(inspecting) then return false end
    end
    if P.Bool(CanInspect, unit) ~= true then return false end
    if P.Bool(UnitIsConnected, unit) == false then return false end
    return true
end

-- R.Pump again after sec (a sooner call than the one waiting gets its own timer)
local function later(sec)
    if not (C_Timer and C_Timer.After) then return end
    local at = now() + sec
    if S.timerAt and S.timerAt <= at + 0.01 then return end
    S.timerAt = at
    C_Timer.After(sec, function()
        if S.timerAt and now() + 0.001 >= S.timerAt then S.timerAt = nil end
        R.Pump()
    end)
end

-- the client holds this member's inspect data: their role
local function readNow(guid, unit)
    local class = Kit.Str(P.ClassToken(unit))
    local pts = class and R.ReadInspect(unit, class)
    if not pts then return false end
    S.queue[guid], S.askedAt[guid] = nil, nil
    local role = R.TreeRole(class, pts)
    if role and keep(guid, role) then refresh() end
    return true
end

function R.Pump()
    local t = now()
    local p = S.pending
    if p then
        if t - p.sentAt < R.WAIT then
            later(R.WAIT - (t - p.sentAt) + 0.05)
            return
        end
        if not p.equipment then S.askedAt[p.guid] = t end
        S.pending = nil
    end
    if next(S.queue) == nil then return end
    if Kit.InCombat() then
        Kit.AfterCombat("EzWoWUF.roles", R.Pump)
        return
    end
    local pick, pickUnit, waiting = nil, nil, false
    for guid, hint in pairs(S.queue) do
        local unit = unitOf(guid, hint)
        if not unit or kept(guid) or (S.tries[guid] or 0) >= R.TRIES then
            S.queue[guid] = nil
        elseif S.askedAt[guid] and t - S.askedAt[guid] < R.RETRY then
            waiting = true
        elseif canAsk(unit) then
            pick, pickUnit = guid, unit
            break
        else
            waiting = true          -- (out of range, offline, an inspect window open: later)
        end
    end
    if not pick then
        if waiting then later(5) end
        return
    end
    -- the client still holds this member's data (an earlier request of anyone's)
    if S.reqGUID == pick and S.readyGUID == pick and readNow(pick, pickUnit) then
        later(0.1)
        return
    end
    local gap = t - S.lastSend
    if gap < R.MIN_GAP then
        later(R.MIN_GAP - gap + 0.05)
        return
    end
    S.pending = { guid = pick, unit = pickUnit, sentAt = t }
    S.tries[pick] = (S.tries[pick] or 0) + 1
    S.sends = S.sends + 1
    pcall(NotifyInspect, pickUnit)
    later(R.WAIT + 0.05)
end

local function want(guid, unit)
    if S.queue[guid] or (S.tries[guid] or 0) >= R.TRIES then return end
    if (P.Num(UnitLevel, unit) or 0) < 10 then return end     -- (no talents before level 10)
    S.queue[guid] = unit
    later(0.5)
end

-- Use the same request slot and throttle as talents, even for a known role.
function R.RequestEquipment(guid, unit)
    local t = now()
    if S.pending or t - S.lastSend < R.MIN_GAP or P.GUID(unit) ~= guid or not canAsk(unit) then return false end
    S.pending = { guid = guid, unit = unit, sentAt = t, equipment = true }
    S.lastSend = t
    local ok = pcall(NotifyInspect, unit)
    if not ok then S.pending = nil; return false end
    later(R.WAIT + 0.05)
    return true
end

local function onReady(_, _, guid)
    guid = Kit.Str(guid)
    if not guid then return end
    -- an answer for an older request: a newer one is on its way
    if S.reqGUID and S.reqGUID ~= guid then return end
    if S.reqGUID == guid and ns.Readiness then ns.Readiness.Inspected(guid) end
    S.reqGUID, S.readyGUID = guid, guid
    local p = S.pending
    if (p and p.guid == guid and not p.equipment) or S.queue[guid] then
        local unit = unitOf(guid, p and p.unit or S.queue[guid])
        if unit and not readNow(guid, unit) then S.askedAt[guid] = now() end
    end
    if p and p.guid == guid then S.pending = nil end
    later(0.1)
end

-----------------------------------------------------------------------------
-- What my EzWoW - Unit Frames says in the group
-----------------------------------------------------------------------------
local function channel()
    local inst = _G.LE_PARTY_CATEGORY_INSTANCE
    if inst and P.Bool(IsInGroup, inst) == true then return "INSTANCE_CHAT" end
    if P.Bool(IsInRaid) == true then return "RAID" end
    if P.Bool(IsInGroup) == true then return "PARTY" end
    return nil
end

-- my role for the others: the game's, else my talents' (FERAL as it is: they look at my power)
local function ownSaid()
    local role = P.Str(UnitGroupRolesAssigned, "player")
    if GAME_ROLES[role or ""] then return role end
    return ownTalentRole()
end

function R.Say(force)
    if not enabled() then return end
    local ch = channel()
    local guid = P.GUID("player")
    local role = ownSaid()
    if not (ch and guid and role) then return end
    if Kit.InCombat() then
        Kit.AfterCombat("EzWoWUF.rolesay", function() R.Say(force) end)
        return
    end
    local t = now()
    if not force and role == S.said and t - S.saidAt < R.SAY_GAP then return end
    local info = C_ChatInfo
    if type(info) ~= "table" or type(info.SendAddonMessage) ~= "function" then return end
    if pcall(info.SendAddonMessage, R.PREFIX, "1," .. guid .. "," .. SHORT[role], ch) then
        S.said, S.saidAt = role, t
    end
end

local function onMessage(_, _, prefix, text)
    if prefix ~= R.PREFIX or not enabled() then return end
    text = Kit.Str(text)
    if not text or #text > 120 then return end
    local guid, r = text:match("^1,([%w%-]+),([THDF])$")
    if not guid or guid == P.GUID("player") or not unitOf(guid) then return end
    if keep(guid, LONG[r]) then refresh() end
    S.queue[guid] = nil
end

-- the group changed: new members hear my role
local function onRoster()
    clear(S.byToken)
    if not P.InGroup() then
        clear(S.members)
        return
    end
    local fresh = false
    local seen = {}
    for _, token in ipairs(GROUP_TOKENS) do
        local g = P.GUID(token)
        if g then
            seen[g] = true
            if not S.members[g] then fresh = true end
        end
    end
    S.members = seen
    if fresh and C_Timer and C_Timer.After then
        C_Timer.After(2, function() R.Say(true) end)
    end
end

local function onOwnTalents()
    S.ownAt = -100
    R.Say(false)
    refresh()
end

-----------------------------------------------------------------------------
-- Asked by Paint
-----------------------------------------------------------------------------
-- the game's role as last read for this unit's character: "NONE" / a role / nil (never readable)
function R.GameRole(unit)
    local guid = P.GUID(unit)
    return guid and S.gameRole[guid] or nil
end

function R.NoteGameRole(unit, role)
    local guid = P.GUID(unit)
    role = Kit.Str(role)
    if guid and role then S.gameRole[guid] = role end
end

-- the role found by this addon for a member of my group (the game gave none), or nil
function R.Of(unit)
    if not enabled() or not member(unit) then return nil end
    local guid = P.GUID(unit)
    if not guid then return S.byToken[unit] end          -- (a GUID that can't be read now)
    local class = Kit.Str(P.ClassToken(unit))
    local role
    if isMe(unit) then
        role = ownTalentRole()
        if role == "FERAL" then role = feral(unit, kept(guid)) end
    else
        local e = kept(guid)
        role = e and e.r
        if role == "FERAL" then role = feral(unit, e) end
        if not role and class and TREE_ROLES[class] and not e then want(guid, unit) end
    end
    if not role and PURE_DAMAGE[class or ""] then role = "DAMAGER" end
    S.byToken[unit] = role
    return role
end

function R.Start()
    R.Prune()
    if C_ChatInfo and type(C_ChatInfo.RegisterAddonMessagePrefix) == "function" then
        pcall(C_ChatInfo.RegisterAddonMessagePrefix, R.PREFIX)
    end
    Kit.On(R, "INSPECT_READY", onReady)
    Kit.On(R, "CHAT_MSG_ADDON", onMessage)
    Kit.On(R, "GROUP_ROSTER_UPDATE", onRoster)
    Kit.On(R, "PLAYER_ROLES_ASSIGNED", function() R.Say(false) end)
    -- (my talents; events a client lacks are left out by Kit.On)
    for _, event in ipairs({ "PLAYER_TALENT_UPDATE", "TRAIT_CONFIG_UPDATED", "ACTIVE_COMBAT_CONFIG_CHANGED",
                             "PLAYER_LEVEL_UP", "CHARACTER_POINTS_CHANGED" }) do
        Kit.On(R, event, onOwnTalents)
    end
    -- (a feral druid's form)
    Kit.OnUnit(R, "UNIT_DISPLAYPOWER", { "player", "party1", "party2", "party3", "party4" }, refresh)
    -- every inspect request (ours, the inspect window's, another addon's) changes whose data the client holds
    if type(NotifyInspect) == "function" then
        hooksecurefunc("NotifyInspect", function(unit)
            S.lastSend = now()
            local g = P.GUID(unit)
            if g ~= S.readyGUID then S.readyGUID = nil end
            S.reqGUID = g
        end)
    end
    if type(ClearInspectPlayer) == "function" then
        hooksecurefunc("ClearInspectPlayer", function() S.readyGUID, S.reqGUID = nil, nil end)
    end
    onRoster()
end

-- developer check
function R.Describe()
    local q = 0
    for _ in pairs(S.queue) do q = q + 1 end
    return { sends = S.sends, queued = q, pending = S.pending and S.pending.guid or nil, said = S.said }
end
