-- The conveyor and the lathe take different routes back to their loose parts.
local controls = require("@helpers/ui_controls")

t.world(
    [==[(
    name: "Vault assembly bench",
    environment: (kind: Exact(terrestrial), gravity_m_s2: Exact(9.80665)),
    legend: {
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
    },
    levels: [(
        rows: ["#####", "#...#", "#...#", "#...#", "#####"],
        structures: [
            (2, 2, "player_spawn"),
            (1, 1, "machine_frame", "wired"), (3, 1, "machine_frame", "wired"),
        ],
        items: [
            (1, 2, "machine_board.matter_conveyor"), (1, 2, "micro_laser.tier2"),
            (1, 2, "capacitor.tier3"), (1, 3, "servo.tier4"), (2, 3, "belt_stack", { "units": 1 }),
            (3, 3, "machine_board.department_lathe"), (3, 2, "encryption_key.medical"),
            (2, 1, "id_medical"),
        ],
    )],
    roof: [".....", ".....", ".....", ".....", "....."],
)]==],
    0,
    "free_build"
)

local player = t.join()
t.run_seconds(1)

local function click(x: number, y: number, id: string): ()
    local target = assert(t.target_at(player, x, y, id), "visible " .. id)
    t.click(player, x, y, target)
    t.run_ticks(3)
end

local function fit(x: number, id: string): ()
    local south = id == "servo.tier4" or id == "belt_stack" or id == "machine_board.department_lathe"
    click(if id == "belt_stack" then 2 else x, if south then 3 else 2, id)
    assert(t.hands(player).held == id, "picked up " .. id)
    click(x, 1, "machine_frame")
    assert(t.hands(player).held == nil, "the frame took " .. id)
end

local function take_tool(id: string): ()
    t.take_from(player, "belt", assert(table.find(t.stored(player, "belt"), id)))
    t.tick()
    assert(t.hands(player).held == id, id .. " from the tool belt")
end

local function stow(): ()
    t.store(player, "belt")
    t.tick()
end

local function finish(x: number): ()
    take_tool("screwdriver")
    click(x, 1, "machine_frame")
    t.run_seconds(4.25)
    stow()
end

local function complete(x: number, last: string): ()
    finish(x)
    assert(assert(t.structure_at(x, 1)).state == "boarded", "cannot finish without " .. last)
    fit(x, last)
    finish(x)
end

local function pry(x: number, id: string): ()
    take_tool("screwdriver")
    click(x, 1, id)
    stow()
    take_tool("crowbar")
    click(x, 1, id)
    assert(assert(t.structure_at(x, 1)).id == "machine_frame", id .. " leaves a frame")
end

local board = "machine_board.matter_conveyor"
assert(assert(t.item_at(1, 2, board)).sprite == "command_board", "command-colored conveyor board")
fit(1, board)
local parts = { "micro_laser.tier2", "capacitor.tier3", "servo.tier4" }
for _, id in parts do
    fit(1, id)
end
complete(1, "belt_stack")
assert(assert(t.structure_at(1, 1)).id == "matter_conveyor", "one belt completes the conveyor")
pry(1, "matter_conveyor")
stow()
assert(assert(t.structure_at(1, 1)).state == "empty", "the conveyor leaves a bare frame")
assert(t.item_at(1, 1, board) ~= nil, "the conveyor board falls free")
local belt = assert(t.target_at(player, 1, 1, "belt_stack"), "the belt comes back")
assert(t.stack_count(belt) == 1, "the frame returns exactly one belt")
for _, id in parts do
    assert(t.item_at(1, 1, id) ~= nil, "recovered " .. id)
end

fit(3, "machine_board.department_lathe")
complete(3, "encryption_key.medical")
assert(assert(t.machine_at(3, 1)).id == "department_lathe", "the key completes the lathe")
assert(t.worn(player).id == "id_engineering", "the builder wears an engineering ID")
click(3, 1, "department_lathe")
assert(t.ui(player, "matter_vault") == nil, "the medical key refuses engineering access")
t.unequip(player, "id")
t.tick()
t.drop(player)
t.run_ticks(3)
click(2, 1, "id_medical")
t.equip(player)
t.run_ticks(3)
assert(t.worn(player).id == "id_medical", "the builder switched IDs")
click(3, 1, "department_lathe")
local scope = assert(t.ui_document(player, "matter_vault"), "the medical ID opens the lathe")
assert(controls.find(player, "/fabricate/scalpel", scope), "the key selects medical designs")
assert(controls.find(player, "/fabricate/wrench", scope) == nil, "no engineering designs")
t.ui_close(player, "matter_vault")
t.tick()

pry(3, "department_lathe")
assert(assert(t.structure_at(3, 1)).state == "boarded", "the frame retains the lathe board")
assert(t.count_items("encryption_key.medical") == 0, "the key is still inside the frame")
click(3, 1, "machine_frame")
assert(assert(t.structure_at(3, 1)).state == "wired", "the second pry frees the board")
local hands = t.hands(player)
assert(
    hands[1] == "machine_board.department_lathe" or hands[2] == "machine_board.department_lathe",
    "the lathe board comes back to the free hand"
)
assert(t.item_at(3, 1, "encryption_key.medical") ~= nil, "the original department key comes out")
assert(t.count_items("encryption_key.medical") == 1, "only one key comes back")
assert(#t.script_errors() == 0, "no script errors during assembly or teardown")
