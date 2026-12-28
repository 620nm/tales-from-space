-- An engineer signs on wearing a stocked toolbelt AND a backpack. Like
-- tg (human_update_icons.dm:337-355; belt.dm:23-29), the worn mob belt
-- draws its four-direction waist icon unadorned while the loose belt on
-- the deck composes each stored tool's `stowed_sprite` in storage order.
-- Inventory rows track every stored tool, and the row LIST stays private
-- to its wearer.
t.world(
    [==[(
    name: "locker room",
    legend: {
        ' ': (composition: (substrate: Named("space"))),
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
    },
    levels: [
        (
            rows: [
                "#####",
                "#...#",
                "#####",
            ],
            structures: [(1, 1, "player_spawn"), (2, 1, "player_spawn")],
            items: [(3, 1, "toolbelt")],
        ),
    ],
    roof: [
        ".....",
        ".....",
        ".....",
    ],
)]==],
    7
)

local eng = t.join("engineer")
t.tick()

-- Both containers at once, which is the point: tg's engineer wears a
-- belt AND a backpack, and one slot could never hold both.
local worn = t.worn(eng)
assert(worn.belt == "toolbelt", "the belt is on the waist, got " .. tostring(worn.belt))
assert(worn.back == "backpack", "the backpack is still on the back")
assert(worn.uniform == "uniform_eng", "and the jumpsuit is still on")
assert(worn.id == "id_engineering", "and the ID is still clipped on")

