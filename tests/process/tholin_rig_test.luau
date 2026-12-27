-- Two crew run the shipped rig from inside the cabin, with its own power,
-- air, finite sea, feed line and gas receiver.
local conduit_matter = require("@helpers/conduit_matter")
local controls = require("@helpers/ui_controls")
local rig = require("@helpers/tholin_rig")

t.world_file("tholin_rig.ron", 0, "free_build")
local sky = t.environment()
assert(sky.id == "cryo_hydrocarbon" and sky.sink_k == 200)
local operator = t.join()
local stoker = t.join()
t.run_seconds(3)
local _, operator_y = t.pos(operator)
local _, stoker_y = t.pos(stoker)
assert(operator_y ~= stoker_y, "crew start at separate stations")

local function cabin(): ()
    for _, player in { operator, stoker } do
        local x, y = t.pos(player)
        assert(x == 6 and (y == 3 or y == 5), `crew at ({x},{y})`)
        local body = t.health(player)
        assert(body.animate and body.controllable, "crew can work without internals")
        local kelvin = assert(t.room_temperature(x, y, 0))
        assert(kelvin > 280 and kelvin < 310, `cabin at {kelvin} K`)
        local pressure = assert(t.room_pressure(x, y, 0))
        assert(pressure > 90 and pressure < 110, `cabin at {pressure} kPa`)
        local air = assert(t.room_gas(x, y, 0))
        assert((air.o2 or 0) > 0 and (air.hcn or 0) == 0 and (air.methane or 0) == 0 and (air.ammonia or 0) == 0, "sealed cabin air")
    end
end

local cell_l = assert(t.tile()).cell_volume_m3 * 1000
local function steady(): ()
    cabin()
    local full = rig.sea_liters()
    assert(math.abs(full - 51 * cell_l) < 1, `basin holds {full} L`)
    assert(math.abs(assert(t.room_temperature(5, 4, -3)) - 200) < 0.1, "cold slurry")
    assert(math.abs(assert(t.room_temperature(15, 1, -3)) - 200) < 0.1, "cold open sea")
    assert(math.abs(assert(t.room_liquid(15, 1, -3)).tholin_slurry - cell_l) < 0.1, "full exposed column")
    assert(math.abs(assert(t.room_temperature(12, 4, 0)) - 200) < 0.1, "cold bank")
    assert(math.abs(assert(t.room_pressure(12, 4, 0)) - 150) < 0.5, "pressurized outside air")
end

