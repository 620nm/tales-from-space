local actions = require("@helpers/illness_actions")
local clock = require("@helpers/clock")
local ui_controls = require("@helpers/ui_controls")

local STOCK_X, CULTURE_X = 5, 6
local MACHINE_X, MACHINE_Y = 2, 2
local ILLNESS = 0

local MAP_SEEDED_CULTURE_COUNT = 33
local TEST_CULTURE_HOLDER_COUNT = 1025
local REGISTRY_PAGE_CAPACITY = 32
local SECOND_DISPATCH_PAGE_LIMIT = 16
local CULTURE_PAGE_COUNT =
    (TEST_CULTURE_HOLDER_COUNT + REGISTRY_PAGE_CAPACITY - 1) // REGISTRY_PAGE_CAPACITY
local HOLDER_REVISIT_SECONDS =
    (CULTURE_PAGE_COUNT + SECOND_DISPATCH_PAGE_LIMIT - 1) // SECOND_DISPATCH_PAGE_LIMIT

export type DisinfectionHarness = {
    ILLNESS: number,
    MACHINE_X: number,
    MACHINE_Y: number,
    CULTURE_X: number,
    HOLDER_REVISIT_SLACK_TICKS: number,
    go: (x: number, y: number) -> (),
    target_at: (x: number, y: number, id: string) -> SpecObservedTarget,
    take_at: (x: number, y: number, id: string) -> SpecObservedTarget,
    place_back: (x: number, y: number) -> (),
    dispense_held: (id: string, substance: string, moles: number) -> (),
    fill_at: (x: number, y: number, id: string, substance: string, moles: number) -> (),
    pour_into: (x: number, y: number, id: string) -> SpecObservedTarget,
    pour_stock: (x: number, y: number, id: string, portions: number) -> (number, number, SpecObservedTarget),
    pour_bromine: (x: number, y: number, id: string, portions: number) -> (),
    vessel_at: (x: number, y: number, id: string) -> SpecMatterVessel,
    liquid_ml: (vessel: SpecMatterVessel, name: string) -> number,
    total_liquid_ml: (vessel: SpecMatterVessel) -> number,
    potency: (vessel: SpecMatterVessel, name: string, threshold: number) -> number,
    contagion_arrivals_at: (x: number, y: number) -> number,
    contagion_events: (event: string) -> number,
    wait_until: (tick: number) -> (),
    assert_clears_on_floor: (
        x: number,
        y: number,
        target: SpecObservedTarget,
        earliest_contact: number,
        latest_contact: number
    ) -> (),
    assert_clears_held: (
        x: number,
        y: number,
        target: SpecObservedTarget,
        earliest_contact: number,
        latest_contact: number
    ) -> (),
    assert_arrived_since: (previous: number) -> (),
    assert_arrived_at_since: (x: number, y: number, previous: number) -> (),
    assert_cleared_since: (previous: number) -> (),
    verify_map_seeded_cultures: () -> (),
}

