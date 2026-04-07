-- PvPJournal — UI_Detail.lua
-- Player detail view, individual encounter popup, arena and BG session popups.
-- Split from UI.lua in v0.4.0. Part of the three-file UI layer.
--
-- Load order (TOC): UI_Main → UI_Detail (this) → UI_Banner
--
-- This file owns:
--   GetDetailPopup()              — lazy-creates the floating encounter detail popup
--   ShowWorldDetail(rec)          — populates and shows the popup for a world PvP encounter
--   ShowArenaDetail(rec)          — populates and shows the popup for an arena session
--   ShowBGDetail(rec)             — populates and shows the popup for a BG session
--   CreatePlayerDetailView(...)   — builds the in-tab player history sub-view (World PvP)
--   GetPlayerEncounters(name)     — returns all world PvP encounters for a specific player
--
-- READS FROM PJ.UI (set by UI_Main.lua):
--   PJ.UI.ApplyBackdrop
--   PJ.UI.SetClassIcon
--   PJ.UI.CreateScrollList
--
-- EXPOSES on PJ.UI (called by UI_Main.lua's BuildUI and ToggleUI):
--   PJ.UI.ShowArenaDetail(rec)
--   PJ.UI.ShowBGDetail(rec)
--   PJ.UI.CreatePlayerDetailView(parent, onBack)  → frame
--   PJ.UI.HideDetailPopup()
--   PJ.UI.OpenNotePanel(name)   — opens note editor for any player name

local PJ = PvPJournal

-- Aliases for shared helpers defined in UI_Main.lua
local ApplyBackdrop    = PJ.UI.ApplyBackdrop
local SetClassIcon     = PJ.UI.SetClassIcon
local CreateScrollList = PJ.UI.CreateScrollList

------------------------------------------------------------------------
-- Constants
-- COLOR_BG, COLOR_BORDER, COLOR_SEP match the values in UI_Main.lua.
-- ROW_H, HEADER_H, ICON_SIZE are used by CreatePlayerDetailView's scroll list.
-- If any of these change in UI_Main, update here too.
------------------------------------------------------------------------

local COLOR_BG     = { 0.05, 0.05, 0.08, 0.96 }
local COLOR_BORDER = { 0.6,  0.5,  0.1,  1    }
local COLOR_SEP    = { 0.5,  0.4,  0.05, 1    }

local ROW_H     = 24
local ICON_SIZE = ROW_H - 4  -- 20px

------------------------------------------------------------------------
-- Column definition — per-player encounter history list
-- Only used in CreatePlayerDetailView; lives here, not in UI_Main.
------------------------------------------------------------------------

local COL_ENC = {
    { "Date",     105, "LEFT"   },
    { "Zone",     141, "LEFT"   },
    { "Outcome",   75, "CENTER" },
    { "Duration",  65, "CENTER" },
    { "Started",   94, "LEFT"   },
}  -- 105+141+75+65+94 = 480 ✓

------------------------------------------------------------------------
-- Data helper
-- GetPlayerEncounters is here (not UI_Main) because only this file uses it.
------------------------------------------------------------------------

local function GetPlayerEncounters(playerName)
    local result = {}
    for _, enc in ipairs(PJ.db.worldPvP) do
        if enc.name == playerName then
            table.insert(result, enc)
        end
    end
    return result
end

------------------------------------------------------------------------
-- Detail popup (individual encounter or session — shared frame, repopulated per use)
------------------------------------------------------------------------

local detailPopup
local DETAIL_W = 280

local function GetDetailPopup()
    if detailPopup then return detailPopup end

    local f = CreateFrame("Frame", "PvPJournalDetail", UIParent, "BackdropTemplate")
    f:SetSize(DETAIL_W, 345)
    f:SetFrameStrata("MEDIUM")
    f:SetMovable(false)
    f:EnableMouse(true)
    f:SetClampedToScreen(true)
    ApplyBackdrop(f, COLOR_BG[1], COLOR_BG[2], COLOR_BG[3], COLOR_BG[4],
                     COLOR_BORDER[1], COLOR_BORDER[2], COLOR_BORDER[3], COLOR_BORDER[4])

    -- Title bar
    local tbar = CreateFrame("Frame", nil, f)
    tbar:SetHeight(28)
    tbar:SetPoint("TOPLEFT",  f, "TOPLEFT",  1, -1)
    tbar:SetPoint("TOPRIGHT", f, "TOPRIGHT", -1, -1)
    local tbg = tbar:CreateTexture(nil, "BACKGROUND")
    tbg:SetAllPoints()
    tbg:SetColorTexture(0.07, 0.06, 0.02, 1)

    local closeBtn = CreateFrame("Button", nil, f, "UIPanelCloseButton")
    closeBtn:SetPoint("TOPRIGHT", f, "TOPRIGHT", 2, 2)
    closeBtn:SetScript("OnClick", function() f:Hide() end)

    local classIcon = f:CreateTexture(nil, "ARTWORK")
    classIcon:SetSize(22, 22)
    classIcon:SetPoint("LEFT", tbar, "LEFT", 8, 0)
    f.classIcon = classIcon

    local title = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    title:SetPoint("LEFT", classIcon, "RIGHT", 4, 0)
    title:SetPoint("RIGHT", closeBtn, "LEFT", -4, 0)
    title:SetJustifyH("LEFT")
    title:SetTextColor(0.9, 0.8, 0.1)
    f.title = title

    -- Scrollable content area
    local scrollFrame = CreateFrame("ScrollFrame", nil, f, "UIPanelScrollFrameTemplate")
    scrollFrame:SetPoint("TOPLEFT",     tbar, "BOTTOMLEFT",  4, -4)
    scrollFrame:SetPoint("BOTTOMRIGHT", f,    "BOTTOMRIGHT", -26, 8)

    local scrollContent = CreateFrame("Frame", nil, scrollFrame)
    scrollContent:SetWidth(DETAIL_W - 36)
    scrollContent:SetHeight(600)  -- tall enough for any content; actual height set per-show
    scrollFrame:SetScrollChild(scrollContent)

    local content = scrollContent:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    content:SetPoint("TOPLEFT",  scrollContent, "TOPLEFT",  4, -4)
    content:SetPoint("TOPRIGHT", scrollContent, "TOPRIGHT", -4, -4)
    content:SetJustifyH("LEFT")
    content:SetSpacing(4)
    f.content = content

    local abilLabel = scrollContent:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    abilLabel:SetPoint("TOPLEFT", content, "BOTTOMLEFT", 0, -10)
    abilLabel:SetTextColor(0.7, 0.7, 0.7)
    f.abilLabel = abilLabel

    local abilList = scrollContent:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    abilList:SetPoint("TOPLEFT",  abilLabel, "BOTTOMLEFT",  4, -3)
    abilList:SetPoint("TOPRIGHT", scrollContent, "TOPRIGHT", -4, 0)
    abilList:SetJustifyH("LEFT")
    abilList:SetSpacing(3)
    f.abilList = abilList

    f.scrollContent = scrollContent

    -- Dock to main window on show
    f:SetScript("OnShow", function(self)
        if PJ.ui then
            self:ClearAllPoints()
            self:SetHeight(PJ.ui:GetHeight())
            self:SetPoint("TOPLEFT", PJ.ui, "TOPRIGHT", -1, 0)
        end
    end)

    -- Auto-size scroll content after populating
    function f:UpdateContentHeight()
        local bottom = self.abilList:GetBottom()
        local top = self.scrollContent:GetTop()
        if bottom and top then
            self.scrollContent:SetHeight(max(100, top - bottom + 20))
        end
    end

    f:Hide()
    detailPopup = f
    return f
end

------------------------------------------------------------------------
-- World PvP encounter detail
------------------------------------------------------------------------

local function HideDockedPanels()
    local sf = PvPJournalSettings
    if sf and sf:IsShown() then sf:Hide() end
    local pp = PvPJournalProfiles
    if pp and pp:IsShown() then pp:Hide() end
end

local function ShowWorldDetail(rec)
    HideDockedPanels()
    local f = GetDetailPopup()

    SetClassIcon(f.classIcon, rec.class)
    local nameStr = rec.class and PJ:ClassColorStr(rec.class, rec.name) or rec.name
    f.title:SetText(nameStr)

    local oc    = PJ.OUTCOME_COLOR[rec.outcome] or PJ.OUTCOME_COLOR.other
    local ocStr = string.format("|cff%02x%02x%02x%s|r",
        oc.r*255, oc.g*255, oc.b*255, PJ.OUTCOME_LABEL[rec.outcome] or "?")

    local initStr = rec.initiator == "player" and "|cff88FF88You attacked first|r"
                                               or "|cffFF8888They attacked first|r"
    local lines = {
        string.format("|cffAAAAAARace:|r %s",       rec.race  or "Unknown"),
        string.format("|cffAAAAAALevel:|r %d",      rec.level or 0),
        rec.guild and string.format("|cffAAAAAAGuild:|r <%s>", rec.guild) or nil,
        "",
        string.format("|cffAAAAAAZone:|r %s",       rec.zone    or "?"),
        (rec.subzone and rec.subzone ~= "") and string.format("|cffAAAAAAArea:|r %s", rec.subzone) or nil,
        "",
        string.format("|cffAAAAAADate:|r %s",       PJ:FormatDate(rec.startTime or 0)),
        string.format("|cffAAAAAADuration:|r %s",   PJ:FormatDuration(rec.duration)),
        "",
        string.format("|cffAAAAAAOutcome:|r %s",    ocStr),
        string.format("|cffAAAAAAInitiated by:|r %s", initStr),
        string.format("|cffAAAAAAYour HP:|r %d%% -> %d%%",
            rec.myHPStart or 0, rec.myHPEnd or 0),
    }

    -- Overall history with this player
    local key  = PJ:GetPlayerKey(rec.name)
    local hist = PJ.db and PJ.db.playerIndex[key]
    if hist and (hist.encounters or 0) > 1 then
        table.insert(lines, "")
        table.insert(lines, string.format(
            "|cffFFD700Overall record:|r W:%d L:%d F:%d (%d total)",
            hist.wins or 0, hist.losses or 0, hist.escapes or 0, hist.encounters))
    end

    -- Player note
    local note = PJ:GetPlayerNote(rec.name)
    if note then
        table.insert(lines, "")
        table.insert(lines, "|cffFFD700Note:|r " .. note)
    end

    local filtered = {}
    for _, l in ipairs(lines) do if l then table.insert(filtered, l) end end
    f.content:SetText(table.concat(filtered, "\n"))

    if rec.abilities and #rec.abilities > 0 then
        f.abilLabel:SetText("|cffFFD700Abilities detected:|r")
        f.abilList:SetText(table.concat(rec.abilities, "\n"))
    else
        f.abilLabel:SetText("")
        f.abilList:SetText("")
    end

    f:Show()
    -- Defer content height calc to next frame (font strings need a layout pass)
    C_Timer.After(0, function() f:UpdateContentHeight() end)
end

------------------------------------------------------------------------
-- Arena session detail
------------------------------------------------------------------------

local function ShowArenaDetail(rec)
    HideDockedPanels()
    local f = GetDetailPopup()
    f.classIcon:SetTexture(nil)
    f.title:SetText(rec.map or "Arena")

    local oc  = rec.outcome == "win"  and {r=0.2,g=0.9,b=0.2}
             or rec.outcome == "loss" and {r=0.9,g=0.2,b=0.2}
             or {r=0.7,g=0.7,b=0.7}
    local ocStr = string.format("|cff%02x%02x%02x%s|r",
        oc.r*255, oc.g*255, oc.b*255, (rec.outcome or "?"):upper())

    local lines = {
        string.format("|cffAAAAAADate:|r %s",     PJ:FormatDate(rec.startTime or 0)),
        string.format("|cffAAAAAADuration:|r %s", PJ:FormatDuration(rec.duration)),
        string.format("|cffAAAAAAFormat:|r %dv%d", rec.teamSize or 2, rec.teamSize or 2),
        string.format("|cffAAAAAAOutcome:|r %s",  ocStr),
    }

    -- Rating (if available)
    if rec.ratingBefore or rec.ratingAfter then
        local rStr
        if rec.ratingBefore and rec.ratingAfter then
            local change = rec.ratingChange or 0
            local changeStr
            if change > 0 then
                changeStr = string.format("|cff44FF44+%d|r", change)
            elseif change < 0 then
                changeStr = string.format("|cffFF4444%d|r", change)
            else
                changeStr = "|cffAAAAAA+0|r"
            end
            rStr = string.format("%d -> %d (%s)", rec.ratingBefore, rec.ratingAfter, changeStr)
        else
            rStr = tostring(rec.ratingAfter or rec.ratingBefore)
        end
        table.insert(lines, string.format("|cffAAAAAARating:|r %s", rStr))
    end

    -- Player stats
    table.insert(lines, "")
    table.insert(lines, "|cffFFD700Your Stats:|r")
    table.insert(lines, string.format("  |cffAAAAAAKilling Blows:|r %s", tostring(rec.killingBlows or "?")))
    table.insert(lines, string.format("  |cffAAAAAADeaths:|r %s",        tostring(rec.deaths or "?")))
    table.insert(lines, string.format("  |cffAAAAAADamage Done:|r %s",   tostring(rec.damageDone or "?")))
    table.insert(lines, string.format("  |cffAAAAAAHealing Done:|r %s",  tostring(rec.healingDone or "?")))

    -- Partners
    if rec.partners and #rec.partners > 0 then
        table.insert(lines, "")
        table.insert(lines, "|cffFFD700Your Team:|r")
        for _, p in ipairs(rec.partners) do
            local pStr = p.class and PJ:ClassColorStr(p.class, p.name) or p.name
            if p.race then pStr = pStr .. " |cffAAAAAA(" .. p.race .. ")|r" end
            table.insert(lines, "  " .. pStr)
        end
    end

    -- Enemies
    table.insert(lines, "")
    table.insert(lines, "|cffFFD700Enemies:|r")
    for _, e in ipairs(rec.enemies or {}) do
        local eStr = e.class and PJ:ClassColorStr(e.class, e.name) or e.name
        if e.race then eStr = eStr .. " |cffAAAAAA(" .. e.race .. ")|r" end
        table.insert(lines, "  " .. eStr)
    end

    f.content:SetText(table.concat(lines, "\n"))
    f.abilLabel:SetText("")
    f.abilList:SetText("")
    f:Show()
    C_Timer.After(0, function() f:UpdateContentHeight() end)
end

------------------------------------------------------------------------
-- Battleground session detail
------------------------------------------------------------------------

local function ShowBGDetail(rec)
    HideDockedPanels()
    local f = GetDetailPopup()
    f.classIcon:SetTexture(nil)
    f.title:SetText(rec.bgName or "Battleground")

    local oc  = rec.outcome == "win"  and {r=0.2,g=0.9,b=0.2}
             or rec.outcome == "loss" and {r=0.9,g=0.2,b=0.2}
             or {r=0.7,g=0.7,b=0.7}
    local ocStr = string.format("|cff%02x%02x%02x%s|r",
        oc.r*255, oc.g*255, oc.b*255, (rec.outcome or "?"):upper())

    local lines = {
        string.format("|cffAAAAAADate:|r %s",     PJ:FormatDate(rec.startTime or 0)),
        string.format("|cffAAAAAADuration:|r %s", PJ:FormatDuration(rec.duration)),
        string.format("|cffAAAAAAOutcome:|r %s",  ocStr),
        "", "|cffFFD700Your Stats:|r",
        string.format("  |cffAAAAAAKilling Blows:|r %s",   tostring(rec.killingBlows or "?")),
        string.format("  |cffAAAAAAHonorable Kills:|r %s", tostring(rec.honorKills   or "?")),
        string.format("  |cffAAAAAADeaths:|r %s",          tostring(rec.deaths       or "?")),
        string.format("  |cffAAAAAAHonor Gained:|r %s",    tostring(rec.honorGained  or "?")),
        string.format("  |cffAAAAAADamage Done:|r %s",     tostring(rec.damageDone   or "?")),
        string.format("  |cffAAAAAAHealing Done:|r %s",    tostring(rec.healingDone  or "?")),
    }
    f.content:SetText(table.concat(lines, "\n"))
    f.abilLabel:SetText("")
    f.abilList:SetText("")
    f:Show()
    C_Timer.After(0, function() f:UpdateContentHeight() end)
end

------------------------------------------------------------------------
-- Player detail sub-view (lives inside the World PvP tab panel)
-- Returns a frame; stored as playerDetail in UI_Main.lua.
------------------------------------------------------------------------

local function CreatePlayerDetailView(parent, onBack)
    local view = CreateFrame("Frame", nil, parent)
    view:SetAllPoints(parent)
    view:Hide()

    -- Back button
    local backBtn = CreateFrame("Button", nil, view, "UIPanelButtonTemplate")
    backBtn:SetSize(72, 22)
    backBtn:SetPoint("TOPLEFT", view, "TOPLEFT", 2, -2)
    backBtn:SetText("< Back")
    backBtn:SetScript("OnClick", function()
        if view.notePanel then view.notePanel:Hide() end
        view:Hide()
        if onBack then onBack() end
    end)

    -- Class icon (large, in header)
    local classIcon = view:CreateTexture(nil, "ARTWORK")
    classIcon:SetSize(28, 28)
    classIcon:SetPoint("LEFT", backBtn, "RIGHT", 10, 0)
    view.classIcon = classIcon

    -- Player name
    local nameLabel = view:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    nameLabel:SetPoint("LEFT", classIcon, "RIGHT", 6, 0)
    nameLabel:SetTextColor(0.9, 0.8, 0.1)
    view.nameLabel = nameLabel

    -- Race / guild
    local infoLabel = view:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    infoLabel:SetPoint("LEFT", backBtn, "RIGHT", 10, 0)
    infoLabel:SetPoint("TOPLEFT", backBtn, "BOTTOMLEFT", 0, -4)
    infoLabel:SetTextColor(0.6, 0.6, 0.6)
    view.infoLabel = infoLabel

    -- W/L/E stats
    local statsLabel = view:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    statsLabel:SetPoint("RIGHT", view, "RIGHT", -6, 0)
    statsLabel:SetPoint("TOP",   view, "TOP",   0, -10)
    statsLabel:SetJustifyH("RIGHT")
    view.statsLabel = statsLabel

    -- Separator line
    local sep = view:CreateTexture(nil, "BACKGROUND")
    sep:SetHeight(1)
    sep:SetColorTexture(unpack(COLOR_SEP))
    sep:SetPoint("TOPLEFT",  infoLabel, "BOTTOMLEFT",  -2, -6)
    sep:SetPoint("TOPRIGHT", view,      "TOPRIGHT",    -4, 0)

    -- Note button (opens docked note panel)
    local noteBtn = CreateFrame("Button", nil, view)
    noteBtn:SetSize(18, 18)
    noteBtn:SetPoint("TOPLEFT", sep, "BOTTOMLEFT", 2, -5)
    noteBtn:SetNormalTexture("Interface\\Buttons\\UI-GuildButton-PublicNote-Up")
    local noteHl = noteBtn:CreateTexture(nil, "HIGHLIGHT")
    noteHl:SetAllPoints()
    noteHl:SetTexture("Interface\\Buttons\\UI-GuildButton-PublicNote-Up")
    noteHl:SetAlpha(0.4)
    noteBtn:SetHighlightTexture(noteHl)

    local noteBtnLabel = view:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    noteBtnLabel:SetPoint("LEFT", noteBtn, "RIGHT", 4, 0)
    noteBtnLabel:SetTextColor(0.6, 0.6, 0.6)
    noteBtnLabel:SetText("Note")
    view.noteBtnLabel = noteBtnLabel

    -- Note panel (docks to right of main window)
    local notePanel = CreateFrame("Frame", "PvPJournalNotePanel", UIParent, "BackdropTemplate")
    notePanel:SetSize(240, 180)
    notePanel:SetFrameStrata("MEDIUM")
    notePanel:SetMovable(false)
    notePanel:EnableMouse(true)
    notePanel:SetClampedToScreen(true)
    ApplyBackdrop(notePanel, COLOR_BG[1], COLOR_BG[2], COLOR_BG[3], COLOR_BG[4],
                             COLOR_BORDER[1], COLOR_BORDER[2], COLOR_BORDER[3], COLOR_BORDER[4])

    local npTbar = CreateFrame("Frame", nil, notePanel)
    npTbar:SetHeight(28)
    npTbar:SetPoint("TOPLEFT",  notePanel, "TOPLEFT",  1, -1)
    npTbar:SetPoint("TOPRIGHT", notePanel, "TOPRIGHT", -1, -1)
    local npTbg = npTbar:CreateTexture(nil, "BACKGROUND")
    npTbg:SetAllPoints()
    npTbg:SetColorTexture(0.07, 0.06, 0.02, 1)
    local npTitle = npTbar:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    npTitle:SetPoint("LEFT", npTbar, "LEFT", 10, 0)
    npTitle:SetText("|cffFFD700Note|r")
    notePanel.titleFS = npTitle

    local npClose = CreateFrame("Button", nil, notePanel, "UIPanelCloseButton")
    npClose:SetPoint("TOPRIGHT", notePanel, "TOPRIGHT", 2, 2)
    npClose:SetScript("OnClick", function() notePanel:Hide() end)

    local noteBox = CreateFrame("EditBox", nil, notePanel)
    noteBox:SetPoint("TOPLEFT",     npTbar,    "BOTTOMLEFT",  10, -8)
    noteBox:SetPoint("BOTTOMRIGHT", notePanel, "BOTTOMRIGHT", -10, 10)
    noteBox:SetMaxLetters(500)
    noteBox:SetAutoFocus(false)
    noteBox:SetMultiLine(true)
    noteBox:SetFontObject(GameFontNormal)
    noteBox:SetTextColor(0.9, 0.9, 0.9)
    noteBox:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    noteBox:SetScript("OnEditFocusLost", function(self)
        local target = notePanel.playerName or view.currentPlayerName
        if target then
            PJ:SetPlayerNote(target, self:GetText())
            -- Update detail view label if it's the same player
            if target == view.currentPlayerName then
                local hasNote = PJ:GetPlayerNote(target)
                view.noteBtnLabel:SetText(hasNote and "|cffFFD700Note|r" or "Note")
            end
            PJ:RefreshCurrentTab()
        end
    end)
    notePanel.noteBox = noteBox

    notePanel:SetScript("OnShow", function(self)
        if PJ.ui then
            self:ClearAllPoints()
            self:SetPoint("TOPLEFT", PJ.ui, "TOPRIGHT", -1, 0)
        end
        -- Hide settings and detail popup (same dock spot)
        HideDockedPanels()
        local dp = PvPJournalDetail
        if dp and dp:IsShown() then dp:Hide() end
    end)

    notePanel:Hide()
    view.notePanel = notePanel
    view.noteBox = noteBox

    noteBtn:SetScript("OnClick", function()
        if notePanel:IsShown() then
            notePanel:Hide()
        else
            notePanel.playerName = view.currentPlayerName
            noteBox:SetText(PJ:GetPlayerNote(view.currentPlayerName) or "")
            notePanel.titleFS:SetText("|cffFFD700Note:|r " .. (view.currentPlayerName or ""))
            notePanel:Show()
            noteBox:SetFocus()
        end
    end)
    noteBtn:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
        GameTooltip:AddLine("Edit player note")
        GameTooltip:Show()
    end)
    noteBtn:SetScript("OnLeave", function() GameTooltip:Hide() end)

    -- Expose a global open-note function for use by row note buttons in UI_Main
    PJ.UI.OpenNotePanel = function(name)
        if not name then return end
        if notePanel:IsShown() and notePanel.playerName == name then
            notePanel:Hide()
            return
        end
        notePanel.playerName = name
        noteBox:SetText(PJ:GetPlayerNote(name) or "")
        notePanel.titleFS:SetText("|cffFFD700Note:|r " .. name)
        notePanel:Show()
        noteBox:SetFocus()
    end

    -- Encounter list area (below note button)
    local listArea = CreateFrame("Frame", nil, view)
    listArea:SetPoint("TOPLEFT",     noteBtn, "BOTTOMLEFT",  -2, -4)
    listArea:SetPoint("BOTTOMRIGHT", view,    "BOTTOMRIGHT",  0,  0)

    -- Encounter scroll list
    local encList = CreateScrollList(listArea, COL_ENC, function(rec)
        ShowWorldDetail(rec)
    end)
    encList.fillRow = function(row, rec)
        row.cells[1]:SetText(PJ:FormatDate(rec.startTime or 0))
        row.cells[1]:SetTextColor(0.65, 0.65, 0.65)

        local zone = rec.zone or "?"
        if #zone > 20 then zone = zone:sub(1, 19) .. "…" end
        row.cells[2]:SetText(zone)
        row.cells[2]:SetTextColor(0.85, 0.75, 0.4)

        local oc = PJ.OUTCOME_COLOR[rec.outcome] or PJ.OUTCOME_COLOR.other
        row.cells[3]:SetTextColor(oc.r, oc.g, oc.b)
        row.cells[3]:SetText(PJ.OUTCOME_LABEL[rec.outcome] or "?")

        row.cells[4]:SetText(PJ:FormatDuration(rec.duration))
        row.cells[4]:SetTextColor(0.65, 0.65, 0.65)

        local who = rec.initiator == "player" and "|cff88FF88You|r" or "|cffFF8888Them|r"
        row.cells[5]:SetText(who)
    end
    view.encList = encList

    -- Populate and show this view for a given player record
    function view:ShowPlayer(pd)  -- pd = player display record from BuildPlayerList
        self.currentPlayerName = pd.name

        -- Header
        SetClassIcon(self.classIcon, pd.class)

        local nameStr = pd.class and PJ:ClassColorStr(pd.class, pd.name) or pd.name
        self.nameLabel:SetText(nameStr)

        local info = {}
        if pd.race then table.insert(info, pd.race) end
        -- Grab guild from most recent encounter
        for _, enc in ipairs(PJ.db.worldPvP) do
            if enc.name == pd.name and enc.guild then
                table.insert(info, "<" .. enc.guild .. ">")
                break
            end
        end
        self.infoLabel:SetText(table.concat(info, " • "))

        self.statsLabel:SetText(string.format(
            "|cff44FF44W: %d|r  |cffFF4444L: %d|r  |cffFFFF44F: %d|r  |cffAAAAAA%d enc|r",
            pd.wins, pd.losses, pd.escapes, pd.encounters))

        -- Update note button label
        local hasNote = PJ:GetPlayerNote(pd.name)
        self.noteBtnLabel:SetText(hasNote and "|cffFFD700Note|r" or "Note")

        -- Hide note panel if open (new player selected)
        if self.notePanel:IsShown() then self.notePanel:Hide() end

        -- Load and display individual encounters
        self.encList:SetData(GetPlayerEncounters(pd.name))
        self:Show()
    end

    return view
end

------------------------------------------------------------------------
-- Register callbacks on PJ.UI for UI_Main.lua to call
------------------------------------------------------------------------

PJ.UI.ShowArenaDetail          = ShowArenaDetail
PJ.UI.ShowBGDetail             = ShowBGDetail
PJ.UI.CreatePlayerDetailView   = CreatePlayerDetailView

-- HideDetailPopup: called by UI_Main's close button and ToggleUI
function PJ.UI.HideDetailPopup()
    if detailPopup then detailPopup:Hide() end
end
