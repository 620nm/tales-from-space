-- Hidden radiological emitter: a sabotage device disguised as an innocuous
-- maintenance relay. Activating it via self-use turns on a steady gamma source
-- (`sim.radiation.set_source`), records planter attribution both in the engine's
-- native `entity_placers` table and in a server-only `entity_field` inspectable
-- exclusively by authorized staff (`lunatic/tfs:inspect_emitter`), and stays
-- visually disguised until pried open and disabled with a `screwdriver` or
-- `wirecutters` (`exposed` state, `sim.radiation.clear_source`).
--
-- Note: the pack does not yet ship a traitor uplink; placement and testing rely
-- on map/sandbox spawns until an antagonist store exists (`docs/RADIATION.md`).
local action_rules = require("@lib/action_rules")
local physical_profiles = require("@lib/physical_profiles")

type StaffResult = boolean | { refused: string }

local IDLE_STATE = "idle"
local ACTIVE_STATE = "active"
local EXPOSED_STATE = "exposed"

local PLANTER_FIELD = "lunatic/tfs:emitter_planter"
local INSPECT_ACTION_ID = "lunatic/tfs:inspect_emitter"

-- Steady gamma output while active (W, `docs/RADIATION.md`):
--   * 1 m open air: ~9.71 mSv/s (~1.0 Sv ARS in ~1.7 min; ~0.049 Sv in 5 s).
--   * 2 m open air: ~2.41 mSv/s (~1.0 Sv ARS in ~7 min).
--   * 4 m open air: ~0.60 mSv/s (slowly pushes steady-state burden past 1.0 Sv
--     over a shift while audibly lighting up Geiger counters and alarms).
local EMITTER_GAMMA_WATTS = 40.0
local MAX_STR_BYTES = 128
local MAX_CUSTODY_DEPTH = 8

local AFFORDANCE_TOGGLE = "lunatic/tfs:ui.affordance.toggle_relay"
local AFFORDANCE_OPEN = "lunatic/tfs:ui.affordance.open_housing"

local MSG_ACTIVATED = "lunatic/tfs:items.hidden_emitter.activated"
local MSG_ALREADY_ACTIVE = "lunatic/tfs:items.hidden_emitter.already_active"
local MSG_ALREADY_DISABLED = "lunatic/tfs:items.hidden_emitter.already_disabled"
local MSG_DISABLED = "lunatic/tfs:items.hidden_emitter.disabled"
local MSG_EXAMINE_EXPOSED = "lunatic/tfs:items.hidden_emitter.examine_exposed"

local MSG_STAFF_NOT_EMITTER = "lunatic/tfs:staff.not_a_hidden_emitter"
local MSG_STAFF_PLANTED = "lunatic/tfs:staff.inspect_emitter.planted"
local MSG_STAFF_UNPLANTED = "lunatic/tfs:staff.inspect_emitter.unplanted"

local NOT_EXPOSED: action_rules.Selector = { ["not"] = action_rules.fact("target.state", EXPOSED_STATE) }

local content = {
    id = "hidden_emitter",
    category = "machine components",
    entity_class = "carried",
    visual_layer = "item",
    motion_response = physical_profiles.loose_item1kg,
    name_label = "lunatic/tfs:entity.hidden_emitter.name",
    name = "maintenance relay",
    sprite = "telemetry_relay",
    pickup_sound = "analyzer_pickup",
    drop_sound = "analyzer_drop",
    states = { IDLE_STATE, ACTIVE_STATE, EXPOSED_STATE },
    state = IDLE_STATE,
    state_sprites = {
        [IDLE_STATE] = "telemetry_relay",
        [ACTIVE_STATE] = "telemetry_relay",
        [EXPOSED_STATE] = "hidden_emitter_exposed",
    },
    interaction_labels = {
        self = {
            label = AFFORDANCE_TOGGLE,
            states = { [EXPOSED_STATE] = false },
        },
    },
    examine = {
        flavor = "A compact gray telemetry relay housing with recessed screws "
            .. "along the seam.",
    },
    actions = {
        action_rules.gesture_use("toggle_relay", "self", AFFORDANCE_TOGGLE, NOT_EXPOSED),
        {
            id = "open_housing",
            gesture = "primary",
            route = "receiver",
            uses_held = true,
            label = AFFORDANCE_OPEN,
            visible = NOT_EXPOSED,
            held = {
                any = {
                    action_rules.fact("held.proto", "screwdriver"),
                    action_rules.fact("held.proto", "wirecutters"),
                },
            },
        },
    },
}

