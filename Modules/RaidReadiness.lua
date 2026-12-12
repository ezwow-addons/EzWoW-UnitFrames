local _, ns = ...
local Kit, P, UI = ns.Kit, ns.P, ns.UIKit
local R = {}
ns.Readiness = R

local panel, button, lang
local members, byGUID, cursor = {}, {}, 1
local columns = { "readyMember", "readyFood", "readyFlask", "readyEnchant" }
local x = { 4, 150, 220, 290 }
local widths = { 142, 66, 66, 134 }
local blockWidth, rowsPerBlock = 432, 20
local filters = {
    { key = "all", label = "readyFilterAll", width = 76 },
    { key = "food", label = "readyFilterFood", width = 110 },
    { key = "flask", label = "readyFilterFlask", width = 110 },
    { key = "enchant", label = "readyFilterEnchant", width = 136 },
    { key = "unknown", label = "readyFilterUnknown", width = 108 },
}
local activeFilter = "all"
local function open() return panel and panel:IsShown() end

local function textRow(parent)
    local row = CreateFrame("Frame", nil, parent)
    row:SetSize(blockWidth, 18)
    for i = 1, 4 do
        local label = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        label:SetPoint("LEFT", row, "LEFT", x[i], 0)
        label:SetWidth(widths[i])
        label:SetJustifyH("LEFT")
        label:SetWordWrap(false)
        row[i] = label
    end
    return row
end

local colors = { yes = {.51, .88, .59}, no = {.99, .59, .49}, partial = {.98, .80, .44}, unknown = {.65, .71, .77},
    expiring = {1, .88, .18} }
local function status(label, value)
    local key = "readyUnknown"
    local color = colors.unknown
    if value == true then key, color = "readyYes", colors.yes
    elseif value == false then key, color = "readyNo", colors.no end
    label:SetText(ns:L(key))
    label:SetTextColor(unpack(color))
end

local function buffStatus(label, active, expires, now)
    if not active or not expires or expires <= 0 then
        status(label, active)
        return
    end
    local seconds = math.max(0, math.ceil(expires - now))
    local minutes = ns.db.readyWarnMinutes
    label:SetFormattedText("%.0f:%02d", math.floor(seconds / 60), seconds % 60)
    local color = minutes > 0 and seconds <= minutes * 60 and colors.expiring or colors.yes
    label:SetTextColor(unpack(color))
end

-- The countdown reads the last observation. It does not start another aura scan.
function R.RefreshBuffTimers()
    if not open() then return end
    local now = GetTime()
    for _, row in ipairs(panel.rows) do
        local m = row.member
        if m then
            if m.foodEnd and m.foodEnd > 0 then buffStatus(row[2], m.food, m.foodEnd, now) end
            if m.flaskEnd and m.flaskEnd > 0 then buffStatus(row[3], m.flask, m.flaskEnd, now) end
        end
    end
end

