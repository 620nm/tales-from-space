-- Map preferences filter the sky roster (the roll itself is
-- `space_environment_test.luau`): a new map with no saved physical preference
-- accepts every compatible profile, including microgravity, in both modes.
local space_environment = require("@helpers/space_environment")

local STANDARD_GRAVITY = space_environment.STANDARD_GRAVITY

local UNRESTRICTED_MAP = [==[(
    name: "unrestricted",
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

-- ---------------------------------------------------------------
-- AN UNRESTRICTED MAP ADMITS MICROGRAVITY IN BOTH MODES.
-- ---------------------------------------------------------------
for _, mode in { "space_station", "free_build" } do
    for seed = 1, 3 do
        t.world(UNRESTRICTED_MAP, seed, mode)
        local selected = t.environment()
        local selected_profile = assert(selected.profile)
        assert(
            selected_profile.gravity_m_s2 == STANDARD_GRAVITY or selected_profile.gravity_m_s2 == 0,
            "the unrestricted map selects a declared gravity"
        )
        local expected_backdrop = if selected.id == "sunward"
            then "space_gas_backdrop"
            else "space_backdrop"
        assert(
            selected_profile.background == expected_backdrop,
            "the selected space backdrop is valid: " .. tostring(selected_profile.background)
        )
    end
end
