-- The action row a thing declares to take a body dragged onto it: shown while
-- the viewer tows one, and run by the pull click (the engine's
-- docs/netcode/drag.md). `lib/body_drag.luau` answers the drag itself.
local drag_rows = {}

type Row = { [string]: any }

-- The body plans that bind `body_drag.on_drag`.
local DRAGGED_PLANS = table.freeze({ "human", "android", "android_shell" })

-- `state` limits the row to one state of the thing that declares it.
function drag_rows.body(id: string, label: string, state: string?): Row
    local plans: { { fact: string, value: string } } = {}
    for _, plan in DRAGGED_PLANS do
        plans[#plans + 1] = { fact = "held.proto", value = plan }
    end
    return {
        id = id,
        gesture = "primary",
        route = "drag",
        label = label,
        held = { any = plans },
        target = if state ~= nil then { fact = "target.state", value = state } else nil,
    }
end

return drag_rows
