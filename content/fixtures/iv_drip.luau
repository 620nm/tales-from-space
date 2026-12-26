local iv_flow = require("@lib/medical/iv_flow")
local iv_line = require("@lib/medical/iv_line")
local iv_drag = require("@lib/medical/iv_drag")
local deconstruction = require("@lib/closets/deconstruction")
local dock = require("@lib/dock")
local dock_panel = require("@lib/dock_panel")

local content = {
    id = "iv_drip",
}

local REJECTED_VESSELS: { [string]: boolean } = {
    pill = true,
    syringe = true,
    dropper = true,
    bucket = true,
    spray_bottle = true,
    burner = true,
    test_tube = true,
}
table.freeze(REJECTED_VESSELS)

if sim ~= nil then
    local definition = sim.define("behavior", "lunatic/tfs:iv_drip", { prototype = content.id })

    sim.define("message", "lunatic/tfs:action.iv_drip.deconstruct_occupied", { placeholders = {} })
    sim.define("message", "lunatic/tfs:action.iv_drip.deconstruct_start", { placeholders = {} })
    sim.define("message", "lunatic/tfs:action.iv_drip.deconstruct_stopped", { placeholders = {} })
    sim.define("message", "lunatic/tfs:action.iv_drip.deconstruct_refused", { placeholders = {} })
    sim.define("message", "lunatic/tfs:action.iv_drip.connect_refused", { placeholders = {} })
    sim.define("message", "lunatic/tfs:action.iv_drip.disconnect_refused", { placeholders = {} })
    sim.define("message", "lunatic/tfs:action.iv_drip.mode_draw", { placeholders = {} })
    sim.define("message", "lunatic/tfs:action.iv_drip.mode_inject", { placeholders = {} })
    sim.define("message", "lunatic/tfs:action.iv_drip.mode_refused", { placeholders = {} })
    sim.define("message", "lunatic/tfs:action.iv_drip.rate_set", { placeholders = { "rate" } })
    sim.define("message", "lunatic/tfs:action.iv_drip.rate_refused", { placeholders = {} })
    sim.define("message", "lunatic/tfs:action.iv_drip.vessel_refused", { placeholders = {} })

    iv_line.attach()

    -- Receipts carry `to` and the command `token` back to this stand's
    -- behavior via `issued_by_me = true`.
    definition:handle(
        "matter.transfer.done",
        { kind = "react", issued_by_me = true },
        iv_flow.on_transfer_done
    )

    -- The helper owns stand despawn and metal payout; this caller owns the
    -- wrench chore, empty-dock rule, and safe line disconnect.
    local request_deconstruction = deconstruction.attach(definition, "iv_drip", {
        definition = "metal",
        count = 1,
        units = 1,
    })

    local function send(user: Handle, message: Message): ()
        sim.message.send({ recipient = user, message = message })
    end

    local function safe_tile(entity: Handle): TileAddress?
        return entity.tile
    end

    local function within_one_tile(first: TileAddress, second: TileAddress): boolean
        if first.instance ~= second.instance or first.z ~= second.z then
            return false
        end
        local dx = first.x - second.x
        local dy = first.y - second.y
        return dx >= -1 and dx <= 1 and dy >= -1 and dy <= 1
    end

    local function can_reach_stand(actor: Handle, drip: Handle): boolean
        local actor_tile = safe_tile(actor)
        local drip_tile = safe_tile(drip)
        return actor_tile ~= nil
            and drip_tile ~= nil
            and within_one_tile(actor_tile, drip_tile)
            and sim.query.crossing(actor, drip, "sight")
    end

    local function rate_cents(rate: number): number?
        if rate ~= rate or rate < 0 or rate > 5 then
            return nil
        end
        local scaled = rate * 100
        local rounded = (scaled + 0.5) // 1
        if scaled < rounded - 0.000001 or scaled > rounded + 0.000001 then
            return nil
        end
        return rounded
    end

    local function set_rate(drip: Handle, actor: Handle, cents: number): ()
        iv_line.set_rate(drip, cents / 100)
        send(
            actor,
            sim.msg("lunatic/tfs:action.iv_drip.rate_set", {
                rate = sim.qty(cents / 100, "custom", {
                    symbol = "u/s",
                    trim_decimals = 2,
                }),
            })
        )
    end

    local open_panel = dock_panel.opener({
        mode = "slot",
        actions = {
            { key = "disconnect", label = "lunatic/tfs:action.iv_drip.disconnect" },
            { key = "toggle_mode", label = "lunatic/tfs:action.iv_drip.toggle_mode" },
            { key = "flow_down", label = "lunatic/tfs:action.iv_drip.flow_down" },
            { key = "flow_up", label = "lunatic/tfs:action.iv_drip.flow_up" },
            { key = "flow_max", label = "lunatic/tfs:action.iv_drip.flow_max" },
            { key = "flow_off", label = "lunatic/tfs:action.iv_drip.flow_off" },
            {
                key = "rate",
                label = "lunatic/tfs:action.iv_drip.rate",
                input_label = "lunatic/tfs:action.iv_drip.rate_value",
                max_length = 8,
            },
        },
    })

    definition:handle("entity.transfer.done", { kind = "react", issued_by_me = true }, dock.answer)

    local function on_interaction_use(
        ev: InteractionUsePayload
    ): boolean | { replaced: boolean }
        local drip, actor, implement = ev.subject, ev.actor, ev.implement
        if drip == nil or actor == nil then
            return { replaced = false }
        end
        if implement == nil then
            return if open_panel(ev) then true else { replaced = false }
        end
        if not implement.alive then
            return { replaced = false }
        end
        if implement.prototype ~= "wrench" then
            local proto = implement.prototype
            if proto ~= nil and REJECTED_VESSELS[proto] then
                send(actor, sim.msg("lunatic/tfs:action.iv_drip.vessel_refused", {}))
                return true
            end
            if dock.insert(ev) then
                return true
            end
            return if open_panel(ev) then true else { replaced = false }
        end
        if not drip.alive or not actor.alive then
            return true
        end
        if not can_reach_stand(actor, drip) then
            return true
        end
        if drip:docked() ~= nil then
            send(actor, sim.msg("lunatic/tfs:action.iv_drip.deconstruct_occupied", {}))
            return true
        end

        send(actor, sim.msg("lunatic/tfs:action.iv_drip.deconstruct_start", {}))
        sim.spawn_task(actor, function(): ()
            if sim.do_after(actor, 4, {}) ~= "ok" then
                if actor.alive then
                    send(actor, sim.msg("lunatic/tfs:action.iv_drip.deconstruct_stopped", {}))
                end
                return
            end
            if
                not actor.alive
                or not implement.alive
                or implement.prototype ~= "wrench"
                or sim.custody.holder(implement) ~= actor
            then
                if actor.alive then
                    send(actor, sim.msg("lunatic/tfs:action.iv_drip.deconstruct_refused", {}))
                end
                return
            end
            if not can_reach_stand(actor, drip) then
                if actor.alive then
                    send(actor, sim.msg("lunatic/tfs:action.iv_drip.deconstruct_refused", {}))
                end
                return
            end
            if drip:docked() ~= nil then
                send(actor, sim.msg("lunatic/tfs:action.iv_drip.deconstruct_occupied", {}))
                return
            end

            iv_line.disconnect(drip)
            if not request_deconstruction(drip) then
                send(actor, sim.msg("lunatic/tfs:action.iv_drip.deconstruct_refused", {}))
            end
        end)
        return true
    end

    local function act(ev: InteractionActPayload): boolean | { replaced: boolean }
        if dock_panel.act(ev) == true then
            return true
        end
        local drip, actor, action = ev.subject, ev.actor, ev.action
        if drip == nil or actor == nil or not drip.alive or not actor.alive then
            return true
        end

        if action == "disconnect" then
            if not iv_line.mode_state(drip).connected then
                send(actor, sim.msg("lunatic/tfs:action.iv_drip.disconnect_refused", {}))
            else
                iv_line.disconnect(drip)
            end
            return true
        end

        if action == "toggle_mode" then
            local state = iv_line.mode_state(drip)
            if state.mode == "inject" then
                iv_line.set_mode(drip, "draw")
                send(actor, sim.msg("lunatic/tfs:action.iv_drip.mode_draw", {}))
            elseif state.mode == "draw" then
                iv_line.set_mode(drip, "inject")
                send(actor, sim.msg("lunatic/tfs:action.iv_drip.mode_inject", {}))
            else
                send(actor, sim.msg("lunatic/tfs:action.iv_drip.mode_refused", {}))
            end
            return true
        end

        if action == "flow_up" or action == "flow_down" then
            local current = rate_cents(iv_line.mode_state(drip).rate)
            if current == nil then
                send(actor, sim.msg("lunatic/tfs:action.iv_drip.rate_refused", {}))
                return true
            end
            local next_rate = current + (action == "flow_up" and 1 or -1)
            if next_rate < 0 then
                next_rate = 0
            elseif next_rate > 500 then
                next_rate = 500
            end
            set_rate(drip, actor, next_rate)
            return true
        end

        if action == "flow_max" then
            set_rate(drip, actor, 500)
            return true
        end

        if action == "flow_off" then
            set_rate(drip, actor, 0)
            return true
        end

        if action == "rate" then
            local value = ev.value
            local entered = if type(value) == "string" then tonumber(value) else nil
            local cents = if entered == nil then nil else rate_cents(entered)
            if cents == nil then
                send(actor, sim.msg("lunatic/tfs:action.iv_drip.rate_refused", {}))
            else
                set_rate(drip, actor, cents)
            end
            return true
        end

        return { replaced = false }
    end

    definition:handle("interaction.use", { kind = "replace", route = "interact" }, on_interaction_use)
    definition:handle("interaction.act", { kind = "replace", route = "act" }, act)
    definition:handle("interaction.drag", { kind = "replace", route = "drag" }, iv_drag.on_drag)
end

return content
