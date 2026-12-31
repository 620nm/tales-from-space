-- Select rendered pack controls; the shared host reducer invokes their callbacks.
local controls = {}

export type Record = { [string]: unknown }
export type Node = { [string]: unknown, id: string }
export type Scope = { document: number, generation: number }
export type Option = string | number | boolean
export type LabelNamespace = "pack" | "engine" | "structural"
export type LabelArgumentKind = "plain" | "ref"
type TargetKind = "toggle" | "label" | "setpoint"
type Target = {
    kind: TargetKind,
    row: Record,
    index: number,
    child: boolean,
    panel_address: string?,
}

function controls.record(value: unknown): Record
    assert(type(value) == "table", "expected a disclosed record")
    return value :: Record
end

function controls.text(value: unknown): string
    assert(type(value) == "string", "expected disclosed text")
    return value
end

function controls.number(value: unknown): number
    assert(type(value) == "number", "expected a disclosed number")
    return value
end

function controls.array(value: unknown): { unknown }
    assert(type(value) == "table", "expected a disclosed array")
    local source = value :: { [unknown]: unknown }
    local length = #source
    for key in pairs(source) do
        assert(
            type(key) == "number" and key % 1 == 0 and key >= 1 and key <= length,
            "expected contiguous disclosed array indices"
        )
    end
    for index = 1, length do
        assert(source[index] ~= nil, "expected contiguous disclosed array indices")
    end
    return value :: { unknown }
end

local function reference_text(value: unknown, namespace: LabelNamespace?): string?
    if type(value) ~= "table" then
        return nil
    end
    local reference = controls.record(value)
    if namespace ~= nil then
        local key = reference[namespace]
        return if key == nil then nil else controls.text(key)
    end
    for _, variant in ipairs({ "pack", "engine", "structural" }) do
        local key = reference[variant]
        if key ~= nil then
            return controls.text(key)
        end
    end
    return nil
end

function controls.label_reference(value: unknown, namespace: LabelNamespace?): string?
    if type(value) ~= "table" then
        return nil
    end
    local label = controls.record(value)
    if label.plain ~= nil then
        return nil
    end
    local keyed = label.keyed
    if keyed == nil then
        return nil
    end
    return reference_text(controls.record(keyed).reference, namespace)
end

function controls.label_plain(value: unknown): string
    local label = controls.record(value)
    assert(label.keyed == nil, "expected a Plain UI label")
    return controls.text(label.plain)
end

function controls.label_argument(
    value: unknown,
    name: string,
    kind: LabelArgumentKind?,
    namespace: LabelNamespace?
): string?
    if type(value) ~= "table" then
        return nil
    end
    local label = controls.record(value)
    if label.keyed == nil then
        return nil
    end
    local keyed = controls.record(label.keyed)
    for _, item in ipairs(controls.array(keyed.args)) do
        local argument = controls.record(item)
        if argument.name == name then
            local arg_value = controls.record(argument.value)
            if kind == "plain" then
                if namespace ~= nil or arg_value.plain == nil then
                    return nil
                end
                return controls.text(arg_value.plain)
            end
            if kind == "ref" or namespace ~= nil then
                return reference_text(arg_value.ref, namespace)
            end
            if arg_value.plain ~= nil then
                return controls.text(arg_value.plain)
            end
            return reference_text(arg_value.ref, nil)
        end
    end
    return nil
end

function controls.word(value: unknown): string
    if type(value) == "string" then
        return value
    end
    local label = controls.record(value)
    if label.plain ~= nil then
        return controls.text(label.plain)
    end
    local reference = assert(controls.label_reference(value), "expected a plain or keyed UI label")
    return reference
end

function controls.primary_label(player: number, target: SpecObservedTarget, key: string)
    local labels = {}
    for _, hint in ipairs(t.action_hints(player, target)) do
        if hint.gesture == "primary" and hint.group ~= "suggestion" then
            local label = assert(controls.label_reference(hint.label), "primary action is keyed")
            table.insert(labels, label)
        end
    end
    assert(
        #labels == 1 and labels[1] == key,
        "one state-specific primary action: " .. key .. "; got " .. table.concat(labels, ", ")
    )
