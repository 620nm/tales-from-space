-- Hydraulic clamp fitted to the APLU MK-I "Ripley".
-- Pinned tgstation 5ee81d694bd1f15bb4f39e3da49918ead35de4ca:
--   code/modules/vehicles/mecha/equipment/tools/work_tools.dm:8-9,20,71-93,131-140.
local action_rules = require("@lib/action_rules")
local piloting = require("@lib/remote/piloting")
local research_awards = require("@lib/research/awards")

local EQUIP_COOLDOWN_SECONDS = 1.5 -- work_tools.dm:9 (equip_cooldown = 15 deciseconds)
local CLAMP_DAMAGE = 20 -- work_tools.dm:20 (clamp_damage = 20)
local CARGO_SEAT = "cargo"
local CARGO_CAPACITY = 15 -- working/ripley.dm:290

local COOLDOWN_UNTIL_FIELD = "lunatic/tfs:clamp_cooldown_tick"
local MSG_EXITING = "lunatic/tfs:items.mecha_hydraulic_clamp.exiting"
local MSG_COOLING = "lunatic/tfs:items.mecha_hydraulic_clamp.cooling"
local MSG_CARGO_FULL = "lunatic/tfs:items.mecha_hydraulic_clamp.cargo_full"
local MSG_LOAD_START = "lunatic/tfs:items.mecha_hydraulic_clamp.load_start"
local MSG_LOAD_DONE = "lunatic/tfs:items.mecha_hydraulic_clamp.load_done"
local MSG_LOAD_ABORTED = "lunatic/tfs:items.mecha_hydraulic_clamp.load_aborted"
local MSG_SQUEEZE = "lunatic/tfs:items.mecha_hydraulic_clamp.squeeze"

local content = {
    id = "mecha_hydraulic_clamp",
    entity_class = "carried",
    visual_layer = "item",
    name_label = "lunatic/tfs:entity.mecha_hydraulic_clamp.name",
    name = "hydraulic clamp",
    category = "tools",
    sprite = "mecha_clamp", -- work_tools.dm:8
    actions = {
        action_rules.primary("load_crate", action_rules.kind("machine")),
        action_rules.attack("clamp_squeeze"),
    },
    interaction_labels = {
        primary = { label = "lunatic/tfs:action.clamp_use" },
    },
}

local next_load_seq = 1
local pending_loads: { [number]: EntityRef } = {}

local function notify(actor: Handle, key: string): ()
    if actor.alive then
        sim.message.send({ recipient = actor, message = sim.msg(key, {}) })
    end
end

local function is_crate(entity: Handle): boolean
    local proto = entity.prototype
    if proto == nil then
        return false
    end
    return proto == "crate" or string.sub(proto, 1, 6) == "crate."
end

local function cooling_down(clamp: Handle): boolean
    local raw: unknown = sim.field.get(clamp, COOLDOWN_UNTIL_FIELD)
    return type(raw) == "number" and sim.tick() < raw
end

local function start_cooldown(clamp: Handle): ()
    local until_tick = sim.tick() + sim.ticks(EQUIP_COOLDOWN_SECONDS)
    sim.field.set({ entity = clamp, key = COOLDOWN_UNTIL_FIELD, value = until_tick })
end

