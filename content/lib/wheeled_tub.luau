-- What a tub on wheels answers: a dense vessel on the deck, pulled and shoved
-- like a canister. It takes what is poured in with the secondary gesture, and with
-- `dump_seconds` tips out under a crowbar. tg: `/obj/structure/mop_bucket`
-- and its cart (code/game/objects/structures/janitor.dm); the rows are
-- docs/janitorial/trolley.md. Its pictures are the vessel's `fill_sprites`.
local action_rules = require("@lib/action_rules")

local wheeled_tub = {}

export type Spec = {
    id: string,
    noun: string,
    dump_seconds: number?,
}

-- tg's `CART_HAS_MINIMUM_REAGENT_VOLUME` (janitor.dm:1) is one unit, the
-- pack's bridge of 0.025 mol.
local MINIMUM_MOL = 0.025

-- What the pour row names: the pouring vessels that act on items, and the mop.
local POURABLE = {
    "mop",
    "bucket",
    "beaker",
    "beaker_bluespace",
    "beaker_cryostasis",
    "beaker_large",
    "beaker_metamaterial",
    "beaker_plastic",
    "bottle",
    "lab_flask",
    "test_tube",
    "water_bottle",
    "water_bottle_large",
}

local function say(user: Handle, key: string, noun: string): ()
    sim.message.send({ recipient = user, message = sim.msg(key, { noun = noun }) })
end

-- A selector list holds eight rows, so the roster nests.
local function pourable_hold(): action_rules.Selector
    local groups: { action_rules.Selector } = {}
    local group: { action_rules.Selector } = {}
    for _, id in ipairs(POURABLE) do
        table.insert(group, action_rules.fact("held.proto", id))
        if #group == 8 then
            table.insert(groups, { any = group })
            group = {}
        end
    end
    if #group > 0 then
        table.insert(groups, { any = group })
    end
    return { any = groups }
end

-- Moles a pour can tip out: gas stays in the vessel.
local function condensed_moles(held: Handle): number
    local reading = sim.matter_read(held)
    if reading == nil then
        return 0
    end
    local moles = 0
    for _, entry in pairs(reading.contents) do
        moles = moles + (entry.liquid or 0) + (entry.solid or 0)
    end
    return moles
end

function wheeled_tub.actions(spec: Spec): { action_rules.Action }
    local actions: { action_rules.Action } = {
        {
            id = "pour_in",
            gesture = "secondary",
            route = "self_use",
            label = "lunatic/tfs:action.wheeled_tub.pour_in",
            target = true,
            held = pourable_hold(),
            uses_held = true,
        },
    }
    if spec.dump_seconds ~= nil then
        table.insert(actions, {
            id = "dump",
            gesture = "secondary",
            route = "self_use",
            label = "lunatic/tfs:action.wheeled_tub.dump",
            target = true,
            held = action_rules.fact("held.proto", "crowbar"),
            uses_held = true,
        })
    end
    return actions
end

local SUPPORT_COMPONENTS = {
    "station_base",
    "catwalk",
    "lattice",
    "glass_floor",
    "reinforced_glass_floor",
    "lead_glass_floor",
    "reinforced_lead_glass_floor",
}

local function can_dump_at(at: TileAddress): boolean
    local state = sim.tile_state(at)
    if state == nil then
        return false
    end
    local solid = sim.solid_at(at, "walk")
    if solid == nil or solid.blocking then
        return false
    end
    if sim.has_component(at, "wall") or sim.has_component(at, "reinforced_wall") then
        return false
    end
    if state.walkable or sim.turf.material_at(at) ~= nil then
        return true
    end
    for _, component in ipairs(SUPPORT_COMPONENTS) do
        if sim.has_component(at, component) then
            return true
        end
    end
    return false
end

function wheeled_tub.attach(spec: Spec): Definition
    local definition = sim.define("behavior", "lunatic/tfs:" .. spec.id, { prototype = spec.id })

    type PendingTransfer = {
        kind: "dump" | "pour",
        user: Handle,
    }
    -- Token-keyed pending commands so `matter.transfer.done` discriminates
    -- crowbar dumps from vessel pours.
    local next_transfer_id = 0
    local pending_transfers: { [number]: PendingTransfer } = {}

    local function dump(tub: Handle, user: Handle, crowbar: Handle): ()
        if condensed_moles(tub) < MINIMUM_MOL then
            say(user, "lunatic/tfs:lib.wheeled_tub.empty", spec.noun)
            return
        end
        say(user, "lunatic/tfs:lib.wheeled_tub.dumping", spec.noun)
        local start = tub.tile
        sim.spawn_task(user, function()
            if
                sim.do_after(user, assert(spec.dump_seconds), { stationary = true }) ~= "ok"
                or not tub.alive
                or not user.alive
                or not crowbar.alive
                or sim.custody.holder(crowbar) ~= user
            then
                return
            end
            local at = tub.tile
            if at == nil or start == nil or at ~= start then
                say(user, "lunatic/tfs:lib.wheeled_tub.rolled_away", spec.noun)
                return
            end
            if not sim.entity.in_reach(user, tub) or not can_dump_at(at) then
                return
            end
            next_transfer_id += 1
            local id = next_transfer_id
            if
                sim.matter.transfer({
                    from = tub,
                    to = at.matter,
                    amount = "all",
                    reason = "spill",
                    token = id,
                }) == nil
            then
                pending_transfers[id] = { kind = "dump", user = user }
            end
        end)
    end

    definition:handle(
        "matter.transfer.done",
        { kind = "react", issued_by_me = true },
        function(ev: MatterTransferDonePayload)
            local id = ev.token
            if type(id) ~= "number" then
                return
            end
            local asked = pending_transfers[id]
            pending_transfers[id] = nil
            if asked == nil then
                return
            end
            if asked.kind == "dump" then
                local key = if ev.moved > 0 then "dumped" else "dump_nothing"
                say(asked.user, "lunatic/tfs:lib.wheeled_tub." .. key, spec.noun)
            else
                local key = if ev.spilled > 0 then "overflow" else "poured"
                say(asked.user, "lunatic/tfs:lib.wheeled_tub." .. key, spec.noun)
            end
        end
    )

    definition:handle("interaction.use", { kind = "replace", route = "self" }, function(ev)
        if ev.gesture ~= "secondary" then
            return { replaced = false }
        end
        local tub, user, held = ev.subject, ev.actor, ev.implement
        if held == nil or held == tub then
            return { replaced = false }
        end
        if held.prototype == "crowbar" then
            if spec.dump_seconds == nil then
                return { replaced = false }
            end
            dump(tub, user, held)
            return true
        end
        local source = sim.matter_read(held)
        if source == nil then
            return { replaced = false }
        end
        if source.sealed then
            sim.message.send({ recipient = user, message = sim.msg("lunatic/tfs:lib.vessel.open_before_pouring", {}) })
            return true
        end
        if condensed_moles(held) < MINIMUM_MOL then
            sim.message.send({ recipient = user, message = sim.msg("lunatic/tfs:lib.wheeled_tub.source_empty", {}) })
            return true
        end
        sim.sound.play({ sound = "slosh", at = ev.at })
        -- Overflow runs onto the deck under the tub.
        next_transfer_id += 1
        local id = next_transfer_id
        if
            sim.matter.transfer({
                from = held,
                to = tub,
                amount = "all",
                overflow = "spill",
                reason = "pour",
                token = id,
            }) == nil
        then
            pending_transfers[id] = { kind = "pour", user = user }
        end
        return true
    end)

    return definition
end

return wheeled_tub
