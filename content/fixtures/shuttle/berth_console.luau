local berths = require("@lib/shuttles/berths")
local controls = require("@lib/shuttles/controls")
local dispatch = require("@lib/shuttles/dispatch")
local warning = require("@lib/shuttles/warning")

local content = { id = "berth_console" }

if sim ~= nil then
    for _, name in controls.LABELS do
        sim.define("message", controls.PREFIX .. name, { placeholders = {} })
    end
    for _, letter in { "a", "b", "c" } do
        sim.define("message", warning.MESSAGES .. letter, { placeholders = { "time" } })
    end
    sim.define("message", controls.PREFIX .. "gauge", { placeholders = { "volume", "capacity", "delivered" } })
    sim.define("entity_field", berths.FIELD, {
        schema = {
            kind = "record",
            fields = {
                phase = "str",
                turnaround = "bool",
                move_from = "int?",
                target = "int",
                serial = "int",
                panel = "entity",
                hold = "entity?",
                delivered = "float",
                remaining = "float",
                reason = "str?",
            },
        },
        replicate = "server",
    })
    local timer = sim.define("timer", dispatch.TIMER, {
        scope = "entity",
        keyed = true,
        payload_schema = "serial:int",
    })
    timer:handle("timer.fire", { kind = "react" }, controls.timer)
    timer:handle("maps.move_region.done", { kind = "react" }, dispatch.moved)
    timer:handle("matter.transfer.done", { kind = "react", issued_by_me = true }, dispatch.transferred)
    local behavior = sim.define("behavior", "lunatic/tfs:berth_console", { prototype = content.id })
    behavior:handle("entity.initialize.done", { kind = "react" }, dispatch.initialize)
    behavior:handle("interaction.use", { kind = "replace", route = "interact" }, controls.use)
    behavior:handle("examine.lines", { kind = "transform" }, controls.examine)
end

return content
