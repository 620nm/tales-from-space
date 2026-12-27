local clock = require("@helpers/clock")
local composition = require("@helpers/composition")
local conduit_channels = require("@helpers/conduit_channels")
local deck = require("@helpers/deck_adapter")
local ui_controls = require("@helpers/ui_controls")
local vessel = require("@helpers/vessel")
local wire_tile = require("@helpers/wire_tile")

-- Cable support comes from the installed catwalk, which remains unsealed.
t.world([==[(
    name: "EVA cable support",
    legend: {
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
        's': (composition: (substrate: Named("space"))),
        'l': (composition: (substrate: Named("space"), components: [(component: "lattice")])),
        'c': (composition: (substrate: Named("space"), components: [(component: "catwalk")])),
        '_': (composition: ()),
    },
    levels: [
        (
            rows: ["#####", "#slc#", "#...#", "#####"],
            structures: [(2, 2, "player_spawn")],
            items: [(1, 2, "cable_coil")],
        ),
    ],
    roof: [
        ".....",
        ".___.",
        ".....",
        ".....",
    ],
    environment: (gravity_m_s2: Exact(9.80665)),
)]==], 7)
local player = t.join()
t.tick()
t.click(player, 1, 2, assert(t.target_at(player, 1, 2, "cable_coil")))
t.run_ticks(2)
assert(t.hands(player).held == "cable_coil")
t.use_self(player)
t.run_ticks(2)
t.use_self(player)
t.run_ticks(2)
t.click_turf(player, 1, 1)
t.run_seconds(1.5)
assert(conduit_channels.at(1, 1, "power") == "", "bare Space cannot support cable")
t.click_component(player, 2, 1, assert(t.component_instance(2, 1, "lattice")))
t.run_seconds(1.5)
assert(conduit_channels.at(2, 1, "power") == "", "lattice cannot support cable")
assert(t.is_breached(3, 1), "the catwalk does not seal its Space substrate")
assert(t.exposed(3, 1), "the catwalk stays exposed to open sky")
t.click_component(player, 3, 1, assert(t.component_instance(3, 1, "catwalk")))
t.run_seconds(1.5)
assert(conduit_channels.at(3, 1, "power") == "l1", "the catwalk supports the selected cable channel")
assert(t.is_breached(3, 1), "installing cable does not seal the catwalk")
assert(t.exposed(3, 1), "cable installation does not close exposure")
assert(assert(t.composition(3, 1)).substrate == "space", "the catwalk retains its explicit substrate")

local BRIDGE = [==[(
    name: "EVA supported runs",
    legend: {
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
        'c': (composition: (substrate: Named("space"), components: [(component: "catwalk")])),
        '_': (composition: ()),
    },
    levels: [
        (
            rows: ["#####", "#.c.#", "#...#", "#####"],
            structures: [(2, 2, "player_spawn")],
            items: [(1, 2, "%s")],
            conduits: [%s],
        ),
    ],
    roof: [
        ".....",
        ".._..",
        ".....",
        ".....",
    ],
    environment: (gravity_m_s2: Exact(9.80665)),
)]==]

local independent = deck.run("power", 2, 1, "l1", "cable", 15)
    .. deck.run("power", 2, 1, "l2", "cable", 15)
    .. deck.run("power", 2, 1, "l3", "cable", 15)
    .. deck.run("pipe", 2, 1, "l3", "standard", 15)
