-- Human acute radiation syndrome (ARS): body `dose` plan parameters, the four
-- burden thresholds (1 / 2 / 4 / 8 Sv), threshold edge reactions, and periodic
-- life-pass symptoms (`docs/RADIATION.md`).
--
-- Driven by repaired radiation burden (`dose_burden_sv`), never by elapsed time
-- since first exposure (diverging from tgstation `irradiated.dm` /
-- `code/__DEFINES/radiation.dm`). Players are informed through keyed symptom
-- messages, never raw Sv numbers. Genetics/mutations are intentionally out of
-- scope (`docs/RADIATION.md` §Extending with mutations).
local knockdown = require("@lib/knockdown")

local radiation_sickness = {}

export type DoseResistanceRule = {
    read factor: number,
}

export type DosePlan = {
    mass_kg: number,
    repair_half_life_s: number,
    repair_capacity_role: string,
    resistance: {
        read kinds: { [string]: DoseResistanceRule },
    },
}

-- Starting ARS burden thresholds (Sv), loosely following clinical acute whole-
-- body stages (1 Sv prodromal nausea, 2 Sv weakness/collapse, 4 Sv severe ARS
-- near human LD50 without care, 8 Sv lethal organ/blood failure). Departures
-- from real human timing and repair live in `docs/RADIATION.md`.
local NAUSEA_SV = 1.0
local COLLAPSE_SV = 2.0
local SEVERE_SV = 4.0
local LETHAL_SV = 8.0

radiation_sickness.NAUSEA_SV = NAUSEA_SV
radiation_sickness.COLLAPSE_SV = COLLAPSE_SV
radiation_sickness.SEVERE_SV = SEVERE_SV
radiation_sickness.LETHAL_SV = LETHAL_SV

-- ICRP Reference Man soft-tissue mass (70 kg, ICRP 23/89). `repair_half_life_s`
-- is 1200 s (20 min) — compressed from multi-day biological recovery so the
-- same total dose over 1 min (~98% retained) vs 60 min (~42% retained, 3
-- half-lives) produces clearly different outcomes within a shift.
-- Dead outer epidermis (stratum corneum, ~70 um) stops external ~5 MeV alpha
-- (~40 um range in tissue) even in vacuum (ICRP 103/116); internal inhaled or
-- ingested alpha and skin-film alpha bypass `dose.resistance` at full w_R = 20.
local EXTERNAL_ALPHA_SKIN_STOP: DoseResistanceRule = { factor = 0.0 }
table.freeze(EXTERNAL_ALPHA_SKIN_STOP)
local DOSE_RESISTANCE_KINDS: { [string]: DoseResistanceRule } = {
    alpha = EXTERNAL_ALPHA_SKIN_STOP,
}
table.freeze(DOSE_RESISTANCE_KINDS)
local DOSE_RESISTANCE = {
    kinds = DOSE_RESISTANCE_KINDS,
}
table.freeze(DOSE_RESISTANCE)

local DOSE_PLAN: DosePlan = {
    mass_kg = 70.0,
    repair_half_life_s = 1200.0,
    repair_capacity_role = "metabolism",
    resistance = DOSE_RESISTANCE,
}
table.freeze(DOSE_PLAN)
radiation_sickness.PLAN = DOSE_PLAN

-- Immediate onset effects on rising threshold crossings.
local NAUSEA_ONSET_TOX = 5.0
local NAUSEA_TOX_CAP = 35.0
local COLLAPSE_ONSET_TOX = 15.0
local COLLAPSE_TOX_CAP = 90.0
local COLLAPSE_HOLD_S = 6.0
local SEVERE_ONSET_BURN = 25.0
local SEVERE_ONSET_TOX = 25.0
local SEVERE_HOLD_S = 6.0
local LETHAL_ONSET_BURN = 40.0
local LETHAL_ONSET_TOX = 60.0
local LETHAL_ONSET_OXY = 40.0
local LETHAL_BLOOD_SHOCK_MOL = 6.0
local LETHAL_HOLD_S = 15.0

-- Ongoing `mob.life` harm rates while burden remains above each line.
-- Stages 1 and 2 cap toxin wear so mild/moderate sickness hurts without
-- guaranteeing death; stages 3 and 4 are uncapped and drain circulating blood.
local NAUSEA_TOX_PER_S = 0.08
local COLLAPSE_TOX_PER_S = 0.15
local SEVERE_BURN_PER_S = 0.45
local SEVERE_TOX_PER_S = 0.55
local SEVERE_BLOOD_DRAIN_MOL_PER_S = 0.025
local LETHAL_BURN_PER_S = 1.5
local LETHAL_TOX_PER_S = 2.5
local LETHAL_OXY_PER_S = 2.0
local LETHAL_BLOOD_DRAIN_MOL_PER_S = 0.25

-- Deterministic symptom pacing intervals (seconds) while burden >= 1 Sv.
local VOMIT_PERIOD_S = 20.0
local WEAKNESS_PERIOD_S = 24.0
local WEAKNESS_HOLD_S = 4.0
local BURN_FLARE_PERIOD_S = 28.0
local ROOM_MESSAGE_RADIUS = 7

