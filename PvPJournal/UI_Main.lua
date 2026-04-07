-- PvPJournal — UI_Main.lua
-- Main window frame, tab system, scroll lists, stats bar, tab switching.
-- Split from UI.lua in v0.4.0. Part of the three-file UI layer.
--
-- Load order (TOC): UI_Main (this) → UI_Detail → UI_Banner
--
-- This file owns:
--   PJ:BuildUI()           — constructs the main window and all tab panels
--   PJ:SelectTab(idx)      — switches active tab and refreshes content
--   PJ:RefreshCurrentTab() — re-renders active tab data (called by Tracker on DB change)
--   PJ:ToggleUI()          — show/hide the main window
--   PJ:InitUI()            — called from Core.lua on ADDON_LOADED
--
-- This file sets up the PJ.UI shared namespace (see section below).
-- UI_Detail and UI_Banner read helpers from it and register their own callbacks into it.

local PJ = PvPJournal

------------------------------------------------------------------------
-- Constants
------------------------------------------------------------------------

local WIN_W     = 575
local WIN_H     = 345
local TAB_H     = 28
local ROW_H     = 24
local MAX_ROWS  = 15
local HEADER_H  = 22
local PADDING   = 8
local ICON_SIZE = ROW_H - 4  -- 20px

-- Panel content width: WIN_W minus left and right PADDING = 559
-- Panel TOPLEFT at x=PADDING, BOTTOMRIGHT at WIN_W-PADDING → width = WIN_W - 2*PADDING = 559
-- Scroll list uses CONTENT_W - 4 (initial xOff) = 555 — but historically 484 due to narrower layout.
-- Column widths below sum to 480 (CONTENT_W=484, minus 4 initial xOff).
local CONTENT_W = WIN_W - 2 * PADDING  -- 559 (frame width), columns sum to 480

local COLOR_BG        = { 0.05, 0.05, 0.08, 0.96 }
local COLOR_BORDER    = { 0.6,  0.5,  0.1,  1    }
local COLOR_TAB_SEL   = { 0.8,  0.65, 0.05, 1    }
local COLOR_TAB_UNSEL = { 0.18, 0.15, 0.04, 1    }
local COLOR_HDR_BG    = { 0.08, 0.08, 0.12, 1    }
local COLOR_ROW_ODD   = { 0.08, 0.08, 0.10, 0.5  }
local COLOR_ROW_EVEN  = { 0.12, 0.12, 0.15, 0.5  }
local COLOR_ROW_HL    = { 0.35, 0.28, 0.05, 0.5  }
local COLOR_SEP       = { 0.5,  0.4,  0.05, 1    }

local TABS = { "World PvP", "Arenas", "Battlegrounds", "K O S" }

local SKULL_ALPHA_INACTIVE = 0.35  -- skull opacity when no KOS flag is set
local STATE_BTN_SIZE       = 12    -- state button icon size (px)

------------------------------------------------------------------------
-- Class icons
-- Texture: UI-CharacterCreate-Classes (4x3 grid, each cell = 0.25 x 0.333)
------------------------------------------------------------------------

local CLASS_ICON_FILE = "Interface\\Glues\\CharacterCreate\\UI-CharacterCreate-Classes"
local CLASS_TCOORDS = {
    ["WARRIOR"] = { 0,    0.25, 0,    0.25 },
    ["MAGE"]    = { 0.25, 0.5,  0,    0.25 },
    ["ROGUE"]   = { 0.5,  0.75, 0,    0.25 },
    ["DRUID"]   = { 0.75, 1.0,  0,    0.25 },
    ["HUNTER"]  = { 0,    0.25, 0.25, 0.5  },
    ["SHAMAN"]  = { 0.25, 0.5,  0.25, 0.5  },
    ["PRIEST"]  = { 0.5,  0.75, 0.25, 0.5  },
    ["WARLOCK"] = { 0.75, 1.0,  0.25, 0.5  },
    ["PALADIN"] = { 0,    0.25, 0.5,  0.75 },
}

local function SetClassIcon(tex, class)
    local c = class and CLASS_TCOORDS[class]
    if c then
        tex:SetTexture(CLASS_ICON_FILE)
        tex:SetTexCoord(unpack(c))
    else
        tex:SetTexture("Interface\\Icons\\INV_Misc_QuestionMark")
        tex:SetTexCoord(0, 1, 0, 1)
    end
end

------------------------------------------------------------------------
-- Helpers
------------------------------------------------------------------------

local function ApplyBackdrop(f, r, g, b, a, br, bg_, bb, ba)
    f:SetBackdrop({
        bgFile   = "Interface\\Tooltips\\UI-Tooltip-Background",
        edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
        tile = true, tileSize = 16, edgeSize = 12,
        insets = { left = 3, right = 3, top = 3, bottom = 3 },
    })
    f:SetBackdropColor(r or 0, g or 0, b or 0, a or 0.9)
    f:SetBackdropBorderColor(br or 0.4, bg_ or 0.4, bb or 0.4, ba or 1)
end

local function Separator(parent, anchorFrame)
    local s = parent:CreateTexture(nil, "BACKGROUND")
    s:SetHeight(1)
    s:SetColorTexture(unpack(COLOR_SEP))
    s:SetPoint("TOPLEFT",  anchorFrame, "BOTTOMLEFT",  0, -4)
    s:SetPoint("TOPRIGHT", parent,      "TOPRIGHT",   -4, 0)
    return s
end

------------------------------------------------------------------------
-- PJ.UI — shared namespace
------------------------------------------------------------------------
-- Single point of truth for helpers and callbacks shared across UI files.
-- Load order guarantees: UI_Main runs first, so PJ.UI is always initialized
-- before UI_Detail or UI_Banner read from it.
--
-- EXPOSES (set in this file, available immediately to all UI files):
--   PJ.UI.ApplyBackdrop(f, r,g,b,a, br,bg_,bb,ba)  — backdrop helper
--   PJ.UI.SetClassIcon(tex, class)                  — class texture helper
--   PJ.UI.CreateScrollList(parent, col_defs, onSelect) → scroll list object
--
-- POPULATED BY UI_Detail.lua (safe to call from BuildUI onwards — all files
-- are loaded before any player interaction triggers BuildUI):
--   PJ.UI.ShowArenaDetail(rec)
--   PJ.UI.ShowBGDetail(rec)
--   PJ.UI.CreatePlayerDetailView(parent, onBack)  → frame
--   PJ.UI.HideDetailPopup()
--
-- TO ADD A NEW UI FILE (e.g. UI_KOS.lua for v0.5.0):
--   1. Create the file, start with: local PJ = PvPJournal
--   2. Add it to PvPJournal.toc after UI_Banner.lua
--   3. Alias shared helpers at the top:
--        local ApplyBackdrop    = PJ.UI.ApplyBackdrop
--        local SetClassIcon     = PJ.UI.SetClassIcon
--        local CreateScrollList = PJ.UI.CreateScrollList
--   4. Expose any callbacks BuildUI needs:
--        PJ.UI.ShowKOSPanel = function(...) ... end
--   5. Update the POPULATED BY comment block above
------------------------------------------------------------------------

PJ.UI = PJ.UI or {}
PJ.UI.ApplyBackdrop = ApplyBackdrop
PJ.UI.SetClassIcon  = SetClassIcon
-- PJ.UI.CreateScrollList assigned after CreateScrollList is defined below

------------------------------------------------------------------------
-- Column definitions  (all must sum to CONTENT_W = 484, i.e. 480 + 4 xOff)
------------------------------------------------------------------------

-- World PvP main list (unique players)
-- col fmt: { header, width, justify, hasIcon }
local COL_WORLD = {
    { "Name",      130, "LEFT", true },   -- includes icon+gap (20+2=22px)
    { "",           22, "CENTER"     },   -- state icon column (between Name and Class; stateBtn overlaid)
    { "Class",      68, "CENTER"     },
    { "W / L / F",  80, "CENTER"     },
    { "Last Zone",  104, "CENTER"    },
    { "Last Seen",   76, "CENTER"    },
}  -- 130+22+68+80+104+76 = 480 ✓

local COL_ARENA = {
    { "Map",      215, "LEFT"   },
    { "Outcome",   80, "CENTER" },
    { "K / D",     72, "CENTER" },
    { "Duration",  77, "CENTER" },
    { "Date",      95, "CENTER" },
}  -- 215+80+72+77+95 = 539 ✓

local COL_BG = {
    { "Battleground", 190, "LEFT"   },
    { "Outcome",       80, "CENTER" },
    { "KB / D",        77, "CENTER" },
    { "Honor",         77, "CENTER" },
    { "Date",         115, "CENTER" },
}  -- 190+80+77+77+115 = 539 ✓

local COL_KOS = {
    { "Name",      130, "LEFT", true },
    { "",           22, "CENTER"     },   -- state icon column
    { "Class",      68, "CENTER"     },
    { "W / L / F",  80, "CENTER"     },
    { "Last Zone",  104, "CENTER"    },
    { "Last Seen",   76, "CENTER"    },
}  -- 130+22+68+80+104+76 = 480 ✓

-- COL_ENC (per-player encounter history columns) lives in UI_Detail.lua —
-- it is only used by CreatePlayerDetailView.

------------------------------------------------------------------------
-- Row factory
------------------------------------------------------------------------

local function CreateRow(parent, index, col_defs, onClickFn)
    local row = CreateFrame("Button", nil, parent)
    row:SetHeight(ROW_H)

    -- Alternating row background
    local bg = row:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    bg:SetColorTexture(unpack(index % 2 == 0 and COLOR_ROW_EVEN or COLOR_ROW_ODD))

    local hl = row:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints()
    hl:SetColorTexture(unpack(COLOR_ROW_HL))
    row:SetHighlightTexture(hl)

    row.cells = {}
    row.icons = {}

    local xOff = 4
    for ci, col in ipairs(col_defs) do
        if col[4] then  -- hasIcon
            local icon = row:CreateTexture(nil, "ARTWORK")
            icon:SetSize(ICON_SIZE, ICON_SIZE)
            icon:SetPoint("LEFT", row, "LEFT", xOff, 0)
            row.icons[ci] = icon
            xOff = xOff + ICON_SIZE + 2
        end

        local fs = row:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        fs:SetPoint("LEFT", row, "LEFT", xOff, 0)
        local textW = col[2] - (col[4] and (ICON_SIZE + 2) or 0)
        fs:SetWidth(textW)
        fs:SetJustifyH(col[3] or "LEFT")
        fs:SetText("")
        table.insert(row.cells, fs)
        xOff = xOff + col[2]
    end

    row:SetScript("OnClick", function(self)
        if self.record and onClickFn then onClickFn(self.record) end
    end)

    return row
end

------------------------------------------------------------------------
-- Scroll list widget
------------------------------------------------------------------------

