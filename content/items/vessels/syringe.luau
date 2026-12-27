local physical_profiles = require("@lib/physical_profiles")
local action_rules = require("@lib/action_rules")
local vessel = require("@lib/vessel")
local blood_identity = require("@lib/blood_identity")
local surgery_tools = require("@lib/medical/surgery_tools")

-- The syringe: fifteen milliliters of glass with a needle on it, and
-- the only thing on the station that reaches INTO somebody.
-- tg: `/obj/item/reagent_containers/syringe`
-- (code/modules/reagents/reagent_containers/syringes.dm:1-24,49-144).
--
-- Two gestures, and they are the same transfer with the ends swapped
-- (docs/LUAU-API.md 8.2). What you pointed at may be a vessel or a
-- crewman, because a bloodstream is a vessel like any other
-- (docs/BENCH.md 2), so there is no second code path for blood: pushing
-- into a body routes through `channel = "circulation"` with `reason = "inject"`,
-- pushing into a vessel overflows onto the deck with `reason = "pour"`,
-- and drawing uses the generic `sim.matter.transfer` without a reason.
--
-- WHICH WAY ROUND is a per-instance dial rather than a second mouse
-- button. tg splits the directions across primary and secondary click
-- (`interact_with_atom` injects at syringes.dm:49,
-- `interact_with_atom_secondary` draws at :109); this engine hands
-- content ONE click, so the direction is `modes = 2` -- the same
-- anonymous dial the cable coil picks its layer with -- flipped by
-- activating the syringe in hand, and said out loud when it flips. It
-- is not on the examine pane because there is no examine anchor to put
-- it there (docs/WIKI.md 3.1); the sentence when you turn it is the
-- whole announcement.
--
-- A PATIENT WHO IS NOT YOU IS A WAIT. tg holds the user still for
-- `CHEM_INTERACT_DELAY(3 SECONDS)` before either direction lands on
-- anybody but themselves (syringes.dm:78,124) and asks nothing about
-- whether that patient is awake, so neither does this. The wait is the
-- engine's `do_after`, whose guard rechecks every tick that the user is
-- alive, still holding this syringe and still in reach of the tile the
-- gesture started on -- and reach to the PATIENT is rechecked here
-- after the yield as well, because that guard watches a tile and a
-- crewman walks.
local U = 0.025

-- Where the dial's two positions point. 0 is the mint, because an empty
-- syringe has nothing to inject and filling it is the first thing
-- anybody does with one.
local DRAW, INJECT = 0, 1

local content = {
    id = "syringe",
    category = "medical/supplies",
    entity_class = "carried",
    visual_layer = "item",
    motion_response = physical_profiles.loose_item1kg,
    name_label = "lunatic/tfs:entity.syringe.name",
    name = "syringe",
    sprite = "syringe",
    inhand_sprite = { "held_syringe_l", "held_syringe_r" },
    examine = {
        flavor = "A glass barrel with a plunger and a very fine needle. "
            .. "Fifteen milliliters, and every one of them goes somewhere "
            .. "that matters.",
    },
    -- tg's `volume = 15` (syringes.dm:12). The barrel is the shell and
    -- the shell is the whole of what it holds (docs/MATTER.md 5).
    volume_ml = 15,
    -- What a machine's dock takes (lib/dock.luau).
    hint_tags = { "vessel" },
    -- A needle is not a mouth. tg's syringe carries no OPENCONTAINER
    -- flag, so nothing evaporates out of one standing on a bench and
    -- nothing condenses into it; what is drawn stays drawn until it is
    -- pushed somewhere.
    sealed = true,
    modes = 2,
    mode = DRAW,
    -- What the barrel shows. tg draws the fill from the shared fill
    -- sheet by ABSOLUTE units -- `"syringe[get_rounded_vol()]"` over
    -- the stops 0, 1, 5, 10, 15 (syringes.dm:172-176) -- and this
    -- engine's ladder is per cent of the shell, so tg's four pictures
    -- land at 1/15, 5/15, 10/15 and 15/15 of fifteen milliliters.
    fill_sprites = {
        { 1, "syringe_fill_1" },
        { 33, "syringe_fill_5" },
        { 66, "syringe_fill_10" },
        { 100, "syringe_fill_15" },
    },
    -- Clicking another loose vessel has to reach this handler rather than
    -- picking it up: drawing is a thing you do TO the thing you named.
    acts_on_items = true,
}

