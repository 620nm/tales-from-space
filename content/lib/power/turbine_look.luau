local turbine = require("@lib/power/turbine")
local record_lib = require("@lib/power/turbine_record")
local steam_stages = require("@lib/power/steam_turbine_stages")
local turbine_layers = require("@lib/power/turbine_layers")

-- Reads a turbine line and dresses its sections: the inlet's gauge, the
-- core's screen and lamps, the exhaust's rotor. Each section looks after its
-- own picture, so one left standing by a blast blanks itself. What each
-- reading shows is lib/power/turbine_layers.luau.
local turbine_look = {}

-- How often a section looks. A look that changes nothing leaves no row on
-- the round record: the engine drops a stack already worn
-- (its docs/construction/signs.md).
local LOOK_SECONDS = 1
-- Looks a shortage stays on the fifth lamp. An overloaded network drops its
-- loads for a pass and counts none of them (the engine's docs/power/pass.md),
-- so it reads short and idle by turns, 2 s each.
local SHORT_LOOKS = 4
-- Yellow from this share of the rated temperature up to the whole of it.
local NEAR_LIMIT_SHARE = 0.9
-- Blinking red from this share of the damage that destroys the rotor.
local NEAR_DESTRUCTION_SHARE = 0.8

type HeatReading = { state: turbine_layers.HeatState, damage: number }

-- The one answer about heat the lamps and the rotor's color share: what it
-- is doing, and the damage done, 0 sound to 1 destroyed. It reads the wear
-- the turns keep (`wear`, steam_turbine_turns), which moves only while the
-- rotor runs.
local function read_heat(core: Handle, record: record_lib.RunRecord, running: boolean): HeatReading
    local damage = 1 - record_lib.integrity(record.damage) / 100
    local reading: HeatReading = { state = "nominal", damage = damage }
    if not running then
        return reading
    end
    local intake_k = record_lib.intake_k((turbine.ends(core)))
    local _, max_k = record_lib.ratings(core)
    if intake_k > max_k then
        reading.state = if damage >= NEAR_DESTRUCTION_SHARE then "near_destruction" else "damaging"
    elseif intake_k >= NEAR_LIMIT_SHARE * max_k then
        reading.state = "near_limit"
    elseif damage > 0 then
        reading.state = "recovering"
    end
    return reading
end

-- The tile's gas pressure, or nil where it is blocked: a shut door, a
-- wall or the map's edge, which hold no gas to read, or no room left for gas.
local function open_kpa(tile: TileAddress?): number?
    if tile == nil then
        return nil
    end
    local door = sim.door.at(tile)
    if door ~= nil and not door.open then
        return nil
    end
    local reading = sim.matter_read(tile.matter)
    if reading == nil or reading.headspace_l <= 0 then
        return nil
    end
    return reading.pressure_kpa
end

-- The shaft speed `kpa` at the inlet could make on this line's parts, with
-- nothing ahead of it: no back-pressure, no valve, no switch.
local function inlet_rpm(core: Handle, kpa: number?): number
    if kpa == nil then
        return 0
    end
    local compressor, outlet = turbine.ends(core)
    local first = record_lib.efficiency(compressor)
    local second = record_lib.efficiency(core)
    local third = record_lib.efficiency(outlet)
    return steam_stages.pressure_rpm(kpa, first, second, third, record_lib.PASS_SECONDS)
end

-- The core whose whole line `section` belongs to; nil for a line that is not
-- linked, or has a panel open.
local function line_core(section: Handle): Handle?
    local core = turbine.core_of(section)
    if core == nil or core.state == turbine.OPEN or not record_lib.linked(core) then
        return nil
    end
    return core
end

local function read_line(core: Handle): turbine_layers.LineReading
    local bus = sim.flow.bus(core)
    local record = record_lib.read(core)
    local running = record.active and not record_lib.stalled(core, record)
    local compressor, outlet = turbine.ends(core)
    local inlet_kpa = if compressor ~= nil
        then open_kpa(turbine.along(compressor, -1))
        else nil
    local link = sim.link_state(core)
    return {
        networked = link ~= nil and link.state == "online",
        -- The code knows no rotor lock: the run switch is what lets it turn.
        unlocked = running,
        inlet_kpa = inlet_kpa,
        outlet_kpa = if outlet ~= nil then open_kpa(turbine.along(outlet, 1)) else nil,
        inlet_rpm = inlet_rpm(core, inlet_kpa),
        heat = read_heat(core, record, running).state,
        power_w = if running then record.power_w else 0,
        bus = bus,
        short = turbine_layers.falls_short(bus),
    }
end

local NOTHING: turbine_layers.LayerStack = { layers = {}, colors = {} }

local function inlet_stack(section: Handle, facing: string): turbine_layers.LayerStack
    local core = line_core(section)
    if core == nil then
        return NOTHING
    end
    local max_rpm = record_lib.ratings(core)
    local rpm = inlet_rpm(core, open_kpa(turbine.along(section, -1)))
    return turbine_layers.inlet_stack(facing, turbine_layers.needle_frame(rpm, max_rpm))
end

-- The shut picture has a cold, still rotor in it, so only a turning or a
-- reddened one needs its layer there; a running exhaust always does.
local function rotor_stack(section: Handle, facing: string): turbine_layers.LayerStack
    local core = line_core(section)
    local speed: turbine_layers.RotorSpeed = "still"
    local damage = 0
    if core ~= nil then
        local record = record_lib.read(core)
        local running = record.active and not record_lib.stalled(core, record)
        local max_rpm = record_lib.ratings(core)
        speed = turbine_layers.rotor_speed(if running then record.rpm else 0, max_rpm)
        damage = read_heat(core, record, running).damage
    end
    local stack = turbine_layers.rotor_stack(facing, speed, damage)
    if section.state == turbine.CLOSED and speed == "still" and #stack.colors == 0 then
        return NOTHING
    end
    return stack
end

-- Dresses one section for what it reads now; answers the looks a core's
-- shortage still has to show.
local function paint(section: Handle, short_looks: number): number
    local facing = section.facing
    local stack = NOTHING
    local left = 0
    if facing ~= nil and section.state ~= turbine.OPEN then
        if turbine.is_core(section) then
            local core = line_core(section)
            local line = if core ~= nil then read_line(core) else nil
            if line ~= nil and line.power_w > 0 then
                left = if line.short then SHORT_LOOKS else short_looks - 1
                line.short = left > 0
            end
            stack = turbine_layers.core_stack(facing, line)
        elseif turbine.is_inlet(section) then
            stack = inlet_stack(section, facing)
        else
            stack = rotor_stack(section, facing)
        end
    end
    sim.appearance.set_layers({ subject = section, layers = stack.layers, colors = stack.colors })
    return left
end

-- `entity.initialize.done` on every section: it looks for as long as it
-- stands.
function turbine_look.on_section_initialized(ev: EntityInitializeDonePayload): ()
    local section = ev.entity
    if not section.alive then
        return
    end
    sim.spawn_task(section, function()
        local short_looks = 0
        while section.alive do
            short_looks = paint(section, short_looks)
            sim.sleep(LOOK_SECONDS)
        end
    end)
end

-- `structure.changed` on every section: its base picture changed, so its
-- layers follow at once. An opened section wears nothing.
function turbine_look.on_section_changed(ev: StructureChangedPayload): ()
    local section = ev.structure
    if ev.previous ~= ev.state and section.alive then
        paint(section, 0)
    end
end

return turbine_look
