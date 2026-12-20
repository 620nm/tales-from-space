-- A frozen sheet draws as ice, melts under enough heat and stays liquid
-- while the heat holds. A warm map cannot lay the sheet at all
-- (the engine's docs/content-schema/terrain.md). A sea
-- on a world this cold is the same ice, at its own depth. Ice laid as ground
-- stands on its profile's own floor and draws the ice face in ice's color
-- (content/terrain.luau `sheet_ice`); the blank tile at (0, 3) takes it
-- from its column's ground hint, the block under it.
t.world(
    [==[(
    name: "ice sheet",
    needs: ["gravity"],
    environment: (kind: Exact(terrestrial), surface_temperature_k: Exact(259.15)),
    legend: {
        'a': (composition: (substrate: Named("ground"), material: Named("sand_ground"), components: [])),
        'i': (composition: (substrate: Named("ground"), material: Named("sheet_ice"), components: [])),
        's': (composition: (substrate: Named("ground"), material: Named("sea_water"), components: [])),
        'f': (composition: ()),
    },
    ground: (legend: { 'i': (material: Some(Blend("sheet_ice"))) }, rows: [".....", ".....", ".....", "i...."]),
    levels: [
        (
            rows: [
                "aaiii",
                "aaiii",
                "aaiii",
                "fasss",
            ],
            structures: [(0, 1, "player_spawn")],
        ),
    ],
)]==],
    0,
    "free_build"
)
t.set_round_flag("lunatic/tfs:breathing", false)

local composition = require("@helpers/composition")
local matter_look = require("@helpers/matter_look")

local ICE = "#D4EFF7" -- content/substances/water.luau

local p = t.join()
t.run_ticks(4)

local sheet = assert(matter_look.find(p, 3, 1, "crystalline", 3), "a meter of ice draws the sheet rung")
assert(sheet.tint == ICE, "in ice's own color, got " .. sheet.tint)
assert(#matter_look.parts(p, 3, 1, "crystalline") == 1, "and only the sheet")
assert(matter_look.find(p, 3, 3, "crystalline", 3), "a frozen sea is the same sheet")
local ice_ground = composition.seen_sprites(p, 0, 3)
assert(ice_ground.substrates[1] == "ice_floor-0", "ice ground shows the ice floor, got " .. tostring(ice_ground.substrates[1]))
local ice_face = t.seen_ground(p, 0, 3)
assert(#ice_face == 1, "ice ground draws one face, got " .. #ice_face)
assert(ice_face[1].look == "ice_shell", "ice ground draws the ice sheet face, got " .. ice_face[1].look)
assert(ice_face[1].tint == ICE, "in ice's own color, not sand's, got " .. ice_face[1].tint)

t.set_environment({ sink_k = 259.15, insolation = 3e6 })
t.run_seconds(600)
assert(matter_look.top_rung(p, 3, 1, "crystalline") == 0, "the sun melts the sheet")
local melt = t.room_liquid(3, 1)
assert(melt and (melt.water or 0) > 0, "the melted sheet leaves liquid water")
t.run_seconds(120)
assert(matter_look.top_rung(p, 3, 1, "crystalline") == 0, "and it stays melted")

-- Two identical floor tiles share a sealed room. Both start with 100 L
-- of water at its melting point. The first also holds a meter of ice
-- (917,000 g / 18.015 g per mole, as in content/blends/sheet_ice.luau).
-- Paint both phases explicitly so they start at the same temperature.
t.world(
    [==[(
    name: "ice runoff",
    needs: ["gravity"],
    environment: (kind: Exact(terrestrial), surface_temperature_k: Exact(293.15)),
    legend: {
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
    },
    levels: [
        (
            rows: ["####", "#..#", "####"],
            structures: [(1, 1, "player_spawn")],
            painted: [(1, 1, "on_ice"), (2, 1, "on_floor")],
        ),
    ],
    roof: [
        "....",
        "....",
        "....",
    ],
    blends: {
        "on_ice": (
            rows: [("water:liquid", 5551.0), ("water:solid", 50902.02609), ("o2", 17.8), ("n2", 67.0)],
            temperature_k: 273.15, amount: total,
        ),
        "on_floor": (
            rows: [("water:liquid", 5551.0), ("o2", 27.2), ("n2", 102.2)],
            temperature_k: 273.15, amount: total,
        ),
    },
)]==],
    0,
    "free_build"
)

local function runoff_liters(x: number): number
    local liquid = assert(t.room_liquid(x, 1), "the puddle needs a finite room")
    return liquid.water or 0
end

t.set_round_flag("lunatic/tfs:breathing", false)
local on_ice, on_floor = runoff_liters(1), runoff_liters(2)
assert(math.abs(on_ice - 100) < 0.01 and math.abs(on_ice - on_floor) < 1e-6, "equal 100 L puddles")
local runoff_player = t.join()
local water_before = t.matter_totals().substances.water
t.run_seconds(2)

assert(matter_look.find(runoff_player, 1, 1, "crystalline", 3), "the sheet stays frozen")
local lost, gained = on_ice - runoff_liters(1), runoff_liters(2) - on_floor
assert(lost > 10 and gained > 10, ("ice lost %.3f L and bare floor gained %.3f L"):format(lost, gained))
assert(math.abs(t.matter_totals().substances.water - water_before) < 1e-6, "water moles are conserved")
