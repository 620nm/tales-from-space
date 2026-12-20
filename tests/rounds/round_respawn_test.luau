-- Respawn eligibility across modes (`content/lib/rounds/respawn.luau`), split
-- from the hour-long shift clock walk (`tests/rounds/round_test.luau`).
local MAP = [==[(
    name: "respawn cell",
    legend: {
        ' ': (composition: (substrate: Named("space"))),
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
    },
    levels: [
        (
            rows: [
                "######",
                "#....#",
                "#....#",
                "######",
            ],
            structures: [(1, 1, "player_spawn"), (4, 1, "player_spawn")],
        ),
    ],
    roof: [
        "......",
        "......",
        "......",
        "......",
    ],
)]==]

-- A crewman the pack calls dead may leave the body behind. The corpse
-- stays aboard; the session goes back to the board as somebody new and
-- takes whatever job is still open.
t.world(MAP, 0)
local dead = t.join("assistant")
t.set_health(dead, { oxy = 500 })
assert(assert(t.body(dead)).animate == false, "the precondition is a body nobody can steer")
t.respawn(dead)
t.ui_press(dead, "job/engineer")
t.run_ticks(1)
assert(assert(t.body(dead)).animate, "the session steers a living body again")
assert(t.worn(dead).id == "id_engineering", "wearing the kit of the job it just picked")
assert(#t.ledger_rows("ReturnedToLobby") == 1, "one abandonment, attributed")
assert(#t.ledger_rows("Respawned") == 0, "a persistent mode never swaps one body for the next")

-- ...and neither a living nor a soft-crit crewman may leave under
-- `space_station`'s `inanimate` policy. The offer is the mode's
-- `round.respawn` transform, and the claim is revalidated where it lands.
local alive = t.join("medic")
local body = t.body_id(alive)
t.respawn(alive)
assert(t.body_id(alive) == body, "a living crewman cannot walk out of their body")
assert(#t.ledger_rows("ReturnedToLobby") == 1, "and leaves no second row behind")

t.set_health(alive, { brute = 100 })
local crit_state = assert(t.body(alive))
assert(crit_state.label == "Critical" and crit_state.animate, "soft crit is Critical and animate")
t.respawn(alive)
assert(t.body_id(alive) == body, "inanimate policy withholds respawn during soft crit")
assert(#t.ledger_rows("ReturnedToLobby") == 1, "soft crit leaves no second abandonment row")

-- Free Build binds `uncontrollable`: living and faint are denied, while
-- soft-crit and dead both swap into a fresh body immediately.
t.world(MAP, 0, "free_build")
local builder = t.join()
local first_builder = t.body_id(builder)
t.respawn(builder)
assert(t.body_id(builder) == first_builder, "a living builder cannot respawn")
assert(#t.ledger_rows("Respawned") == 0, "living builder leaves no Respawned row")

t.set_health(builder, { oxy = 60 })
local faint_builder = assert(t.body(builder))
assert(
    faint_builder.label == "Unconscious" and not faint_builder.controllable and faint_builder.animate,
    "faint crosses unconscious, not crit"
)
t.respawn(builder)
assert(t.body_id(builder) == first_builder, "faint is not an offer to abandon the body")
assert(#t.ledger_rows("Respawned") == 0, "faint leaves no Respawned row")

t.set_health(builder, { oxy = 0, brute = 100 })
local crit_builder = assert(t.body(builder))
assert(crit_builder.label == "Critical" and crit_builder.animate, "builder enters soft crit")
t.respawn(builder)
local second_builder = t.body_id(builder)
assert(second_builder ~= first_builder, "uncontrollable policy allows respawn from soft crit")
assert(assert(t.body(builder)).controllable and assert(t.body(builder)).animate, "fresh builder is alive")
assert(#t.ledger_rows("Respawned") == 1, "soft-crit respawn records one Respawned row")

t.set_health(builder, { oxy = 500 })
assert(assert(t.body(builder)).animate == false, "builder dies")
t.respawn(builder)
assert(t.body_id(builder) ~= second_builder, "uncontrollable policy allows respawn from death")
assert(#t.ledger_rows("Respawned") == 2, "dead respawn records a second Respawned row")

-- Verify all three pack respawn policies directly on `lib/rounds/respawn.luau`,
-- including `never`, which refuses even a stopped body.
local respawn_policy = t.content_module("rounds/respawn") :: any
local states = {
    { controllable = true, animate = true, inanimate = false, uncontrollable = false, never = false },
    { controllable = false, animate = true, inanimate = false, uncontrollable = true, never = false },
    { controllable = false, animate = false, inanimate = true, uncontrollable = true, never = false },
}
for _, row in states do
    local ev = { controllable = row.controllable, animate = row.animate }
    assert(respawn_policy.allows("inanimate", ev) == row.inanimate, "inanimate matches truth table")
    assert(
        respawn_policy.allows("uncontrollable", ev) == row.uncontrollable,
        "uncontrollable matches truth table"
    )
    assert(respawn_policy.allows("never", ev) == row.never, "never denies every state")
end
local registered_handler: ((any) -> { allowed: boolean })? = nil
respawn_policy.install({
    handle = function(_self: any, anchor: string, opts: any, fn: (any) -> { allowed: boolean })
        assert(anchor == "round.respawn", "binds round.respawn")
        assert(opts.kind == "transform" and opts.route == "lifecycle", "lifecycle transform")
        registered_handler = fn
    end,
}, "never")
assert(registered_handler ~= nil, "install registered a handler")
assert(
    registered_handler({ controllable = false, animate = false }).allowed == false,
    "installed never handler denies a dead body"
)
