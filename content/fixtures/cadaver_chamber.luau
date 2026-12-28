-- A cadaver chamber's handlers: the closet family's close and push, without
-- the weld, lock and salvage a morgue does not have. Its lamps are scripted
-- states, so the click that opens one steps it back to `closed` first. A push
-- from inside meets a lamp only for the second until the next pass reads a corpse
-- revived in there, and goes nowhere until then (`lib/closets/chamber_watch.luau`).
-- Every open, whoever makes it, raises `container.open.done` here, and that
-- slides the contents out onto the tray's tile (`lib/closets/tray.luau`).
local breakout = require("@lib/closets/breakout")
local cadaver_stock = require("@lib/cadaver_stock")
local chamber_watch = require("@lib/closets/chamber_watch")
local closing = require("@lib/closets/closing")
local data = require("@lib/closets/data")
local open_refusal = require("@lib/closets/open_refusal")
local tray = require("@lib/closets/tray")

local content = { id = "cadaver_chamber" }

if sim ~= nil then
    local function on_initialize(ev: EntityInitializeDonePayload): ()
        local chamber = ev.entity
        if ev.origin ~= "restored" and chamber.prototype == cadaver_stock.STOCKED_VARIANT then
            cadaver_stock.stock_one(chamber)
            return
        end
        if chamber.state ~= data.open_state and #(chamber.contents or {}) > 0 then
            chamber_watch.start(chamber)
        end
    end

    sim.define("entity_field", chamber_watch.FAULT, { schema = "bool", replicate = "server" })
    local watch_timer = sim.define("timer", chamber_watch.WATCH_TIMER, { scope = "entity" })
    watch_timer:handle("timer.fire", { kind = "react" }, chamber_watch.on_timer_fire)
    local prune_timer = sim.define("timer", chamber_watch.PRUNE_TIMER, { scope = "round" })
    prune_timer:handle("timer.fire", { kind = "react" }, chamber_watch.on_timer_fire)
    local behavior = sim.define("behavior", "lunatic/tfs:" .. content.id, { prototype = content.id })
    behavior:handle("entity.initialize.done", { kind = "react" }, on_initialize)
    -- The engine's `acts` gate rejects world clicks before this fixture handler.
    behavior:handle("interaction.use", { kind = "replace", route = "interact" }, function(ev)
        local chamber: Handle = ev.subject
        if chamber.state == data.open_state and ev.implement ~= nil then
            local landing = tray.tile(chamber) or chamber.tile
            if landing ~= nil then
                sim.entity.transfer({ entity = ev.implement, to = landing, reason = "place" })
            end
            return true
        end
        if ev.gesture ~= "primary" or ev.implement ~= nil then
            return { replaced = false }
        end
        if chamber.state == data.chamber_items_state or chamber.state == data.chamber_bodies_state then
            local shown = chamber.state
            sim.appearance.set_state({ entity = chamber, state = data.closed_state })
            if sim.container.open({ container = chamber }) ~= nil then
                -- A refused open leaves the chamber as it stood.
                sim.appearance.set_state({ entity = chamber, state = shown })
            end
            return true
        end
        if chamber.state == data.open_state then
            closing.tell_refusal(ev.actor, chamber, false)
            sim.container.close({ container = chamber })
            return true
        end
        if chamber.state == data.closed_state then
            sim.container.open({ container = chamber })
            return true
        end
        return { replaced = false }
    end)
    behavior:handle("container.resist", { kind = "replace", route = "interact" }, breakout.on_resist)
    behavior:handle("container.open.done", { kind = "react" }, function(ev: ContainerOpenDonePayload)
        chamber_watch.on_open_done(ev)
        tray.slide_out(ev)
        open_refusal.tell(ev)
    end)
    behavior:handle("container.closing", { kind = "veto", route = "interact" }, closing.veto)
    behavior:handle("container.closing", { kind = "transform", route = "interact" }, closing.gather)
    behavior:handle("container.close.done", { kind = "react" }, function(ev: ContainerCloseDonePayload)
        closing.on_closed(ev)
        local chamber = ev.self
        if ev.result ~= "done" or chamber == nil then
            return
        end
        chamber_watch.start(chamber)
    end)
    behavior:handle("entity.despawn.done", { kind = "react" }, chamber_watch.on_despawn)
end

return content
