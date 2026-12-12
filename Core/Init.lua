--===========================================================================
-- EzWoW - Unit Frames
-- Core/Init.lua : namespace, palette, defaults, saved settings (numbered
--                 steps), small helpers and the load order
--===========================================================================
-- Three layers (see Modules/Secure.lua, Modules/Paint.lua):
--   1. the secure skeleton: unit buttons, the party group header and its
--      holder, made at PLAYER_LOGIN; attributes, sizes, points and unit
--      watch change only out of combat (Kit.AfterCombat);
--   2. a plain content frame inside every button: bars, texts, icons,
--      auras, cast bar, effects. It changes at any time, in combat too;
--   3. painters that draw a unit into the content (secret values go
--      straight into the game's display functions, never compared).
local ADDON_NAME, ns = ...
local Kit = ns.Kit
local type, pairs, ipairs, next, tostring, pcall = type, pairs, ipairs, next, tostring, pcall

_G.EzWoW_UnitFrames = ns

ns.ADDON_NAME = ADDON_NAME or "EzWoW-UnitFrames"
ns.TITLE = "EzWoW - Unit Frames"
ns.MEDIA_PATH = "Interface\\AddOns\\EzWoW-UnitFrames\\Media\\"
ns.DONATE_URL = "https://buymeacoffee.com/qqhrqqhr2"
ns.BAR_TEXTURE = "Interface\\Buttons\\WHITE8X8"

-----------------------------------------------------------------------------
-- EzWoW Style v1.0 palette (brand accent: amber #F2B45A)
-----------------------------------------------------------------------------
ns.Style = {
    bgPrimary   = { 0.071, 0.094, 0.122, 0.97 }, -- #12181F
    bgSecondary = { 0.114, 0.157, 0.192, 0.96 }, -- #1D2831
    bgInput     = { 0.047, 0.067, 0.086, 0.96 }, -- #0C1116
    bgHover     = { 0.160, 0.210, 0.260, 1.00 },
    bgAccent    = { 0.220, 0.170, 0.090, 0.96 },
    bgAccentHot = { 0.290, 0.220, 0.110, 1.00 },
    border      = { 0.204, 0.298, 0.357, 1.00 }, -- #344C5B
    textBody    = { 0.929, 0.957, 0.969, 1.00 }, -- #EDF4F7
    textMuted   = { 0.655, 0.725, 0.773, 1.00 }, -- #A7B9C5
    accent      = { 0.949, 0.706, 0.353, 1.00 }, -- #F2B45A
    accentHex   = "F2B45A",
    warning     = { 0.906, 0.486, 0.439, 1.00 }, -- #E77C70
    disabled    = { 0.388, 0.447, 0.482, 1.00 }, -- #63727B
    -- unit frame colours
    frameBg     = { 0.055, 0.075, 0.098, 0.90 },
    barBg       = { 0.030, 0.040, 0.050, 0.85 },
    health      = { 0.380, 0.780, 0.420, 1.00 },
    tapped      = { 0.550, 0.550, 0.550, 1.00 },
    dead        = { 0.450, 0.450, 0.450, 1.00 },
    mana        = { 0.310, 0.450, 0.850, 1.00 },
    castbar     = { 0.949, 0.706, 0.353, 1.00 },
    castLocked  = { 0.600, 0.620, 0.660, 1.00 },
    castChannel = { 0.420, 0.700, 0.950, 1.00 },
    kickReady   = { 1.000, 0.270, 0.200, 1.00 }, -- interrupt warning: my interrupt ready (or none)
    kickCooldown = { 0.620, 0.560, 0.950, 1.00 }, -- interrupt warning: my interrupt not ready
    threat      = { { 1.0, 1.0, 0.47 }, { 1.0, 0.6, 0.0 }, { 1.0, 0.0, 0.0 } },
    -- monster rank: border and mark colours (elite, rare, boss)
    rankGold    = { 1.000, 0.820, 0.250, 1.00 },
    rankSilver  = { 0.780, 0.820, 0.880, 1.00 },
    rankRed     = { 0.920, 0.200, 0.160, 1.00 },
}

-- frame keys in display order
ns.FRAME_KEYS = { "player", "target", "targettarget", "focus", "pet", "party", "raid" }
-- the five frames with a fixed unit
ns.SINGLE_KEYS = { "player", "target", "targettarget", "focus", "pet" }

ns.DEFAULTS = {
    language      = "auto",
    scale         = 1.0,
    locked        = true,
    enabled       = { player = true, target = true, targettarget = true, focus = true, pet = true, party = true, raid = true },
    healthText    = "curpct",   -- big frames + focus
    smallText     = "percent",  -- target of target, pet
    partyText     = "percent",
    raidText      = "deficit",  -- raid frames: missing health only (blank at full health)
    classColor    = true,
    portraits     = true,
    playerCastbar = true,     -- my own cast bar over the player frame (the game's cast bar is hidden while it's on)
    targetCastbar = true,
    focusCastbar  = true,
    targetAuras   = true,
    playerAuras   = true,
    onlyMyDebuffs = false,
    comboPoints   = true,
    druidMana     = true,
    powerTicks    = true,
    partyInRaid   = false,
    partyDebuffs  = true,
    partyBuffs    = true,     -- one row of buffs under each party member
    partyHorizontal = false,  -- party members side by side instead of stacked
    partyShowPlayer = true,   -- me in the party frames too (while in a group)
    partyRoleOrder = true,    -- party slots: tank, healer, then the rest
    raidDebuffs   = true,     -- raid frames: debuff icons and a dispel-colour edge
    raidPower     = true,     -- raid frames: a thin mana / energy / rage bar
    raidHorizontal = false,   -- raid groups in rows (members side by side) instead of columns
    raidBuffs     = true,     -- raid frames: my heals over time and shields
    readyWarnMinutes = 3,    -- highlight food/flask timers at or below this many minutes; 0 disables it
    roleIcons     = true,     -- tank / healer / damage marks of group members, also without game roles (talents, class)
    healPrediction = true,    -- incoming heals and shields continue the health fill
    bigMyAuras    = true,     -- my own auras on the target drawn larger
    rangeFade     = true,
    threatBorder  = true,
    classification = true,    -- elite / rare / boss: border colour + mark by the name (target, focus, target of target)
    healthFX      = true,
    hitFX         = true,     -- hit/heal trails and flashes (with healthFX)
    hideBlizzard  = true,
    nameplates    = true,
    plateCastbar  = true,
    plateDebuffs  = true,
    plateThreat   = true,
    plateTankMode = false,
    plateFadeOthers = true,
    plateQuest    = true,
    plateClassification = true, -- elite / rare / boss on enemy plates: mark by the name + border colour
    kickWarn      = true,    -- warn about interruptible enemy casts (plates, target, focus)
    kickTargetOnly = false,   -- nameplates: only my target and focus
    kickSound     = false,    -- a sound when such a cast starts
    friendlyPlates = "name",  -- friendly nameplates: "default" (game look), "name", "bar" (name + thin bar)
    plateFriendlyGuild = true, -- a friendly player's guild as a small line under the name
    plateFriendlyNPCs = true, -- friendly NPCs in our look too (with their title)
    plateFriendlyPets = true, -- players' pets and guardians in our look too (with their owner)
    plateFriendlyIcons = true, -- a small icon by friendly names: class, pet, NPC service
    friendlyHideInstance = false, -- hide friendly nameplates inside instances (game setting)
    plateOverlap  = true,     -- nameplates stay over their units instead of stacking upward (game setting)
    cvarBackup    = {},       -- (until 2026-12) the player's values of game settings we changed; see cvars
    plateScale    = 1.0,
    positions     = {},
}

local TEXT_MODES = { curpct = true, both = true, current = true, percent = true, deficit = true, none = true }
ns.TEXT_MODES = { "curpct", "both", "current", "percent", "deficit", "none" }
local FRIENDLY_MODES = { default = true, name = true, bar = true }
ns.READY_WARN_MAX = 10

-----------------------------------------------------------------------------
-- Small helpers
-----------------------------------------------------------------------------
function ns.Print(msg)
    print("|cff" .. ns.Style.accentHex .. "EzWoW - Unit Frames:|r " .. tostring(msg or ""))
end

function ns.InCombat()
    return Kit.InCombat()
end

function ns.GetVersion()
    local getter = (C_AddOns and C_AddOns.GetAddOnMetadata) or _G.GetAddOnMetadata
    if type(getter) == "function" then
        local ok, ver = pcall(getter, ns.ADDON_NAME, "Version")
        ver = ok and Kit.Str(ver) or nil
        if ver and ver ~= "" and not ver:find("^@") then return ver end
    end
    return ""
end

-- Short number: 12345 -> "12.3k". The game's helper takes secret values (its
-- answer is secret then and only goes into SetText / format arguments).
function ns.ShortNumber(value)
    if type(AbbreviateNumbers) == "function" then
        local ok, text = pcall(AbbreviateNumbers, value)
        if ok and (Kit.IsSecret(text) or text ~= nil) then return text end
    end
    local n = Kit.Num(value)
    if not n then return value end
    if n >= 1e6 then return string.format("%.1fm", n / 1e6) end
    if n >= 1e4 then return string.format("%.1fk", n / 1e3) end
    return tostring(math.floor(n + 0.5))
end

-- Fits a font string into maxWidth: a smaller text scale first, then cut
-- with "..." on a whole UTF-8 character (plain text only).
function ns.FitText(fs, text, maxWidth, baseSize, minSize)
    if not fs then return end
    text = Kit.Str(text) or ""
    fs:SetWordWrap(false)
    local _, rawSize = fs:GetFont()
    rawSize = Kit.Num(rawSize)
    local function applySize(size)
        if fs.SetTextScale and rawSize and rawSize > 0 then
            fs:SetTextScale(size / rawSize)
        end
    end
    applySize(baseSize)
    fs:SetText(text)
    local size = baseSize
    local width = Kit.Num(fs:GetStringWidth()) or 0
    while width > maxWidth and size > minSize do
        size = size - 0.5
        applySize(size)
        width = Kit.Num(fs:GetStringWidth()) or 0
    end
    if width > maxWidth then
        local bytes = #text
        while bytes > 0 and width > maxWidth do
            bytes = bytes - 1
            local cut = Kit.Cut(text, bytes, nil) or ""
            fs:SetText(cut .. "...")
            width = Kit.Num(fs:GetStringWidth()) or 0
            bytes = #cut
        end
    end
end

-- The tooltip's "EzWoW - Unit Frames" name line (drawn small by the shared
-- tag sizer when another EzWoW addon brings it).
function ns.AddTooltipTag(tip)
    tip:AddDoubleLine(" ", ns.TITLE, 0, 0, 0, 0.5, 0.5, 0.5)