local function boot(): DisinfectionHarness
    -- 1025 carriers fill 33 pages; the 16-page dispatch cap gives each holder a
    -- three-second revisit cycle, so a one-second reset would lose every contact.
    local additional_cultures: { string } = {}
    for _ = 1, TEST_CULTURE_HOLDER_COUNT - MAP_SEEDED_CULTURE_COUNT do
        table.insert(additional_cultures, '(45, 3, "bottle.rhinovirus_culture")')
    end

    t.world(
        [==[(
    name: "sampled disinfection",
    legend: {
        ' ': (composition: (substrate: Named("space"))),
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
        'o': (composition: (components: [(component: "station_base"), (component: "floor_tiles")]), fixture: Some(Outlet)),
        'g': (composition: (components: [(component: "station_base"), (component: "floor_tiles")]), fixture: Some(Generator)),
        'a': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
    },
    levels: [
        (
            rows: [
                "##################################################",
                "#g...............................................#",
                "#o.a.............................................#",
                "#................................................#",
                "##################################################",
            ],
            structures: [(2, 1, "player_spawn"), (3, 2, "apn")],
            items: [
                (5, 2, "lab_flask"),
                (6, 2, "bottle.rhinovirus_culture"),
                (7, 2, "bottle"),
                (8, 2, "bottle"),
                (9, 2, "lab_flask"),
                (10, 2, "bottle"),
                (11, 2, "bottle"),
                (12, 2, "bottle"),
                (13, 2, "bottle"),
                (14, 2, "bottle.rhinovirus_culture"),
                (15, 3, "bottle.rhinovirus_culture"),
                (16, 3, "bottle.rhinovirus_culture"),
                (17, 3, "bottle.rhinovirus_culture"),
                (18, 3, "bottle.rhinovirus_culture"),
                (19, 3, "bottle.rhinovirus_culture"),
                (20, 3, "bottle.rhinovirus_culture"),
                (21, 3, "bottle.rhinovirus_culture"),
                (22, 3, "bottle.rhinovirus_culture"),
                (23, 3, "bottle.rhinovirus_culture"),
                (24, 3, "bottle.rhinovirus_culture"),
                (25, 3, "bottle.rhinovirus_culture"),
                (26, 3, "bottle.rhinovirus_culture"),
                (27, 3, "bottle.rhinovirus_culture"),
                (28, 3, "bottle.rhinovirus_culture"),
                (29, 3, "bottle.rhinovirus_culture"),
                (30, 3, "bottle.rhinovirus_culture"),
                (31, 3, "bottle.rhinovirus_culture"),
                (32, 3, "bottle.rhinovirus_culture"),
                (33, 3, "bottle.rhinovirus_culture"),
                (34, 3, "bottle.rhinovirus_culture"),
                (35, 3, "bottle.rhinovirus_culture"),
                (36, 3, "bottle.rhinovirus_culture"),
                (37, 3, "bottle.rhinovirus_culture"),
                (38, 3, "bottle.rhinovirus_culture"),
                (39, 3, "bottle.rhinovirus_culture"),
                (40, 3, "bottle.rhinovirus_culture"),
                (41, 3, "bottle.rhinovirus_culture"),
                (42, 3, "bottle.rhinovirus_culture"),
                (43, 3, "bottle.rhinovirus_culture"),
                (44, 3, "bottle.rhinovirus_culture"),
                (45, 3, "bottle.rhinovirus_culture"),
]==] .. table.concat(additional_cultures, ",\n                ") .. [==[
            ],
            machines: [(2, 2, "chem_dispenser")],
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
            ],
        ),
    ],
    roof: [
        "..................................................",
        "..................................................",
        "..................................................",
        "..................................................",
        "..................................................",
    ],
)]==],
        0
    )

    -- Two dispatch revisits: the first qualifying sample and the crossing sample
    -- each land up to one revisit after their contact.
    local HOLDER_REVISIT_SLACK_TICKS = 2 * clock.deadline_ticks(HOLDER_REVISIT_SECONDS) + 1

    assert(
        t.count_items("bottle.rhinovirus_culture") == TEST_CULTURE_HOLDER_COUNT,
        "33 registry pages of culture holders force a three-second dispatch revisit"
    )

    local p = t.join()
    t.tick()

    local function go(x: number, y: number)
        local px, py = t.pos(p)
        while px < x do
            t.move(p, "east")
            t.run_ticks(clock.deadline_ticks(0.25))
            px += 1
        end
        while px > x do
            t.move(p, "west")
            t.run_ticks(clock.deadline_ticks(0.25))
            px -= 1
        end
        while py < y do
            t.move(p, "south")
            t.run_ticks(clock.deadline_ticks(0.25))
            py += 1
        end
        while py > y do
            t.move(p, "north")
            t.run_ticks(clock.deadline_ticks(0.25))
            py -= 1
        end
        local reached_x, reached_y = t.pos(p)
        assert(reached_x == x and reached_y == y, ("player reaches %d,%d"):format(x, y))
    end

    local function target_at(x: number, y: number, id: string): SpecObservedTarget
        return (assert(t.target_at(p, x, y, id), ("%s is at %d,%d"):format(id, x, y)))
    end

    local function take_at(x: number, y: number, id: string): SpecObservedTarget
        go(x, y - 1)
        assert(t.hands(p).held == nil, "the player has an empty hand before taking a vessel")
        return actions.take(p, x, y, id)
    end

    local function place_back(x: number, y: number)
        assert(t.hands(p).held ~= nil, "a vessel is held before placing it")
        go(x, y - 1)
        t.move(p, "south")
        t.run_ticks(clock.deadline_ticks(0.25))
        t.drop(p)
        t.run_ticks(2)
        t.move(p, "north")
        t.run_ticks(clock.deadline_ticks(0.25))
    end

    local function machine_target(): SpecObservedTarget
        return (assert(t.target_at(p, MACHINE_X, MACHINE_Y), "the powered dispenser is present"))
    end

    local function dispense_held(id: string, substance: string, moles: number)
        assert(moles > 0 and moles <= 1.25, "each dispenser amount fits one real press")
        assert(t.hands(p).held == id, "the intended vessel is held for the dispenser")
        go(MACHINE_X, MACHINE_Y - 1)
        t.click(p, MACHINE_X, MACHINE_Y, machine_target())
        t.run_ticks(2)
        t.click(p, MACHINE_X, MACHINE_Y, machine_target())
        t.run_ticks(2)
        ui_controls.set(p, "amount", moles)
        t.run_ticks(2)
        ui_controls.toggle(p, "dispense", substance)
        t.run_ticks(2)
        ui_controls.toggle(p, "eject")
        t.run_ticks(4)
        assert(t.hands(p).held == id, "the same vessel returns to the player's hand")
    end

    local function fill_at(x: number, y: number, id: string, substance: string, moles: number)
        take_at(x, y, id)
        dispense_held(id, substance, moles)
        place_back(x, y)
    end

    local function pour_into(x: number, y: number, id: string): SpecObservedTarget
        local destination = target_at(x, y, id)
        t.click(p, x, y, destination)
        t.run_ticks(2)
        return destination
    end

    local function pour_stock(
        x: number,
        y: number,
        id: string,
        portions: number
    ): (number, number, SpecObservedTarget)
        local stock_target = take_at(STOCK_X, 2, "lab_flask")
        t.use_self(p)
        t.run_ticks(2)
        local open_stock = assert(t.vessel(stock_target))
        assert(not open_stock.sealed, "the culture stock flask is opened by its real valve action")
        go(x, y - 1)
        local first_portion_before = t.now()
        local first_target = pour_into(x, y, id)
        local first_portion_after = t.now()
        for _ = 2, portions do
            pour_into(x, y, id)
        end
        t.use_self(p)
        t.run_ticks(2)
        local closed_stock = assert(t.vessel(stock_target))
        assert(closed_stock.sealed, "the culture stock flask is resealed after the real pour")
        place_back(STOCK_X, 2)
        return first_portion_before, first_portion_after, first_target
    end

    local function pour_bromine(x: number, y: number, id: string, portions: number)
        take_at(13, 2, "bottle")
        go(x, y - 1)
        for _ = 1, portions do
            pour_into(x, y, id)
        end
        place_back(13, 2)
    end

    local function vessel_at(x: number, y: number, id: string): SpecMatterVessel
        return assert(t.vessel(target_at(x, y, id)), "the target has a native matter read")
    end

    local function liquid_ml(vessel: SpecMatterVessel, name: string): number
        local phases = (vessel.contents :: any)[name]
        if phases == nil then
            return 0
        end
        return phases.liquid_ml or 0
    end

    local function total_liquid_ml(vessel: SpecMatterVessel): number
        local total = 0
        for _, phases in pairs(vessel.contents) do
            total += (phases :: any).liquid_ml or 0
        end
        return total
    end

    local function potency(vessel: SpecMatterVessel, name: string, threshold: number): number
        local total = total_liquid_ml(vessel)
        assert(total > 0, "the native liquid denominator is positive")
        return liquid_ml(vessel, name) / total / threshold
    end

    local function contagion_arrivals_at(x: number, y: number): number
        local count = 0
        for _, raw in ipairs(t.ledger_rows("rider_arrived")) do
            local row = raw :: any
            local pos = row.pos
            if row.rider == "contagion" and pos ~= nil and pos[1] == x and pos[2] == y then
                count += 1
            end
        end
        return count
    end

    local function contagion_events(event: string): number
        local count = 0
        for _, raw in ipairs(t.ledger_rows(event)) do
            if (raw :: any).rider == "contagion" then
                count += 1
            end
        end
        return count
    end

    local function wait_until(tick: number)
        local remaining = tick - t.now()
        if remaining > 0 then
            t.run_ticks(remaining)
        end
        assert(t.now() >= tick, "the simulation reaches the requested tick")
    end

    local function assert_clears_on_floor(
        x: number,
        y: number,
        target: SpecObservedTarget,
        earliest_contact: number,
        latest_contact: number
    )
        go(x, y - 1)
        wait_until(earliest_contact + clock.deadline_ticks(10) - 1)
        assert(actions.has_illness(target, ILLNESS), "one tick before ten seconds remains infected")
        wait_until(latest_contact + clock.deadline_ticks(10) + HOLDER_REVISIT_SLACK_TICKS)
        assert(not actions.has_illness(target, ILLNESS), "a sampled ten-second contact clears")
    end

    local function assert_clears_held(
        x: number,
        y: number,
        target: SpecObservedTarget,
        earliest_contact: number,
        latest_contact: number
    )
        go(x, y)
        wait_until(earliest_contact + clock.deadline_ticks(10) - 1)
        assert(actions.has_illness(target, ILLNESS), "one tick before ten seconds remains infected")
        wait_until(latest_contact + clock.deadline_ticks(10) + HOLDER_REVISIT_SLACK_TICKS)
        assert(not actions.has_illness(target, ILLNESS), "a sampled ten-second contact clears")
    end

    local function assert_arrived_since(previous: number)
        assert(contagion_events("rider_arrived") > previous, "native rider arrival records the player-created contamination")
    end

    local function assert_arrived_at_since(x: number, y: number, previous: number)
        assert(contagion_arrivals_at(x, y) > previous, ("native contagion arrival records the pour at %d,%d"):format(x, y))
    end

    local function assert_cleared_since(previous: number)
        assert(contagion_events("rider_cleared") > previous, "native rider clear records the sampled disinfection")
    end

    local function verify_map_seeded_cultures()
        for x = 15, 45 do
            go(x, 2)
            assert(
                actions.has_illness(target_at(x, 3, "bottle.rhinovirus_culture"), ILLNESS),
                ("the map-seeded culture at %d is a live native infection"):format(x)
            )
        end
        go(CULTURE_X, 1)
    end

    -- The culture stock is built through five 1.25 mol water presses and one
    -- real pour from the frozen 45 mL culture bottle.
    for _ = 1, 5 do
        fill_at(STOCK_X, 2, "lab_flask", "water", 1.25)
    end
    take_at(CULTURE_X, 2, "bottle.rhinovirus_culture")
    go(STOCK_X, 1)
    pour_into(STOCK_X, 2, "lab_flask")
    place_back(CULTURE_X, 2)
    assert(actions.has_illness(target_at(STOCK_X, 2, "lab_flask"), ILLNESS), "the player-poured stock carries illness zero")
    local stock_vessel = vessel_at(STOCK_X, 2, "lab_flask")
    assert(liquid_ml(stock_vessel, "blood") > 0, "the culture stock keeps its native blood liquid")

    return {
        ILLNESS = ILLNESS,
        MACHINE_X = MACHINE_X,
        MACHINE_Y = MACHINE_Y,
        CULTURE_X = CULTURE_X,
        HOLDER_REVISIT_SLACK_TICKS = HOLDER_REVISIT_SLACK_TICKS,
        go = go,
        target_at = target_at,
        take_at = take_at,
        place_back = place_back,
        dispense_held = dispense_held,
        fill_at = fill_at,
        pour_into = pour_into,
        pour_stock = pour_stock,
        pour_bromine = pour_bromine,
        vessel_at = vessel_at,
        liquid_ml = liquid_ml,
        total_liquid_ml = total_liquid_ml,
        potency = potency,
        contagion_arrivals_at = contagion_arrivals_at,
        contagion_events = contagion_events,
        wait_until = wait_until,
        assert_clears_on_floor = assert_clears_on_floor,
        assert_clears_held = assert_clears_held,
        assert_arrived_since = assert_arrived_since,
        assert_arrived_at_since = assert_arrived_at_since,
        assert_cleared_since = assert_cleared_since,
        verify_map_seeded_cultures = verify_map_seeded_cultures,
    }
end

return {
    boot = boot,
}
