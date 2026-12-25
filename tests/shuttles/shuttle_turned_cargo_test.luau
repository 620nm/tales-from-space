-- Whatever a player can build aboard goes along to a berth that faces another
-- way and back, and still works there: a machine keeps its pipes, a filled
-- pipe its gas, and a lamp its cable. `tools/test-roster-facts.mjs` holds the
-- rest of the roster to it.
local bench = require("@helpers/shuttle_bench")
local ui_controls = require("@helpers/ui_controls")

local caller, fitter = 0, 0
local function build(prototype: string, x: number, y: number, properties: { [string]: string }?): number
    local made: any = t.staff_edit({
        Spawn = { kind = "structure", prototype = prototype, pos = { x = x, y = y, z = 0 }, properties = properties },
    })
    t.run_ticks(2)
    return assert(tonumber(made.entity), prototype)
end

-- Lays one length out of the fitter's hand onto bare plating beside them.
local function lay(x: number, y: number): ()
    assert(t.set_composition(x, y, "plating", 0, "open"))
    bench.stand(fitter, x, y - 1)
    t.click_tile(fitter, x, y)
    t.run_seconds(1.5)
end

-- There and back: the liner leaves the ground pointing north and docks above
-- pointing east. `check` hears the level it stands on.
local function there_and_back(check: (level: number) -> ()): ()
    check(0)
    for _, trip in { { moves = 2, level = 2 }, { moves = 4, level = 0 } } do
        bench.stand(caller, 8, 19)
        bench.use(caller, 8, 20, "berth_console")
        t.run_seconds(10 + bench.FLIGHT_SECONDS)
        bench.clean()
        assert(#t.ledger_rows("region_moved") == trip.moves, "the ship docks")
        check(trip.level)
    end
end

caller = bench.world("b", 9, 13, { terminal_faces_east = true })
fitter = t.join()
t.give(fitter, "pipe")
for _, x in { 4, 6 } do
    lay(x, 26)
end
local evaporator = build("evaporator", 5, 26)
build("electrolyzer", 8, 26)
build("pyrolyzer", 10, 26)
build("reflection_chamber", 10, 29)
-- What is in the jar goes out into the pipe at its front.
assert(t.charge(evaporator, "n2", 2000), "gas for the outlet pipe")
t.run_seconds(1)
t.drop(fitter)
t.give(fitter, "cable_coil")
for _, x in { 4, 5 } do
    lay(x, 29)
end
build("generator", 4, 29)
build("utility_outlet_port", 5, 29)
build("light", 4, 30, { mount = "west" })
t.run_seconds(2)
local filled = 0
there_and_back(function(level: number)
    assert(t.device_port_pressure(evaporator, 0), `the inlet pipe is off on level {level}`)
    local kpa = assert(t.device_port_pressure(evaporator, 1), `the outlet pipe is off on level {level}`)
    filled = if filled == 0 then kpa else filled
    assert(kpa > 1 and math.abs(kpa - filled) < 0.05 * filled, `{kpa} kPa in the outlet pipe, not {filled}`)
    -- And more goes through: what is put into the jar comes out in the pipe.
    assert(t.charge(evaporator, "n2", 500), "gas for the jar")
    t.run_seconds(1)
    local more = assert(t.device_port_pressure(evaporator, 1))
    assert(more > kpa * 1.05, `the jar no longer empties into the pipe on level {level}: {kpa} to {more} kPa`)
    filled = more
    -- On its own cell a lamp reaches a tile and a half; on the mains, six.
    local x, y = 4, 30
    if level > 0 then
        x, y = 13 - (y - 21), 12 + (x - 7)
    end
    t.staff_edit({ Move = { target = t.body_id(fitter), pos = { x = x, y = y, z = level } } })
    t.run_ticks(4)
    local reach = 0
    for _, source in t.light_sources(fitter) do
        reach = if source[1] == x and source[2] == y then source[3] else reach
    end
    assert(reach == 6, `the lamp is off its cable on level {level}: it reaches {reach}`)
end)

caller = bench.world("b", 9, 13, { terminal_faces_east = true })
fitter = t.join()
build("airlock_wide", 6, 25)
t.give(fitter, "cable_coil")
lay(7, 29)
t.drop(fitter)
build("grav_smes", 7, 30)
there_and_back(function(level: number)
    local x, y = 7, 28
    if level > 0 then
        x, y = 13 - (y - 21), 12 + (x - 7)
    end
    t.staff_edit({ Move = { target = t.body_id(fitter), pos = { x = x, y = y, z = level } } })
    t.run_ticks(4)
    local at_x, at_y = if level == 0 then 7 else x - 1, if level == 0 then 29 else y
    t.click(fitter, at_x, at_y, assert(t.target_at(fitter, at_x, at_y, "grav_smes")))
    t.run_ticks(4)
    local live = ui_controls.live(ui_controls.state(fitter))
    local ports: any = ui_controls.record(live.ports).value
    assert(#ports == 1, `{#ports} ports on a cable on level {level}`)
    local side = if level == 0 then "engine.cell.north" else "engine.cell.east"
    assert(ports[1].cell_key == side, `the cable is on {ports[1].cell_key}, not {side}`)
end)
