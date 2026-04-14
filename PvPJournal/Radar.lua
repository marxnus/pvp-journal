-- PvP Journal - Radar.lua
-- Enemy scanner: detects nearby hostile players via combat log (all events, not just yours)
-- Also contains the compact Radar bar UI

local PJ = PvPJournal

------------------------------------------------------------------------
-- Scanner state
------------------------------------------------------------------------

local RADAR_EXPIRY_DEFAULT = 45  -- fallback if setting unavailable
local FLASH_DURATION = 1.5 -- seconds for the flag detection flash animation

local nearbyEnemies  = {}  -- [name] = { name, class, guid, lastSeen, isKnown, level, ... }
local pendingFlashes = {}  -- [name] = {r,g,b} — set by RadarSeen, consumed by RadarRefreshBar
local activeFlashes  = {}  -- [name] = {endTime} — drives per-frame fade in radarBar OnUpdate

-- Stealth spell names to detect (English client)
local STEALTH_SPELLS = {
    ["Stealth"]    = true,  -- Rogue
    ["Prowl"]      = true,  -- Druid
    ["Shadowmeld"] = true,  -- Night Elf racial
}

-- Zone → estimated level range { min, max } for level guessing
-- TBC Anniversary zones (Azeroth + Outland)
local ZONE_LEVELS = {
    -- Eastern Kingdoms
    ["Elwynn Forest"]          = { 1, 10 },
    ["Tirisfal Glades"]        = { 1, 10 },
    ["Dun Morogh"]             = { 1, 10 },
    ["Westfall"]               = { 10, 20 },
    ["Loch Modan"]             = { 10, 20 },
    ["Silverpine Forest"]      = { 10, 20 },
    ["Redridge Mountains"]     = { 15, 25 },
    ["Duskwood"]               = { 18, 30 },
    ["Hillsbrad Foothills"]    = { 20, 30 },
    ["Wetlands"]               = { 20, 30 },
    ["Alterac Mountains"]      = { 30, 40 },
    ["Arathi Highlands"]       = { 30, 40 },
    ["Stranglethorn Vale"]     = { 30, 45 },
    ["Hinterlands"]            = { 40, 50 },
    ["Searing Gorge"]          = { 43, 50 },
    ["Blasted Lands"]          = { 45, 55 },
    ["Burning Steppes"]        = { 50, 58 },
    ["Western Plaguelands"]    = { 51, 58 },
    ["Eastern Plaguelands"]    = { 53, 60 },
    ["Eversong Woods"]         = { 1, 10 },
    ["Ghostlands"]             = { 10, 20 },
    -- Kalimdor
    ["Teldrassil"]             = { 1, 10 },
    ["Durotar"]                = { 1, 10 },
    ["Mulgore"]                = { 1, 10 },
    ["Darkshore"]              = { 10, 20 },
    ["The Barrens"]            = { 10, 25 },
    ["Stonetalon Mountains"]   = { 15, 27 },
    ["Ashenvale"]              = { 18, 30 },
    ["Thousand Needles"]       = { 25, 35 },
    ["Desolace"]               = { 30, 40 },
    ["Dustwallow Marsh"]       = { 35, 45 },
    ["Feralas"]                = { 40, 50 },
    ["Tanaris"]                = { 40, 50 },
    ["Azshara"]                = { 45, 55 },
    ["Un'Goro Crater"]         = { 48, 55 },
    ["Felwood"]                = { 48, 55 },
    ["Winterspring"]           = { 55, 60 },
    ["Silithus"]               = { 55, 60 },
    ["Azuremyst Isle"]         = { 1, 10 },
    ["Bloodmyst Isle"]         = { 10, 20 },
    -- Outland
    ["Hellfire Peninsula"]     = { 58, 63 },
    ["Zangarmarsh"]            = { 60, 64 },
    ["Terokkar Forest"]        = { 62, 65 },
    ["Nagrand"]                = { 64, 67 },
    ["Blade's Edge Mountains"] = { 65, 68 },
    ["Netherstorm"]            = { 67, 70 },
    ["Shadowmoon Valley"]      = { 67, 70 },
    ["Isle of Quel'Danas"]     = { 70, 70 },
    -- BG zones (anyone in a BG is at least the min level)
    ["Warsong Gulch"]          = { 10, 70 },
    ["Arathi Basin"]           = { 20, 70 },
    ["Alterac Valley"]         = { 51, 70 },
    ["Eye of the Storm"]       = { 61, 70 },
}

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

local MAJOR_CITIES = {
    ["Shattrath City"] = true,
    ["Orgrimmar"]      = true,
    ["Stormwind City"] = true,
    ["Ironforge"]      = true,
    ["Undercity"]      = true,
    ["Thunder Bluff"]  = true,
    ["Darnassus"]      = true,
    ["The Exodar"]     = true,
    ["Silvermoon City"]= true,
}

local cachedZoneText = ""
local cachedPvPType = nil

local function UpdateCachedZoneInfo()
    cachedZoneText = GetRealZoneText() or ""
    cachedPvPType = GetZonePVPInfo and GetZonePVPInfo() or nil
end

local function IsInMajorCity()
    return MAJOR_CITIES[cachedZoneText] == true
end

local function IsInSanctuary()
    return cachedPvPType == "sanctuary"
end

