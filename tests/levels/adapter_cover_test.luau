local composition = require("@helpers/composition")
local conduit_channels = require("@helpers/conduit_channels")
local deck = require("@helpers/deck_adapter")
local wire_tile = require("@helpers/wire_tile")

local function adapter_world(kind: string): ()
    local conduits = deck.runs(3, 2, kind, 8) .. deck.runs(2, 2, nil, 4)
    -- A normal cable beside the adapter is the unrelated click target.
    conduits ..= '(x: 2, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 8),'

    t.world(
        [==[(
        name: "deck adapter cover",
        needs: ["gravity"],
        legend: {
            ' ': (composition: (substrate: Named("space"))),
            '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
            '.': (composition: (components: [(component: "station_base")])),
        },
        levels: [
            (
                rows: [
                    "#####",
                    "#...#",
                    "#...#",
                    "#####",
                ],
                structures: [(2, 2, "player_spawn")],
                items: [(2, 2, "floor_tile"), (2, 2, "crowbar"), (2, 2, "rod")],
                conduits: []==]
            .. conduits
            .. [==[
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
end

local function seen_conduit(
    rows: { SpecSeenCompositionRow },
    instance: number
): SpecSeenCompositionRow?
    for _, row in rows do
        if row.kind == "conduit" and row.instance == instance then
            return row
        end
    end
    return nil
end

local function primary_build(player: number, target: SpecActionTarget): SpecActionDescriptor
    for _, action in t.action_hints(player, target) do
        if action.gesture == "primary" and action.available and action.group == "action" then
            return action
        end
    end
    error("the exposed floor should advertise its material action")
end

local function assert_cover_hint(player: number, instance: number): ()
    local tile = wire_tile.at(3, 2)
    local base = assert(t.component_instance(3, 2, "station_base"))
    local direct = primary_build(player, { Component = { tile = tile, instance = base } })
    local fitting = primary_build(player, conduit_channels.target(3, 2, "pipe", "l1", instance))
    assert(fitting.id == direct.id, "the fitting offers the station base's own construction step")
end

local function assert_visible(player: number, instance: number, kind: string): ()
    local seen: { [number]: boolean } = {}
    for _, row in t.seen_composition(player, 3, 2) do
        if row.kind == "conduit" then
            assert(row.instance == instance and row.appearance and row.pickable, "one visible, pickable fitting")
            -- Deck and overhang use 0–19. The Spine's cable tips use 26–28.
            local tip = kind == "spine" and row.part >= 26 and row.part <= 28
            assert(not seen[row.part] and (row.part <= 19 or tip), "no duplicate or stray parts")
            seen[row.part] = true
            local prefix = "deck_" .. kind .. "_"
            assert(string.sub(row.sprite, 1, #prefix) == prefix, "every part belongs to this fitting")
        end
    end
    for part = 0, (if kind == "spine" then 19 else 9) do
        assert(seen[part], "the connected fitting includes part " .. part)
    end
    if kind == "spine" then
        assert(seen[26] and seen[27] and seen[28], "all three connected cables have copper tips")
    end
end

local function assert_covered_surface(player: number, sprite: string): ()
    local floor = false
    for _, row in t.seen_composition(player, 3, 2) do
        assert(row.kind ~= "conduit", "the covered floor discloses no fitting, including overhangs")
        if row.kind == "component" and row.sprite == sprite then
            floor = row.appearance and row.pickable
        end
    end
    assert(floor, "the cover remains visible and clickable")
end

for _, kind in { "spine", "hatch" } do
    adapter_world(kind)
    local player = t.join()
    t.tick()

    local player_x, player_y = t.pos(player)
    assert(player_x == 2 and player_y == 2, "the player stands beside the fitting")

    local tile = assert(t.target_at(player, 2, 2, "floor_tile"), "a floor tile is underfoot")
    local tiles_before = t.stack_count(tile)
    assert(tiles_before > 1, "the held stack can prove that only one tile is spent")
    t.click(player, 2, 2, tile)
    t.run_ticks(2)
    assert(t.hands(player).held == "floor_tile", "the player holds floor tiles")

    local instances: { number } = {}
    for index, endpoint in deck.members do
        instances[index] = assert(
            t.conduit_instance(3, 2, endpoint.conduit, endpoint.channel),
            "the adapter retains " .. endpoint.conduit .. " " .. endpoint.channel
        )
    end

    assert(t.conduit_exposed(3, 2, "pipe") == true, "bare station base exposes its pipe")
    assert(t.conduit_exposed(3, 2, "power") == true, "bare station base exposes its power")
    local primary = assert(t.conduit_instance(3, 2, "pipe", "l1"))
    assert_visible(player, primary, kind)
    assert_cover_hint(player, primary)

    -- A floor tile aimed at an ordinary cable elsewhere does not arm the
    -- adapter cover action or spend another tile.
    local unrelated = assert(t.conduit_instance(2, 1, "power", "l1"))
    local unrelated_row = seen_conduit(t.seen_composition(player, 2, 1), unrelated)
    assert(
        unrelated_row ~= nil and unrelated_row.appearance and unrelated_row.pickable,
        "the unrelated cable is a real visible target"
    )
    local unrelated_starts = #t.ledger_rows("DoAfterStarted")
    t.click_conduit(player, 2, 1, unrelated)
    t.run_seconds(0.6)
    assert(composition.matches(2, 1, { "station_base" }), "the ordinary cable stays uncovered")
    assert(t.stack_count(tile) == tiles_before, "the unrelated click spends no tile")
    assert(
        #t.ledger_rows("DoAfterStarted") == unrelated_starts,
        "the unrelated cable starts no tile work"
    )
    assert(
        t.conduit_instance(2, 1, "power", "l1") == unrelated,
        "the unrelated cable is unchanged"
    )

    t.click_conduit(player, 3, 2, primary)
    t.run_seconds(0.45)
    assert(
        composition.matches(3, 2, { "station_base" }),
        "the adapter is still uncovered before the normal half-second finishes"
    )
    assert(t.stack_count(tile) == tiles_before, "the tile is not spent before completion")

    t.run_seconds(0.05)
    assert(
        composition.matches(3, 2, { "station_base", "floor_tiles" }),
        "the held tile covers the adapter after 0.5 seconds"
    )
    assert(t.hands(player).held == "floor_tile", "the remaining stack stays in hand")
    assert(t.stack_count(tile) == tiles_before - 1, "covering spends exactly one tile")

    assert_covered_surface(player, "floor")
    assert(t.conduit_exposed(3, 2, "pipe") == false, "the cover conceals every pipe run")
    assert(t.conduit_exposed(3, 2, "power") == false, "the cover conceals every power run")
    for index, endpoint in deck.members do
        assert(
            t.conduit_instance(3, 2, endpoint.conduit, endpoint.channel) == instances[index],
            "covering preserves " .. endpoint.conduit .. " " .. endpoint.channel
        )
    end

    local starts_under_cover = #t.ledger_rows("DoAfterStarted")
    local selected = pcall(function()
        t.click_conduit(player, 3, 2, primary)
    end)
    assert(not selected, "the covered adapter target cannot be picked through the floor")
    assert(
        #t.ledger_rows("DoAfterStarted") == starts_under_cover,
        "the hidden endpoint starts no additional work"
    )
    assert(t.stack_count(tile) == tiles_before - 1, "the hidden click wastes no second tile")
    assert(#t.ledger_rows("ConduitRemoved") == 0, "covering leaves every conduit installed")

    t.drop(player)
    t.run_ticks(2)
    t.click(player, 2, 2, assert(t.target_at(player, 2, 2, "crowbar")))
    t.run_ticks(2)
    assert(t.hands(player).held == "crowbar", "the crowbar is ready")
    t.click_tile(player, 3, 2)
    t.tick()

    assert(composition.matches(3, 2, { "station_base" }), "the crowbar lifts only the floor")
    local refund = assert(t.target_at(player, 3, 2, "floor_tile"), "the cover refunds its tile")
    assert(t.stack_count(refund) == 1, "the crowbar returns exactly one floor tile")
    assert(t.conduit_exposed(3, 2, "pipe") == true, "prying exposes the same pipe again")
    assert(t.conduit_exposed(3, 2, "power") == true, "prying exposes the same power again")
    for index, endpoint in deck.members do
        assert(
            t.conduit_instance(3, 2, endpoint.conduit, endpoint.channel) == instances[index],
            "prying preserves " .. endpoint.conduit .. " " .. endpoint.channel
        )
    end
    assert_visible(player, primary, kind)
end

-- Rods use the same station-base target but keep their own cost and delay.
adapter_world("spine")
local builder = t.join()
t.tick()
local rods = assert(t.target_at(builder, 2, 2, "rod"))
t.click(builder, 2, 2, rods)
t.run_ticks(2)
local before = t.stack_count(rods)
local fitting = assert(t.conduit_instance(3, 2, "pipe", "l1"))
assert_cover_hint(builder, fitting)
t.click_conduit(builder, 3, 2, fitting)
t.run_seconds(2.9)
assert(t.stack_count(rods) == before, "reinforcing waits for the full three seconds")
t.run_seconds(0.2)
assert(t.stack_count(rods) == before - 2, "reinforcing spends two rods")
assert(composition.matches(3, 2, { "station_base", "reinforcement" }), "the reinforcement seats on the base")
assert_covered_surface(builder, "reinforced_floor")
