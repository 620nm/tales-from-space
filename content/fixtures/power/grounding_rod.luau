-- Grounding rod behavior: registers as a tier-1 arc attractor while anchored,
-- absorbs high-voltage discharges into its grounded-energy readout, and reports
-- grounded energy on examine (tg code/modules/power/tesla/coil.dm:134-166).
local tesla_arc = require("@lib/tesla_arc")

local content = { id = "grounding_rod" }

local GROUNDED_J_FIELD = "lunatic/tfs:grounding_rod.grounded_j"
local FX_GROUNDING_HIT = "lunatic/tfs:grounding_rod_hit"
local SOUND_SHOCK = "tesla_shock"
local MSG_EXAMINE_GROUNDED = "lunatic/tfs:entity.grounding_rod.examine_grounded"
local MSG_EXAMINE_UNANCHORED = "lunatic/tfs:entity.grounding_rod.examine_unanchored"

local function is_eligible(entity: Handle): boolean
    return entity.alive and entity.state == "anchored"
end

local function on_arc_hit(entity: Handle, power_j: number, origin: TileAddress): number
    local at = entity.tile or origin
    sim.visual.emit({ effect = FX_GROUNDING_HIT, at = at })
    sim.sound.play({ sound = SOUND_SHOCK, at = at })
    local prev = sim.field.get(entity, GROUNDED_J_FIELD)
    local total_j = (if type(prev) == "number" then prev else 0.0) + power_j
    sim.field.set({
        entity = entity,
        key = GROUNDED_J_FIELD,
        value = total_j,
    })
    return 0.0
end

local function examine_lines(ev: ExamineLinesPayload): { lines: { ExamineLineRow } }
    local lines = table.clone(ev.lines)
    local subject = ev.subject
    if subject == nil then
        return { lines = lines }
    end
    if subject.state ~= "anchored" then
        lines[#lines + 1] = {
            key = "grounding_rod_unanchored",
            message = sim.msg(MSG_EXAMINE_UNANCHORED, {}),
        }
        return { lines = lines }
    end
    local raw = sim.field.get(subject, GROUNDED_J_FIELD)
    local grounded_j = if type(raw) == "number" then raw else 0.0
    lines[#lines + 1] = {
        key = "grounding_rod_energy",
        message = sim.msg(MSG_EXAMINE_GROUNDED, {
            energy = sim.qty(grounded_j, "j"),
        }),
    }
    return { lines = lines }
end

if sim ~= nil then
    tesla_arc.define()
    sim.define("entity_field", GROUNDED_J_FIELD, {
        schema = "float",
        replicate = "server",
    })
    sim.define("message", MSG_EXAMINE_GROUNDED, { placeholders = { "energy" } })
    sim.define("message", MSG_EXAMINE_UNANCHORED, { placeholders = {} })
    tesla_arc.register_attractor(content.id, {
        eligible = is_eligible,
        hit = on_arc_hit,
    })
    local definition = sim.define(
        "behavior",
        "lunatic/tfs:" .. content.id,
        { prototype = content.id }
    )
    definition:handle("examine.lines", { kind = "transform" }, examine_lines)
end

return content
