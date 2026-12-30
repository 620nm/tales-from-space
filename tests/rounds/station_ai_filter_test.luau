local ui_controls = require("@helpers/ui_controls")

local CHANNEL = "station_ai"
local FILTER_COUNT = "lunatic/tfs:ui.station_ai.reading.pipe.filter_count"
local FILTER_NAMES = "lunatic/tfs:ui.station_ai.reading.pipe.filter_names"
local SERVICE = "lunatic/tfs:ui.station_ai.reading.pipe.service"
local FILTER_ADD = "lunatic/tfs:ui.station_ai.operation.pipe.filter.add"
local FILTER_REMOVE = "lunatic/tfs:ui.station_ai.operation.pipe.filter.remove"
local SERVICE_SET = "lunatic/tfs:ui.station_ai.operation.pipe.service.set"
local SERVICE_ONE = "lunatic/tfs:ui.station_ai.value.service.1"
local SERVICE_FIVE = "lunatic/tfs:ui.station_ai.value.service.5"
local SERVICE_NINE = "lunatic/tfs:ui.station_ai.value.service.9"
local SERVICE_PREFIX = "pipe.service."
local FILTER_PREFIX = "pipe.filter."
local FILTER_ADD_PREFIX = "pipe.filter.add."

local MAP = [==[(
    name: "station AI scrubber choices",
    environment: (gravity_m_s2: Exact(9.80665)),
    legend: {
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
        'G': (composition: (components: [(component: "station_base"), (component: "floor_tiles")]), fixture: Some(Generator)),
        'o': (composition: (components: [(component: "station_base"), (component: "floor_tiles")]), fixture: Some(Outlet)),
    },
    levels: [
        (
            rows: [
                "#########",
                "#.......#",
                "#G.o....#",
                "#.......#",
                "#########",
            ],
            items: [(6, 2, "id_engineering")],
            structures: [
                (6, 2, "player_spawn", { "fallback": true }),
                (2, 2, "player_spawn", { "jobs": "ai" }),
                (5, 1, "air_alarm", { "lock_access": "station.engineering", "device_link_1": "network_card", "mount": "north" }),
                (6, 1, "air_scrubber", "off", { "whole_air": false, "rate_lps": 200.0, "floor_kpa": 0.0 }),
                (2, 2, "apn", { "device_link_1": "network_card" }),
            ],
            machines: [(2, 1, "network_router", { "device_link_1": "network_card" })],
            links: [(2, 1, 2, 2), (2, 2, 6, 1), (2, 2, 5, 1)],
            conduits: [
                (x: 1, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 2, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 2, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 3, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 4, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 5, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 5, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 6, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            ],
        ),
    ],
    roof: [
        ".........",
        ".........",
        ".........",
        ".........",
        ".........",
    ],
)]==]

t.world(MAP, 0, "space_station")
local ai = t.join("ai")
local crew = t.join("assistant")
assert(assert(t.body(ai)).plan == "station_ai", "the AI role seats the station console")
local core_x, core_y = t.pos(ai)
assert(core_x == 2 and core_y == 2, "the same APN hosts the AI and serves the scrubber")
assert(assert(t.body(crew)).plan == "human", "ordinary crew keeps its own body")
t.run_seconds(3)
assert(t.ui(ai, CHANNEL) ~= nil, "the station AI opens its private panel")
assert(t.ui(crew, CHANNEL) == nil, "ordinary crew has no station AI controls")

local function panel_data(player: number): ui_controls.Record
    local panel = ui_controls.record(assert(t.ui(player, CHANNEL), "the authorized panel is open"))
    return ui_controls.record(panel.data)
end

local function focus(player: number): ui_controls.Record
    return ui_controls.record(assert(panel_data(player).focus, "the selected device has live details"))
end

local function device_at(player: number, x: number, y: number): ui_controls.Record?
    for _, device in ui_controls.rows(panel_data(player).devices) do
        if device.x == x and device.y == y then
            return device
        end
    end
    return nil
end

local function reading(selected: ui_controls.Record, key: string): ui_controls.Record?
    for _, row in ui_controls.rows(selected.details) do
        if ui_controls.label_reference(row, "pack") == key then
            return row
        end
    end
    return nil
end

local function operation(selected: ui_controls.Record, id: string): ui_controls.Record?
    for _, row in ui_controls.rows(selected.actions) do
        if row.id == id then
            return row
        end
    end
    return nil
end

local function operation_order(selected: ui_controls.Record, expected_services: string): { string }
    local service_ids: { string } = {}
    local filter_ids: { string } = {}
    local choices_started = false
    local filters_started = false
    for _, row in ui_controls.rows(selected.actions) do
        local id = ui_controls.text(row.id)
        if string.sub(id, 1, #SERVICE_PREFIX) == SERVICE_PREFIX then
            assert(not filters_started, "service choices precede filter choices")
            choices_started = true
            service_ids[#service_ids + 1] = id
        elseif string.sub(id, 1, #FILTER_PREFIX) == FILTER_PREFIX then
            choices_started = true
            filters_started = true
            filter_ids[#filter_ids + 1] = id
        else
            assert(not choices_started, "non-choice controls precede choices")
        end
    end
    local service_values: { string } = {}
    for _, id in service_ids do
        service_values[#service_values + 1] = string.sub(id, #SERVICE_PREFIX + 1)
    end
    assert(table.concat(service_values, ",") == expected_services, "unselected service factors keep declared order")
    return filter_ids
end

local function assert_summary(player: number, count: string, names: string, stage: string): ui_controls.Record
    local selected = focus(player)
    local filter_count = assert(reading(selected, FILTER_COUNT), stage .. " discloses the current filter count")
    local filter_names = assert(reading(selected, FILTER_NAMES), stage .. " discloses active filter names")
    assert(
        ui_controls.label_argument(filter_count, "value", "plain") == count
            and ui_controls.label_argument(filter_names, "value", "plain") == names,
        stage .. " reads back exactly the selected filters"
    )
    return selected
end

local function filter_count(selected: ui_controls.Record): number
    local count = assert(reading(selected, FILTER_COUNT), "the selected device discloses a filter count")
    return assert(tonumber(assert(ui_controls.label_argument(count, "value", "plain"))), "filter count is numeric")
end

t.ui_press(ai, "ai/tab/network")
t.run_ticks(2)
local scrubber = assert(device_at(ai, 6, 1), "the same-network scrubber appears in the AI directory")
assert(scrubber.alert == false, "the scrubber is powered on the AI's network")
local scrubber_mac = ui_controls.text(scrubber.mac)
t.ui_press(ai, "ai/device/" .. scrubber_mac)
t.run_ticks(2)

local selected = assert_summary(ai, "1", "carbon dioxide", "initial scrubber")
assert(ui_controls.text(selected.mac) == scrubber_mac, "focus remains on the networked scrubber")
assert(
    selected.alert == false
        and ui_controls.label_reference(selected.status, "pack") == "lunatic/tfs:ui.station_ai.atmos.stopped"
        and operation(selected, "atmos.on") ~= nil,
    "a scrubber standing off reports stopped, not merely a live sensor"
)

local initial_filter_ids = operation_order(selected, "5,9")
assert(#initial_filter_ids == 21, "all declared filters have one current add or remove operation")
assert(
    initial_filter_ids[3] == "pipe.filter.remove.co2"
        and initial_filter_ids[4] == "pipe.filter.add.helium"
        and initial_filter_ids[5] == "pipe.filter.add.plasma",
    "selected and unselected options keep their order in the scrubber roster"
)
local remove_co2 = assert(operation(selected, "pipe.filter.remove.co2"), "the default carbon dioxide choice can be removed")
assert(ui_controls.label_reference(remove_co2.label, "pack") == FILTER_REMOVE, "remove uses the keyed filter label")
assert(ui_controls.label_argument(remove_co2.label, "value", "plain") == "carbon dioxide", "remove names the native option")
local add_plasma = assert(operation(selected, "pipe.filter.add.plasma"), "plasma can be added explicitly")
assert(ui_controls.label_reference(add_plasma.label, "pack") == FILTER_ADD, "add uses the keyed filter label")
assert(ui_controls.label_argument(add_plasma.label, "value", "plain") == "plasma", "add names the native option")
local service = assert(reading(selected, SERVICE), "the current service area is disclosed")
assert(
    ui_controls.label_argument(service, "value", "ref", "pack") == SERVICE_ONE,
    "the current service value references its declared value label"
)
local set_five = assert(operation(selected, "pipe.service.5"), "an unselected service area is offered")
assert(ui_controls.label_reference(set_five.label, "pack") == SERVICE_SET, "service uses the keyed set label")
assert(
    ui_controls.label_argument(set_five.label, "value", "ref", "pack") == SERVICE_FIVE,
    "service operation names its value with a reference"
)

local toggles_before = #t.ledger_rows("machine_toggled")
local refused_before = #t.ledger_rows("script_effect_refused")
t.ui_press(ai, "ai/do/pipe.filter.add.plasma")
t.run_seconds(1)
selected = assert_summary(ai, "2", "carbon dioxide, plasma", "adding plasma")
assert(operation(selected, "pipe.filter.add.plasma") == nil, "the selected plasma no longer offers add")
local remove_plasma = assert(operation(selected, "pipe.filter.remove.plasma"), "the selected plasma offers inverse remove")
assert(ui_controls.label_reference(remove_plasma.label, "pack") == FILTER_REMOVE, "inverse plasma control uses remove")

t.ui_press(ai, "ai/do/pipe.service.5")
t.run_seconds(1)
selected = assert_summary(ai, "2", "carbon dioxide, plasma", "service area five")
service = assert(reading(selected, SERVICE), "the service area refreshes")
assert(
    ui_controls.label_argument(service, "value", "ref", "pack") == SERVICE_FIVE,
    "the live service reading names area five"
)
assert(operation(selected, "pipe.service.5") == nil, "the selected service area is omitted")
local service_one = assert(operation(selected, "pipe.service.1"), "service area one becomes available")
local service_nine = assert(operation(selected, "pipe.service.9"), "service area nine stays available")
assert(ui_controls.label_reference(service_one.label, "pack") == SERVICE_SET, "service one uses the set label")
assert(ui_controls.label_reference(service_nine.label, "pack") == SERVICE_SET, "service nine uses the set label")
assert(ui_controls.label_argument(service_one.label, "value", "ref", "pack") == SERVICE_ONE, "service one has its value reference")
assert(ui_controls.label_argument(service_nine.label, "value", "ref", "pack") == SERVICE_NINE, "service nine has its value reference")
operation_order(selected, "1,9")

t.ui_press(ai, "ai/do/pipe.filter.remove.co2")
t.run_seconds(1)
selected = assert_summary(ai, "1", "plasma", "removing carbon dioxide")
assert(operation(selected, "pipe.filter.remove.co2") == nil, "removed carbon dioxide no longer offers remove")
local add_co2 = assert(operation(selected, "pipe.filter.add.co2"), "removed carbon dioxide offers inverse add")
assert(ui_controls.label_reference(add_co2.label, "pack") == FILTER_ADD, "inverse carbon dioxide control uses add")
assert(ui_controls.label_argument(add_co2.label, "value", "plain") == "carbon dioxide", "inverse add names the native option")

local changes = t.ledger_rows("machine_toggled")
assert(#changes == toggles_before + 2, "each change writes a single filter on the device")
local added = changes[toggles_before + 1]
local removed = changes[toggles_before + 2]
assert(added.field == "filter" and added.option == "plasma" and added.on == true, "plasma added on the scrubber")
assert(removed.field == "filter" and removed.option == "co2" and removed.on == false, "carbon dioxide removed")
local setpoints = t.ledger_rows("machine_setpoint")
local area = assert(setpoints[#setpoints], "a service change reaches the device")
assert(area.field == "service" and area.value == 5, "the scrubber received a five-tile area")

t.ui_press(ai, "ai/do/pipe.filter.remove.plasma")
t.run_seconds(1)
selected = focus(ai)
assert(filter_count(selected) == 0 and reading(selected, FILTER_NAMES) == nil, "an empty filter clears the names")
assert(operation(selected, "pipe.filter.add.plasma") ~= nil, "an empty filter can be refilled")
-- The linked scrubber takes crew settings at its air alarm.
t.click(crew, 6, 2, assert(t.target_at(crew, 6, 2, "id_engineering")))
t.run_ticks(2)
assert(t.hands(crew).held == "id_engineering", "the crew member holds an engineering ID")
local alarm = assert(t.target_at(crew, 5, 1, "air_alarm"))
t.use_item(crew, alarm, "secondary")
t.run_ticks(3)
t.click(crew, 5, 1, alarm)
t.run_ticks(2)
t.run_ticks(t.tick_hz() - t.now() % t.tick_hz() + 1)
ui_controls.toggle(crew, scrubber_mac .. "/filter", "plasma")
t.run_ticks(3)
local already_fitted = #t.ledger_rows("machine_toggled")
assert(already_fitted == toggles_before + 4, "one local addition follows three successful AI toggles")
assert(operation(focus(ai), "pipe.filter.add.plasma") ~= nil, "the previous add offer is still visible")
t.ui_press(ai, "ai/do/pipe.filter.add.plasma")
t.run_ticks(2)
selected = assert_summary(ai, "1", "plasma", "a stale add preserves the crew's change")
assert(ui_controls.label_reference(panel_data(ai).note, "pack") == "lunatic/tfs:ui.ai.refused", "replayed add refused")
assert(#t.ledger_rows("machine_toggled") == already_fitted, "no second toggle reaches the machine")

local active_count = filter_count(selected)
while active_count < 16 do
    selected = focus(ai)
    local filter_ids = operation_order(selected, "1,9")
    local next_add: string? = nil
    for _, id in filter_ids do
        if string.sub(id, 1, #FILTER_ADD_PREFIX) == FILTER_ADD_PREFIX then
            if next_add == nil then
                next_add = id
            end
        end
    end
    local choice = assert(next_add, "an unselected filter remains below the cap")
    t.ui_press(ai, "ai/do/" .. choice)
    t.run_seconds(1)
    local updated_count = filter_count(focus(ai))
    assert(updated_count == active_count + 1, "each desired add changes the live filter count once")
    active_count = updated_count
end

selected = focus(ai)
local capped_filters = operation_order(selected, "1,9")
assert(#capped_filters == 16, "the cap leaves one remove action for every selected filter")
for _, id in capped_filters do
    assert(string.sub(id, 1, #"pipe.filter.remove.") == "pipe.filter.remove.", "at the cap, filter choices remove only")
end
assert(operation(selected, "pipe.filter.add.ethanol") == nil, "the last unselected filter is withheld at the cap")
local remove_plasma_at_cap = assert(operation(selected, "pipe.filter.remove.plasma"), "a selected filter remains removable at the cap")
assert(ui_controls.label_reference(remove_plasma_at_cap.label, "pack") == FILTER_REMOVE, "cap removal keeps the remove label")
t.ui_press(ai, "ai/do/pipe.filter.remove.plasma")
t.run_seconds(1)
selected = focus(ai)
assert(filter_count(selected) == 15, "removing at the cap frees one filter slot")
assert(operation(selected, "pipe.filter.add.ethanol") ~= nil, "the unselected filter returns when a slot opens")
assert(operation(selected, "pipe.filter.add.plasma") ~= nil, "the removed filter becomes addable below the cap")
t.ui_press(ai, "ai/do/pipe.filter.add.plasma")
t.run_seconds(1)
selected = focus(ai)
assert(filter_count(selected) == 16, "adding the selected filter again restores the cap")
assert(operation(selected, "pipe.filter.add.plasma") == nil, "the restored cap withholds additions again")
assert(#t.script_errors() == 0, "filter and service choices raise no script errors")
assert(#t.ledger_rows("script_effect_refused") == refused_before, "valid capped remove and add emit no refused script effects")
