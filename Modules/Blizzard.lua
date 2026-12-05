--===========================================================================
-- EzWoW - Unit Frames
-- Modules/Blizzard.lua : hiding the game's own unit frames (option
--                        hideBlizzard) without losing what they carried
--===========================================================================
-- * A frame is parked under a hidden frame of ours, out of combat, with its
--   events off (the raid-style party frame and the raid frames keep their
--   events: they share their code). The raid frames' side panel (raid tools:
--   ready check, markers) stays. If the game gives it another parent later,
--   it is parked again on a later frame (never inside the game's own call,
--   never while Edit Mode is open, never in combat).
-- * The shaman totem bar belongs to the player frame: it is moved next to our
--   player frame first, so totem timers (and right-click to destroy) stay.
-- * Hunter pet happiness comes back on our pet frame (Modules/ClassBar.lua).
-- * The target-select sounds came from the target frame: played here.
-- * The game's cast bar is put away while our player frame shows its own
--   (option playerCastbar, on its own, not part of hideBlizzard). Its events
--   stay, so turning ours off brings it back at once, without /reload.
-- * With the gamepad UI on, the game opens the target menu on its own target
--   frame: that one stays, see-through, without events, and with the mouse
--   off for it and everything in it (what can't be seen takes no mouse).
-- Nothing is written on the game's frames; our records are side tables.
local _, ns = ...
local Kit, P = ns.Kit, ns.P
local type, pairs, ipairs, pcall, select, setmetatable = type, pairs, ipairs, pcall, select, setmetatable

local B = {}
ns.Blizzard = B

local hiddenParent = CreateFrame("Frame")
hiddenParent:Hide()
B.hiddenParent = hiddenParent

local parked = setmetatable({}, { __mode = "k" })     -- frame -> true
local hooked = setmetatable({}, { __mode = "k" })     -- frame -> true (SetParent watched)
B.parked = parked

local function usable(frame)
    if type(frame) ~= "table" then return false end
    if frame.IsForbidden then
        local ok, forbidden = pcall(frame.IsForbidden, frame)
        if not ok or Kit.Bool(forbidden) ~= false then return false end
    end
    return true
end

local function editModeOpen()
    local em = _G.EditModeManagerFrame
    if type(em) ~= "table" or type(em.IsShown) ~= "function" then return false end
    local ok, shown = pcall(em.IsShown, em)
    return ok and Kit.Bool(shown) == true
end

local reparkTimer = false
local repark

local function reparkLater()
    if reparkTimer then return end
    reparkTimer = true
    C_Timer.After(1, function()
        reparkTimer = false
        repark()
    end)
end

repark = function()
    if Kit.InCombat() then
        Kit.AfterCombat("EzWoWUF.repark", repark)
        return
    end
    if editModeOpen() then
        reparkLater()
        return
    end
    for frame in pairs(parked) do
        local ok, parent = pcall(frame.GetParent, frame)
        if ok and parent ~= hiddenParent then pcall(frame.SetParent, frame, hiddenParent) end
    end
end

-- (the game's call has finished when this runs: one frame later)
local function onSetParent(frame, parent)
    if parked[frame] and parent ~= hiddenParent then Kit.Defer("EzWoWUF.repark", repark) end
end

-- out of combat only (called through Kit.AfterCombat)
local function park(frame, keepEvents)
    if not usable(frame) then return false end
    if not keepEvents then pcall(frame.UnregisterAllEvents, frame) end
    local hide = frame.HideBase or frame.Hide
    pcall(hide, frame)
    pcall(frame.SetParent, frame, hiddenParent)
    parked[frame] = true
    if not hooked[frame] and type(hooksecurefunc) == "function" then
        hooked[frame] = true
        pcall(hooksecurefunc, frame, "SetParent", onSetParent)
    end
    return true
end
B.Park = park

-- bars under the player frame with events of their own: events off only
local QUIET_CHILDREN = { "PlayerFrameAlternateManaBar", "AlternatePowerBar" }

-----------------------------------------------------------------------------
-- Totem bar (shaman): moved over our player frame before the player frame goes
-----------------------------------------------------------------------------
local totemHost

local function placeTotems()
    local tf = _G.TotemFrame
    local player = ns.views and ns.views.player
    if not (totemHost and usable(tf) and player) then return end
    totemHost:ClearAllPoints()
    local x = (player.portrait and ns.db.portraits) and (ns.FrameHeight(ns.SIZES.big) + 2) or 0
    -- above my cast bar when that is on (it uses the space over the frame)
    local y = 3
    if ns.db.playerCastbar and player.castbar then y = y + (Kit.Num(player.castbar:GetHeight()) or 16) + 4 end
    totemHost:SetPoint("BOTTOMLEFT", player.content, "TOPLEFT", x, y)
    pcall(tf.ClearAllPoints, tf)
    pcall(tf.SetPoint, tf, "BOTTOMLEFT", totemHost, "BOTTOMLEFT", 0, 0)
end
B.PlaceTotems = placeTotems

local function totemsMoved()
    -- the bar laid itself out again: back over our frame (a protected bar waits for the end of combat)
    local tf = _G.TotemFrame
    local okP, protected = pcall(tf.IsProtected, tf)
    if Kit.InCombat() and (not okP or Kit.Bool(protected) ~= false) then
        Kit.AfterCombat("EzWoWUF.totems", placeTotems)
    else
        placeTotems()
    end
end

local function rescueTotems()
    local tf = _G.TotemFrame
    if not usable(tf) then return end
    if not totemHost then
        totemHost = CreateFrame("Frame", nil, UIParent)
        totemHost:SetSize(1, 1)
        B.totemHost = totemHost
    end
    pcall(tf.SetParent, tf, totemHost)
    placeTotems()
    if not B.totemHooked and type(hooksecurefunc) == "function" then
        B.totemHooked = true
        if type(tf.Update) == "function" then pcall(hooksecurefunc, tf, "Update", totemsMoved) end
    end
    B.totemsRescued = true
end

-----------------------------------------------------------------------------
-- Target frame: sounds, gamepad menu owner
-----------------------------------------------------------------------------
-- what can't be seen takes no mouse: the kept frame and everything in it
-- (out of combat: called through Kit.AfterCombat)
local function muteAll(frame, depth)
    if not usable(frame) then return end
    pcall(frame.EnableMouse, frame, false)
    if depth <= 0 then return end
    local ok, n = pcall(function(f) return select("#", f:GetChildren()) end, frame)
    if not ok then return end
    for i = 1, n do
        local child = select(i, frame:GetChildren())
        muteAll(child, depth - 1)
    end
end

local function keepTargetForMenu(tf)
    if not usable(tf) then return end
    pcall(tf.UnregisterAllEvents, tf)
    pcall(tf.SetAlpha, tf, 0)
    muteAll(tf, 4)
    B.targetKept = true
end

local function sound(kit)
    local id = type(SOUNDKIT) == "table" and SOUNDKIT[kit]
    if id and type(PlaySound) == "function" then pcall(PlaySound, id) end
end

-- PLAYER_TARGET_CHANGED: the sounds the hidden target frame would have played
function B.TargetSound()
    if not B.targetHidden then return end
    local pim = C_PlayerInteractionManager
    if type(pim) == "table" and type(pim.IsReplacingUnit) == "function" and P.Bool(pim.IsReplacingUnit) == true then return end
    if P.Exists("target") == true then
        if P.Bool(UnitIsEnemy, "target", "player") == true then
            sound("IG_CREATURE_AGGRO_SELECT")
        elseif P.Bool(UnitIsFriend, "player", "target") == true then
            sound("IG_CHARACTER_NPC_SELECT")
        else
            sound("IG_CREATURE_NEUTRAL_SELECT")
        end
    elseif not B.targetKept and P.Bool(IsTargetLoose) ~= true then
        sound("INTERFACE_SOUND_LOST_TARGET_UNIT")
    end
end

-----------------------------------------------------------------------------
-- The game's cast bar: away while my own shows over our player frame
-----------------------------------------------------------------------------
local castParent   -- where the game's bar was before we put it away

local function gameCastbar()
    local bar = _G.PlayerCastingBarFrame or _G.CastingBarFrame
    if usable(bar) then return bar end
    return nil
end

-- out of combat only (called through Kit.AfterCombat)
local function applyCastbar()
    local db = ns.db
    local bar = gameCastbar()
    if not (db and bar) then return end
    if db.playerCastbar and db.enabled.player then
        if not parked[bar] then
            local ok, parent = pcall(bar.GetParent, bar)
            castParent = ok and parent or nil
            park(bar, true)
            B.castbarAway = true
        end
    elseif parked[bar] then
        parked[bar] = nil
        -- back where it was (on the screen itself when that frame is put away too)
        local parent = castParent
        if not usable(parent) or parent == hiddenParent or parked[parent] then parent = UIParent end
        pcall(bar.SetParent, bar, parent)
        B.castbarAway = false
    end
end

function B.ApplyCastbar()
    Kit.AfterCombat("EzWoWUF.castbar", applyCastbar)
end

-----------------------------------------------------------------------------
-- The raid-style party frame (interface option) may be made later
-----------------------------------------------------------------------------
local function hideCompactParty()
    local db = ns.db
    if not (db and db.hideBlizzard and db.enabled.party) then return end
    if type(_G.CompactPartyFrame) ~= "table" then return end
    Kit.AfterCombat("EzWoWUF.compactParty", function() park(_G.CompactPartyFrame, true) end)
end

local function hookCompactParty()
    if B.compactHooked or type(_G.CompactPartyFrame_Generate) ~= "function" then return end
    B.compactHooked = true
    hooksecurefunc("CompactPartyFrame_Generate", hideCompactParty)
end

-- The game's raid frames (their addon may load after ours): only the frames,
-- the side panel with the raid tools stays.
local function hideCompactRaid()
    local db = ns.db
    if not (db and db.hideBlizzard and db.enabled.raid) then return end
    if type(_G.CompactRaidFrameContainer) ~= "table" then return end
    Kit.AfterCombat("EzWoWUF.compactRaid", function() park(_G.CompactRaidFrameContainer, true) end)
end
B.HideCompactRaid = hideCompactRaid

local function watchRaidAddon()
    if B.raidWatched then return end
    B.raidWatched = true
    Kit.On(B, "ADDON_LOADED", function(_, _, name)
        if name == "Blizzard_CompactRaidFrames" then hideCompactRaid() end
    end)
end

-----------------------------------------------------------------------------
-- Apply (the option, or a frame turned on). Turning it off needs /reload.
-----------------------------------------------------------------------------
local function apply()
    local db = ns.db
    if not db.hideBlizzard then return end
    local gamepad = ns.GamePad and type(ns.GamePad.IsActive) == "function" and ns.GamePad.IsActive() or false
    if db.enabled.player and not parked[_G.PlayerFrame] then
        rescueTotems()
        for _, name in ipairs(QUIET_CHILDREN) do
            local child = _G[name]
            if usable(child) then pcall(child.UnregisterAllEvents, child) end
        end
        park(_G.PlayerFrame)
    end
    if db.enabled.target then
        if gamepad then
            keepTargetForMenu(_G.TargetFrame)
        else
            park(_G.TargetFrame)
        end
        park(_G.TargetFrameToT)
        B.targetHidden = true
    end
    if db.enabled.focus then park(_G.FocusFrame) end
    if db.enabled.pet then park(_G.PetFrame) end
    if db.enabled.party then
        park(_G.PartyFrame)
        for i = 1, 4 do park(_G["PartyMemberFrame" .. i]) end
    end
end

function B.Apply()
    if not ns.db or not ns.db.hideBlizzard then return end
    Kit.AfterCombat("EzWoWUF.blizzard", apply)
    hookCompactParty()
    hideCompactParty()
    watchRaidAddon()
    hideCompactRaid()
end

function B.Describe()
    local names = {}
    for frame in pairs(parked) do
        local ok, name = pcall(frame.GetName, frame)
        name = ok and Kit.Str(name) or nil
        if name then names[#names + 1] = name end
    end
    table.sort(names)
    return { parked = names, totemsRescued = B.totemsRescued and true or false,
        targetKept = B.targetKept and true or false, castbarAway = B.castbarAway and true or false }
end
