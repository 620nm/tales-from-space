# Tales from Space — terminology

Domain words for this pack. Engine-wide definitions live in the engine's
`docs/glossary.md` and `docs/glossary/control.md`.

| term | meaning | not |
|---|---|---|
| NPC | A mob steered by a control program (`content/programs/*.luau`). Ordinary mobs marked `possessable` can be taken over by a player's Mind. | "AI" |
| AI | **Only** the station role (the silicon/station-core player role). Never use "AI" to mean an NPC, mob, controller, or behavior tree. | NPC, bot, mob, control program |
| program | In `content/programs/*.luau`, a native behavior tree that steers an NPC. Distinguish from guest DISL device scripts under `reference/` or device program slots (see `docs/LAPTOP.md`). | — |
| heatmap | A named layered scalar field declared under `content/heatmaps/*.luau`, updated incrementally and shared across NPCs (e.g., `prey_scent`). | omniscient target list |
| grant | A named per-NPC capability override (`grants = { ... }`) such as `sight_through_walls` or `free_access`, denied by default and ledgered on use or denial. Never inherited by a possessing player. | staff grant word, mod `[permissions]` |
