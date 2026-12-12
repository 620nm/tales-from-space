local conduit_matter = require("@helpers/conduit_matter")
local conduit_channels = require("@helpers/conduit_channels")
local atmos_cell = require("@helpers/atmos_cell")
local vessel = require("@helpers/vessel")

-- The analyzer, and the three things worth pointing it at.
--
-- tg's `atmos_scan` (code/game/objects/items/devices/scanners/
-- gas_analyzer.dm:185-230) prints one line per fact about whatever atom
-- you clicked. This spec asserts those lines EXACTLY -- and it does not
-- pin magic numbers to do it: every number is cross-checked against the
-- same reading the spec API takes off the sim, so a readout that
-- silently drifted from the world it claims to describe fails here.

local function r2(n: number)
    local scaled = n * 100
    local rounded = if scaled >= 0 then math.floor(scaled + 0.5) else math.ceil(scaled - 0.5)
    return tostring(rounded / 100)
end

local function has(lines: { string }, want: string)
    for _, m in ipairs(lines) do
        if m == want then
            return true
        end
    end
    return false
end

local function matching(lines: { string }, prefix: string, suffix: string): string?
    for _, m in ipairs(lines) do
        if string.sub(m, 1, #prefix) == prefix and string.sub(m, -#suffix) == suffix then
            return m
        end
    end
    return nil
end

local function walk(p, dir)
    t.move(p, dir)
    t.run_ticks(5)
end

-- ---------------------------------------------------------------
-- A sealed room, a two-length run under an open deck with a canister
-- plumbed into it, and a stretch of bare plating out east with nothing
-- buried under it yet.
-- ---------------------------------------------------------------
t.world(
    string.format([==[(
    name: "analyzer",
    legend: {
        ' ': (composition: (substrate: Named("space"))),
        '.': (composition: (components: [(component: "station_base")])),
        'o': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
        'c': (composition: (components: [(component: "station_base")])),
        'g': (composition: (substrate: Named("ground"))),
        'w': (composition: (substrate: Open, components: [(component: "glass_floor")])),
        'r': (composition: (components: [(component: "station_base"), (component: "floor_tiles"), (component: "rock")])),
    },
    levels: [
        (
            rows: [
                "########",
                "#cg.####",
                "#ogw.gr#",
                "########",
            ],
            items: [(1, 2, "analyzer"), (2, 2, "pipe")],
            conduits: [
                (x: 2, y: 1, conduit: "pipe", channel: "l1", kind: "standard", facing: 15),
                (x: 2, y: 1, conduit: "pipe", channel: "l3", kind: "standard", facing: 15),
                (x: 3, y: 1, conduit: "pipe", channel: "l3", kind: "standard", facing: 15),
            ],
            painted: [(2, 1, "naphtha_1l")],
            structures: [
                (1, 2, "player_spawn"),
                (1, 1, "connector_port"),
                (1, 1, "canister", { "blend": "canister_air", "open": true }),
            ],
        ),
    ],
    blends: {
        "canister_air": (rows: [("o2", 392.86967015394526), ("n2", 1477.93828296008)], temperature_k: 293.15, amount: per_m3),
        // A liter of naphtha on the deck between the two runs, with the
        // room's own air riding along so the tile is wet rather than
        // airless: 112.22 g/mol over 0.75 g/mL is 149.63 mL a mole, so
        // 6.6833 mol is the liter. Naphtha rather than water because this
        // room is sealed and shared -- a volatile would fog every tile
        // in it and every share below would be a share of the fog. The air
        // is CELL-SIZED, because the liter makes this blend a total: the
        // standard 8.730437114532117 o2 and 32.84307295466844 n2 per m3
        // times one cell (atmos_cell.cell_moles, 3 m3 on this pack).
        "naphtha_1l": (rows: [("naphtha", 6.6833006594189985), ("o2", %.17g), ("n2", %.17g)], temperature_k: 293.15, amount: total),
    },
)]==], atmos_cell.cell_moles(8.730437114532117), atmos_cell.cell_moles(32.84307295466844)),
    7
)

local p = t.join()
t.tick()

t.click(p, 1, 2, assert(t.target_at(p, 1, 2, "analyzer")))
t.run_ticks(2)
assert(t.hands(p).held == "analyzer", "analyzer in hand")

-- Let the bottle bring the run up to its release setpoint.
t.run_seconds(10)

-- ---- the air ----
--
-- A turf click is the ground: tg falls back to `get_turf(...)` for
-- anything with no gas mixture of its own, and open deck is that.
local _ = t.messages(p)
t.click_turf(p, 2, 2)
t.run_ticks(2)
local air = t.messages(p)
assert(has(air, "Results of analysis of the air."), "the header names what was read")
assert(has(air, "Moles: " .. r2(0) .. " mol") == false, "and it is not empty")
assert(
    has(air, "Pressure: " .. r2(assert(t.room_pressure(2, 2))) .. " kPa"),
    "the pressure it prints is the pressure the room is at"
)
-- One room cell is 3 m3 of station (`simulation.tile`, content/capabilities.luau).
assert(
    has(air, "Volume: " .. tostring(atmos_cell.CELL_VOLUME_M3 * 1000) .. " L"),
    "a tile of room is three thousand liters"
)
assert(
    has(air, "Temperature: 20 °C (293.15 K)"),
    "room temperature, in both scales, tg's T0C apart"
)
-- Standard air, and the readout says so in tg's own shape: moles, then
-- the share of the whole. Sorted by substance id, so nitrogen leads.
assert(matching(air, "Nitrogen: ", " mol (79 %)"), "four fifths nitrogen")
assert(matching(air, "Oxygen: ", " mol (21 %)"), "one fifth oxygen")

-- The finished floor is a visible component over the plating. Step off it
-- so both its exact component target and its center pixel are unobstructed.
walk(p, "east")
local _ = t.messages(p)
t.click_component(p, 1, 2, assert(t.component_instance(1, 2, "floor_tiles")))
t.run_ticks(2)
local deck = t.messages(p)
assert(has(deck, "Results of analysis of the air."), "the floor component reads the room air")
assert(
    has(deck, "Pressure: " .. r2(assert(t.room_pressure(1, 2))) .. " kPa"),
    "the deck reports the pressure over the clicked floor"
)
t.click_tile(p, 1, 2)
t.run_ticks(2)
assert(has(t.messages(p), "Results of analysis of the air."), "the floor center reads the room air")

t.click_component(p, 3, 2, assert(t.component_instance(3, 2, "glass_floor")))
t.run_ticks(2)
local glass = t.messages(p)
assert(has(glass, "Results of analysis of the air."), "a floor window reads the room air")
assert(
    has(glass, "Pressure: " .. r2(assert(t.room_pressure(3, 2))) .. " kPa"),
    "the pressure is from the air over the glass"
)

local before_wall = #t.ledger_rows("ActionRowRefused")
t.click_component(p, 2, 3, assert(t.component_instance(2, 3, "wall")))
t.run_ticks(2)
local refusals = t.ledger_rows("ActionRowRefused")
assert(#refusals == before_wall + 1, "the wall click reaches the analyzer's action gate")
local refusal = refusals[before_wall + 1]
assert(refusal.action == "analyze" and refusal.fact == "target", "the analyzer rejects the wall target")
assert(#t.messages(p) == 0, "the rejected wall produces no analyzer message")
walk(p, "west")

-- ---- the runs ----
--
-- A click on the exact pixels of one run reads THAT run and no other
-- (the pipe wrench's own pixel hit-test, carried to the handler as the
-- subfloor target). Two layers are laid on this tile so the precision
-- is proved against a real ambiguity: each answers alone, by name.
local _ = t.messages(p)
t.click_conduit(p, 2, 1, assert(t.conduit_instance(2, 1, "pipe", "l3")))
t.run_ticks(2)
local pipe = t.messages(p)
assert(has(pipe, "Results of analysis of the layer 3 pipe."), "the run touched, by name")
assert(not has(pipe, "Results of analysis of the air."), "and nothing that was not touched")
assert(not has(pipe, "Results of analysis of the layer 1 pipe."), "not even its neighbor")
assert(
    has(pipe, "Pressure: " .. r2(assert(conduit_matter.pressure(2, 1))) .. " kPa"),
    "and the number an engineer would read off a meter there"
)
-- Two lengths of tg's UNARY_PIPE_VOLUME * 2, which is 70 L each.
assert(has(pipe, "Volume: 140 L"), "two lengths of pipe, and not the room")

-- The other layer, touched instead: its own body of gas -- one lone
-- length holding boot air, 70 L, not the canister-fed run beside it.
local _ = t.messages(p)
t.click_conduit(p, 2, 1, assert(t.conduit_instance(2, 1, "pipe", "l1")))
t.run_ticks(2)
local other = t.messages(p)
assert(has(other, "Results of analysis of the layer 1 pipe."), "the other run, by name")
assert(not has(other, "Results of analysis of the layer 3 pipe."), "and only it")
assert(has(other, "Volume: 70 L"), "one length, not the run beside it")

-- A click that touches NO run -- bare deck between the pipes -- falls
-- through to the turf, pipes or no pipes under it.
local _ = t.messages(p)
t.click_turf(p, 2, 1)
t.run_ticks(2)
local ground = t.messages(p)
assert(has(ground, "Results of analysis of the air."), "a miss means the air")
assert(
    not has(ground, "Results of analysis of the layer 3 pipe."),
    "and never a run nobody touched"
)

-- ---- and what is lying on it ----
--
-- tg's analyzer knows gas and nothing else: tg's reagents and tg's gas
-- mixtures are unrelated systems and a puddle belongs to neither. One
-- reading here answers for all three states, so the click that reads
-- the air over a tile reads what is standing on it too, in the
-- milliliters a vessel is authored in. Cross-checked against the same
-- reading the spec API takes, like every other number here.
local ml = assert(t.room_liquid(2, 1)).naphtha * 1000
assert(has(ground, "Liquid: " .. r2(ml) .. " mL"), "a liter of naphtha on the deck: " .. r2(ml))
assert(
    has(ground, "Naphtha: " .. r2(ml) .. " mL (100 %)"),
    "and it is the whole of what is standing there"
)

-- The dry deck the other side of the room says nothing about any of
-- it, which is the negative that makes the two lines above a fact
-- about that tile rather than a fixed footer.
assert(matching(air, "Liquid: ", " mL") == nil, "a dry tile prints no puddle")
assert(matching(air, "Naphtha: ", " %)") == nil, "and names nothing that is not on it")

-- ---- the bottle ----
--
-- tg reads the ATOM you pointed at when it has air of its own
-- (`return_analyzable_air`), and a canister does.
local _ = t.messages(p)
t.click(p, 1, 1, assert(t.target_at(p, 1, 1, "canister")))
t.run_ticks(2)
local can = t.messages(p)
assert(has(can, "Results of analysis of the canister."), "the bottle answers for itself")
assert(
    has(can, "Pressure: " .. r2(assert(vessel.canister_pressure(1, 1))) .. " kPa"),
    "at the pressure its own gauge lamps are a coarse picture of"
)
-- tg's canister is 2000 L.
assert(has(can, "Volume: 2000 L"), "and it is a two thousand liter bottle")

-- ---- an empty run ----
--
-- What you build, you fill yourself: a length wrenched down this shift
-- is not commissioned, so it holds nothing at all. tg prints the volume
-- for an empty mixture and nothing else, deliberately.
t.swap_hands(p)
t.click(p, 2, 2, assert(t.target_at(p, 2, 2, "pipe")))
t.run_ticks(2)
assert(t.hands(p).held == "pipe", "a length of pipe in the off hand")

walk(p, "east")
walk(p, "east")
walk(p, "east")
t.click_turf(p, 5, 2)
t.run_seconds(1.5)
assert(conduit_channels.at(5, 2, "pipe") == "l3", "a fresh length on the distribution layer")

t.swap_hands(p)
local _ = t.messages(p)
t.click_conduit(p, 5, 2, assert(t.conduit_instance(5, 2, "pipe", "l3")))
t.run_ticks(2)
local fresh = t.messages(p)
assert(has(fresh, "Results of analysis of the layer 3 pipe."), "it is a pipe, named by layer")
assert(has(fresh, "The layer 3 pipe is empty!"), "and nobody has filled it")
assert(has(fresh, "Volume: 70 L"), "one length, and the volume still prints")
assert(not has(fresh, "Results of analysis of the air."), "the run was touched, so only the run")

-- The floor above was exposed. Here rock covers its pixels, so the floor
-- sharing this tile must not qualify a rock click for analysis.
walk(p, "east")
local before_rock = #t.ledger_rows("ActionRowRefused")
t.click_component(p, 6, 2, assert(t.component_instance(6, 2, "rock")))
t.run_ticks(2)
local rock_refusals = t.ledger_rows("ActionRowRefused")
assert(#rock_refusals == before_rock + 1, "the rock click reaches the analyzer's action gate")
local rock_refusal = rock_refusals[before_rock + 1]
assert(rock_refusal.action == "analyze" and rock_refusal.fact == "target", "the analyzer rejects the rock target")
assert(#t.messages(p) == 0, "the rejected rock produces no analyzer message")

-- ---- and it is an instrument, not a tool ----
--
-- Everything above is a query. The analyzer moved no gas, so the run it
-- read is at the pressure it was, and the ledger has nothing to say
-- about any of it.
assert(conduit_matter.pressure(5, 2) == 0.0, "reading an empty pipe leaves it empty")
assert(not t.ledger_has("ConduitPainted"), "an analyzer paints nothing")
assert(not t.ledger_has("ScriptError"), "and asked the engine nothing it refused")
