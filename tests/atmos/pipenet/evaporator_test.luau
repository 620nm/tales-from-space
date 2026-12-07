local conduit_matter = require("@helpers/conduit_matter")
local dock = require("@helpers/dock")
local ui_controls = require("@helpers/ui_controls")

-- The evaporator: the same machine with no allow-list on its mouth, so
-- whatever boils in the glass goes down the line — and comes back off
-- it, which is the half Baystation12's own machine cannot do.
--
-- Bay's machine merges its produce INTO `air_contents` and never
-- draws from it
-- (`Baystation12/code/modules/reagents/Chemistry-Sublimator.dm:156`).
-- Here the vessel and the run are one body of matter split by volume
-- every atmos pass (../lunatic/docs/ATMOS.md §9), so both directions
-- are the same sentence and neither is a feature of its own.
--
-- `steam_generator_test.luau` is the sieved twin. What is here is the
-- unsieved machine, the ledger row a dock writes, and what a crewman
-- gets back when they take their beaker out again.

-- UI labels are tagged: `plain` carries display text; `keyed` carries a
-- namespaced reference and args. Assertions keep those shapes distinct.
local function near(a: number, b: number, slack: number, what: string)
    assert(math.abs(a - b) < slack, what .. ": " .. a .. " vs " .. b)
end

local function row(ui: ui_controls.Record, label: string): ui_controls.Record
    for _, r in ipairs(ui_controls.rows(ui.readouts)) do
        if ui_controls.label_reference(r.label, "structural") == label then
            return r
        end
    end
    error("missing readout: " .. label)
end

local function pipe_of(x: number, y: number, which: string)
    local held = conduit_matter.gas(x, y)
    return held and held[which] or 0.0
end

local function held_in(handle: SpecObservedTarget, key: string)
    local contents = t.contents(handle)
    assert(contents ~= nil, "that is a vessel")
    return contents[key] or 0.0
end

t.world(
    [==[(
    name: "evaporator bench",
    legend: {
        ' ': (composition: (substrate: Named("space"))),
        '.': (composition: (components: [(component: "station_base")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
        'a': (composition: (components: [(component: "station_base")])),
        'g': (composition: (components: [(component: "station_base")]), fixture: Some(Generator)),
    },
    levels: [
        (
            rows: [
                "#######",
                "#.....#",
                "#...ag#",
                "#######",
            ],
            items: [(3, 1, "beaker.ethanol")],
            conduits: [
                (x: 2, y: 1, conduit: "pipe", channel: "l3", kind: "standard", facing: 15),
                (x: 3, y: 1, conduit: "pipe", channel: "l3", kind: "standard", facing: 15),
                (x: 1, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 1, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 2, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 2, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 3, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 3, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 4, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 4, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 5, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 5, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 1, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 1, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 2, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 2, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 3, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 3, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 4, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 4, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 5, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 5, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
            ],
            structures: [(3, 1, "player_spawn"), (4, 1, "evaporator", { "pipe": "west" }), (4, 2, "apc")],
        ),
    ],

)]==],
    7
)

local p = t.join()
t.tick()

assert(assert(t.structure_at(4, 1)).id == "evaporator", "the map stood one there")
local machine = assert(t.target_at(p, 4, 1, "evaporator"))

-- ---------------------------------------------------------------
-- ANYTHING THAT BOILS, NOT JUST WATER.
--
-- Ethanol is the substance the steam generator refuses, which is the
-- point of running the same gesture on this machine: the sieve is the
-- only difference between the two files.
-- ---------------------------------------------------------------
local booze = assert(t.target_at(p, 3, 1, "beaker.ethanol"))
t.click(p, 3, 1, booze)
t.tick()
t.click(p, 4, 1, machine)
t.tick()
assert(t.hands(p).held == nil, "the beaker is in the machine")
assert(#dock.rows("beaker") > 0, "and the dock is on the record")

local charged = held_in(booze, "ethanol")
assert(charged > 0.5, "with what it shipped with: " .. charged)

t.click(p, 4, 1, machine)
t.tick()
local ui = ui_controls.record(assert(t.ui(p)))
assert(
    ui_controls.record(row(ui, "dock.vessel").value).plain == "beaker (ethanol)",
    "the panel names what is in it"
)
near(
    ui_controls.number(ui_controls.rows(ui.setpoints)[1].value),
    373.15,
    1e-9,
    "and its dial opens at water's boil"
)

ui_controls.toggle(p, "on")
t.run_ticks(2)
t.run_seconds(30)
local crossed = pipe_of(3, 1, "ethanol")
assert(crossed > 1e-4, "thirty seconds and nothing crossed: " .. crossed)
near(
    crossed + held_in(booze, "ethanol"),
    charged,
    1e-6,
    "and every mole of it is still on the books"
)

-- ---------------------------------------------------------------
-- AND YOU GET THE BEAKER BACK, WITH WHAT IS LEFT IN IT.
--
-- Bay has no eject button at all — it hangs a verb on the machine when
-- something is loaded (`:53`, `:76-95`). One button here, the same one
-- every dock in the bench family wears.
-- ---------------------------------------------------------------
local left = held_in(booze, "ethanol")
assert(left > 0.0, "the test is only interesting with some left: " .. left)
ui_controls.toggle(p, "eject")
t.run_ticks(2)
assert(t.hands(p).held == "beaker.ethanol", "the eject button hands it back")
assert(t.ledger_has("Undocked", "beaker"), "and the undock is on the record too")
near(held_in(booze, "ethanol"), left, 1e-6, "carrying exactly what was left in it")
assert(
    ui_controls.label_reference(
        row(ui_controls.record(assert(t.ui(p))), "dock.vessel").value,
        "structural"
    )
        == "dock.vessel.empty",
    "the panel agrees the slot is bare"
)

-- ...and an empty dock has no reservoir behind its mouth, so the line
-- keeps what it was given and nothing else arrives.
local parked = pipe_of(3, 1, "ethanol")
t.run_seconds(20)
near(pipe_of(3, 1, "ethanol"), parked, 1e-6, "an empty machine moves nothing")
