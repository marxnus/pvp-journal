# Changelog

All notable changes to PvP Journal are documented here.

---

## [1.1.0] — 2026-04-14

### Added
- **Spell-based level detection** — when an enemy casts a spell, the radar infers a minimum level from a lookup table of ~3,500 spell → required-level entries. Shows as `58+` (minimum floor) until a better source is found.
- **Flying mount detection** — spotting an enemy on a flying mount instantly marks them as exact level 70.
- **Proximity confidence** — radar entries seen only via combat log (outside nameplate/render range, ~50yd) display at 50% alpha. Entries confirmed by nameplate, target, or mouseover show at full opacity. Makes it clear which enemies are actually on your screen vs. just nearby in CLEU range.

### Changed
- **Level detection hierarchy** — now uses a five-tier system: live unit data → flying mount aura → spell-to-level inference → historical encounter data → zone estimate. Exact levels display as `70`, inferred as `58+`.
- Both the radar bar and the tracker share the same inference logic.

---

## [1.0.0] — 2026-04-07

### Added
- **Search** — search bar in the stats bar across all tabs. Filters rows in real-time by name, class, zone, map, outcome, and more.
- **Column sorting** — click any column header to sort ascending/descending. Sort arrow indicator shows active column and direction.
- **K O S tab** — dedicated tab showing all players flagged as Kill on Sight. Displays same info as World PvP (name, class, W/L/F, zone, last seen). Includes players flagged from radar with no encounter history.
- **Note button** — small note icon on every row in World PvP and K O S tabs. Bright when a note exists, dimmed otherwise. Click to open the note editor directly.

### Changed
- All columns except the first are now center-aligned across all tabs.
- Date format now includes year (MM/DD/YY HH:MM).
- Arena and Battleground column widths expanded to fill available space.

---

## [0.8.1] — 2026-04-05

### Added
- Addon book icon in main window title bar, left of "PvP Journal" text.

---

## [0.8.0] — 2026-04-05

### Added
- **Character profiles** — each character now has its own isolated data (encounters, flags, notes, settings). On first login with a new character, choose to create a fresh profile or copy from an existing one. Profile management available in Settings.
- **Stealth detection** — alerts when a nearby enemy uses Stealth, Prowl, or Shadowmeld. Chat message, configurable sound alert, and purple `[S]` indicator on their radar row. 10-second cooldown per player to prevent spam.
- **Level estimation in radar** — shows player level next to their name. Sources: live unit data (exact), historical encounter data, and zone-based estimation. Exact levels show as `70`, estimates as `67+`.
- **K/D record in radar** — known enemies show their win-loss record as `(3-1)` next to their name.
- **Sound selection dropdowns** — choose from 12+ sounds for each alert type (new enemy, known enemy, KOS, stealth). Includes bundled sounds and game sounds. Preview on selection.
- **Audio channel selection** — each sound can be routed to Master, SFX, Music, or Ambience channel for volume control via WoW's built-in sliders.
- **Mute button** — toggle on both radar bar and main window header. Silences all addon sounds.
- **Radar expiry slider** — configure how long enemies stay on radar (15–120 seconds).
- **Draggable scrollbar** — scroll lists now support mouse-drag on the thumb, plus click-to-page on the track.
- **Docked detail popup** — encounter detail window now attaches to the right edge of the main window (like the settings panel) instead of floating. Content is scrollable.
- **Note editor panel** — replaced the inline note field with a note icon that opens a dedicated docked panel with a multi-line editor.

### Changed
- **Radar toggle fix** — the radar button in the main UI now properly toggles the radar on and off (previously only opened it).
- **CLEU performance** — combat log handler no longer creates a table on every event. Direct variable unpacking eliminates hundreds of allocations per second in battlegrounds.
- **Cached player GUID** — `UnitGUID("player")` cached on zone entry, reused in all CLEU handlers.
- **Minimap data** — minimap button position stored globally (not per-profile) so it stays consistent across characters.
- Docked panels (settings, detail, notes) auto-hide each other — only one open at a time.
- All panels re-dock correctly when the main window is dragged.