-- All unit tokens we can query for class
local SCAN_UNITS = {
    "target", "mouseover", "focus",
    "party1", "party2", "party3", "party4",
    "party1target", "party2target", "party3target", "party4target",
}
-- Add nameplate units (TBC supports up to 10)
for i = 1, 10 do SCAN_UNITS[#SCAN_UNITS + 1] = "nameplate" .. i end

local MAX_LEVEL = 70  -- TBC cap

-- Estimate level from current zone when no better data is available.
-- Returns level, isExact (always false for estimates)
local function EstimateLevelFromZone()
    local zone = GetRealZoneText()
    if not zone then return nil, false end
    local range = ZONE_LEVELS[zone]
    if not range then return nil, false end
    -- Use the upper end of the range as the estimate (players tend to be at
    -- or near the top of a zone's range, especially in PvP)
    return range[2], false
end

local function TryGetLevelFromUnits(name, guid)
    for _, unit in ipairs(SCAN_UNITS) do
        if UnitExists(unit) then
            local uGUID = UnitGUID(unit)
            local uName = UnitName(unit)
            if (guid and uGUID == guid) or (uName == name) then
                local lvl = UnitLevel(unit)
                if lvl and lvl > 0 then return lvl, true end  -- lvl, isExact
            end
        end
    end
    return nil, false
end

local function TryGetClassFromUnits(name, guid)
    for _, unit in ipairs(SCAN_UNITS) do
        if UnitExists(unit) then
            local uGUID = UnitGUID(unit)
            local uName = UnitName(unit)
            if (guid and uGUID == guid) or (uName == name) then
                local _, classEN = UnitClass(unit)
                if classEN then return classEN end
            end
        end
    end
    return nil
end

-- Infer minimum level from a spell ID observed in combat log.
-- Updates the entry's level if the spell's requirement is higher than current known level.
-- Returns true if level was updated.
local function InferLevelFromSpell(entry, spellId)
    if not spellId then return false end
    -- Flying mount aura = guaranteed level 70
    if PJ.FlyingMountSpells and PJ.FlyingMountSpells[spellId] then
        entry.level = MAX_LEVEL
        entry.levelExact = true
        return true
    end
    -- Already have an exact level — no inference needed
    if entry.levelExact then return false end
    local minLevel = PJ.SpellLevelData and PJ.SpellLevelData[spellId]
    if not minLevel then return false end
    if minLevel == MAX_LEVEL then
        entry.level = MAX_LEVEL
        entry.levelExact = true
        return true
    end
    if not entry.level or minLevel > entry.level then
        entry.level = minLevel
        return true
    end
    return false
end

local CONFIRM_GRACE = 4  -- seconds to keep confirmed after nameplate disappears

-- Check if a player is confirmed nearby (has a visible unit token — nameplate, target, etc.)
local function IsConfirmedNearby(name, guid)
    -- Check nameplates
    for i = 1, 40 do
        local unit = "nameplate" .. i
        if UnitExists(unit) and UnitIsPlayer(unit) and UnitIsEnemy("player", unit) then
            local uName = UnitName(unit)
            if uName and ((uName:match("^([^%-]+)")) or uName) == name then
                return true
            end
        end
    end
    -- Check target/mouseover/focus/party targets
    for _, unit in ipairs(SCAN_UNITS) do
        if UnitExists(unit) then
            local uName = UnitName(unit)
            if uName == name then return true end
        end
    end
    return false
end

-- Scan all known nearby enemies and try to fill missing class/level data
local function TryFillMissingData()
    local updated = false
    local now = PJ:Now()

    for name, entry in pairs(nearbyEnemies) do
        if not entry.class then
            local c
            if entry.guid then
                local _, engClass = GetPlayerInfoByGUID(entry.guid)
                c = engClass
            end
            c = c or TryGetClassFromUnits(name, entry.guid)
            if c then
                entry.class = c
                if PJ.db then
                    local key = PJ:GetPlayerKey(name)
                    if not PJ.db.playerIndex[key] then
                        PJ.db.playerIndex[key] = { encounters = 0, wins = 0, losses = 0, escapes = 0, name = name }
                    end
                    PJ.db.playerIndex[key].class = c
                end
                updated = true
            end
        end
        -- Try to fill level from live unit tokens (exact)
        if not entry.levelExact then
            local lvl, exact = TryGetLevelFromUnits(name, entry.guid)
            if lvl then
                entry.level = lvl
                entry.levelExact = exact
                updated = true
            end
        end
        -- Update proximity confirmation: nameplate visible OR on target/mouseover/focus
        if IsConfirmedNearby(name, entry.guid) then
            if not entry.confirmed then updated = true end
            entry.confirmed = true
            entry.confirmedUntil = nil
        end
        -- Grace period expiry
        if entry.confirmed and entry.confirmedUntil and now > entry.confirmedUntil then
            entry.confirmed = false
            entry.confirmedUntil = nil
            updated = true
        end
    end
    if updated then PJ:RadarRefreshBar() end
end

-- Adds a hostile mouseover target to radar so macrotext can be set before combat.
local function TryRadarMouseover()
    local unit = "mouseover"
    if not UnitExists(unit) then return end
    if not UnitIsPlayer(unit) then return end
    if not UnitIsEnemy("player", unit) then return end
    local name = UnitName(unit)
    local guid = UnitGUID(unit)
    if not name or not guid then return end
    local clean = (name:match("^([^%-]+)")) or name
    PJ:RadarSeen(clean, guid)
    if nearbyEnemies[clean] then
        nearbyEnemies[clean].confirmed = true
    end
end

------------------------------------------------------------------------
-- Event frame
------------------------------------------------------------------------

local radarEventFrame = CreateFrame("Frame")
radarEventFrame:RegisterEvent("COMBAT_LOG_EVENT_UNFILTERED")
radarEventFrame:RegisterEvent("ZONE_CHANGED_NEW_AREA")
radarEventFrame:RegisterEvent("PLAYER_ENTERING_WORLD")
radarEventFrame:RegisterEvent("PLAYER_TARGET_CHANGED")
radarEventFrame:RegisterEvent("UPDATE_MOUSEOVER_UNIT")
radarEventFrame:RegisterEvent("PLAYER_REGEN_ENABLED")
radarEventFrame:RegisterEvent("NAME_PLATE_UNIT_ADDED")
radarEventFrame:RegisterEvent("NAME_PLATE_UNIT_REMOVED")

local timeSinceExpiry = 0
radarEventFrame:SetScript("OnUpdate", function(self, elapsed)
    timeSinceExpiry = timeSinceExpiry + elapsed
    if timeSinceExpiry < 2 then return end
    timeSinceExpiry = 0
    PJ:RadarExpire()
    TryFillMissingData()
end)

radarEventFrame:SetScript("OnEvent", function(self, event, ...)
    if event == "COMBAT_LOG_EVENT_UNFILTERED" then
        PJ:RadarOnCombatLog()
    elseif event == "ZONE_CHANGED_NEW_AREA" or event == "PLAYER_ENTERING_WORLD" then
        UpdateCachedZoneInfo()
        PJ:RadarClear()
    elseif event == "PLAYER_TARGET_CHANGED" then
        TryFillMissingData()
    elseif event == "UPDATE_MOUSEOVER_UNIT" then
        TryFillMissingData()
        TryRadarMouseover()
    elseif event == "PLAYER_REGEN_ENABLED" then
        PJ:RadarApplyAttributes()
        PJ:RadarRefreshBar()
    elseif event == "NAME_PLATE_UNIT_ADDED" then
        local unit = ...
        if unit then PJ:RadarScanNameplate(unit, true) end
    elseif event == "NAME_PLATE_UNIT_REMOVED" then
        local unit = ...
        if unit then PJ:RadarScanNameplate(unit, false) end
    end
end)

------------------------------------------------------------------------
-- Scanner logic
------------------------------------------------------------------------

function PJ:IsRadarEnabled()
    if not self.db then return false end
    if not self:GetSetting("radar", "enabled") then return false end
    if IsInMajorCity() and not self:GetSetting("radar", "showInCities") then return false end
    if IsInSanctuary() and not self:GetSetting("radar", "showInSanctuary") then return false end
    return true
end

function PJ:RadarOnCombatLog()
    if not self:IsRadarEnabled() then return end

    -- Unpack directly — no table creation (hot path)
    local _, subevent, _, sourceGUID, sourceName, sourceFlags, _,
          destGUID, destName, destFlags, _, spellId, spellName = CombatLogGetCurrentEventInfo()

    local playerGUID = PJ.cachedPlayerGUID or UnitGUID("player")

    -- Stealth detection: SPELL_AURA_APPLIED with a stealth-type spell on a hostile player
    if subevent == "SPELL_AURA_APPLIED" and destGUID ~= playerGUID
    and self:IsPlayerType(destFlags) and self:IsHostile(destFlags) then
        local clean = destName and (destName:match("^([^%-]+)")) or destName
        if clean then
            if spellName and STEALTH_SPELLS[spellName] then
                self:OnStealthDetected(clean, destGUID, spellName)
            end
            -- Flying mount aura = level 70 guaranteed
            if spellId and PJ.FlyingMountSpells and PJ.FlyingMountSpells[spellId] then
                self:RadarSeen(clean, destGUID, spellId)
            end
        end
    end

    -- Source is a hostile player — pass spellId for level inference
    if self:IsPlayerType(sourceFlags) and self:IsHostile(sourceFlags)
    and sourceName and sourceGUID ~= playerGUID then
        local clean = (sourceName:match("^([^%-]+)")) or sourceName
        self:RadarSeen(clean, sourceGUID, spellId)
    end

    if self:IsPlayerType(destFlags) and self:IsHostile(destFlags)
    and destName and destGUID ~= playerGUID then
        local clean = (destName:match("^([^%-]+)")) or destName
        self:RadarSeen(clean, destGUID)
    end
end

function PJ:RadarSeen(name, guid, spellId)
    if not self:IsRadarEnabled() then return end
    local now = self:Now()

    if nearbyEnemies[name] then
        nearbyEnemies[name].lastSeen = now
        if guid then nearbyEnemies[name].guid = guid end
        -- Seeing them in combat means they broke stealth
        if nearbyEnemies[name].stealthed then
            nearbyEnemies[name].stealthed = false
        end
        local refreshNeeded = false
        if not nearbyEnemies[name].class then
            local c
            if guid then
                local _, engClass = GetPlayerInfoByGUID(guid)
                c = engClass
            end
            c = c or TryGetClassFromUnits(name, guid)
            if c then
                nearbyEnemies[name].class = c
                refreshNeeded = true
            end
        end
        if not nearbyEnemies[name].levelExact then
            local lvl, exact = TryGetLevelFromUnits(name, guid)
            if lvl then
                nearbyEnemies[name].level = lvl
                nearbyEnemies[name].levelExact = exact
                refreshNeeded = true
            end
        end
        -- Spell-based level inference (only if not already exact)
        if spellId and InferLevelFromSpell(nearbyEnemies[name], spellId) then
            refreshNeeded = true
        end
        if refreshNeeded then self:RadarRefreshBar() end
        return
    end

    -- New detection
    local key     = self:GetPlayerKey(name)
    local hist    = self.db and self.db.playerIndex[key]
    local isKnown = hist ~= nil

    if self:GetSetting("radar", "showKnownOnly") and not isKnown then return end

    -- Class priority: playerIndex → GetPlayerInfoByGUID → worldPvP records → live unit scan
    local class = hist and hist.class
    if not class and guid then
        local _, engClass = GetPlayerInfoByGUID(guid)
        class = engClass
    end
    if not class and self.db then
        for _, enc in ipairs(self.db.worldPvP) do
            if enc.name == name and enc.class then
                class = enc.class
                -- Backfill playerIndex so future lookups are instant
                if hist then hist.class = class end
                break
            end
        end
    end
    class = class or TryGetClassFromUnits(name, guid)

    -- Level detection: live unit scan → spell inference → historical data → zone estimate
    local level, levelExact = TryGetLevelFromUnits(name, guid)
    if not level and spellId then
        local minLevel = PJ.SpellLevelData and PJ.SpellLevelData[spellId]
        if minLevel then
            level = minLevel
            levelExact = (minLevel == MAX_LEVEL)
        end
        -- Flying mount = guaranteed 70
        if PJ.FlyingMountSpells and PJ.FlyingMountSpells[spellId] then
            level = MAX_LEVEL
            levelExact = true
        end
    end
    if not level and self.db then
        -- Check most recent encounter for historical level
        for _, enc in ipairs(self.db.worldPvP) do
            if enc.name == name and enc.level and enc.level > 0 then
                level = enc.level
                levelExact = (level == MAX_LEVEL)  -- only exact if they were max level
                break
            end
        end
    end
    if not level then
        level, levelExact = EstimateLevelFromZone()
    end

    -- K/D from playerIndex
    local wins, losses = 0, 0
    if hist then
        wins   = hist.wins or 0
        losses = hist.losses or 0
    end

    nearbyEnemies[name] = {
        name       = name,
        guid       = guid,
        lastSeen   = now,
        class      = class,
        isKnown    = isKnown,
        level      = level,
        levelExact = levelExact,
        wins       = wins,
        losses     = losses,
        confirmed  = IsConfirmedNearby(name, guid),
    }

    -- KOS alert: banner + chat when a KOS enemy is first detected
    local flag = self.db and self.db.playerFlags and self.db.playerFlags[self:GetPlayerKey(name)]
    if flag == "kos" then
        local alertHist = hist or { encounters = 0, wins = 0, losses = 0, escapes = 0, class = class }
        self:ShowRecognitionAlert(name, alertHist)
    end

    -- Sound priority: KOS > Known > New
    if flag == "kos" and self:GetSetting("radar", "soundOnKos") then
        self:RadarPlaySound("kos")
    elseif isKnown and self:GetSetting("radar", "soundOnKnown") then
        self:RadarPlaySound("known")
    elseif not isKnown and self:GetSetting("radar", "soundOnNew") then
        self:RadarPlaySound("new")
    end

    -- Queue a flash if this enemy has a player flag (reuse flag from above)
    if flag and PJ.FLAG_COLORS[flag] then
        pendingFlashes[name] = PJ.FLAG_COLORS[flag]
    end

    self:RadarRefreshBar()
end

function PJ:RadarExpire()
    local now     = self:Now()
    local expiry  = self:GetSetting("radar", "expiryTime") or RADAR_EXPIRY_DEFAULT
    local changed = false
    for name, entry in pairs(nearbyEnemies) do
        if (now - entry.lastSeen) > expiry then
            nearbyEnemies[name] = nil
            changed = true
        end
    end
    if changed then self:RadarRefreshBar() end
end

local lastStealthAlert = {}  -- [name] = timestamp (cooldown to avoid spam)
local STEALTH_ALERT_COOLDOWN = 10  -- seconds between alerts for the same player

function PJ:RadarClear()
    wipe(nearbyEnemies)
    wipe(lastStealthAlert)
    self:RadarRefreshBar()
end

------------------------------------------------------------------------
-- Stealth detection
------------------------------------------------------------------------

function PJ:OnStealthDetected(name, guid, spellName)
    -- Cooldown per player to avoid spam
    local now = self:Now()
    if lastStealthAlert[name] and (now - lastStealthAlert[name]) < STEALTH_ALERT_COOLDOWN then
        return
    end
    lastStealthAlert[name] = now

    -- Make sure they're on the radar (RadarSeen handles dedup)
    self:RadarSeen(name, guid)

    -- Mark as stealthed in nearbyEnemies
    if nearbyEnemies[name] then
        nearbyEnemies[name].stealthed = true
        self:RadarRefreshBar()
    end

    -- Sound alert (uses stealth sound setting, respects mute)
    if self:GetSetting("radar", "stealthAlert") then
        self:RadarPlaySound("stealth")
    end

    -- Chat alert
    if self:GetSetting("radar", "stealthAlert") then
        local classStr = nearbyEnemies[name] and nearbyEnemies[name].class
        local label = classStr and self:ClassColorStr(classStr, name) or name
        self:Print("|cffFF4444[Stealth]|r " .. label .. " used |cffAAAAAA" .. spellName .. "|r nearby!")
    end
end

function PJ:RadarGetNearby()
    local list = {}
    local now  = self:Now()
    for _, e in pairs(nearbyEnemies) do
        e.age = now - e.lastSeen
        table.insert(list, e)
    end
    table.sort(list, function(a, b) return a.lastSeen > b.lastSeen end)
    return list
end

-- Called by Tracker whenever it successfully resolves a unit's class
function PJ:RadarUpdateClass(name, class)
    if not class then return end
    local entry = nearbyEnemies[name]
    if entry and not entry.class then
        entry.class = class
        self:RadarRefreshBar()
    end
    -- Always persist to playerIndex so future radar detections see it
    if self.db then
        local key = self:GetPlayerKey(name)
        if not self.db.playerIndex[key] then
            self.db.playerIndex[key] = { encounters = 0, wins = 0, losses = 0, escapes = 0, name = name }
        end
        if not self.db.playerIndex[key].class then
            self.db.playerIndex[key].class = class
        end
    end
end

function PJ:RadarPlaySound(soundType)
    if self:GetSetting("radar", "muted") then return end
    local snd, channel
    if soundType == "stealth" then
        snd     = self:GetSetting("radar", "soundStealthFile")
        channel = self:GetSetting("radar", "soundStealthChannel")
    elseif soundType == "kos" then
        snd     = self:GetSetting("radar", "soundKosFile")
        channel = self:GetSetting("radar", "soundKosChannel")
    elseif soundType == "known" then
        snd     = self:GetSetting("radar", "soundKnownFile")
        channel = self:GetSetting("radar", "soundKnownChannel")
    else
        snd     = self:GetSetting("radar", "soundNewFile")
        channel = self:GetSetting("radar", "soundNewChannel")
    end
    if not snd or snd == "none" then return end
    channel = channel or "Master"
    if type(snd) == "number" then
        PlaySound(snd, channel)
    else
        PlaySoundFile(snd, channel)
    end
end

------------------------------------------------------------------------
-- Radar bar UI
------------------------------------------------------------------------

local BAR_W        = 220
local BAR_HDR_H    = 28
local BAR_ROW_H    = 22
local MAX_BAR_ROWS = 8

local FADE_START = 20
local function GetRowAlpha(age)
    if age <= FADE_START then return 1.0 end
    local expiry = PJ:GetSetting("radar", "expiryTime") or RADAR_EXPIRY_DEFAULT
    local t = (age - FADE_START) / (expiry - FADE_START)
    return math.max(0.3, 1.0 - (0.7 * t))
end

local radarBar
local radarBarRows = {}

local radarTooltipTimer
local function CancelRadarTooltipTimer()
    if radarTooltipTimer then radarTooltipTimer:Cancel(); radarTooltipTimer = nil end
end

local function BuildRadarBar()
    if radarBar then return end

    local f = CreateFrame("Frame", "PvPJournalRadarBar", UIParent, "BackdropTemplate")
    f:SetWidth(BAR_W)
    f:SetHeight(BAR_HDR_H + 2)  -- explicit initial height; grows downward only as rows are added
    f:SetPoint("TOPRIGHT", UIParent, "TOPRIGHT", -240, -160)
    f:SetFrameStrata("MEDIUM")
    f:SetMovable(true)
    f:EnableMouse(true)   -- prevents clicks falling through to the world
    f:SetClampedToScreen(true)
    -- NOTE: drag is on the header only — putting it on the main frame would
    -- intercept LeftButton clicks before child SecureActionButtons can fire.
    f:SetBackdrop({
        bgFile   = "Interface\\Tooltips\\UI-Tooltip-Background",
        edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
        tile = true, tileSize = 16, edgeSize = 10,
        insets = { left = 2, right = 2, top = 2, bottom = 2 },
    })
    f:SetBackdropColor(0.05, 0.05, 0.08, 0.92)
    f:SetBackdropBorderColor(0.6, 0.5, 0.1, 1)

    -- Header — also the drag handle for the whole bar
    local hdr = CreateFrame("Frame", nil, f)
    hdr:SetHeight(BAR_HDR_H)
    hdr:SetPoint("TOPLEFT",  f, "TOPLEFT",  1, -1)
    hdr:SetPoint("TOPRIGHT", f, "TOPRIGHT", -1, -1)
    hdr:EnableMouse(true)
    hdr:RegisterForDrag("LeftButton")
    hdr:SetScript("OnDragStart", function() f:StartMoving() end)
    hdr:SetScript("OnDragStop",  function()
        f:StopMovingOrSizing()
        -- After StopMovingOrSizing WoW re-anchors the frame to CENTER of UIParent,
        -- which causes SetHeight to grow the frame up AND down. Re-anchor to TOPLEFT
        -- at the current screen position so the bar always grows downward only.
        local x = f:GetLeft()
        local y = f:GetTop()
        f:ClearAllPoints()
        f:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", x, y)
    end)
    local hBg = hdr:CreateTexture(nil, "BACKGROUND")
    hBg:SetAllPoints()
    hBg:SetColorTexture(0.07, 0.06, 0.02, 1)

    -- Book icon far left — opens main journal
    local openBtn = CreateFrame("Button", nil, hdr)
    openBtn:SetSize(20, 20)
    openBtn:SetPoint("LEFT", hdr, "LEFT", 6, 0)
    local openIcon = openBtn:CreateTexture(nil, "ARTWORK")
    openIcon:SetAllPoints()
    openIcon:SetTexture("Interface\\Icons\\Inv_misc_book_01")
    openIcon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    local openHl = openBtn:CreateTexture(nil, "HIGHLIGHT")
    openHl:SetAllPoints()
    openHl:SetTexture("Interface\\Icons\\Inv_misc_book_01")
    openHl:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    openHl:SetVertexColor(1, 1, 1, 0.4)
    openBtn:SetHighlightTexture(openHl)
    openBtn:SetScript("OnClick", function()
        PJ:ToggleUI()
    end)

    -- "PvP Journal" title label — right of book
    local titleFS = hdr:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    titleFS:SetPoint("LEFT", openBtn, "RIGHT", 4, 0)
    titleFS:SetText("|cffFFD700PvP Journal|r")

    -- Close button — hides the radar bar
    local closeBtn = CreateFrame("Button", nil, hdr, "UIPanelCloseButton")
    closeBtn:SetSize(26, 26)
    closeBtn:SetPoint("RIGHT", hdr, "RIGHT", 4, 0)
    closeBtn:SetScript("OnClick", function() f:Hide() end)

    -- Mute button — left of close button
    local muteBtn = CreateFrame("Button", nil, hdr)
    muteBtn:SetSize(22, 22)
    muteBtn:SetPoint("RIGHT", closeBtn, "LEFT", 2, 0)
    local muteIcon = muteBtn:CreateTexture(nil, "ARTWORK")
    muteIcon:SetSize(14, 14)
    muteIcon:SetPoint("CENTER")
    muteIcon:SetTexture("Interface\\Common\\VoiceChat-Speaker")
    f.muteIcon = muteIcon
    muteBtn:SetScript("OnClick", function()
        local cur = PJ:GetSetting("radar", "muted")
        PJ.globalDB.settings.radar.muted = not cur
        local muted = PJ.globalDB.settings.radar.muted
        muteIcon:SetVertexColor(muted and 0.5 or 1, muted and 0.5 or 1, muted and 0.5 or 1)
        PJ:RefreshSettingsPanel()
    end)
    muteBtn:SetScript("OnEnter", function(self)
        CancelRadarTooltipTimer()
        local s = self
        radarTooltipTimer = C_Timer.NewTimer(0.5, function()
            GameTooltip:SetOwner(s, "ANCHOR_BOTTOM")
            local muted = PJ:GetSetting("radar", "muted")
            GameTooltip:AddLine(muted and "Sounds |cffFF4444Muted|r" or "Sounds |cff44FF44On|r")
            GameTooltip:AddLine("Click to toggle", 0.7, 0.7, 0.7)
            GameTooltip:Show()
        end)
    end)
    muteBtn:SetScript("OnLeave", function() CancelRadarTooltipTimer(); GameTooltip:Hide() end)
    -- Set initial color
    local initMuted = PJ:GetSetting("radar", "muted")
    muteIcon:SetVertexColor(initMuted and 0.5 or 1, initMuted and 0.5 or 1, initMuted and 0.5 or 1)

    -- Toggle button — right of title, enables/disables radar scanning
    local toggleBtn = CreateFrame("Button", nil, hdr)
    toggleBtn:SetSize(30, 16)
    toggleBtn:SetPoint("LEFT", titleFS, "RIGHT", 4, 0)
    local toggleLabel = toggleBtn:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    toggleLabel:SetPoint("CENTER", toggleBtn, "CENTER", 0, 0)
    f.toggleLabel = toggleLabel

    -- Enemy count — centred between toggle and mute
    local countFS = hdr:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    countFS:SetPoint("LEFT", toggleBtn, "RIGHT", 0, 0)
    countFS:SetPoint("RIGHT", muteBtn, "LEFT", 0, 0)
    countFS:SetJustifyH("CENTER")
    countFS:SetTextColor(0.9, 0.9, 0.9)
    f.countFS = countFS

    -- Set initial label
    if PJ:GetSetting("radar", "enabled") then
        toggleLabel:SetText("|cff44FF44ON|r")
    else
        toggleLabel:SetText("|cffFF4444OFF|r")
    end

    toggleBtn:SetScript("OnClick", function()
        local cur = PJ:GetSetting("radar", "enabled")
        local newState = not cur
        PJ.globalDB.settings.radar.enabled = newState
        if newState then
            toggleLabel:SetText("|cff44FF44ON|r")
        else
            toggleLabel:SetText("|cffFF4444OFF|r")
            wipe(nearbyEnemies)
            wipe(lastStealthAlert)
        end
        PJ:RadarRefreshBar()
        PJ:RefreshSettingsPanel()
    end)
    toggleBtn:SetScript("OnEnter", function(self)
        CancelRadarTooltipTimer()
        local s = self
        radarTooltipTimer = C_Timer.NewTimer(0.5, function()
            GameTooltip:SetOwner(s, "ANCHOR_BOTTOM")
            if PJ:GetSetting("radar", "enabled") then
                GameTooltip:AddLine("Radar is |cff44FF44ON|r")
                GameTooltip:AddLine("Click to toggle off", 0.7, 0.7, 0.7)
            else
                GameTooltip:AddLine("Radar is |cffFF4444OFF|r")
                GameTooltip:AddLine("Click to toggle on", 0.7, 0.7, 0.7)
            end
            GameTooltip:Show()
        end)
    end)
    toggleBtn:SetScript("OnLeave", function() CancelRadarTooltipTimer(); GameTooltip:Hide() end)

    -- Row area — clipped so invisible rows don't bleed outside the bar
    local rowArea = CreateFrame("Frame", nil, f)
    rowArea:SetPoint("TOPLEFT",  hdr, "BOTTOMLEFT",  0, 0)
    rowArea:SetPoint("TOPRIGHT", hdr, "BOTTOMRIGHT", 0, 0)
    rowArea:SetHeight(0)  -- explicit initial height; set by RadarRefreshBar as rows appear
    rowArea:SetClipsChildren(true)
    f.rowArea = rowArea

    -- Row pool — SecureActionButtonTemplate so /target works in and out of combat.
    -- TargetByName does not exist in TBC Anniversary (removed in patch 2.0.1).
    -- IMPORTANT: never call Show()/Hide() on these frames from non-secure code
    -- during combat — use SetAlpha/EnableMouse instead to avoid taint.
    for i = 1, MAX_BAR_ROWS do
        -- PvPJournalRadarRowTemplate (PvPJournal.xml) inherits SecureActionButtonTemplate
        -- and defines PreClick in XML (secure context) so macrotext can be set at click time
        -- even during combat lockdown. RegisterForClicks + type1 + macrotext set by OnLoad.
        local row = CreateFrame("Button", "PvPJournalRadarRow" .. i, rowArea, "PvPJournalRadarRowTemplate")
        row:SetHeight(BAR_ROW_H)
        row:SetPoint("TOPLEFT",  rowArea, "TOPLEFT",  0, -(i-1) * BAR_ROW_H)
        row:SetPoint("TOPRIGHT", rowArea, "TOPRIGHT", 0, -(i-1) * BAR_ROW_H)

        local rowBg = row:CreateTexture(nil, "BACKGROUND")
        rowBg:SetAllPoints()
        rowBg:SetColorTexture(
            i % 2 == 0 and 0.08 or 0.05,
            i % 2 == 0 and 0.08 or 0.05,
            i % 2 == 0 and 0.10 or 0.08,
            0.6)

        local hl = row:CreateTexture(nil, "HIGHLIGHT")
        hl:SetAllPoints()
        hl:SetColorTexture(0.35, 0.28, 0.05, 0.5)
        row:SetHighlightTexture(hl)

        local icon = row:CreateTexture(nil, "ARTWORK")
        icon:SetSize(16, 16)
        icon:SetPoint("LEFT", row, "LEFT", 6, 0)
        row.icon = icon

        local nameFS = row:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        nameFS:SetPoint("LEFT",  icon, "RIGHT",  4, 0)
        nameFS:SetPoint("RIGHT", row,  "RIGHT", -24, 0)  -- -24 leaves room for state icon
        nameFS:SetJustifyH("LEFT")
        row.nameFS = nameFS

        -- State icon: shows flag (KOS/Friendly/DNA) when the player has one set
        local stateIcon = row:CreateTexture(nil, "OVERLAY")
        stateIcon:SetSize(12, 12)
        stateIcon:SetPoint("RIGHT", row, "RIGHT", -4, 0)
        stateIcon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
        stateIcon:SetAlpha(0)  -- hidden by default (avoid Show/Hide on secure row children)
        row.stateIcon = stateIcon

        -- Left border strip: colored 2px line indicating flag state
        local leftBorder = row:CreateTexture(nil, "OVERLAY")
        leftBorder:SetWidth(2)
        leftBorder:SetPoint("TOPLEFT",    row, "TOPLEFT",    0, 0)
        leftBorder:SetPoint("BOTTOMLEFT", row, "BOTTOMLEFT", 0, 0)
        leftBorder:SetAlpha(0)
        row.radarLeftBorder = leftBorder

        -- Flash tint: brief colored overlay that fades in when a flagged enemy is detected
        local flashTint = row:CreateTexture(nil, "BACKGROUND")
        flashTint:SetAllPoints()
        flashTint:SetAlpha(0)
        row.flashTint = flashTint

        -- Right-click is handled by <OnMouseUp> in the XML template (trusted, not tainted).
        -- SetScript("OnClick") from Lua taints SecureActionButtonTemplate and breaks PreClick.

        -- Start invisible; enableMouse set by XML template (always true)
        row:SetAlpha(0)
        radarBarRows[i] = row
    end

    -- Flash animation + right-click detection. Runs every frame while the bar is shown.
    -- Right-click: XML OnClick (restricted env, no PJ access) increments "rightclick" attribute.
    -- We poll it here from non-secure Lua and open the context menu on change.
    local rclickSeen = {}
    f:SetScript("OnUpdate", function(self, elapsed)
        local now = GetTime()
        for i, row in ipairs(radarBarRows) do
            -- Flash animation
            local name = row.enemyName
            if name and activeFlashes[name] then
                local flash = activeFlashes[name]
                if now >= flash.endTime then
                    activeFlashes[name] = nil
                    row.flashTint:SetAlpha(0)
                else
                    local t = (flash.endTime - now) / FLASH_DURATION  -- 1→0 over duration
                    row.flashTint:SetAlpha(0.60 * t)
                end
            end

            -- Right-click detection via attribute counter
            local count = row:GetAttribute("rightclick") or 0
            if count ~= (rclickSeen[i] or 0) then
                rclickSeen[i] = count
                if row.enemyName then
                    PJ.UI.ShowPlayerContextMenu({ name = row.enemyName })
                end
            end
        end
    end)

    f:Hide()
    radarBar = f
end

-- Set the target-name attribute on each secure row button.
-- Must be called outside combat (InCombatLockdown check guards it).
-- The XML PreClick handler reads target-name and sets macrotext at click time,
-- which allows targeting to work even during combat for enemies seen before combat.
-- Called on: bar show, zone change leaving combat, PLAYER_REGEN_ENABLED.
function PJ:RadarApplyAttributes()
    if InCombatLockdown() then return end
    if not radarBar then return end
    local enemies = self:RadarGetNearby()
    for i, row in ipairs(radarBarRows) do
        local e = enemies[i]
        row:SetAttribute("target-name", e and e.name or "")
    end
end

-- Called when a nameplate appears (NAME_PLATE_UNIT_ADDED).
-- Adds hostile players to radar so macrotext can be set before combat starts.
function PJ:RadarScanNameplate(unit, appeared)
    -- NAME_PLATE_UNIT_REMOVED fires while the unit token is still valid
    if not UnitExists(unit) then return end
    if not UnitIsPlayer(unit) then return end
    if not UnitIsEnemy("player", unit) then return end
    local name = UnitName(unit)
    if not name then return end
    local guid = UnitGUID(unit)
    local clean = (name:match("^([^%-]+)")) or name
    if appeared then
        self:RadarSeen(clean, guid)
        if nearbyEnemies[clean] then
            nearbyEnemies[clean].confirmed = true
            nearbyEnemies[clean].confirmedUntil = nil
        end
    else
        -- Grace period: keep confirmed for a few seconds after nameplate disappears
        if nearbyEnemies[clean] and nearbyEnemies[clean].confirmed then
            nearbyEnemies[clean].confirmedUntil = self:Now() + CONFIRM_GRACE
        end
    end
    self:RadarRefreshBar()
end

-- Returns nearby enemy count and a list of name(class) strings for debug output
function PJ:RadarDebugInfo()
    local count = 0
    local names = {}
    for name, entry in pairs(nearbyEnemies) do
        count = count + 1
        local age = self:Now() - (entry.lastSeen or 0)
        table.insert(names, string.format("|cffFFFFFF%s|r (%s) %ds ago",
            name, entry.class or "?", age))
    end
    return count, names
end

function PJ:ShowRadarBar()
    BuildRadarBar()
    radarBar:Show()
    self:RadarApplyAttributes()
    self:RadarRefreshBar()
    if self.db then self.db.minimized = true end
end

function PJ:HideRadarBar()
    if radarBar then radarBar:Hide() end
    if self.db then self.db.minimized = false end
end

function PJ:ToggleRadarBar()
    BuildRadarBar()
    if radarBar:IsShown() then
        self:HideRadarBar()
    else
        self:ShowRadarBar()
    end
end

function PJ:IsRadarBarShown()
    return radarBar and radarBar:IsShown()
end

function PJ:RadarRefreshBar()
    if not radarBar or not radarBar:IsShown() then return end

    local enabled = self:GetSetting("radar", "enabled")
    local enemies = enabled and self:RadarGetNearby() or {}
    local count   = #enemies

    radarBar.countFS:SetText(enabled and count > 0 and ("|cffFF6644" .. count .. "|r") or "0")

    if enabled then
        radarBar.toggleLabel:SetText("|cff44FF44ON|r")
    else
        radarBar.toggleLabel:SetText("|cffFF4444OFF|r")
    end

    for i, row in ipairs(radarBarRows) do
        local e = enemies[i]
        if e and enabled then
            row.enemyName = e.name
            local alpha = GetRowAlpha(e.age or 0)
            if not e.confirmed then alpha = alpha * 0.8 end
            row:SetAlpha(alpha)

            local coords = CLASS_TCOORDS[e.class]
            if coords then
                row.icon:SetTexture(CLASS_ICON_FILE)
                row.icon:SetTexCoord(unpack(coords))
            else
                row.icon:SetTexture("Interface\\Icons\\INV_Misc_QuestionMark")
                row.icon:SetTexCoord(0, 1, 0, 1)
            end

            -- Build display string: Name Lv (K-D)
            local nameStr = e.class and PJ:ClassColorStr(e.class, e.name) or e.name

            -- Stealth indicator
            if e.stealthed then
                nameStr = "|cff9966CC[S]|r " .. nameStr
            end

            -- Level display
            if e.level then
                if e.levelExact or e.level == MAX_LEVEL then
                    nameStr = nameStr .. " |cffAAAAAA" .. e.level .. "|r"
                else
                    nameStr = nameStr .. " |cffAAAAAA" .. e.level .. "+|r"
                end
            end

            -- K/D for known enemies
            if e.isKnown and (e.wins or 0) + (e.losses or 0) > 0 then
                nameStr = nameStr .. " |cff888888(" .. (e.wins or 0) .. "-" .. (e.losses or 0) .. ")|r"
            elseif e.isKnown then
                nameStr = nameStr .. " |cffFFD700*|r"
            end

            row.nameFS:SetText(nameStr)

            -- State icon + left border for flagged players
            local key  = PJ:GetPlayerKey(e.name)
            local flag = PJ.db and PJ.db.playerFlags and PJ.db.playerFlags[key]
            local rowAlpha = GetRowAlpha(e.age or 0)
            if flag and PJ.FLAG_COLORS[flag] and PJ.FLAG_ICONS[flag] then
                local fc = PJ.FLAG_COLORS[flag]
                row.stateIcon:SetTexture(PJ.FLAG_ICONS[flag])
                row.stateIcon:SetAlpha(0.65)  -- visible but not full alpha
                row.radarLeftBorder:SetColorTexture(fc[1], fc[2], fc[3], 0.9)
                row.radarLeftBorder:SetAlpha(rowAlpha)
            else
                row.stateIcon:SetAlpha(0)  -- no icon for unflagged enemies in radar
                row.radarLeftBorder:SetAlpha(0)
            end

            -- Consume any pending flash for this enemy
            if pendingFlashes[e.name] then
                local fc = pendingFlashes[e.name]
                pendingFlashes[e.name] = nil
                activeFlashes[e.name] = { endTime = GetTime() + FLASH_DURATION }
                row.flashTint:SetColorTexture(fc[1], fc[2], fc[3], 0.60)
            end
        else
            row.enemyName = nil
            row:SetAlpha(0)
            row.stateIcon:SetAlpha(0)
            row.radarLeftBorder:SetAlpha(0)
        end
    end

    local visibleRows = enabled and math.min(count, MAX_BAR_ROWS) or 0

    -- Re-pin to TOPLEFT before every resize so the bar always grows downward.
    -- WoW can silently change a frame's effective anchor (e.g. after StopMovingOrSizing,
    -- or when the frame is first laid out on a fresh install with no SavedVariables),
    -- causing SetHeight to grow both up and down from the frame's center instead.
    -- Pinning to TOPLEFT at the current screen position before each resize prevents this.
    local left = radarBar:GetLeft()
    local top  = radarBar:GetTop()
    if left and top then
        radarBar:ClearAllPoints()
        radarBar:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", left, top)
    end

    radarBar.rowArea:SetHeight(visibleRows * BAR_ROW_H)
    radarBar:SetHeight(BAR_HDR_H + 2 + visibleRows * BAR_ROW_H)

    self:RadarApplyAttributes()
end
