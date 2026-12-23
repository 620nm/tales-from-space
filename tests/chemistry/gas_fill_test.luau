local ui_controls = require("@helpers/ui_controls")

-- How a permanent gas gets into a bottle, and what it is for.
--
-- Oxygen, nitrogen, hydrogen and fluorine left the dispenser shelf when
-- the twins were folded: they rest as gas at every temperature a nozzle
-- reaches, so a press of one over an open glass is a press into the
-- room (docs/BENCH.md 4). What is left is the canister, and the
-- gesture that reaches it is a corked vessel held against the valve
-- (items/bottle.luau) -- `sim.matter.transfer` with the phases fixed at
-- gas and a reason of its own, because "who took this out of the loop"
-- is a question a pour's reason cannot answer
-- (docs/LUAU-API.md 8.2).
--
-- Two recipes stand behind this and cannot be reached without it:
-- carbon dioxide wants fifty kilopascals of oxygen over solid carbon,
-- nitrous oxide a hundred over liquid ammonia. Both gates are
-- ATMOSPHERES rather than quantities, which is the thing a mole count
-- cannot say and the reason the milestone folded the shelf at all.

local function near(a: number, b: number, slack: number, what: string)
    assert(math.abs(a - b) < slack, what .. ": " .. a .. " vs " .. b)
end

local function said(p: number, want: string)
    for _, m in ipairs(t.messages(p)) do
        if m == want then
            return true
        end
    end
    return false
end

-- Every reading here comes off `t.vessel`, which answers the same shape
-- for a bottle and for a canister because both ARE one Mixture in a
-- known volume (docs/CHEMISTRY.md 1). `t.holder_kpa` would only reach
-- half of them.
local function vessel(handle: SpecObservedTarget)
    local reading = t.vessel(handle)
    assert(reading ~= nil, "that is a vessel")
    return reading
end

local function gas(handle: SpecObservedTarget, key: string)
    local entry = vessel(handle).contents[key]
    return entry and (entry.gas or 0.0) or 0.0
end

-- ---------------------------------------------------------------
-- ONE: THE GESTURE.
--
-- A canister charged to twenty atmospheres, a bottle with a stopper in
-- it, and one click. What lands is what the ideal gas law says lands:
-- the bottle's own headspace standing at the line's pressure, and not
-- one mole more.
-- ---------------------------------------------------------------
t.world(
    [==[(
    name: "supply bay",
    legend: {
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
    },
    levels: [
        (
            rows: [
                "#####",
                "#...#",
                "#...#",
                "#####",
            ],
            items: [
                (1, 1, "bottle"),
                (3, 1, "beaker"), (3, 2, "beaker.libital"), (1, 2, "dropper"),
            ],
            structures: [
                (2, 1, "player_spawn"),
                (2, 2, "canister"),
            ],
        ),
    ],
    roof: [
        ".....",
        ".....",
        ".....",
        ".....",
    ],
)]==],
    0
)

local p = t.join()
t.tick()

local can = t.target_at(p, 2, 2)
assert(can ~= nil, "a canister stands on the deck")
assert(t.charge({ x = 2, y = 2 }, "o2", 2000.0), "and it takes a charge")
t.tick()
near(assert(t.vessel_at(2, 2, "canister")).pressure_kpa, 2000.0, 1.0, "twenty atmospheres of oxygen")

local jar = assert(t.target_at(p, 1, 1, "bottle"), "the target is visible")
t.click(p, 1, 1, jar)
t.tick()
assert(t.hands(p).held == "bottle", "the bottle is in hand")
near(vessel(jar).pressure_kpa, 0.0, 1e-9, "and it is empty, so its gauge reads nothing")

local can_before = gas(can, "o2")
t.messages(p)
t.click(p, 2, 2, assert(t.target_at(p, 2, 2)))
t.run_ticks(2)

-- The gauge is the assertion, because the gauge is what a crewman
-- reads. Two atmospheres of slack out of twenty: the parcel arrives at
-- the canister's own temperature and the projection floor
-- (MIN_HEADSPACE_FRACTION) is not in play at this fill.
near(vessel(jar).pressure_kpa, 2000.0, 20.0, "the bottle came up to the line")
assert(gas(jar, "o2") > 0.0, "and what is in it is the line's oxygen")

-- Nothing was made and nothing was lost: one transfer, two owners.
near(
    gas(can, "o2") + gas(jar, "o2"),
    can_before,
    1e-9,
    "every mole that left the canister is in the bottle"
)
assert(
    said(p, "You hold the bottle to the valve until it stops hissing."),
    "and the gesture says what it did"
)

