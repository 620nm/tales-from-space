local conduit_matter = require("@helpers/conduit_matter")
local ui_controls = require("@helpers/ui_controls")
local vessel = require("@helpers/vessel")

-- The stationary pressure tank: what a map put in one, where it goes,
-- and what the glass in its side says about it.
--
-- tg's tank is a 2500 L reservoir with a mouth on each cardinal and no
-- valve anywhere (tank.dm). It does not pump -- `custom_reconcilation`
-- folds its contents into every pipeline its ports reach and the lot
-- settles as ONE body of gas, split by volume. So the assertions here
-- are about a thing that has no controls at all: it holds what the map
-- said, it shares with whatever it is welded to, and it can be read.
--
-- The map fill is the mechanism this spec exists for. `("o2", 23000.0)`
-- on the placement is how a station says what is in THIS tank, and it
-- replaces tg's twenty named subtypes (/tank/oxygen, /tank/nitrogen,
-- ...) with a fact about a station rather than twenty prototypes.
-- 23 000 kPa is tg's own `starting_pressure_percent = 0.5` of the
-- 46 000 kPa rating.

t.world(
    [==[(
    name: "tank bay",
    legend: {
        ' ': (composition: (substrate: Named("space"))),
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
    },
    levels: [
        (
            rows: [
                "########",
                "#......#",
                "#......#",
                "#......#",
                "########",
            ],
            structures: [
                (2, 2, "player_spawn"),
                (3, 2, "stationary_tank", "anchored", ("o2", 23000.0)),
            ],
            conduits: [
                (x: 4, y: 2, conduit: "pipe", channel: "l3", kind: "standard", facing: 15),
                (x: 5, y: 2, conduit: "pipe", channel: "l3", kind: "standard", facing: 15),
                (x: 6, y: 2, conduit: "pipe", channel: "l3", kind: "standard", facing: 15),
            ],
        ),
    ],
)]==],
    7
)

local p = t.join()

-- A document's words are labels: `{id=…}` for one the engine names,
-- `{text=…}` for one content wrote (docs/tgui/labels.md).
local word = ui_controls.word

local function readout(panel: ui_controls.Record, label: string): string?
    for _, r in ipairs(ui_controls.rows(panel.readouts)) do
        if word(r.label) == label then
            return word(r.value)
        end
    end
    return nil
end

-- The contents block: what the vessel is HOLDING, by state
-- (docs/tgui/matter-block.md).
local function block(panel: ui_controls.Record, section: string): ui_controls.Record?
    for _, b in ipairs(ui_controls.rows(panel.matter or {})) do
        if word(b.section) == section then
            return b
        end
    end
    return nil
end

local function state(b: ui_controls.Record?, phase: string): ui_controls.Record?
    for _, st in ipairs(ui_controls.rows(b and b.states or {})) do
        if st.phase == phase then
            return st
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

local function moles(panel: ui_controls.Record, name: string): number
    local row = named(state(block(panel, "holder.contents"), "gas"), name)
    return row and ui_controls.number(row.moles) or 0.0
end

-- ---------------------------------------------------------------
-- What the map authored is what stands there, before a single atmos
-- pass has had a chance to move it.
-- ---------------------------------------------------------------
local filled = assert(vessel.tank_pressure(3, 2), "a tank stands where the map placed one")
assert(
    math.abs(filled - 23000.0) < 50.0,
    "filled to the authored pressure by the ideal gas law: " .. filled
)

local standing = assert(t.structure_at(3, 2))
assert(standing.id == "stationary_tank", "and it is the tank: " .. standing.id)
assert(standing.state == "anchored", "bolted down: " .. tostring(standing.state))

