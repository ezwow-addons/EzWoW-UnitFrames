--===========================================================================
-- EzWoW - Unit Frames
-- Modules/Auras.lua : buff and debuff rows through the game's aura containers
--===========================================================================
-- Aura data is locked away from addon code in combat (and in instances also
-- out of combat), so every row is an engine aura container: the game fills
-- icon, timer swipe and stack count itself, in and out of combat.
-- Rules kept here, and only here:
--   * a container is made once and kept; every group it may ever need is
--     declared when it is made. Settings change a group's filter, size and
--     frame count (0 = off) instead of making a new container. Only when the
--     client lacks one of these calls is a new container made (out of combat).
--   * the buttons are styled only inside initializeFrame (the one moment the
--     game accepts our writes on them). The mouse follows what is drawn on top:
--       - player / target / focus row icons: hover for the aura tooltip, no
--         clicks, on a layer (LOW) under the unit frames (MEDIUM): where a row
--         lies over a party frame the party button gets the mouse
--         (mouseover casting, 2026-11-29);
--       - party icons are part of that member's frame: hover shows the aura
--         tooltip, and a small plain frame over the icon carries the member's
--         unit (so [@mouseover] is that member) and hands clicks on to the
--         party button (targeting, menu, click-casting unchanged);
--       - dispel edges and nameplate icons never take the mouse.
--   * a row is shown / hidden through a plain holder frame of ours (never by
--     alpha): what can't be seen never takes the mouse, also in combat.
--   * UNIT_AURA is not listened to: the container follows it. A re-read
--     (UpdateAllAuras) happens only on a new unit, a settings change and when
--     a unit comes into sight or goes out of it.
local _, ns = ...
local Kit, P = ns.Kit, ns.P
local type, ipairs, pairs, pcall, setmetatable = type, ipairs, pairs, pcall, setmetatable

local A = {}
ns.Auras = A

local TEX = "Interface\\Buttons\\WHITE8X8"
local BUFF_BORDER = { 0.20, 0.25, 0.30 }
A.DISPEL_COLORS = {
    Magic   = { 0.20, 0.60, 1.00 },
    Curse   = { 0.60, 0.00, 1.00 },
    Disease = { 0.60, 0.40, 0.00 },
    Poison  = { 0.00, 0.60, 0.00 },
}
local DEFAULT_DEBUFF = { 0.80, 0.10, 0.10 }

-- container -> what was applied to it (never fields on the container)
local CS = setmetatable({}, { __mode = "k" })
A.state = CS

local function report(err)
    local get = geterrorhandler
    local handler = type(get) == "function" and get() or nil
    if type(handler) == "function" then pcall(handler, err) end
end

-----------------------------------------------------------------------------
-- Making containers
-----------------------------------------------------------------------------
local supported, spare
function A.Supported()
    if supported ~= nil then return supported end
    supported = false
    if not (AnchorUtil and AnchorUtil.FlowDirection) then return false end
    local addons = C_AddOns
    if type(addons) == "table" and type(addons.IsAddOnLoaded) == "function" and type(addons.LoadAddOn) == "function" then
        local ok, loaded = pcall(addons.IsAddOnLoaded, "Blizzard_AuraContainer")
        if ok and not Kit.Bool(loaded) then pcall(addons.LoadAddOn, "Blizzard_AuraContainer") end
    end
    local ok, probe = pcall(CreateFrame, "AuraContainer", nil, UIParent, "CustomAuraContainerTemplate")
    if ok and type(probe) == "table" and type(probe.AddAuraGroup) == "function" then
        pcall(probe.Hide, probe)
        spare = probe          -- (handed out by the next NewContainer, never left behind)
        supported = true
    end
    return supported
end

local function newContainer(parent)
    if not A.Supported() then return nil end
    local c = spare
    spare = nil
    if not c then
        local ok, made = pcall(CreateFrame, "AuraContainer", nil, parent, "CustomAuraContainerTemplate")
        if not ok or type(made) ~= "table" then return nil end
        c = made
    end
    pcall(c.SetParent, c, parent)
    -- shown here: rows are shown and hidden through their holder only, and the
    -- probe handed out first was hidden (2026-12-03: the player row stayed
    -- hidden for good, it got the probe)
    pcall(c.Show, c)
    CS[c] = { groups = {} }
    return c
end

local function flow(c, anchorPoint, up, lineSize)
    if c.SetFlowLayoutAnchorPoint then c:SetFlowLayoutAnchorPoint(anchorPoint) end
    if c.SetFlowLayoutGrowthDirection then
        c:SetFlowLayoutGrowthDirection(AnchorUtil.FlowDirection.Right, up and AnchorUtil.FlowDirection.Up or AnchorUtil.FlowDirection.Down)
    end
    if lineSize and c.SetFlowLayoutMaximumLineSize then c:SetFlowLayoutMaximumLineSize(lineSize) end
end

local function layoutOf(size, gap, newLine)
    return { elementWidth = size, elementHeight = size, elementSpacing = gap, lineSpacing = gap, forceNewLine = newLine or nil }
end

