local ui_controls = require("@helpers/ui_controls")

local CHANNEL = "station_ai"
local OLD_FAULTS = 8
local NEW_LIGHT_X = 5
local NEW_LIGHT_Y = 1
local BROKEN_LIGHT = "lunatic/tfs:ui.station_ai.light.socket.broken"
local EMPTY_LIGHT = "lunatic/tfs:ui.station_ai.light.socket.empty"
local FIT_TUBE = "lunatic/tfs:ui.station_ai.repair.fit_tube"
local REPLACE_TUBE = "lunatic/tfs:ui.station_ai.repair.replace_tube"

-- A separate powered network leaves one working fixture for the crew to break.
local MAP = [==[(
    name: "station AI late fault pagination",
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
                "####################",
                "#..................#",
                "#G.o...o...o...o...#",
                "#..................#",
                "####################",
            ],
            structures: [
                (3, 1, "access_point", { "device_link_1": "network_card" }),
                (3, 1, "player_spawn", { "jobs": "ai" }),
                (4, 1, "access_point", { "device_link_1": "network_card" }),
                (5, 1, "light", { "mount": "north" }),
                (6, 1, "light", "empty", { "mount": "north" }),
                (7, 1, "light", "broken", { "mount": "north" }),
                (8, 1, "light", "broken", { "mount": "north" }),
                (9, 1, "light", "broken", { "mount": "north" }),
                (10, 1, "light", "broken", { "mount": "north" }),
                (11, 1, "light", "broken", { "mount": "north" }),
                (12, 1, "light", "broken", { "mount": "north" }),
                (7, 3, "light", "broken", { "mount": "south" }),
                (15, 1, "access_point", { "device_link_1": "network_card", "mount": "north" }),
                (2, 2, "apn", { "device_link_1": "network_card" }),
                (5, 2, "player_spawn", { "jobs": "assistant" }),
            ],
            machines: [(2, 1, "network_router", { "device_link_1": "network_card" })],
            mobs: [(3, 1, "android_shell"), (4, 1, "android_shell")],
            links: [(2, 1, 3, 1), (2, 1, 4, 1), (2, 1, 2, 2), (2, 1, 15, 1)],
            conduits: [
                (x: 1, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 2, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 2, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 3, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 4, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 3, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 4, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 5, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 7, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 7, y: 3, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 11, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 15, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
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
            ],
        ),
    ],
    roof: [
        "....................",
        "....................",
        "....................",
        "....................",
        "....................",
    ],
)]==]

local function panel_data(player: number): ui_controls.Record
    local panel = ui_controls.record(assert(t.ui(player, CHANNEL), "station AI panel is open"))
    return ui_controls.record(panel.data)
end

t.world(MAP, 0, "space_station")
local ai = t.join("ai")
local crew = t.join("assistant")
t.run_seconds(3)

