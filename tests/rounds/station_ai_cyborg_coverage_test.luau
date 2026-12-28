local ui_controls = require("@helpers/ui_controls")

local CHANNEL = "station_ai"

local function station_data(player: number): ui_controls.Record
    local state = ui_controls.record(assert(t.ui(player, CHANNEL), "station AI panel is open"))
    return ui_controls.record(state.data)
end

local function body_stays_at(x: number, y: number, id: number): boolean
    for _, body in t.bodies_at(x, y) do
        if body.id == id then
            return true
        end
    end
    return false
end

local function body_id_at(x: number, y: number): number?
    for _, body in t.bodies_at(x, y) do
        return body.id
    end
    return nil
end

local function online_device_at(player: number, x: number, y: number): boolean
    for _, device in ui_controls.rows(station_data(player).devices) do
        if ui_controls.number(device.x) == x and ui_controls.number(device.y) == y then
            return device.alert == false
        end
    end
    return false
end

t.world_file("station_ai_cyborg_coverage.ron", 0, "space_station")
local ai = t.join("ai")
t.run_seconds(3)
t.ui_press(ai, "ai/tab/network")
t.run_ticks(2)

local core_id = t.body_id(ai)
assert(body_stays_at(3, 1, core_id), "the AI core starts at the operator access point")
assert(station_data(ai).online == true, "the operator access point has its online network")
assert(online_device_at(ai, 4, 1), "the paired relay is online in the operator network")
assert(online_device_at(ai, 16, 1), "the distant access point is online in the operator network")

t.ui_press(ai, "ai/tab/alerts")
t.run_ticks(2)
local shells = ui_controls.rows(station_data(ai).shells)
local shell = assert(shells[1], "the commissioned shell is available")
local shell_id = ui_controls.text(shell.id)
local shell_body_id = assert(body_id_at(4, 1), "the commissioned shell has a body at its paired relay")
t.ui_press(ai, "ai/patrol/" .. shell_id)
t.run_ticks(2)

assert(t.remote(ai) ~= nil, "the AI has remote control after deployment")
t.ui_press(ai, "ai/tab/network")
t.run_ticks(2)
assert(body_stays_at(4, 1, shell_body_id), "the shell starts at its paired relay")

for _ = 1, 15 do
    t.remote_move(ai, "east")
    t.run_seconds(0.5)
end

assert(body_stays_at(19, 1, shell_body_id), "the shell moves beyond the operator and paired relay radii")
assert(t.remote(ai) ~= nil, "the same-tree access point keeps remote control active")
assert(body_stays_at(3, 1, core_id), "handoff leaves the operator core at its original access point")
assert(station_data(ai).online == true, "the original operator network remains online during handoff")
assert(online_device_at(ai, 16, 1), "the same-tree handoff access point remains online")

for _ = 1, 7 do
    t.remote_move(ai, "east")
    t.run_seconds(0.5)
end

assert(body_stays_at(26, 1, shell_body_id), "the same-tree range includes its last tile")
assert(t.remote(ai) ~= nil, "control continues at the edge of the last compatible access point")
local foreign = assert(t.structure_at(27, 2), "the neighboring tree has a hub beside the shell")
assert(foreign.sprite == "area_power_network", "the foreign hub has a live link lamp")
assert(not online_device_at(ai, 27, 2), "the neighboring tree is outside the core's directory")
t.remote_move(ai, "east")
t.run_seconds(0.5)
assert(body_stays_at(27, 1, shell_body_id), "the shell has left the last compatible access point")
assert(t.remote(ai) == nil, "foreign network coverage cannot keep the shell under AI control")
assert(t.body_id(ai) == core_id, "lost same-tree coverage returns the player to the operator core")
assert(body_stays_at(3, 1, core_id), "the operator core stays at its original access point")
t.run_seconds(1)
local disconnected = station_data(ai)
assert(disconnected.pilot == nil, "the console clears the lost pilot")
assert(#ui_controls.rows(disconnected.shells) == 0, "the console cannot offer a shell outside its tree's coverage")
