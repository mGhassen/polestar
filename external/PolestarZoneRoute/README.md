# Polestar Zone Route

Standalone companion for [Polestar](https://github.com/fitzforge/polestar) (WoW: Forever 1.60.1).

Orders the quests you hold **in a chosen zone** (PWQL-style solver) and starts them as a Polestar guide tab so the arrow works. Primary UX is the **Route** rail (`+` → Route); a stub guide also sits under Miscellaneous so the pack stays valid.

## Install

1. Install Polestar (including **Polestar_Codex**).
2. Copy this folder into `Interface/AddOns/` as **`PolestarZoneRoute`**.
3. Enable **Polestar Zone Route** in the AddOns list.
4. `/reload`.

## Use

1. Open the guide window → **+**.
2. Left rail → **Route**.
3. Pick a **Zone** (or leave Current zone).
4. **Start guide** — opens a Polestar tab; the arrow follows the route.
5. **Remove guide** closes that tab.

Sidebar **Settings** for map markers, turn-ins, filters, **Pick up along route** (Nearby / Whole zone via Polestar QuestDB), and **Integrate side quests**.

Also: `/zr on` · `/zr off` · `/zr plan` · `/zr page`

## Notes

- Needs Codex for objective / turn-in coordinates.
- Pick-ups need Polestar QuestDB (available-quest tracking) loaded.
- Hub section uses `Polestar.UI.RegisterSection` (not versioned public API).
- Solver / clustering from Pretty Wide Quest Log (MIT); see `LICENSE-PWQL.txt`.
