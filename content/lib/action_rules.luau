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

local deck_ids = { "station_base", "floor_tiles", "reinforcement", "grid_cover", "lattice", "catwalk" }

local function deck_matches(fact: string, ids: { string }): Selector
    local matches: { Selector } = {}
    for _, id in ids do
        matches[#matches + 1] = rules.fact(fact, id)
    end
    return { any = matches }
end

local function without_walls(clauses: { Selector }): Selector
    clauses[#clauses + 1] = { ["not"] = rules.fact("target.has_component", "wall") }
    clauses[#clauses + 1] = { ["not"] = rules.fact("target.has_component", "reinforced_wall") }
    return { all = clauses }
end

-- Bare turf needs an installed deck. A component click must also name that deck.
local function deck(ids: { string }): Selector
    return without_walls({
        deck_matches("target.has_component", ids),
        { any = { rules.kind("turf"), deck_matches("target.component", ids) } },
    })
end

function rules.deck(...: string): Selector
    return deck({ ... })
end

function rules.any_deck(): Selector
    return deck(deck_ids)
end

-- For tools that already accept bare turf. Keep the extra floor types in
-- their own group so each selector stays within eight alternatives.
function rules.deck_components(first: string, ...: string): Selector
    return without_walls({
        { any = { deck_matches("target.component", deck_ids), deck_matches("target.component", { first, ... }) } },
    })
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
