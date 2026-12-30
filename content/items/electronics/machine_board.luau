local physical_profiles = require("@lib/physical_profiles")
-- One physical machine-board shell, programmed for the machine or
-- structure it will make a frame become. The variants are identities,
-- not procedures: the generic frame reads the installed board's target
-- and requirements, while each product keeps its own behavior in its
-- machine or structure file.
--
-- Stock-part sockets are derived from each product's `parts.slots`
-- (docs/CONTENT-SCHEMA.md §1.10b). A board lists only stack materials
-- which have no socket of their own.
return {
    id = "machine_board",
    entity_class = "carried",
    visual_layer = "item",
    motion_response = physical_profiles.loose_item1kg,
    name_label = "lunatic/tfs:entity.machine_board.name",
    name = "unprogrammed machine board",
    sprite = "board",
    inhand_sprite = { "held_board_l", "held_board_r" },
    category = "machine components",
    variants = {
        area_control = {
            name_label = "lunatic/tfs:entity.machine_board.area_control.name",
            name = "machine board (area control)",
            -- A STRUCTURE board, for the same reason the thermomachine's
            -- is one: what it builds has states, a transition table and
            -- -- here -- a wall to hang on, which is what a structure
            -- entry describes and a finished machine cannot.
            --
            -- tg's power control module (`/obj/item/electronics/apc`,
            -- apc_tool_act.dm:19-21), as a board: one board grammar for
            -- every assembly in this pack is worth more than tg's second
            -- kind of insert.
            --
            -- What it makes is the OPEN box. Which box that closes into is
            -- the card and the battery's to say (lib/power/area_box.luau).
            board = {
                structure = "area_box",
                parts = { cable_coil = 1 },
            },
        },
        air_alarm = {
            name_label = "lunatic/tfs:entity.machine_board.air_alarm.name",
            name = "machine board (air alarm)",
            -- A STRUCTURE board, the access point's argument exactly:
            -- what it builds hangs on a wall and has a transition
            -- table, which is what a structure entry describes.
            --
            -- tg DOES have an insert for this one -- `/obj/item/
            -- electronics/airalarm` (code/modules/atmospherics/
            -- machinery/air_alarm/air_alarm_interact.dm:186-188) -- but
            -- it is an "electronics" item rather than a circuit board,
            -- tg's second kind of insert. One board grammar for every
            -- assembly here is worth more than carrying both, so it is
            -- a board like everything else the wall frame reads.
            --
            -- tg hands three lengths of cable back off a finished alarm
            -- (`on_deconstruction`, air_alarm_interact.dm:94-101). One
            -- here, which is the number every board in this file asks
            -- for; the other five in the pile are the wall frame's.
            board = {
                structure = "air_alarm",
                parts = { cable_coil = 1 },
            },
        },
        security_camera = {
            name_label = "lunatic/tfs:entity.machine_board.security_camera.name",
            name = "machine board (security camera)",
            board = {
                structure = "security_camera",
                parts = { cable_coil = 1 },
            },
        },
        security_camera_console = {
            name_label = "lunatic/tfs:entity.machine_board.security_camera_console.name",
            name = "machine board (security camera console)",
            board = {
                machine = "security_camera_console",
                parts = { glass = 2 },
            },
        },
        chem_dispenser = {
            name_label = "lunatic/tfs:entity.machine_board.chem_dispenser.name",
            name = "machine board (chem dispenser)",
            -- tg machine_circuitboards.dm:752-762. The two matter bins,
            -- capacitor and servo are product sockets; the pane remains.
            board = {
                machine = "chem_dispenser",
                parts = { glass = 1 },
            },
        },
        chem_heater = {
            name_label = "lunatic/tfs:entity.machine_board.chem_heater.name",
            name = "machine board (reaction chamber)",
            -- tg machine_circuitboards.dm:803-809. Its micro-laser is a
            -- product socket and the pane is the remaining stack part.
            board = {
                structure = "chem_heater",
                parts = { glass = 1 },
            },
        },
        electrolyzer = {
            name_label = "lunatic/tfs:entity.machine_board.electrolyzer.name",
            name = "machine board (electrolyzer)",
            board = {
                structure = "electrolyzer",
                parts = {
                    cable_coil = 1,
                    glass = 1,
                },
            },
        },
        evaporator = {
            name_label = "lunatic/tfs:entity.machine_board.evaporator.name",
            name = "machine board (evaporator)",
            -- Baystation12, not tgstation, which has no such machine:
            -- code/game/objects/items/weapons/circuitboards/machinery/
            -- chemistry.dm:21-25 asks for a micro-laser, a capacitor and
            -- a matter bin. All three are product sockets on the
            -- structure itself, so only the stack materials are here.
            -- This target is a structure because it occupies a pipe run.
            board = {
                structure = "evaporator",
                parts = {
                    cable_coil = 1,
                    glass = 1,
                },
            },
        },
        chemdrobe = {
            name_label = "lunatic/tfs:entity.machine_board.chemdrobe.name",
            name = "machine board (ChemDrobe)",
            board = { machine = "chemdrobe" },
        },
        games_vendor = {
            name_label = "lunatic/tfs:entity.machine_board.games_vendor.name",
            name = "machine board (Good Clean Fun)",
            board = { machine = "games_vendor" },
        },
        nanomed_plus = {
            name_label = "lunatic/tfs:entity.machine_board.nanomed_plus.name",
            name = "machine board (NanoMed Plus)",
            board = { machine = "nanomed_plus" },
        },
        programming_terminal = {
            name_label = "lunatic/tfs:entity.machine_board.programming_terminal.name",
            name = "machine board (programming terminal)",
            -- tg builds consoles on a frame of their own rather than a
            -- machine frame, and that frame is finished with two glass
            -- panels for the screen
            -- (code/game/machinery/computer/buildandrepair.dm:18,92).
            -- This pack has one frame grammar, so the glass rides the
            -- board as every other stack material here does.
            board = {
                machine = "programming_terminal",
                parts = { glass = 2 },
            },
        },
        intake = {
            name_label = "lunatic/tfs:entity.machine_board.intake.name",
            name = "machine board (Liquid Intake)",
            board = {
                structure = "intake",
                parts = { cable_coil = 1, glass = 1 },
            },
        },
        pyrolyzer = {
            name_label = "lunatic/tfs:entity.machine_board.pyrolyzer.name",
            name = "machine board (pyrolyzer)",
            board = {
                structure = "pyrolyzer",
                parts = {
                    cable_coil = 1,
                    glass = 1,
                },
            },
        },
        network_router = {
            name_label = "lunatic/tfs:entity.machine_board.network_router.name",
            name = "machine board (network router)",
            -- tg's relay board asks for two servos, two lengths of cable
            -- and two subspace filters
            -- (machine_circuitboards.dm:160-168). The servos and the
            -- filters go: this pack models neither netspeed nor
            -- subspace, and a socket that scales nothing is a socket a
            -- player fills for no reason. The cable is tg's and stays,
            -- halved to the one unit every other board here asks for.
            board = {
                machine = "network_router",
                parts = { cable_coil = 1 },
            },
        },
        transceiver = {
            name_label = "lunatic/tfs:entity.machine_board.transceiver.name",
            name = "machine board (transceiver)",
            -- tg's bus mainframe board asks for two servos, a length
            -- of cable and a subspace filter
            -- (machine_circuitboards.dm:106-114). The servos and the
            -- filter model nothing here, per the router row's argument
            -- above; the cable is tg's and stays. The network and
            -- encryption sockets are the product's own and are derived
            -- (machines/transceiver.luau).
            board = {
                machine = "transceiver",
                parts = { cable_coil = 1 },
            },
        },
        reflection_chamber = {
            name_label = "lunatic/tfs:entity.machine_board.reflection_chamber.name",
            name = "machine board (reflection chamber)",
            board = {
                structure = "reflection_chamber",
                parts = {
                    cable_coil = 1,
                    metal = 5,
                },
            },
        },
        research_core = {
            name_label = "lunatic/tfs:entity.machine_board.research_core.name",
            name = "machine board (research core)",
            -- tg machine_circuitboards.dm:1076-1083 asks for two lengths of
            -- cable and a scanning module; the core carries no stock-part
            -- sockets yet, so the cable stays on the board.
            board = {
                machine = "research_core",
                parts = { cable_coil = 2 },
            },
        },
        research_console = {
            name_label = "lunatic/tfs:entity.machine_board.research_console.name",
            name = "machine board (research console)",
            -- tg computer_circuitboards.dm:471-479 on tg's computer frame and
            -- its two glass panels, matching the other consoles above.
            board = {
                machine = "research_console",
                parts = { glass = 2 },
            },
        },
        protolathe = {
            name_label = "lunatic/tfs:entity.machine_board.protolathe.name",
            name = "machine board (protolathe)",
            -- tg machine_circuitboards.dm:561-568 asks for two matter bins and
            -- two servos; the protolathe carries no stock-part sockets yet, so
            -- two cable lengths remain on the board like `research_core`.
            board = {
                machine = "protolathe",
                parts = { cable_coil = 2 },
            },
        },
        matter_lockbox = {
            name_label = "lunatic/tfs:entity.machine_board.matter_lockbox.name",
            name = "machine board (matter lockbox)",
            sprite = "command_board",
            board = { machine = "matter_lockbox" },
        },
        matter_conveyor = {
            name_label = "lunatic/tfs:entity.machine_board.matter_conveyor.name",
            name = "machine board (matter conveyor)",
            sprite = "command_board",
            board = { structure = "matter_conveyor", parts = { belt_stack = 1 } },
        },
        department_lathe = {
            name_label = "lunatic/tfs:entity.machine_board.department_lathe.name",
            name = "machine board (department lathe)",
            sprite = "command_board",
            board = { machine = "department_lathe" },
        },
        recycler = {
            name_label = "lunatic/tfs:entity.machine_board.recycler.name",
            name = "machine board (recycler)",
            sprite = "command_board",
            board = { machine = "recycler" },
        },
        thermomachine = {
            name_label = "lunatic/tfs:entity.machine_board.thermomachine.name",
            name = "machine board (temperature control unit)",
            -- tg machine_circuitboards.dm:406-415. The bins and lasers
            -- are sockets; cable and glass are stack materials. This
            -- target is a structure because it occupies a pipe run.
            board = {
                structure = "thermomachine",
                parts = {
                    cable_coil = 1,
                    glass = 1,
                },
            },
        },
        tool_vendor = {
            name_label = "lunatic/tfs:entity.machine_board.tool_vendor.name",
            name = "machine board (YouTool)",
            board = { machine = "tool_vendor" },
        },
        -- The steam turbine's three sections. tg's turbine boards ask for
        -- five lengths of cable and five iron sheets each
        -- (machine_circuitboards.dm:323-344); the section's part is the
        -- product's one socket and is derived, so the frame asks for it
        -- too, where tg fits it after assembly (turbine.dm:249-274).
        steam_inlet = {
            name_label = "lunatic/tfs:entity.machine_board.steam_inlet.name",
            name = "machine board (steam turbine inlet)",
            board = {
                structure = "steam_inlet",
                parts = { cable_coil = 5, metal = 5 },
            },
        },
        steam_core = {
            name_label = "lunatic/tfs:entity.machine_board.steam_core.name",
            name = "machine board (steam turbine core)",
            board = {
                structure = "steam_core",
                parts = { cable_coil = 5, metal = 5 },
            },
        },
        steam_exhaust = {
            name_label = "lunatic/tfs:entity.machine_board.steam_exhaust.name",
            name = "machine board (steam turbine exhaust)",
            board = {
                structure = "steam_exhaust",
                parts = { cable_coil = 5, metal = 5 },
            },
        },
        -- tg's computer board (computer_circuitboards.dm:241-244) on tg's
        -- computer frame and its two glass panels, the programming
        -- terminal's argument above.
        turbine_computer = {
            name_label = "lunatic/tfs:entity.machine_board.turbine_computer.name",
            name = "machine board (turbine control computer)",
            board = {
                machine = "turbine_computer",
                parts = { glass = 2 },
            },
        },
        tv = {
            name_label = "lunatic/tfs:entity.machine_board.tv.name",
            name = "machine board (television)",
            board = { machine = "tv" },
        },
        vendor = {
            name_label = "lunatic/tfs:entity.machine_board.vendor.name",
            name = "machine board (vending)",
            board = { machine = "vendor" },
        },
    },
}