local function CreateScrollList(parent, col_defs, onSelect)
    local sl = {
        rows = {}, data = {}, offset = 0, headerCells = {},
        rawData    = {},      -- unprocessed source data
        sortCol    = nil,     -- column index currently sorted by (nil = default order)
        sortAsc    = true,    -- sort direction
        sortFns    = {},      -- [colIndex] = function(a, b) comparator (returns < 0, 0, > 0)
        filterText = "",      -- current search string (lowercase)
        filterFn   = nil,     -- function(record, query) → bool
    }

    -- Pre-compute proportions so Resize() can scale columns to any panel width
    local baseTotal = 0
    for _, col in ipairs(col_defs) do baseTotal = baseTotal + col[2] end
    sl.colProportions = {}
    for _, col in ipairs(col_defs) do
        table.insert(sl.colProportions, col[2] / baseTotal)
    end

    -- Header bar
    local header = CreateFrame("Frame", nil, parent)
    header:SetHeight(HEADER_H)
    header:SetPoint("TOPLEFT",  parent, "TOPLEFT",  0, 0)
    header:SetPoint("TOPRIGHT", parent, "TOPRIGHT", 0, 0)
    local hbg = header:CreateTexture(nil, "BACKGROUND")
    hbg:SetAllPoints()
    hbg:SetColorTexture(unpack(COLOR_HDR_BG))

    -- Sortable column header buttons
    local hxOff = 4
    for ci, col in ipairs(col_defs) do
        if col[4] then hxOff = hxOff + ICON_SIZE + 2 end
        local tw = col[2] - (col[4] and (ICON_SIZE + 2) or 0)

        local hBtn = CreateFrame("Button", nil, header)
        hBtn:SetHeight(HEADER_H)
        hBtn:SetPoint("LEFT", header, "LEFT", hxOff, 0)
        hBtn:SetWidth(tw)

        local fs = hBtn:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        fs:SetPoint("LEFT", hBtn, "LEFT", 0, 0)
        fs:SetWidth(tw)
        fs:SetJustifyH(col[3] or "LEFT")
        fs:SetTextColor(0.9, 0.8, 0.3)
        fs:SetText(col[1])

        -- Sort arrow texture (shown to the right of label when active)
        local arrow = hBtn:CreateTexture(nil, "OVERLAY")
        arrow:SetSize(10, 10)
        arrow:SetPoint("LEFT", fs, "RIGHT", 1, 0)
        arrow:SetTexture("Interface\\Buttons\\UI-SortArrow")
        arrow:Hide()

        hBtn.baseText = col[1]
        hBtn.colIndex = ci
        hBtn.label    = fs
        hBtn.arrow    = arrow

        -- Highlight on hover (subtle)
        hBtn:SetScript("OnEnter", function(self)
            self.label:SetTextColor(1, 0.95, 0.5)
        end)
        hBtn:SetScript("OnLeave", function(self)
            self.label:SetTextColor(0.9, 0.8, 0.3)
        end)

        -- Click to sort
        hBtn:SetScript("OnClick", function(self)
            local ci2 = self.colIndex
            if not sl.sortFns[ci2] then return end  -- not sortable
            if sl.sortCol == ci2 then
                sl.sortAsc = not sl.sortAsc
            else
                sl.sortCol = ci2
                sl.sortAsc = true
            end
            sl:Reprocess()
            sl:UpdateHeaderArrows()
        end)

        sl.headerCells[ci] = fs
        hxOff = hxOff + col[2]
    end
    sl.header = header

    -- Update arrow indicators on all header buttons
    function sl:UpdateHeaderArrows()
        for _, hBtn2 in pairs({header:GetChildren()}) do
            if hBtn2.arrow then
                if hBtn2.colIndex == self.sortCol then
                    hBtn2.arrow:Show()
                    if self.sortAsc then
                        hBtn2.arrow:SetTexCoord(0, 1, 1, 0)  -- flip: arrow up
                    else
                        hBtn2.arrow:SetTexCoord(0, 1, 0, 1)  -- normal: arrow down
                    end
                else
                    hBtn2.arrow:Hide()
                end
            end
        end
    end

    local SB_W  = 16
    local BTN_H = 16  -- up/down arrow button height

    -- Row area — leaves right edge for scrollbar
    local rowArea = CreateFrame("Frame", nil, parent)
    rowArea:SetPoint("TOPLEFT",     header, "BOTTOMLEFT",   0,      0)
    rowArea:SetPoint("BOTTOMRIGHT", parent, "BOTTOMRIGHT", -SB_W,   0)
    rowArea:SetClipsChildren(true)
    sl.rowArea = rowArea

    -- Scrollbar track
    local sbTrack = CreateFrame("Frame", nil, parent)
    sbTrack:SetWidth(SB_W)
    sbTrack:SetPoint("TOPRIGHT",    header, "BOTTOMRIGHT", 0, 0)
    sbTrack:SetPoint("BOTTOMRIGHT", parent, "BOTTOMRIGHT", 0, 0)

    -- Up arrow
    local upBtn = CreateFrame("Button", nil, sbTrack)
    upBtn:SetSize(SB_W, BTN_H)
    upBtn:SetPoint("TOP", sbTrack, "TOP", 0, 0)
    upBtn:SetNormalTexture("Interface\\Buttons\\UI-ScrollBar-ScrollUpButton-Up")
    upBtn:SetPushedTexture("Interface\\Buttons\\UI-ScrollBar-ScrollUpButton-Down")
    upBtn:SetDisabledTexture("Interface\\Buttons\\UI-ScrollBar-ScrollUpButton-Disabled")

    -- Down arrow
    local downBtn = CreateFrame("Button", nil, sbTrack)
    downBtn:SetSize(SB_W, BTN_H)
    downBtn:SetPoint("BOTTOM", sbTrack, "BOTTOM", 0, 0)
    downBtn:SetNormalTexture("Interface\\Buttons\\UI-ScrollBar-ScrollDownButton-Up")
    downBtn:SetPushedTexture("Interface\\Buttons\\UI-ScrollBar-ScrollDownButton-Down")
    downBtn:SetDisabledTexture("Interface\\Buttons\\UI-ScrollBar-ScrollDownButton-Disabled")

    -- Track background (between the two arrow buttons — matches UIPanelScrollFrameTemplate)
    local trackBg = sbTrack:CreateTexture(nil, "BACKGROUND")
    trackBg:SetPoint("TOPLEFT",     upBtn,   "BOTTOMLEFT",  0, 0)
    trackBg:SetPoint("BOTTOMRIGHT", downBtn, "TOPRIGHT",    0, 0)
    trackBg:SetTexture("Interface\\Buttons\\UI-ScrollBar-Background")
    trackBg:SetVertTile(true)

    -- Thumb (Button + SetNormalTexture — matches how UIPanelScrollFrameTemplate renders the knob)
    local thumb = CreateFrame("Button", nil, sbTrack)
    thumb:SetWidth(SB_W)
    thumb:SetNormalTexture("Interface\\Buttons\\UI-ScrollBar-Knob")

    local function GetScrollMetrics()
        local total  = #sl.data
        local maxOff = max(0, total - MAX_ROWS)
        local trackH = sbTrack:GetHeight()
        local usable = trackH - 2 * BTN_H
        local thumbH = maxOff > 0 and max(22, min(40, math.floor(usable * MAX_ROWS / total))) or 0
        return maxOff, usable, thumbH
    end

    local function UpdateScrollBar()
        local total  = #sl.data
        local maxOff, usable, thumbH = GetScrollMetrics()
        if maxOff <= 0 then
            thumb:Hide()
            upBtn:Disable()
            downBtn:Disable()
            return
        end
        thumb:Show()
        upBtn:SetEnabled(sl.offset > 0)
        downBtn:SetEnabled(sl.offset < maxOff)
        local trackH = sbTrack:GetHeight()
        if trackH <= 0 then return end
        local thumbY = -(BTN_H + math.floor((usable - thumbH) * sl.offset / maxOff))
        thumb:SetHeight(thumbH)
        thumb:ClearAllPoints()
        thumb:SetPoint("TOP", sbTrack, "TOP", 0, thumbY)
    end

    -- Scroll helper used by buttons, wheel, and drag
    local function ScrollBy(delta)
        local maxOff = max(0, #sl.data - MAX_ROWS)
        sl.offset = max(0, min(sl.offset + delta, maxOff))
        sl:Refresh()
    end

    upBtn:SetScript("OnClick",   function() ScrollBy(-1) end)
    downBtn:SetScript("OnClick", function() ScrollBy( 1) end)

    -- Thumb drag support
    local isDragging = false
    local dragStartY, dragStartOffset

    thumb:EnableMouse(true)
    thumb:RegisterForClicks("LeftButtonUp")
    thumb:SetScript("OnMouseDown", function(self, button)
        if button ~= "LeftButton" then return end
        isDragging = true
        local _, cursorY = GetCursorPosition()
        local scale = self:GetEffectiveScale()
        dragStartY = cursorY / scale
        dragStartOffset = sl.offset
    end)
    thumb:SetScript("OnMouseUp", function(_, button)
        if button == "LeftButton" then isDragging = false end
    end)
    thumb:SetScript("OnUpdate", function(self)
        if not isDragging then return end
        local maxOff, usable, thumbH = GetScrollMetrics()
        if maxOff <= 0 then isDragging = false; return end
        local _, cursorY = GetCursorPosition()
        local scale = self:GetEffectiveScale()
        local deltaY = dragStartY - (cursorY / scale)
        local scrollRange = usable - thumbH
        if scrollRange <= 0 then return end
        local newOff = dragStartOffset + math.floor(deltaY / scrollRange * maxOff + 0.5)
        newOff = max(0, min(newOff, maxOff))
        if newOff ~= sl.offset then
            sl.offset = newOff
            sl:Refresh()
        end
    end)

    -- Track click: page up/down when clicking above/below the thumb
    trackBg:SetScript("OnMouseDown", nil)  -- textures can't receive clicks
    -- Use an invisible button over the track area for click-to-scroll
    local trackClickArea = CreateFrame("Button", nil, sbTrack)
    trackClickArea:SetPoint("TOPLEFT",     upBtn,   "BOTTOMLEFT",  0, 0)
    trackClickArea:SetPoint("BOTTOMRIGHT", downBtn, "TOPRIGHT",    0, 0)
    trackClickArea:SetFrameLevel(sbTrack:GetFrameLevel())  -- behind the thumb
    trackClickArea:SetScript("OnClick", function(self)
        local _, cursorY = GetCursorPosition()
        local scale = self:GetEffectiveScale()
        local y = cursorY / scale
        local thumbTop = thumb:GetTop()
        if not thumbTop then return end
        if y > thumbTop then
            ScrollBy(-MAX_ROWS)
        else
            ScrollBy(MAX_ROWS)
        end
    end)

    -- Row pool
    for i = 1, MAX_ROWS do
        local row = CreateRow(rowArea, i, col_defs, function(rec)
            if onSelect then onSelect(rec) end
        end)
        row:SetPoint("TOPLEFT",  rowArea, "TOPLEFT",  0, -((i-1) * ROW_H))
        row:SetPoint("TOPRIGHT", rowArea, "TOPRIGHT", 0, -((i-1) * ROW_H))
        row:Hide()
        -- Forward mouse wheel from rows (Button frames eat wheel events otherwise)
        row:EnableMouseWheel(true)
        row:SetScript("OnMouseWheel", function(_, d) ScrollBy(-d) end)
        table.insert(sl.rows, row)
    end

    -- Mouse wheel on the panel and row area
    local function OnWheel(_, d) ScrollBy(-d) end
    parent:EnableMouseWheel(true)
    parent:SetScript("OnMouseWheel", OnWheel)
    rowArea:EnableMouseWheel(true)
    rowArea:SetScript("OnMouseWheel", OnWheel)

    -- Legacy SetData: bypasses sort/filter (used by detail sub-views)
    function sl:SetData(d)
        self.data   = d or {}
        self.offset = 0
        self:Refresh()
    end

    -- New pipeline: store raw → sort → filter → sl.data
    function sl:SetSourceData(d)
        self.rawData = d or {}
        self:Reprocess()
    end

    function sl:Reprocess()
        -- 1. Copy raw data
        local result = {}
        for i, rec in ipairs(self.rawData) do result[i] = rec end

        -- 2. Sort
        if self.sortCol and self.sortFns[self.sortCol] then
            local cmp = self.sortFns[self.sortCol]
            local asc = self.sortAsc
            table.sort(result, function(a, b)
                local v = cmp(a, b)
                if v == 0 then return false end
                if asc then return v < 0 else return v > 0 end
            end)
        end

        -- 3. Filter
        if self.filterText ~= "" and self.filterFn then
            local filtered = {}
            local q = self.filterText
            for _, rec in ipairs(result) do
                if self.filterFn(rec, q) then
                    table.insert(filtered, rec)
                end
            end
            result = filtered
        end

        self.data   = result
        self.offset = 0
        self:Refresh()
    end

    function sl:Refresh()
        for i, row in ipairs(self.rows) do
            local rec = self.data[self.offset + i]
            if rec then
                row.record = rec
                sl.fillRow(row, rec)
                row:Show()
            else
                row.record = nil
                row:Hide()
            end
        end
        UpdateScrollBar()
    end

    -- Proportionally resize all column headers and row cells to a new panel width
    function sl:Resize(panelW)
        local avail = panelW - 4  -- 4 = initial xOff
        local xOff  = 4
        for ci, col in ipairs(col_defs) do
            local colW    = math.floor(self.colProportions[ci] * avail)
            local hasIcon = col[4]
            local iconW   = hasIcon and (ICON_SIZE + 2) or 0
            local textW   = math.max(1, colW - iconW)

            -- Header button + label
            local hfs = self.headerCells[ci]
            if hfs then
                local hBtn = hfs:GetParent()
                hBtn:ClearAllPoints()
                hBtn:SetPoint("LEFT", header, "LEFT", xOff + iconW, 0)
                hBtn:SetWidth(textW)
                hfs:SetWidth(textW)
            end

            -- Row cells and icons
            for _, row in ipairs(self.rows) do
                if row.icons[ci] then
                    row.icons[ci]:ClearAllPoints()
                    row.icons[ci]:SetPoint("LEFT", row, "LEFT", xOff, 0)
                end
                if row.cells[ci] then
                    row.cells[ci]:ClearAllPoints()
                    row.cells[ci]:SetPoint("LEFT", row, "LEFT", xOff + iconW, 0)
                    row.cells[ci]:SetWidth(textW)
                end
            end

            xOff = xOff + colW
        end
    end

    sl.fillRow = function(row, rec) end  -- overridden per tab
    return sl
end

PJ.UI.CreateScrollList = CreateScrollList

------------------------------------------------------------------------
-- Data helpers
------------------------------------------------------------------------

-- Build sorted unique-player list from worldPvP log (newest-seen first)
local function BuildPlayerList()
    local seen = {}
    local list = {}
    for _, enc in ipairs(PJ.db.worldPvP) do
        local key = PJ:GetPlayerKey(enc.name)
        if not seen[key] then
            seen[key] = true
            local hist = PJ.db.playerIndex[key] or {}
            table.insert(list, {
                name       = enc.name,
                class      = hist.class  or enc.class,
                race       = hist.race   or enc.race,
                wins       = hist.wins   or 0,
                losses     = hist.losses or 0,
                escapes    = hist.escapes or 0,
                encounters = hist.encounters or 0,
                lastTime   = enc.startTime,
                lastZone   = enc.zone,
                _key       = key,
            })
        end
    end
    return list
end

-- GetPlayerEncounters lives in UI_Detail.lua (only used by CreatePlayerDetailView)

-- Build list of all KOS-flagged players, merging with encounter data where available
local function BuildKOSList()
    local list = {}
    if not PJ.db.playerFlags then return list end

    -- Build a lookup of most-recent encounter per player key for zone/time info
    local lastEnc = {}
    for _, enc in ipairs(PJ.db.worldPvP) do
        local key = PJ:GetPlayerKey(enc.name)
        if not lastEnc[key] then lastEnc[key] = enc end  -- worldPvP is newest-first
    end

    for key, flag in pairs(PJ.db.playerFlags) do
        if flag == "kos" then
            local hist = PJ.db.playerIndex[key] or {}
            local enc  = lastEnc[key]
            -- Extract display name: prefer encounter name, fall back to key before dash
            local displayName = (enc and enc.name) or (hist.name) or key:match("^([^%-]+)")
            table.insert(list, {
                name       = displayName,
                class      = hist.class  or (enc and enc.class),
                race       = hist.race   or (enc and enc.race),
                wins       = hist.wins   or 0,
                losses     = hist.losses or 0,
                escapes    = hist.escapes or 0,
                encounters = hist.encounters or 0,
                lastTime   = enc and enc.startTime or 0,
                lastZone   = enc and enc.zone or nil,
                _key       = key,
            })
        end
    end

    -- Sort by most recently seen (players with encounters first, then alphabetical)
    table.sort(list, function(a, b)
        if a.lastTime ~= b.lastTime then return a.lastTime > b.lastTime end
        return (a.name or "") < (b.name or "")
    end)
    return list
end

------------------------------------------------------------------------
-- Stats bar text helpers
------------------------------------------------------------------------

local function WorldStats()
    local t, w, l, e = #PJ.db.worldPvP, 0, 0, 0
    -- Count unique players
    local seen = {}
    local unique = 0
    for _, r in ipairs(PJ.db.worldPvP) do
        local k = PJ:GetPlayerKey(r.name)
        if not seen[k] then seen[k] = true; unique = unique + 1 end
        if r.outcome == "kill"   then w = w + 1
        elseif r.outcome == "death"  then l = l + 1
        elseif r.outcome == "escape" then e = e + 1 end
    end
    local kdStr = ""
    if w > 0 and l > 0 then
        kdStr = string.format("   K/D: |cffFFFFFF%.1f|r", w / l)
    end
    return string.format(
        "Players: |cffFFFFFF%d|r   Kills: |cff44FF44%d|r   Deaths: |cffFF4444%d|r   Fled: |cffFFFF44%d|r%s",
        unique, w, l, e, kdStr)
end

local function ArenaStats()
    local t, w, l = #PJ.db.arenas, 0, 0
    local totalKills, totalDeaths = 0, 0
    for _, r in ipairs(PJ.db.arenas) do
        if r.outcome == "win"  then w = w + 1
        elseif r.outcome == "loss" then l = l + 1 end
        totalKills  = totalKills  + (r.kills  or 0)
        totalDeaths = totalDeaths + (r.deaths or 0)
    end
    local kdStr = ""
    if totalKills > 0 and totalDeaths > 0 then
        kdStr = string.format("   K/D: |cffFFFFFF%.1f|r", totalKills / totalDeaths)
    end
    local wlStr = ""
    if (w + l) >= 3 then
        wlStr = string.format("   WR: |cffFFFFFF%d%%|r", math.floor(w / (w + l) * 100))
    end
    return string.format("Sessions: |cffFFFFFF%d|r   Wins: |cff44FF44%d|r   Losses: |cffFF4444%d|r%s%s", t, w, l, kdStr, wlStr)
end

local function BGStats()
    local t, w, l = #PJ.db.battlegrounds, 0, 0
    local totalKills, totalDeaths = 0, 0
    for _, r in ipairs(PJ.db.battlegrounds) do
        if r.outcome == "win"  then w = w + 1
        elseif r.outcome == "loss" then l = l + 1 end
        totalKills  = totalKills  + (r.kills  or 0)
        totalDeaths = totalDeaths + (r.deaths or 0)
    end
    local kdStr = ""
    if totalKills > 0 and totalDeaths > 0 then
        kdStr = string.format("   K/D: |cffFFFFFF%.1f|r", totalKills / totalDeaths)
    end
    local wlStr = ""
    if (w + l) >= 3 then
        wlStr = string.format("   WR: |cffFFFFFF%d%%|r", math.floor(w / (w + l) * 100))
    end
    return string.format("Sessions: |cffFFFFFF%d|r   Wins: |cff44FF44%d|r   Losses: |cffFF4444%d|r%s%s", t, w, l, kdStr, wlStr)
end

local function KOSStats()
    local count, totalW, totalL = 0, 0, 0
    if PJ.db.playerFlags then
        for key, flag in pairs(PJ.db.playerFlags) do
            if flag == "kos" then
                count = count + 1
                local hist = PJ.db.playerIndex[key] or {}
                totalW = totalW + (hist.wins   or 0)
                totalL = totalL + (hist.losses or 0)
            end
        end
    end
    local kdStr = ""
    if totalW > 0 and totalL > 0 then
        kdStr = string.format("   K/D: |cffFFFFFF%.1f|r", totalW / totalL)
    end
    return string.format(
        "Targets: |cffFFFFFF%d|r   Kills: |cff44FF44%d|r   Deaths: |cffFF4444%d|r%s",
        count, totalW, totalL, kdStr)
end

------------------------------------------------------------------------
-- Player flag helpers (state button + context menu)
------------------------------------------------------------------------

-- Updates the state button appearance and row border for a World PvP row.
-- Called from sl1.fillRow every time a row is populated.
local function UpdateStateButton(row, flag)
    if not row.stateBtn then return end

    local fc = flag and PJ.FLAG_COLORS[flag]
    local fi = flag and PJ.FLAG_ICONS[flag]

    -- State icon: show flag icon at full opacity, or faded skull when no flag
    if flag then
        row.stateIconTex:SetTexture(fi)
        row.stateBtn:SetAlpha(1.0)
    else
        row.stateIconTex:SetTexture(PJ.FLAG_ICONS.kos)
        row.stateBtn:SetAlpha(SKULL_ALPHA_INACTIVE)
    end

    -- Border strips and row tint
    if fc then
        row.leftBorder:SetColorTexture(fc[1], fc[2], fc[3], 0.9)
        row.leftBorder:Show()
        row.rightBorder:SetColorTexture(fc[1], fc[2], fc[3], 0.9)
        row.rightBorder:Show()
        row.stateTint:SetColorTexture(fc[1], fc[2], fc[3], 0.10)
        row.stateTint:Show()
    else
        row.leftBorder:Hide()
        row.rightBorder:Hide()
        row.stateTint:Hide()
    end
end

-- Context menu — custom popup (EasyMenu/UIDropDownMenuTemplate unavailable in TBC Anniversary).
-- cmFrame and its 4 option buttons are created once in BuildContextMenu and reused.
-- cmShield is a transparent full-screen frame that dismisses the menu on outside clicks.
local cmFrame
local cmButtons = {}
local cmShield

local function HideContextMenu()
    if cmFrame  then cmFrame:Hide()  end
    if cmShield then cmShield:Hide() end
end

local function BuildContextMenu()
    if cmFrame then return end

    -- Transparent full-screen shield — any click outside the menu closes it
    local shield = CreateFrame("Frame", nil, UIParent)
    shield:SetAllPoints(UIParent)
    shield:SetFrameStrata("DIALOG")
    shield:EnableMouse(true)
    shield:SetScript("OnMouseDown", HideContextMenu)
    shield:Hide()
    cmShield = shield

    local f = CreateFrame("Frame", "PvPJournalContextMenu", UIParent, "BackdropTemplate")
    f:SetWidth(165)
    f:SetFrameStrata("TOOLTIP")
    f:EnableMouse(true)
    ApplyBackdrop(f, 0.05, 0.05, 0.08, 0.98, 0.6, 0.5, 0.1, 1)

    -- Player name title
    local titleFS = f:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    titleFS:SetHeight(20)
    titleFS:SetPoint("TOPLEFT",  f, "TOPLEFT",  6, -6)
    titleFS:SetPoint("TOPRIGHT", f, "TOPRIGHT", -6, -6)
    titleFS:SetJustifyH("CENTER")
    titleFS:SetTextColor(1, 0.82, 0)
    f.titleFS = titleFS

    -- Separator
    local sep = f:CreateTexture(nil, "OVERLAY")
    sep:SetHeight(1)
    sep:SetPoint("TOPLEFT",  f, "TOPLEFT",  4, -29)
    sep:SetPoint("TOPRIGHT", f, "TOPRIGHT", -4, -29)
    sep:SetColorTexture(0.5, 0.4, 0.05, 1)

    local MENU_ITEMS = {
        { id = "kos",      label = "Kill on Sight"    },
        { id = "friendly", label = "Mark as Friendly" },
        { id = "dna",      label = "Do Not Attack"    },
        { id = "clear",    label = "Clear Flag"       },
    }
    local BTN_H = 22
    local yOff  = -32
    for i, item in ipairs(MENU_ITEMS) do
        local btn = CreateFrame("Button", nil, f)
        btn:SetHeight(BTN_H)
        btn:SetPoint("TOPLEFT",  f, "TOPLEFT",  4, yOff)
        btn:SetPoint("TOPRIGHT", f, "TOPRIGHT", -4, yOff)

        local hl = btn:CreateTexture(nil, "HIGHLIGHT")
        hl:SetAllPoints()
        hl:SetColorTexture(0.35, 0.28, 0.05, 0.5)
        btn:SetHighlightTexture(hl)

        local fs = btn:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        fs:SetPoint("LEFT",  btn, "LEFT",  8, 0)
        fs:SetPoint("RIGHT", btn, "RIGHT", -4, 0)
        fs:SetJustifyH("LEFT")
        btn.labelFS   = fs
        btn.itemId    = item.id
        btn.baseLabel = item.label

        cmButtons[i] = btn
        yOff = yOff - BTN_H
    end

    -- Height: 6 top pad + 20 title + 3 gap + 1 sep + 2 gap + 4*BTN_H + 6 bottom pad
    f:SetHeight(38 + 4 * BTN_H)
    f:Hide()
    cmFrame = f
end

local function ShowPlayerContextMenu(pd)
    BuildContextMenu()

    local name = pd.name
    local flag = PJ:GetPlayerFlag(name)

    cmFrame.titleFS:SetText(name)

    for _, btn in ipairs(cmButtons) do
        local id         = btn.itemId
        local isChecked  = (id == flag)
        local isDisabled = (id == "clear" and flag == nil)

        btn:EnableMouse(not isDisabled)

        if isDisabled then
            btn.labelFS:SetTextColor(0.40, 0.40, 0.40)
            btn.labelFS:SetText(btn.baseLabel)
        elseif isChecked then
            btn.labelFS:SetTextColor(0.2, 0.9, 0.2)
            btn.labelFS:SetText("|cff44FF44* |r" .. btn.baseLabel)
        else
            btn.labelFS:SetTextColor(0.85, 0.85, 0.85)
            btn.labelFS:SetText(btn.baseLabel)
        end

        -- Capture loop vars for closure
        local capturedId        = id
        local capturedIsChecked = isChecked
        btn:SetScript("OnClick", function()
            HideContextMenu()
            if capturedId == "clear" then
                PJ:SetPlayerFlag(name, nil)
            else
                PJ:SetPlayerFlag(name, capturedIsChecked and nil or capturedId)
            end
            PJ:RefreshCurrentTab()
            PJ:RadarRefreshBar()
        end)
    end

    -- Position at cursor, clamped to screen
    local x, y  = GetCursorPosition()
    local scale = UIParent:GetEffectiveScale()
    x = x / scale
    y = y / scale
    local menuW = cmFrame:GetWidth()
    local menuH = cmFrame:GetHeight()
    if x + menuW > GetScreenWidth()  then x = GetScreenWidth()  - menuW end
    if y - menuH < 0                 then y = menuH              end

    cmFrame:ClearAllPoints()
    cmFrame:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", x, y)
    cmFrame:Show()
    cmShield:Show()
end

-- Exposed on PJ.UI so Radar.lua can call it for right-clicks on radar rows
PJ.UI.ShowPlayerContextMenu = ShowPlayerContextMenu

------------------------------------------------------------------------
-- Tooltip delay (1 second) — shared across all tooltips in this file
------------------------------------------------------------------------

local tooltipTimer

local function CancelTooltipTimer()
    if tooltipTimer then tooltipTimer:Cancel(); tooltipTimer = nil end
end

------------------------------------------------------------------------
-- Main window + tab system
------------------------------------------------------------------------

local mainFrame
local tabBtns   = {}
local tabPanels = {}
local scrollLists = {}
local statsLabel
local searchBox
local activeTab     = 1
local playerDetail  -- player detail sub-view (World PvP); set in BuildUI via PJ.UI.CreatePlayerDetailView
local mainPlayerList  -- the primary scroll list for World PvP

function PJ:BuildUI()
    if mainFrame then return end

    -- Main frame
    local f = CreateFrame("Frame", "PvPJournalMain", UIParent, "BackdropTemplate")
    f:SetSize(WIN_W, WIN_H)
    f:SetPoint("CENTER")
    f:SetFrameStrata("MEDIUM")
    f:SetMovable(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop",  f.StopMovingOrSizing)
    f:SetClampedToScreen(true)
    ApplyBackdrop(f, COLOR_BG[1], COLOR_BG[2], COLOR_BG[3], COLOR_BG[4],
                     COLOR_BORDER[1], COLOR_BORDER[2], COLOR_BORDER[3], COLOR_BORDER[4])
    mainFrame = f
    PJ.ui = f

    -- Title bar
    local titleBar = CreateFrame("Frame", nil, f)
    titleBar:SetHeight(30)
    titleBar:SetPoint("TOPLEFT",  f, "TOPLEFT",  1, -1)
    titleBar:SetPoint("TOPRIGHT", f, "TOPRIGHT", -1, -1)
    local tBg = titleBar:CreateTexture(nil, "BACKGROUND")
    tBg:SetAllPoints()
    tBg:SetColorTexture(0.07, 0.06, 0.02, 1)

    local titleIcon = titleBar:CreateTexture(nil, "ARTWORK")
    titleIcon:SetSize(22, 22)
    titleIcon:SetPoint("LEFT", titleBar, "LEFT", 8, 0)
    titleIcon:SetTexture("Interface\\Icons\\Inv_misc_book_01")
    titleIcon:SetTexCoord(0.07, 0.93, 0.07, 0.93)

    local titleText = titleBar:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    titleText:SetPoint("LEFT", titleIcon, "RIGHT", 4, 0)
    titleText:SetText("|cffFFD700PvP|r Journal")

    local verText = titleBar:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    verText:SetPoint("RIGHT", titleBar, "RIGHT", -84, 0)
    verText:SetTextColor(0.45, 0.45, 0.45)
    verText:SetText("v" .. PJ.VERSION)

    local closeBtn = CreateFrame("Button", nil, f, "UIPanelCloseButton")
    closeBtn:SetSize(26, 26)
    closeBtn:SetPoint("TOPRIGHT", f, "TOPRIGHT", 2, 2)
    closeBtn:SetScript("OnClick", function()
        f:Hide()
        PJ.UI.HideDetailPopup()
        local sf = PvPJournalSettings
        if sf then sf:Hide() end
        local np = PvPJournalNotePanel
        if np then np:Hide() end
        local pp = PvPJournalProfiles
        if pp then pp:Hide() end
    end)

    -- Radar button: left of close, same size — opens radar bar without closing main window
    local minimizeBtn = CreateFrame("Button", nil, titleBar)
    minimizeBtn:SetSize(18, 18)
    minimizeBtn:SetPoint("RIGHT", closeBtn, "LEFT", 0, -1)
    minimizeBtn:SetNormalTexture("Interface\\Icons\\Ability_Rogue_MasterofSubtlety")
    minimizeBtn:GetNormalTexture():SetTexCoord(0.07, 0.93, 0.07, 0.93)
    local radarHl = minimizeBtn:CreateTexture(nil, "HIGHLIGHT")
    radarHl:SetAllPoints()
    radarHl:SetTexture("Interface\\Icons\\Ability_Rogue_MasterofSubtlety")
    radarHl:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    radarHl:SetAlpha(0.5)
    minimizeBtn:SetHighlightTexture(radarHl)
    minimizeBtn:SetScript("OnClick", function()
        PJ:ToggleRadarBar()
    end)
    minimizeBtn:SetScript("OnEnter", function(self)
        CancelTooltipTimer()
        local s = self
        tooltipTimer = C_Timer.NewTimer(0.5, function()
            GameTooltip:SetOwner(s, "ANCHOR_BOTTOM")
            GameTooltip:AddLine("Toggle Radar")
            GameTooltip:Show()
        end)
    end)
    minimizeBtn:SetScript("OnLeave", function()
        CancelTooltipTimer()
        GameTooltip:Hide()
    end)

    -- Mute button: left of radar toggle
    local muteMainBtn = CreateFrame("Button", nil, titleBar)
    muteMainBtn:SetSize(16, 16)
    muteMainBtn:SetPoint("RIGHT", minimizeBtn, "LEFT", -4, 0)
    local muteMainIcon = muteMainBtn:CreateTexture(nil, "ARTWORK")
    muteMainIcon:SetAllPoints()
    muteMainIcon:SetTexture("Interface\\Common\\VoiceChat-Speaker")
    muteMainBtn:SetScript("OnClick", function()
        local cur = PJ:GetSetting("radar", "muted")
        PJ.globalDB.settings.radar.muted = not cur
        local muted = PJ.globalDB.settings.radar.muted
        muteMainIcon:SetVertexColor(muted and 0.5 or 1, muted and 0.5 or 1, muted and 0.5 or 1)
        PJ:RefreshSettingsPanel()
    end)
    muteMainBtn:SetScript("OnEnter", function(self)
        CancelTooltipTimer()
        local s = self
        tooltipTimer = C_Timer.NewTimer(0.5, function()
            GameTooltip:SetOwner(s, "ANCHOR_BOTTOM")
            local muted = PJ:GetSetting("radar", "muted")
            GameTooltip:AddLine(muted and "Sounds |cffFF4444Muted|r" or "Sounds |cff44FF44On|r")
            GameTooltip:AddLine("Click to toggle", 0.7, 0.7, 0.7)
            GameTooltip:Show()
        end)
    end)
    muteMainBtn:SetScript("OnLeave", function()
        CancelTooltipTimer()
        GameTooltip:Hide()
    end)
    -- Set initial color
    local initMainMuted = PJ:GetSetting("radar", "muted")
    muteMainIcon:SetVertexColor(initMainMuted and 0.5 or 1, initMainMuted and 0.5 or 1, initMainMuted and 0.5 or 1)

    -- Cogwheel: smaller, left of mute
    local settingsBtn = CreateFrame("Button", nil, titleBar)
    settingsBtn:SetSize(16, 16)
    settingsBtn:SetPoint("RIGHT", muteMainBtn, "LEFT", -6, 0)
    settingsBtn:SetNormalTexture("Interface\\Buttons\\UI-OptionsButton")
    settingsBtn:SetHighlightTexture("Interface\\Buttons\\UI-OptionsButton")
    local sTex = settingsBtn:GetHighlightTexture()
    if sTex then sTex:SetAlpha(0.4) end
    settingsBtn:SetScript("OnClick", function()
        -- Hide other docked panels when opening settings
        PJ.UI.HideDetailPopup()
        local pp = PvPJournalProfiles
        if pp then pp:Hide() end
        PJ:ToggleSettings()
    end)
    settingsBtn:SetScript("OnEnter", function(self)
        CancelTooltipTimer()
        local s = self
        tooltipTimer = C_Timer.NewTimer(0.5, function()
            GameTooltip:SetOwner(s, "ANCHOR_BOTTOM")
            GameTooltip:AddLine("Settings")
            GameTooltip:Show()
        end)
    end)
    settingsBtn:SetScript("OnLeave", function()
        CancelTooltipTimer()
        GameTooltip:Hide()
    end)

    -- Tab buttons
    local tabRow = CreateFrame("Frame", nil, f)
    tabRow:SetHeight(TAB_H)
    tabRow:SetPoint("TOPLEFT",  titleBar, "BOTTOMLEFT",  0, 0)
    tabRow:SetPoint("TOPRIGHT", titleBar, "BOTTOMRIGHT", 0, 0)
    local tabRowBg = tabRow:CreateTexture(nil, "BACKGROUND")
    tabRowBg:SetAllPoints()
    tabRowBg:SetColorTexture(0.04, 0.04, 0.07, 1)

    local tabW = math.floor(WIN_W / #TABS)
    for i, name in ipairs(TABS) do
        local btn = CreateFrame("Button", nil, tabRow)
        btn:SetSize(tabW, TAB_H)
        btn:SetPoint("TOPLEFT", tabRow, "TOPLEFT", (i-1) * tabW, 0)

        local btnBg = btn:CreateTexture(nil, "BACKGROUND")
        btnBg:SetAllPoints()
        btn.bg = btnBg

        local hl = btn:CreateTexture(nil, "HIGHLIGHT")
        hl:SetAllPoints()
        hl:SetColorTexture(1, 1, 1, 0.05)
        btn:SetHighlightTexture(hl)

        local lbl = btn:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        lbl:SetAllPoints()
        lbl:SetJustifyH("CENTER")
        lbl:SetText(name)
        btn.label = lbl

        local idx = i
        btn:SetScript("OnClick", function() PJ:SelectTab(idx) end)
        table.insert(tabBtns, btn)
    end

    -- Stats bar
    local statsBar = CreateFrame("Frame", nil, f)
    statsBar:SetHeight(22)
    statsBar:SetPoint("TOPLEFT",  tabRow, "BOTTOMLEFT",  PADDING, 0)
    statsBar:SetPoint("TOPRIGHT", tabRow, "BOTTOMRIGHT", -PADDING, 0)
    local sBg = statsBar:CreateTexture(nil, "BACKGROUND")
    sBg:SetAllPoints()
    sBg:SetColorTexture(0.05, 0.05, 0.09, 1)
    statsLabel = statsBar:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    statsLabel:SetPoint("LEFT", statsBar, "LEFT", 4, 0)
    statsLabel:SetTextColor(0.8, 0.8, 0.8)

    -- Search box (right-aligned in stats bar, fixed width)
    local SEARCH_W = 140
    searchBox = CreateFrame("EditBox", nil, statsBar)
    searchBox:SetSize(SEARCH_W, 16)
    searchBox:SetPoint("RIGHT", statsBar, "RIGHT", -4, 0)
    searchBox:SetFontObject(GameFontNormalSmall)
    searchBox:SetTextColor(0.9, 0.9, 0.9)
    searchBox:SetAutoFocus(false)
    searchBox:SetMaxLetters(40)

    -- Background
    local sBg2 = searchBox:CreateTexture(nil, "BACKGROUND")
    sBg2:SetAllPoints()
    sBg2:SetColorTexture(0.03, 0.03, 0.06, 0.8)

    -- Subtle border
    local sBorder = searchBox:CreateTexture(nil, "ARTWORK")
    sBorder:SetPoint("TOPLEFT", searchBox, "TOPLEFT", -1, 1)
    sBorder:SetPoint("BOTTOMRIGHT", searchBox, "BOTTOMRIGHT", 1, -1)
    sBorder:SetColorTexture(0.4, 0.35, 0.1, 0.5)
    sBorder:SetDrawLayer("ARTWORK", -1)

    -- Text insets (left padding for icon, right padding)
    searchBox:SetTextInsets(18, 4, 0, 0)

    -- Search icon (magnifying glass)
    local searchIcon = searchBox:CreateTexture(nil, "OVERLAY")
    searchIcon:SetSize(12, 12)
    searchIcon:SetPoint("LEFT", searchBox, "LEFT", 3, 0)
    searchIcon:SetTexture("Interface\\Common\\UI-Searchbox-Icon")
    searchIcon:SetVertexColor(0.7, 0.6, 0.2)

    -- Placeholder text
    local placeholder = searchBox:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    placeholder:SetPoint("LEFT", searchBox, "LEFT", 18, 0)
    placeholder:SetTextColor(0.45, 0.45, 0.45)
    placeholder:SetText("Search...")
    searchBox.placeholder = placeholder

    searchBox:SetScript("OnTextChanged", function(self)
        local text = self:GetText()
        self.placeholder:SetShown(text == "")
        local sl = scrollLists[activeTab]
        if sl then
            sl.filterText = text:lower()
            sl:Reprocess()
        end
    end)
    searchBox:SetScript("OnEscapePressed", function(self)
        self:SetText("")
        self:ClearFocus()
    end)
    searchBox:SetScript("OnEnterPressed", function(self)
        self:ClearFocus()
    end)
    searchBox:SetScript("OnEditFocusGained", function(self)
        sBorder:SetColorTexture(0.6, 0.5, 0.1, 0.8)
    end)
    searchBox:SetScript("OnEditFocusLost", function(self)
        sBorder:SetColorTexture(0.4, 0.35, 0.1, 0.5)
    end)

    -- Tab content panels
    for i = 1, #TABS do
        local panel = CreateFrame("Frame", nil, f)
        panel:SetPoint("TOPLEFT",     statsBar, "BOTTOMLEFT",  0,        -2)
        panel:SetPoint("BOTTOMRIGHT", f,        "BOTTOMRIGHT", -PADDING, PADDING)
        panel:Hide()
        table.insert(tabPanels, panel)
    end

    -- ── World PvP tab ──────────────────────────────────────────────────

    -- Main player list (unique players, aggregated)
    local sl1 = CreateScrollList(tabPanels[1], COL_WORLD, function(pd)
        if playerDetail then
            playerDetail:ShowPlayer(pd)
            mainPlayerList.header:Hide()
            mainPlayerList.rowArea:Hide()
        end
    end)
    sl1.fillRow = function(row, pd)
        -- Class icon (in column 1 which has hasIcon=true)
        if row.icons[1] then SetClassIcon(row.icons[1], pd.class) end

        -- Name (class colored) — cells[1]
        local nameStr = pd.class and PJ:ClassColorStr(pd.class, pd.name) or pd.name
        row.cells[1]:SetText(nameStr)

        -- cells[2] is the state icon placeholder column — no text (stateBtn overlaid below)

        -- Class — cells[3]
        local classStr = pd.class and (pd.class:sub(1,1) .. pd.class:sub(2):lower()) or "?"
        local r, g, b = PJ:GetClassColor(pd.class)
        row.cells[3]:SetTextColor(r, g, b)
        row.cells[3]:SetText(classStr)

        -- W/L/F — cells[4]
        row.cells[4]:SetText(string.format("|cff44FF44%d|r/|cffFF4444%d|r/|cffFFFF44%d|r",
            pd.wins, pd.losses, pd.escapes))

        -- Last zone — cells[5]
        local zone = pd.lastZone or "?"
        if #zone > 16 then zone = zone:sub(1, 15) .. "…" end
        row.cells[5]:SetText(zone)
        row.cells[5]:SetTextColor(0.75, 0.65, 0.35)

        -- Last seen — cells[6]
        row.cells[6]:SetText(PJ:FormatDate(pd.lastTime or 0))
        row.cells[6]:SetTextColor(0.55, 0.55, 0.55)

        -- State button + border (centered on cells[2], the state column)
        UpdateStateButton(row, PJ:GetPlayerFlag(pd.name))

        -- Note button appearance
        if row.noteBtn then
            local hasNote = PJ:GetPlayerNote(pd.name)
            row.noteBtn.icon:SetAlpha(hasNote and 1 or 0.25)
        end
    end
    scrollLists[1] = sl1
    mainPlayerList = sl1

    -- World PvP sort comparators (col indices match COL_WORLD)
    -- 1=Name, 2=State(skip), 3=Class, 4=W/L/F, 5=Last Zone, 6=Last Seen
    sl1.sortFns[1] = function(a, b)  -- Name (alphabetical)
        return (a.name or ""):lower() < (b.name or ""):lower() and -1 or
               (a.name or ""):lower() > (b.name or ""):lower() and 1 or 0
    end
    -- col 2 (state icon) not sortable
    sl1.sortFns[3] = function(a, b)  -- Class
        return (a.class or ""):lower() < (b.class or ""):lower() and -1 or
               (a.class or ""):lower() > (b.class or ""):lower() and 1 or 0
    end
    sl1.sortFns[4] = function(a, b)  -- W/L/F — sort by total encounters
        local ta = (a.wins or 0) + (a.losses or 0) + (a.escapes or 0)
        local tb = (b.wins or 0) + (b.losses or 0) + (b.escapes or 0)
        return ta < tb and -1 or ta > tb and 1 or 0
    end
    sl1.sortFns[5] = function(a, b)  -- Last Zone
        return (a.lastZone or ""):lower() < (b.lastZone or ""):lower() and -1 or
               (a.lastZone or ""):lower() > (b.lastZone or ""):lower() and 1 or 0
    end
    sl1.sortFns[6] = function(a, b)  -- Last Seen
        return (a.lastTime or 0) < (b.lastTime or 0) and -1 or
               (a.lastTime or 0) > (b.lastTime or 0) and 1 or 0
    end
    sl1.filterFn = function(rec, q)
        return (rec.name  and rec.name:lower():find(q, 1, true))
            or (rec.class and rec.class:lower():find(q, 1, true))
            or (rec.lastZone and rec.lastZone:lower():find(q, 1, true))
    end

    -- ── World PvP row decorations (state button, borders, right-click) ──
    -- Added after sl1 is built so we can iterate sl1.rows.
    -- These are World PvP-specific and intentionally outside the generic CreateRow/CreateScrollList.
    for _, wRow in ipairs(sl1.rows) do
        -- Subtle tint overlay (BACKGROUND, above the alternating row bg texture)
        local stateTint = wRow:CreateTexture(nil, "BACKGROUND")
        stateTint:SetAllPoints()
        stateTint:Hide()
        wRow.stateTint = stateTint

        -- Left border strip (2px, OVERLAY so it sits above all content)
        local leftBorder = wRow:CreateTexture(nil, "OVERLAY")
        leftBorder:SetWidth(2)
        leftBorder:SetPoint("TOPLEFT",    wRow, "TOPLEFT",    0, 0)
        leftBorder:SetPoint("BOTTOMLEFT", wRow, "BOTTOMLEFT", 0, 0)
        leftBorder:Hide()
        wRow.leftBorder = leftBorder

        -- Right border strip
        local rightBorder = wRow:CreateTexture(nil, "OVERLAY")
        rightBorder:SetWidth(2)
        rightBorder:SetPoint("TOPRIGHT",    wRow, "TOPRIGHT",    0, 0)
        rightBorder:SetPoint("BOTTOMRIGHT", wRow, "BOTTOMRIGHT", 0, 0)
        rightBorder:Hide()
        wRow.rightBorder = rightBorder

        -- State button: overlaid in cells[2] (the 22px state icon column between Name and Class)
        -- Left-click: toggle KOS / clear.  Right-click: full context menu.
        local stateBtn = CreateFrame("Button", nil, wRow)
        stateBtn:SetSize(STATE_BTN_SIZE, STATE_BTN_SIZE)
        stateBtn:SetPoint("CENTER", wRow.cells[2], "CENTER", 0, 0)
        local stateIconTex = stateBtn:CreateTexture(nil, "ARTWORK")
        stateIconTex:SetAllPoints()
        stateIconTex:SetTexCoord(0.07, 0.93, 0.07, 0.93)
        stateIconTex:SetTexture(PJ.FLAG_ICONS.kos)
        wRow.stateBtn     = stateBtn
        wRow.stateIconTex = stateIconTex
        stateBtn:SetAlpha(SKULL_ALPHA_INACTIVE)

        stateBtn:RegisterForClicks("LeftButtonUp", "RightButtonUp")
        stateBtn:SetScript("OnClick", function(self, button)
            local name = wRow.record and wRow.record.name
            if not name then return end
            if button == "LeftButton" then
                -- Toggle KOS / clear (any flag → clear; no flag → set KOS)
                local current = PJ:GetPlayerFlag(name)
                if current then
                    PJ:SetPlayerFlag(name, nil)
                else
                    PJ:SetPlayerFlag(name, "kos")
                end
                PJ:RefreshCurrentTab()
            elseif button == "RightButton" and wRow.record then
                ShowPlayerContextMenu(wRow.record)
            end
        end)
        stateBtn:SetScript("OnEnter", function(self)
            CancelTooltipTimer()
            local s = self
            tooltipTimer = C_Timer.NewTimer(0.5, function()
                local name = wRow.record and wRow.record.name
                if not name then return end
                GameTooltip:SetOwner(s, "ANCHOR_LEFT")
                local flag = PJ:GetPlayerFlag(name)
                if flag then
                    local labels = { kos = "Kill on Sight", friendly = "Friendly", dna = "Do Not Attack" }
                    GameTooltip:AddLine(labels[flag])
                    GameTooltip:AddLine("Click to clear  •  Right-click for options", 0.7, 0.7, 0.7)
                else
                    GameTooltip:AddLine("Mark as Kill on Sight")
                    GameTooltip:AddLine("Right-click for all options", 0.7, 0.7, 0.7)
                end
                GameTooltip:Show()
            end)
        end)
        stateBtn:SetScript("OnLeave", function()
            CancelTooltipTimer()
            GameTooltip:Hide()
        end)

        -- Right-click on the row body (outside the state button): also shows context menu
        wRow:RegisterForClicks("LeftButtonUp", "RightButtonUp")
        local origOnClick = wRow:GetScript("OnClick")
        wRow:SetScript("OnClick", function(self, button)
            if button == "RightButton" and self.record then
                ShowPlayerContextMenu(self.record)
            elseif origOnClick then
                origOnClick(self, button)
            end
        end)

        -- Note tooltip on row hover (only shown if a note is set)
        wRow:SetScript("OnEnter", function(self)
            local name = self.record and self.record.name
            if not name then return end
            local note = PJ:GetPlayerNote(name)
            if not note then return end
            CancelTooltipTimer()
            local s = self
            tooltipTimer = C_Timer.NewTimer(0.5, function()
                GameTooltip:SetOwner(s, "ANCHOR_BOTTOM")
                GameTooltip:AddLine(name, 1, 0.82, 0)
                GameTooltip:AddLine(note, 1, 1, 1, true)
                GameTooltip:Show()
            end)
        end)
        wRow:SetScript("OnLeave", function()
            CancelTooltipTimer()
            GameTooltip:Hide()
        end)
    end

    -- Note buttons on World PvP rows
    for _, wRow in ipairs(sl1.rows) do
        local noteBtn = CreateFrame("Button", nil, wRow)
        noteBtn:SetSize(14, 14)
        noteBtn:SetPoint("RIGHT", wRow, "RIGHT", -4, 0)
        local noteIcon = noteBtn:CreateTexture(nil, "ARTWORK")
        noteIcon:SetAllPoints()
        noteIcon:SetTexture("Interface\\Buttons\\UI-GuildButton-PublicNote-Up")
        noteBtn.icon = noteIcon
        wRow.noteBtn = noteBtn

        noteBtn:SetScript("OnClick", function(self)
            local name = wRow.record and wRow.record.name
            if name and PJ.UI.OpenNotePanel then PJ.UI.OpenNotePanel(name) end
        end)
        noteBtn:SetScript("OnEnter", function(self)
            CancelTooltipTimer()
            local s = self
            tooltipTimer = C_Timer.NewTimer(0.5, function()
                GameTooltip:SetOwner(s, "ANCHOR_LEFT")
                local name = wRow.record and wRow.record.name
                local note = name and PJ:GetPlayerNote(name)
                if note then
                    GameTooltip:AddLine("Edit note", 1, 0.82, 0)
                    GameTooltip:AddLine(note, 1, 1, 1, true)
                else
                    GameTooltip:AddLine("Add note", 0.7, 0.7, 0.7)
                end
                GameTooltip:Show()
            end)
        end)
        noteBtn:SetScript("OnLeave", function()
            CancelTooltipTimer()
            GameTooltip:Hide()
        end)
    end

    -- Player detail sub-view (built in UI_Detail.lua)
    playerDetail = PJ.UI.CreatePlayerDetailView(tabPanels[1], function()
        -- Back pressed: restore main list
        mainPlayerList.header:Show()
        mainPlayerList.rowArea:Show()
    end)

    -- ── Arenas tab ─────────────────────────────────────────────────────

    local sl2 = CreateScrollList(tabPanels[2], COL_ARENA, function(rec)
        PJ.UI.ShowArenaDetail(rec)
    end)
    sl2.fillRow = function(row, rec)
        local map = rec.map or "?"
        if #map > 28 then map = map:sub(1, 27) .. "…" end
        row.cells[1]:SetText(map)

        local oc  = rec.outcome == "win"  and {r=0.2,g=0.9,b=0.2}
                 or rec.outcome == "loss" and {r=0.9,g=0.2,b=0.2}
                 or {r=0.7,g=0.7,b=0.7}
        row.cells[2]:SetTextColor(oc.r, oc.g, oc.b)
        row.cells[2]:SetText((rec.outcome or "?"):upper())

        row.cells[3]:SetText((rec.kills or 0) .. " / " .. (rec.deaths or 0))
        row.cells[3]:SetTextColor(0.8, 0.8, 0.8)

        row.cells[4]:SetText(PJ:FormatDuration(rec.duration))
        row.cells[4]:SetTextColor(0.65, 0.65, 0.65)

        row.cells[5]:SetText(PJ:FormatDate(rec.startTime or 0))
        row.cells[5]:SetTextColor(0.55, 0.55, 0.55)
    end
    scrollLists[2] = sl2

    -- Arena sort comparators (col indices match COL_ARENA)
    -- 1=Map, 2=Outcome, 3=K/D, 4=Duration, 5=Date
    sl2.sortFns[1] = function(a, b)  -- Map
        return (a.map or ""):lower() < (b.map or ""):lower() and -1 or
               (a.map or ""):lower() > (b.map or ""):lower() and 1 or 0
    end
    sl2.sortFns[2] = function(a, b)  -- Outcome
        return (a.outcome or ""):lower() < (b.outcome or ""):lower() and -1 or
               (a.outcome or ""):lower() > (b.outcome or ""):lower() and 1 or 0
    end
    sl2.sortFns[3] = function(a, b)  -- K/D (sort by kills)
        return (a.kills or 0) < (b.kills or 0) and -1 or
               (a.kills or 0) > (b.kills or 0) and 1 or 0
    end
    sl2.sortFns[4] = function(a, b)  -- Duration
        return (a.duration or 0) < (b.duration or 0) and -1 or
               (a.duration or 0) > (b.duration or 0) and 1 or 0
    end
    sl2.sortFns[5] = function(a, b)  -- Date
        return (a.startTime or 0) < (b.startTime or 0) and -1 or
               (a.startTime or 0) > (b.startTime or 0) and 1 or 0
    end
    sl2.filterFn = function(rec, q)
        return (rec.map     and rec.map:lower():find(q, 1, true))
            or (rec.outcome and rec.outcome:lower():find(q, 1, true))
    end

    -- ── Battlegrounds tab ──────────────────────────────────────────────

    local sl3 = CreateScrollList(tabPanels[3], COL_BG, function(rec)
        PJ.UI.ShowBGDetail(rec)
    end)
    sl3.fillRow = function(row, rec)
        local bgName = rec.bgName or "?"
        if #bgName > 24 then bgName = bgName:sub(1, 23) .. "…" end
        row.cells[1]:SetText(bgName)

        local oc  = rec.outcome == "win"  and {r=0.2,g=0.9,b=0.2}
                 or rec.outcome == "loss" and {r=0.9,g=0.2,b=0.2}
                 or {r=0.7,g=0.7,b=0.7}
        row.cells[2]:SetTextColor(oc.r, oc.g, oc.b)
        row.cells[2]:SetText((rec.outcome or "?"):upper())

        local kb = rec.killingBlows or rec.kills or 0
        row.cells[3]:SetText(kb .. " / " .. (rec.deaths or 0))
        row.cells[3]:SetTextColor(0.8, 0.8, 0.8)

        row.cells[4]:SetText(tostring(rec.honorGained or "?"))
        row.cells[4]:SetTextColor(0.9, 0.8, 0.1)

        row.cells[5]:SetText(PJ:FormatDate(rec.startTime or 0))
        row.cells[5]:SetTextColor(0.55, 0.55, 0.55)
    end
    scrollLists[3] = sl3

    -- BG sort comparators (col indices match COL_BG)
    -- 1=Battleground, 2=Outcome, 3=KB/D, 4=Honor, 5=Date
    sl3.sortFns[1] = function(a, b)  -- Battleground name
        return (a.bgName or ""):lower() < (b.bgName or ""):lower() and -1 or
               (a.bgName or ""):lower() > (b.bgName or ""):lower() and 1 or 0
    end
    sl3.sortFns[2] = function(a, b)  -- Outcome
        return (a.outcome or ""):lower() < (b.outcome or ""):lower() and -1 or
               (a.outcome or ""):lower() > (b.outcome or ""):lower() and 1 or 0
    end
    sl3.sortFns[3] = function(a, b)  -- KB/D (sort by killing blows)
        local ka = a.killingBlows or a.kills or 0
        local kb = b.killingBlows or b.kills or 0
        return ka < kb and -1 or ka > kb and 1 or 0
    end
    sl3.sortFns[4] = function(a, b)  -- Honor
        return (a.honorGained or 0) < (b.honorGained or 0) and -1 or
               (a.honorGained or 0) > (b.honorGained or 0) and 1 or 0
    end
    sl3.sortFns[5] = function(a, b)  -- Date
        return (a.startTime or 0) < (b.startTime or 0) and -1 or
               (a.startTime or 0) > (b.startTime or 0) and 1 or 0
    end
    sl3.filterFn = function(rec, q)
        return (rec.bgName  and rec.bgName:lower():find(q, 1, true))
            or (rec.outcome and rec.outcome:lower():find(q, 1, true))
    end

    -- ── Kill List tab ──────────────────────────────────────────────────

    local sl4 = CreateScrollList(tabPanels[4], COL_KOS, function(pd)
        -- Left-click on KOS row: open context menu for quick flag/note access
        if pd then ShowPlayerContextMenu(pd) end
    end)
    sl4.fillRow = function(row, pd)
        if row.icons[1] then SetClassIcon(row.icons[1], pd.class) end

        local nameStr = pd.class and PJ:ClassColorStr(pd.class, pd.name) or pd.name
        row.cells[1]:SetText(nameStr)

        -- cells[2] is the state icon placeholder column
        local classStr = pd.class and (pd.class:sub(1,1) .. pd.class:sub(2):lower()) or "?"
        local r, g, b = PJ:GetClassColor(pd.class)
        row.cells[3]:SetTextColor(r, g, b)
        row.cells[3]:SetText(classStr)

        row.cells[4]:SetText(string.format("|cff44FF44%d|r/|cffFF4444%d|r/|cffFFFF44%d|r",
            pd.wins, pd.losses, pd.escapes))

        local zone = pd.lastZone or "—"
        if #zone > 16 then zone = zone:sub(1, 15) .. "…" end
        row.cells[5]:SetText(zone)
        row.cells[5]:SetTextColor(0.75, 0.65, 0.35)

        if pd.lastTime and pd.lastTime > 0 then
            row.cells[6]:SetText(PJ:FormatDate(pd.lastTime))
        else
            row.cells[6]:SetText("—")
        end
        row.cells[6]:SetTextColor(0.55, 0.55, 0.55)

        UpdateStateButton(row, PJ:GetPlayerFlag(pd.name))

        if row.noteBtn then
            local hasNote = PJ:GetPlayerNote(pd.name)
            row.noteBtn.icon:SetAlpha(hasNote and 1 or 0.25)
        end
    end
    scrollLists[4] = sl4

    -- Kill List row decorations (same pattern as World PvP)
    for _, kRow in ipairs(sl4.rows) do
        local stateTint = kRow:CreateTexture(nil, "BACKGROUND")
        stateTint:SetAllPoints()
        stateTint:Hide()
        kRow.stateTint = stateTint

        local leftBorder = kRow:CreateTexture(nil, "OVERLAY")
        leftBorder:SetWidth(2)
        leftBorder:SetPoint("TOPLEFT",    kRow, "TOPLEFT",    0, 0)
        leftBorder:SetPoint("BOTTOMLEFT", kRow, "BOTTOMLEFT", 0, 0)
        leftBorder:Hide()
        kRow.leftBorder = leftBorder

        local rightBorder = kRow:CreateTexture(nil, "OVERLAY")
        rightBorder:SetWidth(2)
        rightBorder:SetPoint("TOPRIGHT",    kRow, "TOPRIGHT",    0, 0)
        rightBorder:SetPoint("BOTTOMRIGHT", kRow, "BOTTOMRIGHT", 0, 0)
        rightBorder:Hide()
        kRow.rightBorder = rightBorder

        local stateBtn = CreateFrame("Button", nil, kRow)
        stateBtn:SetSize(STATE_BTN_SIZE, STATE_BTN_SIZE)
        stateBtn:SetPoint("CENTER", kRow.cells[2], "CENTER", 0, 0)
        local stateIconTex = stateBtn:CreateTexture(nil, "ARTWORK")
        stateIconTex:SetAllPoints()
        stateIconTex:SetTexCoord(0.07, 0.93, 0.07, 0.93)
        stateIconTex:SetTexture(PJ.FLAG_ICONS.kos)
        kRow.stateBtn     = stateBtn
        kRow.stateIconTex = stateIconTex
        stateBtn:SetAlpha(SKULL_ALPHA_INACTIVE)

        stateBtn:RegisterForClicks("LeftButtonUp", "RightButtonUp")
        stateBtn:SetScript("OnClick", function(self, button)
            local name = kRow.record and kRow.record.name
            if not name then return end
            if button == "LeftButton" then
                local current = PJ:GetPlayerFlag(name)
                if current then
                    PJ:SetPlayerFlag(name, nil)
                else
                    PJ:SetPlayerFlag(name, "kos")
                end
                PJ:RefreshCurrentTab()
            elseif button == "RightButton" and kRow.record then
                ShowPlayerContextMenu(kRow.record)
            end
        end)
        stateBtn:SetScript("OnEnter", function(self)
            CancelTooltipTimer()
            local s = self
            tooltipTimer = C_Timer.NewTimer(0.5, function()
                local name = kRow.record and kRow.record.name
                if not name then return end
                GameTooltip:SetOwner(s, "ANCHOR_LEFT")
                local flag = PJ:GetPlayerFlag(name)
                if flag then
                    local labels = { kos = "Kill on Sight", friendly = "Friendly", dna = "Do Not Attack" }
                    GameTooltip:AddLine(labels[flag])
                    GameTooltip:AddLine("Click to clear  •  Right-click for options", 0.7, 0.7, 0.7)
                else
                    GameTooltip:AddLine("Mark as Kill on Sight")
                    GameTooltip:AddLine("Right-click for all options", 0.7, 0.7, 0.7)
                end
                GameTooltip:Show()
            end)
        end)
        stateBtn:SetScript("OnLeave", function()
            CancelTooltipTimer()
            GameTooltip:Hide()
        end)

        kRow:RegisterForClicks("LeftButtonUp", "RightButtonUp")
        local origOnClick = kRow:GetScript("OnClick")
        kRow:SetScript("OnClick", function(self, button)
            if button == "RightButton" and self.record then
                ShowPlayerContextMenu(self.record)
            elseif origOnClick then
                origOnClick(self, button)
            end
        end)

        kRow:SetScript("OnEnter", function(self)
            local name = self.record and self.record.name
            if not name then return end
            local note = PJ:GetPlayerNote(name)
            if not note then return end
            CancelTooltipTimer()
            local s = self
            tooltipTimer = C_Timer.NewTimer(0.5, function()
                GameTooltip:SetOwner(s, "ANCHOR_BOTTOM")
                GameTooltip:AddLine(name, 1, 0.82, 0)
                GameTooltip:AddLine(note, 1, 1, 1, true)
                GameTooltip:Show()
            end)
        end)
        kRow:SetScript("OnLeave", function()
            CancelTooltipTimer()
            GameTooltip:Hide()
        end)
    end

    -- Note buttons on Kill List rows
    for _, kRow in ipairs(sl4.rows) do
        local noteBtn = CreateFrame("Button", nil, kRow)
        noteBtn:SetSize(14, 14)
        noteBtn:SetPoint("RIGHT", kRow, "RIGHT", -4, 0)
        local noteIcon = noteBtn:CreateTexture(nil, "ARTWORK")
        noteIcon:SetAllPoints()
        noteIcon:SetTexture("Interface\\Buttons\\UI-GuildButton-PublicNote-Up")
        noteBtn.icon = noteIcon
        kRow.noteBtn = noteBtn

        noteBtn:SetScript("OnClick", function(self)
            local name = kRow.record and kRow.record.name
            if name and PJ.UI.OpenNotePanel then PJ.UI.OpenNotePanel(name) end
        end)
        noteBtn:SetScript("OnEnter", function(self)
            CancelTooltipTimer()
            local s = self
            tooltipTimer = C_Timer.NewTimer(0.5, function()
                GameTooltip:SetOwner(s, "ANCHOR_LEFT")
                local name = kRow.record and kRow.record.name
                local note = name and PJ:GetPlayerNote(name)
                if note then
                    GameTooltip:AddLine("Edit note", 1, 0.82, 0)
                    GameTooltip:AddLine(note, 1, 1, 1, true)
                else
                    GameTooltip:AddLine("Add note", 0.7, 0.7, 0.7)
                end
                GameTooltip:Show()
            end)
        end)
        noteBtn:SetScript("OnLeave", function()
            CancelTooltipTimer()
            GameTooltip:Hide()
        end)
    end

    -- Kill List sort comparators (same fields as World PvP)
    sl4.sortFns[1] = function(a, b)
        return (a.name or ""):lower() < (b.name or ""):lower() and -1 or
               (a.name or ""):lower() > (b.name or ""):lower() and 1 or 0
    end
    sl4.sortFns[3] = function(a, b)
        return (a.class or ""):lower() < (b.class or ""):lower() and -1 or
               (a.class or ""):lower() > (b.class or ""):lower() and 1 or 0
    end
    sl4.sortFns[4] = function(a, b)
        local ta = (a.wins or 0) + (a.losses or 0) + (a.escapes or 0)
        local tb = (b.wins or 0) + (b.losses or 0) + (b.escapes or 0)
        return ta < tb and -1 or ta > tb and 1 or 0
    end
    sl4.sortFns[5] = function(a, b)
        return (a.lastZone or ""):lower() < (b.lastZone or ""):lower() and -1 or
               (a.lastZone or ""):lower() > (b.lastZone or ""):lower() and 1 or 0
    end
    sl4.sortFns[6] = function(a, b)
        return (a.lastTime or 0) < (b.lastTime or 0) and -1 or
               (a.lastTime or 0) > (b.lastTime or 0) and 1 or 0
    end
    sl4.filterFn = function(rec, q)
        return (rec.name  and rec.name:lower():find(q, 1, true))
            or (rec.class and rec.class:lower():find(q, 1, true))
            or (rec.lastZone and rec.lastZone:lower():find(q, 1, true))
    end

    PJ:SelectTab(1)
    f:Hide()

    -- Keep docked panels re-anchored when main window is dragged
    f:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        local sf = PvPJournalSettings
        if sf and sf:IsShown() then
            sf:ClearAllPoints()
            sf:SetPoint("TOPLEFT", self, "TOPRIGHT", -1, 0)
        end
        local dp = PvPJournalDetail
        if dp and dp:IsShown() then
            dp:ClearAllPoints()
            dp:SetPoint("TOPLEFT", self, "TOPRIGHT", -1, 0)
        end
        local pp = PvPJournalProfiles
        if pp and pp:IsShown() then
            pp:ClearAllPoints()
            pp:SetPoint("TOPLEFT", self, "TOPRIGHT", -1, 0)
        end
    end)
end

------------------------------------------------------------------------
-- Tab selection + refresh
------------------------------------------------------------------------

function PJ:SelectTab(idx)
    -- Clicking World PvP tab while player detail is open = Back
    if idx == 1 and playerDetail and playerDetail:IsShown() then
        playerDetail:Hide()
        mainPlayerList.header:Show()
        mainPlayerList.rowArea:Show()
        self:RefreshCurrentTab()
        return
    end

    activeTab = idx

    -- Reset sort and filter state before refreshing the new tab
    local sl = scrollLists[idx]
    if sl then
        sl.sortCol    = nil
        sl.sortAsc    = true
        sl.filterText = ""
        sl:UpdateHeaderArrows()
    end
    if searchBox then
        searchBox:SetText("")
        searchBox:ClearFocus()
    end

    -- Hide player detail if switching away from World PvP
    if playerDetail and playerDetail:IsShown() and idx ~= 1 then
        playerDetail:Hide()
        if mainPlayerList then
            mainPlayerList.header:Show()
            mainPlayerList.rowArea:Show()
        end
    end

    for i, panel in ipairs(tabPanels) do
        panel:SetShown(i == idx)
        local btn = tabBtns[i]
        if i == idx then
            btn.bg:SetColorTexture(unpack(COLOR_TAB_SEL))
            btn.label:SetTextColor(0.05, 0.04, 0.01)
        else
            btn.bg:SetColorTexture(unpack(COLOR_TAB_UNSEL))
            btn.label:SetTextColor(0.85, 0.75, 0.3)
        end
    end

    self:RefreshCurrentTab()
end

function PJ:RefreshCurrentTab()
    if not mainFrame or not mainFrame:IsShown() then return end
    if not PJ.db then return end

    local sl = scrollLists[activeTab]
    if not sl then return end

    local savedOffset = sl.offset

    if activeTab == 1 then
        -- World PvP: show unique players unless detail view is open
        if not (playerDetail and playerDetail:IsShown()) then
            sl:SetSourceData(BuildPlayerList())
        end
        if statsLabel then statsLabel:SetText(WorldStats()) end
    elseif activeTab == 2 then
        sl:SetSourceData(PJ.db.arenas)
        if statsLabel then statsLabel:SetText(ArenaStats()) end
    elseif activeTab == 3 then
        sl:SetSourceData(PJ.db.battlegrounds)
        if statsLabel then statsLabel:SetText(BGStats()) end
    elseif activeTab == 4 then
        sl:SetSourceData(BuildKOSList())
        if statsLabel then statsLabel:SetText(KOSStats()) end
    end

    -- Restore scroll position so flag clicks / live updates don't jump to top.
    -- Clamp to valid range in case the list shrank since the offset was saved.
    local maxOff = math.max(0, #sl.data - #sl.rows)
    sl.offset = math.min(savedOffset, maxOff)
    sl:Refresh()
end

------------------------------------------------------------------------
-- Profiles Panel (docked side panel)
------------------------------------------------------------------------

local profilesPanel

function PJ:BuildProfilesPanel()
    if profilesPanel then return end

    local PANEL_W = 240
    local ROW_H = 48

    local f = CreateFrame("Frame", "PvPJournalProfiles", UIParent, "BackdropTemplate")
    f:SetSize(PANEL_W, 260)
    f:SetPoint("CENTER")
    f:SetFrameStrata("MEDIUM")
    f:SetMovable(false)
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
    titleFS:SetText("|cffFFD700Profiles|r")
    local closeBtn = CreateFrame("Button", nil, f, "UIPanelCloseButton")
    closeBtn:SetPoint("TOPRIGHT", f, "TOPRIGHT", 2, 2)
    closeBtn:SetScript("OnClick", function() f:Hide() end)

    -- Scroll frame
    local scrollFrame = CreateFrame("ScrollFrame", nil, f, "UIPanelScrollFrameTemplate")
    scrollFrame:SetPoint("TOPLEFT",     tbar, "BOTTOMLEFT",  4, -4)
    scrollFrame:SetPoint("BOTTOMRIGHT", f,    "BOTTOMRIGHT", -26, 6)

    local content = CreateFrame("Frame", nil, scrollFrame)
    content:SetWidth(PANEL_W - 30)
    content:SetHeight(1)
    scrollFrame:SetScrollChild(content)
    f.content = content

    -- Confirmation dialog (reusable overlay)
    local confirmOverlay = CreateFrame("Frame", nil, f)
    confirmOverlay:SetAllPoints(f)
    confirmOverlay:SetFrameLevel(f:GetFrameLevel() + 20)
    confirmOverlay:EnableMouse(true)
    confirmOverlay:Hide()

    local confirmBg = confirmOverlay:CreateTexture(nil, "BACKGROUND")
    confirmBg:SetAllPoints()
    confirmBg:SetColorTexture(0.02, 0.02, 0.04, 0.92)

    local confirmText = confirmOverlay:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    confirmText:SetPoint("CENTER", confirmOverlay, "CENTER", 0, 20)
    confirmText:SetWidth(PANEL_W - 40)
    confirmText:SetJustifyH("CENTER")
    confirmOverlay.text = confirmText

    local confirmYes = CreateFrame("Button", nil, confirmOverlay, "UIPanelButtonTemplate")
    confirmYes:SetSize(90, 24)
    confirmYes:SetPoint("CENTER", confirmOverlay, "CENTER", -52, -20)
    confirmYes:SetText("Confirm")
    confirmOverlay.yesBtn = confirmYes

    local confirmNo = CreateFrame("Button", nil, confirmOverlay, "UIPanelButtonTemplate")
    confirmNo:SetSize(90, 24)
    confirmNo:SetPoint("CENTER", confirmOverlay, "CENTER", 52, -20)
    confirmNo:SetText("Cancel")
    confirmNo:SetScript("OnClick", function() confirmOverlay:Hide() end)

    f.confirmOverlay = confirmOverlay

    local function ShowConfirm(text, onConfirm)
        confirmText:SetText(text)
        confirmYes:SetScript("OnClick", function()
            confirmOverlay:Hide()
            onConfirm()
        end)
        confirmOverlay:Show()
    end

    -- Refresh profile list
    function f:RefreshList()
        for _, child in pairs({self.content:GetChildren()}) do
            child:Hide()
            child:SetParent(nil)
        end

        local profiles = PJ:GetProfileList()
        local myKey = PJ:GetCharacterKey()
        local y = -4

        for _, info in ipairs(profiles) do
            local isCurrent = (info.key == myKey)

            local row = CreateFrame("Frame", nil, self.content, "BackdropTemplate")
            row:SetHeight(ROW_H)
            row:SetPoint("TOPLEFT", self.content, "TOPLEFT", 0, y)
            row:SetPoint("RIGHT", self.content, "RIGHT", 0, 0)
            row:SetBackdrop({
                bgFile   = "Interface\\Tooltips\\UI-Tooltip-Background",
                edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
                tile = true, tileSize = 16, edgeSize = 10,
                insets = { left = 2, right = 2, top = 2, bottom = 2 },
            })
            if isCurrent then
                row:SetBackdropColor(0.12, 0.14, 0.08, 0.9)
                row:SetBackdropBorderColor(0.5, 0.5, 0.1, 0.8)
            else
                row:SetBackdropColor(0.1, 0.1, 0.14, 0.8)
                row:SetBackdropBorderColor(0.4, 0.35, 0.1, 0.6)
            end

            -- Name
            local nameFS = row:CreateFontString(nil, "OVERLAY", "GameFontNormal")
            nameFS:SetPoint("TOPLEFT", row, "TOPLEFT", 8, -6)
            if isCurrent then
                nameFS:SetText("|cff44FF44" .. info.key .. "|r  |cffAAAAAA(active)|r")
            else
                nameFS:SetText("|cffFFD700" .. info.key .. "|r")
            end

            -- Stats line
            local statsFS = row:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
            statsFS:SetPoint("TOPLEFT", nameFS, "BOTTOMLEFT", 0, -2)
            statsFS:SetTextColor(0.55, 0.55, 0.55)
            statsFS:SetText(info.encounters .. " enc, " .. info.arenas .. " arenas, " .. info.bgs .. " BGs")

            -- Buttons for non-current profiles
            if not isCurrent then
                local sourceKey = info.key

                -- Copy button
                local copyBtn = CreateFrame("Button", nil, row, "UIPanelButtonTemplate")
                copyBtn:SetSize(48, 18)
                copyBtn:SetPoint("BOTTOMRIGHT", row, "BOTTOMRIGHT", -54, 4)
                copyBtn:SetText("Copy")
                copyBtn:SetScript("OnClick", function()
                    ShowConfirm(
                        "Copy all data from\n|cffFFD700" .. sourceKey .. "|r\nto your active profile?\n\nThis will overwrite your current data.",
                        function()
                            PJ:CopyProfile(sourceKey, myKey)
                            PJ:LoadProfile(myKey)
                            PJ:RefreshCurrentTab()
                            PJ:Print("Copied profile from |cffFFD700" .. sourceKey .. "|r")
                            self:RefreshList()
                        end
                    )
                end)

                -- Delete button
                local delBtn = CreateFrame("Button", nil, row, "UIPanelButtonTemplate")
                delBtn:SetSize(48, 18)
                delBtn:SetPoint("BOTTOMRIGHT", row, "BOTTOMRIGHT", -4, 4)
                delBtn:SetText("Delete")
                delBtn:SetScript("OnClick", function()
                    ShowConfirm(
                        "Delete profile\n|cffFFD700" .. sourceKey .. "|r?\n\n|cffFF4444This cannot be undone.|r",
                        function()
                            PJ:DeleteProfile(sourceKey)
                            PJ:Print("Deleted profile: |cffFFD700" .. sourceKey .. "|r")
                            self:RefreshList()
                        end
                    )
                end)
            end

            y = y - (ROW_H + 2)
        end

        if #profiles == 0 then
            local noneFS = self.content:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
            noneFS:SetPoint("TOPLEFT", self.content, "TOPLEFT", 8, -8)
            noneFS:SetTextColor(0.45, 0.45, 0.45)
            noneFS:SetText("No profiles found.")
            y = y - 24
        end

        self.content:SetHeight(math.abs(y) + 8)
    end

    f:SetScript("OnShow", function(self)
        self:RefreshList()
        -- Dock to right side of main window, match its height
        if PJ.ui then
            self:ClearAllPoints()
            self:SetHeight(PJ.ui:GetHeight())
            self:SetPoint("TOPLEFT", PJ.ui, "TOPRIGHT", -1, 0)
        end
    end)

    f:Hide()
    profilesPanel = f
end

function PJ:ToggleProfilesPanel()
    if not profilesPanel then self:BuildProfilesPanel() end
    if profilesPanel:IsShown() then
        profilesPanel:Hide()
    else
        -- Hide other docked panels
        PJ.UI.HideDetailPopup()
        local sf = PvPJournalSettings
        if sf then sf:Hide() end
        local np = PvPJournalNotePanel
        if np then np:Hide() end
        profilesPanel:Show()
    end
end

------------------------------------------------------------------------
-- ToggleUI + InitUI
------------------------------------------------------------------------

function PJ:ToggleUI()
    if not mainFrame then self:BuildUI() end
    if mainFrame:IsShown() then
        mainFrame:Hide()
        PJ.UI.HideDetailPopup()
        local sf = PvPJournalSettings
        if sf then sf:Hide() end
        local np = PvPJournalNotePanel
        if np then np:Hide() end
        local pp = PvPJournalProfiles
        if pp then pp:Hide() end
    else
        mainFrame:Show()
        self:RefreshCurrentTab()
        if self.db then self.db.minimized = false end
    end
end

function PJ:InitUI()
    self:BuildUI()
end
