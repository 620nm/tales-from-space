# Petrochemical lab

Naphtha is a liquid hydrocarbon blend represented by one C8H16 bookkeeping
unit. Its 112.22 g/mol mass and 0.75 g/mL density are gameplay conventions;
the unmodeled liquid phase keeps fuel, solvent and feedstock in a beaker.
The registry's rounded carbon dioxide mass leaves a small bookkeeping
rounding error in the gas synthesis step.

The tanker carries `crude_oil` as a separate bulk blend. For gameplay, this
cryo grade stays liquid at all temperatures and uses the pack's mixture
heat capacity of 100 J/(mol·K). At 200.0 g/mol and 0.80 g/mL, each
bookkeeping mole occupies 0.25 L. The [tanker](SHUTTLES.md) holds
4,000 mol in its 1,000 L manifold.

## Tholin slurry

The cryo-hydrocarbon sea is pure liquid `tholin_slurry` at 200 K. One mole
represents C14H29N3, 239.41 g or 228.01 mL at 1.05 g/mL. Its 165 K pour
point is below the local temperature. Decomposition near 520 K precludes a
boiling curve, so the pack uses an unmodeled liquid phase. Its viscosity is
ten times that of crude oil. The solid `tholin` comes from HCN polymerization.

The deep liquid is opaque espresso-charcoal (`#1E1518`). A thin film
catches umber and bronze (`#5C3B2E` to `#7A4F38`) along the soot-umber
residue (`#2B201F`).

**Lighting reference for future work.** Use the Waxy / Viscoelastic finish,
satin-glossy with roughness 0.30–0.40. A broad, soft, oily sheen follows
the rounded volume, with a warm bronze rim under dynamic lights. Avoid
mirror reflections, sharp white glints and chalky shading. The liquid
should look thick and sticky.

## The recipe ladder

Every recipe is reachable from the dispenser shelf plus bottles or gas
canisters and the reaction chamber:

| product | legs | bench |
| --- | --- | --- |
| naphtha | 8 carbon dioxide + 24 hydrogen → 1 naphtha + 16 water | 450–470 K, sealed vessel |
| polymer resin | naphtha, with polymer catalyst | 360–380 K |
| polymer resin, methane, carbon | 4 naphtha → 3 resin + 4 methane + 4 carbon, no catalyst | 950–1250 K, the pyrolyzer |
| wax | naphtha, with sulfuric acid | 370–400 K |
| toner | 4 polymer resin + carbon + wax | 320–340 K |

Cryo-hydrocarbon environments (`content/reactions/organics/`) add three
feedstock routes: `methane_pyrolysis` cracks methane over iron (700–900 C) into
carbon and hydrogen; `ethane_to_naphtha` upgrades 4 ethane over
`synthesis_catalyst` (450–470 K) into naphtha and 4 hydrogen; and
`hcn_polymerization` sets 4 liquid HCN into `tholin` with ammonia as catalyst
(blocked by sulfuric acid).

The naphtha gas route folds reverse water-gas shift and Fischer–Tropsch
upgrading into one reaction. It is intentionally easier than an industrial
refinery: charge a sealed vessel with the two gases and at least 0.025 mol
of synthesis catalyst, heat it to 450–470 K, then cool, open the flask valve with self-use, and pour
the liquid naphtha. The catalyst remains in the vessel and is not consumed.

Naphtha can be poured directly from the dispenser for a short round. The
gas route exists for players who want to turn atmos byproducts into a fuel
and polymer feedstock. It does not require a second separation machine.

The resin route consumes one naphtha unit for one equal-mass polymer resin
unit when at least 0.05 mol of polymer catalyst is present. The wax route
uses sulfuric acid as its reusable catalyst at a slightly higher window.
If both catalysts are present, a blocked gate suppresses wax while polymer
catalyst selects resin. The polymer route does not block residual synthesis
catalyst, so a single vessel can go from gas synthesis to resin.

Toner is a warm solid composite: four resin units, one carbon-black unit,
and one wax unit become one toner unit. Its 573.11 g/mol bookkeeping mass
is the rounded weighted sum of those inputs. The mixing window stays below resin
and wax synthesis, so cooling and packaging do not restart either route.
The printer and fax consume toner as their existing resource, while a
toner reaction makes the powder from a basic beaker lab.

## The pyrolyzer

The bulk route from a naphtha tank to plastic and fuel
(`content/lib/process/pyrolyzer.luau`, `content/reactions/naphtha_cracking.luau`).
Naphtha comes in by the inlet pipe or a vessel in the bay, and a 3 kW element
warms each dose straight to the setpoint (1000–1150 K, 1100 K as built).
Dosing is what keeps the feed out of 480–920 K, where naphtha chars to ash:
the furnace admits only what one pass of the element can heat, about 0.037 mol
a second. By mass 75 % leaves as resin, 14 % as methane and 11 % as carbon.

- **Outlet:** gas alone, one way. Methane is the pack's burnable fuel gas
  (`methane_fire`). The inlet is west and the outlet east; the panel or the
  map's `inverted` swaps them. With no outlet pipe the gas goes back into a
  sealed docked vessel, cooled, until that is full, or else into the room.
