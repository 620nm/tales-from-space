-- The sump and the winch share the same unary outlet, reach and power bill.
local liquid_draw = {}

function liquid_draw.device(positions: { string }?): { [string]: any }
    return {
        channel = "l3",
        conduit = "pipe",
        ports = "unary",
        port_volume_l = 200,
        powered = true,
        mouth_cap = "vent",
        positions = positions,
        phases = { "liquid" },
        whole_phase = true,
        rate_lps = 10.0,
        max_rate_lps = 50.0,
        service = 1,
        watts = 2000.0,
        -- One draw: settled liquid off the serviced tiles, `rate_lps`
        -- liters a second each, what the panel names or the whole phase
        -- while its whole switch is on. A main at fifty atmospheres or
        -- out of room blocks it, and the fault lamp says so.
        transfers = {
            {
                stage = 20,
                rule = "draw",
                phase = "liquid",
                from = { tiles = "service" },
                to = { port = "back", stop_kpa = 5066.25 },
                amount = { liters = "rate_lps" },
                substances = { roster = true, all = "roster_all" },
                full = "blocked",
                status = "work",
            },
        },
    }
end

return liquid_draw
