-- A flush floor socket with a hinged lid over three independent
-- cable-layer power lamps. The lid hides the lamps and never changes
-- electrical delivery. Each lamp folds the engine's five layer states into
-- this pack's three pictures: disconnected; connected (a cable that is not
-- carrying); active (a cable that is, reserve included). The network lamps
-- above them are part of the open picture and always dead.
-- Layer states and feed selection follow the engine's
-- docs/content-schema/fixture-states.md and docs/power/topology.md.
return {
    id = "utility_outlet_port",
    occupancy = {},
    entity_class = "installed",
    visual_layer = "fixture",
    energy_network = "power",
    name_label = "lunatic/tfs:entity.utility_outlet_port.name",
    name = "utility outlet port",
    -- The closed lid is the default. Each cable-layer lamp keeps its own
    -- reading whichever state the lid is in.
    sprite = "utility_outlet_port",
    states = { "closed", "open" },
    state_sprites = {
        closed = "utility_outlet_port",
        open = "utility_outlet_port_open",
    },
    fixture = "Outlet",
    script = "utility_outlet_port",
    actions = {
        {
            id = "open",
            gesture = "primary",
            route = "receiver",
            label = "lunatic/tfs:action.open",
            target = { fact = "target.state", value = "closed" },
            visible = { fact = "held.present", value = "false" },
        },
        {
            id = "close",
            gesture = "primary",
            route = "receiver",
            label = "lunatic/tfs:action.close",
            target = { fact = "target.state", value = "open" },
            visible = { fact = "held.present", value = "false" },
        },
    },
    -- First match wins, so a device this port both powers and networks
    -- comes before either alone. Looks are content/connection_looks.luau.
    hover_connections = {
        state = "open",
        rules = {
            { needs = { "energy_served", "link_joined" }, look = "powered_networked" },
            { needs = { "link_joined" }, look = "networked" },
            { needs = { "energy_served" }, look = "powered" },
            { needs = { "energy_selected" }, look = "unpowered" },
            { needs = { "energy_reach" }, look = "in_range" },
        },
    },
    appearance = {
        channels_in_states = { "open" },
        channels = {
            l1 = {
                disconnected = "uop_pow_l1_disconnected",
                inactive = "uop_pow_l1_connected",
                starved = "uop_pow_l1_connected",
                emergency = "uop_pow_l1_active",
                nominal = "uop_pow_l1_active",
            },
            l2 = {
                disconnected = "uop_pow_l2_disconnected",
                inactive = "uop_pow_l2_connected",
                starved = "uop_pow_l2_connected",
                emergency = "uop_pow_l2_active",
                nominal = "uop_pow_l2_active",
            },
            l3 = {
                disconnected = "uop_pow_l3_disconnected",
                inactive = "uop_pow_l3_connected",
                starved = "uop_pow_l3_connected",
                emergency = "uop_pow_l3_active",
                nominal = "uop_pow_l3_active",
            },
        },
    },
    category = "power",
    examine = {
        flavor = "A flush metal plate in the deck, with a hinged lid over one "
            .. "recessed socket. Under the lid are two rows of three lamps. "
            .. "The upper row is dead. In the lower row a red, a yellow and a "
            .. "blue lamp report the power layer of that color beneath the "
            .. "floor: gray for no cable, dim for connected, bright for active. "
            .. "With the lid open, green arrows show powered connections, "
            .. "flat-ended amber lines show unpowered ones, paired blue lines "
            .. "show network connections, and faint dashed arrows show "
            .. "reachable alternatives.",
    },
}
