local ui_controls = require("@helpers/ui_controls")

-- Inventory interactions use the same player commands as the slot UI.
local ARENA = [==[(
    name: "inventory laptop",
    legend: { '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])), '#': (composition: (components: [(component: "station_base"), (component: "wall")])) },
    levels: [
        (
            rows: ["#####", "#...#", "#...#", "#...#", "#####"],
            structures: [(2, 2, "player_spawn")],
            items: [(1, 2, "laptop"), (1, 3, "floppy_disk"),
                (1, 3, "floppy_disk"), (1, 1, "id_assistant"),
                (3, 1, "id_captain"), (2, 3, "backpack"), (3, 2, "backpack")],
        ),
    ],
    roof: [
        ".....",
        ".....",
        ".....",
        ".....",
        ".....",
    ],
)]==]

t.world(ARENA, 0)
local p = t.join()
t.run_ticks(3)
local function step()
    t.run_ticks(2)
end
local function body_hand_seat(hand: number): string
    return if hand == 0 then "left_grasper" else "right_grasper"
end
local function body_hand_site(hand: number): SpecItemSite
    return {
        Seat = {
            owner = { root = "Body", path = {} },
            seat = body_hand_seat(hand),
            at = { Index = 0 },
        },
    }
end
local function put_down()
    if t.hands(p).held == "floppy_disk" then
        t.move(p, "west")
        t.run_ticks(3)
        t.move(p, "south")
        t.run_ticks(3)
        t.drop(p)
        step()
        t.move(p, "north")
        t.run_ticks(3)
        t.move(p, "east")
        t.run_ticks(3)
    else
        t.drop(p)
    end
end
local function take(id: string, x: number?)
    local places: { [string]: { number } } = {
        ["floppy_disk"] = { 1, 3 },
        ["id_assistant"] = { 1, 1 },
        ["id_captain"] = { 3, 1 },
        ["screwdriver"] = { 3, 3 },
        ["backpack"] = { 2, 3 },
        ["laptop"] = { 1, 2 },
    }
    local px, py = t.pos(p)
    local at = if x then { x, 2 } elseif t.target_at(p, px, py, id) then { px, py } else places[id]
    t.click(p, at[1], at[2], (assert(t.target_at(p, at[1], at[2], id), id .. " is visible")))
    step()
    assert(t.hands(p).held == id, "picked up " .. id)
end
local function gesture(site: SpecItemSite, name: string)
    t.use_item_site(p, site, name)
    step()
end
local function apply(site: SpecItemSite)
    t.interact_item(p, site)
    step()
end
local function desktop()
    local ui = assert(t.ui(p), "desktop is open")
    local state = ui_controls.record(ui)
    return ui_controls.record(
        if state.script then ui_controls.record(state.script).data else state.data
    )
end
local function transfer_count(reason: string, seat: string?): number
    local count = 0
    for _, row in ipairs(t.ledger_rows("entity_transferred")) do
        if row.reason == reason and (seat == nil or row.to_seat == seat) then
            count += 1
        end
    end
    return count
end

take("laptop")
local laptop_hand = t.hands(p).active - 1
local held_laptop = body_hand_site(laptop_hand)
t.swap_hands(p)
step()
take("floppy_disk")
apply(held_laptop)
assert(t.hands(p).held == nil, "cartridge enters the laptop in the other hand")
assert(t.hands(p)[laptop_hand + 1] == "laptop", "insertion preserves the target hand")
gesture(held_laptop, "secondary")
assert(t.ui(p) == nil, "right-click only raises the held laptop lid")
gesture(held_laptop, "secondary")
gesture(held_laptop, "secondary")
assert(desktop().powered and desktop().cartridge, "held laptop powers and opens with its cartridge")
take("floppy_disk")
apply(held_laptop)
assert(t.hands(p).held == "floppy_disk", "occupied cartridge slot swaps into the inserting hand")
assert(
    transfer_count("media_insert", "drive") == 2 and transfer_count("media_eject") == 0,
    "cartridge replacement commits as one atomic media_insert transfer into the drive seat"
)
put_down()
step()
gesture(held_laptop, "shift_ctrl_primary")
assert(
    t.hands(p).held == "floppy_disk" and not desktop().cartridge,
    "declared modified click ejects from the other hand"
)
assert(transfer_count("media_eject") == 1, "modified click records one media_eject transfer")
put_down()
step()
take("id_assistant")
apply(held_laptop)
assert(t.hands(p).held == nil and desktop().card, "ID inserts into the held laptop")
take("id_captain")
apply(held_laptop)
assert(t.hands(p).held == "id_assistant", "ID replacement returns the original card")
put_down()
step()
gesture(held_laptop, "shift_ctrl_secondary")
assert(
    t.hands(p).held == "id_captain" and not desktop().card,
    "modified right-click ejects the replacement ID"
)
put_down()
step()

-- Use on the other hand names no direction. Disk in hand, laptop in the
-- other is the forward pair (the laptop's receiver row); laptop in hand,
-- disk in the other is offered reversed, and the same row judges the
-- other hand's disk as the implement.
local inserted = transfer_count("media_insert", "drive")
take("floppy_disk")
t.use_on_other(p)
step()
assert(
    t.hands(p).held == nil and t.hands(p)[laptop_hand + 1] == "laptop",
    "forward use on the other hand inserts the disk into the laptop"
)
assert(transfer_count("media_insert", "drive") == inserted + 1, "forward insertion is recorded")
gesture(held_laptop, "shift_ctrl_primary")
assert(t.hands(p).held == "floppy_disk", "the disk ejects back to the active hand")
local disk_hand = t.hands(p).active - 1
t.swap_hands(p)
step()
assert(
    t.hands(p).held == "laptop" and t.hands(p)[disk_hand + 1] == "floppy_disk",
    "laptop active, disk in the other hand"
)
t.use_on_other(p)
step()
assert(
    t.hands(p).held == "laptop" and t.hands(p)[disk_hand + 1] == nil,
    "reverse use on the other hand inserts the other hand's disk"
)
assert(transfer_count("media_insert", "drive") == inserted + 2, "reverse insertion is recorded")
for _, line in ipairs(t.messages(p)) do
    assert(not line:find("can't use those two together", 1, true), "no dead-end message: " .. line)
end
t.swap_hands(p)
step()
gesture(held_laptop, "shift_ctrl_primary")
assert(t.hands(p).held == "floppy_disk", "the reversed disk ejects like any other")
put_down()
step()
take("id_assistant")
local card_hand = t.hands(p).active - 1
t.swap_hands(p)
step()
t.use_on_other(p)
step()
assert(
    t.hands(p).held == "laptop" and t.hands(p)[card_hand + 1] == nil,
    "reverse use on the other hand inserts the other hand's ID card"
)
t.swap_hands(p)
step()
gesture(held_laptop, "shift_ctrl_secondary")
assert(t.hands(p).held == "id_assistant", "the reversed ID ejects to the active hand")
put_down()
step()

-- Empty-hand navigation remains separate from item-pair commands.
t.ui_close(p)
step()
apply(held_laptop)
assert(t.hands(p).held == nil and t.ui(p) == nil, "empty-hand pair command does nothing")
t.swap_hands(p)
step()
assert(t.hands(p).held == "laptop" and t.ui(p) == nil, "hand selection does not use the laptop")
apply(held_laptop)
assert(t.hands(p).held == "laptop" and t.ui(p) == nil, "active square does not self-use")
t.swap_hands(p)
step()
take("backpack")
t.equip(p)
step()
assert(t.worn(p).back == "backpack", "outer bag is worn")
if t.hands(p).held ~= nil then
    put_down()
    step()
end
t.swap_hands(p)
step()
apply({
    Seat = {
        owner = { root = "Body", path = {} },
        seat = "back",
        at = { Index = 0 },
    },
})
assert(
    t.hands(p).held == nil and t.stored(p, "back")[1] == "laptop",
    "a worn container stows the held laptop after handlers decline"
)

local stored_laptop: SpecItemSite = {
    Seat = {
        owner = {
            root = "Body",
            path = { { seat = "back", at = { Index = 0 } } },
        },
        seat = "storage",
        at = { Index = 0 },
    },
}
take("floppy_disk")
apply(stored_laptop)
assert(t.hands(p).held == nil, "cartridge inserts into a laptop in a worn bag")
gesture(stored_laptop, "secondary")
assert(desktop().cartridge, "stored laptop exposes its inserted cartridge")
gesture(stored_laptop, "shift_ctrl_primary")
assert(t.hands(p).held == "floppy_disk", "stored laptop ejects to the active hand")
put_down()
step()
t.ui_close(p)
step()
apply(stored_laptop)
assert(t.hands(p).held == nil, "empty-hand pair command does not take a stored laptop")
t.take_from(p, "back", 1)
step()
assert(t.hands(p).held == "laptop", "empty-hand navigation takes the stored laptop")
t.swap_hands(p)
step()
take("backpack", 3)
local inner_hand = t.hands(p).active - 1
t.swap_hands(p)
step()
apply(body_hand_site(inner_hand))
assert(t.hands(p).held == nil, "other held bag collects the laptop")
local held_stored_laptop: SpecItemSite = {
    Seat = {
        owner = {
            root = "Body",
            path = { { seat = body_hand_seat(inner_hand), at = { Index = 0 } } },
        },
        seat = "storage",
        at = { Index = 0 },
    },
}
take("floppy_disk")
apply(held_stored_laptop)
assert(t.hands(p).held == nil, "cartridge inserts into a laptop inside the other held bag")
gesture(held_stored_laptop, "secondary")
assert(desktop().cartridge, "held bag laptop opens its desktop")
gesture(held_stored_laptop, "shift_ctrl_primary")
assert(t.hands(p).held == "floppy_disk", "held bag laptop ejects its cartridge")
put_down()
step()
t.swap_hands(p)
step()
apply({
    Seat = {
        owner = { root = "Body", path = {} },
        seat = "back",
        at = { Index = 0 },
    },
})
assert(
    t.hands(p).held == nil and t.stored(p, "back")[1] == "backpack",
    "inner bag nests in worn bag"
)
local nested_laptop: SpecItemSite = {
    Seat = {
        owner = {
            root = "Body",
            path = {
                { seat = "back", at = { Index = 0 } },
                { seat = "storage", at = { Index = 0 } },
            },
        },
        seat = "storage",
        at = { Index = 0 },
    },
}
take("floppy_disk")
apply(nested_laptop)
assert(t.hands(p).held == nil, "cartridge inserts through the nested bag path")
gesture(nested_laptop, "secondary")
assert(desktop().cartridge, "nested laptop remains the same powered computer")
gesture(nested_laptop, "shift_ctrl_primary")
assert(
    t.hands(p).held == "floppy_disk" and not desktop().cartridge,
    "nested cartridge ejection preserves the target and updates its desktop"
)
gesture(nested_laptop, "alt_primary")
assert(t.ui(p) == nil, "Alt-click closes the nested laptop and dismisses its desktop")
gesture(nested_laptop, "secondary")
assert(t.ui(p) == nil, "normal use raises the nested lid without opening a desktop")
gesture(nested_laptop, "secondary")
assert(desktop().powered, "nested laptop keeps power when its lid closes")
