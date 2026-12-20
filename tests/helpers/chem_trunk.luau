-- Shared chemistry medicine-trunk bench fixture and gestures for the split
-- `tests/chemistry/trunk/*_test.luau` specs.
local ui_controls = require("@helpers/ui_controls")

local chem_trunk = {}

chem_trunk.NOZZLE_K = 300.0
chem_trunk.LEG = 0.05
chem_trunk.CHLORINE = 0.10

export type BenchRig = {
    player: number,
    dispenser: SpecObservedTarget,
    heater: SpecObservedTarget,
    take: (handle: SpecObservedTarget, x: number, y: number) -> (),
    dock: (machine: SpecObservedTarget, x: number, y: number) -> (),
    panel: (machine: SpecObservedTarget, x: number, y: number) -> (),
    press: (key: string) -> (),
    dial_to: (moles: number) -> (),
    eject: () -> (),
    put_down: () -> (),
}

local BENCH_TEMPLATE = [==[(
    name: "%s",
    legend: {
        ' ': (composition: (substrate: Named("space"))),
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
        'o': (composition: (components: [(component: "station_base"), (component: "floor_tiles")]), fixture: Some(Outlet)),
        'a': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        'g': (composition: (components: [(component: "station_base"), (component: "floor_tiles")]), fixture: Some(Generator)),
    },
    levels: [
        (
            rows: [
                "#####",
                "#.g.#",
                "#o..#",
                "#a..#",
                "#####",
            ],
            structures: [(2, 2, "player_spawn"), (1, 3, "apc")],
            items: [%s],
            machines: [(1, 1, "chem_dispenser"), (3, 1, "chem_heater")],
            conduits: [
                (x: 1, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 1, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 2, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 2, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 3, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 3, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 1, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 1, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 2, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 2, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 3, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 3, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 1, y: 3, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 1, y: 3, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 2, y: 3, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 2, y: 3, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 3, y: 3, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 3, y: 3, conduit: "power", channel: "l2", kind: "cable", facing: 15),
            ],
        ),
    ],
    roof: [
        ".....",
        ".....",
        ".....",
        ".....",
        ".....",
    ],
)]==]

function chem_trunk.near(a: number, b: number, slack: number, what: string)
    assert(math.abs(a - b) < slack, what .. ": " .. a .. " vs " .. b)
end

function chem_trunk.amount(handle: SpecObservedTarget, key: string): number
    local contents = assert(t.contents(handle))
    assert(contents ~= nil, "that is a vessel")
    return contents[key] or 0
end

-- Boots a medicine bench with `items_ron`, joins one crewman in the center,
-- and returns the dispenser, heater, and bench interaction helpers.
function chem_trunk.open_bench(name: string, items_ron: string): BenchRig
    t.world(string.format(BENCH_TEMPLATE, name, items_ron), 0)
    local p = t.join()
    t.tick()

    local dispenser = assert(t.target_at(p, 1, 1))
    local heater = assert(t.target_at(p, 3, 1))

    local function take(handle: SpecObservedTarget, x: number, y: number)
        t.click(p, x, y, assert(t.target_at(p, x, y, handle)))
        t.tick()
    end

    local function dock(machine: SpecObservedTarget, x: number, y: number)
        t.click(p, x, y, assert(t.target_at(p, x, y, machine)))
        t.tick()
        assert(t.hands(p).held == nil, "the vessel went into the machine")
    end

    local function panel(machine: SpecObservedTarget, x: number, y: number)
        t.click(p, x, y, assert(t.target_at(p, x, y, machine)))
        t.tick()
    end

    local function press(key: string)
        ui_controls.toggle(p, "dispense", key)
        t.run_ticks(2)
    end

    local function dial_to(moles: number)
        ui_controls.set(p, "amount", moles)
        t.run_ticks(2)
    end

    local function eject()
        ui_controls.toggle(p, "eject")
        t.run_ticks(2)
    end

    local function put_down()
        t.drop(p)
        t.tick()
    end

    return {
        player = p,
        dispenser = dispenser,
        heater = heater,
        take = take,
        dock = dock,
        panel = panel,
        press = press,
        dial_to = dial_to,
        eject = eject,
        put_down = put_down,
    }
end

return chem_trunk
