# Chemistry

This pack's chemistry shelf: which substances exist, which the dispenser
pours, the recipe ladder they climb, the medicine trunk on top of it, and
the conventions the files apply. Every mechanism named here is the
engine's; what is on this page is the pack's own roster and numbers.

Engine contracts (sibling checkout `../lunatic`): `docs/CHEMISTRY.md` is
the schema and the departures cited by letter, `docs/chemistry/rate-law.md`
the bell mapping, `docs/chemistry/substances.md` the substance field table,
`docs/BENCH.md` the bench mechanisms, `docs/REACTIONS.md` the rate models
and clamps. Files: `content/substances/`, `content/reactions/`,
`content/machines/chem_dispenser.luau`, `content/lib/vessel.luau`.

The pack's sampled liquid-disinfection rule, thresholds and overrides are in
[chemistry/disinfection.md](chemistry/disinfection.md).

Which chemistry a substance takes part in, which of it needs a catalyst,
and which real chemistry the pack deliberately leaves out is each file's
own interaction ledger, in the format of `content/substances/AGENTS.md`.

---

## The conventions this pack applies (D2)

A substance whose real physics nobody needs gets a *stated convention*
rather than an invented measurement, and the file says so in a comment.
This pack's figures:

| what | figure | where it applies |
|---|---|---|
| `cv` | `100.0` J/(mol·K), written explicitly | mixtures and fictional substances including `phenol`, `diethylamine`, `ash`, `naphtha`, `crude_oil`, `lube`, `thermite`, `space_cleaner`, `salglu`, `blood`, `toxin`, `tholin` |
| `cv` | Dulong–Petit, `3R ≈ 24.9` | elements without a measured figure: `radium`, `lithium` |
| `cv` | measured, cited in the file | everything with real physics: `water` 75.3 liquid, `chlorine` 33.9, `hydrogen` 20.5, `iodine`/`ammonia`/`co2`/`uf6`/`methane`/`ethane`/`hcn` per phase; `o2`/`n2` keep tg's gas 20 beside cited condensed figures |
| `molar_mass` | a plausible round number | same set as the flat `cv`, but `tholin` |
| `molar_mass` | the (HCN)4 unit, 108.10 g/mol, so polymerization balances | `tholin`, a polymer family rather than a molecule |
| `density` | `1.0` g/mL | anything whose real density nobody reads |

The loader's own silence default is `75.0`, not `100.0`: the shelf
convention is a number the file WRITES. A file that says nothing has taken
water's figure by accident rather than this pack's by choice.

## The recipe ladder

Every recipe in `content/reactions/` is reachable from the dispenser shelf
plus a bottle and the reaction chamber:

