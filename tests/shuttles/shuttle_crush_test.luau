local eva = require("@helpers/eva")
local bench = require("@helpers/shuttle_bench")
local crush = t.content_module("shuttles/crush") :: any
local ui_controls = require("@helpers/ui_controls")

-- What a landing does to whoever and whatever is still on the pad.
type Direction = "north" | "south" | "east" | "west"

local function crushed(): { any }
    return t.ledger_rows("lunatic/tfs:crushed") :: any
end

local function step(player: number, direction: Direction, count: number): ()
    for _ = 1, count do
        t.move(player, direction)
        t.run_seconds(0.4)
    end
end

local function spawn(kind: string, prototype: string, x: number, y: number): number
    local made: any = t.staff_edit({ Spawn = { kind = kind, prototype = prototype, pos = { x = x, y = y, z = 0 } } })
    t.run_ticks(2)
    return assert(tonumber(made.entity), "the spawn names its entity")
end

-- The moves of the ship under test. The yard's tanker keeps its own timetable.
local function moves(): { any }
    local own: { any } = {}
    for _, row in t.ledger_rows("region_moved") :: any do
        if row.placement ~= "tanker" then
            own[#own + 1] = row
        end
    end
    return own
end

local function until_moved(count: number): ()
    for _ = 1, 30 * t.tick_hz() do
        if #moves() >= count then
            break
        end
        t.run_ticks(1)
    end
    assert(#moves() == count)
end

-- Every tile on the ground level that has this item, as "x,y".
local function lying(id: string): { string }
    local found: { string } = {}
    for y = 0, 49 do
        for x = 0, 14 do
            if table.find(t.items_at(x, y, 0), id) then
                found[#found + 1] = x .. "," .. y
            end
        end
    end
    return found
end

-- The courier's clipped corners. A pad is open ground, so things pushed off the
-- deck can come to rest in them, beside the hull.
local CORNERS = {
    ["4,21"] = true,
    ["5,21"] = true,
    ["4,22"] = true,
    ["9,21"] = true,
    ["10,21"] = true,
    ["10,22"] = true,
    ["4,31"] = true,
    ["10,31"] = true,
}

local function outside(tiles: { string }, half_width: number, length: number): boolean
    for _, tile in tiles do
        local x, y = string.match(tile, "(%d+),(%d+)")
        local column, row = tonumber(x) or 7, tonumber(y) or 21
        if math.abs(column - 7) <= half_width and row >= 21 and row < 21 + length and not CORNERS[tile] then
            return false
        end
    end
    return #tiles > 0
end

-- A death that ran out of its event's budget shows here too, as
-- `reentry_breadth_exceeded`. Breathing alone issues `matter.transfer`.
local function nothing_refused(): ()
    bench.clean()
    for _, row in t.ledger_rows("script_effect_refused") :: any do
        assert(row.effect == "matter.transfer", tostring(row.effect) .. " " .. tostring(row.why))
    end
end

-- A scheduled courier comes down on three people at once, out on the bare pad:
-- its engines leave them where they stand. One of them is only
-- watching from outside the body, and the watcher is nobody's victim.
local first = bench.world("a", 7, 11, { outdoors = true })
local second, third = t.join(), t.join()
eva.suit_up({ first, second, third })
step(first, "east", 4)
step(second, "east", 3)
step(third, "east", 2)
local victims: { [string]: boolean } = {}
for index, player in { first, second, third } do
    local x, y = t.pos(player)
    assert(x == 7 - index and y == 23, string.format("%d stands at %d,%d", index, x, y))
    victims[tostring(t.body_id(player))] = true
end
ui_controls.press(third, "/action/0")
t.run_ticks(4)
assert(assert(t.body(third)).plan == "room_observer")
until_moved(2)
local landing = t.ledger_rows("region_moved")[2]
assert(not pcall(t.body, first) and not pcall(t.body, second), "the dead have no body the tick the ship is down")
assert(assert(t.body(third)).plan == "room_observer", "the watcher over the pad is untouched")
local told = t.ledger_rows("lunatic/tfs:landing_warned") :: any
assert(told[#told].fields.on_pad == "3", `three bodies and a watcher: {told[#told].fields.on_pad}`)
for _, line in t.messages(third) do
    assert(not string.find(line, "Get off the pad", 1, true), "nobody shoos a watcher")
end
t.run_seconds(1)
nothing_refused()
local rows = crushed()
assert(#rows == 3, "three bodies give three rows, not " .. #rows)
for _, row in rows do
    assert(row.tick == landing.tick and victims[tostring(row.fields.body)], "each row names one victim")
    victims[tostring(row.fields.body)] = nil
    assert(row.fields.ship == "courier" and row.fields.placement == "arrivals" and row.fields.site == "apron_a")
    assert(row.fields.sent_by == nil and row.fields.sender_name == nil)
end
assert(#lying("human_chest") == 3 and outside(lying("human_chest"), 3, 11), "the dead lie outside the hull")
-- No body is left to look from, yet they see what killed them, from beside it.
for index, player in { first, second } do
    local hull = 0
    for y = 21, 31 do
        for _, row in t.seen_composition(player, 4, y) do
            hull += if row.kind == "component" then 1 else 0
        end
    end
    assert(hull > 0, `victim {index} sees the ship's side`)
end

-- The courier comes down on a locker with someone shut inside, and on whoever
-- dragged it there.
local hauler = bench.world("a", 7, 11, { outdoors = true, ground = '(2,25,"locker"),' })
local shut_in = t.join()
eva.suit_up({ hauler, shut_in })
t.give(shut_in, "wrench")
step(hauler, "south", 1)
bench.use(hauler, 2, 25, "locker")
step(shut_in, "west", 1)
step(shut_in, "south", 2)
step(shut_in, "east", 1)
t.drop(shut_in)
t.run_ticks(2)
bench.use(hauler, 2, 25, "locker")
assert(assert(t.structure_at(2, 25)).state == "closed")
t.pull(hauler, 2, 25, assert(t.target_at(hauler, 2, 25, "locker")))
step(hauler, "east", 4)
assert(assert(t.structure_at(5, 24)).id == "locker", "the locker stands on the pad")
local dead: { [string]: boolean } = {
    [tostring(t.body_id(hauler))] = true,
    [tostring(t.body_id(shut_in))] = true,
}
until_moved(2)
t.run_seconds(1)
nothing_refused()
rows = crushed()
assert(#rows == 2, "the hauler and the person inside, not " .. #rows)
for _, row in rows do
    assert(dead[tostring(row.fields.body)], "the row names a victim")
    dead[tostring(row.fields.body)] = nil
end
assert(#lying("wrench") == 1 and outside(lying("wrench"), 3, 11), "the wrench lies beside the ship")
for y = 20, 34 do
    for x = 0, 14 do
        local standing = t.structure_at(x, y)
        assert(not standing or standing.id ~= "locker", "the locker is wrecked")
    end
end

-- Joiners take the two spawns in turn: the second one starts in the hall. That
-- caller sends the liner up and calls it down on a newcomer.
bench.world("b", 9, 13, { outdoors = true, ground = '(8,19,"player_spawn",{"fallback":true}),' })
local caller = t.join()
t.run_ticks(3)
bench.use(caller, 8, 20, "berth_console")
until_moved(2)
t.run_seconds(1)
bench.use(caller, 8, 20, "berth_console")
t.run_seconds(6)
local newcomer = t.join()
eva.suit_up({ newcomer })
step(newcomer, "east", 3)
local newcomer_x, newcomer_y = t.pos(newcomer)
assert(newcomer_x == 5 and newcomer_y == 23)
t.messages(caller)
until_moved(4)
t.run_seconds(1)
nothing_refused()
rows = crushed()
assert(#rows == 1, "only the newcomer, not " .. #rows)
assert(rows[1].fields.ship == "liner" and rows[1].fields.site == "apron_b")
local sender = (assert(t.bodies_at(8, 19)[1]) :: any).name
assert(rows[1].fields.mind ~= nil and rows[1].fields.sent_by ~= nil)
assert(rows[1].fields.sender_name == sender, "the row names who sent the ship")

-- A pad walled to its edge leaves the body only the console's own tile, where
-- nothing can lie. Its remains go to an open tile beside that, with the blood.
local walled = bench.world("a", 7, 11, { outdoors = true })
local witness = t.join()
eva.suit_up({ walled, witness })
step(walled, "east", 3)
for y = 20, 32 do
    for _, x in { 3, 11 } do
        assert(t.set_composition(x, y, "wall", 0))
    end
end
for x = 3, 11 do
    assert(t.set_composition(x, 32, "wall", 0))
end
for corner in CORNERS do
    local x, y = string.match(corner, "(%d+),(%d+)")
    assert(t.set_composition(tonumber(x) or 0, tonumber(y) or 0, "wall", 0))
end
until_moved(1)
t.sounds(witness)
until_moved(2)
t.run_seconds(1)
nothing_refused()
assert(#crushed() == 1)
local pushed: any = nil
for _, row in t.ledger_rows("region_displaced") :: any do
    for _, one in row.displaced do
        pushed = pushed or one
    end
end
local remains = lying("human_chest")
assert(pushed.crowded and #remains == 1 and remains[1] ~= pushed.to[1] .. "," .. pushed.to[2], remains[1])
local column, row = string.match(remains[1], "(%d+),(%d+)")
local stained = t.decals_at(tonumber(column) or 0, tonumber(row) or 0)[1]
assert(stained and stained.decal == "spill", "the spill is where the remains are")
assert(assert(t.body(witness)).controllable, "the witness is conscious")
assert(table.find(t.sounds(witness), "gib"), "the death is heard")

-- Nor does a heap keep the ship up or delay a death, however large it is. What the
-- landing does not push is destroyed, and one row names all of it.
local HEAP = 4500
local gambler = bench.world("a", 7, 11, { outdoors = true })
eva.suit_up({ gambler })
t.staff_edit({ Move = { target = t.body_id(gambler), pos = { x = 7, y = 26, z = 0 } } })
for card = 1, HEAP do
    t.staff_edit({ Spawn = { kind = "item", prototype = "card", pos = { x = 5 + card % 5, y = 25 + card % 4, z = 0 } } })
    if card % 50 == 0 then
        t.run_ticks(1)
    end
end
until_moved(2)
nothing_refused()
rows = crushed()
assert(#rows == 1 and rows[1].tick == t.ledger_rows("region_moved")[2].tick, "dead the tick the ship is down")
local lost = t.ledger_rows("items_destroyed") :: any
assert(#lost == 1 and lost[1].tick == rows[1].tick, `{#lost} rows for the heap`)
t.run_seconds(1)
assert(#lost[1].items + t.count_items("card") == HEAP, "every card was pushed or is named")
assert(#lost[1].items > HEAP / 2 and t.count_items("card") >= crush.PUSH_LIMIT, "some of each")
assert(#t.script_errors() == 0)

-- Three people shut in one locker die one row each. An anchored machine on the
-- pad is destroyed, and the vessel it held is left beside the ship. Whoever
-- stands in the notch beside the bow is not under the hull.
local bystander = bench.world("a", 7, 11, { outdoors = true })
local crowd = { t.join(), t.join(), t.join() }
eva.suit_up({ bystander, crowd[1], crowd[2], crowd[3] })
local locker = spawn("structure", "locker", 2, 25)
step(bystander, "south", 1)
bench.use(bystander, 2, 25, "locker")
local packed: { [string]: boolean } = {}
for _, player in crowd do
    step(player, "west", 1)
    step(player, "south", 2)
    step(player, "east", 1)
    packed[tostring(t.body_id(player))] = true
end
bench.use(bystander, 2, 25, "locker")
t.staff_edit({ Move = { target = locker, pos = { x = 6, y = 25, z = 0 } } })
t.run_ticks(2)
assert(#t.bodies_at(2, 25) == 0 and assert(t.structure_at(6, 25)).state == "closed", "all three are shut in")
spawn("structure", "chem_heater", 4, 24)
step(bystander, "east", 1)
t.give(bystander, "beaker")
bench.use(bystander, 4, 24, "chem_heater")
assert(t.hands(bystander).held == nil and #lying("beaker") == 0, "the machine holds the vessel")
step(bystander, "north", 3)
step(bystander, "east", 1)
local spared = t.body_id(bystander)
local notch_x, notch_y = t.pos(bystander)
assert(notch_x == 4 and notch_y == 21, string.format("the bystander stands at %d,%d", notch_x, notch_y))
until_moved(2)
t.run_seconds(1)
nothing_refused()
rows = crushed()
assert(#rows == 3, "the three in the locker and nobody else, not " .. #rows)
for _, death in rows do
    assert(packed[tostring(death.fields.body)], "each row names one of them")
    packed[tostring(death.fields.body)] = nil
end
assert(t.count_items("human_chest") == 3 and outside(lying("human_chest"), 3, 11), "their parts lie beside the ship")
assert(t.body_id(bystander) == spared and assert(t.body(bystander)).animate, "the bystander lives")
local after_x, after_y = t.pos(bystander)
assert(after_x == notch_x and after_y == notch_y, "and is not even pushed")
assert(#lying("beaker") == 1 and outside(lying("beaker"), 3, 11), "the vessel lies beside the ship")
assert(#t.ledger_rows("region_displaced") > 0)
for heater_x = 0, 14 do
    for heater_y = 20, 34 do
        local standing = t.structure_at(heater_x, heater_y)
        assert(not standing or standing.id ~= "chem_heater", "the machine is gone")
    end
end

-- In the shuttle yard two people walk from the snowfield onto pad A, over
-- nothing but the map's own ground. The one who stays dies as the courier
-- touches down. The one who heeds the warning walks off again and lives.
t.world_file("shuttle_yard.ron", 0, "free_build")
local stays, leaves = t.join(), t.join()
eva.suit_up({ stays, leaves })
t.run_seconds(1)
for player, lane in { [stays] = 35, [leaves] = 38 } do
    t.staff_edit({ Move = { target = t.body_id(player), pos = { x = 15, y = lane, z = 0 } } })
end
t.run_ticks(2)
step(stays, "west", 5)
step(leaves, "west", 4)
local pad_x, pad_y = t.pos(stays)
assert(pad_x == 10 and pad_y == 35, string.format("the first walks to the middle of the pad, not %d,%d", pad_x, pad_y))
pad_x, pad_y = t.pos(leaves)
assert(pad_x == 11 and pad_y == 38, string.format("the second walks onto it too, not %d,%d", pad_x, pad_y))
local dies, lives = t.body_id(stays), t.body_id(leaves)
until_moved(1)
t.run_seconds(3)
step(leaves, "east", 4)
until_moved(2)
local touchdown = moves()[2]
assert(touchdown.target_site == "apron_a" and not pcall(t.body, stays), "whoever stays is dead as the ship is down")
t.run_seconds(1)
nothing_refused()
rows = crushed()
assert(#rows == 1 and rows[1].tick == touchdown.tick, "one death, at the touchdown, not " .. #rows)
assert(tostring(rows[1].fields.body) == tostring(dies) and rows[1].fields.ship == "courier")
assert(t.body_id(leaves) == lives and assert(t.body(leaves)).animate, "whoever walked off lives")
pad_x, pad_y = t.pos(leaves)
assert(pad_x == 15 and pad_y == 38, string.format("and is left where they stood, not %d,%d", pad_x, pad_y))

-- Somebody on a floor one level above the pad is under the ship's roof. The row
-- names the pad it landed on, and the ship it is, whatever has become of the
-- cabin wall that tells a courier from a liner.
local below = bench.world("a", 7, 11)
local lookout = t.join()
eva.suit_up({ lookout })
assert(t.set_composition(4, 9, "floor", 2))
for x = 7, 13 do
    assert(t.set_composition(x, 25, "floor", 1))
end
t.staff_edit({ Move = { target = t.body_id(lookout), pos = { x = 7, y = 25, z = 1 } } })
until_moved(2)
t.run_seconds(1)
nothing_refused()
rows = crushed()
assert(#rows == 1 and assert(t.body(below)).animate, "the lookout alone, not " .. #rows)
assert(rows[1].fields.site == "apron_a", tostring(rows[1].fields.site))
assert(rows[1].fields.ship == "courier", tostring(rows[1].fields.ship))
