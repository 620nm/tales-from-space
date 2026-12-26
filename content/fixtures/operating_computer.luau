-- Operating computer: opens a script document streaming visible lying bodies
-- on the four orthogonal tiles beside the machine (`live.nearby`), requiring a
-- standing viewer (`viewer_posture = "standing"`), and lets the surgeon pick
-- their aimed zone (`sim.body.set_facts{ zone }`).

local surgery = require("@lib/medical/surgery")
local surgery_types = require("@lib/medical/surgery_types")

local content = {
    id = "operating_computer",
}

type OperatingComputerView = {
    kind: "operating_computer",
    zone: string,
    zones: { { id: string, label: string } },
    ops: { surgery_types.ConsoleOp },
    covers: { [string]: { string } },
}

local ACTIONS: { [string]: number } = {
    set_zone = 32,
}
table.freeze(ACTIONS)

local LIVE: UiLiveFeed = {
    nearby = {
        radius = 1,
        diagonal = false,
        posture = "lying",
        kind = "body",
    },
}

local function build_view(
    zone: string,
    parts: { [string]: PartRead }?
): OperatingComputerView
    return {
        kind = "operating_computer",
        zone = zone,
        zones = surgery.zones_for(parts),
        ops = surgery.console_ops(),
        covers = surgery.clothing_covers(),
    }
end

local function on_interaction_use(ev: InteractionUsePayload): boolean | { replaced: boolean }
    if ev.gesture ~= "primary" then
        return { replaced = false }
    end
    if not sim.is_powered(ev.subject) then
        return true
    end
    local zone = sim.zone(ev.actor) or "chest"
    local parts = sim.parts(ev.actor)
    ui.open({
        viewer = ev.actor,
        owner = ev.subject,
        view = build_view(zone, parts),
        actions = ACTIONS,
        live = LIVE,
        viewer_posture = "standing",
    })
    return true
end

local function on_interaction_act(ev: InteractionActPayload): boolean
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
    ui.update({
        viewer = ev.actor,
        owner = ev.subject,
        view = build_view(zone, parts),
        actions = ACTIONS,
        live = LIVE,
    })
    return true
end

if sim ~= nil then
    local script_definition =
        sim.define("behavior", "lunatic/tfs:" .. content.id, { prototype = content.id })
    script_definition:handle("interaction.use", { kind = "replace", route = "interact" }, on_interaction_use)
    script_definition:handle("interaction.act", { kind = "replace", route = "act" }, on_interaction_act)
end

return content
