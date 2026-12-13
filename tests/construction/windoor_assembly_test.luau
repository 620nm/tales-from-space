-- A windoor built from five sheets of reinforced glass, and taken back apart.
-- The configured circuit and the flipped hand reach the finished leaf; a
-- short stack and a missing circuit refuse; the torch returns the glass.
-- tg: code/game/objects/structures/windoor_assembly.dm:104-408,
-- code/game/machinery/doors/windowdoor.dm:396-453.
local access_bench = require("@helpers/access_bench")
local ui_controls = require("@helpers/ui_controls")

type Facing = "north" | "east" | "south" | "west"

local FACINGS: { Facing } = { "south", "west", "north", "east" }
local SUFFIX: { [Facing]: string } = { south = "s", west = "w", north = "n", east = "e" }
local WORK = 4.5 -- every step is tg's 4 s, plus slack

local BENCH = "(4, 1, \"rglass\", { \"units\": 5 }), (4, 1, \"wrench\"), "
    .. "(4, 1, \"plasteel\", { \"units\": 1 }), (4, 1, \"cable_coil\", { \"units\": 5 }), "
    .. "(4, 1, \"airlock_electronics\"), (4, 1, \"crowbar\"), (4, 1, \"screwdriver\"), "
    .. "(4, 1, \"wirecutters\"), (4, 1, \"welder\")"

access_bench.world(
    "windoor assembly",
    access_bench.spawn("engineer", 4) .. ", " .. access_bench.spawn("assistant", 6),
    BENCH
)
local p = t.join("engineer")
local stranger = t.join("assistant")
t.run_seconds(1)

-- Puts down what the engineer holds and takes `id` from the bench tile.
local function wield(id: string): ()
    if t.hands(p).held ~= nil then
        t.drop(p)
        t.run_ticks(2)
    end
    t.click(p, 4, 1, assert(t.target_at(p, 4, 1, id), "the bench holds " .. id))
    t.run_ticks(2)
    assert(t.hands(p).held == id, "the engineer takes up " .. id)
end

local function heard(text: string): boolean
    for _, line in t.messages(p) do
        if line == text then
            return true
        end
    end
    return false
end

local function frame_sprite(id: string): string
    local target = assert(t.target_at(p, 5, 1, id), "the frame stands as " .. id)
    local picture = assert(t.seen(p, target).layers[1], "the frame is visible")
    return picture.sprite
end

local function work_on(id: string): ()
    t.messages(p)
    t.click(p, 5, 1, assert(t.target_at(p, 5, 1, id)))
    t.run_seconds(WORK)
end

local function leaf_face(): Facing?
    for _, dir in FACINGS do
        if t.door_on_face(5, 1, dir) ~= nil then
            return dir
        end
    end
    return nil
end

-- Five sheets stand a loose left-hand frame; a wrench's right click flips it.
wield("rglass")
ui_controls.build(p, "rglass", "windoor_assembly", 5, 1)
t.run_seconds(1)
assert(string.find(frame_sprite("windoor_assembly"), "windoor_frame_left_", 1, true), "the frame starts left-handed")
wield("wrench")
t.messages(p)
t.use_item(p, assert(t.target_at(p, 5, 1, "windoor_assembly")), "secondary")
t.run_ticks(2)
assert(heard("The door will now slide to the right."), "the flip is spoken")
assert(string.find(frame_sprite("windoor_assembly"), "windoor_frame_right_", 1, true), "the frame is right-handed")

-- One sheet of plasteel is short of tg's two: nothing is spent or changed.
wield("plasteel")
work_on("windoor_assembly")
assert(not heard("You reinforce the door frame."), "a short stack does not reinforce")
assert(string.find(frame_sprite("windoor_assembly"), "windoor_frame_right_", 1, true), "the frame stays plain")
assert(t.stack_count(assert(t.target_at(p, 4, 1, "plasteel"))) == 1, "the sheet is not spent")

-- Bolt it to its edge and wire it; a crowbar without a circuit refuses.
wield("wrench")
work_on("windoor_assembly")
assert(heard("You secure the door frame."), "the wrench bolts the frame")
wield("cable_coil")
work_on("windoor_assembly_anchored")
local wired = frame_sprite("windoor_assembly_anchored")
assert(string.find(wired, "windoor_frame_right_wired_", 1, true), "the frame is wired: " .. wired)
wield("crowbar")
work_on("windoor_assembly_anchored")
assert(heard("The assembly is missing electronics!"), "a frame without a circuit refuses the crowbar")
assert(frame_sprite("windoor_assembly_anchored") == wired, "the refusal changes nothing")

-- The circuit is set to engineering in hand, installed, and pried home.
wield("airlock_electronics")
t.use_self(p)
t.run_ticks(2)
ui_controls.script_action(p, "set_access_engineering")
t.run_ticks(2)
t.ui_close(p)
work_on("windoor_assembly_anchored")
assert(heard("You install the airlock electronics."), "the circuit goes in")
assert(t.count_items("airlock_electronics") == 0, "the frame keeps the circuit")
wield("crowbar")
work_on("windoor_assembly_anchored")
t.run_seconds(1)
local dir = assert(leaf_face(), "the crowbar finishes a windoor on the frame's edge")
local leaf = assert(t.door_on_face(5, 1, dir))
assert(not leaf.open and not leaf.moving and leaf.powered, "the finished leaf rests shut")
local door = assert(t.target_at(p, 5, 1, "windoor"))
local picture = assert(t.seen(p, door).layers[1])
assert(picture.sprite == "windoor_right_closed_" .. SUFFIX[dir], "the leaf keeps the flipped hand: " .. picture.sprite)

-- The circuit's grant holds: an assistant is refused, the engineer is not.
t.click(stranger, 5, 1, assert(t.target_at(stranger, 5, 1, "windoor")))
t.run_seconds(1)
assert(not assert(t.door_on_face(5, 1, dir)).open, "an assistant lacks engineering access")
t.click(p, 5, 1, door)
t.run_seconds(1)
assert(assert(t.door_on_face(5, 1, dir)).open, "the engineer opens the leaf")

-- Panel open, the crowbar takes the circuit out and leaves a wired frame.
wield("screwdriver")
t.messages(p)
t.click(p, 5, 1, door)
t.run_ticks(2)
assert(heard("You open the maintenance panel."), "the screwdriver opens the panel")
wield("crowbar")
work_on("windoor")
assert(heard("You remove the airlock electronics."), "the circuit comes out")
assert(leaf_face() == nil, "the leaf is gone")
assert(string.find(frame_sprite("windoor_assembly_anchored"), "windoor_frame_right_wired_", 1, true), "a wired frame is left")
assert(t.count_items("airlock_electronics") == 1, "the circuit lies on the deck")

-- Cutters take the wire back and a lit torch returns all five sheets.
wield("wirecutters")
work_on("windoor_assembly_anchored")
assert(heard("You cut the door frame's wires."), "the cutters take the wire")
wield("welder")
t.use_self(p)
t.run_ticks(2)
work_on("windoor_assembly_anchored")
assert(t.target_at(p, 5, 1, "windoor_assembly_anchored") == nil, "the torch takes the frame apart")
assert(t.stack_count(assert(t.target_at(p, 5, 1, "rglass"), "the glass is back")) == 5, "all five sheets return")