-- A second click moves nothing: the two are level, and the file says so
-- rather than transferring a silent zero.
t.messages(p)
local charged = gas(jar, "o2")
t.click(p, 2, 2, assert(t.target_at(p, 2, 2)))
t.run_ticks(2)
near(gas(jar, "o2"), charged, 1e-9, "a bottle at the line's pressure takes no more")
assert(said(p, "The bottle is already at the line's pressure."), "and it says why")

-- ...AND THE OPEN GLASS, WHICH IS THE POINT OF THE LID.
t.drop(p)
t.tick()
local glass = assert(t.target_at(p, 3, 1, "beaker"), "the target is visible")
t.click(p, 3, 1, assert(t.target_at(p, 3, 1, "beaker")))
t.tick()
assert(t.hands(p).held == "beaker", "the beaker is in hand")
t.messages(p)
t.click(p, 2, 2, assert(t.target_at(p, 2, 2)))
t.run_ticks(2)
near(gas(glass, "o2"), 0.0, 1e-12, "an open beaker takes none of it")
assert(
    said(p, "That would only escape: seal a vessel first."),
    "and it is refused in the dispenser's own words"
)

-- ...AND EVERY OTHER OPEN VESSEL, which is why the refusal is one
-- implementation. It used to be pasted into whichever file thought of
-- it: the beaker and the tube had it, the libital beaker and the
-- dropper never did, and a dropper held to a canister silently drank a
-- mole of oxygen it could not keep. A vessel's gestures come out of
-- lib/vessel.luau now, so this is the same sentence for all of them by
-- construction rather than by proofreading.
for _, open in ipairs({ "beaker.libital", "dropper" }) do
    t.drop(p)
    t.tick()
    local x, y = if open == "dropper" then 1 else 3, 2
    local glassware = t.target_at(p, x, y, open)
    assert(glassware ~= nil, open .. " is on the deck")
    t.click(p, x, y, assert(t.target_at(p, x, y, open)))
    t.tick()
    assert(t.hands(p).held == open, open .. " is in hand")
    t.messages(p)
    t.click(p, 2, 2, assert(t.target_at(p, 2, 2)))
    t.run_ticks(2)
    near(gas(glassware, "o2"), 0.0, 1e-12, "an open " .. open .. " takes none of it")
    assert(
        said(p, "That would only escape: seal a vessel first."),
        open .. " is refused in the same words"
    )
end

-- ---------------------------------------------------------------
-- TWO: WHAT IT IS FOR -- THE TWO GAS-SHARE RECIPES.
--
-- Both of them stand on a gas the dispenser no longer offers, and
-- both state their requirement as a PARTIAL PRESSURE rather than a
-- quantity, which is the thing a mole count cannot say:
--
--   carbon_dioxide   C + O2 -> CO2        777/782/900/920, o2 >= 50 kPa
--   nitrous_oxide    2 NH3 + 2 O2         525/550/575/600, o2 >= 100 kPa
--                      -> N2O + 3 H2O
--
-- One bench, four bottles, and one variable: what the line was holding
-- when the bottle was charged. Every bottle goes to the same dial as
-- its twin, so the window is open in all four; only the two charged
-- off the full canister make anything.
--
-- The order of the bench run is CHARGE FIRST. A bottle that has just
-- taken a mole of ammonia is standing at hundreds of atmospheres of
-- its own vapor under its own condensation heat, and no canister on
-- this deck can push gas into that -- so the oxygen goes in while the
-- glass is empty and cold, which is also the order a chemist would
-- work out in about ten seconds.
-- ---------------------------------------------------------------
t.world(
    [==[(
    name: "chem bench and its supply",
    legend: {
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
        'o': (composition: (components: [(component: "station_base"), (component: "floor_tiles")]), fixture: Some(Outlet)),
        'a': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        'g': (composition: (components: [(component: "station_base"), (component: "floor_tiles")]), fixture: Some(Generator)),
    },
    levels: [
        (
            rows: [
                "#########",
                "#o.....g#",
                "#.......#",
                "#..a....#",
                "#########",
            ],
            items: [
                (1, 3, "bottle"), (2, 3, "bottle"),
                (4, 3, "bottle"), (5, 3, "bottle"),
            ],
            machines: [(1, 2, "chem_dispenser")],
            structures: [(6, 2, "chem_heater"), (3, 2, "player_spawn"), (2, 1, "canister"), (4, 1, "canister"), (3, 3, "apn")],
            conduits: [
                (x: 1, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 1, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 2, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 2, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 3, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 3, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 4, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 4, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 5, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 5, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 6, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 6, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 7, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 7, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 1, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 1, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 2, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 2, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 3, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 3, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 4, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 4, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 5, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 5, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 6, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 6, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 7, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 7, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 1, y: 3, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 1, y: 3, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 2, y: 3, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 2, y: 3, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 3, y: 3, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 3, y: 3, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 4, y: 3, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 4, y: 3, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 5, y: 3, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 5, y: 3, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 6, y: 3, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 6, y: 3, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 7, y: 3, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 7, y: 3, conduit: "power", channel: "l2", kind: "cable", facing: 15),
            ],
        ),
    ],
    roof: [
        ".........",
        ".........",
        ".........",
        ".........",
        ".........",
    ],
)]==],
    0
)

