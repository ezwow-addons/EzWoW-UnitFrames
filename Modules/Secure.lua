--===========================================================================
-- EzWoW - Unit Frames
-- Modules/Secure.lua : the secure skeleton (unit buttons, party group header
--                      and its holder, eight raid group headers and theirs),
--                      positions, sizes, visibility
--===========================================================================
-- Made at PLAYER_LOGIN, also after a /reload in combat. Everything protected
-- (attributes, clicks, sizes, points, scale, unit watch, state driver, header
-- attributes) goes through Kit.AfterCombat: at once out of combat, else when
-- combat ends, in the order asked, one entry per key.
-- In combat the game itself shows and hides the frames (unit watch, the
-- holder's state driver) and hands party members to the header's buttons
-- (also re-sorting them); our code then only paints.
-- Nothing is written on the secure buttons: each has a view (rec) that holds
-- our parts and the unit it shows.
local _, ns = ...
local Kit, P = ns.Kit, ns.P
local type, pairs, ipairs, pcall, tostring = type, pairs, ipairs, pcall, tostring

local S = {}
ns.Secure = S

ns.views = {}        -- key -> view (player, target, targettarget, focus, pet, party1..5)
ns.viewList = {}     -- every view
ns.partyViews = {}   -- the header's buttons in slot order
ns.raidViews = {}    -- the raid headers' buttons (group by group)
ns.groupPetViews = {} -- the party and raid pet buttons
ns.roots = {}        -- key -> secure root (unit button, or the party holder)
local byButton = {}  -- secure button -> view
S.byButton = byButton

S.PARTY_SLOTS = 5                               -- me + four members
S.PARTY_GAP = 10
S.PARTY_ROLE_ORDER = "TANK,HEALER,DAMAGER,NONE" -- tanks, healers, then the rest
-- the holder hides in a raid (unless partyInRaid); unit tokens follow the
-- roster at once, also in combat
S.PARTY_VISIBILITY = "[group:raid] hide; show"

-- Raid: one header per group (1-8), side by side, five members each, the
-- group's name above it. The holder shows only in a raid.
S.RAID_GROUPS, S.RAID_SLOTS = 8, 5
S.RAID_GAP, S.RAID_GROUP_GAP, S.RAID_LABEL = 4, 6, 13
S.RAID_NUMBER_W = 14     -- groups in rows: the column of group numbers
S.RAID_VISIBILITY = "[group:raid] show; hide"
S.GROUP_PET_GAP = 4

-- default spots: offsets from the screen centre (UI units)
S.DEFAULT_POS = {
    player       = { -270, -190 },
    target       = { 270, -190 },
    targettarget = { 480, -168 },
    focus        = { -520, -40 },
    pet          = { -486, -190 },
    party        = { -720, 120 },
    raid         = { -330, 170 },
}

local SINGLES = {
    { key = "player", unit = "player", size = "big", opts = { portraitSide = "LEFT" } },
    { key = "target", unit = "target", size = "big", opts = { portraitSide = "RIGHT" } },
    { key = "targettarget", unit = "targettarget", size = "small", opts = {} },
    { key = "focus", unit = "focus", size = "focus", opts = {} },
    { key = "pet", unit = "pet", size = "pet", opts = {} },
}
S.SINGLES = SINGLES

local function newView(key, unit, sizeKey, opts)
    local rec = { key = key, unit = unit, sizeKey = sizeKey, opts = opts or {}, dirty = {} }
    ns.views[key] = rec
    ns.viewList[#ns.viewList + 1] = rec
    return rec
end

-- a click-casting addon took our buttons (it brings this global)
local function clickCasterPresent()
    return _G.ClickCastHeader ~= nil
end
S.ClickCasterPresent = clickCasterPresent

-----------------------------------------------------------------------------
-- Scripts of the secure buttons (set once when made; later only hooks)
-----------------------------------------------------------------------------
local function onEnter(button)
    local rec = byButton[button]
    if not rec then return end
    rec.hover:Show()
    if ns.EditMode then ns.EditMode.QuickEnter(rec) end
    local unit = rec.unit
    if not unit or P.Exists(unit) == false then return end
    if type(GameTooltip_SetDefaultAnchor) == "function" then
        GameTooltip_SetDefaultAnchor(GameTooltip, button)
    else
        GameTooltip:SetOwner(button, "ANCHOR_BOTTOMRIGHT")
    end
    -- Hovering the frame makes its unit the "mouseover" unit. In instances the
    -- tooltip of a group token ("party1") can't be read by tooltip addons; the
    -- same person's "mouseover" tooltip can.
    if P.Exists("mouseover") == true and P.Bool(UnitIsUnit, "mouseover", unit) == true then unit = "mouseover" end
    -- a plain call like the game's own frames: an error in a tooltip hook must
    -- not silently stop the hooks after it
    GameTooltip:SetUnit(unit)
    if rec.key == "pet" and ns.ClassBar.AddHappinessLines(GameTooltip) then GameTooltip:Show() end
end

local function onLeave(button)
    local rec = byButton[button]
    if rec then rec.hover:Hide() end
    if ns.EditMode then ns.EditMode.QuickLeave(rec) end
    local ok, owned = pcall(GameTooltip.IsOwned, GameTooltip, button)
    if not ok or owned then GameTooltip:Hide() end
end

local function onShow(button)
    local rec = byButton[button]
    if not rec then return end
    if ns.Events then
        if rec.groupPet and rec.unit then ns.Events.EnsureTracker(rec.unit) end
        ns.Events.Shown(rec, true)
    end
    if rec.raid then S.RaidLabels() end
    ns.Paint.Full(rec)
end

local function onHide(button)
    local rec = byButton[button]
    if rec and ns.Events then ns.Events.Shown(rec, false) end
    if rec and rec.raid then S.RaidLabels() end
end

local function onMouseDown(button, mouseButton)
    local rec = byButton[button]
    if rec and ns.EditMode then ns.EditMode.QuickDown(rec, mouseButton) end
end

local function onMouseUp(button, mouseButton)
    local rec = byButton[button]
    if rec and ns.EditMode then ns.EditMode.QuickUp(rec, mouseButton) end
end

local function hookButton(button)
    button:SetScript("OnEnter", onEnter)
    button:SetScript("OnLeave", onLeave)
    button:HookScript("OnShow", onShow)
    button:HookScript("OnHide", onHide)
    button:HookScript("OnMouseDown", onMouseDown)
    button:HookScript("OnMouseUp", onMouseUp)
end

-- The header gave a party button another unit (also in combat): only our
-- view follows. The header sets the unit again on every pass; the same
-- person again is skipped.
local function onAttributeChanged(button, name, value)
    if name ~= "unit" then return end
    local rec = byButton[button]
    if not rec then return end
    local unit = Kit.Str(value)
    if unit == "" then unit = nil end
    local guid = unit and P.GUID(unit) or nil
    if unit == rec.unit and guid ~= nil and guid == rec.guid then return end
    local newPerson = guid == nil or guid ~= rec.guid
    rec.unit, rec.guid = unit, guid
    if ns.Events then ns.Events.UnitsChanged() end
    ns.Auras.SetPartyUnit(rec, unit, newPerson)
    if unit and button:IsVisible() then ns.Paint.Full(rec) end
end

-----------------------------------------------------------------------------
-- Making (PLAYER_LOGIN; plain frame creation, allowed also in combat)
-----------------------------------------------------------------------------
function S.Create()
    if S.created then return end
    S.created = true
    local combat = Kit.InCombat()
    for _, def in ipairs(SINGLES) do
        local rec = newView(def.key, def.unit, def.size, def.opts)
        local b = CreateFrame("Button", "EzWoWUF_" .. def.key, UIParent, "SecureUnitButtonTemplate")
        rec.button = b
        byButton[b] = rec
        if not combat then b:Hide() end
        ns.Paint.Build(rec, b)
        hookButton(b)
        ns.roots[def.key] = b
    end
    local player, target, focus, pet = ns.views.player, ns.views.target, ns.views.focus, ns.views.pet
    ns.ClassBar.BuildExtras(player)
    ns.ClassBar.BuildTicker(player)
    -- my own cast bar over the player frame, like the target's (the game's
    -- bar is put away while it's on: Modules/Blizzard.lua)
    ns.Castbar.Create(player, player.content, true)
    ns.Castbar.Create(target, target.content, true)
    -- the focus like the target: cast bar above, buffs and debuffs below
    ns.Castbar.Create(focus, focus.content, true)
    ns.ClassBar.BuildHappiness(pet)
    -- aura rows (the player's leaves room for combo points / druid mana); a
    -- row the client refuses now is made again when combat ends
    player.rowOffset, target.rowOffset, focus.rowOffset = 26, 4, 4
    for _, rec in ipairs({ player, target, focus }) do ns.Auras.CreateRow(rec, rec.rowOffset) end

    local holder = CreateFrame("Frame", "EzWoWUF_PartyHolder", UIParent, "SecureHandlerStateTemplate")
    local header = CreateFrame("Frame", "EzWoWUF_PartyHeader", holder, "SecureGroupHeaderTemplate")
    S.holder, S.header = holder, header
    ns.roots.party = holder
    ns.partyHeader = header

    local raidHolder = CreateFrame("Frame", "EzWoWUF_RaidHolder", UIParent, "SecureHandlerStateTemplate")
    S.raidHolder = raidHolder
    S.raidHeaders, S.raidLabels = {}, {}
    for g = 1, S.RAID_GROUPS do
        S.raidHeaders[g] = CreateFrame("Frame", "EzWoWUF_RaidGroup" .. g, raidHolder, "SecureGroupHeaderTemplate")
        -- (a plain text on the holder: no mouse)
        local label = raidHolder:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        label:SetTextColor(ns.Style.textMuted[1], ns.Style.textMuted[2], ns.Style.textMuted[3])
        label:Hide()
        S.raidLabels[g] = label
    end
    ns.roots.raid = raidHolder
end

-- Raid groups: side by side (each group a column, its name above) or in rows
-- (each group a row, its number on the left). Shared by the real frames and
-- the edit-mode preview; nil = the setting.
function S.RaidHorizontal(horizontal)
    if horizontal == nil then horizontal = ns.db.raidHorizontal end
    return horizontal and true or false
end

-- top-left of group g in the holder
function S.RaidGroupSpot(g, horizontal)
    local size = ns.SIZES.raid
    if S.RaidHorizontal(horizontal) then
        return S.RAID_NUMBER_W, -(g - 1) * (ns.FrameHeight(size) + S.RAID_GROUP_GAP)
    end
    return (g - 1) * (size.w + S.RAID_GROUP_GAP), -S.RAID_LABEL
end

-- top-left of member i of group g
function S.RaidSlotSpot(g, i, horizontal)
    horizontal = S.RaidHorizontal(horizontal)
    local size = ns.SIZES.raid
    local x, y = S.RaidGroupSpot(g, horizontal)
    if horizontal then return x + (i - 1) * (size.w + S.RAID_GAP), y end
    return x, y - (i - 1) * (ns.FrameHeight(size) + S.RAID_GAP)
end

function S.RaidSize(horizontal)
    local size = ns.SIZES.raid
    local fh = ns.FrameHeight(size)
    if S.RaidHorizontal(horizontal) then
        return S.RAID_NUMBER_W + S.RAID_SLOTS * size.w + (S.RAID_SLOTS - 1) * S.RAID_GAP,
            S.RAID_GROUPS * fh + (S.RAID_GROUPS - 1) * S.RAID_GROUP_GAP
    end
    return S.RAID_GROUPS * size.w + (S.RAID_GROUPS - 1) * S.RAID_GROUP_GAP,
        S.RAID_LABEL + S.RAID_SLOTS * fh + (S.RAID_SLOTS - 1) * S.RAID_GAP
end

function S.PlaceRaidLabel(label, parent, g, horizontal)
    horizontal = S.RaidHorizontal(horizontal)
    local x, y = S.RaidGroupSpot(g, horizontal)
    label:ClearAllPoints()
    if horizontal then
        label:SetPoint("RIGHT", parent, "TOPLEFT", x - 3, y - ns.FrameHeight(ns.SIZES.raid) / 2)
    else
        label:SetPoint("BOTTOMLEFT", parent, "TOPLEFT", x + 2, y + 2)
    end
end

function S.RaidLabelText(g, horizontal)
    if S.RaidHorizontal(horizontal) then return tostring(g) end
    return ns:L("raidGroup"):format(g)
end

-- the raid headers' direction and gaps
S.RAID_KEYS = { "point", "xOffset", "yOffset" }
function S.RaidAttributes(out, horizontal)
    out = out or {}
    horizontal = S.RaidHorizontal(horizontal)
    out.point = horizontal and "LEFT" or "TOP"
    out.xOffset = horizontal and S.RAID_GAP or 0
    out.yOffset = horizontal and 0 or -S.RAID_GAP
    return out, horizontal
end

-- the name of each raid group that has someone in it (any time: plain texts)
function S.RaidLabels()
    local labels = S.raidLabels
    if not labels then return end
    for g, label in ipairs(labels) do
        local h = S.raidHeaders[g]
        local first = h and (h[1] or h:GetAttribute("child1"))
        local on = first ~= nil and first:IsShown() and true or false
        if on then label:SetText(S.RaidLabelText(g, S.raidHorizontal)) end
        label:SetShown(on)
    end
end

-- a button the header made becomes a party view
local function adoptChild(child, slot)
    if byButton[child] then return byButton[child] end
    local rec = newView("party" .. slot, nil, "party", { label = "party" })
    rec.inHeader, rec.slot, rec.rootKey = true, slot, "party"
    rec.button = child
    byButton[child] = rec
    ns.Paint.Build(rec, child)
    ns.Auras.CreateParty(rec)
    hookButton(child)
    child:HookScript("OnAttributeChanged", onAttributeChanged)
    ns.partyViews[slot] = rec
    -- the unit it holds already
    local unit = Kit.Str(child:GetAttribute("unit"))
    if unit and unit ~= "" then onAttributeChanged(child, "unit", unit) end
    return rec
end

-- a button a raid header made becomes a raid view
local function adoptRaidChild(child, group, slot)
    if byButton[child] then return byButton[child] end
    local rec = newView("raid" .. group .. "_" .. slot, nil, "raid", { label = "raid" })
    rec.inHeader, rec.raid, rec.rootKey, rec.group, rec.slot = true, true, "raid", group, slot
    rec.button = child
    byButton[child] = rec
    ns.Paint.Build(rec, child)
    ns.Auras.CreateRaid(rec)
    hookButton(child)
    child:HookScript("OnAttributeChanged", onAttributeChanged)
    ns.raidViews[#ns.raidViews + 1] = rec
    local unit = Kit.Str(child:GetAttribute("unit"))
    if unit and unit ~= "" then onAttributeChanged(child, "unit", unit) end
    return rec
end

local function setClicks(b, unit)
    if unit then b:SetAttribute("unit", unit) end
    b:SetAttribute("*type1", "target")
    b:SetAttribute("*type2", "togglemenu")
    b:RegisterForClicks("AnyUp")
    -- the frame uses only the left and right buttons: middle and side buttons go
    -- to the player's key bindings (mouseover heals bound to them); a
    -- click-casting addon decides itself
    if b.SetPassThroughButtons and not clickCasterPresent() then
        pcall(b.SetPassThroughButtons, b, "MiddleButton", "Button4", "Button5")
    end
    b:SetMovable(true)
    b:SetClampedToScreen(true)
end

-- our unit buttons in the table click-casting addons read
local function registerClickCast(b)
    local reg = _G.ClickCastFrames
    if type(reg) ~= "table" then
        reg = {}
        _G.ClickCastFrames = reg
    end
    reg[b] = true
end

function S.PlacePetStrip(strip, holder)
    strip:ClearAllPoints()
    strip:SetPoint("BOTTOMLEFT", holder, "TOPLEFT", 0, S.GROUP_PET_GAP)
end

function S.PlacePartyPet(pet, owner, horizontal)
    local gap = S.GROUP_PET_GAP + ns.Auras.PartyDebuffSpace(horizontal)
    pet:ClearAllPoints()
    if horizontal then
        pet:SetPoint("BOTTOMLEFT", owner, "TOPLEFT", 0, gap)
    else
        pet:SetPoint("LEFT", owner, "RIGHT", gap, 0)
    end
end

local function adoptGroupPet(button, key, slot, unit)
    local rec = newView(key .. "Pet" .. slot, unit, "groupPet", { label = "pet" })
    rec.button, rec.rootKey, rec.groupPet = button, key, true
    byButton[button] = rec
    ns.groupPetViews[#ns.groupPetViews + 1] = rec
    setClicks(button, unit)
    ns.Paint.Build(rec, button)
    ns.Paint.Layout(rec)
    hookButton(button)
end

-- The party header runs this after assigning a unit to a member button.
-- Keep its pet attached through secure role sorting and roster changes.
local PARTY_PET_UNIT = [[
    local owner = self:GetAttribute("unit")
    local unit
    if owner == "player" then
        unit = "pet"
    elseif owner then
        local index = owner:match("^party(%d+)$")
        if index then unit = "partypet" .. index end
    end
    local pet = self:GetFrameRef("partyPet")
    if pet:GetAttribute("unit") == unit then return end
    pet:Hide(true)
    pet:SetAttribute("unit", unit)
    if unit and UnitExists(unit) then pet:Show(true) end
]]

local function configurePartyPet(owner, horizontal)
    local button = CreateFrame("Button", "EzWoWUF_PartyPetsUnitButton" .. owner.slot, owner.button,
        "SecureUnitButtonTemplate")
    local size = ns.SIZES.groupPet
    button:Hide()
    button:SetSize(size.w, ns.FrameHeight(size))
    S.PlacePartyPet(button, owner.button, horizontal)
    adoptGroupPet(button, "party", owner.slot)
    button:HookScript("OnAttributeChanged", onAttributeChanged)
    owner.petButton = button
    SecureHandlerSetFrameRef(owner.button, "partyPet", button)
    owner.button:SetAttribute("refreshUnitChange", PARTY_PET_UNIT)
    RegisterUnitWatch(button)
end

-- Raid indices can outnumber the current roster count. Watch every raid pet
-- token and let restricted code keep the visible buttons packed during combat.
local function configureRaidPets(holder)
    local strip = CreateFrame("Frame", "EzWoWUF_RaidPets", holder, "SecureHandlerStateTemplate")
    S.PlacePetStrip(strip, holder)
    strip:SetSize(1, 1)
    local size, gap = ns.SIZES.groupPet, S.GROUP_PET_GAP
    local height = ns.FrameHeight(size)
    local slots = S.RAID_GROUPS * S.RAID_SLOTS
    strip:SetAttribute("layoutPets", ([=[
        local x, y, column, position = 0, 0, 0, 1
        for i = 1, %d do
            local button = self:GetFrameRef("pet" .. i)
            if button:GetAttribute("state-unitexists") then
                if button:GetAttribute("petPosition") ~= position then
                    button:ClearAllPoints()
                    button:SetPoint("BOTTOMLEFT", self, "BOTTOMLEFT", x, y)
                    button:SetAttribute("petPosition", position)
                end
                button:Show(true)
                position = position + 1
                column = column + 1
                if column == %d then
                    x, y, column = 0, y + %d, 0
                else
                    x = x + %d
                end
            else
                button:Hide(true)
            end
        end
    ]=]):format(slots, S.PARTY_SLOTS, height + gap, size.w + gap))
    local buttons = {}
    for i = 1, slots do
        local button = CreateFrame("Button", "EzWoWUF_RaidPetsUnitButton" .. i, strip,
            "SecureUnitButtonTemplate,SecureHandlerStateTemplate")
        button:Hide()
        button:SetSize(size.w, height)
        adoptGroupPet(button, "raid", i, "raidpet" .. i)
        strip:SetFrameRef("pet" .. i, button)
        button:SetFrameRef("petStrip", strip)
        button:SetAttribute("_onstate-unitexists", [[self:GetFrameRef("petStrip"):RunAttribute("layoutPets")]])
        buttons[i] = button
    end
    for _, button in ipairs(buttons) do RegisterUnitWatch(button, true) end
    return strip
end

-- Header settings: me in the list, role order, direction, gaps. A nil value
-- clears the attribute (no grouping = group order with me first).
function S.HeaderAttributes(out)
    out = out or {}
    local db = ns.db
    local horizontal = db.partyHorizontal and true or false
    local byRole = db.partyRoleOrder and true or false
    local buffRow = ns.PartyBuffRow()
    local gap = horizontal and S.PARTY_GAP or (S.PARTY_GAP + buffRow)
    out.showPlayer = db.partyShowPlayer and true or false
    out.groupBy = byRole and "ASSIGNEDROLE" or nil
    out.groupingOrder = byRole and S.PARTY_ROLE_ORDER or nil
    out.sortMethod = "INDEX"
    out.point = horizontal and "LEFT" or "TOP"
    out.xOffset = horizontal and S.PARTY_GAP or 0
    out.yOffset = horizontal and 0 or -gap
    return out, gap, horizontal, buffRow
end
S.HEADER_KEYS = { "showPlayer", "groupBy", "groupingOrder", "sortMethod", "point", "xOffset", "yOffset" }

-- Writes header attributes that changed. Every attribute change makes the
-- header sort again, so they go in while it is hidden (one sort when it shows
-- again), and the buttons' old anchors go first (the header never clears them:
-- a button kept a point from the last layout and sat off to the side).
local function writeHeader(attrs, force)
    local header = S.header
    local changed = force
    if not changed then
        for _, k in ipairs(S.HEADER_KEYS) do
            if header:GetAttribute(k) ~= attrs[k] then
                changed = true
                break
            end
        end
    end
    if not changed then return false end
    local shown = header:IsShown()
    if shown then header:Hide() end
    for _, k in ipairs(S.HEADER_KEYS) do header:SetAttribute(k, attrs[k]) end
    for _, rec in pairs(ns.partyViews) do rec.button:ClearAllPoints() end
    if shown then header:Show() end
    S.headerWrites = (S.headerWrites or 0) + 1
    return true
end

-- The raid groups' direction and spots (protected: out of combat). As for the
-- party: the attributes go in while a header is hidden (one sort when it shows
-- again), and its buttons' old anchors go first.
local raidScratch = {}
local function arrangeRaid(force)
    local attrs, horizontal = S.RaidAttributes(raidScratch)
    local size = ns.SIZES.raid
    local sig = ("%s:%d:%d"):format(tostring(horizontal), size.w, ns.FrameHeight(size))
    if not force and S.raidArranged == sig then return false end
    local holder = S.raidHolder
    for g, h in ipairs(S.raidHeaders) do
        local shown = h:IsShown()
        if shown then h:Hide() end
        for _, k in ipairs(S.RAID_KEYS) do h:SetAttribute(k, attrs[k]) end
        for i = 1, S.RAID_SLOTS do
            local child = h[i] or h:GetAttribute("child" .. i)
            if child then child:ClearAllPoints() end
        end
        local x, y = S.RaidGroupSpot(g, horizontal)
        h:ClearAllPoints()
        h:SetPoint("TOPLEFT", holder, "TOPLEFT", x, y)
        S.PlaceRaidLabel(S.raidLabels[g], holder, g, horizontal)
        if shown then h:Show() end
    end
    S.raidArranged, S.raidHorizontal = sig, horizontal
    S.raidWrites = (S.raidWrites or 0) + 1
    return true
end

-- One time: attributes and clicks of every button, the header's children.
local function configure()
    if S.configured then return end
    local header, holder = S.header, S.holder
    for _, def in ipairs(SINGLES) do
        local b = ns.views[def.key].button
        setClicks(b, def.unit)
    end
    holder:SetMovable(true)
    holder:SetClampedToScreen(true)
    local size = ns.SIZES.party
    header:SetAttribute("template", "SecureUnitButtonTemplate")
    header:SetAttribute("templateType", "Button")
    header:SetAttribute("initialConfigFunction", ("self:SetWidth(%d) self:SetHeight(%d)"):format(size.w, ns.FrameHeight(size)))
    header:SetAttribute("showParty", true)
    header:SetAttribute("showRaid", false)
    header:SetAttribute("showSolo", false)
    header:SetAttribute("unitsPerColumn", S.PARTY_SLOTS)
    header:SetAttribute("maxColumns", 1)
    local attrs, _, horizontal = S.HeaderAttributes()
    for _, k in ipairs(S.HEADER_KEYS) do header:SetAttribute(k, attrs[k]) end
    header:ClearAllPoints()
    header:SetPoint("TOPLEFT", holder, "TOPLEFT", 0, 0)
    -- all five buttons are made now: the header handles only what is visible,
    -- and a negative starting index makes it build every button; the real
    -- index then hides the empty ones
    holder:Show()
    header:SetAttribute("startingIndex", 1 - S.PARTY_SLOTS)
    header:Show()
    for i = 1, S.PARTY_SLOTS do
        local child = header[i] or header:GetAttribute("child" .. i)
        if child then
            setClicks(child, nil)
            configurePartyPet(adoptChild(child, i), horizontal)
        end
    end
    header:SetAttribute("startingIndex", 1)
    -- the raid groups: the same buttons and clicks; each header takes the
    -- members of its group (all five buttons made now, as for the party)
    local raidHolder = S.raidHolder
    raidHolder:SetMovable(true)
    ns.Readiness.Attach(raidHolder)
    raidHolder:SetClampedToScreen(true)
    raidHolder:Show()
    local rsize = ns.SIZES.raid
    local init = ("self:SetWidth(%d) self:SetHeight(%d)"):format(rsize.w, ns.FrameHeight(rsize))
    local rattrs, rhorizontal = S.RaidAttributes(raidScratch)
    for g, h in ipairs(S.raidHeaders) do
        h:SetAttribute("template", "SecureUnitButtonTemplate")
        h:SetAttribute("templateType", "Button")
        h:SetAttribute("initialConfigFunction", init)
        h:SetAttribute("showRaid", true)
        h:SetAttribute("showParty", false)
        h:SetAttribute("showPlayer", true)
        h:SetAttribute("showSolo", false)
        h:SetAttribute("groupFilter", tostring(g))
        for _, k in ipairs(S.RAID_KEYS) do h:SetAttribute(k, rattrs[k]) end
        local x, y = S.RaidGroupSpot(g, rhorizontal)
        h:ClearAllPoints()
        h:SetPoint("TOPLEFT", raidHolder, "TOPLEFT", x, y)
        S.PlaceRaidLabel(S.raidLabels[g], raidHolder, g, rhorizontal)
        h:SetAttribute("sortMethod", "INDEX")
        h:SetAttribute("unitsPerColumn", S.RAID_SLOTS)
        h:SetAttribute("maxColumns", 1)
        h:SetAttribute("startingIndex", 1 - S.RAID_SLOTS)
        h:Show()
        h:SetAttribute("startingIndex", 1)
        for i = 1, S.RAID_SLOTS do
            local child = h[i] or h:GetAttribute("child" .. i)
            if child then
                setClicks(child, nil)
                adoptRaidChild(child, g, i)
            end
        end
    end
    S.raidArranged = ("%s:%d:%d"):format(tostring(rhorizontal), rsize.w, ns.FrameHeight(rsize))
    S.raidHorizontal = rhorizontal
    S.raidPets = configureRaidPets(raidHolder)
    ns.Events.UnitsChanged()
    for _, rec in ipairs(ns.viewList) do registerClickCast(rec.button) end
    S.configured = true
end

-----------------------------------------------------------------------------
-- Positions and sizes (protected)
-----------------------------------------------------------------------------
local FRAME_SCALE_MIN, FRAME_SCALE_MAX = 0.5, 2.0
S.FRAME_SCALE_MIN, S.FRAME_SCALE_MAX = FRAME_SCALE_MIN, FRAME_SCALE_MAX

function S.FrameScale(key)
    local own = Kit.Num(ns.db.frameScales and ns.db.frameScales[key]) or 1
    return math.max(FRAME_SCALE_MIN, math.min(FRAME_SCALE_MAX, own))
end

function S.RootScale(key)
    return ns.db.scale * S.FrameScale(key)
end

function S.Position(key)
    return ns.db.positions[key] or S.DEFAULT_POS[key]
end

function S.ApplyPosition(key)
    local root = ns.roots[key]
    if not root then return end
    local pos = S.Position(key)
    local scale = S.RootScale(key)
    root:SetScale(scale)
    root:ClearAllPoints()
    root:SetPoint("CENTER", UIParent, "CENTER", pos[1] / scale, pos[2] / scale)
end

-- frames that sit next to another one move along with it, keeping their offset
S.FOLLOWERS = { target = { "targettarget" }, player = { "pet" } }

-- Saves where `frame` (the root itself, or its preview of the same scale)
-- now sits, in UI units from the screen centre, and puts the root there.
function S.SavePosition(key, frame)
    frame = frame or ns.roots[key]
    if not frame then return end
    local cx, cy = frame:GetCenter()
    cx, cy = Kit.Num(cx), Kit.Num(cy)
    if not cx or not cy then return end
    local scale = Kit.Num(frame:GetScale()) or 1
    local ux, uy = UIParent:GetCenter()
    local old = S.Position(key)
    local new = { math.floor(cx * scale - ux + 0.5), math.floor(cy * scale - uy + 0.5) }
    ns.db.positions[key] = new
    local dx, dy = new[1] - old[1], new[2] - old[2]
    if dx ~= 0 or dy ~= 0 then
        for _, follower in ipairs(S.FOLLOWERS[key] or {}) do
            local pos = S.Position(follower)
            ns.db.positions[follower] = { pos[1] + dx, pos[2] + dy }
        end
    end
    Kit.AfterCombat("EzWoWUF.positions", S.ApplyPositions)
end

function S.ApplyPositions()
    for key in pairs(ns.roots) do S.ApplyPosition(key) end
    if ns.EditMode then ns.EditMode.Follow() end
end

local headerScratch = {}

-- sizes, scale, points, header layout; also the content inside (its width
-- follows the button)
function S.Layout(noRefresh)
    if not S.configured then return end
    local db = ns.db
    for _, def in ipairs(SINGLES) do
        local rec = ns.views[def.key]
        rec.button:SetSize(ns.FrameWidth(rec), ns.FrameHeight(ns.SIZES[rec.sizeKey]))
        ns.Paint.Layout(rec)
    end
    local player = ns.views.player
    ns.ClassBar.LayoutExtras(player)
    local size = ns.SIZES.party
    local height = ns.FrameHeight(size)
    local attrs, gap, horizontal, buffRow = S.HeaderAttributes(headerScratch)
    local slots = db.partyShowPlayer and S.PARTY_SLOTS or (S.PARTY_SLOTS - 1)
    local w, h
    if horizontal then
        w, h = slots * size.w + (slots - 1) * S.PARTY_GAP, height + buffRow
    else
        w, h = size.w, slots * height + (slots - 1) * gap
    end
    local holder = S.holder
    local resized = S.holderW ~= w or S.holderH ~= h
    -- a holder resize makes the header handle its buttons again: bracketed
    if resized then
        local shown = S.header:IsShown()
        if shown then S.header:Hide() end
        holder:SetSize(w, h)
        S.holderW, S.holderH = w, h
        if shown then S.header:Show() end
    end
    writeHeader(attrs, false)
    for _, rec in pairs(ns.partyViews) do
        ns.Paint.Layout(rec)
        ns.Auras.ApplyParty(rec)
        S.PlacePartyPet(rec.petButton, rec.button, horizontal)
    end
    -- the raid holder: eight groups side by side (names above) or in rows
    -- (numbers on the left)
    arrangeRaid(false)
    local rw, rh = S.RaidSize(S.raidHorizontal)
    if S.raidW ~= rw or S.raidH ~= rh then
        S.raidHolder:SetSize(rw, rh)
        S.raidW, S.raidH = rw, rh
    end
    for _, rec in ipairs(ns.raidViews) do
        ns.Paint.Layout(rec)
        ns.Auras.ApplyRaid(rec)
    end
    S.RaidLabels()
    for _, rec in pairs(ns.views) do
        if rec.rowOffset and not rec.auraRow then ns.Auras.CreateRow(rec, rec.rowOffset) end
        if rec.auraRow then ns.Auras.ApplyRow(rec) end
    end
    S.ApplyPositions()
    S.laidOut = true
    if not noRefresh then ns.RefreshAll() end
end

-----------------------------------------------------------------------------
-- Visibility (protected): unit watch for the five frames, the holder's state
-- driver; a frame turned off is hidden. Never by alpha: a see-through secure
-- button would still take clicks and mouseover. In edit mode the real frames
-- are hidden (their previews are drawn instead); they come back at the end of
-- edit mode, which is out of combat (a fight ends edit mode at
-- PLAYER_REGEN_DISABLED, still before the lockdown).
-----------------------------------------------------------------------------
function S.Visibility(noRefresh)
    if not S.configured then return end
    local db = ns.db
    local editing = ns.EditMode and ns.EditMode.editing or false
    for _, def in ipairs(SINGLES) do
        local rec = ns.views[def.key]
        local b = rec.button
        local on = db.enabled[def.key] and not editing
        if type(UnregisterUnitWatch) == "function" then UnregisterUnitWatch(b) end
        if on then
            if type(RegisterUnitWatch) == "function" then
                RegisterUnitWatch(b)
            else
                b:SetShown(P.Exists(def.unit) == true)
            end
        else
            b:Hide()
        end
    end
    local holder = S.holder
    if type(UnregisterStateDriver) == "function" then UnregisterStateDriver(holder, "visibility") end
    if not db.enabled.party or editing then
        holder:Hide()
    elseif db.partyInRaid or type(RegisterStateDriver) ~= "function" then
        holder:Show()
    else
        RegisterStateDriver(holder, "visibility", S.PARTY_VISIBILITY)
    end
    -- the raid holder: only in a raid
    local raidHolder = S.raidHolder
    if type(UnregisterStateDriver) == "function" then UnregisterStateDriver(raidHolder, "visibility") end
    if not db.enabled.raid or editing then
        raidHolder:Hide()
    elseif type(RegisterStateDriver) ~= "function" then
        raidHolder:SetShown(P.Bool(IsInRaid) == true)
    else
        RegisterStateDriver(raidHolder, "visibility", S.RAID_VISIBILITY)
    end
    S.visibilityApplied = true
    if not noRefresh then ns.RefreshAll() end
end

-- A role change without a roster change: the header sorts again when shown
-- again (out of combat).
function S.Resort()
    if not S.configured then return end
    writeHeader(S.HeaderAttributes(headerScratch), true)
end

-- Everything protected, in order (PLAYER_LOGIN, or the end of combat).
function S.ApplyAll()
    configure()
    S.Layout(true)
    S.Visibility(true)
    ns.RefreshAll()
end