local initial = panel_data(ai)
assert(initial.online == true and initial.tab == "alerts", "AI opens its live Alerts panel")
assert(initial.faults == OLD_FAULTS, "seven broken fittings and one empty fitting start as faults")
assert(initial.page == 1 and initial.pages == 1, "the startup faults fill one page")
assert(#ui_controls.rows(initial.devices) == OLD_FAULTS, "the Alerts panel shows all eight startup faults")
local working = assert(t.light_at(NEW_LIGHT_X, NEW_LIGHT_Y), "the ninth fixture is present")
assert(working.enabled, "the ninth fixture starts working")

local shell_rows = ui_controls.rows(initial.shells)
assert(#shell_rows == 1, "only a shell paired to a different network box can be deployed")
local shell = assert(shell_rows[1], "the commissioned shell is on the panel")
local preview = ui_controls.record(assert(shell.repair, "the shell previews its nearest empty light"))
assert(
    preview.name == "light fixture"
        and preview.x == 6
        and preview.y == 1
        and preview.z == 0
        and preview.distance == 2
        and ui_controls.label_reference(preview.status, "pack") == EMPTY_LIGHT
        and ui_controls.label_reference(preview.instruction, "pack") == FIT_TUBE,
    "the shell previews fitting a tube in the nearest empty socket"
)
local shell_id = ui_controls.text(shell.id)
t.ui_press(ai, "ai/deploy/" .. shell_id)
t.run_ticks(2)
assert(t.remote(ai) ~= nil, "the AI deploys the shell from Alerts")
local piloting = panel_data(ai)
local pilot = ui_controls.record(assert(piloting.pilot, "the panel names the deployed shell"))
assert(pilot.id == shell_id, "the AI is piloting the commissioned shell")
local pilot_repair = ui_controls.record(assert(pilot.repair, "deployment keeps its repair advisory"))
assert(
    pilot_repair.name == preview.name
        and pilot_repair.x == preview.x
        and pilot_repair.y == preview.y
        and pilot_repair.z == preview.z
        and pilot_repair.distance == preview.distance
        and ui_controls.label_reference(pilot_repair.status, "pack") == EMPTY_LIGHT
        and ui_controls.label_reference(pilot_repair.instruction, "pack") == FIT_TUBE,
    "deployment preserves the previewed empty socket and tube fitting instruction"
)
assert(pilot_repair.hand_action == nil, "an empty active hand cannot apply the tube repair")

t.unequip(crew, "id")
t.run_ticks(2)
assert(t.hands(crew).held == "id_assistant", "the crew member holds an ordinary ID")
local target = assert(t.target_at(crew, NEW_LIGHT_X, NEW_LIGHT_Y, "light"), "the working fixture is in reach")
t.click(crew, NEW_LIGHT_X, NEW_LIGHT_Y, target)
t.run_ticks(2)
assert(assert(t.structure_at(NEW_LIGHT_X, NEW_LIGHT_Y)).state == "broken", "the crew strike breaks the working fixture")
t.run_seconds(2)

local crowded = panel_data(ai)
assert(crowded.pilot ~= nil and t.remote(ai) ~= nil, "the late fault leaves shell control live")
local current_pilot = ui_controls.record(crowded.pilot)
assert(current_pilot.id == shell_id, "the same shell remains under AI control")
local current_repair = ui_controls.record(assert(current_pilot.repair, "the original advisory remains while piloting"))
assert(
    current_repair.x == preview.x
        and current_repair.y == preview.y
        and current_repair.distance == preview.distance
        and ui_controls.label_reference(current_repair.status, "pack") == EMPTY_LIGHT
        and ui_controls.label_reference(current_repair.instruction, "pack") == FIT_TUBE,
    "a newly closer broken light does not retarget the empty-socket advisory"
)
assert(
    crowded.faults == OLD_FAULTS + 1 and crowded.tab == "alerts" and crowded.page == 1 and crowded.pages == 2,
    "the ninth fault raises the Alerts count without changing the current page"
)
local first_page = ui_controls.rows(crowded.devices)
assert(#first_page == 8, "page one remains full after the ninth fault")
local newest = assert(first_page[1], "page one has a first alert")
assert(
    newest.alert == true and newest.x == NEW_LIGHT_X and newest.y == NEW_LIGHT_Y,
    "the newly broken fitting leads the eight older faults"
)

t.ui_press(ai, "ai/next")
t.run_ticks(2)
local second_page = panel_data(ai)
assert(second_page.page == 2 and second_page.pages == 2, "the AI can open Alerts page two")
local older_alerts = ui_controls.rows(second_page.devices)
assert(#older_alerts == 1, "page two retains the one older overflow alert")
local overflow = assert(older_alerts[1], "page two has its older fault")
assert(overflow.alert == true and overflow.x ~= NEW_LIGHT_X, "page two shows an older fault, not the new fixture")
assert(second_page.pilot ~= nil and t.remote(ai) ~= nil, "page navigation keeps the shell controllable")

t.ui_press(ai, "ai/recall")
t.run_ticks(2)
assert(t.remote(ai) == nil, "the AI recalls while Alerts are paginated")
local recalled = panel_data(ai)
local available = ui_controls.rows(recalled.shells)
assert(recalled.pilot == nil and #available == 1 and available[1].id == shell_id, "the same shell is available again")
local repair = ui_controls.record(assert(available[1].repair, "the recalled shell previews remaining local work"))
assert(
    repair.name == "light fixture"
        and repair.x == 5
        and repair.y == 1
        and repair.z == 0
        and repair.distance == 1
        and ui_controls.label_reference(repair.status, "pack") == BROKEN_LIGHT
        and ui_controls.label_reference(repair.instruction, "pack") == REPLACE_TUBE,
    "after recall the new x5 fault is the nearest repair"
)

t.ui_press(ai, "ai/prev")
t.run_ticks(2)
local back = panel_data(ai)
local first_shell = assert(ui_controls.rows(back.shells)[1], "the recalled shell remains available")
local first_repair = ui_controls.record(assert(first_shell.repair, "the shell has work on either alert page"))
assert(
    back.page == 1
        and first_repair.x == repair.x
        and first_repair.y == repair.y
        and ui_controls.label_reference(first_repair.status, "pack") == BROKEN_LIGHT
        and ui_controls.label_reference(first_repair.instruction, "pack") == REPLACE_TUBE,
    "changing alert pages leaves the nearest repair unchanged"
)

t.ui_press(ai, "ai/deploy/" .. shell_id)
t.run_ticks(2)
local redeployed = ui_controls.record(assert(panel_data(ai).pilot))
local pinned = ui_controls.record(assert(redeployed.repair))
assert(pinned.x == NEW_LIGHT_X and pinned.y == NEW_LIGHT_Y, "a new deployment selects the new nearest fault")
local fixture = assert(t.structure_at(NEW_LIGHT_X, NEW_LIGHT_Y))
assert(t.destroy(fixture.entity) == nil, "remove the assigned fixture while the shell is active")
t.run_seconds(2)
local after_loss = panel_data(ai)
local unassigned = ui_controls.record(assert(after_loss.pilot))
assert(t.remote(ai) ~= nil and unassigned.id == shell_id, "loss of the fixture preserves shell control")
assert(after_loss.faults == OLD_FAULTS and after_loss.cleared == nil, "loss is distinct from repair")
assert(unassigned.repair == nil, "the pilot stays unassigned even with other repairs available")

-- Removing the empty socket leaves two broken fittings at equal distance.
local socket = assert(t.structure_at(6, 1))
assert(t.destroy(socket.entity) == nil, "remove the empty socket")
t.run_seconds(2)
t.ui_press(ai, "ai/recall")
t.run_ticks(2)
local tied = panel_data(ai)
local north, south = "", ""
for _, light in ui_controls.rows(tied.devices) do
    if light.x == 7 then
        if light.y == 1 then
            north = ui_controls.text(light.mac)
        elseif light.y == 3 then
            south = ui_controls.text(light.mac)
        end
    end
end
assert(north ~= "" and south ~= "" and north ~= south, "the equally near faults have distinct addresses")
local nearest = ui_controls.record(assert(assert(ui_controls.rows(tied.shells)[1]).repair))
local expected_y = if north < south then 1 else 3
assert(nearest.x == 7 and nearest.y == expected_y and nearest.distance == 3, "the lower address wins a distance tie")
