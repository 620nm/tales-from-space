local conduit_matter = require("@helpers/conduit_matter")
local conduit_channels = require("@helpers/conduit_channels")
local atmos_cell = require("@helpers/atmos_cell")
local vessel = require("@helpers/vessel")
local ui_controls = require("@helpers/ui_controls")

-- The analyzer, and the three things worth pointing it at: room air
-- (including standing puddles), a specific pipe layer, and a portable
-- canister. Every reading opens the analyzer modal and records an
-- inspection history entry with the canonical substance MatterBlock
-- (including substance color swatches), without spamming chat.

local function approx(got: number, want: number, eps: number, label: string): ()
    assert(
        math.abs(got - want) <= eps,
        label .. ": got " .. tostring(got) .. ", want " .. tostring(want)
    )
end

local function read_modal(player: number): ui_controls.Record
    local doc = ui_controls.record(assert(t.ui(player, "analyzer"), "analyzer modal is open"))
    assert(doc.document == "script", "analyzer opens a script document")
    local data = ui_controls.record(doc.data)
    assert(data.kind == "analyzer", "analyzer modal carries kind = analyzer")
    return data
end

local function read_inspection(player: number): ui_controls.Record
    local frames = t.received(player, "ExamineDocument")
    assert(#frames == 1, "exactly one inspection receipt recorded, got " .. tostring(#frames))
    local frame = ui_controls.record(frames[1])
    assert(frame.op == "replace", "inspection receipt arrives as a document replace")
    return ui_controls.record(frame.value)
end

local function state_for(matter: ui_controls.Record, phase: string): ui_controls.Record?
    local raw_states = matter.states
    if raw_states == nil then
        return nil
    end
    for _, state in ui_controls.rows(raw_states) do
        if state.phase == phase then
            return state
        end
    end
    return nil
end

local function row_for(state: ui_controls.Record, key: string): ui_controls.Record?
    local raw_rows = state.rows
    if raw_rows == nil then
        return nil
    end
    for _, row in ui_controls.rows(raw_rows) do
        if row.key == key then
            return row
        end
    end
    return nil
end

local function has_inspect_toast(value: unknown): boolean
    if type(value) ~= "table" then
        return false
    end
    local node = value :: { [unknown]: unknown }
    local id = node["id"]
    if type(id) == "string" and string.sub(id, 1, 8) == "inspect/" then
        return true
    end
    for _, child in node do
        if type(child) == "table" and has_inspect_toast(child) then
            return true
        end
    end
    return false
end

local function walk(player: number, dir: "north" | "south" | "east" | "west"): ()
    t.move(player, dir)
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
        (
            rows: [
                "########",
                "#......#",
                "#......#",
                "########",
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

-- Enable wire frame capture for inspection history verification.
local _ = t.received(p, "ExamineDocument")

-- ---- the air ----
--
-- A turf click is the ground: tg falls back to `get_turf(...)` for
-- anything with no gas mixture of its own, and open deck is that.
local _ = t.messages(p)
t.click_turf(p, 2, 2)
t.run_ticks(2)
assert(#t.messages(p) == 0, "analyzing room air sends no chat spam")
local air = read_modal(p)
assert(
    ui_controls.label_reference(air.target_name, "pack") == "lunatic/tfs:ui.analyzer.target.air",
    "modal names the air via locale label"
)
assert(air.target_kind == "room", "air reports room target_kind")
assert(air.target_sprite == "analyzer", "air uses analyzer sprite")
assert(air.empty == false, "room air is not empty")
approx(
    ui_controls.number(air.pressure_kpa),
    assert(t.room_pressure(2, 2)),
    0.01,
    "modal pressure matches room pressure"
)
local air_matter = ui_controls.record(air.matter)
-- One room cell is 3 m3 of station (`simulation.tile`, content/capabilities.luau).
assert(
    air_matter.volume_l == atmos_cell.CELL_VOLUME_M3 * 1000,
    "a tile of room is three thousand liters"
)
approx(ui_controls.number(air_matter.temperature_k), 293.2, 0.1, "room temperature")
assert(air_matter.sealed == nil, "room air has no seal state")
local air_gas = assert(state_for(air_matter, "gas"), "room air has a gas state")
assert(state_for(air_matter, "liquid") == nil, "a dry tile carries no liquid state")
local air_n2 = assert(row_for(air_gas, "n2"), "nitrogen row present")
local air_o2 = assert(row_for(air_gas, "o2"), "oxygen row present")
assert(air_n2.name == "nitrogen", "nitrogen display name")
assert(air_n2.color == "#808080", "nitrogen color swatch")
assert(air_o2.name == "oxygen", "oxygen display name")
assert(air_o2.color == "#808080", "oxygen color swatch")
approx(
    ui_controls.number(air_n2.moles) / ui_controls.number(air_gas.moles) * 100,
    79,
    0.5,
    "four fifths nitrogen"
)
approx(
    ui_controls.number(air_o2.moles) / ui_controls.number(air_gas.moles) * 100,
    21,
    0.5,
    "one fifth oxygen"
)

local air_receipt = read_inspection(p)
assert(
    air_receipt.title == "lunatic/tfs:ui.analyzer.target.air",
    "inspection receipt names the air via locale key"
)
assert(air_receipt.sprite == "analyzer", "inspection receipt sprite")
local air_rec_matter = ui_controls.record(air_receipt.matter)
assert(
    air_rec_matter.volume_l == atmos_cell.CELL_VOLUME_M3 * 1000,
    "inspection receipt records room volume"
)
approx(ui_controls.number(air_rec_matter.temperature_k), 293.2, 0.1, "inspection receipt temperature")
local air_rec_gas = assert(state_for(air_rec_matter, "gas"), "inspection receipt records gas state")
assert(
    assert(row_for(air_rec_gas, "n2")).color == "#808080",
    "inspection receipt nitrogen color swatch"
)
assert(
    assert(row_for(air_rec_gas, "o2")).color == "#808080",
    "inspection receipt oxygen color swatch"
)
-- Analyzer readings record into inspection history without popping a HUD toast
-- (the analyzer modal already presents the full breakdown).
assert(
    ui_controls.find(p, "inspection-history") ~= nil,
    "analyzer reading is available in inspection history"
)
assert(
    not has_inspect_toast(t.ui_tree(p)),
    "analyzer reading does not render an inspect/<seq> HUD toast"
)
ui_controls.press(p, "inspection-history")
assert(
    ui_controls.find(p, "history/1") ~= nil,
    "opening inspection history shows the recorded analyzer reading"
)
assert(
    ui_controls.find(p, "history/1/matter") ~= nil,
    "history entry renders the analyzer matter breakdown"
)
assert(
    not has_inspect_toast(t.ui_tree(p)),
    "opening history does not create an inspect/<seq> HUD toast"
)
ui_controls.press(p, "inspection-history-close")

-- The finished floor is a visible component over the plating. Step off it
-- so both its exact component target and its center pixel are unobstructed.
walk(p, "east")
local _ = t.messages(p)
t.click_component(p, 1, 2, assert(t.component_instance(1, 2, "floor_tiles")))
t.run_ticks(2)
assert(#t.messages(p) == 0, "analyzing floor component sends no chat spam")
local deck = read_modal(p)
assert(
    ui_controls.label_reference(deck.target_name, "pack") == "lunatic/tfs:ui.analyzer.target.air",
    "the floor component reads the room air"
)
approx(
    ui_controls.number(deck.pressure_kpa),
    assert(t.room_pressure(1, 2)),
    0.01,
    "the deck reports the pressure over the clicked floor"
)
assert(
    read_inspection(p).title == "lunatic/tfs:ui.analyzer.target.air",
    "floor component records air inspection"
)

t.click_tile(p, 1, 2)
t.run_ticks(2)
assert(#t.messages(p) == 0, "analyzing floor center sends no chat spam")
assert(
    ui_controls.label_reference(read_modal(p).target_name, "pack")
        == "lunatic/tfs:ui.analyzer.target.air",
    "the floor center reads the room air"
)
assert(
    read_inspection(p).title == "lunatic/tfs:ui.analyzer.target.air",
    "floor center records air inspection"
)

t.click_component(p, 3, 2, assert(t.component_instance(3, 2, "glass_floor")))
t.run_ticks(2)
assert(#t.messages(p) == 0, "analyzing glass floor sends no chat spam")
local glass = read_modal(p)
assert(
    ui_controls.label_reference(glass.target_name, "pack") == "lunatic/tfs:ui.analyzer.target.air",
    "a floor window reads the room air"
)
approx(
    ui_controls.number(glass.pressure_kpa),
    assert(t.room_pressure(3, 2)),
    0.01,
    "the pressure is from the air over the glass"
)
assert(
    read_inspection(p).title == "lunatic/tfs:ui.analyzer.target.air",
    "glass floor records air inspection"
)

local before_wall = #t.ledger_rows("ActionRowRefused")
t.click_component(p, 2, 3, assert(t.component_instance(2, 3, "wall")))
t.run_ticks(2)
local refusals = t.ledger_rows("ActionRowRefused")
assert(#refusals == before_wall + 1, "the wall click reaches the analyzer's action gate")
local refusal = refusals[before_wall + 1]
assert(refusal.action == "analyze" and refusal.fact == "target", "the analyzer rejects the wall target")
assert(#t.messages(p) == 0, "the rejected wall produces no analyzer message")
assert(#t.received(p, "ExamineDocument") == 0, "the rejected wall records no inspection")
walk(p, "west")

-- ---- the runs ----
--
-- A click on the exact pixels of one run reads THAT run and no other
-- (the pipe wrench's own pixel hit-test, carried to the handler as the
-- subfloor target). Two layers are laid on this tile so the precision
-- is proved against a real ambiguity: each answers alone, by name.
local _ = t.messages(p)
t.click_conduit(p, 2, 1, assert(t.conduit_instance(2, 1, "pipe", "l3", 0)))
t.run_ticks(2)
assert(#t.messages(p) == 0, "analyzing layer 3 pipe sends no chat spam")
local pipe = read_modal(p)
assert(
    ui_controls.label_reference(pipe.target_name, "pack")
        == "lunatic/tfs:ui.analyzer.target.pipe_layer",
    "the run touched, by locale label"
)
assert(
    ui_controls.label_argument(pipe.target_name, "layer", "plain") == "3",
    "layer 3 argument carried in label"
)
assert(pipe.target_layer == "3", "layer 3 metadata carried")
assert(pipe.target_kind == "pipe", "pipe reports pipe target_kind")
assert(pipe.target_sprite == "pipe", "pipe sprite")
assert(pipe.empty == false, "canister-fed pipe is not empty")
approx(
    ui_controls.number(pipe.pressure_kpa),
    assert(conduit_matter.pressure(2, 1, nil, 0)),
    0.01,
    "and the number an engineer would read off a meter there"
)
-- Two lengths of tg's UNARY_PIPE_VOLUME * 2, which is 70 L each.
local pipe_matter = ui_controls.record(pipe.matter)
assert(pipe_matter.volume_l == 140, "two lengths of pipe, and not the room")
assert(state_for(pipe_matter, "gas") ~= nil, "pipe carries a gas state")

local pipe_receipt = read_inspection(p)
assert(
    pipe_receipt.title == "lunatic/tfs:ui.analyzer.target.pipe_l3",
    "inspection receipt names layer 3 pipe"
)
assert(pipe_receipt.sprite == "pipe", "inspection receipt pipe sprite")
assert(
    ui_controls.record(pipe_receipt.matter).volume_l == 140,
    "inspection receipt records two lengths of pipe"
)

-- The other layer, touched instead: its own body of gas -- one lone
-- length holding boot air, 70 L, not the canister-fed run beside it.
local _ = t.messages(p)
t.click_conduit(p, 2, 1, assert(t.conduit_instance(2, 1, "pipe", "l1", 0)))
t.run_ticks(2)
assert(#t.messages(p) == 0, "analyzing layer 1 pipe sends no chat spam")
local other = read_modal(p)
assert(
    ui_controls.label_reference(other.target_name, "pack")
        == "lunatic/tfs:ui.analyzer.target.pipe_layer",
    "the other run, by locale label"
)
assert(
    ui_controls.label_argument(other.target_name, "layer", "plain") == "1",
    "layer 1 argument carried in label"
)
assert(other.target_layer == "1", "layer 1 metadata carried")
assert(other.target_sprite == "pipe", "layer 1 pipe sprite")
assert(ui_controls.record(other.matter).volume_l == 70, "one length, not the run beside it")

local other_receipt = read_inspection(p)
assert(
    other_receipt.title == "lunatic/tfs:ui.analyzer.target.pipe_l1",
    "inspection receipt names layer 1 pipe"
)
assert(ui_controls.record(other_receipt.matter).volume_l == 70, "inspection receipt records 70 L")

-- A click that touches NO run -- bare deck between the pipes -- falls
-- through to the turf, pipes or no pipes under it.
local _ = t.messages(p)
t.click_turf(p, 2, 1)
t.run_ticks(2)
assert(#t.messages(p) == 0, "analyzing wet deck sends no chat spam")
local ground = read_modal(p)
assert(
    ui_controls.label_reference(ground.target_name, "pack") == "lunatic/tfs:ui.analyzer.target.air",
    "a miss means the air"
)
assert(ground.target_sprite == "analyzer", "air uses analyzer sprite")

-- ---- and what is lying on it ----
--
-- One reading answers for all states, so the click that reads the air
-- over a tile reads the naphtha puddle standing on it too, with its
-- declared substance color swatch.
local ground_matter = ui_controls.record(ground.matter)
assert(
    ground_matter.volume_l == atmos_cell.CELL_VOLUME_M3 * 1000,
    "wet deck reads the tile volume, not a pipe"
)
assert(state_for(ground_matter, "gas") ~= nil, "wet deck still carries gas")
local liquid = assert(state_for(ground_matter, "liquid"), "wet deck carries a liquid state")
local naphtha = assert(row_for(liquid, "naphtha"), "naphtha row present")
assert(naphtha.name == "naphtha", "naphtha display name")
assert(naphtha.color == "#9B5A24", "naphtha color swatch")
local liters = assert(t.room_liquid(2, 1)).naphtha
approx(ui_controls.number(liquid.measure), liters, 0.01, "a liter of naphtha on the deck")
approx(
    ui_controls.number(naphtha.measure),
    liters,
    0.01,
    "and it is the whole of what is standing there"
)

local ground_receipt = read_inspection(p)
assert(
    ground_receipt.title == "lunatic/tfs:ui.analyzer.target.air",
    "wet deck receipt names air"
)
local ground_rec_liquid = assert(
    state_for(ui_controls.record(ground_receipt.matter), "liquid"),
    "wet deck inspection receipt includes liquid state"
)
local rec_naphtha = assert(row_for(ground_rec_liquid, "naphtha"), "receipt includes naphtha row")
assert(rec_naphtha.color == "#9B5A24", "receipt preserves naphtha color swatch")

-- ---- the bottle ----
--
-- tg reads the ATOM you pointed at when it has air of its own
-- (`return_analyzable_air`), and a canister does.
local _ = t.messages(p)
t.click(p, 1, 1, assert(t.target_at(p, 1, 1, "canister")))
t.run_ticks(2)
assert(#t.messages(p) == 0, "analyzing canister sends no chat spam")
local can = read_modal(p)
assert(can.target_name == "canister", "the bottle answers for itself")
assert(can.target_kind == "canister", "canister reports canister target_kind")
assert(can.target_sprite == "canister", "canister sprite")
assert(can.empty == false, "canister is pressurized")
approx(
    ui_controls.number(can.pressure_kpa),
    assert(vessel.canister_pressure(1, 1)),
    0.05,
    "at the pressure its own gauge lamps are a coarse picture of"
)
-- tg's canister is 2000 L.
local can_matter = ui_controls.record(can.matter)
assert(can_matter.volume_l == 2000, "and it is a two thousand liter bottle")
assert(can_matter.sealed == true, "canister reports sealed shell")
local can_gas = assert(state_for(can_matter, "gas"), "canister carries gas state")
assert(assert(row_for(can_gas, "n2")).color == "#808080", "canister nitrogen swatch")
assert(assert(row_for(can_gas, "o2")).color == "#808080", "canister oxygen swatch")

local can_receipt = read_inspection(p)
assert(can_receipt.title == "canister", "inspection receipt names canister")
assert(can_receipt.sprite == "canister", "inspection receipt canister sprite")
local can_rec_matter = ui_controls.record(can_receipt.matter)
assert(can_rec_matter.volume_l == 2000, "inspection receipt canister volume")
assert(can_rec_matter.sealed == true, "inspection receipt canister seal")

-- ---- an empty run ----
--
-- What you build, you fill yourself: a length wrenched down this shift
-- is not commissioned, so it holds nothing at all. Volume still reports
-- while `empty` is true and no state blocks are emitted.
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
t.click_conduit(p, 5, 2, assert(t.conduit_instance(5, 2, "pipe", "l3", 0)))
t.run_ticks(2)
assert(#t.messages(p) == 0, "analyzing empty pipe sends no chat spam")
local fresh = read_modal(p)
assert(
    ui_controls.label_reference(fresh.target_name, "pack")
        == "lunatic/tfs:ui.analyzer.target.pipe_layer",
    "it is a pipe, named by layer"
)
assert(
    ui_controls.label_argument(fresh.target_name, "layer", "plain") == "3",
    "empty pipe carries layer 3 argument"
)
assert(fresh.target_sprite == "pipe", "empty pipe sprite")
assert(fresh.empty == true, "and nobody has filled it")
assert(ui_controls.number(fresh.pressure_kpa) == 0, "empty pipe has zero pressure")
local fresh_matter = ui_controls.record(fresh.matter)
assert(fresh_matter.volume_l == 70, "one length, and the volume still reports")
assert(fresh_matter.headspace_l == 70, "all volume is headspace when empty")
assert(fresh_matter.states == nil, "empty pipe emits no phase blocks")

local fresh_receipt = read_inspection(p)
assert(
    fresh_receipt.title == "lunatic/tfs:ui.analyzer.target.pipe_l3",
    "empty pipe receipt names layer 3 pipe"
)
local fresh_rec_matter = ui_controls.record(fresh_receipt.matter)
assert(fresh_rec_matter.volume_l == 70, "empty pipe receipt carries volume")
assert(
    fresh_rec_matter.states == nil or #ui_controls.rows(fresh_rec_matter.states) == 0,
    "empty pipe receipt has no phase blocks"
)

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
assert(#t.received(p, "ExamineDocument") == 0, "the rejected rock records no inspection")

-- ---- and it is an instrument, not a tool ----
--
-- Everything above is a query. The analyzer moved no gas, so the run it
-- read is at the pressure it was, and the ledger has nothing to say
-- about any of it.
assert(conduit_matter.pressure(5, 2, nil, 0) == 0.0, "reading an empty pipe leaves it empty")
assert(not t.ledger_has("ConduitPainted"), "an analyzer paints nothing")
assert(not t.ledger_has("ScriptError"), "and asked the engine nothing it refused")
