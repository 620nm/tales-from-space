-- Declarative primary gestures share selectors with the content that owns them.
export type Selector =
    boolean
    | { fact: string, value: string }
    | { all: { Selector } }
    | { any: { Selector } }
    | { ["not"]: Selector }
export type Action = {
    id: string,
    gesture: string,
    route: string,
    label: string,
    target: Selector,
    held: Selector?,
    visible: Selector?,
    uses_held: boolean?,
}

local rules = {}

function rules.fact(name: string, value: string | number | boolean): Selector
    return { fact = name, value = tostring(value) }
end

function rules.kind(kind: string): Selector
    return rules.fact("target.kind", kind)
end

function rules.deck(...: string): Selector
    local turfs: { Selector } = {}
    for _, id in ipairs({ ... }) do
        table.insert(turfs, rules.fact("target.has_component", id))
    end
    local target_kind: Selector = { any = { rules.kind("turf"), rules.kind("component") } }
    local prototype: Selector = { any = turfs }
    return { all = { target_kind, prototype,
        { ["not"] = rules.fact("target.has_component", "wall") },
        { ["not"] = rules.fact("target.has_component", "reinforced_wall") } } }
end

-- Any floor a crewman can stand a tool on: gratings and lattices
-- included, walls excluded. A tool whose work only some decks support
-- aims here and refuses out loud, rather than going quiet on the rest.
function rules.any_deck(): Selector
    return rules.deck(
        "station_base",
        "floor_tiles",
        "reinforcement",
        "grid_cover",
        "lattice",
        "catwalk"
    )
end

-- The clauses of `underfoot_tile`, flat, so a selector can extend them
-- without nesting deeper (a condition allows depth 4).
local function underfoot_clauses(): { Selector }
    return {
        { any = { rules.kind("turf"), rules.kind("component") } },
        { ["not"] = rules.fact("target.has_component", "wall") },
        { ["not"] = rules.fact("target.has_component", "reinforced_wall") },
    }
end

-- A deck, or the ground outdoors: anything underfoot that is not a wall.
function rules.underfoot_tile(): Selector
    return { all = underfoot_clauses() }
end

-- Natural ground: underfoot, with a ground material (engine
-- `target.has_material`). Space, lattice and bare plating have none.
function rules.ground(): Selector
    local clauses = underfoot_clauses()
    table.insert(clauses, rules.fact("target.has_material", true))
    return { all = clauses }
end

function rules.exposed_deck(conduit: string): Selector
    return {
        all = { { any = { rules.kind("turf"), rules.kind("component") } },
            rules.fact("target.conduit_installable", conduit) },
    }
end

function rules.conduit(conduit: string): Selector
    return { all = { rules.kind("conduit"), rules.fact("target.conduit", conduit) } }
end

function rules.primary(id: string, target: Selector, held: Selector?): Action
    return {
        id = id,
        gesture = "primary",
        route = "held",
        label = "lunatic/tfs:ui.affordance." .. id,
        target = target,
        held = held,
    }
end

-- The click on the item in the active hand, for the card that names it.
function rules.self_use(id: string): Action
    return {
        id = id,
        gesture = "self",
        route = "self_use",
        label = "lunatic/tfs:ui.affordance." .. id,
        target = true,
    }
end

-- A self-use row on any gesture the item declares, captioned by a full
-- catalog key and shown while `visible` holds: one row per appearance state
-- whose caption differs.
function rules.gesture_use(id: string, gesture: string, label: string, visible: Selector?): Action
    return {
        id = id,
        gesture = gesture,
        route = "self_use",
        label = label,
        target = true,
        visible = visible,
    }
end

function rules.attack(id: string, held: Selector?, label: string?): Action
    local action = rules.primary(id, rules.kind("player"), held)
    action.route = "attack"
    action.uses_held = true
    if label then
        action.label = "lunatic/tfs:ui.affordance." .. label
    end
    return action
end

return rules
