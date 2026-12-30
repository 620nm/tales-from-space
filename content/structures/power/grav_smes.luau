-- The gravity battery: eight welded parts become one machine on a 3x3
-- footprint, anchored on its center tile.
--
-- Cells are row-major from the north-west, so footprint cell r * 3 + c + 1
-- wears sprite `<stage>_<r>_<c>`; the south emitter cell is cell 8, which
-- is the only one a glass panel fits (lib/power/grav_smes.luau). Not opaque.
--
-- ASSEMBLY, pack-tuned (tg has no such machine): welded, then metal for the
-- yoke clamps, one coil of cable, nine lengths of pipe (which plumb the
-- internal 1,000 L liquid-helium cryostat jacket; unbolting them vents any
-- stored helium), metal for the casing, and glass for the status panel. Each
-- step runs backwards with the opposite tool and returns what it cost. Welded
-- joints are permanent, and the screen stays in while the machine runs: both
-- are steps that only refuse. The weld is a script (lib/power/grav_smes.luau).
--
-- RUNNING STATES are a script's (lib/power/grav_smes_run.luau) and
-- `scripted_states` hands them over: the disc over the center tile rides
-- the center cell's stack on a layer above standing things, and the
-- south cell wears one status glyph per `<run state>_<status>` state.
--
-- POWER & CRYOSTAT. One store, one bridge, four cable cells (the middle of
-- each edge, keeping the SMES's line roles), and one unified unpowered
-- 1,000 L canister plumbed on all four cardinal emitter edges (`port_cells =
-- { 1, 5, 7, 3 }`, N/E/S/W, with no pipe facing orientation; `vent_cell = 1`).
-- The vessel accepts and passes through any piped material, while
-- superconductivity still requires cold liquid helium (up to 50 MJ at 2.7 K,
-- `lib/power/grav_battery_tuning.luau`; without cold helium the bank sits at
-- its 1 MJ floor and spawns at 1 MJ so unfilled units never start in excess).
-- Both `store.capacity_j` and `store.charge_j` are script-writable so the
-- slow thermal loop tracks temperature limits and bills heating as slow
-- self-discharge. The gravity field covers 30 tiles of connected deck while
-- `SELF_DRAW_W` (3 kW) is paid.
local assembly = require("@lib/assembly")
local run = require("@lib/power/grav_smes_run")
local tuning = require("@lib/power/grav_battery_tuning")
local ui_label = require("@lib/ui_label")
local welding = require("@lib/welding")

local STATUSES = run.STATUSES
local ANCHOR_CELL = 5
local SOUTH_CELL = 8
local DISC_LAYER = "overhead_entities"

local CLAMP_METAL = 8
local CABLE_COILS = 30
local PIPE_LENGTHS = 9
local CASING_METAL = 16
local SCREEN_GLASS = 1

local MESSAGE = "lunatic/tfs:lib.grav_smes."

-- A step this machine never takes, for the reason `key` says.
local function refused(key: string): { { [string]: any } }
    return { { when = true, label = ui_label.pack(MESSAGE .. key) } }
end

local footprint = {}
for row = 0, 2 do
    for column = 0, 2 do
        footprint[row * 3 + column + 1] = { at = { column - 1, row - 1 } }
    end
end

-- The port cells, as `bridge.ports.cells` counts them (from 0 over the
-- footprint above), with the compass key that qualifies each one's
-- slot properties.
local PORTS = {
    { cell = 1, key = "engine.cell.north" },
    { cell = 5, key = "engine.cell.east" },
    { cell = 7, key = "engine.cell.south" },
    { cell = 3, key = "engine.cell.west" },
}
local PORT_ROLES: { [string]: string } = { l1 = "output", l2 = "input", l3 = "output" }

local port_cells = {}
local default_props: { [string]: string } = {}
local properties: { [string]: { read: { string }, write: { string }? } } = {
    ["store.charge_j"] = { read = { "panel", "script" }, write = { "script" } },
    ["store.capacity_j"] = { read = { "panel", "script" }, write = { "script" } },
    ["store.level"] = { read = { "panel", "script" } },
    ["store.state"] = { read = { "panel", "script" } },
    ["store.unlimited"] = { read = { "panel", "script" } },
    ["store.took"] = { read = { "panel", "script" } },
    ["store.gave"] = { read = { "panel", "script" } },
    ["store.fed"] = { read = { "panel", "script" } },
    ["store.on_reserve"] = { read = { "panel", "script" } },
    holding_kpa = { read = { "panel", "script" } },
    rated_kpa = { read = { "panel", "script" } },
    input_on = { read = { "panel", "script" }, write = { "script" } },
    output_on = { read = { "panel", "script" }, write = { "script" } },
    input_limit_w = { read = { "panel", "script" }, write = { "script" } },
    output_limit_w = { read = { "panel", "script" }, write = { "script" } },
    internal_load = { read = { "panel", "script" }, write = { "script" } },
    ["internal_load.supplied"] = { read = { "panel", "script" } },
    ["gravity_source.on"] = { read = { "panel", "script" }, write = { "script" } },
    ["gravity_source.effective"] = { read = { "panel", "script" } },
    ports = { read = { "panel", "script" } },
}
for cell_idx, port in PORTS do
    port_cells[#port_cells + 1] = port.cell
    for channel, role in PORT_ROLES do
        default_props[`{port.key}.{channel}`] = role
    end
    for layer = 0, 2 do
        properties[`ports.{cell_idx - 1}.{layer}.mode`] =
            { read = { "panel", "script" }, write = { "script" } }
    end
end

local function stage_row(stage: string): { any }
    local cells: { any } = {}
    for row = 0, 2 do
        for column = 0, 2 do
            cells[row * 3 + column + 1] = `grav_smes_{stage}_{row}_{column}`
        end
    end
    return cells
end

local function disc(animation: string): { sprite: string, visual_layer: string }
    return { sprite = `grav_disc_{animation}`, visual_layer = DISC_LAYER }
end

local function stack_cell(base: any, extras: { any }): { any }
    local out: { any } = {}
    if type(base) == "table" and base.sprite == nil then
        for _, item in base do
            out[#out + 1] = item
        end
    else
        out[#out + 1] = base
    end
    for _, item in extras do
        out[#out + 1] = item
    end
    return out
end

local states = { "welded", "clamped", "wired", "piped", "cased", "standby" }
local state_sprites: { [string]: { any } } = {}
for _, state in states do
    state_sprites[state] = stage_row(state)
end

-- The animations: the disc joins the center cell's stack.
for _, animation in { "startup", "active", "shutdown" } do
    states[#states + 1] = animation
    local cells = stage_row(animation)
    cells[ANCHOR_CELL] = { cells[ANCHOR_CELL], disc(animation) }
    state_sprites[animation] = cells
end

-- The steady states wear a status glyph on the south cell.
local standby_dresses = { "standby" }
local running_dresses = { "startup", "active", "shutdown" }
local scripted_states = { "standby", "startup", "active", "shutdown" }
for _, phase in { "standby", "active" } do
    for _, status in STATUSES do
        local state = `{phase}_{status}`
        states[#states + 1] = state
        scripted_states[#scripted_states + 1] = state
        local dress_list = if phase == "standby" then standby_dresses else running_dresses
        dress_list[#dress_list + 1] = state
        local cells: { any } = {}
        for index, picture in state_sprites[phase] do
            cells[index] = picture
        end
        cells[SOUTH_CELL] = { cells[SOUTH_CELL], `grav_led_{status}` }
        state_sprites[state] = cells
    end

    -- Quench warning states stack the animated 3x3 cryo-venting overlay over
    -- every cell plus the overtemp glyph on the south panel.
    local quench_state = `{phase}_quench`
    states[#states + 1] = quench_state
    scripted_states[#scripted_states + 1] = quench_state
    local dress_list = if phase == "standby" then standby_dresses else running_dresses
    dress_list[#dress_list + 1] = quench_state
    local quench_cells: { any } = {}
    for row = 0, 2 do
        for column = 0, 2 do
            local index = row * 3 + column + 1
            local venting = `grav_smes_venting_{row}_{column}`
            local extras: { any } = if index == SOUTH_CELL
                then { "grav_led_overtemp", venting }
                else { venting }
            quench_cells[index] = stack_cell(state_sprites[phase][index], extras)
        end
    end
    state_sprites[quench_state] = quench_cells
end

-- One picture for every facing: a turn moves the cells, and each cell then
-- wears the part of the picture that belongs where it has come to stand.
local FACINGS = { "south", "west", "north", "east" }
local function every_way(cells: { any }): { [string]: { any } }
    local rows: { [string]: { any } } = {}
    for quarters, facing in FACINGS do
        local row = table.create(#cells)
        for index, cell in footprint do
            local x, y = cell.at[1], cell.at[2]
            for _ = 2, quarters do
                x, y = -y, x
            end
            row[index] = cells[(y + 1) * 3 + x + 2]
        end
        rows[facing] = row
    end
    return rows
end
for state, cells in state_sprites do
    state_sprites[state] = every_way(cells) :: any
end

local entry: { [string]: any } = {
    id = "grav_smes",
    entity_class = "installed",
    visual_layer = "fixture",
    energy_network = "power",
    name_label = "lunatic/tfs:entity.grav_smes.name",
    name = "gravity battery",
    sprite = "grav_smes_standby_1_1",
    occupancy = { "machine" },
    category = "power",
    script = "grav_smes",
    examine = {
        flavor = "Four emitters and four supermagnet rings, welded around a core.",
    },
    footprint = footprint,
    facings = FACINGS,
    states = states,
    palette_states = { "standby", "active" },
    state_sprites = state_sprites,
    scripted_states = scripted_states,
    default_props = default_props,
    store = {
        capacity_j = tuning.MAX_CAPACITY_J,
        charge_w = 200000,
        discharge_w = 200000,
        initial = tuning.INITIAL_CHARGE_FRACTION,
        report = true,
        self_draw_w = run.SELF_DRAW_W,
    },
    bridge = { throttles = true, ports = { cells = port_cells } },
    atmos = {
        conduit = "pipe",
        channel = "l3",
        ports = "cardinal",
        port_volume_l = tuning.VESSEL_PORT_VOLUME_L,
        powered = false,
        holds = {
            volume_l = tuning.HELIUM_CAPACITY_L,
            rated_kpa = tuning.VESSEL_RATED_KPA,
        },
        port_cells = port_cells,
        transfers = {
            {
                stage = 50,
                always = true,
                rule = "equalize",
                a = { holder = "own" },
                b = { port = "all" },
                pool = true,
                a_gives = "all",
                b_gives = "all",
                when = { intact_or_leaking = true },
            },
        },
    },
    failure = {
        integrity = 250,
        break_at = 0.4,
        limit_kpa = 3000,
        jitter = 0.0,
        damage_min = 10,
        damage_max = 60,
        on_break = "leak",
        leak_fraction = 0.15,
        vent_cell = tuning.VESSEL_VENT_CELL,
        sound = tuning.LEAK_SOUND,
        message = "lunatic/tfs:lib.grav_smes_run.vessel_leak",
    },
    -- External blast impacts cross leak thresholds at 50/100/150 impact damage
    -- without despawning a second battery; internal quench rupture drives the
    -- `quenched` threshold via `sim.structural.expose({ heat = ... })` so the
    -- battery converts atomically into `grav_smes_wreck` preserving facing.
    structural_response = {
        capacity = 10000.0,
        impact = 1.0,
        heat = 1.0,
        erosion = 0.0,
        absorb = tuning.STRUCTURAL_ABSORB,
        thresholds = {
            {
                id = tuning.LEAK_THRESHOLDS[1].id,
                remaining = 1.0
                    - (1.0 - tuning.LEAK_THRESHOLDS[1].remaining)
                        * (tuning.STRUCTURAL_CAPACITY / 10000.0),
            },
            {
                id = tuning.LEAK_THRESHOLDS[2].id,
                remaining = 1.0
                    - (1.0 - tuning.LEAK_THRESHOLDS[2].remaining)
                        * (tuning.STRUCTURAL_CAPACITY / 10000.0),
            },
            {
                id = tuning.LEAK_THRESHOLDS[3].id,
                remaining = 1.0
                    - (1.0 - tuning.LEAK_THRESHOLDS[3].remaining)
                        * (tuning.STRUCTURAL_CAPACITY / 10000.0),
            },
            {
                id = "quenched",
                remaining = 0.0,
                becomes = { despawn = true, leaves = "grav_smes_wreck" },
            },
        },
    },
    gravity_source = {
        radius_tiles = 30,
        acceleration_m_s2 = 9.80665,
    },
    actions = {
        {
            id = "view_interface",
            gesture = "primary",
            route = "receiver",
            label = "lunatic/tfs:ui.affordance.view_interface",
            held = { fact = "held.present", value = "false" },
        },
    },
    properties = properties,
    transitions = {
        {
            sound = "smash",
            at = "welded",
            with = { metal = CLAMP_METAL },
            hint = assembly.next("Fit Clamps"),
            secs = 4.0,
            to = "clamped",
            start = "You start fitting the yoke clamps.",
            done = "The yoke clamps are fitted.",
        },
        {
            sound = "smash",
            at = "clamped",
            with = { cable_coil = CABLE_COILS },
            hint = assembly.next("Wire"),
            secs = 6.0,
            to = "wired",
            start = "You start wiring the machine.",
            done = "The machine is wired.",
        },
        {
            sound = "ratchet",
            at = "wired",
            with = { pipe = PIPE_LENGTHS },
            hint = assembly.next("Run Pipes"),
            secs = 6.0,
            to = "piped",
            start = "You start running the coolant pipes.",
            done = "The coolant pipes are in.",
        },
        {
            sound = "smash",
            at = "piped",
            with = { metal = CASING_METAL },
            hint = assembly.next("Fit Casing"),
            secs = 8.0,
            to = "cased",
            start = "You start fitting the casing plates.",
            done = "The casing is on.",
        },
        {
            sound = "smash",
            at = "cased",
            with = { glass = SCREEN_GLASS },
            hint = assembly.next("Install Screen"),
            refuse = {
                {
                    when = { ["not"] = { fact = "target.cell", value = tostring(SOUTH_CELL) } },
                    label = ui_label.pack(MESSAGE .. "glass_wrong_cell"),
                },
            },
            secs = 3.0,
            to = "standby",
            start = MESSAGE .. "glass_start",
            done = MESSAGE .. "glass_done",
        },
        {
            at = "welded",
            tool = "welder",
            hint = welding.lit(assembly.back("Cut Welds")),
            refuse = refused("welded_fast"),
        },
        {
            sound = "crowbar",
            at = "cased",
            tool = "crowbar",
            hint = assembly.back("Pry Off Casing"),
            secs = 8.0,
            yields = { metal = CASING_METAL },
            to = "piped",
            start = "You start prying off the casing.",
            done = "The casing comes away.",
        },
        {
            sound = "ratchet",
            at = "piped",
            tool = "wrench",
            hint = assembly.back("Unbolt Pipes"),
            secs = 6.0,
            yields = { pipe = PIPE_LENGTHS },
            to = "wired",
            start = "You start unbolting the coolant pipes.",
            done = "The coolant pipes come free.",
        },
        {
            sound = "wirecutter",
            at = "wired",
            tool = "cutters",
            hint = assembly.back("Cut Wiring"),
            secs = 6.0,
            yields = { cable_coil = CABLE_COILS },
            to = "clamped",
            start = "You start cutting out the wiring.",
            done = "The wiring comes free.",
        },
        {
            sound = "smash",
            at = "clamped",
            tool = "screwdriver",
            hint = assembly.back("Remove Clamps"),
            secs = 4.0,
            yields = { metal = CLAMP_METAL },
            to = "welded",
            start = "You start unscrewing the yoke clamps.",
            done = "The yoke clamps come off.",
        },
    },
}

-- The glass comes out of a standing machine in any of its standby dresses.
for _, state in ipairs(standby_dresses) do
    table.insert(entry.transitions, {
        sound = "crowbar",
        at = state,
        tool = "crowbar",
        hint = assembly.back("Pry Out Screen"),
        secs = 3.0,
        yields = { glass = SCREEN_GLASS },
        to = "cased",
        start = "You start prying out the glass panel.",
        done = "The glass panel comes out.",
    })
end

-- A running machine keeps its screen until it is stopped.
for _, state in ipairs(running_dresses) do
    table.insert(entry.transitions, {
        at = state,
        tool = "crowbar",
        hint = assembly.back("Pry Out Screen"),
        refuse = refused("stop_first"),
    })
end

return entry
