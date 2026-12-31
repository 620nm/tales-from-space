local areas = require("@lib/areas")
local cell_gear = require("@lib/cell_gear")
local blast = require("@lib/blast")
local blood_identity = require("@lib/blood_identity")
local bloodshed = require("@lib/bloodshed")
local body_drag = require("@lib/body_drag")
local breakout = require("@lib/closets/breakout")
local breathing = require("@lib/breathing")
local chamber_watch = require("@lib/closets/chamber_watch")
local closing = require("@lib/closets/closing")
local crew_record = require("@lib/crew/crew_record")
local devil = require("@lib/devil")
local disinfection = require("@lib/medical/disinfection")
local dock = require("@lib/dock")
local door_crush = require("@lib/door_crush")
local electrocution = require("@lib/electrocution")
local endpoints = require("@lib/rounds/endpoints")
local fall = require("@lib/fall")
local freezer_watch = require("@lib/closets/freezer_watch")
local ignition = require("@lib/ignition")
local impact = require("@lib/impact")
local iv_flow = require("@lib/medical/iv_flow")
local iv_line = require("@lib/medical/iv_line")
local latch_orders = require("@lib/closets/latch_orders")
local liquid_splash = require("@lib/liquid_splash")
local map_boot = require("@lib/map_boot")
local matter_examine = require("@lib/matter_examine")
local mind_resume = require("@lib/crew/mind_resume")
local preserved_organ = require("@lib/medical/preserved_organ")
local radiation_decon = require("@lib/radiation/decon")
local radiation_fire_emit = require("@lib/radiation/fire_emit")
local radiation_instruments = require("@lib/radiation/instruments")
local radiation_power = require("@lib/radiation/power")
local radiation_storm = require("@lib/radiation/storm")
local radiation_uranium_and_leak = require("@lib/radiation/uranium_and_leak")
local research_ai_tree = require("@lib/research/ai_tree")
local research_awards = require("@lib/research/awards")
local research_core = require("@lib/research/core")
local research_disk = require("@lib/research/disk")
local research_tree = require("@lib/research/tree")
local shift = require("@lib/shift")
local body_gib = require("@lib/staff_actions/body_gib")
local body_kill = require("@lib/staff_actions/body_kill")
local body_possess = require("@lib/staff_actions/body_possess")
local body_restore = require("@lib/staff_actions/body_restore")
local weather_staff = require("@lib/staff_actions/weather")
local strip = require("@lib/strip")
local surgery = require("@lib/medical/surgery")
local tesla_arc = require("@lib/tesla_arc")
local vessel = require("@lib/vessel")
local welding = require("@lib/closets/welding")

electrocution.define()
matter_examine.define()
research_tree.define()
research_core.define()
research_ai_tree.define()
research_awards.define()
research_disk.define()
tesla_arc.define()

local function examine_matter(ev: ExamineLinesPayload): { lines: { ExamineLineRow } }
    return { lines = matter_examine.append(ev) }
end

