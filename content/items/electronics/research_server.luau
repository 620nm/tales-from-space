-- Individual Research Server module: fits into one bay of a Research Server
-- Rack, persists its department, clock, power switch, internal temperature, and
-- safety-trip state across ejection and reinsertion.
local palette = require("@lib/colors/palette")
local physical_profiles = require("@lib/physical_profiles")
local server_state = require("@lib/research/server_state")

local content = {
    id = "research_server",
    entity_class = "carried",
    visual_layer = "item",
    category = "machine components",
    motion_response = physical_profiles.loose_item1kg,
    name_label = "lunatic/tfs:entity.research_server.name",
    name = "Research Server",
    sprite = "research_server",
    inhand_sprite = { "held_research_server_l", "held_research_server_r" },
    tags = { "research_server" },
    hint_tags = { "research_server" },
    examine = {
        flavor = "A modular compute blade built to slide into a ten-bay research server rack.",
    },
}

if sim ~= nil then
    sim.define("message", "lunatic/tfs:research.server.examine_status", {
        placeholders = { "dept", "clock", "temp_c", "state" },
    })
    sim.define("message", "lunatic/tfs:research.server.state_running", { placeholders = {} })
    sim.define("message", "lunatic/tfs:research.server.state_off", { placeholders = {} })
    sim.define("message", "lunatic/tfs:research.server.state_tripped", { placeholders = {} })
    sim.define("entity_field", server_state.FIELD_DEPT, { schema = "str", replicate = "server" })
    sim.define("entity_field", server_state.FIELD_CLOCK, { schema = "int", replicate = "server" })
    sim.define("entity_field", server_state.FIELD_ON, { schema = "bool", replicate = "server" })
    sim.define("entity_field", server_state.FIELD_TEMP_K, { schema = "float", replicate = "server" })
    sim.define("entity_field", server_state.FIELD_TRIPPED, { schema = "bool", replicate = "server" })
    sim.define("entity_field", server_state.FIELD_LAST_STEP_TICK, {
        schema = { kind = "int", min = 0 },
        default = 0,
        replicate = "server",
    })

    local behavior =
        sim.define("behavior", "lunatic/tfs:" .. content.id, { prototype = content.id })
    behavior:handle("examine.lines", { kind = "transform" }, function(ev: ExamineLinesPayload)
        local lines = table.clone(ev.lines)
        local subject = ev.subject
        if subject == nil then
            return { lines = lines }
        end
        local reading = server_state.read_server(subject)
        local state_key = if reading.tripped
            then "lunatic/tfs:research.server.state_tripped"
            elseif reading.on then "lunatic/tfs:research.server.state_running"
            else "lunatic/tfs:research.server.state_off"
        local dept = palette.department(reading.dept)
        local dept_label = if dept ~= nil then dept.id else "generic"
        lines[#lines + 1] = {
            key = "lunatic/tfs:research.server.examine_status",
            message = sim.msg("lunatic/tfs:research.server.examine_status", {
                dept = dept_label,
                clock = tostring(reading.clock),
                temp_c = tostring((server_state.temp_c(reading.temp_k) + 0.5) // 1),
                state = sim.msg(state_key, {}),
            }),
        }
        return { lines = lines }
    end)
end

return content
