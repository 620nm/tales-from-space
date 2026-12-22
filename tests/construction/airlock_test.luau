local clock = require("@helpers/clock")
local composition = require("@helpers/composition")
local power = require("@helpers/power")

-- The EVA vestibule: two airlocks with three tiles of plating between
-- them, so the way out to space is a chamber you empty rather than a
-- hole you open.
--
-- Shape copied from tgstation's MetaStation "Escape Pod One"
-- (_maps/map_files/MetaStation/MetaStation.dmm, (38,147)-(38,149)): an
-- /obj/machinery/door/airlock/external at each end of a three-tile
-- /turf/open/floor/plating chamber, hull all the way round.
--
-- The spec runs the same chamber TWICE over, as a control and as the
-- real thing:
--
--   1. Unlinked -- two independent doors. Geometry alone: one door open
--      keeps the station's air, two doors open do not. The second
--      assertion is what catches a vestibule wired up wrong, because a
--      chamber that "works" by never venting at all proves nothing.
--   2. Cycle-linked -- the map's `cycle_links` naming each door's
--      partner (tg's /obj/effect/mapping_helpers/airlock/cyclelink_
--      helper, resolved by /obj/machinery/door/airlock/proc/
--      cyclelinkairlock, code/game/machinery/doors/airlock.dm:225, and
--      acted on when a door opens at :1357). Now the second door
--      cannot be held open on top of the first, so the station is safe
--      from an impatient crewman and not merely from a careful one.
--
-- Same map, one field of difference, opposite outcomes. That is the
-- whole argument for the feature.

-- A station room, an inner airlock, three tiles of vestibule, an outer
-- airlock, and space. Chamber column x = 6, doors at (5, 2) and (7, 2).
local VESTIBULE = [==[(
    name: "eva vestibule",
    environment: (gravity_m_s2: Exact(9.80665)),
    legend: {
        ' ': (composition: (substrate: Named("space"))),
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
        '_': (composition: (components: [(component: "station_base")])),
        'E': (composition: (components: [(component: "station_base")]), fixture: Some(Door)),
        'a': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        'g': (composition: (components: [(component: "station_base"), (component: "floor_tiles")]), fixture: Some(Generator)),
        '~': (composition: ()),
    },
    levels: [
        (
            rows: [
                "######## ",
                "#...a#_# ",
                "#....E_E ",
                "#...g#_# ",
                "######## ",
            ],
            structures: [(1, 2, "player_spawn"), (2, 2, "player_spawn"), (4, 1, "apn")],
            conduits: [
                (x: 1, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 1, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 2, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 2, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 3, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 3, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 4, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 4, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 6, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 6, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 1, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 1, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 2, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 2, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 3, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 3, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 4, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 4, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 5, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 5, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 6, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 6, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 7, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 7, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 1, y: 3, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 1, y: 3, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 2, y: 3, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 2, y: 3, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 3, y: 3, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 3, y: 3, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 4, y: 3, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 4, y: 3, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 6, y: 3, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 6, y: 3, conduit: "power", channel: "l2", kind: "cable", facing: 15),
            ],
        ),
    ],
    roof: [
        "........~",
        "........~",
        "........~",
        "........~",
        "........~",
    ],
)]==]

-- The same chamber, interlocked. Each airlock names the direction its
-- partner lies in, and the link resolves only because both of them do
-- (airlock.dm:235 throws away a door that does not point back).
local LINKED = VESTIBULE:gsub(
    'structures: %[%(%s*1, 2, "player_spawn"%), %(2, 2, "player_spawn"%), %(4, 1, "apn"%)%],',
    'structures: [(1, 2, "player_spawn"), (2, 2, "player_spawn"), (4, 1, "apn")],\n    cycle_links: [(5, 2, East), (7, 2, West)],'
)

-- Walk east out of the room, through the inner airlock (bump opens it),
-- and stand in the middle of the vestibule at (6, 2).
local function walk_east(p: number, n: number)
    local step = clock.deadline_ticks(0.2) + 1
    for _ = 1, n do
        t.move(p, "east")
        t.run_ticks(step) -- a step is rate-limited; give the cooldown room
    end
end