sim.define("message", "lunatic/tfs:lib.illness.sneeze", { placeholders = { "name" } })
sim.define("message", "lunatic/tfs:lib.illness.cough", { placeholders = { "name" } })
sim.define("message", "lunatic/tfs:lib.illness.sore_throat", { placeholders = {} })
sim.define("message", "lunatic/tfs:lib.illness.mucus", { placeholders = {} })
sim.define("message", "lunatic/tfs:lib.illness.feels_better", { placeholders = {} })
sim.define("message", "lunatic/tfs:lib.analyzer_pathogens.rhinovirus_body", {
    placeholders = { "name", "stage", "max_stages" },
})
sim.define("message", "lunatic/tfs:lib.analyzer_pathogens.rhinovirus_vessel", {
    placeholders = { "name" },
})
sim.define("message", "lunatic/tfs:lib.analyzer_pathogens.none", { placeholders = {} })
sim.define("message", "lunatic/tfs:lib.body_drag.hide_start", { placeholders = {} })
sim.define("message", "lunatic/tfs:lib.body_drag.stuff_start", { placeholders = {} })
sim.define("message", "lunatic/tfs:lib.body_drag.too_far", { placeholders = { "body" } })
sim.define("message", "lunatic/tfs:lib.lay_body.start", { placeholders = { "body", "onto" } })
sim.define("message", "lunatic/tfs:lib.lay_body.start_target", { placeholders = { "who", "onto" } })
sim.define("message", "lunatic/tfs:lib.lay_body.done", { placeholders = { "body", "onto" } })
sim.define("message", "lunatic/tfs:lib.lay_body.done_target", { placeholders = { "who", "onto" } })
sim.define("message", "lunatic/tfs:lib.lay_body.busy", { placeholders = {} })
sim.define("message", "lunatic/tfs:lib.lay_body.no_room", { placeholders = {} })
sim.define("message", "lunatic/tfs:lib.seats.start", { placeholders = { "body", "onto" } })
sim.define("message", "lunatic/tfs:lib.seats.start_target", { placeholders = { "who", "onto" } })
sim.define("message", "lunatic/tfs:lib.seats.buckled_self", { placeholders = {} })
sim.define("message", "lunatic/tfs:lib.seats.buckled", { placeholders = { "body" } })
sim.define("message", "lunatic/tfs:lib.seats.buckled_target", { placeholders = { "who" } })
sim.define("message", "lunatic/tfs:lib.seats.released_self", { placeholders = {} })
sim.define("message", "lunatic/tfs:lib.seats.released", { placeholders = { "body" } })
sim.define("message", "lunatic/tfs:lib.seats.released_target", { placeholders = { "who" } })
sim.define("message", "lunatic/tfs:lib.seats.strapped_in", { placeholders = { "body" } })
sim.define("message", "lunatic/tfs:lib.strip.start", { placeholders = { "who", "slot" } })
sim.define("message", "lunatic/tfs:lib.strip.start_target", { placeholders = { "who", "item" } })
sim.define("message", "lunatic/tfs:lib.strip.done", { placeholders = { "who", "item" } })
sim.define("message", "lunatic/tfs:lib.strip.done_target", { placeholders = { "who", "item" } })
sim.define("message", "lunatic/tfs:lib.strip.dress_start", { placeholders = { "item", "who" } })
sim.define("message", "lunatic/tfs:lib.strip.dress_start_target", { placeholders = { "who", "item", "slot" } })
sim.define("message", "lunatic/tfs:lib.strip.dress_done", { placeholders = { "item", "who" } })
sim.define("message", "lunatic/tfs:lib.strip.dress_done_target", { placeholders = { "who", "item", "slot" } })
sim.define("message", door_crush.SEEN, { placeholders = { "door", "name" } })
sim.define("message", door_crush.FELT, { placeholders = { "door" } })
sim.define("message", door_crush.SCREAMS, { placeholders = { "name" } })
sim.define("message", "lunatic/tfs:lib.thrown_hit.victim", { placeholders = { "thing" } })
sim.define("message", "lunatic/tfs:lib.thrown_hit.thrower", { placeholders = { "thing", "target" } })
sim.define("message", "lunatic/tfs:lib.climbing.start", { placeholders = {} })
sim.define("message", "lunatic/tfs:lib.climbing.completed", { placeholders = {} })
sim.define("message", "lunatic/tfs:lib.climbing.completed_step", { placeholders = {} })
sim.define("message", "lunatic/tfs:lib.climbing.failed", { placeholders = {} })

-- Reasons the engine reports on `climb.done`, then the pack's own veto reasons
-- (`lib/climbing.luau`).
local climb_refusals = {
    "body_unavailable",
    "body_in_motion",
    "support_unavailable",
    "different_plane",
    "out_of_reach",
    "not_disclosed",
    "inaccessible",
    "not_climbable",
    "not_dense",
    "same_tile",
    "reserved",
    "blocked",
    "cross_vetoed",
    "offset_out_of_range",
    "not_a_step",
    "not_applied",
    "body_not_controllable",
    "body_observer",
    "body_fastened",
}
for _, reason in climb_refusals do
    sim.define("message", "lunatic/tfs:lib.climbing.refused." .. reason, { placeholders = {} })
end

-- The shift's fire record.
--
-- `matter.ignition.done` and `matter.extinguished.done` are the matter
-- kernel's own edges: a tile crossed from not-firing to firing, or back
-- again. Nothing here decides whether a fire happens -- the rules in
-- `reactions/` say what burns and the physics says when -- this only
-- keeps the count the end of a shift wants to read. A count of what the
-- whole station did belongs to the round, not to any one thing on it.
sim.define("entity_field", "lunatic/tfs:marker_weight", {
    schema = "float",
    replicate = "server",
})
sim.define("entity_field", "lunatic/tfs:marker_jobs", {
    schema = { kind = "str", max_bytes = 1024 },
    replicate = "server",
})
sim.define("entity_field", "lunatic/tfs:marker_roles", {
    schema = { kind = "str", max_bytes = 1024 },
    replicate = "server",
})
sim.define("entity_field", "lunatic/tfs:marker_fallback", {
    schema = "bool",
    replicate = "server",
})
sim.define("entity_field", "lunatic/tfs:marker_arrivals", {
    schema = "bool",
    replicate = "server",
})
sim.define("entity_field", "lunatic/tfs:dock_on", {
    schema = "bool",
    replicate = "server",
})
sim.define("entity_field", "lunatic/tfs:dock_target_k", {
    schema = "float",
    replicate = "server",
})
sim.define("entity_field", "lunatic/tfs:dock_amount", {
    schema = "float",
    replicate = "server",
})

