local conduit_channels = require("@helpers/conduit_channels")

-- Two towers are worth more joined than standing side by side -- and
-- the HARDWARE is the amplifier.
--
-- Reach is per TREE (lib/radio.luau): every POWERED tower on one
-- device network stretches every other, radius_for(n) = 30 *
-- 1.2^(n-1), keys notwithstanding -- a blank-keyed tower still buffs
-- the tree, an unpowered one contributes nothing, and keys decide only
-- which channels a tower carries. The join is ordinary panel work on
-- the access point (docs/DEVICES.md; network_test.luau owns the
-- panel's own contract), which makes radio coverage something a crew
-- BUILDS, cuts, and sabotages at the breaker.
--
-- The listener stands 36 tiles from the keyed tower: outside every
-- lone 30-tile circle, exactly on the pair's 36-tile rim. The garbled literal is
-- deterministic (radio_coverage_test.luau explains the hash, and why a
-- literal pins change rather than correctness).

local ui_controls = require("@helpers/ui_controls")

local laptop = require("@helpers/laptop")

local function said(p, line)
    for _, m in ipairs(t.messages(p)) do
        if m == line then
            return true
        end
    end
    return false
end

local function rows(ui: unknown, field: string)
    local out: { ui_controls.Record } = {}
    for _, row in ipairs(ui_controls.rows(ui_controls.record(ui).toggles or {})) do
        if row.field == field then
            out[#out + 1] = row
        end
    end
    return out
end

-- The bench: an access point on the north wall, a Lifeline tower and a
-- BLANK one under it, a speaker beside them and a listener staked out
-- at the exact distance that tells the two radii apart. The deck is
-- bare plating so the blank tower's own cable spur can be snipped.
-- Distances (Euclidean, lib/radio.luau):
--   speaker (6,2) -> keyed T (5,2)   =  1     always uplinked
--   keyed T (5,2) -> listener (41,2) = 36     30 < 36 == 30 * 1.2
--   blank T (15,2) -> listener       = 26     but blank: never a gate
--   speaker -> listener              = 35     outside LOCAL_RADIUS
-- Power: the keyed tower cords to the port at (4,2) (1 step) and the
-- access point at (13,1) reaches it too (10 steps, at cord_range = 10);
-- the blank tower at (15,2) is 11 steps from (4,2) -- past cord range --
-- and hangs off its own port at (14,2), fed through the l1 run, so one
-- snip at (7,2) kills the blank tower while the access point and keyed
-- tower stay powered and online.
t.world(
    [==[(
    name: "tower chain",
    legend: {
        ' ': (composition: (substrate: Named("space"))),
        '.': (composition: (components: [(component: "station_base")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
        'G': (composition: (components: [(component: "station_base")]), fixture: Some(Generator)),
        'a': (composition: (components: [(component: "station_base")])),
        'o': (composition: (components: [(component: "station_base")]), fixture: Some(Outlet)),
    },
    levels: [
        (
            rows: [
                "###########################################",
                "#.........................................#",
                "#Ga.o.........o...........................#",
                "###########################################",
            ],
            items: [
                (6, 2, "encryption_key.medical"),
                (6, 2, "wirecutters"),
                (41, 2, "encryption_key.medical"),
                (12, 1, "laptop"),
            ],
            machines: [
                (5, 2, "transceiver.medical"),
                (15, 2, "transceiver"),
            ],
            structures: [
                (6, 2, "player_spawn", { "jobs": "assistant" }),
                (41, 2, "player_spawn", { "jobs": "medic" }),
                (13, 1, "access_point", { "mount": "north" }),
                (2, 2, "apn"),
            ],
            conduits: [
                (x: 1, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 2, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 2, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 3, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 4, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 5, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 6, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 7, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 8, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 9, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 10, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 11, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 12, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 13, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 14, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            ],
        ),
    ],
    roof: [
        "...........................................",
        "...........................................",
        "...........................................",
        "...........................................",
    ],
)]==],
    0
)

local speaker = t.join("assistant")
local listener = t.join("medic")
t.run_seconds(1.0)

local function pocket(p)
    local x, y = t.pos(p)
    t.click(p, x, y, assert(t.target_at(p, x, y, "encryption_key.medical")))
    t.run_ticks(2)
    assert(t.hands(p).held == "encryption_key.medical", "the key is in hand")
end
pocket(speaker)
pocket(listener)

-- The two marks the speaker shuttles between: the speaking spot at
-- (6,2), and (12,1) beside the access point at (13,1) (11 tiles east of
-- the APN at (2,2), past its 10-tile radius).
local function to_panel()
    for _, dir in { "north", "east", "east", "east", "east", "east", "east" } do
        assert(dir == "east" or dir == "west" or dir == "north" or dir == "south")
        t.move(speaker, dir)
        t.run_ticks(6)
    end
    local x, y = t.pos(speaker)
    assert(x == 12 and y == 1, "standing at the access point: " .. x .. "," .. y)
end
local function to_mark()
    for _, dir in { "west", "west", "west", "west", "west", "west", "south" } do
        assert(dir == "east" or dir == "west" or dir == "north" or dir == "south")
        t.move(speaker, dir)
        t.run_ticks(6)
    end
    local x, y = t.pos(speaker)
    assert(x == 6 and y == 2, "back on the mark: " .. x .. "," .. y)
end

-- The access point answers only a held laptop, which waits on the floor
-- at (12,1): the speaker swaps to the empty hand, takes it (booting it
-- the first time), unlocks the box's lock screen if it shows one, runs
-- `body` over the workspace, and puts the laptop back down with the key
-- in hand again. Answers whether the lock was shut.
local booted = false
local function at_box(body: (ui_controls.Record) -> ())
    t.swap_hands(speaker)
    t.tick()
    if booted then
        laptop.take(speaker, 12, 1)
    else
        laptop.ready(speaker, 12, 1)
    end
    booted = true
    local ui = laptop.connect(speaker, 13, 1, "access_point")
    assert(ui ~= nil, "the access point opens to the laptop")
    local was_locked = ui.contact_locked == true
    if was_locked then
        laptop.unlock(speaker)
        t.tick()
    end
    body(laptop.ui(speaker))
    laptop.close(speaker)
    t.drop(speaker)
    t.run_ticks(2)
    t.swap_hands(speaker)
    t.tick()
    assert(t.hands(speaker).held == "encryption_key.medical", "the key is back in hand")
    return was_locked
end

local function say_and_read(line: string)
    local _ = t.messages(speaker)
    local _ = t.messages(listener)
    t.say(speaker, ";" .. line)
    t.run_ticks(2)
    assert(said(speaker, line), "the speaker hears themself")
    return t.messages(listener)
end

-- ---------------------------------------------------------------
-- 1. SIDE BY SIDE IS ALREADY A NETWORK, and that is the fact this
--    file opens on now. The APN feeding both towers is a hub, and
--    every device it powers is hardwired under it
--    (../lunatic/docs/devices/joining.md) -- so two towers on one
--    room's circuit are one tree before anybody joins anything, and
--    the listener at 36 is inside the arms that buys.
-- ---------------------------------------------------------------
assert(
    #say_and_read("the tower chain is up, check your bands") > 0,
    "two towers on one panel are one tree, and 36 is inside its reach"
)

-- ---------------------------------------------------------------
-- 2. THE JOIN. The access point's workspace offers both unjoined towers
--    (their cards lend them addresses, docs/DEVICES.md §5a); joining
--    both puts two POWERED towers on one tree, blank one included.
-- ---------------------------------------------------------------
to_panel()
-- Placed with no `access` word: a lock with no key opens for whoever
-- is standing at it (network_test.luau, the router's case).
local was_locked = at_box(function(panel)
    assert(rows(panel, "link_lock")[1].on, "it opens for whoever is standing at it")
    local offered = {}
    for _, row in rows(panel, "link_join") do
        local subject = row.subject
        if type(subject) ~= "table" or (subject :: { name: unknown }).name ~= "laptop" then
            offered[#offered + 1] = row
        end
    end
    assert(#offered == 2, "both towers are on offer: " .. #offered)
    -- BOTH are rows a press takes. The panel feeding this island is
    -- eleven tiles off, outside a wall box's ten, so it is out of reach
    -- rather than grayed -- what a box's own feeder looks like when it
    -- IS in reach is access_point_test.luau's
    -- (../lunatic/docs/devices/joining.md).
    local pressable_towers = 0
    for _, row in ui_controls.pressable(panel, "link_join") do
        local subject = row.subject
        if type(subject) ~= "table" or (subject :: { name: unknown }).name ~= "laptop" then
            pressable_towers += 1
        end
    end
    assert(
        pressable_towers == 2,
        "and neither is grayed: nothing here is already above the box"
    )
    local before_joins = 0
    for _, row in ipairs(t.ledger_rows("link_accepted")) do
        if not row.hardwired then
            before_joins = before_joins + 1
        end
    end
    for _ = 1, 2 do
        local offer = nil
        for _, row in ui_controls.pressable(laptop.ui(speaker), "link_join") do
            local subject = row.subject
            if type(subject) ~= "table" or (subject :: { name: unknown }).name ~= "laptop" then
                offer = row
                break
            end
        end
        assert(offer ~= nil, "a tower the box can still take")
        laptop.toggle(speaker, "link_join", ui_controls.text(offer.option))
        t.tick()
    end
    -- Two joins on the record, counting the ones somebody MADE: the
    -- electrical pass files its own sews on the same row type, flagged
    -- `hardwired` (../lunatic/docs/devices/joining.md).
    local made = 0
    for _, row in ipairs(t.ledger_rows("link_accepted")) do
        if not row.hardwired then
            made = made + 1
        end
    end
    assert(made - before_joins == 2, "two joins on the record: " .. (made - before_joins))
end)
assert(was_locked, "the box boots behind its lock screen")
to_mark()

-- The tower's own sentence now reports the relay: joined under the
-- access point and carrying traffic, so the status line grows its
-- network clause (lib/radio.luau's status_line; the empty hand is the
-- fixture's gate, so the key goes down for a moment).
t.drop(speaker)
t.run_ticks(2)
local _ = t.messages(speaker)
t.click(speaker, 5, 2, assert(t.target_at(speaker, 5, 2)))
t.tick()
assert(
    said(speaker, "The transceiver is on the air, carrying Lifeline, relayed through its network."),
    "a joined tower says it is relayed, got: " .. table.concat(t.messages(speaker), " | ")
)
t.ui_close(speaker)
t.tick()
pocket(speaker)

-- ---------------------------------------------------------------
-- 3. ONE TREE, LONGER ARMS -- OFF A BLANK AMPLIFIER. n counts POWERED
--    towers, so the keyless one stretches the keyed one to 36, and
--    the listener at 36 is heard exactly on f = 1.
-- ---------------------------------------------------------------
local heard = say_and_read("the tower chain is up, check your bands")
local rim_ok = false
for _, m in ipairs(heard) do
    if m == "~~~ ~~~~~ ~~~~~ ~~ ~~~ ~~~~~ ~~~~ ~~~~~" then
        rim_ok = true
    end
end
assert(rim_ok, "a blank tower on the tree still amplifies: " .. table.concat(heard, " | "))

-- ---------------------------------------------------------------
-- 4. RELEASE ONE TOWER and nothing shortens, which is the fact worth
--    pinning now. The panel feeding this room is a hub and the access
--    point hangs off it too, so a tower released from the box falls
--    straight back onto the same tree it was already on
--    (../lunatic/docs/devices/joining.md). What a release moves is
--    WHOSE roster a tower sits on, not how far the room reaches; the
--    cut is still a deliberate panel act and still on the record.
-- ---------------------------------------------------------------
to_panel()
at_box(function(panel)
    local held = {}
    for _, row in rows(panel, "link_drop") do
        local subject = row.subject
        if type(subject) ~= "table" or (subject :: { name: unknown }).name ~= "laptop" then
            held[#held + 1] = row
        end
    end
    assert(#held == 2, "the box holds both towers")
    laptop.toggle(speaker, "link_drop", ui_controls.text(held[2].option))
    t.tick()
end)
-- The cut somebody ASKED for. A released device falls straight back
-- to the panel feeding it, and that re-sewing files its own rows with
-- a `why` (../lunatic/docs/devices/joining.md).
local cuts = 0
for _, row in ipairs(t.ledger_rows("link_released")) do
    if row.why == nil then
        cuts = cuts + 1
    end
end
assert(cuts == 1, "the cut is on the record: " .. cuts)
to_mark()

assert(
    #say_and_read("still with me on the long band") == 1,
    "released onto the panel's own tree, the rim still hears"
)

-- Rejoin whichever tower came off, so the roster is whole again.
to_panel()
at_box(function(panel)
    -- Offerable AND takeable: released, the tower fell back to the
    -- panel feeding the room, and what the wire sewed is exactly what
    -- an engineer may move (../lunatic/docs/devices/joining.md), so it
    -- comes back as a control rather than a grayed row.
    local offer = nil
    for _, row in ui_controls.pressable(panel, "link_join") do
        local subject = row.subject
        if type(subject) ~= "table" or (subject :: { name: unknown }).name ~= "laptop" then
            offer = row
            break
        end
    end
    assert(offer ~= nil, "the released tower is offerable again")
    laptop.toggle(speaker, "link_join", ui_controls.text(offer.option))
    t.tick()
end)
to_mark()
assert(
    #say_and_read("the tower chain is up, check your bands") == 1,
    "rejoined, the pair reaches the rim again"
)

-- ---------------------------------------------------------------
-- 5. UNPOWER THE BLANK TOWER and the arms shorten the same way: a
--    dead amplifier is no amplifier, though the tree still holds it.
--    One snip on its own cable spur -- the keyed tower cords to the
--    other port and stays up.
-- ---------------------------------------------------------------
t.swap_hands(speaker)
t.tick()
t.click(speaker, 6, 2, assert(t.target_at(speaker, 6, 2, "wirecutters")))
t.run_ticks(2)
assert(t.hands(speaker).held == "wirecutters", "the cutters are in hand")
t.click_conduit(speaker, 7, 2, assert(t.conduit_instance(7, 2, "power", "l1")))
t.run_seconds(1.5)
assert(conduit_channels.at(7, 2, "power") == "", "the spur is parted")
assert(t.ledger_has("ConduitRemoved"), "sabotage is attributable")
t.run_seconds(3.0) -- a power pass plus the suspension pass behind it

assert(
    #say_and_read("say again, the band went short") == 0,
    "an unpowered tower amplifies nothing, and the reach falls back to 30"
)
