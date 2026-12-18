local bench = require("@helpers/liquid_bench")
local conduit_matter = require("@helpers/conduit_matter")
local scrubber_window = require("@helpers/scrubber_window")

-- A sump pump takes a deck bone dry over its reach, film and all, bills by
-- active pumping volume (400 W per wet tile at stock 10 L/s of 50, dropping
-- to 25 W standby once dry), stops at a full line and leaves gas and beads
-- alone.
local RING = {
    { x = 4, y = 3 },
    { x = 3, y = 3 },
    { x = 5, y = 3 },
    { x = 4, y = 2 },
    { x = 4, y = 4 },
    { x = 3, y = 2 },
    { x = 5, y = 2 },
    { x = 3, y = 4 },
    { x = 5, y = 4 },
}
local BEYOND = { x = 6, y = 2 }
local APC = { x = 6, y = 3 }

local function room(gravity: string, liters: number?): number
    local depth = liters or 2
    local pools = {}
    for _, tile in RING do
        pools[#pools + 1] = { x = tile.x, y = tile.y, liters = depth }
    end
    pools[#pools + 1] = { x = BEYOND.x, y = BEYOND.y, liters = depth }
    return bench.world({
        environment = gravity,
        rows = {
            "#########",
            "#.......#",
            "#.......#",
            "#......g#",
            "#.......#",
            "#.......#",
            "#########",
        },
        structures = `(5, 3, "player_spawn"), ({APC.x}, {APC.y}, "apc"), (4, 3, "sump_pump", "pumping", \{"pipe": "west"})`,
        run = { { x = 3, y = 3 } },
        cables = {
            { x = 4, y = 3, channel = "l1" },
            { x = 5, y = 3, channel = "l1" },
            { x = 6, y = 3, channel = "l1" },
            { x = 6, y = 3, channel = "l2" },
            { x = 7, y = 3, channel = "l2" },
        },
        pools = pools,
    })
end

-- Moles of a gas over the whole room, however it has shifted between tiles.
local function room_air(id: string): number
    local total = 0
    for x = 1, 7 do
        for y = 1, 5 do
            local gas = t.room_gas(x, y)
            total += (gas and gas[id]) or 0
        end
    end
    return total
end

-- Two liters a tile, under the film: a passive mouth could not touch them.
-- Once bone dry, the pump drops to 25 W standby.
for _, service in { 1, 5, 9 } do
    local p = room(bench.ONE_G, 2)
    local gas_before = assert(conduit_matter.gas(3, 3))
    local room_before: { [string]: number } = { o2 = room_air("o2"), n2 = room_air("n2") }
    t.click(p, 4, 3, assert(t.target_at(p, 4, 3, "sump_pump")))
    t.tick()
    scrubber_window.press(p, "service", tostring(service))
    t.run_seconds(3)

    for index, tile in RING do
        local left = bench.standing(tile.x, tile.y)
        if index <= service then
            assert(left < 1e-6, `reach {service} dries ({tile.x}, {tile.y}): {left} L`)
        else
            assert(left > 1.9, `reach {service} leaves ({tile.x}, {tile.y}): {left} L`)
        end
    end
    assert(bench.standing(BEYOND.x, BEYOND.y) > 1.9, "nothing past the ring")

    -- Let the next 2 s electrical window average four bone-dry atmos passes.
    t.run_seconds(1.5)
    local idle_w = assert(t.ports_at(APC.x, APC.y, "power")).channels["l1"].out_w
    assert(math.abs(idle_w - 25.0) < 1.0, `dry reach {service} bills 25 W standby, got {idle_w}`)

    local gas_after = assert(conduit_matter.gas(3, 3))
    for _, id in { "o2", "n2" } do
        assert(
            math.abs((gas_after[id] or 0) - (gas_before[id] or 0)) < 1e-6,
            `no {id} goes down the pump`
        )
        local room_after = room_air(id)
        assert(
            math.abs(room_after - room_before[id]) < 0.05,
            `the room keeps its {id}: {room_after}`
        )
    end
end

-- While actively pumping 10 L/s across `service` flooded tiles (40 L/tile
-- keeps every ring tile wet across the first 2 s window under the 256.5 L run
-- ceiling), the pump bills 400 W per wet tile.
for _, service in { 1, 5, 9 } do
    local p = room(bench.ONE_G, 40)
    t.click(p, 4, 3, assert(t.target_at(p, 4, 3, "sump_pump")))
    t.tick()
    scrubber_window.press(p, "service", tostring(service))
    t.run_seconds(2.2)

    local billed = assert(t.ports_at(APC.x, APC.y, "power")).channels["l1"].out_w
    local owed = 400 * service
    assert(
        math.abs(billed - owed) < owed * 0.05,
        `active reach {service} bills {owed} W, got {billed}`
    )
end

-- With `kit` the pump is still a fitting at (1, 1) and a wrench lies underfoot.
local function strip(gravity: string, liters: number, kit: boolean?): number
    local pools = {}
    for x = 1, 4 do
        table.insert(pools, { x = x, y = 1, liters = liters })
    end
    local pump = ', (1, 1, "sump_pump", "pumping", {"pipe": "north"})'
    return bench.world({
        environment = gravity,
        rows = { "######", "#..g.#", "######" },
        structures = '(2, 1, "player_spawn"), (4, 1, "apc")' .. (if kit then "" else pump),
        items = if kit then '(1, 1, "sump_pump_fitting"), (2, 1, "wrench")' else nil,
        run = { { x = 1, y = 0 } },
        cables = {
            { x = 1, y = 1, channel = "l1" },
            { x = 2, y = 1, channel = "l1" },
            { x = 3, y = 1, channel = "l1" },
            { x = 4, y = 1, channel = "l1" },
            { x = 3, y = 1, channel = "l2" },
            { x = 4, y = 1, channel = "l2" },
        },
        pools = pools,
    })
end

-- Three hundred liters and a port with a length: 256.5 L fills the line.
local p = strip(bench.ONE_G, 75)
t.run_seconds(40)
local left = 0
for x = 1, 4 do
    left += bench.standing(x, 1)
end
assert(math.abs(left - 43.5) < 3, `a full line stops the pump, {left} L left`)
assert(assert(t.structure_at(1, 1)).state == "fault", "and the fault lamp comes on")
t.click(p, 1, 1, assert(t.target_at(p, 1, 1, "sump_pump")))
t.tick()
assert(scrubber_window.value(p, "blocked") == "fill", "and the panel says why")
local offered: { [string]: boolean } = {}
for _, key in ipairs(scrubber_window.row(p, "filter").options) do
    offered[key] = true
end
assert(offered.water, "its roster is the liquids")
assert(scrubber_window.live(p).floor_kpa == nil, "and it has no gas floor")

-- Without weight it is not a deck's water to take.
strip(bench.ZERO_G, 10)
t.run_seconds(5)
assert(bench.standing(1, 1) > 9.9, "beads float past the pump")
assert(assert(t.structure_at(1, 1)).state == "off", "and it has nothing to do")

-- Wrenched down from its fitting it joins the run and pumps once switched on.
-- A wrench will not lift a running pump: the full line holds it at its fault
-- lamp, and off the switch it comes up as a fitting.
p = strip(bench.ONE_G, 75, true)
t.click(p, 2, 1, assert(t.target_at(p, 2, 1, "wrench")))
t.run_ticks(2)
assert(t.hands(p).held == "wrench", "wrench in hand")
t.click(p, 1, 1, assert(t.target_at(p, 1, 1, "sump_pump_fitting")))
t.run_seconds(2.5)
local built = t.structure_at(1, 1)
assert(built and built.id == "sump_pump", "the fitting becomes a pump")
assert(t.count_items("sump_pump_fitting") == 0, "and is spent into it")

t.swap_hands(p)
t.click(p, 1, 1, assert(t.target_at(p, 1, 1, "sump_pump")))
t.tick()
scrubber_window.press(p, "on")
t.ui_close(p)
t.run_seconds(45)
assert(assert(t.structure_at(1, 1)).state == "fault", "a built pump fills its line")

t.swap_hands(p)
t.click(p, 1, 1, assert(t.target_at(p, 1, 1, "sump_pump")))
t.run_seconds(2.5)
built = t.structure_at(1, 1)
assert(built and built.id == "sump_pump", "a wrench leaves a running pump alone")
assert(t.count_items("sump_pump_fitting") == 0, "and no fitting comes up")

t.swap_hands(p)
t.click(p, 1, 1, assert(t.target_at(p, 1, 1, "sump_pump")))
t.tick()
scrubber_window.press(p, "on")
t.ui_close(p)
t.run_seconds(1)
assert(assert(t.structure_at(1, 1)).state == "off", "switched off")

t.swap_hands(p)
t.click(p, 1, 1, assert(t.target_at(p, 1, 1, "sump_pump")))
t.run_seconds(2.5)
assert(
    t.structure_at(1, 1) == nil and t.count_items("sump_pump_fitting") == 1,
    "a wrench brings the fitting back"
)
