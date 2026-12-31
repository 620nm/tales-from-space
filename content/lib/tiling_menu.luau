-- Shared tiling configuration menu consumed by both the Rapid Tiling Device
-- (`items/tools/rtd.luau`) and in-hand floor tiles (`items/materials/floor_tile.luau`).
-- Reuses `lib/floor_tiling.luau` so editor presets and in-game tools agree on every
-- set, kind, paint, compass slot, and subfloor layer mode.
local build_recipes = require("@lib/build_recipes")
local dial_panel = require("@lib/dial_panel")
local floor_tiling = require("@lib/floor_tiling")

local tiling_menu = {}

export type MenuMode = "rtd" | "tile"

export type SetupOpts = {
    read mode: MenuMode,
    read material_id: string?,
    read recipes: { build_recipes.BuildRecipe }?,
    read read_rtd: ((item: Handle) -> { matter: number, max_matter: number, copied_decals: number })?,
    read on_clear_decals: ((item: Handle, actor: Handle) -> ())?,
    read on_changed: ((item: Handle) -> ())?,
}

export type TilingSelection = {
    read set_index: number,
    read kind_index: number,
    read paint_index: number,
    read dir_index: number,
    read layer_index: number,
    read set_id: floor_tiling.FloorSetId,
    read kind_id: floor_tiling.FloorKindId,
    read paint_id: string,
    read direction: floor_tiling.FloorDirection,
    read layer_id: string,
    read component: string,
    read color: string?,
    read controls: { [string]: string },
}

export type MenuHandlers = {
    open: (ev: any) -> boolean,
    act: (ev: any) -> any,
    sync: (item: Handle, sampled_count: number?) -> (),
    read_selection: (item: Handle) -> TilingSelection,
    apply_selection: (item: Handle, sel: {
        set_id: string,
        kind_id: string,
        paint_index: number,
        direction: string,
        layer_index: number,
    }) -> (),
    armed_of: (item: Handle) -> string,
    clear_armed: (item: Handle) -> (),
}

local ARMED_FIELD = "lunatic/tfs:tiling_recipe"
local MODE_OPTIONS: { string } = table.freeze({ "Build", "Deconstruct", "Copy" })
local DIR_LABELS: { [string]: string } = {
    nw = "Northwest",
    n = "North",
    ne = "Northeast",
    w = "West",
    center = "Center",
    e = "East",
    sw = "Southwest",
    s = "South",
    se = "Southeast",
}
table.freeze(DIR_LABELS)
local DIR_SHORT: { [string]: string } = {
    nw = "NW",
    n = "N",
    ne = "NE",
    w = "W",
    center = "·",
    e = "E",
    sw = "SW",
    s = "S",
    se = "SE",
}
table.freeze(DIR_SHORT)

local tile_field_defined = false

local function option_labels(rows: { read [number]: { read label: string } }): { string }
    local out: { string } = {}
    for index, row in rows do
        out[index] = row.label
    end
    return out
end

local function dir_index_of(dir: string): number
    for index, slot in floor_tiling.COMPASS_SLOTS do
        if slot == dir then
            return index - 1
        end
    end
    return 4
end

local function set_index_of(set_id: string): number
    for index, spec in floor_tiling.SETS do
        if spec.id == set_id then
            return index - 1
        end
    end
    return 0
end

local function kind_index_of(kind_id: string): number
    for index, spec in floor_tiling.KINDS do
        if spec.id == kind_id then
            return index - 1
        end
    end
    return 0
end

local function read_dial_index(item: Handle, key: string, fallback: number): number
    local row = sim.dial.read(item, key)
    if row == nil then
        return fallback
    end
    return row.index
end

local function build_static_dials(mode: MenuMode): { dial_panel.DialDecl }
    local dials: { dial_panel.DialDecl } = {}
    if mode == "rtd" then
        dials[#dials + 1] = {
            key = "mode",
            label = "Mode",
            options = MODE_OPTIONS,
            start = 0,
        }
    end
    dials[#dials + 1] = {
        key = "set",
        label = "Set",
        options = option_labels(floor_tiling.SETS),
        start = 0,
    }
    dials[#dials + 1] = {
        key = "kind",
        label = "Kinds",
        options = option_labels(floor_tiling.KINDS),
        start = 0,
    }
    local paint_colors: { string } = {}
    for index, paint in floor_tiling.PAINTS do
        paint_colors[index] = paint.swatch
    end
    dials[#dials + 1] = {
        key = "paint",
        label = "Paints",
        options = option_labels(floor_tiling.PAINTS),
        colors = paint_colors,
        start = 0,
    }
    local dir_options: { string } = {}
    for index, slot in floor_tiling.COMPASS_SLOTS do
        dir_options[index] = DIR_LABELS[slot]
    end
    dials[#dials + 1] = {
        key = "dir",
        label = "Direction",
        options = dir_options,
        start = 4,
    }
    dials[#dials + 1] = {
        key = "layer",
        label = "Layer",
        options = option_labels(floor_tiling.LAYER_MODES),
        start = 0,
    }
    return dials
