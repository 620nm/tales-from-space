-- Turbine lines in the world wear their lamps, gauge and rotor
-- (docs/power/steam-turbine.md, "Lamps, gauge and rotor"). All flow east, so
-- every terminal looks south:
--   Row 1: hot steam into a vacuum, networked and mapped running
--   Row 3: a line standing still on a live cable, beside the player
--   Row 5: the same on a cable nothing feeds, under a floor tile
--   Row 7: a wall behind the inlet
--   Row 9: more pressure ahead of the outlet than behind the inlet, and a
--   floor tile over the core's cable
--   Row 11: no exhaust, so no line
--   Row 13: a shut airlock ahead of the outlet
--   Row 15: running on gas far past the parts' rated 50000 K

t.world(
    [==[(
    name: "turbine looks",
    environment: (gravity_m_s2: Exact(9.80665)),
    legend: {
        '.': (composition: (components: [(component: "station_base")])),
        'R': (composition: (components: [(component: "station_base"), (component: "reinforced_wall")])),
        'r': (composition: (components: [(component: "station_base"), (component: "reinforcement")])),
        't': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        'G': (composition: (components: [(component: "station_base")]), fixture: Some(Generator)),
    },
    levels: [
        (
            rows: [
                "RRRRRRRRRR",
                "Rr...rR.GR",
                "RRRRRRR..R",
                "R........R",
                "RRRRRRR..R",
                "R..t..R..R",
                "RRRRRRR..R",
                "RR....R..R",
                "RRRRRRR..R",
                "R..t..R..R",
                "RRRRRRR..R",
                "R.....R..R",
                "RRRRRRR..R",
                "R.....R..R",
                "RRRRRRR..R",
                "Rr....R..R",
                "RRRRRRRRRR",
            ],
            conduits: [
                (x: 8, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 7, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 6, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 5, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 4, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 3, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 3, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 3, y: 3, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 3, y: 5, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 7, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 7, y: 3, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 7, y: 4, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 7, y: 5, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 7, y: 6, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 7, y: 7, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 7, y: 8, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 7, y: 9, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 7, y: 10, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 7, y: 11, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 3, y: 7, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 4, y: 7, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 5, y: 7, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 6, y: 7, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 3, y: 9, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 4, y: 9, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 5, y: 9, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 6, y: 9, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 3, y: 11, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 4, y: 11, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 5, y: 11, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 6, y: 11, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 7, y: 12, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 7, y: 13, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 3, y: 13, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 4, y: 13, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 5, y: 13, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 6, y: 13, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 7, y: 14, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 7, y: 15, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 3, y: 15, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 4, y: 15, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 5, y: 15, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 6, y: 15, conduit: "power", channel: "l2", kind: "cable", facing: 15),
            ],
            structures: [
                (5, 3, "player_spawn"),
                (7, 2, "apn", { "device_link_1": "network_card" }),
                (2, 1, "steam_inlet", "closed", { "dir": "east" }),
                (3, 1, "steam_core", "closed", { "dir": "east", "running": true }),
                (4, 1, "steam_exhaust", "closed", { "dir": "east" }),
                (2, 3, "steam_inlet", "closed", { "dir": "east" }),
                (3, 3, "steam_core", "closed", { "dir": "east" }),
                (4, 3, "steam_exhaust", "closed", { "dir": "east" }),
                (2, 5, "steam_inlet", "closed", { "dir": "east" }),
                (3, 5, "steam_core", "closed", { "dir": "east" }),
                (4, 5, "steam_exhaust", "closed", { "dir": "east" }),
                (2, 7, "steam_inlet", "closed", { "dir": "east" }),
                (3, 7, "steam_core", "closed", { "dir": "east" }),
                (4, 7, "steam_exhaust", "closed", { "dir": "east" }),
                (2, 9, "steam_inlet", "closed", { "dir": "east" }),
                (3, 9, "steam_core", "closed", { "dir": "east" }),
                (4, 9, "steam_exhaust", "closed", { "dir": "east" }),
                (2, 11, "steam_inlet", "closed", { "dir": "east" }),
                (3, 11, "steam_core", "closed", { "dir": "east" }),
                (2, 13, "steam_inlet", "closed", { "dir": "east" }),
                (3, 13, "steam_core", "closed", { "dir": "east" }),
                (4, 13, "steam_exhaust", "closed", { "dir": "east" }),
                (5, 13, "airlock"),
                (2, 15, "steam_inlet", "closed", { "dir": "east" }),
                (3, 15, "steam_core", "closed", { "dir": "east", "running": true }),
                (4, 15, "steam_exhaust", "closed", { "dir": "east" }),
            ],
            links: [(7, 2, 3, 1)],
            items: [(5, 3, "screwdriver")],
            painted: [
                (1, 1, "hot_steam"),
                (1, 3, "dense_air"), (1, 5, "dense_air"), (1, 9, "room_air"), (5, 9, "dense_air"),
                (1, 11, "dense_air"), (1, 13, "dense_air"),
                (1, 15, "hot_nitrogen"),
                (5, 3, "room_air"), (6, 3, "room_air"), (7, 3, "room_air"), (8, 3, "room_air"),
                (7, 1, "room_air"), (7, 2, "room_air"), (8, 2, "room_air"), (7, 4, "room_air"),
                (8, 4, "room_air"), (7, 5, "room_air"), (8, 5, "room_air"), (7, 6, "room_air"),
                (8, 6, "room_air"), (7, 7, "room_air"), (8, 7, "room_air"), (7, 8, "room_air"),
                (8, 8, "room_air"), (7, 9, "room_air"), (8, 9, "room_air"), (7, 10, "room_air"),
                (8, 10, "room_air"), (7, 11, "room_air"), (8, 11, "room_air"),
                (7, 12, "room_air"), (8, 12, "room_air"), (7, 13, "room_air"), (8, 13, "room_air"),
                (7, 14, "room_air"), (8, 14, "room_air"), (7, 15, "room_air"), (8, 15, "room_air"),
            ],
        ),
    ],
    roof: [
        "..........",
        "..........",
        "..........",
        "..........",
        "..........",
        "..........",
        "..........",
        "..........",
        "..........",
        "..........",
        "..........",
        "..........",
        "..........",
        "..........",
        "..........",
        "..........",
        "..........",
    ],
    blends: {
        "hot_steam": (rows: [("water", 180.0)], temperature_k: 550.0, amount: per_m3),
        "hot_nitrogen": (rows: [("n2", 1000.0)], temperature_k: 1500000.0, amount: per_m3),
        "dense_air": (rows: [("n2", 329.0), ("o2", 87.0)], temperature_k: 293.15, amount: per_m3),
        "room_air": (rows: [("n2", 32.9), ("o2", 8.7)], temperature_k: 293.15, amount: per_m3),
    },
)]==],
    0
)

