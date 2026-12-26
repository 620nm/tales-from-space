local ui_controls = require("@helpers/ui_controls")
local laptop = require("@helpers/laptop")
local ui_files = require("@helpers/ui_files")

local CHANNEL = "station_ai"
local LOCAL_CAMERA = "AI tree camera"
local FOREIGN_CAMERA = "Foreign tree camera"
local PRESS_LABEL = "lunatic/tfs:ui.station_ai.operation.button.press"
local PROGRAM = "if event.kind ~= 'button' then return { commands = {} } end "
    .. "local c = {} "
    .. "for _, d in ipairs(devices) do "
    .. "if d.kind == 'door' then "
    .. "if d.door.open then table.insert(c, { mac = d.mac, op = 'bolt', bolted = true, id = 'hold' }) "
    .. "else table.insert(c, { mac = d.mac, op = 'open', id = 'open' }) end end "
    .. "end "
    .. "return { commands = c, accepted = true, status = 'idle' }"

local MAP = [==[(
    name: "station AI network boundary",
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
                "########################",
                "#G.o..o..o..o..o..o....#",
                "#......................#",
                "#......................#",
                "########################",
            ],
            conduits: [
                (x: 1, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 2, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 2, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 3, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 4, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 5, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 6, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 7, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 8, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 9, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 10, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 11, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 12, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 13, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 14, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 15, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 16, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 17, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 18, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 19, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 20, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 21, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 6, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 9, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 13, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 15, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            ],
            structures: [
                (2, 1, "apn"),
                (7, 1, "access_point", { "device_link_1": "network_card" }),
                (7, 1, "player_spawn", { "jobs": "ai" }),
                (11, 2, "player_spawn"),
                (5, 1, "access_point", { "device_link_1": "network_card", "mount": "north" }),
                (11, 1, "access_point", { "device_link_1": "network_card", "mount": "north" }),
                (18, 1, "access_point", { "device_link_1": "network_card", "mount": "north" }),
                (9, 2, "firelock"),
                (15, 2, "firelock"),
                (4, 1, "security_camera", { "mount": "north" }),
                (20, 1, "security_camera", { "mount": "north" }),
                (12, 1, "airlock_button", { "mount": "north" }),
                (13, 2, "airlock.engineering"),
                (6, 2, "windoor", { "dir": "west", "access": "station.engineering" }),
                (21, 1, "airlock_button", { "mount": "north" }),
            ],
            machines: [
                (8, 1, "network_router", { "device_link_1": "network_card" }),
                (16, 1, "network_router", { "device_link_1": "network_card" }),
            ],
            links: [
                (8, 1, 7, 1), (8, 1, 5, 1), (5, 1, 4, 1), (5, 1, 6, 2),
                (8, 1, 11, 1), (11, 1, 12, 1), (11, 1, 13, 2),
                (5, 1, 9, 2, (child: Some((kind: Structure, index: 0, interface: 0)))),
                (7, 1, 9, 2, (child: Some((kind: Structure, index: 0, interface: 1)))),
                (11, 1, 15, 2, (child: Some((kind: Structure, index: 0, interface: 1)))),
                (16, 1, 18, 1), (18, 1, 20, 1), (18, 1, 21, 1),
                (18, 1, 15, 2, (child: Some((kind: Structure, index: 0, interface: 0)))),
            ],
            labels: [
                (4, 1, "AI tree camera"), (20, 1, "Foreign tree camera"),
            ],
            items: [(11, 2, "laptop")],
        ),
    ],
    roof: [
        "........................",
        "........................",
        "........................",
        "........................",
        "........................",
    ],
)]==]

t.world(MAP, 0, "space_station")
local ai = t.join("ai")
assert(assert(t.body(ai)).plan == "station_ai", "the selected AI job admits the station AI body")
local crew = t.join("assistant")
assert(assert(t.body(crew)).plan == "human", "an ordinary crew job keeps its ordinary body")
assert(t.ui(ai, CHANNEL) ~= nil, "the AI role opens its private network panel")
assert(t.ui(crew, CHANNEL) == nil, "an ordinary crew member gets no station AI panel")

t.run_seconds(3)

-- The guest opens a closed leaf or bolts an open one on a button press.
laptop.ready(crew, 11, 2)
local connection = assert(laptop.connect(crew, 11, 1, "access_point"), "the button host is reachable")
assert(connection.contact_locked, "the button host boots locked")
laptop.unlock(crew)
t.run_ticks(2)
ui_files.create(crew, "host", "disl", "opener")
t.run_ticks(2)
local uid = string.format("%d", ui_controls.number(ui_controls.record(laptop.ui(crew).open).uid))
t.run_seconds(0.5)
ui_files.save(crew, PROGRAM)
t.run_ticks(2)
ui_files.program(crew, "controller", uid)
t.run_ticks(2)
laptop.close(crew)
t.drop(crew)
t.ui_press(ai, "ai/tab/cameras")
t.run_ticks(2)

