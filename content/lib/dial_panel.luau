-- Pack-owned dial window for carried items that declare `dials`
-- (e.g. `items/piping/rpd.luau`, `items/tools/decal_painter.luau`).
-- The engine streams each dial's current 0-based index under `dial.<key>`
-- and applies validated writes through `sim.property.set`, recording
-- `VerbRow::DialSet` on the round ledger (lunatic docs/pack-ui/live-properties.md).
local dial_panel = {}

export type DialLayout = "grid" | "compass"
export type CompassSlot = "nw" | "n" | "ne" | "w" | "center" | "e" | "sw" | "s" | "se"

export type DialDecl = {
    read key: string,
    read label: string,
    read options: { read [number]: string },
    read icons: { read [number]: string? }?,
    read groups: { read [number]: string? }?,
    read colors: { read [number]: string? }?,
    read start: number?,
}

export type DialDisplaySpec = {
    read layout: DialLayout?,
    read slots: { read [number]: CompassSlot? }?,
    read short_labels: { read [number]: string? }?,
}

export type PanelDisplay = {
    read [string]: DialDisplaySpec,
}

export type PanelHandlers = {
    open: (ev: any) -> boolean,
    act: (ev: any) -> any,
}

-- Build the prototype's `properties` table from its declared `dials`.
function dial_panel.properties(dials: { read [number]: DialDecl }): { [string]: any }
    local props: { [string]: any } = {}
    for _, dial in dials do
        props["dial." .. dial.key] = {
            read = { "panel", "script" },
            write = { "script" },
        }
    end
    return props
end

local MAX_ACTIONS = 32
local MAX_DIRECT_OPTIONS = 13

-- Build `{ open, act }` callbacks for a carried item's dial window
-- (`ui/documents/dials.ts`). Small dials (<= 13 options, fitting within the
-- 32-action document cap) declare zero-input per-option `set_<key>_<index>`
-- actions so rapid multi-dial clicks (e.g. picking a recipe then a layer)
-- never hit the live-feed text-act pacing cooldown; larger dials fall back
-- to valued `set_<key>`. Callers wire `act` as the fallback on their single
-- `interaction.act` handler (e.g. `item_actions.attach`).
function dial_panel.setup(
    dials: { read [number]: DialDecl },
    display: PanelDisplay?
): PanelHandlers
    local view_dials: { { [string]: any } } = {}
    local actions: { [string]: number } = {}
    local live_keys: { string } = {}
    local direct_targets: { [string]: { key: string, value: string } } = {}
    local valued_targets: { [string]: string } = {}
    local cycle_targets: { [string]: { key: string, count: number } } = {}

    -- Reserve one `cycle_<key>` slot per dial and at least one `set_<key>`
    -- slot per dial before spending remaining slots on direct option buttons.
    local remaining_budget = MAX_ACTIONS - (#dials * 2)

    for index, dial in dials do
        local opt_count = #dial.options
        local extra_slots = opt_count - 1
        local use_direct = opt_count <= MAX_DIRECT_OPTIONS and extra_slots <= remaining_budget
        if use_direct then
            remaining_budget -= extra_slots
        end
        local spec = if display ~= nil then display[dial.key] else nil

        local options: { { [string]: any } } = {}
        for opt_index, option_label in dial.options do
            local opt_value = tostring(opt_index - 1)
            local entry: { [string]: any } = {
                value = opt_value,
                label = option_label,
            }
            if dial.icons ~= nil and dial.icons[opt_index] ~= nil then
                entry.icon = dial.icons[opt_index]
            end
            if dial.groups ~= nil and dial.groups[opt_index] ~= nil then
                entry.group = dial.groups[opt_index]
            end
            if dial.colors ~= nil and dial.colors[opt_index] ~= nil then
                entry.color = dial.colors[opt_index]
            end
            if spec ~= nil and spec.slots ~= nil and spec.slots[opt_index] ~= nil then
                entry.slot = spec.slots[opt_index]
            end
            if spec ~= nil and spec.short_labels ~= nil and spec.short_labels[opt_index] ~= nil then
                entry.short_label = spec.short_labels[opt_index]
            end
            options[opt_index] = entry
            if use_direct then
                local set_id = "set_" .. dial.key .. "_" .. opt_value
                actions[set_id] = 0
                direct_targets[set_id] = { key = dial.key, value = opt_value }
            end
        end
        if not use_direct then
            local set_id = "set_" .. dial.key
            actions[set_id] = 8
            valued_targets[set_id] = dial.key
        end
        view_dials[index] = {
            key = dial.key,
            label = dial.label,
            options = options,
            direct = if use_direct then true else nil,
            layout = if spec ~= nil then spec.layout else nil,
        }
        local cycle_id = "cycle_" .. dial.key
        actions[cycle_id] = 0
        cycle_targets[cycle_id] = { key = dial.key, count = opt_count }
        live_keys[index] = "dial." .. dial.key
    end

    local view = {
        kind = "dials",
        dials = view_dials,
    }
    local live: UiLiveFeed = { keys = live_keys }

    local function act(ev: any): any
        if ev.channel ~= nil then
            return { replaced = false }
        end
        local action = ev.action :: string
        local direct = direct_targets[action]
        if direct ~= nil then
            sim.property.set({
                subject = ev.subject,
                values = { ["dial." .. direct.key] = direct.value },
            })
            return true
        end
        local valued_key = valued_targets[action]
        if valued_key ~= nil then
            if type(ev.value) == "string" then
                sim.property.set({
                    subject = ev.subject,
                    values = { ["dial." .. valued_key] = ev.value },
                })
            end
            return true
        end
        local cycle = cycle_targets[action]
        if cycle ~= nil then
            local prop = "dial." .. cycle.key
            local rows = sim.property.read(ev.subject, { prop })
            local row = if rows ~= nil then rows[prop] else nil
            local current = if row ~= nil then tonumber(row.value) else nil
            if current ~= nil and cycle.count > 0 then
                local next_index = (current + 1) % cycle.count
                sim.property.set({
                    subject = ev.subject,
                    values = { [prop] = tostring(next_index) },
                })
            end
            return true
        end
        return { replaced = false }
    end

    local function open(ev: any): boolean
        ui.open({
            viewer = ev.actor,
            owner = ev.subject,
            view = view,
            actions = actions,
            live = live,
        })
        return true
    end

    return { open = open, act = act }
end

return dial_panel
