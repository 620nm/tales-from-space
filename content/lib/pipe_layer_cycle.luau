-- Shared piping-layer cycling (`Z` / `self` and `Shift+RMB` / `shift_secondary`)
-- for loose pipe fittings and layer-adjustable conduit items.
local action_rules = require("@lib/action_rules")
local turning = require("@lib/turning")

local pipe_layer_cycle = {}

local SET_LAYER_LABEL = "lunatic/tfs:ui.affordance.set_layer"
local LAYER_SET_MSG = "lunatic/tfs:lib.pipe.layer_set"

local SHIFT_GESTURES: { string } = { "shift_secondary" }
table.freeze(SHIFT_GESTURES)
pipe_layer_cycle.GESTURES = SHIFT_GESTURES

local FITTING_GESTURES: { string } = { "alt_primary", "alt_secondary", "shift_secondary" }
table.freeze(FITTING_GESTURES)
pipe_layer_cycle.FITTING_GESTURES = FITTING_GESTURES

-- Shift+RMB hover-over action row for any layer-adjustable item.
function pipe_layer_cycle.shift_row(): action_rules.Action
    return action_rules.gesture_use("shift_set_layer", "shift_secondary", SET_LAYER_LABEL)
end

-- Combined rotate + layer-cycle action rows for rotatable loose pipe fittings.
function pipe_layer_cycle.fitting_rows(): { { [string]: any } }
    local rows = turning.rows()
    rows[#rows + 1] = action_rules.self_use("set_layer") :: { [string]: any }
    rows[#rows + 1] = pipe_layer_cycle.shift_row() :: { [string]: any }
    return rows
end

-- Advance a 5-layer piping item's `Mode` dial by one stop (1..5->1) and tell the actor.
function pipe_layer_cycle.cycle(ev: InteractionUsePayload): boolean | { [string]: any }
    local self = ev.subject
    local dial = sim.mode.read(self)
    if dial == nil or dial.count <= 0 then
        return { replaced = false }
    end
    local next_index = (dial.index + 1) % dial.count
    sim.mode.set({ entity = self, mode = next_index })
    sim.message.send({
        recipient = ev.actor,
        message = sim.msg(LAYER_SET_MSG, { layer = next_index + 1 }),
    })
    return true
end

-- Handle only `shift_secondary` on items whose `self` (`Z`) key owns another menu.
function pipe_layer_cycle.on_shift_secondary(ev: InteractionUsePayload): boolean?
    if ev.gesture ~= "shift_secondary" then
        return nil
    end
    return pipe_layer_cycle.cycle(ev) == true
end

-- Combined `route = "self"` handler for rotatable loose pipe fittings:
-- Alt+LMB/RMB turns the fitting; Z (`primary`) or Shift+RMB (`shift_secondary`)
-- cycles its piping layer.
function pipe_layer_cycle.on_fitting_self(ev: InteractionUsePayload): boolean | { [string]: any }
    if turning.is_turn(ev) then
        return turning.turn(ev)
    end
    if ev.gesture == "primary" or ev.gesture == "shift_secondary" then
        return pipe_layer_cycle.cycle(ev)
    end
    return { replaced = false }
end

-- Bind `on_fitting_self` as the behavior's `route = "self"` replacement.
function pipe_layer_cycle.attach_fitting(definition: Definition): ()
    definition:handle(
        "interaction.use",
        { kind = "replace", route = "self" },
        pipe_layer_cycle.on_fitting_self
    )
end

return pipe_layer_cycle