local function panel_data(player: number): ui_controls.Record
    local panel = ui_controls.record(assert(t.ui(player, CHANNEL), "authorized panel is open"))
    return ui_controls.record(panel.data)
end

local function device_named(player: number, name: string): ui_controls.Record?
    for _, device in ui_controls.rows(panel_data(player).devices) do
        if device.name == name then
            return device
        end
    end
    return nil
end

local function device_at(player: number, x: number, y: number): ui_controls.Record?
    for _, device in ui_controls.rows(panel_data(player).devices) do
        if device.x == x and device.y == y then
            return device
        end
    end
    return nil
end

local function has_operation(focus: ui_controls.Record, id: string): boolean
    for _, operation in ui_controls.rows(focus.actions) do
        if operation.id == id then
            return true
        end
    end
    return false
end

assert(
    #ui_controls.rows(panel_data(ai).devices) == 1 and device_named(ai, LOCAL_CAMERA) ~= nil,
    "the cameras tab lists only the same-tree camera"
)
t.ui_press(ai, "ai/tab/network")
t.run_ticks(2)
local local_camera = assert(device_named(ai, LOCAL_CAMERA), "the AI can see a camera on its own tree")
local camera_mac = ui_controls.text(local_camera.mac)
assert(device_named(ai, FOREIGN_CAMERA) == nil, "a second router tree is absent from the AI directory")
assert(
    ui_controls.record(assert(t.structure_at(20, 1))).state == "online",
    "the foreign camera is live on its separate router tree"
)
assert(device_at(ai, 12, 1) ~= nil, "the AI sees the joined button on its own tree")
assert(device_at(ai, 21, 1) == nil, "a button on the foreign tree is absent")
assert(
    assert(t.structure_at(21, 1)).id == "airlock_button",
    "the foreign button exists on the separate router tree"
)
local network_data = panel_data(ai)
assert(network_data.count == 11 and network_data.pages == 2, "the connected laptop and ten fixed nodes span two pages")
t.ui_press(ai, "ai/next")
t.run_ticks(2)
local second = panel_data(ai)
assert(second.page == 2 and device_at(ai, 6, 2) ~= nil, "the last device is the linked windoor")
assert(
    #ui_controls.rows(network_data.devices) + #ui_controls.rows(second.devices) == network_data.count,
    "the network tab lists every device in the AI access point's own tree"
)
assert(device_named(ai, FOREIGN_CAMERA) == nil and device_at(ai, 21, 1) == nil, "the second page excludes the foreign tree")
local function listed(x: number): number
    local count = 0
    for _, rows in { ui_controls.rows(network_data.devices), ui_controls.rows(second.devices) } do
        for _, device in rows do
            if device.x == x and device.y == 2 then
                count += 1
            end
        end
    end
    return count
end
assert(listed(9) == 1, "two reachable cards on the same tree yield one physical firelock")
assert(listed(15) == 1, "only side B of the boundary firelock belongs to the local tree")
t.ui_press(ai, "ai/prev")
t.run_ticks(2)

local firelock = device_at(ai, 15, 2)
local firelock_page_two = false
if firelock == nil then
    t.ui_press(ai, "ai/next")
    t.run_ticks(2)
    firelock = device_at(ai, 15, 2)
    firelock_page_two = true
end
local firelock_mac = ui_controls.text(assert(firelock, "the AI sees the firelock through its local network card").mac)
t.ui_press(ai, "ai/device/" .. firelock_mac)
t.run_ticks(2)
local firelock_focus = ui_controls.record(assert(panel_data(ai).focus, "the firelock has current details"))
assert(has_operation(firelock_focus, "door.close"), "the selected firelock offers its motor operation")
t.ui_press(ai, "ai/do/door.close")
t.run_seconds(2)
assert(not assert(t.door_at(15, 2)).open, "the AI uses the reachable card to close the physical firelock")
t.run_ticks(t.tick_hz() - t.now() % t.tick_hz() + 1)
local shut = ui_controls.record(assert(panel_data(ai).focus, "the selected firelock refreshes after closing"))
assert(has_operation(shut, "door.open"), "the closed leaf offers its open operation after the next refresh")
t.ui_press(ai, "ai/do/door.open")
t.run_seconds(2)
assert(assert(t.door_at(15, 2)).open, "the AI uses the same reachable card to open the firelock")
if firelock_page_two then
    t.ui_press(ai, "ai/prev")
    t.run_ticks(2)
end

