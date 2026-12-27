-- The entry two wall boxes share: the one deciding what its room may draw,
-- and the only thing bridging the backbone to a room's own branch
-- (docs/POWER.md). `apc` and `apc_no_cell` have no room network;
-- `structures/power/apn.luau` carries it as well.
--
-- The engine owns the store, the gates and the ports, because moving charge
-- through a graph is per-tick arithmetic; `store` and `bridge` below make a
-- box one. `lib/power/area_power_panel.luau` owns the ladder: how full a
-- fitted cell is, or whether the mains-only form is fed, when a room loses
-- equipment, then lighting, then everything. The program in the box's
-- `power` slot decides the gates; a laptop reaches the file on the box.
--
-- A map may say which way each cable layer runs and which output layers the
-- box keeps fed off its own cell in a blackout, and label it with the room
-- it serves:
--
--   (12, 5, "apn", { "l2": "input", "l1_reserve": true }),
--   labels: [(12, 5, "The Commons")]
local area_box = require("@lib/power/area_box")
local requirement_words = require("@lib/access/requirement_words")

local area_power = {}

export type Entry = { [string]: any }
export type Backing = "cell" | "passthrough"

local function properties(remote_master: boolean, has_parts: boolean): Entry
    local master: Entry = { read = { "panel", "script" }, write = { "script" } }
    if remote_master then
        master.remote = true
    end
    local exposed: Entry = {
        ["store.charge_j"] = { read = { "panel", "script" } },
        ["store.capacity_j"] = { read = { "panel", "script" } },
        ["store.level"] = { read = { "panel", "script" } },
        ["store.state"] = { read = { "panel", "script" } },
        ["store.unlimited"] = { read = { "panel", "script" } },
        ["store.took"] = { read = { "panel", "script" } },
        ["store.gave"] = { read = { "panel", "script" } },
        ["store.fed"] = { read = { "panel", "script" } },
        ["store.on_reserve"] = { read = { "panel", "script" } },
        ["gates.master"] = master,
        ["gates.delivering"] = { read = { "panel", "script" } },
        ["gates.tripped"] = { read = { "panel", "script" } },
        ["gates.equipment"] = { read = { "script" }, write = { "script" } },
        ["gates.lighting"] = { read = { "script" }, write = { "script" } },
        ["gates.environment"] = { read = { "script" }, write = { "script" } },
        ports = { read = { "panel", "script" } },
        ["ports.0.0.mode"] = { read = { "panel", "script" }, write = { "script" } },
        ["ports.0.1.mode"] = { read = { "panel", "script" }, write = { "script" } },
        ["ports.0.2.mode"] = { read = { "panel", "script" }, write = { "script" } },
        ["ports.0.0.reserve"] = { read = { "panel", "script" }, write = { "script" } },
        ["ports.0.1.reserve"] = { read = { "panel", "script" }, write = { "script" } },
        ["ports.0.2.reserve"] = { read = { "panel", "script" }, write = { "script" } },
    }
    if has_parts then
        exposed.parts = { read = { "panel", "script" } }
    end
    return exposed
end

-- tg's overlay stack, bottom first (apc_appearance.dm:49-61): the cover
-- lock, the charge screen, then one lamp per load class, hidden while the
-- master is off.
local function indicators(lock: Entry): { Entry }
    return {
        lock,
        {
            source = "charge_state",
            idle = "apcov_chg0",
            charging = "apcov_chg1",
            full = "apcov_chg2",
        },
        {
            source = "gate",
            class = "equipment",
            off = "apcov_eq_off",
            on = "apcov_eq_on",
            hide_when_master_off = true,
        },
        {
            source = "gate",
            class = "lighting",
            off = "apcov_lt_off",
            on = "apcov_lt_on",
            hide_when_master_off = true,
        },
        {
            source = "gate",
            class = "environment",
            off = "apcov_env_off",
            on = "apcov_env_on",
            hide_when_master_off = true,
        },
    }
end

-- `lock` is the lock lamp's indicator row: red while locked, green open.
function area_power.entry(id: string, name: string, lock: Entry, backing: Backing?): Entry
    local has_cell = backing ~= "passthrough"
    local default_props: Entry = {
        l1 = area_box.LINE_DEFAULTS.l1,
        l2 = area_box.LINE_DEFAULTS.l2,
        l3 = area_box.LINE_DEFAULTS.l3,
    }
    if has_cell then
        default_props.power_cell_1 = "battery"
    end
    return {
        id = id,
        occupancy = {},
        entity_class = "installed",
        visual_layer = "fixture",
        energy_network = "power",
        name = name,
        script = id,
        mount = true,
        category = "power",
        -- A cell-backed box starts with the pack's plain battery.
        default_props = default_props,
        properties = properties(id == "apn", has_cell),
        actions = {
            area_box.open_action(),
            {
                id = "view_interface",
                gesture = "primary",
                route = "receiver",
                label = "lunatic/tfs:ui.affordance.view_interface",
                held = { fact = "held.present", value = "false" },
            },
        },
        -- A fitted cell is the store; a mains-only box passes through the
        -- backbone without a backup cell. Both report their settled supply.
        store = if has_cell then { socket = "power_cell", report = true } else { passthrough = true, report = true },
        -- Gated: a master switch and one gate per load class
        -- (compositions.luau), which is what the ladder throws.
        bridge = { gates = true },
        -- State-driven ambient glow owned by the panel library; suppresses
        -- the fallback white machine glow and draws no cord load.
        light = { range = 2.2, power = 0.26, color = "#5AC878", enabled = true },
        appearance = { indicators = indicators(lock) },
        files = area_box.files({ { reference = "area_power_program" } }),
        drive = { reads = { "disl" } },
        program_slots = { { id = "power", file = "area_power.disl" } },
        examine = {
            flavor = "A wall box with a row of indicator lamps. It takes the "
                .. "station's power and decides how much of it this room gets.",
        },
    }
end

-- The two networkless APC forms differ only in whether they carry a backup.
function area_power.apc(id: string, backing: Backing): Entry
    local name = if backing == "cell" then "area power control" else "area power control (no battery)"
    local entry = area_power.entry(id, name, {
        source = "latch",
        latch = "locked",
        on = "apcov_locked",
        off = "apcov_unlocked",
    }, backing)
    entry.name_label = "lunatic/tfs:entity." .. id .. ".name"
    entry.sprite = "apc"
    entry.appearance.mounted = {
        north = "apc_n",
        south = "apc_s",
        east = "apc_e",
        west = "apc_w",
    }
    entry.latches = { { id = "locked" } }
    entry.default_props.locked = true
    entry.placement = {
        lock_access = {
            field = area_box.LOCK_KEY,
            kind = "choice",
            default = "",
            options = requirement_words.WORDS,
            label = "lunatic/tfs:editor.prop.access",
        },
    }
    entry.gestures = { "secondary" }
    entry.interaction_labels = {
        secondary = { label = "lunatic/tfs:ui.affordance.toggle_lock" },
    }
    entry.ui = { modules = { "files", "editor" }, opens_on_click = false }
    if backing == "cell" then
        entry.seats = { parts = { layout = "list", cap = 1 } }
        entry.parts = { seat = "parts", slots = { "power_cell" } }
    end
    return entry
end

return area_power
