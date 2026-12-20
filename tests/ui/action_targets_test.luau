local conduit_channels = require("@helpers/conduit_channels")
local wire_tile = require("@helpers/wire_tile")

local ui_controls = require("@helpers/ui_controls")

-- The viewer's action rows describe the same exact targets that clicks use.
t.world(
    [==[(
    name: "action targets",
    legend: { '.': (composition: (components: [(component: "station_base")])), 'f': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])), '#': (composition: (components: [(component: "station_base"), (component: "wall")])) },
    levels: [
        (
            rows: ["########", "#......#", "#......#", "#..f...#", "#......#", "########"],
            items: [(1, 4, "wrench"), (2, 4, "wirecutters"), (3, 4, "toolbox"),
                (4, 4, "laptop"), (5, 4, "floppy_disk"), (6, 4, "beaker.water"), (1, 2, "beaker"),
                (3, 1, "pipe"), (3, 3, "pipe"), (2, 3, "metal")],
            structures: [(2, 2, "player_spawn", { "jobs": "medic" }), (3, 2, "player_spawn", { "jobs": "assistant" }), (2, 1, "airlock_button")],
            conduits: [
                (x: 3, y: 2, conduit: "pipe", channel: "l1", kind: "standard", facing: 15),
                (x: 3, y: 2, conduit: "pipe", channel: "l2", kind: "standard", facing: 15),
                (x: 3, y: 2, conduit: "pipe", channel: "l3", kind: "standard", facing: 15),
                (x: 3, y: 2, conduit: "pipe", channel: "l4", kind: "standard", facing: 15),
                (x: 3, y: 2, conduit: "pipe", channel: "l5", kind: "standard", facing: 15),
                (x: 3, y: 3, conduit: "pipe", channel: "l4", kind: "standard", facing: 15),
                (x: 3, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 3, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 3, y: 2, conduit: "power", channel: "l3", kind: "cable", facing: 15),
            ],
        ),
    ],
    roof: [
        "........",
        "........",
        "........",
        "........",
        "........",
        "........",
    ],

)]==],
    0
)
local actor, patient = t.join("medic"), t.join("assistant")
t.run_ticks(3)

-- Each tool is exposed from the aisle beside the rack.
local tool_x =
    { wrench = 1, wirecutters = 2, toolbox = 3, laptop = 4, floppy_disk = 5, ["beaker.water"] = 6 }
local function walk(dir)
    t.move(actor, dir)
    t.run_ticks(5)
end
local function take(id: string)
    if t.hands(actor).held ~= nil then
        t.drop(actor)
        t.run_ticks(2)
    end
    walk("south")
    local x = t.pos(actor)
    while x < tool_x[id] do
        walk("east")
        x = t.pos(actor)
    end
    while x > tool_x[id] do
        walk("west")
        x = t.pos(actor)
    end
    t.click(actor, x, 4, assert(t.target_at(actor, x, 4, id)))
    t.run_ticks(2)
    while x < 2 do
        walk("east")
        x = t.pos(actor)
    end
    while x > 2 do
        walk("west")
        x = t.pos(actor)
    end
    walk("north")
    t.run_ticks(2)
    assert(t.hands(actor).held == id, "picked up " .. id)
end

local function entity_action(entity: SpecObservedTarget, id: string): SpecActionDescriptor?
    for _, action in ipairs(t.action_hints(actor, { Entity = entity })) do
        if action.id == id then
            return action
        end
    end
    return nil
end

local metal = assert(t.target_at(actor, 2, 3, "metal"))
local loose = assert(t.target_at(actor, 3, 1, "pipe"))
local covered = assert(t.target_at(actor, 3, 3, "pipe"))
take("wrench")
assert(entity_action(loose, "fasten_pipe"), "a wrench can fasten the exact exposed loose pipe")
assert(entity_action(covered, "fasten_pipe") == nil, "finished flooring hides fastening")
assert(
    entity_action(metal, "fasten_pipe") == nil,
    "a wrench is not compatible with arbitrary items"
)
local pipe_instances = {}
for _, view in ipairs(t.actions(actor)) do
    local disclosed = ui_controls.record(view.target).Conduit
    if disclosed then
        local conduit = ui_controls.record(disclosed)
        local pos = ui_controls.record(conduit.tile)
        assert(pos.x ~= 3 or pos.y ~= 3, "covered infrastructure has no action target")
        if pos.x == 3 and pos.y == 2 then
            for _, action in ipairs(view.actions) do
                if action.id == "unfasten_pipe" then
                    pipe_instances[ui_controls.number(conduit.instance)] = true
                end
            end
        end
    end
end
for _, channel in ipairs({ "l1", "l2", "l3", "l4", "l5" }) do
    local instance = assert(t.conduit_instance(3, 2, "pipe", channel))
    assert(pipe_instances[instance], "every visible pipe has its own wrench action: " .. channel)
end

