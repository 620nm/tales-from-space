-- Possession-scoped action documents; docs/pack-ui/server.md.
local ui_label = require("@lib/ui_label")
type ActorSubject = { actor: Handle, subject: Handle }
export type Spec = { id: string, label: string, sprite: string, state: string? }

local function attach(
    definition: Definition,
    spec: Spec,
    use: (InteractionActPayload) -> boolean,
    fallback: ((InteractionActPayload) -> any)?
)
    definition:handle("inventory.present", { kind = "react" }, function(ev: InventoryPresentPayload)
        local active: boolean? = nil
        if spec.state == "flame" then
            active = ev.flame
        end
        if spec.state == "supply" then
            active = ev.supply
        end
        local state = "ready"
        if active ~= nil then
            state = active and "on" or "off"
        end
        local request: UiUpdateCommand = {
            viewer = ev.actor,
            owner = ev.subject,
            channel = "actions",
            view = {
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
            },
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
    sim.body.toggle_internals({ entity = ev.actor, tank = ev.subject })
    ui.open({ viewer = ev.actor, owner = ev.subject })
    return true
end

return { attach = attach, internals = internals }
