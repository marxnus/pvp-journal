-- PvP Journal - Tracker.lua
-- Combat log parsing, encounter detection, data storage

local PJ = PvPJournal

------------------------------------------------------------------------
-- State
------------------------------------------------------------------------

local activeEncounters   = {}  -- [playerName] = encounter table (open world only)
local recentlyFinalized  = {}  -- [playerName] = finalize timestamp (for retroactive kill fix)
local currentArena       = nil
local currentBG          = nil

local zoneText    = ""
local subzoneText = ""

local ESCAPE_TIMEOUT      = 60   -- seconds of inactivity before marking as escape
local RETROACTIVE_WINDOW  = 120  -- seconds after finalize where a kill can still be applied
-- PJ.cachedPlayerGUID is set on PLAYER_ENTERING_WORLD to avoid per-event UnitGUID calls

-- Strip realm suffix from CLEU names ("Name-Realm" → "Name")
local function Clean(name)
    if not name then return nil end
    return (name:match("^([^%-]+)")) or name
end

------------------------------------------------------------------------
-- Tracker frame + events
------------------------------------------------------------------------

local frame = CreateFrame("Frame", "PvPJournalTracker")
frame:RegisterEvent("PLAYER_ENTERING_WORLD")
frame:RegisterEvent("ZONE_CHANGED_NEW_AREA")
frame:RegisterEvent("COMBAT_LOG_EVENT_UNFILTERED")
frame:RegisterEvent("PLAYER_TARGET_CHANGED")
frame:RegisterEvent("PLAYER_DEAD")
frame:RegisterEvent("UPDATE_BATTLEFIELD_STATUS")

-- Check for escape timeouts every 5 seconds
local timeSinceCheck = 0
frame:SetScript("OnUpdate", function(self, elapsed)
    timeSinceCheck = timeSinceCheck + elapsed
    if timeSinceCheck < 5 then return end
    timeSinceCheck = 0

    local now     = PJ:Now()
    local timeout = PJ:GetSetting("worldPvP", "escapeTimeout") or ESCAPE_TIMEOUT
    for name, enc in pairs(activeEncounters) do
        if (now - enc.lastActivity) > timeout then
            PJ:FinalizeWorldEncounter(name, "escape")
        end
    end
end)

frame:SetScript("OnEvent", function(self, event, ...)
    if event == "PLAYER_ENTERING_WORLD" then
        PJ:OnEnterWorld()
    elseif event == "ZONE_CHANGED_NEW_AREA" then
        PJ:UpdateZone()
    elseif event == "COMBAT_LOG_EVENT_UNFILTERED" then
        PJ:OnCombatLog()
    elseif event == "PLAYER_TARGET_CHANGED" then
        PJ:OnTargetChanged()
    elseif event == "PLAYER_DEAD" then
        PJ:OnPlayerDead()
    elseif event == "UPDATE_BATTLEFIELD_STATUS" then
        PJ:OnBattlefieldStatus()
    end
end)

------------------------------------------------------------------------
-- Zone tracking
------------------------------------------------------------------------

function PJ:UpdateZone()
    zoneText    = GetRealZoneText() or ""
    subzoneText = GetSubZoneText()  or ""
end

function PJ:OnEnterWorld()
    self:UpdateZone()

    -- Refresh cached player info
    PJ.playerName    = UnitName("player")
    PJ.playerRealm   = GetRealmName()
    PJ.playerFaction = UnitFactionGroup("player")
    PJ.cachedPlayerGUID = UnitGUID("player")

    local _, iType = IsInInstance()

    -- Finalize any dangling sessions if we changed instance type
    if iType == "none" then
        wipe(activeEncounters)
        wipe(recentlyFinalized)
        if currentArena then self:FinalizeArenaSession(nil) end
        if currentBG     then self:FinalizeBGSession(nil)   end
    elseif iType == "arena" then
        wipe(activeEncounters)
        wipe(recentlyFinalized)
        if currentBG then self:FinalizeBGSession(nil) end
        if self:GetSetting("arenas", "enabled") then self:StartArenaSession() end
    elseif iType == "pvp" then
        wipe(activeEncounters)
        wipe(recentlyFinalized)
        if currentArena then self:FinalizeArenaSession(nil) end
        if self:GetSetting("battlegrounds", "enabled") then self:StartBGSession() end
    end
end

------------------------------------------------------------------------
-- Combat log dispatch
------------------------------------------------------------------------

