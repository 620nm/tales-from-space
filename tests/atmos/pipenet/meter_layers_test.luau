local conduit_channels = require("@helpers/conduit_channels")

local ui_controls = require("@helpers/ui_controls")

-- Pipe meters bind to one exact piping layer, even where several runs
-- cross the same tile. These are tg's three placement doors together:
-- a loose meter defaults to layer 3, using it on a raw pipe programs it
-- to that pipe's layer, and an RPD programs its generated meter before
-- immediately wrenching it down.
local function said(p: number, line: string): boolean
    for _, message in ipairs(t.messages(p)) do
        if message == line then
            return true
        end
    end
    return false
end

local function lying_at(x: number, y: number, id: string): boolean
    for _, item in ipairs(t.items_at(x, y)) do
        if item == id then
            return true
        end
    end
    return false
end

local function work()
    t.run_seconds(2.5)
end

-- A loose meter begins on PIPING_LAYER_DEFAULT and refuses a crossing
-- that has only layers 2 and 4. Clicking the exact layer-2 pipe changes
-- that one fitting, after which ordinary wrench construction binds it
-- to layer 2 and ignores layer 4 disappearing.
t.world(
    [==[(
    name: "meter layers by hand",
    legend: { '.': (composition: (components: [(component: "station_base")])), '#': (composition: (components: [(component: "station_base"), (component: "wall")])) },
    levels: [
        (
            rows: [
                "#####",
                "#...#",
                "#...#",
                "#####",
            ],
            structures: [(2, 2, "player_spawn")],
            items: [(2, 1, "wrench"), (2, 1, "pipe_meter")],
            conduits: [
                (x: 2, y: 1, conduit: "pipe", channel: "l2", kind: "standard", facing: 15),
                (x: 2, y: 1, conduit: "pipe", channel: "l4", kind: "standard", facing: 15),
            ],
        ),
    ],
    roof: [
        ".....",
        ".....",
        ".....",
        ".....",
    ],
)]==],
    7
)

local p = t.join()
t.tick()
t.click(p, 2, 1, assert(t.target_at(p, 2, 1, "wrench")))
t.run_ticks(2)

local _ = t.messages(p)
local first_meter = t.target_at(p, 2, 1, "pipe_meter")
assert(first_meter ~= nil, "the loose meter is targetable")
t.click(p, 2, 1, first_meter)
t.run_ticks(2)
assert(said(p, "You can't build that there."), "default layer 3 refuses installation")
assert(t.structure_at(2, 1) == nil and lying_at(2, 1, "pipe_meter"), "a refusal spends nothing")

t.drop(p)
t.run_ticks(2)
t.click(p, 2, 1, assert(t.target_at(p, 2, 1, "pipe_meter")))
t.run_ticks(2)
local _ = t.messages(p)
t.click_conduit(p, 2, 1, assert(t.conduit_instance(2, 1, "pipe", "l2")))
t.run_ticks(2)
assert(
    said(p, "Meter layer set to 2. Drop it before fastening."),
    "the alpha-tested pipe supplies the exact layer"
)

-- Script handlers cannot move a held item, so Lunatic uses its ordinary
-- drop key here; tg's pipe interaction performs this drop itself.
t.move(p, "north")
t.run_ticks(5)
t.drop(p)
t.run_ticks(2)
t.move(p, "south")
t.run_ticks(5)
t.click(p, 2, 2, assert(t.target_at(p, 2, 2, "wrench")))
t.run_ticks(2)
t.click(p, 2, 1, assert(t.target_at(p, 2, 1, "pipe_meter")))
work()
assert(assert(t.structure_at(2, 1)).id == "meter", "the programmed meter fastens to layer 2")

t.click_conduit(p, 2, 1, assert(t.conduit_instance(2, 1, "pipe", "l4")))
t.run_seconds(1.5)
t.run_seconds(1.0)
assert(conduit_channels.at(2, 1, "pipe") == "l2", "only layer 4 came up")
assert(assert(t.structure_at(2, 1)).id == "meter", "another layer disappearing does not drop it")

t.click_conduit(p, 2, 1, assert(t.conduit_instance(2, 1, "pipe", "l2")))
t.run_seconds(1.5)
t.run_seconds(1.0)
assert(t.structure_at(2, 1) == nil, "its attached layer disappearing drops it")
assert(lying_at(2, 1, "pipe_meter"), "the meter is loose on the deck")