t.ui_press(ai, "ai/device/" .. camera_mac)
t.run_ticks(2)
assert(ui_controls.record(panel_data(ai).focus).mac == camera_mac, "the visible camera can be selected")
t.ui_press(ai, "ai/do/watch")
t.run_ticks(2)
assert(panel_data(ai).watching == LOCAL_CAMERA, "watch opens the selected same-tree camera feed")
assert(ui_controls.record(assert(t.structure_at(4, 1))).state == "in_use", "the watched camera enters its live state")

t.ui_press(ai, "ai/stop_watch")
t.run_ticks(2)
assert(panel_data(ai).watching == nil, "the AI can withdraw from a live camera")
assert(ui_controls.record(assert(t.structure_at(4, 1))).state == "online", "withdrawal releases the camera")

t.ui_press(ai, "ai/do/watch")
t.run_ticks(2)
assert(panel_data(ai).watching == LOCAL_CAMERA, "watch has reopened before device loss")
local visible_camera = assert(t.structure_at(4, 1), "the watched camera exists").entity
assert(t.destroy(visible_camera) == nil, "the observed camera is physically removed")
t.run_seconds(2)
assert(device_named(ai, LOCAL_CAMERA) == nil, "a lost device disappears from the selectable directory")
assert(panel_data(ai).watching == nil, "device loss withdraws its live camera feed")
assert(device_named(ai, FOREIGN_CAMERA) == nil, "device loss does not expose the foreign tree")
assert(device_at(ai, 21, 1) == nil, "camera loss still does not expose the foreign button")

local button = assert(device_at(ai, 12, 1), "the connected button remains selectable")
local button_mac = ui_controls.text(button.mac)
t.ui_press(ai, "ai/device/" .. button_mac)
t.run_ticks(2)
local focus = ui_controls.record(assert(panel_data(ai).focus, "the selected button has current details"))
assert(focus.mac == button_mac, "the selected controller button is on the AI tree")
local press: ui_controls.Record? = nil
for _, operation in ui_controls.rows(focus.actions) do
    if operation.id == "button.press" then
        press = operation
    end
