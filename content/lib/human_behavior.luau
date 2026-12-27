-- Behavior installation for the human body plan (`content/bodies/human.luau`).
-- Wires movement, climbing, wading, dragging, stripping, surgery, blood,
-- breathing, illness, pulling, and threshold reactions.
local actor_access = require("@lib/access/actor_access")
local afterlife = require("@lib/rounds/afterlife")
local airborne = require("@lib/medical/airborne")
local blood_harmony = require("@lib/medical/blood_harmony")
local blood_identity = require("@lib/blood_identity")
local body_drag = require("@lib/body_drag")
local body_heat = require("@lib/medical/body_heat")
local breathing = require("@lib/breathing")
local cadaver_stock = require("@lib/cadaver_stock")
local climbing = require("@lib/climbing")
local crew_record = require("@lib/crew/crew_record")
local fall = require("@lib/fall")
local host_illness = require("@lib/medical/host_illness")
local join_board = require("@lib/crew/join_board")
local map_boot = require("@lib/map_boot")
local piloting = require("@lib/remote/piloting")
local seats = require("@lib/seats")
local strip = require("@lib/strip")
local surgery = require("@lib/medical/surgery")
local wading = require("@lib/wading")

local human_behavior = {}
local globals_installed = false

-- Only STOP freezes and stops the body; HOLD names soft crit.
local STOP: { [string]: boolean } = { dead = true, undone = true }
table.freeze(STOP)
local HOLD: { [string]: boolean } = { crit = true }
table.freeze(HOLD)

local function can_pull(actor: Handle): boolean
    if actor.alive ~= true then
        return false
    end
    local snapshot = sim.body.read(actor)
    if snapshot == nil then
        return false
    end
    if snapshot.plan == "observer" or snapshot.plan == "room_observer" then
        return false
    end
    if not snapshot.controllable or not snapshot.animate then
        return false
    end
    for _, id in snapshot.thresholds do
        if STOP[id] or HOLD[id] or id == "unconscious" then
            return false
        end
    end
    return true
end

local function on_move_cross(ev: MoveCrossPayload)
    local answer = wading.on_cross(ev)
    local stagger_s = fall.stagger_step_add_s(ev.mover)
    if stagger_s == 0 then
        return answer
    end
    local wade = answer.move_cost
    local wade_add = if wade ~= nil then wade.add else 0
    return { move_cost = { add = wade_add + stagger_s } }
end

local function on_move_cross_done(ev: MoveCrossDonePayload): ()
    -- The seam transfer first: a wading fault must not strand a body.
    map_boot.on_cross_done(ev)
    wading.on_cross_done(ev)
    -- A walk refused at a ledge becomes the climb onto it.
    if seats.holding(ev.mover) == nil then
        climbing.on_cross_done(ev)
    end
end

local function on_land_done(ev: MotionLandDonePayload): ()
    map_boot.on_land_done(ev)
    wading.on_land_done(ev)
end

local function on_interaction_act(
    ev: InteractionActPayload
): boolean | { replaced: boolean }
    if ev.channel == "strip" then
        return strip.on_act(ev)
    end
    return surgery.on_choice_act(ev)
end

local function on_transfer_done(ev: EntityTransferDonePayload): ()
    body_drag.on_transfer_done(ev)
    strip.on_transfer_done(ev)
end

local function on_attack_swing(ev: AttackSwingPayload): boolean
    local implement: Handle? = if ev.implement ~= ev.actor then ev.implement else nil
    if piloting.on_attack_swing(ev.actor, ev.target, implement) then
        return true
    end
    if surgery.on_attack_swing(ev.actor, ev.target, implement) then
        return true
    end
    sim.message.send({
        recipient = ev.actor,
        message = sim.msg("lunatic/tfs:bodies.human.poke", {
            target = ev.target.name or "",
        }),
    })
    sim.ledger.record({
        kind = "lunatic/tfs:poked",
        fields = { target = ev.target },
    })
    return true
end

local function on_interaction_use(
    ev: InteractionUsePayload
): boolean | { replaced: boolean }
    if ev.actor ~= ev.subject then
        return { replaced = false }
    end
    if surgery.on_self_click(ev.actor) then
        return true
    end
    return { replaced = false }
end

local function on_body_spawn_done(ev: BodySpawnDonePayload): ()
    local assigned = blood_identity.stamp(ev.body)
    crew_record.record_body(ev.body, assigned)
    breathing.schedule(ev.body)
end

-- Nobody tows a body out of a seat it is buckled into.
local function on_entity_pull(ev: EntityPullPayload): { canceled: boolean }
    if ev.canceled then
        return { canceled = true }
    end
    return { canceled = not can_pull(ev.actor) or seats.holding(ev.target) ~= nil }
end

local function on_mob_life(ev: MobLifePayload): ()
    blood_harmony.on_life(ev)
    body_heat.on_life(ev)
    host_illness.on_life(ev)
    airborne.on_life(ev)
    wading.on_life(ev)
    if ev.entity.pulling ~= nil and not can_pull(ev.entity) then
        sim.pull.release({ puller = ev.entity })
    end
end

local function has_condition(conditions: { string }, wanted: string): boolean
    for _, cond in conditions do
        if cond == wanted then
            return true
        end
    end
    return false
end