-- Replacing the run does not magically fasten the loose meter again.
t.drop(p)
t.run_ticks(2)
t.click(p, 2, 1, assert(t.target_at(p, 2, 1, "pipe")))
t.run_ticks(2)
-- Pulled pipe items preserve the exact layer they came from; layer 2
-- was the last one pulled and is the topmost fitting selected above.
t.click_tile(p, 2, 1, -14, 14)
t.run_seconds(1.5)
assert(conduit_channels.at(2, 1, "pipe") == "l2", "the same layer was laid again")
assert(t.structure_at(2, 1) == nil and lying_at(2, 1, "pipe_meter"), "it remains unfastened")

-- The RPD's selected layer is applied to the generated pipe_meter item
-- before the ordinary construction refusal runs. A wrong layer refuses;
-- a right layer builds; and a crossing still binds the selected one.
t.world(
    [==[(
    name: "meter layers by RPD",
    legend: { '.': (composition: (components: [(component: "station_base")])), '#': (composition: (components: [(component: "station_base"), (component: "wall")])) },
    levels: [
        (
            rows: [
                "######",
                "#....#",
                "#....#",
                "######",
            ],
            structures: [(2, 2, "player_spawn")],
            items: [(2, 2, "rpd"), (2, 2, "wrench")],
            conduits: [
                (x: 2, y: 1, conduit: "pipe", channel: "l2", kind: "standard", facing: 15),
                (x: 3, y: 1, conduit: "pipe", channel: "l2", kind: "standard", facing: 15),
                (x: 3, y: 1, conduit: "pipe", channel: "l4", kind: "standard", facing: 15),
            ],
        ),
    ],
    roof: [
        "......",
        "......",
        "......",
        "......",
    ],
)]==],
    7
)

local r = t.join()
t.tick()
t.click(r, 2, 2, assert(t.target_at(r, 2, 2, "rpd")))
t.run_ticks(2)
t.use_self(r)
t.tick()

local RECIPE, LAYER = "recipe", "layer"
local function pick(key: string, label: string): string
    local data = ui_controls.record(ui_controls.state(r).data)
    for _, dial in ipairs(ui_controls.rows(data.dials)) do
        if dial.key == key then
            for _, opt in ipairs(ui_controls.rows(dial.options)) do
                if opt.label == label then
                    return ui_controls.text(opt.value)
                end
            end
        end
    end
    error("no " .. key .. " button labeled " .. label)
end

local function set(key: string, label: string): ()
    local option = pick(key, label)
    ui_controls.press(r, "/dial/" .. key .. "/" .. option)
    t.tick()
end

set(RECIPE, "Meter")
set(LAYER, "4")
local _ = t.messages(r)
t.click_tile(r, 2, 1, -14, 14)
t.run_seconds(1.0)
assert(t.structure_at(2, 1) == nil, "RPD layer 4 refuses a layer-2-only tile")
assert(said(r, "You can't build that there."), "the ordinary same-layer installation refuses")

set(LAYER, "2")
t.click_tile(r, 2, 1, -14, 14)
t.run_seconds(1.0)
assert(assert(t.structure_at(2, 1)).id == "meter", "RPD layer 2 fastens to the layer-2 run")

set(LAYER, "4")
t.click_tile(r, 3, 1, -14, 14)
t.run_seconds(1.0)
assert(assert(t.structure_at(3, 1)).id == "meter", "RPD chooses layer 4 at a multilayer crossing")

t.drop(r)
t.run_ticks(2)
t.click(r, 2, 2, assert(t.target_at(r, 2, 2, "wrench")))
t.run_ticks(2)
t.click_conduit(r, 3, 1, assert(t.conduit_instance(3, 1, "pipe", "l2")))
t.run_seconds(2.5)
assert(
    assert(t.structure_at(3, 1)).id == "meter",
    "the RPD meter did not bind the other crossing layer"
)
t.click_conduit(r, 3, 1, assert(t.conduit_instance(3, 1, "pipe", "l4")))
t.run_seconds(2.5)
assert(t.structure_at(3, 1) == nil, "it drops when the RPD-selected layer is removed")