for _, item in { "wirecutters", "floor_tile" } do
    t.world(string.format(BRIDGE, item, independent), 7)
    player = t.join()
    t.tick()
    local catwalk = assert(t.component_instance(2, 1, "catwalk"))
    assert(t.exposed(2, 1), "the supported bridge starts exposed")
    local pipe = assert(t.conduit_instance(2, 1, "pipe", "l3"))
    local cables: { [number]: boolean } = {}
    for _, channel in { "l1", "l2", "l3" } do
        cables[assert(t.conduit_instance(2, 1, "power", channel))] = true
    end
    t.click(player, 1, 2, assert(t.target_at(player, 1, 2, item)))
    t.run_ticks(2)
    t.click_component(player, 2, 1, catwalk)
    t.run_ticks(2)
    assert(t.component_instance(2, 1, "catwalk") == nil, "the chosen catwalk component is removed")
    assert(t.conduit_instance(2, 1, "pipe", "l3") == pipe, "the independent pipe retains its identity")
    if item == "wirecutters" then
        assert(t.exposed(2, 1), "cutting the catwalk leaves the space tile exposed")
        assert(composition.bare(2, 1, "space"), "cutting the catwalk reveals its retained Space")
        assert(conduit_channels.at(2, 1, "power") == "", "all unsupported cable channels leave together")
        local removed = t.ledger_rows("ConduitRemoved")
        assert(#removed == 3, "each dependent cable removal is attributed")
        local tick = removed[1].tick
        for _, row in removed do
            local instance = ui_controls.number(ui_controls.record(row.target).instance)
            assert(cables[instance], "each removal names a cable that the catwalk supported")
            cables[instance] = nil
            assert(row.tick == tick, "the dependent removals occur in one transaction tick")
            assert(ui_controls.record(row.actor).kind == "player", "the cutter user owns every dependent removal")
        end
    else
        assert(composition.matches(2, 1, { "station_base" }), "a tile replaces the catwalk with a base")
        assert(t.exposed(2, 1), "the replacement station base does not imply a roof")
        assert(not t.is_breached(2, 1), "the replacement base seals the retained Space")
        assert(t.set_roof_composition(2, 1, "plating"), "installing a roof cap seals the top level")
        assert(not t.exposed(2, 1), "the roof cap closes top-level exposure")
        assert(conduit_channels.at(2, 1, "power") == "l1,l2,l3", "the new support preserves every valid cable")
        for _, channel in { "l1", "l2", "l3" } do
            assert(cables[assert(t.conduit_instance(2, 1, "power", channel))], "replacement preserves cable identity")
        end
        assert(#t.ledger_rows("ConduitRemoved") == 0, "a supported replacement removes no conduits")
    end
end

-- A shared fitting cannot leave pipe stubs behind when its cables lose support.
t.world(string.format(BRIDGE, "wirecutters", deck.runs(2, 1, "spine", 2)), 7)
player = t.join()
t.tick()
t.click(player, 1, 2, assert(t.target_at(player, 1, 2, "wirecutters")))
t.run_ticks(2)
t.click_component(player, 2, 1, assert(t.component_instance(2, 1, "catwalk")))
t.run_ticks(2)
assert(composition.bare(2, 1, "space"), "the catwalk is gone")
assert(conduit_channels.at(2, 1, "power") == "", "the fitting loses all three cables")
assert(conduit_channels.at(2, 1, "pipe") == "", "the fitting loses all five pipes")
assert(#t.ledger_rows("ConduitRemoved") == #deck.members, "each member of the fitting is accounted for")

-- Piping fixtures fasten onto catwalks (via wrench or RPD) and stack across pipe
-- layers while keeping Space unsealed; bare Space and lattice still refuse them.
t.world(
    [==[(
    name: "EVA piping fixtures",
    legend: {
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
        's': (composition: (substrate: Named("space"))),
        'l': (composition: (substrate: Named("space"), components: [(component: "lattice")])),
        'c': (composition: (substrate: Named("space"), components: [(component: "catwalk")])),
        '_': (composition: ()),
    },
    levels: [
        (
            rows: [
                "#######",
                "#slccc#",
                "#.....#",
                "#######",
            ],
            structures: [
                (2, 2, "player_spawn"),
            ],
            items: [
                (1, 2, "wrench"),
                (2, 2, "rpd"),
                (2, 1, "connector_port_fitting"),
                (3, 1, "connector_port_fitting"),
            ],
            conduits: [
                (x: 4, y: 1, conduit: "pipe", channel: "l3", kind: "standard", facing: 15),
                (x: 3, y: 1, conduit: "pipe", channel: "l2", kind: "standard", facing: 15),
                (x: 5, y: 1, conduit: "pipe", channel: "l2", kind: "standard", facing: 15),
                (x: 3, y: 1, conduit: "pipe", channel: "l4", kind: "standard", facing: 15),
                (x: 5, y: 1, conduit: "pipe", channel: "l4", kind: "standard", facing: 15),
            ],
        ),
    ],
    roof: [
        ".......",
        "._____.",
        ".......",
        ".......",
    ],
    environment: (gravity_m_s2: Exact(9.80665)),
)]==],
    7
)

local function step_dir(actor: number, dir: "north" | "south" | "east" | "west"): ()
    t.move(actor, dir)
    t.run_ticks(5)
end

local function pick_dial(actor: number, key: string, label: string): string
    local data = ui_controls.record(ui_controls.state(actor).data)
    for _, dial in ui_controls.rows(data.dials) do
        if dial.key == key then
            for _, opt in ui_controls.rows(dial.options) do
                if opt.label == label then
                    return ui_controls.text(opt.value)
                end
            end
        end
    end
    error("no " .. key .. " choice labeled " .. label)
end

local function set_dial(actor: number, key: string, label: string): ()
    ui_controls.press(actor, "/dial/" .. key .. "/" .. pick_dial(actor, key, label))
    t.tick()
end

local function offers_build(actor: number, target: SpecActionTarget): boolean
    for _, action in t.action_hints(actor, target) do
        if action.id == "build_pipe" then
            return true
        end
    end
    return false
end

local tech = t.join()
t.tick()

-- Loose fittings fasten with a wrench on catwalks, never on bare lattice.
t.click(tech, 1, 2, assert(t.target_at(tech, 1, 2, "wrench")))
t.run_ticks(2)
assert(t.hands(tech).held == "wrench", "wrench in hand")

t.click(tech, 2, 1, assert(t.target_at(tech, 2, 1, "connector_port_fitting")))
t.run_seconds(2.5)
assert(t.structure_at(2, 1) == nil, "loose fitting does not fasten on bare lattice")

t.click(tech, 3, 1, assert(t.target_at(tech, 3, 1, "connector_port_fitting")))
t.run_seconds(2.5)
local port = t.structure_at(3, 1)
assert(port ~= nil and port.id == "connector_port", "loose fitting fastens on a catwalk")
assert(t.is_breached(3, 1), "fastening a fixture does not seal the catwalk's Space substrate")
assert(t.exposed(3, 1), "fastening a fixture keeps the catwalk exposed to open sky")

-- Switch to the RPD: verify Space and lattice refuse over-tile and subfloor fixtures.
t.swap_hands(tech)
t.click(tech, 2, 2, assert(t.target_at(tech, 2, 2, "rpd")))
t.run_ticks(2)
assert(t.hands(tech).held == "rpd", "RPD in hand")
t.use_self(tech)
t.tick()

local rpd_ticks = clock.deadline_ticks(0.4) + 4
local space_target: SpecActionTarget = { Turf = wire_tile.at(1, 1) }
local lattice_target: SpecActionTarget = {
    Component = {
        tile = wire_tile.at(2, 1),
        instance = assert(t.component_instance(2, 1, "lattice")),
    },
}

set_dial(tech, "recipe", "Temperature Pump")
assert(not offers_build(tech, space_target), "over-tile fixture is not offered on Space")
assert(not offers_build(tech, lattice_target), "over-tile fixture is not offered on lattice")
t.click_turf(tech, 1, 1)
t.run_ticks(rpd_ticks)
assert(t.structure_at(1, 1) == nil, "over-tile fixture does not build on Space")
t.click_component(tech, 2, 1, assert(t.component_instance(2, 1, "lattice")))
t.run_ticks(rpd_ticks)
assert(t.structure_at(2, 1) == nil, "over-tile fixture does not build on lattice")

set_dial(tech, "recipe", "Layer Adapter")
assert(not offers_build(tech, space_target), "underfloor fixture is not offered on Space")
assert(not offers_build(tech, lattice_target), "underfloor fixture is not offered on lattice")
t.click_turf(tech, 1, 1)
t.run_ticks(rpd_ticks)
assert(t.structure_at(1, 1) == nil, "subfloor fixture does not build on Space")
t.click_component(tech, 2, 1, assert(t.component_instance(2, 1, "lattice")))
t.run_ticks(rpd_ticks)
assert(t.structure_at(2, 1) == nil, "subfloor fixture does not build on lattice")

-- Stack two inline temperature pumps on l2 and l4 on the same catwalk tile
-- (first via the catwalk component, second by clicking the first pump) while
-- leaving the crossing l3 pipe untouched.
step_dir(tech, "east") -- (3, 2)
step_dir(tech, "east") -- (4, 2)

set_dial(tech, "recipe", "Temperature Pump")
set_dial(tech, "layer", "2")
t.click_component(tech, 4, 1, assert(t.component_instance(4, 1, "catwalk")))
t.run_ticks(rpd_ticks)
local pump_l2 = assert(t.target_at(tech, 4, 1, "temperature_pump"), "l2 pump built on catwalk")
assert(bit32.band(assert(t.conduit_joined(3, 1, "pipe", "l2")), 4) ~= 0, "west l2 pipe joins l2 pump")
assert(bit32.band(assert(t.conduit_joined(5, 1, "pipe", "l2")), 8) ~= 0, "east l2 pipe joins l2 pump")

set_dial(tech, "layer", "4")
t.click(tech, 4, 1, pump_l2)
t.run_ticks(rpd_ticks)
assert(bit32.band(assert(t.conduit_joined(3, 1, "pipe", "l4")), 4) ~= 0, "west l4 pipe joins stacked l4 pump")
assert(bit32.band(assert(t.conduit_joined(5, 1, "pipe", "l4")), 8) ~= 0, "east l4 pipe joins stacked l4 pump")
assert(conduit_channels.at(4, 1, "pipe") == "l3", "crossing l3 pipe remains intact under stacked pumps")

-- Live plumbing across catwalks transfers gas into Space; plating or cutting a
-- catwalk beneath a standing piping fixture preserves the fixture (cutting only
-- removes unsupported power cables).
t.world(
    [==[(
    name: "EVA catwalk plumbing",
    legend: {
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
        'c': (composition: (substrate: Named("space"), components: [(component: "catwalk")])),
        '_': (composition: ()),
    },
    levels: [
        (
            rows: [
                "######",
                "#cccc#",
                "#....#",
                "#....#",
                "######",
            ],
            structures: [
                (1, 3, "player_spawn"),
                (1, 1, "connector_port"),
                (1, 2, "canister", { "blend": "canister_air", "open": false }),
                (3, 1, "passive_vent"),
                (4, 1, "manual_valve"),
            ],
            items: [
                (1, 3, "floor_tile"),
                (2, 3, "wrench"),
                (4, 3, "wirecutters"),
            ],
            conduits: [
                (x: 2, y: 1, conduit: "pipe", channel: "l3", kind: "standard", facing: 15),
                (x: 4, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            ],
        ),
    ],
    roof: [
        "......",
        ".____.",
        "......",
        "......",
        "......",
    ],
    blends: {
        "canister_air": (rows: [("o2", 392.86967015394526), ("n2", 1477.93828296008)], temperature_k: 293.15, amount: per_m3),
    },
    environment: (gravity_m_s2: Exact(9.80665)),
)]==],
    7
)

local plumber = t.join()
t.tick()
t.click(plumber, 1, 3, assert(t.target_at(plumber, 1, 3, "floor_tile")))
t.run_ticks(2)
assert(t.hands(plumber).held == "floor_tile", "floor tile stowed in first hand")
t.swap_hands(plumber)
t.click(plumber, 2, 3, assert(t.target_at(plumber, 2, 3, "wrench")))
t.run_ticks(2)
assert(t.hands(plumber).held == "wrench", "wrench in hand for canister docking")

step_dir(plumber, "north") -- (1, 2), shoving canister onto catwalk connector port (1, 1)
assert(vessel.canister_pressure(1, 1) ~= nil, "canister shoved onto catwalk connector port")
t.click(plumber, 1, 1, assert(t.target_at(plumber, 1, 1, "canister")))
t.run_ticks(2)
local docked = t.structure_at(1, 1)
assert(docked ~= nil and docked.id == "canister" and docked.state == "anchored", "canister fastens onto catwalk port")

local before_kpa = assert(vessel.canister_pressure(1, 1))
t.run_seconds(3)
local after_kpa = assert(vessel.canister_pressure(1, 1))
assert(
    after_kpa < before_kpa - 100.0,
    "canister vents through catwalk connector, pipe, and passive vent: "
        .. tostring(before_kpa)
        .. " -> "
        .. tostring(after_kpa)
)

step_dir(plumber, "east") -- (2, 2)
t.swap_hands(plumber)
assert(t.hands(plumber).held == "floor_tile", "floor tile in hand")
t.click_component(plumber, 3, 1, assert(t.component_instance(3, 1, "catwalk")))
t.run_ticks(2)
assert(composition.matches(3, 1, { "station_base" }), "floor tile plates the catwalk beneath the vent")
local surviving_vent = t.structure_at(3, 1)
assert(surviving_vent ~= nil and surviving_vent.id == "passive_vent", "plating the catwalk preserves its piping fixture")

-- Cutting the catwalk under a standing valve removes the catwalk and power
-- cable while leaving the piping fixture installed.
t.drop(plumber)
t.run_ticks(2)
step_dir(plumber, "south") -- (2, 3)
step_dir(plumber, "east") -- (3, 3)
t.click(plumber, 4, 3, assert(t.target_at(plumber, 4, 3, "wirecutters")))
t.run_ticks(2)
assert(t.hands(plumber).held == "wirecutters", "wirecutters in hand")
step_dir(plumber, "north") -- (3, 2)
t.click_component(plumber, 4, 1, assert(t.component_instance(4, 1, "catwalk")))
t.run_ticks(2)
assert(composition.bare(4, 1, "space"), "cutting the catwalk reveals its Space substrate")
assert(conduit_channels.at(4, 1, "power") == "", "unsupported power cable leaves with the catwalk")
local surviving_valve = t.structure_at(4, 1)
assert(surviving_valve ~= nil and surviving_valve.id == "manual_valve", "cutting the catwalk leaves its piping fixture installed")

-- M8: `life_support_power_unit` fittings fasten onto catwalks with a wrench and
-- continue refusing bare lattice.
t.world(
    [==[(
    name: "EVA LSPU catwalk fitting",
    legend: {
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
        'l': (composition: (substrate: Named("space"), components: [(component: "lattice")])),
        'c': (composition: (substrate: Named("space"), components: [(component: "catwalk")])),
        '_': (composition: ()),
    },
    levels: [
        (
            rows: [
                "#####",
                "#lc.#",
                "#...#",
                "#####",
            ],
            structures: [
                (2, 2, "player_spawn"),
            ],
            items: [
                (2, 2, "wrench"),
                (1, 1, "life_support_power_unit_fitting"),
                (2, 1, "life_support_power_unit_fitting"),
            ],
        ),
    ],
    roof: [
        ".....",
        ".__..",
        ".....",
        ".....",
    ],
    environment: (gravity_m_s2: Exact(9.80665)),
)]==],
    7
)

local electrician = t.join()
t.tick()
t.click(electrician, 2, 2, assert(t.target_at(electrician, 2, 2, "wrench")))
t.run_ticks(2)
assert(t.hands(electrician).held == "wrench", "wrench in hand for LSPU fitting")

t.click(electrician, 1, 1, assert(t.target_at(electrician, 1, 1, "life_support_power_unit_fitting")))
t.run_seconds(2.5)
assert(t.structure_at(1, 1) == nil, "LSPU fitting does not fasten on bare lattice")

t.click(electrician, 2, 1, assert(t.target_at(electrician, 2, 1, "life_support_power_unit_fitting")))
t.run_seconds(2.5)
local lspu = t.structure_at(2, 1)
assert(lspu ~= nil and lspu.id == "life_support_power_unit", "LSPU fitting fastens onto a catwalk")
assert(t.is_breached(2, 1), "fastening an LSPU does not seal the catwalk's Space substrate")
assert(t.exposed(2, 1), "fastening an LSPU keeps the catwalk exposed to open sky")
