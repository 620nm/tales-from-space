-- Wall-mounted security camera: draws power directly off a power cable on its
-- own tile (`tap = true`, falling back to a utility outlet port within cord
-- range; tg's camera takes 20 W, code/game/machinery/camera/camera.dm:2,33) and
-- hardwires directly to an addressed panel on that own-tile cable
-- (`auto_join = "tap"`), never hardwiring over remote outlet sockets so cameras
-- off cable still auto-connect wirelessly to the nearest online access point.
-- Maintenance follows camera.dm:220-230 and camera_construction.dm
-- (screwdriver panel, wirecutters deactivate, multitool status/reconnect,
-- crowbar disassembly back to `wall_frame`).
return {
    id = "security_camera",
    occupancy = {},
    entity_class = "installed",
    visual_layer = "overhead_entities",
    energy_network = "power",
    load_class = "equipment",
    name_label = "lunatic/tfs:entity.security_camera.name",
    name = "security camera",
    sprite = "security_camera",
    mount = true,
    tap = true,
    script = "security_camera",
    states = { "online", "in_use", "offline", "panel_open", "unpowered" },
    scripted_states = { "online", "in_use", "offline", "panel_open", "unpowered" },
    state_sprites = {
        online = "security_camera_on",
        in_use = "security_camera_in_use",
        offline = "security_camera_off",
        panel_open = "security_camera_panel",
        unpowered = "security_camera_off",
    },
    facing_sprites = {
        online = {
            north = "security_camera_on_n",
            south = "security_camera_on_s",
            east = "security_camera_on_e",
            west = "security_camera_on_w",
        },
        in_use = {
            north = "security_camera_in_use_n",
            south = "security_camera_in_use_s",
            east = "security_camera_in_use_e",
            west = "security_camera_in_use_w",
        },
        offline = {
            north = "security_camera_off_n",
            south = "security_camera_off_s",
            east = "security_camera_off_e",
            west = "security_camera_off_w",
        },
        panel_open = {
            north = "security_camera_panel_n",
            south = "security_camera_panel_s",
            east = "security_camera_panel_e",
            west = "security_camera_panel_w",
        },
        unpowered = {
            north = "security_camera_off_n",
            south = "security_camera_off_s",
            east = "security_camera_off_e",
            west = "security_camera_off_w",
        },
    },
    link = {
        device_link_interface = true,
        role = "endpoint",
        class = "camera",
        auto_join = "tap",
    },
    actions = {
        {
            id = "toggle_camera",
            gesture = "primary",
            route = "receiver",
            label = "lunatic/tfs:action.security_camera.toggle",
            held = { fact = "held.proto", value = "wirecutters" },
            target = { fact = "target.state", value = "panel_open" },
        },
        {
            id = "inspect_network",
            gesture = "primary",
            route = "receiver",
            label = "lunatic/tfs:action.security_camera.inspect_network",
            held = { fact = "held.proto", value = "multitool" },
        },
    },
    examine = {
        flavor = "A wall-mounted security camera linked into the station's wireless network.",
    },
    transitions = {
        {
            at = "online",
            to = "panel_open",
            tool = "screwdriver",
            sound = "smash",
            secs = 1.0,
            start = "You open the camera's maintenance panel.",
            done = "The camera's maintenance panel is open.",
        },
        {
            at = "in_use",
            to = "panel_open",
            tool = "screwdriver",
            sound = "smash",
            secs = 1.0,
            start = "You open the camera's maintenance panel.",
            done = "The camera's maintenance panel is open.",
        },
        {
            at = "offline",
            to = "panel_open",
            tool = "screwdriver",
            sound = "smash",
            secs = 1.0,
            start = "You open the camera's maintenance panel.",
            done = "The camera's maintenance panel is open.",
        },
        {
            at = "unpowered",
            to = "panel_open",
            tool = "screwdriver",
            sound = "smash",
            secs = 1.0,
            start = "You open the camera's maintenance panel.",
            done = "The camera's maintenance panel is open.",
        },
        {
            at = "panel_open",
            to = "online",
            tool = "screwdriver",
            sound = "smash",
            secs = 1.0,
            start = "You close the camera's maintenance panel.",
            done = "The camera's maintenance panel is closed.",
        },
        {
            at = "panel_open",
            sound = "smash",
            tool = "crowbar",
            secs = 3.0,
            gone = true,
            leaves = "wall_frame",
            yields = {
                ["machine_board.security_camera"] = 1,
                cable_coil = 6,
            },
            start = "You start prying the security camera off the wall.",
            done = "The security camera comes apart, leaving its frame on the wall.",
        },
    },
}