-- One stroke of the plunger: tg's `amount_per_transfer_from_this = 5`
-- (syringes.dm:11) through the documented dose bridge of
-- 1 u = 0.025 mol (docs/CHEMISTRY.md 4).
local STROKE = 5 * U

local syringe_target: action_rules.Selector = {
    any = {
        action_rules.fact("target.has_matter", true),
        action_rules.kind("player"),
    },
}

content.actions = {
    action_rules.primary(
        "draw",
        syringe_target,
        action_rules.fact("held.mode", 0)
    ),
    action_rules.primary(
        "inject",
        syringe_target,
        action_rules.fact("held.mode", 1)
    ),
    action_rules.attack("draw_body", action_rules.fact("held.mode", 0), "draw"),
    action_rules.attack("inject_body", action_rules.fact("held.mode", 1), "inject"),
}
content.actions[#content.actions + 1] = action_rules.self_use("set_syringe_mode")

if sim ~= nil then
    local script_definition =
        sim.define("behavior", "lunatic/tfs:" .. content.id, { prototype = content.id })

    -- Both questions come off the one reading every body of matter
    -- answers (docs/LUAU-API.md 7): how much is in it, and how much room
    -- is left. `headspace_l` is the shell minus what the condensed
    -- phases actually take up, so "full" is a VOLUME fact and never a
    -- count of moles -- capacity is geometry (D2). Word for word what
    -- every other vessel asks, so they are asked in one place
    -- (`lib/vessel.luau`); the syringe's GESTURE stays its own, because
    -- a stroke with a direction is not a pour.
    local function condensed_moles(obj: Handle, cached_read: MatterRead?): number?
        local read = if cached_read ~= nil then cached_read else sim.matter_read(obj)
        if read == nil then
            return nil
        end
        local sum = 0
        for _, phases in read.contents do
            sum += (phases.liquid or 0) + (phases.solid or 0)
        end
        return sum
    end

    -- The one transfer, pointed whichever way the dial says, and said
    -- with the word the far end deserves: `into_body` is true when what
    -- was pointed at is a crewman. Answers false with the refusal
    -- already spoken.
    local function stroke(
        self: Handle,
        user: Handle,
        other: Handle,
        mode: number,
        into_body: boolean,
        other_read: MatterRead?
    ): boolean
        if surgery_tools.active_held(user) ~= self then
            return false
        end
        if mode == DRAW then
            if (vessel.headspace_l(self) or 0) <= 1e-9 then
                sim.message.send({
                    recipient = user,
                    message = sim.msg("lunatic/tfs:items.syringe.the_syringe_is_full", {}),
                })
                return false
            end
            if (condensed_moles(other, other_read) or 0) < 1e-9 then
                sim.message.send({
                    recipient = user,
                    message = sim.msg("lunatic/tfs:items.syringe.there_is_nothing_there_to", {}),
                })
                return false
            end
            return sim.matter.transfer({
                from = other,
                to = self,
                amount = STROKE,
                phases = { "liquid", "solid" },
            }) == nil
        end
        assert(mode == INJECT, "the dial has two positions")
        if (condensed_moles(self) or 0) < 1e-9 then
            sim.message.send({
                recipient = user,
                message = sim.msg("lunatic/tfs:items.syringe.the_syringe_is_empty", {}),
            })
            return false
        end
        local other_headspace_l = if other_read ~= nil then other_read.headspace_l else vessel.headspace_l(other)
        if (other_headspace_l or 0) <= 1e-9 then
            sim.message.send({
                recipient = user,
                message = sim.msg("lunatic/tfs:items.syringe.there_is_no_room_in", {}),
            })
            return false
        end
        if into_body then
            -- An incompatible blood-type pair rides on `token` to
            -- `matter.transfer.done`.
            return sim.matter.transfer({
                from = self,
                to = other,
                amount = STROKE,
                phases = { "liquid", "solid" },
                channel = "circulation",
                reason = "inject",
                token = blood_identity.transfer_token(self, other, { "liquid", "solid" }),
            }) == nil
        else
            return sim.matter.transfer({
                from = self,
                to = other,
                amount = STROKE,
                overflow = "spill",
                reason = "pour",
            }) == nil
        end
    end

    -- Activating it in hand turns the dial round: tg's two mouse
    -- buttons as one keypress, the way cable_coil.luau flattens tg's
    -- radial layer menu.
    local function on_self_use(ev: InteractionUsePayload): boolean
        local self, user = ev.subject, ev.actor
        local dial = sim.mode.read(self)
        if dial == nil then
            return true
        end
        local next_index = (dial.index + 1) % dial.count
        sim.mode.set({ entity = self, mode = next_index })
        if next_index == DRAW then
            sim.message.send({
                recipient = user,
                message = sim.msg("lunatic/tfs:items.syringe.set_to_draw", {}),
            })
        else
            sim.message.send({
                recipient = user,
                message = sim.msg("lunatic/tfs:items.syringe.set_to_inject", {}),
            })
        end
        return true
    end

    local function on_item_use(
        ev: InteractionUsePayload
    ): boolean | { replaced: boolean }
        local self, user, clicked = ev.subject, ev.actor, ev.claim
        if clicked == nil or clicked.entity == nil then
            return { replaced = false } -- bare deck is not a syringe's business
        end
        if sim.body.read(clicked.entity) ~= nil then
            if tostring(clicked.entity) ~= tostring(user) then
                return { replaced = false } -- other patients use the delayed attack route
            end
            local clicked_read = sim.matter_read(clicked.entity)
            if clicked_read == nil then
                return { replaced = false }
            end
            local dial = sim.mode.read(self)
            if dial == nil then
                return true
            end
            local mode = dial.index
            if not stroke(self, user, clicked.entity, mode, true, clicked_read) then
                return true
            end
            if mode == DRAW then
                sim.message.send({
                    recipient = user,
                    message = sim.msg("lunatic/tfs:items.syringe.you_draw_a_sample_from", {}),
                })
            else
                sim.message.send({
                    recipient = user,
                    message = sim.msg("lunatic/tfs:items.syringe.you_inject_yourself", {}),
                })
            end
            return true
        end
        local clicked_read = sim.matter_read(clicked.entity)
        if clicked_read == nil then
            return { replaced = false } -- not something that holds anything
        end
        local dial = sim.mode.read(self)
        if dial == nil then
            return true
        end
        local mode = dial.index
        if not stroke(self, user, clicked.entity, mode, false, clicked_read) then
            return true
        end
        if mode == DRAW then
            sim.message.send({
                recipient = user,
                message = sim.msg("lunatic/tfs:items.syringe.you_fill_the_syringe", {}),
            })
        else
            sim.message.send({
                recipient = user,
                message = sim.msg("lunatic/tfs:items.syringe.you_empty_the_syringe_into", {}),
            })
        end
        return true
    end

    local function on_attack_swing(
        ev: AttackSwingPayload
    ): boolean | { replaced: boolean }
        local self, user, victim = ev.implement, ev.actor, ev.target
        if self == nil or victim == nil or sim.body.read(victim) == nil or sim.matter_read(victim) == nil then
            return { replaced = false } -- not a blood-bearing body; let the click mean something else
        end
        local dial = sim.mode.read(self)
        if dial == nil then
            return true
        end
        local mode = dial.index
        -- Yourself is immediate (`if(living_target != user)`, syringes.dm:77,122).
        if victim == user then
            if stroke(self, user, victim, mode, true, nil) then
                if mode == DRAW then
                    sim.message.send({
                        recipient = user,
                        message = sim.msg("lunatic/tfs:items.syringe.you_draw_a_sample_from", {}),
                    })
                else
                    sim.message.send({
                        recipient = user,
                        message = sim.msg("lunatic/tfs:items.syringe.you_inject_yourself", {}),
                    })
                end
            end
            return true
        end
        if mode == DRAW then
            if (vessel.headspace_l(self) or 0) <= 1e-9 then
                sim.message.send({
                    recipient = user,
                    message = sim.msg("lunatic/tfs:items.syringe.the_syringe_is_full", {}),
                })
                return true
            end
            sim.message.send({
                recipient = user,
                message = sim.msg("lunatic/tfs:items.syringe.you_start_taking_a_sample", {}),
            })
        else
            if (condensed_moles(self) or 0) < 1e-9 then
                sim.message.send({
                    recipient = user,
                    message = sim.msg("lunatic/tfs:items.syringe.the_syringe_is_empty", {}),
                })
                return true
            end
            sim.message.send({
                recipient = user,
                message = sim.msg("lunatic/tfs:items.syringe.you_line_the_needle_up", {}),
            })
        end
        sim.spawn_task(user, function(): ()
            -- tg's `CHEM_INTERACT_DELAY(3 SECONDS)` (syringes.dm:78).
            if sim.do_after(user, 3.0, { subject = victim }) ~= "ok" then
                sim.message.send({
                    recipient = user,
                    message = sim.msg("lunatic/tfs:items.syringe.the_needle_comes_away", {}),
                })
                return
            end
            if not self.alive or not user.alive or surgery_tools.active_held(user) ~= self then
                return
            end
            local victim_body = sim.body.read(victim)
            if victim_body == nil or sim.matter_read(victim) == nil then
                return
            end
            if not sim.entity.in_reach(user, victim, user) then
                sim.message.send({
                    recipient = user,
                    message = sim.msg("lunatic/tfs:items.syringe.they_are_out_of_reach", {}),
                })
                return
            end
            local current_dial = sim.mode.read(self)
            if current_dial == nil then
                return
            end
            local active_mode = current_dial.index
            if not stroke(self, user, victim, active_mode, true, nil) then
                return
            end
            if active_mode == DRAW then
                sim.message.send({
                    recipient = user,
                    message = sim.msg("lunatic/tfs:items.syringe.sampled", {
                        victim = victim.name or "",
                    }),
                })
            else
                sim.message.send({
                    recipient = user,
                    message = sim.msg("lunatic/tfs:items.syringe.injected", {
                        victim = victim.name or "",
                    }),
                })
            end
            if victim_body.animate == true then
                sim.message.send({
                    recipient = victim,
                    message = sim.msg("lunatic/tfs:items.syringe.you_feel_a_needle_go", {}),
                })
            end
        end)
        return true
    end

    script_definition:handle("interaction.use", { kind = "replace", route = "self" }, on_self_use)
    script_definition:handle("interaction.use", { kind = "replace", route = "use" }, on_item_use)
    script_definition:handle("attack.swing", { kind = "replace", route = "attack" }, on_attack_swing)

    -- The needle's answer: every incompatible body injection this barrel
    -- issued lands here with its target, moved moles, and blood-type token.
    script_definition:handle(
        "matter.transfer.done",
        { kind = "react", issued_by_me = true },
        function(ev: MatterTransferDonePayload)
            if ev.result ~= "done" or ev.token == nil then
                return
            end
            blood_identity.settle_transfusion(ev.to, ev.moved, ev.token)
        end
    )
end

return content
