-- tg code/game/machinery/doors/windowdoor.dm:372-385. A doorjack sparks
-- immediately and later overrides only the same surviving windoor; a
-- crowbar shuts the damaged leaf once it is dark (:468-482).
local bench = require("@helpers/access_bench")
local clock = require("@helpers/clock")
local power = require("@helpers/power")

bench.world("windoor doorjack", bench.spawn("assistant", 4)
    .. ', (3, 1, "windoor", { "dir": "east", "access": "station.engineering" })'
    .. ', (5, 1, "windoor_secure", { "dir": "west", "paint": "right", "access": "station.engineering" })'
    .. ', (6, 1, "windoor", { "dir": "west" }), (7, 1, "windoor", { "dir": "west", "paint": "right" })',
    '(4, 1, "doorjack"), (4, 1, "crowbar")')

local p = t.join("assistant")
t.run_seconds(1.0)
assert(t.pos(p) == 4, "adjacent spawn")

local function door(x: number, dir: "north" | "east" | "south" | "west"): SpecDoorState
    return assert(t.door_on_face(x, 1, dir))
end

local function spark_count(): number
    local count = 0
    for _, sound in t.sounds(p) do
        if sound:find("windoor_spark_", 1, true) then
            count += 1
        end
    end
    return count
end

assert(door(3, "east").powered, "the station-access windoor has power")

-- A normal card follows the access rule on the powered leaf.
t.unequip(p, "id")
t.tick()
assert(t.hands(p).held == "id_assistant", "the ordinary card is held")
t.click(p, 3, 1, assert(t.target_at(p, 3, 1, "windoor")))
t.tick()
assert(not door(3, "east").moving and #t.ledger_rows("door_denied") == 1, "the ordinary card is refused")
t.equip(p)
t.run_ticks(3)

local jack = assert(t.target_at(p, 4, 1, "doorjack"))
t.click(p, 4, 1, jack)
t.tick()
assert(t.hands(p).held == "doorjack", "the doorjack is held")
t.sounds(p) -- clear the pickup sound

local powered_leaf = assert(t.target_at(p, 3, 1, "windoor"))
t.click(p, 3, 1, powered_leaf)
t.tick()
assert(not door(3, "east").open and not door(3, "east").moving, "the spark delay leaves it closed")
t.click(p, 3, 1, powered_leaf)
t.tick()
assert(not door(3, "east").open and not door(3, "east").moving, "a repeated attempt does not start another override")
assert(spark_count() == 1, "the busy leaf sparks once")

-- The 600 ms callback starts the 900 ms slide. Passage clears during that
-- slide, while its final open state waits for the end.
t.run_ticks(clock.deadline_ticks(0.6) - 1)
assert(door(3, "east").moving and not door(3, "east").open, "the delayed forced opening starts")
local before = t.pos(p)
t.move(p, "west")
t.tick()
assert(t.pos(p) == before, "the still-closed face blocks movement")
t.run_ticks(clock.deadline_ticks(0.7) - 1)
t.move(p, "west")
t.tick()
assert(t.pos(p) == 3, "movement clears before the slide completes")
assert(door(3, "east").moving and door(3, "east").open, "the last part of the slide is passable")
t.run_ticks(clock.deadline_ticks(0.2) + 2)
assert(door(3, "east").open and not door(3, "east").moving, "the powered leaf finishes opening")

-- Damage permanently refuses ordinary activation, including a close request.
t.move(p, "east")
t.tick()
assert(t.pos(p) == 4, "the player returns beside the open leaf")
t.drop(p)
t.tick()
t.click(p, 3, 1, assert(t.target_at(p, 3, 1, "windoor")))
t.tick()
assert(door(3, "east").open and not door(3, "east").moving, "ordinary use cannot close the damaged leaf")
local smoking = false
for _, line in assert(t.examine(p, 3, 1, assert(t.target_at(p, 3, 1, "windoor")))).lines do
    smoking = smoking or line == "Its access panel is smoking slightly."
end
assert(smoking, "examine shows the burned board (windowdoor.dm:389-390)")
t.click(p, 4, 1, assert(t.target_at(p, 4, 1, "doorjack")))
t.tick()
assert(t.hands(p).held == "doorjack", "the same card remains available")

-- The same card works on an unpowered secure leaf without spending a use.
power.cut({ { 1, 2 } }, { { 2, 2 } })
assert(not door(5, "west").powered, "the secure windoor has no power")
t.click(p, 5, 1, assert(t.target_at(p, 5, 1, "windoor_secure")))
t.run_ticks(clock.deadline_ticks(1.5) + 4)
assert(door(5, "west").open and not door(5, "west").moving, "the dead secure leaf opens")

-- Dark, the damaged leaf no hand can shut yields to a crowbar at once.
t.drop(p)
t.tick()
t.click(p, 4, 1, assert(t.target_at(p, 4, 1, "crowbar")))
t.tick()
assert(t.hands(p).held == "crowbar", "the crowbar is held")
t.click(p, 3, 1, assert(t.target_at(p, 3, 1, "windoor")))
t.run_seconds(1)
assert(not door(3, "east").open and not door(3, "east").moving, "the crowbar shuts the damaged dark leaf")
t.drop(p)
t.tick()
t.click(p, 4, 1, assert(t.target_at(p, 4, 1, "doorjack")))
t.tick()
assert(t.hands(p).held == "doorjack", "the card is taken back up")

-- A three-charge card still works a fourth time. Removing that last leaf
-- during the spark delay must leave no forced order behind.
t.move(p, "east")
t.run_ticks(5)
t.click(p, 6, 1, assert(t.target_at(p, 6, 1, "windoor")))
t.run_seconds(2)
assert(door(6, "west").open, "third override")
t.move(p, "east")
t.tick()
assert(t.pos(p) == 6, "the player reaches the last leaf")
local leaf_orders = #t.ledger_rows("DoorOperation")
local removed = assert(t.target_at(p, 7, 1, "windoor"))
t.click(p, 7, 1, removed)
t.tick()
assert(t.field(removed, "lunatic/tfs:windoor_damaged") == true, "the fourth override took effect")
assert(not door(7, "west").open and not door(7, "west").moving, "the removed leaf is still in its spark delay")
assert(t.destroy(removed) == nil, "the leaf is removed during the delay")
t.run_ticks(clock.deadline_ticks(1.5) + 4)
assert(t.door_on_face(7, 1, "west") == nil, "the callback cannot reopen a removed leaf")
assert(#t.ledger_rows("DoorOperation") == leaf_orders, "removal issues no forced door order")
assert(#t.script_errors() == 0, "the canceled callback leaves no script error")

-- Even a public airlock that accepts ordinary clicks ignores the doorjack.
bench.world("doorjack airlock boundary", bench.spawn("assistant", 4) .. ", " .. bench.leaf(5, "airlock"),
    '(4, 1, "doorjack")')
local crew = t.join("assistant")
t.run_seconds(1)
assert(assert(t.door_at(5, 1)).powered)
t.click(crew, 4, 1, assert(t.target_at(crew, 4, 1, "doorjack")))
t.tick()
assert(t.hands(crew).held == "doorjack")
t.click(crew, 5, 1, assert(t.target_at(crew, 5, 1, "airlock")))
t.run_seconds(2)
local airlock = assert(t.door_at(5, 1))
assert(not airlock.open and not airlock.moving and #t.ledger_rows("DoorOperation") == 0)
assert(#t.ledger_rows("door_denied") == 0 and #t.script_errors() == 0)
