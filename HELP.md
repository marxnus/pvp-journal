# PvP Journal — Help Sheet

## Opening the addon

- Click the **book icon** on your minimap
- Or type `/pvpj` in chat

---

## Tabs

### World PvP
Shows one row per unique enemy player you have encountered.

| Column | Meaning |
|--------|---------|
| Name | Enemy player name (class-coloured, with class icon) |
| Class | Enemy class |
| W / L / F | Your Wins / Losses / Fled against this player |
| Last Zone | Zone where you last fought |
| Last Seen | Date/time of last encounter |

**Click any row** to open that player's full encounter history, showing each individual fight with date, zone, outcome, and duration.

Press **< Back** (top-left of the detail view) to return to the player list.

### Arenas
One row per arena session.

| Column | Meaning |
|--------|---------|
| Map | Arena map name |
| Outcome | Win / Loss / Unknown |
| K / D | Your killing blows / deaths in the session |
| Duration | Length of the match |
| Date | Date/time the session started |

### Battlegrounds
One row per battleground session.

| Column | Meaning |
|--------|---------|
| Battleground | BG name |
| Outcome | Win / Loss / Unknown |
| KB / D | Killing blows / deaths |
| Honor | Honor points earned |
| Date | Date/time the session started |

### K O S
Shows all players you have flagged as Kill on Sight.

| Column | Meaning |
|--------|---------|
| Name | Enemy player name (class-coloured, with class icon) |
| Class | Enemy class |
| W / L / F | Your Wins / Losses / Fled against this player |
| Last Zone | Zone where you last fought (if any) |
| Last Seen | Date/time of last encounter (if any) |

Players can be flagged as KOS from the World PvP tab or directly from the radar bar (right-click).

---

## Search

Type in the **search bar** (right side of the stats bar) to filter any tab in real-time. Searches by name, class, zone, map, or outcome depending on the tab.

Press **Escape** to clear the search.

---

## Sorting

Click any **column header** to sort by that column. Click again to reverse the sort direction. A small arrow shows the active sort column and direction.

---

## Player Notes

Click the **note icon** on any row in World PvP or K O S to open the note editor. Notes are saved per character profile.

---

## Player Flags

Right-click any player row in World PvP or K O S to set a flag:

| Flag | Meaning |
|------|---------|
| Kill on Sight | Marked as a priority target. Appears in K O S tab. |
| Friendly | Marked as a friendly player. |
| Do Not Attack | Marked as someone to avoid fighting. |

Left-click the skull icon to quickly toggle KOS on/off.

---

## Minimap button

Drag the book icon to reposition it around the minimap. The position is saved between sessions.

---

## Recognition alerts

When you start fighting an enemy you have encountered before, PvP Journal will:
1. Print a message in chat: `[!] Known enemy: PlayerName — W:2 L:1 (3 total)`
2. Show a notification banner at the top of the screen with the same info

---

## How outcomes are recorded

| Outcome | When it triggers |
|---------|-----------------|
| **Kill** | You deal the killing blow (detected via overkill damage) |
| **Death** | You die during the encounter |
| **Fled** | No combat activity for 60 seconds — enemy ran away or you disengaged |
| **Other** | Rare fallback — enemy died but not by your hand |

---

## Slash commands

| Command | Action |
|---------|--------|
| `/pvpj` | Open / close the window |
| `/pvpjournal` | Same as above |
| `/pvpj reset` | **Permanently wipe all data** |