local function paintEnchantTip(hit)
    local m = hit:GetParent().member
    local missing, unknown = {}, {}
    for _, slot in ipairs(P.raidEnchantSlots) do
        if not m.enchantDetails or m.enchantDetails[slot[1]] == "unknown" then
            unknown[#unknown + 1] = ns:L(slot[2])
        elseif m.enchantDetails[slot[1]] == "missing" then
            missing[#missing + 1] = ns:L(slot[2])
        end
    end
    GameTooltip:SetText(ns:L("readyEnchant"))
    if not Kit.IsSecret(m.name) then GameTooltip:AddLine(m.name, 1, 1, 1) end
    if #missing > 0 then
        GameTooltip:AddLine(ns:L("readyMissingSlots"):format(table.concat(missing, ", ")), .99, .59, .49, true)
    end
    if #unknown > 0 then
        GameTooltip:AddLine(ns:L("readyUnknownSlots"):format(table.concat(unknown, ", ")), .75, .78, .82, true)
    end
    if #missing == 0 and #unknown == 0 then
        GameTooltip:AddLine(ns:L(m.worn == 0 and "readyNoGear" or "readyAllEnchanted"), 1, 1, 1, true)
    end
    GameTooltip:Show()
end

local function hideEnchantTip(hit)
    if GameTooltip:IsOwned(hit) then GameTooltip:Hide() end
end

local function addEnchantHover(row)
    local hit = CreateFrame("Frame", nil, row)
    hit:SetSize(widths[4], row:GetHeight())
    hit:SetPoint("LEFT", row, "LEFT", x[4], 0)
    hit:SetMouseMotionEnabled(true)
    hit:SetMouseClickEnabled(false)
    hit:SetScript("OnEnter", function(self)
        if not self:GetParent().member then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        paintEnchantTip(self)
    end)
    hit:SetScript("OnLeave", hideEnchantTip)
    hit:SetScript("OnHide", function(self)
        self:GetParent().member = nil
        hideEnchantTip(self)
    end)
    row.enchantHover = hit
end

local function draw(m, row)
    local hit = row.enchantHover
    row.member = m
    if GameTooltip:IsShown() and GameTooltip:IsOwned(hit) then paintEnchantTip(hit) end
    row[1]:SetText(m.name)
    local now = GetTime()
    buffStatus(row[2], m.food, m.foodEnd, now)
    buffStatus(row[3], m.flask, m.flaskEnd, now)
    if m.count == nil then status(row[4], nil); return end
    if m.worn == 0 then status(row[4], false); return end
    local value = m.count .. "/" .. m.worn
    local color = colors.partial
    if m.incomplete then value = value .. " · " .. ns:L("readyUnknown")
    elseif m.count == 0 then color = colors.no
    elseif m.count == m.worn then color = colors.yes end
    row[4]:SetText(value)
    row[4]:SetTextColor(unpack(color))
end

local function matches(m, key)
    if key == "food" then return m.food == false end
    if key == "flask" then return m.flask == false end
    if key == "enchant" then return m.count ~= nil and m.count < m.worn end
    if key == "unknown" then return m.food == nil or m.flask == nil or m.count == nil or m.incomplete == true end
    return true
end

local function refreshView()
    for _, filter in ipairs(filters) do
        local count = 0
        for _, m in ipairs(members) do
            if matches(m, filter.key) then count = count + 1 end
        end
        local control = panel.filters[filter.key]
        local text = ns:L(filter.label):format(count)
        if control.text ~= text then control:SetLabel(text) end
        if control.active ~= (filter.key == activeFilter) then control:SetActive(filter.key == activeFilter) end
    end

    local visible = 0
    for _, m in ipairs(members) do
        if matches(m, activeFilter) then
            visible = visible + 1
            local row = panel.rows[visible]
            if not row then
                row = textRow(panel)
                addEnchantHover(row)
                row:SetPoint("TOPLEFT", 10 + math.floor((visible - 1) / rowsPerBlock) * blockWidth,
                    -114 - ((visible - 1) % rowsPerBlock) * 19)
                panel.rows[visible] = row
            end
            draw(m, row)
            row:Show()
        end
    end
    for i = visible + 1, #panel.rows do panel.rows[i]:Hide() end
    panel.headers[2]:SetShown(visible > rowsPerBlock)
    panel.empty:SetShown(visible == 0)
end

local function observable(m)
    if Kit.InCombat() or not m.guid or P.GUID(m.unit) ~= m.guid or P.Bool(UnitIsConnected, m.unit) ~= true then return false end
    if m.own then return true end
    if P.Bool(UnitIsVisible, m.unit) ~= true then return false end
    local near, checked = P.Raw2(UnitInRange, m.unit)
    return Kit.Bool(checked) == true and Kit.Bool(near) == true
end

local function inspectable(m)
    return P.Bool(CanInspect, m.unit) == true and (type(CheckInteractDistance) ~= "function"
        or P.Bool(CheckInteractDistance, m.unit, 1) == true)
end

local function clearGear(m)
    m.count, m.worn, m.incomplete, m.gearAt, m.retryAt = nil, nil, nil, nil, nil
    m.enchantDetails = nil
end

local function clearBuffs(m)
    m.food, m.flask, m.foodEnd, m.flaskEnd = nil, nil, nil, nil
end

function R.Inspected(guid)
    local m = byGUID[guid]
    if not open() or not m or not observable(m) or not inspectable(m) then return end
    m.count, m.worn, m.incomplete, m.enchantDetails = P.RaidEnchants(m.unit, false)
    m.gearAt = GetTime()
    m.retryAt = m.gearAt + ((m.count and not m.incomplete) and 75 or 15)
    refreshView()
end

local function sample(m)
    local food, flask, count, worn, incomplete = m.food, m.flask, m.count, m.worn, m.incomplete
    local details = m.enchantDetails
    local foodEnd, flaskEnd = m.foodEnd, m.flaskEnd
    if not observable(m) then
        clearBuffs(m)
        clearGear(m)
    else
        m.food, m.flask, m.foodEnd, m.flaskEnd = P.RaidBuffs(m.unit)
        if m.own then
            local now = GetTime()
            if now >= (m.retryAt or 0) then
                m.count, m.worn, m.incomplete, m.enchantDetails = P.RaidEnchants("player", true)
                m.retryAt = now + ((m.count and not m.incomplete) and 60 or 2)
            end
        elseif not inspectable(m) then
            clearGear(m)
        else
            local now = GetTime()
            if m.gearAt and now - m.gearAt >= 90 then clearGear(m) end
            if now >= (m.retryAt or 0) and ns.Roles.RequestEquipment(m.guid, m.unit) then m.retryAt = now + 15 end
        end
    end
    return food ~= m.food or flask ~= m.flask or count ~= m.count or worn ~= m.worn
        or incomplete ~= m.incomplete or details ~= m.enchantDetails
        or foodEnd ~= m.foodEnd or flaskEnd ~= m.flaskEnd
end

local function labels()
    for _, header in ipairs(panel.headers) do
        for i, key in ipairs(columns) do header[i]:SetText(ns:L(key)) end
    end
    panel.top.subtitle:SetText(ns:L("readyLegend"))
    panel.empty:SetText(ns:L("readyFilterEmpty"))
end
function R.RefreshLabels()
    local active = ns:GetActiveLang()
    if active == lang then return end
    lang = active
    if button then button:SetLabel(ns:L("readyTitle")) end
    if panel then labels() end
    if open() then refreshView() end
end

local function roster(reset)
    local previous = not reset and byGUID or {}
    members, byGUID = {}, {}
    local raid = P.Bool(IsInRaid) == true
    local maxSlots = raid and 40 or 5
    local expected = math.min(maxSlots, math.max(1, P.Num(GetNumGroupMembers) or 1))
    local units, found = {}, 0
    for slot = 1, maxSlots do
        local unit = raid and ("raid" .. slot) or (slot == 1 and "player" or "party" .. (slot - 1))
        if P.Exists(unit) == true or (raid and P.Has(P.Raw(GetRaidRosterInfo, slot))) then
            units[slot], found = unit, found + 1
        end
    end
    for slot = 1, maxSlots do
        if found >= expected then break end
        if not units[slot] then
            units[slot] = raid and ("raid" .. slot) or (slot == 1 and "player" or "party" .. (slot - 1))
            found = found + 1
        end
    end
    for slot = 1, maxSlots do
        local unit = units[slot]
        if unit then
            local guid = P.GUID(unit)
            local m = (guid and previous[guid]) or {}
            m.unit, m.guid = unit, guid
            m.own = unit == "player" or P.Bool(UnitIsUnit, unit, "player") == true
            if guid then byGUID[guid] = m end
            members[#members + 1] = m
            local name = P.DisplayName(unit)
            if not Kit.IsSecret(name) and not name then name = (raid and P.Str(GetRaidRosterInfo, slot)) or unit end
            m.name = name
            if not observable(m) then clearBuffs(m); clearGear(m) end
        end
    end
    local count = #members
    if reset or cursor > count then cursor = 1 end
    local blocks = math.ceil(count / rowsPerBlock)
    local width = math.max(panel.filterWidth, blocks * blockWidth + 20)
    local height = 124 + math.max(1, math.min(count, rowsPerBlock)) * 19
    panel:SetSize(width, height)
    panel.top.subtitle:SetWidth(width - 62)
    panel.top.subtitle:SetWordWrap(false)
    panel:SetScale(math.min(1, UIParent:GetWidth() / (width + 8), UIParent:GetHeight() / (height + 8)))
    refreshView()
end

local events = { "GROUP_ROSTER_UPDATE", "PLAYER_ENTERING_WORLD", "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED",
    "UNIT_INVENTORY_CHANGED", "PLAYER_EQUIPMENT_CHANGED", "UNIT_CONNECTION" }
local function selectFilter(control)
    activeFilter = control.filterKey == activeFilter and "all" or control.filterKey
    refreshView()
end

local function create()
    panel = CreateFrame("Frame", "EzWoWUF_RaidReadiness", UIParent, "BackdropTemplate")
    panel:Hide()
    panel:SetPoint("CENTER"); panel:SetMovable(true); panel:SetClampedToScreen(true)
    panel:SetFrameStrata("DIALOG"); panel:EnableMouse(true)
    UI:ApplySurface(panel)
    if ns.Skin then ns.Skin.Window(panel) end
    panel.top = UI:CreateHeader(panel, "EzWoW - Unit Frames")
    local close = UI:CreateCloseButton(panel.top, function() panel:Hide() end)
    close:SetPoint("TOPRIGHT", -12, -12)
    panel.headers, panel.rows, panel.filters = {}, {}, {}
    local offset = 10
    for _, filter in ipairs(filters) do
        local control = UI:CreateButton(panel, filter.width, 23, "", false, "GameFontHighlightSmall")
        control:SetPoint("TOPLEFT", offset, -63)
        control.filterKey = filter.key
        control:SetScript("OnClick", selectFilter)
        panel.filters[filter.key] = control
        offset = offset + filter.width + 4
    end
    panel.filterWidth = offset + 6
    panel.empty = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    panel.empty:SetPoint("TOPLEFT", 14, -116)
    for i = 1, 2 do
        local header = textRow(panel)
        header:SetPoint("TOPLEFT", 10 + (i - 1) * blockWidth, -93)
        for j = 1, 4 do header[j]:SetTextColor(unpack(ns.Style.accent)) end
        panel.headers[i] = header
    end
    labels()
    panel:SetScript("OnShow", function(self)
        activeFilter = "all"
        for _, event in ipairs(events) do pcall(self.RegisterEvent, self, event) end
        roster(true)
        self.elapsed = 0.2
    end)
    panel:SetScript("OnHide", function(self)
        self:UnregisterAllEvents()
        members, byGUID = {}, {}
    end)
    panel:SetScript("OnEvent", function(_, event, unit)
        if event == "UNIT_INVENTORY_CHANGED" or event == "UNIT_CONNECTION" or event == "PLAYER_EQUIPMENT_CHANGED" then
            local guid = P.GUID(event == "PLAYER_EQUIPMENT_CHANGED" and "player" or Kit.Str(unit))
            local m = guid and byGUID[guid]
            if m then
                clearGear(m)
                if event == "UNIT_CONNECTION" then clearBuffs(m) end
                if event == "UNIT_INVENTORY_CHANGED" and not m.own and ns.Roles.state.readyGUID == guid
                    and ns.Roles.state.reqGUID == guid then R.Inspected(guid) end
                refreshView()
            end
        else
            roster(event ~= "GROUP_ROSTER_UPDATE")
        end
    end)
    panel:SetScript("OnUpdate", function(self, elapsed)
        self.elapsed = self.elapsed + elapsed
        if self.elapsed < 0.2 then return end
        self.elapsed = 0
        local changed = false
        for i = 1, math.min(4, #members) do
            if sample(members[cursor]) then changed = true end
            cursor = cursor % #members + 1
        end
        local second = math.floor(GetTime())
        if changed then refreshView()
        elseif self.clockSecond ~= second then R.RefreshBuffTimers() end
        self.clockSecond = second
    end)
end

function R.Toggle()
    if not panel then create() end
    panel:SetShown(not panel:IsShown())
end
function R.Attach(holder)
    if button then return end
    button = UI:CreateButton(holder, 128, 21, ns:L("readyTitle"), false, "GameFontHighlightSmall")
    button:SetPoint("BOTTOMLEFT", holder, "TOPLEFT", 0, 18)
    button:SetScript("OnClick", R.Toggle)
end