- **Drawer:** the panel presses resin into 0.1 mol pellets, the packager's
  own. Raking, with the furnace off, cools everything solid into the docked
  vessel; the carbon is the toner's.
- **Iron bed:** iron powder in the docked vessel is drawn into the furnace,
  where `methane_pyrolysis` turns methane, its own or piped in, into carbon
  and hydrogen, which burns too (`hydrogen_fire`).
- **Stops:** no power, an open bay door, a full drawer (1 L of solids), or
  600 kPa in the furnace because the outlet is shut or full. An iron bed goes
  on doubling the methane already inside, and past 1000 kPa the furnace bursts.
  Air in it would burn, but no inlet, bay or outlet lets any in.
- **Purity:** only naphtha is drawn from a mixed liquid, so the water and
  catalyst of a gas-route batch stay in the glass.

Acetone uses a separate oxidation step: naphtha + 2 oxygen → 2 acetone +
2 carbon + 2 water in a sealed bottle at 280–315 K, with at least 0.025 mol
of salt. This restores an oxygen-bearing input and preserves the formal
hydrocarbon atom balance. Neither the synthesis water nor its catalyst can
select acetone on their own.

## The fuel gases

Hydrogen, methane, ethane and HCN burn to steam (and carbon dioxide or
nitrogen) at their lower heating values, and ethanol burns over its pool.
`content/lib/fuel_burns.luau` holds the numbers. Each fuel has two rules:

- **Lit** (`*_fire`): a spark, the `alight` latch of
  `content/lib/ignition.luau`, starts it at any temperature its window
  allows. Only a tile takes the latch.
- **Self-lit** (`content/reactions/autoignition/`): at its autoignition
  temperature it burns with no spark, in a tile, a pipe, a machine or a
  sealed vessel, wherever the fuel and the oxygen each stand at 0.4 kPa.

| fuel | lights itself at |
| --- | --- |
| ethanol vapor | 638 K |
| ethane | 778 K |
| methane | 813 K |
| hydrogen cyanide | 813 K |
| hydrogen | 847 K |

A mix that is both lit and hot burns once: the self-lit rule yields to the
latch, and a self-lit flame sets the latch on its own tile. A burning vessel
strains or bursts by its own `failure` rating; a corked bottle has none and
holds. The temperature is the mixed gas's, so 1100 K methane vented into a
cold room does not light. Grass and moss only take a flame: a solid's
autoignition point depends on how it is piled and for how long it is heated,
so there is no one figure to port. Plasma fire asks for no latch.

`hydrogen_fire` is 2 H2 + O2 → 2 H2O, 241.83 kJ per mole of hydrogen. The
electrolyzer's price follows from that and from what water holds at its own
temperature (`content/lib/matter/water_energy.luau`): 287.1 kJ/mol at 298 K,
where the measured figure is 285.83. No temperature of water, ice or fire
returns more than the split cost, and a 1500 K fire returns about 2 % less
(`tests/chemistry/ignition/hydrogen_fire_test.luau`).

## Equipment and products

A route needs the `chem_dispenser`, the reaction chamber (`chem_heater`),
the `chem_packager`, vessels, catalysts and a gas canister charged with CO2
and hydrogen. Use the sealed 2 L lab flask for synthesis; an ordinary beaker
is sufficient downstream. Hydrogen is not on the dispenser
(`content/machines/chem_dispenser.luau`): permanent gases come off a
canister. Hold the flask and use it on the canister; a valve stroke
transfers at most 2 mol of gas, so charge it three times to obtain a useful
batch, then add 0.025 mol synthesis catalyst and set the reaction chamber to
460 K. Keep the valve closed while charging and heating; open it after
cooling to pour. For resin, leave the batch in the flask, add 0.05 mol
polymer catalyst, heat to 370 K, and dock the flask in the packager to
recover the solid product.

The packager recovers pure solid products while leaving liquid catalysts
and water in the vessel. A resin pellet contains 0.1 mol of polymer resin;
a plastic sheet uses the same amount. A toner cartridge uses 0.025 mol of
toner and supplies 30 printing charges. Other solids prevent packaging.

The toner batch takes 0.1 mol resin, 0.025 mol carbon, and 0.025 mol wax.
Resin pellets provide a shortcut to the binder; making resin from naphtha
remains available. Naphtha and both dedicated catalysts are dispenser
substances so the gas route is optional during a short round.

## Model boundary

The gas route combines CO2 conversion and hydrocarbon synthesis into one
selective reaction. Real processes use catalyst beds and separate their
products; this lab abstracts both selectivity and processing temperatures.
The inspiration is the [ARPA-E CO2-to-olefins fuel pathway](https://arpa-e.energy.gov/programs-and-initiatives/search-all-projects/echo-fuels-electrified-co2-hydrogenation-olefins-liquid-hydrocarbon-fuels).
The resin, wax, and toner amounts are bookkeeping units for mixtures, not
claims that these materials are single molecules.
