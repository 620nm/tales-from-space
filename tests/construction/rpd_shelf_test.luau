-- The RPD offers its breakdown by the `pipe_part` tag, and its use handler
-- breaks down what its shelf lists, so a shelf item without the tag could be
-- built and never offered back. The shelf is the roster: every row is walked,
-- each on a tile of its own since a pile shows only its top item.
local clock = require("@helpers/clock")
local composition = require("@helpers/composition")
local ui_controls = require("@helpers/ui_controls")
local wire_tile = require("@helpers/wire_tile")

local shelf = t.content_module("rpd_shelf")
local recipes = shelf.recipes :: {
    { item: string, structure: string?, conduit_kind: string?, underfloor: boolean? }
}
assert(#recipes >= 12, "the whole shelf")

local item_rows: { string } = { `(1, 1, "rpd"),` }
local conduit_rows: { string } = {}
for index, recipe in recipes do
    item_rows[#item_rows + 1] = `({index + 1}, 1, "{recipe.item}"),`
    if recipe.structure == "meter" then
        conduit_rows[#conduit_rows + 1] =
            `(x: {index + 1}, y: 2, conduit: "pipe", channel: "l3", kind: "standard", facing: 15),`
    end
end
local items = table.concat(item_rows)
local conduits = table.concat(conduit_rows)
local wall = string.rep("#", #recipes + 3)
local roof = string.rep("o", #recipes + 3)

t.world(
    [==[(
    name: "rpd shelf",
    environment: (gravity_m_s2: Exact(9.80665)),
    legend: {
        'o': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        'c': (composition: (substrate: Named("ground"), components: [(component: "catwalk")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
    },
    levels: [
        (
            rows: [
                "]==] .. wall .. [==[",
                "#]==] .. string.rep("o", #recipes + 1) .. [==[#",
                "#]==] .. string.rep("c", #recipes + 1) .. [==[#",
                "]==] .. wall .. [==[",
            ],
            structures: [(1, 1, "player_spawn")],
            items: []==] .. items .. [==[],
            conduits: []==] .. conduits .. [==[],
        ),
    ],
    roof: [
        "]==] .. roof .. [==[",
        "]==] .. roof .. [==[",
        "]==] .. roof .. [==[",
        "]==] .. roof .. [==[",
    ],
)]==],
    7
)

local p = t.join()
t.tick()
t.click(p, 1, 1, assert(t.target_at(p, 1, 1, "rpd")))
t.run_ticks(2)
assert(t.hands(p).held == "rpd", "the RPD is in hand")

for index, recipe in recipes do
    local item = assert(t.target_at(p, index + 1, 1, recipe.item), recipe.item .. " lies on its tile")
    local offered = false
    for _, action in t.action_hints(p, item) do
        offered = offered or action.id == "disassemble"
    end
    assert(offered, recipe.item .. " on the shelf carries the pipe_part tag")
    t.move(p, "east")
    t.run_ticks(5)
end

local function offers_build(target: SpecActionTarget): boolean
    for _, action in t.action_hints(p, target) do
        if action.id == "build_pipe" then
            return true
        end
    end
    return false
end

-- Every shelf entry's subfloor vs over-tile classification agrees with
-- whether Build mode offers `build_pipe` on covered floor tiles, and every
-- shelf entry offers `build_pipe` on catwalks (both bars and open gaps).
t.use_self(p)
t.tick()
local deck = composition.deck_target(#recipes + 1, 1)
local catwalk_bars: SpecActionTarget = {
    Component = {
        tile = wire_tile.at(#recipes + 1, 2),
        instance = assert(t.component_instance(#recipes + 1, 2, "catwalk")),
    },
}
local catwalk_gap: SpecActionTarget = { Turf = wire_tile.at(#recipes + 1, 2) }
for index, recipe in recipes do
    ui_controls.press(p, "/dial/recipe/" .. tostring(index - 1))
    t.run_seconds(0.6)
    local subfloor = recipe.conduit_kind ~= nil or recipe.underfloor == true
    assert(
        offers_build(deck) == (not subfloor),
        recipe.item .. " covered-floor offer mismatch (subfloor=" .. tostring(subfloor) .. ")"
    )
    assert(offers_build(catwalk_bars), recipe.item .. " offers build_pipe on catwalk bars")
    assert(offers_build(catwalk_gap), recipe.item .. " offers build_pipe through catwalk gap")
end

-- Every piping fixture on the shelf builds directly onto a catwalk tile.
local build_ticks = clock.deadline_ticks(0.4) + 4
for index = #recipes, 1, -1 do
    local recipe = recipes[index]
    local structure = recipe.structure
    if structure ~= nil then
        ui_controls.press(p, "/dial/recipe/" .. tostring(index - 1))
        t.tick()
        local x = index + 1
        t.click_component(p, x, 2, assert(t.component_instance(x, 2, "catwalk")))
        t.run_ticks(build_ticks)
        local built = t.structure_at(x, 2)
        assert(
            built ~= nil and built.id == structure,
            structure .. " builds onto a catwalk via the RPD"
        )
    end
    if index > 1 then
        t.move(p, "west")
        t.run_ticks(5)
    end
end