### Fixed
- `recentlyFinalized` table now cleaned up on zone transitions (previously grew without bound).
- Duplicate flag lookup in radar removed.
- Dead code removed from flash animation tables.

---

## [0.5.2] — 2026-04-03

### Added
- **Per-player notes** — free-text note per player, editable in detail view, shown in encounter popup and as hover tooltip on World PvP list rows.
- **Bundled radar sound** — `boop.wav` plays on new enemy detection.

---

## [0.5.0] — 2026-04-02

### Added
- **Player flags** — KOS (Kill on Sight), Friendly, and Do Not Attack flags. State button in World PvP list, context menu on right-click, visual indicators in radar (colored border, flag icon, flash animation).

---

## [0.4.0] — 2026-04-02

### Changed
- **UI split** — `UI.lua` (1,181 lines) split into `UI_Main.lua`, `UI_Detail.lua`, and `UI_Banner.lua` with shared `PJ.UI` namespace.

---

## [0.3.9] — 2026-04-01

### Fixed
- BG damage/healing field swap (GetBattlefieldScore field order corrected).
- Radar-only on login — main UI no longer auto-opens.
- K/D ratio and W/L win rate added to all stats bars.

---

## [0.3.8] — 2026-04-01

### Fixed
- **Radar bar grows from center instead of top (fresh install)** — WoW can silently change a frame's effective anchor when it is first laid out without SavedVariables, or after `StopMovingOrSizing()`, causing `SetHeight` to grow the frame symmetrically up and down instead of downward only. `RadarRefreshBar` now re-pins the bar to `TOPLEFT` at its current screen position before every resize, guaranteeing the bar always grows downward. Also added `OnDragStop` re-anchor as a secondary guard.

---

## [0.3.7] — 2026-04-01

### Fixed
- **Radar bar grows from center instead of top** — `radarBar` and `rowArea` had no explicit initial height, so WoW would lay them out from an undefined center point on first load (no SavedVariables). Both frames now initialize with an explicit height of 0 / `BAR_HDR_H+2` so the bar always grows downward from the header as rows are added.

---

## [0.3.6] — 2026-04-01

### Fixed
- **Radar click-to-target** — completely reworked using an XML-defined secure button template (`PvPJournal.xml`). The root cause was that setting attributes on `SecureActionButtonTemplate` frames from addon Lua code during combat taints them silently, preventing the click action from firing. The fix mirrors the approach used by Spy: `PreClick` is defined in XML (trusted/secure context) so it can write `/targetexact Name` to the button at click time, even during combat lockdown. Switched from `/target` to `/targetexact` for reliable exact-name matching.
- **Radar rows not displaying** — `hidden="true"` on the XML virtual template caused all instantiated rows to start as truly hidden rather than just invisible (alpha=0). Removed the flag; visibility is controlled by `SetAlpha` as intended.
- **Version number in main window title bar** — `PJ.VERSION` in `Core.lua` was not being updated alongside the `.toc` file. Both are now kept in sync.

---

## [0.3.5] — 2026-04-01

### Fixed
- **Scrollbar knob** — thumb height was unbounded; for small lists the `UI-ScrollBar-Knob` texture could stretch to 150px+, degrading badly. Height is now clamped to 22–40px.
- **Radar taint** — calling `EnableMouse(true/false)` on `SecureActionButtonTemplate` rows from non-secure Lua during combat was tainting the frames. Rows are now always mouse-enabled; hidden rows use `SetAlpha(0)` only.

---

## [0.3.4] — 2026-04-01

