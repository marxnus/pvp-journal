-- PvP Journal - Minimap.lua
-- Minimap button: uses LibDBIcon if available, otherwise falls back to a custom button.

local PJ = PvPJournal

local ICON          = "Interface\\Icons\\Inv_misc_book_01"
local BORDER        = "Interface\\Minimap\\MiniMap-TrackingBorder"
local RADIUS        = 80
local DEFAULT_ANGLE = 225

local btn

------------------------------------------------------------------------
-- Fallback: custom draggable button (used when LibDBIcon is not loaded)
------------------------------------------------------------------------

local function GetAngle()
    return PJ.globalDB.minimapAngle or DEFAULT_ANGLE
end

local function UpdatePosition()
    local rad = math.rad(GetAngle())
    btn:ClearAllPoints()
    btn:SetPoint("CENTER", Minimap, "CENTER",
        math.cos(rad) * RADIUS,
        math.sin(rad) * RADIUS)
end

local function CreateCustomButton()
    btn = CreateFrame("Button", "PvPJournalMinimapBtn", UIParent)
    btn:SetSize(31, 31)
    btn:SetFrameStrata("MEDIUM")
    btn:SetFrameLevel(8)

    local icon = btn:CreateTexture(nil, "BACKGROUND")
    icon:SetSize(20, 20)
    icon:SetPoint("CENTER", 0, 1)
    icon:SetTexture(ICON)
    icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)

    local border = btn:CreateTexture(nil, "OVERLAY")
    border:SetSize(53, 53)
    border:SetPoint("CENTER", 0, 0)
    border:SetTexture(BORDER)

    local hl = btn:CreateTexture(nil, "HIGHLIGHT")
    hl:SetSize(20, 20)
    hl:SetPoint("CENTER", 0, 1)
    hl:SetTexture(ICON)
    hl:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    hl:SetVertexColor(1, 1, 1, 0.4)
    btn:SetHighlightTexture(hl)

    btn:RegisterForDrag("LeftButton")
    btn:SetScript("OnDragStart", function(self)
        self:SetScript("OnUpdate", function()
            local mx, my = Minimap:GetCenter()
            local cx, cy = GetCursorPosition()
            local scale  = UIParent:GetEffectiveScale()
            local angle  = math.deg(math.atan2((cy / scale) - my, (cx / scale) - mx))
            PJ.globalDB.minimapAngle = angle
            UpdatePosition()
        end)
    end)
    btn:SetScript("OnDragStop", function(self)
        self:SetScript("OnUpdate", nil)
    end)

    btn:RegisterForClicks("LeftButtonUp")
    btn:SetScript("OnClick", function()
        PJ:ToggleUI()
    end)

    btn:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        GameTooltip:AddLine("|cffFFD700PvP Journal|r")
        GameTooltip:AddLine("Left-click to open/close", 0.8, 0.8, 0.8)
        GameTooltip:AddLine("Drag to reposition", 0.6, 0.6, 0.6)
        GameTooltip:Show()
    end)
    btn:SetScript("OnLeave", function()
        GameTooltip:Hide()
    end)

    UpdatePosition()
end

------------------------------------------------------------------------
-- Entry point called from Core.lua after DB is ready
------------------------------------------------------------------------

function PJ:CreateMinimapButton()
    if btn then return end

    -- Prefer LibDBIcon so aggregator addons (Leatrix Plus, MBB, etc.) recognise us
    local LibDBIcon = LibStub and LibStub("LibDBIcon-1.0", true)
    local LDB       = LibStub and LibStub("LibDataBroker-1.1", true)

    if LibDBIcon and LDB then
        local dataobj = LDB:NewDataObject("PvPJournal", {
            type  = "launcher",
            icon  = ICON,
            OnClick = function(_, button)
                if button == "LeftButton" then
                    PJ:ToggleUI()
                end
            end,
            OnTooltipShow = function(tt)
                tt:AddLine("|cffFFD700PvP Journal|r")
                tt:AddLine("Left-click to open/close", 0.8, 0.8, 0.8)
                tt:AddLine("Drag to reposition", 0.6, 0.6, 0.6)
            end,
        })
        -- PJ.globalDB.minimap stores LibDBIcon's position/hide state
        LibDBIcon:Register("PvPJournal", dataobj, PJ.globalDB.minimap)
        btn = LibDBIcon:GetMinimapButton("PvPJournal")
        return
    end

    -- LibDBIcon not available — use our own button
    CreateCustomButton()
end
