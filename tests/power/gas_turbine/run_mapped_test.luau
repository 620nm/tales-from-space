local ui_controls = require("@helpers/ui_controls")

-- A gas turbine mapped running (the core rotor's `running` placement knob):
-- the line links as it stands up and its first run starts with no hand on a
-- console, while the same line mapped without the knob stays shut. The
-- running line keeps turning past its first passes, so the start was a
-- real run, not a state painted on at boot. Mixed-phase and condensed-only
-- lines pin gas-only arithmetic and energy chunking; deleting a live core
-- proves its orphaned ends close.
t.world(
    [==[(
    name: "turbine hall",
    environment: (gravity_m_s2: Exact(9.80665)),
    legend: {
        '.': (composition: (components: [(component: "station_base")])),
        '#': (composition: (components: [(component: "station_base"), (component: "reinforced_wall")])),
        'r': (composition: (components: [(component: "station_base"), (component: "reinforcement")])),
    },
    levels: [
        (
            rows: [
                "#######",
                "#.....#",
                "#######",
                "#.....#",
                "#######",
                "#r....#",
                "#######",
                "#r....#",
                "#######",
            ],
            structures: [
                (5, 3, "player_spawn"),
                (2, 1, "inlet_compressor", "closed", { "dir": "east" }),
                (3, 1, "core_rotor", "closed", { "dir": "east", "running": true }),
                (4, 1, "turbine_outlet", "closed", { "dir": "east" }),
                (2, 3, "inlet_compressor", "closed", { "dir": "east" }),
                (3, 3, "core_rotor", "closed", { "dir": "east" }),
                (4, 3, "turbine_outlet", "closed", { "dir": "east" }),
                (2, 5, "inlet_compressor", "closed", { "dir": "east" }),
                (3, 5, "core_rotor", "closed", { "dir": "east", "running": true }),
                (4, 5, "turbine_outlet", "closed", { "dir": "east" }),
                (2, 7, "inlet_compressor", "closed", { "dir": "east" }),
                (3, 7, "core_rotor", "closed", { "dir": "east", "running": true }),
                (4, 7, "turbine_outlet", "closed", { "dir": "east" }),
            ],
            painted: [
                (1, 1, "hot_mixed"), (5, 1, "room_air"), (1, 3, "room_air"), (5, 3, "room_air"),
                (1, 5, "hot_mixed"), (1, 7, "condensed_hot"),
            ],
        ),
    ],
    blends: {
        "room_air": (rows: [("n2", 32.9), ("o2", 8.7)], temperature_k: 293.15, amount: per_m3),
        "hot_mixed": (
            rows: [("n2", 50000.0), ("iron", 10000.0)],
            temperature_k: 300000.0,
            amount: total
        ),
        "condensed_hot": (rows: [("iron", 10000.0)], temperature_k: 300000.0, amount: total),
    },
)]==],
    0
)

local _ = t.join()
t.tick()

local function line_in(y: number, state: string): boolean
    for x = 2, 4 do
        if assert(t.structure_at(x, y), "a section stands at " .. x .. "," .. y).state ~= state then
            return false
        end
    end
    return true
end

t.run_seconds(0.5)
assert(line_in(1, "running"), "the line mapped running turns from the start")
assert(line_in(3, "closed"), "the line mapped without the knob stays shut")
assert(line_in(5, "running"), "the mixed-phase line starts")
assert(line_in(7, "running"), "the condensed-only line starts")

local function stage(x: number, y: number, id: string): SpecMatterVessel
    return assert(t.vessel_at(x, y, id), "the section has a matter reading")
end

local function heat_at(x: number, y: number): { any }
    local rows = {}
    for _, row in ipairs(t.ledger_rows("heated")) do
        local at = row.pos
        if at ~= nil and at[1] == x and at[2] == y then
            table.insert(rows, row)
        end
    end
    return rows
end

local function moved_to(x: number, y: number): { any }
    local rows = {}
    for _, row in ipairs(t.ledger_rows("matter_moved")) do
        local at = row.pos
        if at ~= nil and at[1] == x and at[2] == y then
            table.insert(rows, row)
        end
    end
    return rows
end

local function output_at(x: number, y: number): { any }
    local rows = {}
    for _, row in ipairs(t.ledger_rows("source_output_set")) do
        local at = row.pos
        if at ~= nil and at[1] == x and at[2] == y then
            table.insert(rows, row)
        end
    end
    return rows
end

local function finite(value: number): boolean
    return value == value and math.abs(value) ~= math.huge
end

-- The intake holds 50 000 mol of nitrogen at 300 000 K (cv = 20) beside
-- hot iron. Cold solid iron in the compressor must not blunt gas work.
assert(
    t.foul_vessel(2, 5, "iron", "solid", 120000, 2.7),
    "the compressor accepts its cold solid precondition"
)
t.run_seconds(1.4)
local output = stage(2, 5, "inlet_compressor")
assert(output.moles > 0, "the compressor holds condensed matter")
assert(output.gas_heat_capacity_j_per_k == 0, "but no gas heat capacity")
assert(math.abs(output.temp_k - 2.7) < 1e-9, "at the seeded temperature")
assert(
    output.headspace_l > 0 and output.headspace_l < output.volume_l * 0.25,
    "which leaves a near-full holder with some gas headspace"
)
local input_kpa = assert(t.room_pressure(1, 5))
local input_k = assert(t.room_temperature(1, 5))
local input_gas = assert(t.room_gas(1, 5)).n2

-- The first intake-to-compressor transfer adds over 1 MJ. It yields between
-- calls; their sum is tg's work-derived heat from the measured gas pressure,
-- temperature and headspace, never the condensed iron.
assert(input_gas > 0, "the intake pins a real gas parcel beside its iron")
local gas_headspace = input_gas * 8.31 * input_k / input_kpa
local pumped = math.min(input_kpa * 0.5 * output.headspace_l / (input_k * 8.31), input_gas)
local parcel_kpa = pumped * 8.31 * input_k / gas_headspace
local output_kpa = math.max(output.pressure_kpa, 0.01)
local rounded = math.floor(pumped / 1e-4 + 0.5) * 1e-4
local work = rounded
    * 8.31
    * input_k
    * math.log(gas_headspace * parcel_kpa / (output.headspace_l * output_kpa))
    * 0.01
local expected = work * 0.005
local expected_chunks = math.ceil(math.abs(expected) / 1e6)
assert(expected_chunks >= 2, "the first transfer needs more than one 1 MJ call")
for _ = 1, 4 * t.tick_hz() do
    if #heat_at(2, 5) >= expected_chunks then
        break
    end
    t.run_ticks(1)
end
local chunks = heat_at(2, 5)
local chunk_ticks = {}
for _, row in ipairs(chunks) do
    table.insert(chunk_ticks, tostring(row.tick))
end
assert(
    #chunks == expected_chunks,
    string.format(
        "every yielded energy segment lands before the next pass: %g vs %g; errors=%g; ticks=%s; intake moves=%g; rotor moves=%g",
        #chunks,
        expected_chunks,
        #t.script_errors(),
        table.concat(chunk_ticks, ","),
        #moved_to(2, 5),
        #moved_to(3, 5)
    )
)
local total = 0
for _, row in ipairs(chunks) do
    local joules = ui_controls.number(row.joules)
    assert(math.abs(joules) <= 1e6, "no energy call exceeds 1 MJ")
    total += joules
end
for _ = 1, 4 * t.tick_hz() do
    if #moved_to(3, 5) >= 1 then
        break
    end
    t.run_ticks(1)
end
local moved = moved_to(2, 5)
assert(#moved == 1, "the first pass has one intake-to-compressor transfer")
local downstream = moved_to(3, 5)
assert(#downstream == 1, "the compressor's parcel reaches the rotor once")
for _, row in ipairs(chunks) do
    assert(
        row.seq < downstream[1].seq,
        "all intake heat lands before the rotor moves the parcel"
    )
end
local actual_moles = ui_controls.number(moved[1].moles)
assert(
    math.abs(actual_moles - pumped) <= 1e-4 + pumped * 1e-9,
    string.format("the transfer uses gas moles and headspace: %g vs %g", actual_moles, pumped)
)
assert(
    math.abs(total - expected) <= math.max(math.abs(expected) * 0.05, 1e-6),
    string.format(
        "the gas-only chunks preserve the full work: %g vs %g; kpa=%g K=%g gas=%g headspace=%g pumped=%g parcel=%g",
        total,
        expected,
        input_kpa,
        input_k,
        input_gas,
        gas_headspace,
        pumped,
        parcel_kpa
    )
)

-- The other intake is hot iron with no gas; it cannot drive work or heat.
assert(assert(t.room_temperature(1, 7)) > 0, "the condensed-only intake has a temperature")
assert(next(t.room_gas(1, 7) or {}) == nil, "and holds no gas")

-- Past a few passes (one every 2 s), the run is still turning: its rotor's
-- checks found the line whole and powered rather than halting it.
t.run_seconds(6)
assert(line_in(1, "running"), "the mapped run keeps turning past its first passes")
assert(line_in(3, "closed"), "the unmapped line never started")
assert(line_in(5, "running"), "the mixed-phase line keeps turning")
assert(line_in(7, "running"), "condensed matter alone neither works nor wrecks the line")
assert(#heat_at(2, 7) == 0, "a zero-gas intake adds no energy")
local near_full_output = output_at(3, 5)
assert(#near_full_output > 0, "the near-full holder reaches an output pass")
local near_full_turned = false
for _, row in ipairs(near_full_output) do
    local watts = ui_controls.number(row.watts)
    assert(finite(watts), "near-full mixed matter keeps grid work finite")
    near_full_turned = near_full_turned or watts > 0
end
assert(near_full_turned, "the near-full holder still turns the shaft")

-- Condensed matter can fill the physical holder while its gas pressure stays
-- positive. No gas headspace means no parcel and no expansion work, not NaN.
local moves_before_full = #moved_to(3, 5)
local outputs_before_full = #output_at(3, 5)
assert(t.foul_vessel(2, 5, "iron", "solid", 1000000, 300000), "the holder fills with hot iron")
assert(t.foul_vessel(2, 5, "n2", "gas", 1000, 300000), "and retains a hot gas parcel")
local full = stage(2, 5, "inlet_compressor")
assert(full.headspace_l == 0, "the mixed holder has no gas headspace")
assert(
    full.pressure_kpa > 0,
    string.format(
        "while its gas still has pressure: kpa=%g gas=%g K=%g",
        full.pressure_kpa,
        full.contents.n2.gas or 0,
        full.temp_k
    )
)
assert((full.contents.n2.gas or 0) > 0, "and positive gas moles")
t.run_seconds(2.2)
assert(#moved_to(3, 5) == moves_before_full, "a zero-headspace holder pumps no gas")
local stopped = false
for _ = 1, 6 * t.tick_hz() do
    local rows = output_at(3, 5)
    for index = outputs_before_full + 1, #rows do
        local watts = ui_controls.number(rows[index].watts)
        assert(finite(watts), "a full mixed holder never writes non-finite watts")
        stopped = stopped or watts == 0
    end
    if stopped then
        break
    end
    t.run_ticks(1)
end
assert(stopped, "the full holder settles to zero output")
assert(#output_at(3, 5) > outputs_before_full, "and still completes output passes")

-- Removing a live core orphans both end tasks; each dresses its own surviving
-- section shut instead of leaving it stuck in running.
local core = assert(t.structure_at(3, 7)).entity
assert(t.destroy(core) == nil, "the live core is removed")
local function ends_closed(): boolean
    for _, x in ipairs({ 2, 4 }) do
        if assert(t.structure_at(x, 7)).state ~= "closed" then
            return false
        end
    end
    return true
end
for _ = 1, 3 * t.tick_hz() do
    if ends_closed() then
        break
    end
    t.run_ticks(1)
end
assert(ends_closed(), "both orphaned ends close")

-- The compressor is the first optional section in the line. Its removal must
-- not skip the surviving rotor and outlet, and the rotor's output lease ends.
local driven_output = output_at(3, 1)
assert(#driven_output > 0, "the hot line writes output before its compressor leaves")
assert(ui_controls.number(driven_output[#driven_output].watts) > 0, "and is feeding the grid")
local compressor = assert(t.structure_at(2, 1)).entity
assert(t.destroy(compressor) == nil, "the running compressor is removed")
local function survivors_closed(): boolean
    for _, x in ipairs({ 3, 4 }) do
        if assert(t.structure_at(x, 1)).state ~= "closed" then
            return false
        end
    end
    return true
end
for _ = 1, 3 * t.tick_hz() do
    if survivors_closed() then
        break
    end
    t.run_ticks(1)
end
assert(survivors_closed(), "both sections surviving a compressor close")
local stopped_output = output_at(3, 1)
assert(#stopped_output > #driven_output, "the surviving rotor writes its stopped output")
local last_output = stopped_output[#stopped_output]
assert(ui_controls.number(last_output.watts) == 0, "the surviving rotor feeds zero watts")
assert(last_output.hold_s == nil, "and its previous output lease is gone")
assert(#t.script_errors() == 0, "no handler threw")
