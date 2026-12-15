# Changelog

## 0.4.5

- Feat: cards can live in their **own window** (Off Road settings → Card placement) — one stacked window or two (Zone + Dungeon), draggable, position saved. Stick with Polestar’s Lock HUD (Shift-drag still moves). Look (scale, width, opacity, style, type sizes) and behaviour (with guide, combat, instances) are in Off Road settings.
- Fix: Off Road · Zone and Dungeon prep no longer stack on top of Journey in non-compact mode (and eat its clicks) when While you're here is hidden — cards hang under Journey instead of the step card.

## 0.4.4

- Fix: zone / dungeon-prep cards no longer treat continent-mapped points as in every Kalimdor (or EK) region — e.g. Collect Amulet of Union (Maraudon / Desolace) while standing in Darkshore or Teldrassil.
- Fix: inside a cave (client map stuck on Kalimdor / EK), Off Road keeps the zone the cave is in instead of showing the continent.
- Fix: blue / dungeon-prep card rows show the quest name on top again, with the task (Collect / Accept from / …) under it.
- Fix: skipping a quest no longer errors (`Route.ReplaceStops` called a nil `notify` — Lua 5.1 local scope).

## 0.4.3

- Card X / right-click hide is reversible: skip button left of the chevron toggles **Hidden** rows; **Bring it back** (same idea as Polestar’s Unskip).
- Route page: tick/untick stops; **Hidden from Off Road** lists Zone vs Dungeon; **Show all hidden** (`/or unskip`).
- One ignore API with scoped replan (only the card that owns the quest); title/level/card stored per hide.

## 0.4.2

- Perf: Off Road · Zone and Dungeon prep no longer re-solve / relayout on every While-you're-here proximity tick while you walk. Same cards; rebuilds stay on quest log, zone, step, guide, and settings. Identical plans skip the guide-window refresh.

## 0.4.1

- Card chevron opens an Off Road guide tab when one isn't already open, instead of replacing the guide on screen.
- After a flight, Off Road cards rebuild for the region you landed in. They were staying on the continent plan until a tab switch.
- Look: **Card height** caps the Off Road and Dungeon prep cards. Extra tasks scroll; the bar shows only while the pointer is on the card. Click the title to fold the card to a task count.

## 0.4.0

- Settings UI rework: section cards with short blurbs, two-column compact rows (not one setting per full-width line), clearer labels/tooltips. Layout uses the full main column (was stuck at Guides mid-pane width).
- **About** hub page (default): how Off Road works, what you gain, when to use it — then Open Route.
- Route page stop rows: coloured **XP** · money · distance on the right; NPC detail; Choose/Get reward items in quality colours.
- Off Road card rows: first line is muted **XP** (left) + **distance** (right); quest title + coloured task/note under; chevron top-right opens the Off Road guide tab.
- Ready turn-ins in the zone show on the Off Road card even when the leveling guide has them later (still skipped if the live step already lists them); low-level ready hand-ins are no longer dropped by the level filter.
- Dedupe: card skips the **live step** only. While you're here is never filtered or owned by Off Road.
- Other-tab tip: controlled only by Polestar’s setting again (no longer stripped when Integrate is on).
- Lua 5.1: Engine hooks stored in upvalues (no fields on functions).
- **Other tab tip** setting binds Polestar’s `guideWindow.otherTabNear` for real (off = hide the tip).
- New setting **Dungeon prep**: violet **Off Road · Dungeon prep** card for dungeon accepts, hand-ins, and series starts in this zone (at your level). Same guide tab.
- Guide cards stack (side quests + dungeon prep).
- Off Road region card: blue **Off Road · Zone** on the leveling tab (anchored under While you're here so fitGoals can’t clip it).
- Own blue/violet wash (not the While-you're-here accent).
- Integrate: blue card keeps zone side quests; skips only the **live step**. Matching quests are removed from **While you're here** so they aren’t duplicated there.
- Shift-click / middle-click an Off Road row opens that quest’s **details** in the quest log.
- Settings: **Other tab tip** toggles Polestar’s nearby-other-tab card.

- **What's new** popup: once per account after update; reopen from Off Road → Settings or `/or whatsnew`.

## 0.3.9

- Integrate card is zone-wide (not While-you're-here distance), titled **Off Road · Zone** on the same guide tab.
- Hard-closes any leftover **Integrated · …** tab from older builds; never weaves into guide steps.

## 0.3.8

- Integrate: Off Road side quests show as a blue/violet **Off Road** card under the guide step (like While you're here) — no second tab, no weaving into steps.
- Skips anything already on the live step or in While you're here.

## 0.3.7

- Map pins show a quest tooltip (title, level, NPC, objectives / turn-in).
- Guide steps lead with Accept / Turn in / Kill (and NPC) like Polestar’s own guides, instead of a bare goto.

## 0.3.6

- Chat is quiet by default. Enable **Write to chat** under Off Road settings for status / slash / load lines.

## 0.3.5

- Tick / untick a goal on the Off Road guide drops or restores that quest on the route and map (same ignore list as Skip).

## 0.3.4

- Skip a step or quest removes it from the Off Road plan and map pins (quest can stay in the log).
- `/or unskip` clears skipped quests and replans.
- Ignored quests clear automatically on turn-in / abandon.

## 0.3.3

- Integrate no longer steals the leveling-guide tab: Polestar’s own guides open **Integrated · …** in a second tab (`OpenTab` without activate).
- Turning Integrate off closes the clone tab only.

## 0.3.2

- Integrate while Off Road is active is a silent no-op (no “applies to leveling guides” chat spam).

## 0.3.1

- Fix: after the first plan, replans never ran — planner `OnUpdate` was cleared on finish, so finishing a quest left stale stops on the map.
- Map refreshes when a plan finishes.

## 0.3.0

- Renamed **Polestar Zone Route** → **Polestar Off Road**.
- Folder / TOC: `PolestarOffRoad`; pack id `off-road`; hub rail **Off Road**.
- Slash: `/or`, `/offroad` (aliases `/zr`, `/zoneroute` kept).
- Saved variables: `PolestarOffRoadCharDB` (migrates from `PolestarZoneRouteCharDB`).

## 0.2.0

- Hub **Route** page: zone picker, stop list, Start / Stop / Replan.
- Map pins, step numbers, trail; optional hide of quest pins for routed quests.
- Bring turn-ins forward; level / elite / dungeon / PvP filters.
- Pick up along route (off / nearby / whole zone) via Polestar QuestDB.
- Integrate side quests into an active leveling guide (session clone for Polestar’s own guides).
- Guide steps hold the arrow (`goto` + quest goals; stubs use `task`).

## 0.1.0

- Initial companion: zone solver (PWQL-derived), Pack registration, basic start/stop.
