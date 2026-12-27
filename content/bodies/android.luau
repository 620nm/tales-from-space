-- The humanoid android shell body plan
-- (tgstation/code/modules/mob/living/carbon/human/species_types/android.dm:1-103,
-- code/modules/surgery/bodyparts/robot_bodyparts.dm,
-- code/modules/surgery/bodyparts/species_parts/android_parts.dm).
--
-- Not playable directly (`playable = false`); spawned as a synthetic shell
-- with no blood, no breathing, toxin immunity, and robotic limbs/brain.
local content = {
    id = "android",
    lens = "sensor",
    entity_class = "outfitted",
    visual_layer = "standing_mob",
    lying_visual_layer = "lying_mob",
    name = "android",
    sprite = "android",
    playable = false,
    crossing = "walk",
    occupancy = { "mob" },
    height_m = 2.0,
    state_heights = { standing = 2.0, lying = 0.5 },
    containment_size = 2,
    motion_response = {
        mass = 80.0,
        restitution = 0.1,
        friction = 0.8,
        half_extent = 0.25,
        public_contacts = true,
    },
    max_health = 100, -- MAX_LIVING_HEALTH, code/__DEFINES/mobs.dm:236
    tags = { "lunatic/tfs:silicon", "lunatic/tfs:android_shell" },

    thresholds = {
        { id = "crit", property = "health", at_most = 0 },
        { id = "dead", property = "health", at_most = -1 },
        { id = "undone", port = "viability", at_most = 0 },
        { id = "unconscious", capacity = "consciousness", at_most = 0.29 },
        { id = "deaf", capacity = "hearing", at_most = 0 },
        { id = "mute", capacity = "speech", at_most = 0 },
        { id = "no_grip", capacity = "manipulation", at_most = 0 },
    },
    incapacitated_while = { "crit" },
    pace = { base_ms = 200, lying_add_ms = 400, incapacitated_add_ms = 200 },
    status_displays = { "medhud" },
    graspers = { "left_grasper", "right_grasper" },
    seats = {
        left_grasper = { layout = "single", wields = true, shows = true },
        right_grasper = { layout = "single", wields = true, shows = true },
        brain = { layout = "single", mind_seat = true },
    },
    default_zone = "chest",
    doll_sprite = "target_doll",
    postures = {
        knockdown = { floors = true, stops_remote = true, max_seconds = 60 },
        stun = { floors = false, incapacitates = true, max_seconds = 60 },
    },
    -- TRAIT_NOBREATH and TRAIT_TOXIMMUNE (android.dm:9,23); TRAIT_NOFIRE,
    -- TRAIT_RESISTHEAT, and TRAIT_RESISTCOLD (android.dm:12,19-20) handle
    -- environmental resistance separately from direct burn damage (`burn = 1`).
    -- Parts carry pool_mod = 0.8 from robot_bodyparts.dm, so keep body coeff at 1.
    pool_coeff = { brute = 1, burn = 1, oxy = 0, tox = 0 },

    parts = {
        {
            id = "head",
            label = "head",
            doll = { 0.34375, 0.06250, 0.28125, 0.25000 },
            doll_sprite = "target_head",
            target_slot = 8,
            default = "android_head",
            hit_weight = 1,
            vital = true,
        },
        {
            id = "chest",
            label = "chest",
            doll = { 0.34375, 0.31250, 0.28125, 0.28125 },
            doll_sprite = "target_chest",
            target_slot = 5,
            default = "android_chest",
            hit_weight = 1,
            vital = true,
        },
        {
            id = "pelvis",
            label = "pelvis",
            doll = { 0.34375, 0.59375, 0.28125, 0.12500 },
            doll_sprite = "target_pelvis",
            target_slot = 2,
            default = "android_pelvis",
            hit_weight = 4,
        },
        {
            id = "l_arm",
            label = "left arm",
            doll = { 0.62500, 0.31250, 0.12500, 0.40625 },
            doll_sprite = "target_l_arm",
            target_slot = 6,
            default = "android_l_arm",
            hit_weight = 4,
            grasper = "left_grasper",
            held_behind = { "north", "east" },
        },
        {
            id = "r_arm",
            label = "right arm",
            doll = { 0.21875, 0.31250, 0.12500, 0.40625 },
            doll_sprite = "target_r_arm",
            target_slot = 4,
            default = "android_r_arm",
            hit_weight = 4,
            grasper = "right_grasper",
            held_behind = { "north", "west" },
        },
        {
            id = "l_leg",
            label = "left leg",
            doll = { 0.50000, 0.71875, 0.18750, 0.28125 },
            doll_sprite = "target_l_leg",
            target_slot = 3,
            default = "android_l_leg",
            hit_weight = 4,
        },
        {
            id = "r_leg",
            label = "right leg",
            doll = { 0.28125, 0.71875, 0.18750, 0.28125 },
            doll_sprite = "target_r_leg",
            target_slot = 1,
            default = "android_r_leg",
            hit_weight = 4,
        },
    },

    -- tgstation retains robotic tongue/eyes/ears alongside the cybernetic brain
    -- (android.dm:30-38); only the cybernetic brain socket is modeled here.
    sockets = {
        brain = { zone = "head", tags = { "brain" }, requires = { "bone_sawed" } },
    },
    organs = {
        brain = "organ_cybernetic_brain",
    },
    part_flags = {
        "skin_cut",
        "skin_open",
        "vessels_unclamped",
        "vessels_clamped",
        "organs_cut",
        "bone_drilled",
        "bone_sawed",
    },

    -- Every capacity evaluates to 1.0 on a healthy android; blood and
    -- breathing are omitted (`TRAIT_NOBLOOD`, `TRAIT_NOBREATH`).
    capacities = {
        brain = { lethal = true, formula = { "tag", "brain", absent = 1 } },
        -- Latches death when `deceased` is set, keeping `undone` raised until
        -- `reboot_brain` clears it.
        life_latch = {
            formula = { "step", "deceased", 0.5, below = 1 },
        },
        pulse = {
            lethal = true,
            formula = { "cap", "life_latch" },
        },
        consciousness = {
            role = "consciousness",
            formula = {
                "product",
                { "cap", "brain" },
                { "step", "health", -0.3, below = 0 },
            },
        },
        moving = {
            role = "moving",
            min_capable = 0.15,
            formula = {
                "product",
                { "tag", "leg", absent = 1 },
                { "cap", "consciousness", max = 1 },
                { "step", { "cap", "consciousness" }, 0.295, below = 0 },
            },
        },
        manipulation = {
            role = "manipulation",
            formula = {
                "product",
                { "tag", "arm", absent = 1 },
                { "cap", "consciousness" },
                { "step", { "cap", "consciousness" }, 0.295, below = 0 },
            },
        },
        sight = {
            role = "sight",
            formula = {
                "product",
                { "cap", "consciousness" },
                { "step", { "cap", "consciousness" }, 0.295, below = 0 },
            },
        },
        hearing = {
            role = "hearing",
            formula = {
                "product",
                { "cap", "consciousness" },
                { "step", { "cap", "consciousness" }, 0.295, below = 0 },
            },
        },
        speech = {
            role = "speech",
            formula = {
                "product",
                { "cap", "consciousness" },
                { "step", { "cap", "consciousness" }, 0.295, below = 0 },
            },
        },
    },

    examine = {
        lying = "It is lying on the deck.",
        missing = {
            head = "Its head is gone.",
            pelvis = "Its pelvis is missing.",
            l_arm = "Its left arm is missing.",
            r_arm = "Its right arm is missing.",
            l_leg = "Its left leg is missing.",
            r_leg = "Its right leg is missing.",
        },
    },

    looks = {
        parts = {
            chest = { cells = "android_chest" },
            head = { cells = "android_head" },
            l_arm = { cells = "android_l_arm" },
            r_arm = { cells = "android_r_arm" },
            l_leg = { cells = "android_l_leg" },
            r_leg = { cells = "android_r_leg" },
        },
        stack = {
            { kind = "part", slot = "chest" },
            { kind = "part", slot = "head" },
            { kind = "part", slot = "l_arm" },
            { kind = "part", slot = "r_arm" },
            { kind = "part", slot = "l_leg" },
            { kind = "part", slot = "r_leg" },
        },
    },
}

