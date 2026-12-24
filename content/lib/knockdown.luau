-- Puts a body on the floor for a time. tg's paralysis is this pack's knockdown
-- hold too (content/lib/fall.luau).
local knockdown = {}
local HOLD = "knockdown"
-- The plans that declare that hold. Asking it of another, such as a ghost or a
-- devil, is an error that ends the event for everyone in it.
local FALLS: { [string]: boolean } = { human = true, android = true, android_shell = true }
table.freeze(FALLS)

function knockdown.floor(body: Handle, seconds: number): ()
    local read = sim.body.read(body)
    if read and FALLS[read.plan] then
        body:hold_posture(HOLD, seconds)
    end
end

return table.freeze(knockdown)
