-- A button toggles linked barrier doors. Set TARGET to "open" or "close"
-- to bring mixed leaves to one state; "toggle" flips every linked leaf.

local TARGET = "toggle" -- "toggle", "open", or "close"
local MAX_COMMANDS = 6
local commands = {}

if event.kind ~= "button" then
    return { commands = commands }
end

local id_prefix = "barrier:" .. tostring(event.sequence or 0) .. ":"
local barrier_count = 0
for _, device in devices do
    if device.kind == "door" and device.class == "barrier" then
        barrier_count += 1
        if barrier_count > MAX_COMMANDS then
            return { commands = {}, status = "fault", accepted = true }
        end
        commands[#commands + 1] = {
            mac = device.mac,
            id = id_prefix .. device.mac,
            op = TARGET,
        }
    end
end

return { commands = commands, accepted = true }