local function on_threshold_done(ev: BodyThresholdDonePayload): ()
    local body = ev.body
    local stop, hold, dead, undone = false, false, false, false
    local unconscious, deaf, mute, no_grip = false, false, false, false
    local snapshot = sim.body.read(body)
    if snapshot == nil then
        return
    end
    for _, id in snapshot.thresholds do
        if STOP[id] then
            stop = true
        end
        if HOLD[id] then
            hold = true
        end
        if id == "dead" then
            dead = true
        elseif id == "undone" then
            undone = true
        elseif id == "unconscious" then
            unconscious = true
        elseif id == "deaf" then
            deaf = true
        elseif id == "mute" then
            mute = true
        elseif id == "no_grip" then
            no_grip = true
        end
    end
    -- Crossing `dead` or `undone` latches `deceased` and arrests a seated
    -- heart (`band = { lo = 0, hi = 0 }`) without destroying it, leaving
    -- `organ.failing` strictly for genuinely ruined hearts.
    if (ev.edge == "dead" and dead) or (ev.edge == "undone" and undone) then
        if (snapshot.properties.deceased or 0) < 0.5 then
            sim.body.set_property({ entity = body, property = "deceased", value = 1 })
        end
        local sockets = sim.sockets(body)
        local heart = if sockets ~= nil then sockets.heart else nil
        if heart ~= nil and heart.seated ~= false and not has_condition(heart.conditions, "arrested") then
            sim.component.set_condition({
                host = body,
                selector = "heart",
                condition = "arrested",
                held = true,
            })
        end
    end
    local drop_edge = ev.edge == "unconscious"
        or ev.edge == "no_grip"
        or ev.edge == "crit"
        or ev.edge == "dead"
        or ev.edge == "undone"
    if (stop or hold or unconscious or no_grip) and drop_edge then
        local at = body.tile
        if at ~= nil then
            local rows = sim.inventory(body, { nested = false })
            for i = 1, #rows do
                local row = rows[i]
                if row.location.kind == "hand" then
                    sim.entity.transfer({ entity = row.item, to = at, reason = "drop" })
                end
            end
        end
    end
    sim.body.set_facts({
        entity = body,
        facts = {
            lens = if stop then "departed" else false,
            animate = not stop,
            controllable = not stop and not unconscious,
            hearing = not stop and not unconscious and not deaf,
            speech = not stop and not unconscious and not mute,
            grasping = not stop and not unconscious and not no_grip,
            label = if stop
                then "Dead"
                elseif hold then "Critical"
                elseif unconscious then "Unconscious"
                else "",
        },
    })
    if stop then
        breathing.on_body_stopped(body)
    end
    if (stop or hold or unconscious) and body.pulling ~= nil then
        sim.pull.release({ puller = body })
    end
    local recover_edge = ev.edge == "crit_clear"
        or ev.edge == "dead_clear"
        or ev.edge == "undone_clear"
    if ev.edge == "dead" or ev.edge == "undone" then
        sim.message.send({
            recipient = body,
            message = sim.msg("lunatic/tfs:bodies.human.you_have_died", {}),
        })
    elseif ev.edge == "crit" then
        sim.message.send({
            recipient = body,
            message = sim.msg("lunatic/tfs:bodies.human.you_black_out", {}),
        })
    elseif recover_edge and not stop and not hold and not unconscious then
        sim.message.send({
            recipient = body,
            message = sim.msg("lunatic/tfs:bodies.human.you_come_to", {}),
        })
    end
end

function human_behavior.install(prototype_id: string): ()
    if not globals_installed then
        globals_installed = true
        host_illness.attach()
        local swim_timer = sim.define("timer", wading.SWIM_TIMER, { scope = "entity" })
        swim_timer:handle("timer.fire", { kind = "react" }, wading.on_timer_fire)
        sim.handle("entity.location.changed", { kind = "react" }, strip.on_location_changed)
        sim.handle("entity.pull", { kind = "veto" }, on_entity_pull)
    end
    local script_definition = sim.define("behavior", "lunatic/tfs:" .. prototype_id, { prototype = prototype_id })
    cadaver_stock.install(script_definition)
    join_board.install_body(script_definition)
    script_definition:handle("entity.spawn.done", { kind = "react" }, afterlife.on_body)
    script_definition:handle("move.cross", { kind = "contribute" }, on_move_cross)
    script_definition:handle("move.cross", { kind = "veto" }, climbing.on_cross_veto)
    script_definition:handle("move.cross", { kind = "veto" }, seats.on_cross_veto)
    script_definition:handle("entity.location.changed", { kind = "react" }, seats.on_moved)
    script_definition:handle("move.ledge_bump", { kind = "react", route = "bump" }, climbing.on_ledge_bump)
    script_definition:handle("move.cross.done", { kind = "react" }, on_move_cross_done)
    script_definition:handle("motion.land.done", { kind = "react", route = "land" }, on_land_done)
    script_definition:handle("interaction.drag", { kind = "replace", route = "drag" }, body_drag.on_drag)
    script_definition:handle("interaction.act", { kind = "replace", route = "act" }, on_interaction_act)
    script_definition:handle("entity.transfer.done", { kind = "react", issued_by_me = true }, on_transfer_done)
    script_definition:handle("attack.swing", { kind = "replace", route = "attack" }, on_attack_swing)
    script_definition:handle("interaction.use", { kind = "replace", route = "interact", hidden = "self-cauterize click when holding a heat source" }, on_interaction_use)
    script_definition:handle("climb.done", { kind = "react" }, climbing.on_done)
    script_definition:handle("access.derive", { kind = "transform" }, actor_access.derive)
    script_definition:handle("body.spawn.done", { kind = "react", route = "lifecycle" }, on_body_spawn_done)
    script_definition:handle("mob.life", { kind = "react", route = "lifecycle" }, on_mob_life)
    script_definition:handle("body.threshold.done", { kind = "react", route = "threshold" }, on_threshold_done)
end

return human_behavior
