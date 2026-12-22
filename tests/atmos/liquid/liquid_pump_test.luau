local bench = require("@helpers/liquid_bench")
local conduit_matter = require("@helpers/conduit_matter")
local ui_controls = require("@helpers/ui_controls")

-- The brass liquid pump transfers liquid between two pipe runs at rate_lps
-- without carrying gas, stops with a fault state past 9000 kPa outlet
-- pressure, leaks 10% onto the deck when its limiters are defeated with a
-- multitool, bills up to 800 W by active flow volume (25 W standby dry),
-- and round-trips with a wrench.

local function dry_air_moles(x: number, y: number): number
    local held = conduit_matter.gas(x, y)
    if held == nil then
        return 0
    end
    return (held.n2 or 0) + (held.o2 or 0)
end

local function make_pump_bench(pump_props: string, extra_structures: string?): number
    local structures = `(4, 2, "player_spawn"), (2, 3, "apn"), `
        .. `(1, 1, "sump_pump", "pumping", \{"pipe": "east", "rate_lps": 50.0}), `
        .. `(4, 1, "liquid_pump", {pump_props})`
    if extra_structures ~= nil then
        structures = structures .. ", " .. extra_structures
    end
    return bench.world({
        environment = bench.ONE_G,
        rows = {
            "#########",
            "#.......#",
            "#.......#",
            "#g......#",
            "#########",
        },
        structures = structures,
        items = `(4, 2, "wrench"), (5, 2, "multitool")`,
        run = {
            { x = 2, y = 1 },
            { x = 3, y = 1 },
            { x = 5, y = 1 },
            { x = 6, y = 1 },
        },
        cables = {
            { x = 1, y = 3, channel = "l2" },
            { x = 2, y = 3, channel = "l2" },
            { x = 2, y = 3, channel = "l1" },
            { x = 2, y = 2, channel = "l1" },
            { x = 1, y = 2, channel = "l1" },
            { x = 1, y = 1, channel = "l1" },
            { x = 3, y = 2, channel = "l1" },
            { x = 4, y = 2, channel = "l1" },
            { x = 4, y = 1, channel = "l1" },
        },
        pools = { { x = 1, y = 1, liters = 30 } },
    })
end

-- 1. Liquid transfers across ports while gas stays behind.
do
    local p = make_pump_bench(`\{"dir": "east", "on": true, "rate_lps": 10.0}`)
    local east_gas_before = dry_air_moles(6, 1)
    local east_cap_before = conduit_matter.capacity(6, 1)

    t.run_seconds(4)

    local east_cap_after = conduit_matter.capacity(6, 1)
    local east_gas_after = dry_air_moles(6, 1)
    assert(
        east_cap_after > east_cap_before + 40000,
        `liquid pump moved water across runs: cap {east_cap_before} -> {east_cap_after} J/K`
    )
    assert(
        math.abs(east_gas_after - east_gas_before) < 1e-6,
        `liquid pump left dry air behind: {east_gas_before} -> {east_gas_after} mol`
    )

    -- Panel opens and reports powered + limiters engaged.
    t.click(p, 4, 1, assert(t.target_at(p, 4, 1, "liquid_pump")))
    t.tick()
    local live = ui_controls.live(ui_controls.state(p))
    assert(ui_controls.record(live.powered).value == true, "liquid pump is powered")
    assert(ui_controls.record(live.overclocked).value == false, "limiters start engaged")
end

-- 2. Outlet pressure past 9000 kPa blocks the pump (fault state), and
-- defeating limiters with a multitool pushes through while spilling liquid.
do
    local p = make_pump_bench(`\{"dir": "east", "on": true, "rate_lps": 20.0}`)
    -- Heat the east run's air so its gas pressure exceeds the 9000 kPa ceiling.
    assert(conduit_matter.heat(6, 1, 1.2e7), "pressurize east run above 9000 kPa")
    t.run_seconds(3)
    local east_p = assert(conduit_matter.pressure(6, 1))
    assert(east_p > 9000, `east run above 9000 kPa ceiling: {east_p} kPa`)

    local pump_view = assert(t.structure_at(4, 1))
    assert(pump_view.state == "fault", `overpressured liquid pump shows fault, got {pump_view.state}`)
    assert(bench.standing(4, 1) < 1e-6, "no deck spill while limiters are engaged")

    -- Defeat limiters with a multitool -> pumps through and spills 10% on deck.
    t.click(p, 5, 2, assert(t.target_at(p, 5, 2, "multitool")))
    t.run_ticks(2)
    t.click(p, 4, 1, assert(t.target_at(p, 4, 1, "liquid_pump")))
    t.run_seconds(3)

    local spilled = bench.standing(4, 1)
    assert(spilled > 0.5, `overclocked liquid pump spilled onto deck: {spilled} L`)
