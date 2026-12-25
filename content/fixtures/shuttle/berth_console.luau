local berths = require("@lib/shuttles/berths")
local controls = require("@lib/shuttles/controls")
local crush = require("@lib/shuttles/crush")
local dispatch = require("@lib/shuttles/dispatch")
local doors = require("@lib/shuttles/doors")
local ship_maps = require("@lib/shuttles/ship_maps")
local warning = require("@lib/shuttles/warning")

local content = { id = "berth_console" }

if sim ~= nil then
    for _, name in controls.LABELS do
        sim.define("message", controls.PREFIX .. name, { placeholders = {} })
    end
    for _, letter in { "a", "b", "c" } do
        sim.define("message", warning.MESSAGES .. letter, { placeholders = { "time" } })
    end
    for _, ship in crush.SHIPS do
        sim.define("message", crush.MESSAGES .. ship, { placeholders = { "name" } })
    end
    sim.define("message", controls.PREFIX .. "gauge", { placeholders = { "volume", "capacity", "delivered" } })
    local pad = {
        kind = "optional",
        inner = { kind = "record", fields = { x = "int", y = "int", z = "int", turns = "int" } },
    }
    sim.define("entity_field", berths.FIELD, {
        schema = {
            kind = "record",
            fields = {
                phase = "str",
                move_from = "str?",
                target = "str",
                at = "str",
                serial = "int",
                panel = "entity",
                hold = "entity?",
                hatch = "entity?",
                upper = "entity?",
                apron = pad,
                terminal = pad,
                delivered = "float",
                ship = "str",
                reason = "str?",
                tries = "int",
                seal_looks = "int",
                crushed = { kind = "list", item = "entity", max_len = doors.MAX_CRUSHED },
                sender = "str?",
                sender_name = "str?",
            },
        },
        replicate = "server",
    })
    sim.define("entity_field", berths.SERVICE, {
        schema = { kind = "record", fields = { ground = "entity", aloft = "bool" } },
        replicate = "server",
    })
    local timer = sim.define("timer", dispatch.TIMER, {
        scope = "entity",
        keyed = true,
        payload_schema = "serial:int",
    })
    timer:handle("timer.fire", { kind = "react" }, controls.timer)
    timer:handle("maps.move_region.done", { kind = "react" }, dispatch.moved)
    timer:handle("maps.instantiate.done", { kind = "react" }, ship_maps.answered)
    timer:handle("matter.transfer.done", { kind = "react", issued_by_me = true }, dispatch.transferred)
    local shut_in = sim.define("timer", crush.TIMER, { scope = "entity", keyed = true })
    shut_in:handle("timer.fire", { kind = "react" }, crush.fire)
    sim.handle("maps.region.displaced", { kind = "react" }, crush.displaced)
    local behavior = sim.define("behavior", "lunatic/tfs:berth_console", { prototype = content.id })
    behavior:handle("entity.initialize.done", { kind = "react" }, dispatch.initialize)
    behavior:handle("interaction.use", { kind = "replace", route = "interact" }, controls.use)
    behavior:handle("examine.lines", { kind = "transform" }, controls.examine)
end

return content
