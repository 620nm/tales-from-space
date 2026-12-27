local physical_profiles = require("@lib/physical_profiles")
local action_rules = require("@lib/action_rules")
local blood_identity = require("@lib/blood_identity")
local surgery_tools = require("@lib/medical/surgery_tools")

-- The pill: one dose, once.
-- tg: `/obj/item/reagent_containers/applicator/pill`
-- (code/modules/reagents/reagent_containers/pill.dm:1-11).
--
-- It arrives EMPTY off the shelf and empty out of the packager's
-- extruder; what makes a pill a dose of anything is the transfer the
-- packager makes into it (fixtures/chem_packager.luau), exactly as what
-- makes a beaker a beaker of libital is the pour. One prototype, every
-- medicine.
--
-- One gesture: a click on your own tile swallows it, which is the swig
-- every vessel in this pack already has (beaker.luau, cola.luau) with
-- two differences. It moves EVERYTHING rather than a mouthful -- a pill
-- is not something you sip -- and it moves every phase rather than the
-- condensed ones, because the coating is about to be gone and anything
-- left in it would be annihilated with it rather than swallowed. Then
-- the pill itself is spent: `Handle:consume` is the verb for a whole
-- item being used up (the pipe dispenser swallows fittings with it,
-- fixtures/pipe_dispenser.luau), and it lands on the record as
-- `ItemConsumed` rather than as the LOSS `entity.despawn` would write.

-- A pill on its way down: who fed it, who took it, and where it landed.
type PillSwallow = { user: Handle, target: Handle, at: TileAddress, animate: boolean }
type PendingTransfer = {
    pill_ref: EntityRef,
    pill_key: string,
    user: Handle,
    target: Handle,
    at: TileAddress,
    animate: boolean,
    transfusion: blood_identity.TransfusionToken?,
}
type BusyFeed = {
    serial: number,
    expires_tick: number,
}

local MOLAR_EPSILON = 1e-9

local content = {
    id = "pill",
    category = "medical/supplies",
    entity_class = "carried",
    visual_layer = "item",
    motion_response = physical_profiles.loose_item1kg,
    name_label = "lunatic/tfs:entity.pill.name",
    name = "pill",
    sprite = "pill",
    inhand_sprite = { "held_pill_l", "held_pill_r" },
    examine = {
        flavor = "A tablet with a smooth coating. Whatever is in it, it "
            .. "is all in there at once.",
    },
    -- tg's `volume = 50` (pill.dm:11). A tablet reading fifty
    -- milliliters is tg's own arithmetic rather than a coating anybody
    -- could measure, and it is the number that matters: the shell is
    -- the whole of what a vessel holds (docs/MATTER.md 5), so a smaller
    -- one would trim a chemist's dose at the extruder for no reason
    -- anybody at the bench could see.
    volume_ml = 50,
    -- What a machine's dock takes (lib/dock.luau).
    hint_tags = { "vessel" },
    -- A coating is a lid. Nothing evaporates out of a pill in a pocket.
    sealed = true,
    -- tg's pill has ONE fill picture and no thresholds -- `pill` on the
    -- shared fill sheet, tinted by what is inside -- the same bargain
    -- the dropper takes (docs/ASSETS.md; reagent_containers.dm:287-307).
    fill_sprites = {
        { 1, "pill_fill" },
    },
}

content.actions = {
    action_rules.primary("drink", action_rules.fact("target.is_actor_tile", true)),
    action_rules.attack("feed_pill"),
}

