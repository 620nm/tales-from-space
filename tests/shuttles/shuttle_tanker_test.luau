local bench = require("@helpers/shuttle_bench")

local function docked(player: number): SpecObservedTarget
    bench.clean()
    local hold = assert(t.target_at(player, 7, 21, "shuttle_hold"), bench.read(player))
    return hold
end

-- One stroke is 250 L. The last 125 L drains a finite tank without creating
-- oil to complete the load, even after the operator requests another attempt.
local dry = bench.world("c", 7, 11, { finite_moles = 1500 })
t.run_seconds(36)
local partial = docked(dry)
assert(not string.find(bench.read(dry), "The hull is open", 1, true), bench.read(dry))
bench.use(dry, 8, 20, "berth_console")
t.run_seconds(8)
bench.use(dry, 8, 20, "berth_console")
t.run_seconds(5)
bench.clean()
local cargo = assert(t.vessel(partial))
assert(cargo.volume_l == 1000 and cargo.moles == 1500, bench.read(dry))
assert(cargo.contents.crude_oil.liquid == 1500)
assert(table.find(t.overlays(partial), "shuttle_manifold_quarter"))
assert(#t.ledger_rows("region_moved") == 2 and t.same_target(partial, docked(dry)))

-- A confirmed missing coupling stops the stroke and leaves the partial load aboard.
assert(t.destroy(assert(t.target_at(dry, 7, 20, "stationary_tank"))) == nil)
bench.use(dry, 8, 20, "berth_console")
assert(string.find(bench.read(dry), "Loading crude oil", 1, true), bench.read(dry))
t.run_seconds(1)
assert(string.find(bench.read(dry), "Transfer stopped", 1, true), bench.read(dry))
assert(assert(t.vessel(docked(dry))).moles == 1500)

-- With room for just 175 L, the refinery credits that partial stroke.
-- The tanker stays there with the other 825 L through a manual retry.
local limited = bench.world("c", 7, 11, { intake_moles = 9300 })
t.run_seconds(36)
bench.use(limited, 8, 20, "berth_console")
t.run_seconds(37)
bench.use(limited, 8, 20, "berth_console")
t.run_seconds(15)
bench.clean()
local discharged = 0
for _, row in t.ledger_rows("matter_moved") do
    if row.reason == "shuttle_unload" then
        assert(type(row.moles) == "number")
        discharged += row.moles
    end
end
assert(math.abs(discharged - 700) < 1e-8, string.format("%.12f mol. %s", discharged, bench.read(limited)))
assert(#t.ledger_rows("region_moved") == 4, bench.read(limited))
assert(string.find(bench.read(limited), "Delivered to the refinery 175 L", 1, true), bench.read(limited))
assert(string.find(bench.read(limited), "Transfer stopped", 1, true), bench.read(limited))

-- Three loads exceed the refinery's physical tank capacity. Its empty draw-off
-- still leaves exactly one empty tanker on the pad until the next loading order.
local player = bench.world("c", 7, 11)
t.run_seconds(37)
local hull = docked(player)
local notices = table.concat(t.messages(player), " ")
assert(string.find(notices, "Oil tanker on final approach", 1, true), notices)
assert(string.find(notices, "Empty tanker docked", 1, true), notices)
for cycle = 1, 3 do
    assert(assert(t.vessel(hull)).moles == 0)
    local before = 2 + (cycle - 1) * 4
    assert(#t.ledger_rows("region_moved") == before)
    bench.use(player, 8, 20, "berth_console")
    bench.use(player, 8, 20, "berth_console")
    t.run_seconds(7.5)
    local full = assert(t.vessel(hull))
    assert(full.moles == 4000 and full.contents.crude_oil.liquid == 4000, bench.read(player))
    assert(string.find(bench.read(player), "Hold full", 1, true), bench.read(player))
    assert(table.find(t.overlays(hull), "shuttle_manifold_full"))
    t.run_seconds(48)
    local landed = docked(player)
    assert(t.same_target(hull, landed) and assert(t.vessel(landed)).moles == 0, bench.read(player))
    assert(not table.find(t.overlays(landed), "shuttle_manifold_full"))
    local trips = t.ledger_rows("region_moved")
    assert(#trips == before + 4, bench.read(player))
    assert(trips[before + 1].target_site == "flight" and trips[before + 2].target_site == "terminal_c")
    assert(trips[before + 3].target_site == "flight" and trips[before + 4].target_site == "apron_c")
end
t.run_seconds(12)
bench.clean()
assert(#t.ledger_rows("region_moved") == 14 and assert(t.vessel(hull)).moles == 0)
local loaded, delivered = 0, 0
for _, row in t.ledger_rows("matter_moved") do
    local amount = row.moles
    if row.reason == "shuttle_load" or row.reason == "shuttle_unload" then
        assert(type(amount) == "number" and amount == 1000)
        if row.reason == "shuttle_load" then
            loaded += amount
        else
            delivered += amount
        end
    end
end
assert(loaded == 12000 and delivered == loaded, bench.read(player))

-- A contaminated hold stays at the pad even with an unlimited supply.
assert(t.foul_vessel(7, 21, "water", "liquid", 2, 293.15))
bench.use(player, 8, 20, "berth_console")
t.run_seconds(12)
bench.clean()
assert(string.find(bench.read(player), "Manifold interlock", 1, true), bench.read(player))
assert(#t.ledger_rows("region_moved") == 14 and assert(t.vessel(hull)).moles == 2)

-- What is aboard is looked at on the ground. A load that goes bad in flight
-- lands on time and stops at the refinery.
local spoiled = bench.world("c", 7, 11)
t.run_seconds(37)
local vat = docked(spoiled)
bench.use(spoiled, 8, 20, "berth_console")
for _ = 1, 30 * t.tick_hz() do
    if #t.ledger_rows("region_moved") == 3 then
        break
    end
    t.run_ticks(1)
end
assert(t.charge(vat, "water", 2, { phase = "liquid", temperature = 293.15 }))
t.run_seconds(17)
bench.clean()
local flights = t.ledger_rows("region_moved")
assert(#flights == 4 and flights[4].target_site == "terminal_c", bench.read(spoiled))
assert(string.find(bench.read(spoiled), "Manifold interlock", 1, true), bench.read(spoiled))
