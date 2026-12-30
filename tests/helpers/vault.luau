-- The shipped workshop, driven from the builder's hands and rendered panels.
local controls = require("@helpers/ui_controls")

local CHANNEL = "matter_vault"

local function workshop(): number
    t.world_file("matter_vault.ron", 0, "free_build")
    local player = t.join()
    t.run_seconds(2.25)
    local x, y = t.pos(player)
    assert(x == 7 and y == 5 and t.worn(player).id == "id_engineering", "engineer at the workbench")
    return player
end

local function click(player: number, x: number, y: number, id: string): ()
    local target = assert(t.target_at(player, x, y, id), id .. " is visible")
    t.click(player, x, y, target)
    t.run_ticks(3)
end

local function feed(player: number, x: number, machine: string, destination: number?): ()
    local stack = assert(t.target_at(player, x, 5, "metal"), "metal on the delivery mark")
    assert(t.stack_count(stack) == 30, "a full stack goes in")
    click(player, x, 5, "metal")
    assert(t.hands(player).held == "metal", "picked up the stack")
    click(player, destination or x, 6, machine)
    for _, fault in t.script_errors() do
        error(fault.file .. " " .. fault.why)
    end
    assert(t.hands(player).held == nil and t.item_at(x, 5, "metal") == nil, machine .. " took the stack")
end

local function press(player: number, suffix: string, channel: string?): ()
    local scope = assert(t.ui_document(player, channel or CHANNEL), "open machine document")
    controls.press(player, suffix, nil, scope)
    t.run_ticks(3)
end

local function view(player: number): controls.Record
    local document = controls.record(assert(t.ui(player, CHANNEL), "materials panel open"))
    return controls.record(document.data)
end

local function close(player: number): ()
    for _, channel in { CHANNEL, "protolathe" } do
        if t.ui_document(player, channel) ~= nil then
            t.ui_close(player, channel)
            t.tick()
        end
    end
end

local function open(player: number, x: number, y: number, id: string): controls.Record
    close(player)
    assert(t.hands(player).held == nil, "empty hand for " .. id)
    click(player, x, y, id)
    if id == "protolathe" then
        press(player, "/materials", "protolathe")
    end
    local panel = view(player)
    assert(panel.role == id, "materials panel belongs to " .. id)
    return panel
end

local function metal(panel: controls.Record): controls.Record
    for _, row in controls.rows(panel.materials) do
        if row.id == "metal" then
            return row
        end
    end
    error("metal row absent")
end

local function totals(panel: controls.Record, here: number, left: number, right: number): ()
    local row = metal(panel)
    assert(panel.connected == true, "the appliance joined the vault over the outlet wire")
    assert(row.local_count == here, `expected {here} local sheets, saw {tostring(row.local_count)}`)
    assert(row.vault_count == left + right, "vault total matches both banks")
    assert(panel.left == left and panel.right == right, `expected {left} west and {right} east`)
end

-- Observe each play as it starts and step just past its own completion tick.
local function stroke(lift: SpecObservedTarget, state: string, seconds: number): SpecRigPlay
    for _ = 1, 8 * t.tick_hz() do
        local play = t.rig_play(lift)
        if play ~= nil then
            assert(play.state == state, `expected {state}, saw {tostring(play.state)}`)
            assert(math.abs(play.total_ms - seconds * 1000) < 1, state .. " runs at stock speed")
            t.run_ticks(play.end_tick - t.now() + 1)
            return play
        end
        t.tick()
    end
    error("conveyor never started " .. state)
end

return {
    start = workshop,
    click = click,
    feed = feed,
    press = press,
    view = view,
    close = close,
    open = open,
    metal = metal,
    totals = totals,
    stroke = stroke,
}