-- A participant resumes their Mind, waits out a refusal that can clear,
-- or starts over on a fresh one (`lib/crew/mind_resume.luau`).
local mind_resume_timer = sim.define("timer", mind_resume.RETRY_TIMER, { scope = "player" })
sim.handle("participant.mind_needed", { kind = "react" }, mind_resume.handle)
mind_resume_timer:handle("timer.fire", { kind = "react" }, mind_resume.on_timer_fire)

local fire_counts: { [string]: number } = { fires_lit = 0, fires_out = 0 }

sim.handle("round.bootstrap", { kind = "react" }, function()
    fire_counts.fires_lit = 0
    fire_counts.fires_out = 0
    blood_identity.reset()
    bloodshed.reset()
    body_drag.reset()
    breakout.reset()
    chamber_watch.reset()
    closing.reset()
    crew_record.reset()
    disinfection.reset()
    dock.reset()
    freezer_watch.reset()
    iv_flow.reset()
    iv_line.reset()
    latch_orders.reset()
    preserved_organ.reset()
    research_ai_tree.reset()
    strip.reset()
    surgery.reset()
    tesla_arc.reset()
    vessel.reset()
    welding.reset()
end)

sim.handle("round.end", { kind = "react" }, function()
    blood_identity.on_round_end()
    crew_record.on_round_end()
end)

local function tally(key: string): (ev: MatterIgnitionDonePayload | MatterExtinguishedDonePayload) -> ()
    return function(ev: MatterIgnitionDonePayload | MatterExtinguishedDonePayload)
        local count = (fire_counts[key] or 0) + 1
        fire_counts[key] = count
        sim.ledger.record({
            kind = "lunatic/tfs:fire_count",
            fields = { kind = key, count = count, area = areas.name(ev.at) },
        })
    end
end

sim.handle("matter.ignition.done", { kind = "react" }, tally("fires_lit"))
sim.handle("matter.extinguished.done", { kind = "react" }, tally("fires_out"))

-- What liquid landing from the level above throws up.
sim.handle("matter.liquid_fall.done", { kind = "react" }, liquid_splash.on_landed)

-- A dead devil goes when its death picture ends (`lib/devil.luau`).
local devil_death_timer = sim.define("timer", devil.DEATH_TIMER, { scope = "entity" })
devil_death_timer:handle("timer.fire", { kind = "react" }, devil.on_timer_fire)

-- Worn gear with a cell of its own (`content/lib/cell_gear.luau`).
cell_gear.register()

-- What lights a tile (`content/lib/ignition.luau`): a fire tends and
-- spreads from the edge that lit it, and a cut power run sparks, whoever
-- cut it. Unscoped for the same reason as the tallies above.
local flame_timer = sim.define("timer", ignition.FLAME_TIMER, { scope = "entity" })
flame_timer:handle("timer.fire", { kind = "react" }, ignition.on_timer_fire)
sim.handle("matter.ignition.done", { kind = "react" }, ignition.on_ignited)
-- Radial blast-wave body damage (`lib/blast.luau`): every blast fired via
-- `blast.fire` or `blast.apply` settles its body hits here on completion.
sim.handle("force.radial.done", { kind = "react" }, blast.on_radial_done)

-- A detonating rule's onset is also a blast on its tile (`lib/blast.luau`):
-- the engine radial wave, then what the room sees and the hotspots round it.
sim.handle("matter.ignition.done", { kind = "react" }, function(ev: MatterIgnitionDonePayload)
    if ignition.detonates(ev.rule) then
        blast.apply(ev.at, nil, "lox_detonation")
        blast.cast(ev.at)
    end
end)
sim.handle("flow.segment_split.done", { kind = "react" }, function(ev: FlowSegmentSplitDonePayload)
    if ev.conduit == "power" then
        ignition.spark(ev.at)
    end
end)

-- Every wound, one answer: bleed stacks on the worst-hurt part, the
-- flesh-impact sound, the spilled blood as matter and the splatter
-- mark (`content/lib/bloodshed.luau`, which owns the gates and the
-- numbers). Subscribed here because a wound belongs to no prototype —
-- the same reason the fire tallies above live here rather than on a
-- thing that burns.
sim.handle("damage.resolved.done", { kind = "react" }, bloodshed.on_wound)
local bloodshed_forensics_timer = sim.define("timer", bloodshed.FORENSICS_TIMER, {
    scope = "round",
})
bloodshed_forensics_timer:handle("timer.fire", { kind = "react" }, bloodshed.on_forensics_timer)