end

function ns.RefitTooltipTag(tip)
    local sizer = _G.EzWoWTooltipTagSizer
    if type(sizer) == "table" and type(sizer.Refit) == "function" then pcall(sizer.Refit, tip) end
end

-- One "applies after combat" line per combat, however many changes wait.
local combatNoted = false
function ns.NoteCombatLater()
    if not Kit.InCombat() then return end
    if combatNoted then return end
    combatNoted = true
    ns.Print(ns:L("combatLater"))
    Kit.AfterCombat("EzWoWUF.combatNote", function() combatNoted = false end)
end

-----------------------------------------------------------------------------
-- Saved settings (account-wide: EzWoW_UnitFramesDB)
--   Every key of the old versions keeps its name and format. Values equal to
--   the default are left out when the game saves (PLAYER_LOGOUT), so a later
--   change of a default reaches the players who never set that option.
--   One-time changes are numbered steps (Kit.Migrate, marked in kitSteps).
-----------------------------------------------------------------------------
local function copyDefault(value)
    if type(value) ~= "table" then return value end
    local t = {}
    for k, v in pairs(value) do t[k] = v end
    return t
end

local function clamp(v, lo, hi, default)
    v = Kit.Num(v) or default
    if v < lo then v = lo end
    if v > hi then v = hi end
    return v
