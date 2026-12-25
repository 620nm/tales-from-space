-- L-A end-to-end proof in the copied spec pack: a player whose current body
-- was destroyed while their earlier body (`mind.prior`) still lives presses
-- `join` and is refused with `already_playing` (no new body, no kit, slot
-- counts unchanged); once the prior body is destroyed too (`mind.prior == nil`),
-- M1 rejoin succeeds.
local MAP = [==[(
    name: "prior join refusal bay",
    legend: {
        ' ': (composition: (substrate: Named("space"))),
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
    },
    levels: [
        (
            rows: [
                "#######",
                "#.....#",
                "#######",
            ],
            structures: [(1, 1, "player_spawn"), (2, 1, "player_spawn")],
        ),
    ],
    roof: [
        ".......",
        ".......",
        ".......",
    ],
)]==]

type Dict = { [string]: unknown }

local function as_dict(value: unknown): Dict?
    return if type(value) == "table" then value :: Dict else nil
end

local function crew_data(player: number): Dict?
    local state = as_dict(t.ui(player, "crew"))
    return if state ~= nil then as_dict(state.data) else nil
end

local function note_key(player: number): string?
    local view = crew_data(player)
    local note = if view ~= nil then as_dict(view.note) else nil
    local keyed = if note ~= nil then as_dict(note.keyed) else nil
    local ref = if keyed ~= nil then as_dict(keyed.reference) else nil
    local pack = if ref ~= nil then ref.pack else nil
    return if type(pack) == "string" then pack else nil
end

local function role_taken(player: number, role_id: string): number?
    local view = crew_data(player)
    local rows = if view ~= nil then view.roles else nil
    if type(rows) ~= "table" then
        return nil
    end
    for _, item in ipairs(rows :: { unknown }) do
        local row = as_dict(item)
        if row ~= nil and row.id == role_id and type(row.taken) == "number" then
            return row.taken
        end
    end
    return nil
end

local function step_east(player: number): ()
    t.move(player, "east")
    t.run_ticks(12)
end

t.world(MAP, 11, "space_station")

local captain = t.connect()
t.run_ticks(1)
assert(t.prepare(captain, {
    name = "Ada Captain",
    choices = { ranked = { "captain" }, fallback = false },
}))
assert(t.ready(captain))
t.preparation_steps(120 * t.tick_hz())
assert(t.round_status().phase == "playing", "round is playing")
while select(1, t.pos(captain)) < 5 do
    step_east(captain)
end

local actor = t.connect()
t.run_ticks(1)
t.ui_press(actor, "job/security")
t.run_seconds(1)
assert(assert(t.body(actor), "actor joins security").animate)
assert(role_taken(actor, "security") == 1, "security slot taken (1/1)")
local prior_id = t.body_id(actor)

while select(1, t.pos(actor)) < 4 do
    step_east(actor)
end
t.run_seconds(5)
local second_id = t.body_id(actor)
assert(second_id ~= prior_id, "handler seated actor into second human body leaving living prior")

assert(
    t.staff_action(actor, "lunatic/tfs:body_gib", { target = t.body_id(actor) }).ok,
    "gib second body while prior human body still lives"
)
t.run_seconds(1)
assert(not pcall(t.body, actor), "actor has no current body")
assert(role_taken(actor, "security") == 1, "living prior body holds security slot (1/1)")

local spawns_before = #t.ledger_rows("BodySpawned")
local items_before = #t.ledger_rows("ItemSpawned")
local joined_before = #t.ledger_rows("lunatic/tfs:joined_job")

-- The dead see a card first, and its way to a new life is the job board.
t.ui_press(actor, "afterlife/respawn")
t.run_ticks(4)
-- Forced red: dropping `if mind.prior ~= nil` lets this press spawn a fresh body + kit.
t.ui_press(actor, "job/assistant")
t.run_seconds(1)
assert(not pcall(t.body, actor), "L-A: bodiless player with living prior body stays unseated")
assert(note_key(actor) == "lunatic/tfs:ui.crew.already_playing", "L-A: join refused with already_playing")
assert(#t.ledger_rows("BodySpawned") == spawns_before, "L-A: refused join spawns no body")
assert(#t.ledger_rows("ItemSpawned") == items_before, "L-A: refused join mints no kit items")
assert(#t.ledger_rows("lunatic/tfs:joined_job") == joined_before, "L-A: refused join records no joined_job")
assert(
    role_taken(actor, "security") == 1 and role_taken(actor, "assistant") == 0,
    "L-A: slot counts unchanged (security 1, assistant 0)"
)

-- Once the prior body itself is destroyed (`mind.prior == nil`), M1 rejoin works normally.
assert(t.destroy(prior_id) == nil, "destroy living prior body")
t.run_seconds(1)
assert(role_taken(actor, "security") == 0, "destroying prior body frees security slot")
t.ui_press(actor, "job/security")
t.run_seconds(1)
assert(assert(t.body(actor), "M1: player rejoins once prior body is gone too").animate)
assert(role_taken(actor, "security") == 1, "rejoined player re-claims security slot")
assert(#t.script_errors() == 0, "zero script errors")
