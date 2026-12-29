-- Dynamic bay overlay stack for the Research Server Rack (assets/sprites/95-process-machines.ron).
-- Declares all 40 face/handle/LED layers and applies per-bay RGB tints via
-- `sim.appearance.set_layers`.
local palette = require("@lib/colors/palette")
local server_state = require("@lib/research/server_state")

local server_rack_look = {}

export type BayAppearance = {
    read bay: number,
    read dept: string,
    read led: server_state.LedSpec?,
}

local BAY_COUNT = 10
local FACE_PREFIX = "server_rack_face_"
local HANDLES_PREFIX = "server_rack_handles_"
local LED_PREFIX = "server_rack_led_"
local BLINK_SUFFIX = "_blink"

local function bay_tag(bay: number): string
    return if bay < 10 then "0" .. tostring(bay) else tostring(bay)
end

function server_rack_look.layers(): { string }
    local names: { string } = {}
    for bay = 1, BAY_COUNT do
        local suffix = bay_tag(bay)
        names[#names + 1] = FACE_PREFIX .. suffix
        names[#names + 1] = HANDLES_PREFIX .. suffix
        names[#names + 1] = LED_PREFIX .. suffix
        names[#names + 1] = LED_PREFIX .. suffix .. BLINK_SUFFIX
    end
    return names
end

function server_rack_look.wear(rack: Handle, bays: { BayAppearance }): ()
    local active_layers: { string } = {}
    local colors: { AppearanceLayerColor } = {}
    for _, entry in bays do
        local suffix = bay_tag(entry.bay)
        local face_layer = FACE_PREFIX .. suffix
        active_layers[#active_layers + 1] = face_layer
        colors[#colors + 1] = {
            layer = face_layer,
            color = palette.department_hex(entry.dept),
        }
        active_layers[#active_layers + 1] = HANDLES_PREFIX .. suffix
        local led = entry.led
        if led ~= nil then
            local led_layer = LED_PREFIX .. suffix .. (if led.blink then BLINK_SUFFIX else "")
            active_layers[#active_layers + 1] = led_layer
            colors[#colors + 1] = {
                layer = led_layer,
                color = led.hex,
            }
        end
    end
    sim.appearance.set_layers({
        subject = rack,
        layers = active_layers,
        colors = colors,
    })
end

return table.freeze(server_rack_look)
