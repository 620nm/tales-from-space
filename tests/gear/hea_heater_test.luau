local ui_controls = require("@helpers/ui_controls")

-- Body heat and the HEA suit's heater: Mars-cold air harms a bare body and
-- not a suited one; the heater draws more in colder air and nothing in a warm
-- room, and the wearer's readout counts the cell down until it is flat.
type Gear = { status: string, charge: number, watts: number, seconds_left: number?, core_c: number }

-- Open ground under a sky of breathable air at one atmosphere and `kelvin`:
-- the outdoor air is kept at its own temperature, so no floor warms it.
local MAP = [==[(
    name: "heater bench", needs: ["gravity"],
    environment: (kind: Exact(terrestrial), surface_temperature_k: Exact(259.15), atmosphere: Exact(true), atmosphere_blend: Some("air")),
    legend: { 'e': (composition: (substrate: Named("ground"))), '_': (composition: ()) },
    levels: [
        (
            rows: ["eeeeee", "eeeeee", "eeeeee", "eeeeee"],
            structures: [(1, 1, "player_spawn")],
            items: [(1, 1, "hea_suit")],
        ),
    ],
    roof: ["______", "______", "______", "______"],
    blends: { "air": (rows: [("o2", %.3f), ("n2", %.3f)], temperature_k: %.2f, amount: per_m3) },
)]==]

local function room(kelvin: number): string
    local mol_per_m3 = 101325 / (8.314 * kelvin)
    return string.format(MAP, 0.21 * mol_per_m3, 0.79 * mol_per_m3, kelvin)
end

local function enter(kelvin: number, suited: boolean): number
    t.world(room(kelvin), 7, "free_build")
    local p = t.join()
    t.run_ticks(3)
    if suited then
        t.click(p, 1, 1, assert(t.target_at(p, 1, 1, "hea_suit")))
        t.run_ticks(2)
        t.equip(p)
        t.run_ticks(2)
        assert(t.worn(p).suit == "hea_suit", "the suit is on")
    end
    return p
end

local function gear(p: number): Gear
    local data = ui_controls.record(ui_controls.record(t.ui(p, "gear")).data)
    local row = ui_controls.record(data.gear)
    return {
        status = ui_controls.text(row.status),
        charge = ui_controls.number(row.charge),
        watts = if row.watts ~= nil then ui_controls.number(row.watts) else 0,
        seconds_left = if row.seconds_left ~= nil then ui_controls.number(row.seconds_left) else nil,
        core_c = ui_controls.number(row.core_c),
    }
end

local function burn(p: number): number
    return ui_controls.number(ui_controls.record(t.health(p)).burn)
end

-- ---- a bare body ----
local bare = enter(210, false)
t.run_seconds(120)
local bare_burn = burn(bare)
assert(bare_burn > 5, "Mars air burns a bare body: " .. bare_burn)
local bare_core = assert(assert(t.body(bare)).properties.core_temperature_k)
assert(bare_core > 245 and bare_core < 251, "shivering slows the core's fall: " .. bare_core)

-- ---- a suited one, and what it costs ----
local cold = enter(210, true)
t.run_seconds(120)
local mars = gear(cold)
assert(burn(cold) == 0, "the suit keeps it whole: " .. burn(cold))
assert(mars.status == "on" and mars.core_c > 25, "warm inside: " .. mars.core_c)
assert(mars.watts > 20 and mars.watts < 80, "for tens of watts: " .. mars.watts)
assert(mars.charge < 1, "out of its cell")
local before = assert(mars.seconds_left, "with a time left")
t.run_seconds(30)
local after = assert(gear(cold).seconds_left, "still counting")
assert(after < before, "counting down: " .. before .. " to " .. after)

local chilly = enter(250, true)
t.run_seconds(120)
local mild = gear(chilly)
assert(mild.watts > 0 and mild.watts < mars.watts, "milder air costs less: " .. mild.watts)

-- ---- a warm room ----
local warm = enter(293.15, true)
t.run_seconds(60)
local idle = gear(warm)
assert(idle.status == "off" and idle.seconds_left == nil, "idle in a warm room")
assert(idle.charge == 1, "at no cost: " .. idle.charge)
assert(idle.core_c > 34, "the body holds itself: " .. idle.core_c)

-- ---- air hotter than the body: it cannot cool ----
local hot = enter(330, true)
t.run_seconds(60)
assert(gear(hot).charge == 1, "nothing spent on heat")
t.unequip(hot, "suit")
t.run_ticks(3)
assert(ui_controls.record(ui_controls.record(t.ui(hot, "gear")).data).gear == nil, "off the body, no readout")
assert(#t.script_errors() == 0, "no handler failed")
