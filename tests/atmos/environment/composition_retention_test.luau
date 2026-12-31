local composition = require("@helpers/composition")
local conduit_channels = require("@helpers/conduit_channels")
local ui_controls = require("@helpers/ui_controls")

-- One station drawing is exercised under both kinds of sky. Only the
-- environment differs: the authored composition and conduit rows do not get a
-- second fixture for terrestrial play. An omitted substrate in space is an open
-- hole, so the space drawing names space under the deck it builds; on land the
-- omitted tile stands on the ground the environment generates (its floor, never
-- the tile's own substrate).
local STATION = [==[(
    name: "composition retention",
    legend: {
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        'g': (composition: (components: [])),
        'b': (composition: (components: [(component: "station_base")])),
        'e': (composition: (substrate: Named("space"), components: [(component: "station_base")])),
        'n': (composition: (components: [(component: "station_base")])),
    },
    levels: [
        (
            rows: [
                "#########",
                "#.gben..#",
                "#.......#",
                "#########",
            ],
            structures: [(1, 1, "player_spawn")],
            items: [(1, 1, "floor_tile"), (1, 2, "crowbar"), (2, 2, "welder")],
            conduits: [
                (x: 5, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 5, y: 1, conduit: "pipe", channel: "l4", kind: "standard", facing: 15),
            ],
        ),
    ],
    roof: [
        ".........",
        ".........",
        ".........",
        ".........",
    ],
)]==]

local SPACE_STATION = STATION:gsub(
    "'g': %(composition: %(components",
    "'g': (composition: (substrate: Named(\"space\"), components"
)

local TERRESTRIAL_STATION = STATION:gsub(
    'name: "composition retention",',
    'name: "terrestrial composition retention", needs: ["gravity"],'
        .. ' environment: (kind: Exact(terrestrial), surface_temperature_k: Exact(259.15)),'
)

local function assert_retained(
    x: number,
    y: number,
    authored: string?,
    resolved: string?,
    exposed: boolean
)
    local tile = assert(t.composition(x, y))
    assert(tile.substrate == authored, "authored substrate provenance is retained")
    assert(
        tile.resolved_substrate == resolved,
        "the resolved substrate is the effective one: expected " .. tostring(resolved) .. ", got " .. tostring(tile.resolved_substrate)
    )
    assert(
        t.exposed(x, y) == exposed,
        ("derived exposure at (%d,%d): expected %s, got %s"):format(x, y, tostring(exposed), tostring(t.exposed(x, y)))
    )
    return tile
end

local function take(player: number, id: string)
    for y = 0, 3 do
        for x = 0, 8 do
            local target = t.target_at(player, x, y, id)
            if target ~= nil then
                t.click(player, x, y, target)
                t.run_ticks(2)
                if t.hands(player).held == id then
                    return
                end
            end
        end
    end
    error("the player could not take " .. id)
end

-- `built` is the build tile's authored substrate, `inherited` the effective
-- substrate an omitted one resolves to (the floor of the generated block
-- under the tile; none in space), `floor` the substrate sprite a player sees
-- there once the deck is gone.
local function exercise(
    map: string,
    expected_kind: string,
    built: string?,
    inherited: string?,
    recipe: string,
    floor: string?
)
    t.world(map, 7, "free_build")
    local environment = t.environment()
    assert(environment.kind == expected_kind, "the map uses the requested environment profile")

    -- Under the roof cap, an unsealed bare floor is exposed only in space
    -- (where `beyond.below` is empty); on land the roof cap keeps it enclosed.
    local bare_exposed = expected_kind == "space"

    -- The omitted value stays omitted while its selected environment changes;
    -- an authored space substrate remains an explicit override on land too.
    assert_retained(2, 1, built, built or inherited, bare_exposed)
    assert_retained(3, 1, nil, inherited, false)
    assert_retained(4, 1, "space", "space", false)
    assert(composition.matches(5, 1, { "station_base" }), "the conduit deck starts complete")
    local power = assert(t.conduit_instance(5, 1, "power", "l2"))
    local pipe = assert(t.conduit_instance(5, 1, "pipe", "l4"))
    assert(conduit_channels.at(5, 1, "power") == "l2", "the authored power channel is present")
    assert(conduit_channels.at(5, 1, "pipe") == "l4", "the authored pipe channel is present")

    -- Let the pre-existing breach at (2, 1) vent before the builder arrives so
    -- later deconstruction of (3, 1) does not gust the builder off (4, 1).
    if expected_kind == "space" then
        t.run_seconds(6)
    end
    local player = t.join()
    t.tick()
    local sx, sy = t.pos(player)
    assert(sx == 1 and sy == 1, "the spawn marker seats the builder at the map marker")

    -- Build the ordinary deck through the disclosed build window. The item
    -- owns the same floor transition that a player would use in either sky.
    take(player, "floor_tile")
    ui_controls.build(player, "floor_tile", recipe, 2, 1)
    t.run_seconds(2)
    assert(composition.matches(2, 1, { "station_base" }), "the ordinary base is built: " .. table.concat(t.messages(player), " | ") .. " / " .. composition.describe(2, 1))
    local base = assert(t.component_instance(2, 1, "station_base"))
    assert_retained(2, 1, built, built or inherited, false)
    ui_controls.build(player, "floor_tile", "plating", 2, 1)
    t.run_seconds(1)
    assert(composition.matches(2, 1, { "station_base", "floor_tiles" }), "the floor cover is built")
    assert(t.component_instance(2, 1, "station_base") == base, "floor construction keeps the base identity")
    assert_retained(2, 1, built, built or inherited, false)

    -- The crowbar is the real deconstruction transition; the retained base
    -- and substrate provenance survive it.
    t.drop(player)
    t.run_ticks(2)
    take(player, "crowbar")
    composition.click_deck(player, 2, 1)
    t.tick()
    assert(composition.matches(2, 1, { "station_base" }), "floor deconstruction leaves the base")
    assert(t.component_instance(2, 1, "station_base") == base, "floor removal keeps the base identity")
    assert_retained(2, 1, built, built or inherited, false)

    -- Open catwalk floor is a declared composition preset. Its frame is then
    -- removed by the same ordinary crowbar transition as floor tiles.
    assert(t.set_composition(2, 1, "catwalk_floor_open"), "the declared open catwalk preset is available")
    t.tick()
    assert(composition.matches(2, 1, { "station_base", "catwalk_floor_iron_open" }), "the open catwalk floor is installed")
    local catwalk_base = assert(t.component_instance(2, 1, "station_base"))
    assert_retained(2, 1, built, built or inherited, false)
    composition.click_deck(player, 2, 1)
    t.tick()
    assert(composition.matches(2, 1, { "station_base" }), "catwalk floor deconstruction leaves the base")
    assert(t.component_instance(2, 1, "station_base") == catwalk_base, "catwalk floor removal keeps the base identity")
    assert_retained(2, 1, built, built or inherited, false)

    -- Removing the station base exposes the retained substrate, including an
    -- inherited one, without inventing an override or disturbing the roof cap.
    t.drop(player)
    t.run_ticks(2)
    t.move(player, "south")
    t.run_ticks(5)
    t.move(player, "east")
    t.run_ticks(5)
    take(player, "welder")
    t.use_self(player)
    t.tick()
    t.move(player, "north")
    t.run_ticks(5)
    t.move(player, "east")
    t.run_ticks(5)
    t.move(player, "east")
    t.run_ticks(5)
    t.click_component(player, 3, 1, assert(t.component_instance(3, 1, "station_base")))
    t.run_seconds(4.5)
    local opened = assert(t.composition(3, 1))
    assert(#opened.components == 0, "base removal leaves the tile bare")
    assert_retained(3, 1, nil, inherited, bare_exposed)
    local seen = composition.seen_sprites(player, 3, 1)
    assert(seen.substrates[1] == floor, "the bare tile shows " .. tostring(floor) .. ", got " .. tostring(seen.substrates[1]))

    t.move(player, "east")
    t.run_ticks(5)
    t.click_component(player, 4, 1, assert(t.component_instance(4, 1, "station_base")))
    t.run_seconds(4.5)
    assert(composition.bare(4, 1, "space"), "base removal exposes the explicit substrate")
    assert_retained(4, 1, "space", "space", bare_exposed)
    assert(t.is_breached(4, 1), "the explicit space substrate owns the boundary")

    -- Floor edits retain the top-plane roof cap above them; opening and
    -- re-plating the roof cap toggles exposure without disturbing the floor.
    for x = 2, 4 do
        local roof = assert(t.roof_composition(x, 1), "roof cap survives floor edits")
        assert(#roof.components == 2, "authored roof cap components remain intact")
    end
    assert(t.set_roof_composition(2, 1, "open"), "opening the roof cap exposes the plated deck")
    assert_retained(2, 1, built, built or inherited, true)
    assert(composition.matches(2, 1, { "station_base" }), "opening roof cap preserves the floor deck")
    assert(t.set_roof_composition(2, 1, "plating"), "re-plating the roof cap seals the deck again")
    assert_retained(2, 1, built, built or inherited, false)
    assert(composition.matches(2, 1, { "station_base" }), "re-plating roof cap preserves the floor deck")

    -- Composition edits do not touch authored conduit identity or channel
    -- names on a neighboring tile.
    assert(t.conduit_instance(5, 1, "power", "l2") == power, "the power instance survives composition edits")
    assert(t.conduit_instance(5, 1, "pipe", "l4") == pipe, "the pipe instance survives composition edits")
    assert(conduit_channels.at(5, 1, "power") == "l2", "power authoring remains named")
    assert(conduit_channels.at(5, 1, "pipe") == "l4", "pipe authoring remains named")
end

exercise(SPACE_STATION, "space", "space", nil, "space", nil)
exercise(TERRESTRIAL_STATION, "terrestrial", nil, "ice_floor", "ice_floor", "ice_floor-0")

-- The spec harness intentionally exposes composition/conduit reads and
-- `t.world`, but no live map-export query. Server map-export tests cover the
-- export/reload serialization seam; this acceptance spec keeps its checks on
-- player actions and declared content transitions instead of manufacturing a
-- supposedly live exported document.