end
assert(press ~= nil, "the selected button offers its press operation")
assert(ui_controls.label_reference(assert(press).label, "pack") == PRESS_LABEL, "the press uses its catalog label")
local runs_before = #t.ledger_rows("disl_run")
t.ui_press(ai, "ai/do/button.press")
t.run_seconds(0.8)
assert(assert(t.door_at(13, 2)).open, "the joined guest opens its controlled leaf")
assert(#t.ledger_rows("disl_run") > runs_before, "the AI button request reaches the joined guest")

local door = assert(device_at(ai, 13, 2), "the AI sees the atmos-linked engineering door")
local door_mac = ui_controls.text(door.mac)
t.ui_press(ai, "ai/device/" .. door_mac)
t.run_ticks(2)
local door_focus = ui_controls.record(assert(panel_data(ai).focus, "the selected door has current details"))
assert(door_focus.mac == door_mac, "the AI focus addresses the selected atmos-linked door")
assert(has_operation(door_focus, "door.close"), "the selected open door offers its live close operation")
assert(assert(t.door_at(13, 2)).open, "the joined guest has opened the linked leaf")

-- Cross the next refresh while leaving time before the three-second automatic close.
t.run_ticks(t.tick_hz() - t.now() % t.tick_hz() + 1)
local refreshed = ui_controls.record(assert(panel_data(ai).focus, "the selected door refreshes"))
assert(refreshed.mac == door_mac and has_operation(refreshed, "door.close"), "the same door remains selected")
assert(#t.script_errors() == 0, "door inspection and refresh read only declared properties")

-- Another player bolts the open leaf between the panel refresh and the AI's click.
t.click(crew, 12, 1, assert(t.target_at(crew, 12, 1, "airlock_button")))
t.run_ticks(4)
local held = assert(t.door_at(13, 2))
assert(held.open and held.latches.bolted, "the crew button holds the open leaf")
assert(has_operation(ui_controls.record(panel_data(ai).focus), "door.close"), "the panel still offers close")
local before_close = #t.ledger_rows("door_operation")
t.ui_press(ai, "ai/do/door.close")
t.run_ticks(2)
local rejected = panel_data(ai)
assert(ui_controls.label_reference(rejected.note, "pack") == "lunatic/tfs:ui.ai.refused", "the stale close is refused")
local bolted_open = ui_controls.record(rejected.focus)
assert(
    has_operation(bolted_open, "door.unbolt") and not has_operation(bolted_open, "door.close"),
    "the refreshed panel only offers release for a bolted open leaf"
)
assert(
    #t.ledger_rows("door_operation") == before_close and assert(t.door_at(13, 2)).open,
    "the AI sends no motor order to the bolted leaf"
)
t.ui_press(ai, "ai/do/door.unbolt")
t.run_ticks(2)
local released = assert(t.door_at(13, 2))
assert(not released.latches.bolted, "releasing a bolted open door withdraws the bolt")
assert(released.open and not released.moving, "the leaf remains still until a motor command")
t.ui_press(ai, "ai/refresh")
t.run_ticks(2)
local unbolted_open = ui_controls.record(assert(panel_data(ai).focus, "the released open door refreshes"))
assert(has_operation(unbolted_open, "door.close"), "releasing the bolt restores remote closing")

local commanded_at = t.now()
t.ui_press(ai, "ai/do/door.close")
t.run_ticks(2)
assert(assert(t.door_at(13, 2)).moving, "the AI starts the motor before autoclose")
t.run_seconds(2)
assert(not assert(t.door_at(13, 2)).open, "the AI's remote door operation closes the linked leaf")
local closed_focus = ui_controls.record(assert(panel_data(ai).focus, "the closed door focus refreshes"))
assert(closed_focus.mac == door_mac, "refresh keeps details on the same linked door")
assert(has_operation(closed_focus, "door.open"), "refresh exposes the open action for the closed door")

local changes = t.ledger_rows("door_operation")
local close = changes[#changes]
assert(close.success and not close.forced and close.operation == "close", "the motor closed without forcing the leaf")
local function cause_of(effect: SpecLedgerRow, kind: string): SpecLedgerRow
    for _, entry in t.ledger_rows(kind) do
        if entry.seq == effect.cause then
            return entry
        end
    end
    error("missing " .. kind .. " behind the motor operation")
end
local handler = cause_of(close, "script_provenance")
local order = cause_of(handler, "participant_ui_action")
local input = cause_of(order, "played")
assert(order.channel == CHANNEL and order.action == "operate", "the motor answers a station console command")
assert(input.tick >= commanded_at and input.actor.kind == "player" and input.actor.id == t.body_id(ai),
    "the AI operator initiated the close")


t.ui_press(ai, "ai/do/door.bolt")
t.run_seconds(1)
local bolted = ui_controls.record(assert(panel_data(ai).focus))
assert(assert(t.door_at(13, 2)).latches.bolted, "the core can engage the connected latch")
assert(
    has_operation(bolted, "door.unbolt")
        and not has_operation(bolted, "door.open")
        and not has_operation(bolted, "door.close"),
    "a closed bolt blocks both remote motor operations"
)
t.ui_press(ai, "ai/do/door.unbolt")
t.run_seconds(1)
assert(not assert(t.door_at(13, 2)).latches.bolted, "the core can release the same latch")

-- Crew access still depends on the person's own badge.
t.move(crew, "east")
t.run_ticks(8)
assert(t.pos(crew) == 12, "the assistant stands beside the leaf")
local denials = #t.ledger_rows("door_denied")
t.move(crew, "east")
t.run_ticks(8)
assert(#t.ledger_rows("door_denied") > denials and not assert(t.door_at(13, 2)).open, "the assistant is still denied")
t.ui_press(ai, "ai/do/door.open")
t.run_seconds(1)
assert(assert(t.door_at(13, 2)).open, "an attributed AI order opens the same closed engineering leaf")
local target = assert(t.target_at(crew, 13, 2, "airlock.engineering"))
assert(t.field(target, "lunatic/tfs:station_ai_door_order") == nil, "no console grant remains on the leaf")

-- The leaf takes a close order and only then finds a body in the way.
t.move(crew, "east")
t.run_ticks(8)
assert(t.pos(crew) == 13, "the assistant stands in the open doorway")
t.run_seconds(2.5) -- the console refreshes its list
t.ui_press(ai, "ai/do/door.close")
t.run_seconds(1.2)
assert(assert(t.door_at(13, 2)).open, "the body holds the leaf open")
assert(
    ui_controls.label_reference(panel_data(ai).note, "pack") == "lunatic/tfs:ui.ai.refused",
    "the console reports an order the leaf refused"
)

local host = assert(t.structure_at(11, 1)).entity
assert(t.destroy(host) == nil, "disconnect the branch")
t.run_seconds(2)
assert(panel_data(ai).focus == nil and device_at(ai, 13, 2) == nil, "disconnecting the host withdraws the door")
assert(device_at(ai, 15, 2) == nil, "the firelock's card on the foreign tree cannot keep it authorized")
local window = assert(device_at(ai, 6, 2), "the other branch still serves the restricted windoor")
assert(not assert(t.door_on_face(6, 2, "west")).open, "orders for the first door left the windoor alone")
t.ui_press(ai, "ai/device/" .. ui_controls.text(window.mac))
t.run_ticks(2)
t.ui_press(ai, "ai/do/door.open")
t.run_seconds(1)
assert(assert(t.door_on_face(6, 2, "west")).open, "the AI can operate a linked windoor")
assert(#t.script_errors() == 0, "the connected door path completes cleanly")
