-- A host declares three empty sites of one size, free of any design key.
local bench = {}
-- Launch to landing: a takeoff of five seconds and a landing of ten
-- (content/regions/motions.ron).
bench.FLIGHT_SECONDS = 15
local X, APRON, TRANSIT, TERMINAL = 7, 21, 36, 6
local HOST = [==[(
    name: "Test flight",
    environment: (kind: Exact(terrestrial), surface_temperature_k: Exact(94.0)),
    legend: {
        ' ': (composition: (components: [])),
        'v': (composition: (substrate: Open, components: [])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
        '-': (composition: (components: [(component: "station_base")])),
        '|': (composition: (components: [(component: "station_base"), (component: "grille"), (component: "reinforced_window_pane")])),
    },
    blends: {
        "air": (rows: [("o2", 8.730437114532117), ("n2", 32.84307295466844)], temperature_k: 293.15, amount: per_m3),
        "supply": (rows: [("crude_oil", %d.0)], temperature_k: 293.15, amount: total),
        "intake": (%stemperature_k: 293.15, amount: total),
    },
    levels_below_ground: 1,
    levels: [%s],
    regions: (sites: {%s}),
)]==]

type Setup = {
    finite_moles: number?,
    intake_moles: number?,
    dark_terminal: boolean?,
    electricians: boolean?,
    outdoors: boolean?,
    -- More structure rows for the ground level, each ending in a comma.
    ground: string?,
    -- A floored strip of three tiles west of the pad on this row, and more
    -- cable rows for the ground level, each ending in a comma.
    shore: number?,
    cables: string?,
}

local function apron(letter: string, y: number, level: number, setup: Setup): string
    local blend = if level == 0 then "supply" else "intake"
    local dock = if letter == "c"
        then string.format(
            '(7,%d,"stationary_tank",{"blend":"%s","unlimited":%s}),(7,%d,"window_reinforced",{"dir":"south"}),',
            y - 1, blend, tostring(if level == 2 then setup.intake_moles == nil else setup.finite_moles == nil), y - 1
        )
        else string.format('(7,%d,"airlock",{"paint":"public_glass","bolted":true}),', y - 1)
    if letter ~= "c" and not (level == 2 and setup.dark_terminal) then
        dock ..= string.format('(6,%d,"generator"),', y - 2)
    end
    local power = if letter == "c" then "" else string.format(
        'conduits:[(x:6,y:%d,conduit:"power",channel:"l1",kind:"cable",facing:15),'
            .. '(x:7,y:%d,conduit:"power",channel:"l1",kind:"cable",facing:15),%s],',
        y - 2, y - 2, if level == 0 then setup.cables or "" else ""
    )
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
    local air: { string } = {}
    for dy = 1, 3 do
        for x = 5, 9 do
            if dy > 1 or x == 7 or x == 8 then
                air[#air + 1] = string.format('(%d,%d,"air")', x, y - dy)
            end
        end
    end
    return power .. tools .. string.format(
        'structures:[%s%s(8,%d,"berth_console","%s"),(8,%d,"window_reinforced",{"dir":"south"})], painted:[%s],',
        spawn, dock, y - 1, letter, y - 1, table.concat(air, ",")
    )
end

function bench.world(letter: string, width: number, height: number, options: Setup?): number
    local setup: Setup = options or {}
    local levels: { [number]: { string } } = {}
    for z = -1, 3 do
        levels[z] = table.create(50, "               ")
    end
    local sites: { string } = {}
    local margin = string.rep(" ", (15 - width) // 2)
    local function site(name: string, y: number, z: number): ()
        local volume: { string } = {}
        for row = y, y + height - 1 do
            -- The surface pad is the plain ground around it.
            if z > 0 then
                levels[z - 1][row + 1] = margin .. string.rep("|", width) .. margin
            end
            for layer = z, z + 1 do
                if z > 0 then
                    levels[layer][row + 1] = margin .. string.rep("v", width) .. margin
                end
                for column = X - width // 2, X + width // 2 do
                    volume[#volume + 1] = string.format("(x:%d,y:%d,z:%d)", column, row, layer)
                end
            end
        end
        sites[#sites + 1] = string.format(
            '"%s_%s":(reference:(x:7,y:%d,z:%d),facing:North,volume:[%s],supports:[(x:7,y:%d,z:%d)])',
            name, letter, y, z, table.concat(volume, ","), y, z - 1
        )
    end
    site("apron", APRON, 0)
    site("transit", TRANSIT, 1)
    site("terminal", TERMINAL, 2)

    if setup.shore then
        local row = levels[0][setup.shore + 1]
        levels[0][setup.shore + 1] = "---" .. string.sub(row, 4)
    end

    local decks: { string } = {}
    for z = -1, 3 do
        local extras = ""
        if z == 0 or z == 2 then
            local y = if z == 0 then APRON else TERMINAL
            levels[z][y - 3] = "    #######    "
            levels[z][y - 2] = "    #-----#    "
            levels[z][y - 1] = "    #-----#    "
            levels[z][y] = "    #||--|#    "
            for i = y - 3, y do
                levels[z + 1][i] = "    -------    "
            end
            extras = apron(letter, y, z, setup)
        end
        decks[#decks + 1] = '(rows:["' .. table.concat(levels[z], '","') .. '"],' .. extras .. ')'
    end
    local intake = if setup.intake_moles then string.format('rows: [("crude_oil", %d.0)], ', setup.intake_moles) else ""
    local source = string.format(HOST, setup.finite_moles or 8000, intake, table.concat(decks, ","), table.concat(sites, ","))
    t.world(source, 0, "free_build")
    local player = t.join()
    t.run_seconds(1)
    return player
end

function bench.clean(): ()
    local fault = t.script_errors()[1]
    assert(not fault, if fault then fault.file .. " " .. fault.why else "")
    local refusal = t.ledger_rows("region_move_refused")[1]
    assert(not refusal, if refusal then tostring(refusal.placement) .. " " .. tostring(refusal.refusal) else "")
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
