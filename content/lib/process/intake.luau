-- The active footprint is the depth gauge. Every clip admits one new
-- cell on descent, or releases the old tip when the upstroke finishes.
local tile = require("@lib/tile_geometry")

local intake = {}

intake.AUTOMATIC = "lunatic/tfs:intake.automatic"
intake.TIMER = "lunatic/tfs:intake.travel"
-- Twelve 100 ms frames in each travel clip in assets/sprites/23-drainage.ron.
local CLIP_SECONDS = 1.2

type Direction = "idle" | "up" | "down"

local function direction(state: string): Direction
    if string.sub(state, 1, 9) == "lowering_" then
        return "down"
    elseif string.sub(state, 1, 8) == "raising_" then
        return "up"
    end
    return "idle"
end

local function rest(depth: number): string
    return if depth == 0 then "raised" else "lowered_" .. depth
end

local function occupied(body: Handle, at: TileAddress, solid: TileSolidity): boolean
    if solid.blocking then
        return true
    end
    for _, owner in solid.dense do
        if owner ~= body then
            return true
        end
    end
    local page = sim.query.things({
        center = at,
        shape = { circle = { radius = 0 } },
        filter = { placement = "placed" },
    })
    if page.cut_short then
        return true
    end
    for _, entity in page.rows do
        if entity ~= body and entity.kind ~= nil then
            return true
        end
    end
    return false
end

-- The hatch pierces its own deck. Once deployed the head can land on a
-- floor, but cannot cross that floor to reach another room.
local function descent(body: Handle, head: TileAddress, depth: number): string?
    local below = sim.map_tile(head, head.x, head.y, head.z - 1)
    if not below then
        return "limit"
    end
    if depth > 0 then
        local here = sim.solid_at(head, "walk")
        if not here or here.floor_blocking then
            return "floor"
        end
    end
    local solid = sim.solid_at(below, "walk")
    if not solid or (depth == 0 and (solid.floor_blocking or solid.blocking)) then
        return "no_void"
    end
    -- Even loose items and recessed fittings occupy the space a bar claims.
    if occupied(body, below, solid) then
        return "occupied"
    end
    return nil
end

local function can_raise(body: Handle, depth: number, cells: { TileAddress }): boolean
    if depth < 1 then
        return false
    end
    local destination = cells[depth]
    local solid = sim.solid_at(destination, "walk")
    return solid ~= nil and not occupied(body, destination, solid)
end

local function automatic(body: Handle): boolean
    return sim.field.get(body, intake.AUTOMATIC) == true
end

local function pumping(state: string): boolean
    return string.sub(state, 1, 8) == "pumping_"
end

-- Only an admitted transition changes the motor switch. Both the actual
-- service cell and the panel follow this same committed pose.
function intake.sync_switch(ev: StructureChangedPayload): ()
    local state = ev.structure.state or ""
    local wanted = pumping(state)
    local was = string.sub(ev.previous or "", 1, 8) == "pumping_"
    if was ~= wanted then
        sim.property.set({ subject = ev.structure, values = { on = wanted } })
    end
end

local function build_panel(body: Handle, state: string?): ({ [string]: any }, TileAddress)
    local cells = assert(body.footprint)
    local head = cells[#cells]
    local depth = #cells - 1
    local down = descent(body, head, depth)
    local up = can_raise(body, depth, cells)
    local read = sim.property.read(body) or {}
    local function value(key: string): any
        local row = read[key]
        return if row then row.value else nil
    end
    local current_state = state or body.state or ""
    local shut = current_state ~= "open"
    local travel = direction(current_state)
    local stalled = travel ~= "idle" and sim.timer.remaining({ scope = body, id = intake.TIMER }) == nil
    return {
        kind = "intake",
        depth = depth,
        depth_m = depth * tile.height_m,
        level = head.z,
        travel = travel,
        automatic = automatic(body),
        can_lower = shut and down == nil,
        can_raise = shut and up,
        reason = if stalled then "stalled"
            elseif not shut then "open"
            elseif depth > 0 and not up then "occupied"
            else down,
        powered = value("powered") == true,
        on = pumping(current_state),
        blocked = value("blocked") == true,
        service = tonumber(value("service")) or 1,
        rate_lps = value("rate_lps") or 0,
        line_kpa = value("line_kpa"),
    }, head
end

function intake.panel(body: Handle): ({ [string]: any }, TileAddress)
    return build_panel(body, nil)
end

local function set_auto(body: Handle, enabled: boolean): ()
    if automatic(body) ~= enabled then
        sim.field.set({ entity = body, key = intake.AUTOMATIC, value = enabled })
    end
end

local function step(body: Handle, depth: number, down: boolean): boolean
    local state = if down then "lowering_" .. (depth + 1) else "raising_" .. depth
    if sim.timer.schedule({
        id = intake.TIMER,
        scope = body,
        delay_seconds = CLIP_SECONDS,
        payload = { stroke = state },
    }) ~= nil then
        return false
    end
    sim.appearance.set_state({ entity = body, state = state })
    return true
end

function intake.on_timer_fire(ev: TimerFirePayload): ()
    local body = ev.scope_entity
    if not body or not body.alive then
        return
    end
    local state = body.state or ""
    local travel = direction(state)
    if travel == "idle" then
        set_auto(body, false)
        return
    end
    local down = travel == "down"
    local cells = assert(body.footprint)
    local depth = #cells - (if down then 1 else 2)
    -- A competing claim can refuse the step between inspection and apply.
    -- Finish the last admitted stroke without retrying a refused extension.
    if automatic(body) and state == ev.payload.stroke then
        local clear = if down then descent(body, cells[#cells], depth) == nil else can_raise(body, depth, cells)
        if clear and step(body, depth, down) then
            return
        end
    end
    set_auto(body, false)
    sim.appearance.set_state({ entity = body, state = rest(depth) })
end

function intake.on_act(ev: InteractionActPayload): boolean | { replaced: boolean }
    local body, action = ev.subject, ev.action
    if ev.channel ~= "intake" or ev.canceled then
        return { replaced = false }
    end
    local current_state = body.state or ""
    if current_state == "open" then
        return true
    end
    if action == "service" then
        local reach = ev.value
        if reach == "1" or reach == "5" or reach == "9" then
            sim.property.set({ subject = body, values = { service = reach } })
        end
        return true
    end
    local data = build_panel(body, current_state)
    if action == "stop" then
        set_auto(body, false)
        -- A reservation can prevent the resting state at the end of a
        -- stroke. Retry only the landing, never a new step or a live clip.
        if data.reason == "stalled" then
            local depth = if data.travel == "up" then data.depth - 1 else data.depth
            sim.appearance.set_state({ entity = body, state = rest(depth) })
        end
    elseif data.travel == "idle" then
        if action == "start" or action == "shutdown" then
            local start = action == "start"
            if start == data.on or (start and (data.depth == 0 or not data.powered)) then
                return true
            end
            local state = if start then "pumping_" .. data.depth else rest(data.depth)
            if sim.appearance.set_state({ entity = body, state = state }) == nil then
                sim.sound.play({ sound = "click", at = ev.at })
            end
        elseif not data.on then
            local down = action == "lower" or action == "bottom"
            local up = action == "raise" or action == "stow"
            if (down and data.can_lower) or (up and data.can_raise) then
                if step(body, data.depth, down) then
                    set_auto(body, action == "bottom" or action == "stow")
                    sim.sound.play({ sound = "switch_click", at = ev.at })
                end
            end
        end
    end
    return true
end

return intake
