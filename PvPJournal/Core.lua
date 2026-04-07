-- PvP Journal - Core.lua
-- Namespace, DB initialization, utility functions, profile management

PvPJournal = {}
local PJ = PvPJournal

PJ.VERSION    = "1.0.0"
PJ.ADDON_NAME = "PvPJournal"

-- Combat log object flags (with safe fallback values)
local TYPE_PLAYER   = COMBATLOG_OBJECT_TYPE_PLAYER   or 0x00000400
local REACT_HOSTILE = COMBATLOG_OBJECT_REACTION_HOSTILE or 0x00000040

PJ.TYPE_PLAYER   = TYPE_PLAYER
PJ.REACT_HOSTILE = REACT_HOSTILE

-- Per-profile defaults (each character gets their own copy)
-- Settings are global (PvPJournalDB.settings), NOT per-profile.
local profileDefaults = {
    worldPvP      = {},  -- list of encounter records (newest first)
    arenas        = {},  -- list of arena session records (newest first)
    battlegrounds = {},  -- list of BG session records (newest first)
    playerIndex   = {},  -- [name-realm] = { encounters, wins, losses, escapes }
    playerFlags   = {},  -- [name-realm] = "kos"|"friendly"|"dna"
    notes         = {},  -- [name-realm] = "string" (free-text player notes)
    minimized     = false, -- true when user minimized to bar; restored on next load
}

-- Global defaults (shared across all characters)
local globalDefaults = {
    minimap  = {},  -- LibDBIcon position/visibility state
    settings = {},  -- global settings (deep-merged with settingsDefaults)
    profiles = {},  -- [charName-realmName] = profile data
}

-- Settings defaults (deep-merged separately so upgrades add new keys)
local settingsDefaults = {
    worldPvP = {
        enabled       = true,
        alertChat     = true,
        alertBanner   = true,
        escapeTimeout = 60,
    },
    arenas = {
        enabled = true,
    },
    battlegrounds = {
        enabled = true,
    },
    radar = {
        enabled         = true,
        showInCities    = false,
        showInSanctuary = false,
        soundOnNew      = true,
        soundNewFile    = "Interface\\AddOns\\PvPJournal\\media\\boop.wav",
        soundNewChannel = "Master",
        soundOnKnown    = true,
        soundKnownFile  = 12867,   -- Alarm Clock
        soundKnownChannel = "Master",
        soundOnKos      = true,
        soundKosFile    = 8959,    -- Raid Warning
        soundKosChannel = "Master",
        showKnownOnly   = false,
        expiryTime      = 45,
        stealthAlert    = true,
        soundStealthFile = "Interface\\AddOns\\PvPJournal\\media\\Stealth.wav",
        soundStealthChannel = "Master",
        muted           = false,
    },
    general = {
        minimapShow = true,
    },
}

function PJ:GetSetting(category, key)
    local cats = self.globalDB and self.globalDB.settings and self.globalDB.settings[category]
    if cats and cats[key] ~= nil then return cats[key] end
    local defs = settingsDefaults[category]
    return defs and defs[key]
end

-- Audio channels for sound playback
PJ.SOUND_CHANNELS = { "Master", "SFX", "Music", "Ambience" }

-- DB limits
PJ.MAX_WORLD_ENTRIES = 500
PJ.MAX_ARENA_ENTRIES = 200
PJ.MAX_BG_ENTRIES    = 200

-- Sound options available for selection
-- Sound options: "file" can be a path string (PlaySoundFile) or a number (PlaySound soundKitID).
-- PlaySoundFile works for addon-bundled files and some game paths.
-- PlaySound with soundKitIDs is more reliable for built-in game sounds on the modern engine.
PJ.SOUND_OPTIONS = {
    { name = "Boop (bundled)",  file = "Interface\\AddOns\\PvPJournal\\media\\boop.wav" },
    { name = "Alarm Clock",     file = 12867 },
    { name = "Ready Check",     file = 8960  },
    { name = "Raid Warning",    file = 8959  },
    { name = "Map Ping",        file = 3175  },
    { name = "PvP Warning",     file = 8174  },
    { name = "Bell Toll (A)",   file = 6674  },
    { name = "Bell Toll (H)",   file = 6675  },
    { name = "Battleground",    file = 8454  },
    { name = "Fishing Reel",    file = 3407  },
    { name = "Orc",             file = 6199  },
    { name = "Stealth",         file = "Interface\\AddOns\\PvPJournal\\media\\Stealth.wav" },
    { name = "Coins",           file = 891   },
    { name = "Wolf Howl",       file = 1018  },
    { name = "None",            file = "none" },
}

------------------------------------------------------------------------
-- Deep copy utility (for profile copying)
------------------------------------------------------------------------

local function DeepCopy(src)
    if type(src) ~= "table" then return src end
    local copy = {}
    for k, v in pairs(src) do
        copy[k] = DeepCopy(v)
    end
    return copy
end

------------------------------------------------------------------------
-- Utility
------------------------------------------------------------------------

function PJ:Print(msg)
    DEFAULT_CHAT_FRAME:AddMessage("|cffFFD700[PvP Journal]|r " .. tostring(msg))
