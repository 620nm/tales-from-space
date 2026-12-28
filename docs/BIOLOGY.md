# Bodies, damage and surgery — the pack's tuning

TfS defines the human plan, organ roster, surgery and tuning. The engine contracts are
`../lunatic/docs/BIOLOGY.md` for parts, pools and capacities, `../lunatic/docs/SURGERY.md`
for operations and implements, and `../lunatic/docs/LOOKS.md` for body layers.
Tg-cited values follow `../lunatic/docs/PORTING.md`. The pack’s capacity formula follows RimWorld’s approach.

## `content/part_tree.luau` — the pack-wide indices

| Roster | Rows |
|---|---|
| `equipment` | `id`, `uniform`, `suit`, `eyewear` (label `Eyes`), `belt`, `back` (`quick_store`), `mask`, `headwear` (label `Head`) |
| `pools` | `brute`/`burn` — attachment storage; `oxy`/`tox` — owner storage (carbon.dm:424-433; _bodyparts.dm:780-803) |
| `properties` | `health` = `health_fraction`, `damage` = `damage_fraction`, `oxy`/`tox` = `{ pool = … }`, `blood` = `fluid_fraction`, `supply_kpa` (`initial = false`), `core_temperature_k` |
| `capacity_roles` | `consciousness moving manipulation sight hearing speech breathing blood metabolism`; `moving` binds `movement_scale` and `sight` binds `sight_scale` |
| `readouts` | `brute burn oxy tox` off pools; `pressure`/`temperature` (suffix `C`) off telemetry ports; `tank` off property `supply_kpa` |
| `status_displays` | `medhud` off `health`: RoundHealth's 20 steps, `dead` or `undone` forces step 20 and lights `huddead` (else `hudhealthy`); audience `revealed` (the `health_hud` glasses) and `sees_concealed` (data_huds.dm:107-186) |
| `aim` | `aimed = 80`, `lying_bonus = 10`, `absent = "default_zone"` (item_attack.dm:321-326; thrown 65% lives in `content/lib/impact.luau`, living_defense.dm:263-264) |

The ids are ours; the declared `capacity_roles` and telemetry `ports` are the
only native bindings here. Breathing-mask supply and pressure-suit checks live in
pack Luau (`content/lib/breathing.luau`), mirroring tg's MASKINTERNALS and
STOPSPRESSUREDAMAGE split (`__DEFINES/obj_flags.dm:80,84`). The EVA suit seals by
itself; the HEA suit seals only while its own helmet is on the head. Core temperature is
`content/lib/medical/body_heat.luau` over the engine's `docs/biology/heat.md`.

## `content/bodies/human.luau` — the plan

`playable = true`, `max_health = 100` (mobs.dm:236), and two named
graspers ordered `left_grasper`, then `right_grasper` (tg defaults humans
to two, living_defines.dm:120). Each has a single seat with `wields = true`
and `shows = true`; the arm parts retain their direction-specific held-item
layers. `default_zone = "chest"`, `knockdown` and `stun` posture holds (at most 60 s
a call), `pool_coeff` 1 on all four (basic.dm:51),
`doll_sprite = "target_doll"`, `height_m = 2.0`, `state_heights = { standing = 2.0, lying = 0.5 }`.

**Thresholds.** `crit` at `health <= 0`, `dead` at `health <= -1`
(combat.dm:88-90), `undone` at `viability <= 0`, `unconscious` at
`consciousness <= 0.29`, plus `deaf`/`mute`/`no_grip` at 0. The engine latches
each crossing; `content/lib/human_behavior.luau`'s own handler answers it.
`incapacitated_while = { "crit" }` leaves a crit body crawling, unsteerable
and unfrozen (tg's soft crit, carbon.dm:682-683); `unconscious` sets `controllable = false` and clears sensory/grip facts while keeping
`animate = true`; `dead`, `undone` stop the body.

**Parts** (declaration order is the ZONE order):

| Slot | `hit_weight` | `max` / `coeff` | `leak_scale` | Notes |
|---|---|---|---|---|
| `head` | 1 | 200 / 1 | 0.5 | `vital`, target key 8 |
| `chest` | 1 | 200 / 1 | 1 | `vital`, target key 5 |
| `pelvis` | 4 | 200 / 1 | 0.25 | target key 2 |
| `l_arm` / `r_arm` | 4 | 50 / 0.75 | 0.25 | `grasper = "left_grasper"` / `grasper = "right_grasper"`, keys 6 / 4 |
| `l_leg` / `r_leg` | 4 | 50 / 0.75 | 0.25 | keys 3 / 1 |

Weights and the core/limb split are tg's (mob_helpers.dm:36-41;
bodyparts.dm:8-11, 23-26; _bodyparts.dm:1639-1644). Every part item carries
`efficiency = {{0,1},{1,1}}` — flesh never disables by damage, tg's
`LIMB_NO_DISABLE` (__DEFINES/bodyparts.dm:71) — `pool_mod` 1 on brute and
burn, and `robotic = false`.

