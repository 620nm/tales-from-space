-- Read and press the surgical choice window (`content/lib/medical/surgery.luau`,
-- `ui/medical/surgery.ts`) and the operating computer window
-- (`content/fixtures/operating_computer.luau`, `ui/medical/operating-computer.ts`).
local controls = require("@helpers/ui_controls")

local window = {}

export type Choice = {
    id: string,
    op: string,
    op_name: string,
    socket: string?,
    organ_name: string?,
}

export type RenderedRow = {
    section: string,
    label: string,
    value: string,
}

function window.choices(p: number): { Choice }
    local state = controls.record(assert(t.ui(p, "surgery"), "surgery choice document opened"))
    assert(state.document == "script", "surgery choices is a script document")
    local data = controls.record(state.data)
    assert(data.kind == "surgery_choices", "surgery choice view kind")
    local out: { Choice } = {}
    for _, raw in ipairs(controls.rows(data.choices or {})) do
        table.insert(out, {
            id = controls.text(raw.id),
            op = controls.text(raw.op),
            op_name = controls.text(raw.op_name),
            socket = if raw.socket ~= nil then controls.text(raw.socket) else nil,
            organ_name = if raw.organ_name ~= nil then controls.text(raw.organ_name) else nil,
        })
    end
    return out
end

function window.choice_face(choice: Choice): string
    if choice.organ_name ~= nil then
        return choice.op_name .. " " .. choice.organ_name
    end
    return choice.op_name
end

function window.pick(p: number, match: (Choice) -> boolean): Choice
    local choices = window.choices(p)
    local scope = assert(t.ui_document(p, "surgery"), "surgery choice document scope")
    for index, choice in ipairs(choices) do
        if match(choice) then
            controls.press(p, "/choice/" .. (index - 1), nil, scope)
            return choice
        end
    end
    error("no matching surgery choice")
end

function window.console_patients(p: number): { controls.Record }
    local state = controls.record(assert(t.ui(p), "operating computer document opened"))
    assert(state.document == "script", "operating computer is a script document")
    local data = controls.record(state.data)
    assert(data.kind == "operating_computer", "operating computer view kind")
    local live = controls.record(state.live or {})
    local nearby = controls.record(live.nearby)
    assert(nearby.kind == "entities", "nearby live feed carries entities")
    return controls.rows(nearby.value or {})
end

-- Extract rendered LabeledList rows for each patient section from the pack UI tree.
function window.console_rows(p: number): { RenderedRow }
    local patients = window.console_patients(p)
    local scope = assert(t.ui_document(p), "operating computer document scope")
    local out: { RenderedRow } = {}
    for p_index, patient in ipairs(patients) do
        local section = controls.text(patient.name)
        local list = controls.find(p, "/patient/" .. (p_index - 1) .. "/rows", scope)
        if list ~= nil and type(list.children) == "table" then
            for _, row_raw in ipairs(controls.rows(list.children)) do
                local children = controls.rows(row_raw.children or {})
                if #children >= 2 then
                    table.insert(out, {
                        section = section,
                        label = controls.text(children[1].text or ""),
                        value = controls.text(children[2].text or ""),
                    })
                end
            end
        end
    end
    return out
end

function window.console_set_zone(p: number, zone_id: string): ()
    local scope = assert(t.ui_document(p), "operating computer document scope")
    controls.press(p, "/zone/" .. zone_id, nil, scope)
end

return window