local BLOOD_SUBSTANCE = "blood"
local LIQUID_PHASES: { "gas" | "liquid" | "solid" | "suspended" } = { "liquid" }
table.freeze(LIQUID_PHASES)

local ELAPSED_FIELD = "lunatic/tfs:rad_elapsed_s"

local MSG_NAUSEA = "lunatic/tfs:lib.radiation_sickness.nausea"
local MSG_VOMIT = "lunatic/tfs:lib.radiation_sickness.vomit"
local MSG_COLLAPSE = "lunatic/tfs:lib.radiation_sickness.collapse"
local MSG_WEAKNESS = "lunatic/tfs:lib.radiation_sickness.weakness"
local MSG_HAIR_LOSS = "lunatic/tfs:lib.radiation_sickness.hair_loss"
local MSG_SKIN_BURNS = "lunatic/tfs:lib.radiation_sickness.skin_burns"
local MSG_BURN_FLARE = "lunatic/tfs:lib.radiation_sickness.burn_flare"
local MSG_LETHAL = "lunatic/tfs:lib.radiation_sickness.lethal"
local MSG_RECOVER = "lunatic/tfs:lib.radiation_sickness.recover"

local RADIATION_EDGES: { [string]: boolean } = {
    rad_nausea = true,
    rad_collapse = true,
    rad_severe = true,
    rad_lethal = true,
    rad_nausea_clear = true,
    rad_collapse_clear = true,
    rad_severe_clear = true,
    rad_lethal_clear = true,
}
table.freeze(RADIATION_EDGES)

local registered = false

local function capped_gain(current: number, want: number, cap: number): number
    local room = cap - current
    if room <= 0 then
        return 0
    end
    return if want < room then want else room
end

local function send_symptom(body: Handle, key: string): ()
    sim.message.send({
        recipient = body,
        message = sim.msg(key, {}),
    })
end

local function broadcast_vomit(body: Handle): ()
    local tile = body.tile
    local name = body.name or body.prototype or "?"
    local message = sim.msg(MSG_VOMIT, { name = name })
    if tile ~= nil then
        sim.message.broadcast({
            at = tile,
            radius = ROOM_MESSAGE_RADIUS,
            message = message,
        })
    else
        sim.message.send({
            recipient = body,
            message = message,
        })
    end
end

local function drain_blood(body: Handle, fluid: number?, want_mol: number): ()
    if fluid == nil or fluid <= 0 or want_mol <= 0 then
        return
    end
    local amount = if fluid < want_mol then fluid else want_mol
    if amount > 0 then
        sim.matter.extract({
            owner = body,
            amount = amount,
            phases = LIQUID_PHASES,
            substance = BLOOD_SUBSTANCE,
        })
    end
end

-- Clear head and facial hair through the live looks API (`sim.appearance.set`)
-- when the body has non-bald hair channels.
local function shed_hair(body: Handle): ()
    local look = sim.appearance.read(body)
    if look == nil then
        return
    end
    local channels: { [string]: string | { string } } = {}
    local changed = false
    local hair = look.hair
    if type(hair) == "string" and hair ~= "bald" then
        channels.hair = "bald"
        changed = true
    end
    local facial = look.facial_hair
    if type(facial) == "string" and facial ~= "shaved" then
        channels.facial_hair = "shaved"
        changed = true
    end
    if not changed then
        return
    end
    local refused = sim.appearance.set({
        target = body,
        channels = channels,
    })
    if refused == nil then
        send_symptom(body, MSG_HAIR_LOSS)
    end
end

local function clear_elapsed(body: Handle): ()
    if sim.field.get(body, ELAPSED_FIELD) ~= nil then
        sim.field.clear({ entity = body, key = ELAPSED_FIELD })
    end
end

function radiation_sickness.is_radiation_edge(edge: string): boolean
    return RADIATION_EDGES[edge] == true
end

function radiation_sickness.register(): ()
    if registered then
        return
    end
    registered = true

    sim.define("entity_field", ELAPSED_FIELD, {
        schema = "float",
        replicate = "server",
    })
    sim.define("message", MSG_NAUSEA, { placeholders = {} })
    sim.define("message", MSG_VOMIT, { placeholders = { "name" } })
    sim.define("message", MSG_COLLAPSE, { placeholders = {} })
    sim.define("message", MSG_WEAKNESS, { placeholders = {} })
    sim.define("message", MSG_HAIR_LOSS, { placeholders = {} })
    sim.define("message", MSG_SKIN_BURNS, { placeholders = {} })
    sim.define("message", MSG_BURN_FLARE, { placeholders = {} })
    sim.define("message", MSG_LETHAL, { placeholders = {} })
    sim.define("message", MSG_RECOVER, { placeholders = {} })
end

