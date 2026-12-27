-- The intake: a pump head that stands up out of a floor hatch, or hangs on
-- a pole any number of levels under it. One body owns the hatch and one
-- cell on each level below; the state says where the head is, and each cell
-- wears its own window onto the pole.
--
-- A trip is one clip per level, timed by `CLIP_SECONDS`. At the end of each
-- clip the head goes on, turns back if it was told to, or hangs where it is
-- and tries again while something blocks the next tile.
local action_rules = require("@lib/action_rules")

local intake = {}

-- Where a state puts the head: at rest on `level`, or on its way there from
-- `from`. Level 0 is up out of the hatch; level n hangs n levels under it.
type HeadPlace = { level: number, from: number }
type LayeredSprite = { sprite: string, visual_layer: string }
type CellStack = string | { string | LayeredSprite }
type CellStacks = { CellStack }

intake.IDS = table.freeze({ "intake_1", "intake_2", "intake_3" })
intake.GOING_DOWN = "lunatic/tfs:intake.going_down"
intake.TRAVEL_TIMER = "lunatic/tfs:intake.travel"
-- Twelve frames at 100 ms: every clip that moves the head in
-- assets/sprites/23-drainage.ron.
intake.CLIP_SECONDS = 1.2

local RAISED = "raised"
local SOLID = "machine"
local WALK = "walk"
local SWITCH_SOUND = "switch_click"
local BLOCKED_ABOVE = "lunatic/tfs:structures.intake.blocked_above"
local BLOCKED_BELOW = "lunatic/tfs:structures.intake.blocked_below"
-- The deepest pole in `IDS`.
local MAX_LEVELS = 3

local function resting(level: number): string
    return if level == 0 then RAISED else "lowered_" .. level
end

-- The clip that ends with the head one level lower, on `level`.
local function lowering(level: number): string
    return "lowering_" .. level
end

-- The clip that starts with the head on `level` and ends one level higher.
local function raising(level: number): string
    return "raising_" .. level
end

local PLACES: { [string]: HeadPlace } = { [RAISED] = { level = 0, from = 0 } }
for level = 1, MAX_LEVELS do
    PLACES[resting(level)] = { level = level, from = level }
    PLACES[lowering(level)] = { level = level, from = level - 1 }
    PLACES[raising(level)] = { level = level - 1, from = level }
end
table.freeze(PLACES)

local HATCH = "intake_floor_lowered"

-- The picture on the hatch's own tile.
local function hatch_sprite(place: HeadPlace): string
    if place.level == place.from then
        return if place.level == 0 then "intake_floor_raised" else HATCH
    elseif place.from == 0 then
        return "intake_floor_lowering"
    elseif place.level == 0 then
        return "intake_floor_raising"
    end
    return HATCH
end

-- The hatch is flush in the deck, and the head stands up out of it like any
-- other fixture, so each draws on its own layer.
local function hatch_stack(place: HeadPlace): CellStack
    local head = hatch_sprite(place)
    if head == HATCH then
        return HATCH
    end
    return { HATCH, { sprite = head, visual_layer = "fixture" } }
end

-- The picture `depth` levels under the hatch.
local function shaft_sprite(place: HeadPlace, depth: number): string
    local level, from = place.level, place.from
    local clip: string
    if depth > level and depth > from then
        clip = "retracted"
    elseif level == from then
        clip = if depth == level then "hanging" else "pole"
    elseif level > from then
        clip = if depth == level then "arrive_down" elseif depth == from then "depart_down" else "pole_down"
    else
        clip = if depth == from then "depart_up" elseif depth == level then "arrive_up" else "pole_up"
    end
    return (if depth == 1 then "intake_ceiling_" else "intake_deep_") .. clip
end