end

function controls.texts(value: unknown): { string }
    local values = controls.array(value)
    local texts = table.create(#values, "")
    for index, value in ipairs(values) do
        texts[index] = controls.text(value)
    end
    return texts
end

function controls.rows(value: unknown): { Record }
    local source = controls.array(value)
    local rows = table.create(#source) :: { Record }
    for _, row in ipairs(source) do
        table.insert(rows, controls.record(row))
    end
    return rows
end

-- The typed reason a listed row would not take a press, or nil for an
-- ordinary control. The field is absent on ordinary rows.
function controls.unavailable(row: Record): string?
    local reason = row.unavailable
    return if reason == nil then nil else controls.word(reason)
end

-- Every toggle row on one field a press can actually land on, in the
-- order the document drew them. A grayed row is listed, inert and
-- skipped here, so a caller that walks a list never hammers one
-- (../lunatic/docs/devices/joining.md).
function controls.pressable(state: Record, field: string): { Record }
    local out: { Record } = {}
    for _, row in ipairs(controls.rows(state.toggles or {})) do
        if row.field == field and controls.unavailable(row) == nil then
            out[#out + 1] = row
        end
    end
    return out
end

function controls.state(p: number, channel: string?): Record
    return controls.record(t.ui(p, channel) or {})
end

-- Declared live properties streamed on a script document (`state.live`) or a
-- module document carrying a script view (`state.script.live`).
function controls.live(state: Record): Record
    if type(state.live) == "table" then
        return controls.record(state.live)
    end
    if type(state.script) == "table" then
        local script = controls.record(state.script)
        if type(script.live) == "table" then
            return controls.record(script.live)
        end
    end
    return {}
end

-- Linked endpoints' remote live feeds (`state.script.linked` or `state.linked`).
function controls.linked(state: Record): { Record }
    if type(state.linked) == "table" then
        return controls.rows(state.linked)
    end
    if type(state.script) == "table" then
        local script = controls.record(state.script)
        if type(script.linked) == "table" then
            return controls.rows(script.linked)
        end
    end
    return {}
end

function controls.find(p: number, suffix: string, scope: Scope?): Node?
    local found: Node? = nil
    local function visit(value: unknown): ()
        if type(value) ~= "table" then
            return
        end
        local node = controls.record(value)
        if scope and node.window then
            local window = controls.record(node.window)
            if window.document ~= scope.document or window.generation ~= scope.generation then
                return
            end
        end
        if type(node.id) == "string" and node.id:sub(-#suffix) == suffix then
            assert(found == nil, "ambiguous rendered control: " .. suffix)
            found = node :: Node
        end
        for _, child in pairs(node) do
            if type(child) == "table" then
                visit(child)
            end
        end
    end
    visit(t.ui_tree(p))
    return found
end

function controls.node(p: number, suffix: string, scope: Scope?): Node
    local node = assert(controls.find(p, suffix, scope), "missing rendered control: " .. suffix)
    return node
end

function controls.press(p: number, suffix: string, gesture: string?, scope: Scope?): ()
    local node = controls.node(p, suffix, scope)
    t.ui_press(p, node.id, gesture)
end

-- Details is an explicit workspace page. Its body wrapper is the open
-- marker; the old `/information` module id is absent from the workspace
-- tree (ui/files.ts).
function controls.details(p: number, scope: Scope?): ()
    if controls.find(p, "/workspace/details", scope) and not controls.find(p, "/details-body", scope) then
        controls.press(p, "/workspace/details", nil, scope)
    end
end

-- Child rows are visible only on the workspace's Controls tab. Selecting the
-- tab also folds an open Details body (ui/files.ts). A window with no file
-- store draws the same rows without tabs, so there is nothing to select.
function controls.controls_page(p: number, scope: Scope?): ()
    if controls.find(p, "/controls-body", scope) then
        return
    end
    if controls.find(p, "/workspace/controls", scope) then
        controls.press(p, "/workspace/controls", nil, scope)
    end
end

local function option_matches(row: Record, option: Option?): boolean
    if option == nil then
        return row.option == nil
    end
    return row.option == tostring(option)
end

local function target_in_rows(
    value: unknown,
    field: string,
    option: Option?,
    kind: TargetKind,
    child: boolean
): Target?
    for index, row in ipairs(controls.rows(value or {})) do
        if row.field == field and option_matches(row, option) then
            return { kind = kind, row = row, index = index, child = child }
        end
    end
    return nil
end

local function toggle_target(state: Record, field: string, option: Option?): Target?
    local target = target_in_rows(state.toggles, field, option, "toggle", false)
    if target then
        return target
    end
    target = target_in_rows(state.labels, field, option, "label", false)
    if target then
        return target
    end
    for _, panel in ipairs(controls.rows(state.control_panels or {})) do
        target = target_in_rows(panel.toggles, field, option, "toggle", true)
        if target then
            return target
        end
        target = target_in_rows(panel.labels, field, option, "label", true)
        if target then
            return target
        end
    end
    return nil
end

local function setpoint_target(state: Record, field: string): Target?
    local target = target_in_rows(state.setpoints, field, nil, "setpoint", false)
    if target then
        return target
    end
    for _, panel in ipairs(controls.rows(state.control_panels or {})) do
        target = target_in_rows(panel.setpoints, field, nil, "setpoint", true)
        if target then
            target.panel_address = if type(panel.address) == "string" then panel.address else nil
            return target
        end
    end
    return nil
end

local function target_suffix(target: Target): string
    if target.kind == "label" then
        local label = if target.child then "press-" .. (target.index - 1) else tostring(target.index - 1)
        return "/label/" .. label .. "/press"
    end
    if target.kind == "setpoint" then
        return "/set/" .. controls.text(target.row.field) .. "/value"
    end
    local option = target.row.option
    local suffix = "/toggle/" .. controls.text(target.row.field) .. "/" .. (option == nil and "switch" or tostring(option))
    return if target.child and option == nil then suffix .. "/press" else suffix
end

local function fallback_suffix(target: Target): string
    if target.kind == "label" then
        local label = if target.child then "press-" .. (target.index - 1) else tostring(target.index - 1)
        return "/label/" .. label .. "/press"
    end
    local suffix = "/toggle-index/" .. (target.index - 1)
    return if target.child and target.row.option == nil then suffix .. "/press" else suffix
end

local function linked_entry(state: Record, address: string): (Record?, number?)
    for index, entry in ipairs(controls.linked(state)) do
        if entry.address == address then
            return entry, index
        end
    end
    return nil, nil
end

local function live_typed_value(field: string, value: number): string
    if field == "ratio" then
        return string.format("%.10g", value * 100)
    end
    return tostring(value)
end

-- Read one streamed live property row from a script document state.
function controls.live_row(ui: unknown, key: string): Record?
    local state = controls.record(ui)
    local live = state.live
    if live == nil and type(state.script) == "table" then
        live = controls.record(state.script).live
    end
    if type(live) ~= "table" then
        return nil
    end
    local entry = controls.record(live)[key]
    if type(entry) ~= "table" then
        return nil
    end
    return controls.record(entry)
end

-- Read one streamed live property's `value` from a script document state.
function controls.live_value(ui: unknown, key: string): unknown
    local entry = controls.live_row(ui, key)
    return if entry ~= nil then entry.value else nil
end

local function script_setpoint_live(state: Record, field: string): Record?
    local live = state.live
    if type(live) == "table" then
        local rows = controls.record(live)
        local candidates: { string } = if field == "temperature"
            then { "target_k" }
            elseif field == "release_kpa" then { "release_kpa", "tank.release_kpa" }
            else { field }
        for _, key in candidates do
            local entry = rows[key]
            if type(entry) == "table" then
                return controls.record(entry)
            end
        end
    end
    if type(state.data) == "table" then
        local data = controls.record(state.data)
        local key = if field == "temperature" then "target_k" else field
        local entry = data[key]
        if type(entry) == "table" then
            return controls.record(entry)
        end
    end
    return nil
end

-- `channel` names a script channel's document ("programming" for a laptop
-- contact); nil is the default document.
function controls.toggle(p: number, field: string, option: Option?, channel: string?): ()
    local scope = assert(t.ui_document(p, channel), "no document observed")
    local state = controls.state(p, channel)
    local target = toggle_target(state, field, option)
    if target == nil then
        if state.document == "script" or controls.live(state)[field] ~= nil then
            local suffix = "/toggle/" .. field .. "/" .. (if option == nil then "switch" else tostring(option))
            local node = assert(controls.find(p, suffix, scope), "missing rendered script switch: " .. suffix)
            controls.press(p, node.id, nil, scope)
            return
        end
        local address, prop = field:match("^([^/]+)/(.+)$")
        if address ~= nil and prop ~= nil then
            local entry, index = linked_entry(state, address)
            if entry ~= nil and type(entry.live) == "table" and controls.record(entry.live)[prop] ~= nil then
                controls.controls_page(p, scope)
                local tail = "/toggle/" .. prop .. "/" .. (if option == nil then "switch" else tostring(option))
                local node = controls.find(p, "/controls/" .. address .. tail, scope)
                    or controls.find(p, "/controls/index/" .. (assert(index) - 1) .. tail, scope)
                controls.press(p, assert(node, "missing rendered linked switch: " .. field).id, nil, scope)
                return
            end
        end
        error("missing disclosed switch: " .. field)
    end
    -- The link lock stays in the workspace heading across every page. Use it
    -- directly when present, so toggling the lock never opens Details first.
    if field == "link_lock" then
        local heading = controls.find(p, "/toggle/link_lock/switch", scope)
        if heading then
            controls.press(p, heading.id, nil, scope)
            return
        end
    end
    if target.child then
        controls.controls_page(p, scope)
    else
        controls.details(p, scope)
    end
    local suffix = target_suffix(target)
    local node = controls.find(p, suffix, scope)
    if not node and target.kind ~= "setpoint" then
        node = controls.find(p, fallback_suffix(target), scope)
    end
    controls.press(p, assert(node, "missing rendered switch: " .. suffix).id, nil, scope)
end

-- Press a grayed row the way a client that ignored the graying would.
-- The row is DRAWN, so the press is aimed at a node that is really
-- there -- and that node carries no gesture at all, so the press raises
-- instead of landing. Answers the reason, for a caller going on to
-- assert nothing moved.
function controls.press_inert(p: number, field: string, option: Option?, channel: string?): string
    local scope = assert(t.ui_document(p, channel), "no document observed")
    local state = controls.state(p, channel)
    local target = assert(toggle_target(state, field, option), "missing disclosed row: " .. field)
    local reason = assert(controls.unavailable(target.row), "the row is a control, not grayed")
    if target.child then
        controls.controls_page(p, scope)
    else
        controls.details(p, scope)
    end
    local suffix = target_suffix(target)
    local fallback = fallback_suffix(target)
    local drawn = controls.find(p, suffix, scope) or controls.find(p, fallback, scope)
    local node = assert(drawn, "a grayed row is drawn, not hidden: " .. suffix)
    local pressed = pcall(function()
        t.ui_press(p, node.id)
    end)
    assert(not pressed, "and it carries no gesture: " .. suffix)
    return reason
end

-- What a player types for a stored value: a row with `shown` reads
-- `value × shown.scale` and the panel divides it back on send.
local function typed_value(row: Record, value: number): string
    if row.shown == nil then
        return tostring(value)
    end
    local scale = controls.number(controls.record(row.shown).scale)
    return string.format("%.10g", value * scale)
end

local script_text_act_at: { [number]: number } = {}

-- Valued script-document acts on a live feed share `take_text_act_turn`
-- (500 ms cooldown, `sim/ui/settings.rs`). Advance one exact 0.5 s step when
-- a prior valued act landed inside that window in the same world so the turn
-- clears without shifting the 0.5 s atmos pass phase.
local function pace_script_valued_act(p: number, state: Record): ()
    if state.document ~= "script" or next(controls.live(state)) == nil then
        return
    end
    local every = math.ceil(0.5 * t.tick_hz())
    local now = t.now()
    local last = script_text_act_at[p]
    if last ~= nil and now >= last and now < last + every then
        t.run_seconds(0.5)
        now = t.now()
    end
    script_text_act_at[p] = now
end

-- `value` is in stored units (a ratio as a fraction, 0.79).
function controls.set(p: number, field: string, value: number | "min" | "max", channel: string?): ()
    local scope = assert(t.ui_document(p, channel), "no document observed")
    local state = controls.state(p, channel)
    local target = setpoint_target(state, field)
    if target == nil then
        if state.document == "script" then
            pace_script_valued_act(p, state)
            local suffix = "/set/" .. field .. "/value"
            local node = assert(controls.find(p, suffix, scope), "missing rendered script control: " .. suffix)
            local stored: number
            if value == "min" or value == "max" then
                local live_row = assert(script_setpoint_live(state, field), "missing live setpoint: " .. field)
                stored = controls.number(live_row[value])
            else
                stored = value :: number
            end
            t.ui_edit(p, node.id, live_typed_value(field, stored))
            t.ui_press(p, node.id, "change")
            return
        end
        local live = controls.live(state)
        local live_prop = live[field]
        if type(live_prop) == "table" and controls.record(live_prop).kind == "number" then
            local row = controls.record(live_prop)
            local stored = if value == "min" or value == "max"
                then controls.number(row[value])
                else value :: number
            local node = controls.node(p, "/set/" .. field .. "/value", scope)
            t.ui_edit(p, node.id, live_typed_value(field, stored))
            t.ui_press(p, node.id, "change")
            return
        end
        local address, prop = field:match("^([^/]+)/(.+)$")
        if address ~= nil and prop ~= nil then
            local entry, index = linked_entry(state, address)
            if entry ~= nil and type(entry.live) == "table" then
                local linked_prop = controls.record(entry.live)[prop]
                if type(linked_prop) == "table" and controls.record(linked_prop).kind == "number" then
                    local row = controls.record(linked_prop)
                    local stored = if value == "min" or value == "max"
                        then controls.number(row[value])
                        else value :: number
                    controls.controls_page(p, scope)
                    local tail = "/set/" .. prop .. "/value"
                    local node = controls.find(p, "/controls/" .. address .. tail, scope)
                        or controls.find(p, "/controls/index/" .. (assert(index) - 1) .. tail, scope)
                    local resolved = assert(node, "missing rendered linked setpoint: " .. field)
                    t.ui_edit(p, resolved.id, live_typed_value(prop, stored))
                    t.ui_press(p, resolved.id, "change")
                    return
                end
            end
        end
        error("missing disclosed setpoint: " .. field)
    end
    if target.child then
        controls.controls_page(p, scope)
    else
        controls.details(p, scope)
    end
    local suffix = target_suffix(target)
    local node = controls.find(p, suffix, scope)
    if not node and target.child and target.panel_address ~= nil then
        local panel_marker = "/controls/" .. target.panel_address .. "/"
        local fallback = "/set/index/" .. (target.index - 1) .. "/value"
        local found: Node? = nil
        local function visit(value: unknown): ()
            if type(value) ~= "table" then
                return
            end
            local item = controls.record(value)
            if scope and item.window then
                local window = controls.record(item.window)
                if window.document ~= scope.document or window.generation ~= scope.generation then
                    return
                end
            end
            if
                type(item.id) == "string"
                and string.find(item.id, panel_marker, 1, true) ~= nil
                and item.id:sub(-#fallback) == fallback
            then
                assert(found == nil, "ambiguous rendered setpoint fallback: " .. fallback)
                found = item :: Node
            end
            for _, child in pairs(item) do
                if type(child) == "table" then
                    visit(child)
                end
            end
        end
        visit(t.ui_tree(p))
        node = found
    end
    local resolved = assert(node, "missing rendered control: " .. suffix)
    local stored = if value == "min" or value == "max"
        then controls.number(target.row[value])
        else value :: number
    t.ui_edit(p, resolved.id, typed_value(target.row, stored))
    t.ui_press(p, resolved.id, "change")
end

local function script_shelf_products(p: number): { Record }
    local state = controls.state(p)
    if state.document ~= "script" or type(state.data) ~= "table" then
        return {}
    end
    local data = controls.record(state.data)
    if data.kind ~= "shelf" then
        return {}
    end
    return controls.rows(data.products or {})
end

function controls.product(p: number, product: string): Node
    for index, row in ipairs(script_shelf_products(p)) do
        if row.item == product then
            return controls.node(p, "/product/" .. (index - 1) .. "/vend", t.ui_document(p))
        end
    end
    error("product is not on the disclosed shelf: " .. product)
end

function controls.vend(p: number, product: string): ()
    t.ui_press(p, controls.product(p, product).id)
end

function controls.has_product(p: number, product: string): boolean
    for index, row in ipairs(script_shelf_products(p)) do
        if row.item == product then
            return controls.find(p, "/product/" .. (index - 1) .. "/vend") ~= nil
        end
    end
    return false
end

-- Press a pack-declared script action rendered by ui/documents/extras.ts or
-- ui/documents/status-display.ts (`/act/<key>`).
function controls.script_action(p: number, key: string, channel: string?): ()
    local scope = assert(t.ui_document(p, channel), "no document observed")
    controls.press(p, "/act/" .. key, nil, scope)
end

-- Fill and submit a pack-declared bounded text input (`/act/<key>/value` + `/send`).
function controls.script_input(p: number, key: string, value: string, channel: string?): ()
    local scope = assert(t.ui_document(p, channel), "no document observed")
    pace_script_valued_act(p, controls.state(p, channel))
    local node = controls.node(p, "/act/" .. key .. "/value", scope)
    t.ui_edit(p, node.id, value)
    controls.press(p, "/act/" .. key .. "/send", nil, scope)
end

-- Fitted part sockets streamed under `script.live.parts` (or `live.parts`).
function controls.parts(ui: unknown): { Record }
    local state = controls.record(ui)
    local live = state.live
    if live == nil and type(state.script) == "table" then
        live = controls.record(state.script).live
    end
    if type(live) ~= "table" then
        return {}
    end
    local prop = controls.record(live).parts
    if type(prop) ~= "table" then
        return {}
    end
    local reading = controls.record(prop)
    if reading.kind ~= "reading" or type(reading.value) ~= "table" then
        return {}
    end
    return controls.rows(reading.value)
end

function controls.build(
    p: number,
    item: string,
    recipe: string,
    x: number,
    y: number,
    ox: number?,
    oy: number?
): ()
    local hands = t.hands(p)
    if hands.held ~= item then
        if hands[1] == item or hands[2] == item then
            t.swap_hands(p)
            t.tick()
            assert(t.hands(p).held == item, "swapped to build material: " .. item)
        else
            error("builder does not hold material for build: " .. item)
        end
    end
    t.use_self(p)
    t.tick()
    local panel = controls.record(assert(t.ui(p), "build window opens"))
    assert(panel.document == "script", "pack build document")
    local data = controls.record(panel.data)
    assert(data.kind == "build" or data.kind == "tiling", "pack build view")
    for index, row in ipairs(controls.rows(data.recipes or {})) do
        if row.recipe == recipe then
            local arm = "/recipe/" .. (index - 1) .. "/arm"
            if data.armed ~= recipe then
                controls.press(p, arm)
            end
            if ox ~= nil and oy ~= nil then
                t.click_tile(p, x, y, ox, oy)
            else
                t.click_tile(p, x, y)
            end
            t.tick()
            if t.ui(p) ~= nil then
                controls.press(p, arm)
                t.ui_close(p)
            end
            return
        end
    end
    error("recipe is not in the disclosed build window: " .. recipe)
end

return controls
