-- Liquid poured down an open floor splashes where it lands
-- (`content/lib/liquid_splash.luau`). A spec cannot read the burst, a client
-- picture: this pins the landings it is played for and that none is refused.

t.set_round_flag("lunatic/tfs:breathing", false)

-- `moles` of water standing over the open tile at (3, 1) upstairs; 55.51 mol
-- is a liter.
local function pour(environment: string, moles: number)
    t.world(
        [==[(
    name: "liquid fall",
    environment: ]==]
            .. environment
            .. [==[,
    legend: {
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        'o': (composition: (substrate: Open)),
    },
    levels: [
        (rows: ["#####", "#...#", "#####"], structures: [(1, 1, "player_spawn")]),
        (rows: ["#####", "#..o#", "#####"], structures: [], painted: [(3, 1, "pour")]),
    ],
    blends: {
        "pour": (rows: [("water", ]==]
            .. string.format("%.3f", moles)
            .. [==[), ("o2", 26.19), ("n2", 98.53)], temperature_k: 293.15, amount: total),
    },
)]==],
        7,
        "free_build"
    )
    t.join()
    t.run_seconds(4)
end

local GROUNDED =
    "(kind: Exact(terrestrial), gravity_m_s2: Exact(9.80665), surface_temperature_k: Exact(293.15))"
local WEIGHTLESS = "(kind: Exact(space), gravity_m_s2: Exact(0.0))"

pour(GROUNDED, 2 * 55.51)
local landed = t.ledger_rows("liquid_fell")
assert(#landed >= 1, "two liters down a hole land")
for _, row in landed do
    local at = row.at :: { number }
    assert(at[1] == 3 and at[2] == 1, "under the hole")
    assert(row.substance == "water" and row.volume_ml :: number >= 50, "as at least a beaker of water")
end
assert(#t.ledger_rows("script_effect_refused") == 0, "and no splash is refused")

pour(GROUNDED, 0.02 * 55.51)
assert(#t.ledger_rows("liquid_fell") == 0, "a dribble under the minimum throws nothing")

pour(WEIGHTLESS, 2 * 55.51)
assert(#t.ledger_rows("liquid_fell") == 0, "and without gravity nothing falls")
