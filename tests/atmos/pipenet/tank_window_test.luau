local ui_controls = require("@helpers/ui_controls")

-- The bottle on your back has a window, and it is the same window the
-- canister and the bolted-in reservoir wear.
--
-- What is inside a vessel is one typed block (docs/tgui/matter-block.md)
-- -- a row per substance, in the state it is in, over the shell and the
-- warmth -- so a diver reading his tank and an engineer reading a
-- canister are reading the same instrument. What this one adds is tg's
-- own control: the release valve a breath is drawn at (`ui_act`'s
-- "pressure", code/game/objects/items/tanks/tanks.dm:261-281), clamped
-- into tg's 0..3 atmospheres.
--
-- The gesture is the activate-in-hand key, which also works the valve:
-- tg splits the two across an action button and a right-click, and we
-- have one key, so handling your bottle opens it and shows you it.

t.world(
    [==[(
    name: "the locker room",
    legend: {
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
    },
    levels: [
        (
            rows: [
                "#####",
                "#...#",
                "#####",
            ],
            structures: [(1, 1, "player_spawn")],
            items: [(2, 1, "oxygen_tank")],
        ),
    ],
    roof: [
        ".....",
        ".....",
        ".....",
    ],
)]==],
    7
)

local p = t.join()
t.tick()

-- The contents block: what the vessel is HOLDING, by state, streamed
-- under the `matter.holder` live property.
local function matter_body(ui: ui_controls.Record): ui_controls.Record?
    local value = ui_controls.live_value(ui, "matter.holder")
    return if type(value) == "table" then ui_controls.record(value) else nil
end

local function release_dial(ui: ui_controls.Record): ui_controls.Record?
    return ui_controls.live_row(ui, "tank.release_kpa")
end

local function state(b: ui_controls.Record?, phase: string): ui_controls.Record?
    for _, s in ipairs(ui_controls.rows(b and b.states or {})) do
        if s.phase == phase then
            return s
        end
    end
    return nil
end

local function named(st: ui_controls.Record?, name: string): ui_controls.Record?
    for _, r in ipairs(ui_controls.rows(st and st.rows or {})) do
        if r.name == name then
            return r
        end
    end
    return nil
end

-- ---------------------------------------------------------------
-- INTO A HAND, AND THE KEY. A bottle on the deck is a bottle you pick
-- up; the panel is what the in-hand key opens.
-- ---------------------------------------------------------------
-- The pack comes off first and stays off: a job's kit is already
-- wearing the slot this bottle wants, and the last section of this
-- spec puts the bottle there.
t.unequip(p, "back")
t.run_ticks(5)
t.drop(p)
t.run_ticks(5)

t.click(p, 2, 1, assert(t.target_at(p, 2, 1, "oxygen_tank")))
t.run_ticks(2)
assert(t.hands(p).held == "oxygen_tank", "the bottle is in hand")
assert(t.ui(p) == nil, "picking a thing up opens nothing")

t.use_self(p)
t.run_ticks(2)
local ui = ui_controls.state(p)
assert(ui, "the in-hand key opens the panel")
assert(ui.document == "script", "the held tank script document")
assert(ui_controls.find(p, "/toggle/open/switch") == nil, "the valve is a KEY, not a button on the panel")

-- ---------------------------------------------------------------
-- WHAT IS IN IT. The shared contents block: a row per substance
-- present, in the state it is in, and the numbers every vessel has.
-- ---------------------------------------------------------------
local contents = matter_body(ui)
assert(contents, "the vessel's live matter body")
local gas = state(contents, "gas")
assert(gas, "a bottle of oxygen holds a gas")
assert(named(gas, "oxygen"), "one row PER SUBSTANCE PRESENT, named by the substance")
assert(named(gas, "nitrogen") == nil, "and no row for one that is not in there")
assert(
    math.abs(ui_controls.number(gas.measure) - 6 * 101.325) < 5.0,
    "charged to the six atmospheres its file says: " .. tostring(ui_controls.number(gas.measure))
)
assert(ui_controls.number(contents.temperature_k) > 200.0, "a temperature")
assert(
    math.abs(ui_controls.number(contents.volume_l) - 70.0) < 0.001,
    "and tg's TANK_STANDARD_VOLUME, in liters: " .. tostring(ui_controls.number(contents.volume_l))
)
assert(contents.sealed == true, "a bottle has a lid")
assert(ui_controls.live_row(ui, "unlimited") == nil, "an ordinary bottle is not inexhaustible")
assert(ui_controls.live_row(ui, "rated_kpa") == nil, "and nothing wrote a rating on the side of it")
assert(ui_controls.record(ui.data).internals == true, "the key opened the valve too")

-- ---------------------------------------------------------------
-- THE ONE KNOB. tg's release pressure, tg's bounds, and the clamp is
-- the server's -- a client can dial anything it likes and gets the
-- range back.
-- ---------------------------------------------------------------
local dial = release_dial(ui)
assert(dial, "the release valve is a dial")
assert(
    math.abs(ui_controls.number(dial.value) - 16.0) < 0.001,
    "at tg's default: " .. tostring(ui_controls.number(dial.value))
)
assert(dial.min == 0.0, "tg's TANK_MIN_RELEASE_PRESSURE")
assert(
    math.abs(ui_controls.number(dial.max) - 3 * 101.325) < 0.001,
    "and tg's maximum, three atmospheres"
)

ui_controls.set(p, "release_kpa", 30)
t.tick()
assert(
    math.abs(ui_controls.number(assert(release_dial(ui_controls.state(p))).value) - 30.0)
        < 0.001,
    "the valve took 30 kPa"
)
ui_controls.set(p, "release_kpa", 9000)
t.tick()
assert(
    math.abs(
        ui_controls.number(assert(release_dial(ui_controls.state(p))).value) - 3 * 101.325
    ) < 0.001,
    "and a client cannot dial past three atmospheres"
)
ui_controls.set(p, "release_kpa", "min")
t.tick()
assert(
    ui_controls.number(assert(release_dial(ui_controls.state(p))).value) == 0.0,
    "nor below nothing"
)
assert(t.ledger_has("MachineSetpoint"), "and every setting is on the record")

-- Nothing else on this panel is a control, so nothing else answers.
assert(ui_controls.find(p, "/toggle/open/switch") == nil, "no valve control")
assert(ui_controls.find(p, "/set/target_kpa/value") == nil, "no pressure dial")
t.tick()
assert(
    ui_controls.number(assert(release_dial(ui_controls.state(p))).value) == 0.0,
    "a field the panel never offered moves nothing"
)

-- ---------------------------------------------------------------
-- AND IT STAYS OPEN ON YOUR BACK. A panel on your own kit has no
-- distance to lose -- the tank feeds your lungs from a worn slot
-- exactly as it does from your hand -- so putting it on does not
-- close its window.
-- ---------------------------------------------------------------
t.equip(p)
t.run_seconds(1.5)
assert(t.worn(p).back == "oxygen_tank", "the bottle is on the back now")
assert(t.hands(p)[1] == nil and t.hands(p)[2] == nil, "and out of both hands")
local worn = ui_controls.state(p)
assert(worn and worn.document == "script", "its document is still up")
assert(
    named(state(matter_body(worn), "gas"), "oxygen"),
    "and still reading the bottle"
)
