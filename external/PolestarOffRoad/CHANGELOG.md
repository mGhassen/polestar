# Changelog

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
