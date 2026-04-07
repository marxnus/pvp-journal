-- PvP Journal - Settings.lua
-- Settings panel — docks flush to the right of the main window.
-- The resize grip moves to the bottom-right of the settings panel and
-- resizes both windows together.

local PJ = PvPJournal

local settingsFrame

local SETTINGS_W  = 240   -- fixed width
local CONTENT_H   = 700   -- total scrollable content height

------------------------------------------------------------------------
-- Widget helpers (write into a content frame that lives inside a scroll)
------------------------------------------------------------------------

local function MakeSectionHeader(parent, text, y)
    local fs = parent:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    fs:SetPoint("TOPLEFT", parent, "TOPLEFT", 8, y)
    fs:SetTextColor(0.9, 0.75, 0.1)
    fs:SetText(text)

    local line = parent:CreateTexture(nil, "BACKGROUND")
    line:SetHeight(1)
    line:SetColorTexture(0.5, 0.4, 0.05, 1)
    line:SetPoint("TOPLEFT",  fs,     "BOTTOMLEFT",  0, -2)
    line:SetPoint("TOPRIGHT", parent, "TOPRIGHT",   -8,  0)

    return y - 24
end

local function MakeCheckbox(parent, label, category, key, y, cbList)
    local cb = CreateFrame("CheckButton", nil, parent, "UICheckButtonTemplate")
    cb:SetSize(20, 20)
    cb:SetPoint("TOPLEFT", parent, "TOPLEFT", 14, y)
    cb:SetChecked(PJ:GetSetting(category, key))

    local lbl = cb:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    lbl:SetPoint("LEFT", cb, "RIGHT", 2, 0)
    lbl:SetText(label)
    lbl:SetTextColor(0.85, 0.85, 0.85)

    cb.settingCategory = category
    cb.settingKey      = key
    cb:SetScript("OnClick", function(self)
        local val = self:GetChecked() and true or false
        PJ.globalDB.settings[category][key] = val
        if category == "general" and key == "minimapShow" then
            local btn = PvPJournalMinimapBtn
            if btn then btn:SetShown(val) end
        end
        if category == "radar" and key == "enabled" then
            if not val then PJ:RadarClear() end
            PJ:RadarRefreshBar()
        end
    end)

    table.insert(cbList, cb)
    return y - 24
end

local function MakeSlider(parent, label, desc, category, key, minVal, maxVal, step, y, slList)
    local lbl = parent:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    lbl:SetPoint("TOPLEFT", parent, "TOPLEFT", 14, y)
    lbl:SetTextColor(0.85, 0.85, 0.85)
    lbl:SetText(label .. ":")

    local valLbl = parent:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    valLbl:SetPoint("LEFT", lbl, "RIGHT", 6, 0)
    valLbl:SetTextColor(0.9, 0.8, 0.3)

    local sl = CreateFrame("Slider", nil, parent, "UISliderTemplate")
    sl:SetWidth(180)
    sl:SetHeight(16)
    sl:SetPoint("TOPLEFT", parent, "TOPLEFT", 14, y - 20)
    sl:SetMinMaxValues(minVal, maxVal)
    sl:SetValueStep(step)
    sl:SetValue(PJ:GetSetting(category, key))
    if sl.SetObeyStepOnDrag then sl:SetObeyStepOnDrag(true) end
    if sl.Low  then sl.Low:SetText("")  end
    if sl.High then sl.High:SetText("") end

    local function Update()
        valLbl:SetText(math.floor(sl:GetValue()) .. "s")
    end
    Update()

    sl:SetScript("OnValueChanged", function(self)
        PJ.globalDB.settings[category][key] = math.floor(self:GetValue())
        Update()
    end)

    sl.settingCategory = category
    sl.settingKey      = key
    table.insert(slList, sl)

    local descLbl = parent:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    descLbl:SetPoint("TOPLEFT", sl, "BOTTOMLEFT", 0, -2)
    descLbl:SetPoint("TOPRIGHT", parent, "TOPRIGHT", -8, 0)
    descLbl:SetTextColor(0.5, 0.5, 0.5)
    descLbl:SetJustifyH("LEFT")
    descLbl:SetText(desc)

    return y - 66
