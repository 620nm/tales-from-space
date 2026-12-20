local scrubber_window = require("@helpers/scrubber_window")

-- The scrubber's window is the pack's (content/lib/scrubber_panel.luau):
-- a bare click opens it over the machine's streamed properties, the
-- switch lands and shows, a rate inside the parts' ceiling lands, and a
-- rate typed past it is refused whole with nothing moved. The sump
-- pump's liquid roster is sump_pump_test.luau's.
t.world(
    [==[(
    name: "scrubber window",
    legend: {
        '.': (composition: (components: [(component: "station_base")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
    },
    levels: [
        (
            rows: [
                "######",
                "#....#",
                "######",
            ],
            structures: [(3, 1, "player_spawn"), (2, 1, "air_scrubber")],
        ),
    ],
    roof: [
        "......",
        "......",
        "......",
    ],
)]==],
    7
)
local p = t.join()
t.tick()
t.click(p, 2, 1, assert(t.target_at(p, 2, 1, "air_scrubber")))
t.tick()
assert(scrubber_window.row(p, "on").kind == "bool", "a bare click opens the window with its readings")

local was = scrubber_window.value(p, "on")
scrubber_window.press(p, "on")
assert(scrubber_window.value(p, "on") == not was, "the switch lands and shows")
assert(t.ledger_has("MachineToggled", "Script"), "attributed to the window's file")

local rate = scrubber_window.row(p, "rate_lps")
local inside = rate.max / 2
scrubber_window.set(p, "rate_lps", inside)
assert(math.abs(scrubber_window.value(p, "rate_lps") - inside) < 0.5, "a rate under the ceiling lands")

scrubber_window.set(p, "rate_lps", rate.max + 50)
assert(math.abs(scrubber_window.value(p, "rate_lps") - inside) < 0.5, "a rate past the ceiling moves nothing")
assert(t.ledger_has("out_of_range"), "and is refused on the record")
