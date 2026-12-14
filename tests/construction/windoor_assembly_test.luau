-- A windoor built from five sheets of reinforced glass, and taken back apart.
-- The configured circuit (access and a free side) and the flipped hand
-- reach the finished leaf and come back out with the circuit; a
-- short stack and a missing circuit refuse; a cut racing the install keeps
-- the circuit; the torch returns the glass.
-- tg: code/game/objects/structures/windoor_assembly.dm:104-408,
-- code/game/machinery/doors/windowdoor.dm:396-453.
local access_bench = require("@helpers/access_bench")
local ui_controls = require("@helpers/ui_controls")

type Facing = "north" | "east" | "south" | "west"

local FACINGS: { Facing } = { "south", "west", "north", "east" }
local SUFFIX: { [Facing]: string } = { south = "s", west = "w", north = "n", east = "e" }
local WORK = 4.5 -- every step is tg's 4 s, plus slack

-- One tool per tile on row 1 so none hides another; the frame stands at
-- FRAME, worked from the tile west of it.
local FRAME = 12
local HOME: { [string]: number } = {
    rglass = 1,
    wrench = 2,
    plasteel = 3,
    cable_coil = 4,
    airlock_electronics = 5,
    crowbar = 6,
    screwdriver = 7,
    wirecutters = 8,
    welder = 9,
}
local BENCH = "(1, 1, \"rglass\", { \"units\": 5 }), (2, 1, \"wrench\"), "
    .. "(3, 1, \"plasteel\", { \"units\": 1 }), (4, 1, \"cable_coil\", { \"units\": 5 }), "
    .. "(5, 1, \"airlock_electronics\"), (6, 1, \"crowbar\"), (7, 1, \"screwdriver\"), "
    .. "(8, 1, \"wirecutters\"), (9, 1, \"welder\"), (14, 1, \"wirecutters\")"

access_bench.world(
    "windoor assembly",
    access_bench.spawn("engineer", FRAME - 1) .. ", " .. access_bench.spawn("assistant", FRAME + 1),
    BENCH
)
local p = t.join("engineer")
local stranger = t.join("assistant")
t.run_seconds(1)

local function walk_to(x: number): ()
    local at = t.pos(p)
    local steps = 0
    while at ~= x do
        steps += 1
        assert(steps <= 30, "the walk to column " .. x .. " stalls at " .. at)
        t.move(p, if at < x then "east" else "west")
        t.run_ticks(5)
        at = t.pos(p)
    end
end

-- Puts back what the engineer holds, takes `id` from its tile and returns
-- to the frame.
local function wield(id: string): ()
    local held = t.hands(p).held
    if held ~= nil then
        walk_to(assert(HOME[held], "no home tile for " .. held))
        t.drop(p)
        t.run_ticks(2)
    end
    local home = HOME[id]
    walk_to(home + 1)
    local item = assert(t.target_at(p, home, 1, id), "the bench holds " .. id)
    t.click(p, home, 1, item)
    t.run_ticks(2)
    assert(t.hands(p).held == id, "the engineer takes up " .. id)
    walk_to(FRAME - 1)
end

local last_heard: { string } = {}
local function heard(text: string, who: number?): boolean
    last_heard = t.messages(who or p)
    for _, line in last_heard do
        if line == text then
            return true
        end
    end
    return false
end

local function frame_sprite(id: string): string
    local target = assert(t.target_at(p, FRAME, 1, id), "the frame stands as " .. id)
    local picture = assert(t.seen(p, target).layers[1], "the frame is visible")
    return picture.sprite
end

local function work_on(id: string): ()
    t.messages(p)
    t.click(p, FRAME, 1, assert(t.target_at(p, FRAME, 1, id)))
    t.run_seconds(WORK)
end

local function leaf_face(): Facing?
    for _, dir in FACINGS do
        if t.door_on_face(FRAME, 1, dir) ~= nil then
            return dir
        end
    end
    return nil
end

