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

local function solids(id: string): number
    local row = assert(t.vessel_at(7, 4, "pyrolyzer")).contents[id]
    return if row then row.solid or 0 else 0
end

local function pellets(): number
    local count = 0
    for _, id in t.items_at(7, 4, 0) do
        if id == "resin_pellet" then
            count += 1
        end
    end
    return count
end

-- Run the same feed to the coke limit, service it with the rig's beaker
-- and restart with the separator still on.
function rig.maintain(tech: number): ()
    local function click(y: number, proto: string): SpecObservedTarget
        local target = assert(t.target_at(tech, 7, y, proto), "can reach " .. proto)
        t.click(tech, 7, y, target)
        t.run_seconds(0.6)
        return target
    end

    local function display(): controls.Record
        return controls.record(controls.state(tech).data)
    end

    click(4, "pyrolyzer")
    controls.toggle(tech, "on")
    for _ = 1, 40 do
        t.run_seconds(10)
        if display().status == "drawer_full" then
            break
        end
    end
    local soot = solids("carbon")
    local resin = solids("polymer_resin") + 0.1 * pellets()
    assert(display().status == "drawer_full" and math.abs(soot - 5) < 1e-5, `cutout with {soot} mol carbon`)
    assert(math.abs(resin - 2.5) < 1e-5, `{resin} mol resin including the first press`)
    assert(display().hot_spot_k == 75, "heat at the cutout")

    controls.toggle(tech, "on")
    t.run_seconds(2)
    for _ = 1, 3 do
        controls.script_action(tech, "take_pellets")
        t.run_seconds(0.8)
    end
    local count = pellets()
    assert(count >= 24 and math.abs(0.1 * count + solids("polymer_resin") - resin) < 1e-6, `pressed {count} pellets`)
    local cup = click(5, "beaker")
    assert(t.hands(tech).held == "beaker")
    click(4, "pyrolyzer")
    assert(t.hands(tech).held == nil and assert(t.structure_at(7, 4)).state == "open_beaker")
    if not t.ui_document(tech) then
        click(4, "pyrolyzer")
    end
    controls.script_action(tech, "rake")
    t.run_seconds(1)
    local recovered = assert(t.contents(cup)).carbon or 0
    assert(math.abs(recovered - soot) < 1e-6 and solids("carbon") == 0, `recovered {recovered} mol carbon in the beaker`)
    assert(display().hot_spot_k == 0 and assert(t.holder_k(cup)) < 330)
    controls.toggle(tech, "on")
    t.run_seconds(20)
    assert(solids("carbon") > 0.1 and solids("polymer_resin") > 0.1, "slurry continues from the same line")
end

return rig
