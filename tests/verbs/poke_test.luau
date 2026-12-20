-- An empty hand at a crewman pokes them.
--
-- The human body plan's `attack.swing` handler (`content/bodies/human.luau`)
-- answers a swing nothing else claims, standing in for tg's help-intent touch
-- on another mob (code/_onclick/click.dm, the unarmed branch). The sentence
-- and its `lunatic/tfs:poked` row are the whole contract.

local ARENA = [==[(
    name: "corridor",
    legend: { ' ': (composition: (substrate: Named("space"))), '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])), '#': (composition: (components: [(component: "station_base"), (component: "wall")])) },
    levels: [
        (
            rows: [ "#####", "#...#", "#####" ],
            structures: [
                (1, 1, "player_spawn", { "jobs": "assistant" }),
                (2, 1, "player_spawn", { "jobs": "engineer" }),
            ],
        ),
    ],
    roof: [
        ".....",
        ".....",
        ".....",
    ],
)]==]

local function said(who: number, needle: string)
    return (" " .. table.concat(t.messages(who), " || ") .. " "):find(needle, 1, true) ~= nil
end

t.world(ARENA, 0)
local poker = t.join("assistant")
local crewman = t.join("engineer")
t.run_ticks(3)
-- One drop empties the working hand, whatever a job started it with.
if t.hands(poker).held ~= nil then
    t.drop(poker)
    t.tick()
end
assert(t.hands(poker).held == nil, "the poker's working hand is empty")
t.messages(poker)
local before = #t.ledger_rows("lunatic/tfs:poked")

t.click(poker, 2, 1, t.body_target(poker, crewman))
t.run_ticks(2)
assert(said(poker, "You poke"), "the empty hand pokes the crewman it named")
assert(#t.ledger_rows("lunatic/tfs:poked") == before + 1, "and the poke is on the record")