end

function tiling_menu.dials(opts: { read mode: MenuMode }): { dial_panel.DialDecl }
    return build_static_dials(opts.mode)
end

function tiling_menu.properties(opts: { read mode: MenuMode }): { [string]: any }
    return dial_panel.properties(build_static_dials(opts.mode))
end

local function clone_controls(controls: { [string]: string }): { [string]: string }
    local out: { [string]: string } = {}
    for key, val in controls do
        out[key] = val
    end
    return out
end

function tiling_menu.read_selection(item: Handle): TilingSelection
    local set_index = read_dial_index(item, "set", 0)
    local kind_index = read_dial_index(item, "kind", 0)
    local paint_index = read_dial_index(item, "paint", 0)
    local dir_index = read_dial_index(item, "dir", 4)
    local layer_index = read_dial_index(item, "layer", 0)

    local set_spec = floor_tiling.SETS[set_index + 1] or floor_tiling.SETS[1]
    local kind_spec = floor_tiling.KINDS[kind_index + 1] or floor_tiling.KINDS[1]
    local paint_spec = floor_tiling.PAINTS[paint_index + 1] or floor_tiling.PAINTS[1]
    local raw_dir = floor_tiling.COMPASS_SLOTS[dir_index + 1] or "center"
    local direction = floor_tiling.snap_direction(kind_spec.id, raw_dir)
    local layer_spec = floor_tiling.LAYER_MODES[layer_index + 1] or floor_tiling.LAYER_MODES[1]
    local component = floor_tiling.component_for(set_spec.id, kind_spec.id, direction)
        or (set_spec.component_prefix)

    return {
        set_index = set_index,
        kind_index = kind_index,
        paint_index = paint_index,
        dir_index = dir_index_of(direction),
        layer_index = layer_index,
        set_id = set_spec.id,
        kind_id = kind_spec.id,
        paint_id = paint_spec.id,
        direction = direction,
        layer_id = layer_spec.id,
        component = component,
        color = paint_spec.color,
        controls = clone_controls(layer_spec.controls),
    }
end

function tiling_menu.apply_selection(
    item: Handle,
    sel: {
        set_id: string,
        kind_id: string,
        paint_index: number,
        direction: string,
        layer_index: number,
    }
): ()
    local snapped = floor_tiling.snap_direction(sel.kind_id, sel.direction)
    sim.property.set({
        subject = item,
        values = {
            ["dial.set"] = tostring(set_index_of(sel.set_id)),
            ["dial.kind"] = tostring(kind_index_of(sel.kind_id)),
            ["dial.paint"] = tostring(if sel.paint_index >= 1 then sel.paint_index - 1 else 0),
            ["dial.dir"] = tostring(dir_index_of(snapped)),
            ["dial.layer"] = tostring(sel.layer_index),
        },
    })
end

local function build_static_payload(): { [string]: any }
    local sets: { { [string]: any } } = {}
    for index, set_spec in floor_tiling.SETS do
        sets[index] = { value = tostring(index - 1), id = set_spec.id, label = set_spec.label }
    end
    local kinds: { { [string]: any } } = {}
    local valid_dirs: { [string]: { floor_tiling.FloorDirection } } = {}
    for index, kind_spec in floor_tiling.KINDS do
        local previews: { [string]: string } = {}
        for _, set_spec in floor_tiling.SETS do
            previews[set_spec.id] = floor_tiling.kind_preview_sprite(set_spec.id, kind_spec.id, nil)
        end
        kinds[index] = {
            value = tostring(index - 1),
            id = kind_spec.id,
            label = kind_spec.label,
            previews = previews,
        }
        valid_dirs[kind_spec.id] = floor_tiling.valid_directions(kind_spec.id)
    end
    local paints_view: { { [string]: any } } = {}
    for index, paint in floor_tiling.PAINTS do
        paints_view[index] = {
            value = tostring(index - 1),
            id = paint.id,
            label = paint.label,
            swatch = paint.swatch,
        }
    end
    local slots: { { [string]: any } } = {}
    for index, slot in floor_tiling.COMPASS_SLOTS do
        slots[index] = {
            value = tostring(index - 1),
            slot = slot,
            label = DIR_LABELS[slot],
            short_label = DIR_SHORT[slot],
        }
    end
    local layers: { { [string]: any } } = {}
    for index, layer in floor_tiling.LAYER_MODES do
        layers[index] = {
            value = tostring(index - 1),
            id = layer.id,
            label = layer.label,
        }
    end
    return {
        sets = sets,
        kinds = kinds,
        paints = paints_view,
        slots = slots,
        valid_dirs = valid_dirs,
        layers = layers,
    }
