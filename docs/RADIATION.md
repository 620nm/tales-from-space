# Radiation

Ionizing radiation kinds, shielding materials, radioactive substance chains,
surface-film contamination defaults, and every place this pack intentionally
departs from real-world physics.

Engine contracts live in the engine's `docs/radiation.md` and its children
(`schemas.md`, `shielding-and-films.md`, `scripting.md`, `field-solver.md`).
Upstream parity against tgstation and SS14 lives in
[docs/radiation/parity.md](radiation/parity.md); interactive verification runs
in [maps/radiation_demo.ron](../maps/radiation_demo.ron).
Files: `content/radiations.luau`, `content/surface_films.luau`,
`content/substances/radioactive/{uranium,uf6,radium,radon,polonium,lead,tritium,tritiated_water}.luau`,
`content/substances/{helium,water}.luau`,
`tests/radiation/substances_decay_test.luau`.

## Departures from reality

Every intentional tuning or simplification in this pack is listed here with
its real-world figure and source beside the pack value. Tuned files cite
their row below; downstream shielding, sickness, and reaction files append
any further departures here.

| Subject | Real figure (source) | Pack value | Why |
|---|---|---|---|
| `uf6` / `uranium` half-life and thermal power | U-238 `t_1/2 = 4.468e9 yr` (`1.410e17 s`), `~3.0e-6 W/mol` (NNDC/ENSDF) | `362.0 yr` (`1.1422851e10 s`) at real `Q = 4.270 MeV` -> `25.0 W/mol` | Uranium stays hotter than life so canisters and cascade halls pose a storeroom thermal hazard over minutes to hours. |
| `uf6` / `uranium` gamma share | Bare U-238 `~7.4e-6` (`49.55 keV` at `0.064%`); with Th-234/Pa-234m `~2.5e-3` (NNDC/ICRP 107) | `emissions.gamma = 0.00002` (`20 ppm`) | A `40 mol` UF6 canister reads `17.6 mGy/h` bare (`~15 mGy/h` through steel) at `1 m` — audible on a Geiger counter instead of a lethal `7.7 Gy/h` at `1%`. |
| `radium` secular-equilibrium lumping | Fresh Ra-226 emits `4.87 MeV` alpha and `0.0067 MeV` gamma until Rn-222/Pb-214/Bi-214 grow in over ~25 d (NNDC/ICRP 107) | `27.0 MeV` chain Q-value and `1.765 MeV` gamma (`0.0654`) lumped into `radium` | `1 g` Ra-226 reads `9.04-9.11 mGy/h` at `1 m` immediately (within `11.2%` of the `8.2 mGy/h` aged-radium benchmark) without waiting weeks in-round. |
| Elided heavy-chain daughters & isotope species lumping | 14 steps from U-238 to Pb-206 (`205.97 g/mol`); tritium decays to He-3 (`3.016 g/mol`) (NNDC, IUPAC) | `uranium`/`uf6 -> radium -> radon -> polonium -> lead` (`207.2 g/mol`); both He-4 and He-3 land in `helium` (`4.0026 g/mol`) | Keeps the roster playable without ten short-lived intermediates while conserving alpha/helium counts (`3+1+3+1 = 8 He` from U-238 to Pb). |
| Pure-alpha simplification (`polonium`, `radon`) | Po-210 has `0.0012%` `803 keV` gamma; Rn-222 has `0.076%` `510 keV` gamma (NNDC/ENSDF) | `gamma` omitted (`alpha` only) | Ensures sealed vessels of `polonium` or `radon` read exact `0` outside at any fill, isolating the pure internal alpha hazard. |
| Single-band `beta`, `gamma`, and `neutron` kinds | Betas span `18.6 keV` (tritium, ~6 mm air) to `>3 MeV`; gammas span keV–MeV; neutrons span thermal–fast (NIST ESTAR/XCOM, ENDF/B) | One band per kind: `beta` `8.2 m2/kg` (`0.25 MeV` Katz-Penfold), `gamma` `1.0 MeV`, `neutron` `1-2 MeV` fission | Compact 4-kind roster: sealed glass (`>= 2 mm`) and steel stop `beta` completely while open-air `tritium` remains detectable up close. |
| `tritium` `cv`, fire numbers, and `T2O` molar mass | Real `T2` `cv ≈ 20.8 J/(mol*K)` (NIST-JANAF); real `T2O` `22.031 g/mol` (IUPAC); real tritium burns as hydrogen | `tritium` keeps tg `cv = 10.0` and tg fire/supersaturated-burn tuning; `tritiated_water` uses `22.0 g/mol` | Preserves tg's runaway supersaturated-fire thermodynamics and exact `2 T2 (6.0) + O2 (32.0) -> 2 T2O (22.0)` mass balance. |
| Fictional `plasteel` shielding | Alloy does not exist in reality | `mu/rho` and `mu_en/rho` modeled as a 50/50 Fe-W composite (NIST XCOM) | Provides a physically grounded dense-alloy shielding profile beside `steel` and `lead`. |
| Corners cast sharp shadows | Real photons Compton-scatter around wall corners (skyshine / corner scatter of a few percent) | Straight center-to-center 3D DDA rays with no multi-scatter bounce | Deterministic `< 2 ms` field solver (the engine's `docs/radiation/field-solver.md`). |
| Biological retention (`metabolism_rate = 0`) | Real biological half-lives span days (`T2O` ~10 d, Po-210 ~50 d) to decades (Ra-226) (ICRP 134/137) | `metabolism_rate = 0` on all radioactive substances and `lead` / `helium` | Prevents the 2 s metabolism pass from silently deleting internal isotope moles before treatment or chelation removes them. |
| Radiation suit and hood gamma/neutron resistance (`rad_suit`, `rad_hood`) | 1.0 mm Pb-equivalent leaded garment (`11.3 kg/m2` Pb + backing) stops alpha/beta completely but attenuates `1.0 MeV` gamma by only `~10.6%` and fast neutrons by `~5.2%` (NIST XCOM, ENDF/B) | Real-mass `shielding` (`lead 11.3`, `cloth 2.5`, `plastic 2.0 kg/m2`) plus `resistance.kinds = { gamma = { factor = 0.12 }, neutron = { factor = 0.50 } }` (~`89.3%` local gamma cut; `~62.5%` suit, `~17.9%` hood, `~80.3%` both) | Makes dedicated radiological gear worth wearing against 1 MeV gamma sources (Ruling 3) while keeping non-zero leak-through. |
| Human biological repair half-life (`repair_half_life_s`) | Sublethal repair spans hours (~1–4 h); tissue repopulation spans days to weeks (UNSCEAR / ICRP 118) | `1200 s` (`20 min`) scaled by `metabolism` capacity (`content/lib/medical/radiation_sickness.luau`) | Compresses recovery into a shift so 1 min (~98% retained) vs 60 min (~42% retained) at equal total dose clearly diverge. |
| ARS symptom onset and progression (`1 / 2 / 4 / 8 Sv`) | Clinical ARS has a latent phase of hours–days before epilation, burns, and marrow failure; LD50 ~4–4.5 Sv (ICRP 118 / IAEA) | Immediate onset at `1.0 / 2.0 / 4.0 / 8.0 Sv` burden with rapid `mob.life` progression (minutes at 4 Sv, seconds at 8 Sv); 70 kg ICRP Reference Man mass | Preserves clinical ordering while letting players read symptoms (never raw Sv) and reach medbay within a round. |
| Radioactive gas inhalation uptake (`INHALE_RULES`) | Inhaled `T2O` absorbs ~99%, `Rn-222` + progeny ~30–50%, elemental `T2` ~0.01% (ICRP 134 / 137) | `tritium = 0.5`, `radon = 0.5`, `tritiated_water = 0.9` (`content/lib/breathing.luau`) | Makes open-air `tritium` leaks a real internal beta inhalation hazard alongside `radon` and `tritiated_water`. |
| Potassium iodide (`potassium_iodide`) general radioprotection | Real KI only blocks radioactive iodine-131 uptake in the thyroid and offers zero protection against whole-body gamma or alpha/beta exposure (WHO / FDA) | Active KI halves ongoing external and internal dose rates (`radiation.dose` transform, 6 s window) and clears `0.06 Sv` burden per 2 s pass (`content/substances/medicine/potassium_iodide.luau`) | Makes KI broadly useful across the pack's non-iodine isotope roster without adding thyroid iodine-131 kinetics. |
| Prussian blue (`prussian_blue`) systemic repair acceleration | Real Prussian blue binds monovalent Cs-137 and Tl-201 in the GI tract rather than repairing acute tissue burden (FDA / IAEA) | Accelerates acute burden clearance (`0.22 Sv` per 2 s pass) and toxin recovery, with liver wear above `0.15 mol` (`content/substances/medicine/prussian_blue.luau`) | Provides an active medbay recovery drug for severe 4-6 Sv ARS alongside `pentetic_acid` chelation. |
| Pentetic acid (`pentetic_acid`, DTPA) broad conserved chelation | Real Ca/Zn-DTPA chelates transuranic actinides (Pu, Am, Cm) over hours-days into urine without clearing radium or tritium (FDA / NCRP 161) | Clears up to `0.005 mol` per 2 s pass of all 7 pack radioisotopes out of circulation into an open held/in-reach waste vessel or onto the floor tile via `sim.matter.transfer` (`content/substances/medicine/pentetic_acid.luau`) | Removes internal radioisotopes within a shift while conserving 100% of moles and leaving excreted waste physically radioactive wherever it lands. |
| Decontamination shower (`shower`) | Real showers only remove external surface contamination; tgstation's `/obj/machinery/shower` self-refills and grants washing regen (`code/game/objects/structures/shower.dm`) | Wall-mounted unary `l1` piped fixture (`0..50 L/min`, default `10 L/min`; optional inline heater default OFF / `40 C`, `1..99 C`); washes `80%/s` surface film into floor runoff and adjacent `floor_drain`; contaminated supply sprays `25%` onto bathers; zero dose pause or healing | Enforces mass conservation (no phantom water, waste goes to plumbing) and keeps radiation harm separate from surface decontamination. |
| Radiation storm sky flux (`content/weathers/radiation_storm.luau`) | Severe solar particle events deliver `~1-100 mSv/h` in free space (NOAA / NASA) | `gamma = 32.0`, `beta = 2.0 W/m2` (`0.118 Sv/s` open vacuum, `0.097 Sv/s` open air; `0.048 / 0.019 / 0.0074 Sv/s` under `roof_membrane` and 1-2 steel decks) | Compresses an orbital storm into a ~1-2 min shift event where staying outdoors causes acute ARS while roofs attenuate visibly and shelters protect crew. |
| Radioactive nebula environment (`content/environments/radioactive_nebula.luau`) | Deep-space galactic cosmic rays deliver `~0.5-1 mSv/day` (ICRP 123) | Persistent `gamma = 1.0`, `neutron = 0.003 W/m2` (`3.79 mSv/s` open EVA, `2.08 / 0.99 / 0.52 mSv/s` under roof and 1-2 steel decks) | Makes unshielded spacewalks hazardous over minutes while two decks of steel hold interior steady-state burden (`0.89 Sv`) below the `1.0 Sv` ARS threshold. |
| Designated shelter area tag (`radiation_shelter`, `content/area_tags.luau`) | Physical shielding scales solely with real areal mass | `resistance = { all = { factor = 0.0 } }`, `affects_transit = false` | Guarantees tagged emergency shelters protect occupants from external radiation regardless of overhead roof mass (Ruling 3). |
| Uranium ore, sheets, and structures (`uranium_ore`, `uranium_sheet`, `uranium_*`, `window_uranium`) | Natural U-238 metal/ore yields `~3.0e-6 W/mol` and `<0.05 mGy/h` at contact due to `4.468e9 yr` half-life and self-absorption (NNDC / ICRP 107) | Steady `emits` (`0.008–0.25 W` gamma, `0.10–0.50 W` surface alpha -> `~7–21 mGy/h` at `1 m`); `uranium_sheet` stacks saturate via 1D slab self-shielding (`tau_1 = 0.007899 * 284`, `50` sheets `~1.12x` one sheet; `content/lib/radiation/uranium_and_leak.luau`) | Matches the pack's hotter-than-life uranium fuel so uranium walls, doors, windows, floors, and ore read as real hazards beside their high-Z shielding while stacked sheets avoid linear pocket-bomb scaling. |
| Radiation leak incident (`lunatic/tfs:radiation_leak_event`) | Random mechanical failures occur on a shift scheduler | Staff-triggered `staff_action` (`tfs_staff.weather`) repaired with a `wrench` or lit `welder` | Pack has no random event scheduler yet; staff trigger leaks directly until a scheduler lands. |
| Plasma gamma radiolysis (`content/reactions/plasma_radiolysis.luau`) | Fictional plasma has no real radiolysis G-value | `1.0 plasma:gas -> 1.0 tritium:gas` (`moles_per_joule = 5e-4`, `-1000 J/mol` endothermic) | Turns bright gamma (`100 kW`–`1 MW` at `1 m`) into visible multi-pass tritium breeding (`0.15`–`1.46%/s`) while conserving `1:1` tank moles; matches `plasma_fire_supersaturated`'s mass departure. |
| Tritium & supersaturated plasma fire prompt gamma (`content/reactions/tritium_fire.luau`, `content/lib/radiation/fire_emit.luau`) | Conventional `2 T2 + O2 -> 2 T2O` releases `241.8 kJ/mol` heat and zero prompt gamma; supersaturated plasma synthesis is fictional (NIST, tg `reactions.dm:357`) | `tritium_fire` uses pack hydrogen LHV (`241826 J/mol`, not tg's `2.8 MJ/mol`) plus `1000 J/mol` prompt gamma; `plasma_fire_supersaturated` pulses `2000 J/mol` gamma | Preserves tg's immediate radiological flash scaling with moles burned while leaving physically beta-radioactive `tritiated_water` (`1.955 W/mol`) behind. |
| Radiological grenade (`content/items/weapons/rad_grenade.luau`) | No handheld conventional grenade produces a clean prompt gamma/neutron flash | 5 s fuse pulsing `24000 J` gamma + `35 J` fast neutrons (`~6.49 Sv` at `1 m`, `~1.61 Sv` at `2 m` open; `~0.68 Sv` behind steel `wall`, `~0.12 Sv` behind `lead_wall`) | Delivers an acute area denial hazard that makes structural shielding and radiological suits immediately decisive. |
| Hidden emitter (`content/items/electronics/hidden_emitter.luau`) | Unshielded compact 40 W gamma source would heat rapidly and need heavy shielding while stowed | Disguised relay pulsing steady `40 W` gamma (`~9.7 mSv/s` at `1 m`, `~2.4 mSv/s` at `2 m`) until opened with `screwdriver`/`wirecutters`; no traitor uplink yet (map/sandbox spawn only) | Enables covert slow-dosing sabotage detectable by Geiger counter/blame rows and attributable via server-only `lunatic/tfs:emitter_planter` and `lunatic/tfs:inspect_emitter`. |

## Kinds and shielding materials (`content/radiations.luau`)

Four kinds cover all pack sources (weighting factors from ICRP 103 Table 2
and eq. 4.3; `mu_en/rho` in soft tissue from NIST XCOM / ICRU-44 / ICRU 63):

| Kind | `w_R` | Tissue `mu_en/rho` (`m2/kg`) | `internal_outward_fraction` | Default `mu/rho` (`m2/kg`) |
|---|---:|---:|---:|---:|
| `alpha` | 20 | 0.010 | 0.00 | 120.0 |
| `beta` | 1 | 0.010 | 0.00 | 8.2 |
| `gamma` | 1 | 0.003074 | 0.50 | 0.006358 |
| `neutron` | 20 | 0.012 | 0.40 | 0.00410 |

Fourteen shared material IDs (`air`, `water`, `plastic`, `wood`, `cloth`,
`aluminium`, `glass`, `rock`, `titanium`, `steel`, `plasteel`, `lead_glass`,
`lead`, `uranium`) carry NIST XCOM `1.0 MeV` photon `mu/rho` and `mu_en/rho`,
NIST ASTAR ~5 MeV alpha stopping, Katz-Penfold `0.25 MeV` beta attenuation,
and ENDF/B / Chapman-Storrs `1-2 MeV` fast-neutron removal cross-sections.
Hydrogenous materials (`plastic` `0.01210`, `water` `0.01030 m2/kg`) shield
fast neutrons roughly ten times better per kilogram than `lead` (`0.00103`)
or `uranium` (`0.00091`). `water` sets `shielding_material = "water"` so
flooded cells shield directly by real mass.

Solver settings use `max_contributors = 8`, `min_distance_m = 0.5`,
`cutoff_gy_per_s = 1e-9` (`3.6 µGy/h`), and `absorbed_heat_threshold_j = 1e-3`.
`human` `dose.resistance` zeroes external `alpha` (`factor = 0`) to model dead
outer epidermis (`stratum corneum`, ~70 µm stopping ~5 MeV alpha even in
vacuum), while internal and skin-film alpha keep full `w_R = 20`.

## Decay chains and calibration (`content/substances/radioactive/`)

Two acyclic chains ship:

- **Uranium-radium series**: `uf6` (`-> radium + 3 fluorine + 3 helium`) and
  `uranium` (`-> radium + 3 helium`) -> `radium` (`-> radon + helium`) ->
  `radon` (`-> polonium + 3 helium`) -> `polonium` (`-> lead + helium`).
- **Tritium series**: `tritium` (`T2 -> 2 helium`) and `tritiated_water`
  (`T2O -> 2 helium + 0.5 o2`).

Key calibration checks verified by `tests/radiation/substances_decay_test.luau`
and `tests/atmos/environment/uf6_decay_test.luau`:

- **1 g `radium` (`1/226 mol`)**: `0.1582 W` total, `10.34 mW` gamma ->
  `9.04-9.11 mGy/h` (`2.51-2.53e-6 Gy/s`) at `1 m` in open air (`+10.2` to
  `+11.1%` vs `8.2 mGy/h`, inside 15%), and one quarter at `2 m`. Air stops
  its alpha and beta lines within `1 m`.
- **1 mol `tritium` (`T2`, 2 decays/molecule)**: `1.955 W` pure beta (`0.326
  W/g`). Stopped completely by glass (`>= 2 mm`) or metal vessels; when
  inhaled (`f_out = 0`), deposits `100%` of its power into body mass.
- **1 mol `polonium` (`Po-210`) / `radon` (`Rn-222`)**: pure alpha (`w_R = 20`,
  `f_out = 0`). Stopped completely by air and sealed shells; inside a body,
  `1e-6 mol` (`0.21 mg`) of `polonium` delivers `0.52 Sv/min`.
- **`uf6` (`25.0 W/mol`)**: `98.3%` alpha self-absorbs in room UF6 plus `1.7%`
  recoil prompt heat, conserving exact `25 W/mol` room heating while `20 ppm`
  gamma gives `17.6 mGy/h` bare at `1 m` for a `40 mol` canister.

## Surface films (`content/surface_films.luau`)

Conserved contamination films default to `max_moles_per_m2 = 2.0`,
`pickup_fraction = 0.25`, `touch_share_fraction = 0.30`,
`shed_per_step_fraction = 0.05`, `wash_fraction = 0.80`, `evaporates = true`,
and `surface_area_m2 = 0.5`. Clean entities carry no component and pay zero
cost; individual prototypes override or disable via `surface_film`.
`content/lib/radiation/decon.luau` scopes passive floor pickup via
`film.transfer` (`veto`) to tiles carrying radioactive condensed or suspended
matter.

## Instruments (`content/lib/radiation/instruments.luau`)

- `geiger_counter`: `2.0e5 cps/(Sv/s)` Poisson ticker (`geiger_click`, `geiger_buzz` at `>= 40 Hz`), silent/blind when off; bands `1e-6`/`1e-4`/`1e-3`/`1e-2 Sv/s`; scans target rate and surface films.
- `dose_badge`: `id`-slot cumulative shift receiver (`tracks_total = true`), `warn` at `5 mSv`, `exposed` at `50 mSv` (ICRP 103), `alt_primary` reset.
- `radiation_alarm`: wall-mounted endpoint (`warning` `1e-5 Sv/s`, `hazard` `1e-3 Sv/s`), edge-latched siren, emits `radiation.alarm`, closes linked shutters.

## Decontamination (`content/lib/radiation/decon.luau`)

- `shower`: wall-mounted unary `l1` fixture (`content/structures/atmos/shower.luau`; mapped on `l3` in `maps/radiation_demo.ron`). Click toggles spray (`0..50 L/min`, default `10 L/min`); Wrench+LMB opens configuration (`content/lib/radiation/shower_control.luau`, optional electric heater default OFF / `40 C`, `1..99 C`, billing exact `draw_w` when powered). Washes standing bodies, worn/held gear, floor items, and the fixture (`0.80`) into tile runoff and any plumbed `floor_drain` within 1 tile. Dry supply sprays nothing; contaminated supply deposits `0.25` onto bathers. Physical-only (requires `manipulation`). Never pauses or heals radiation dose.
- Wet `mop` wiping (`content/lib/vessel.luau`): transfers surface film from items, structures, or bodies into the mop (`space_cleaner` `0.95`, `water` `0.80`, dry `0`); wringing into a `mop_bucket` conserves lifted radioisotopes.

## Storms, shelters, and regions

- `radiation_storm` (`content/weathers/radiation_storm.luau`): amber-ochre sky (`#C89852`, `0.72`), `gamma = 32.0`, `beta = 2.0 W/m2`; omits air fields for space + terrestrial use. `content/lib/radiation/storm.luau` drives `warning -> ramp -> peak -> ramp_down -> clear` via round timers, notices, `status_display`, and `lunatic/tfs:radiation_storm_cycle`.
- `radioactive_nebula` (`content/environments/radioactive_nebula.luau`): space profile with persistent `gamma = 1.0`, `neutron = 0.003 W/m2` (`#C49A6C`, `0.78`).
- `radiation_shelter` (`content/area_tags.luau`): zero-factor receiver resistance (`affects_transit = false`) blocking external radiation on tagged shelter tiles.

## Uranium construction, waste barrels, and leaks (`content/lib/radiation/uranium_and_leak.luau`)

- Uranium structures (`uranium_wall`, `uranium_floor`, `uranium_window`, `window_uranium`, `uranium_door`) are installed structures carrying both high-Z uranium shielding and steady `emits`; `uranium_sheet` stacks saturate sub-linearly via 1D slab self-shielding.
- `waste_barrel` seals `water` + `tritiated_water` + solid `radium` inside a `79 kg/m2` steel drum; breaching (`crowbar`, lit `welder`, or melee strike) conserves 100% of moles across floor runoff/dust and an exterior surface film (`sim.film.deposit(..., { from = barrel })`) that spreads by step, dust pickup, and touch.

## Radiation power (`content/lib/radiation/power.luau`)

- `radiation_collector`: `1 m2` receiver (`25%` efficiency, strict `output_w <= absorbed_w`) gated on active state + docked `plasma` tank/vessel (`0.204 mW` at `1 g` Ra-226, `1.97 kW` at `100 kW`, `19.7 kW` at `1 MW` at `1 m`); docked plasma undergoes gamma `plasma_radiolysis` to `tritium`.
- `rtg`: `0.1 mol` Po-210 (`3024.6 W` thermal -> `302.5 W` electrical at `10%` efficiency) behind `40 kg/m2` steel (`0 Sv/s` outside even in vacuum), dropping smoothly to `0 W` (`idle`) on decay.

## Fire, grenade, and sabotage hazards

- `tritium_fire` (`2 T2 + O2 -> 2 T2O`, `373.15 K` floor, divisor `2`, `241826 J/mol`) and `plasma_fire_supersaturated` pulse `1000` / `2000 J/mol` prompt gamma per `0.5 s` atmos pass (`content/lib/radiation/fire_emit.luau`), leaving radioactive `tritiated_water` vapor/puddles behind.
- `rad_grenade` (`content/items/weapons/rad_grenade.luau`): 5 s fuse pulsing `24000 J` gamma + `35 J` fast neutrons; sharply attenuated by steel/lead walls.
- `hidden_emitter` (`content/items/electronics/hidden_emitter.luau`): disguised relay (`40 W` gamma when activated), disables to `exposed` with `screwdriver`/`wirecutters`; planter recorded in server-only `lunatic/tfs:emitter_planter` + `lunatic/tfs:inspect_emitter` (no traitor uplink yet).

## Extending with mutations (genetics out of scope)

Genetics is intentionally out of scope for Tales from Space. A downstream pack
or mod that wants radiation-driven mutations layers them cleanly on the engine's
`radiation.dose` anchor or rising `at_least` body thresholds (the engine's
`docs/radiation/scripting.md` §6 and `docs/radiation/shielding-and-films.md` §3):

```luau
-- Option A: threshold-driven mutation on rising `dose_burden_sv` or `dose_lifetime_sv`.
-- In a body plan:
--   thresholds = { { id = "mutation_tier_1", property = "dose_lifetime_sv", at_least = 2.0 } }
-- A `react` handler on `body.threshold.done` (`BodyThresholdDonePayload`) fires when
-- `ev.edge == "mutation_tier_1"` (and `"mutation_tier_1_clear"` if a repairable threshold clears).

-- Option B: probabilistic roll per exposed pass on `radiation.dose` (`observe`).
local function on_dose(ev: RadiationDosePayload): ()
    if ev.canceled or ev.rate_sv_s <= 0 then
        return
    end
    local pass_sv = ev.rate_sv_s * ev.dt_s
    if pass_sv >= 0.01 and sim.random_for("mutation", ev.target) < pass_sv * 0.25 then
        -- Emit a pack-defined event (`sim.emit`) whose `react` handler grants
        -- a mutation tag or rider on `ev.target` (`observe` handlers are read-only).
    end
end
```