end

-- the values the old versions forced, to know they are ours (cvarBackup held
-- only the player's own value)
ns.CVAR_FORCED = { nameplateShowOnlyNames = "1", nameplateShowFriends = "0", nameplateMotion = "0" }

ns.MIGRATIONS = {
    -- 1: the player's game settings kept in cvarBackup { name = "their value" }
    --    move to the shared record { name = { orig = their value, ours = what we set } },
    --    so a value the player changed after us is never overwritten when given back.
    [1] = function(db)
        if type(db.cvars) ~= "table" then db.cvars = {} end
        local old = type(db.cvarBackup) == "table" and db.cvarBackup or {}
        for name, value in pairs(old) do
            local orig = Kit.Str(value)
            local ours = type(name) == "string" and ns.CVAR_FORCED[name] or nil
            if orig and ours and db.cvars[name] == nil then
                db.cvars[name] = { orig = orig, ours = ours }
            end
        end
        db.cvarBackup = {}
    end,
}

-- Fixes types and ranges (every load; values the player chose stay).
function ns.NormalizeDB(db)
    for key, value in pairs(ns.DEFAULTS) do
        if db[key] == nil then db[key] = copyDefault(value) end
    end
    if type(db.enabled) ~= "table" then db.enabled = copyDefault(ns.DEFAULTS.enabled) end
    for key, value in pairs(ns.DEFAULTS.enabled) do
        if type(db.enabled[key]) ~= "boolean" then db.enabled[key] = value end
    end
    for key, value in pairs(ns.DEFAULTS) do
        if type(value) == "boolean" and type(db[key]) ~= "boolean" then db[key] = value end
    end
    for _, key in ipairs({ "positions", "frameScales", "cvarBackup", "cvars" }) do
        if type(db[key]) ~= "table" then db[key] = {} end
    end
    for key, pos in pairs(db.positions) do
        if type(pos) ~= "table" or not Kit.Num(pos[1]) or not Kit.Num(pos[2]) then db.positions[key] = nil end
    end
    for key, s in pairs(db.frameScales) do
        local n = Kit.Num(s)
        if not n or n < 0.5 or n > 2 then db.frameScales[key] = nil end
    end
    if not FRIENDLY_MODES[db.friendlyPlates] then db.friendlyPlates = "name" end
    for _, key in ipairs({ "healthText", "smallText", "partyText", "raidText" }) do
        if not TEXT_MODES[db[key]] then db[key] = ns.DEFAULTS[key] end
    end
    if type(db.language) ~= "string" then db.language = "auto" end
    db.scale = clamp(db.scale, 0.6, 1.6, 1)
    db.plateScale = clamp(db.plateScale, 0.7, 1.6, 1)
    db.readyWarnMinutes = math.floor(clamp(db.readyWarnMinutes, 0, ns.READY_WARN_MAX, ns.DEFAULTS.readyWarnMinutes))
    db.locked = true   -- edit mode is per session
end

function ns:InitDB()
    if self.db then return self.db end
    if type(_G.EzWoW_UnitFramesDB) ~= "table" then _G.EzWoW_UnitFramesDB = {} end
    local db = _G.EzWoW_UnitFramesDB
    ns.NormalizeDB(db)
    Kit.Migrate(db, ns.MIGRATIONS)
    self.db = db
    return db
end

-- What the game saves at logout: the settings without the values equal to
-- the defaults (the table in use stays whole: code may still run after).
function ns.StrippedCopy(db)
    if type(db) ~= "table" then return db end
    local out = {}
    for key, value in pairs(db) do out[key] = value end
    for key, value in pairs(ns.DEFAULTS) do
        if type(value) ~= "table" and out[key] == value then out[key] = nil end
    end
    out.locked = nil
    if type(db.enabled) == "table" then
        local all = true
        for key, value in pairs(ns.DEFAULTS.enabled) do
            if db.enabled[key] ~= value then all = false end
        end
        if all then out.enabled = nil end
    end
    for _, key in ipairs({ "positions", "frameScales", "cvarBackup" }) do
        if type(out[key]) == "table" and next(out[key]) == nil then out[key] = nil end
    end
    return out
end

-----------------------------------------------------------------------------
-- Load order: settings at ADDON_LOADED, everything else at PLAYER_LOGIN (the
-- secure skeleton must exist at once, also after a /reload in combat).
-----------------------------------------------------------------------------
local boot = CreateFrame("Frame")
Kit.On(boot, "ADDON_LOADED", function(_, _, name)
    if name == ns.ADDON_NAME then ns:InitDB() end
end)
Kit.On(boot, "PLAYER_LOGIN", function()
    ns:InitDB()
    if ns.Start then ns.Start() end
    if ns.RegisterBlizzardOptions then ns:RegisterBlizzardOptions() end
end)
Kit.On(boot, "PLAYER_LOGOUT", function()
    if ns.db then _G.EzWoW_UnitFramesDB = ns.StrippedCopy(ns.db) end
end)