-- `body.threshold.done`: react to rising radiation burden stages and recovery.
function radiation_sickness.on_threshold(ev: BodyThresholdDonePayload, body_state: BodyRead?): ()
    local body = ev.body
    if not body.alive then
        return
    end
    local edge = ev.edge
    if not RADIATION_EDGES[edge] then
        return
    end
    local state = if body_state ~= nil then body_state else sim.body.read(body)
    if state == nil or not state.animate then
        return
    end

    if edge == "rad_nausea" then
        send_symptom(body, MSG_NAUSEA)
        local tox = capped_gain(state.pools.tox or 0, NAUSEA_ONSET_TOX, NAUSEA_TOX_CAP)
        if tox > 0 then
            sim.damage.apply({ target = body, amounts = { tox = tox } })
        end
    elseif edge == "rad_collapse" then
        send_symptom(body, MSG_COLLAPSE)
        knockdown.floor(body, COLLAPSE_HOLD_S)
        local tox = capped_gain(state.pools.tox or 0, COLLAPSE_ONSET_TOX, COLLAPSE_TOX_CAP)
        if tox > 0 then
            sim.damage.apply({ target = body, amounts = { tox = tox } })
        end
    elseif edge == "rad_severe" then
        shed_hair(body)
        send_symptom(body, MSG_SKIN_BURNS)
        knockdown.floor(body, SEVERE_HOLD_S)
        sim.damage.apply({
            target = body,
            amounts = { burn = SEVERE_ONSET_BURN, tox = SEVERE_ONSET_TOX },
        })
    elseif edge == "rad_lethal" then
        send_symptom(body, MSG_LETHAL)
        knockdown.floor(body, LETHAL_HOLD_S)
        drain_blood(body, state.fluid, LETHAL_BLOOD_SHOCK_MOL)
        sim.damage.apply({
            target = body,
            amounts = {
                burn = LETHAL_ONSET_BURN,
                tox = LETHAL_ONSET_TOX,
                oxy = LETHAL_ONSET_OXY,
            },
        })
    elseif edge == "rad_nausea_clear" then
        clear_elapsed(body)
        send_symptom(body, MSG_RECOVER)
    end
end

-- `mob.life`: apply ongoing ARS symptoms and organ/blood harm while burden
-- stays above 1 Sv. Unexposed bodies exit on one property read.
function radiation_sickness.on_life(ev: MobLifePayload, body_state: BodyRead?): ()
    local body = ev.entity
    if not body.alive then
        return
    end
    local dt = ev.elapsed_seconds
    if dt ~= dt or dt <= 0 or dt == math.huge then
        return
    end
    local state = if body_state ~= nil then body_state else sim.body.read(body)
    if state == nil or not state.animate then
        return
    end
    local burden = state.properties.dose_burden_sv
    if burden == nil or burden ~= burden or burden < NAUSEA_SV then
        return
    end

    local raw_elapsed = sim.field.get(body, ELAPSED_FIELD)
    local prev_s = if type(raw_elapsed) == "number"
        and raw_elapsed == raw_elapsed
        and raw_elapsed >= 0
        then raw_elapsed
        else 0.0
    local next_s = prev_s + dt
    sim.field.set({ entity = body, key = ELAPSED_FIELD, value = next_s })

    if next_s // VOMIT_PERIOD_S > prev_s // VOMIT_PERIOD_S then
        broadcast_vomit(body)
    end

    if burden >= LETHAL_SV then
        drain_blood(body, state.fluid, LETHAL_BLOOD_DRAIN_MOL_PER_S * dt)
        sim.damage.apply({
            target = body,
            amounts = {
                burn = LETHAL_BURN_PER_S * dt,
                tox = LETHAL_TOX_PER_S * dt,
                oxy = LETHAL_OXY_PER_S * dt,
            },
        })
    elseif burden >= SEVERE_SV then
        if next_s // BURN_FLARE_PERIOD_S > prev_s // BURN_FLARE_PERIOD_S then
            send_symptom(body, MSG_BURN_FLARE)
        end
        if next_s // WEAKNESS_PERIOD_S > prev_s // WEAKNESS_PERIOD_S then
            knockdown.floor(body, WEAKNESS_HOLD_S)
            send_symptom(body, MSG_WEAKNESS)
        end
        drain_blood(body, state.fluid, SEVERE_BLOOD_DRAIN_MOL_PER_S * dt)
        sim.damage.apply({
            target = body,
            amounts = {
                burn = SEVERE_BURN_PER_S * dt,
                tox = SEVERE_TOX_PER_S * dt,
            },
        })
    elseif burden >= COLLAPSE_SV then
        if next_s // WEAKNESS_PERIOD_S > prev_s // WEAKNESS_PERIOD_S then
            knockdown.floor(body, WEAKNESS_HOLD_S)
            send_symptom(body, MSG_WEAKNESS)
        end
        local tox = capped_gain(state.pools.tox or 0, COLLAPSE_TOX_PER_S * dt, COLLAPSE_TOX_CAP)
        if tox > 0 then
            sim.damage.apply({ target = body, amounts = { tox = tox } })
        end
    else
        local tox = capped_gain(state.pools.tox or 0, NAUSEA_TOX_PER_S * dt, NAUSEA_TOX_CAP)
        if tox > 0 then
            sim.damage.apply({ target = body, amounts = { tox = tox } })
        end
    end
end

return radiation_sickness
