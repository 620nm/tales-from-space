-- THE EXCHANGER: a bag you walk a machine's sockets with, and the one
-- gesture in this pack that upgrades something already standing.
--
-- tg's rapid part exchange device (`part_replacer.dm`,
-- `_machinery.dm`'s `exchange_parts`): click a machine with it and
-- every socket it holds a strictly better part for gets one, while
-- what came out goes back into the bag -- so a tech walks a row of
-- machines without stopping to tidy, and one pass leaves them carrying
-- as many parts as they set out with.
--
-- The whole of "is this an upgrade for that" is two numbers compared
-- (items/part_replacer.luau), so nothing below names a socket word or
-- a machine id from the tool's side. What the spec asserts is the four
-- things a crewman could see: the panel, the bag, the round record,
-- and the beaker.

-- UI labels are tagged: `plain` carries display text; `keyed` carries a
-- namespaced reference and args. Assertions keep those shapes distinct.
local ui_controls = require("@helpers/ui_controls")

-- A socket's two numbers arrive in the live `parts` reading.
local function worth(slot: ui_controls.Record): (number, number)
    return ui_controls.number(slot.tier), ui_controls.number(slot.efficiency)
end

-- Ordered socket rows come from a panel opened with a BARE hand -- a
-- click with something in it is that thing being used.
local function socket_rows(p: number, x: number, y: number, expected: number): { ui_controls.Record }
    t.click(p, x, y, assert(t.target_at(p, x, y)))
    t.tick()
    local rows = ui_controls.parts(t.ui(p))
    assert(#rows == expected, "expected socket rows: " .. #rows)
    t.ui_close(p)
    return rows
end

local function socket(p: number, x: number, y: number): ui_controls.Record
    local rows = socket_rows(p, x, y, 1)
    return rows[1]
end

-- The same bench the reaction chamber's own spec uses, with the tool
-- and its cargo on the deck beside the crewman.
t.world(
    [==[(
    name: "exchange bench",
    legend: {
        ' ': (composition: (substrate: Named("space"))),
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
        'o': (composition: (components: [(component: "station_base"), (component: "floor_tiles")]), fixture: Some(Outlet)),
        'a': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        'g': (composition: (components: [(component: "station_base"), (component: "floor_tiles")]), fixture: Some(Generator)),
    },
    levels: [
        (
            rows: [
                "#######",
                "#o.a#g#",
                "#.#####",
                "#######",
            ],
            structures: [(2, 1, "chem_heater"), (1, 1, "player_spawn"), (1, 2, "thermomachine", "off")],
            items: [
                (1, 1, "beaker.libital"),
                (1, 1, "part_replacer"),
                (1, 1, "micro_laser.tier3"),
                (1, 1, "micro_laser.tier2"),
                (1, 1, "micro_laser.tier3"),
                (1, 1, "matter_bin.tier2"),
                (1, 1, "matter_bin.tier3"),
                (1, 1, "capacitor.tier4"),
                (1, 1, "scanning_module.tier4"),
            ],
            conduits: [
                (x: 1, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 1, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 2, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 2, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 3, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 3, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 4, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 4, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 5, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 5, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
            ],
        ),
    ],
    roof: [
        ".......",
        ".......",
        ".......",
        ".......",
    ],
)]==],
    0
)

local p = t.join()
t.run_seconds(1)

-- ---------------------------------------------------------------
-- ONE: LOADING THE BAG IS THE ORDINARY GESTURE.
--
-- A container in the off hand takes what the working hand is holding
-- (sim/offhand.rs), which is tg's own flow of holding the toolbox in
-- one hand and the tool in the other. The exchanger is a bag like any
-- other and there is no second road into one.
-- ---------------------------------------------------------------
t.click(p, 1, 1, assert(t.target_at(p, 1, 1, "part_replacer")))
t.run_ticks(2)
assert(t.hands(p).held == "part_replacer", "the exchanger is in hand")
t.swap_hands(p)
t.click(p, 1, 1, assert(t.target_at(p, 1, 1, "micro_laser.tier3")))
t.run_ticks(2)
assert(t.hands(p).held == "micro_laser.tier3", "and a rung three laser in the other")

t.use_on_other(p)
t.run_ticks(2)
assert(t.hands(p).held == nil, "putting one into the other empties the working hand")
t.swap_hands(p)
assert(t.hands(p).held == "part_replacer", "the bag is the thing still held")
assert(
    assert(t.examine_held_stored(p, 1)).title == "ultra-high-power micro-laser",
    "and it is what is in the bag"
)

-- ---------------------------------------------------------------
-- TWO: THE CHAMBER, BEFORE ANYBODY TOUCHED IT.
--
-- A beaker goes in, the dial goes to 350, and the element runs against
-- the plain rung of the ladder. Everything after this is measured
-- against what it does here.
-- ---------------------------------------------------------------
t.swap_hands(p)
local beaker = assert(t.target_at(p, 1, 1, "beaker.libital"))
t.click(p, 1, 1, assert(t.target_at(p, 1, 1, "beaker.libital")))
t.run_ticks(2)
assert(t.hands(p).held == "beaker.libital", "the beaker is in hand")
t.click(p, 2, 1, assert(t.target_at(p, 2, 1)))
t.run_ticks(2)
assert(t.hands(p).held == nil, "and clicking the chamber with it puts it in")

local before = socket(p, 2, 1)
assert(
    ui_controls.text(before.name) == "micro-laser",
    "nobody has upgraded it: " .. ui_controls.text(before.name)
)
local tier, eff = worth(before)
assert(
    tier == 1 and math.abs(eff - 1.0) < 1e-9,
    "the plain rung, worth the plain part: " .. tier .. " " .. eff
)

t.click(p, 2, 1, assert(t.target_at(p, 2, 1)))
t.tick()
assert(
    ui_controls.live_value(t.ui(p), "dock.vessel") == "beaker (libital)",
    "with the beaker docked"
)
ui_controls.set(p, "temperature", 350)
ui_controls.toggle(p, "on")
t.run_ticks(2)
t.ui_close(p)

-- tg's element closes a fixed FRACTION of the remaining gap every pass
-- (chem_heater.dm:172), so what a window of time measures is not a
-- rate of kelvin but a rate of CLOSING: the gap at the end of a window
-- over the gap at its start. That fraction is the one thing the laser
-- moves, and the two windows below are the same length and both
-- measured with nothing else happening in them.
local function gap()
    return 350.0 - assert(t.holder_k(beaker))
end

local WINDOW_S = 6
local plain_open = gap()
t.run_seconds(WINDOW_S)
local plain_shut = gap()
assert(
    plain_shut < plain_open,
    "the plain chamber is climbing: " .. plain_open .. " -> " .. plain_shut
)

-- ---------------------------------------------------------------
-- THREE: ONE CLICK, AND THE SOCKET IS SOMEBODY ELSE'S PART.
-- ---------------------------------------------------------------
local function part_swaps(): { SpecLedgerRow }
    local found: { SpecLedgerRow } = {}
    for _, r in ipairs(t.ledger_rows("entity_transferred")) do
        if r.reason == "part_swap" then
            table.insert(found, r)
        end
    end
    return found
end

t.swap_hands(p)
assert(t.hands(p).held == "part_replacer", "the exchanger comes back out")
local _ = t.messages(p)
local chamber = assert(t.target_at(p, 2, 1))
t.click(p, 2, 1, chamber)
t.run_ticks(2)
assert(
    table.concat(t.messages(p), " | "):find("swap out 1", 1, true) ~= nil,
    "the tool says what it did: " .. table.concat(t.messages(p), " | ")
)

local swaps = part_swaps()
assert(#swaps == 1, "one socket changed, so one row: " .. #swaps)
assert(
    swaps[1].to_seat == "parts",
    "and it names the parts seat: " .. tostring(swaps[1].to_seat)
)
assert(
    t.same_target(ui_controls.number(swaps[1].to_holder), chamber),
    "and the chamber whose socket took the upgrade"
)
assert(
    swaps[1].name == "ultra-high-power micro-laser",
    "and what went in: " .. tostring(swaps[1].name)
)

-- What came out went back into the bag it came out of, which is what
-- makes one pass leave a tech carrying what they set out with.
assert(
    assert(t.examine_held_stored(p, 1)).title == "micro-laser",
    "the displaced part is in the bag now"
)

t.swap_hands(p)
local after = socket(p, 2, 1)
assert(
    ui_controls.text(after.name) == "ultra-high-power micro-laser",
    "and the panel names what is in there now: " .. ui_controls.text(after.name)
)
local after_tier, after_eff = worth(after)
assert(
    after_tier == 3 and math.abs(after_eff - 2.0) < 1e-9,
    "against its rung and what it is worth: " .. after_tier .. " " .. after_eff
)

-- ---------------------------------------------------------------
-- FOUR: AND A SECOND CLICK IS NOTHING AT ALL.
--
-- The bag now holds the part that came out, which is worse than what
-- is in the socket. Strictly better is the whole rule, so nothing
-- moves and the tool says so.
-- ---------------------------------------------------------------
t.swap_hands(p)
local _ = t.messages(p)
t.click(p, 2, 1, assert(t.target_at(p, 2, 1)))
t.run_ticks(2)
assert(#part_swaps() == 1, "still one swap on the record")
assert(
    table.concat(t.messages(p), " | "):find("any better", 1, true) ~= nil,
    "and the refusal is the tool's own line"
)
t.swap_hands(p)
local still_tier, still_eff = worth(socket(p, 2, 1))
assert(still_tier == 3 and math.abs(still_eff - 2.0) < 1e-9, "the socket is where it was")

-- ---------------------------------------------------------------
-- FIVE: THE BEAKER AGREES WITH THE PANEL.
--
-- Same beaker, same dial, same six seconds -- and the gap closes at
-- the LADDER's ratio. Rung three is worth 2.00 against the plain
-- part's 1.00 (lib/stock_parts.luau), and a law that closes a fixed
-- fraction of the gap per pass turns a doubled coefficient into a
-- doubled LOGARITHM of what is left: the ratio of the two windows'
-- log-closings is the ratio of the two parts.
--
-- A little over 2 rather than exactly 2, and by an amount the law
-- names: a pass closes `coeff * dt` of the gap and not `coeff` of it
-- continuously, so the honest prediction is
-- `ln(1 - 2f) / ln(1 - f)` at `f = 0.05` -- 2.054, not 2.000. A
-- fifteenth either way covers that and the open beaker's own latent
-- loss, and is nowhere near wide enough to admit the rung above
-- (3.00) or the rung below (1.50).
-- ---------------------------------------------------------------
local upgraded_open = gap()
t.run_seconds(WINDOW_S)
local upgraded_shut = gap()
assert(
    upgraded_shut < upgraded_open,
    "the upgraded chamber is still climbing: " .. upgraded_open .. " -> " .. upgraded_shut
)

local ratio = math.log(upgraded_shut / upgraded_open) / math.log(plain_shut / plain_open)
assert(
    math.abs(ratio - 2.0) < 0.15,
    "a rung three laser closes the gap at twice the plain rate: " .. ratio
)

-- ---------------------------------------------------------------
-- SIX: ONE CLICK REPLACES FOUR ORDERED SOCKETS FROM ONE BAG SNAPSHOT.
--
-- The heater left its old laser in the bag. Add two new lasers, both
-- bins and two unrelated parts through the same held-item gesture. The
-- four best matches upgrade the thermomachine in socket order; the
-- displaced parts return to the bag and cannot be reused in this pass.
-- ---------------------------------------------------------------
local function store_part(id: string): ()
    local item = assert(t.target_at(p, 1, 1, id), "expected " .. id .. " on the bench")
    t.click(p, 1, 1, item)
    t.run_ticks(2)
    assert(t.hands(p).held == id, "picked up " .. id)
    t.use_on_other(p)
    t.run_ticks(2)
    assert(t.hands(p).held == nil, "stored " .. id .. " in the exchanger")
end

-- Uncover each part before trying to click its sprite.
store_part("scanning_module.tier4")
store_part("capacitor.tier4")
store_part("matter_bin.tier3")
store_part("matter_bin.tier2")
store_part("micro_laser.tier2")
store_part("micro_laser.tier3")
t.swap_hands(p)
assert(t.examine_held_stored(p, 7) ~= nil, "the seven-slot bag is full")
t.swap_hands(p)

local _ = t.messages(p)
local thermo = assert(t.target_at(p, 1, 2, "thermomachine"))
local plain_rows = socket_rows(p, 1, 2, 4)
for slot = 1, 4 do
    assert(ui_controls.number(plain_rows[slot].tier) == 1, "all four sockets start at tier one")
end

t.swap_hands(p)
t.click(p, 1, 2, thermo)
t.run_ticks(2)
assert(
    table.concat(t.messages(p), " | "):find("swap out 4", 1, true) ~= nil,
    "one click reports all four replacements"
)

local expected_names = {
    "super matter bin",
    "advanced matter bin",
    "ultra-high-power micro-laser",
    "high-power micro-laser",
}
local expected_tiers = { 3, 2, 3, 2 }
local all_swaps = part_swaps()
assert(#all_swaps == 5, "the four-slot machine adds four transfers: " .. #all_swaps)
for slot = 2, 5 do
    assert(all_swaps[slot].to_seat == "parts", "each ordered transfer names the parts seat")
    assert(all_swaps[slot].name == expected_names[slot - 1], "transfers follow socket order")
    assert(
        t.same_target(ui_controls.number(all_swaps[slot].to_holder), thermo),
        "each transfer belongs to the four-slot machine"
    )
end

t.swap_hands(p)
local upgraded_rows = socket_rows(p, 1, 2, 4)
for slot = 1, 4 do
    assert(
        ui_controls.text(upgraded_rows[slot].name) == expected_names[slot],
        "socket " .. slot .. " takes the best remaining match: " .. ui_controls.text(upgraded_rows[slot].name)
    )
    assert(
        ui_controls.number(upgraded_rows[slot].tier) == expected_tiers[slot],
        "socket " .. slot .. " keeps its ordered tier"
    )
end

t.swap_hands(p)
local stored_titles: { [string]: number } = {}
for slot = 1, 7 do
    local item = assert(t.examine_held_stored(p, slot), "every bag position is occupied")
    stored_titles[item.title] = (stored_titles[item.title] or 0) + 1
end
assert(stored_titles["micro-laser"] == 3, "two displaced lasers join the original bag laser")
assert(stored_titles["matter bin"] == 2, "both displaced bins return to the bag")
assert(stored_titles["quadratic capacitor"] == 1, "the nonmatching capacitor stays in the bag")
assert(stored_titles["triphasic scanning module"] == 1, "the nonmatching scanner stays in the bag")