### Added
- **GetPlayerInfoByGUID** — called on every CLEU event for both Tracker and Radar. Resolves class and race directly from the combat log GUID without requiring the player to be targeted. Confirmed working in-game: class icons and class-coloured names now display correctly in the radar bar.
- **Nameplate detection** (`NAME_PLATE_UNIT_ADDED`) — `RadarScanNameplate()` fires whenever an enemy nameplate appears. Pre-populates radar before combat so click-to-target macros can be set while out of combat lockdown.
- **Mouseover detection** (`UPDATE_MOUSEOVER_UNIT`) — `TryRadarMouseover()` adds hostile mouseover targets to radar immediately. Same pre-combat benefit as nameplate detection.
- **Retry loop** — `TryFillMissingClasses()` runs every 2 seconds and retries `GetPlayerInfoByGUID` + unit scan for any radar entries still missing class data.
- **Debug command** — `/pvpj debug` dumps full internal state to chat: active encounters, nearby radar enemies with age, session state, and DB entry counts.

### Changed
- Radar rows pre-populate via nameplate/mouseover events so click-to-target macros are set before combat starts, working around `InCombatLockdown()`.
- `PLAYER_REGEN_ENABLED` fires `RadarApplyAttributes()` as a fallback to catch enemies that only appeared mid-combat.

---

## [0.3.3] — 2026-03-31

### Fixed
- **Scrolling in main UI** — replaced `FauxScrollFrameTemplate` (not available in TBC Anniversary engine) with a self-contained scrollbar. Mouse wheel now works when hovering over rows, the row area, or the panel — row Button frames were silently consuming wheel events.

### Changed
- Radar bar book button no longer closes the bar when opening the main journal window — both can be open simultaneously.
- Toggle dot restored to radar bar header, positioned left of the close button.
- Radar button in title bar slightly smaller (18×18).

---

## [0.3.2] — 2026-03-31

### Added
- **Radar button in title bar** — replaced the minimize button with a stealth icon (`ability_rogue_masterofsubtlety`). Clicking it opens the Radar bar without closing the main journal window.

### Changed
- Main window is now **fixed size** (575×345) — resize grip removed entirely to avoid layout bugs. Movable as before.
- Settings panel is now **fixed size** (240×260) — resize grip removed.
- Main window **15% wider** (500 → 575) and **35% shorter** (530 → 345).
- Scroll list now shows a **visual scrollbar** (up/down arrows + proportional thumb) on the right side of each tab's table.
- Radar bar open-book button tooltip removed.

---

## [0.3.1] — 2026-03-31

### Added
- **Auto-open on login/reload** — the main journal window now opens automatically every time the addon loads, so you don't need to click the minimap button or type `/pvpj` after each reload.

### Fixed
- **Radar targeting** — rows now use `SecureActionButtonTemplate` with `/target name` macros, applied outside combat via `PLAYER_REGEN_ENABLED`. Avoids `InCombatLockdown` errors. *(Needs in-game confirmation — server was unavailable for testing.)*
- **Radar class icons** — class is now filled opportunistically on `PLAYER_TARGET_CHANGED` and `UPDATE_MOUSEOVER_UNIT` events, and scans nameplates 1–10. *(Needs in-game confirmation.)*

### Changed
- W/L/E column and all labels renamed to **W/L/F** (Fled) to match the "FLED" outcome label everywhere.

---

## [0.3.0] — 2026-03-31

### Added
- **Radar** — new enemy scanner that detects nearby hostile players via the full combat log (not just events involving you). Detects enemies even when a rogue opens on you, a hunter traps you, etc.
  - Compact **Radar bar** — minimize the main window to a slim bar showing detected enemies. Click any name to target them. Draggable, persists position.
  - **Fading** — enemies fade from full opacity to 30% over 45 seconds of inactivity. Newest/most-active always at top.
  - City and sanctuary filters (toggle in settings)
  - Sound alerts: soft ping for new enemies, alarm for known enemies (both toggleable)
  - Gold `*` marker next to enemies you've fought before
  - Radar on/off toggle dot in the bar header with correct tooltip ("Click to toggle on/off")
  - Book icon button in bar header opens the main journal
