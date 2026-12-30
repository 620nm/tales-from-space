-- Radiological grenade: a five-second primed canister that delivers an acute
-- prompt gamma + fast-neutron burst on detonation (`sim.radiation.pulse`),
-- calibrated for severe acute ARS unshielded nearby while steel and lead walls
-- attenuate it sharply (`docs/RADIATION.md`).
--
-- Mirrors `content/items/weapons/frag_grenade.luau` for flight (`throw_speed 3`,
-- `throw_range 7`), handling sounds (`grenade_pickup`, `grenade_drop`,
-- `grenade_arm`), fixed five-second fuse, and single-arm semantics.
local action_rules = require("@lib/action_rules")
local physical_profiles = require("@lib/physical_profiles")

local FUSE_SECONDS = 5
local ARMED_FIELD = "lunatic/tfs:rad_grenade_armed"

local MSG_ALREADY_PRIMED = "lunatic/tfs:items.rad_grenade.already_primed"
local MSG_PRIMED = "lunatic/tfs:items.rad_grenade.you_prime_the_rad_grenade"

-- Instantaneous prompt burst energies (J, evaluated via `1/(4*pi*r^2) * mu_en * w_R`):
--   * 1 m open air: ~5.82 Sv gamma + ~0.66 Sv neutron = ~6.49 Sv (severe ARS).
--   * 2 m open air: ~1.44 Sv gamma + ~0.165 Sv neutron = ~1.61 Sv (acute ARS).
--   * 2 m behind steel `wall` (157 kg/m2): ~0.56 Sv gamma + ~0.118 Sv neutron = ~0.68 Sv.
--   * 2 m behind `lead_wall` (567 kg/m2 Pb): ~0.025 Sv gamma + ~0.092 Sv neutron = ~0.12 Sv.
local PULSE_GAMMA_J = 24000.0
local PULSE_NEUTRON_J = 35.0

local content = {
    id = "rad_grenade",
    entity_class = "carried",
    visual_layer = "item",
    motion_response = physical_profiles.loose_item1kg,
    interaction_labels = {
        self = { label = "lunatic/tfs:ui.affordance.arm_grenade" },
    },
    name_label = "lunatic/tfs:entity.rad_grenade.name",
    name = "radiological grenade",
    sprite = "rad_grenade",
    states = { "idle", "armed" },
    state = "idle",
    state_sprites = { idle = "rad_grenade", armed = "rad_grenade_active" },
    throw_speed = 3,
    throw_range = 7,
    pickup_sound = "grenade_pickup",
    drop_sound = "grenade_drop",
    category = "weapons",
    examine = {
        flavor = "A shielded canister etched with a trefoil warning and a five-second "
            .. "pull ring. Detonating it floods the room with an acute burst of gamma "
            .. "rays and fast neutrons.",
    },
}

content.actions = { action_rules.self_use("arm_grenade") }

if sim ~= nil then
    sim.define("entity_field", ARMED_FIELD, { schema = "bool", replicate = "server" })
    sim.define("message", MSG_ALREADY_PRIMED, { placeholders = {} })
    sim.define("message", MSG_PRIMED, { placeholders = {} })

    local script_definition =
        sim.define("behavior", "lunatic/tfs:" .. content.id, { prototype = content.id })

    -- Resolve the grenade's live tile at detonation: its own tile when dropped
    -- or thrown, or its armer's tile while still held in hand or carried.
    local function live_tile(self: Handle, user: Handle): TileAddress?
        return self.tile or user.tile
    end

    local function detonate(self: Handle, user: Handle): ()
        local at = live_tile(self, user)
        if at == nil then
            sim.entity.despawn({ entity = self })
            return
        end
        sim.entity.despawn({ entity = self })
        sim.radiation.pulse(at, {
            gamma = PULSE_GAMMA_J,
            neutron = PULSE_NEUTRON_J,
        }, { cause = "rad_grenade" })
        sim.sound.play({ sound = "explosion", at = at })
    end

    local function on_self_use(ev: InteractionUsePayload): boolean
        local self, user = ev.subject, ev.actor
        if sim.field.get(self, ARMED_FIELD) == true then
            sim.message.send({
                recipient = user,
                message = sim.msg(MSG_ALREADY_PRIMED, {}),
            })
            return true
        end
        sim.field.set({ entity = self, key = ARMED_FIELD, value = true })
        sim.appearance.set_state({ entity = self, state = "armed" })
        sim.sound.play({ sound = "grenade_arm", at = user.tile or ev.at })
        sim.message.send({
            recipient = user,
            message = sim.msg(MSG_PRIMED, {}),
        })
        sim.spawn_task(self, function()
            sim.sleep(FUSE_SECONDS)
            detonate(self, user)
        end)
        return true
    end

    script_definition:handle("interaction.use", { kind = "replace", route = "self" }, on_self_use)
end

return content
