--===========================================================================
-- EzWoW - Unit Frames
-- Modules/EditMode.lua : edit mode (previews you drag), and quick edit while
--                        locked (Ctrl + drag moves, Ctrl + wheel resizes)
--===========================================================================
-- Edit mode draws plain look-alike previews of every frame (and of five
-- party slots, and the eight raid groups) with sample content; you drag the preview, and the real frame
-- is put there afterwards. The real (secure) frames are hidden meanwhile (out
-- of combat; never just see-through: they would still take the mouse) and
-- come back when edit mode ends - at the latest at PLAYER_REGEN_DISABLED,
-- still before the lockdown.
-- Quick edit never puts drag or wheel on the secure buttons: a Ctrl + left
-- press moves the frame (out of combat), and Ctrl + wheel is a temporary key
-- binding of ours that exists only while the cursor rests on a frame with
-- Ctrl held and the player has nothing bound to Ctrl + wheel.
local _, ns = ...
local Kit, P = ns.Kit, ns.P
local type, pairs, ipairs, pcall = type, pairs, ipairs, pcall

local EM = {}
ns.EditMode = EM
EM.editing = false

local previews = {}   -- root key -> preview frame (with .recs)
EM.previews = previews

local function rgba(c) return c[1], c[2], c[3], c[4] or 1 end

local function singleDef(key)
    for _, def in ipairs(ns.Secure.SINGLES) do
        if def.key == key then return def end
    end
    return nil
end

local function moverTip(self)
    local a = ns.Style.accent
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    GameTooltip:SetText(ns:L(self.ezKey), a[1], a[2], a[3])
    GameTooltip:AddLine(ns:L("moverTip"), 0.85, 0.9, 0.94, true)
    ns.AddTooltipTag(GameTooltip)
    GameTooltip:Show()
    ns.RefitTooltipTag(GameTooltip)
end

local function hideTip(self)
    local ok, owned = pcall(GameTooltip.IsOwned, GameTooltip, self)
    if not ok or owned then GameTooltip:Hide() end
end

local function dragStart(self)
    if Kit.InCombat() then return end
    self:StartMoving()
end

local function dragStop(self)
    self:StopMovingOrSizing()
    ns.Secure.SavePosition(self.ezKey, self)
    EM.Follow()
end