end

function PJ:IsPlayerType(flags)
    return bit.band(flags, TYPE_PLAYER) == TYPE_PLAYER
end

function PJ:IsHostile(flags)
    return bit.band(flags, REACT_HOSTILE) == REACT_HOSTILE
end

function PJ:Now()
    return time()
end

function PJ:FormatDate(ts)
    return date("%m/%d/%y %H:%M", ts)
end

function PJ:FormatDuration(secs)
    if not secs or secs < 0 then return "?" end
    local m = math.floor(secs / 60)
    local s = secs % 60
    if m > 0 then
        return string.format("%dm%ds", m, s)
    else
        return string.format("%ds", s)
    end
end

function PJ:GetPlayerKey(name)
    return (name or "Unknown") .. "-" .. (GetRealmName() or "Unknown")
end

function PJ:GetClassColor(class)
    local c = RAID_CLASS_COLORS and class and RAID_CLASS_COLORS[class]
    if c then return c.r, c.g, c.b end
    return 0.8, 0.8, 0.8
end

function PJ:ClassColorStr(class, text)
    local r, g, b = self:GetClassColor(class)
    return string.format("|cff%02x%02x%02x%s|r", r * 255, g * 255, b * 255, text)
end

-- Outcome display strings and colors
PJ.OUTCOME_LABEL = { kill = "KILL", death = "DEATH", escape = "FLED", other = "OTHER" }
PJ.OUTCOME_COLOR = {
    kill   = { r = 0.2,  g = 0.9,  b = 0.2  },
    death  = { r = 0.9,  g = 0.2,  b = 0.2  },
    escape = { r = 0.9,  g = 0.85, b = 0.1  },
    other  = { r = 0.6,  g = 0.6,  b = 0.6  },
}

------------------------------------------------------------------------
-- Player flags
------------------------------------------------------------------------
-- FLAG_COLORS and FLAG_ICONS are defined here (Core.lua loads first) so both
-- UI_Main.lua and Radar.lua can reference them without cross-file dependencies.
--
PJ.FLAG_COLORS = {
    kos      = { 0.90, 0.15, 0.15 },  -- red
    friendly = { 0.15, 0.90, 0.25 },  -- green
    dna      = { 0.95, 0.82, 0.00 },  -- yellow
}

PJ.FLAG_ICONS = {
    kos      = "Interface\\AddOns\\PvPJournal\\media\\flag_kos.tga",
    friendly = "Interface\\AddOns\\PvPJournal\\media\\flag_friendly.tga",
    dna      = "Interface\\AddOns\\PvPJournal\\media\\flag_dna.tga",
}

-- Returns "kos", "friendly", "dna", or nil
function PJ:GetPlayerFlag(name)
    if not self.db or not self.db.playerFlags then return nil end
    return self.db.playerFlags[self:GetPlayerKey(name)]
end

-- Sets or clears a player flag. Pass nil to clear.
function PJ:SetPlayerFlag(name, flag)
    if not self.db then return end
    self.db.playerFlags[self:GetPlayerKey(name)] = flag
end

------------------------------------------------------------------------
-- Player notes
------------------------------------------------------------------------

-- Returns the note string for a player, or nil if none set.
function PJ:GetPlayerNote(name)
    if not self.db or not self.db.notes then return nil end
    local note = self.db.notes[self:GetPlayerKey(name)]
    return (note and note ~= "") and note or nil
end

-- Saves a note for a player. Pass nil or "" to clear.
function PJ:SetPlayerNote(name, text)
    if not self.db then return end
    self.db.notes[self:GetPlayerKey(name)] = (text and text ~= "") and text or nil
end

------------------------------------------------------------------------
-- Profile Management
------------------------------------------------------------------------

function PJ:GetCharacterKey()
    return (self.playerName or UnitName("player") or "Unknown") .. "-" .. (self.playerRealm or GetRealmName() or "Unknown")
end

-- Returns a list of { key = "Name-Realm", encounters = N, arenas = N, bgs = N }
function PJ:GetProfileList()
    local list = {}
    if not PJ.globalDB or not PJ.globalDB.profiles then return list end
    for key, profile in pairs(PJ.globalDB.profiles) do
        table.insert(list, {
            key        = key,
            encounters = profile.worldPvP and #profile.worldPvP or 0,
            arenas     = profile.arenas and #profile.arenas or 0,
            bgs        = profile.battlegrounds and #profile.battlegrounds or 0,
        })
    end
    table.sort(list, function(a, b) return a.key < b.key end)
    return list
end

-- Creates a new empty profile with defaults
function PJ:CreateProfile(key)
    if not PJ.globalDB then return end
    PJ.globalDB.profiles[key] = DeepCopy(profileDefaults)
end

-- Deep-copies encounter data from sourceKey to destKey (overwrites dest).
-- Settings are global and not affected by profile copy.
function PJ:CopyProfile(sourceKey, destKey)
    if not PJ.globalDB or not PJ.globalDB.profiles[sourceKey] then return false end
    local source = PJ.globalDB.profiles[sourceKey]
    local dest = PJ.globalDB.profiles[destKey] or DeepCopy(profileDefaults)
    for k, _ in pairs(profileDefaults) do
        if source[k] ~= nil then
            dest[k] = DeepCopy(source[k])
        end
    end
    PJ.globalDB.profiles[destKey] = dest
    return true
