-- A plumbing bench: walled pockets of deck, water painted on them, a run on
-- layer 3 under the walls. Specs read a run's water as what left the rooms:
-- a spec has no reader for liquid in a pipe, and the world's water is booked.
local liquid_bench = {}

-- Water on painted deck, liters on a square meter.
liquid_bench.FILM_L = 3.317
liquid_bench.ONE_G = "environment: (gravity_m_s2: Exact(9.80665)),"
liquid_bench.ZERO_G = "environment: (kind: Exact(space), gravity_m_s2: Exact(0.0)),"

export type Tile = { x: number, y: number }
export type Pool = { x: number, y: number, liters: number }
export type Cable = { x: number, y: number, channel: string }
export type Bench = {
    environment: string,
    rows: { string },
    structures: string,
    items: string?,
    run: { Tile }?,
    cables: { Cable }?,
    pools: { Pool },
    job: string?,
}

local MAP = [==[(
    name: "plumbing bench",
    %s
    legend: {
        ' ': (composition: (substrate: Named("space"))),
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '_': (composition: (components: [(component: "station_base")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
        'g': (composition: (components: [(component: "station_base"), (component: "floor_tiles")]), fixture: Some(Generator)),
        'z': (composition: (substrate: Named("ground"))),
    },
    levels: [
        (
            rows: [%s],
            structures: [%s],
            items: [%s],
            conduits: [%s],
            painted: [%s],
        ),
    ],
    roof: [%s],
    blends: {%s},
)]==]

-- Builds the bench, joins a player at its `player_spawn`, runs one tick.
function liquid_bench.world(bench: Bench): number
    local rows: { string } = {}
    local roof_rows: { string } = {}
    for _, row in bench.rows do
        rows[#rows + 1] = `"{row}"`
        local roof_row = (string.gsub(row, "[^ ]", "."))
        roof_rows[#roof_rows + 1] = `"{roof_row}"`
    end
    local conduits: { string } = {}
    for _, tile in bench.run or {} do
        conduits[#conduits + 1] =
            `(x: {tile.x}, y: {tile.y}, conduit: "pipe", channel: "l3", kind: "standard", facing: 15)`
    end
    for _, cable in bench.cables or {} do
        conduits[#conduits + 1] =
            `(x: {cable.x}, y: {cable.y}, conduit: "power", channel: "{cable.channel}", kind: "cable", facing: 15)`
    end
    local painted: { string } = {}
    local blends: { string } = {}
    for index, pool in bench.pools do
        painted[#painted + 1] = `({pool.x}, {pool.y}, "pool{index}")`
        blends[#blends + 1] = string.format(
            '"pool%d": (rows: [("water", %.3f), ("o2", 26.19), ("n2", 98.53)], temperature_k: 293.15, amount: total)',
            index,
            pool.liters * 55.51
        )
    end
    t.world(
        MAP:format(
            bench.environment,
            table.concat(rows, ", "),
            bench.structures,
            bench.items or "",
            table.concat(conduits, ", "),
            table.concat(painted, ", "),
            table.concat(roof_rows, ", "),
            table.concat(blends, ", ")
        ),
        7
    )
    local player = t.join(bench.job)
    t.tick()
    return player
end

-- Liters of water on one tile, 0 on a dry one.
function liquid_bench.standing(x: number, y: number): number
    local liquid = t.room_liquid(x, y)
    return (liquid and liquid.water) or 0
end

return liquid_bench