-- Five sheets stand a loose left-hand frame; a wrench's right click flips it.
wield("rglass")
ui_controls.build(p, "rglass", "windoor_assembly", FRAME, 1)
t.run_seconds(1)
assert(string.find(frame_sprite("windoor_assembly"), "windoor_frame_left_", 1, true), "the frame starts left-handed")
wield("wrench")
t.messages(p)
t.use_item(p, assert(t.target_at(p, FRAME, 1, "windoor_assembly")), "secondary")
t.run_ticks(2)
assert(heard("The door will now slide to the right."), "the flip is spoken")
local flipped_sprite = frame_sprite("windoor_assembly")
assert(string.find(flipped_sprite, "windoor_frame_right_", 1, true), "the frame is right-handed: " .. flipped_sprite)

-- One sheet of plasteel is short of tg's two: nothing is spent or changed.
wield("plasteel")
work_on("windoor_assembly")
assert(not heard("You reinforce the door frame."), "a short stack does not reinforce")
assert(string.find(frame_sprite("windoor_assembly"), "windoor_frame_right_", 1, true), "the frame stays plain")

-- Bolt it to its edge and wire it; a crowbar without a circuit refuses.
walk_to(HOME.plasteel)
t.drop(p)
t.run_ticks(2)
walk_to(HOME.plasteel + 1)
local sheet = assert(t.target_at(p, HOME.plasteel, 1, "plasteel"), "the sheet went back to its tile")
assert(t.stack_count(sheet) == 1, "the sheet is not spent")
wield("wrench")
work_on("windoor_assembly")
assert(heard("You secure the door frame."), "the wrench bolts the frame: " .. table.concat(last_heard, " | "))
wield("cable_coil")
work_on("windoor_assembly_anchored")
local wired = frame_sprite("windoor_assembly_anchored")
assert(string.find(wired, "windoor_frame_right_wired_", 1, true), "the frame is wired: " .. wired)
wield("crowbar")
work_on("windoor_assembly_anchored")
assert(heard("The assembly is missing electronics!"), "a frame without a circuit refuses the crowbar")
assert(frame_sprite("windoor_assembly_anchored") == wired, "the refusal changes nothing")

