-- Runtime flushing orchestration for the four engineering plumbing phase tools
-- and the opt-in container flushing template. Runs repeating `sim.do_after`
-- cycles transferring selected phases onto the actor's current tile.
local policy = require("@lib/matter/phase_flush_policy")
local research_awards = require("@lib/research/awards")
local tile_key = require("@lib/tile_key")

local phase_flush = {}

export type FlushMode = policy.FlushMode
export type ToolProfile = policy.ToolProfile
export type ContainerPolicy = policy.ContainerPolicy

type PipeTarget = {
    kind: "pipe",
    at: TileAddress,
    instance: number,
}

type ContainerTarget = {
    kind: "container",
    entity: Handle,
    policy: ContainerPolicy?,
}

type FlushTarget = PipeTarget | ContainerTarget

type FlushOperation = {
    actor: Handle,
    tool: Handle,
    profile: ToolProfile,
    mode: FlushMode,
    canceled: boolean,
    expires_tick: number,
    task: Task?,
}

local GRACE_SECONDS = 0.5

local MSG_BUSY = "lunatic/tfs:lib.phase_flush.busy"
local MSG_INTERRUPTED = "lunatic/tfs:lib.phase_flush.interrupted"
local MSG_NO_DISCHARGE = "lunatic/tfs:lib.phase_flush.no_discharge_tile"
local MSG_DISCHARGE_FULL = "lunatic/tfs:lib.phase_flush.discharge_full"
local MSG_SEALED = "lunatic/tfs:lib.phase_flush.sealed_refusal"
local MSG_MODE_REFUSED = "lunatic/tfs:lib.phase_flush.mode_refused"
local MSG_CYCLE_LIMIT = "lunatic/tfs:lib.phase_flush.cycle_limit"

local function is_active_state(state: string?): boolean
    return state == "active"
        or state == "pig_active"
        or state == "bilge_active"
        or state == "bleed_active"
        or state == "vacuum_active"
end

local active_ops: { FlushOperation } = {}

local function send_msg(actor: Handle, key: string, args: { [string]: string | number | boolean | Quantity }): ()
    sim.message.send({
        recipient = actor,
        message = sim.msg(key, args),
    })
end

local function tool_profile(tool: Handle): ToolProfile?
    local proto = tool.prototype
    if proto ~= nil and policy.TOOLS[proto] ~= nil then
        return policy.TOOLS[proto]
    end
    local base = tool.base
    if base ~= nil and policy.TOOLS[base] ~= nil then
        return policy.TOOLS[base]
    end
    return nil
end

local function resolve_mode(tool: Handle, profile: ToolProfile): FlushMode?
    if profile.fixed_mode ~= nil then
        return profile.fixed_mode
    end
    local dial = sim.mode.read(tool)
    if dial == nil then
        return nil
    end
    return policy.LANCE_MODES[dial.index + 1]
end

local function idle_state_for(profile: ToolProfile, mode: FlushMode): string
    if profile.fixed_mode ~= nil then
        return "idle"
    end
    return mode
end

local function active_state_for(profile: ToolProfile, mode: FlushMode): string
    if profile.fixed_mode ~= nil then
        return "active"
    end
    return mode .. "_active"
end

local function reset_tool_idle(tool: Handle, profile: ToolProfile, mode: FlushMode?): ()
    if not tool.alive then
        return
    end
    local effective_mode = mode or resolve_mode(tool, profile)
    if effective_mode == nil then
        return
    end
    local want = idle_state_for(profile, effective_mode)
    if tool.state ~= want then
        sim.appearance.set_state({ entity = tool, state = want })
    end
end

local function holding_in_active_hand(actor: Handle, tool: Handle): boolean
    if not actor.alive or not tool.alive then
        return false
    end
    local listing: any = sim.inventory(actor, { nested = false })
    if listing == nil then
        return false
    end
    local active_slot = tonumber(listing.active_hand)
    if active_slot == nil then
        return false
    end
    for i = 1, #listing do
        local entry = listing[i]
        if entry.item == tool then
            local loc = entry.location
            return loc ~= nil and loc.kind == "hand" and loc.slot == active_slot
        end
    end
    return false
end

