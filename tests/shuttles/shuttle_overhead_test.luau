local eva = require("@helpers/eva")
local bench = require("@helpers/shuttle_bench")

-- What a landing ship tells the people below: its shadow first, its hull once
-- it is low (`levels.exterior` in content/capabilities.luau), and nothing at
-- all to somebody under a roof.
type Told = { footprint: number?, looks: number?, poses: number, all: number }

local watcher = bench.world("a", 7, 11, { outdoors = true })
local sheltered = t.join()
eva.suit_up({ watcher, sheltered })

-- A closed room astern of the pad, right under the approach: walls round one tile, and a roof over all nine.
for x = 6, 8 do
    for y = 33, 35 do
        local inside = x == 7 and y == 34
        assert(t.set_composition(x, y, if inside then "floor" else "wall", 0))
        assert(t.set_composition(x, y, "floor", 1))
    end
end
local function place(player: number, x: number, y: number): ()
    t.staff_edit({ Move = { target = t.body_id(player), pos = { x = x, y = y, z = 0 } } })
end
place(sheltered, 7, 34)
place(watcher, 2, 30)

-- Every message about a grid overhead, by when the first of its kind came.
-- Guest grids have frames of their own; frame 0 is the map the viewer is on.
local function note(player: number, told: Told): ()
    for _, frame in t.received(player) :: any do
        local looks = frame.kind == "CompositionAppearanceDocument" and frame.document ~= 0 and frame.op ~= "clear"
        local footprint = frame.kind == "GridFootprintDocument" and frame.op ~= "clear"
        if looks or footprint or frame.kind == "GridPoseDocument" or frame.kind == "GridFrameDocument"
            or frame.kind == "OpenSkyDocument"
        then
            told.all += 1
        end
        if looks then
            told.looks = told.looks or told.all
        elseif footprint then
            told.footprint = told.footprint or told.all
        elseif frame.kind == "GridPoseDocument" and not told.looks then
            told.poses += 1
        end
    end
end

t.received(watcher)
t.received(sheltered)
local outside: Told = { poses = 0, all = 0 }
local indoors: Told = { poses = 0, all = 0 }
for _ = 1, 120 do
    if #t.ledger_rows("region_moved") == 2 then
        break
    end
    t.run_seconds(0.25)
    note(watcher, outside)
    note(sheltered, indoors)
end
bench.clean()
assert(#t.ledger_rows("region_moved") == 2, "the courier is down")
assert(assert(t.body(watcher)).controllable and assert(t.body(sheltered)).controllable, "both observers are conscious")
local x, y = t.pos(sheltered)
assert(x == 7 and y == 34, "nobody left the room")
assert(outside.footprint, "the shadow is told")
assert(outside.looks, "and the hull, once it is low")
assert(outside.footprint < outside.looks, `the shadow comes first: {outside.footprint}, then {outside.looks}`)
assert(outside.poses >= 5, `the shadow moves for a while on its own, not {outside.poses} poses`)
assert(indoors.all == 0, `nothing is told under a roof, not {indoors.all} messages`)
