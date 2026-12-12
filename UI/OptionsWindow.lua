--===========================================================================
-- EzWoW - Unit Frames
-- UI/OptionsWindow.lua : EzWoW Style Settings Window, Blizzard Launcher & Slash
--===========================================================================
local _, ns = ...
local Kit = ns.Kit
local type, ipairs, tostring, pcall = type, ipairs, tostring, pcall

local UIKit = ns.UIKit
local configFrame, optionsPanel, copyBox

local function rgba(c) return c[1], c[2], c[3], c[4] or 1 end

local TEXT_MODES = ns.TEXT_MODES

-----------------------------------------------------------------------------
-- Donate Copy Modal
-----------------------------------------------------------------------------
local function showDonatePopup()
    local S = ns.Style
    if not copyBox then
        copyBox = CreateFrame("Frame", "EzWoWUnitFramesDonate", UIParent, "BackdropTemplate")
        copyBox:SetSize(390, 116)
        copyBox:SetPoint("CENTER", UIParent, "CENTER", 0, 120)
        UIKit:ApplyBackdrop(copyBox)
        copyBox:SetBackdropColor(S.bgPrimary[1], S.bgPrimary[2], S.bgPrimary[3], 0.98)
        copyBox:SetBackdropBorderColor(rgba(S.accent))
        if ns.Skin then ns.Skin.Window(copyBox) end
        copyBox.label = copyBox:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        copyBox.label:SetPoint("TOP", 0, -14)
        copyBox.label:SetTextColor(rgba(S.accent))
        local box, edit = UIKit:CreateEditBox(copyBox, 346, 27)
        box:SetPoint("TOP", 0, -43)
        box:SetFrameLevel(copyBox:GetFrameLevel() + 5)
        edit:SetText(ns.DONATE_URL)
        edit:HookScript("OnEditFocusGained", function(self) self:HighlightText() end)
        edit:SetScript("OnEscapePressed", function() copyBox:Hide() end)
        edit:SetScript("OnEnterPressed", function() copyBox:Hide() end)
        edit:SetScript("OnTextChanged", function(self, userInput) if userInput then self:SetText(ns.DONATE_URL) self:HighlightText() end end)
        copyBox.edit = edit
        local close = UIKit:CreateCloseButton(copyBox, function() copyBox:Hide() end)
        close:SetPoint("TOPRIGHT", -6, -6)
    end
    copyBox.label:SetText(ns:L("copy"))
    UIKit:ElevateModal(copyBox, 260)
    copyBox:Show()
    copyBox.edit:SetFocus()
    copyBox.edit:HighlightText()
end

