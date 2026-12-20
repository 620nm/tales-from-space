local composition = require("@helpers/composition")

-- The station's own count of the fires it had, driven entirely by the
-- matter kernel's edges. Nothing in `main.luau` decides that a fire
-- starts or stops: the authored plasma rules and the physics do, and
-- `matter.ignition.done` / `matter.extinguished.done` are how content
-- hears about it after the fact.
t.world(
    [==[(
    name: "fire watch bench",
    legend: {
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
    },
    levels: [
        (
            rows: [
                "###",
                "#.#",
                "###",
            ],
            structures: [(1, 1, "player_spawn")],
            items: [(1, 1, "atmos_resin_projector")],
            painted: [(1, 1, "burning_mix")],
        ),
    ],
    roof: [
        "...",
        "...",
        "...",
    ],
    blends: {
        "burning_mix": (
            rows: [("plasma", 10.0), ("o2", 14.0)],
            temperature_k: 700.0,
            amount: per_m3,
        ),
    },
)]==],
    0
)

local p = t.join()
t.tick()

local function tallies(key: string): { { read actor: { read kind: string }, read fields: { [string]: unknown } } }
    local rows = {}
    for _, row in ipairs(t.ledger_rows("lunatic/tfs:fire_count")) do
        local fields = row.fields :: { [string]: unknown }
        if fields.kind == key then
            table.insert(rows, { actor = row.actor, fields = fields })
        end
    end
    return rows
end

local function count_of(fields: { [string]: unknown }): number?
    local raw = fields.count
    if type(raw) == "number" then
        return raw
    end
    if type(raw) == "string" then
        return tonumber(raw)
    end
    return nil
end

assert(#tallies("fires_lit") == 0, "nothing has burned yet")

-- Two atmos passes are enough for the hot, fueled mixture to catch.
t.run_seconds(1)
assert(#t.ledger_rows("IgnitionAt") == 1, "the room caught fire once")
local lit = tallies("fires_lit")
assert(#lit == 1, ("the round record counted one fire, got %d"):format(#lit))
assert(count_of(lit[1].fields) == 1, "the first fire is the first: " .. tostring(lit[1].fields.count))
assert(lit[1].actor.kind == "script", "the content file owns the count")

-- A fire that keeps burning is not a second fire: the anchor is an
-- edge, and the count follows the anchor.
t.run_seconds(3)
assert(#tallies("fires_lit") == 1, "a fire still burning is still one fire")
assert(#tallies("fires_out") == 0, "and it has not gone out")

-- Put it out with the pack's own suppressant, and the other edge lands.
local projector = assert(t.target_at(p, 1, 1, "atmos_resin_projector"))
t.click(p, 1, 1, projector)
t.tick()
composition.click_deck(p, 1, 1)
t.tick()
t.run_seconds(1)
assert(#t.ledger_rows("ExtinguishedAt") == 1, "the spray put it out")
local out = tallies("fires_out")
assert(#out == 1, ("one fire went out on the record, got %d"):format(#out))
assert(count_of(out[1].fields) == 1, "and it is the first: " .. tostring(out[1].fields.count))
