-- What the two devils share: a one-picture body plan with a rig point in each
-- fist, and the handlers that play its swipe and its death, which removes the body. The picture
-- names follow `assets/sprites/95-originals.ron`.
local devil = {}

export type DevilSpec = {
    -- The body plan's id.
    id: string,
    name: string,
    -- The sprite base: `<sprite>`, `<sprite>_attack` and `<sprite>_death`, the
    -- last baked for the turn the client gives a lying body.
    sprite: string,
    height_m: number,
    mass_kg: number,
    max_health: number,
}

local ATTACK = "attack"
local DEAD = "dead"

-- The length of the death pictures, whose last frame is the burst that ends
-- the devil (`assets/originals/art/mobs/`, tags `death-*`: 0.8 s).
local DEATH_SECONDS = 0.8
-- Entity-scoped; declared in `content/main.luau`.
devil.DEATH_TIMER = "lunatic/tfs:devil_death"

-- One plan. `hand_l` and `hand_r` are painted in the fists of the base and
-- attack pictures, so a held item follows them; the death pictures have
-- neither and draw nothing held (docs/art-reference/hand-points.md).
function devil.plan(spec: DevilSpec)
    return {
        id = spec.id,
        name = spec.name,
        sprite = spec.sprite,
        sprite_dead = spec.sprite .. "_death",
        appearance = { attack = spec.sprite .. "_attack" },
        stride_clears = { ATTACK },
        lens = "organic",
        entity_class = "outfitted",
        visual_layer = "standing_mob",
        lying_visual_layer = "lying_mob",
        crossing = "walk",
        occupancy = { "mob" },
        height_m = spec.height_m,
        motion_response = {
            mass = spec.mass_kg,
            restitution = 0.1,
            friction = 0.8,
            half_extent = 0.25,
            public_contacts = true,
        },
        max_health = spec.max_health,
        -- A mob with no crit dies at 0
        -- (tgstation/code/modules/mob/living/basic/basic_defense.dm:160-161).
        thresholds = { { id = DEAD, property = "health", at_most = 0 } },
        capacities = {
            awake = { role = "consciousness", formula = { "const", 1 } },
        },
        graspers = { "left_grasper", "right_grasper" },
        seats = {
            left_grasper = { layout = "single", wields = true, shows = true },
            right_grasper = { layout = "single", wields = true, shows = true },
        },
        rig = {
            points = {
                hand_l = { hand = "left_grasper", plug = "grip" },
                hand_r = { hand = "right_grasper", plug = "grip" },
            },
        },
    }
end

local function on_attack_swing(ev: AttackSwingPayload): boolean
    return sim.appearance.set_state({ entity = ev.actor, state = ATTACK }) == nil
end

local function drop_held(body: Handle): ()
    local at = body.tile
    if at == nil then
        return
    end
    -- At most the two hands: a devil wears nothing. `ipairs`, because the
    -- answer also carries `active_hand`, which is a number and not a row.
    for _, row in ipairs(sim.inventory(body, { nested = false })) do
        if row.location.kind == "hand" then
            sim.entity.transfer({ entity = row.item, to = at, reason = "drop" })
        end
    end
end

local function on_threshold_done(ev: BodyThresholdDonePayload): ()
    local body = ev.body
    local snapshot = sim.body.read(body)
    if snapshot == nil then
        return
    end
    local dead = table.find(snapshot.thresholds, DEAD) ~= nil
    if dead and ev.edge == DEAD then
        drop_held(body)
        sim.timer.schedule({ id = devil.DEATH_TIMER, scope = body, delay_seconds = DEATH_SECONDS })
    end
    sim.body.set_facts({
        entity = body,
        facts = {
            animate = not dead,
            controllable = not dead,
            grasping = not dead,
            label = if dead then "Dead" else "",
        },
    })
end

-- The death picture has ended: the body goes with it, and its player is left
-- without one. A devil healed meanwhile stays.
function devil.on_timer_fire(ev: TimerFirePayload): ()
    local body = ev.scope_entity
    if body == nil then
        return
    end
    local snapshot = sim.body.read(body)
    if snapshot == nil or table.find(snapshot.thresholds, DEAD) == nil then
        return
    end
    if body.mind ~= nil then
        sim.control.unseat({ body = body })
    end
    sim.entity.despawn({ entity = body, contents = "release" })
end

-- Bind the handlers to a plan and to the mob derived from it: a mob answers
-- by its own id.
function devil.install(prototypes: { string }): ()
    for _, prototype in prototypes do
        local behavior = sim.define("behavior", "lunatic/tfs:" .. prototype, { prototype = prototype })
        behavior:handle("attack.swing", { kind = "replace", route = "attack" }, on_attack_swing)
        behavior:handle("body.threshold.done", { kind = "react", route = "threshold" }, on_threshold_done)
    end
end

return devil
