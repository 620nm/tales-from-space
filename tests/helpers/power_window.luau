-- Read and press the power panel (content/lib/power/power_panel.luau,
-- ui/documents/power.ts) for APCs, SMES banks, and gravity batteries.
-- Works on both pure script documents (`state.live`) and native-composed
-- documents (`state.script.live`, e.g. APC with link/parts modules).
local controls = require("@helpers/ui_controls")

local window = {}

export type Row = { [string]: any }
export type PortRow = {
    cell: number,
    layer: number,
    channel: string,
    cell_key: string?,
    label: string,
    mode: string,
    in_w: number,
    out_w: number,
    reserve: boolean?,
}

-- Valued actions on a live document take the socket's text turn.
local PACE_S = 0.6

-- Every streamed property row, by key; empty when none is open.
function window.live(p: number): { [string]: Row }
    local state = controls.state(p)
    if state.live ~= nil then
        return state.live :: { [string]: Row }
    end
    local script = state.script :: Row?
    if script ~= nil and script.live ~= nil then
        return script.live :: { [string]: Row }
    end
    return {}
end

function window.row(p: number, key: string): Row
    local row = window.live(p)[key]
    if row == nil then
        local state = controls.state(p)
        error(`the power window streams {key}: document {tostring(state.document)}, status {tostring(state.status)}`, 3)
    end
    return row
end

function window.value(p: number, key: string): any
    return window.row(p, key).value
end

function window.ports(p: number): { PortRow }
    return (window.value(p, "ports") or {}) :: { PortRow }
end

function window.port(p: number, channel: string): PortRow?
    for _, slot in ipairs(window.ports(p)) do
        if slot.channel == channel or slot.label == channel then
            return slot
        end
    end
    return nil
end

function window.toggle(p: number, key: string): ()
    controls.press(p, "/" .. key .. "/toggle", nil, t.ui_document(p))
    t.tick()
end

function window.action(p: number, key: string): ()
    controls.press(p, "/action/" .. key, nil, t.ui_document(p))
    t.tick()
end

function window.port_mode(p: number, channel: string, mode: string): ()
    local slot = assert(window.port(p, channel), "no connected port for " .. channel)
    if slot.mode == mode then
        return
    end
    controls.press(p, `/port/{slot.cell}/{slot.layer}/mode/{mode}`, nil, t.ui_document(p))
    t.tick()
    t.run_seconds(PACE_S)
end

function window.port_reserve(p: number, channel: string): ()
    local slot = assert(window.port(p, channel), "no connected port for " .. channel)
    controls.press(p, `/port/{slot.cell}/{slot.layer}/reserve`, nil, t.ui_document(p))
    t.tick()
    t.run_seconds(PACE_S)
end

function window.set(p: number, key: string, value: number): ()
    local node = controls.node(p, "/" .. key .. "/value", t.ui_document(p))
    t.ui_edit(p, node.id, tostring(value))
    t.ui_press(p, node.id, "change")
    t.tick()
    t.run_seconds(PACE_S)
end

return window