| product | legs | note |
|---|---|---|
| salt | sodium + chlorine | under a lid (`chlorine:liquid`, D3) |
| space cleaner | ammonia + water | under a lid |
| lube | water + silicon | — |
| naphtha | carbon dioxide + hydrogen + synthesis catalyst | sealed lab flask, 450–470 K |
| ash | naphtha | 480 K |
| lye | ash + water + carbon | — |
| thermite | aluminium + iron oxide | the oxide replaced tg's loose oxygen leg |
| acetone | naphtha + oxygen, salt catalyst | sealed bottle, 280–315 K |
| ammonia | nitrogen + hydrogen | off canisters, in a bottle |
| carbon dioxide | carbon + an oxygen share | 777 K, o2 ≥ 50 kPa, in a bottle |
| nitrous oxide | ammonia + an oxygen share | 525–575 K, o2 ≥ 100 kPa, in a bottle |
| diethylamine | ammonia + ethanol | under a lid |
| phenol | water + chlorine + naphtha | under a lid |
| steam | hydrogen + oxygen | a fire: a lit tile, or anywhere past 847 K ([fuel gases](PETROCHEMISTRY.md#the-fuel-gases)) |

The naphtha-to-resin, wax and toner recipes, catalyst selectors, quantities,
and lab equipment are specified in [PETROCHEMISTRY.md](PETROCHEMISTRY.md).

## The dispenser shelf

The shelf is tg's own (`default_dispensable_substances`,
`chem_dispenser.dm:54-79`; `default_upgrade_substances` at `:81-88`), trimmed
to what this pack has substances for and to what a source can honestly hand
over. The whole argument lives in the file's own comment; the summary:

- **Off, because permanent (D19).** Oxygen, nitrogen, hydrogen, fluorine.
  They rest as gas at the nozzle's 300 K, so a press over an open vessel is
  refused; they reach chemistry off a canister through a connector port
  instead. tg lists all four — this is the departure. Oxygen and nitrogen
  condense below 90.2 K and 77.4 K at 1 atm, and never above 154.6 K and
  126.2 K, so LOX and liquid air belong to a cold world or a cold loop,
  never to the bench; hydrogen and fluorine stay `gas_only`.
- **On, because condensable.** Chlorine and ammonia are refused over an
  open beaker and land in a sealed bottle as liquid under their own vapor
  pressure (about 8 atm and 8.6 atm), which is a reactant a bench can use.
- **Promoted off tg's upgrade tier.** Ammonia, ash, saltpeter. tg gates
  that half behind a servo above tier three (`chem_dispenser.dm:467-471`),
  but a shelf is a ROSTER and `parts.scale` moves numbers, not rosters. A
  machine that ships with a locked half ships mis-configured.
- **Off, because they have recipes.** Acetone and diethylamine are on
  tg's upgrade tier and stay off: a bench where the first medicine is two
  presses and a stir has nothing to learn in it.
- **Off, because a tap should not pour it into an open glass.** Radium.
- **Off, because nothing names it yet.** Iodine.
- **On, and on no tg shelf — this pack's own pacing departure (D1).** Salt
  (the bench's first product; everything downstream would otherwise wait on
  a bottle of liquid chlorine) and iron oxide (thermite's oxidiser).
- **Off the shelf and out of the registry entirely.** Stable plasma: tg's
  twin of the atmos gas, and there is one id per molecule here (D3).

Naphtha replaces the former oil and welding-fuel substances. It and the two
liquid process catalysts are dispenser shortcuts as well as inputs to the
[petrochemical lab](PETROCHEMISTRY.md).

Everything off the shelf arrives in a bottle or off a canister.

## The CO2 extinguisher

`content/items/tools/fire_extinguisher.luau` is a sealed, refillable 4 L
pressure vessel seeded with 2 kg of `co2:liquid`. The phase-qualified fill is
intentional: `content/substances/co2.luau` supplies the liquid-to-gas
equilibrium and latent heat, so a burst can cool the receiving air while its
0.2 kg parcel expands. Five fan particles reach five tiles every 1.2 s
(`cooldown_seconds`, 24 ticks at this pack's 20 Hz) and apply 100 N·s/kg of
recoil; the safety mode changes readiness and never opens the vessel. Fire
reaction and any extinguishing edge remain native outcomes of the receiving
mixture, so a burst does not promise to end a fire.

## The medicine trunk

Five medicines ship, over three intermediates (phenol, acetone,
diethylamine) and tg's base element shelf:

| medicine | legs | `metabolism_rate` | per 2 s metabolism pass, at standard purity | its cost |
|---|---|---|---|---|
| salglu | water + salt + sugar | 0.0025 | 0.25 brute + 0.25 burn, on a 1-in-3 roll | — |
| multiver | ash + salt, at 400 K | 0.0025 | 0.5 tox | 0.5 onto the lungs |
| libital | phenol + saltpeter, at 700 K | 0.003 | 1.5 brute | — (lunatic-calibrated, half tg's 3) |
| aiuri | ammonia + sulfuric acid, warm | 0.0025 | 2 burn | 0.25 onto the eyes |
| epinephrine | phenol + acetone + diethylamine + chlorine | 0.00125 | 0.5 of each of the four pools, **only past `crit`** | — |

Multiver and aiuri are `/datum/substance/medicine/c2`, tg's medicine that
costs you something whatever the dose (`cat2_medicine_substances.dm:1`), and
both halves ship: the organ damage is `sim.component.wear` on the socket tg
names. Epinephrine reads the `crit` threshold declared in
`content/bodies/human.luau` — a pack word, never an engine one.

What did NOT port, said once rather than per file: multiver's stacking
bonus (it reads the whole bloodstream per tick and the handler is handed one
substance), salglu's blood-volume nudge (there is blood and no content call
that moves it), and epinephrine's stun, stamina and `losebreath` half (no
pool holds them).

**The trunk is not a tree.** The schema is proven at every rung and the
rest of tg's ~40–50 medical substances are data entry, as are its labeled
bottle variants and the beaker's large/gold/bluespace siblings. What the
trunk does NOT have is a branch: no chem that converts one damage type into
another, no addiction or overdose (no per-holder reaction state to hang a
threshold on), and no inverse chems, which are what tg's purity system is
FOR.

## The bell numbers this pack carries

The engine's mapping from tg's three numbers plus an exponent onto four
is `docs/chemistry/rate-law.md`. Applying it here:

- **The shared mixing bell, `100 / 280 / 900 / 1000`**, on every recipe tg
  defaulted. tg's default plateau starts at 500 K, which would mean nothing
  on this bench mixes at room temperature.
- **`100 / 700 / 900 / 1500` on salglu and epinephrine.** They are not
  defaulted recipes: tg's `/datum/chemical_reaction/medicine` sets
  `optimal_temp = 700` and `temp_exponent_factor = 1.2` on the whole
  medicine family (`recipes/medicine.dm:2-11`), and a recipe states a
  temperature if any of its ANCESTORS does. The bell there is about a
  quarter at room temperature rather than zero: a beaker on the deck works,
  and the reaction chamber is four times faster.
- **Overheat bands are tg's own, number for number.** `ash` 500/900,
  `carbon_dioxide` 782/900, `nitrous_oxide` 550/575. Leave them alone.
- **`fermentation` 293/303, `base_rate = 0.00025`.** A live culture that
  dies when it boils, tuned slower on purpose.

## Breathing and inhalation

Breathing policy, thresholds, the CO2 overload clock, and selective vapor
inhalation live in `content/lib/breathing.luau` over the engine's
`sim.bellows.stroke` and `sim.matter.transfer({ substance = ... })` primitives
(all thresholds verbatim from tg `_lungs.dm`):

| role | substances | numbers |
|---|---|---|
| breathable | `o2` (`breath.breathable = true` also flags atmos hazard checks) | 16 kPa min, 3 suffocation / 5 heal |
| waste | `co2` | 10 kPa max; 12 s -> +3 oxy, 30 s -> +8 oxy |
| toxic | `plasma` | 0.05 kPa max; `clamp(moles / 0.05 * 10, 1, 10)` tox |
| inhalable vapors | `chlorine` (0.9), `ammonia` (0.5), `hcn` (0.9) | transferred to circulation, ledgered `lunatic/tfs:inhaled` |

## Specs

The gas-share recipes stand on the sealed-vessel charge
(`content/lib/vessel.luau`, the pack's shared-code seam):
`carbon_dioxide` wants 50 kPa of oxygen over its carbon and
`nitrous_oxide` 100 kPa over its liquid ammonia.

| spec | what it drives |
|---|---|
| `tests/chemistry/gas_fill_test.luau` | the charge off a canister, and both gas-share recipes firing behind their partial-pressure gates |
| `tests/chemistry/vessel_failure_test.luau` | the pressure and failure pass a charged shell runs under |
| `tests/chemistry/trunk/chem_trunk_*_test.luau` | the medicine ladder end to end (phenol/libital, multiver/dose, aiuri) |
| `tests/chemistry/chem_reactions_test.luau` | the recipe ladder |
| `tests/chemistry/chem_dispenser_test.luau` | the shelf and the dial |
| `tests/chemistry/disinfection/disinfection*_test.luau` | the player-facing disinfection path (ethanol reset, headspace, additive bromine) |
| `tests/ui/matter_examine_test.luau` | warmth follows admitted contents on world, held, and docked vessels |
