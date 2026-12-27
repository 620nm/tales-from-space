-- Read and operate the rapid pipe dispenser through its visible dial panel.
local ui_controls = require("@helpers/ui_controls")

local function dial_spec(p: number, key: string): ui_controls.Record
    local data = ui_controls.record(ui_controls.state(p).data)
    for _, dial in ipairs(ui_controls.rows(data.dials)) do
        if dial.key == key then
            return dial
        end
    end
    error("no dial named " .. key)
end

local function set(p: number, key: string, index: string | number): ()
    ui_controls.press(p, "/dial/" .. key .. "/" .. tostring(index))
    t.tick()
end

-- What one dial currently reads, mapped from its streamed live index.
local function shows(p: number, key: string): string?
    local state = ui_controls.state(p)
    local live = ui_controls.record(assert(state.live, "dial window streams live properties"))
    local prop = ui_controls.record(assert(live["dial." .. key], "missing live dial " .. key))
    local selected = ui_controls.text(prop.value)
    for _, opt in ipairs(ui_controls.rows(dial_spec(p, key).options)) do
        if opt.value == selected then
            return ui_controls.text(opt.label)
        end
    end
    return nil
end

-- Which button on a dial's row wears that word. Looked up rather than
-- counted on purpose: the fitting roster GROWS every time a new device
-- lands, and a spec that hardcoded "recipe 11 is the connector" would
-- break on somebody else's content file.
local function pick(p: number, key: string, label: string): string
    for _, opt in ipairs(ui_controls.rows(dial_spec(p, key).options)) do
        if opt.label == label then
            return ui_controls.text(opt.value)
        end
    end
    error("no " .. key .. " button labeled " .. label)
end

return table.freeze({ dial_spec = dial_spec, set = set, shows = shows, pick = pick })
