-- Multitool alternate switches on in-line pipe machines (volume pump limiters
-- and temperature gate sensor reversal) written through `sim.property.set`.
local action_rules = require("@lib/action_rules")

local pipe_alternate = {}

export type Spec = {
    property: string,
    on_message: string,
    off_message: string,
    fallback_name: string,
    guard: ((Handle) -> boolean)?,
}

type BoolRow = { value: boolean }

local TOOL = "multitool"

-- Receiver action row admitting a held multitool and declining every other hand.
function pipe_alternate.action(
    id: string,
    label: string,
    target: action_rules.Selector?
): action_rules.Action
    return {
        id = id,
        gesture = "primary",
        route = "receiver",
        label = label,
        target = if target ~= nil then target else true,
        held = action_rules.fact("held.proto", TOOL),
        uses_held = true,
    }
end

-- Flips `spec.property` when a multitool clicks the machine; returns whether spent.
function pipe_alternate.toggle(ev: InteractionUsePayload, spec: Spec): boolean
    if ev.gesture ~= "primary" then
        return false
    end
    local held = ev.implement
    if held == nil or held.prototype ~= TOOL then
        return false
    end
    if spec.guard ~= nil and not spec.guard(ev.subject) then
        return false
    end
    local props = sim.property.read(ev.subject, { spec.property })
    if props == nil then
        return false
    end
    local row = props[spec.property] :: BoolRow?
    if row == nil then
        return false
    end
    local next_on = not row.value
    if sim.property.set({ subject = ev.subject, values = { [spec.property] = next_on } }) ~= nil then
        return false
    end
    local key = if next_on then spec.on_message else spec.off_message
    sim.message.send({
        recipient = ev.actor,
        message = sim.msg(key, {
            machine = ev.subject.name or spec.fallback_name,
        }),
    })
    return true
end

-- Binds `interaction.use` on `definition`, running the multitool switch first and
-- optionally falling through to a secondary opener such as a panel.
function pipe_alternate.attach(
    definition: Definition,
    spec: Spec,
    on_other: ((InteractionUsePayload) -> boolean)?
)
    definition:handle(
        "interaction.use",
        { kind = "replace", route = "interact" },
        function(ev: InteractionUsePayload): boolean | { replaced: boolean }
            if pipe_alternate.toggle(ev, spec) then
                return true
            end
            if on_other ~= nil and on_other(ev) then
                return true
            end
            return { replaced = false }
        end
    )
end

return pipe_alternate
