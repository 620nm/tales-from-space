-- Reinforced glass tells a player which tool comes next. The first weld
-- also proves the same context row is unavailable until the welder is lit:
-- construction checks the live implement, while the hint remains visible.
-- Grilles and sealed panes are turf components; disassembly frames sit over
-- the retained grille, which remains protected from tool clicks while glazed.
local composition = require("@helpers/composition")
local ui_controls = require("@helpers/ui_controls")
local wire_tile = require("@helpers/wire_tile")

local function hint(
    p: number,
    target: SpecActionTarget | SpecObservedTarget,
    id: string
): SpecActionDescriptor?
    for _, row in t.action_hints(p, target) do
        if row.id == id then
            return row
        end
    end
    return nil
end

local function comp_target(x: number, y: number, id: string): SpecActionTarget
    local instance = assert(
        t.component_instance(x, y, id),
        "missing component " .. id .. " at " .. x .. "," .. y
    )
    return { Component = { tile = wire_tile.at(x, y), instance = instance } }
end

t.world(
    [==[(
    name: "glass bay",
    legend: {
        ' ': (composition: (substrate: Named("space"))),
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        'g': (composition: (components: [(component: "station_base"), (component: "floor_tiles"), (component: "grille")])),
        'r': (composition: (components: [(component: "station_base"), (component: "floor_tiles"), (component: "grille"), (component: "reinforced_window_pane")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
    },
    levels: [
        (
            rows: [
                "#####",
                "#...#",
                "#g.r#",
                "#####",
            ],
            structures: [
                (2, 2, "player_spawn"),
            ],
            items: [
                (2, 2, "welder"), (2, 2, "screwdriver"), (2, 2, "crowbar"),
                (2, 2, "wirecutters"), (2, 2, "wrench"), (2, 2, "rglass"),
                (2, 1, "glass"),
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

-- Picking something up off a named tile. A thing is targetable only
-- where a pixel of it is the topmost thing drawn, exactly as a pointer
-- finds it, and items that declare no scatter all land on the same
-- offset -- so a tile's items are one stacked pile and the bottom of a
-- deep one is unclickable. Six is what the pile under the player holds;
-- the glass sheets wait on their own tile rather than make it seven.
local function take_at(x: number, y: number, id: string)
    if t.hands(p).held ~= nil then
        t.drop(p)
        t.run_ticks(2)
    end
    -- Bound to a local first, deliberately: `assert` hands BACK its
    -- message, so asserting inline in the last argument would pass that
    -- message on as the click's pixel offset.
    local thing = assert(
        t.target_at(p, x, y, id),
        "no " .. id .. " to point at in " .. x .. "," .. y
    )
    t.click(p, x, y, thing)
    t.run_ticks(2)
    assert(t.hands(p).held == id, "picked up " .. id)
end

local function take(id: string)
    take_at(2, 2, id)
end

local function has_component_sprite(x: number, y: number, want: string): boolean
    for _, sprite in composition.seen_sprites(p, x, y).components do
        if sprite == want then
            return true
        end
    end
    return false
end

local function assert_window_look(x: number, y: number, pane_sprite: string?, whose: string)
    assert(has_component_sprite(x, y, "grille"), whose .. " draws grille underneath")
    local structure = t.structure_at(x, y)
    if pane_sprite == nil then
        assert(structure == nil, whose .. " has no disassembly frame standing")
        assert(
            not has_component_sprite(x, y, "window-0")
                and not has_component_sprite(x, y, "rwindow-0"),
            whose .. " wears no pane"
        )
    elseif structure ~= nil then
        local drawn = t.layers(p, assert(t.target_at(p, x, y, structure.id)))
        assert(
            #drawn == 1 and drawn[1] == pane_sprite,
            whose .. " frame draws " .. pane_sprite .. ", got " .. table.concat(drawn, ", ")
        )
    else
        assert(
            has_component_sprite(x, y, pane_sprite),
            whose .. " turf pane draws " .. pane_sprite
        )
    end
end

-- Current stage at (3, 2): "reinforced" when the turf pane is installed,
-- "bolted" when bare grille remains, or the disassembly frame's state name.
local function window_stage(): string
    local frame = t.structure_at(3, 2)
    if frame ~= nil then
        assert(frame.id == "reinforced_window_frame", "unexpected frame " .. frame.id)
        return assert(frame.state, "frame has a state")
    end
    if t.component_instance(3, 2, "reinforced_window_pane") ~= nil then
        return "reinforced"
    end
    assert(t.component_instance(3, 2, "grille") ~= nil, "grille remains at 3,2")
    return "bolted"
end

local function window_target(): SpecActionTarget | SpecObservedTarget
    local frame = t.structure_at(3, 2)
    if frame ~= nil then
        return assert(t.target_at(p, 3, 2, frame.id))
    end
    if t.component_instance(3, 2, "reinforced_window_pane") ~= nil then
        return comp_target(3, 2, "reinforced_window_pane")
    end
    return comp_target(3, 2, "grille")
end

local function click_window()
    local frame = t.structure_at(3, 2)
    if frame ~= nil then
        t.click(p, 3, 2, assert(t.target_at(p, 3, 2, frame.id)))
    else
        t.click_tile(p, 3, 2)
    end
end

-- What the ladder CHARGES, keyed by the rung and filled in as the walk
-- actually times each one.
local charged: { [string]: number } = {}

assert_window_look(3, 2, "rwindow-0", "the secure pane")

-- The next step is advertised on the turf pane before the tool is held.
local heat = assert(hint(p, window_target(), "heat_reinforced_glass"))
assert(not heat.available, "the suggested welder is not in hand")

-- Holding an unlit welder still shows the same action, but cannot start it.
take("welder")
heat = assert(hint(p, window_target(), "heat_reinforced_glass"))
assert(not heat.available, "an unlit welder cannot heat the security screws")
assert(
    ui_controls.label_reference(heat.requirements[1].label, "pack")
        == "lunatic/tfs:ui.requirement.lit_welder",
    "the requirement specifies a lit tool"
)
assert(heat.requirements[1].count == 1, "the tool quantity is separate from its label")
t.use_self(p)
t.tick()
heat = assert(hint(p, window_target(), "heat_reinforced_glass"))
assert(heat.available, "a lit welder can begin reinforced-glass deconstruction")
click_window()
t.run_seconds(15.5)
assert(window_stage() == "heated", "the first rung is heated")
assert_window_look(3, 2, "rwindow-0", "a pane somebody has started on")

-- A player can either continue or repair from the first intermediate rung.
t.drop(p)
t.run_ticks(2)
assert(hint(p, window_target(), "remove_reinforced_glass_screws") ~= nil, "screwdriver continues the ladder")
assert(hint(p, window_target(), "repair_reinforced_glass") ~= nil, "welder repairs the ladder")

take("welder")
click_window()
t.run_ticks(5)
t.use_self(p)
t.tick()
t.run_seconds(15.0)
assert(window_stage() == "heated", "extinguishing the welder interrupts repair")

take("welder")
t.use_self(p)
t.tick()
click_window()
t.run_seconds(15.5)
assert(window_stage() == "reinforced", "the repair returns the secure pane")

-- One rung of the ladder, walked in the world: not finished a breath
-- early, finished a breath later, and wearing the picture its state is
-- supposed to wear the moment it lands. Each rung's cost is banked, so
-- the asymmetry at the bottom of this file is added up from durations
-- this walk proved rather than read off the content file.
local function step(tool: string, seconds: number, expected: string, from_x: number?, from_y: number?)
    if from_x ~= nil and from_y ~= nil then
        take_at(from_x, from_y, tool)
    else
        take(tool)
    end
    local was = window_stage()
    click_window()
    t.run_seconds(seconds - 0.2)
    assert(
        window_stage() == was,
        tool .. " is still working a breath short of " .. seconds .. " seconds"
    )
    t.run_seconds(0.7)
    assert(window_stage() == expected, tool .. " reaches " .. expected)
    local look = if expected == "bolted" then nil else "rwindow-0"
    assert_window_look(3, 2, look, expected)
    charged[was .. ">" .. expected] = seconds
end

local function choices(forward: string, reverse: string)
    t.drop(p)
    t.run_ticks(2)
    assert(hint(p, window_target(), forward) ~= nil, "next deconstruction tool: " .. forward)
    assert(hint(p, window_target(), reverse) ~= nil, "next repair tool: " .. reverse)
end

-- The repaired pane can start the same ladder again, and the next rung
-- remains discoverable after a screwdriver advances it.
step("welder", 15, "heated")
step("screwdriver", 5, "unscrewed")
t.drop(p)
t.run_ticks(2)
assert(hint(p, window_target(), "pry_reinforced_glass") ~= nil, "the crowbar continues the ladder")
assert(
    hint(p, window_target(), "replace_reinforced_glass_screws") ~= nil,
    "the screwdriver repairs the screw rung"
)

step("crowbar", 4, "popped")
choices("cut_reinforced_glass_bars", "reseat_reinforced_glass")
step("wirecutters", 2, "cut")
choices("unbolt_reinforced_glass", "weld_reinforced_glass_bars")

-- Every repair rung returns to a state whose next choices remain visible.
step("welder", 2, "popped")
step("crowbar", 4, "unscrewed")
step("screwdriver", 5, "heated")
choices("remove_reinforced_glass_screws", "repair_reinforced_glass")

step("screwdriver", 5, "unscrewed")
step("crowbar", 4, "popped")
step("wirecutters", 2, "cut")
step("wrench", 4, "bolted")
assert(t.item_at(3, 2, "rglass") ~= nil, "finishing recovers reinforced glass")
assert(hint(p, window_target(), "rebuild_reinforced_glass") ~= nil, "the empty grille explains how to rebuild")
-- Pick up the recovered sheets off (3, 2) so the bare grille tile is clear before reglazing.
step("rglass", 2, "reinforced", 3, 2)

-- The asymmetry, added up out of rungs this walk timed itself: fifteen
-- seconds of welding, five of unscrewing, four of prying, two of
-- cutting and four of unbolting to get a reinforced pane out (tg's
-- window.dm:577, 591, 604, 617 and 630 -- the `*_act_secondary` chain),
-- against two seconds to fit one (grille.dm:267). Thirty out, two in.
local out = charged["reinforced>heated"]
    + charged["heated>unscrewed"]
    + charged["unscrewed>popped"]
    + charged["popped>cut"]
    + charged["cut>bolted"]
local fit = charged["bolted>reinforced"]
assert(out == 30, "five tools and thirty seconds get a reinforced pane out, got " .. out)
assert(fit == 2, "two seconds fit one, got " .. fit)
assert(out >= 10 * fit, "taking one out costs ten times fitting it: " .. out .. " against " .. fit)

-- Glazing protects the grille underneath: wirecutters cannot cut `grille`
-- through `reinforced_window_pane`, and direct picking of `grille` is blocked.
take("wirecutters")
t.click_tile(p, 3, 2)
t.run_seconds(1.5)
local picked = pcall(t.click_component, p, 3, 2, assert(t.component_instance(3, 2, "grille")))
assert(not picked, "glazing blocks picking the grille component directly")
assert(
    composition.matches(3, 2, { "station_base", "floor_tiles", "grille", "reinforced_window_pane" }),
    "wirecutters cannot cut a grille while glazed"
)

-- The bay's other grille is bolted-down mesh with nothing in it. Plain
-- glass hangs a window pane over the same mesh in two seconds, leaving
-- the grille underneath.
assert_window_look(1, 2, nil, "an empty grille")
take_at(2, 1, "glass")
t.click_tile(p, 1, 2)
t.run_seconds(1.8)
assert(
    composition.matches(1, 2, { "station_base", "floor_tiles", "grille" }),
    "two seconds of fitting is two seconds"
)
t.run_seconds(0.7)
assert(
    composition.matches(1, 2, { "station_base", "floor_tiles", "grille", "window_pane" }),
    "the pane settles into the frame"
)
assert_window_look(1, 2, "window-0", "a glazed grille")