steady()
local snow = assert(t.room_solid(12, 4, 0)).hcn or 0
local batches = #t.ledger_rows("fallout_deposited")
t.run_seconds(600)
steady()
local fallout = t.ledger_rows("fallout_deposited")
assert(#fallout - batches == 60, "ten minutes of snowfall")
assert(controls.number(fallout[#fallout].capped) >= 18, "snow reaches the exposed sea columns")
assert(t.room_processed(15, 1, -3) == false, "the open sea sleeps after ten minutes")
assert((assert(t.room_solid(12, 4, 0)).hcn or 0) > snow, "HCN snow collects on the bank")
assert((assert(t.room_solid(5, 4, 0)).hcn or 0) == 0, "the hatch stays sheltered")

local function panel(): controls.Record
    return controls.record(controls.state(operator, "intake").data)
end

local function press(suffix: string, seconds: number): ()
    controls.press(operator, suffix, nil, assert(t.ui_document(operator, "intake")))
    t.run_seconds(seconds)
end

local other_hatch = assert(t.target_at(stoker, 5, 4, "intake"))
t.click(operator, 5, 4, assert(t.target_at(operator, 5, 4, "intake")))
t.run_seconds(0.6)
local hatch = panel()
assert(hatch.depth == 0 and hatch.powered == true and hatch.on == false)
t.received(operator)
press("/act/lower", 1.8)
local shaft = panel()
assert(shaft.level == -1 and shaft.depth == 1 and shaft.travel == "idle")
assert(#controls.text(shaft.camera) > 0 and shaft.sonar == nil, "optical view in the lit shaft")
local saw_shaft = false
for _, frame in t.received(operator) :: any do
    local msg = if frame.kind == "Camera" then frame.value.msg else nil
    local eye = if type(msg) == "table" then msg.ViewpointCamera else nil
    if eye and eye.at.x == 5 and eye.at.y == 4 and eye.at.z == -1 then
        saw_shaft = true
    end
end
assert(saw_shaft, "a live optical frame arrived from the shaft")
press("/act/bottom", 3.2)
local bottom = panel()
assert(bottom.level == -3 and bottom.depth == 3 and bottom.travel == "idle")
local echo = controls.text(bottom.sonar)
assert(bottom.camera == nil and #echo == 121 and echo:sub(59, 63) == ".....", "sonar sees the basin floor")

t.received(operator)
t.run_seconds(1)
for _, frame in t.received(operator) :: any do
    assert(frame.kind ~= "Camera", "a submerged lens sends no optical data")
end
local initial = t.matter_totals().substances.tholin_slurry
local deployed = assert(t.target_at(stoker, 5, 4, other_hatch), "the same hatch opens when deployed")
t.click(stoker, 5, 4, deployed)
t.click(stoker, 7, 4, assert(t.target_at(stoker, 7, 4, "pyrolyzer")))
t.run_seconds(0.6)
local dry = controls.record(controls.state(stoker).data)
assert(dry.feed == nil and controls.record(dry.target_k).min == 1000, "the empty line starts on the hot dial")
rig.draw(operator, stoker)
t.ui_close(stoker, "intake")
t.run_ticks(2)
local stopped = rig.sea_liters()
assert(math.abs(t.matter_totals().substances.tholin_slurry - initial) < 1e-4, "pumping conserves slurry")

for _, reader in { stoker, operator } do
    local furnace = controls.record(controls.state(reader).data)
    local dial = controls.record(furnace.target_k)
    assert(furnace.feed == "tholin_slurry" and dial.value == 700 and dial.min == 520 and dial.max == 850)
    assert(controls.find(reader, "/offgas"), "both readers see the gas warning")
end
controls.toggle(stoker, "on")
t.run_seconds(30)
controls.toggle(stoker, "on")
t.run_seconds(2)
cabin()
assert(math.abs(rig.sea_liters() - stopped) < 0.1, "the furnace draws from the line with the pump off")
local bed = assert(t.vessel_at(7, 4, "pyrolyzer")).contents
local resin = assert(bed.polymer_resin.solid)
local carbon = assert(bed.carbon.solid)
assert(resin > 0.1 and math.abs(carbon - 2 * resin) < 1e-4, "resin and twice as much carbon")
local consumed = initial - t.matter_totals().substances.tholin_slurry
assert(math.abs(consumed - resin) < 1e-4, `{consumed} mol sea feed made {resin} mol resin`)
local yields: { [string]: number } = { methane = 2, hcn = 2, ammonia = 1 }
local receiver = assert(t.vessel_at(9, 4, "stationary_tank"))
local outlet = assert(conduit_matter.gas(8, 4, "l3", 0))
for gas, ratio in yields do
    local stored = assert(receiver.contents[gas].gas)
    local retained = if bed[gas] then bed[gas].gas or 0 else 0
    local delivered = stored + (outlet[gas] or 0)
    assert(stored > 0, gas .. " reaches the sealed tank")
    assert(math.abs(delivered + retained - ratio * resin) < 1e-4, `balanced {gas} yield`)
end
controls.script_action(stoker, "take_pellets")
t.run_ticks(3)
assert(table.find(t.items_at(7, 4, 0), "resin_pellet") ~= nil, "crew can press resin harvested from the sea")
assert(#t.script_errors() == 0)

-- Separate the dirty fuel without venting either contaminant into the cabin.
t.ui_close(stoker)
t.ui_close(operator)
t.ui_close(operator, "intake")
t.run_ticks(2)
local tech = if operator_y == 5 then operator else stoker
t.move(tech, "east")
t.run_seconds(1)
local tech_x, tech_y = t.pos(tech)
assert(tech_x == 7 and tech_y == 5, "at the service side of the separator")
local separator = assert(t.target_at(tech, 8, 6), "the labeled separator is within reach")
t.click(tech, 8, 6, separator)
t.run_ticks(4)
-- Live panels admit one selection per half second ($LUNATIC_ENGINE/docs/tgui/action-boundary.md).
controls.toggle(tech, "filter", "hcn")
t.run_seconds(0.5)
controls.toggle(tech, "filter", "ammonia")
t.run_seconds(0.5)
local selected = controls.texts(controls.record(controls.live(controls.state(tech)).filter).value)
assert(
    #selected == 2 and table.find(selected, "hcn") and table.find(selected, "ammonia"),
    "divert HCN and ammonia before starting the filter, selected " .. table.concat(selected, ", ")
)
controls.toggle(tech, "on")
t.run_seconds(15)
assert(assert(t.structure_at(8, 6)).state == "running", "the separator is powered")

local function describe(mix: { [string]: SpecMatterContents }): string
    local parts: { string } = {}
    for id, row in mix do
        table.insert(parts, `{id} {row.gas or 0} mol`)
    end
    return table.concat(parts, ", ")
end
local fuel = assert(t.vessel_at(8, 8, "stationary_tank")).contents
local poisons = assert(t.vessel_at(6, 6, "stationary_tank")).contents
assert(assert(fuel.methane.gas) > 0 and not fuel.hcn and not fuel.ammonia, "expected clean methane, got " .. describe(fuel))
assert(assert(poisons.hcn.gas) > 0 and assert(poisons.ammonia.gas) > 0 and not poisons.methane, "expected both poisons, got " .. describe(poisons))
local raw = assert(t.vessel_at(9, 4, "stationary_tank")).contents
local rest = assert(t.vessel_at(7, 4, "pyrolyzer")).contents
local feed = assert(conduit_matter.gas(8, 4, "l3", 0))
local diverted = assert(conduit_matter.gas(7, 6, "l3", 0))
local clean = assert(conduit_matter.gas(8, 7, "l3", 0))
for gas, ratio in yields do
    local total = (feed[gas] or 0) + (diverted[gas] or 0) + (clean[gas] or 0)
    for _, mix in { fuel, poisons, raw, rest } do
        if mix[gas] then
            total += mix[gas].gas or 0
        end
    end
    assert(math.abs(total - ratio * resin) < 1e-4, `no {gas} lost in the separator`)
end
t.ui_close(tech)
t.run_ticks(2)
t.move(tech, "west")
t.run_seconds(1)
cabin()
rig.maintain(tech)
cabin()
local treated = assert(t.vessel_at(8, 8, "stationary_tank")).contents
assert(assert(treated.methane.gas) > assert(fuel.methane.gas) and not treated.hcn and not treated.ammonia, "fuel stays isolated")
assert(#t.script_errors() == 0, "crew, machinery and filter operated without errors")

-- The outside air is at higher pressure even after the whole production run.
local inside = assert(t.room_pressure(9, 2, 0))
assert(inside < 110 and (assert(t.room_gas(9, 2, 0)).hcn or 0) == 0)
assert(t.set_composition(10, 2, "floor", 0), "breach the east wall")
t.run_seconds(6)
local leaked = assert(t.room_gas(9, 2, 0))
assert(assert(t.room_pressure(9, 2, 0)) > inside, "outside pressure drives gas into the cabin")
assert((leaked.hcn or 0) > 0 and (leaked.methane or 0) > 0, "outside gas enters through the breach")
