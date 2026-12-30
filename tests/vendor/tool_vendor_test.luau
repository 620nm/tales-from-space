local ui_controls = require("@helpers/ui_controls")

-- The tool vendor, beside the softdrinks machine: same behavior, a
-- different shelf. It proves the mechanism is generic — the engine
-- has no word for either machine, so a second one costs two content
-- files and nothing else.
t.world(
    [==[(
    name: "tool room",
    legend: {
        ' ': (composition: (substrate: Named("space"))),
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
        'o': (composition: (components: [(component: "station_base"), (component: "floor_tiles")]), fixture: Some(Outlet)),
        'a': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        'g': (composition: (components: [(component: "station_base"), (component: "floor_tiles")]), fixture: Some(Generator)),
    },
    levels: [
        (
            rows: [
                "#####",
                "#o..#",
                "#a.g#",
                "#####",
            ],
            structures: [(1, 1, "player_spawn"), (1, 2, "apn")],
            machines: [(2, 1, "tool_vendor"), (2, 2, "vendor")],
            conduits: [
                (x: 1, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 1, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 2, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 2, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 3, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 3, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 1, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 1, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 2, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 2, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 3, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 3, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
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
    7
)

local p = t.join()
t.tick()

-- Dense, and it wobbles when shoved: the shared vendor script.
t.move(p, "east")
t.tick()
local x, y = t.pos(p)
assert(x == 1 and y == 1, "tool vendors are solid too")
assert(table.concat(t.messages(p), "\n"):find("wobbles", 1, true), "the shared move.bump fired")

-- Its clean-room shelf document is stocked from ITS OWN list.
t.click(p, 2, 1, assert(t.target_at(p, 2, 1)))
t.tick()
local ui = ui_controls.record(assert(t.ui(p), "clicking the tool vendor opens its window"))
assert(ui.document == "script", "the generic shelf script document")
local data = ui_controls.record(ui.data)
assert(data.kind == "shelf", "the pack shelf view")
assert(data.notice == "Tools for tools.", "and its own ad copy")
local shelf: { [string]: ui_controls.Record } = {}
local products = ui_controls.rows(data.products)
for _, rec in ipairs(products) do
    shelf[ui_controls.text(rec.item)] = rec
end
-- This is the complete TfS tool roster, not only tg's base YouTool
-- stock. Keep the explicit inventory here as the tripwire: every
-- currently implemented tool has a named expectation, and removing
-- one from the machine fails this spec.
local tools = {
    "cable_coil",
    "crowbar",
    "welder",
    "wirecutters",
    "wrench",
    "analyzer",
    "screwdriver",
    "multitool",
    "rpd",
    "pipe_painter",
    "solid_scrubber",
    "bilge_siphon",
    "gas_bleeder",
    "decal_painter",
    "decal_eraser",
    "light_replacer",
    "mop",
    "bucket",
    "mop_bucket",
    "janitor_trolley",
    "light_bulb",
    "light_tube",
    "toolbelt",
    "toolbox",
    "box_lights",
}
-- The second shelf: what a framed machine is built out of. tg's Robco
-- Tool Maker stocks the stock parts (vending/engineering.dm:29-30). Boards
-- on this shelf let builders assemble the vault and lathes from scratch.
--
-- Every part here is the PLAIN rung of its ladder (lib/stock_parts.luau
-- argues the ladder). A better one is something you find, so the shelf
-- sells tier one and no variant of it appears in this roster.
local parts = {
    "matter_bin",
    "micro_laser",
    "capacitor",
    "servo",
    "scanning_module",
    -- The sixth kind of stock part, and the one with no tg ancestor at
    -- all: a network card is what gives a box an ADDRESS
    -- (docs/DEVICES.md SS5a). It is on an open shelf because an address
    -- is an identifier and never a credential -- there is nothing here
    -- to gate.
    "network_card",
    -- What an area box runs its room off; no lathe makes one here.
    "battery",
    -- tg's Engi-Vend sells door circuits (vending/engivend.dm:15).
    "airlock_electronics",
    "machine_board.thermomachine",
    "machine_board.intake",
    "machine_board.matter_lockbox",
    "machine_board.matter_conveyor",
    "machine_board.department_lathe",
    "machine_board.recycler",
    -- The steam turbine's boards and tier-one parts (machines/tool_vendor.luau).
    "machine_board.steam_inlet",
    "machine_board.steam_core",
    "machine_board.steam_exhaust",
    "machine_board.turbine_computer",
    "compressor_part",
    "rotor_part",
    "stator_part",
    "airlock_button_fitting",
    "machine_board.area_control",
    -- The air alarm hangs in the same wall frame the area box does
    -- and is built out of the same ladder, so its board is on the same
    -- shelf (machines/tool_vendor.luau).
    "machine_board.air_alarm",
    "machine_board.security_camera",
    "machine_board.security_camera_console",
    "machine_board.network_router",
    "machine_board.transceiver",
    -- The same keys configure a transceiver and a department lathe.
    "encryption_key",
    "encryption_key.common",
    "encryption_key.engineering",
    "encryption_key.medical",
    "encryption_key.security",
    "encryption_key.command",
    "machine_board.programming_terminal",
    -- The air sensor's fitting hangs on the same shelf as the boards: a
    -- shipped world must be able to mount the instrument its scripts
    -- read the air through (machines/tool_vendor.luau).
    "air_sensor_fitting",
    -- Belts and what switches them: tg sells these by the crate.
    "belt_stack",
    "belt_lever_fitting",
    "belt_button_fitting",
}
-- The third shelf, and the only row here that is neither a tool nor
-- something a frame is built out of: blank media. A disk is how work
-- typed at a programming terminal LEAVES the room it was typed in
-- (content/items/floppy_disk.luau), and nothing else on this station
-- sells one.
local media = {
    "floppy_disk",
}
for _, item in ipairs(tools) do
    assert(shelf[item], item .. " is missing from the tool vendor")
    assert(shelf[item].category == "Tools", item .. " is not under Tools")
    assert(shelf[item].sprite ~= "missing", item .. " does not resolve to atlas art")
    assert(ui_controls.number(shelf[item].stock) > 0, item .. " has no displayed stock")
end
for _, item in parts do
    assert(shelf[item], item .. " is missing from the tool vendor")
    assert(shelf[item].category == "Parts", item .. " is not under Parts")
    assert(shelf[item].sprite ~= "missing", item .. " does not resolve to atlas art")
    assert(ui_controls.number(shelf[item].stock) > 0, item .. " has no displayed stock")
end
local lockboxes = ui_controls.number(shelf["machine_board.matter_lockbox"].stock)
assert(ui_controls.number(shelf.matter_bin.stock) >= lockboxes * 4, "all lockboxes have bins")
for _, item in ipairs(media) do
    assert(shelf[item], item .. " is missing from the tool vendor")
    assert(shelf[item].category == "Media", item .. " is not under Media")
    assert(shelf[item].sprite ~= "missing", item .. " does not resolve to atlas art")
    assert(ui_controls.number(shelf[item].stock) > 0, item .. " has no displayed stock")
end
assert(
    #products == #tools + #parts + #media,
    "the tool shelf and its asserted roster drifted apart"
)
assert(
    shelf.cable_coil.sprite == "coil",
    "item ids that differ from their sprite still select their atlas art"
)
assert(shelf.cola == nil, "the tool vendor does not sell cola")
assert(shelf.phase_lance == nil, "the tool vendor does not sell the Chief Engineer phase lance")

-- The additions are not merely rows in a window: each row resolves to
-- its real item prototype when vended. The light tube covers the long
-- replacement fitting too, and the two boxes prove stocked containers
-- survive the same route.
local additions = {
    "rpd",
    "pipe_painter",
    "solid_scrubber",
    "bilge_siphon",
    "gas_bleeder",
    "decal_painter",
    "decal_eraser",
    "light_replacer",
    "mop",
    "bucket",
    "mop_bucket",
    "janitor_trolley",
    "light_bulb",
    "light_tube",
    "toolbox",
    "box_lights",
    -- The parts shelf goes through the very same route: the boards and
    -- the stock parts a framed machine is assembled from
    -- (thermomachine_construction_test.luau walks what they build, and
    -- parts_test.luau walks what a better rung is worth).
    "matter_bin",
    "micro_laser",
    "capacitor",
    "servo",
    "scanning_module",
    "machine_board.thermomachine",
    "machine_board.intake",
    "machine_board.matter_lockbox",
    "machine_board.matter_conveyor",
    "machine_board.department_lathe",
    "machine_board.recycler",
}
for _, item in additions do
    assert(t.count_items(item) == 0)
    local spawned_before = #t.ledger_rows("ItemSpawned")
    ui_controls.vend(p, item)
    t.tick()
    assert(t.count_items(item) == 1, item .. " did not dispense")
    local spawned = t.ledger_rows("ItemSpawned")
    local row = assert(spawned[spawned_before + 1], item .. " spawned row")
    local actor = row.actor
    assert(actor.kind == "script", item .. " was attributed to the vendor script")
    assert(actor.triggered_by ~= nil, item .. " names the buyer who triggered it")
end

-- A later purchase reads the saved count of every earlier sale, even on the
-- largest shelf. A truncated stock field would replenish the lockbox boards.
local updated = ui_controls.record(ui_controls.record(t.ui(p)).data)
local remaining = 0
for _, rec in ui_controls.rows(updated.products) do
    if rec.item == "machine_board.matter_lockbox" then
        remaining = ui_controls.number(rec.stock)
    end
end
assert(remaining == lockboxes - 1, "the vendor remembers the lockbox board it dispensed")

-- act('vend') names WHICH shelf; the item lands at the machine's feet
-- and the ledger names the vendor script triggered by the buyer.
assert(t.count_items("wrench") == 0)
local wrench_before = #t.ledger_rows("ItemSpawned")
ui_controls.vend(p, "wrench")
t.tick()
assert(t.count_items("wrench") == 1, "the named product dispensed")
assert(t.count_items("crowbar") == 0, "and only that one")
assert(table.concat(t.sounds(p), "\n"):find("vend", 1, true), "the vend clunk played")
local wrench_row = assert(t.ledger_rows("ItemSpawned")[wrench_before + 1], "wrench spawned row")
local wrench_actor = wrench_row.actor
assert(wrench_actor.kind == "script", "UI act attributes the vendor script")
assert(wrench_actor.triggered_by ~= nil, "and names the buyer who triggered it")

-- NEGATIVE: the client is hostile. A product this machine does not stock
-- mints nothing at all — not the first product, not a fallback, and
-- certainly not an arbitrary prototype named by the payload.
assert(not ui_controls.has_product(p, "cola"), "excluded product has no rendered control")
t.tick()
assert(t.count_items("cola") == 0, "a machine cannot be talked into stock it lacks")
assert(not ui_controls.has_product(p, "id_engineering"), "excluded product has no rendered control")
t.tick()
assert(t.count_items("id_engineering") == 0, "nor into minting an ID card")

-- NEGATIVE: closing the window disarms acts, as for any machine.
t.ui_close(p)
assert(not ui_controls.has_product(p, "wrench"), "closing removes the shelf control")
t.tick()
assert(t.count_items("wrench") == 1, "no window, no vending")

-- The machine next door is a DIFFERENT shelf through the same code.
t.click(p, 2, 2, assert(t.target_at(p, 2, 2)))
t.tick()
local cola_ui = ui_controls.record(t.ui(p))
local cola_data = ui_controls.record(cola_ui.data)
local cola_product = ui_controls.rows(cola_data.products)[1]
assert(cola_product.item == "cola", "the softdrinks machine still sells softdrinks")
ui_controls.vend(p, "cola")
t.tick()
assert(t.count_items("cola") == 1, "and dispenses them")

-- What no hand can take stands in the machine, and the buyer pulls it out.
t.ui_close(p)
local bought = assert(t.target_at(p, 2, 1, "janitor_trolley"), "the cart stands in the machine")
t.pull(p, 2, 1, bought)
t.tick()
t.move(p, "south")
t.run_seconds(0.5)
assert(t.target_at(p, 1, 1, "janitor_trolley"), "the buyer pulls it out")
