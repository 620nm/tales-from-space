local conduit_channels = require("@helpers/conduit_channels")

-- WHAT THE NETWORK DOES TO A LINE, from the crew's side of it.
--
-- Coverage geometry is radio_coverage_test.luau's and the amplifier
-- arithmetic is radio_network_test.luau's. What this file asserts is
-- the four staged decisions between the two (lib/radio_relay.luau,
-- docs/luau-api/radio-relay.md): a tower takes a line in by RANGE, the
-- tree's top decides which tower READS it, every node CARRIES it up,
-- and only towers keyed to the word SEND it back out.
--
-- Two facts a crew can plan around fall out of that split:
--   * A BLANK TOWER IS A DOOR. Speak beside one and the keyed tower at
--     the far end of its network answers, because receipt never asked
--     about keys and the read did.
--   * A NETWORK IS THE ONLY BRIDGE. Two roots standing in one room are
--     two networks and never hand each other a line; a router over
--     both is what makes them one, and it is a card and a cable rather
--     than a range number.
--
-- The listener always stands deep inside the far tower's clear band,
-- so every line here arrives whole and no static literal is pinned.

local laptop = require("@helpers/laptop")
local ui_controls = require("@helpers/ui_controls")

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

-- The bench, twice over: two power islands 36 tiles apart, a tower and
-- a wall box on each, and a router in the near one that the two boxes
-- can hang under. The deck is bare plating so a spur can be snipped.
-- Distances (Euclidean, lib/radio.luau):
--   speaker (5,2)  -> near T (4,1)   =  1.41   always in range
--   speaker        -> far T  (45,1)  = 40.01   past 30 AND past 36
--   far T          -> listener(50,2) =  5.10   deep in the clear band
--   near T         -> listener       = 46.01   outside every circle
--   speaker        -> listener       = 45      outside LOCAL_RADIUS
-- Join radii (Chebyshev, docs/DEVICES.md): each wall box is inside its
-- tower's 10-tile hub radius; the far APN sits 12 tiles west of the far
-- wall box (outside 10); a router takes hubs at any distance.
local BENCH = [==[(
    name: "relay bench",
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
                "####################################################",
                "#..................................................#",
                "#Gao....o...........................Gao..........o.#",
                "####################################################",
            ],
            items: [
                (5, 2, "encryption_key.medical"),
                (50, 2, "encryption_key.medical"),
                (50, 2, "wirecutters"),
                (5, 1, "laptop"),
                (50, 1, "laptop"),
            ],
            machines: [
                (4, 1, "%s"),
                (9, 1, "network_router"),
                (45, 1, "transceiver.medical"),
            ],
            structures: [
                (5, 2, "player_spawn", { "jobs": "assistant" }),
                (50, 2, "player_spawn", { "jobs": "medic" }),
                (6, 1, "access_point", { "mount": "north" }), (49, 1, "access_point", { "mount": "north" }),
                (2, 2, "apn"),
                (37, 2, "apn"),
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
                (x: 36, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 37, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 37, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 38, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 39, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 40, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 41, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 42, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 43, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 44, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 45, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 46, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 47, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 48, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 49, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            ],
        ),
    ],
    roof: [
        "....................................................",
        "....................................................",
        "....................................................",
        "....................................................",
    ],
)]==]

local speaker: number
local listener: number

local function pocket(p)
    local x, y = t.pos(p)
    t.click(p, x, y, assert(t.target_at(p, x, y, "encryption_key.medical")))
    t.run_ticks(2)
    assert(t.hands(p).held == "encryption_key.medical", "the key is in hand")
end

local function walk(p, dir, n)
    for _ = 1, n do
        t.move(p, dir)
        t.run_ticks(6)
    end
end

-- Which players have booted the laptop waiting at their wall box; a
-- fresh world (`two_roots`) starts every laptop shut.
local booted = {}

