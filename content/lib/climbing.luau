local tile_geometry = require("@lib/tile_geometry")
local wading = require("@lib/wading")

local climbing = {}

-- One timed climb per actor: onto a structure, onto a ground step, or
-- out of standing liquid onto a neighboring ledge.
-- `committing` is set once the wait is done and the native climb issued,
-- so the climb's own crossing passes the ledge veto below.
type ClimbAttempt = {
    actor: Handle,
    target: ClimbRequest,
    request: RequestId?,
    committing: boolean,
    notice_after_tick: number?,
    expires_tick: number?,
}

local active_attempts: { ClimbAttempt } = {}

-- Each climbable structure's own climb time, keyed by base prototype; a
-- climbable with no entry has no timed climb. The crate and its freezer
-- subtype take tg's `crate_climb_time = 2 SECONDS`
-- (`code/game/objects/structures/crates_lockers/crates.dm:27`), halved
-- while open (`crates.dm:121,133`). The rack takes tg's climbable
-- element default (`code/datums/elements/climbable.dm:13`, attached at
-- `code/game/objects/structures/tables_racks.dm:1351`).
local climb_times: { [string]: { seconds: number, open_seconds: number? } } = {
    crate = { seconds = 2.0, open_seconds = 1.0 },
    freezer = { seconds = 2.0, open_seconds = 1.0 },
    rack = { seconds = 2.0 },
}
-- tg's climbable element default (`code/datums/elements/climbable.dm:13`,
-- `climb_time = 2 SECONDS`), which a table takes.
local STEP_CLIMB_SECONDS = 2.0
-- The most a swimmer can climb above the liquid surface.
local SWIM_CLIMB_MAX_RISE_M = 1.0

local function remove_attempt(attempt: ClimbAttempt): ()
    for index = #active_attempts, 1, -1 do
        if active_attempts[index] == attempt then
            table.remove(active_attempts, index)
            return
        end
    end
end

-- Who may climb: a live, controllable body. tg refuses an immobile climber
-- before the wait (`code/datums/elements/climbable.dm:140`) and never checks
-- lying. Returns the refusal reason, or nil when the actor may climb.
local function refusal_reason(actor: Handle): string?
    if actor.alive ~= true then
        return "body_unavailable"
    end
    local body = sim.body.read(actor)
    if body == nil then
        return "body_observer"
    end
    if body.controllable ~= true then
        return "body_not_controllable"
    end
    return nil
end

local function send(actor: Handle, key: string): ()
    if actor.alive == true then
        sim.message.send({ recipient = actor, message = sim.msg(key, {}) })
    end
end

local function refusal_key(reason: ClimbRefusal?, ledge: boolean): string
    if reason == nil or reason == "too_shallow" then
        return "lunatic/tfs:lib.climbing.failed"
    end
    if ledge and (reason == "blocked" or reason == "reserved") then
        return "lunatic/tfs:lib.climbing.refused.ledge_blocked"
    end
    return "lunatic/tfs:lib.climbing.refused." .. reason
end

-- How high the ground stands on a tile over its level's floor, in meters:
-- the engine's step height (the step's share times the pack's tile height,
-- `lib/tile_geometry.luau`), else 0 (a full block is never walked onto).
local function step_height_m(at: TileAddress): number
    local block = sim.ground.block(at)
    if block == nil or block.step == nil then
        return 0
    end
    return block.height_m or tile_geometry.height_m
end

local function same_tile_coords(a: TileAddress?, x: number, y: number, z: number): boolean
    return a ~= nil and a.absolute_x == x and a.absolute_y == y and a.z == z
end

-- Whether `mover` stands on a climbable structure on tile `at`: a body on a
-- crate or rack is up already and steps across onto a ledge beside it.
local function on_support(mover: Handle, at: TileAddress): boolean
    local at_x, at_y, at_z = at.absolute_x, at.absolute_y, at.z
    for _, candidate in sim.query.range(at, 0, {}) do
        if
            candidate.alive
            and candidate.climbable ~= nil
            and same_tile_coords(candidate.tile, at_x, at_y, at_z)
            and sim.is_supported_by(mover, candidate)
        then
            return true
        end
    end
    return false