-- The prototype whose pole reaches `levels` levels under its hatch. Solid
-- wherever the head or the pole is, and on the hatch while its shaft is open.
function intake.prototype(levels: number): { [string]: any }
    local id = "intake_" .. levels
    local states = { RAISED }
    for level = 1, levels do
        states[#states + 1] = resting(level)
        states[#states + 1] = lowering(level)
        states[#states + 1] = raising(level)
    end

    local footprint: { { [string]: any } } = {}
    for depth = 0, levels do
        local solid: { [string]: { string } } = {}
        for _, state in states do
            local place = PLACES[state]
            local occupied = if depth == 0
                then place.level == 0 or place.from == 0
                else depth <= place.level or depth <= place.from
            solid[state] = if occupied then { SOLID } else {}
        end
        footprint[depth + 1] = {
            at = { 0, 0, -depth },
            occupancy = {},
            state_occupancy = solid,
            visual_layer = if depth == 0 then nil else "fixture",
            sprite = if depth == 0 then nil else shaft_sprite(PLACES[RAISED], depth),
        }
    end

    local pictures: { [string]: CellStacks } = {}
    for _, state in states do
        local place = PLACES[state]
        local cells: CellStacks = { hatch_stack(place) }
        for depth = 1, levels do
            cells[depth + 1] = shaft_sprite(place, depth)
        end
        pictures[state] = cells
    end

    return {
        id = id,
        entity_class = "installed",
        -- The hatch is flush in the deck; the pole under it hangs in the open.
        visual_layer = "floor_fixture",
        name_label = "lunatic/tfs:entity." .. id .. ".name",
        name = "liquid intake",
        sprite = "intake_floor_raised",
        script = id,
        occupancy = {},
        footprint = footprint,
        states = states,
        state_sprites = pictures,
        examine = {
            flavor = "A caged pump head under a heavy cap, seated in a floor hatch. It drops on a jointed pole.",
        },
        actions = {
            {
                id = "move",
                gesture = "primary",
                route = "receiver",
                label = "lunatic/tfs:action.intake.move",
                held = action_rules.fact("held.present", false),
            },
        },
    }
end

-- What keeps the head from its next stop, as a catalog key, or nil. Only the
-- tile it newly fills matters: the rest of the pole already stands there.
local function blocked(cells: { TileAddress }, from: number, down: boolean): string?
    local filled: TileAddress? = nil
    if down then
        filled = cells[from + 2]
        -- The hatch opens its own floor; any deeper one must be open already.
        if filled == nil or (from > 0 and not sim.query.crossing(cells[from + 1], filled, WALK)) then
            return BLOCKED_BELOW
        end
    elseif from == 1 then
        filled = cells[1]
    end
    if filled == nil then
        return nil
    end
    local solidity = sim.solid_at(filled, WALK)
    if
        solidity == nil
        or solidity.blocking
        or #solidity.dense > 0
        or #sim.query.range(filled, 0, { kind = "body" }) > 0
    then
        return if down then BLOCKED_BELOW else BLOCKED_ABOVE
    end
    return nil
end

local function schedule(body: Handle): ()
    sim.timer.schedule({
        id = intake.TRAVEL_TIMER,
        scope = body,
        delay_seconds = intake.CLIP_SECONDS,
    })
end

local function show(body: Handle, state: string, current: string): ()
    if state ~= current then
        sim.appearance.set_state({ entity = body, state = state })
    end
end

-- Sends the head one level on from where its last clip left it.
local function travel(body: Handle, down: boolean): ()
    local state, cells = body.state, body.footprint
    local place = if state ~= nil then PLACES[state] else nil
    if state == nil or place == nil or cells == nil then
        return
    end
    local level = place.level
    if level == (if down then #cells - 1 else 0) then
        show(body, resting(level), state)
        return
    end
    if blocked(cells, level, down) ~= nil then
        show(body, resting(level), state)
    else
        show(body, if down then lowering(level + 1) else raising(level), state)
    end
    schedule(body)
end

-- A map may place an intake in the middle of a trip; it finishes it.
function intake.on_initialize(ev: EntityInitializeDonePayload): ()
    local body = ev.entity
    local place = PLACES[body.state or ""]
    if place ~= nil and place.level ~= place.from then
        sim.field.set({ entity = body, key = intake.GOING_DOWN, value = place.level > place.from })
        schedule(body)
    end
end

function intake.on_timer_fire(ev: TimerFirePayload): ()
    local body = ev.scope_entity
    if body ~= nil and body.alive then
        travel(body, sim.field.get(body, intake.GOING_DOWN) == true)
    end
end

-- A bare hand sends the head the other way: all the way down from the top,
-- up from anywhere else, and back the way it came during a trip.
function intake.on_use(ev: InteractionUsePayload): boolean | { [string]: any }
    if ev.implement ~= nil or ev.gesture ~= "primary" then
        return { replaced = false }
    end
    local body = ev.subject
    local place, cells = PLACES[body.state or ""], body.footprint
    if place == nil or cells == nil then
        return true
    end
    local under_way = sim.timer.remaining({ scope = body, id = intake.TRAVEL_TIMER }) ~= nil
    local down: boolean
    if under_way then
        down = sim.field.get(body, intake.GOING_DOWN) ~= true
    else
        down = place.level == 0
        local refusal = blocked(cells, place.level, down)
        if refusal ~= nil then
            return { refused = refusal }
        end
    end
    sim.field.set({ entity = body, key = intake.GOING_DOWN, value = down })
    sim.sound.play({ sound = SWITCH_SOUND, at = ev.at })
    if not under_way then
        travel(body, down)
    end
    return true
end

return intake