end

-- Sound dropdown: custom frame-based dropdown (no UIDropDownMenu dependency)
local function MakeSoundDropdown(parent, label, category, key, y, ddList)
    local lbl = parent:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    lbl:SetPoint("TOPLEFT", parent, "TOPLEFT", 14, y)
    lbl:SetTextColor(0.85, 0.85, 0.85)
    lbl:SetText(label)

    local dd = CreateFrame("Button", nil, parent, "BackdropTemplate")
    dd:SetSize(190, 22)
    dd:SetPoint("TOPLEFT", parent, "TOPLEFT", 14, y - 16)
    dd:SetBackdrop({
        bgFile   = "Interface\\Tooltips\\UI-Tooltip-Background",
        edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
        tile = true, tileSize = 16, edgeSize = 10,
        insets = { left = 2, right = 2, top = 2, bottom = 2 },
    })
    dd:SetBackdropColor(0.1, 0.1, 0.14, 0.9)
    dd:SetBackdropBorderColor(0.5, 0.4, 0.1, 0.8)

    local ddText = dd:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    ddText:SetPoint("LEFT", dd, "LEFT", 6, 0)
    ddText:SetPoint("RIGHT", dd, "RIGHT", -18, 0)
    ddText:SetJustifyH("LEFT")
    ddText:SetTextColor(0.9, 0.8, 0.3)
    dd.text = ddText

    local arrow = dd:CreateTexture(nil, "OVERLAY")
    arrow:SetSize(12, 12)
    arrow:SetPoint("RIGHT", dd, "RIGHT", -4, 0)
    arrow:SetTexture("Interface\\Buttons\\UI-ScrollBar-ScrollDownButton-Up")

    -- Preview sound button
    local previewBtn = CreateFrame("Button", nil, parent)
    previewBtn:SetSize(16, 16)
    previewBtn:SetPoint("LEFT", dd, "RIGHT", 4, 0)
    previewBtn:SetNormalTexture("Interface\\Buttons\\UI-SpellbookIcon-NextPage-Up")
    previewBtn:SetScript("OnClick", function()
        local snd = PJ:GetSetting(category, key)
        if not snd or snd == "none" then return end
        if type(snd) == "number" then
            PlaySound(snd, "Master")
        else
            PlaySoundFile(snd, "Master")
        end
    end)
    previewBtn:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine("Preview sound")
        GameTooltip:Show()
    end)
    previewBtn:SetScript("OnLeave", function() GameTooltip:Hide() end)

    -- Dropdown menu (lazy popup, scrollable, 6 visible items max)
    local menu
    local MAX_VISIBLE = 6
    local ITEM_H = 18
    dd:SetScript("OnClick", function(self)
        if menu and menu:IsShown() then menu:Hide(); return end
        if not menu then
            local totalItems = #PJ.SOUND_OPTIONS
            local visibleItems = math.min(totalItems, MAX_VISIBLE)
            local menuH = visibleItems * ITEM_H + 8

            menu = CreateFrame("Frame", nil, self, "BackdropTemplate")
            menu:SetSize(190, menuH)
            menu:SetBackdrop({
                bgFile   = "Interface\\Tooltips\\UI-Tooltip-Background",
                edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
                tile = true, tileSize = 16, edgeSize = 10,
                insets = { left = 2, right = 2, top = 2, bottom = 2 },
            })
            menu:SetBackdropColor(0.08, 0.08, 0.12, 0.98)
            menu:SetBackdropBorderColor(0.5, 0.4, 0.1, 1)
            menu:SetFrameStrata("TOOLTIP")
            menu:SetPoint("TOPLEFT", self, "BOTTOMLEFT", 0, 0)
            menu:SetClipsChildren(true)

            -- Scrollable content inside the menu
            local scrollFrame = CreateFrame("ScrollFrame", nil, menu, "UIPanelScrollFrameTemplate")
            scrollFrame:SetPoint("TOPLEFT", menu, "TOPLEFT", 2, -4)
            scrollFrame:SetPoint("BOTTOMRIGHT", menu, "BOTTOMRIGHT", -18, 4)

            local scrollContent = CreateFrame("Frame", nil, scrollFrame)
            scrollContent:SetWidth(164)
            scrollContent:SetHeight(totalItems * ITEM_H)
            scrollFrame:SetScrollChild(scrollContent)

            -- Mouse wheel on menu frame itself
            menu:EnableMouseWheel(true)
            menu:SetScript("OnMouseWheel", function(_, delta)
                local cur = scrollFrame:GetVerticalScroll()
                local maxScroll = math.max(0, totalItems * ITEM_H - visibleItems * ITEM_H)
                scrollFrame:SetVerticalScroll(math.max(0, math.min(maxScroll, cur - delta * ITEM_H * 2)))
            end)

            local my = 0
            for _, opt in ipairs(PJ.SOUND_OPTIONS) do
                local btn = CreateFrame("Button", nil, scrollContent)
                btn:SetSize(164, ITEM_H)
                btn:SetPoint("TOPLEFT", scrollContent, "TOPLEFT", 0, -my)
                local bfs = btn:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
                bfs:SetAllPoints()
                bfs:SetJustifyH("LEFT")
                bfs:SetText("  " .. opt.name)
                bfs:SetTextColor(0.85, 0.85, 0.85)
                local bhl = btn:CreateTexture(nil, "HIGHLIGHT")
                bhl:SetAllPoints()
                bhl:SetColorTexture(0.35, 0.28, 0.05, 0.5)
                btn:SetHighlightTexture(bhl)
                local optFile = opt.file
                local optName = opt.name
                btn:SetScript("OnClick", function()
                    PJ.globalDB.settings[category][key] = optFile
                    ddText:SetText(optName)
                    menu:Hide()
                    -- Preview the selected sound
                    if optFile and optFile ~= "none" then
                        if type(optFile) == "number" then
                            PlaySound(optFile, "Master")
                        else
                            PlaySoundFile(optFile, "Master")
                        end
                    end
                end)
                my = my + ITEM_H
            end
        end
        menu:Show()
    end)

    -- Set display text from current value
    local function RefreshText()
        local current = PJ:GetSetting(category, key)
        for _, opt in ipairs(PJ.SOUND_OPTIONS) do
            if opt.file == current then
                ddText:SetText(opt.name)
                return
            end
        end
        ddText:SetText("Custom")
    end
    RefreshText()

    dd.settingCategory = category
    dd.settingKey      = key
    dd.RefreshText     = RefreshText
    table.insert(ddList, dd)

    return y - 42