local function on_use(ev: InteractionUsePayload): { replaced: boolean }
    local actor = ev.actor
    local clamp = ev.subject
    local target = ev.target
    if target == nil and ev.claim ~= nil then
        target = ev.claim.entity
    end
    if target == nil or not target.alive or target == actor then
        return { replaced = false }
    end
    if not piloting.is_vehicle(actor) then
        return { replaced = false }
    end
    if piloting.is_exiting(actor) then
        notify(actor, MSG_EXITING)
        return { replaced = true }
    end
    if cooling_down(clamp) then
        notify(actor, MSG_COOLING)
        return { replaced = true }
    end
    if is_crate(target) then
        local count = #sim.seat.contents(actor, CARGO_SEAT)
        if count >= CARGO_CAPACITY then
            notify(actor, MSG_CARGO_FULL)
            return { replaced = true }
        end
        local subject = target
        start_cooldown(clamp)
        notify(actor, MSG_LOAD_START)
        sim.spawn_task(actor, function()
            if sim.do_after(actor, EQUIP_COOLDOWN_SECONDS, { subject = subject }) ~= "ok" then
                notify(actor, MSG_LOAD_ABORTED)
                return
            end
            if not actor.alive or not subject.alive or piloting.is_exiting(actor) then
                notify(actor, MSG_LOAD_ABORTED)
                return
            end
            if #sim.seat.contents(actor, CARGO_SEAT) >= CARGO_CAPACITY then
                notify(actor, MSG_CARGO_FULL)
                return
            end
            local seq = next_load_seq
            next_load_seq += 1
            pending_loads[seq] = actor:ref()
            sim.entity.transfer({
                entity = subject,
                to = { holder = actor, seat = CARGO_SEAT },
                reason = "clamp_load",
                token = { kind = "clamp_load", seq = seq },
            })
        end)
        return { replaced = true }
    end
    return { replaced = false }
end

local function on_swing(ev: AttackSwingPayload): boolean | { replaced: boolean }
    local actor = ev.actor
    local target = ev.target
    local clamp = ev.implement
    if clamp == nil or clamp == actor or not target.alive or target == actor then
        return { replaced = false }
    end
    if sim.body.read(target) == nil then
        return { replaced = false }
    end
    if not piloting.is_vehicle(actor) then
        return { replaced = false }
    end
    if piloting.is_exiting(actor) then
        notify(actor, MSG_EXITING)
        return true
    end
    if cooling_down(clamp) then
        notify(actor, MSG_COOLING)
        return true
    end
    start_cooldown(clamp)
    sim.damage.apply({
        target = target,
        amounts = { brute = CLAMP_DAMAGE },
    })
    notify(actor, MSG_SQUEEZE)
    return true
end

if sim ~= nil then
    sim.define("entity_field", COOLDOWN_UNTIL_FIELD, {
        schema = "int",
        replicate = "server",
    })
    local messages = {
        MSG_EXITING,
        MSG_COOLING,
        MSG_CARGO_FULL,
        MSG_LOAD_START,
        MSG_LOAD_DONE,
        MSG_LOAD_ABORTED,
        MSG_SQUEEZE,
    }
    for i = 1, #messages do
        sim.define("message", messages[i], { placeholders = {} })
    end
    local behavior = sim.define("behavior", "lunatic/tfs:" .. content.id, {
        prototype = content.id,
    })
    behavior:handle("interaction.use", { kind = "replace", route = "use" }, on_use)
    behavior:handle("attack.swing", { kind = "replace", route = "attack" }, on_swing)
    sim.handle("round.bootstrap", { kind = "react" }, function()
        pending_loads = {}
    end)
    sim.handle("entity.transfer.done", { kind = "react" }, function(ev: EntityTransferDonePayload)
        local tok = ev.token
        if type(tok) ~= "table" or tok.kind ~= "clamp_load" then
            return
        end
        local seq = tok.seq
        if type(seq) ~= "number" then
            return
        end
        local ref = pending_loads[seq]
        pending_loads[seq] = nil
        if ref == nil then
            return
        end
        local actor = sim.resolve(ref)
        if actor == nil or not actor.alive then
            return
        end
        if ev.result == "done" then
            notify(actor, MSG_LOAD_DONE)
            piloting.refresh(actor)
            research_awards.grant("sup_ripley_crate_load", {
                actor = piloting.pilot_of(actor),
                site = actor.tile,
                target_key = tostring(ev.entity),
            })
        else
            notify(actor, MSG_LOAD_ABORTED)
        end
    end)
end

return content
