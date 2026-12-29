-- Space Station admits a ready cohort together. Preparation is a lobby
-- policy: drafts are editable until ready, the first ready player starts a
-- 120-second countdown, and the station does not age while it waits.
local BAY = [==[(
    name: "preparation bay",
    legend: {
        ' ': (composition: (substrate: Named("space"))),
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
    },
    levels: [
        (
            rows: [
                "#####",
                "#...#",
                "#####",
            ],
            structures: [%s],
        ),
    ],
    roof: [
        ".....",
        ".....",
        ".....",
    ],
)]==]

local MAP = string.format(BAY, [==[(1, 1, "player_spawn"), (2, 1, "player_spawn"), (3, 1, "player_spawn")]==])
local COUNTDOWN = 120

-- Preparation pulses are host ticks: derive the count from the booted
-- round's rate rather than a literal 20. Read live -- `t.tick_hz`
-- needs a booted world, and every use below follows one.
local function ticks_per_second(): number
    return t.tick_hz()
end

local function status()
    return t.round_status()
end

local function job_rows()
    local out: { [string]: number } = {}
    for _, row in ipairs(t.ledger_rows("lunatic/tfs:joined_job")) do
        local job = (row.fields :: { [string]: unknown }).job
        assert(type(job) == "string", "joined job has an identifier")
        out[job] = (out[job] or 0) + 1
    end
    return out
end

-- No one ready means no countdown progress, even after several seconds of
-- host pulses. This also exercises the bodyless connect seam.
t.world(MAP, 7, "space_station")
local idle = t.connect()
local idle_status = status()
assert(idle_status.phase == "preparing", "the station opens at the preparation board")
assert(idle_status.remaining_seconds == COUNTDOWN, "the board starts at 120 seconds")
assert(idle_status.ready == 0 and idle_status.waiting, "an empty board waits")
t.preparation_steps(10 * ticks_per_second())
idle_status = status()
assert(idle_status.phase == "preparing", "no ready player leaves the station preparing")
assert(idle_status.remaining_seconds == COUNTDOWN, "no ready player does not spend the countdown")

-- The first ready player starts the full countdown. The accepted name is
-- trimmed before admission and remains on the Mind that receives the body.
local first = assert(t.prepare(idle, {
    name = "  Ada Lovelace  ",
    choices = { ranked = { "engineer" }, fallback = false },
}))
assert(first.draft.name == "Ada Lovelace", "the accepted draft trims its name")
assert(first.revision == 1, "accepting a draft advances its revision")
first = assert(t.ready(idle))
assert(first.ready and first.can_edit == false, "ready locks the accepted draft")
local started = status()
assert(
    started.ready == 1 and started.remaining_seconds == COUNTDOWN,
    "the first ready player starts at 120"
)

