local bench = require("@helpers/liquid_bench")
local conduit_matter = require("@helpers/conduit_matter")

-- Powered atmospheric fixtures treat `atmos.watts` (rate- and service-scaled)
-- as a full-load ceiling rather than a constant: idle fixtures drop to the
-- pack's 25 W standby floor (capped at the fixture ceiling), partial physical
-- work bills proportionally in between, and heavy compression/thermal/liquid
-- loads saturate at their calibrated maximums.

local STANDBY_W = 25.0

local CABLES = {
    { x = 1, y = 2, channel = "l2" },
    { x = 2, y = 2, channel = "l2" },
    { x = 2, y = 2, channel = "l1" },
    { x = 3, y = 2, channel = "l1" },
    { x = 4, y = 2, channel = "l1" },
    { x = 4, y = 1, channel = "l1" },
}

local ROWS = {
    "#########",
    "#.......#",
    "#g......#",
    "#########",
}

type IdleCase = {
    label: string,
    placement: string,
    run: { bench.Tile },
    want_w: number,
}

-- 1. Idle (switched on, moving no matter/heat) bills standby capped at ceiling.
local IDLE_CASES: { IdleCase } = {
    {
        label = "volume_pump (unplumbed inlet)",
        placement = `(4, 1, "volume_pump", \{"dir": "east", "on": true})`,
        run = { { x = 5, y = 1 } },
        want_w = STANDBY_W,
    },
    {
        label = "air_injector (unplumbed inlet)",
        placement = `(4, 1, "air_injector", \{"pipe": "west", "on": true})`,
        run = {},
        want_w = STANDBY_W,
    },
    {
        label = "thermomachine (at target_k)",
        placement = `(4, 1, "thermomachine", \{"pipe": "west", "on": true})`,
        run = { { x = 3, y = 1 } },
        want_w = STANDBY_W,
    },
    {
        label = "pump (at target_kpa)",
        placement = `(4, 1, "pump", \{"dir": "east", "on": true})`,
        run = { { x = 3, y = 1 }, { x = 5, y = 1 } },
        want_w = STANDBY_W,
    },
    {
        label = "liquid_pump (dry run)",
        placement = `(4, 1, "liquid_pump", \{"dir": "east", "on": true})`,
        run = { { x = 3, y = 1 }, { x = 5, y = 1 } },
        want_w = STANDBY_W,
    },
    {
        label = "temperature_pump (equal temperatures)",
        placement = `(4, 1, "temperature_pump", \{"dir": "east", "on": true})`,
        run = { { x = 3, y = 1 }, { x = 5, y = 1 } },
        want_w = STANDBY_W,
    },
    {
        label = "temperature_gate (above target_k)",
        placement = `(4, 1, "temperature_gate", \{"dir": "east", "on": true})`,
        run = { { x = 3, y = 1 }, { x = 5, y = 1 } },
        want_w = STANDBY_W,
    },
    {
        label = "air_scrubber (5 L/s stock, clean room, ceiling < standby)",
        placement = `(4, 1, "air_scrubber", "scrubbing", \{"pipe": "west", "channel": "l3"})`,
        run = { { x = 3, y = 1 } },
        want_w = 10.0,
    },
    {
        label = "heat_exchanger (unpowered)",
        placement = `(4, 1, "heat_exchanger", \{"pipe": "west"})`,
        run = { { x = 3, y = 1 } },
        want_w = 0.0,
    },
}

for _, item in IDLE_CASES do
    bench.world({
        environment = bench.ONE_G,
        rows = ROWS,
        structures = `(5, 2, "player_spawn"), (2, 2, "apn"), ` .. item.placement,
        run = item.run,
        cables = CABLES,
        pools = {},
    })
    t.run_seconds(3)
    local billed = assert(t.ports_at(2, 2, "power")).channels["l1"].out_w
    assert(
        math.abs(billed - item.want_w) < 1.0,
        `idle {item.label} should draw {item.want_w} W, got {billed} W`
    )
end