end

-- Channel dropdown: compact selector for audio channel (Master/SFX/Music/Ambience)
local function MakeChannelDropdown(parent, category, key, y, ddList)
    local lbl = parent:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    lbl:SetPoint("TOPLEFT", parent, "TOPLEFT", 14, y)
    lbl:SetTextColor(0.6, 0.6, 0.6)
    lbl:SetText("Channel:")

    local dd = CreateFrame("Button", nil, parent, "BackdropTemplate")
    dd:SetSize(90, 20)
    dd:SetPoint("LEFT", lbl, "RIGHT", 4, 0)
    dd:SetBackdrop({
        bgFile   = "Interface\\Tooltips\\UI-Tooltip-Background",
        edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
        tile = true, tileSize = 16, edgeSize = 10,
        insets = { left = 2, right = 2, top = 2, bottom = 2 },
    })
    dd:SetBackdropColor(0.1, 0.1, 0.14, 0.9)
    dd:SetBackdropBorderColor(0.4, 0.35, 0.1, 0.6)

    local ddText = dd:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    ddText:SetPoint("LEFT", dd, "LEFT", 6, 0)
    ddText:SetPoint("RIGHT", dd, "RIGHT", -14, 0)
    ddText:SetJustifyH("LEFT")
    ddText:SetTextColor(0.8, 0.7, 0.3)
    dd.text = ddText

    local arrow = dd:CreateTexture(nil, "OVERLAY")
    arrow:SetSize(10, 10)
    arrow:SetPoint("RIGHT", dd, "RIGHT", -3, 0)
    arrow:SetTexture("Interface\\Buttons\\UI-ScrollBar-ScrollDownButton-Up")

    local menu
    dd:SetScript("OnClick", function(self)
        if menu and menu:IsShown() then menu:Hide(); return end
        if not menu then
            menu = CreateFrame("Frame", nil, self, "BackdropTemplate")
            menu:SetSize(90, #PJ.SOUND_CHANNELS * 18 + 8)
            menu:SetBackdrop({
                bgFile   = "Interface\\Tooltips\\UI-Tooltip-Background",
                edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
                tile = true, tileSize = 16, edgeSize = 10,
                insets = { left = 2, right = 2, top = 2, bottom = 2 },
            })
            menu:SetBackdropColor(0.08, 0.08, 0.12, 0.98)
            menu:SetBackdropBorderColor(0.5, 0.4, 0.1, 1)
            menu:SetFrameStrata("TOOLTIP")
            menu:SetPoint("TOPLEFT", self, "BOTTOMLEFT", 0, 0)

            local my = -4
            for _, ch in ipairs(PJ.SOUND_CHANNELS) do
                local btn = CreateFrame("Button", nil, menu)
                btn:SetSize(80, 18)
                btn:SetPoint("TOPLEFT", menu, "TOPLEFT", 4, my)
                local bfs = btn:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
                bfs:SetAllPoints()
                bfs:SetJustifyH("LEFT")
                bfs:SetText("  " .. ch)
                bfs:SetTextColor(0.85, 0.85, 0.85)
                local bhl = btn:CreateTexture(nil, "HIGHLIGHT")
                bhl:SetAllPoints()
                bhl:SetColorTexture(0.35, 0.28, 0.05, 0.5)
                btn:SetHighlightTexture(bhl)
                local chVal = ch
                btn:SetScript("OnClick", function()
                    PJ.globalDB.settings[category][key] = chVal
                    ddText:SetText(chVal)
                    menu:Hide()
                end)
                my = my - 18
            end
        end
        menu:Show()
    end)

    local function RefreshText()
        ddText:SetText(PJ:GetSetting(category, key) or "Master")
    end
    RefreshText()

    dd.settingCategory = category
    dd.settingKey      = key
    dd.RefreshText     = RefreshText
    table.insert(ddList, dd)

    return y - 22
end

------------------------------------------------------------------------
-- Build
------------------------------------------------------------------------

function PJ:BuildSettings()
    if settingsFrame then return end

    local f = CreateFrame("Frame", "PvPJournalSettings", UIParent, "BackdropTemplate")
    f:SetSize(SETTINGS_W, 260)
    f:SetPoint("CENTER")
    f:SetFrameStrata("MEDIUM")  -- same as main window so they feel like one unit
    f:SetMovable(false)         -- moves with main window, not independently
    f:EnableMouse(true)
    f:SetClampedToScreen(true)
    f:SetBackdrop({
        bgFile   = "Interface\\Tooltips\\UI-Tooltip-Background",
        edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
        tile = true, tileSize = 16, edgeSize = 12,
        insets = { left = 3, right = 3, top = 3, bottom = 3 },
    })
    f:SetBackdropColor(0.05, 0.05, 0.08, 0.96)
    f:SetBackdropBorderColor(0.6, 0.5, 0.1, 1)

    -- Title bar
    local tbar = CreateFrame("Frame", nil, f)
    tbar:SetHeight(28)
    tbar:SetPoint("TOPLEFT",  f, "TOPLEFT",  1, -1)
    tbar:SetPoint("TOPRIGHT", f, "TOPRIGHT", -1, -1)
    local tbg = tbar:CreateTexture(nil, "BACKGROUND")
    tbg:SetAllPoints()
    tbg:SetColorTexture(0.07, 0.06, 0.02, 1)
    local titleFS = tbar:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    titleFS:SetPoint("LEFT", tbar, "LEFT", 10, 0)
    titleFS:SetText("|cffFFD700Settings|r")
    local closeBtn = CreateFrame("Button", nil, f, "UIPanelCloseButton")
    closeBtn:SetPoint("TOPRIGHT", f, "TOPRIGHT", 2, 2)
    closeBtn:SetScript("OnClick", function() f:Hide() end)

    -- Scroll frame
    local scrollFrame = CreateFrame("ScrollFrame", nil, f, "UIPanelScrollFrameTemplate")
    scrollFrame:SetPoint("TOPLEFT",     tbar, "BOTTOMLEFT",  4, -4)
    scrollFrame:SetPoint("BOTTOMRIGHT", f,    "BOTTOMRIGHT", -26, 24)

    -- Scrollable content frame (taller than the scroll frame)
    local content = CreateFrame("Frame", nil, scrollFrame)
    content:SetWidth(SETTINGS_W - 30)
    content:SetHeight(CONTENT_H)
    scrollFrame:SetScrollChild(content)

    local checkboxes = {}
    local sliders    = {}
    local dropdowns  = {}
    local y = -4

    -- World PvP
    y = MakeSectionHeader(content, "World PvP", y)
    y = MakeCheckbox(content, "Enable tracking",            "worldPvP", "enabled",       y, checkboxes)
    y = MakeSlider(content,
        "Combat Fade Timer",
        "Seconds without activity before a\nfight is marked as Fled",
        "worldPvP", "escapeTimeout", 15, 120, 5, y, sliders)
    y = y - 6

    -- Arenas
    y = MakeSectionHeader(content, "Arenas", y)
    y = MakeCheckbox(content, "Enable tracking", "arenas", "enabled", y, checkboxes)
    y = y - 6

    -- Battlegrounds
    y = MakeSectionHeader(content, "Battlegrounds", y)
    y = MakeCheckbox(content, "Enable tracking", "battlegrounds", "enabled", y, checkboxes)
    y = y - 6

    -- Radar
    y = MakeSectionHeader(content, "Radar", y)
    y = MakeCheckbox(content, "Enable Radar",              "radar", "enabled",         y, checkboxes)
    y = MakeCheckbox(content, "Active in major cities",    "radar", "showInCities",    y, checkboxes)
    y = MakeCheckbox(content, "Active in sanctuaries",     "radar", "showInSanctuary", y, checkboxes)
    y = MakeCheckbox(content, "Show known enemies only",   "radar", "showKnownOnly",   y, checkboxes)
    y = MakeSlider(content,
        "Radar Expiry",
        "Seconds without activity before\nan enemy is removed from radar",
        "radar", "expiryTime", 15, 120, 5, y, sliders)
    y = y - 4

    -- Sound settings
    y = MakeSectionHeader(content, "Sounds", y)
    y = MakeCheckbox(content, "Mute all sounds",           "radar", "muted",           y, checkboxes)
    y = y - 2
    y = MakeCheckbox(content, "Sound on new enemy",        "radar", "soundOnNew",      y, checkboxes)
    y = MakeSoundDropdown(content, "New enemy sound:",     "radar", "soundNewFile",    y, dropdowns)
    y = MakeChannelDropdown(content,                       "radar", "soundNewChannel", y, dropdowns)
    y = MakeCheckbox(content, "Sound on known enemy",      "radar", "soundOnKnown",    y, checkboxes)
    y = MakeSoundDropdown(content, "Known enemy sound:",   "radar", "soundKnownFile",  y, dropdowns)
    y = MakeChannelDropdown(content,                       "radar", "soundKnownChannel", y, dropdowns)
    y = MakeCheckbox(content, "Sound on KOS enemy",        "radar", "soundOnKos",      y, checkboxes)
    y = MakeSoundDropdown(content, "KOS enemy sound:",     "radar", "soundKosFile",    y, dropdowns)
    y = MakeChannelDropdown(content,                       "radar", "soundKosChannel", y, dropdowns)
    y = y - 4
    y = MakeCheckbox(content, "Stealth detection alert",   "radar", "stealthAlert",    y, checkboxes)
    y = MakeSoundDropdown(content, "Stealth alert sound:",  "radar", "soundStealthFile", y, dropdowns)
    y = MakeChannelDropdown(content,                       "radar", "soundStealthChannel", y, dropdowns)
    y = y - 6

    -- General
    y = MakeSectionHeader(content, "General", y)
    y = MakeCheckbox(content, "Show minimap button", "general", "minimapShow", y, checkboxes)
    y = y - 10

    -- Profile Management
    y = MakeSectionHeader(content, "Profile", y)

    local profileFS = content:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    profileFS:SetPoint("TOPLEFT", content, "TOPLEFT", 14, y)
    profileFS:SetTextColor(0.85, 0.85, 0.85)
    profileFS:SetText("Current: |cff44FF44" .. PJ:GetCharacterKey() .. "|r")
    y = y - 18

    local helpFS = content:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    helpFS:SetPoint("TOPLEFT", content, "TOPLEFT", 14, y)
    helpFS:SetPoint("RIGHT", content, "RIGHT", -8, 0)
    helpFS:SetJustifyH("LEFT")
    helpFS:SetTextColor(0.5, 0.5, 0.5)
    helpFS:SetText("Click Profiles to edit, copy, or\ndelete profiles.")
    y = y - 30

    local profilesBtn = CreateFrame("Button", nil, content, "UIPanelButtonTemplate")
    profilesBtn:SetSize(120, 24)
    profilesBtn:SetPoint("TOPLEFT", content, "TOPLEFT", 14, y)
    profilesBtn:SetText("Profiles")
    profilesBtn:SetScript("OnClick", function()
        PJ:ToggleProfilesPanel()
    end)
    y = y - 34

    -- Update content height to fit everything
    content:SetHeight(math.abs(y) + 20)

    -- Refresh widget states whenever panel opens
    f:SetScript("OnShow", function(self)
        for _, cb in ipairs(checkboxes) do
            cb:SetChecked(PJ:GetSetting(cb.settingCategory, cb.settingKey))
        end
        for _, sl in ipairs(sliders) do
            sl:SetValue(PJ:GetSetting(sl.settingCategory, sl.settingKey))
        end
        for _, dd in ipairs(dropdowns) do
            if dd.RefreshText then dd:RefreshText() end
        end
        -- Dock to right side of main window, match its height
        if PJ.ui then
            self:ClearAllPoints()
            self:SetHeight(PJ.ui:GetHeight())
            self:SetPoint("TOPLEFT", PJ.ui, "TOPRIGHT", -1, 0)
        end
    end)

    f.checkboxes = checkboxes
    f.sliders    = sliders
    f:Hide()
    settingsFrame = f
end

function PJ:ToggleSettings()
    if not settingsFrame then self:BuildSettings() end
    if not settingsFrame:IsShown() then
        -- Hide other docked panels before showing settings
        local pp = PvPJournalProfiles
        if pp then pp:Hide() end
    end
    settingsFrame:SetShown(not settingsFrame:IsShown())
end

function PJ:RefreshSettingsPanel()
    if not settingsFrame or not settingsFrame:IsShown() then return end
    for _, cb in ipairs(settingsFrame.checkboxes) do
        cb:SetChecked(PJ:GetSetting(cb.settingCategory, cb.settingKey))
    end
end
