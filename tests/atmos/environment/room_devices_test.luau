local conduit_matter = require("@helpers/conduit_matter")
-- The two machines that reach out of the plumbing and into a ROOM.
--
-- Every other device in the atmospherics kit moves gas between two
-- pipes. These two move it between a pipe and the air the crew is
-- standing in, in opposite directions, and between them they are what
-- makes a station's atmosphere a LOOP: the scrubber takes the used air
-- away, the injector (and its cousin the vent) hands fresh air back.
--
-- WHAT A PRESSURE CANNOT SAY, again. A scrubber set to filter takes one
-- gas out of a room and leaves the rest, so its correctness is a
-- question about WHICH gas — exactly as the filter's was
-- (filter_test.luau). Every scrubbing assertion below is therefore
-- in moles, read off `t.room_gas` and `conduit_matter.gas` the way an analyzer
-- reads them, and the books are balanced across the room/net boundary
-- rather than trusted to a direction.

-- NOBODY IN HERE IS BREATHING. A crewman with lungs is a chemical
-- plant standing in the room: his lungs are a driven vessel that holds
-- several liters of the air inside itself and turns what it takes in
-- into something else (docs/BIOLOGY.md, `matter/vessel/bellows.rs`). That
-- is a source and a sink, and the books below are the ATMOSPHERICS
-- engine's -- so the crew are switched off as scaffolding, the same
-- standing `t.set_health` has.
local ui_controls = require("@helpers/ui_controls")
local scrubber_window = require("@helpers/scrubber_window")

t.set_round_flag("lunatic/tfs:breathing", false)

local PIPE_M3 = 0.070
local PORT_M3 = 0.200

-- A document's words are labels: `{id=…}` for one the engine names,
-- `{text=…}` for one content wrote (docs/tgui/labels.md).
local word = ui_controls.word

local function near(a: number, b: number, slack: number, what: string)
    assert(math.abs(a - b) < slack, what .. ": " .. a .. " vs " .. b)
end

local function said(p, want)
    for _, m in ipairs(t.messages(p)) do
        if m == want then
            return true
        end
    end
    return false
end

local function walk(p, dir)
    t.move(p, dir)
    t.run_ticks(5)
end

-- Moles of one gas in the run under a tile, or in the room over it.
local function pipe_of(x: number, y: number, which: string, layer: string?)
    local held = conduit_matter.gas(x, y, layer)
    return held and held[which] or 0.0
end

local function room_of(x: number, y: number, which: string)
    local held = t.room_gas(x, y)
    return held and held[which] or 0.0
end