if sim ~= nil then
    sim.define("entity_field", PLANTER_FIELD, {
        schema = {
            kind = "record",
            fields = {
                name = { kind = "str", max_bytes = MAX_STR_BYTES },
                account = { kind = "str", max_bytes = MAX_STR_BYTES },
                body = { kind = "str", max_bytes = 64 },
                tick = "int",
            },
        },
        replicate = "server",
    })

    sim.define("message", MSG_ACTIVATED, { placeholders = {} })
    sim.define("message", MSG_ALREADY_ACTIVE, { placeholders = {} })
    sim.define("message", MSG_ALREADY_DISABLED, { placeholders = {} })
    sim.define("message", MSG_DISABLED, { placeholders = {} })
    sim.define("message", MSG_EXAMINE_EXPOSED, { placeholders = {} })
    sim.define("message", MSG_STAFF_PLANTED, { placeholders = { "planter", "account", "state" } })
    sim.define("message", MSG_STAFF_UNPLANTED, { placeholders = { "state" } })

    local function clamp_text(raw: string, limit: number): string
        if #raw > limit then
            return string.sub(raw, 1, limit)
        end
        return raw
    end

    local function site_of(entity: Handle): TileAddress?
        local cur: Handle? = entity
        for _ = 1, MAX_CUSTODY_DEPTH do
            if cur == nil or not cur.alive then
                return nil
            end
            local at = cur.tile or cur.site
            if at ~= nil then
                return at
            end
            cur = sim.custody.holder(cur)
        end
        return nil
    end

    local function resolve_planter_identity(actor: Handle): (string, string, string)
        local mind = actor.mind
        local planter_name = "unknown"
        local account_key = ""
        if mind ~= nil then
            if mind.name ~= "" then
                planter_name = mind.name
            end
            local player = mind.player
            if player ~= nil and player.key ~= "" then
                account_key = player.key
            end
        end
        if planter_name == "unknown" then
            local body_name = actor.name
            if body_name ~= nil and body_name ~= "" then
                planter_name = body_name
            end
        end
        return clamp_text(planter_name, MAX_STR_BYTES),
            clamp_text(account_key, MAX_STR_BYTES),
            clamp_text(tostring(actor), 64)
    end

    local function on_self_use(ev: InteractionUsePayload): boolean
        local self, user = ev.subject, ev.actor
        local state = self.state
        if state == EXPOSED_STATE then
            sim.message.send({
                recipient = user,
                message = sim.msg(MSG_ALREADY_DISABLED, {}),
            })
            return true
        end
        if state == ACTIVE_STATE then
            sim.message.send({
                recipient = user,
                message = sim.msg(MSG_ALREADY_ACTIVE, {}),
            })
            return true
        end

        sim.appearance.set_state({ entity = self, state = ACTIVE_STATE })
        sim.radiation.set_source(self, { gamma = EMITTER_GAMMA_WATTS })

        local planter_name, account_key, body_label = resolve_planter_identity(user)
        sim.field.set({
            entity = self,
            key = PLANTER_FIELD,
            value = {
                name = planter_name,
                account = account_key,
                body = body_label,
                tick = sim.tick(),
            },
        })

        sim.sound.play({ sound = "click", at = user.tile or ev.at })
        sim.message.send({
            recipient = user,
            message = sim.msg(MSG_ACTIVATED, {}),
        })
        return true
    end

    local function on_interact(ev: InteractionUsePayload): boolean | { replaced: boolean }
        local held = ev.implement
        if held == nil or not held.alive then
            return { replaced = false }
        end
        local tool_id = held.base or held.prototype
        if tool_id ~= "screwdriver" and tool_id ~= "wirecutters" then
            return { replaced = false }
        end

        local self, user = ev.subject, ev.actor
        if self.state == EXPOSED_STATE then
            sim.message.send({
                recipient = user,
                message = sim.msg(MSG_ALREADY_DISABLED, {}),
            })
            return true
        end

        sim.appearance.set_state({ entity = self, state = EXPOSED_STATE })
        sim.radiation.clear_source(self)
        local sound_name = if tool_id == "wirecutters" then "wirecutter" else "screwdriver_use"
        sim.sound.play({ sound = sound_name, at = site_of(self) or ev.at })
        sim.message.send({
            recipient = user,
            message = sim.msg(MSG_DISABLED, {}),
        })
        return true
    end

    local function on_examine(ev: ExamineLinesPayload): { lines: { ExamineLineRow } }
        local lines = table.clone(ev.lines)
        local self = ev.subject
        if self == nil or not self.alive or self.state ~= EXPOSED_STATE then
            return { lines = lines }
        end
        lines[#lines + 1] = {
            key = "hidden_emitter_exposed",
            message = sim.msg(MSG_EXAMINE_EXPOSED, {}),
        }
        return { lines = lines }
    end

    local function resolve_inspect_recipient(ev: StaffActionPayload): Handle?
        local operator = ev.operator
        if operator ~= nil then
            local body = operator.body
            if body ~= nil and body.alive then
                return body
            end
        end
        local raw_args = ev.args
        if type(raw_args) == "table" then
            local ref: EntityRef? = raw_args.recipient
            if ref ~= nil then
                local candidate = sim.resolve(ref)
                if candidate ~= nil and candidate.alive then
                    return candidate
                end
            end
        end
        return nil
    end

    local function on_inspect_emitter(ev: StaffActionPayload): StaffResult
        local emitter = ev.target
        if emitter == nil or not emitter.alive or (emitter.base or emitter.prototype) ~= content.id then
            return { refused = MSG_STAFF_NOT_EMITTER }
        end
        local recipient = resolve_inspect_recipient(ev)
        if recipient ~= nil then
            local state_word = emitter.state or IDLE_STATE
            local raw = sim.field.get(emitter, PLANTER_FIELD)
            if type(raw) == "table" then
                local record = raw :: { [string]: unknown }
                local planter = if type(record.name) == "string" and record.name ~= ""
                    then record.name
                    else "unknown"
                local account = if type(record.account) == "string" and record.account ~= ""
                    then record.account
                    else "none"
                sim.message.send({
                    recipient = recipient,
                    message = sim.msg(MSG_STAFF_PLANTED, {
                        planter = planter,
                        account = account,
                        state = state_word,
                    }),
                })
            else
                sim.message.send({
                    recipient = recipient,
                    message = sim.msg(MSG_STAFF_UNPLANTED, {
                        state = state_word,
                    }),
                })
            end
        end
        return true
    end

    local behavior = sim.define("behavior", "lunatic/tfs:" .. content.id, { prototype = content.id })
    behavior:handle("interaction.use", { kind = "replace", route = "self" }, on_self_use)
    behavior:handle("interaction.use", { kind = "replace", route = "interact" }, on_interact)
    behavior:handle("examine.lines", { kind = "transform" }, on_examine)

    local inspect_action = sim.define("staff_action", INSPECT_ACTION_ID, {
        requires = "tfs_staff.weather",
        label_key = "lunatic/tfs:staff.inspect_emitter",
        description_key = "lunatic/tfs:staff.inspect_emitter_help",
        group = "radiation",
        confirm = false,
        target = "entity",
        args = {
            recipient = { type = "entity", optional = true },
        },
    })
    inspect_action:handle("staff.action", { kind = "replace" }, on_inspect_emitter)
end

return content