p = t.join()
t.tick()

local dispenser = assert(t.target_at(p, 1, 2), "the target is visible")
local heater = assert(t.target_at(p, 6, 2), "the target is visible")
assert(dispenser ~= nil and heater ~= nil, "the bench is set")
-- The full line, and the one that is nearly empty. Twenty atmospheres
-- is a quarter of what a supply bottle ships holding (docs/ATMOS.md 9),
-- so neither of these is a pressure a crewman could not meet.
assert(t.charge({ x = 2, y = 1 }, "o2", 2000.0), "one canister is charged")
assert(t.charge({ x = 4, y = 1 }, "o2", 10.0), "and one is all but empty")
t.tick()

-- A crewman walks. Nothing below is a teleport: every click is made
-- from a tile the player actually stood on.
-- Greedy, and it tries the other axis when a machine is in the way --
-- the dispenser stands in the corridor, so a walker that only ever
-- closed x first would put its nose against it and stay there.
local function walk_to(tx: number, ty: number)
    for _ = 1, 40 do
        local x, y = t.pos(p)
        if x == tx and y == ty then
            return
        end
        local tries: { "east" | "west" | "north" | "south" } = {}
        if x < tx then
            tries[#tries + 1] = "east"
        elseif x > tx then
            tries[#tries + 1] = "west"
        end
        if y < ty then
            tries[#tries + 1] = "south"
        elseif y > ty then
            tries[#tries + 1] = "north"
        end
        for _, dir in ipairs(tries) do
            t.move(p, dir)
            t.run_ticks(6)
            local nx, ny = t.pos(p)
            if nx ~= x or ny ~= y then
                break
            end
        end
    end
    local x, y = t.pos(p)
    if x ~= tx or y ~= ty then
        error("could not walk to " .. tx .. ", " .. ty)
    end
end

local function panel(mx: number, my: number, machine: SpecObservedTarget)
    t.click(p, mx, my, machine)
    t.tick()
end

local function condensed(handle: SpecObservedTarget, key: string)
    local entry = vessel(handle).contents[key]
    if entry == nil then
        return 0.0
    end
    return (entry.solid or 0.0) + (entry.liquid or 0.0)
end

-- The bench run: charge off the line, press the substance in, put it on
-- the element. Answers the bottle, still docked and still hot.
local function bake(
    bx: number,
    by: number,
    cx: number,
    key: string,
    mol: number,
    target_k: number,
    seconds: number
)
    walk_to(bx, by)
    local jar = t.target_at(p, bx, by, "bottle")
    assert(jar ~= nil, "there is a bottle at " .. bx .. ", " .. by)
    t.click(p, bx, by, jar)
    t.tick()
    assert(t.hands(p).held == "bottle", "and it is in hand")

    -- The oxygen, which no button on that shelf can give it.
    walk_to(cx, 2)
    t.click(p, cx, 1, assert(t.target_at(p, cx, 1)))
    t.run_ticks(2)
    local charge = gas(jar, "o2")
    assert(charge > 0.0, "the bottle came away with oxygen in it")

    -- The substance, through the dock, at the dial.
    walk_to(2, 2)
    panel(1, 2, dispenser)
    panel(1, 2, dispenser)
    ui_controls.set(p, "amount", mol)
    t.run_ticks(2)
    ui_controls.toggle(p, "dispense", key)
    t.run_ticks(4)
    ui_controls.toggle(p, "eject")
    t.run_ticks(2)
    assert(t.hands(p).held == "bottle", "the bottle comes back out")
    near(
        condensed(jar, key) + gas(jar, key),
        mol,
        1e-9,
        "carrying the " .. key .. " the dial asked for"
    )

    -- Onto the element, and up to the window.
    walk_to(5, 2)
    panel(6, 2, heater)
    panel(6, 2, heater)
    ui_controls.set(p, "temperature", target_k)
    if ui_controls.record(ui_controls.state(p).data).on ~= true then
        ui_controls.toggle(p, "on")
    end
    t.run_ticks(2)
    assert(ui_controls.record(ui_controls.state(p).data).on == true, "the element is on")
    t.run_seconds(seconds)
    return jar, charge
end

-- Off the element and out of the way, so the next bottle gets its turn.
local function unload()
    if ui_controls.record(ui_controls.state(p).data).on == true then
        ui_controls.toggle(p, "on")
        t.run_ticks(2)
    end
    ui_controls.toggle(p, "eject")
    t.run_ticks(2)
    t.drop(p)
    t.tick()
end

-- ---- CARBON DIOXIDE, CHARGED ----
local hot, hot_o2 = bake(1, 3, 2, "carbon", 0.1, 800, 240)
assert(assert(t.holder_k(hot)) > 770.0, "the chamber got there: " .. assert(t.holder_k(hot)))
local made = gas(hot, "co2")
assert(made > 0.03, "and the charged bottle made carbon dioxide: " .. made .. " mol")
-- One carbon and one oxygen per molecule: the atoms balance, so the
-- bookkeeping does too. The charge is the limiting side -- a tenth of a
-- mole of powder against four hundredths of a mole of gas -- so the run
-- ends when the oxygen does.
near(0.1 - condensed(hot, "carbon"), made, 1e-6, "one carbon spent per molecule made")
near(hot_o2 - gas(hot, "o2"), made, 1e-6, "and one oxygen with it")
unload()

-- ---- CARBON DIOXIDE, THIN ----
local thin = bake(2, 3, 4, "carbon", 0.1, 800, 240)
assert(
    assert(t.holder_k(thin)) > 770.0,
    "the same chamber, the same dial: " .. assert(t.holder_k(thin))
)
near(gas(thin, "co2"), 0.0, 1e-12, "and a thin charge makes nothing at all")
near(condensed(thin, "carbon"), 0.1, 1e-9, "spending none of its carbon")
unload()

-- ---- NITROUS OXIDE, CHARGED ----
--
-- A mole of ammonia, which the dispenser hands over as gas at 300 K
-- (a source chooses no phase, D11) and the bottle condenses under its
-- own vapor pressure the moment the lid is on. That condensation
-- heat is why the glass arrives at the element hot rather than cold,
-- and why the dial below is a CEILING the chamber pulls it down to.
local sweet, sweet_o2 = bake(4, 3, 2, "ammonia", 1.0, 530, 600)
assert(
    assert(t.holder_k(sweet)) > 520.0 and assert(t.holder_k(sweet)) < 610.0,
    "the chamber holds it in tg's window: " .. assert(t.holder_k(sweet))
)
assert(
    vessel(sweet).contents.ammonia.liquid ~= nil,
    "and there is still LIQUID ammonia in it, which is the phase the recipe names"
)
local sleepy = gas(sweet, "n2o")
assert(sleepy > 1e-6, "the charged bottle made nitrous oxide: " .. sleepy .. " mol")
-- Two oxygen per molecule of it, and nothing else in this bottle
-- spends oxygen: the charge is the limiting side again, so the run
-- ends when the last of it goes.
near((sweet_o2 - gas(sweet, "o2")) / 2.0, sleepy, 1e-6, "two oxygen per molecule made")

-- The three waters are real, and they do not stay water: the janitor's
-- own recipe is open across this whole window (reactions/
-- space_cleaner.luau, 100/280/900/1000) and there are half a mole of
-- liquid ammonia standing over them, so what a bottle of nitrous
-- actually ends up holding is cleaner. That is one id per molecule
-- doing what it was folded for -- nothing here is a second ammonia
-- that only some recipes can see.
assert(
    condensed(sweet, "space_cleaner") > 0.0,
    "and the water it made went straight on into cleaner"
)
unload()

-- ---- NITROUS OXIDE, THIN ----
--
-- Twenty-three kilopascals of oxygen at temperature, against a gate
-- that asks for a hundred. There are MOLES of it -- the same order of
-- magnitude the carbon dioxide bottle ran on -- and the same moles in
-- a smaller bottle would pass. That is the gate a mole count cannot
-- express (docs/CHEMISTRY.md 5).
local flat = bake(5, 3, 4, "ammonia", 1.0, 530, 600)
assert(
    assert(t.holder_k(flat)) > 520.0 and assert(t.holder_k(flat)) < 610.0,
    "the same chamber, the same dial: " .. assert(t.holder_k(flat))
)
near(gas(flat, "n2o"), 0.0, 1e-12, "a thin oxygen share makes none of it")
assert(gas(flat, "o2") > 0.0, "and spends none of the oxygen it does have")
