-- Pack-owned dial window for carried items that declare `dials`
-- (e.g. `items/piping/rpd.luau`, `items/tools/decal_painter.luau`).
-- The engine streams each dial's current 0-based index under `dial.<key>`
-- and applies validated writes through `sim.property.set`, recording
-- `VerbRow::DialSet` on the round ledger (lunatic docs/pack-ui/live-properties.md).
local dial_panel = {}

export type DialDecl = {
    read key: string,
    read label: string,
    read options: { read [number]: string },
    read icons: { read [number]: string? }?,
    read groups: { read [number]: string? }?,
    read colors: { read [number]: string? }?,
    read start: number?,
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

-- Build `{ open, act }` callbacks for a carried item's dial window
-- (`ui/documents/dials.ts`). Callers wire `act` as the fallback on their
-- single `interaction.act` handler (e.g. `item_actions.attach`).
function dial_panel.setup(dials: { read [number]: DialDecl }): PanelHandlers
    local view_dials: { { [string]: any } } = {}
    local actions: { [string]: number } = {}
    local live_keys: { string } = {}
    local set_targets: { [string]: string } = {}
    local cycle_targets: { [string]: { key: string, count: number } } = {}

    for index, dial in dials do
        local options: { { [string]: any } } = {}
        for opt_index, option_label in dial.options do
            local entry: { [string]: any } = {
                value = tostring(opt_index - 1),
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
            options[opt_index] = entry
        end
        view_dials[index] = {
            key = dial.key,
            label = dial.label,
            options = options,
        }
        local set_id = "set_" .. dial.key
        local cycle_id = "cycle_" .. dial.key
        actions[set_id] = 8
        actions[cycle_id] = 0
        set_targets[set_id] = dial.key
        cycle_targets[cycle_id] = { key = dial.key, count = #dial.options }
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
        local set_key = set_targets[action]
        if set_key ~= nil then
            if type(ev.value) == "string" then
                sim.property.set({
                    subject = ev.subject,
                    values = { ["dial." .. set_key] = ev.value },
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