- **Settings panel** — cogwheel button in the main title bar opens a settings panel that docks flush to the right of the main window and follows it when dragged. Resize grip on the settings panel resizes both windows together. Scroll bar ensures nothing is cut off.
  - World PvP: enable tracking, recognition alert (chat), recognition alert (banner), Combat Fade Timer
  - Arenas: enable tracking
  - Battlegrounds: enable tracking
  - Radar: enable, cities, sanctuaries, sound toggles, known-only filter
  - General: minimap button show/hide
- **Minimize button** — in main title bar, left of cogwheel. Hides main window and shows the Radar bar.
- Enemy detection expanded to catch `SWING_MISSED`, `SPELL_MISSED`, `RANGE_MISSED`, `SPELL_AURA_APPLIED` — rogues opening with Cheap Shot, hunters with traps, etc. now detected immediately.

### Fixed
- Arena/BG tracking now respects enabled/disabled setting from settings panel
- Recognition alert chat and banner are now independently toggleable
- Escape timeout now uses the configurable Combat Fade Timer value from settings
- BG map name uses `GetInstanceInfo()` (same fix as arena — was showing Shattrath City)

### Changed
- "Escape Timeout" renamed to **"Combat Fade Timer"** with description text explaining what it does
- Minimap button: removed `btn.minimapButton = true` flag (no longer needed with UIParent parent)

## [0.2.0] — 2026-03-31

### Fixed
- **"AA" prefix on all detail popup labels** — color escape codes used 8 hex characters (`|cffAAAAAAAA`) instead of the correct 6 (`|cffAAAAAA`); the extra `AA` was rendering as literal text before every label
- **Arena outcome always UNKNOWN** — `GetBattlefieldWinner()` is only valid while still inside the instance; outcome is now captured via `UPDATE_BATTLEFIELD_STATUS` while in the arena, before teleporting out
- **Arena map showing "Shattrath City"** — switched from `GetRealZoneText()` (which lags on `PLAYER_ENTERING_WORLD`) to `GetInstanceInfo()` which returns the correct instance name immediately
- **Strange box character in World PvP HP display** — `→` (Unicode arrow) is not in the WoW TBC bitmap font; replaced with `->`

---

## [0.1.0] — 2026-03-31

### Added
- **Core tracking engine** (`Tracker.lua`)
  - Open world PvP encounter detection via `COMBAT_LOG_EVENT_UNFILTERED`
  - Kill detection using `overkill > 0` in damage events (reliable in TBC Classic)
  - 60-second escape timeout for inactive encounters
  - 120-second retroactive kill fix window (corrects escape records if kill arrives late)
  - Arena session tracking (auto-start on zone enter, finalize on zone leave)
  - Battleground session tracking with full scoreboard stats on finalize
  - Recognition alert when re-engaging a previously fought player

- **Persistent database** (`PvPJournalDB`)
  - Up to 500 world PvP encounter records
  - Up to 200 arena session records
  - Up to 200 battleground session records
  - Per-player index with cumulative W/L/E stats

- **Main UI** (`UI.lua`)
  - Resizable window (min 500×430, max 800×700)
  - Three tabs: World PvP, Arenas, Battlegrounds
  - World PvP tab: one row per unique player, aggregated W/L/E
  - Click a player row to open their encounter history sub-view
  - Class icons from `UI-CharacterCreate-Classes` texture
  - Class-coloured player names
  - Outcome colour coding: green (Kill), red (Death), yellow (Fled)
  - Proportional column resize when window is resized
  - Notification banner for known enemy recognition
  - In-combat glow on notification banner

- **Minimap button** (`Minimap.lua`)
  - Draggable book icon, angle saved between sessions
  - Registers with `LibDBIcon-1.0` when available (suppresses warnings from Leatrix Plus etc.)
  - Falls back to custom button if LibDBIcon is not loaded

- **Slash commands**
  - `/pvpj` — toggle window
  - `/pvpj reset` — wipe database
