# Control vocabulary

Game-facing words for who steers a mob and how. Engine terms live in the
engine's `docs/glossary/control.md` (`$LUNATIC_ENGINE/docs/glossary/control.md`),
linked below rather than duplicated here.

## Engine terms (defined in the engine)

- **Body**: anything steerable in the engine. See the engine's
  `docs/glossary/control.md`.
- **Principal**: who issues a body's commands (`Session`, `Controller`, or
  `Remote`). See the engine's `docs/glossary/control.md`.
- **Controller**: the engine principal (`Principal::Controller`) that steers a
  body by running a program. See the engine's `docs/glossary/control.md`.
- **Program**: a pack-declared behavior tree executed by an engine controller.
  See the engine's `docs/glossary/control.md`.

## Game terms (defined here)

| Term | Meaning | Not |
| --- | --- | --- |
| **Mob** | The game's word for a steerable body, organic or not (the engine calls the same entity a *body*). | Only organic creatures. |
| **NPC** | A mob steered by a behavior-tree program. | An LLM-run mob (never an NPC). |
| **LLM** | A language model from any vendor, external or local. | "AI". |
| **AI** | Exclusively the station AI role. **Reserved, not yet built** (no role implementation, laws, or UI exist in this pack). | Controllers, behavior trees, or LLMs. |
| **Silicon** | Player-facing word for the AI and cyborgs (android shells), whoever drives them. Does not imply laws. | A synonym for law-bound; the substance id `silicon` is a separate homonym. |
| **Pilot** | A mob operating another body (seated in a vehicle or mech cockpit, or driving an android shell remotely). The pilot keeps its own Mind and body. | Possession (which moves the Mind). Shuttle helm steering uses "pilot" in a flight sense in `docs/SHUTTLES.md`. |

## Homonyms

- **controller**: unrelated to the engine's `Principal::Controller`, this pack
  calls a guest program running on a device network a **device controller**
  ([scripting/controllers.md](scripting/controllers.md)).
- **silicon**: player-facing word for the AI and cyborgs, versus the substance
  `silicon` (keeps its id in `content/lib/chem_dispenser_shelf.luau`).
