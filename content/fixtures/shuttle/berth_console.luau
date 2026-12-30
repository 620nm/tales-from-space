local berths = require("@lib/shuttles/berths")
local call = require("@lib/shuttles/call")
local controls = require("@lib/shuttles/controls")
local crush = require("@lib/shuttles/crush")
local dispatch = require("@lib/shuttles/dispatch")
local doors = require("@lib/shuttles/doors")
local keeper = require("@lib/shuttles/keeper")
local loose = require("@lib/shuttles/loose")
local overboard = require("@lib/shuttles/overboard")
local ship_maps = require("@lib/shuttles/ship_maps")
local warning = require("@lib/shuttles/warning")

local content = { id = "berth_console" }

if sim ~= nil then
    for _, name in controls.LABELS do
        sim.define("message", controls.PREFIX .. name, { placeholders = {} })
    end
    for _, way in controls.WAYS do
        sim.define("message", controls.PREFIX .. "away_" .. way, { placeholders = { "tiles" } })
    end
    for _, letter in { "a", "b", "c", "courier", "liner", "tanker" } do
        sim.define("message", warning.MESSAGES .. letter, { placeholders = { "time" } })
    end
    for _, line in call.LINES do
        sim.define("message", call.MESSAGES .. line, { placeholders = { "time" } })
    end
    for _, ship in crush.SHIPS do
        sim.define("message", crush.MESSAGES .. ship, { placeholders = { "name" } })
    end
    for _, line in loose.LINES do
        sim.define("message", loose.MESSAGES .. line, { placeholders = {} })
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
                spot = pad,
                beacon = "entity?",
                home = "str?",
                descent = "str?",
                warned = "bool",
                blowing = "bool?",
                delivered = "float",
                ship = "str",
                grown = "bool?",
                reason = "str?",
                tries = "int",
                seal_looks = "int",
                cross_seconds = "float?",
                shift_tick = "int?",
                launch_tick = "int?",
                land_tick = "int?",
                staging = "bool?",
                crushed = { kind = "list", item = "entity", max_len = doors.MAX_CRUSHED },
                sender = "str?",
                sender_name = "str?",
            },
        },
        replicate = "server",
    })
    sim.define("entity_field", berths.SERVICE, {
        schema = { kind = "record", fields = { ground = "entity", away = "bool" } },
        replicate = "server",
    })
    local timer = sim.define("timer", dispatch.TIMER, {
        scope = "entity",
        keyed = true,
        -- Both optional values are ticks. With 80 bytes per integer plus
        -- its name, the three-field departure call uses 255 of 256 bytes.
        payload_schema = "serial:int,due?:int,launch?:int",
    })
    timer:handle("timer.fire", { kind = "react" }, controls.timer)
    timer:handle("maps.move_region.done", { kind = "react" }, dispatch.moved)
    timer:handle("maps.instantiate.done", { kind = "react" }, ship_maps.answered)
    timer:handle("matter.transfer.done", { kind = "react", issued_by_me = true }, dispatch.transferred)
    local kept = sim.define("timer", keeper.TIMER, { scope = "round", keyed = true, payload_schema = "due?:int" })
    kept:handle("timer.fire", { kind = "react" }, keeper.fire)
    kept:handle("maps.move_region.done", { kind = "react" }, keeper.moved)
    kept:handle("maps.instantiate.done", { kind = "react" }, ship_maps.answered)
    local pulses = sim.define("timer", keeper.PULSES, { scope = "round", keyed = true, payload_schema = "due?:int" })
    pulses:handle("timer.fire", { kind = "react" }, keeper.pulse)
    local shut_in = sim.define("timer", crush.TIMER, { scope = "entity", keyed = true })
    shut_in:handle("timer.fire", { kind = "react" }, crush.fire)
    local came_loose = sim.define("timer", loose.TIMER, { scope = "entity", keyed = true })
    came_loose:handle("timer.fire", { kind = "react" }, loose.fire)
    sim.handle("maps.region.displaced", { kind = "react" }, crush.displaced)
    sim.handle("entity.location.changed", { kind = "react" }, dispatch.location_changed)
    -- No other file may answer `map.edge`: two answers would leave none.
    sim.handle("map.edge", { kind = "transform", route = "lifecycle" }, overboard.answer)
    sim.handle("map.edge.done", { kind = "react", route = "land" }, overboard.gone)
    local falling = sim.define("timer", overboard.TIMER, { scope = "entity" })
    sim.define("tag", overboard.TAG, {})
    local unlanded = sim.define("sweep", overboard.SWEEP, {
        tag = overboard.TAG,
        period_seconds = overboard.SWEEP_SECONDS,
        page_size = overboard.SWEEP_PAGE_SIZE,
        max_pages_per_tick = overboard.SWEEP_PAGES,
    })
    sim.define("entity_field", overboard.FIELD, { schema = overboard.SCHEMA, replicate = "server" })
    falling:handle("timer.fire", { kind = "react" }, overboard.fire)
    falling:handle("entity.transfer.done", { kind = "react" }, overboard.arrived)
    unlanded:handle("sweep.page", { kind = "react" }, overboard.page)
    unlanded:handle("entity.transfer.done", { kind = "react" }, overboard.arrived)
    local behavior = sim.define("behavior", "lunatic/tfs:berth_console", { prototype = content.id })
    behavior:handle("entity.initialize.done", { kind = "react" }, dispatch.initialize)
    behavior:handle("interaction.use", { kind = "replace", route = "interact" }, controls.use)
    behavior:handle("examine.lines", { kind = "transform" }, controls.examine)
end

return content
