-- Terrestrial map preference filtering under `free_build`, split from
-- `space_environment_filters_test.luau`.
local TERRESTRIAL_MAP = [==[(
    name: "terrestrial",
    needs: ["gravity"],
    environment: (surface_temperature_k: Exact(259.15)),
    legend: {
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
    },
    levels: [
        (
            rows: [
                "###",
                "#.#",
                "###",
            ],
            structures: [(1, 1, "player_spawn")],
        ),
    ],
    roof: [
        "...",
        "...",
        "...",
    ],
)]==]

-- Free Build's terrestrial map has a single matching entry. Its space
-- roster has two choices, but a map with the terrestrial tag cannot land
-- on either one.
for seed = 1, 5 do
    t.world(TERRESTRIAL_MAP, seed, "free_build")
    local sandbox = t.environment()
    assert(sandbox.id == "cold_outdoors", "the terrestrial sandbox has outdoor air: " .. sandbox.id)
    assert(sandbox.insolation == 0.0, "with no star on it: " .. sandbox.insolation)
    assert(sandbox.sink_k == 259.15, "and the cold outdoor sink: " .. sandbox.sink_k)
end
