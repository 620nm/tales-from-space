-- What a process machine takes its feed from by pipe: the run its inlet port
-- opens into, whether a length of pipe or a pump's own port is joined there.
-- These machines all face east, so `back` is the west port and `inverted`,
-- which swaps inlet and outlet, makes it the other one.
local inlet = {}

-- The run at the inlet; nil with nothing joined.
function inlet.run(machine: Handle, inverted: boolean): MatterOwner?
    return machine:matter_port(if inverted then "front" else "back")
end

return inlet
