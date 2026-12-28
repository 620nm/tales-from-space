-- A green felt-topped wooden table; joins only other felt tables.
return {
    id = "felt_table",
    entity_class = "installed",
    visual_layer = "fixture",
    name_label = "lunatic/tfs:entity.felt_table.name",
    name = "felt table",
    sprite = "felt_table-0",
    occupancy = { "table" },
    surface = true,
    smooth = {
        group = "felt_tables",
        sprites = "felt_table",
    },
    examine = {
        flavor = "A wooden table inlaid with green baize.",
    },
}
