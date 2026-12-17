local bench = require("@helpers/liquid_bench")

-- Powered atmospheric fixtures draw calibrated electrical loads reflecting real
-- mechanical/thermal work: heavy gas compressors (`volume_pump` 4.5 kW,
-- `air_injector` 1 kW stock / 4 kW max) cost far more than incompressible
-- liquid return (`liquid_pump` 160 W stock) or habitable room maintenance
-- (`air_scrubber` 10 W stock), while passive couplings (`heat_exchanger`) draw 0 W.

type PowerCase = {
    label: string,
    placement: string,
    want_w: number,
}

local CASES: { PowerCase } = {
    { label = "volume_pump (200 L/s)", placement = `(4, 1, "volume_pump", \{"dir": "east", "on": true})`, want_w = 4500.0 },
    { label = "air_injector (50 L/s stock)", placement = `(4, 1, "air_injector", \{"pipe": "west", "on": true})`, want_w = 1000.0 },
    { label = "thermomachine", placement = `(4, 1, "thermomachine", \{"pipe": "west", "on": true})`, want_w = 3500.0 },
    { label = "pump", placement = `(4, 1, "pump", \{"dir": "east", "on": true})`, want_w = 1500.0 },
    { label = "liquid_pump (10 L/s stock)", placement = `(4, 1, "liquid_pump", \{"dir": "east", "on": true})`, want_w = 160.0 },
    { label = "temperature_pump", placement = `(4, 1, "temperature_pump", \{"dir": "east", "on": true})`, want_w = 500.0 },
    { label = "temperature_gate", placement = `(4, 1, "temperature_gate", \{"dir": "east", "on": true})`, want_w = 100.0 },
    { label = "air_scrubber (5 L/s stock)", placement = `(4, 1, "air_scrubber", "scrubbing", \{"pipe": "west", "channel": "l3"})`, want_w = 10.0 },
    { label = "heat_exchanger (unpowered)", placement = `(4, 1, "heat_exchanger", \{"pipe": "west"})`, want_w = 0.0 },
}

for _, item in CASES do
    bench.world({
        environment = bench.ONE_G,
        rows = {
            "#######",
            "#.....#",
            "#g....#",
            "#######",
        },
        structures = `(4, 2, "player_spawn"), (2, 2, "apc"), ` .. item.placement,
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
        math.abs(billed - item.want_w) < 1.0,
        `{item.label} should draw {item.want_w} W, got {billed} W`
    )
end