-- ---------------------------------------------------------------
-- The contents window. tg has no interface for this machine at all --
-- it has a pane of glass with the gas visibly swirling behind it --
-- so this is that reading, itemized: one row per gas present, and no
-- controls, because the ports are the valves.
-- ---------------------------------------------------------------
t.tick()
t.click(p, 3, 2, assert(t.target_at(p, 3, 2)))
t.tick()
local ui = ui_controls.state(p)
assert(ui, "clicking the tank opens its window")
assert(ui.document == "modules" and ui.presentation == "modules", "the generic module document")
assert(#ui_controls.rows(ui.toggles) == 0, "a tank has no switch")
assert(#ui_controls.rows(ui.setpoints) == 0, "and no dial -- its ports are its valves")
assert(
    ui_controls.number(ui.gauge) > 0.0 and ui_controls.number(ui.gauge) < 100.0,
    "the gauge reads against the 46 000 kPa sticker: " .. tostring(ui.gauge)
)

local contents = block(ui, "holder.contents")
assert(contents, "the vessel's contents block")
local gas = assert(state(contents, "gas"))
assert(named(gas, "oxygen"), "one row PER SUBSTANCE PRESENT, named by the substance")
assert(named(gas, "nitrogen") == nil, "and no row for one that is not in there")
assert(ui_controls.number(gas.measure) > 0.0, "the state's own reading is a pressure")
assert(ui_controls.number(contents.temperature_k) > 0.0, "a temperature")
assert(ui_controls.number(contents.volume_l) > 0.0, "and the vessel's own size")
assert(readout(ui, "holder.rating") == "46000 kPa", "with the sticker beside it")

local tank_o2 = moles(ui, "oxygen")
assert(tank_o2 > 20000.0, "a full 2500 L vessel is tens of thousands of moles: " .. tank_o2)
local pipe_o2 = assert(conduit_matter.gas(5, 2)).o2

-- ---------------------------------------------------------------
-- It free-flows into the run its east mouth reaches, and the books
-- balance: every mole the pipe gained came out of the tank.
--
-- A run opens the shift holding one atmosphere of ordinary station
-- air, so the nitrogen already in it is not something the tank put
-- there -- it is diluted, not removed. A tank is not a filter.
-- ---------------------------------------------------------------
t.run_seconds(5)

local piped = conduit_matter.gas(5, 2)
assert(piped, "the run under the deck is bound to the tank")
assert(piped.o2 > pipe_o2 + 1000.0, "and it is now full of the tank's gas: " .. piped.o2)
assert(
    piped.o2 > 100.0 * (piped.n2 or 0.0),
    "overwhelmingly the tank's gas, not the air it started with"
)

local settled = assert(vessel.tank_pressure(3, 2))
local pipe_kpa = assert(conduit_matter.pressure(5, 2))
assert(settled < filled - 500.0, "the tank is what paid for it: " .. filled .. " -> " .. settled)
-- One body of gas, split by volume, means one PRESSURE. tg equalizes
-- completely in a pass and so does this; if the two ever disagreed the
-- tank would be acting like a pump, which it is not.
assert(
    math.abs(settled - pipe_kpa) < 50.0,
    "vessel and run settle to one pressure: " .. settled .. " vs " .. pipe_kpa
)

-- The window is LIVE, not a snapshot taken when it opened: the same
-- panel, re-read after the gas moved, reports the vessel it is
-- standing in front of.
local tank_now = moles(ui_controls.state(p), "oxygen")
assert(
    tank_now < tank_o2 - 1000.0,
    "the window tracks the vessel: " .. tank_o2 .. " -> " .. tank_now
)

-- Nothing was conjured and nothing was destroyed. This is the whole
-- point of the transfer being a draw rather than a written pressure.
local before_total = tank_o2 + pipe_o2
local after_total = tank_now + piped.o2
assert(
    math.abs(after_total - before_total) < before_total * 0.001,
    "the books balance: " .. before_total .. " -> " .. after_total
)

-- ---------------------------------------------------------------
-- This read-only window renders neither the canister's valve nor
-- the pump's dial.
-- ---------------------------------------------------------------
assert(ui_controls.find(p, "/toggle/open/switch") == nil, "no valve control")
assert(ui_controls.find(p, "/set/target_kpa/value") == nil, "no target dial")
assert(ui_controls.find(p, "/set/release_kpa/value") == nil, "no release dial")
t.run_ticks(2)
assert(
    #ui_controls.rows(ui_controls.state(p).toggles) == 0
        and #ui_controls.rows(ui_controls.state(p).setpoints) == 0,
    "no invented control appears on the panel"
)
