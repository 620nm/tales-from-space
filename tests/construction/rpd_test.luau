local clock = require("@helpers/clock")
local composition = require("@helpers/composition")

local conduit_channels = require("@helpers/conduit_channels")

-- The rapid pipe dispenser: three questions, one window, and a fitting
-- that goes down and fastens in one motion.
--
-- What this spec is really about is that the RPD is a faster hand and
-- not a different rulebook. Everything it builds goes through the same
-- construction pipeline a fitting and a wrench do, so the interesting
-- assertions are the REFUSALS: the ones an engineer would meet with the
-- fitting in their hands, met identically by a device that conjures it.

-- A document's words are labels: `{id=…}` for one the engine names,
-- `{text=…}` for one content wrote (docs/tgui/labels.md).
local ui_controls = require("@helpers/ui_controls")

local function said(p, line)
    for _, m in ipairs(t.messages(p)) do
        if m == line then
            return true
        end
    end
    return false
end

-- 0.4 s of tg's `atmos_build_speed` (RPD.dm:53), plus slack for the
-- tick the effect lands on.
local function work(p)
    t.run_ticks(clock.deadline_ticks(0.4) + 4)
end

-- One step, plus the move cooldown (lunatic_core::MOVE_COOLDOWN_TICKS
-- is 4), so two calls in a row are two steps.
local function walk(p, dir)
    t.move(p, dir)
    t.run_ticks(5)
end

-- Which dial is which in the pack dial window (content/lib/dial_panel.luau):
-- each dial streams its 0-based choice index under `live["dial." .. key]`.
local MODE, RECIPE, LAYER, FACING, PAINT = "mode", "recipe", "layer", "facing", "paint"

local function dial_spec(p: number, key: string): ui_controls.Record
    local data = ui_controls.record(ui_controls.state(p).data)
    for _, dial in ipairs(ui_controls.rows(data.dials)) do
        if dial.key == key then
            return dial
        end
    end
    error("no dial named " .. key)
end

local function set(p: number, key: string, index: string | number)
    ui_controls.press(p, "/dial/" .. key .. "/" .. tostring(index))
    t.tick()
end

-- What one dial currently reads, mapped from its streamed live index.
local function shows(p: number, key: string): string?
    local state = ui_controls.state(p)
    local live = ui_controls.record(assert(state.live, "dial window streams live properties"))
    local prop = ui_controls.record(assert(live["dial." .. key], "missing live dial " .. key))
    local selected = ui_controls.text(prop.value)
    for _, opt in ipairs(ui_controls.rows(dial_spec(p, key).options)) do
        if opt.value == selected then
            return ui_controls.text(opt.label)
        end
    end
    return nil
end

-- Which button on a dial's row wears that word. Looked up rather than
-- counted on purpose: the fitting roster GROWS every time a new device
-- lands, and a spec that hardcoded "recipe 11 is the connector" would
-- break on somebody else's content file.
local function pick(p: number, key: string, label: string): string
    for _, opt in ipairs(ui_controls.rows(dial_spec(p, key).options)) do
        if opt.label == label then
            return ui_controls.text(opt.value)
        end
    end
    error("no " .. key .. " button labeled " .. label)
end

-- ---------------------------------------------------------------
-- A strip of open subfloor with a wall at each end. Everything an
-- atmospherics technician does happens on bare plating, because pipe
-- lives under the deck.
-- ---------------------------------------------------------------
t.world(
    [==[(
    name: "rpd bench",
    environment: (gravity_m_s2: Exact(9.80665)),
    legend: {
        ' ': (composition: (substrate: Named("space"))),
        '.': (composition: (components: [(component: "station_base")])),
        'o': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
    },
    levels: [
        (
            rows: [
                "#########",
                "#.......#",
                "#ooooooo#",
                "#########",
            ],
            structures: [(1, 2, "player_spawn")],
            items: [
                (1, 1, "wrench"),
                (1, 2, "rpd"),
                (2, 1, "manual_valve_fitting"),
                (2, 1, "manual_valve_fitting"),
            ],
        ),
    ],
    roof: [
        ".........",
        ".........",
        ".........",
        ".........",
    ],
)]==],
    7
)

local p = t.join()
t.tick()

t.click(p, 1, 2, assert(t.target_at(p, 1, 2, "rpd")))
t.run_ticks(2)
assert(t.hands(p).held == "rpd", "the RPD is in hand")

-- ---- the window ----
--
-- tg's `attack_self` opens the interface (RPD.dm:124-125). Ours is the
-- in-hand key, and the panel is the generic dial panel — which is the
-- point: the engine has never heard of a piping layer.
t.use_self(p)
t.tick()
local ui = ui_controls.state(p)
assert(ui, "the in-hand key opens the RPD's window")
local data = ui_controls.record(ui.data)
assert(ui.document == "script" and data.kind == "dials", "the pack dial window")
local scope = assert(t.ui_document(p), "the RPD window is open")
local win = ui_controls.record(
    ui_controls.node(p, "doc/" .. scope.document .. "/" .. scope.generation, scope).window
)
assert(win.title == "rapid pipe dispenser", "wearing the device's own name")