-- Every tile of a room, summed. A room is one cell per TILE and the
-- scrubber only ever works the tile it stands on, so the rest of the
-- room refills that tile by ordinary diffusion between passes — which
-- means the books have to be taken over the whole room and not over the
-- one tile being worked.
local ROOM_TILES = {}
for x = 1, 6 do
    for y = 1, 2 do
        ROOM_TILES[#ROOM_TILES + 1] = { x, y }
    end
end

local function room_total(which)
    local sum = 0.0
    for _, tile in ipairs(ROOM_TILES) do
        sum = sum + room_of(tile[1], tile[2], which)
    end
    return sum
end

-- All the air in the room, in moles. A single tile's PRESSURE sloshes
-- for a while after anything violent happens to a room -- the gas
-- spreads tile to tile at its own pace -- so anything asserted about a
-- room filling or holding still is asserted on the conserved quantity
-- instead. Twelve tiles of one cubic meter at an atmosphere is about
-- 499 moles, which is the line "past one atmosphere" means.
local function room_air()
    return room_total("o2") + room_total("n2")
end

local ROOM_AT_ONE_ATM = 101325.0 * 12.0 / (8.314 * 293.15)

-- ---------------------------------------------------------------
-- A SCRUBBER SET TO FILTER TAKES ONE GAS AND LEAVES THE OTHER.
--
-- Standard air is two gases, 21% oxygen and 79% nitrogen, which is all
-- the instrument this needs: point a scrubber at oxygen and the room
-- should lose oxygen and keep its nitrogen, with every mole that left
-- the room turning up in the waste main.
--
-- It also opens with a real negative that costs nothing to assert. tg
-- ships a scrubber set to carbon dioxide (vent_scrubber.dm:24) because
-- that is what a crew exhales — and a room nobody has breathed in has
-- none, so a freshly bolted scrubber in a clean room runs and takes
-- NOTHING. That is correct, and it is the commonest "my scrubber is
-- broken" there is.
-- ---------------------------------------------------------------
local SCRUB_MAP = [==[(
    name: "scrubbed room",
    legend: {
        ' ': (composition: (substrate: Named("space"))),
        '.': (composition: (components: [(component: "station_base")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
        'a': (composition: (components: [(component: "station_base")])),
        'g': (composition: (components: [(component: "station_base")]), fixture: Some(Generator)),
    },
    levels: [
        (
            rows: [
                "########",
                "#......#",
                "#....ag#",
                "########",
            ],
            // The waste main runs out under the west wall, so the room's air
            // has somewhere to go that is not the room.
            // Layer 2, because that is where a scrubber lives (tg's
            // `vent_scrubber/on/layer2`, and see the structure's own file).
            conduits: [
                (x: 0, y: 1, conduit: "pipe", channel: "l2", kind: "standard", facing: 15),
                (x: 1, y: 1, conduit: "pipe", channel: "l2", kind: "standard", facing: 15),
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
            ],
            // Spelled out, because a placement that says nothing is a RETURN
            // GRILLE -- whole air, gently, down to a floor -- and this file is
            // about the other machine: tg's scrubber, pointed at one gas with
            // the dial wide open and nothing under it. scrubber_floor_test.luau
            // is the grille's.
            structures: [(5, 2, "player_spawn"), (2, 1, "air_scrubber", { "whole_air": false, "rate_lps": 200.0, "floor_kpa": 0.0 }), (5, 2, "apc")],
        ),
    ],

)]==]

t.world(SCRUB_MAP, 7)

local p = t.join()
t.tick()

assert(assert(t.structure_at(2, 1)).id == "air_scrubber", "the map stood one there")
assert(assert(t.structure_at(2, 1)).state == "off", "and tg's ships off")

-- The waste main is two lengths and the scrubber's one mouth.
local WASTE_M3 = 2 * PIPE_M3 + PORT_M3

local room_o2_0 = room_total("o2")
local room_n2_0 = room_total("n2")
local waste_o2_0 = pipe_of(1, 1, "o2", "l2")
local waste_n2_0 = pipe_of(1, 1, "n2", "l2")
assert(room_o2_0 > 0.0 and room_n2_0 > 0.0, "the room holds standard air, which is two gases")

-- ---- switched on, set to carbon dioxide, in a room that has none ----
t.click_tile(p, 5, 2)
for _ = 1, 3 do
    walk(p, "west")
end
t.click(p, 2, 1, assert(t.target_at(p, 2, 1, "air_scrubber")))
t.tick()
local rate = scrubber_window.row(p, "rate_lps")
assert(rate.kind == "number", "a scrubber wears a panel of its own, with a rate on it")
near(rate.value, 200.0, 0.001, "tg's volume_rate")
-- And a second dial, which tg has no equivalent of: the pressure the
-- machine works down to and stops at. Zero is tg exactly, and zero is
-- what this one was placed with.
local floor = scrubber_window.row(p, "floor_kpa")
assert(floor.kind == "number", "and a floor under it")
near(floor.value, 0.0, 0.001, "set to tg's nothing")

local roster: { [string]: boolean } = {}
for _, key in ipairs(scrubber_window.row(p, "filter").options) do
    roster[key] = false
end
for _, key in ipairs(scrubber_window.value(p, "filter")) do
    roster[key] = true
end
assert(scrubber_window.value(p, "whole_air") == false, "the roster's SHAPE switch sieves rather than taking the lot")
assert(roster.co2 == true, "tg ships it set to carbon dioxide")
assert(roster.o2 == false, "and to nothing else")
assert(roster.n2 == false)
-- There is no direction switch: whole air with no floor IS the siphon,
-- and the two dials above already spell it. What no other device has
-- is the SERVICE FACTOR -- how far the draw reaches, priced in power.
assert(scrubber_window.value(p, "service") == "1", "one tile of reach out of the box")

-- Switched on, with nothing it is set to take: a machine that has
-- arrived is drawn idle (device_looks_test.luau), so the switch is
-- what says it is on.
scrubber_window.press(p, "on")
assert(scrubber_window.value(p, "on") == true, "it is switched on")

t.run_seconds(20)
near(room_total("o2"), room_o2_0, 0.05, "a scrubber set to CO2 in a clean room takes nothing")
near(room_total("n2"), room_n2_0, 0.05, "not a mole of it")

-- ---- point it at oxygen, and only oxygen moves ----
scrubber_window.press(p, "filter", "co2")
scrubber_window.press(p, "filter", "o2")
t.run_seconds(30)

local room_o2_1 = room_total("o2")
local room_n2_1 = room_total("n2")
assert(room_o2_1 < room_o2_0 - 0.5, "the room lost oxygen: " .. room_o2_0 .. " -> " .. room_o2_1)
near(room_n2_1, room_n2_0, 0.05, "and kept every mole of its nitrogen")
assert(
    pipe_of(1, 1, "o2", "l2") > waste_o2_0 + 0.5,
    "which turned up in the waste main: " .. waste_o2_0 .. " -> " .. pipe_of(1, 1, "o2", "l2")
)
near(pipe_of(1, 1, "n2", "l2"), waste_n2_0, 0.05, "and no nitrogen followed it")

-- The books, across the room/net boundary. Nothing else in this map
-- moves gas, so what left one side is on the other.
near(
    room_o2_1 + pipe_of(1, 1, "o2", "l2"),
    room_o2_0 + waste_o2_0,
    0.05,
    "every mole of oxygen is accounted for"
)

-- ---- set to whole air with no floor, it takes everything ----
--
-- tg's siphon, spelled in the dials the machine already has: the
-- placement shipped with the floor at zero, so the roster switch alone
-- is the whole emergency.
scrubber_window.press(p, "whole_air")
t.run_ticks(2)
assert(
    t.ledger_has("MachineToggled", "whole_air", "Script"),
    "and setting a scrubber to take everything is an attributed act"
)
-- The PICTURE is a different question and it has not changed yet: the
-- third position is a warning about a room going empty, not about a
-- switch, so it waits for the air at the grille to fall under
-- its bulk row's `reversed_below_kpa` (air_scrubber.luau; device_looks_test.luau owns
-- the crossing). This room is still full.
assert(
    assert(t.structure_at(2, 1)).state == "scrubbing",
    "which the corridor is not told about yet"
)

local n2_before_siphon = room_total("n2")
t.run_seconds(30)
assert(
    room_total("n2") < n2_before_siphon - 0.5,
    "siphoning takes the nitrogen too: " .. n2_before_siphon .. " -> " .. room_total("n2")
)
assert(
    pipe_of(1, 1, "n2", "l2") > waste_n2_0 + 0.5,
    "and it is in the waste main, where the oxygen already was"
)
assert(WASTE_M3 > 0.0, "the waste main is a real net")
-- ...and by now it HAS emptied the tile it stands on, so the machine is
-- finally drawn as the dangerous thing it has been all along.
assert(
    assert(t.structure_at(2, 1)).state == "siphoning",
    "and once the air at the grille is gone the machine is drawn"
        .. " differently: "
        .. tostring(assert(t.structure_at(2, 1)).state)
)

-- ---------------------------------------------------------------
-- AN INJECTOR HAS NO NOTION OF ENOUGH.
--
-- The one machine in the kit with no setpoint and no ceiling. A vent
-- works a room to one atmosphere and stops; this keeps going, which is
-- the entire reason gas storage and burn chambers are built out of it.
-- So the assertion is not "the room fills" — a vent does that — it is
-- that the room goes PAST one atmosphere and keeps climbing.
--
-- The supply main is a canister on a connector port with a pump
-- regulating the feed at one atmosphere -- tg's own station shape,
-- because a fastened bottle IS its line (the wrench couples them into
-- one body of gas), and forty atmospheres straight into an injector
-- makes a hurricane no engineer can stand at. The pump holds the feed
-- at its setpoint off the fat reserve, which is precisely the job tg
-- gives it.
-- ---------------------------------------------------------------
t.world(
    [==[(
    name: "injected room",
    legend: {
        ' ': (composition: (substrate: Named("space"))),
        '.': (composition: (components: [(component: "station_base")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
        'c': (composition: (components: [(component: "station_base")])),
        'a': (composition: (components: [(component: "station_base")])),
        'g': (composition: (components: [(component: "station_base")]), fixture: Some(Generator)),
    },
    levels: [
        (
            rows: [
                "########",
                "#c.....#",
                "#...a.g#",
                "########",
            ],
            structures: [
                (4, 2, "player_spawn"),
                (1, 1, "connector_port", { "pipe": "east" }),
                (1, 1, "canister", { "blend": "canister_air" }),
                (2, 1, "pump", "running", { "dir": "east" }),
                (3, 1, "air_injector"),
                (4, 2, "apc"),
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
            ],
        ),
    ],
    blends: {
        "canister_air": (rows: [("o2", 392.86967015394526), ("n2", 1477.93828296008)], temperature_k: 293.15, amount: per_m3),
    },
)]==],
    7
)

local q = t.join()
t.tick()

assert(assert(t.structure_at(3, 1)).id == "air_injector", "an injector")
assert(assert(t.structure_at(3, 1)).state == "off", "off out of the crate")

local room_0 = assert(t.room_pressure(5, 2))
assert(room_0 > 90.0 and room_0 < 110.0, "the room opens at about an atmosphere: " .. room_0)

t.click(q, 3, 1, assert(t.target_at(q, 3, 1, "air_injector")))
t.tick()
local inj = ui_controls.state(q)
assert(ui_controls.rows(inj.setpoints)[1].field == "rate_lps", "the injector's dial is a volume rate")
assert(ui_controls.rows(inj.setpoints)[1].unit == "L/s")
near(
    ui_controls.number(ui_controls.rows(inj.setpoints)[1].value),
    50.0,
    0.001,
    "tg's volume_rate = 50"
)
near(
    ui_controls.number(ui_controls.rows(inj.setpoints)[1].max),
    200.0,
    0.001,
    "up to MAX_TRANSFER_RATE"
)
-- A unary machine has ONE mouth, and the panel says so rather than
-- reading "no pipe" forever on a port it does not have.
local labels: { [string]: unknown } = {}
for _, r in ipairs(ui_controls.rows(inj.readouts)) do
    labels[word(r.label)] = r.value
end
assert(labels["flow.pipe"] ~= nil, "one port readout, not two")
assert(labels["flow.output"] == nil, "there is no second mouth to report")
assert(labels["flow.room"] ~= nil, "and the other end is a ROOM, so it reads one")

-- ---- gently first, so the switch can be tested at all ----
--
-- Left at tg's default fifty liters a second: enough to overfill a
-- room, calm enough to stand next to while it does. (The dial goes to
-- two hundred, and what THAT is like is the next paragraph.)
ui_controls.toggle(q, "on")
t.run_ticks(2)
assert(assert(t.structure_at(3, 1)).state == "injecting", "it is running")

-- Sixty seconds, where thirty used to do: the regulated feed tops out
-- at the pump's own 120 L/s, where the old bottle-setpoint line was
-- re-pegged to one atmosphere every pass regardless of draw.
local air_0 = room_air()
t.run_seconds(60)
local air_1 = room_air()
assert(
    air_1 > ROOM_AT_ONE_ATM * 1.05,
    "an injector does not stop at an atmosphere, which is the whole"
        .. " machine: "
        .. air_0
        .. " -> "
        .. air_1
        .. " mol, one atmosphere"
        .. " being "
        .. ROOM_AT_ONE_ATM
)

-- Switched off, it stops dead — no coasting, no setpoint to settle to.
ui_controls.toggle(q, "on")
t.run_ticks(2)
assert(assert(t.structure_at(3, 1)).state == "off", "and off is off")
local settled = room_air()
t.run_seconds(30)
near(room_air(), settled, 0.5, "a stopped injector injects nothing")

-- ---- and now wide open ----
--
-- Two hundred liters a second into an already overfull room, and the
-- engineer at the panel stays where they stand. A machine's own
-- draft does not drag: bulk flow spreads the output over the room,
-- and the wind on the engineer's tile peaks near 2e-3 Pa, far under
-- `wind_drag_pa` (content/tuning.luau). The machine stays in reach
-- while it runs, and the same hand switches it off.
ui_controls.set(q, "rate_lps", 200)
ui_controls.toggle(q, "on")
t.run_ticks(2)
local before_x, before_y = t.pos(q)
t.run_seconds(30)
local after_x, after_y = t.pos(q)
assert(
    after_x == before_x and after_y == before_y,
    "the injector's own draft leaves the engineer standing: "
        .. before_x
        .. ","
        .. before_y
        .. " -> "
        .. after_x
        .. ","
        .. after_y
)
assert(room_air() > settled, "and the room is still climbing, with nothing in the machine to stop it")
ui_controls.toggle(q, "on")
t.run_ticks(2)
assert(assert(t.structure_at(3, 1)).state == "off", "and the engineer switches it off from the panel")

-- ---------------------------------------------------------------
-- NEITHER OF THEM WORKS ON A DEAD GRID.
--
-- Both are fans, and tg bills both as such. Nobody ran cable into this
-- room, which is all it takes for the two of them to have no mains.
-- ---------------------------------------------------------------
t.world(
    [==[(
    name: "dark room",
    legend: {
        ' ': (composition: (substrate: Named("space"))),
        '.': (composition: (components: [(component: "station_base")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
    },
    levels: [
        (
            rows: [
                "########",
                "#......#",
                "#......#",
                "########",
            ],
            // The scrubber's waste line is layer 2, the injector's supply is
            // the default 3 -- which is exactly how the two are mapped.
            conduits: [
                (x: 0, y: 1, conduit: "pipe", channel: "l2", kind: "standard", facing: 15),
                (x: 1, y: 1, conduit: "pipe", channel: "l2", kind: "standard", facing: 15),
                (x: 5, y: 1, conduit: "pipe", channel: "l3", kind: "standard", facing: 15),
                (x: 6, y: 1, conduit: "pipe", channel: "l3", kind: "standard", facing: 15),
            ],
            structures: [(5, 2, "player_spawn"), (2, 1, "air_scrubber"), (4, 1, "air_injector")],
        ),
    ],
)]==],
    7
)

local d = t.join()
t.tick()
t.run_seconds(3)

type DeadJob = { x: number, id: string, supply: string?, walk: { string } }
local dead_jobs: { DeadJob } = {
    -- A scrubber's window reads its `powered` property; an injector is
    -- a flow device and wears its module's supply row (docs/tgui/labels.md).
    { x = 2, id = "air_scrubber", walk = { "west", "west", "west" } },
    { x = 4, id = "air_injector", supply = "flow.supply", walk = { "east", "east" } },
}
for _, job in ipairs(dead_jobs) do
    for _, dir in ipairs(job.walk) do
        assert(dir == "east" or dir == "west")
        walk(d, dir)
    end
    t.click(d, job.x, 1, assert(t.target_at(d, job.x, 1, job.id)))
    t.tick()
    if job.supply == nil then
        assert(scrubber_window.value(d, "powered") == false, job.id .. " says the mains are not behind it")
        scrubber_window.press(d, "on")
    else
        local row = job.supply
        local ui = ui_controls.state(d)
        local supply = nil
        for _, r in ipairs(ui_controls.rows(ui.readouts)) do
            if word(r.label) == row then
                supply = word(r.value)
            end
        end
        assert(supply == row .. ".dead", job.id .. " says the mains are not behind it")
        ui_controls.toggle(d, "on")
    end
    t.run_ticks(2)
    assert(
        assert(t.structure_at(job.x, 1)).state == "off",
        job.id .. " is still drawn dead, which is tg's `on && is_operational`"
    )
    t.ui_close(d)
    t.tick()
end

local dark_room_o2 = room_of(3, 2, "o2")
local dark_room_kpa = assert(t.room_pressure(3, 2))
t.run_seconds(60)
near(room_of(3, 2, "o2"), dark_room_o2, 0.05, "an unpowered scrubber takes nothing")
near(assert(t.room_pressure(3, 2)), dark_room_kpa, 0.5, "and an unpowered injector gives nothing")

-- ---------------------------------------------------------------
-- THE ROUND TRIP, both ways, for both machines.
-- ---------------------------------------------------------------
t.world(
    [==[(
    name: "unary fittings",
    legend: {
        ' ': (composition: (substrate: Named("space"))),
        '.': (composition: (components: [(component: "station_base")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
        'a': (composition: (components: [(component: "station_base")])),
        'g': (composition: (components: [(component: "station_base")]), fixture: Some(Generator)),
    },
    levels: [
        (
            rows: [
                "########",
                "#......#",
                "#a....g#",
                "########",
            ],
            structures: [(1, 2, "player_spawn"), (1, 2, "apc")],
            items: [
                (1, 2, "wrench"),
                (3, 2, "air_scrubber_fitting"),
                (4, 2, "air_injector_fitting"),
            ],
            conduits: [
                (x: 1, y: 1, conduit: "pipe", channel: "l3", kind: "standard", facing: 15),
                (x: 2, y: 1, conduit: "pipe", channel: "l3", kind: "standard", facing: 15),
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
            ],
        ),
    ],

)]==],
    7
)

local s = t.join()
t.tick()
t.click(s, 1, 2, assert(t.target_at(s, 1, 2, "wrench")))
t.run_ticks(2)
assert(t.hands(s).held == "wrench", "wrench in hand")

for _, job in ipairs({
    { x = 3, id = "air_scrubber" },
    { x = 4, id = "air_injector" },
}) do
    -- Stand one tile clear: you cannot raise a machine on the tile you
    -- are standing on (thermal_devices_test.luau asserts the refusal).
    walk(s, "east")
    t.click(s, job.x, 2, assert(t.target_at(s, job.x, 2, job.id .. "_fitting")))
    t.run_seconds(2.5)
    local built = t.structure_at(job.x, 2)
    assert(
        built ~= nil and built.id == job.id,
        "a wrenched " .. job.id .. " fitting becomes the machine"
    )
    assert(
        t.target_at(s, job.x, 2, job.id .. "_fitting") == nil,
        "and the fitting is spent rather than left lying under it"
    )
end

-- ...and back. Both come up while off and hand their own fitting back.
for _, job in ipairs({
    { x = 4, id = "air_injector" },
    { x = 3, id = "air_scrubber" },
}) do
    t.click(s, job.x, 2, assert(t.target_at(s, job.x, 2, job.id)))
    t.run_seconds(2.5)
    assert(t.structure_at(job.x, 2) == nil, job.id .. " comes up off the deck")
    assert(t.count_items(job.id .. "_fitting") == 1, "and hands its fitting back")
    walk(s, "west")
end

assert(said(s, "The air scrubber is bolted to the deck, grille upward."), "content's own words")