-- Cancels an op's task safely. Scope death (`not op.actor.alive`) already
-- retired the task without resuming; external retirement (seam transfer, map
-- release, park rejection) leaves no `alive` query on `Task`, so `cancel` runs
-- under a narrow `pcall` matching `lib/medical/iv_line.luau`.
local function safe_cancel_task(op: FlushOperation): ()
    local task = op.task
    op.task = nil
    if task == nil or not op.actor.alive then
        return
    end
    pcall(function()
        task:cancel()
    end)
end

local function remove_op(target: FlushOperation): ()
    for i = #active_ops, 1, -1 do
        if active_ops[i] == target then
            table.remove(active_ops, i)
            return
        end
    end
end

local function prune_dead_ops(): ()
    local now = sim.tick()
    for i = #active_ops, 1, -1 do
        local op = active_ops[i]
        if
            not op.actor.alive
            or not op.tool.alive
            or now > op.expires_tick
            or sim.custody.holder(op.tool) ~= op.actor
        then
            op.canceled = true
            table.remove(active_ops, i)
            safe_cancel_task(op)
            if op.tool.alive then
                reset_tool_idle(op.tool, op.profile, nil)
            end
        end
    end
end

local function find_busy_op(actor: Handle, tool: Handle): FlushOperation?
    for _, op in active_ops do
        if op.actor == actor or op.tool == tool then
            return op
        end
    end
    return nil
end

local function cancel_tool_ops(tool: Handle, reset_state: boolean, notify_actor: boolean): boolean
    local canceled_any = false
    for i = #active_ops, 1, -1 do
        local op = active_ops[i]
        if op.tool == tool then
            canceled_any = true
            op.canceled = true
            table.remove(active_ops, i)
            safe_cancel_task(op)
            if reset_state then
                reset_tool_idle(tool, op.profile, nil)
            end
            if notify_actor and op.actor.alive then
                send_msg(op.actor, MSG_INTERRUPTED, {})
            end
        end
    end
    return canceled_any
end

local function container_label(entity: Handle): string
    local name = entity.name
    if name ~= nil and name ~= "" then
        return name
    end
    return entity.prototype or "container"
end

local function send_target_msg(
    actor: Handle,
    target: FlushTarget,
    pipe_key: string,
    container_key: string
): ()
    if target.kind == "pipe" then
        send_msg(actor, pipe_key, {})
    else
        send_msg(actor, container_key, { target = container_label(target.entity) })
    end
end

local function resolve_source(
    actor: Handle,
    target: FlushTarget
): ((MatterOwner | Handle)?, MatterRead?, string?)
    if target.kind == "pipe" then
        if not sim.conduit_accessible(target.at, target.instance) then
            return nil, nil, nil
        end
        local conduit = sim.conduit.read(target.at, target.instance)
        if conduit == nil or conduit.conduit ~= "pipe" then
            return nil, nil, nil
        end
        local owner = target.at:conduit(target.instance)
        local sample = sim.matter_read(owner)
        if sample == nil then
            return nil, nil, nil
        end
        return owner, sample, nil
    end
    local entity = target.entity
    if not entity.alive or not sim.entity.in_reach(actor, entity) then
        return nil, nil, nil
    end
    local container_policy = target.policy
    if container_policy ~= nil and container_policy.refuse_states ~= nil then
        local current_state = entity.state
        if current_state ~= nil then
            local refusal = container_policy.refuse_states[current_state]
            if refusal ~= nil then
                return nil, nil, refusal
            end
        end
    end
    local sample = sim.matter_read(entity)
    if sample == nil then
        return nil, nil, nil
    end
    if container_policy ~= nil and container_policy.require_unsealed == true and sample.sealed then
        return nil, nil, MSG_SEALED
    end
    return entity, sample, nil
end