local captions: { [string]: string } = {}
local options: { [string]: number } = {}
local manual_presentation: ui_controls.Record? = nil
local green_swatch: unknown = nil
for _, dial in ipairs(ui_controls.rows(data.dials)) do
    local key = ui_controls.text(dial.key)
    captions[key] = ui_controls.text(dial.label)
    local opts = ui_controls.rows(dial.options)
    options[key] = #opts
    for _, opt in ipairs(opts) do
        if key == RECIPE and opt.label == "Manual Valve" then
            manual_presentation = opt
        elseif key == PAINT and opt.label == "green" then
            green_swatch = opt.color
        end
    end
end
assert(captions[MODE] == "Mode" and captions[RECIPE] == "Fitting", "every dial is labeled")
assert(
    captions[LAYER] == "Piping layer"
        and captions[FACING] == "Facing"
        and captions[PAINT] == "Paint",
    "all five of them"
)
assert(options[LAYER] == 5, "five piping layers, tg's PIPING_LAYER_MIN..MAX")
assert(options[FACING] == 5, "Auto center plus four cardinal facings")
assert(options[PAINT] == 13, "tg's twelve paints plus TfS white")
assert(options[RECIPE] >= 12, "the whole shelf, one button each: " .. options[RECIPE])
assert(
    assert(manual_presentation).icon == "manual_valve_loose"
        and manual_presentation.group == "Binary Devices",
    "recipes carry content-authored atlas icons and tg-style groups"
)
assert(green_swatch == "#50BE5F", "paint choices carry their real swatch color")

-- Out of the crate it is set the way tg ships one: plain pipe, the
-- distribution layer, Auto facing, green (RPD.dm:51,61).
assert(shows(p, MODE) == "Build", "build mode")
assert(shows(p, RECIPE) == "Pipe", "plain pipe")
assert(shows(p, LAYER) == "3", "PIPING_LAYER_DEFAULT")
assert(shows(p, FACING) == "Auto", "auto-aim by default")
assert(shows(p, PAINT) == "green", "and tg's green")