-- Never debuffs: a paladin's warhorse also puts its speed (60%, 전투마 소환 1279399) on as a harmful aura, so a
-- mounted paladin showed the warhorse twice, once as a debuff with a red edge (2026-12-04 user screenshot,
-- target frame). Debuff groups leave these spells out; the buff stays.
A.NOT_DEBUFFS = {
    [13819] = true, [13820] = true,         -- Summon Warhorse
    [1279399] = true, [1279400] = true,     -- Summon Warhorse (this client's twin)
    [23214] = true, [23215] = true,         -- Summon Charger
}
local DEBUFF_CANDIDATES = { excludeSpellIDs = A.NOT_DEBUFFS }

-- a group; candidate filters (spells left out) go with it where the client takes them
local function addGroup(c, key, filter, opts, candidates)
    if candidates then
        opts.candidateFilters = candidates
        if pcall(c.AddAuraGroup, c, key, filter, opts) then return true end
        opts.candidateFilters = nil
        local ok, has = false, false
        if type(c.HasAuraGroup) == "function" then ok, has = pcall(c.HasAuraGroup, c, key) end
        if ok and has then return true end
    end
    c:AddAuraGroup(key, filter, opts)
    return false
end
A.AddGroup = addGroup

-- Debuff border: a white texture the engine tints with the dispel colour.
local DISPEL_STYLE = Enum and Enum.CustomAuraButtonDispelTypeTextureStyle
    and Enum.CustomAuraButtonDispelTypeTextureStyle.PreserveAsset

local function propagateClicks(frame)
    if frame and frame.SetPropagateMouseClicks then pcall(frame.SetPropagateMouseClicks, frame, true) end
end
A.PropagateClicks = propagateClicks

-- A party icon: a plain frame of ours over it carries the member's unit (the
-- game takes [@mouseover] from the unit of the frame under the cursor), passes
-- the hover on to the icon (its aura tooltip) and the clicks on up to the
-- party button. It is ours, not the game's: its unit can change in combat.
local function addHit(button, rec)
    local hit = CreateFrame("Frame", nil, button)
    hit:SetAllPoints(button)
    hit:SetFrameLevel(button:GetFrameLevel() + 6)
    hit:SetMouseMotionEnabled(true)
    hit:SetMouseClickEnabled(false)
    if hit.SetPropagateMouseMotion then pcall(hit.SetPropagateMouseMotion, hit, true) end
    propagateClicks(hit)
    if rec.unit then hit:SetAttribute("unit", rec.unit) end
    rec.auraHits = rec.auraHits or {}
    rec.auraHits[#rec.auraHits + 1] = hit
end

-- The one styling pass of an engine button. Every region is made and given
-- its font first; only then registered (registering runs the engine's update,
-- which writes into them). Clicks never stop at an icon: o.tooltip (row icons)
-- keeps the hover for the tooltip; o.hit (party icons) adds the member's frame
-- over it; else the mouse is off.
local function initButton(button, o)
    if o.tooltip or o.hit then
        pcall(button.SetMouseClickEnabled, button, false)
        pcall(button.SetMouseMotionEnabled, button, true)
        if o.hit then propagateClicks(button) end
    else
        pcall(button.EnableMouse, button, false)
        pcall(button.SetMouseClickEnabled, button, false)
        pcall(button.SetMouseMotionEnabled, button, false)
    end
    if o.strata then pcall(button.SetFrameStrata, button, o.strata) end
    local size = o.sizeOf and o.sizeOf() or o.size or 20
    pcall(button.SetSize, button, size, size)
    local base = button:CreateTexture(nil, "BACKGROUND", nil, -1)
    base:SetAllPoints(button)
    base:SetColorTexture(BUFF_BORDER[1], BUFF_BORDER[2], BUFF_BORDER[3], 1)
    local icon = button:CreateTexture(nil, "ARTWORK")
    icon:SetPoint("TOPLEFT", button, "TOPLEFT", 1, -1)
    icon:SetPoint("BOTTOMRIGHT", button, "BOTTOMRIGHT", -1, 1)
    icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    local cd = CreateFrame("Cooldown", nil, button, "CooldownFrameTemplate")
    cd:SetAllPoints(icon)
    cd:SetDrawEdge(false)
    -- long times ("1시간 0분") only fit on icons of 24 px and up
    if cd.SetHideCountdownNumbers then cd:SetHideCountdownNumbers(size < 24) end
    pcall(cd.EnableMouse, cd, false)
    local textHost = CreateFrame("Frame", nil, button)
    textHost:SetAllPoints(button)
    textHost:SetFrameLevel(cd:GetFrameLevel() + 2)
    local count = textHost:CreateFontString(nil, "OVERLAY", "NumberFontNormalSmall")
    count:SetPoint("BOTTOMRIGHT", textHost, "BOTTOMRIGHT", 1, 0)
    local tint
    if o.debuff and button.AddDispelTypeTexture and DISPEL_STYLE ~= nil then
        tint = button:CreateTexture(nil, "BACKGROUND", nil, 0)
        tint:SetAllPoints(button)
        tint:SetColorTexture(1, 1, 1, 1)
        tint:Hide()
    end
    if o.hit then addHit(button, o.hit) end
    button:SetIcon(icon)
    button:SetDurationCooldown(cd)
    button:SetApplicationCount(count, {})
    if tint then
        pcall(button.AddDispelTypeTexture, button, tint, {
            style = DISPEL_STYLE, showWhenHarmful = true, showWhenHelpful = false, showWithoutDispelType = true,
        })
    end
end

local function makeInit(o)
    return function(button)
        local ok, err = pcall(initButton, button, o)
        if not ok then report(err) end
    end
end
A.MakeInit = makeInit

-- buttons the engine made before a size change are resized once auras can be
-- touched again (never while they are hidden from addon code)
local function resizeButtons(c, sizes)
    if P.AurasRestricted() then return false end
    local all = true
    for key, size in pairs(sizes) do
        local okN, n = false, nil
        if c.GetAuraGroupFrameCount then okN, n = pcall(c.GetAuraGroupFrameCount, c, key) end
        n = okN and Kit.Num(n) or 0
        for i = 1, n do
            local ok, button = pcall(c.GetAuraGroupFrame, c, key, i)
            if ok and button and not pcall(button.SetSize, button, size, size) then all = false end
        end
    end
    return all
end

-----------------------------------------------------------------------------
-- Player / target / focus rows
-----------------------------------------------------------------------------
local COLUMNS, GAP, GROUP_MAX = 8, 3, 16
local BIG_FACTOR = 1.4
-- under the unit frames (MEDIUM): a row icon over a party frame never takes
-- the mouse from the party button (mouseover casting, 2026-11-29)
A.ROW_STRATA = "LOW"

-- every group a row may need, in display order
local ROW_GROUPS = {
    { key = "myDebuffs", debuff = true, big = true },
    { key = "debuffs", debuff = true },
    { key = "myBuffs", big = true },
    { key = "buffs" },
}
A.ROW_GROUPS = ROW_GROUPS

-- "plain" (player frame always; others with bigMyAuras off), "big", "bigOnlyMine"
function A.ShapeOf(rec)
    if rec.unit ~= "player" and ns.db.bigMyAuras then
        return ns.db.onlyMyDebuffs and "bigOnlyMine" or "big"
    end
    return "plain"
end

-- key -> { filter, on, newLine, pair } for a shape
function A.RowPlan(rec, shape, out)
    out = out or {}
    for _, g in ipairs(ROW_GROUPS) do
        local p = out[g.key] or {}
        out[g.key] = p
        p.on, p.newLine, p.pair = false, false, false
    end
    if shape == "big" then
        out.myDebuffs.filter, out.myDebuffs.on, out.myDebuffs.pair = "HARMFUL|PLAYER", true, true
        out.debuffs.filter, out.debuffs.on, out.debuffs.newLine = "HARMFUL|!PLAYER", true, true
        out.myBuffs.filter, out.myBuffs.on, out.myBuffs.newLine, out.myBuffs.pair = "HELPFUL|PLAYER", true, true, true
        out.buffs.filter, out.buffs.on, out.buffs.newLine = "HELPFUL|!PLAYER", true, true
    elseif shape == "bigOnlyMine" then
        out.myDebuffs.filter, out.myDebuffs.on = "HARMFUL|PLAYER", true
        out.debuffs.filter = "HARMFUL|!PLAYER"
        out.myBuffs.filter, out.myBuffs.on, out.myBuffs.newLine, out.myBuffs.pair = "HELPFUL|PLAYER", true, true, true
        out.buffs.filter, out.buffs.on, out.buffs.newLine = "HELPFUL|!PLAYER", true, true
    else
        out.myDebuffs.filter = "HARMFUL|PLAYER"
        local mine = ns.db.onlyMyDebuffs and rec.unit ~= "player"
        out.debuffs.filter, out.debuffs.on = mine and "HARMFUL|PLAYER" or "HARMFUL", true
        out.myBuffs.filter = "HELPFUL|PLAYER"
        out.buffs.filter, out.buffs.on, out.buffs.newLine = "HELPFUL", true, true
    end
    return out
end

function A.IconSize(rec)
    return math.floor((ns.FrameWidth(rec) - (COLUMNS - 1) * GAP) / COLUMNS)
end

local function groupSize(g, size)
    return g.big and math.floor(size * BIG_FACTOR + 0.5) or size
end

-- the player frame follows playerAuras; target and focus follow targetAuras
local function rowEnabled(rec)
    if rec.unit == "player" then return ns.db.playerAuras and true or false end
    return ns.db.targetAuras and true or false
end

-- shown or hidden: always a plain holder frame of ours (allowed in combat
-- too), so a row turned off is gone with its mouse, never just see-through
local function setVisible(holder, on)
    if holder then holder:SetShown(on and true or false) end
end
A.SetVisible = setVisible

-- a plain frame of ours that holds a container (its parent)
local function newHolder(parent)
    local h = CreateFrame("Frame", nil, parent)
    h:SetAllPoints(parent)
    return h
end
A.NewHolder = newHolder

-- what a plan needs from the container that can only be set when it is made
-- (used when the client lacks the live calls)
local function planSig(plan)
    local sig = ""
    for _, g in ipairs(ROW_GROUPS) do
        local p = plan[g.key]
        sig = sig .. g.key .. "=" .. p.filter .. (p.on and "+" or "-") .. (p.newLine and "n" or "") .. ";"
    end
    return sig
end

local function buildRow(rec, c)
    local s = CS[c]
    local size = A.IconSize(rec)
    pcall(c.SetFrameStrata, c, A.ROW_STRATA)
    c:ClearAllPoints()
    c:SetPoint("TOPLEFT", rec.content, "BOTTOMLEFT", 0, -(rec.auraYOffset or 4))
    c:SetSize(1, 1)
    flow(c, "TOPLEFT", false, COLUMNS * size + (COLUMNS - 1) * GAP + 0.4)
    local plan = A.RowPlan(rec, A.ShapeOf(rec))
    -- every group gets its frames now (a group off is set to 0 frames right
    -- after); without the live count call a group off is made with none
    local live = type(c.SetAuraGroupMaxFrameCount) == "function"
    -- the size the next new button gets (the group's layout keeps it after)
    local sizes = {}
    s.sizes = sizes
    for _, g in ipairs(ROW_GROUPS) do
        local key, gs = g.key, groupSize(g, size)
        local p = plan[key]
        sizes[key] = gs
        local cap = (p.on or live) and GROUP_MAX or 0
        addGroup(c, key, p.filter, {
            maxFrameCount = cap,
            initializeFrame = makeInit({ debuff = g.debuff, strata = A.ROW_STRATA, tooltip = true,
                sizeOf = function() return sizes[key] end }),
            layout = layoutOf(gs, GAP, p.newLine),
        }, g.debuff and DEBUFF_CANDIDATES or nil)
        s.groups[key] = { filter = p.filter, newLine = p.newLine, size = gs, cap = cap }
    end
    s.sig = planSig(plan)
    s.size, s.buttonSize = size, size
    s.unit = rec.unit
    c:SetUnit(rec.unit)
end

-- Makes the row of a player / target / focus view (once). yOffset: gap under
-- the frame (the player frame leaves room for combo points and druid mana).
function A.CreateRow(rec, yOffset)
    rec.auraYOffset = yOffset or 4
    rec.auraHolder = rec.auraHolder or newHolder(rec.content)
    local c = newContainer(rec.auraHolder)
    if not c then return nil end
    local ok, err = pcall(buildRow, rec, c)
    if not ok then
        report(err)
        CS[c] = nil
        pcall(c.Hide, c)
        return nil
    end
    rec.auraRow = c
    A.ApplyRow(rec)
    pcall(c.UpdateAllAuras, c)
    return c
end

-- a missing live call: a fresh container replaces this one, out of combat
local function rebuildRow(rec)
    local old = rec.auraRow
    local c = newContainer(rec.auraHolder)
    if not c then return end
    if not pcall(buildRow, rec, c) then
        CS[c] = nil
        pcall(c.Hide, c)
        return
    end
    if old then
        pcall(old.SetUnit, old, "none")
        pcall(old.Hide, old)
        CS[old] = nil
    end
    rec.auraRow = c
    rec.rowRebuilds = (rec.rowRebuilds or 0) + 1
    A.ApplyRow(rec)
    pcall(c.UpdateAllAuras, c)
end

local function setCap(c, s, key, cap)
    local g = s.groups[key]
    if g.cap == cap then return true end
    if type(c.SetAuraGroupMaxFrameCount) ~= "function" then return false end
    if not pcall(c.SetAuraGroupMaxFrameCount, c, key, cap) then return false end
    g.cap = cap
    s.changed = true
    return true
end

local planScratch = {}

-- Settings -> the row: filters, sizes, frame counts, shown. Works in combat
-- where the client takes these calls; a refused one waits for the end of combat.
function A.ApplyRow(rec)
    local c = rec.auraRow
    local s = c and CS[c]
    if not s then return end
    local plan = A.RowPlan(rec, A.ShapeOf(rec), planScratch)
    local size = A.IconSize(rec)
    local far = s.far and true or false
    local missing = false
    s.changed = false
    if s.size ~= size then
        if c.SetFlowLayoutMaximumLineSize and pcall(c.SetFlowLayoutMaximumLineSize, c, COLUMNS * size + (COLUMNS - 1) * GAP + 0.4) then
            s.size = size
            s.changed = true
        else
            missing = true
        end
    end
    for _, g in ipairs(ROW_GROUPS) do
        local key, p, have = g.key, plan[g.key], s.groups[g.key]
        local gs = groupSize(g, size)
        s.sizes[key] = gs
        if have.filter ~= p.filter then
            if c.SetAuraGroupFilterString and pcall(c.SetAuraGroupFilterString, c, key, p.filter) then
                have.filter = p.filter
                s.changed = true
            else
                missing = true
            end
        end
        if have.newLine ~= p.newLine or have.size ~= gs then
            if c.SetAuraGroupLayout and pcall(c.SetAuraGroupLayout, c, key, layoutOf(gs, GAP, p.newLine)) then
                have.newLine, have.size = p.newLine, gs
                s.changed = true
            else
                missing = true
            end
        end
        local cap = (p.on and not (p.pair and far)) and GROUP_MAX or 0
        if not setCap(c, s, key, cap) then missing = true end
        have.pair = p.pair
    end
    if s.buttonSize ~= size then
        if resizeButtons(c, s.sizes) then s.buttonSize = size end
    end
    setVisible(rec.auraHolder, rowEnabled(rec))
    if s.changed then pcall(c.UpdateAllAuras, c) end
    -- (the client lacks a live call: a container made for this plan, once per plan)
    if missing then
        local sig = planSig(plan)
        if s.sig ~= sig and s.rebuildFor ~= sig then
            s.rebuildFor = sig
            Kit.AfterCombat("EzWoWUF.row." .. rec.key, function() rebuildRow(rec) end)
        end
    end
end

-----------------------------------------------------------------------------
-- Far units: out of sight the client can't tell who cast an aura, so PLAYER
-- and !PLAYER both take every aura and a "mine" group next to a "the rest"
-- group showed each aura twice. While far, the paired "mine" groups get no
-- frames; the other group shows each aura once.
-----------------------------------------------------------------------------
local function farOf(unit)
    if not unit then return false end
    return P.Bool(UnitIsVisible, unit) == false
end

-- party buff row: the paired group of my buffs (pair) gets no frames while far
local function applyFar(c, far)
    local s = c and CS[c]
    if not s or s.far == far then return end
    local ok = true
    for key, g in pairs(s.groups) do
        if g.max ~= nil then
            local want = (g.pair and far) and 0 or g.max
            if g.cap ~= want then
                if type(c.SetAuraGroupMaxFrameCount) == "function" and pcall(c.SetAuraGroupMaxFrameCount, c, key, want) then
                    g.cap = want
                else
                    ok = false
                end
            end
        end
    end
    if ok then
        s.far = far
        pcall(c.UpdateAllAuras, c)
    end
end

-- sight check of a view (unit change, the slow safety check)
function A.Sight(rec)
    local far = farOf(rec.unit)
    if rec.auraRow then
        local s = CS[rec.auraRow]
        if s and s.far ~= far then
            s.far = far
            A.ApplyRow(rec)
        end
    end
    if rec.partyBuffs then applyFar(rec.partyBuffs, far) end
end

-- A view was painted in full (new target, focus, shown, settings): the row
-- reads its unit again when the unit behind the token changed.
function A.Follow(rec)
    if rec.auraRow then
        local guid = P.GUID(rec.unit)
        if guid == nil or guid ~= rec.auraGUID then
            rec.auraGUID = guid
            A.Sight(rec)
            pcall(rec.auraRow.UpdateAllAuras, rec.auraRow)
        else
            A.Sight(rec)
        end
    elseif rec.partyDebuffs then
        A.Sight(rec)
    end
end

-----------------------------------------------------------------------------
-- Party: debuffs beside the frame (dispellable first), a dispel-colour edge
-- round the health bar, a buff row under the frame
-----------------------------------------------------------------------------
local PARTY_ICONS, PARTY_SIZE, PARTY_GAP = 4, 20, 2
local PARTY_DEBUFF_ABOVE, PARTY_DEBUFF_SIDE = 3, 4
local PARTY_DEBUFF_WIDTH = PARTY_ICONS * (PARTY_SIZE + PARTY_GAP)
local PARTY_BUFF_ICONS, PARTY_BUFF_SIZE, PARTY_BUFF_BIG, PARTY_MY_BUFFS = 9, 16, 18, 8
local PARTY_BIG_LINES = 2
local PARTY_ROW_W = ns.SIZES.party.w

function A.PartyBuffHeight()
    if ns.db.bigMyAuras then return PARTY_BIG_LINES * PARTY_BUFF_BIG + (PARTY_BIG_LINES - 1) * PARTY_GAP end
    return PARTY_BUFF_SIZE
end
-- room the party layout leaves under each member
function ns.PartyBuffRow()
    if not ns.db.partyBuffs then return 0 end
    return A.PartyBuffHeight() + 3
end

-- Keep the pet positions stable when the debuff option is toggled.
function A.PartyDebuffSpace(horizontal)
    if horizontal then return PARTY_DEBUFF_ABOVE + PARTY_SIZE end
    return PARTY_DEBUFF_SIDE + PARTY_DEBUFF_WIDTH
end

-- Debuffs I can dispel first, then the rest; the second group excludes the
-- first one's token, so no debuff shows twice. The newer token first.
A.PARTY_FILTERS = {
    { "HARMFUL|RAID_PLAYER_DISPELLABLE", "HARMFUL|!RAID_PLAYER_DISPELLABLE" },
    { "HARMFUL|RAID", "HARMFUL|!RAID" },
}

-- one engine slot per dispel type; Magic draws on top
local DISPEL_SLOTS = {
    { key = "magic",   token = "Magic",   layer = 7 },
    { key = "curse",   token = "Curse",   layer = 6 },
    { key = "disease", token = "Disease", layer = 5 },
    { key = "poison",  token = "Poison",  layer = 4 },
}

-- (icons, size, gap: the party's four 20 px icons, or the raid's smaller ones)
local function buildPartyDebuffs(rec, c, clip, filters, icons, size, gap)
    icons, size, gap = icons or PARTY_ICONS, size or PARTY_SIZE, gap or PARTY_GAP
    c:ClearAllPoints()
    c:SetPoint("TOPLEFT", clip, "TOPLEFT", 0, 0)
    c:SetSize(1, 1)
    -- one row; anything past it wraps below and is clipped
    flow(c, "TOPLEFT", false, icons * size + (icons - 1) * gap + 0.4)
    local init = makeInit({ debuff = true, size = size, hit = rec })
    addGroup(c, "mine", filters[1], { maxFrameCount = icons, initializeFrame = init,
        layout = layoutOf(size, gap) }, DEBUFF_CANDIDATES)
    addGroup(c, "rest", filters[2], { maxFrameCount = icons, initializeFrame = init,
        layout = layoutOf(size, gap) }, DEBUFF_CANDIDATES)
    CS[c].groups.mine = { filter = filters[1], cap = icons }
    CS[c].groups.rest = { filter = filters[2], cap = icons }
    CS[c].unit = rec.unit or "none"
    c:SetUnit(rec.unit or "none")
end

-- edges round the health bar, made while the engine creates the slot (the
-- only moment it takes our anchors on it); the mouse is off
local function dispelSlotInit(button, rec, def)
    local color = A.DISPEL_COLORS[def.token] or DEFAULT_DEBUFF
    pcall(button.EnableMouse, button, false)
    pcall(button.SetMouseClickEnabled, button, false)
    pcall(button.SetMouseMotionEnabled, button, false)
    button:ClearAllPoints()
    button:SetPoint("TOPLEFT", rec.health, "TOPLEFT", -1, 1)
    button:SetPoint("BOTTOMRIGHT", rec.health, "BOTTOMRIGHT", 1, -1)
    pcall(button.SetFrameLevel, button, rec.health:GetFrameLevel() + 2)
    for i = 1, 4 do
        local t = button:CreateTexture(nil, "OVERLAY", nil, def.layer)
        t:SetColorTexture(color[1], color[2], color[3], 1)
        if i == 1 then
            t:SetPoint("TOPLEFT", button, "TOPLEFT", 0, 0)
            t:SetPoint("TOPRIGHT", button, "TOPRIGHT", 0, 0)
            t:SetHeight(2)
        elseif i == 2 then
            t:SetPoint("BOTTOMLEFT", button, "BOTTOMLEFT", 0, 0)
            t:SetPoint("BOTTOMRIGHT", button, "BOTTOMRIGHT", 0, 0)
            t:SetHeight(2)
        elseif i == 3 then
            t:SetPoint("TOPLEFT", button, "TOPLEFT", 0, 0)
            t:SetPoint("BOTTOMLEFT", button, "BOTTOMLEFT", 0, 0)
            t:SetWidth(2)
        else
            t:SetPoint("TOPRIGHT", button, "TOPRIGHT", 0, 0)
            t:SetPoint("BOTTOMRIGHT", button, "BOTTOMRIGHT", 0, 0)
            t:SetWidth(2)
        end
    end
end

local function buildDispelSlots(rec, c, filter)
    c:ClearAllPoints()
    c:SetPoint("TOPLEFT", rec.content, "TOPLEFT", 0, 0)
    c:SetSize(1, 1)
    for _, def in ipairs(DISPEL_SLOTS) do
        c:AddAuraSlot(def.key, filter, {
            candidateFilters = { includeDispelTypes = { [def.token] = true } },
            initializeFrame = function(button)
                local ok, err = pcall(dispelSlotInit, button, rec, def)
                if not ok then report(err) end
            end,
        })
    end
    CS[c].unit = rec.unit or "none"
    c:SetUnit(rec.unit or "none")
end

local function buildPartyBuffs(rec, c, clip)
    c:ClearAllPoints()
    c:SetPoint("TOPLEFT", clip, "TOPLEFT", 0, 0)
    c:SetSize(1, 1)
    flow(c, "TOPLEFT", false, PARTY_ROW_W + 0.4)
    -- both groups always; bigMyAuras changes their counts and filter
    c:AddAuraGroup("myBuffs", "HELPFUL|PLAYER", {
        maxFrameCount = PARTY_MY_BUFFS,
        initializeFrame = makeInit({ size = PARTY_BUFF_BIG, hit = rec }),
        layout = layoutOf(PARTY_BUFF_BIG, PARTY_GAP),
    })
    c:AddAuraGroup("buffs", "HELPFUL|!PLAYER", {
        maxFrameCount = PARTY_BUFF_ICONS,
        initializeFrame = makeInit({ size = PARTY_BUFF_SIZE, hit = rec }),
        layout = layoutOf(PARTY_BUFF_SIZE, PARTY_GAP),
    })
    CS[c].groups.myBuffs = { filter = "HELPFUL|PLAYER", cap = PARTY_MY_BUFFS, max = PARTY_MY_BUFFS, pair = true }
    CS[c].groups.buffs = { filter = "HELPFUL|!PLAYER", cap = PARTY_BUFF_ICONS, max = PARTY_BUFF_ICONS }
    CS[c].unit = rec.unit or "none"
    c:SetUnit(rec.unit or "none")
end

-- Containers of a party view (once, when the header made its button).
function A.CreateParty(rec)
    -- clicks on an icon go up to the party button: every frame between hands them on
    propagateClicks(rec.content)
    local clip = CreateFrame("Frame", nil, rec.content)
    clip:SetSize(PARTY_DEBUFF_WIDTH, PARTY_SIZE)
    clip:SetClipsChildren(true)
    propagateClicks(clip)
    rec.partyDebuffClip = clip
    rec.dispelHolder = newHolder(rec.content)
    A.PlacePartyDebuffs(rec)
    -- the pair of filters that builds first wins (groups can't be removed again)
    for _, filters in ipairs(A.PARTY_FILTERS) do
        local c = newContainer(clip)
        if not c then break end
        propagateClicks(c)
        if pcall(buildPartyDebuffs, rec, c, clip, filters) then
            rec.partyDebuffs = c
            if type(c.AddAuraSlot) == "function" then
                local d = newContainer(rec.dispelHolder)
                if d and pcall(buildDispelSlots, rec, d, filters[1]) then
                    rec.dispelSlots = d
                elseif d then
                    CS[d] = nil
                    pcall(d.Hide, d)
                end
            end
            break
        end
        CS[c] = nil
        pcall(c.Hide, c)
    end
    local buffClip = CreateFrame("Frame", nil, rec.content)
    buffClip:SetPoint("TOPLEFT", rec.content, "BOTTOMLEFT", 0, -3)
    buffClip:SetSize(PARTY_ROW_W, PARTY_BUFF_SIZE)
    buffClip:SetClipsChildren(true)
    propagateClicks(buffClip)
    rec.partyBuffClip = buffClip
    local b = newContainer(buffClip)
    if b then
        propagateClicks(b)
        if pcall(buildPartyBuffs, rec, b, buffClip) then
            rec.partyBuffs = b
        else
            CS[b] = nil
            pcall(b.Hide, b)
        end
    end
    A.ApplyParty(rec)
end

-- Debuffs right of the frame (stacked party) or above it (side by side, where
-- the right side holds the next member). A plain frame: any time.
function A.PlacePartyDebuffs(rec)
    local clip = rec.partyDebuffClip
    if not clip or rec.raid then return end
    clip:ClearAllPoints()
    if ns.db.partyHorizontal then
        clip:SetPoint("BOTTOMLEFT", rec.content, "TOPLEFT", 0, PARTY_DEBUFF_ABOVE)
    else
        clip:SetPoint("LEFT", rec.content, "RIGHT", PARTY_DEBUFF_SIDE, 0)
    end
end

-- Settings -> party containers (filters and counts change in place).
function A.ApplyParty(rec)
    if rec.raid then return A.ApplyRaid(rec) end
    local on = ns.db.partyDebuffs and true or false
    setVisible(rec.partyDebuffClip, on)
    setVisible(rec.dispelHolder, on)
    A.PlacePartyDebuffs(rec)
    local b = rec.partyBuffs
    local s = b and CS[b]
    if rec.partyBuffClip then rec.partyBuffClip:SetHeight(A.PartyBuffHeight()) end
    if s then
        local big = ns.db.bigMyAuras and true or false
        local filter = big and "HELPFUL|!PLAYER" or "HELPFUL"
        local changed = false
        local g = s.groups.buffs
        if g.filter ~= filter and b.SetAuraGroupFilterString and pcall(b.SetAuraGroupFilterString, b, "buffs", filter) then
            g.filter = filter
            changed = true
        end
        local mine = s.groups.myBuffs
        mine.max = big and PARTY_MY_BUFFS or 0
        mine.pair = big
        local want = (big and not s.far) and PARTY_MY_BUFFS or 0
        if mine.cap ~= want and type(b.SetAuraGroupMaxFrameCount) == "function"
                and pcall(b.SetAuraGroupMaxFrameCount, b, "myBuffs", want) then
            mine.cap = want
            changed = true
        end
        setVisible(rec.partyBuffClip, ns.db.partyBuffs and true or false)
        if changed then pcall(b.UpdateAllAuras, b) end
    end
end

-----------------------------------------------------------------------------
-- Raid: my heals over time and shields, up to three small icons inside the
-- frame (bottom right). First the game's own pick of my buffs worth seeing in
-- a fight, then my heals and shields it does not mark (every rank of them in
-- this client's spell data): no buff shows twice, and long buffs of mine
-- (stamina, intellect ...) stay out.
-----------------------------------------------------------------------------
local RAID_BUFFS, RAID_BUFF_SIZE, RAID_BUFF_GAP = 3, 11, 1
A.RAID_BUFFS, A.RAID_BUFF_SIZE = RAID_BUFFS, RAID_BUFF_SIZE
A.RAID_MY_BUFFS = {
    -- Renew
    [139] = true, [890] = true, [6074] = true, [6075] = true, [6076] = true, [6077] = true, [6078] = true,
    [8362] = true, [10927] = true, [10928] = true, [10929] = true, [11640] = true, [22168] = true,
    [23895] = true, [25058] = true, [25315] = true, [27606] = true, [28807] = true, [425268] = true,
    [425269] = true, [425270] = true, [425271] = true, [425272] = true, [425273] = true, [425274] = true,
    [425275] = true, [425276] = true, [425277] = true, [438341] = true, [450658] = true, [1232734] = true,
    [1236151] = true, [1289450] = true,
    -- Power Word: Shield
    [17] = true, [592] = true, [600] = true, [3747] = true, [6065] = true, [6066] = true, [10898] = true,
    [10899] = true, [10900] = true, [10901] = true, [11647] = true, [11835] = true, [11974] = true,
    [17139] = true, [20697] = true, [22187] = true, [27607] = true, [437930] = true, [1226566] = true,
    [1236154] = true,
    -- Abolish Disease
    [552] = true,
    -- Power Infusion
    [10060] = true,
    -- Fear Ward
    [6346] = true, [459699] = true,
    -- Inspiration
    [14892] = true, [14893] = true,
    -- Prayer of Mending
    [41637] = true, [401859] = true, [401863] = true, [401877] = true, [401880] = true, [401882] = true,
    [402832] = true, [1240826] = true, [1240827] = true, [1240848] = true, [1240849] = true, [1240918] = true,
    [1240919] = true, [1313379] = true, [1313381] = true,
    -- Rejuvenation
    [774] = true, [1058] = true, [1430] = true, [2090] = true, [2091] = true, [3627] = true, [8070] = true,
    [8910] = true, [9839] = true, [9840] = true, [9841] = true, [9842] = true, [9843] = true, [12160] = true,
    [15981] = true, [20664] = true, [20701] = true, [25299] = true, [25972] = true, [27532] = true,
    [28716] = true, [28722] = true, [28723] = true, [28724] = true, [417057] = true, [417058] = true,
    [417059] = true, [417060] = true, [417061] = true, [417062] = true, [417063] = true, [417064] = true,
    [417065] = true, [417066] = true, [417068] = true, [1219706] = true, [1219707] = true, [1219708] = true,
    [1236307] = true, [1242979] = true, [1280564] = true, [1308568] = true, [1310499] = true, [1310502] = true,
    [1317516] = true,
    -- Regrowth
    [8936] = true, [8938] = true, [8939] = true, [8940] = true, [8941] = true, [9750] = true, [9856] = true,
    [9857] = true, [9858] = true, [16561] = true, [20665] = true, [22373] = true, [22695] = true,
    [27637] = true, [28744] = true, [436937] = true, [436938] = true, [436939] = true, [436940] = true,
    [436942] = true, [436943] = true, [436944] = true, [436945] = true, [436946] = true, [1306482] = true,
    -- Abolish Poison
    [2893] = true, [14253] = true,
    -- Tranquility
    [740] = true, [8918] = true, [8920] = true, [9862] = true, [9863] = true, [21791] = true, [25817] = true,
    [367070] = true, [461718] = true, [1253568] = true, [1280634] = true, [1324542] = true,
    -- Innervate
    [29166] = true, [456195] = true,
    -- Lifebloom
    [408124] = true, [408245] = true, [408246] = true, [409824] = true,
    -- Wild Growth
    [408120] = true, [409810] = true, [1238214] = true, [1238215] = true,
    -- Healing Way
    [29206] = true,
    -- Ancestral Fortitude
    [16177] = true,
    -- Earth Shield
    [379] = true, [974] = true, [408514] = true, [408519] = true, [409947] = true,
    -- Riptide
    [22419] = true, [405168] = true, [405194] = true, [405321] = true, [405324] = true, [408521] = true,
    [409954] = true, [1239242] = true, [1239243] = true,
    -- Blessing of Protection
    [1022] = true, [5599] = true, [10278] = true, [442948] = true,
    -- Blessing of Freedom
    [1044] = true,
    -- Blessing of Sacrifice
    [6940] = true, [20729] = true,
    -- Beacon of Light
    [409906] = true,
}
local RAID_BUFF_CANDIDATES = { includeSpellIDs = A.RAID_MY_BUFFS }
-- the pair that builds first wins (a client without the fight token: my listed spells only)
A.RAID_BUFF_FILTERS = {
    { "HELPFUL|PLAYER|RAID_IN_COMBAT", "HELPFUL|PLAYER|!RAID_IN_COMBAT" },
    { false, "HELPFUL|PLAYER" },
}

local function buildRaidBuffs(rec, c, clip, filters)
    c:ClearAllPoints()
    c:SetSize(1, 1)
    -- right to left from the corner; anything past three wraps below and is
    -- clipped. A client that can't grow to the left: left to right instead
    -- (else the icons would start at the right edge and be clipped away).
    local line = RAID_BUFFS * RAID_BUFF_SIZE + (RAID_BUFFS - 1) * RAID_BUFF_GAP + 0.4
    local FD = AnchorUtil.FlowDirection
    local leftward = FD.Left ~= nil and type(c.SetFlowLayoutGrowthDirection) == "function"
        and type(c.SetFlowLayoutAnchorPoint) == "function"
        and pcall(c.SetFlowLayoutGrowthDirection, c, FD.Left, FD.Down)
        and pcall(c.SetFlowLayoutAnchorPoint, c, "TOPRIGHT")
    if leftward then
        c:SetPoint("TOPRIGHT", clip, "TOPRIGHT", 0, 0)
        if c.SetFlowLayoutMaximumLineSize then c:SetFlowLayoutMaximumLineSize(line) end
    else
        c:SetPoint("TOPLEFT", clip, "TOPLEFT", 0, 0)
        flow(c, "TOPLEFT", false, line)
    end
    CS[c].leftward = leftward and true or false
    local init = makeInit({ size = RAID_BUFF_SIZE, hit = rec })
    local made = 0
    if filters[1] then
        c:AddAuraGroup("fight", filters[1], { maxFrameCount = RAID_BUFFS, initializeFrame = init,
            layout = layoutOf(RAID_BUFF_SIZE, RAID_BUFF_GAP) })
        CS[c].groups.fight = { filter = filters[1], cap = RAID_BUFFS }
        made = made + 1
    end
    -- only with the spell list: without it this group would be every buff of mine
    if pcall(c.AddAuraGroup, c, "listed", filters[2], { maxFrameCount = RAID_BUFFS, initializeFrame = init,
            layout = layoutOf(RAID_BUFF_SIZE, RAID_BUFF_GAP), candidateFilters = RAID_BUFF_CANDIDATES }) then
        CS[c].groups.listed = { filter = filters[2], cap = RAID_BUFFS }
        made = made + 1
    end
    if made == 0 then error("no raid buff group") end
    CS[c].unit = rec.unit or "none"
    c:SetUnit(rec.unit or "none")
end

local function createRaidBuffs(rec)
    local clip = CreateFrame("Frame", nil, rec.content)
    clip:SetSize(RAID_BUFFS * (RAID_BUFF_SIZE + RAID_BUFF_GAP), RAID_BUFF_SIZE)
    clip:SetPoint("BOTTOMRIGHT", rec.health, "BOTTOMRIGHT", -2, 2)
    clip:SetFrameLevel(rec.health:GetFrameLevel() + 3)
    clip:SetClipsChildren(true)
    propagateClicks(clip)
    rec.raidBuffClip = clip
    for _, filters in ipairs(A.RAID_BUFF_FILTERS) do
        local c = newContainer(clip)
        if not c then break end
        propagateClicks(c)
        if pcall(buildRaidBuffs, rec, c, clip, filters) then
            rec.raidBuffs = c
            return
        end
        CS[c] = nil
        pcall(c.Hide, c)
    end
end

-----------------------------------------------------------------------------
-- Raid: up to three small debuff icons inside the frame (bottom left,
-- dispellable first) and the dispel-colour edge round the health bar.
-- The same containers and keys as a party view, so the unit follows the same way.
-----------------------------------------------------------------------------
local RAID_ICONS, RAID_SIZE, RAID_GAP = 3, 12, 1
A.RAID_ICONS, A.RAID_SIZE = RAID_ICONS, RAID_SIZE

function A.CreateRaid(rec)
    propagateClicks(rec.content)
    local clip = CreateFrame("Frame", nil, rec.content)
    clip:SetSize(RAID_ICONS * (RAID_SIZE + RAID_GAP), RAID_SIZE)
    clip:SetPoint("BOTTOMLEFT", rec.health, "BOTTOMLEFT", 2, 2)
    clip:SetFrameLevel(rec.health:GetFrameLevel() + 3)
    clip:SetClipsChildren(true)
    propagateClicks(clip)
    rec.partyDebuffClip = clip
    rec.dispelHolder = newHolder(rec.content)
    for _, filters in ipairs(A.PARTY_FILTERS) do
        local c = newContainer(clip)
        if not c then break end
        propagateClicks(c)
        if pcall(buildPartyDebuffs, rec, c, clip, filters, RAID_ICONS, RAID_SIZE, RAID_GAP) then
            rec.partyDebuffs = c
            if type(c.AddAuraSlot) == "function" then
                local d = newContainer(rec.dispelHolder)
                if d and pcall(buildDispelSlots, rec, d, filters[1]) then
                    rec.dispelSlots = d
                elseif d then
                    CS[d] = nil
                    pcall(d.Hide, d)
                end
            end
            break
        end
        CS[c] = nil
        pcall(c.Hide, c)
    end
    createRaidBuffs(rec)
    A.ApplyRaid(rec)
end

-- options raidDebuffs, raidBuffs (shown through the holders: any time)
function A.ApplyRaid(rec)
    local on = ns.db.raidDebuffs and true or false
    setVisible(rec.partyDebuffClip, on)
    setVisible(rec.dispelHolder, on)
    setVisible(rec.raidBuffClip, ns.db.raidBuffs and true or false)
end

local PARTY_CONTAINERS = { "partyDebuffs", "dispelSlots", "partyBuffs", "raidBuffs" }

-- The group header gave the party button another unit (also in combat): the
-- containers follow; a new person on the same token reads again.
function A.SetPartyUnit(rec, unit, newPerson)
    local token = unit or "none"
    -- the frames over the icons carry the member's unit (plain frames of ours)
    local hits = rec.auraHits
    if hits then
        for i = 1, #hits do hits[i]:SetAttribute("unit", unit) end
    end
    for _, key in ipairs(PARTY_CONTAINERS) do
        local c = rec[key]
        local s = c and CS[c]
        if s then
            if s.unit ~= token then
                pcall(c.SetUnit, c, token)
                s.unit = token
                pcall(c.UpdateAllAuras, c)
            elseif newPerson then
                pcall(c.UpdateAllAuras, c)
            end
        end
    end
    if rec.partyBuffs then
        local s = CS[rec.partyBuffs]
        if s then s.far = nil end
        applyFar(rec.partyBuffs, farOf(unit))
    end
end

-- The slow check: a container left on an old token (the header changed the
-- unit while it was not there yet) is set again.
function A.AuditParty(rec)
    local token = rec.unit or "none"
    for _, key in ipairs(PARTY_CONTAINERS) do
        local c = rec[key]
        if c and type(c.GetUnit) == "function" then
            local ok, u = pcall(c.GetUnit, c)
            u = ok and Kit.Str(u) or nil
            if u and u ~= token then
                pcall(c.SetUnit, c, token)
                pcall(c.UpdateAllAuras, c)
                if CS[c] then CS[c].unit = token end
            end
        end
    end
end

-----------------------------------------------------------------------------
-- Nameplates: my debuffs above the name (5 x 18 px), click-through
-----------------------------------------------------------------------------
A.PLATE_FILTERS = { "HARMFUL|INCLUDE_NAME_PLATE_ONLY|PLAYER", "HARMFUL|PLAYER" }
local PLATE_COUNT, PLATE_SIZE, PLATE_GAP = 5, 18, 2

local function buildPlateRow(w, c, filter)
    c:ClearAllPoints()
    c:SetPoint("BOTTOM", w.name, "TOP", 0, 2)
    c:SetSize(1, 1)
    flow(c, "BOTTOMLEFT", true, nil)
    c:AddAuraGroup("debuffs", filter, {
        maxFrameCount = PLATE_COUNT,
        initializeFrame = makeInit({ debuff = true, size = PLATE_SIZE }),
        layout = layoutOf(PLATE_SIZE, PLATE_GAP),
    })
    CS[c].groups.debuffs = { filter = filter, cap = PLATE_COUNT }
    CS[c].unit = "none"
    c:SetUnit("none")
end

-- a container for a plate widget; also tried in combat (the plates that come
-- in a fight need one); nil when the client refuses it now
function A.CreatePlateRow(w)
    w.debuffHolder = w.debuffHolder or newHolder(w)
    for _, filter in ipairs(A.PLATE_FILTERS) do
        local c = newContainer(w.debuffHolder)
        if not c then return nil end
        if pcall(buildPlateRow, w, c, filter) then return c end
        CS[c] = nil
        pcall(c.Hide, c)
    end
    return nil
end

function A.BindPlate(c, unit)
    local s = c and CS[c]
    if not s then return end
    local token = unit or "none"
    if s.unit ~= token then
        pcall(c.SetUnit, c, token)
        s.unit = token
    end
    if unit then pcall(c.UpdateAllAuras, c) end
end

-----------------------------------------------------------------------------
-- When auras can be touched again: buttons made at an older size are resized
-----------------------------------------------------------------------------
function A.OnLift()
    if not ns.views then return end
    for _, rec in pairs(ns.views) do
        if rec.auraRow then A.ApplyRow(rec) end
        if rec.partyDebuffs or rec.partyBuffs or rec.raidBuffs then A.ApplyParty(rec) end
    end
end

-- for the developer check: plain facts about a container
function A.Describe(c)
    local s = c and CS[c]
    if not s then return nil end
    local out = { unit = s.unit, far = s.far and true or false, size = s.size, groups = {} }
    for key, g in pairs(s.groups) do
        out.groups[key] = { filter = g.filter, cap = g.cap, size = g.size }
    end
    local okS, shown = pcall(c.IsShown, c)
    local okV, visible = pcall(c.IsVisible, c)
    out.shown = okS and Kit.Bool(shown)
    out.visible = okV and Kit.Bool(visible)
    return out
end