-- The circuit is set in hand to engineering access, free from the north
-- and the east (tg's "Unrestricted Access"), installed, and pried home.
-- The leaf frees only the north, on its axis; the board keeps both.
wield("airlock_electronics")
t.use_self(p)
t.run_ticks(2)
-- The script panel draws its offers in the order it streams them.
local function press_offer(id: string): ()
    local offers = ui_controls.rows(ui_controls.state(p).actions or {})
    local pressed = false
    for index, offer in offers do
        if offer.id == id then
            ui_controls.press(p, "/action/" .. (index - 1), nil, t.ui_document(p))
            pressed = true
        end
    end
    assert(pressed, "the circuit offers " .. id)
    t.run_ticks(2)
end
press_offer("set_access_engineering")
press_offer("toggle_free_north")
press_offer("toggle_free_east")
t.ui_close(p)

-- An assistant cuts the wires in the same tick the circuit starts in: the
-- cut lands first, the circuit stays the engineer's and no frame is readied.
local spare = assert(t.target_at(stranger, 14, 1, "wirecutters"), "spare cutters lie east")
t.click(stranger, 14, 1, spare)
t.run_ticks(2)
assert(t.hands(stranger).held == "wirecutters", "the assistant takes up the cutters")
t.messages(p)
t.messages(stranger)
t.click(p, FRAME, 1, assert(t.target_at(p, FRAME, 1, "windoor_assembly_anchored")))
t.click(stranger, FRAME, 1, assert(t.target_at(stranger, FRAME, 1, "windoor_assembly_anchored")))
t.run_seconds(WORK)
assert(heard("You cut the door frame's wires.", stranger), "the assistant cuts: " .. table.concat(last_heard, " | "))
assert(heard("Something is in the way of the door frame."), "the install is refused: " .. table.concat(last_heard, " | "))
assert(t.hands(p).held == "airlock_electronics", "the circuit is not lost")
assert(t.target_at(p, FRAME, 1, "airlock_electronics") == nil, "no second circuit is minted")
local cut = frame_sprite("windoor_assembly_anchored")
assert(string.find(cut, "windoor_frame_right_wired_", 1, true) == nil, "no frame is readied: " .. cut)
t.drop(stranger)
t.run_ticks(2)

-- Wired again, the circuit goes in.
wield("cable_coil")
work_on("windoor_assembly_anchored")
wield("airlock_electronics")
work_on("windoor_assembly_anchored")
assert(heard("You install the airlock electronics."), "the circuit goes in: " .. table.concat(last_heard, " | "))
assert(t.count_items("airlock_electronics") == 0, "the frame keeps the circuit")
wield("crowbar")
work_on("windoor_assembly_anchored")
t.run_seconds(1)
local dir = assert(leaf_face(), "the crowbar finishes a windoor on the frame's edge")
local leaf = assert(t.door_on_face(FRAME, 1, dir))
assert(not leaf.open and not leaf.moving and leaf.powered, "the finished leaf rests shut")
local door = assert(t.target_at(p, FRAME, 1, "windoor"))
local picture = assert(t.seen(p, door).layers[1])
assert(picture.sprite == "windoor_right_closed_" .. SUFFIX[dir], "the leaf keeps the flipped hand: " .. picture.sprite)

-- The circuit's grant holds: an assistant is refused for access, the
-- engineer is not.
t.messages(stranger)
t.click(stranger, FRAME, 1, assert(t.target_at(stranger, FRAME, 1, "windoor")))
t.run_seconds(1)
assert(not assert(t.door_on_face(FRAME, 1, dir)).open, "an assistant lacks engineering access")
assert(heard("Access denied.", stranger), "the refusal is access: " .. table.concat(last_heard, " | "))

-- The circuit's free north side reaches the south-facing leaf: from the
-- anchor tile, its north side, the assistant opens and shuts it by hand.
assert(dir == "south", "the frame stood facing south, so north is on its axis")
-- Its south side is the bench wall, so the knobs prove no side moved.
assert(t.field(door, "lunatic/tfs:windoor_free_north") == true, "the leaf frees the board's north")
assert(t.field(door, "lunatic/tfs:windoor_free_south") ~= true, "and not the opposite side")
assert(t.field(door, "lunatic/tfs:windoor_free_east") ~= true, "the off-axis east is masked on the leaf")
t.move(stranger, "west")
t.run_ticks(5)
assert(t.pos(stranger) == FRAME, "the assistant stands on the anchor")
t.click(stranger, FRAME, 1, assert(t.target_at(stranger, FRAME, 1, "windoor")))
t.run_seconds(1)
assert(assert(t.door_on_face(FRAME, 1, dir)).open, "the free north side lets the assistant open it")
t.click(stranger, FRAME, 1, assert(t.target_at(stranger, FRAME, 1, "windoor")))
t.run_seconds(1)
assert(not assert(t.door_on_face(FRAME, 1, dir)).open, "and shut it again")
t.move(stranger, "east")
t.run_ticks(5)

t.click(p, FRAME, 1, door)
t.run_seconds(1)
assert(assert(t.door_on_face(FRAME, 1, dir)).open, "the engineer opens the leaf")

-- Panel open, the crowbar takes the circuit out and leaves a wired frame.
wield("screwdriver")
t.messages(p)
t.click(p, FRAME, 1, door)
t.run_ticks(2)
assert(heard("You open the maintenance panel."), "the screwdriver opens the panel")
wield("crowbar")
work_on("windoor")
assert(heard("You remove the airlock electronics."), "the circuit comes out")
assert(leaf_face() == nil, "the leaf is gone")
assert(string.find(frame_sprite("windoor_assembly_anchored"), "windoor_frame_right_wired_", 1, true), "a wired frame is left")
assert(t.count_items("airlock_electronics") == 1, "the circuit lies on the deck")
local returned = assert(t.target_at(p, FRAME, 1, "airlock_electronics"), "the circuit lies by the frame")
assert(t.field(returned, "lunatic/tfs:airlock_free_sides") == "north,east", "the circuit keeps both its free sides")

-- Cutters take the wire back and a lit torch returns all five sheets.
wield("wirecutters")
work_on("windoor_assembly_anchored")
assert(heard("You cut the door frame's wires."), "the cutters take the wire")
wield("welder")
t.use_self(p)
t.run_ticks(2)
work_on("windoor_assembly_anchored")
assert(t.target_at(p, FRAME, 1, "windoor_assembly_anchored") == nil, "the torch takes the frame apart")
local glass = assert(t.target_at(p, FRAME, 1, "rglass"), "the glass is back")
assert(t.stack_count(glass) == 5, "all five sheets return")