function PJ:OnCombatLog()
    -- Unpack directly — no table creation (this fires hundreds of times/sec in BGs)
    local timestamp, subevent, _, sourceGUID, sourceName, sourceFlags, _,
          destGUID, destName, destFlags, _, p12, p13, p14, p15, p16 = CombatLogGetCurrentEventInfo()

    local playerGUID = PJ.cachedPlayerGUID or UnitGUID("player")

    -- Handle unit death (keep as backup for edge cases)
    if subevent == "UNIT_DIED" then
        self:HandleUnitDied(destGUID, destName, destFlags, sourceGUID, playerGUID)
        return
    end

    -- Extract spell name and overkill based on event type
    -- Combat log layout after the 11 standard args:
    --   SWING_DAMAGE:          amount(12), overkill(13), ...
    --   SWING_MISSED:          missType(12)
    --   SPELL/RANGE_DAMAGE:    spellId(12), spellName(13), spellSchool(14), amount(15), overkill(16), ...
    --   SPELL_PERIODIC_DAMAGE: same as SPELL_DAMAGE
    --   SPELL_MISSED/RANGE_MISSED: spellId(12), spellName(13), spellSchool(14), missType(15)
    --   SPELL_CAST_SUCCESS:    spellId(12), spellName(13), spellSchool(14)
    --   SPELL_AURA_APPLIED:    spellId(12), spellName(13), spellSchool(14), auraType(15)
    local spellId, spellName, overkill

    if subevent == "SWING_DAMAGE" then
        overkill = p13  -- arg 13

    elseif subevent == "SPELL_DAMAGE"
        or subevent == "RANGE_DAMAGE"
        or subevent == "SPELL_PERIODIC_DAMAGE" then
        spellId   = p12  -- arg 12
        spellName = p13  -- arg 13
        overkill  = p16  -- arg 16

    elseif subevent == "SPELL_CAST_SUCCESS"
        or subevent == "SPELL_MISSED"
        or subevent == "RANGE_MISSED"
        or subevent == "SPELL_AURA_APPLIED" then
        spellId   = p12  -- arg 12
        spellName = p13  -- arg 13

    elseif subevent == "SWING_MISSED" then
        -- no spellId, no spellName, no overkill — just detect the interaction

    else
        return
    end

    -- Determine if this involves the player and a hostile player
    local enemyName, playerIsSource, enemyGUID

    if sourceGUID == playerGUID
    and self:IsPlayerType(destFlags)
    and self:IsHostile(destFlags) then
        enemyName      = Clean(destName)
        playerIsSource = true
        enemyGUID      = destGUID

    elseif destGUID == playerGUID
    and self:IsPlayerType(sourceFlags)
    and self:IsHostile(sourceFlags) then
        enemyName      = Clean(sourceName)
        playerIsSource = false
        enemyGUID      = sourceGUID

    else
        return
    end

    if not enemyName then return end

    local _, iType = IsInInstance()

    -- Overkill > 0 means WE dealt the killing blow — most reliable kill detection
    if playerIsSource and overkill and overkill > 0 then
        if iType == "none" then
            if activeEncounters[enemyName] then
                self:FinalizeWorldEncounter(enemyName, "kill")
            else
                -- Escape timeout may have fired just before — retroactive fix
                local recent = recentlyFinalized[enemyName]
                if recent and (self:Now() - recent) < RETROACTIVE_WINDOW then
                    for _, enc in ipairs(self.db.worldPvP) do
                        if enc.name == enemyName and enc.outcome ~= "kill" then
                            local key = self:GetPlayerKey(enemyName)
                            local idx = self.db.playerIndex[key]
                            if idx then
                                if enc.outcome == "escape" then
                                    idx.escapes = max(0, (idx.escapes or 1) - 1)
                                elseif enc.outcome == "death" then
                                    idx.losses = max(0, (idx.losses or 1) - 1)
                                end
                                idx.wins = (idx.wins or 0) + 1
                            end
                            enc.outcome = "kill"
                            if self.RefreshCurrentTab then self:RefreshCurrentTab() end
                            break
                        end
                    end
                end
            end
            return  -- kill handled, no need to start/update encounter
        elseif iType == "arena" and currentArena then
            currentArena.kills = (currentArena.kills or 0) + 1
        elseif iType == "pvp" and currentBG then
            currentBG.kills = (currentBG.kills or 0) + 1
        end
    end

    -- Route ongoing combat to instance-specific handlers (respect enabled settings)
    if iType == "none" and self:GetSetting("worldPvP", "enabled") then
        self:HandleWorldPvP(enemyName, playerIsSource, spellName, timestamp, enemyGUID, spellId)
    elseif iType == "arena" and self:GetSetting("arenas", "enabled") then
        self:HandleArenaEvent(enemyName, timestamp)
    elseif iType == "pvp" and self:GetSetting("battlegrounds", "enabled") then
        self:HandleBGEvent(timestamp)
    end
