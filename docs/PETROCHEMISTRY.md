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

These bench recipes use dispenser supplies, bottles, gas canisters and
the reaction chamber. The rig also supplies a bulk route to polymer resin.

| product | legs | bench |
| --- | --- | --- |
| polymer resin, fuel gas, off-gas, coke | tholin slurry | [pyrolyzer](#the-pyrolyzer), 520–850 K |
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

The naphtha gas route combines reverse water-gas shift with Fischer–Tropsch
upgrading. Charge a sealed vessel with both gases and at least 0.025 mol
of synthesis catalyst, heat to 450–470 K, cool and open the valve with
self-use to pour the naphtha. The catalyst stays in the flask. For a
short round, the dispenser supplies liquid naphtha directly.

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

Acetone uses a separate oxidation step: naphtha + 2 oxygen → 2 acetone +
2 carbon + 2 water in a sealed bottle at 280–315 K, with at least 0.025 mol
of salt. This restores an oxygen-bearing input and preserves the formal
hydrocarbon atom balance. Neither the synthesis water nor its catalyst can
select acetone on their own.

## From the rig to the furnace

Load **Tholin rig** in Free Build. The northeast inlet runs under the cabin.
The yellow L3 line feeds the pyrolyzer from the Liquid Intake. Red marks
toxic gas. To reach the shore, wear the EVA suit, open your oxygen tank
and wait for each east airlock cycle to finish.

Fit the spare wired frame with its board, a cable, glass and a screwdriver.
Its L3 outlet faces south into the common feed line. Stow the head before
opening the panel with a screwdriver and prying it down with a crowbar.

Click the hatch empty-handed. Deploy into the void directly below it and
use the hand winch to step or travel continuously. Stop finishes the
current stroke. Bodies, objects, floors and map edges stop travel.
Each 1.2 s stroke leaves or retrieves one length of impassable pole.
The gauge follows the head in meters and map levels. In darkness under
liquid or under opaque slurry, a sonar scan shows floor returns, walls
and gaps around the head. Switch off the siphon before moving it.

The marks show the head tile, a cross of five or a square of nine.
On the rig, choose **To bottom** to reach slurry at Z −3. Start the
siphon briefly and switch it off. Check for **Tholin slurry** and a
700 K setpoint on the furnace before starting the element. A short draw
fills the feed line for a long run.

## The pyrolyzer

A 3 kW element meters feed from a docked vessel first, then the inlet.
The inlet faces west and the gas outlet east unless reversed. The dial
tracks the feed. A sealed vessel can receive cooled gas if the pipe is
missing. Otherwise an open outlet vents into the room.

- **Tholin slurry** uses 520–850 K and starts at 700 K. One mole cracks
  into one polymer resin, two methane, two HCN, one ammonia and two carbon.
  Their mass shares are 46.9%, 13.4%, 22.6%, 7.1% and 10.0%. Oxygenated
  slurry can ignite at 640 K. Keep oxygen out of the reactor.
- **Raw gas** carries both poisons with the methane. Keep it in a hazard
  tank. On the rig, select HCN and ammonia on the filter **before**
  turning it on. The side tank takes both poisons and the south tank
  gets methane. An open discharge can poison the crew.
- **Naphtha** uses 1000–1150 K and starts at 1100 K. Flash heating avoids
  the 480–920 K ash window. By mass, 75% becomes resin, 14% methane and
  11% carbon. Iron powder in the docked vessel charges the bed for
  methane pyrolysis into carbon and hydrogen using the high dial.
- **Coke** insulates the bed. The hot spot rises by up to 75 K and useful
  element power falls by half at the 5 mol carbon cutout. Press resin into
  0.1 mol pellets. Shut down and rake the cooled solids into a docked
  vessel to recover carbon and restore throughput.
- **Other stops** include lost power, an open bay, a 1 L drawer or a
  600 kPa furnace. Residual methane can keep reacting on iron. Above
  1000 kPa the furnace bursts.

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