-- 2. Partial physical load: free-flow volume pump (no uphill head) draws
-- flow-friction load strictly between standby (25 W) and its 4500 W ceiling.
do
    bench.world({
        environment = bench.ONE_G,
        rows = ROWS,
        structures = `(5, 2, "player_spawn"), (2, 2, "apn"), `
            .. `(2, 1, "stationary_tank", "anchored", ("o2", 200.0)), `
            .. `(6, 1, "stationary_tank", "anchored", ("o2", 20.0)), `
            .. `(4, 1, "volume_pump", \{"dir": "east", "on": true})`,
        run = { { x = 3, y = 1 }, { x = 5, y = 1 } },
        cables = CABLES,
        pools = {},
    })
    t.run_seconds(4.5)
    local billed = assert(t.ports_at(2, 2, "power")).channels["l1"].out_w
    assert(
        billed > STANDBY_W + 50.0 and billed < 800.0,
        `free-flow volume_pump should draw partial flow load, got {billed} W`
    )
end

type LoadCase = {
    label: string,
    extra: string,
    placement: string,
    run: { bench.Tile },
    heat_west_j: number?,
    want_w: number,
}

-- 3. Heavy physical load saturates at each fixture's calibrated maximum.
local LOAD_CASES: { LoadCase } = {
    {
        label = "volume_pump (200 L/s uphill)",
        extra = `(2, 1, "stationary_tank", "anchored", ("o2", 500.0)), (6, 1, "stationary_tank", "anchored", ("o2", 2000.0)), `,
        placement = `(4, 1, "volume_pump", \{"dir": "east", "on": true})`,
        run = { { x = 3, y = 1 }, { x = 5, y = 1 } },
        want_w = 4500.0,
    },
    {
        label = "air_injector (50 L/s stock, high-pressure line)",
        extra = `(2, 1, "stationary_tank", "anchored", ("o2", 2000.0)), `,
        placement = `(4, 1, "air_injector", \{"pipe": "west", "on": true})`,
        run = { { x = 3, y = 1 } },
        want_w = 1000.0,
    },
    {
        label = "thermomachine (heating heavy run)",
        extra = `(2, 1, "stationary_tank", "anchored", ("o2", 500.0)), `,
        placement = `(4, 1, "thermomachine", \{"pipe": "west", "on": true, "temperature": 573.15})`,
        run = { { x = 3, y = 1 } },
        want_w = 3500.0,
    },
    {
        label = "pump (uphill to 4500 kPa)",
        extra = `(2, 1, "stationary_tank", "anchored", ("o2", 500.0)), (6, 1, "stationary_tank", "anchored", ("o2", 1000.0)), `,
        placement = `(4, 1, "pump", \{"dir": "east", "on": true, "target_kpa": 4500.0})`,
        run = { { x = 3, y = 1 }, { x = 5, y = 1 } },
        want_w = 1500.0,
    },
    {
        label = "temperature_pump (hot to cold run)",
        extra = `(2, 1, "stationary_tank", "anchored", ("o2", 500.0)), (6, 1, "stationary_tank", "anchored", ("o2", 500.0)), `,
        placement = `(4, 1, "temperature_pump", \{"dir": "east", "on": true, "ratio": 0.25})`,
        run = { { x = 3, y = 1 }, { x = 5, y = 1 } },
        heat_west_j = 5e6,
        want_w = 500.0,
    },
    {
        label = "temperature_gate (downhill flow)",
        extra = `(2, 1, "stationary_tank", "anchored", ("o2", 2000.0)), (6, 1, "stationary_tank", "anchored", ("o2", 100.0)), `,
        placement = `(4, 1, "temperature_gate", \{"dir": "east", "on": true, "temperature": 400.0})`,
        run = { { x = 3, y = 1 }, { x = 5, y = 1 } },
        want_w = 100.0,
    },
    {
        label = "air_scrubber (200 L/s whole-air)",
        extra = "",
        placement = `(4, 1, "air_scrubber", "scrubbing", \{"pipe": "west", "channel": "l3", "whole_air": true, "floor_kpa": 0.0, "rate_lps": 200.0})`,
        run = { { x = 3, y = 1 } },
        want_w = 400.0,
    },
}

for _, item in LOAD_CASES do
    bench.world({
        environment = bench.ONE_G,
        rows = ROWS,
        structures = `(5, 2, "player_spawn"), (2, 2, "apn"), ` .. item.extra .. item.placement,
        run = item.run,
        cables = CABLES,
        pools = {},
    })
    if item.heat_west_j ~= nil then
        assert(conduit_matter.heat(3, 1, item.heat_west_j), "heat west run")
    end
    t.run_seconds(4.5)
    local billed = assert(t.ports_at(2, 2, "power")).channels["l1"].out_w
    assert(
        math.abs(billed - item.want_w) < 1.0,
        `loaded {item.label} should draw {item.want_w} W, got {billed} W`
    )
end