end

local function build_actions(mode: MenuMode): { [string]: number }
    local actions: { [string]: number } = {
        cycle_paint = 0,
        rotate_cw = 0,
        rotate_ccw = 0,
    }
    for index = 0, #floor_tiling.SETS - 1 do
        actions["set_set_" .. index] = 0
    end
    for index = 0, #floor_tiling.KINDS - 1 do
        actions["set_kind_" .. index] = 0
    end
    for index = 0, #floor_tiling.PAINTS - 1 do
        actions["set_paint_" .. index] = 0
    end
    for index = 0, #floor_tiling.COMPASS_SLOTS - 1 do
        actions["set_dir_" .. index] = 0
    end
    for index = 0, #floor_tiling.LAYER_MODES - 1 do
        actions["set_layer_" .. index] = 0
    end
    if mode == "rtd" then
        actions.set_mode_0 = 0
        actions.set_mode_1 = 0
        actions.set_mode_2 = 0
        actions.cycle_mode = 0
        actions.clear_decals = 0
    else
        actions.select = 64
    end
    return actions
end

local function ensure_tile_field(): ()
    if tile_field_defined then
        return
    end
    tile_field_defined = true
    sim.define("entity_field", ARMED_FIELD, {
        schema = { kind = "str", max_bytes = 64 },
        replicate = "server",
    })
end

