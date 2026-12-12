--===========================================================================
-- EzWoW - Unit Frames
-- Modules/Main.lua : start at PLAYER_LOGIN, and the calls the settings use
--===========================================================================
local _, ns = ...
local Kit = ns.Kit
local pairs, ipairs = pairs, ipairs

-- PLAYER_LOGIN (also after a /reload in combat: the frames are made now; what
-- is protected is set at once, or when that combat ends)
function ns.Start()
    if ns.started then return end
    ns.started = true
    ns.Auras.Supported()
    ns.Secure.Create()
    ns.Events.Start()
    ns.Roles.Start()
    Kit.AfterCombat("EzWoWUF.secure", ns.Secure.ApplyAll)
    ns.Blizzard.Apply()
    ns.Blizzard.ApplyCastbar()
    ns.Plates.Start()
    ns.built = true
end

-- every shown frame drawn again (settings, language); hidden ones are drawn
-- in full when they show
function ns.RefreshAll()
    if not ns.started then return end
    ns.Readiness.RefreshLabels()
    for _, rec in ipairs(ns.viewList) do
        if rec.content and rec.content:IsVisible() then ns.Paint.Full(rec) end
    end
    ns.EditMode.Refresh()
end

-- sizes, scale, positions, party layout (protected: after combat)
function ns.ApplyLayout()
    if not ns.started then return end
    ns.NoteCombatLater()
    Kit.AfterCombat("EzWoWUF.layout", ns.Secure.Layout)
    -- what is not protected follows now
    for _, rec in ipairs(ns.viewList) do
        if rec.auraRow then ns.Auras.ApplyRow(rec) end
        if rec.partyDebuffs or rec.partyBuffs or rec.raidBuffs then ns.Auras.ApplyParty(rec) end
    end
    if ns.Blizzard.totemsRescued then Kit.AfterCombat("EzWoWUF.totems", ns.Blizzard.PlaceTotems) end
    ns.EditMode.Refresh()
end

-- buff / debuff rows: filters, counts, shown (not protected: at once)
function ns.ApplyAuras()
    if not ns.started then return end
    for _, rec in ipairs(ns.viewList) do
        if rec.auraRow then ns.Auras.ApplyRow(rec) end
        if rec.partyDebuffs or rec.partyBuffs or rec.raidBuffs then ns.Auras.ApplyParty(rec) end
    end
    ns.RefreshAll()
end

-- the raid frames' look (power bar on / off): plain frames, at once
function ns.ApplyRaidLook()
    if not ns.started then return end
    for _, rec in ipairs(ns.raidViews) do ns.Paint.Layout(rec) end
    ns.RefreshAll()
end

-- frames on / off, party in raids (protected: after combat; a frame turned
-- off in combat stays as it is until then, never a see-through frame that
-- still takes the mouse)
function ns.ApplyVisibility()
    if not ns.started then return end
    ns.NoteCombatLater()
    Kit.AfterCombat("EzWoWUF.visibility", ns.Secure.Visibility)
    ns.EditMode.Refresh()
end

function ns.ResetPositions()
    if not ns.started then return end
    ns.NoteCombatLater()
    for key in pairs(ns.db.positions) do ns.db.positions[key] = nil end
    for key in pairs(ns.db.frameScales) do ns.db.frameScales[key] = nil end
    Kit.AfterCombat("EzWoWUF.positions", ns.Secure.ApplyPositions)
    ns.EditMode.Follow()
end

function ns.SetLocked(locked)
    if not ns.started then return end
    ns.EditMode.SetLocked(locked)
end

function ns.HideBlizzardFrames()
    if not ns.started then return end
    ns.NoteCombatLater()
    ns.Blizzard.Apply()
end

-- my cast bar on / off (or the player frame): the game's bar put away or
-- brought back after combat, the totem bar above ours, the bar drawn now
function ns.ApplyCastbar()
    if not ns.started then return end
    ns.Blizzard.ApplyCastbar()
    if ns.Blizzard.totemsRescued then Kit.AfterCombat("EzWoWUF.totems", ns.Blizzard.PlaceTotems) end
    ns.RefreshAll()
end

function ns.UpdatePowerTicker()
    if not ns.started then return end
    ns.ClassBar.WatchTicker()
    ns.Events.MarkKey("player", "extras")
end

function ns.RefreshNameplates()
    if not ns.started then return end
    ns.Plates.Refresh()
end

function ns.ApplyFriendlyCVars()
    if not ns.started then return end
    ns.Plates.ApplyCVars()
end

function ns.DescribeTargetPlate()
    ns.Plates.DescribeTargetPlate()
end