-----------------------------------------------------------------------------
-- Settings Window (EzWoWUnitFramesConfig)
-----------------------------------------------------------------------------
function ns:ToggleOptions()
    if not self.db then return end
    if configFrame then
        configFrame:SetShown(not configFrame:IsShown())
        if configFrame:IsShown() then configFrame:Raise() end
        return
    end

    local S = ns.Style
    local db = self.db
    configFrame = CreateFrame("Frame", "EzWoWUnitFramesConfig", UIParent, "BackdropTemplate")
    configFrame:SetSize(460, 1220)
    configFrame:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
    configFrame:SetFrameStrata("FULLSCREEN_DIALOG")
    configFrame:SetToplevel(true)
    configFrame:SetClampedToScreen(true)
    configFrame:SetMovable(true)
    configFrame:EnableMouse(true)
    if UISpecialFrames then tinsert(UISpecialFrames, "EzWoWUnitFramesConfig") end
    UIKit:ApplyBackdrop(configFrame, 1, 1)
    configFrame:SetBackdropColor(rgba(S.bgPrimary))
    configFrame:SetBackdropBorderColor(rgba(S.border))
    if ns.Skin then ns.Skin.Window(configFrame) end

    -- shrink the whole window when it is taller than the screen (large UI scale, 768/900-high screens)
    local function fitToScreen()
        local h = UIParent and Kit.Num(UIParent:GetHeight())
        local fh = Kit.Num(configFrame:GetHeight())
        if not h or h <= 0 or not fh or fh <= 0 then return end
        local s = math.max(0.5, math.min(1, (h - 20) / fh))
        if math.abs((Kit.Num(configFrame:GetScale()) or 1) - s) > 0.001 then configFrame:SetScale(s) end
    end

    local top = UIKit:CreateHeader(configFrame, ns.TITLE)
    top.subtitle:SetWidth(340)
    local close = UIKit:CreateCloseButton(top, function() configFrame:Hide() end)
    close:SetPoint("TOPRIGHT", top, "TOPRIGHT", -10, -10)

    local headings = {}
    local function section(key, y)
        local t = UIKit:CreateSectionLabel(configFrame, 20, y)
        local line = configFrame:CreateTexture(nil, "ARTWORK")
        line:SetColorTexture(S.border[1], S.border[2], S.border[3], 0.85)
        line:SetPoint("TOPLEFT", configFrame, "TOPLEFT", 20, y - 20)
        line:SetPoint("TOPRIGHT", configFrame, "TOPRIGHT", -20, y - 20)
        line:SetHeight(1)
        headings[#headings + 1] = { fs = t, key = key }
    end

    local checks = {}
    -- get/set default to db[key]; after = what to refresh ("layout", "visibility",
    -- "auras" or a function; nothing = draw every frame again)
    local function option(x, y, labelKey, get, set, after)
        local c, t = UIKit:CreateCheck(configFrame, function(value)
            set(value)
            if after == "layout" then
                ns.ApplyLayout()
            elseif after == "visibility" then
                ns.ApplyVisibility()
            elseif after == "auras" then
                ns.ApplyAuras()
            elseif type(after) == "function" then
                after(value)
            else
                ns.RefreshAll()
            end
        end)
        c:SetPoint("TOPLEFT", x, y)
        checks[#checks + 1] = { check = c, label = t, get = get, labelKey = labelKey }
    end
    local function dbOption(x, y, key, after)
        option(x, y, "opt_" .. key, function() return db[key] end, function(v) db[key] = v end, after)
    end

    -- 1. Frames
    section("secFrames", -70)
    for i, key in ipairs(ns.FRAME_KEYS) do
        local col, row = (i - 1) % 3, math.floor((i - 1) / 3)
        option(20 + col * 140, -94 - row * 26, key,
            function() return db.enabled[key] end,
            function(v) db.enabled[key] = v end,
            function(value)
                ns.ApplyVisibility()
                -- the game's cast bar follows our player frame
                if key == "player" then ns.ApplyCastbar() end
                if db.hideBlizzard then
                    if value then ns.HideBlizzardFrames() else ns.Print(ns:L("reloadNeeded")) end
                end
            end)
    end

    -- Next to the raid toggle in the last row of the Frames section.
    local function warningTime(minutes)
        return minutes == 0 and ns:L("readyWarnOff") or ns:L("readyMinutes"):format(minutes)
    end
    local warningBtn = UIKit:CreateButton(configFrame, 280, 23, "", false, "GameFontHighlightSmall")
    warningBtn:SetPoint("TOPLEFT", 160, -146)
    warningBtn:SetScript("OnClick", function(self)
        local items = {}
        for minutes = 0, ns.READY_WARN_MAX do
            items[#items + 1] = { value = minutes, text = warningTime(minutes) }
        end
        UIKit:ShowMenu(self, items, {
            current = db.readyWarnMinutes,
            onSelect = function(minutes)
                db.readyWarnMinutes = minutes
                ns.Readiness.RefreshBuffTimers()
                ns.RefreshOptions()
            end,
        })
    end)

    -- 2. Display
    section("secDisplay", -186)
    local L1, L2 = 20, 236
    dbOption(L1, -210, "classColor")
    dbOption(L2, -210, "portraits", "layout")
    dbOption(L1, -236, "targetCastbar")
    dbOption(L2, -236, "focusCastbar")
    -- my own cast bar over the player frame (the game's bar is put away while it's on)
    dbOption(L1, -262, "playerCastbar", function() ns.ApplyCastbar() end)
    -- elite / rare / boss: border colour and a mark by the name (target, focus, target of target)
    dbOption(L2, -262, "classification")
    dbOption(L1, -288, "targetAuras", "auras")
    dbOption(L2, -288, "onlyMyDebuffs", "auras")
    dbOption(L1, -314, "comboPoints")
    dbOption(L2, -314, "druidMana")
    dbOption(L1, -340, "partyDebuffs", "auras")
    dbOption(L2, -340, "rangeFade")
    dbOption(L1, -366, "threatBorder")
    dbOption(L2, -366, "partyInRaid", "visibility")
    dbOption(L1, -392, "hideBlizzard", function(value)
        if value then ns.HideBlizzardFrames() else ns.Print(ns:L("reloadNeeded")) end
    end)

    dbOption(L2, -392, "playerAuras", "auras")
    dbOption(L1, -418, "powerTicks", function() ns.UpdatePowerTicker() end)
    dbOption(L2, -418, "healthFX")
    dbOption(L1, -444, "hitFX")
    dbOption(L2, -444, "partyBuffs", function()
        -- the party layout leaves room for the row
        ns.ApplyAuras()
        ns.ApplyLayout()
    end)
    dbOption(L1, -470, "healPrediction")
    dbOption(L2, -470, "bigMyAuras", function()
        -- party rows change height with it
        ns.ApplyAuras()
        ns.ApplyLayout()
    end)
    dbOption(L1, -496, "partyHorizontal", "layout")
    -- me in the party frames; party slots by role. The player slot changes the
    -- holder size and the visibility, the order only the layout.
    dbOption(L2, -496, "partyShowPlayer", function()
        ns.ApplyLayout()
        ns.ApplyVisibility()
    end)
    dbOption(L1, -522, "partyRoleOrder", "layout")
    -- tank / healer / damage marks (also outside dungeons)
    dbOption(L2, -522, "roleIcons", function() ns.Events.MarkAll("icons"); ns.Plates.RefreshRoles() end)
    -- raid frames: debuff icons and dispel edge; the thin power bar (drawn at once)
    dbOption(L1, -548, "raidDebuffs", "auras")
    dbOption(L2, -548, "raidPower", function() ns.ApplyRaidLook() end)
    -- raid groups side by side or in rows (protected: after combat)
    dbOption(L1, -574, "raidHorizontal", "layout")
    -- raid frames: my heals over time and shields (shown at once)
    dbOption(L2, -574, "raidBuffs", "auras")

    -- 3. Nameplates
    section("secPlates", -612)
    local function plateRefresh() if ns.RefreshNameplates then ns.RefreshNameplates() end end
    dbOption(L1, -636, "nameplates", plateRefresh)
    dbOption(L2, -636, "plateCastbar", plateRefresh)
    dbOption(L1, -662, "plateDebuffs", plateRefresh)
    dbOption(L2, -662, "plateThreat", plateRefresh)
    dbOption(L1, -688, "plateTankMode", plateRefresh)
    dbOption(L2, -688, "plateFadeOthers", plateRefresh)
    dbOption(L1, -714, "plateQuest", plateRefresh)
    -- elite / rare / boss: a mark by the name and the bar's border colour
    dbOption(L2, -714, "plateClassification", plateRefresh)
    -- interrupt warning: nameplates and the target / focus cast bars
    local function kickRefresh()
        ns.RefreshAll()
        plateRefresh()
    end
    dbOption(L1, -740, "kickWarn", kickRefresh)
    dbOption(L2, -740, "kickTargetOnly", kickRefresh)
    dbOption(L1, -766, "kickSound", kickRefresh)
    -- friendly nameplates: game look / name only / name + thin bar
    local function friendlyRefresh()
        plateRefresh()
        if ns.ApplyFriendlyCVars then ns.ApplyFriendlyCVars() end
    end
    dbOption(L2, -766, "plateOverlap", friendlyRefresh)
    local friendlyBtn = UIKit:CreateButton(configFrame, 205, 24, "", false, "GameFontHighlightSmall")
    friendlyBtn:SetPoint("TOPLEFT", L1, -793)
    friendlyBtn:SetScript("OnClick", function(self)
        local items = {}
        for _, mode in ipairs({ "default", "name", "bar" }) do
            items[#items + 1] = { value = mode, text = function() return ns:L("friendly_" .. mode) end }
        end
        UIKit:ShowMenu(self, items, {
            current = db.friendlyPlates,
            onSelect = function(value)
                db.friendlyPlates = value
                friendlyRefresh()
                ns.RefreshOptions()
            end,
        })
    end)
    dbOption(L2, -792, "friendlyHideInstance", friendlyRefresh)
    -- guild line; friendly NPCs and pets in our look (their plates and the game's own names follow); kind icons
    dbOption(L1, -819, "plateFriendlyGuild", plateRefresh)
    dbOption(L2, -819, "plateFriendlyNPCs", friendlyRefresh)
    dbOption(L1, -845, "plateFriendlyPets", friendlyRefresh)
    dbOption(L2, -845, "plateFriendlyIcons", plateRefresh)
    local plateScaleLabel = configFrame:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    plateScaleLabel:SetPoint("TOPLEFT", 24, -880)
    local plateMinus = UIKit:CreateButton(configFrame, 27, 27, "-", false, "GameFontNormalLarge")
    plateMinus:SetPoint("TOPLEFT", 150, -873)
    local plateScaleValue = configFrame:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    plateScaleValue:SetPoint("LEFT", plateMinus, "RIGHT", 4, 0)
    plateScaleValue:SetWidth(52)
    local platePlus = UIKit:CreateButton(configFrame, 27, 27, "+", false, "GameFontNormalLarge")
    platePlus:SetPoint("LEFT", plateMinus, "RIGHT", 60, 0)
    local function changePlateScale(delta)
        db.plateScale = math.max(0.7, math.min(1.6, math.floor(((Kit.Num(db.plateScale) or 1) + delta) * 100 + 0.5) / 100))
        plateRefresh()
        ns.RefreshOptions()
    end
    plateMinus:SetScript("OnClick", function() changePlateScale(-0.05) end)
    platePlus:SetScript("OnClick", function() changePlateScale(0.05) end)

    -- 3. Health text
    section("secText", -908)
    local textButtons = {}
    local function textPicker(x, dbKey, labelKey)
        local label = configFrame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        label:SetPoint("TOPLEFT", x + 2, -934)
        label:SetTextColor(rgba(S.textMuted))
        local b = UIKit:CreateButton(configFrame, 100, 26, "", false, "GameFontHighlightSmall")
        b:SetPoint("TOPLEFT", x, -950)
        b:SetScript("OnClick", function(self)
            local items = {}
            for _, mode in ipairs(TEXT_MODES) do
                items[#items + 1] = { value = mode, text = function() return ns:L("text_" .. mode) end }
            end
            UIKit:ShowMenu(self, items, {
                current = db[dbKey],
                onSelect = function(value)
                    db[dbKey] = value
                    ns.RefreshAll()
                    ns.RefreshOptions()
                end,
            })
        end)
        textButtons[#textButtons + 1] = { button = b, label = label, dbKey = dbKey, labelKey = labelKey }
    end
    textPicker(20, "healthText", "textBig")
    textPicker(126, "smallText", "textSmall")
    textPicker(232, "partyText", "textParty")
    textPicker(338, "raidText", "textRaid")

    -- 4. Size & position
    section("secLayout", -992)
    local scaleLabel = configFrame:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    scaleLabel:SetPoint("TOPLEFT", 24, -1026)
    local minus = UIKit:CreateButton(configFrame, 27, 27, "-", false, "GameFontNormalLarge")
    minus:SetPoint("TOPLEFT", 150, -1019)
    local scaleValue = configFrame:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    scaleValue:SetPoint("LEFT", minus, "RIGHT", 4, 0)
    scaleValue:SetWidth(52)
    local plus = UIKit:CreateButton(configFrame, 27, 27, "+", false, "GameFontNormalLarge")
    plus:SetPoint("LEFT", minus, "RIGHT", 60, 0)
    local function changeScale(delta)
        db.scale = math.max(0.6, math.min(1.6, math.floor((db.scale + delta) * 100 + 0.5) / 100))
        ns.ApplyLayout()
        ns.RefreshOptions()
    end
    minus:SetScript("OnClick", function() changeScale(-0.05) end)
    plus:SetScript("OnClick", function() changeScale(0.05) end)

    local lockBtn = UIKit:CreateButton(configFrame, 205, 32, "", true)
    lockBtn:SetPoint("TOPLEFT", 20, -1056)
    lockBtn:SetScript("OnClick", function() ns.SetLocked(not db.locked) end)
    local resetBtn = UIKit:CreateButton(configFrame, 205, 32, "")
    resetBtn:SetPoint("TOPLEFT", 235, -1056)
    resetBtn:SetScript("OnClick", function() ns.ResetPositions() end)

    local langBtn = UIKit:CreateButton(configFrame, 205, 28, "")
    langBtn:SetPoint("TOPLEFT", 20, -1096)
    local langItems = {}
    for i, v in ipairs(ns.LANGUAGE_OPTIONS) do langItems[i] = { value = v[1], text = v[2] } end
    ns.LanguageDropdown.Attach(langBtn, {
        items = langItems,
        colors = { accent = ns.Style.accent },
        get = function() return db.language end,
        set = function(code)
            db.language = code
            ns.RefreshAll()
            ns.RefreshOptions()
        end,
    })

    local donateBtn = UIKit:CreateButton(configFrame, 205, 28, "", true)
    donateBtn:SetPoint("TOPLEFT", 235, -1096)
    donateBtn:SetScript("OnClick", showDonatePopup)

    local hint = configFrame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    hint:SetPoint("TOPLEFT", 22, -1136)
    hint:SetWidth(416)
    hint:SetJustifyH("LEFT")
    hint:SetTextColor(rgba(S.textMuted))

    local foot = configFrame:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    foot:SetPoint("BOTTOM", 0, 12)

    function ns.RefreshOptions()
        if not configFrame then return end
        ns.FitText(top.subtitle, ns:L("settingsSub"), 340, 10, 8)
        for _, h in ipairs(headings) do ns.FitText(h.fs, ns:L(h.key), 415, 13, 10) end
        for _, item in ipairs(checks) do
            item.check:SetChecked(item.get() and true or false)
            ns.FitText(item.label, ns:L(item.labelKey), item.check:GetLeft() and 180 or 180, 12, 9)
        end
        for _, tb in ipairs(textButtons) do
            ns.FitText(tb.label, ns:L(tb.labelKey), 96, 11, 8)
            tb.button:SetLabel(ns:L("text_" .. tostring(db[tb.dbKey])) .. " ▼")
        end
        friendlyBtn:SetLabel(ns:L("friendlyPlates") .. ": " .. ns:L("friendly_" .. tostring(db.friendlyPlates)) .. " ▼")
        warningBtn:SetLabel(ns:L("readyWarnSetting") .. " · " .. warningTime(db.readyWarnMinutes) .. " ▼")
        ns.FitText(plateScaleLabel, ns:L("plateScale"), 120, 12, 9)
        plateScaleValue:SetText(math.floor((Kit.Num(db.plateScale) or 1) * 100 + 0.5) .. "%")
        ns.FitText(scaleLabel, ns:L("scale"), 120, 12, 9)
        scaleValue:SetText(math.floor(db.scale * 100 + 0.5) .. "%")
        lockBtn:SetLabel(ns:L(db.locked and "unlock" or "lock"))
        lockBtn:SetActive(not db.locked)
        resetBtn:SetLabel(ns:L("resetPos"))
        langBtn:SetLabel(ns:L("language") .. ": " .. ns:GetLanguageDisplayLabel() .. " ▼")
        donateBtn:SetLabel(ns:L("donate"))
        hint:SetText(ns:L("hint"))
        local ver = ns.GetVersion()
        foot:SetText(ns.TITLE .. (ver ~= "" and (" v" .. ver) or "") .. "  ·  /ezuf")
        if copyBox and copyBox:IsShown() then copyBox.label:SetText(ns:L("copy")) end
        if optionsPanel and optionsPanel.refreshText then optionsPanel.refreshText() end
    end

    configFrame:SetScript("OnShow", function() fitToScreen() ns.RefreshOptions() end)
    -- refit while open when the UI scale or window size changes (events may not exist: pcall)
    pcall(configFrame.RegisterEvent, configFrame, "UI_SCALE_CHANGED")
    pcall(configFrame.RegisterEvent, configFrame, "DISPLAY_SIZE_CHANGED")
    configFrame:SetScript("OnEvent", function(f) if f:IsShown() then fitToScreen() end end)
    fitToScreen()   -- first open: the frame is created shown, so OnShow does not fire
    ns.RefreshOptions()
    configFrame:Raise()
end

-----------------------------------------------------------------------------
-- Blizzard Settings Canvas Launcher
-----------------------------------------------------------------------------
function ns:RegisterBlizzardOptions()
    if optionsPanel then return end
    local S = ns.Style
    optionsPanel = CreateFrame("Frame", "EzWoWUnitFramesOptionsPanel", UIParent)
    optionsPanel.name = ns.TITLE

    local icon = optionsPanel:CreateTexture(nil, "ARTWORK")
    icon:SetSize(32, 32)
    icon:SetPoint("TOPLEFT", 18, -18)
    icon:SetTexture(ns.MEDIA_PATH .. "Icon")
    local heading = optionsPanel:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
    heading:SetPoint("LEFT", icon, "RIGHT", 10, 0)
    heading:SetText(ns.TITLE)
    heading:SetTextColor(rgba(S.accent))
    local desc = optionsPanel:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    desc:SetPoint("TOPLEFT", icon, "BOTTOMLEFT", 0, -14)
    desc:SetWidth(520)
    desc:SetJustifyH("LEFT")
    local open = UIKit:CreateButton(optionsPanel, 220, 28, "", true)
    open:SetPoint("TOPLEFT", desc, "BOTTOMLEFT", 0, -18)
    open:SetScript("OnClick", function() ns:ToggleOptions() end)
    local hint = optionsPanel:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    hint:SetPoint("TOPLEFT", open, "BOTTOMLEFT", 0, -14)
    hint:SetTextColor(rgba(S.textMuted))

    optionsPanel.refreshText = function()
        desc:SetText(ns:L("panelDesc"))
        open:SetLabel(ns:L("panelOpen"))
        hint:SetText(ns:L("panelHint"))
    end
    optionsPanel:SetScript("OnShow", optionsPanel.refreshText)
    -- fill the texts now: the settings window does not always fire OnShow
    optionsPanel.refreshText()

    if Settings and type(Settings.RegisterCanvasLayoutCategory) == "function" and type(Settings.RegisterAddOnCategory) == "function" then
        local ok, cat = pcall(Settings.RegisterCanvasLayoutCategory, optionsPanel, ns.TITLE)
        if ok and cat then pcall(Settings.RegisterAddOnCategory, cat) end
    elseif type(InterfaceOptions_AddCategory) == "function" then
        pcall(InterfaceOptions_AddCategory, optionsPanel)
    end
end

-----------------------------------------------------------------------------
-- Slash Commands (/ezuf, /유닛프레임, /ezwowunitframes)
-----------------------------------------------------------------------------
SLASH_EZWOWUNITFRAMES1 = "/ezuf"
SLASH_EZWOWUNITFRAMES2 = "/유닛프레임"
SLASH_EZWOWUNITFRAMES3 = "/ezwowunitframes"

SlashCmdList.EZWOWUNITFRAMES = function(msg)
    if not ns.db or not ns.built then
        ns.Print(ns:L("waiting"))
        return
    end
    msg = (msg or ""):lower():gsub("^%s+", ""):gsub("%s+$", "")
    if msg == "준비표" or msg == "ready" then
        ns.Readiness.Toggle()
    elseif msg == "unlock" or msg == "move" or msg == "이동" then
        ns.SetLocked(false)
    elseif msg == "lock" or msg == "잠금" then
        ns.SetLocked(true)
    elseif msg == "plates" or msg == "이름표" then
        ns.DescribeTargetPlate()
    elseif msg == "mouse" or msg == "마우스" then
        ns.WatchMouseFocus()
    elseif msg == "reset" or msg == "초기화" then
        ns.ResetPositions()
    elseif msg:match("^lang") then
        local arg = msg:match("^%S+%s+(%S+)")
        local norm = arg and ns.LANG_ALIASES[arg]
        if not norm then
            ns.Print("/ezuf lang auto | ko | en | de | fr | es | ru | cn | tw")
            return
        end
        ns.db.language = norm
        ns.RefreshAll()
        if ns.RefreshOptions then ns.RefreshOptions() end
    else
        ns:ToggleOptions()
    end
end