take("wirecutters")
local kinds = { "power", "pipe" }
for _, kind in ipairs(kinds) do
    local offered = false
    for _, action in
        ipairs(
            t.action_hints(
                actor,
                conduit_channels.target(3, 2, kind, "l2", assert(t.conduit_instance(3, 2, kind, "l2")))
            )
        )
    do
        if action.id == "cut_cable" then
            offered = true
        end
    end
    assert(offered == (kind == "power"), "cutters match cable and never pipe")
end

take("beaker.water")
assert(
    entity_action(assert(t.target_at(actor, 1, 2, "beaker")), "pour"),
    "a vessel can pour into a vessel"
)
assert(entity_action(metal, "pour") == nil, "a vessel does not pour into arbitrary items")
assert(
    entity_action(t.body_target(actor, patient), "pour") == nil,
    "a body's bloodstream is not a pouring target"
)
local at_feet = t.action_hints(actor, { Turf = wire_tile.at(2, 2) })
assert(
    #at_feet > 0 and at_feet[1].id == "drink",
    "the shared vessel's own-tile gesture is drinking"
)

take("toolbox")
local body = t.body_target(actor, patient)
assert(entity_action(body, "strike"), "the toolbox advertises its scripted body strike")
assert(entity_action(metal, "strike") == nil, "the body strike is absent on a loose item")
local health = ui_controls.number(t.health(patient).brute)
t.run_ticks(3)
assert(t.health(patient).brute == health, "projecting the strike never executes damage")
t.click(actor, 3, 2, t.body_target(actor, patient))
t.run_ticks(2)
assert(
    ui_controls.number(t.health(patient).brute) > health,
    "the advertised strike executes through a player click"
)

take("laptop")
local function laptop_gesture_ids(label: string)
    for _, view in ipairs(t.actions(actor)) do
        local ids: { [string]: boolean } = {}
        local gestures: { [string]: string } = {}
        for _, action in ipairs(view.actions) do
            assert(not ids[action.id], "each hover row has a unique ID: " .. action.id)
            ids[action.id] = true
            if ui_controls.label_reference(action.label, "pack") == label then
                gestures[action.gesture] = action.id
            end
        end
        if gestures.self then
            assert(gestures.secondary, "the held laptop exposes both equivalent controls")
            assert(gestures.self ~= gestures.secondary, "shared labels do not share row identity")
            return gestures.self, gestures.secondary
        end
    end
    error("the active laptop has no self-use action for " .. label)
end
local self_id, secondary_id = laptop_gesture_ids("lunatic/tfs:ui.affordance.open_lid")
local network = assert(t.target_at(actor, 2, 1))
assert(entity_action(network, "connect") == nil, "a closed laptop does not offer a connection")
t.use_self(actor)
t.run_ticks(2)
local off_self, off_secondary = laptop_gesture_ids("lunatic/tfs:ui.affordance.power_on")
assert(
    off_self == self_id and off_secondary == secondary_id,
    "lid state does not change gesture IDs"
)
t.use_self(actor)
t.run_ticks(2)
local on_self, on_secondary = laptop_gesture_ids("lunatic/tfs:ui.affordance.view_interface")
assert(
    on_self == self_id and on_secondary == secondary_id,
    "power state does not change gesture IDs"
)
t.use_self(actor)
t.run_ticks(2)
local desktop = ui_controls.record(assert(t.ui(actor), "the laptop screen opens"))
local data = ui_controls.record(
    if desktop.script then ui_controls.record(desktop.script).data else desktop.data
)
assert(data.powered, "the laptop is powered before projecting its network action")
local network_action = entity_action(network, "connect")
t.sounds(actor)
t.click(actor, 2, 1, assert(t.target_at(actor, 2, 1, network)))
t.run_ticks(2)
local typing = false
for _, sound in ipairs(t.sounds(actor)) do
    if string.sub(sound, 1, 16) == "keyboard_clicks_" then
        typing = true
    end
end
assert(
    network_action == nil,
    "a network endpoint without a programming interface offers no connection"
)
assert(not typing, "an unsupported endpoint produces no dummy typing")
assert(entity_action(metal, "connect") == nil, "a connection is absent on a nonnetworked item")
t.drop(actor)
t.run_ticks(2)
local laptop = assert(t.target_at(actor, 2, 2, "laptop"))
assert(entity_action(laptop, "engine.action.take"), "empty hands get the ordinary pickup action")
take("floppy_disk")
local insertion =
    assert(entity_action(laptop, "insert_disk"), "the matching media selects the receiver action")
assert(
    ui_controls.label_reference(insertion.label, "pack") == "lunatic/tfs:ui.affordance.insert_disk",
    "the receiver supplies its catalog label"
)
assert(entity_action(laptop, "insert_id") == nil, "a cartridge is not an ID card")
t.click(actor, 2, 2, assert(t.target_at(actor, 2, 2, laptop)))
t.run_ticks(2)
assert(t.hands(actor).held == nil, "the advertised receiver action inserts the cartridge")