end

-- Deletes a profile (cannot delete the active one)
function PJ:DeleteProfile(key)
    if not PJ.globalDB then return false end
    if key == self:GetCharacterKey() then return false end
    PJ.globalDB.profiles[key] = nil
    return true
end

-- Loads the profile for the current character into PJ.db
function PJ:LoadProfile(key)
    if not PJ.globalDB or not PJ.globalDB.profiles[key] then return false end
    PJ.db = PJ.globalDB.profiles[key]
    -- Ensure all profile fields exist (handles upgrades)
    for k, v in pairs(profileDefaults) do
        if PJ.db[k] == nil then
            PJ.db[k] = DeepCopy(v)
        end
    end
    -- Strip legacy per-profile settings if present (migrated to global)
    PJ.db.settings = nil
    return true
end

-- Deep-merge settings defaults into global settings
function PJ:DeepMergeSettings()
    if not self.globalDB then return end
    if not self.globalDB.settings then self.globalDB.settings = {} end
    for cat, catDefs in pairs(settingsDefaults) do
        if not self.globalDB.settings[cat] then self.globalDB.settings[cat] = {} end
        for key, def in pairs(catDefs) do
            if self.globalDB.settings[cat][key] == nil then
                self.globalDB.settings[cat][key] = def
            end
        end
    end
end

------------------------------------------------------------------------
-- Addon Loading
------------------------------------------------------------------------

local loadFrame = CreateFrame("Frame")
loadFrame:RegisterEvent("ADDON_LOADED")
loadFrame:SetScript("OnEvent", function(self, event, name)
    if name ~= PJ.ADDON_NAME then return end

    -- Cache player info
    PJ.playerName   = UnitName("player")
    PJ.playerRealm  = GetRealmName()
    PJ.playerFaction = UnitFactionGroup("player")

    -- Initialize SavedVariables
    if not PvPJournalDB then
        PvPJournalDB = {}
    end

    -- Migration: detect old flat DB (pre-profile) and wrap into a profile
    if PvPJournalDB.worldPvP ~= nil or PvPJournalDB.playerIndex ~= nil then
        local charKey = PJ:GetCharacterKey()
        local profile = {}
        -- Move per-character fields into the profile
        for k, _ in pairs(profileDefaults) do
            if PvPJournalDB[k] ~= nil then
                profile[k] = PvPJournalDB[k]
                PvPJournalDB[k] = nil
            end
        end
        -- Move settings to global level (pre-profile DBs had flat settings)
        if PvPJournalDB.settings then
            PvPJournalDB.settings = PvPJournalDB.settings  -- already at global level
        end
        -- Initialize profiles table and store migrated data
        if not PvPJournalDB.profiles then
            PvPJournalDB.profiles = {}
        end
        PvPJournalDB.profiles[charKey] = profile
        PJ:Print("Migrated existing data to profile: |cff44FF44" .. charKey .. "|r")
    end

    -- Migration: move per-profile settings to global (upgrade from < 0.9.0)
    if PvPJournalDB.profiles then
        for _, profile in pairs(PvPJournalDB.profiles) do
            if profile.settings then
                -- First profile with settings wins — adopt as global settings
                if not PvPJournalDB.settings or next(PvPJournalDB.settings) == nil then
                    PvPJournalDB.settings = profile.settings
                end
                profile.settings = nil
            end
        end
    end

    -- Ensure global defaults exist
    for k, v in pairs(globalDefaults) do
        if PvPJournalDB[k] == nil then
            PvPJournalDB[k] = DeepCopy(v)
        end
    end
    PJ.globalDB = PvPJournalDB

    -- Deep-merge settings defaults (adds new keys on upgrade)
    PJ:DeepMergeSettings()

    -- Load or create profile for current character
    local charKey = PJ:GetCharacterKey()
    if PJ.globalDB.profiles[charKey] then
        PJ:LoadProfile(charKey)
    else
        PJ:CreateProfile(charKey)
        PJ:LoadProfile(charKey)
    end

    -- Slash commands
    SLASH_PVPJOURNAL1 = "/pvpj"
    SLASH_PVPJOURNAL2 = "/pvpjournal"
    SlashCmdList["PVPJOURNAL"] = function(msg)
        msg = msg and msg:lower() or ""
        if msg == "reset" then
            local key = PJ:GetCharacterKey()
            PJ:CreateProfile(key)
            PJ:LoadProfile(key)
            PJ:Print("Profile reset for |cff44FF44" .. key .. "|r.")
        elseif msg == "debug" then
            PJ:DebugDump()
        else
            PJ:ToggleUI()
        end
    end

    PJ:CreateMinimapButton()
    PJ:Print("v" .. PJ.VERSION .. " loaded. Profile: |cff44FF44" .. charKey .. "|r |cffAAAAAA/pvpj|r to open.")
    PJ:ShowRadarBar()
    self:UnregisterEvent("ADDON_LOADED")
end)
