-- The programming terminal's one click of its own: a disk into its drive
-- (machines/programming_terminal.luau, lib/media_drive.luau).
local media_drive = require("@lib/media_drive")

local content = {
    id = "programming_terminal",
}

if sim ~= nil then
    media_drive.attach(
        sim.define("behavior", "lunatic/tfs:" .. content.id, { prototype = content.id })
    )
end

return content