local p = t.join()
t.tick()

local function worn(x: number, y: number): string
    return table.concat(assert(t.structure_at(x, y), "a section stands").overlays, " ")
end

local function expect(x: number, y: number, want: string, why: string): ()
    local got = worn(x, y)
    assert(got == want, why .. ": wanted [" .. want .. "], got [" .. got .. "]")
end

-- The cables settle on the grid's first pass, up to 2 s in.
t.run_seconds(4)

local YELLOW_SCREEN = "turbine_core_screen_yellow_s"
expect(3, 3, YELLOW_SCREEN, "a sound line standing still")
expect(3, 5, "", "a core on a dead cable is blank, though a floor covers it")
assert(string.find(worn(2, 5), "^turbine_inlet_needle_[2-7]_e$") ~= nil, "but its gauge reads")
expect(3, 7, YELLOW_SCREEN .. " turbine_core_led_3_blink_s", "a blocked inlet blinks")
expect(2, 7, "turbine_inlet_needle_1_e", "and its gauge sits far left")
expect(3, 9, YELLOW_SCREEN .. " turbine_core_led_3_s", "back-pressure is steady, over a covered cable")
expect(3, 13, YELLOW_SCREEN .. " turbine_core_led_3_blink_s", "a shut door blocks the outlet")
expect(2, 11, "", "no exhaust, no gauge")
expect(3, 11, "", "no exhaust, no lamps")

-- Nothing changes on a line standing still, so nothing goes on the record.
local function rows_at(y: number): number
    local count = 0
    for _, row in t.ledger_rows("structure_layers_set") do
        local at = row.pos
        if at ~= nil and at[2] == y then
            if at[1] == 4 then
                local colors = row.colors
                assert(type(colors) == "table" and next(colors) == nil,
                    "the undamaged rotor keeps its original color")
            end
            count += 1
        end
    end
    return count
end
local before = rows_at(3)
assert(before > 0, "a line's looks are on the record")
t.run_seconds(6)
assert(rows_at(3) == before, "a still line adds no rows")

-- The steam line runs: its shaft turns, its hub is up, and it and
-- the generator beside it make more than the room takes.
expect(
    3,
    1,
    "turbine_core_screen_green_s turbine_core_led_1_s turbine_core_led_2_s turbine_core_led_5_blink_s",
    "a running line on a network"
)
assert(string.find(worn(4, 1), "^turbine_exhaust_rotor_%a+_e$") ~= nil, "its rotor is drawn")
assert(worn(4, 1) ~= "turbine_exhaust_rotor_still_e", "and turns")

-- Heat past the rating wears the rotor, and the lamps say so.
expect(
    3,
    15,
    "turbine_core_screen_red_s turbine_core_led_2_s turbine_core_led_4_s",
    "a rotor taking heat damage"
)
local worn_rotor = assert(t.structure_at(3, 15)).entity
local record = t.field(worn_rotor, "lunatic/tfs:turbine_run") :: { [string]: any }
assert(record.damage > 0, "the damage is real")

-- Opening one panel blanks the whole line.
t.click(p, 5, 3, assert(t.target_at(p, 5, 3, "screwdriver")))
t.run_ticks(2)
assert(t.hands(p).held == "screwdriver", "the screwdriver is in hand")
t.click(p, 4, 3, assert(t.target_at(p, 4, 3, "steam_exhaust")))
t.run_seconds(1.5)
assert(assert(t.structure_at(4, 3)).state == "open", "the panel is open")
for x = 2, 4 do
    expect(x, 3, "", "an open panel blanks the line")
end