if sim ~= nil then
    local script_definition =
        sim.define("behavior", "lunatic/tfs:" .. content.id, { prototype = content.id })
    -- Swallowed is said once the pill is spent, correlated by the token id.
    -- The drink goes first because a spent pill has nothing left to drink
    -- from: a consume an exchange holds leaves the pill emptied, not
    -- swallowed.
    local next_swallow_id = 0
    local swallows: { [number]: PillSwallow } = {}
    local next_transfer_id = 0
    local pending_transfers: { [number]: PendingTransfer } = {}
    local in_flight_pills: { [string]: boolean } = {}
    local next_feed_serial = 0
    local busy_feeders: { [string]: BusyFeed } = {}

    local function reset_state(): ()
        next_swallow_id = 0
        swallows = {}
        next_transfer_id = 0
        pending_transfers = {}
        in_flight_pills = {}
        next_feed_serial = 0
        busy_feeders = {}
    end

    local function clear_busy(actor_key: string, serial: number): ()
        local entry = busy_feeders[actor_key]
        if entry ~= nil and entry.serial == serial then
            busy_feeders[actor_key] = nil
        end
    end

    -- Matches engine `PhaseMask::CONDENSED` default for `sim.matter.transfer`.
    local function condensed_moles(obj: Handle): number?
        local read = sim.matter_read(obj)
        if read == nil then
            return nil
        end
        local sum = 0
        for _, phases in read.contents do
            sum += (phases.liquid or 0) + (phases.solid or 0)
        end
        return sum
    end

    local function consume_dose(
        self: Handle,
        user: Handle,
        target: Handle,
        at: TileAddress,
        animate: boolean
    ): boolean
        if (condensed_moles(self) or 0) < MOLAR_EPSILON then
            sim.message.send({
                recipient = user,
                message = sim.msg("lunatic/tfs:items.pill.the_pill_is_a_blank", {}),
            })
            return true
        end
        if surgery_tools.active_held(user) ~= self then
            return true
        end
        if sim.matter_read(target) == nil then
            return true
        end
        local pill_key = tostring(self)
        if in_flight_pills[pill_key] then
            return true
        end
        next_transfer_id += 1
        local transfer_id = next_transfer_id
        in_flight_pills[pill_key] = true
        pending_transfers[transfer_id] = {
            pill_ref = self:ref(),
            pill_key = pill_key,
            user = user,
            target = target,
            at = at,
            animate = animate,
            transfusion = blood_identity.transfer_token(self, target, nil),
        }
        if
            sim.matter.transfer({
                from = self,
                to = target,
                amount = "all",
                channel = "circulation",
                reason = "drink",
                token = transfer_id,
            }) ~= nil
        then
            pending_transfers[transfer_id] = nil
            in_flight_pills[pill_key] = nil
            return true -- refused: nothing swallowed, the pill stays whole
        end
        return true
    end

    local function on_consume_done(ev: ItemConsumeDonePayload): ()
        local id = ev.token
        if type(id) ~= "number" then
            return
        end
        local swallow = swallows[id]
        swallows[id] = nil
        if swallow == nil or ev.result ~= "done" then
            return
        end
        sim.sound.play({ sound = "drink", at = swallow.at })
        if swallow.target == swallow.user then
            sim.message.send({
                recipient = swallow.user,
                message = sim.msg("lunatic/tfs:items.pill.you_swallow_the_pill", {}),
            })
            return
        end
        sim.message.send({
            recipient = swallow.user,
            message = sim.msg("lunatic/tfs:items.pill.fed_other", {
                target = swallow.target.name or "",
            }),
        })
        if swallow.target.alive and swallow.animate then
            sim.message.send({
                recipient = swallow.target,
                message = sim.msg("lunatic/tfs:items.pill.fed_target", {
                    actor = swallow.user.name or "",
                }),
            })
        end
    end

    local function on_transfer_done(ev: MatterTransferDonePayload): ()
        local transfer_id = ev.token
        if type(transfer_id) ~= "number" then
            return
        end
        local pending = pending_transfers[transfer_id]
        pending_transfers[transfer_id] = nil
        if pending == nil then
            return
        end
        in_flight_pills[pending.pill_key] = nil
        if ev.result ~= "done" or (ev.moved or 0) <= 0 then
            return
        end
        blood_identity.settle_transfusion(ev.to, ev.moved, pending.transfusion)
        -- What a full body had no room for went back into the pill.
        if ev.refused > MOLAR_EPSILON then
            sim.sound.play({ sound = "drink", at = pending.at })
            local partly = sim.msg("lunatic/tfs:items.pill.partly_swallowed", {})
            sim.message.send({ recipient = pending.user, message = partly })
            if pending.target ~= pending.user and pending.target.alive and pending.animate then
                sim.message.send({ recipient = pending.target, message = partly })
            end
            return
        end
        local pill = sim.resolve(pending.pill_ref)
        if pill == nil or not pill.alive then
            return
        end
        next_swallow_id += 1
        local id = next_swallow_id
        if pill:consume(id) == nil then
            swallows[id] = {
                user = pending.user,
                target = pending.target,
                at = pending.at,
                animate = pending.animate,
            }
        end
    end

    local function on_interaction_use(
        ev: InteractionUsePayload
    ): boolean | { replaced: boolean }
        local self, user, at = ev.subject, ev.actor, ev.at
        local own = user.tile
        if
            own == nil
            or at.instance ~= own.instance
            or at.z ~= own.z
            or at.x ~= own.x
            or at.y ~= own.y
        then
            return { replaced = false } -- only a click on your own tile swallows
        end
        if sim.matter_read(user) == nil then
            return { replaced = false }
        end
        local body = sim.body.read(user)
        return consume_dose(self, user, user, at, body ~= nil and body.animate == true)
    end

    local function on_attack_swing(
        ev: AttackSwingPayload
    ): boolean | { replaced: boolean }
        local self, user, target = ev.implement, ev.actor, ev.target
        if self == nil or target == nil then
            return { replaced = false }
        end
        local target_body = sim.body.read(target)
        if target_body == nil or sim.matter_read(target) == nil then
            return { replaced = false }
        end
        if (condensed_moles(self) or 0) < MOLAR_EPSILON then
            sim.message.send({
                recipient = user,
                message = sim.msg("lunatic/tfs:items.pill.the_pill_is_a_blank", {}),
            })
            return true
        end
        if surgery_tools.active_held(user) ~= self then
            return true
        end
        if target == user then
            local at = user.tile or target.tile
            if at == nil then
                return true
            end
            return consume_dose(self, user, user, at, target_body.animate == true)
        end
        if not sim.entity.in_reach(user, target, user) then
            sim.message.send({
                recipient = user,
                message = sim.msg("lunatic/tfs:items.pill.out_of_reach", {}),
            })
            return true
        end
        local actor_key = tostring(user)
        local active = busy_feeders[actor_key]
        if active ~= nil and active.expires_tick > sim.tick() then
            return true
        end
        next_feed_serial += 1
        local serial = next_feed_serial
        busy_feeders[actor_key] = {
            serial = serial,
            expires_tick = sim.tick() + sim.ticks(3.0) + sim.tick_hz(),
        }
        sim.message.send({
            recipient = user,
            message = sim.msg("lunatic/tfs:items.pill.feed_start", {
                target = target.name or "",
            }),
        })
        sim.spawn_task(user, function(): ()
            local outcome = sim.do_after(user, 3.0, { subject = target })
            clear_busy(actor_key, serial)
            if outcome ~= "ok" then
                return
            end
            if not user.alive or not target.alive or not self.alive then
                return
            end
            if surgery_tools.active_held(user) ~= self then
                return
            end
            if not sim.entity.in_reach(user, target, user) then
                sim.message.send({
                    recipient = user,
                    message = sim.msg("lunatic/tfs:items.pill.out_of_reach", {}),
                })
                return
            end
            local body = sim.body.read(target)
            if body == nil or sim.matter_read(target) == nil then
                return
            end
            local at = target.tile or user.tile
            if at == nil then
                return
            end
            consume_dose(self, user, target, at, body.animate == true)
        end)
        return true
    end

    sim.handle("round.bootstrap", { kind = "react" }, reset_state)
    script_definition:handle("item.consume.done", { kind = "react", issued_by_me = true }, on_consume_done)
    script_definition:handle("matter.transfer.done", { kind = "react", issued_by_me = true }, on_transfer_done)
    script_definition:handle("interaction.use", { kind = "replace", route = "use" }, on_interaction_use)
    script_definition:handle("attack.swing", { kind = "replace", route = "attack" }, on_attack_swing)
end

return content