function tiling_menu.setup(opts: SetupOpts): MenuHandlers
    if opts.mode == "tile" then
        ensure_tile_field()
    end
    local static = build_static_payload()
    local actions = build_actions(opts.mode)
    local live_keys: { string } = {}
    if opts.mode == "rtd" then
        live_keys[#live_keys + 1] = "dial.mode"
    end
    live_keys[#live_keys + 1] = "dial.set"
    live_keys[#live_keys + 1] = "dial.kind"
    live_keys[#live_keys + 1] = "dial.paint"
    live_keys[#live_keys + 1] = "dial.dir"
    live_keys[#live_keys + 1] = "dial.layer"
    local live: UiLiveFeed = { keys = live_keys }

    local direct_targets: { [string]: { key: string, value: number } } = {}
    for index = 0, #floor_tiling.SETS - 1 do
        direct_targets["set_set_" .. index] = { key = "set", value = index }
    end
    for index = 0, #floor_tiling.KINDS - 1 do
        direct_targets["set_kind_" .. index] = { key = "kind", value = index }
    end
    for index = 0, #floor_tiling.PAINTS - 1 do
        direct_targets["set_paint_" .. index] = { key = "paint", value = index }
    end
    for index = 0, #floor_tiling.COMPASS_SLOTS - 1 do
        direct_targets["set_dir_" .. index] = { key = "dir", value = index }
    end
    for index = 0, #floor_tiling.LAYER_MODES - 1 do
        direct_targets["set_layer_" .. index] = { key = "layer", value = index }
    end
    if opts.mode == "rtd" then
        for index = 0, #MODE_OPTIONS - 1 do
            direct_targets["set_mode_" .. index] = { key = "mode", value = index }
        end
    end

    local function armed_of(item: Handle): string
        if opts.mode ~= "tile" then
            return ""
        end
        local value = sim.field.get(item, ARMED_FIELD)
        return if type(value) == "string" then value else ""
    end

    local function clear_armed(item: Handle): ()
        if opts.mode == "tile" then
            sim.field.clear({ entity = item, key = ARMED_FIELD })
        end
    end

    local function build_view(item: Handle, sampled_count: number?): { [string]: any }
        local view: { [string]: any } = {
            kind = "tiling",
            mode = opts.mode,
            sets = static.sets,
            kinds = static.kinds,
            paints = static.paints,
            slots = static.slots,
            valid_dirs = static.valid_dirs,
            layers = static.layers,
        }
        if opts.mode == "rtd" and opts.read_rtd ~= nil then
            view.rtd = opts.read_rtd(item)
        elseif opts.mode == "tile" then
            local count = if sampled_count ~= nil then sampled_count else item.count or 1
            local material_id = opts.material_id or "floor_tile"
            local rows = {}
            if opts.recipes ~= nil then
                for index, row in opts.recipes do
                    rows[index] = {
                        item = material_id,
                        recipe = row.recipe,
                        sprite = row.sprite,
                        have = count,
                        cost = row.cost,
                        secs = row.secs,
                    }
                end
            end
            view.material = material_id
            view.armed = armed_of(item)
            view.recipes = rows
            view.count = count
        end
        return view
    end

    local function sync(item: Handle, sampled_count: number?): ()
        ui.update_all({
            owner = item,
            view = build_view(item, sampled_count),
            actions = actions,
        })
    end

    local function open(ev: any): boolean
        ui.open({
            viewer = ev.actor,
            owner = ev.subject,
            possession = true,
            view = build_view(ev.subject, nil),
            actions = actions,
            live = live,
        })
        return true
    end

    local function write_dial(item: Handle, values: { [string]: string | number | boolean | { string } }): ()
        sim.property.set({ subject = item, values = values })
        if opts.on_changed ~= nil then
            opts.on_changed(item)
        end
    end

    local function act(ev: any): any
        if ev.channel ~= nil then
            return { replaced = false }
        end
        local item = ev.subject
        local action = ev.action :: string
        local direct = direct_targets[action]
        if direct ~= nil then
            if direct.key == "kind" then
                local kind_spec = floor_tiling.KINDS[direct.value + 1] or floor_tiling.KINDS[1]
                local current_dir = floor_tiling.COMPASS_SLOTS[read_dial_index(item, "dir", 4) + 1] or "center"
                local snapped = floor_tiling.snap_direction(kind_spec.id, current_dir)
                write_dial(item, {
                    ["dial.kind"] = tostring(direct.value),
                    ["dial.dir"] = tostring(dir_index_of(snapped)),
                })
                return true
            elseif direct.key == "dir" then
                local sel = tiling_menu.read_selection(item)
                local target_dir = floor_tiling.COMPASS_SLOTS[direct.value + 1]
                if target_dir == nil or not floor_tiling.is_valid_direction(sel.kind_id, target_dir) then
                    return true
                end
                write_dial(item, { ["dial.dir"] = tostring(direct.value) })
                return true
            end
            write_dial(item, { ["dial." .. direct.key] = tostring(direct.value) })
            return true
        end
        if action == "cycle_paint" then
            local current = read_dial_index(item, "paint", 0)
            local next_index = (current + 1) % #floor_tiling.PAINTS
            write_dial(item, { ["dial.paint"] = tostring(next_index) })
            return true
        end
        if action == "rotate_cw" or action == "rotate_ccw" then
            local sel = tiling_menu.read_selection(item)
            local step = if action == "rotate_cw" then 1 else -1
            local next_dir = floor_tiling.step_direction(sel.kind_id, sel.direction, step)
            write_dial(item, { ["dial.dir"] = tostring(dir_index_of(next_dir)) })
            return true
        end
        if opts.mode == "rtd" then
            if action == "cycle_mode" then
                local current = read_dial_index(item, "mode", 0)
                local next_index = (current + 1) % #MODE_OPTIONS
                write_dial(item, { ["dial.mode"] = tostring(next_index) })
                return true
            end
            if action == "clear_decals" then
                if opts.on_clear_decals ~= nil then
                    opts.on_clear_decals(item, ev.actor)
                end
                sync(item, nil)
                return true
            end
        elseif action == "select" then
            local wanted = if type(ev.value) == "string" then ev.value else ""
            local current = armed_of(item)
            local material_id = opts.material_id or "floor_tile"
            if wanted == "" or wanted == current then
                clear_armed(item)
            elseif build_recipes.has_recipe(material_id, wanted) then
                sim.field.set({ entity = item, key = ARMED_FIELD, value = wanted })
            end
            sync(item, nil)
            return true
        end
        return { replaced = false }
    end

    return {
        open = open,
        act = act,
        sync = sync,
        read_selection = tiling_menu.read_selection,
        apply_selection = tiling_menu.apply_selection,
        armed_of = armed_of,
        clear_armed = clear_armed,
    }
end

return table.freeze(tiling_menu)
