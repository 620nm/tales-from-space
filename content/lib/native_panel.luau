-- Panel opener for structures and machines that combine still-native UI
-- modules (`include_native = true`) with pack-owned actions and/or live
-- native properties such as `parts` (ui/documents/extras.ts).
local ui_label = require("@lib/ui_label")

local native_panel = {}

export type ActionSpec = {
    key: string,
    label: string,
    input_label: string?,
    max_length: number?,
}

export type ExcludeSpec = {
    protos: { string }?,
    tags: { string }?,
}

export type PanelOpts = {
    actions: { ActionSpec }?,
    raw_actions: { [string]: number }?,
    live: { string }?,
    live_linked: { string }?,
    decline_protos: { string }?,
    on_open: ((ev: InteractionUsePayload) -> ())?,
}

-- Receiver action row advertising "View interface" on any click except the
-- prototype's own tools, materials, or held-item handlers. Matches
-- `structures/atmos/air_scrubber.luau` so held ID cards still open locked
-- panels while tools fall through to transitions and held handlers.
function native_panel.action(exclude: ExcludeSpec?): { [string]: any }
    local row: { [string]: any } = {
        id = "view_interface",
        gesture = "primary",
        route = "receiver",
        label = "lunatic/tfs:ui.affordance.view_interface",
    }
    if exclude ~= nil then
        local clauses: { any } = {}
        if exclude.protos ~= nil then
            for _, proto in exclude.protos do
                clauses[#clauses + 1] = { ["not"] = { fact = "held.proto", value = proto } }
            end
        end
        if exclude.tags ~= nil then
            for _, tag in exclude.tags do
                clauses[#clauses + 1] = { ["not"] = { fact = "held.tag", value = tag } }
            end
        end
        if #clauses == 1 then
            row.visible = clauses[1]
            row.permission = clauses[1]
        elseif #clauses > 1 then
            local cond = { all = clauses }
            row.visible = cond
            row.permission = cond
        end
    end
    return row
end

-- Declared `properties` block for any prototype streaming its fitted parts.
function native_panel.parts_properties(): { [string]: any }
    return {
        parts = { read = { "panel", "script" } },
    }
end

-- Build a panel opener callback returning true when it opened the panel.
function native_panel.opener(opts: PanelOpts): (ev: InteractionUsePayload) -> boolean
    local actions_view: { { [string]: any } }? = nil
    local actions_map: { [string]: number } = {}
    if opts.actions ~= nil and #opts.actions > 0 then
        local rows: { { [string]: any } } = {}
        for index, spec in opts.actions do
            local max_len = spec.max_length or 0
            actions_map[spec.key] = max_len
            local row: { [string]: any } = {
                key = spec.key,
                label = ui_label.pack(spec.label),
            }
            if spec.input_label ~= nil then
                row.input_label = ui_label.pack(spec.input_label)
                row.max_length = max_len
            end
            rows[index] = row
        end
        actions_view = rows
    end
    if opts.raw_actions ~= nil then
        for key, max_len in opts.raw_actions do
            actions_map[key] = max_len
        end
    end
    local view: { [string]: any } = if actions_view ~= nil then { actions = actions_view } else {}
    local live: { [string]: any }? = nil
    if (opts.live ~= nil and #opts.live > 0) or (opts.live_linked ~= nil and #opts.live_linked > 0) then
        live = {}
        if opts.live ~= nil and #opts.live > 0 then
            live.keys = opts.live
        end
        if opts.live_linked ~= nil and #opts.live_linked > 0 then
            live.linked = { keys = opts.live_linked }
        end
    end
    local declined: { [string]: boolean } = {}
    if opts.decline_protos ~= nil then
        for _, proto in opts.decline_protos do
            declined[proto] = true
        end
    end

    return function(ev: InteractionUsePayload): boolean
        if ev.gesture ~= "primary" then
            return false
        end
        local held = ev.implement
        if held ~= nil then
            -- Mirror held.proto in the action selector, including a variant's base.
            local proto, base = held.prototype, held.base
            if (proto ~= nil and declined[proto]) or (base ~= nil and declined[base]) then
                return false
            end
        end
        ui.open({
            viewer = ev.actor,
            owner = ev.subject,
            view = view,
            actions = actions_map,
            live = live,
            include_native = true,
        })
        if held == nil and opts.on_open ~= nil then
            opts.on_open(ev)
        end
        return true
    end
end

-- Attach panel opening directly to `definition`.
function native_panel.attach(definition: Definition, opts: PanelOpts)
    local open = native_panel.opener(opts)
    definition:handle(
        "interaction.use",
        { kind = "replace", route = "interact" },
        function(ev: InteractionUsePayload)
            if open(ev) then
                return true
            end
            return { replaced = false }
        end
    )
end

return native_panel
