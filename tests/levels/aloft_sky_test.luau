-- A ship over a planet flies in that planet's `aloft` sky
-- (docs/gamemodes/skies.md "Aloft"): the ground's air and gravity with nothing
-- underneath. On a small map in each: the cabin keeps its air, and a wrench
-- let go overboard has weight and reaches the way out below.
local WORLDS = { "cold_outdoors", "warm_outdoors", "mars_surface", "airless_ground", "cryo_hydrocarbon" }
-- One tile more than a crewman sees (`[view] radius` in mod.toml).
local BORDER = 8
local FLIGHT_S = 30
local MOLES_TOLERANCE = 1e-6

-- A sealed cabin with a porch on its east side, and sky all round.
local HULL = {
    "#####",
    "#..##",
    "#..#p",
    "#####",
}
local WIDTH = #HULL[1] + 2 * BORDER
local CABIN = { x = BORDER + 1, y = BORDER + 1 }
local PORCH = { x = BORDER + 4, y = BORDER + 2 }

local function ship_map(): string
    local rows, roof = {}, {}
    for y = 1, #HULL + 2 * BORDER do
        local hull = HULL[y - BORDER]
        local side = string.rep("s", BORDER)
        rows[y] = if hull ~= nil then side .. hull .. side else string.rep("s", WIDTH)
        -- The cap covers the cabin and its walls, not the porch.
        local cover = string.rep("s", BORDER)
        roof[y] = if hull ~= nil then cover .. "ffff" .. "s" .. cover else string.rep("s", WIDTH)
    end
    return string.format(
        [==[(
    name: "ship",
    needs: ["gravity"],
    legend: {
        's': (composition: ()),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        'p': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        'f': (composition: (components: [(component: "station_base")])),
    },
    levels: [(rows: ["%s"], structures: [(%d, %d, "player_spawn")])],
    roof: ["%s"],
)]==],
        table.concat(rows, '", "'),
        PORCH.x,
        PORCH.y,
        table.concat(roof, '", "')
    )
end

local MAP = ship_map()

local function cabin_oxygen(): number
    return assert(t.room_gas(CABIN.x, CABIN.y), "the cabin has air").o2 or 0
end

for _, world in WORLDS do
    t.world(MAP, 0, "free_build", { environment = world })
    local ground = assert(t.environment().profile)
    assert(ground.id == world and ground.beyond.below == "closed", world .. " is ground")

    t.world(MAP, 0, "free_build", { environment = world .. "_aloft" })
    local sky = assert(t.environment().profile)
    assert(sky.id == world .. "_aloft" and sky.beyond.below == "empty", world .. " is open below aloft")
    for _, field in { "kind", "gravity_m_s2", "sink_k", "insolation", "surface_temperature_k" } do
        assert((sky :: any)[field] == (ground :: any)[field], world .. " aloft keeps " .. field)
    end
    if world == "cryo_hydrocarbon" then
        assert(sky.sink_k == 200 and sky.surface_temperature_k == 200, "the ship flies in a 200 K sky")
        assert(math.abs(sky.gravity_m_s2 - 9.80665) < 1e-6, "the ship flies under standard gravity")
    end
    local blend = if ground.atmosphere ~= nil then ground.atmosphere.blend else nil
    assert((if sky.atmosphere ~= nil then sky.atmosphere.blend else nil) == blend, world .. " aloft keeps its air")

    -- This pack answers no `map.edge`, so whoever steps off stays there and is
    -- on the record; so is what they let go of.
    local walker = t.join()
    t.run_ticks(4)
    t.give(walker, "wrench")
    t.move(walker, "east")
    t.run_ticks(10)
    t.drop(walker)
    t.run_ticks(10)
    local fell: { [string]: boolean } = {}
    for _, row in t.ledger_rows("map_edge_reached") do
        if row.boundary == "below" then
            fell[tostring(row.motion)] = true
        end
    end
    assert(fell.step, "whoever steps off over " .. world .. " reaches the way out below")
    assert(fell.drop, "a wrench let go overboard over " .. world .. " reaches the way out below")

    local before = cabin_oxygen()
    assert(before > 0, "the cabin starts with air over " .. world)
    t.run_seconds(FLIGHT_S)
    local lost = before - cabin_oxygen()
    assert(math.abs(lost) < MOLES_TOLERANCE, "the cabin over " .. world .. " lost " .. lost .. " mol of oxygen")
    assert(t.exposed(CABIN.x, CABIN.y) == false, "the cabin is indoors over " .. world)
    assert(t.exposed(PORCH.x, PORCH.y) == true, "the porch is outdoors over " .. world)
end