end

-- 3. Power draw bills 25 W standby when dry, scales proportionally with actual
-- liquid flow (5 L/s trickle on a 50 L/s dial -> 80 W), and hits the dial
-- ceiling while actively pumping (160 W at 10 L/s, 800 W at 50 L/s).
do
    for _, rate in { 10.0, 50.0 } do
        bench.world({
            environment = bench.ONE_G,
            rows = {
                "#######",
                "#.....#",
                "#g....#",
                "#######",
            },
            structures = `(4, 2, "player_spawn"), (2, 2, "apn"), `
                .. `(4, 1, "liquid_pump", \{"dir": "east", "on": true, "rate_lps": {rate}})`,
            run = { { x = 3, y = 1 }, { x = 5, y = 1 } },
            cables = {
                { x = 1, y = 2, channel = "l2" },
                { x = 2, y = 2, channel = "l2" },
                { x = 2, y = 2, channel = "l1" },
                { x = 3, y = 2, channel = "l1" },
                { x = 4, y = 2, channel = "l1" },
                { x = 4, y = 1, channel = "l1" },
            },
            pools = {},
        })
        t.run_seconds(3)
        local billed = assert(t.ports_at(2, 2, "power")).channels["l1"].out_w
        assert(
            math.abs(billed - 25.0) < 1.0,
            `dry liquid pump at {rate} L/s should draw 25 W standby, got {billed} W`
        )
    end

    local active_cases = {
        { feed = 5.0, rate = 50.0, watts = 80.0, label = "trickle 5 L/s on 50 L/s dial" },
        { feed = 50.0, rate = 10.0, watts = 160.0, label = "stock 10 L/s" },
        { feed = 50.0, rate = 50.0, watts = 800.0, label = "max 50 L/s" },
    }
    for _, case in active_cases do
        bench.world({
            environment = bench.ONE_G,
            rows = {
                "#########",
                "#.#.....#",
                "###.....#",
                "#g......#",
                "#########",
            },
            structures = `(4, 2, "player_spawn"), (2, 3, "apn"), `
                .. `(1, 1, "sump_pump", "pumping", \{"pipe": "east", "rate_lps": {case.feed}}), `
                .. `(4, 1, "liquid_pump", \{"dir": "east", "on": true, "rate_lps": {case.rate}})`,
            run = {
                { x = 2, y = 1 },
                { x = 3, y = 1 },
                { x = 5, y = 1 },
                { x = 6, y = 1 },
                { x = 7, y = 1 },
            },
            cables = {
                { x = 1, y = 3, channel = "l2" },
                { x = 2, y = 3, channel = "l2" },
                { x = 1, y = 2, channel = "l2" },
                { x = 1, y = 1, channel = "l2" },
                { x = 2, y = 3, channel = "l1" },
                { x = 3, y = 3, channel = "l1" },
                { x = 4, y = 3, channel = "l1" },
                { x = 4, y = 2, channel = "l1" },
                { x = 4, y = 1, channel = "l1" },
            },
            pools = { { x = 1, y = 1, liters = 400 } },
        })
        t.run_seconds(4.5)
        local billed = assert(t.ports_at(2, 3, "power")).channels["l1"].out_w
        assert(
            math.abs(billed - case.watts) < 1.0,
            `active liquid pump ({case.label}) should draw {case.watts} W, got {billed} W`
        )
    end
end

-- 4. Wrench round-trip when off.
do
    local p = bench.world({
        environment = bench.ONE_G,
        rows = {
            "#######",
            "#.....#",
            "#.....#",
            "#######",
        },
        structures = `(4, 2, "player_spawn"), (4, 1, "liquid_pump", \{"dir": "east", "on": false})`,
        items = `(4, 2, "wrench")`,
        run = { { x = 3, y = 1 }, { x = 5, y = 1 } },
        pools = {},
    })
    t.click(p, 4, 2, assert(t.target_at(p, 4, 2, "wrench")))
    t.run_ticks(2)
    t.click(p, 4, 1, assert(t.target_at(p, 4, 1, "liquid_pump")))
    t.run_seconds(3)
    assert(t.structure_at(4, 1) == nil, "liquid pump unbolted when off")
    assert(t.target_at(p, 4, 1, "liquid_pump_fitting") ~= nil, "yielded liquid_pump_fitting")

    -- Re-bolt the fitting back down.
    t.click(p, 4, 1, assert(t.target_at(p, 4, 1, "liquid_pump_fitting")))
    t.run_seconds(3)
    local rebuilt = assert(t.structure_at(4, 1))
    assert(rebuilt.id == "liquid_pump", `rebuilt liquid_pump, got {rebuilt.id}`)
end
