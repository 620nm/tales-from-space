-- Operating computer: opens a script document streaming visible lying bodies
-- on the four orthogonal tiles beside the machine (`live.nearby`), requiring a
-- standing viewer (`viewer_posture = "standing"`), and lets the surgeon pick
-- their aimed zone (`sim.body.set_facts{ zone }`).

local surgery = require("@lib/medical/surgery")

local content = {
    id = "operating_computer",
}

local ACTIONS: { [string]: number } = {
    set_zone = 32,
}

local LIVE: UiLiveFeed = {
    nearby = {
        radius = 1,
        diagonal = false,
        posture = "lying",
        kind = "body",
    },
}

local function build_view(actor: Handle): { [string]: any }
    return {
        kind = "operating_computer",
        zone = sim.zone(actor) or "chest",
        zones = surgery.zones_for(actor),
        ops = surgery.console_ops(),
        covers = surgery.clothing_covers(),
    }
end

if sim ~= nil then
    local script_definition =
        sim.define("behavior", "lunatic/tfs:" .. content.id, { prototype = content.id })

    script_definition:handle("interaction.use", { kind = "replace", route = "interact" }, function(ev)
        if ev.gesture ~= "primary" then
            return { replaced = false }
        end
        if not sim.is_powered(ev.subject) then
            return true
        end
        ui.open({
            viewer = ev.actor,
            owner = ev.subject,
            view = build_view(ev.actor),
            actions = ACTIONS,
            live = LIVE,
            viewer_posture = "standing",
        })
        return true
    end)

    script_definition:handle("interaction.act", { kind = "replace", route = "act" }, function(ev)
        if ev.action ~= "set_zone" or type(ev.value) ~= "string" then
            return true
        end
        local zone: string = ev.value
        local parts = sim.parts(ev.actor)
        if parts == nil or parts[zone] == nil then
            return true
        end
        sim.body.set_facts({
            entity = ev.actor,
            facts = { zone = zone },
        })
        local view = build_view(ev.actor)
        view.zone = zone
        ui.update({
            viewer = ev.actor,
            owner = ev.subject,
            view = view,
            actions = ACTIONS,
            live = LIVE,
        })
        return true
    end)
end

return content