end

------------------------------------------------------------------------
-- Death handling
------------------------------------------------------------------------

function PJ:HandleUnitDied(destGUID, destName, destFlags, sourceGUID, playerGUID)
    local _, iType = IsInInstance()

    if destGUID == playerGUID then
        -- We died
        if iType == "none" then
            for name in pairs(activeEncounters) do
                self:FinalizeWorldEncounter(name, "death")
            end
        elseif iType == "arena" and currentArena then
            currentArena.deaths = (currentArena.deaths or 0) + 1
        elseif iType == "pvp" and currentBG then
            currentBG.deaths = (currentBG.deaths or 0) + 1
        end

    elseif self:IsPlayerType(destFlags) and self:IsHostile(destFlags) then
        -- A hostile player died
        local cleanDest = Clean(destName)
        if iType == "none" then
            if activeEncounters[cleanDest] then
                -- Normal path: encounter still active
                local outcome = (sourceGUID == playerGUID) and "kill" or "other"
                self:FinalizeWorldEncounter(cleanDest, outcome)
            end
        elseif iType == "arena" and currentArena then
            if sourceGUID == playerGUID then
                currentArena.kills = (currentArena.kills or 0) + 1
            end
        elseif iType == "pvp" and currentBG then
            if sourceGUID == playerGUID then
                currentBG.kills = (currentBG.kills or 0) + 1
            end
        end
    end
end

function PJ:OnPlayerDead()
    -- Backup catch in case UNIT_DIED in combat log is missed
    local _, iType = IsInInstance()
    if iType == "none" then
        for name in pairs(activeEncounters) do
            self:FinalizeWorldEncounter(name, "death")
        end
    end
end

------------------------------------------------------------------------
-- Open World PvP
------------------------------------------------------------------------

function PJ:HandleWorldPvP(enemyName, playerIsSource, spellName, timestamp, enemyGUID, spellId)
    enemyName = Clean(enemyName)
    if not enemyName then return end
    if not activeEncounters[enemyName] then
        -- New encounter — try GetPlayerInfoByGUID immediately (most reliable, no targeting needed)
        local class, race
        if enemyGUID then
            local _, engClass, _, engRace = GetPlayerInfoByGUID(enemyGUID)
            class = engClass or nil
            race  = engRace  or nil
        end

        local enc = {
            name         = enemyName,
            class        = class,
            race         = race,
            level        = nil,
            levelExact   = false,
            guild        = nil,
            zone         = zoneText,
            subzone      = subzoneText,
            startTime    = timestamp,
            endTime      = nil,
            lastActivity = self:Now(),
            initiator    = playerIsSource and "player" or "enemy",
            abilities    = {},
            outcome      = nil,
            myHPStart    = math.floor(UnitHealth("player") / max(UnitHealthMax("player"), 1) * 100),
            myHPEnd      = nil,
            duration     = nil,
        }
        activeEncounters[enemyName] = enc

        -- Try to get class/level/guild info if they're our current target
        self:TryGetTargetInfo(enemyName)
    else
        activeEncounters[enemyName].lastActivity = self:Now()
    end

    -- Infer level from spell if we don't have an exact level yet
    local enc = activeEncounters[enemyName]
    if spellId and not enc.levelExact then
        -- Flying mount = guaranteed max level
        if PJ.FlyingMountSpells and PJ.FlyingMountSpells[spellId] then
            enc.level = 70
            enc.levelExact = true
        else
            local minLevel = PJ.SpellLevelData and PJ.SpellLevelData[spellId]
            if minLevel then
                if minLevel == 70 then
                    enc.level = 70
                    enc.levelExact = true
                elseif not enc.level or minLevel > enc.level then
                    enc.level = minLevel
                end
            end
        end
    end

    -- Track spells used by the enemy against us
    if not playerIsSource and spellName then
        local found = false
        for _, ab in ipairs(enc.abilities) do
            if ab == spellName then found = true; break end
        end
        if not found then
            table.insert(enc.abilities, spellName)
        end
    end
