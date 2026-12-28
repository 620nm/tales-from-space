-- The HEA helmet's headlamps and the cell they run off: lit from the head, a
-- hand and the deck, dark in a bag; Ctrl+right-click or the use key switches
-- them, Alt+click takes the cell out, a click with a cell puts one in. Lit
-- lamps run the cell down. And the suit seals only with its helmet on.
type Light = { x: number, y: number, range: number, color: string }

t.world(
    [==[(
    name: "headlamp bench",
    legend: {
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
    },
    levels: [
        (
            rows: ["######", "#....#", "######"],
            structures: [(1, 1, "player_spawn")],
            items: [(2, 1, "hea_helmet"), (3, 1, "power_cell.tier_2")],
        ),
    ],
    roof: ["......", "......", "......"],
)]==],
    7
)
t.set_round_flag("lunatic/tfs:breathing", false)
local p = t.join()
t.run_ticks(3)

local function step()
    t.run_ticks(3)
end

local function lamp(): Light?
    for _, row in t.light_sources(p) do
        if row[4] == "#FFCC99" then
            return {
                x = row[1] :: number,
                y = row[2] :: number,
                range = row[3] :: number,
                color = row[4] :: string,
            }
        end
    end
    return nil
end

local function lit_at(x: number): boolean
    local light = lamp()
    return light ~= nil and light.x == x and light.y == 1
end

local function heard(sound: string): boolean
    return table.find(t.sounds(p), sound) ~= nil
end

local HEAD: SpecItemSite =
    { Seat = { owner = { root = "Body", path = {} }, seat = "headwear", at = { Index = 0 } } }

local function cell_line(sheet: SpecExamine?): string
    for _, line in assert(sheet, "a sheet").lines do
        local text = tostring(line)
        if string.find(text, "runs off", 1, true) then
            return text
        end
    end
    error("no cell line")
end

-- ---- on the deck ----
assert(t.count_items("power_cell") == 0, "the helmet's first cell is in its socket, not on the deck")
assert(lamp() == nil, "it starts dark")
local helmet = assert(t.target_at(p, 2, 1, "hea_helmet"))
t.use_item(p, helmet, "ctrl_secondary")
step()
assert(lit_at(2), "lit where it lies")
assert(heard("flashlight_on"), "with tg's click")
assert(assert(t.item_at(2, 1, "hea_helmet")).sprite == "hea_helmet_on", "and drawn lit")

-- ---- in a hand, then on the head ----
t.click(p, 2, 1, helmet)
step()
assert(t.hands(p).held == "hea_helmet", "picked up")
assert(lit_at(1), "a held helmet lights its holder's tile")
t.equip(p)
step()
assert(t.worn(p).headwear == "hea_helmet", "it goes on the head")
t.move(p, "east")
t.run_seconds(1)
assert(lit_at(2), "and the light walks with its wearer")
t.use_item_site(p, HEAD, "ctrl_secondary")
step()
assert(lamp() == nil and heard("flashlight_off"), "switched off on the head")

-- ---- the cell, while worn ----
t.use_item_site(p, HEAD, "ctrl_secondary")
step()
assert(lit_at(2), "on again")
t.use_item_site(p, HEAD, "alt_primary")
step()
assert(t.hands(p).held == "power_cell", "Alt+click hands the cell over")
assert(lamp() == nil, "and the lamps go out with it")
t.use_item_site(p, HEAD, "ctrl_secondary")
step()
assert(lamp() == nil, "no cell, no light")
t.interact_item(p, HEAD)
step()
assert(t.hands(p).held == nil, "a click with a cell puts it in")
t.use_item_site(p, HEAD, "ctrl_secondary")
step()
assert(lit_at(2), "and the lamps light")

-- ---- it runs down: 10 kJ at 20 W is 500 s ----
t.run_seconds(250)
assert(lit_at(2), "half a cell in, still lit")
assert(string.find(cell_line(t.examine_worn(p, "headwear")), "50", 1, true) ~= nil, "and the sheet says half")
t.run_seconds(270)
assert(lamp() == nil, "flat, the lamps go out by themselves")
t.use_item_site(p, HEAD, "ctrl_secondary")
step()
assert(lamp() == nil, "and will not relight")