local function step_into_the_chamber(p: number, align_power: boolean?)
    walk_east(p, 3) -- across the room to the inner airlock
    if align_power then
        -- Start just after a 2 s electrical boundary so the bump, two steps,
        -- and outer-door click all land well before the next 2 s pass cuts
        -- power, keeping >1.6 s of margin before the 3 s autoclose.
        power.pass()
    end
    t.move(p, "east") -- bump the inner airlock open
    -- A door SWINGS now (tg's airlock takes 0.6s to cycle): the bump
    -- starts the motion, it does not finish it. Give the leaf its swing
    -- before asking whether it is open.
    t.run_ticks(clock.deadline_ticks(0.6) + 2)
    assert(assert(t.door_at(5, 2)).open, "bumping the inner airlock opened it")
    walk_east(p, 2) -- through the doorway into the vestibule
    local x, y = t.pos(p)
    assert(x == 6 and y == 2, "standing in the vestibule, not " .. x .. "," .. y)
end

-- ---------------------------------------------------------------
-- One door at a time: the vestibule vents, the station does not.
-- ---------------------------------------------------------------
t.world(VESTIBULE, 7)
local p = t.join()
t.tick()

assert(composition.matches(6, 2, { "station_base" }), "the vestibule deck is bare, as tg's is")
assert(composition.bare(8, 2, "space"), "and the outer airlock opens onto space")
assert(
    not assert(t.door_at(5, 2)).open and not assert(t.door_at(7, 2)).open,
    "both airlocks start shut"
)
assert(assert(t.room_pressure(2, 2)) > 90.0, "the station starts breathable")
assert(
    assert(t.room_pressure(6, 2)) > 90.0,
    "and so does the vestibule -- it is a room that holds air, not a hole"
)

step_into_the_chamber(p)

-- Let the inner airlock shut behind us. Nobody is standing in the
-- doorway, so the autoclose takes.
t.run_ticks(clock.deadline_ticks(3.0) + 5) -- the 3 s autoclose
assert(not assert(t.door_at(5, 2)).open, "the inner airlock shut behind us")
assert(assert(t.room_pressure(6, 2)) > 90.0, "the sealed chamber kept its air")

-- Now open the outer airlock, with the inner one shut.
t.click(p, 7, 2, assert(t.target_at(p, 7, 2)))
t.run_ticks(clock.deadline_ticks(0.6) + 3) -- the leaf swings; it is not open on the click tick
assert(assert(t.door_at(7, 2)).open, "the outer airlock opened")
-- Held open past its autoclose while the chamber empties. Three tiles
-- of one atmosphere leave through one doorway in about three seconds,
-- down near 6 kPa when the leaf would swing shut on its own.
--
-- Nobody holds a door open in hard vacuum by hand: a lungful of
-- nothing is 20 oxy a breath and a body is out cold at 50
-- (OXYLOSS_PASSOUT_THRESHOLD, docs/BIOLOGY.md §2). Pull the breaker
-- instead — dead motors hold the position they had, so the outer door
-- stays open, the inner one stays shut, and the chamber finishes
-- emptying with nobody's hand on it. The claim: this end vents, that
-- end does not.
power.cut({ { 4, 3 } }, { { 4, 1 } })
t.run_seconds(120)

assert(
    assert(t.room_pressure(6, 2)) < 25.0,
    "the vestibule blew out to space: " .. tostring(t.room_pressure(6, 2))
)
assert(
    assert(t.room_pressure(2, 2)) > 90.0,
    "and THE STATION DID NOT VENT: " .. tostring(t.room_pressure(2, 2))
)
assert(assert(t.room_pressure(1, 1)) > 90.0, "not in any corner of it")

-- ---------------------------------------------------------------
-- Both doors at once: the same geometry with the discipline removed.
-- ---------------------------------------------------------------
t.world(VESTIBULE, 7)
local q = t.join()
t.tick()
local before = t.room_pressure(2, 2)
assert(assert(before) > 90.0, "same station, same starting atmosphere")

step_into_the_chamber(q, true)

-- The inner airlock is still standing open behind us -- nothing has
-- shut it, because nothing links these two doors. Open the outer one
-- on top of that and the station is a straight line to vacuum.
assert(assert(t.door_at(5, 2)).open, "the inner airlock is still open behind us")
t.click(q, 7, 2, assert(t.target_at(q, 7, 2)))
t.tick() -- start the outer leaf swinging while the grid is still live

-- Trip the breaker right away so neither motor can autoclose once the
-- swing lands: dead motors hold whatever position they reach, so this
-- is the vestibule wedged open rather than a spec poking the sim. (The
-- crewman standing in it will be dragged out by the wind long before it
-- settles, which is rather the point of the assertion.)
power.cut({ { 4, 3 } }, { { 4, 1 } })
t.run_ticks(clock.deadline_ticks(0.6) + 3) -- let the outer leaf finish its swing
assert(assert(t.door_at(7, 2)).open, "and the outer one opens anyway")
t.run_seconds(120)
assert(
    assert(t.door_at(5, 2)).open and assert(t.door_at(7, 2)).open,
    "unpowered airlocks have no motors to shut themselves with"
)

local after = t.room_pressure(2, 2)
assert(
    assert(after) < assert(before) - 10.0,
    "with both airlocks open the station vents through the vestibule: "
        .. assert(before)
        .. " -> "
        .. after
)

-- ---------------------------------------------------------------
-- The same chamber, cycle-linked: the discipline becomes machinery.
-- ---------------------------------------------------------------
t.world(LINKED, 7)
local r = t.join()
t.tick()
local linked_before = t.room_pressure(2, 2)
assert(assert(linked_before) > 90.0, "same station, same starting atmosphere")

walk_east(r, 4)
t.run_ticks(clock.deadline_ticks(0.6) + 3) -- the leaf swings before it is open
assert(assert(t.door_at(5, 2)).open, "bumping the inner airlock still opens it")
walk_east(r, 2)
local rx, ry = t.pos(r)
assert(rx == 6 and ry == 2, "standing in the vestibule, not " .. rx .. "," .. ry)
assert(
    assert(t.door_at(5, 2)).open,
    "and the inner airlock is still open behind us -- nothing has asked " .. "it to shut yet"
)

-- Here is the whole feature. Opening the outer airlock CLOSES the inner
-- one, without anybody deciding to be careful (airlock.dm:1357).
t.click(r, 7, 2, assert(t.target_at(r, 7, 2)))
t.run_ticks(clock.deadline_ticks(0.6) + 3) -- both leaves swing: this one open, its partner shut
assert(assert(t.door_at(7, 2)).open, "the outer airlock opened")
assert(
    not assert(t.door_at(5, 2)).open,
    "AND THE INNER ONE SHUT ITSELF: opening one end of a cycle-linked "
        .. "airlock closes the other"
)

-- Now do exactly what vented the station in the control run: leave the
-- outer door open, with the breaker pulled so nothing can tidy up after
-- us, and watch the chamber empty on its own.
power.cut({ { 4, 3 } }, { { 4, 1 } })
t.run_seconds(120)

assert(
    assert(t.room_pressure(6, 2)) < 25.0,
    "the chamber still empties -- an interlock is not a plug: " .. tostring(t.room_pressure(6, 2))
)
local linked_after = t.room_pressure(2, 2)
assert(
    assert(linked_after) > 90.0,
    "and the station never lost its air, because the two doors were "
        .. "never open together: "
        .. assert(linked_before)
        .. " -> "
        .. linked_after
)

-- Each far door starts open without an autoclose timer. Clicking the
-- near door can shut it only through the reciprocal cycle link.
t.world([==[(
    name: "cycle-link range",
    legend: {
        '.': (composition: (components: [(component: "station_base")])),
    },
    levels: [(
        rows: ["................", "................", "................", "................"],
        structures: [
            (2, 2, "player_spawn"), (1, 2, "apn"), (13, 2, "apn"),
            (2, 1, "airlock"), (13, 1, "airlock", { "open": true }),
            (2, 3, "airlock"), (14, 3, "airlock", { "open": true }),
        ],
        cycle_links: [(2, 1, East), (13, 1, West), (2, 3, East), (14, 3, West)],
        conduits: [
            (x: 1, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            (x: 2, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            (x: 2, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            (x: 2, y: 3, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            (x: 13, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            (x: 13, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            (x: 13, y: 3, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            (x: 14, y: 3, conduit: "power", channel: "l1", kind: "cable", facing: 15),
        ],
    )],
    roof: [
        "................",
        "................",
        "................",
        "................",
    ],
)]==], 7)
local operator = t.join()
power.pass()
local function open_near_door(y: number, far_x: number): boolean
    local far = assert(t.door_at(far_x, y))
    assert(far.open and far.powered, "the far door can close")
    t.click(operator, 2, y, assert(t.target_at(operator, 2, y)))
    t.run_ticks(clock.deadline_ticks(0.6) + 3)
    assert(assert(t.door_at(2, y)).open, "the near door opened")
    return assert(t.door_at(far_x, y)).open
end
assert(not open_near_door(1, 13), "the partner 11 tiles away closes")
assert(open_near_door(3, 14), "the door 12 tiles away stays open")

-- ---------------------------------------------------------------
-- A window is a barrier. Glass in a hull holds an atmosphere back,
-- and taking it out is a breach with no breach state behind it.
-- ---------------------------------------------------------------
--
-- tg: /obj/structure/window/can_atmos_pass (code/game/objects/
-- structures/window.dm:405) returns false while the pane is anchored,
-- dense and fulltile, which is what makes a viewport a viewport. Here
-- that is `window_pane`'s `glass` occupancy on `glazing` over `grille`.
--
-- A sealed room with one tile of its north hull built as a glazed grille
-- composition, and a screwdriver and crowbar on the floor -- the fourteen
-- seconds tg charges for a plain pane.
local VIEWPORT = [==[(
    name: "viewport",
    environment: (gravity_m_s2: Exact(9.80665)),
    legend: {
        ' ': (composition: (substrate: Named("space"))),
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
        'w': (composition: (components: [(component: "station_base"), (component: "grille"), (component: "window_pane")])),
        'a': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        'g': (composition: (components: [(component: "station_base"), (component: "floor_tiles")]), fixture: Some(Generator)),
        '_': (composition: ()),
    },
    levels: [
        (
            rows: [
                "     ",
                "     ",
                "##w##",
                "#..g#",
                "#.a.#",
                "#####",
            ],
            items: [
                (2, 4, "screwdriver"),
                (3, 4, "crowbar"),
            ],
            structures: [(2, 3, "player_spawn"), (1, 3, "player_spawn"), (2, 4, "apn")],
            conduits: [
                (x: 2, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 2, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 1, y: 3, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 1, y: 3, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 2, y: 3, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 2, y: 3, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 3, y: 3, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 3, y: 3, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 1, y: 4, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 1, y: 4, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 2, y: 4, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 2, y: 4, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 3, y: 4, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 3, y: 4, conduit: "power", channel: "l2", kind: "cable", facing: 15),
            ],
        ),
    ],
    roof: [
        "_____",
        "_____",
        ".....",
        ".....",
        ".....",
        ".....",
    ],
)]==]

t.world(VIEWPORT, 7)
local w = t.join()
t.tick()

assert(
    composition.matches(2, 2, { "station_base", "grille", "window_pane" }),
    "the map shipped a glazed grille in the hull gap, got " .. composition.describe(2, 2)
)
assert(composition.bare(2, 1, "space"), "with vacuum on the far side of it")

-- One atmosphere, and it stays there.
t.run_seconds(30)
local sealed = t.room_pressure(2, 3)
assert(assert(sealed) > 90.0, "A WINDOW IN A HULL HOLDS PRESSURE: " .. sealed)

-- Take it out, the long way, with the tools tg asks for: four seconds
-- of screwdriver to unseal the pane, ten of crowbar to lever it free.
-- Every step is a click a player could make.
t.click(w, 2, 4, assert(t.target_at(w, 2, 4, "screwdriver"))) -- pick up the screwdriver
t.tick()
assert(t.hands(w).held == "screwdriver", "screwdriver in hand")
t.click_tile(w, 2, 2)
t.run_ticks(clock.deadline_ticks(4.0) + 20)
local unsealed = assert(t.structure_at(2, 2), "the unsealed pane sits over the grille")
assert(unsealed.id == "window_pane_unsealed" and unsealed.state == "unsealed", "the pane is loose in its frame")
assert(
    composition.matches(2, 2, { "station_base", "grille" }),
    "the grille stays bolted beneath the unsealed pane"
)
-- Loose is still glass in a frame, and tg agrees: the room is not open
-- to space until the pane actually comes out.
assert(
    assert(t.room_pressure(2, 3)) > 90.0,
    "an unscrewed pane is still a pane: " .. tostring(t.room_pressure(2, 3))
)

t.swap_hands(w) -- the screwdriver stays in the other hand
t.click(w, 3, 4, assert(t.target_at(w, 3, 4, "crowbar"))) -- and now the crowbar
t.tick()
assert(t.hands(w).held == "crowbar", "crowbar in hand")
t.click(w, 2, 2, assert(t.target_at(w, 2, 2, "window_pane_unsealed")))
t.run_ticks(clock.deadline_ticks(10.0) + 40)
assert(t.structure_at(2, 2) == nil, "the pane came free")
assert(
    composition.matches(2, 2, { "station_base", "grille" }),
    "leaving the bare grille standing"
)

-- And THAT is a breach -- computed, not declared. Nothing anywhere
-- stores "broken window"; a barrier simply stopped sealing, and the
-- matter engine did the rest.
t.run_seconds(60)
local vented = t.room_pressure(2, 3)
assert(
    assert(vented) < 25.0,
    "PULLING THE PANE VENTS THE ROOM: " .. assert(sealed) .. " -> " .. vented
)