local function begin_flush(
    actor: Handle,
    tool: Handle,
    profile: ToolProfile,
    target: FlushTarget
): boolean
    prune_dead_ops()
    local mode = resolve_mode(tool, profile)
    if mode == nil then
        return false
    end
    if target.kind == "container" then
        local container_policy = target.policy
        if container_policy ~= nil and container_policy.allowed_modes ~= nil then
            if container_policy.allowed_modes[mode] ~= true then
                send_msg(actor, MSG_MODE_REFUSED, { target = container_label(target.entity) })
                return true
            end
        end
    end
    local owner, sample, refusal_key = resolve_source(actor, target)
    if refusal_key ~= nil then
        send_msg(actor, refusal_key, {})
        return true
    end
    if owner == nil or sample == nil then
        return false
    end
    if find_busy_op(actor, tool) ~= nil then
        send_msg(actor, MSG_BUSY, {})
        return true
    end
    local mode_spec = policy.MODES[mode]
    if not policy.has_matching_matter(sample, mode) then
        send_target_msg(actor, target, mode_spec.empty_pipe_key, mode_spec.empty_container_key)
        return true
    end
    local start_tile = actor.tile
    if start_tile == nil or sim.matter_read(start_tile.matter) == nil then
        send_msg(actor, MSG_NO_DISCHARGE, {})
        return true
    end
    local rate_scale = if target.kind == "container" and target.policy ~= nil
        then target.policy.rate_scale
        else nil
    local cycle_ticks = sim.ticks(profile.cycle_seconds)
    local grace_ticks = sim.ticks(GRACE_SECONDS)
    local op: FlushOperation = {
        actor = actor,
        tool = tool,
        profile = profile,
        mode = mode,
        canceled = false,
        expires_tick = sim.tick() + cycle_ticks + grace_ticks,
        task = nil,
    }
    local spawned = sim.spawn_task(actor, function()
        local completed = false
        local reported = false
        local cycles_done = 0
        for _ = 1, policy.MAX_CYCLES do
            if op.canceled or not holding_in_active_hand(actor, tool) then
                break
            end
            op.expires_tick = sim.tick() + cycle_ticks + grace_ticks
            local outcome = sim.do_after(actor, profile.cycle_seconds, {})
            if outcome ~= "ok" or op.canceled or not holding_in_active_hand(actor, tool) then
                break
            end
            local cur_owner, cur_sample, cur_refusal = resolve_source(actor, target)
            if cur_refusal ~= nil then
                send_msg(actor, cur_refusal, {})
                reported = true
                break
            end
            if cur_owner == nil or cur_sample == nil then
                break
            end
            local dest_tile = actor.tile
            if dest_tile == nil then
                send_msg(actor, MSG_NO_DISCHARGE, {})
                reported = true
                break
            end
            local dest_owner = dest_tile.matter
            local dest_sample = sim.matter_read(dest_owner)
            if dest_sample == nil then
                send_msg(actor, MSG_NO_DISCHARGE, {})
                reported = true
                break
            end
            local draws, suspended_blocked =
                policy.plan_cycle_draws(cur_sample, mode, rate_scale, dest_sample.headspace_l)
            if #draws == 0 then
                if suspended_blocked then
                    send_msg(actor, MSG_DISCHARGE_FULL, {})
                    reported = true
                else
                    completed = true
                end
                break
            end
            local all_emptied = true
            local transfer_failed = false
            for _, draw in draws do
                local refused = sim.matter.transfer({
                    from = cur_owner,
                    to = dest_owner,
                    amount = draw.amount,
                    phases = draw.phases,
                    reason = draw.reason,
                })
                if refused ~= nil then
                    transfer_failed = true
                    break
                end
                if not draw.empties then
                    all_emptied = false
                end
            end
            if transfer_failed then
                break
            end
            cycles_done += 1
            sim.sound.play({ sound = mode_spec.sound, at = dest_tile })
            if all_emptied then
                if suspended_blocked then
                    send_msg(actor, MSG_DISCHARGE_FULL, {})
                    reported = true
                else
                    completed = true
                end
                break
            end
        end
        op.task = nil
        remove_op(op)
        if not op.canceled then
            reset_tool_idle(tool, profile, nil)
        end
        if not op.canceled and not reported and actor.alive then
            if completed then
                send_target_msg(actor, target, mode_spec.done_pipe_key, mode_spec.done_container_key)
            elseif cycles_done >= policy.MAX_CYCLES then
                send_msg(actor, MSG_CYCLE_LIMIT, {})
            else
                send_msg(actor, MSG_INTERRUPTED, {})
            end
        end
        if not op.canceled and cycles_done > 0 and (completed or cycles_done >= policy.MAX_CYCLES) then
            local target_key: string
            local site: TileAddress?
            if target.kind == "pipe" then
                target_key = "pipe:" .. tile_key.of(target.at) .. ":" .. tostring(target.instance)
                site = target.at
            else
                target_key = "container:" .. tostring(target.entity)
                site = if target.entity.alive then target.entity.tile else nil
            end
            if site == nil and actor.alive then
                site = actor.tile
            end
            research_awards.grant("eng_phase_flush", {
                actor = actor,
                site = site,
                target_key = target_key,
            })
        end
    end)
    op.task = spawned
    active_ops[#active_ops + 1] = op
    sim.appearance.set_state({ entity = tool, state = active_state_for(profile, mode) })
    send_target_msg(actor, target, mode_spec.start_pipe_key, mode_spec.start_container_key)
    return true
end

local function on_tool_moved(ev: EntityLocationChangedPayload): ()
    prune_dead_ops()
    local tool = ev.entity
    local profile = tool_profile(tool)
    if profile == nil then
        return
    end
    local canceled = cancel_tool_ops(tool, false, true)
    if canceled or is_active_state(tool.state) then
        reset_tool_idle(tool, profile, nil)
    end
end

-- Binds pipe-conduit flushing and movement-reset cleanup onto a phase tool's
-- behavior definition.
function phase_flush.attach_tool(definition: Definition, profile: ToolProfile): ()
    local function on_pipe_use(ev: InteractionUsePayload): boolean | { replaced: boolean }
        if ev.gesture ~= "primary" then
            return { replaced = false }
        end
        local claim = ev.claim
        if claim == nil or claim.kind ~= "conduit" or claim.instance == nil then
            return { replaced = false }
        end
        local started = begin_flush(ev.actor, ev.subject, profile, {
            kind = "pipe",
            at = ev.at,
            instance = claim.instance,
        })
        if not started then
            return { replaced = false }
        end
        return true
    end
    definition:handle("interaction.use", { kind = "replace", route = "use" }, on_pipe_use)
    definition:handle("entity.location.changed", { kind = "react" }, on_tool_moved)
end

-- Cycles the Chief Engineer's phase lance through pig -> bilge -> bleed -> vacuum.
-- Cancels any active flush on the lance before updating its mode and sprite state.
function phase_flush.cycle_lance_mode(ev: { actor: Handle, subject: Handle }): boolean
    prune_dead_ops()
    local lance = ev.subject
    local user = ev.actor
    local dial = sim.mode.read(lance)
    if dial == nil then
        return false
    end
    local next_index = (dial.index + 1) % dial.count
    local next_mode = policy.LANCE_MODES[next_index + 1]
    if next_mode == nil then
        return false
    end
    cancel_tool_ops(lance, false, false)
    sim.mode.set({ entity = lance, mode = next_index })
    sim.appearance.set_state({ entity = lance, state = next_mode })
    local at = user.tile or lance.tile
    if at ~= nil then
        sim.sound.play({ sound = "switch_click", at = at })
    end
    send_msg(user, policy.MODES[next_mode].selected_key, {})
    return true
end

-- Attempts to flush `ev.subject` if the actor's active implement is one of the
-- four phase tools. Returns false for every other implement so panels, tools,
-- and vessel interactions continue untouched.
function phase_flush.try_container(ev: InteractionUsePayload, container_policy: ContainerPolicy?): boolean
    if ev.gesture ~= "primary" then
        return false
    end
    local implement = ev.implement
    if implement == nil or not implement.alive then
        return false
    end
    local profile = tool_profile(implement)
    if profile == nil then
        return false
    end
    return begin_flush(ev.actor, implement, profile, {
        kind = "container",
        entity = ev.subject,
        policy = container_policy,
    })
end

type UseFallback = (ev: InteractionUsePayload) -> boolean | { replaced: boolean }

-- Opt-in container template: binds a single `interaction.use` replace handler
-- on `definition` so any phase tool can flush that object's matter container.
-- Pass `fallback` to compose with an existing receiver handler (e.g. a panel
-- opener), since only the last `replace` handler on a definition runs.
function phase_flush.attach_container(
    definition: Definition,
    container_policy: ContainerPolicy?,
    fallback: UseFallback?
): ()
    local function on_container_use(ev: InteractionUsePayload): boolean | { replaced: boolean }
        if phase_flush.try_container(ev, container_policy) then
            return true
        end
        if fallback ~= nil then
            local result = fallback(ev)
            if result == true then
                return true
            end
            if type(result) == "table" then
                return result
            end
        end
        return { replaced = false }
    end
    definition:handle("interaction.use", { kind = "replace", route = "interact" }, on_container_use)
end

return phase_flush
