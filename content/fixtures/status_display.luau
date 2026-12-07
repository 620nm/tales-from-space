-- A status display is programmed directly from its panel. The panel
-- owns validation and the forty-character bound; this handler owns the
-- two lines it means, their uppercase presentation, and blanking both.
-- tg's communications console runs both lines through `reject_bad_text`
-- (`code/game/machinery/computer/communications.dm:386-392`), whose
-- four-character exclusions are defined at
-- `code/__HELPERS/text.dm:81-106`. These direct fields are stricter:
-- tabs and newlines are refused too, because each control is one line.
local content = {
    id = "status_display",
}

local LINE1 = "lunatic/tfs:display_line1"
local LINE2 = "lunatic/tfs:display_line2"
local ACTIONS: { [string]: number } = {
    line1 = 40,
    line2 = 40,
    clear = 0,
}

if sim ~= nil then
    sim.define("entity_field", LINE1, {
        schema = { kind = "str", max_bytes = 64 },
        replicate = "sight",
    })
    sim.define("entity_field", LINE2, {
        schema = { kind = "str", max_bytes = 64 },
        replicate = "sight",
    })

    local behavior =
        sim.define("behavior", "lunatic/tfs:" .. content.id, { prototype = content.id })

    local function view_of(line1: string?, line2: string?): { [string]: any }
        return {
            kind = "status_display",
            line1 = line1 or "",
            line2 = line2 or "",
        }
    end

    local function current_line(display: Handle, key: string): string?
        local value = sim.field.get(display, key)
        return if type(value) == "string" then value else nil
    end

    local function display_text(value: string?): string?
        if value == nil or string.match(value, "%S") == nil then
            return nil
        end
        for index = 1, #value do
            local byte = string.byte(value, index)
            if byte < 32 or byte > 126 or byte == 47 or byte == 60 or byte == 62 or byte == 92 then
                return nil
            end
        end
        return string.upper(value)
    end

    behavior:handle(
        "interaction.use",
        { kind = "replace", route = "interact" },
        function(ev: InteractionUsePayload)
            if ev.gesture ~= "primary" then
                return { replaced = false }
            end
            ui.open({
                viewer = ev.actor,
                owner = ev.subject,
                view = view_of(
                    current_line(ev.subject, LINE1),
                    current_line(ev.subject, LINE2)
                ),
                actions = ACTIONS,
            })
            return true
        end
    )

    behavior:handle("interaction.act", { kind = "replace", route = "act" }, function(ev)
        local display = ev.subject
        if ev.action == "line1" then
            local text = display_text(ev.value)
            if text == nil then
                return true
            end
            sim.field.set({ entity = display, key = LINE1, value = text })
            ui.update_all({
                owner = display,
                view = view_of(text, current_line(display, LINE2)),
                actions = ACTIONS,
            })
            return true
        end
        if ev.action == "line2" then
            local text = display_text(ev.value)
            if text == nil then
                return true
            end
            sim.field.set({ entity = display, key = LINE2, value = text })
            ui.update_all({
                owner = display,
                view = view_of(current_line(display, LINE1), text),
                actions = ACTIONS,
            })
            return true
        end
        if ev.action == "clear" then
            sim.field.clear({ entity = display, key = LINE1 })
            sim.field.clear({ entity = display, key = LINE2 })
            ui.update_all({
                owner = display,
                view = view_of(nil, nil),
                actions = ACTIONS,
            })
            return true
        end
        return { replaced = false }
    end)
end

return content
