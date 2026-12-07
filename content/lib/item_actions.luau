-- Possession-scoped action documents; docs/pack-ui/server.md.
local breathing = require("@lib/breathing")
local ui_label = require("@lib/ui_label")
type ActorSubject = { actor: Handle, subject: Handle }
export type Spec = { id: string, label: string, sprite: string, state: string? }

local supply_specs: { [string]: Spec } = {}

local function build_action_view(spec: Spec, state: string): JsonObjectInput
    return {
        presentation = "actions",
        groups = {
            {
                id = "equipment",
                label = ui_label.pack("lunatic/tfs:ui.actions.equipment"),
                actions = {
                    {
                        id = "activate",
                        label = ui_label.pack(spec.label),
                        sprite = spec.sprite,
                        state = state,
                        pinned = true,
                    },
                },
            },
        },
    }
end

local function refresh_supply_action(body: Handle, tank: Handle, connected: boolean): ()
    local spec = (tank.prototype ~= nil and supply_specs[tank.prototype])
        or (tank.base ~= nil and supply_specs[tank.base])
        or nil
    if spec == nil then
        return
    end
    ui.update({
        viewer = body,
        owner = tank,
        channel = "actions",
        view = build_action_view(spec, connected and "on" or "off"),
        actions = { activate = 0 },
    })
end

breathing.set_supply_listener(refresh_supply_action)

local function attach(
    definition: Definition,
    spec: Spec,
    use: (InteractionActPayload) -> boolean,
    fallback: ((InteractionActPayload) -> any)?
)
    if spec.state == "supply" then
        supply_specs[spec.id] = spec
    end
    definition:handle("inventory.present", { kind = "react" }, function(ev: InventoryPresentPayload)
        local active: boolean? = nil
        if spec.state == "flame" then
            active = ev.flame
        end
        if spec.state == "supply" then
            active = breathing.is_supply(ev.actor, ev.subject)
        end
        local state = "ready"
        if active ~= nil then
            state = active and "on" or "off"
        end
        local request: UiUpdateCommand = {
            viewer = ev.actor,
            owner = ev.subject,
            channel = "actions",
            view = build_action_view(spec, state),
            actions = { activate = 0 },
        }
        if ev.initial then
            ui.open({
                viewer = request.viewer,
                owner = request.owner,
                channel = request.channel,
                view = request.view,
                actions = request.actions,
                possession = true,
                presentation_key = "item-actions/" .. spec.id,
            })
        else
            ui.update(request)
        end
    end)
    definition:handle(
        "interaction.act",
        { kind = "replace", route = "act" },
        function(ev: InteractionActPayload)
            if ev.channel == "actions" and ev.action == "activate" then
                return use(ev)
            end
            if fallback ~= nil then
                return fallback(ev)
            end
            return { replaced = false }
        end
    )
end

local function internals(ev: ActorSubject): boolean
    return breathing.toggle_internals(ev.actor, ev.subject)
end

return { attach = attach, internals = internals }