end

function PJ:TryGetTargetInfo(name)
    if UnitName("target") == name
    and UnitExists("target")
    and UnitIsEnemy("player", "target") then
        local enc = activeEncounters[name]
        if enc then
            local _, classEN = UnitClass("target")
            enc.class = classEN or enc.class
            enc.race  = UnitRace("target") or enc.race
            local targetLevel = UnitLevel("target")
            if targetLevel and targetLevel > 0 then
                enc.level = targetLevel
                enc.levelExact = true
            end
            enc.guild = GetGuildInfo("target") or enc.guild
        end
    end
end

function PJ:OnTargetChanged()
    local targetName = Clean(UnitName("target"))
    if targetName and activeEncounters[targetName] then
        self:TryGetTargetInfo(targetName)
    end
end

function PJ:FinalizeWorldEncounter(name, outcome)
    local enc = activeEncounters[name]
    if not enc then return end

    enc.outcome  = outcome
    enc.endTime  = self:Now()
    enc.duration = enc.endTime - enc.startTime
    enc.myHPEnd  = math.floor(UnitHealth("player") / max(UnitHealthMax("player"), 1) * 100)

    -- Save to DB (newest first)
    table.insert(self.db.worldPvP, 1, enc)
    while #self.db.worldPvP > self.MAX_WORLD_ENTRIES do
        table.remove(self.db.worldPvP)
    end

    -- Update player index
    local key = self:GetPlayerKey(name)
    if not self.db.playerIndex[key] then
        self.db.playerIndex[key] = { encounters = 0, wins = 0, losses = 0, escapes = 0 }
    end
    local idx = self.db.playerIndex[key]
    idx.encounters = (idx.encounters or 0) + 1
    idx.name       = name
    idx.class      = enc.class or idx.class
    idx.race       = enc.race  or idx.race

    if outcome == "kill" then
        idx.wins = (idx.wins or 0) + 1
    elseif outcome == "death" then
        idx.losses = (idx.losses or 0) + 1
    else
        idx.escapes = (idx.escapes or 0) + 1
    end

    activeEncounters[name] = nil
    recentlyFinalized[name] = self:Now()

    -- Refresh UI if open
    if self.RefreshCurrentTab then self:RefreshCurrentTab() end
end

------------------------------------------------------------------------
-- Recognition alert
------------------------------------------------------------------------

function PJ:ShowRecognitionAlert(name, hist)
    local label  = hist.class and self:ClassColorStr(hist.class, name) or name
    local record = string.format("W:%d L:%d (%d total)",
        hist.wins or 0, hist.losses or 0, hist.encounters or 0)

    self:Print(string.format("|cffFF0000\"%s\" on Kill on Sight was detected!|r — %s", name, record))

    if self.ShowNotification then
        self:ShowNotification(name, hist)
    end
end

------------------------------------------------------------------------
-- Arena
------------------------------------------------------------------------

function PJ:StartArenaSession()
    if currentArena then return end
    -- Determine team size and capture partner info
    local size = 1
    local partners = {}
    for i = 1, 4 do
        if UnitExists("party" .. i) then
            size = size + 1
            local name = UnitName("party" .. i)
            local _, classEN = UnitClass("party" .. i)
            local race = UnitRace("party" .. i)
            table.insert(partners, { name = name, class = classEN, race = race })
        end
    end
    -- GetInstanceInfo() returns the actual instance name immediately on zone enter,
    -- unlike GetRealZoneText() which can lag behind PLAYER_ENTERING_WORLD
    local instanceName = GetInstanceInfo and (GetInstanceInfo()) or nil

    -- Probe rating API (may not exist on this client)
    local ratingBefore
    if GetPersonalRatedInfo then
        local bracketIndex = (size == 2 and 1) or (size == 3 and 2) or (size == 5 and 3)
        if bracketIndex then
            local rating = GetPersonalRatedInfo(bracketIndex)
            if rating and rating > 0 then ratingBefore = rating end
        end
    end

    currentArena = {
        startTime    = self:Now(),
        map          = instanceName or GetRealZoneText() or "Arena",
        teamSize     = size,
        partners     = partners,
        enemies      = {},
        kills        = 0,
        deaths       = 0,
        outcome      = nil,
        endTime      = nil,
        duration     = nil,
        ratingBefore = ratingBefore,
        ratingAfter  = nil,
        ratingChange = nil,
        killingBlows = nil,
        honorKills   = nil,
        damageDone   = nil,
        healingDone  = nil,
    }