local STOP: { [string]: boolean } = { dead = true, undone = true }
table.freeze(STOP)
local HOLD: { [string]: boolean } = { crit = true }
table.freeze(HOLD)

if sim ~= nil then
    local actor_access = require("@lib/access/actor_access")
    local android_app = require("@lib/remote/android_app")
    local android_shell = require("@lib/remote/android_shell")
    local piloting = require("@lib/remote/piloting")
    local body_drag = require("@lib/body_drag")
    local climbing = require("@lib/climbing")
    local seats = require("@lib/seats")
    local connected_clients = require("@lib/connected_clients")
    local fall = require("@lib/fall")
    local map_boot = require("@lib/map_boot")
    local strip = require("@lib/strip")
    local surgery = require("@lib/medical/surgery")
    local wading = require("@lib/wading")

    connected_clients.register()
    android_shell.register_fields()
    android_app.register()

    local function can_pull(actor: Handle): boolean
        if actor.alive ~= true then
            return false
        end
        local snapshot = sim.body.read(actor)
        if snapshot == nil then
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
        map_boot.on_cross_done(ev)
        if seats.holding(ev.mover) == nil then
            climbing.on_cross_done(ev)
        end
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
            message = sim.msg("lunatic/tfs:bodies.android.poke", {
                target = ev.target.name or "",
            }),
        })
        sim.ledger.record({
            kind = "lunatic/tfs:poked",
            fields = { target = ev.target },
        })
        return true
    end

    local function on_body_spawn_done(ev: BodySpawnDonePayload): ()
        android_shell.register(ev.body)
    end

    local function on_entity_init_done(ev: EntityInitializeDonePayload): ()
        if ev.result == "done" then
            android_shell.register(ev.entity)
        end
    end

    local function on_mob_life(ev: MobLifePayload): ()
        if ev.entity.pulling ~= nil and not can_pull(ev.entity) then
            sim.pull.release({ puller = ev.entity })
        end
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
        if (ev.edge == "dead" and dead) or (ev.edge == "undone" and undone) then
            if (snapshot.properties.deceased or 0) < 0.5 then
                sim.body.set_property({ entity = body, property = "deceased", value = 1 })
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
        if (stop or hold or unconscious) and body.pulling ~= nil then
            sim.pull.release({ puller = body })
        end
        local recover_edge = ev.edge == "crit_clear"
            or ev.edge == "dead_clear"
            or ev.edge == "undone_clear"
        if ev.edge == "dead" or ev.edge == "undone" then
            sim.message.send({
                recipient = body,
                message = sim.msg("lunatic/tfs:bodies.android.you_have_died", {}),
            })
        elseif ev.edge == "crit" then
            sim.message.send({
                recipient = body,
                message = sim.msg("lunatic/tfs:bodies.android.you_black_out", {}),
            })
        elseif recover_edge and not stop and not hold and not unconscious then
            sim.message.send({
                recipient = body,
                message = sim.msg("lunatic/tfs:bodies.android.you_come_to", {}),
            })
        end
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

    local function install_behavior(def: Definition): ()
        def:handle("move.cross", { kind = "contribute" }, on_move_cross)
        def:handle("move.cross", { kind = "veto" }, climbing.on_cross_veto)
        def:handle("move.cross", { kind = "veto" }, seats.on_cross_veto)
        def:handle("entity.location.changed", { kind = "react" }, seats.on_moved)
        def:handle("move.ledge_bump", { kind = "react", route = "bump" }, climbing.on_ledge_bump)
        def:handle("move.cross.done", { kind = "react" }, on_move_cross_done)
        def:handle("motion.land.done", { kind = "react", route = "land" }, map_boot.on_land_done)
        def:handle("interaction.drag", { kind = "replace", route = "drag" }, body_drag.on_drag)
        def:handle("interaction.act", { kind = "replace", route = "act" }, on_interaction_act)
        def:handle("interaction.use", {
            kind = "replace",
            route = "interact",
            hidden = "self-surgery click on robotic shell",
        }, on_interaction_use)
        def:handle("entity.transfer.done", { kind = "react", issued_by_me = true }, on_transfer_done)
        def:handle("attack.swing", { kind = "replace", route = "attack" }, on_attack_swing)
        def:handle("climb.done", { kind = "react" }, climbing.on_done)
        def:handle("access.derive", { kind = "transform" }, actor_access.derive)
        def:handle("body.spawn.done", { kind = "react", route = "lifecycle" }, on_body_spawn_done)
        def:handle("entity.initialize.done", { kind = "react" }, on_entity_init_done)
        def:handle("mob.life", { kind = "react", route = "lifecycle" }, on_mob_life)
        def:handle("body.threshold.done", { kind = "react", route = "threshold" }, on_threshold_done)
    end

    install_behavior(sim.define("behavior", "lunatic/tfs:android", { prototype = "android" }))
    install_behavior(
        sim.define("behavior", "lunatic/tfs:android_shell_body", { prototype = "android_shell" })
    )
end

return content
