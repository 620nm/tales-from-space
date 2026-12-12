local composition = require("@helpers/composition")

-- A crowbar pries up each of the four glass floors for its tile, instantly,
-- and leaves plating, not a hole: tg glass floors are ordinary floors with
-- a `floor_tile` (glass.dm:16,74,92,108), so `crowbar_act` -> `pry_tile` ->
-- `remove_tile` -> `make_plating` applies (floor.dm:144-174, :110-111).
-- Without a crowbar nothing happens. Laying a glass tile back is not ported.

local BASEMENT = -1
local GROUND = 0
local PRY_SAY = "You pry up the glass floor tile."

local function has(list: { string }, want: string): boolean
    for _, v in ipairs(list) do
        if v == want then
            return true
        end
    end
    return false
end

type GlassFloor = { x: number, component: string, tile: string }
local floors: { GlassFloor } = {
    { x = 2, component = "glass_floor", tile = "glass_tile" },
    { x = 3, component = "reinforced_glass_floor", tile = "reinforced_glass_tile" },
    { x = 4, component = "lead_glass_floor", tile = "lead_glass_tile" },
    { x = 5, component = "reinforced_lead_glass_floor", tile = "reinforced_lead_glass_tile" },
}

t.world(
    [==[(
    name: "glass floors",
    needs: ["gravity"],
    levels_below_ground: 1,
    environment: (kind: Exact(terrestrial), gravity_m_s2: Exact(9.80665), surface_temperature_k: Exact(259.15)),
    legend: {
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        'g': (composition: (substrate: Open, components: [(component: "glass_floor")])),
        'r': (composition: (substrate: Open, components: [(component: "reinforced_glass_floor")])),
        'l': (composition: (substrate: Open, components: [(component: "lead_glass_floor")])),
        'm': (composition: (substrate: Open, components: [(component: "reinforced_lead_glass_floor")])),
        'R': (composition: (components: [(component: "rock")])),
    },
    levels: [
        (
            rows: [
                "RRRRRRRR",
                "RRRRRRRR",
                "RRRRRRRR",
            ],
            structures: [],
        ),
        (
            rows: [
                "########",
                "#.grlm.#",
                "########",
            ],
            items: [(1, 1, "crowbar")],
            structures: [(1, 1, "player_spawn")],
        ),
    ],
)]==],
    0,
    "free_build"
)

local p = t.join()
t.run_ticks(4)

-- A bare hand beside the nearest floor does nothing to it.
t.click_component(p, 2, 1, assert(t.component_instance(2, 1, "glass_floor")))
t.tick()
assert(composition.matches(2, 1, { "glass_floor" }), "a bare hand leaves the glass floor alone")
assert(not has(t.items_at(2, 1, GROUND), "glass_tile"), "and no tile comes of it")

t.click(p, 1, 1, assert(t.target_at(p, 1, 1, "crowbar"))) -- the crowbar is underfoot
t.tick()
assert(t.hands(p).held == "crowbar", "the crowbar is in hand")

local function walk_east()
    t.move(p, "east")
    t.run_ticks(5) -- MOVE_COOLDOWN_TICKS, one step per press
end

for index, floor in ipairs(floors) do
    assert(#t.seen_composition(p, floor.x, 1, BASEMENT) > 0, floor.component .. " shows the basement")
    t.sounds(p) -- clear earlier traffic
    t.messages(p)
    t.click_component(p, floor.x, 1, assert(t.component_instance(floor.x, 1, floor.component)))
    t.tick()
    assert(
        composition.matches(floor.x, 1, { "station_base" }),
        floor.component .. " pries up to plating: " .. composition.describe(floor.x, 1)
    )
    assert(has(t.items_at(floor.x, 1, GROUND), floor.tile), floor.tile .. " is refunded where the floor lay")
    assert(
        t.stack_count(assert(t.target_at(p, floor.x, 1, floor.tile))) == 1,
        "exactly one tile comes up (floor.dm:179-182)"
    )
    assert(has(t.messages(p), PRY_SAY), "and the narration says so")
    assert(has(t.sounds(p), "crowbar"), "with the crowbar's quick pop")
    assert(#t.seen_composition(p, floor.x, 1, BASEMENT) == 0, "the plating hides the basement")
    if index < #floors then
        walk_east() -- onto the plating just laid bare, in reach of the next floor
    end
end

assert(#t.ledger_rows("level_changed") == 0, "nobody fell: plating holds, a hole would not")

-- Adjacent texels over the same wrench. (11, 15) sees through both panes.
-- At (12, 15) the reinforcing rib catches the crowbar instead.
local PANE_X = 3
local PANE_Y = 1

t.world(
    [==[(
    name: "stacked glass floor picks",
    needs: ["gravity"],
    levels_below_ground: 2,
    environment: (kind: Exact(terrestrial), gravity_m_s2: Exact(9.80665), surface_temperature_k: Exact(259.15)),
    legend: {
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        'g': (composition: (substrate: Open, components: [(component: "glass_floor")])),
        'r': (composition: (substrate: Open, components: [(component: "reinforced_glass_floor")])),
    },
    levels: [
        (
            rows: ["#####", "#...#", "#####"],
            items: [(3, 1, "wrench")],
            structures: [],
        ),
        (
            rows: ["#####", "#..g#", "#####"],
            structures: [],
        ),
        (
            rows: ["#####", "#..r#", "#####"],
            items: [(2, 1, "crowbar")],
            structures: [(2, 1, "player_spawn")],
        ),
    ],
)]==],
    0,
    "free_build"
)

local picker = t.join()
t.run_ticks(4)

local wrench = assert(
    t.target_at(picker, PANE_X, PANE_Y, "name:wrench", -2),
    "the wrench's exact name is disclosed through both panes"
)
local look = assert(t.examine(picker, PANE_X, PANE_Y, wrench), "examine the wrench through both panes")
assert(look.title == "wrench", "the disclosed tool name is exact: " .. look.title)

local refused_before_take = #t.ledger_rows("claim_refused")
t.click(picker, PANE_X, PANE_Y, wrench, -4, 1)
t.run_ticks(2)
assert(t.hands(picker).held == nil, "sight through the panes does not grant hand reach")
local refusals = t.ledger_rows("claim_refused")
assert(#refusals > refused_before_take, "the cross-level take is refused")
local reason = refusals[#refusals].why
assert(reason == "off_level_reach", "the pane still blocks the hand: " .. tostring(reason))

local held_crowbar = assert(t.target_at(picker, 2, 1, "name:crowbar"), "the crowbar at the spawn")
t.click(picker, 2, 1, held_crowbar)
t.run_ticks(2)
assert(t.hands(picker).held == "crowbar", "the crowbar is ready to pry the reinforced pane")

t.click_tile(picker, PANE_X, PANE_Y, -3, 1)
t.run_ticks(2)
assert(composition.matches(PANE_X, PANE_Y, { "station_base" }), "the rib click pries the reinforced pane")
assert(has(t.items_at(PANE_X, PANE_Y, GROUND), "reinforced_glass_tile"), "the clicked pane drops its tile")