-- Unlock a box -- a lock placed with no access word opens for whoever
-- is standing at it (network_test.luau) -- and accept every candidate a
-- press can take. Answers how many it LISTED, which is not always the
-- same number: a candidate the forest's shape refuses stands on the
-- list grayed and inert, so walking the rows by index would hammer that
-- one forever and never reach the tower
-- (../lunatic/docs/devices/joining.md).
--
-- `grayed` names the reason exactly one listed row must carry, for the
-- benches where the panel feeding the box is in range of it.
--
-- An access point (`id` given) answers only a held laptop, which waits
-- on the player's own tile: the empty hand takes it, and it goes back
-- down with the key in hand again. The router (no id, a machine on its
-- tile) wears its own panel.
local function join_all(p: number, x: number, y: number, id: string?, grayed: string?)
    local channel = nil
    if id ~= nil then
        channel = "programming"
        local px, py = t.pos(p)
        t.swap_hands(p)
        t.tick()
        if booted[p] then
            laptop.take(p, px, py)
        else
            laptop.ready(p, px, py)
        end
        booted[p] = true
        local ui = laptop.connect(p, x, y, id)
        assert(ui ~= nil and ui.contact_locked, "the box shows the laptop its lock screen")
        laptop.unlock(p)
    else
        t.click(p, x, y, assert(t.target_at(p, x, y)))
        t.tick()
        assert(t.ui(p) ~= nil, "the box wears its panel")
        ui_controls.toggle(p, "link_lock")
    end
    t.tick()
    assert(rows(t.ui(p, channel), "link_lock")[1].on, "the lock opens for whoever stands at it")
    local function non_laptop(list: { ui_controls.Record }): { ui_controls.Record }
        local out: { ui_controls.Record } = {}
        for _, row in list do
            local subject = row.subject
            if type(subject) ~= "table" or (subject :: { name: unknown }).name ~= "laptop" then
                out[#out + 1] = row
            end
        end
        return out
    end
    local listed = non_laptop(rows(t.ui(p, channel), "link_join"))
    local offered = #listed
    if grayed ~= nil then
        local takeable = #non_laptop(ui_controls.pressable(ui_controls.record(t.ui(p, channel)), "link_join"))
        assert(offered - takeable == 1, "one listed row is grayed: " .. (offered - takeable))
        for _, row in ipairs(listed) do
            local why = ui_controls.unavailable(row)
            assert(why == nil or why == grayed, "grayed for the reason given: " .. tostring(why))
        end
    end
    for _ = 1, offered do
        local offer = non_laptop(ui_controls.pressable(ui_controls.record(t.ui(p, channel)), "link_join"))[1]
        if offer == nil then
            break
        end
        ui_controls.toggle(p, "link_join", ui_controls.text(offer.option), channel)
        t.tick()
    end
    assert(
        #non_laptop(ui_controls.pressable(ui_controls.record(t.ui(p, channel)), "link_join")) == 0,
        "every row a press could take was taken"
    )
    t.ui_close(p, channel)
    t.tick()
    if id ~= nil then
        t.drop(p)
        t.run_ticks(2)
        t.swap_hands(p)
        t.tick()
        assert(t.hands(p).held == "encryption_key.medical", "the key is back in hand")
    end
    return offered
end

local function say_and_read(line: string)
    local _ = t.messages(speaker)
    local _ = t.messages(listener)
    t.say(speaker, ";" .. line)
    t.run_ticks(2)
    assert(said(speaker, line), "the speaker's own copy is always clean")
    return t.messages(listener)
end

-- The two walks the two crewmen make: the speaker between the mark and
-- the near boxes, the listener between the mark and the far one.
local function speaker_to_boxes()
    walk(speaker, "north", 1)
    local x, y = t.pos(speaker)
    assert(x == 5 and y == 1, "at the near wall: " .. x .. "," .. y)
end
local function speaker_to_mark()
    walk(speaker, "south", 1)
    local x, y = t.pos(speaker)
    assert(x == 5 and y == 2, "back on the mark: " .. x .. "," .. y)
end
local function listener_to_box()
    walk(listener, "north", 1)
    local x, y = t.pos(listener)
    assert(x == 50 and y == 1, "beside the far wall box: " .. x .. "," .. y)
end
local function listener_to_mark()
    walk(listener, "south", 1)
    local x, y = t.pos(listener)
    assert(x == 50 and y == 2, "back on the far mark: " .. x .. "," .. y)
end

-- Everything up to "two towers, two roots": the bench, the keys, and a
-- tower hung under each wall box. `near` is the near tower's id, which
-- is the only thing the two runs below disagree about.
local function two_roots(near)
    t.world(string.format(BENCH, near), 0)
    booted = {}
    speaker = t.join("assistant")
    listener = t.join("medic")
    t.run_seconds(1.0)
    pocket(speaker)
    pocket(listener)

    -- TWO CANDIDATES, not one: the tower, and the APN feeding the
    -- island. A panel that carries a card is a hub in its own right
    -- and every device it powers is hardwired under it
    -- (../lunatic/docs/devices/joining.md), so it stands on the wall
    -- box's list like anything else in range -- GRAYED, because it is
    -- already the box's parent and a press taking it would close a
    -- loop. The tower beside it is the one the box actually takes.
    speaker_to_boxes()
    assert(
        join_all(speaker, 6, 1, "access_point", "link.unavailable.would_cycle") == 2,
        "the near box lists its tower and the panel feeding the island"
    )
    speaker_to_mark()
    listener_to_box()
    -- The far box offers its tower alone: the island's panel is twelve
    -- tiles off, outside a wall box's ten.
    assert(join_all(listener, 49, 1, "access_point") == 1, "the far one offers its tower alone")
    listener_to_mark()
end

-- The router takes both wall boxes, which is the only gesture in this
-- file that makes one network out of two.
local function bridge()
    speaker_to_boxes()
    walk(speaker, "east", 3)
    -- FOUR hubs, not two: both wall boxes, and both islands' panels.
    -- A panel that carries a card is a hub in its own right
    -- (../lunatic/docs/devices/joining.md), and a root reaches
    -- station-wide, so distance hides neither of them from it.
    --
    -- Still four after the wall boxes did their joining, because a box
    -- never took the panel above it: that press was refused before the
    -- ruling and is grayed after it, so both panels are exactly where
    -- they were -- unheld, and hubs -- when the router asks.
    assert(join_all(speaker, 9, 1) == 4, "a root takes hubs, and there are four of them")
    walk(speaker, "west", 3)
    speaker_to_mark()
end

-- ---------------------------------------------------------------
-- 1. TWO ROOTS NEVER BRIDGE. Both towers are keyed to Lifeline and
--    both are on the air; the speaker is in earshot of the near one
--    only, and the listener stands in the far one's circle only. Each
--    root carries its own line and neither hands it over -- the whole
--    of "relay only through the network" (docs/luau-api/radio-relay.md).
-- ---------------------------------------------------------------
two_roots("transceiver.medical")
assert(#say_and_read("far side, do you copy") == 0, "two networks in one room stay two networks")

-- ---------------------------------------------------------------
-- 2. ONE ROUTER, ONE NETWORK. Under a root the two islands are one
--    tree of two towers, so the far tower's mouth is open to a line it
--    never heard the speaker say -- which is the point of a network.
-- ---------------------------------------------------------------
bridge()
local before = #t.ledger_rows("radio_relayed")
local heard = say_and_read("far side, do you copy")
assert(
    heard[1] == "far side, do you copy",
    "bridged, the far tower speaks for the near one: " .. table.concat(heard, " | ")
)

-- ---------------------------------------------------------------
-- 3. WHAT THE ROUND RECORD KEEPS. One row per CARRYING TREE, naming
--    the words it settled on and how many of its mouths spoke them,
--    and nothing per listener. No interception row anywhere: every
--    refusal in this pack is range or keys, which happens on every
--    tower on every line and is deliberately not written down.
-- ---------------------------------------------------------------
local relayed = t.ledger_rows("radio_relayed")
assert(#relayed - before == 1, "one tree carried, one row: " .. (#relayed - before))
local last = relayed[#relayed]
assert(
    last.channel == "Lifeline" and last.text == "far side, do you copy",
    "the row holds the settled words: " .. tostring(last.channel) .. " / " .. tostring(last.text)
)
assert(last.sources == 2, "both keyed towers were mouths: " .. tostring(last.sources))
assert(t.ledger_has("SaidRadio"), "what the human said is on the record first")
assert(
    #t.ledger_rows("radio_intercepted") == 0,
    "a silent refusal leaves no row: " .. #t.ledger_rows("radio_intercepted")
)

-- ---------------------------------------------------------------
-- 4. A SUSPENDED TOWER CARRIES NOTHING. One snip on the far wall
--    box's own spur and the box goes dark; the tower under it keeps
--    its own cord and its own power and still drops off the air,
--    because a node whose parent is offline is suspended and a
--    suspended relay is not walked at all.
-- ---------------------------------------------------------------
t.swap_hands(listener)
t.tick()
t.click(listener, 50, 2, assert(t.target_at(listener, 50, 2, "wirecutters")))
t.run_ticks(2)
assert(t.hands(listener).held == "wirecutters", "the cutters are in hand")
listener_to_box()
walk(listener, "west", 2)
t.click_conduit(listener, 48, 2, assert(t.conduit_instance(48, 2, "power", "l1")))
t.run_seconds(1.5)
assert(conduit_channels.at(48, 2, "power") == "", "the spur is parted")
assert(t.ledger_has("ConduitRemoved"), "sabotage is attributable")
t.run_seconds(3.0) -- a power pass plus the suspension pass behind it

-- The tower's own sentence, from an empty hand, is what tells the two
-- failures apart: a dark tower says so, and this one does not. It is
-- lit, it is keyed, and the network clause is the only thing it has
-- lost -- so whatever silences it below is suspension and not the
-- breaker (lib/radio.luau's status_line).
walk(listener, "west", 2)
t.drop(listener)
t.run_ticks(2)
local _ = t.messages(listener)
t.click(listener, 45, 1, assert(t.target_at(listener, 45, 1)))
t.tick()
assert(
    said(listener, "The transceiver is on the air, carrying Lifeline."),
    "the far tower is lit and keyed and no longer relayed: "
        .. table.concat(t.messages(listener), " | ")
)
t.ui_close(listener)
t.tick()
walk(listener, "east", 4)
listener_to_mark()

assert(
    #say_and_read("say again, the far end went quiet") == 0,
    "a tower whose box went dark is off the air, cord or no cord"
)

-- ---------------------------------------------------------------
-- 5. A BLANK TOWER IS A DOOR. The near tower carries no channel at
--    all now. Standing beside it the speaker still reaches nobody
--    while the two networks are apart -- the near tree can read
--    nothing and the far tree cannot hear him.
-- ---------------------------------------------------------------
two_roots("transceiver")
assert(
    #say_and_read("anyone on the far island") == 0,
    "a keyless tower on its own network is a dead end"
)

-- ---------------------------------------------------------------
-- 6. ...AND THE DOOR OPENS ON A NETWORK. Bridged, the blank tower
--    takes the line in on RANGE, the router picks the far tower as the
--    one that can read the word, and the far tower speaks it. Receipt
--    is key-blind and the key check lives at the read: that is the
--    whole difference, and it is what a crew gets for running cable.
-- ---------------------------------------------------------------
bridge()
local through_blank = say_and_read("anyone on the far island")
assert(
    through_blank[1] == "anyone on the far island",
    "a blank tower is a way onto its network: " .. table.concat(through_blank, " | ")
)
local blanked = t.ledger_rows("radio_relayed")
assert(
    blanked[#blanked].sources == 1,
    "and only the keyed tower is a mouth: " .. tostring(blanked[#blanked].sources)
)
assert(#t.ledger_rows("radio_intercepted") == 0, "still nothing worth writing down")
