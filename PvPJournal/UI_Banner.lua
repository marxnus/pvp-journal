-- PvPJournal — UI_Banner.lua
-- Recognition notification banner shown when re-engaging a known enemy.
-- Split from UI.lua in v0.4.0. Part of the three-file UI layer.
--
-- Load order (TOC): UI_Main → UI_Detail → UI_Banner (this)
--
-- This file owns:
--   GetNotifFrame()               — lazy-creates the banner frame with fade-out timer
--   PJ:ShowNotification(name, hist) — populates and shows the banner
--
-- Called from Tracker.lua: PJ:ShowNotification(name, hist)
--
-- READS FROM PJ.UI (set by UI_Main.lua):
--   PJ.UI.ApplyBackdrop
--   PJ.UI.SetClassIcon

local PJ = PvPJournal

-- Aliases for shared helpers defined in UI_Main.lua
local ApplyBackdrop = PJ.UI.ApplyBackdrop
local SetClassIcon  = PJ.UI.SetClassIcon

------------------------------------------------------------------------
-- Recognition notification banner
------------------------------------------------------------------------

local notifFrame

local function GetNotifFrame()
    if notifFrame then return notifFrame end

    local f = CreateFrame("Frame", "PvPJournalNotif", UIParent, "BackdropTemplate")
    f:SetSize(290, 50)
    f:SetPoint("TOP", UIParent, "TOP", 0, -120)
    f:SetFrameStrata("TOOLTIP")
    ApplyBackdrop(f, 0.05, 0.04, 0.01, 0.95, 0.75, 0.55, 0.04, 1)

    local icon = f:CreateTexture(nil, "ARTWORK")
    icon:SetSize(30, 30)
    icon:SetPoint("LEFT", f, "LEFT", 8, 0)
    f.classIcon = icon

    local top = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    top:SetPoint("TOPLEFT",  f, "TOPLEFT",  46, -8)
    top:SetPoint("TOPRIGHT", f, "TOPRIGHT", -6, -8)
    top:SetJustifyH("LEFT")
    f.topLabel = top

    local sub = f:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    sub:SetPoint("TOPLEFT",  top, "BOTTOMLEFT",  0, -2)
    sub:SetPoint("TOPRIGHT", f,   "TOPRIGHT",   -6,  0)
    sub:SetJustifyH("LEFT")
    sub:SetTextColor(0.7, 0.7, 0.7)
    f.subLabel = sub

    f.lifeTime = 6
    f.fadeAt   = 4.5
    f.timer    = 0
    f:SetScript("OnUpdate", function(self, dt)
        self.timer = self.timer + dt
        if self.timer >= self.lifeTime then self:Hide(); return end
        if self.timer > self.fadeAt then
            self:SetAlpha(1 - (self.timer - self.fadeAt) / (self.lifeTime - self.fadeAt))
        end
    end)

    f:Hide()
    notifFrame = f
    return f
end

------------------------------------------------------------------------
-- Public API — called by Tracker.lua on recognition alert
------------------------------------------------------------------------

function PJ:ShowNotification(name, hist)
    local f = GetNotifFrame()
    f.timer = 0
    f:SetAlpha(1)

    SetClassIcon(f.classIcon, hist.class)

    local nameStr = hist.class and self:ClassColorStr(hist.class, name) or name
    f.topLabel:SetText("|cffFF0000Kill on Sight:|r " .. nameStr)
    f.subLabel:SetText(string.format(
        "W: %d   L: %d   F: %d  —  %d encounter%s",
        hist.wins or 0, hist.losses or 0, hist.escapes or 0,
        hist.encounters, hist.encounters == 1 and "" or "s"))

    f:Show()
end
