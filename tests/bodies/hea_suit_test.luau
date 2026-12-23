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
        if string.find(text, "headlamps", 1, true) then
            return text
        end
    end
    error("no headlamp line")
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