local function addMover(f, key)
    local a = ns.Style.accent
    local m = CreateFrame("Frame", nil, f, "BackdropTemplate")
    m:SetAllPoints(f)
    m:SetFrameLevel(f:GetFrameLevel() + 20)
    ns.UIKit:ApplyBackdrop(m, 2, 0)
    m:SetBackdropColor(a[1], a[2], a[3], 0.18)
    m:SetBackdropBorderColor(a[1], a[2], a[3], 1)
    m.label = m:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    m.label:SetPoint("CENTER", m, "CENTER", 0, 0)
    m.label:SetTextColor(1, 1, 1)
    f.mover = m
    f.ezKey = key
    f:SetMovable(true)
    f:SetClampedToScreen(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", dragStart)
    f:SetScript("OnDragStop", dragStop)
    f:SetScript("OnEnter", moverTip)
    f:SetScript("OnLeave", hideTip)
end

local function previewRec(key, unit, sizeKey, opts)
    return { key = key, unit = unit, sizeKey = sizeKey, opts = opts or {}, preview = true, dirty = {} }
end

local function build(key)
    if previews[key] then return previews[key] end
    local f = CreateFrame("Frame", nil, UIParent)
    f:SetFrameStrata("MEDIUM")
    f:SetFrameLevel(60)
    f.recs = {}
    if key == "party" then
        local petSize = ns.SIZES.groupPet
        f.pets = {}
        for i = 1, ns.Secure.PARTY_SLOTS do
            local rec = previewRec("party" .. i, nil, "party", { label = "party" })
            local host = CreateFrame("Frame", nil, f)
            host:SetSize(ns.SIZES.party.w, ns.FrameHeight(ns.SIZES.party))
            rec.host = host
            ns.Paint.Build(rec, host)
            f.recs[i] = rec
            local pet = previewRec("partyPet" .. i, nil, "groupPet", { label = "pet" })
            pet.groupPet = true
            pet.host = CreateFrame("Frame", nil, host)
            pet.host:SetSize(petSize.w, ns.FrameHeight(petSize))
            ns.Paint.Build(pet, pet.host)
            f.pets[i] = pet
        end
    elseif key == "raid" then
        local S = ns.Secure
        local size = ns.SIZES.raid
        f.labels = {}
        for g = 1, S.RAID_GROUPS do
            local label = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            label:SetTextColor(rgba(ns.Style.textMuted))
            f.labels[g] = label
            for i = 1, S.RAID_SLOTS do
                local rec = previewRec("raid" .. g .. "_" .. i, nil, "raid", { label = "raid" })
                rec.group, rec.slot = g, i
                local host = CreateFrame("Frame", nil, f)
                host:SetSize(size.w, ns.FrameHeight(size))
                rec.host = host
                ns.Paint.Build(rec, host)
                f.recs[#f.recs + 1] = rec
            end
        end
    else
        local def = singleDef(key)
        local rec = previewRec(key, def.unit, def.size, def.opts)
        ns.Paint.Build(rec, f)
        if key == "player" then ns.ClassBar.BuildExtras(rec) end
        f.recs[1] = rec
    end
    if key == "raid" then
        local size, gap = ns.SIZES.groupPet, ns.Secure.GROUP_PET_GAP
        local height = ns.FrameHeight(size)
        local strip = CreateFrame("Frame", nil, f)
        strip:SetSize(2 * size.w + gap, height)
        ns.Secure.PlacePetStrip(strip, f)
        f.pets = {}
        for i = 1, 2 do
            local rec = previewRec(key .. "Pet" .. i, nil, "groupPet", { label = "pet" })
            rec.groupPet = true
            local host = CreateFrame("Frame", nil, strip)
            host:SetSize(size.w, height)
            host:SetPoint("LEFT", strip, "LEFT", (i - 1) * (size.w + gap), 0)
            ns.Paint.Build(rec, host)
            f.pets[i] = rec
        end
    end
    addMover(f, key)
    f:Hide()
    previews[key] = f
    return f
end

-- size, scale and spot of a preview: the same as its real frame
local function place(key)
    local f = previews[key]
    if not f then return end
    local scale = ns.Secure.RootScale(key)
    f:SetScale(scale)
    if key == "party" then
        local size = ns.SIZES.party
        local h = ns.FrameHeight(size)
        local _, gap, horizontal, buffRow = ns.Secure.HeaderAttributes()
        local slots = ns.db.partyShowPlayer and ns.Secure.PARTY_SLOTS or (ns.Secure.PARTY_SLOTS - 1)
        if horizontal then
            f:SetSize(slots * size.w + (slots - 1) * ns.Secure.PARTY_GAP, h + buffRow)
        else
            f:SetSize(size.w, slots * h + (slots - 1) * gap)
        end
        for i, rec in ipairs(f.recs) do
            rec.host:ClearAllPoints()
            if horizontal then
                rec.host:SetPoint("TOPLEFT", f, "TOPLEFT", (i - 1) * (size.w + ns.Secure.PARTY_GAP), 0)
            else
                rec.host:SetPoint("TOPLEFT", f, "TOPLEFT", 0, (1 - i) * (h + gap))
            end
            rec.host:SetShown(i <= slots)
            ns.Secure.PlacePartyPet(f.pets[i].host, rec.host, horizontal)
        end
    elseif key == "raid" then
        -- groups side by side or in rows, as the real frames
        local S = ns.Secure
        local size = ns.SIZES.raid
        local horizontal = S.RaidHorizontal()
        f:SetSize(S.RaidSize(horizontal))
        for g, label in ipairs(f.labels) do S.PlaceRaidLabel(label, f, g, horizontal) end
        for _, rec in ipairs(f.recs) do
            local x, y = S.RaidSlotSpot(rec.group, rec.slot, horizontal)
            rec.host:SetSize(size.w, ns.FrameHeight(size))
            rec.host:ClearAllPoints()
            rec.host:SetPoint("TOPLEFT", f, "TOPLEFT", x, y)
        end
    else
        local rec = f.recs[1]
        f:SetSize(ns.FrameWidth(rec), ns.FrameHeight(ns.SIZES[rec.sizeKey]))
    end
    for _, rec in ipairs(f.recs) do
        ns.Paint.Layout(rec)
        if rec.extras then ns.ClassBar.LayoutExtras(rec) end
    end
    for _, rec in ipairs(f.pets or {}) do ns.Paint.Layout(rec) end
    local pos = ns.Secure.Position(key)
    f:ClearAllPoints()
    f:SetPoint("CENTER", UIParent, "CENTER", pos[1] / scale, pos[2] / scale)
end

local function paint(f, key)
    f.mover.label:SetText(ns:L(key))
    for _, rec in ipairs(f.recs) do ns.Paint.Full(rec) end
    for _, rec in ipairs(f.pets or {}) do ns.Paint.Full(rec) end
    for g, label in ipairs(f.labels or {}) do label:SetText(ns.Secure.RaidLabelText(g)) end
end

local function realFramesFollow()
    ns.Secure.Visibility(true)
end

function EM.SetEditing(on)
    on = on and true or false
    if on and Kit.InCombat() then return end
    local changed = EM.editing ~= on
    EM.editing = on
    for _, key in ipairs(ns.FRAME_KEYS) do
        local enabled = ns.db.enabled[key] and true or false
        if on and enabled then
            local f = build(key)
            place(key)
            paint(f, key)
            f:Show()
        elseif previews[key] then
            previews[key]:Hide()
        end
    end
    -- the real frames: hidden while their previews show, back afterwards
    if changed then Kit.AfterCombat("EzWoWUF.visibility", realFramesFollow) end
    if not on then GameTooltip:Hide() end
end

-- the previews follow positions, scale and layout options
function EM.Follow()
    if not EM.editing then return end
    for key, f in pairs(previews) do
        if f:IsShown() then place(key) end
    end
end

function EM.Refresh()
    if not EM.editing then return end
    EM.SetEditing(true)
end

-- the lock button, /ezuf lock|unlock
function EM.SetLocked(locked)
    locked = locked and true or false
    ns.db.locked = locked
    if not locked and Kit.InCombat() then
        ns.NoteCombatLater()
        Kit.AfterCombat("EzWoWUF.edit", function()
            if not ns.db.locked then EM.SetEditing(true) end
            if ns.RefreshOptions then ns.RefreshOptions() end
        end)
    else
        EM.SetEditing(not locked)
    end
    if ns.RefreshOptions then ns.RefreshOptions() end
end

-----------------------------------------------------------------------------
-- Quick edit while locked
-----------------------------------------------------------------------------
local quick = { moving = nil, hovered = nil, bound = false }
EM.quick = quick
local WHEEL_KEYS = { "CTRL-MOUSEWHEELUP", "CTRL-MOUSEWHEELDOWN" }
local SIZE_BUTTON = "EzWoWUnitFramesQuickSize"
local owner = CreateFrame("Frame")

local function rootKey(rec)
    return rec.rootKey or rec.key
end

local function quickAllowed()
    return not Kit.InCombat() and not EM.editing and not ns.Secure.ClickCasterPresent()
end

-- the player bound something to Ctrl + wheel (our own temporary binding aside)
local function ctrlWheelBound()
    if type(GetBindingAction) ~= "function" then return false end
    for _, key in ipairs(WHEEL_KEYS) do
        local ok, action = pcall(GetBindingAction, key, true)
        action = ok and Kit.Str(action) or nil
        if action and action ~= "" and not action:find(SIZE_BUTTON, 1, true) then return true end
    end
    return false
end

local function unbindWheel()
    if not quick.bound then return end
    quick.bound = false
    if type(ClearOverrideBindings) == "function" and not Kit.InCombat() then pcall(ClearOverrideBindings, owner) end
end

local function bindWheel()
    if quick.bound or type(SetOverrideBindingClick) ~= "function" then return end
    if not quickAllowed() or ctrlWheelBound() then return end
    if not (pcall(SetOverrideBindingClick, owner, true, WHEEL_KEYS[1], SIZE_BUTTON, "WheelUp")
            and pcall(SetOverrideBindingClick, owner, true, WHEEL_KEYS[2], SIZE_BUTTON, "WheelDown")) then
        pcall(ClearOverrideBindings, owner)
        return
    end
    quick.bound = true
end

local function wheelFollows()
    if quick.hovered and IsControlKeyDown() and quickAllowed() then bindWheel() else unbindWheel() end
end

local function sizeTip(rec, key)
    GameTooltip:SetOwner(rec.button, "ANCHOR_TOP")
    GameTooltip:SetText(ns:L("frameSize"):format(math.floor(ns.Secure.FrameScale(key) * 100 + 0.5)), 1, 1, 1)
    ns.AddTooltipTag(GameTooltip)
    GameTooltip:Show()
    ns.RefitTooltipTag(GameTooltip)
end

-- Ctrl + wheel over a frame: its own size, 50-200 %
local function onWheel(_, button, down)
    if down == false then return end
    local rec = quick.hovered
    if not rec or not quickAllowed() then return end
    local key = rootKey(rec)
    local step = (button == "WheelUp") and 0.05 or -0.05
    local value = math.floor((ns.Secure.FrameScale(key) + step) * 100 + 0.5) / 100
    value = math.max(ns.Secure.FRAME_SCALE_MIN, math.min(ns.Secure.FRAME_SCALE_MAX, value))
    if math.abs(value - 1) < 0.001 then ns.db.frameScales[key] = nil else ns.db.frameScales[key] = value end
    ns.Secure.ApplyPosition(key)
    sizeTip(rec, key)
end

-- the target of the temporary Ctrl + wheel binding (hidden, not a window)
local sizeButton = CreateFrame("Button", SIZE_BUTTON)
sizeButton:Hide()
sizeButton:RegisterForClicks("AnyDown", "AnyUp")
sizeButton:SetScript("OnClick", onWheel)

local function onModifier()
    wheelFollows()
end

function EM.QuickEnter(rec)
    quick.hovered = rec
    Kit.On(EM, "MODIFIER_STATE_CHANGED", onModifier)
    wheelFollows()
end

function EM.QuickLeave(rec)
    if rec == nil or quick.hovered == rec then quick.hovered = nil end
    Kit.Off(EM, "MODIFIER_STATE_CHANGED")
    unbindWheel()
end

-- Ctrl + left press moves the frame's root (party, raid: the whole group)
function EM.QuickDown(rec, mouseButton)
    if mouseButton ~= "LeftButton" or not IsControlKeyDown() or not quickAllowed() then return end
    local key = rootKey(rec)
    local root = ns.roots[key]
    if not root or not ns.Secure.configured then return end
    if pcall(root.StartMoving, root) then quick.moving = key end
end

function EM.QuickUp()
    local key = quick.moving
    if not key then return end
    quick.moving = nil
    local root = ns.roots[key]
    pcall(root.StopMovingOrSizing, root)
    if not Kit.InCombat() then ns.Secure.SavePosition(key) end
end

-- PLAYER_REGEN_DISABLED (changes are still allowed at this moment): edit mode
-- ends, a running move is saved, the temporary binding goes
function EM.CombatStart()
    if quick.moving then
        local key = quick.moving
        quick.moving = nil
        local root = ns.roots[key]
        pcall(root.StopMovingOrSizing, root)
        ns.Secure.SavePosition(key)
    end
    unbindWheel()
    if EM.editing or not ns.db.locked then
        ns.db.locked = true
        EM.SetEditing(false)
        if ns.RefreshOptions then ns.RefreshOptions() end
    end
end