t.preparation_steps(COUNTDOWN * ticks_per_second() - 1)
local before_cutover = status()
assert(before_cutover.phase == "preparing", "the cohort stays in preparation until zero")
assert(before_cutover.remaining_seconds == 1, "one second remains before cutover")
t.preparation_steps(1)
local playing = status()
assert(playing.phase == "playing", "zero starts the admitted cohort")
local named = t.ledger_rows("mind_named")
assert(#named == 1 and named[1].name == "Ada Lovelace", "the draft name commits at admission")
assert(job_rows().engineer == 1, "the selected role is admitted")

-- An opaque draft with empty choices can ready, and declines at allocation
-- without fallback consent (`no_assignments`). With consent, the pack's
-- assistant fallback supplies the role.
t.world(MAP, 7, "space_station")
local fallback = t.connect()
local empty = assert(t.prepare(fallback, {
    name = "Fallback Pilot",
    choices = {},
}))
empty = assert(t.ready(fallback))
assert(empty.ready, "an opaque empty-choices draft can ready")
t.preparation_steps(COUNTDOWN * ticks_per_second())
local declined = status()
assert(
    declined.phase == "preparing" and declined.fault == "no_assignments",
    "a cohort with no assignable choices waits for changed choices"
)
empty = assert(t.prepare(fallback, {
    name = "Fallback Pilot",
    choices = { ranked = {}, fallback = true },
}))
assert(empty.issue == nil and empty.draft.choices.fallback == true, "fallback consent is part of choices")
empty = assert(t.ready(fallback))
assert(empty.ready, "a consented fallback draft can ready")
t.preparation_steps(COUNTDOWN * ticks_per_second())
assert(status().phase == "playing", "a consented fallback cohort starts")
assert(job_rows().assistant == 1, "consent selects the pack fallback role")

-- Rank passes keep one shuffled candidate order. Two candidates compete for
-- one captain and one engineer; both preferences are honored before the
-- opted-in fallback candidate is considered.
t.world(MAP, 19, "space_station")
local a = t.connect()
local b = t.connect()
local c = t.connect()
t.prepare(a, { name = "A", choices = { ranked = { "captain", "engineer" }, fallback = false } })
t.prepare(b, { name = "B", choices = { ranked = { "captain", "engineer" }, fallback = false } })
t.prepare(c, { name = "C", choices = { ranked = {}, fallback = true } })
t.ready(a)
t.ready(b)
t.ready(c)
local cohort = status()
assert(cohort.ready == 3, "all three drafts are in the ready cohort")
t.preparation_steps(COUNTDOWN * ticks_per_second())
assert(status().phase == "playing", "the competing cohort starts")
local jobs = job_rows()
assert(jobs.captain == 1, "the single captain slot is allocated once")
assert(jobs.engineer == 1, "the second rank receives the remaining engineer slot")
assert(jobs.assistant == 1, "the opted-in candidate receives assistant fallback")

-- A draft from another map can name jobs the current board does not
-- offer. Skip those ranks, including AI on an unmarked fitted host.
-- With consent the fallback can use the clear floor beside the engineer.
local engineering_bay = string.format(BAY, [==[
    (1, 1, "player_spawn", { "jobs": "engineering" }),
    (3, 1, "access_point", { "device_link_1": "network_card" }),
]==])
t.world(engineering_bay, 29, "space_station")
local next_rank = t.connect()
local opted_in = t.connect()
local spare = t.connect()
t.prepare(next_rank, { name = "Next Rank", choices = { ranked = { "ai", "engineer" } } })
t.prepare(opted_in, { name = "Opted In", choices = { ranked = { "captain" }, fallback = true } })
t.prepare(spare, { name = "Standby", choices = { ranked = {}, fallback = true } })
t.ready(next_rank)
t.ready(opted_in)
t.ready(spare)
t.operator("start_now")
t.run_ticks(1)
local bay_jobs = job_rows()
assert(status().phase == "playing" and bay_jobs.engineer == 1, "the eligible second rank starts the round")
assert(t.pos(next_rank) == 1, "the engineer takes the engineering marker")
local admitted = if pcall(t.body, opted_in) then opted_in else spare
local waiting = if admitted == opted_in then spare else opted_in
assert(bay_jobs.assistant == 1 and t.worn(admitted).id == "id_assistant", "consent admits an assistant")
assert(not pcall(t.body, waiting) and t.ui(waiting, "crew") ~= nil, "one open tile admits one fallback")
local x, y = t.pos(admitted)
assert(x == 2 and y == 1, "the assistant takes the clear tile between the marker and the fitted host")

-- A blocked first choice must not cancel admission for the whole cohort.
t.world(engineering_bay, 29, "space_station")
local blocked = t.connect()
t.prepare(blocked, { name = "Blocked Bay", choices = { ranked = { "engineer" }, fallback = true } })
t.ready(blocked)
assert(t.set_composition(1, 1, "wall"), "close the only engineering marker after the draft")
t.operator("start_now")
t.run_ticks(1)
assert(status().phase == "playing" and job_rows().assistant == 1, "a blocked first choice yields to consent")
assert(t.pos(blocked) == 2, "the assistant takes the only safe ground")

-- The silicon role has one cohort slot; the other consenting claimant falls
-- through to assistant, and the selected kit supplies its own body plan.
local ai_bay = string.format(BAY, [==[
    (1, 1, "player_spawn"),
    (3, 1, "player_spawn", { "jobs": "ai" }),
    (3, 1, "access_point", { "device_link_1": "network_card" }),
]==])
t.world(ai_bay, 29, "space_station")
local ai_a = t.connect()
local ai_b = t.connect()
t.prepare(ai_a, { name = "AI Candidate A", choices = { ranked = { "ai" }, fallback = true } })
t.prepare(ai_b, { name = "AI Candidate B", choices = { ranked = { "ai" }, fallback = true } })
t.ready(ai_a)
t.ready(ai_b)
t.preparation_steps(COUNTDOWN * ticks_per_second())
assert(status().phase == "playing", "one AI and one fallback assignment start together")
local ai_jobs = job_rows()
assert(ai_jobs.ai == 1 and ai_jobs.assistant == 1, "AI cap leaves the second candidate on assistant")
local ai_plan_a = assert(t.body(ai_a)).plan == "station_ai"
local ai_plan_b = assert(t.body(ai_b)).plan == "station_ai"
assert(ai_plan_a ~= ai_plan_b, "only the selected AI kit overrides the mode body plan")

-- Hostile choices (wrong types, empty, maximal R10 shape) never raise and
-- never keep valid peers in the same cohort from seating (R10).
t.world(MAP, 23, "space_station")
local wrong_type = t.connect()
local empty_peer = t.connect()
local maximal = t.connect()
local valid_peer = t.connect()
local maximal_ranked: { string } = {}
for idx = 1, 63 do
    maximal_ranked[idx] = string.format("unknown_%02d", idx)
end
maximal_ranked[64] = "medic"
t.prepare(wrong_type, {
    name = "Wrong Types",
    choices = { ranked = 7, fallback = "yes", extra = { nested = true } },
})
t.prepare(empty_peer, {
    name = "Empty Choices",
    choices = {},
})
t.prepare(maximal, {
    name = "Maximal Valid",
    choices = {
        ranked = maximal_ranked,
        fallback = false,
        pad = string.rep("x", 256),
        deep = { a = { b = { c = { d = { e = { f = 1 } } } } } },
    },
})
t.prepare(valid_peer, {
    name = "Valid Engineer",
    choices = { ranked = { "engineer" }, fallback = false },
})
t.ready(wrong_type)
t.ready(empty_peer)
t.ready(maximal)
t.ready(valid_peer)
t.preparation_steps(COUNTDOWN * ticks_per_second())
assert(status().phase == "playing", "hostile shapes do not block valid peers")
local hostile_jobs = job_rows()
assert(hostile_jobs.medic == 1 and hostile_jobs.engineer == 1, "valid and maximal-valid peers seat")
assert(
    not pcall(t.body, wrong_type) and not pcall(t.body, empty_peer),
    "unassignable hostile peers stay bodiless"
)
assert(pcall(t.body, maximal) and pcall(t.body, valid_peer), "assignable peers receive bodies")
assert(#t.script_errors() == 0, "the allocator never raises on hostile choices")
