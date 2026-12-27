-- Both hatches serve the same basin and furnace. Sum all columns so
-- leveling between neighboring cells cannot look like pumping.
local conduit_matter = require("@helpers/conduit_matter")
local controls = require("@helpers/ui_controls")

local rig = {}

function rig.sea_liters(): number
    local liters = 0
    for y = 0, 6 do
        for x = 3, 16 do
            local pool = t.room_liquid(x, y, -3)
            if pool then
                liters += pool.tholin_slurry or 0
            end
        end
    end
    return liters
end

local function in_line(): number
    return assert(conduit_matter.liquid(6, 4, "l3", 0)).tholin_slurry or 0
end

local function panel(player: number): controls.Record
    return controls.record(controls.state(player, "intake").data)
end

-- When both crew are at the controls one starts the machine, the other
-- shuts it down. Both see the switch change on their own panels.
local function check_switch(player: number, peer: number?, running: boolean): ()
    t.run_seconds(0.6)
    assert(panel(player).on == running, "operator sees the motor change")
    if peer then
        assert(panel(peer).on == running, "second operator sees the same motor state")
    end
end

function rig.draw(player: number, peer: number?): ()
    assert(in_line() == 0, "the feed pipe starts dry")
    for _, service in { 1, 5, 9 } do
        controls.press(player, "/service/" .. service, nil, assert(t.ui_document(player, "intake")))
        t.run_seconds(0.6)
        local settings = panel(player)
        assert(settings.service == service and settings.rate_lps == 10)
        controls.script_action(player, "start", "intake")
        if peer and service == 1 then
            -- Another reader can be the first one to notice a feed change
            -- between the furnace's half-second passes.
            t.tick()
            t.click(player, 7, 4, assert(t.target_at(player, 7, 4, "pyrolyzer")))
        end
        check_switch(player, peer, true)
        local before, piped = rig.sea_liters(), in_line()
        t.run_seconds(1)
        local drawn = before - rig.sea_liters()
        assert(math.abs(drawn - 10 * service) < 0.1, `service {service} drew {drawn} L in one second`)
        assert(math.abs(in_line() - piped - drawn) < 0.01, `all {drawn} L reach the upper pipe as cold slurry`)
        controls.script_action(peer or player, "shutdown", "intake")
        check_switch(player, peer, false)
    end
    local line_k = assert(conduit_matter.temperature(6, 4, "l3", 0))
    assert(math.abs(line_k - 200) < 2, `the slurry chills the initially warm inlet to {line_k} K`)
    assert(not assert(conduit_matter.gas(6, 4, "l3", 0)).tholin_slurry, "the feed has no vapor phase")
end

return rig