**Sockets and organs.**

| Socket | Zone | Tags | `requires` |
|---|---|---|---|
| `brain` | head | `brain` | `bone_sawed`; `mind_seat` |
| `eyes` / `ears` / `tongue` | head | `eye` / `ear` / `tongue` | — |
| `heart` / `lungs` / `liver` / `stomach` | chest | `heart` / `lung` / `liver` / `stomach` | `bone_sawed` |
| `appendix` | chest | — | `bone_sawed` |

Chest organs and the brain behind a saw is tg's `organ_check`
(operation_organ_manip.dm:279-284).

## Blood types and illness

See [blood-types.md](biology/blood-types.md) for the roster, selection weights,
compatibility, and human blood-reservoir tuning, and [illness.md](biology/illness.md)
for the contagion roster, carrier and host-course contract, and analyzer report.

## Not ported — the capacity constants

tg has no capacity model, so these are ours. The formula VOCABULARY is
RimWorld's; the numbers are not reconstructed from anywhere.

| Constant | Value |
|---|---|
| `unconscious` threshold on `consciousness` | `<= 0.29` (below 0.30 on the 0.01 capacity grid) |
| `min_capable` on `moving` | 0.15 |
| every `lerp1` weight | 0.2 |
| limb `efficiency` curve | `{{0,1},{1,1}}` (tg's flesh rule, not a curve tg has) |
| `brain` / `cybernetic_brain` `curve` | `{{0,1},{0.6,1},{1,0}}` — a linear brain would slow every `do_after` from the first trauma |
| `pace` `base_ms` 200 | tg's run step is 150 ms (game_options.txt:36); the 400 lying and 200 `crit` adds are tg's crawl and soft-crit slowdowns (combat.dm:131-133) |

`best` is declared on no capacity in this pack.

**Ported into the formulas**: the `oxy` step at 50
(`OXYLOSS_PASSOUT_THRESHOLD`, mobs.dm:14), the `blood` step at 0.4
(`BLOOD_VOLUME_BAD` 224/560, code/__DEFINES/mobs.dm:20-25; converted blood bands are in
[blood-types.md](biology/blood-types.md)), the `health` step at -0.3
(`HEALTH_THRESHOLD_FULLCRIT` / `MAX_LIVING_HEALTH`, combat.dm:89), cardiac
arrest's `when_zero` oxy 4/s + brute 1/s
(human/life.dm:292-295), liverlessness' tox 0.6/s (carbon/life.dm:746).

**Not carried from tg**: the `BAD..SURVIVE` 7.5 %/s blackout roll
(blood.dm:242-244) — the `blood` step holds the body under instead;
`losebreath += 0.25` in soft crit (carbon/life.dm:89-90) — a per-tick roll
is not a handler's to make; the liverless 0.5/s random organ damage
(carbon/life.dm:746-747).

## Organs — `content/items/anatomy/organ_*.luau`

`max_health / low / high`, then `heal_per_s` and `decay_per_s` as fractions
of `max_health` per second (`STANDARD_ORGAN_HEALING` 50/100000 and
`STANDARD_ORGAN_DECAY` 111/100000, DNA.dm:138-141, times the per-organ
multiplier).

| Organ | `max_health` | `low` / `high` | `heal_per_s` | `decay_per_s` | Source |
|---|---|---|---|---|---|
| `brain` | 200 | 45 / 120 | 0 | 0.000555 (x0.5) | brain_item.dm:16-20 |
| `heart` | 100 | 10 / 45 | 0.0005 | 0.0027750 (x2.5) | _heart.dm:11 |
| `lungs` | 100 | 10 / 45 | 0.0005 | 0.000999 (x0.9) | _lungs.dm:11 |
| `stomach` | 100 | 10 / 45 | 0.0005 | 0.0012765 (x1.15) | _stomach.dm:16 |
| `liver` / `ears` / `appendix` | 100 | 10 / 45 | 0.0005 | 0.00111 (x1) | _organ.dm:30-33 |
| `eyes` | 50 | 20 / 30 | 0.0005 | 0.00111 | _eyes.dm:12-14 |
| `tongue` | 100 | 10 / 45 | 0 | 0 (x0) | _tongue.dm |

`brain` and `heart` are `vital`; `brain` is `mind_seat`. Unplayable
`content/bodies/android.luau` uses robotic limbs (`robotic = true`, `pool_mod = 0.8`)
and `organ_cybernetic_brain` with no blood, breathing, or heat, and latches
`deceased = 1` on death until `reboot_brain` clears it.
Powered shut `cadaver_chamber` (`chamber_watch.luau`) cools contained bodies toward 213.15 K (-60 C) and, like `freezer` (`freezer_watch.luau`), holds `preserved` on seated corpse organs (`freezer_watch` also holds loose organs).

**Lungs are a vessel**: `volume_ml = 6000` (**not ported** — tg's lungs have
no volume) with `bellows.tidal_ml = 1990`, tg's `BREATH_VOLUME` verbatim.
The engine's bellows stroke is `../lunatic/docs/biology/breathing-and-organs.md`.

## Surgery — the tool words and the set

The engine knows nothing about surgical implements or operations; the entire
roster and procedure table live in `content/lib/medical/surgery.luau`, paired
with declared action rows on `content/items/surgery/*` and the operating
computer's nearby-entities script UI (`content/fixtures/operating_computer.luau`).
Surgical implements: `scalpel`, `hemostat`, `retractor`, `cautery`, `saw`,
`drill`, `suture`, `bonegel`, plus improvised stand-ins (`cutters`,
`screwdriver`, `crowbar`, lit `welder`, `shard`, hot vessels).

`content/lib/medical/surgery.luau` — times in seconds:

| Operation | Time | Numbers |
|---|---|---|
| `incise_skin` | 1.6 | — |
| `retract_skin` | 2.4 | — |
| `clamp_bleeders` / `unclamp_bleeders` | 2.4 | clamp heals brute 20, `heal_if = "bone_sawed"` |
| `close_incision` | 2.4 | heals brute 40, `heal_if = "bone_sawed"`; clears every state |
| `close_incision_self` | 4.8 | `self_only`, `lying = false`, burn 5 (no burn with `suture`) |
| `saw_bone` | 5.4 | brute 50 |
| `drill_bone` | 3 | — |
| `fix_bone` | 4 | heals brute 40 |
| `incise_organs` | 2.4 | brute 10 |
| `remove_organ` / `insert_organ` | 1 | — |
| `repair_heart` | 9 | `to_fraction` 0.6, failure 0.2 |
| `repair_lungs` | 4.2 | `to_fraction` 0.6, failure 0.1 |
| `repair_liver` | 5.2 | `to_fraction` 0.1, failure 0.15 |
| `repair_brain` / `repair_brain_mechanic` | 10 | looping `-0.25 * max` delta heal, failure 0.3 |
| `repair_stomach` | 5.2 | `to_fraction` 0.2, failure 0.15, one-shot (`operated_on`) |
| `repair_ears` / `repair_eyes` | 6.4 | repeatable, `to_fraction` 0, failure 70 brain dmg |
| `tend_bruises` / `tend_burns` | 2.5 | looping, `5 + 0.07 * loss` (`0.2x` dead, `0.55x` covered), open skin |
| `amputate_limb` / `attach_limb` | 6.4 / 3.2 | `non_chest`, organic attach +10 tox rejection |
| `shock_brain` / `reboot_brain` | 5 | dead head, `skin_open + bone_sawed`, `defib` |

Mechanical surgery covers robotic parts (`unscrew_shell`, `open_hatch`,
`screw_shell`, `prepare_electronics`, `unwrench_endoskeleton`,
`wrench_endoskeleton`, prosthetic organ swap, `disassemble_limb`,
`reboot_brain`). `operating_computer` reads `surgery.console_ops()`.

## Cardiac arrest and the death latch

`organ_heart` is `vital` with `arrest_grace_s = 60`: removing a healthy heart
leaves the patient alive under `blood.when_zero` (`+4 oxy/s`, `+1 brute/s`)
until death or the grace lapses. Crossing `dead` or `undone` latches property
`deceased = 1` (zeroing lethal `pulse`) and sets `arrested` on the heart
(`band = { lo = 0, hi = 0 }`, still decaying when unpreserved), keeping
`organ.failing` for genuinely ruined hearts so `content/items/surgery/defib.luau`
refuses them. Living patients with a seated `arrested` heart may be shocked.

## Looks

`human.luau`'s `looks` block declares `PlanAppearance` channels (`physique`,
`skin_tone`, `hair_color`, `facial_hair_color` inheriting `hair_color`,
two-slot `eye_color`, `hair`, and `physique`-filtered `facial_hair`), a tg
`roll_order`, skin-tinted `parts`, and a bottom-up `stack` (six parts plus
head-hosted `eyes`, `facial_hair`, and `hair`). Every channel leads with tg's
default entry, which `BodyAppearance::default_for` takes without guessing.
Scripts use `sim.appearance.read` / `sim.appearance.set`; specs read `t.appearance`.