-- Thrown hits, shrapnel pellets, and physical-contact impact damage live in
-- pack policy (`content/lib/impact.luau`).
sim.handle("attack.hit", { kind = "replace" }, impact.on_attack_hit)
sim.handle("motion.contact.done", { kind = "react" }, impact.on_contact_done)

-- Every body and item over an open hole falls, as in tg (`content/lib/fall.luau`
-- cites it). Unscoped on purpose: the engine counts transformers across
-- the whole pack and the current mode, and two answers would leave only
-- the engine's guess, so no gamemode file binds `motion.fall` as well. The
-- landing line is the item's own; a flight of stairs catches a one-level
-- fall and tumbles a body out cold or staggered that nobody pulled.
sim.handle("motion.fall", { kind = "transform", route = "lifecycle" }, fall.answer)
sim.handle("examine.lines", { kind = "transform" }, examine_matter)
sim.handle("motion.land.done", { kind = "react", route = "land" }, fall.on_land)
sim.define("message", "lunatic/tfs:lib.fall.landed", { placeholders = { "item" } })
sim.define("message", "lunatic/tfs:lib.fall.down_stairs", { placeholders = {} })
sim.define("tag", disinfection.TAG_ID, {})
local disinfection_sweep = sim.define("sweep", disinfection.SWEEP_ID, {
    tag = disinfection.TAG_ID,
    period_seconds = disinfection.SWEEP_PERIOD_SECONDS,
    page_size = disinfection.SWEEP_PAGE_SIZE,
    max_pages_per_tick = disinfection.SWEEP_MAX_PAGES_PER_TICK,
})
disinfection_sweep:handle("sweep.page", { kind = "react" }, disinfection.on_sweep_page)

-- Both modes use the same authority routes and announcement identity.
sim.define("message", "lunatic/tfs:lib.rounds.announcement", { placeholders = { "text" } })
sim.handle("http.request", { kind = "react" }, endpoints.on_request)

-- Settings supply the shift duration. Each mode chooses the warnings and
-- grace period. The shift clock owns the round timers (lib/shift.luau).
sim.define("message", "lunatic/tfs:departure_approach", { placeholders = {} })
sim.define("message", "lunatic/tfs:departure_notice", { placeholders = {} })
sim.define("message", "lunatic/tfs:shift_warning", { placeholders = { "minutes" } })
sim.define("message", "lunatic/tfs:shift_final_minute", { placeholders = {} })
sim.define("message", "lunatic/tfs:shift_over", { placeholders = {} })
local shift_warning_timer = sim.define("timer", shift.WARNING_TIMER, {
    scope = "round",
    keyed = true,
    payload_schema = "minutes:int",
})
local flight_timer = sim.define("timer", shift.FLIGHT_TIMER, { scope = "round", keyed = true })
flight_timer:handle("timer.fire", { kind = "react" }, shift.on_timer_fire)
local shift_end_timer = sim.define("timer", shift.END_TIMER, { scope = "round" })
shift_warning_timer:handle("timer.fire", { kind = "react" }, shift.on_timer_fire)
shift_end_timer:handle("timer.fire", { kind = "react" }, shift.on_timer_fire)

-- Breathing, internals, and inhalation (`content/lib/breathing.luau`).
breathing.register()
map_boot.register_seams()
surgery.register()
radiation_decon.register()
radiation_fire_emit.register()
radiation_instruments.register()
radiation_power.register()
radiation_storm.register()
radiation_uranium_and_leak.register()

-- Staff actions the pack declares and draws (`lib/staff_actions/`).
body_kill.register()
body_gib.register()
body_possess.register()
body_restore.register()
weather_staff.register()

-- Bypassed pipe transfers that have nowhere open to leak jam, re-engage
-- their limiters natively, and emit `transfer.jammed`.
sim.define("message", "lunatic/tfs:structures.transfer.jammed", { placeholders = { "machine" } })
sim.handle("transfer.jammed", { kind = "react" }, function(ev: TransferJammedPayload)
    sim.message.broadcast({
        at = ev.at,
        radius = 7,
        message = sim.msg("lunatic/tfs:structures.transfer.jammed", {
            machine = ev.entity.name or ev.entity.prototype or "?",
        }),
    })
    sim.sound.play({ sound = "click", at = ev.at })
end)
