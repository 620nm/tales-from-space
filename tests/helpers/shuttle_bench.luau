-- A host declares two empty sites of one size, free of any design key.
local bench = {}
-- Launch to landing.
local timings = t.content_module("shuttles/timings") :: any
bench.FLIGHT_SECONDS = timings.TAKEOFF_SECONDS + timings.LANDING_SECONDS
local X, APRON, TERMINAL = 7, 21, 6
-- Where the gate of a ship in flight stands on its own map (maps/ship_flight.ron).
local SKY_X, SKY_Y = 14, 10
bench.SKY_X, bench.SKY_Y = SKY_X, SKY_Y
local HOST = [==[(
    name: "Test flight",
    environment: (%s),
    legend: {
        ' ': (composition: (components: [])),
        'v': (composition: (substrate: Open, components: [])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
        '-': (composition: (components: [(component: "station_base")])),
        '|': (composition: (components: [(component: "station_base"), (component: "grille"), (component: "reinforced_window_pane")])),
    },
    blends: {
        "air": (rows: [("o2", 8.730437114532117), ("n2", 32.84307295466844)], temperature_k: 293.15, amount: per_m3),
        "thin_air": (rows: [("o2", 8.7304), ("n2", 12.0563)], temperature_k: 293.15, amount: per_m3),
        "supply": (rows: [("crude_oil", %d.0)], temperature_k: 293.15, amount: total),
        "intake": (%stemperature_k: 293.15, amount: total),
    },
    levels_below_ground: 1,
    levels: [%s],
    regions: (sites: {%s}),
)]==]

export type Setup = {
    finite_moles: number?,
    intake_moles: number?,
    dark_terminal: boolean?,
    electricians: boolean?,
    -- The berths stand in open space, without weight.
    space: boolean?,
    -- Wall to the very top all round both berths, so that only they have ground.
    pit: boolean?,
    outdoors: boolean?,
    -- More structure rows for the ground level, each ending in a comma.
    ground: string?,
    -- A floored strip of three tiles west of the pad on this row, and more
    -- cable rows for the ground level, each ending in a comma.
    shore: number?,
    cables: string?,
    -- The first row of a walled room of five rows on open ground, wall to wall with a
    -- liner that lies there in the pad's columns. Its air is thin but can be breathed.
    room_beside: number?,
    -- The terminal's bow points east, its hall beyond it.
    terminal_faces_east: boolean?,
    -- Another mode than free build, whose round has not started yet: the player
    -- is connected and has no body.
    mode: string?,
}

-- A berth: the gate's tile, and whether the ship there points east, not north.
type Berth = { read x: number, read y: number, read z: number, read east: boolean }

-- Where a tile of a north-facing berth lies at this one, `dx` and `dy` from the gate.
local function spot(berth: Berth, dx: number, dy: number): (number, number)
    if berth.east then
        return berth.x - dy, berth.y + dx
    end
    return berth.x + dx, berth.y + dy
end

local function row(berth: Berth, dx: number, dy: number, rest: string): string
    local x, y = spot(berth, dx, dy)
    return string.format("(%d,%d,%s),", x, y, rest)
end

local function apron(letter: string, berth: Berth, setup: Setup): string
    local y, level = berth.y, berth.z
    local blend = if level == 0 then "supply" else "intake"
    local pane = string.format('"window_reinforced",{"dir":"%s"}', if berth.east then "west" else "south")
    local dock = if letter == "c"
        then row(berth, 0, -1, string.format(
            '"stationary_tank",{"blend":"%s","unlimited":%s}',
            blend, tostring(if level == 2 then setup.intake_moles == nil else setup.finite_moles == nil)
        )) .. row(berth, 0, -1, pane)
        else row(berth, 0, -1, '"airlock",{"paint":"public_glass","bolted":true}')
    if letter ~= "c" and not (level == 2 and setup.dark_terminal) then
        dock ..= row(berth, -1, -2, '"generator"')
    end
    local power = ""
    if letter ~= "c" then
        for dx = -1, 0 do
            local cable_x, cable_y = spot(berth, dx, -2)
            power ..= string.format('(x:%d,y:%d,conduit:"power",channel:"l1",kind:"cable",facing:15),', cable_x, cable_y)
        end
        if level == 0 then
            power ..= setup.cables or ""
        end
        power = "conduits:[" .. power .. "],"
    end
    local spawn = if level == 0 then '(8,19,"player_spawn",{"fallback":true}),' else ""
    if setup.outdoors then
        spawn = if level == 0 then string.format('(2,%d,"player_spawn",{"fallback":true}),', y + 2) else ""
    end
    if level == 0 and setup.ground then
        spawn ..= setup.ground
    end
    local tools = ""
    if setup.electricians then
        spawn = string.format('(8,%d,"player_spawn"),', y - 2)
        tools = if level == 0 then 'items:[(8,19,"wirecutters"),(8,18,"cable_coil")],' else 'items:[(8,4,"wirecutters")],'
    end
    local air = ""
    for dy = 1, 3 do
        for dx = -2, 2 do
            if dy > 1 or dx == 0 or dx == 1 then
                air ..= row(berth, dx, -dy, '"air"')
            end
        end
    end
    local site = (if level == 0 then "apron_" else "terminal_") .. letter
    return power .. tools .. string.format(
        "structures:[%s%s%s%s], painted:[%s],",
        spawn, dock, row(berth, 1, -1, string.format('"berth_console","%s"', site)), row(berth, 1, -1, pane), air
    )
end

function bench.world(letter: string, width: number, height: number, options: Setup?): number
    local setup: Setup = options or {}
    local columns = if setup.terminal_faces_east or setup.room_beside then 22 else 15
    local levels: { [number]: { string } } = {}
    for z = -1, 3 do
        levels[z] = table.create(50, string.rep(" ", columns))
    end
    local function plot(z: number, x: number, y: number, glyph: string): ()
        local line = levels[z][y + 1]
        levels[z][y + 1] = string.sub(line, 1, x) .. glyph .. string.sub(line, x + 2)
    end
    local sites: { string } = {}
    local function site(name: string, berth: Berth): ()
        local volume: { string } = {}
        for dy = 0, height - 1 do
            for dx = -(width // 2), width // 2 do
                local x, y = spot(berth, dx, dy)
                -- The surface pad is the plain ground around it, if there is any.
                local open = berth.z > 0 or setup.space
                if open then
                    plot(berth.z - 1, x, y, "|")
                end
                for z = berth.z, berth.z + 1 do
                    if open then
                        plot(z, x, y, "v")
                    end
                    volume[#volume + 1] = string.format("(x:%d,y:%d,z:%d)", x, y, z)
                end
            end
        end
        sites[#sites + 1] = string.format(
            '"%s_%s":(reference:(x:%d,y:%d,z:%d),facing:%s,volume:[%s],supports:[(x:%d,y:%d,z:%d)])',
            name, letter, berth.x, berth.y, berth.z, if berth.east then "East" else "North",
            table.concat(volume, ","), berth.x, berth.y, berth.z - 1
        )
    end
    local surface: Berth = { x = X, y = APRON, z = 0, east = false }
    local top: Berth = if setup.terminal_faces_east
        then { x = 13, y = 12, z = 2, east = true }
        else { x = X, y = TERMINAL, z = 2, east = false }
    site("apron", surface)
    site("terminal", top)

    if setup.shore then
        local row = levels[0][setup.shore + 1]
        levels[0][setup.shore + 1] = "---" .. string.sub(row, 4)
    end

    if setup.pit then
        local west, east = X - width // 2, X + width // 2
        for z = 0, 3 do
            for line = 1, #levels[z] do
                local middle = if line <= APRON + height
                    then string.sub(levels[z][line], west + 1, east + 1)
                    else string.rep("#", width)
                levels[z][line] = string.rep("#", west) .. middle .. string.rep("#", columns - east - 1)
            end
        end
    end

    local decks: { string } = {}
    for z = -1, 3 do
        local extras = ""
        if z == 0 or z == 2 then
            local berth = if z == 0 then surface else top
            for index, line in { "#######", "#-----#", "#-----#", "#||--|#" } do
                for column = 1, #line do
                    local x, y = spot(berth, column - 4, index - 5)
                    plot(z, x, y, string.sub(line, column, column))
                    plot(z + 1, x, y, "-")
                end
            end
            extras = apron(letter, berth, setup)
            if z == 0 and setup.room_beside then
                local thin = ""
                local room = setup.room_beside
                for y = room, room + 4 do
                    for x = 12, 17 do
                        local inside = y > room and y < room + 4 and x > 12 and x < 17
                        plot(z, x, y, if inside then "-" else "#")
                        plot(z + 1, x, y, "-")
                        thin ..= if inside then string.format('(%d,%d,"thin_air"),', x, y) else ""
                    end
                end
                extras = string.gsub(extras, "painted:%[", "painted:[" .. thin)
            end
        end
        decks[#decks + 1] = '(rows:["' .. table.concat(levels[z], '","') .. '"],' .. extras .. ')'
    end
    local intake = if setup.intake_moles then string.format('rows: [("crude_oil", %d.0)], ', setup.intake_moles) else ""
    local around = if setup.space
        then "kind: Exact(space), gravity_m_s2: Exact(0.0)"
        else "kind: Exact(terrestrial), surface_temperature_k: Exact(200.0)"
    local source = string.format(HOST, around, setup.finite_moles or 8000, intake, table.concat(decks, ","), table.concat(sites, ","))
    t.world(source, 0, setup.mode or "free_build")
    local player = if setup.mode then t.connect() else t.join()
    t.run_seconds(1)
    return player
end

-- No picture of a ship jumps: no order flies it faster than TOP_SPEED tiles a
-- second on average, and none sets it down elsewhere than it was. One step is
-- let off for each launch: between the two legs of a timetable's flight, eight
-- levels up. With `strict` not even that one is, for the ship named, since tick `from`.
local TOP_SPEED = 16
local HIDDEN_LEVELS = 8
function bench.smooth(strict: number?, from: number?): ()
    local steps: { [number]: number } = {}
    for _, row in t.ledger_rows("region_moved") :: any do
        if row.target_site == "flight" then
            steps[row.arrival.instance] = (steps[row.arrival.instance] or 0) + 1
        end
    end
    local function middle(pose: any): (number, number)
        local x, y = 14.5, 16
        for _ = 1, (pose.heading / 90 + 0.5) // 1 do
            x, y = -y, x
        end
        return pose.x + x, pose.y + y
    end
    local function apart(a: any, b: any): number
        local ax, ay = middle(a)
        local bx, by = middle(b)
        return math.max(math.abs(ax - bx), math.abs(ay - by), math.abs(a.height - b.height))
    end
    for _, row in t.ledger_rows("chart_guest_placed") :: any do
        -- Half a tile of the hull's middle is not known here, on either side.
        if row.tick >= (from or 0) and (not strict or strict == row.guest) and row.from and row.from.base == row.base and apart(row.from.pose, row.pose) > 1.5 then
            local hidden = row.from.pose.height >= HIDDEN_LEVELS and row.pose.height >= HIDDEN_LEVELS
            local left = steps[row.guest] or 0
            assert(
                hidden and left > 0 and strict ~= row.guest,
                `a jump of {apart(row.from.pose, row.pose)} tiles at tick {row.tick}, from level {row.from.pose.height} to {row.pose.height}`
            )
            steps[row.guest] = left - 1
        end
    end
    for _, row in t.ledger_rows("chart_drive_ended") :: any do
        assert(row.ending ~= "removed", `it lands at tick {row.tick} while its picture is still {row.at.pose.height} levels up`)
    end
    for _, row in t.ledger_rows("chart_drive_started") :: any do
        local seconds = (row.arrives_tick - row.tick) / t.tick_hz()
        local speed = apart(row.from.pose, row.to) / seconds
        assert(row.tick < (from or 0) or speed <= TOP_SPEED, `{speed} tiles a second at tick {row.tick}`)
    end
end

function bench.clean(): ()
    bench.smooth()
    local fault = t.script_errors()[1]
    assert(not fault, if fault then fault.file .. " " .. fault.why else "")
    local refusal = t.ledger_rows("region_move_refused")[1]
    assert(not refusal, if refusal then tostring(refusal.placement) .. " " .. tostring(refusal.refusal) else "")
end

-- Spawns one thing on the deck of a ship at the apron.
function bench.aboard(kind: string, prototype: string, x: number, y: number): number
    local made: any = t.staff_edit({ Spawn = { kind = kind, prototype = prototype, pos = { x = x, y = y, z = 0 } } })
    t.run_ticks(2)
    return assert(tonumber(made.entity), prototype)
end

-- Stands a player on a tile of the ground level.
function bench.stand(player: number, x: number, y: number): ()
    t.staff_edit({ Move = { target = t.body_id(player), pos = { x = x, y = y, z = 0 } } })
    t.run_ticks(2)
end

-- Runs until the doors at the apron are bolted for a launch, which is then a
-- quarter of a second away.
function bench.last_call(): ()
    for _ = 1, 20 * t.tick_hz() do
        if assert(t.door_at(X, APRON - 1)).latches.bolted and assert(t.door_at(X, APRON)).latches.bolted then
            return
        end
        t.run_ticks(1)
    end
    error("the doors are never shut for a launch")
end

-- Where a deck tile named by its place at the apron is in flight.
function bench.aloft(x: number, y: number): (number, number)
    return x - X + SKY_X, y - APRON + SKY_Y
end

-- Runs until the ship leaves, and asserts that it left for a map of its own.
function bench.crossing(limit_seconds: number): SpecLedgerRow
    for _ = 1, limit_seconds * t.tick_hz() do
        if t.ledger_rows("region_moved")[1] then
            break
        end
        t.run_ticks(1)
    end
    bench.clean()
    local launch = assert(t.ledger_rows("region_moved")[1], "the ship leaves")
    assert((launch :: any).arrival, "the ship flies on a map of its own")
    return launch
end

function bench.use(player: number, x: number, y: number, prototype: string): ()
    local target = assert(t.target_at(player, x, y, prototype), prototype)
    t.click(player, x, y, target)
    t.run_ticks(2)
end

function bench.read(player: number): string
    local console = assert(t.target_at(player, 8, 20, "berth_console"))
    local description = assert(t.examine(player, 8, 20, console))
    return table.concat(description.lines, " ")
end

return table.freeze(bench)