-- Stocked from the belt's own roster, in order (tg belt.dm:119).
local belt = t.stored(eng, "belt")
assert(#belt == 7, "seven tools on the belt, got " .. #belt)
assert(
    table.concat(belt, ",") == "screwdriver,wrench,welder,crowbar,wirecutters,multitool,cable_coil",
    "the engineering tool suite, in order: " .. table.concat(belt, ",")
)

-- The bulky stock rides the pack instead, the headset with it, and the
-- pocket oxygen bottle every outfit carries in front of both.
local pack = t.stored(eng, "back")
assert(
    table.concat(pack, ",") == "metal,floor_tile,emergency_tank.oxygen,headset",
    "the pack keeps what a belt cannot: " .. table.concat(pack, ",")
)

local function index_of(layers: { string }, name: string): number?
    for n, layer in ipairs(layers) do
        if layer == name then
            return n
        end
    end
    return nil
end

local function drawn(name: string, viewer: number?, who: (number | SpecObservedTarget)?)
    return index_of(t.layers(viewer or eng, who), name) ~= nil
end

local function belt_art(layers: { string })
    local found = {}
    for _, layer in ipairs(layers) do
        if string.sub(layer, 1, 5) == "belt_" then
            table.insert(found, layer)
        end
    end
    return found
end

-- The worn belt draws its directional waist icon alone; object-scale
-- `belt_*` overlays belong on the loose belt entity, never the mob.
local mine = t.layers(eng)
assert(index_of(mine, "worn_toolbelt"), "the worn belt reached the wire")
assert(#belt_art(mine) == 0, "no object-scale belt overlays draw on the wearer")

-- The loose belt on the floor composes its contents over its base
-- sprite, in storage order: five pictures for seven tools (welder and
-- cable coil name no `stowed_sprite`).
local floor_belt = assert(t.target_at(eng, 3, 1, "toolbelt"))
assert(floor_belt, "a stocked belt lies on the deck")
local loose = t.layers(eng, floor_belt)
assert(loose[1] == "toolbelt", "the object's own picture is the base")
assert(
    table.concat(belt_art(loose), ",")
        == "belt_screwdriver,belt_wrench,belt_crowbar,belt_cutters,belt_multitool",
    "the object view lists its five pictured tools in storage order"
)

-- Pull the wrench (row 2) into a hand, then put it back (which appends
-- it at the end of storage).
t.take_from(eng, "belt", 2)
t.tick()
assert(t.hands(eng).held == "wrench", "the wrench is in hand")
assert(#t.stored(eng, "belt") == 6, "and off the belt")
assert(drawn("worn_toolbelt"), "the belt itself did not vanish")

t.store(eng, "belt")
t.tick()
assert(t.hands(eng).held == nil, "the hand is empty again")
assert(#t.stored(eng, "belt") == 7, "seven back on the belt")

-- NEGATIVE: a belt row is not a backpack row. Taking index 1 from the
-- BACK slot must hand over the pack's first item, never the belt's —
-- a TakeFrom that ignored its slot would silently loot the wrong bag.
t.take_from(eng, "back", 1)
t.tick()
assert(t.hands(eng).held == "metal", "the back slot answers for the back slot")
assert(#t.stored(eng, "belt") == 7, "the belt was not touched")

-- NEGATIVE: a row that does not exist changes nothing (a stale click
-- from a client whose panel is a tick behind).
t.swap_hands(eng)
local unavailable_ok, unavailable_error = pcall(function()
    t.take_from(eng, "belt", 99)
end)
assert(
    not unavailable_ok and tostring(unavailable_error):find("no observed item or slot", 1, true),
    "the disclosed belt has no ninety-ninth row to select"
)
t.tick()
assert(t.hands(eng).held == nil, "no such row, nothing taken")
assert(#t.stored(eng, "belt") == 7, "and nothing left the belt")

-- Another crewman sees the directional worn belt on the wearer with no
-- `belt_*` overlays; once the belt is dropped onto the deck, its live
-- storage order (wrench moved to the end) composes onto the floor item.
local mate = t.join()
t.tick()
local seen = t.layers(mate, eng)
assert(index_of(seen, "worn_toolbelt"), "a bystander sees the directional worn belt")
assert(#belt_art(seen) == 0, "and no object-scale belt overlays on the wearer")

local bx, by = t.pos(eng)
t.unequip(eng, "belt")
t.drop(eng)
t.tick()
assert(not drawn("worn_toolbelt", mate, eng), "unequipping removes the worn belt")
local dropped_belt = assert(t.target_at(mate, bx, by, "toolbelt"))
assert(
    table.concat(belt_art(t.layers(mate, dropped_belt)), ",")
        == "belt_screwdriver,belt_crowbar,belt_cutters,belt_multitool,belt_wrench",
    "dropped belt composes its current contents in storage order"
)

-- A medic wears tg's medical belt art (`surgical_kit` / `worn_surgical_kit`
-- / `held_surgical_kit_{l,r}`) rather than the engineer's utility belt.
-- Worn art stays unadorned; the loose belt composes each surgical tool's
-- first-party `stowed_sprite` in live storage order (diverging from tg's
-- `content_overlays = FALSE` on `belt/medical`, belt.dm:192-200).
t.world(
    [==[(
    name: "surgical belt room",
    legend: {
        ' ': (composition: (substrate: Named("space"))),
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
    },
    levels: [
        (
            rows: [
                "#####",
                "#...#",
                "#####",
            ],
            structures: [(1, 1, "player_spawn"), (2, 1, "player_spawn")],
            items: [(3, 1, "surgical_kit")],
        ),
    ],
    roof: [
        ".....",
        ".....",
        ".....",
    ],
)]==],
    7
)

local function has_layer(layers: { string }, name: string): boolean
    for _, layer in layers do
        if layer == name then
            return true
        end
    end
    return false
end

local function count_belt_overlays(layers: { string }): number
    local count = 0
    for _, layer in layers do
        if string.sub(layer, 1, 5) == "belt_" then
            count += 1
        end
    end
    return count
end

local med = t.join("medic")
local bystander = t.join()
t.tick()

assert(t.worn(med).belt == "surgical_kit", "medic wears surgical_kit at the waist")
assert(#t.stored(med, "belt") == 8, "eight surgical tools in the belt")

local med_self = t.layers(med)
assert(has_layer(med_self, "worn_surgical_kit"), "medic sees worn medical belt")
assert(not has_layer(med_self, "worn_toolbelt"), "medic does not wear utility toolbelt art")
assert(count_belt_overlays(med_self) == 0, "no object-scale belt overlays draw on the medic")

local med_seen = t.layers(bystander, med)
assert(has_layer(med_seen, "worn_surgical_kit"), "bystander sees worn medical belt")
assert(not has_layer(med_seen, "worn_toolbelt"), "bystander does not see utility toolbelt art")
assert(count_belt_overlays(med_seen) == 0, "bystander sees no object-scale belt overlays on the medic")

local floor_kit = assert(t.target_at(med, 3, 1, "surgical_kit"))
local floor_kit_layers = t.layers(med, floor_kit)
assert(floor_kit_layers[1] == "surgical_kit", "loose surgical_kit draws medical belt art")
assert(
    table.concat(belt_art(floor_kit_layers), ",")
        == "belt_scalpel,belt_hemostat,belt_retractor,belt_cautery,belt_circular_saw,belt_surgical_drill,belt_bone_gel,belt_suture",
    "loose surgical_kit composes all eight surgical tool overlays in storage order"
)

-- Pull scalpel (row 1) and return it to the end; pull hemostat (new row 1)
-- into the other hand so the dropped kit proves live storage order.
t.take_from(med, "belt", 1)
t.tick()
assert(t.hands(med).held == "scalpel", "scalpel taken from surgical kit")
t.store(med, "belt")
t.tick()
t.take_from(med, "belt", 1)
t.tick()
assert(t.hands(med).held == "hemostat", "hemostat taken from surgical kit")
t.swap_hands(med)
t.tick()
assert(t.hands(med).held == nil, "swapped to empty hand")

local mx, my = t.pos(med)
t.unequip(med, "belt")
t.tick()
local held_seen = t.layers(bystander, med)
assert(not has_layer(held_seen, "worn_surgical_kit"), "unequipping removes worn medical belt")
assert(
    has_layer(held_seen, "held_surgical_kit_l") or has_layer(held_seen, "held_surgical_kit_r"),
    "bystander sees held medical belt in hand"
)

t.drop(med)
t.tick()
local dropped_kit = assert(t.target_at(bystander, mx, my, "surgical_kit"))
local dropped_kit_layers = t.layers(bystander, dropped_kit)
assert(dropped_kit_layers[1] == "surgical_kit", "dropped surgical_kit draws medical belt art")
assert(
    table.concat(belt_art(dropped_kit_layers), ",")
        == "belt_retractor,belt_cautery,belt_circular_saw,belt_surgical_drill,belt_bone_gel,belt_suture,belt_scalpel",
    "dropped surgical_kit omits hemostat and puts returned scalpel last"
)
