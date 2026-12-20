-- The two windoor grades share one face, two paints and four aims. A bump
-- checks credentials; an ordinary open click leaves a public leaf held open.
-- tg: code/game/machinery/doors/windowdoor.dm:95-111,143-154,238-258.
local clock = require("@helpers/clock")
local access_bench = require("@helpers/access_bench")

type Facing = "north" | "east" | "south" | "west"
type Paint = "left" | "right"
type WindoorId = "windoor" | "windoor_secure"
type Grade = { id: WindoorId, sprite: string, access: string }

local FACINGS: { Facing } = { "south", "west", "north", "east" }
local FACING_SUFFIX: { [Facing]: string } = {
    south = "s",
    west = "w",
    north = "n",
    east = "e",
}
local PAINTS: { Paint } = { "left", "right" }
local GRADES: { Grade } = {
    { id = "windoor", sprite = "windoor", access = "station.engineering" },
    { id = "windoor_secure", sprite = "windoor_secure", access = "" },
}

local function properties(dir: Facing, paint: Paint, access: string): string
    return '{ "dir": "' .. dir .. '", "paint": "' .. paint .. '", "access": "'
        .. access .. '" }'
end

-- Keep the four directions together on the existing powered access bench.
for _, grade in GRADES do
    for _, paint in PAINTS do
        local placements: { string } = {}
        local players: { number } = {}
        for direction_index, dir in FACINGS do
            local x = 5 + (direction_index - 1) * 2
            placements[#placements + 1] = access_bench.spawn("assistant", x - 1)
            placements[#placements + 1] = access_bench.leaf(
                x,
                grade.id,
                properties(dir, paint, grade.access)
            )
        end
        access_bench.world(
            grade.id .. " " .. paint .. " faces",
            table.concat(placements, ", "),
            ""
        )
        for _ in FACINGS do
            players[#players + 1] = t.join("assistant")
        end
        t.run_seconds(1)

        for direction_index, dir in FACINGS do
            local x = 5 + (direction_index - 1) * 2
            local leaf = assert(t.door_on_face(x, 1, dir), "dir owns the rotated face")
            assert(not leaf.open and not leaf.moving, "the leaf starts shut at rest")
            assert(leaf.powered, "the access bench feeds the leaf")
            for _, other in FACINGS do
                if other ~= dir then
                    assert(t.door_on_face(x, 1, other) == nil, "the other edges stay clear")
                end
            end

            local target = assert(t.target_at(players[direction_index], x, 1, grade.id))
            local seen = t.seen(players[direction_index], target)
            local picture = assert(seen.layers[1], "the closed leaf is visible")
            assert(
                picture.sprite
                    == grade.sprite .. "_" .. paint .. "_closed_" .. FACING_SUFFIX[dir],
                "the " .. paint .. " paint follows " .. dir .. " orientation"
            )
        end
    end
end

local function behavior_world(
    name: string,
    id: WindoorId,
    paint: Paint,
    access: string,
    engineering_card: boolean
): number
    local item = if engineering_card then '(4, 1, "id_engineering")' else ""
    local structures = access_bench.spawn("assistant", 4)
        .. ", "
        .. access_bench.leaf(5, id, properties("west", paint, access))
    access_bench.world(name, structures, item)
    local p = t.join("assistant")
    t.run_seconds(1)
    assert(assert(t.door_on_face(5, 1, "west")).powered, "the APC feeds the windoor")
    return p
end

local function door(): SpecDoorState
    return assert(t.door_on_face(5, 1, "west"), "the west face remains a door")
end

local function run_until(tick: number): ()
    local now = t.now()
    if now < tick then
        t.run_ticks(tick - now)
    end
end

local function bump_open(p: number): number
    t.move(p, "east")
    t.run_ticks(1)
    local started = t.now()
    local state = door()
    assert(state.moving and not state.open, "a bump starts a closed leaf sliding")
    return started
end

local function finish_open(started: number): number
    run_until(started + clock.deadline_ticks(0.7) - 1)
    assert(not door().open, "the leaf still blocks before 0.7 s")
    run_until(started + clock.deadline_ticks(0.7))
    assert(door().open and door().moving, "passage clears at 0.7 s during the slide")
    run_until(started + clock.deadline_ticks(0.9))
    assert(door().open and not door().moving, "the leaf rests open at 0.9 s")
    return t.now()
end

local function start_autoclose(rest: number, seconds: number): number
    local due = rest + clock.deadline_ticks(seconds)
    run_until(due - 1)
    assert(door().open and not door().moving, "the open wait lasts to its deadline")
    run_until(due)
    assert(door().open and door().moving, "the door starts closing at its deadline")
    return due
end

local function finish_close(due: number): ()
    run_until(due + clock.deadline_ticks(0.2) - 1)
    assert(door().open and door().moving, "the doorway remains clear before 0.2 s")
    run_until(due + clock.deadline_ticks(0.2))
    assert(not door().open and door().moving, "closing seals passage at 0.2 s")
    run_until(due + clock.deadline_ticks(0.9))
    assert(not door().open and not door().moving, "the leaf rests shut at 0.9 s")
end

-- A standard leaf checks the held credential on a bump. Its nonempty access
-- requirement gets the 5 s wait, regardless of paint or secure grade.
-- The refusal flashes the leaf's deny art for its 0.4 s (windoor.dmi
-- `leftdeny`), then the shut picture returns.
local restricted = behavior_world("restricted windoor", "windoor", "left", "station.engineering", true)
local function leaf_sprite(): string
    return assert(t.seen(restricted, assert(t.target_at(restricted, 5, 1, "windoor"))).layers[1]).sprite
end
local denials = #t.ledger_rows("door_denied")
t.move(restricted, "east")
t.run_ticks(2)
assert(leaf_sprite() == "windoor_left_deny_w", "a refused bump flashes the deny art: " .. leaf_sprite())
t.run_ticks(clock.deadline_ticks(0.4))
assert(leaf_sprite() == "windoor_left_closed_w", "the shut picture returns: " .. leaf_sprite())
assert(not door().open and not door().moving, "an assistant cannot bump through engineering access")
assert(#t.ledger_rows("door_denied") > denials, "the denied bump is recorded")
local x, y = t.pos(restricted)
assert(x == 4 and y == 1, "the refused bump leaves the assistant in place")
t.click(restricted, 4, 1, assert(t.target_at(restricted, 4, 1, "id_engineering")))
t.run_ticks(2)
assert(t.hands(restricted).held == "id_engineering", "the engineering card is presented")

t.sounds(restricted)
local opening = bump_open(restricted)
t.run_ticks(clock.deadline_ticks(0.3))
t.move(restricted, "east")
t.run_ticks(1)
t.click(restricted, 5, 1, assert(t.target_at(restricted, 5, 1, "windoor")))
t.run_ticks(1)
assert(door().moving and not door().open, "a second bump and click do not restart the slide")
local restricted_rest = finish_open(opening)
local slides = 0
for _, sound in t.sounds(restricted) do
    if sound == "windoor_slide" then
        slides += 1
    end
end
assert(slides == 1, "a repeated bump does not replay the motor sound")
local restricted_close = start_autoclose(restricted_rest, 5)
finish_close(restricted_close)

local function public_bump_case(name: string, id: WindoorId): ()
    local p = behavior_world(name, id, "right", "", false)
    local started = bump_open(p)
    local rest = finish_open(started)
    start_autoclose(rest, 8)
end

-- The public secure leaf and an ordinary public leaf share the 8 s wait:
-- emptiness of the access requirement, not the grade, selects the delay.
public_bump_case("public secure windoor", "windoor_secure")
public_bump_case("public standard windoor", "windoor")

-- A click is a manual hold. It reaches rest, but the bump-only timeout never arms.
local manual = behavior_world("manually opened public windoor", "windoor_secure", "left", "", false)
t.click(manual, 5, 1, assert(t.target_at(manual, 5, 1, "windoor_secure")))
t.run_ticks(clock.deadline_ticks(0.9) + 2)
assert(door().open and not door().moving, "the clicked leaf rests open")
t.run_seconds(10)
assert(door().open and not door().moving, "a manual public open remains held indefinitely")

-- The mapped bench (tests/maps/windoor.ron) boots every grade, hand and edge
-- from its own file: the left hand shut, the right hand resting open.
t.world_file("windoor.ron", 0)
t.run_seconds(1)
for row, grade in GRADES do
    local bench_y = row * 2 - 1
    for paint_index, paint in PAINTS do
        for direction_index, dir in FACINGS do
            local bench_x = (paint_index - 1) * 8 + direction_index * 2
            local leaf = assert(t.door_on_face(bench_x, bench_y, dir), grade.id .. " " .. paint .. " owns its " .. dir .. " face")
            assert(leaf.open == (paint == "right") and not leaf.moving, "the mapped leaf rests as authored")
            assert(leaf.powered, "the bench's APC feeds every mapped leaf")
        end
    end
end

-- A mapped leaf of either hand that never held a circuit comes apart to a
-- wired frame of its own hand and a circuit carrying its access
-- (windowdoor.dm:407-453).
local function take_up(p: number, x: number, id: string): ()
    local item = assert(t.target_at(p, x, 1, id), "the bench holds " .. id)
    t.click(p, x, 1, item)
    t.run_ticks(2)
    assert(t.hands(p).held == id, "the engineer takes up " .. id)
end

for _, paint in PAINTS do
    access_bench.world(
        "mapped " .. paint .. " windoor apart",
        access_bench.spawn("engineer", 4) .. ", " .. access_bench.leaf(5, "windoor", properties("south", paint, "station.engineering")),
        '(3, 1, "screwdriver"), (2, 1, "crowbar")'
    )
    local p = t.join("engineer")
    t.run_seconds(1)
    t.click(p, 5, 1, assert(t.target_at(p, 5, 1, "windoor")))
    t.run_seconds(1)
    assert(assert(t.door_on_face(5, 1, "south")).open, "the engineer opens the mapped leaf")
    take_up(p, 3, "screwdriver")
    t.click(p, 5, 1, assert(t.target_at(p, 5, 1, "windoor")))
    t.run_ticks(2)
    t.drop(p)
    t.move(p, "west")
    t.run_ticks(5)
    take_up(p, 2, "crowbar")
    t.move(p, "east")
    t.run_ticks(5)
    t.click(p, 5, 1, assert(t.target_at(p, 5, 1, "windoor")))
    t.run_seconds(4.5)
    assert(t.door_on_face(5, 1, "south") == nil, "the " .. paint .. " leaf is gone")
    local frame = assert(t.target_at(p, 5, 1, "windoor_assembly_anchored"), "a frame is left")
    local sprite = assert(t.seen(p, frame).layers[1]).sprite
    assert(sprite == "windoor_frame_" .. paint .. "_wired_s", "the frame keeps the " .. paint .. " hand: " .. sprite)
    local board = assert(t.target_at(p, 5, 1, "airlock_electronics"), "a circuit comes out of a mapped leaf")
    assert(t.field(board, "lunatic/tfs:airlock_access") == "station.engineering", "the circuit carries the leaf's access")
end
