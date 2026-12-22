-- The crusher: what lies on its bed is seen there, a stroke lasts what the
-- pack says and crushes at contact, strokes repeat until the switch stops
-- them, and a stroke stopped short leaves the load whole.
local clock = require("@helpers/clock")

local crusher = t.content_module("process/crusher") :: any

local X, Y = 3, 1

t.world(
    [==[(
    name: "crusher bench",
    legend: {
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
    },
    levels: [
        (
            rows: [
                "#######",
                "#.....#",
                "#.....#",
                "#.....#",
                "#######",
            ],
            structures: [
                (3, 1, "crusher"),
                (3, 2, "player_spawn"),
            ],
            items: [
                (2, 2, "crowbar"),
                (4, 2, "wrench"),
            ],
        ),
    ],
    roof: [
        ".......",
        ".......",
        ".......",
        ".......",
        ".......",
    ],
)]==],
    0
)

local p = t.join()
t.run_ticks(2)

local function press(): SpecStructureAt
    return assert(t.structure_at(X, Y), "the crusher stands")
end

local id = press().entity

local function click_press()
    local target = assert(t.target_at(p, X, Y, "crusher"), "the crusher is in view")
    t.click(p, X, Y, target)
    t.run_ticks(2)
end

local function switch()
    t.use_item(p, assert(t.target_at(p, X, Y, "crusher"), "the crusher is in view"), "secondary")
    t.run_ticks(1)
end

-- Picks `item` off the floor and sets it on the bed; the sprite it wears.
local function load_from(x: number, y: number, item: string): string
    local lying = assert(t.item_at(x, y, item), item .. " lies on the floor")
    local target = assert(t.target_at(p, x, y, item), item .. " is in view")
    t.click(p, x, y, target)
    t.run_ticks(2)
    assert(t.hands(p).held == item, item .. " is in hand")
    click_press()
    assert(t.hands(p).held == nil, item .. " leaves the hand for the bed")
    return assert(lying.sprite, item .. " wears a sprite")
end

local function shown(sprite: string): boolean
    return table.find(t.layers(p, id), sprite) ~= nil
end

local function destroyed(proto: string): { SpecLedgerRow }
    local rows: { SpecLedgerRow } = {}
    for _, row in t.ledger_rows("item_destroyed") do
        if row.proto == proto then
            rows[#rows + 1] = row
        end
    end
    return rows
end

local function strokes(): number
    return #t.ledger_rows("rig_played")
end

-- ---------------------------------------------------------------
-- 1. The load is disclosed with the crusher that holds it.
-- ---------------------------------------------------------------
assert(press().state == crusher.IDLE, "a placed crusher is idle")
local crowbar = load_from(2, 2, "crowbar")
assert(shown(crowbar), "the crowbar is drawn on the bed")

-- ---------------------------------------------------------------
-- 2. A stroke lasts the tunable and crushes on the cue's own tick.
-- ---------------------------------------------------------------
switch()
local stroke = assert(t.rig_play(id), "the switch starts a stroke")
assert(stroke.state == crusher.STRIKE, "the stroke is the strike state")
assert(math.abs(stroke.total_ms - crusher.STROKE_SECONDS * 1000) < 1, "the pack sets the length")
local length = clock.deadline_ticks(crusher.STROKE_SECONDS)
assert(stroke.end_tick - stroke.start == length, "the stroke ends on the tick its length reaches")
assert(shown(crowbar), "nothing is crushed before contact")

t.run_to_cue(id, crusher.CONTACT_CUE)
-- The art's contact frame starts 200 ms into its drawn 800.
local contact = stroke.start + clock.deadline_ticks(crusher.STROKE_SECONDS * 0.25)
local gone = destroyed("crowbar")
assert(#gone == 1 and gone[1].tick == contact, "the crowbar is crushed on the contact tick")
local seated: SpecLedgerRow? = nil
for _, row in t.ledger_rows("entity_transferred") do
    if row.reason == "crushed" then
        seated = row
    end
end
assert(seated ~= nil and seated.tick == contact, "its scrap is on the bed the same tick")

local bed_at_contact = assert(t.rig_point(id, "bed"), "the bed is painted at contact")
t.run_ticks(1)
assert(shown(crusher.SCRAP) and not shown(crowbar), "the viewer sees scrap for crowbar")
assert(table.find(t.sounds(p, X, Y), crusher.CONTACT_SOUND) ~= nil, "the crush is heard")
-- One drawn frame later the ram has driven the bed down.
t.run_ticks(clock.deadline_ticks(crusher.STROKE_SECONDS / 8))
local bed_sunk = assert(t.rig_point(id, "bed"), "the bed is painted while it is sunk")
assert(bed_sunk.offset_y ~= bed_at_contact.offset_y, "the bed moves with the lower piston")

-- ---------------------------------------------------------------
-- 3. Strokes repeat, scrap survives them, and the ram guards the bed.
-- ---------------------------------------------------------------
assert(strokes() == 1, "one switch orders one stroke")
for _ = 1, length + 2 do
    if strokes() == 2 then
        break
    end
    t.run_ticks(1)
end
local second = assert(t.rig_play(id), "the next stroke follows")
assert(strokes() == 2 and second.start >= stroke.end_tick, "it follows the first one's end")
assert(second.start <= stroke.end_tick + 1, "it waits at most a tick")
t.run_to_cue(id, crusher.CONTACT_CUE)
t.run_ticks(1)
assert(#destroyed(crusher.SCRAP) == 0 and shown(crusher.SCRAP), "scrap is not crushed again")
click_press()
assert(t.hands(p).held == nil and shown(crusher.SCRAP), "a running crusher keeps its load")

-- ---------------------------------------------------------------
-- 4. A stroke stopped short of contact leaves its load whole.
-- ---------------------------------------------------------------
switch()
assert(press().state == crusher.IDLE and t.rig_play(id) == nil, "the switch stops the crusher")
click_press()
assert(t.hands(p).held == crusher.SCRAP, "a stopped crusher gives up its load")
t.drop(p)
t.run_ticks(2)

local wrench = load_from(4, 2, "wrench")
switch()
local before = strokes()
assert(t.rig_play(id) ~= nil, "the crusher runs again")
switch()
assert(press().state == crusher.IDLE and t.rig_play(id) == nil, "it stops mid-stroke")
t.run_seconds(crusher.STROKE_SECONDS * 2)
assert(strokes() == before and press().state == crusher.IDLE, "no later stroke follows a stop")
assert(#destroyed("wrench") == 0 and shown(wrench), "the wrench was never crushed")
click_press()
assert(t.hands(p).held == "wrench", "the wrench comes back whole")
assert(#t.script_errors() == 0, "the crusher runs without script errors")
