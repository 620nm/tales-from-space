-- Bounded Luau decision handlers for scripted NPCs. Zero per-tick Luau:
-- native behavior trees do all stepping, sensing, and heatmap climbing,
-- invoking these handlers only on attach, action completion, and cadenced
-- signal edges.
local decisions = {}

local HUNT_SIGNAL = "lunatic/tfs:npc_hunt_decide"
local WORKER_SIGNAL = "lunatic/tfs:npc_worker_decide"
local WRENCH_ID = "wrench"
local CANISTER_ID = "canister"
local PAGE_LIMIT = 32

type SignalPayload = {
    body: Handle?,
    at: TileAddress?,
    tick: number?,
}

local function has_wrench(body: Handle): boolean
    local rows = sim.inventory(body, { nested = false })
    for i = 1, #rows do
        local row = rows[i]
        if row.location.kind == "hand" and row.item.prototype == WRENCH_ID then
            return true
        end
    end
    return false
end

local function nearest_prototype(body: Handle, proto: string): Handle?
    local origin = body.tile
    if origin == nil then
        return nil
    end
    local page = sim.query.entities({
        prototype = proto,
        limit = PAGE_LIMIT,
    })
    local best: Handle? = nil
    local best_dist = 100000
    for _, hit in page.entities do
        local tile = hit.tile
        if tile ~= nil then
            local dx = tile.x - origin.x
            if dx < 0 then
                dx = -dx
            end
            local dy = tile.y - origin.y
            if dy < 0 then
                dy = -dy
            end
            local dist = if dx > dy then dx else dy
            if dist < best_dist then
                best_dist = dist
                best = hit
            end
        end
    end
    return best
end

local function decide_worker(body: Handle): ()
    if has_wrench(body) then
        local canister = nearest_prototype(body, CANISTER_ID)
        if canister ~= nil and canister.state ~= "displaced" and canister.tile ~= nil then
            sim.control.set_input({ entity = body, key = "stage", value = "use_tool" })
            sim.control.set_goal({ entity = body, at = canister.tile })
        else
            sim.control.set_input({ entity = body, key = "stage", value = "done" })
        end
    else
        sim.control.set_input({ entity = body, key = "stage", value = "fetch_tool" })
        local wrench = nearest_prototype(body, WRENCH_ID)
        if wrench ~= nil and wrench.tile ~= nil then
            sim.control.set_goal({ entity = body, at = wrench.tile })
        end
    end
end

local function on_attached(ev: ControlAttachedPayload): ()
    if ev.program == "prey_hunter" then
        sim.control.set_heatmap({ entity = ev.body, field = "prey_scent", path_weight = -0.5 })
        sim.control.set_input({ entity = ev.body, key = "hunt_mode", value = "scent" })
    elseif ev.program == "service_worker" then
        decide_worker(ev.body)
    end
end

local function on_worker_signal(ev: SignalPayload): ()
    local body = ev.body
    if body == nil then
        return
    end
    local state = sim.control.read(body)
    if state ~= nil and state.program == "service_worker" and state.status ~= "suspended" then
        decide_worker(body)
    end
end

local function on_action_done(ev: ControlActionDonePayload): ()
    local state = sim.control.read(ev.body)
    if state ~= nil and state.program == "service_worker" and state.status ~= "suspended" then
        decide_worker(ev.body)
    end
end

local function on_hunt_signal(_ev: SignalPayload): ()
    -- Decision point reserved for mode switches; native tree climbs prey_scent.
end

function decisions.register(): ()
    sim.event(HUNT_SIGNAL, { family = "notification", payload = { tick = "ticks" } })
    sim.event(WORKER_SIGNAL, { family = "notification", payload = { tick = "ticks" } })
    sim.handle("control.attached", { kind = "react" }, on_attached)
    sim.handle("control.action.done", { kind = "react" }, on_action_done)
    sim.handle(HUNT_SIGNAL, { kind = "react" }, on_hunt_signal)
    sim.handle(WORKER_SIGNAL, { kind = "react" }, on_worker_signal)
end

return decisions
