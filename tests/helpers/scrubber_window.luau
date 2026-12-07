-- Read and press the scrubber's script window (content/lib/scrubber_panel.luau,
-- ui/documents-scrubber.ts): its declared properties as the engine streams
-- them (`live`), pressed through the rendered controls. Each press ticks
-- once so the handler's `sim.property.set` lands before the caller reads.
local controls = require("@helpers/ui_controls")

local window = {}

export type Row = { [string]: any }

-- Every streamed property row, by key; empty when none is open.
function window.live(p: number): { [string]: Row }
    local state = controls.state(p)
    return (state.live or {}) :: { [string]: Row }
end

-- One property's row; raises when the window does not stream it.
function window.row(p: number, key: string): Row
    local row = window.live(p)[key]
    if row == nil then
        local state = controls.state(p)
        local data = (state.data or {}) :: Row
        error(`the window streams {key}: document {tostring(state.document)}, kind {tostring(data.kind)}, status {tostring(state.status)}`, 3)
    end
    return row
end

function window.value(p: number, key: string): any
    return window.row(p, key).value
end

-- The control suffix for `key` (and, for a choice or a set, `option`).
local function suffix(p: number, key: string, option: string?): string
    if key == "on" then
        return "/power/toggle"
    elseif key == "whole_air" then
        return "/whole_air/toggle"
    elseif key == "service" then
        return "/service/" .. assert(option, "a reach factor")
    elseif key == "filter" then
        for index, held in ipairs(window.row(p, "filter").options) do
            if held == option then
                return "/filter/" .. (index - 1)
            end
        end
        error("not on the roster: " .. tostring(option))
    end
    error("no press for " .. key)
end

-- An act carrying a value takes the socket's text turn; waiting this
-- long after one lets the next land (lunatic docs/pack-ui/live-properties.md).
local PACE_S = 0.6

-- Press the switch, a reach factor or a roster button.
function window.press(p: number, key: string, option: string?): ()
    -- The reach already set is drawn lit and takes no press.
    if key == "service" and window.value(p, "service") == option then
        return
    end
    controls.press(p, suffix(p, key, option), nil, t.ui_document(p))
    t.tick()
    if option ~= nil then
        t.run_seconds(PACE_S)
    end
end

-- Type `value` into a dial and send it.
function window.set(p: number, key: string, value: number): ()
    local node = controls.node(p, "/" .. key .. "/value", t.ui_document(p))
    t.ui_edit(p, node.id, tostring(value))
    t.ui_press(p, node.id, "change")
    t.tick()
    t.run_seconds(PACE_S)
end

return window
