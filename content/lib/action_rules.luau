-- Declarative primary gestures share selectors with the content that owns them.
local ui_label = require("@lib/ui_label")
export type Selector =
    boolean
    | { fact: string, value: string }
    | { all: { Selector } }
    | { any: { Selector } }
    | { ["not"]: Selector }
-- A refusal row speaks `label` instead of running the handler when `when` holds.
export type Refusal = { when: Selector, label: ui_label.PackLabel, hint_only: boolean? }
export type Action = {
    id: string,
    gesture: string,
    route: string,
    label: string,
    target: Selector,
    held: Selector?,
    visible: Selector?,
    uses_held: boolean?,
    refuse: { Refusal }?,
}

local rules = {}

function rules.fact(name: string, value: string | number | boolean): Selector
    return { fact = name, value = tostring(value) }
end

function rules.kind(kind: string): Selector
    return rules.fact("target.kind", kind)
end

local supports = { "station_base", "lattice", "catwalk" }
local plated_ids = { "floor_tiles", "reinforcement", "grid_cover", table.unpack(supports) }
local deck_ids = { "roof_membrane", table.unpack(plated_ids) }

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
    clauses[#clauses + 1] = { ["not"] = rules.fact("target.has_component", "lead_wall") }
    return { all = clauses }
end

-- A substrate hit is turf. A named support also counts under a listed
-- cover, but never just because another support shares the tile.
local function deck_clauses(ids: { string }): { Selector }
    local turf = rules.kind("turf")
    local selected: { Selector } = {}
    local listed: { Selector } = {}
    for _, id in supports do
        local clicked = rules.fact("target.component", id)
        if table.find(ids, id) then
            listed[#listed + 1] = clicked
        else
            selected[#selected + 1] = clicked
        end
    end
    -- Only a mixed list can admit an unlisted support beside a listed
    -- one. In that case require a listed cover above the selected support.
    local clauses: { Selector } = { deck_matches("target.has_component", ids) }
    if #listed > 0 and #selected > 0 then
        listed[#listed + 1] = turf
        for _, id in ids do
            if not table.find(supports, id) then
                listed[#listed + 1] = rules.fact("target.has_component", id)
            end
        end
        clauses[#clauses + 1] = { any = listed }
    end
    selected[#selected + 1] = turf
    if #selected + #ids <= 8 then
        for _, id in ids do
            selected[#selected + 1] = rules.fact("target.component", id)
        end
    else
        selected[#selected + 1] = deck_matches("target.component", ids)
    end
    clauses[#clauses + 1] = { any = selected }
    return clauses
end

local function deck(ids: { string }): Selector
    return without_walls(deck_clauses(ids))
end

function rules.deck(...: string): Selector
    return deck({ ... })
end

function rules.any_deck(): Selector
    return deck(deck_ids)
end

-- `any_deck` but bare roofing, for a selector with no room for one more
-- clause (a condition allows 32); roofing gets a row of its own there.
function rules.plated_deck(): Selector
    return deck(plated_ids)
end

-- Plating or roofing, bare or under a tile or a grid. A cover hides the base
-- under it from these facts, so each is named.
function rules.sealed_deck(): Selector
    local ids = { "station_base", "roof_membrane", "floor_tiles", "grid_cover" }
    local clicked: { Selector } = { rules.kind("turf") }
    for _, id in ids do
        clicked[#clicked + 1] = rules.fact("target.component", id)
    end
    return without_walls({ deck_matches("target.has_component", ids), { any = clicked } })
end

-- Tools that accept turf already accept substrate hits. The standard
-- group includes every support below the extra covers.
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
        { ["not"] = rules.fact("target.has_component", "lead_wall") },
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
    clauses[#clauses + 1] = rules.fact("target.has_material", true)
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

-- A lit flame held to a deck or natural ground, then to bare roofing.
-- Shares one `without_walls` conjunction across deck and ground to stay within
-- the 32-node / depth-4 action condition cap.
function rules.ignite(): (Action, Action)
    local lit = rules.fact("held.state", "lit")
    local ground_surface: Selector = {
        all = {
            { any = { rules.kind("turf"), rules.kind("component") } },
            rules.fact("target.has_material", true),
        },
    }
    local surface = rules.primary(
        "ignite",
        without_walls({
            { any = { { all = deck_clauses(plated_ids) }, ground_surface } },
        }),
        lit
    )
    local roofing = rules.primary("ignite_roofing", rules.deck("roof_membrane"), lit)
    roofing.label = surface.label
    return surface, roofing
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