-- Facing renders as the shared 3x3 compass with the Auto button in the center.
local compass = ui_controls.node(p, "/dial/" .. FACING .. "/compass", t.ui_document(p))
local compass_cells = ui_controls.rows(compass.children)
assert(#compass_cells == 9, "3x3 compass renders nine cells")
assert(compass_cells[1].type == "row", "cardinal compass leaves corners as inert spacers")
assert(
    compass_cells[5].type == "button"
        and compass_cells[5].text == "Auto"
        and compass_cells[5].label == "Auto",
    "center cell is the Auto button"
)
local north_btn = ui_controls.node(p, "/dial/" .. FACING .. "/1", t.ui_document(p))
assert(north_btn.text == "N" and north_btn.label == "North", "cardinal cells use compact rose labels")

-- Exact item and ground are different clicks. tg enables BUILD and
-- DESTROY together, with loose pipe breakdown first, so Build mode
-- consumes the fitting the client named instead of dispensing over it.
local _ = t.messages(p)
t.click(p, 2, 1, assert(t.target_at(p, 2, 1, "manual_valve_fitting")))
work(p)
assert(t.count_items("manual_valve_fitting") == 1, "build mode consumed exactly one named fitting")
assert(conduit_channels.at(2, 1, "pipe") == "", "and does not reinterpret the item click as turf")
assert(
    said(p, "You break down the manual valve fitting."),
    "the tg-ordered breakdown branch ran before construction"
)

-- The precedence is typed, not permission to erase arbitrary clutter.
local _ = t.messages(p)
local wrench = assert(t.target_at(p, 1, 1, "wrench"))
local pickup = nil
for _, action in ipairs(t.action_hints(p, wrench)) do
    assert(action.id ~= "disassemble", "the dispenser cannot break down a wrench")
    if action.id == "engine.action.take" then
        pickup = action
    end
end
assert(
    pickup and pickup.implement == nil,
    "the free hand offers ordinary pickup without a tool label"
)
t.click(p, 1, 1, wrench)
work(p)
local hands = t.hands(p)
assert(
    hands.held == "rpd" and hands[3 - hands.active] == "wrench",
    "an incompatible item is picked up intact into the free hand"
)
assert(conduit_channels.at(1, 1, "pipe") == "", "an ordinary item click is not retargeted to turf")
assert(
    not said(p, "That loose item is not atmospherics construction."),
    "pickup does not invoke breakdown"
)
t.swap_hands(p)
t.drop(p)
t.swap_hands(p)
t.run_ticks(2)
assert(t.count_items("wrench") == 1, "putting it down preserves the ordinary item")

-- ---- pipe: the layer and the paint are real ----
--
-- Layer 3 is bit 4, layer 2 is bit 2, layer 4 is bit 8 (the piping
-- layers are a bitmask under the deck). Three runs crossing one tile
-- without joining is the whole reason layers exist.
walk(p, "north")
assert(conduit_channels.at(2, 1, "pipe") == "", "nothing laid yet")
t.click_tile(p, 2, 1, -14, 14)
work(p)
assert(conduit_channels.at(2, 1, "pipe") == "l3", "one length on the distribution layer: " .. conduit_channels.at(2, 1, "pipe"))

set(p, LAYER, pick(p, LAYER, "2"))
set(p, PAINT, pick(p, PAINT, "red"))
assert(shows(p, LAYER) == "2" and shows(p, PAINT) == "red", "the dials moved")
t.click_tile(p, 2, 1, -14, 14)
work(p)
assert(conduit_channels.at(2, 1, "pipe") == "l2,l3", "a second run crosses the first: " .. conduit_channels.at(2, 1, "pipe"))

set(p, LAYER, pick(p, LAYER, "4"))
set(p, PAINT, pick(p, PAINT, "blue"))
t.click_tile(p, 2, 1, -14, 14)
work(p)
assert(conduit_channels.at(2, 1, "pipe") == "l2,l3,l4", "and a third: " .. conduit_channels.at(2, 1, "pipe"))

-- Each one came out the color the dial was on, which is the record an
-- investigator reads (paint is topology here, not decoration).
    local placed = t.ledger_rows("conduit_placed")
assert(#placed == 3, "three lengths, three placement rows: " .. #placed)
for index, expected in ipairs({ { "l3", "green" }, { "l2", "red" }, { "l4", "blue" } }) do
    local instance = assert(t.conduit_instance(2, 1, "pipe", expected[1]))
    assert(ui_controls.record(placed[index].target).instance == instance, "the placement names its run")
    assert(t.conduit_paint(2, 1, instance) == expected[2], "the run retains its chosen paint")
end

-- And the dial turns are on the record too, by name.
assert(t.ledger_has("DialSet", "layer"), "which layer it was set to")
assert(t.ledger_has("DialSet", "paint"), "and which paint")

-- ---- a device: dispensed and connected in ONE action ----
--
-- tg's build mode with WRENCH_MODE set, which is its default: the
-- fitting is spawned and immediately wrenched (RPD.dm:552-572). No
-- second click, no wrench in the other hand.
walk(p, "east") -- (2, 1), so the next tile along is in reach
set(p, RECIPE, pick(p, RECIPE, "Manual Valve"))
assert(shows(p, RECIPE) == "Manual Valve", "the shelf is a list of buttons")
assert(t.structure_at(3, 1) == nil, "bare deck")
t.click_tile(p, 3, 1, -14, 14)
work(p)
local valve = t.structure_at(3, 1)
assert(valve and valve.id == "manual_valve", "the valve stands, in one action")
assert(#t.items_at(3, 1) == 0, "and no fitting was left lying about")
assert(t.ledger_has("StructureStep", "manual_valve", "built"), "on the record as a build")

-- ---- and the rules it obeys are the framework's, word for word ----
--
-- A connector port needs nothing under it (Josh's ruling, 2026-08-16):
-- it bolts to bare deck, and whatever it ends up joined to is a
-- question the gas loop asks the live grid every pass. The RPD is a
-- faster hand and not a different rulebook, so a port goes down here
-- exactly as one does for a technician holding the fitting and a
-- wrench (tfs/tests/fittings_test.luau) — and there is no run within
-- reach of this bench at all.
walk(p, "east")
walk(p, "east") -- (4, 1)
set(p, RECIPE, pick(p, RECIPE, "Connector"))
local _ = t.messages(p)
t.click_tile(p, 4, 1, -14, 14) -- the technician's own tile: a port goes UNDER the deck
work(p)
local socket = t.structure_at(4, 1)
assert(socket and socket.id == "connector_port", "a port stands on bare deck, in one action")
assert(socket.state == "anchored", "bolted down, the only state a port has")
assert(#t.items_at(4, 1) == 0, "and no fitting was left lying about")
assert(conduit_channels.at(4, 1, "pipe") == "", "with no run under it or beside it")
assert(
    not said(p, "There is no pipe under the floor here."),
    "the old refusal is gone from the dispenser path too"
)
assert(t.ledger_has("StructureStep", "connector_port", "built"), "on the record as a build")

-- One fitting per turf is a refusal that stayed (tg's
-- PIPING_ONE_PER_TURF): a second port cannot claim this tile.
local _ = t.messages(p)
t.click_tile(p, 4, 1, -14, 14)
work(p)
assert(
    said(p, "Something is already under the floor here."),
    "one socket per tile, whoever is dispensing it"
)

-- And the same rule one layer up for components.
set(p, RECIPE, pick(p, RECIPE, "Manual Valve"))
t.click_tile(p, 5, 1, -14, 14)
work(p)
assert(assert(t.structure_at(5, 1)).id == "manual_valve", "a valve goes down on bare deck")
local _ = t.messages(p)
t.click_tile(p, 5, 1, -14, 14)
work(p)
assert(
    said(p, "Something is already under the floor here."),
    "and a second component cannot claim the same pipe layer"
)

-- ---- destroy mode eats loose things, and only loose things ----
--
-- tg's DESTROY_MODE deletes the `/obj/item/pipe` it was aimed at
-- (RPD.dm:324-340). An anchored machine is unwrenched, never dissolved.
set(p, MODE, 1)
assert(shows(p, MODE) == "Destroy", "destroy mode")

local _ = t.messages(p)
local anchored_valve = assert(t.target_at(p, 5, 1, "manual_valve"))
for _, action in ipairs(t.action_hints(p, anchored_valve)) do
    assert(action.id ~= "disassemble", "an anchored valve offers no loose-item breakdown")
end
t.click(p, 5, 1, anchored_valve)
work(p)
assert(assert(t.structure_at(5, 1)).id == "manual_valve", "a bolted-down valve is not loose")
assert(
    not said(p, "There is nothing loose there to break down."),
    "the incompatible breakdown handler stays uncalled"
)

-- The loose fitting the map put down, on the other hand, goes.
walk(p, "west")
walk(p, "west")
walk(p, "west") -- back to (1, 1), beside it
assert(t.count_items("manual_valve_fitting") == 1, "the loose fitting is still lying there")
local _ = t.messages(p)
t.click(p, 2, 1, assert(t.target_at(p, 2, 1, "manual_valve_fitting")))
work(p)
assert(t.count_items("manual_valve_fitting") == 0, "destroy mode ate it")
assert(t.hands(p).held == "rpd", "and did not pocket it instead")
assert(said(p, "You break down the manual valve fitting."), "saying which thing")
assert(t.ledger_has("ItemConsumed", "manual_valve_fitting"), "on the record")

-- tg's destroy branch is typed: it accepts loose atmos construction,
-- not every ordinary item which happens to be named by the click.
local _ = t.messages(p)
local ordinary = assert(t.target_at(p, 1, 2, "wrench"))
for _, action in ipairs(t.action_hints(p, ordinary)) do
    assert(action.id ~= "disassemble", "destroy mode does not offer to break down a tool")
end
t.click(p, 1, 2, ordinary)
work(p)
local carrying = t.hands(p)
assert(
    carrying.held == "rpd" and carrying[3 - carrying.active] == "wrench",
    "destroy mode leaves ordinary pickup intact"
)
assert(
    not said(p, "There is nothing loose there to break down."),
    "pickup does not invoke the breakdown refusal"
)
t.swap_hands(p)
t.drop(p)
t.swap_hands(p)
t.run_ticks(2)
assert(t.count_items("wrench") == 1, "the ordinary tool is preserved after putting it down")

-- ---- copy mode: point it at a run and it takes the settings ----
--
-- tg's right-click eyedropper (RPD.dm:481-491). Ours is a mode,
-- because there is no secondary-click channel.
set(p, LAYER, pick(p, LAYER, "5")) -- deliberately wrong
set(p, PAINT, pick(p, PAINT, "omni")) -- deliberately wrong
set(p, MODE, 2)
assert(shows(p, MODE) == "Copy", "copy mode")
local _ = t.messages(p)
t.click_conduit(p, 2, 1, assert(t.conduit_instance(2, 1, "pipe", "l2")))
-- The copy turns the dials without a panel button press. Wait beyond
-- this pack's default 0.9 s `ui_status_seconds` period so the live
-- window catches up (the engine's docs/CONTENT-SCHEMA.md).
t.run_seconds(1.5)
-- The tile carries layers 2, 3 and 4; the lowest one laid answers, and
-- that is the red one from earlier.
assert(shows(p, LAYER) == "2", "it took the layer: " .. tostring(shows(p, LAYER)))
assert(shows(p, PAINT) == "red", "and the paint: " .. tostring(shows(p, PAINT)))
assert(said(p, "Layer 2, red."), "and told the technician what it read")

-- No visible run means no copy action.
local _ = t.messages(p)
for _, action in ipairs(t.action_hints(p, composition.deck_target(1, 1))) do
    assert(action.id ~= "copy_pipe", "empty deck offers no pipe settings to copy")
end
t.click_tile(p, 1, 1, -14, 14) -- the technician's own tile, bare deck
t.run_ticks(2)
assert(
    not said(p, "There is no pipe under the floor here."),
    "the unavailable copy handler does not run"
)

-- NEGATIVE, build mode: pipe is subfloor infrastructure. A run you
-- have not opened the deck over is one you cannot fit, however fast
-- your dispenser is.
set(p, MODE, pick(p, MODE, "Build"))
set(p, RECIPE, pick(p, RECIPE, "Pipe"))
local _ = t.messages(p)
for _, action in ipairs(t.action_hints(p, composition.deck_target(1, 2))) do
    assert(action.id ~= "build_pipe", "covered deck offers no pipe construction")
end
t.click_tile(p, 1, 2, -14, 14) -- finished floor, one tile south
work(p)
assert(conduit_channels.at(1, 2, "pipe") == "", "nothing was laid under a tiled floor")
assert(
    not said(p, "The floor is in the way. Pry the tile up first."),
    "the unavailable construction handler does not run"
)

-- ---- Unoffered controls are absent ----
--
-- The window a device is showing IS the whitelist. A position past the
-- end of a roster, and a dial the device does not have, both turn
-- nothing at all.
assert(ui_controls.find(p, "/dial/" .. PAINT .. "/99") == nil, "no choice beyond the palette")
assert(shows(p, PAINT) == "red", "no rendered choice extends beyond the roster")
assert(ui_controls.find(p, "/dial/dial7/0") == nil, "no invented dial")
t.tick()
assert(shows(p, PAINT) == "red", "nor invent an unknown dial")
assert(ui_controls.find(p, "/set/" .. LAYER .. "/value") == nil, "choices expose no numeric input")
t.tick()
assert(shows(p, LAYER) == "2", "nor reach a dial through a verb the panel has no controls for")

local before = shows(p, MODE)
t.ui_close(p)
assert(ui_controls.find(p, "/dial/" .. MODE .. "/1") == nil, "closing removes the device control")
t.tick()
-- Reopen to observe the device; the closed subtree itself is gone.
t.use_self(p)
t.tick()
assert(shows(p, MODE) == before, "no window, no acts")

-- ---------------------------------------------------------------
-- OCCUPANCY. An atmos component replaces raw pipe on its own layer.
-- The RPD must refuse both directions, including the fitting-shaped
-- connector that bypasses ordinary on-deck occupancy. Different layers
-- remain valid crossings.
-- ---------------------------------------------------------------
t.world(
    [==[(
    name: "rpd occupancy",
    environment: (gravity_m_s2: Exact(9.80665)),
    legend: {
        ' ': (composition: (substrate: Named("space"))),
        '.': (composition: (components: [(component: "station_base")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
    },
    levels: [
        (
            rows: [
                "#####",
                "#...#",
                "#...#",
                "#...#",
                "#####",
            ],
            items: [(1, 2, "rpd"), (1, 1, "wrench")],
            conduits: [
                (x: 1, y: 2, conduit: "pipe", channel: "l3", kind: "standard", facing: 15),
                (x: 2, y: 2, conduit: "pipe", channel: "l3", kind: "standard", facing: 15),
                (x: 3, y: 2, conduit: "pipe", channel: "l3", kind: "standard", facing: 15),
                (x: 1, y: 3, conduit: "pipe", channel: "l3", kind: "standard", facing: 15),
                (x: 3, y: 3, conduit: "pipe", channel: "l3", kind: "standard", facing: 15),
            ],
            structures: [
                (2, 2, "player_spawn"),
                (1, 1, "manual_valve"),
                (2, 1, "connector_port"),
                (3, 1, "manual_valve", { "channel": "l2" }),
            ],
        ),
    ],
    roof: [
        ".....",
        ".....",
        ".....",
        ".....",
        ".....",
    ],
)]==],
    7
)

local o = t.join()
t.tick()
t.click(o, 1, 2, assert(t.target_at(o, 1, 2, "rpd")))
t.run_ticks(2)
t.use_self(o)
t.tick()

-- Raw pipe cannot be laid under either component shape.
for _, x in ipairs({ 1, 2 }) do
    local _ = t.messages(o)
    t.click_component(o, x, 1, assert(t.component_instance(x, 1, "station_base")))
    work(o)
    assert(conduit_channels.at(x, 1, "pipe") == "", "no hidden pipe appeared at " .. x)
    assert(
        said(o, "You cannot install that here."),
        "the RPD gives a generic refusal at " .. x
    )
end
assert(t.hands(o).held == "rpd", "a rejected run consumes no RPD material")

-- A layer-3 length may cross a layer-2 valve.
t.click_tile(o, 3, 1, -14, 14)
work(o)
assert(conduit_channels.at(3, 1, "pipe") == "l3", "another-layer crossing remains legal: mask " .. tostring(conduit_channels.at(3, 1, "pipe")))

-- Connector over valve, then valve over connector: neither fitting's
-- special under-deck placement nor ordinary occupancy may erase the
-- other component.
set(o, RECIPE, pick(o, RECIPE, "Connector"))
local _ = t.messages(o)
t.click_tile(o, 1, 1, -14, 14)
work(o)
assert(assert(t.structure_at(1, 1)).id == "manual_valve", "the valve survived")
assert(said(o, "Something is already under the floor here."), "connector over valve refused")

set(o, RECIPE, pick(o, RECIPE, "Manual Valve"))
local _ = t.messages(o)
t.click_tile(o, 2, 1, -14, 14)
work(o)
assert(assert(t.structure_at(2, 1)).id == "connector_port", "the connector survived")
assert(said(o, "Something is already under the floor here."), "valve over connector refused")

-- Nor may a component be placed over an existing same-layer raw run.
for _, case in ipairs({
    { x = 1, y = 3, recipe = "Manual Valve" },
    { x = 3, y = 3, recipe = "Connector" },
}) do
    set(o, RECIPE, pick(o, RECIPE, case.recipe))
    local _ = t.messages(o)
    t.click_tile(o, case.x, case.y, -14, 14)
    work(o)
    assert(t.structure_at(case.x, case.y) == nil, case.recipe .. " did not cover raw pipe")
    assert(said(o, "Something is already under the floor here."), "raw pipe blocks " .. case.recipe)
end

-- ---------------------------------------------------------------
-- UNARY DEVICES. Connector, scrubber and injector each have one mouth
-- aimed at an adjacent run. Their own tile is the machine center: it
-- neither needs nor permits a raw length on the same layer.
-- ---------------------------------------------------------------
t.world(
    [==[(
    name: "rpd unary occupancy",
    environment: (gravity_m_s2: Exact(9.80665)),
    legend: {
        ' ': (composition: (substrate: Named("space"))),
        '.': (composition: (components: [(component: "station_base")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
    },
    levels: [
        (
            rows: [
                "#########",
                "#.......#",
                "#.......#",
                "#.......#",
                "#########",
            ],
            structures: [(2, 2, "player_spawn")],
            items: [(2, 2, "rpd")],
            // The positive connector reaches west from (2,1). The southern
            // three entries are the layer each refusal below dials up to.
            conduits: [
                (x: 1, y: 1, conduit: "pipe", channel: "l3", kind: "standard", facing: 15),
                (x: 2, y: 3, conduit: "pipe", channel: "l3", kind: "standard", facing: 15),
                (x: 1, y: 3, conduit: "pipe", channel: "l3", kind: "standard", facing: 15),
                (x: 4, y: 3, conduit: "pipe", channel: "l2", kind: "standard", facing: 15),
                (x: 6, y: 3, conduit: "pipe", channel: "l3", kind: "standard", facing: 15),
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
)]==],
    7
)

local u = t.join()
t.tick()
t.click(u, 2, 2, assert(t.target_at(u, 2, 2, "rpd")))
t.run_ticks(2)
t.use_self(u)
t.tick()

set(u, RECIPE, pick(u, RECIPE, "Connector"))
t.click_tile(u, 2, 1, -14, 14)
work(u)
assert(assert(t.structure_at(2, 1)).id == "connector_port", "a connector builds beside its run")
assert(conduit_channels.at(2, 1, "pipe") == "", "the connector has no raw center length")

walk(u, "east")
walk(u, "east") -- (4,2)
set(u, RECIPE, pick(u, RECIPE, "Air Scrubber"))
t.click_tile(u, 4, 1, -14, 14)
work(u)
assert(assert(t.structure_at(4, 1)).id == "air_scrubber", "a scrubber needs no underlying raw pipe")
assert(conduit_channels.at(4, 1, "pipe") == "", "the scrubber is a unary component, not pipe-over-pipe")

walk(u, "east")
walk(u, "east") -- (6,2)
set(u, RECIPE, pick(u, RECIPE, "Air Injector"))
t.click_tile(u, 6, 1, -14, 14)
work(u)
assert(
    assert(t.structure_at(6, 1)).id == "air_injector",
    "an injector needs no underlying raw pipe"
)
assert(conduit_channels.at(6, 1, "pipe") == "", "the injector center is raw-pipe-free")

-- The reverse direction is refused without consuming the run. `dial`
-- is the main each device is asked for, because the dial travels with
-- the part now (`set_piping_layer` off the RPD, RPD.dm:569) -- the
-- socket is the one that ignores it, since a stub binds on the run
-- every dispenser hands out.
for _, case in ipairs({
    { x = 6, recipe = "Air Injector", layer = 4, dial = "3", west = 0 },
    { x = 4, recipe = "Air Scrubber", layer = 2, dial = "2", west = 2 },
    { x = 2, recipe = "Connector", layer = 4, dial = "3", west = 2 },
}) do
    if case.west then
        for _ = 1, case.west do
            walk(u, "west")
        end
    end
    set(u, LAYER, pick(u, LAYER, case.dial))
    set(u, RECIPE, pick(u, RECIPE, case.recipe))
    local _ = t.messages(u)
    t.click_tile(u, case.x, 3, -14, 14)
    work(u)
    assert(t.structure_at(case.x, 3) == nil, case.recipe .. " did not cover its center run")
    assert(conduit_channels.at(case.x, 3, "pipe") == "l" .. case.dial, case.recipe .. " left the raw run intact")
    assert(said(u, "Something is already under the floor here."), case.recipe .. " names occupancy")
end

-- ...and the same dial reaches EVERY fitting on the shelf rather than
-- only the gauge. Back-to-back recipe + layer clicks with zero pacing delay
-- both land, and clicking directly on an exposed layer-3 pipe still builds
-- a non-layer-3 fixture over it.
set(u, RECIPE, pick(u, RECIPE, "Temperature Pump"))
set(u, LAYER, pick(u, LAYER, "2"))
assert(
    shows(u, RECIPE) == "Temperature Pump" and shows(u, LAYER) == "2",
    "rapid recipe + layer dial clicks both apply without pacing drops"
)
local _ = t.messages(u)
t.click_conduit(u, 2, 3, assert(t.conduit_instance(2, 3, "pipe", "l3")))
work(u)
local crossing = t.structure_at(2, 3)
assert(
    crossing ~= nil and crossing.id == "temperature_pump",
    "a temperature pump dialed to layer 2 builds directly over a clicked layer-3 pipe"
)
assert(
    conduit_channels.at(2, 3, "pipe") == "l3",
    "and the layer-3 run it crosses is untouched: " .. tostring(conduit_channels.at(2, 3, "pipe"))
)

-- Connector ports also honor the RPD layer dial and stand over a different-layer run.
walk(u, "east")
walk(u, "east") -- (4, 2), above the l2 pipe at (4, 3)
set(u, RECIPE, pick(u, RECIPE, "Connector"))
set(u, LAYER, pick(u, LAYER, "4"))
t.click_conduit(u, 4, 3, assert(t.conduit_instance(4, 3, "pipe", "l2")))
work(u)
local l4_port = t.structure_at(4, 3)
assert(
    l4_port ~= nil and l4_port.id == "connector_port",
    "a connector port dialed to layer 4 stands over a layer-2 run"
)
assert(conduit_channels.at(4, 3, "pipe") == "l2", "the layer-2 run beneath the l4 port stays intact")

-- ---------------------------------------------------------------
-- COVERED FLOORS. Over-tile atmospherics fixtures install through the
-- RPD on tiled and reinforced floors alike; subfloor conduits and
-- pipe-layer adapters remain refused until the deck is opened.
-- ---------------------------------------------------------------
t.world(
    [==[(
    name: "rpd over-tile on floors",
    environment: (gravity_m_s2: Exact(9.80665)),
    legend: {
        ' ': (composition: (substrate: Named("space"))),
        'o': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        'r': (composition: (components: [(component: "station_base"), (component: "reinforcement")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
    },
    levels: [
        (
            rows: [
                "#######",
                "#ooooo#",
                "#rrrrr#",
                "#######",
            ],
            structures: [(1, 1, "player_spawn")],
            items: [(1, 1, "rpd")],
            conduits: [
                (x: 4, y: 1, conduit: "pipe", channel: "l3", kind: "standard", facing: 15),
            ],
        ),
    ],
    roof: [
        "#######",
        "#######",
        "#######",
        "#######",
    ],
)]==],
    7
)

local fl = t.join()
t.tick()
t.click(fl, 1, 1, assert(t.target_at(fl, 1, 1, "rpd")))
t.run_ticks(2)
t.use_self(fl)
t.tick()

local function offers_build(player: number, x: number, y: number): boolean
    for _, action in t.action_hints(player, composition.deck_target(x, y)) do
        if action.id == "build_pipe" then
            return true
        end
    end
    return false
end

-- Subfloor recipes stay unavailable on both tiled and reinforced floors.
local SUBFLOOR_LABELS: { [string]: boolean } = {
    ["Pipe"] = true,
    ["Multi-Deck Adapter"] = true,
    ["Layer Adapter"] = true,
    ["Color Adapter"] = true,
    ["Junction"] = true,
}
local checked_subfloor = 0
for _, opt in ui_controls.rows(dial_spec(fl, RECIPE).options) do
    local label = ui_controls.text(opt.label)
    if SUBFLOOR_LABELS[label] then
        checked_subfloor += 1
        set(fl, RECIPE, ui_controls.text(opt.value))
        assert(not offers_build(fl, 2, 1), label .. " is not offered on tiled floor")
        assert(not offers_build(fl, 2, 2), label .. " is not offered on reinforced floor")
        composition.click_deck(fl, 2, 1)
        work(fl)
        assert(t.structure_at(2, 1) == nil, label .. " does not install on tiled floor")
        assert(conduit_channels.at(2, 1, "pipe") == "", label .. " lays no pipe under tiled floor")
        composition.click_deck(fl, 2, 2)
        work(fl)
        assert(t.structure_at(2, 2) == nil, label .. " does not install on reinforced floor")
        assert(conduit_channels.at(2, 2, "pipe") == "", label .. " lays no pipe under reinforced floor")
    end
end
assert(checked_subfloor == 6, "all six subfloor recipes were checked")

-- Over-tile atmospherics install on both tiled and reinforced floors.
set(fl, RECIPE, pick(fl, RECIPE, "Air Vent"))
assert(offers_build(fl, 2, 1), "Air Vent offers build on tiled floor")
composition.click_deck(fl, 2, 1)
work(fl)
assert(assert(t.structure_at(2, 1)).id == "vent", "Air Vent installs on tiled floor")

set(fl, RECIPE, pick(fl, RECIPE, "Connector"))
assert(offers_build(fl, 2, 2), "Connector offers build on reinforced floor")
composition.click_deck(fl, 2, 2)
work(fl)
assert(assert(t.structure_at(2, 2)).id == "connector_port", "Connector installs on reinforced floor")

walk(fl, "east") -- (2, 1), adjacent to (3, 1) and (3, 2)
set(fl, RECIPE, pick(fl, RECIPE, "Manual Valve"))
assert(offers_build(fl, 3, 1), "Manual Valve offers build on tiled floor")
t.click_tile(fl, 3, 1, -14, 14)
work(fl)
assert(assert(t.structure_at(3, 1)).id == "manual_valve", "Manual Valve installs on tiled floor")

set(fl, RECIPE, pick(fl, RECIPE, "Heat Exchanger"))
assert(offers_build(fl, 3, 2), "Heat Exchanger offers build on reinforced floor")
composition.click_deck(fl, 3, 2)
work(fl)
assert(
    assert(t.structure_at(3, 2)).id == "heat_exchanger",
    "Heat Exchanger installs on reinforced floor"
)

-- Meter attaches to a hidden layer-3 pipe beneath closed tiled floor.
walk(fl, "east") -- (3, 1), adjacent to (4, 1)
set(fl, RECIPE, pick(fl, RECIPE, "Meter"))
assert(offers_build(fl, 4, 1), "Meter offers build on tiled floor")
composition.click_deck(fl, 4, 1)
work(fl)
assert(assert(t.structure_at(4, 1)).id == "meter", "Meter installs over a covered pipe")

-- ---------------------------------------------------------------
-- FACING COMPASS. Explicit N/E/S/W places directional pipe devices
-- facing that exact direction (even across an orthogonal run or on
-- bare deck); Auto aligns with adjacent runs while preferring the
-- technician's facing on ties and open deck; non-directional
-- structures (Meter) ignore explicit facing.
-- ---------------------------------------------------------------
t.world(
    [==[(
    name: "rpd facing compass",
    environment: (gravity_m_s2: Exact(9.80665)),
    legend: {
        '.': (composition: (components: [(component: "station_base")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
    },
    levels: [
        (
            rows: [
                "############",
                "#..........#",
                "#..........#",
                "#..........#",
                "#..........#",
                "############",
            ],
            structures: [(1, 1, "player_spawn")],
            conduits: [
                (x: 2, y: 1, conduit: "pipe", channel: "l3", kind: "standard", facing: 15),
                (x: 2, y: 3, conduit: "pipe", channel: "l3", kind: "standard", facing: 15),
                (x: 4, y: 1, conduit: "pipe", channel: "l3", kind: "standard", facing: 15),
                (x: 4, y: 3, conduit: "pipe", channel: "l3", kind: "standard", facing: 15),
                (x: 6, y: 1, conduit: "pipe", channel: "l3", kind: "standard", facing: 15),
                (x: 6, y: 3, conduit: "pipe", channel: "l3", kind: "standard", facing: 15),
                (x: 8, y: 2, conduit: "pipe", channel: "l3", kind: "standard", facing: 15),
                (x: 10, y: 2, conduit: "pipe", channel: "l3", kind: "standard", facing: 15),
            ],
            items: [(1, 1, "rpd")],
        ),
    ],
    roof: [
        "............",
        "............",
        "............",
        "............",
        "............",
        "............",
    ],
)]==],
    7
)

local d = t.join()
t.tick()
t.click(d, 1, 1, assert(t.target_at(d, 1, 1, "rpd")))
t.run_ticks(2)
assert(t.hands(d).held == "rpd", "RPD in hand for facing test")
t.use_self(d)
t.tick()
set(d, RECIPE, pick(d, RECIPE, "Pump"))
assert(shows(d, FACING) == "Auto", "facing opens on Auto")

-- Auto on a N-S pipe run breaks the N/S tie toward the technician's facing.
walk(d, "east") -- (2, 1), north of (2, 2); clicking south faces South.
composition.click_deck(d, 2, 2)
work(d)
assert(
    assert(t.structure_at(2, 2)).sprite == "pump_off_s",
    "Auto on N-S run facing South picks south: " .. tostring(assert(t.structure_at(2, 2)).sprite)
)

walk(d, "east") -- (3, 1)
walk(d, "south") -- (3, 2)
walk(d, "south") -- (3, 3)
walk(d, "east") -- (4, 3), south of (4, 2); clicking north faces North.
composition.click_deck(d, 4, 2)
work(d)
assert(
    assert(t.structure_at(4, 2)).sprite == "pump_off_n",
    "Auto on N-S run facing North picks north: " .. tostring(assert(t.structure_at(4, 2)).sprite)
)

-- Explicit East overrides both the N-S pipe run and the builder's North facing.
walk(d, "east") -- (5, 3)
walk(d, "east") -- (6, 3)
set(d, FACING, pick(d, FACING, "East"))
assert(shows(d, FACING) == "East", "facing switched to East")
composition.click_deck(d, 6, 2)
work(d)
assert(
    assert(t.structure_at(6, 2)).sprite == "pump_off_e",
    "explicit East overrides N-S run: " .. tostring(assert(t.structure_at(6, 2)).sprite)
)

-- Auto still connects to an E-W run even when the technician faces South.
set(d, FACING, pick(d, FACING, "Auto"))
walk(d, "east") -- (7, 3)
walk(d, "north") -- (7, 2)
walk(d, "north") -- (7, 1)
walk(d, "east") -- (8, 1)
walk(d, "east") -- (9, 1), north of (9, 2); clicking south faces South.
composition.click_deck(d, 9, 2)
work(d)
local ew_sprite = assert(t.structure_at(9, 2)).sprite
assert(
    ew_sprite == "pump_off_e" or ew_sprite == "pump_off_w",
    "Auto connects along E-W run despite facing South: " .. tostring(ew_sprite)
)

-- Auto on bare deck with no adjacent runs faces the technician's direction.
walk(d, "west") -- (8, 1)
walk(d, "west") -- (7, 1)
walk(d, "south") -- (7, 2)
walk(d, "south") -- (7, 3)
walk(d, "south") -- (7, 4)
walk(d, "east") -- (8, 4), west of (9, 4); clicking east faces East.
composition.click_deck(d, 9, 4)
work(d)
assert(
    assert(t.structure_at(9, 4)).sprite == "pump_off_e",
    "Auto on open deck faces builder East: " .. tostring(assert(t.structure_at(9, 4)).sprite)
)

-- Explicit N/E/S/W on open deck always honors the chosen compass cell.
local explicit_checks: { { label: string, x: number, sprite: string } } = {
    { label = "North", x = 7, sprite = "pump_off_n" },
    { label = "East", x = 5, sprite = "pump_off_e" },
    { label = "South", x = 3, sprite = "pump_off_s" },
    { label = "West", x = 1, sprite = "pump_off_w" },
}
for index, check in explicit_checks do
    if index > 1 then
        walk(d, "west")
        walk(d, "west")
    end
    set(d, FACING, pick(d, FACING, check.label))
    composition.click_deck(d, check.x, 4)
    work(d)
    local built_pump = assert(t.structure_at(check.x, 4))
    assert(
        built_pump.sprite == check.sprite,
        "explicit " .. check.label .. " placed " .. tostring(built_pump.sprite)
    )
end

-- Non-directional Meter still fastens onto its pipe when an explicit facing is set.
-- `d` stands at (2, 4), adjacent to the layer-3 pipe at (2, 3).
set(d, FACING, pick(d, FACING, "East"))
set(d, RECIPE, pick(d, RECIPE, "Meter"))
composition.click_deck(d, 2, 3)
work(d)
assert(
    assert(t.structure_at(2, 3)).id == "meter",
    "non-directional Meter installs even with an explicit facing selected"
)