end

function PJ:HandleArenaEvent(enemyName, timestamp)
    if not currentArena then return end

    -- Track unique enemies seen
    local found = false
    for _, e in ipairs(currentArena.enemies) do
        if e.name == enemyName then found = true; break end
    end
    if not found then
        local enemy = { name = enemyName, class = nil, race = nil }
        if UnitName("target") == enemyName and UnitExists("target") then
            local _, classEN = UnitClass("target")
            enemy.class = classEN
            enemy.race  = UnitRace("target")
        end
        table.insert(currentArena.enemies, enemy)
    end
end

function PJ:FinalizeArenaSession(outcome)
    if not currentArena then return end

    currentArena.outcome  = outcome or "unknown"
    currentArena.endTime  = self:Now()
    currentArena.duration = currentArena.endTime - currentArena.startTime

    -- Pull scoreboard data for all players
    local playerName = UnitName("player")
    local numScores = GetNumBattlefieldScores and GetNumBattlefieldScores() or 0
    for i = 1, numScores do
        -- GetBattlefieldScore returns: name, kbs, hks, deaths, honor, faction, rank, race, classLocale, classEnglish, dmg, heal, ...
        local sName, kbs, hks, deaths, _, _, _, sRace, _, sClass, dmg, heal = GetBattlefieldScore(i)
        if sName == playerName then
            currentArena.killingBlows = kbs
            currentArena.honorKills   = hks
            currentArena.deaths       = deaths
            currentArena.damageDone   = dmg
            currentArena.healingDone  = heal
        end
        for _, enemy in ipairs(currentArena.enemies) do
            if enemy.name == sName then
                enemy.class = sClass or enemy.class
                enemy.race  = sRace  or enemy.race
            end
        end
    end

    -- Probe rating API for post-match rating
    if GetPersonalRatedInfo and currentArena.teamSize then
        local size = currentArena.teamSize
        local bracketIndex = (size == 2 and 1) or (size == 3 and 2) or (size == 5 and 3)
        if bracketIndex then
            local rating = GetPersonalRatedInfo(bracketIndex)
            if rating and rating > 0 then
                currentArena.ratingAfter = rating
                if currentArena.ratingBefore then
                    currentArena.ratingChange = rating - currentArena.ratingBefore
                end
            end
        end
    end

    table.insert(self.db.arenas, 1, currentArena)
    while #self.db.arenas > self.MAX_ARENA_ENTRIES do
        table.remove(self.db.arenas)
    end

    currentArena = nil
    if self.RefreshCurrentTab then self:RefreshCurrentTab() end
end

------------------------------------------------------------------------
-- Battleground
------------------------------------------------------------------------

function PJ:StartBGSession()
    if currentBG then return end
    local instanceName = GetInstanceInfo and (GetInstanceInfo()) or nil
    currentBG = {
        startTime     = self:Now(),
        bgName        = instanceName or GetRealZoneText() or "Battleground",
        kills         = 0,
        deaths        = 0,
        outcome       = nil,
        endTime       = nil,
        duration      = nil,
        -- final stats (filled on finalize)
        killingBlows  = nil,
        honorKills    = nil,
        honorGained   = nil,
        damageDone    = nil,
        healingDone   = nil,
    }
end

function PJ:HandleBGEvent(timestamp)
    if not currentBG then return end
end

function PJ:FinalizeBGSession(outcome)
    if not currentBG then return end

    currentBG.outcome  = outcome or "unknown"
    currentBG.endTime  = self:Now()
    currentBG.duration = currentBG.endTime - currentBG.startTime

    -- Pull scoreboard data for self
    local playerName = UnitName("player")
    local numScores  = GetNumBattlefieldScores and GetNumBattlefieldScores() or 0
    for i = 1, numScores do
        -- GetBattlefieldScore returns: name, kbs, hks, deaths, honor, faction, rank, race, classLocale, classEnglish, dmg, heal, ...
        local sName, kbs, hks, deaths, honor, faction, _, _, _, _, dmg, heal = GetBattlefieldScore(i)
        if sName == playerName then
            currentBG.killingBlows = kbs
            currentBG.honorKills   = hks
            currentBG.deaths       = deaths
            currentBG.honorGained  = honor
            currentBG.damageDone   = dmg
            currentBG.healingDone  = heal
            break
        end
    end

    table.insert(self.db.battlegrounds, 1, currentBG)
    while #self.db.battlegrounds > self.MAX_BG_ENTRIES do
        table.remove(self.db.battlegrounds)
    end

    currentBG = nil
    if self.RefreshCurrentTab then self:RefreshCurrentTab() end