-- ---- a full cell for the flat one ----
t.click(p, 3, 1, assert(t.target_at(p, 3, 1, "power_cell.tier_2")))
step()
assert(t.hands(p).held == "power_cell.tier_2", "a fresh cell")
t.interact_item(p, HEAD)
step()
assert(t.hands(p).held == "power_cell", "the two change places")
t.drop(p)
t.use_item_site(p, HEAD, "ctrl_secondary")
step()
assert(lit_at(2), "lit off the new one")

-- ---- a bag keeps the light in ----
t.unequip(p, "headwear")
step()
assert(t.hands(p).held == "hea_helmet" and lit_at(2), "off the head, still lit in the hand")
t.store(p, "back")
step()
assert(t.hands(p).held == nil, "into the bag")
assert(lamp() == nil, "no light gets out of it")
assert(#t.script_errors() == 0, "no handler failed")

-- ---- helmet air seal, internals without mask, breathing preference, and HUD ----
do
    local ui_controls = require("@helpers/ui_controls")
    local atmos_cell = require("@helpers/atmos_cell")

    local function gear_internals(who: number): { connected: boolean, pressure_kpa: number? }?
        local data = ui_controls.record(ui_controls.record(t.ui(who, "gear")).data)
        local row = data.gear
        if row == nil then
            return nil
        end
        local rec = ui_controls.record(row)
        local internals = rec.internals
        if internals == nil then
            return nil
        end
        local irec = ui_controls.record(internals)
        return {
            connected = irec.connected == true,
            pressure_kpa = if irec.pressure_kpa ~= nil then ui_controls.number(irec.pressure_kpa) else nil,
        }
    end

    local function gas_of(v: SpecMatterVessel, id: string): number
        local entry = v.contents[id]
        return if entry ~= nil and entry.gas ~= nil then entry.gas else 0
    end

    -- 1. Don traps 0.25 m³ from the tile; doff returns it conserved; pour refused; examine hidden.
    t.world(
        [==[(
        name: "helmet air seal",
        legend: {
            '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
            '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
        },
        levels: [
            (
                rows: ["#####", "#...#", "#####"],
                structures: [(1, 1, "player_spawn", { "jobs": "engineer" })],
                items: [(2, 1, "hea_helmet"), (3, 1, "beaker.libital")],
            ),
        ],
        roof: [".....", ".....", "....."],
    )]==],
        7
    )
    local h_p = t.join("engineer")
    t.set_round_flag("lunatic/tfs:breathing", true)
    t.run_ticks(3)
    t.unequip(h_p, "mask")
    t.run_ticks(2)
    t.drop(h_p)
    t.run_ticks(2)
    local helm = assert(t.target_at(h_p, 2, 1, "hea_helmet"))
    local sheet = assert(t.examine(h_p, 2, 1, helm))
    for _, line in sheet.lines do
        assert(not string.find(tostring(line), "It is empty.", 1, true), "helmet hides empty vessel line")
    end
    local beaker = assert(t.target_at(h_p, 3, 1, "beaker.libital"))
    t.run_ticks(2)
    local function room_n2(): number
        local sum = 0
        for x = 1, 3 do
            sum += assert(t.room_gas(x, 1)).n2
        end
        return sum
    end
    local room_o2_0 = assert(t.room_gas(1, 1)).o2
    local room_n2_0 = assert(t.room_gas(1, 1)).n2
    local total_n2_0 = room_n2()
    t.click(h_p, 2, 1, helm)
    t.run_ticks(2)
    t.equip(h_p)
    t.run_ticks(3)
    assert(t.worn(h_p).headwear == "hea_helmet", "helmet worn")
    local trapped = assert(t.vessel(helm))
    local share = 0.25 / atmos_cell.CELL_VOLUME_M3
    assert(
        math.abs(gas_of(trapped, "o2") - room_o2_0 * share) < 0.05,
        "don trapped 0.25 m³ O2: " .. gas_of(trapped, "o2") .. " vs " .. (room_o2_0 * share)
    )
    assert(
        math.abs(gas_of(trapped, "n2") - room_n2_0 * share) < 0.05,
        "don trapped 0.25 m³ N2: " .. gas_of(trapped, "n2") .. " vs " .. (room_n2_0 * share)
    )
    assert(
        math.abs((room_n2() + gas_of(trapped, "n2")) - total_n2_0) < 1e-3,
        "N2 conserved across don"
    )
    local no_tank_hud = assert(gear_internals(h_p))
    assert(not no_tank_hud.connected, "HUD shows no internals attached without tank")

    -- Doff returns trapped air to the tile.
    t.unequip(h_p, "headwear")
    t.run_ticks(3)
    local emptied = assert(t.vessel(helm))
    assert(emptied.moles < 1e-6, "doff returned trapped air from helmet: " .. emptied.moles)
    assert(
        math.abs(room_n2() - total_n2_0) < 1e-3,
        "room N2 conserved across don/doff"
    )

    -- Pouring from a beaker into the helmet is refused.
    t.drop(h_p)
    t.run_ticks(2)
    t.move(h_p, "east")
    t.run_seconds(1)
    t.click(h_p, 3, 1, beaker)
    t.run_ticks(2)
    assert(t.hands(h_p).held == "beaker.libital", "beaker picked up")
    assert(assert(t.vessel(beaker)).moles > 0, "beaker holds liquid before pour")
    local dropped_helm = assert(t.target_at(h_p, 1, 1, "hea_helmet"))
    t.click(h_p, 1, 1, dropped_helm)
    t.run_ticks(2)
    assert(assert(t.vessel(dropped_helm)).moles < 1e-6, "beaker cannot pour into helmet")
    assert(assert(t.vessel(beaker)).moles > 0, "beaker contents kept after refused pour")

    -- 2. Helmet + suit in vacuum: breathes helmet air directly without mask or tank ON.
    t.world(
        [==[(
        name: "helmet vacuum cycle",
        environment: (kind: Exact(space), gravity_m_s2: Exact(9.80665)),
        legend: {
            '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
            '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
            'D': (composition: (components: [(component: "station_base"), (component: "floor_tiles")]), fixture: Some(Door)),
            'g': (composition: (components: [(component: "station_base"), (component: "floor_tiles")]), fixture: Some(Generator)),
            '_': (composition: ()),
        },
        levels: [
            (
                rows: ["######", "#g.D.#", "######"],
                structures: [(2, 1, "player_spawn", { "jobs": "engineer" }), (2, 1, "apn")],
                conduits: [
                    (x: 1, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                    (x: 1, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                    (x: 2, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                    (x: 2, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                    (x: 3, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                    (x: 3, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                ],
                items: [(2, 1, "hea_suit"), (2, 1, "hea_helmet"), (4, 1, "oxygen_tank")],
            ),
        ],
        roof: ["......", "...._.", "......"],
    )]==],
        7
    )
    local vp = t.join("engineer")
    t.set_round_flag("lunatic/tfs:breathing", true)
    t.run_ticks(3)
    local vsuit = assert(t.target_at(vp, 2, 1, "hea_suit"))
    t.click(vp, 2, 1, vsuit)
    t.run_ticks(2)
    t.equip(vp)
    t.run_ticks(2)
    local vhelm = assert(t.target_at(vp, 2, 1, "hea_helmet"))
    t.click(vp, 2, 1, vhelm)
    t.run_ticks(2)
    t.equip(vp)
    t.run_ticks(2)
    t.click(vp, 3, 1, assert(t.target_at(vp, 3, 1)))
    t.run_seconds(1)
    assert(assert(t.door_at(3, 1)).open, "airlock opened")
    t.move(vp, "east")
    t.run_seconds(1)
    t.move(vp, "east")
    t.run_seconds(1)
    local vx, vy = t.pos(vp)
    assert(vx == 4 and vy == 1, "reached vacuum tile: " .. vx .. ", " .. vy)
    t.click(vp, 3, 1, assert(t.target_at(vp, 3, 1)))
    t.run_seconds(3)
    assert(not assert(t.door_at(3, 1)).open, "airlock closed behind engineer")
    local vac_p = t.room_pressure(4, 1) or 0
    assert(vac_p < 1.0, "tile outside door is vacuum: " .. vac_p)
    local vtank = assert(t.target_at(vp, 4, 1, "oxygen_tank"))
    t.click(vp, 4, 1, vtank)
    t.run_ticks(2)
    assert(t.hands(vp).held == "oxygen_tank", "oxygen tank held")
    -- Open internals wearing helmet + mask, then remove mask into off hand: internals stay attached!
    t.use_self(vp)
    t.run_ticks(2)
    assert(assert(t.vitals(vp)).tank ~= nil, "internals open with helmet + mask")
    t.swap_hands(vp)
    t.unequip(vp, "mask")
    t.run_ticks(2)
    assert(t.worn(vp).mask == nil, "mask removed")
    assert(assert(t.vitals(vp)).tank ~= nil, "internals stay open when mask removed with helmet worn")
    local open_hud = assert(gear_internals(vp))
    assert(open_hud.connected and open_hud.pressure_kpa ~= nil and open_hud.pressure_kpa > 500, "HUD shows connected tank pressure")
    -- Switch back to tank and shut it: breathe helmet directly without mask or tank ON.
    t.swap_hands(vp)
    t.use_self(vp)
    t.run_ticks(2)
    assert(not assert(gear_internals(vp)).connected, "HUD clears when tank shut")
    local oxy_0 = ui_controls.number(t.health(vp).oxy)
    local h_o2_0 = gas_of(assert(t.vessel(vhelm)), "o2")
    local h_co2_0 = gas_of(assert(t.vessel(vhelm)), "co2")
    local h_n2_0 = gas_of(assert(t.vessel(vhelm)), "n2")
    t.run_seconds(17)
    local h_after = assert(t.vessel(vhelm))
    assert(gas_of(h_after, "o2") < h_o2_0, "helmet O2 drops while breathing helmet air")
    assert(gas_of(h_after, "co2") > h_co2_0, "helmet CO2 rises while exhaling into helmet")
    local h_n2_after = gas_of(h_after, "n2")
    assert(
        h_n2_after <= h_n2_0 + 1e-6 and h_n2_0 - h_n2_after < 0.2,
        "helmet N2 bounded by 6 L lung buffer: " .. h_n2_after .. " vs " .. h_n2_0
    )
    assert(ui_controls.number(t.health(vp).oxy) <= oxy_0, "survived vacuum breaths off helmet air")

    -- Re-equip mask with NO tank ON: still cycles helmet air.
    t.swap_hands(vp)
    t.equip(vp)
    t.run_ticks(2)
    assert(t.worn(vp).mask == "breath_mask", "mask back on")
    t.swap_hands(vp)
    local h_o2_m0 = gas_of(assert(t.vessel(vhelm)), "o2")
    t.run_seconds(9)
    assert(gas_of(assert(t.vessel(vhelm)), "o2") < h_o2_m0, "helmet + mask without tank still cycles helmet air")

    -- Tank ON breathes tank directly leaving helmet gas unchanged.
    t.use_self(vp)
    t.run_ticks(2)
    local tank_p0 = assert(assert(t.vitals(vp)).tank)
    local h_o2_t0 = gas_of(assert(t.vessel(vhelm)), "o2")
    local h_co2_t0 = gas_of(assert(t.vessel(vhelm)), "co2")
    t.run_seconds(17)
    local tank_p1 = assert(assert(t.vitals(vp)).tank)
    assert(tank_p1 < tank_p0, "tank pressure drops while tank ON")
    local h_after_tank = assert(t.vessel(vhelm))
    assert(math.abs(gas_of(h_after_tank, "o2") - h_o2_t0) < 1e-9, "helmet O2 unchanged while tank ON")
    assert(math.abs(gas_of(h_after_tank, "co2") - h_co2_t0) < 1e-9, "helmet CO2 unchanged while tank ON")
    local hud_after_tank = assert(gear_internals(vp))
    assert(
        hud_after_tank.connected and math.abs(assert(hud_after_tank.pressure_kpa) - tank_p1) < 1.0,
        "HUD pressure updates after breaths"
    )
    t.drop(vp)
    t.run_ticks(2)
    assert(not assert(gear_internals(vp)).connected, "HUD returns to disconnected when tank dropped")
    assert(#t.script_errors() == 0, "no handler failed in helmet internals suite")
end