end

-- Whether a step from `from` to `to` walks up onto a ledge. Only a crossing
-- on one level rises onto one: a stair or a level move between levels owns
-- its own rise, so it lands on a step freely.
local function rises_onto_ledge(mover: Handle, from: TileAddress, to: TileAddress): boolean
    if from.z ~= to.z or step_height_m(to) <= step_height_m(from) then
        return false
    end
    return not on_support(mover, from)
end

-- Whether `actor`'s issued climb lands on tile `at`: its ground step, or
-- the tile of its support.
local function committing_to(actor: Handle, at: TileAddress): boolean
    if #active_attempts == 0 then
        return false
    end
    local at_x, at_y, at_z = at.absolute_x, at.absolute_y, at.z
    for _, attempt in active_attempts do
        if attempt.actor == actor and attempt.committing then
            local onto = attempt.target.onto
            local support = attempt.target.support
            if onto ~= nil and same_tile_coords(onto, at_x, at_y, at_z) then
                return true
            end
            if support ~= nil and support.alive and same_tile_coords(support.tile, at_x, at_y, at_z) then
                return true
            end
        end
    end
    return false
end

-- Wait `duration_seconds` standing still, judge the climber again, then
-- issue the native climb. False when no task could be started.
local function start(
    attempt: ClimbAttempt,
    duration_seconds: number,
    options: DoAfterOptions
): boolean
    local actor = attempt.actor
    -- A transfer can cancel a parked task without resuming its closure.
    -- Allow one second after the wait for scheduling and the receipt.
    local wait_end = sim.tick() + sim.ticks(duration_seconds)
    attempt.notice_after_tick = wait_end
    attempt.expires_tick = wait_end + sim.tick_hz()
    local task: Task? = nil
    local spawned = pcall(function()
        task = sim.spawn_task(actor, function()
            local outcome = sim.do_after(actor, duration_seconds, options)
            if not table.find(active_attempts, attempt) then
                return
            end
            if outcome ~= "ok" then
                remove_attempt(attempt)
                return
            end

            -- tg's wait breaks on incapacitation (`timed_actions.dm:77-78`); the
            -- engine guard has no such flag, so control is judged again here.
            local refused = refusal_reason(actor)
            if refused ~= nil then
                remove_attempt(attempt)
                send(actor, "lunatic/tfs:lib.climbing.refused." .. refused)
                return
            end

            if attempt.target.ledge ~= nil and wading.swim_depth(actor) == nil then
                remove_attempt(attempt)
                send(actor, "lunatic/tfs:lib.climbing.failed")
                return
            end
            attempt.committing = true
            local request: RequestId? = nil
            local issued = pcall(function()
                request = sim.climb(attempt.target)
            end)
            if not issued or request == nil then
                remove_attempt(attempt)
                send(actor, "lunatic/tfs:lib.climbing.failed")
                return
            end
            attempt.request = request
        end)
    end)
    if not spawned or task == nil then
        return false
    end

    active_attempts[#active_attempts + 1] = attempt
    send(actor, "lunatic/tfs:lib.climbing.start")
    return true
end

-- Refuse an unfit climber out loud, or keep the attempt already running.
-- Returns nil when a new attempt may start.
local function settled_before_start(actor: Handle): boolean?
    local refused_at_start = refusal_reason(actor)
    if refused_at_start ~= nil then
        send(actor, "lunatic/tfs:lib.climbing.refused." .. refused_at_start)
        return true
    end
    local now = sim.tick()
    for index = #active_attempts, 1, -1 do
        local attempt = active_attempts[index]
        local expires = attempt.expires_tick
        if not attempt.actor.alive or (expires ~= nil and now > expires) then
            table.remove(active_attempts, index)
        elseif attempt.actor == actor then
            local deadline = attempt.notice_after_tick
            if deadline ~= nil and now > deadline then
                send(actor, "lunatic/tfs:lib.climbing.busy")
                attempt.notice_after_tick = nil
            end
            return true
        end
    end
    return nil
end

function climbing.supports(structure: Handle): boolean
    return structure.climbable ~= nil
end

function climbing.begin(actor: Handle, support: Handle): boolean
    if actor.alive ~= true or support.alive ~= true then
        return false
    end
    local settled = settled_before_start(actor)
    if settled ~= nil then
        return settled
    end

    -- The support's own climb time, sampled once; later open/close
    -- changes do not retime an attempt.
    local climb_time = climb_times[support.base or support.prototype or ""]
    if climb_time == nil then
        return false
    end
    local duration_seconds = if support.state == "open" and climb_time.open_seconds ~= nil
        then climb_time.open_seconds
        else climb_time.seconds
    local attempt: ClimbAttempt =
        { actor = actor, target = { support = support }, request = nil, committing = false }
    return start(attempt, duration_seconds, { stationary = true, target_stationary = true })
end

-- Climb onto the ground step on tile `at`, beside the actor.
local function begin_onto(actor: Handle, at: TileAddress): boolean
    if actor.alive ~= true then
        return false
    end
    local settled = settled_before_start(actor)
    if settled ~= nil then
        return settled
    end
    local attempt: ClimbAttempt =
        { actor = actor, target = { onto = at }, request = nil, committing = false }
    return start(attempt, STEP_CLIMB_SECONDS, { stationary = true })
end
climbing.begin_onto = begin_onto

function climbing.on_ledge_bump(ev: MoveLedgeBumpPayload): ()
    local mover = ev.mover
    local min_depth_m = wading.SWIM_MIN_DEPTH_M
    if settled_before_start(mover) ~= nil or wading.swim_depth(mover) == nil then
        return
    end

    local refused: ClimbRefusal? = if not ev.headroom then "no_headroom"
        elseif ev.rise_m > SWIM_CLIMB_MAX_RISE_M then "ledge_too_high"
        elseif ev.blocked then "blocked"
        else nil
    if refused ~= nil then
        send(mover, refusal_key(refused, true))
        return
    end

    start({
        actor = mover,
        target = {
            ledge = {
                from = ev.from,
                at = ev.at,
                min_depth_m = min_depth_m,
                max_rise_m = SWIM_CLIMB_MAX_RISE_M,
            },
        },
        request = nil,
        committing = false,
    }, STEP_CLIMB_SECONDS, { stationary = true })
end

-- `move.cross` veto: a body walks along a ledge or down off one freely, as
-- tg's `climb_walkable` table top, but must climb up onto one. Only the
-- climb's own crossing passes. A pulled body is towed up freely: a pull is
-- an external move, which runs no `move.cross`.
local ALLOW_CROSS = { canceled = false }

function climbing.on_cross_veto(ev: MoveCrossPayload): { canceled: boolean }
    if not rises_onto_ledge(ev.mover, ev.from, ev.to) then
        return ALLOW_CROSS
    end
    return { canceled = not committing_to(ev.mover, ev.to) }
end

-- `move.cross.done`: a body's own walk refused at a ledge on its level
-- starts its climb.
function climbing.on_cross_done(ev: MoveCrossDonePayload): ()
    if ev.result ~= "vetoed" or ev.pulled_by ~= nil then
        return
    end
    if not rises_onto_ledge(ev.mover, ev.from, ev.to) then
        return
    end
    begin_onto(ev.mover, ev.to)
end

-- `climb.done` ends the matching attempt and reports what actually committed.
function climbing.on_done(ev: ClimbDonePayload): ()
    for index = #active_attempts, 1, -1 do
        local attempt = active_attempts[index]
        if attempt.request == ev.request then
            table.remove(active_attempts, index)
            local ledge = attempt.target.ledge ~= nil
            if ledge and ev.result == "done" then
                -- An undisclosed upper lip can commit without a crossing callback.
                wading.sync_swim(ev.body)
            end
            local key = if ev.result ~= "done"
                then refusal_key(ev.reason, ledge)
                elseif ledge or attempt.target.onto ~= nil then "lunatic/tfs:lib.climbing.completed_step"
                else "lunatic/tfs:lib.climbing.completed"
            send(attempt.actor, key)
            return
        end
    end
end

return climbing