end

local function DetermineOutcome(iType)
    local winner = GetBattlefieldWinner and GetBattlefieldWinner()
    if winner == nil then return "unknown" end

    if iType == "arena" then
        -- In arenas, team indices don't map to factions.
        -- Look up the player's team from the scoreboard.
        local playerName = UnitName("player")
        local numScores = GetNumBattlefieldScores and GetNumBattlefieldScores() or 0
        for i = 1, numScores do
            local sName, _, _, _, _, sFaction = GetBattlefieldScore(i)
            if sName == playerName then
                return (sFaction == winner) and "win" or "loss"
            end
        end
        return "unknown"
    end

    -- BGs: 0 = Horde win, 1 = Alliance win
    local faction = UnitFactionGroup("player")
    local playerWon = (faction == "Alliance" and winner == 1)
                  or  (faction == "Horde"    and winner == 0)
    return playerWon and "win" or "loss"
end

------------------------------------------------------------------------
-- Debug dump (called by /pvpj debug)
------------------------------------------------------------------------

function PJ:DebugDump()
    self:Print("|cffFFD700--- PvP Journal v" .. self.VERSION .. " Debug ---")

    -- Active world encounters
    local encCount = 0
    for name, enc in pairs(activeEncounters) do
        encCount = encCount + 1
        self:Print(string.format("  Encounter: |cffFFFFFF%s|r  class=%s  age=%ds",
            name, enc.class or "?", self:Now() - (enc.startTime or self:Now())))
    end
    if encCount == 0 then self:Print("  Encounters: |cffAAAAAAnone|r") end

    -- Radar
    if self.RadarDebugInfo then
        local rCount, rNames = self:RadarDebugInfo()
        self:Print(string.format("  Radar: |cffFFFFFF%d|r nearby", rCount))
        for _, n in ipairs(rNames) do self:Print("    " .. n) end
    end

    -- Active sessions
    self:Print(string.format("  Arena: %s  BG: %s",
        currentArena and "|cff44FF44active|r" or "|cffAAAAAAnone|r",
        currentBG    and "|cff44FF44active|r" or "|cffAAAAAAnone|r"))

    -- DB counts
    local pCount = 0
    if self.db and self.db.playerIndex then
        for _ in pairs(self.db.playerIndex) do pCount = pCount + 1 end
    end
    self:Print(string.format("  DB: worldPvP=|cffFFFFFF%d|r  arenas=|cffFFFFFF%d|r  BGs=|cffFFFFFF%d|r  players=|cffFFFFFF%d|r",
        self.db and #self.db.worldPvP      or 0,
        self.db and #self.db.arenas        or 0,
        self.db and #self.db.battlegrounds or 0,
        pCount))
end

------------------------------------------------------------------------
-- Battlefield status (BG/arena end detection)
------------------------------------------------------------------------

function PJ:OnBattlefieldStatus()
    -- UPDATE_BATTLEFIELD_STATUS fires while still inside the arena/BG when the match ends.
    -- GetBattlefieldWinner() is only valid at that moment — it's cleared by the time
    -- PLAYER_ENTERING_WORLD fires after the teleport out. So we finalize here,
    -- while still in the instance, as soon as a winner is available.
    local _, iType = IsInInstance()

    if (iType == "arena") and currentArena then
        local outcome = DetermineOutcome(iType)
        if outcome ~= "unknown" then
            self:FinalizeArenaSession(outcome)
        end
    elseif (iType == "pvp") and currentBG then
        local outcome = DetermineOutcome(iType)
        if outcome ~= "unknown" then
            self:FinalizeBGSession(outcome)
        end
    elseif iType == "none" then
        -- Fallback: we left without catching the winner (left early, disconnected, etc.)
        if currentArena then self:FinalizeArenaSession("unknown") end
        if currentBG    then self:FinalizeBGSession("unknown")    end
    end
end
