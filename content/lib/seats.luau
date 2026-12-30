-- Seats that hold whoever is buckled into them: what the seat draws for its
-- sitter, and buckling them in and out. The hold is the engine's link
-- (`sim.body.fasten`, engine docs/sim/fastened-bodies.md): a buckled body takes
-- no step, rides no belt and cannot be towed off, and whatever moves it anyway
-- (a throw, a blast, staff) ends the hold.
-- tg code/game/objects/structures/beds_chairs/chair.dm:228-284 and
-- code/game/objects/buckling.dm.
local drag_rows = require("@lib/drag_rows")

local seats = {}

seats.EMPTY = "empty"
seats.OCCUPIED = "occupied"
seats.OCCUPIED_FLAG = "occupied"

type SeatLayer = string | { sprite: string, visual_layer: string }
type LateralOffsets = { rx: number, ry: number, lx: number, ly: number }
type LinearState = "solo" | "join_right" | "join_left" | "join_both"

-- Local right/left tile offsets (+x east, +y south) matching SS14 linear IconSmooth.
local LATERAL: { [string]: LateralOffsets } = {
    south = { rx = 1, ry = 0, lx = -1, ly = 0 },
    north = { rx = -1, ry = 0, lx = 1, ly = 0 },
    east = { rx = 0, ry = -1, lx = 0, ly = 1 },
    west = { rx = 0, ry = 1, lx = 0, ly = -1 },
}
for _, entry in LATERAL do
    table.freeze(entry)
end
table.freeze(LATERAL)

-- The restraint hangs up over an empty seat. Down, it closes in front of the
-- sitter with the near armrest, and a seat seen from behind hides its sitter
-- (chair.dm:104, 150, 278-284).
local RAISED: { [string]: { string } } = {
    south = { "shuttle_seat_up_s" },
    north = { "shuttle_seat_up_n" },
    east = { "shuttle_seat_up_e" },
    west = { "shuttle_seat_up_w" },
}
local LOWERED: { [string]: { string } } = {
    south = { "shuttle_seat_front_s" },
    north = { "shuttle_seat_n" },
    east = { "shuttle_seat_behind_e", "shuttle_seat_armrest_e", "shuttle_seat_front_e" },
    west = { "shuttle_seat_behind_w", "shuttle_seat_armrest_w", "shuttle_seat_front_w" },
}

-- Every overlay a seat may wear, for its `appearance.layers`.
function seats.layers(): { SeatLayer }
    local function above(sprite: string): SeatLayer
        return { sprite = sprite, visual_layer = "above_mob" }
    end
    return {
        "shuttle_seat_up_s",
        "shuttle_seat_up_n",
        "shuttle_seat_up_e",
        "shuttle_seat_up_w",
        "shuttle_seat_behind_e",
        "shuttle_seat_behind_w",
        above("shuttle_seat_n"),
        above("shuttle_seat_armrest_e"),
        above("shuttle_seat_armrest_w"),
        above("shuttle_seat_front_s"),
        above("shuttle_seat_front_e"),
        above("shuttle_seat_front_w"),
    }
end

-- `body.fasten.changed` on the seat: its restraint is down while it holds
-- somebody, whoever or whatever ended the hold.
function seats.on_fasten_changed(ev: BodyFastenChangedPayload): ()
    local state = if ev.fastened then seats.OCCUPIED else seats.EMPTY
    sim.appearance.set_state({ entity = ev.subject, state = state })
end

local function tell(recipient: Handle, key: string, args: { [string]: Quantity | boolean | number | string }): ()
    if recipient.alive then
        sim.message.send({ recipient = recipient, message = sim.msg(key, args) })
    end
end

-- Buckle `body`, which stands on `seat`'s tile, in (chair.dm:250-262).
function seats.buckle(actor: Handle, body: Handle, seat: Handle): ()
    if not sim.body.fasten({ body = body, to = seat }) then
        return
    end
    local facts: BodyFacts = { resting = false }
    local facing = seat.facing
    if facing ~= nil then
        facts.facing = facing
    end
    sim.body.set_facts({ entity = body, facts = facts })
    local at = seat.tile
    if at ~= nil then
        sim.sound.play({ sound = "seat_buckle", at = at })
    end
    if actor == body then
        tell(actor, "lunatic/tfs:lib.seats.buckled_self", {})
        return
    end
    tell(actor, "lunatic/tfs:lib.seats.buckled", { body = body.name or "" })
    tell(body, "lunatic/tfs:lib.seats.buckled_target", { who = actor.name or "" })
end

-- Raise the restraint of `seat` and free whoever it holds. Anybody in reach
-- may, the sitter included (chair.dm:264-276).
function seats.unbuckle(actor: Handle, seat: Handle): ()
    local body = seat.fastened_body
    if body == nil then
        -- Drawn down over nobody, as a map or staff may leave it.
        sim.appearance.set_state({ entity = seat, state = seats.EMPTY })
    elseif not sim.body.fasten({ body = body }) then
        return
    end
    local at = seat.tile
    if at ~= nil then
        sim.sound.play({ sound = "seat_unbuckle", at = at })
    end
    if body == nil then
        return
    end
    if actor == body then
        tell(actor, "lunatic/tfs:lib.seats.released_self", {})
        return
    end
    tell(actor, "lunatic/tfs:lib.seats.released", { body = body.name or "" })
    tell(body, "lunatic/tfs:lib.seats.released_target", { who = actor.name or "" })
end

-- Draw `seat` for its state and facing, and turn its sitter with it.
function seats.dress(seat: Handle): ()
    local facing = seat.facing or "south"
    local occupied = seat.state == seats.OCCUPIED
    local drawn = if occupied then LOWERED else RAISED
    sim.appearance.set_layers({ subject = seat, layers = drawn[facing] or drawn.south })
    if not occupied then
        return
    end
    local body = seat.fastened_body
    if body ~= nil and body.facing ~= facing then
        sim.body.set_facts({ entity = body, facts = { facing = facing } })
    end
end

-- Actions for a seat without restraint artwork: occupied status rides `hint_flags`.
function seats.plain_actions(): { { [string]: any } }
    local occupied = { fact = "target.flag", value = seats.OCCUPIED_FLAG }
    local buckle = drag_rows.body("buckle", "lunatic/tfs:ui.affordance.buckle_in")
    buckle.target = { ["not"] = occupied }
    return {
        {
            id = "unbuckle",
            gesture = "primary",
            route = "receiver",
            label = "lunatic/tfs:ui.affordance.unbuckle",
            held = { fact = "held.present", value = "false" },
            target = occupied,
        },
        buckle,
    }
end

-- Bind buckle/unbuckle and occupied hint-flag tracking on a plain seat.
function seats.attach_plain(behavior: Definition): ()
    behavior:handle("body.fasten.changed", { kind = "react", route = "lifecycle" }, function(ev: BodyFastenChangedPayload): ()
        sim.hints.set_flag({ entity = ev.subject, flag = seats.OCCUPIED_FLAG, on = ev.fastened })
    end)
    behavior:handle("structure.changed", { kind = "react" }, function(ev: StructureChangedPayload): ()
        local seat = ev.structure
        local body = seat.fastened_body
        local facing = seat.facing
        if body ~= nil and facing ~= nil and body.facing ~= facing then
            sim.body.set_facts({ entity = body, facts = { facing = facing } })
        end
    end)
    behavior:handle("interaction.use", { kind = "replace", route = "interact" }, function(ev)
        local seat = ev.subject
        if ev.implement ~= nil or seat.fastened_body == nil then
            return { replaced = false }
        end
        seats.unbuckle(ev.actor, seat)
        return true
    end)
end

local function linear_state(has_right: boolean, has_left: boolean): LinearState
    if has_right and has_left then
        return "join_both"
    elseif has_right then
        return "join_right"
    elseif has_left then
        return "join_left"
    end
    return "solo"
end

local function linear_neighbors(at: TileAddress, proto_id: string): { Handle }
    return sim.query.things({
        center = at,
        shape = { circle = { radius = 1 } },
        filter = { prototype = proto_id, placement = "placed" },
    }).rows
end

local function sync_linear_one(seat: Handle, proto_id: string): ()
    if not seat.alive then
        return
    end
    local at = seat.tile
    local facing = seat.facing or "south"
    local offsets = LATERAL[facing]
    if at == nil or offsets == nil then
        return
    end
    local has_right = false
    local has_left = false
    for _, other in linear_neighbors(at, proto_id) do
        if other ~= seat and other.alive and (other.facing or "south") == facing then
            local ot = other.tile
            if ot ~= nil and ot.z == at.z and ot.instance == at.instance then
                if ot.x == at.x + offsets.rx and ot.y == at.y + offsets.ry then
                    has_right = true
                elseif ot.x == at.x + offsets.lx and ot.y == at.y + offsets.ly then
                    has_left = true
                end
            end
        end
    end
    local wanted = linear_state(has_right, has_left)
    if seat.state ~= wanted then
        sim.appearance.set_state({ entity = seat, state = wanted })
    end
end

local function refresh_linear_around(at: TileAddress?, proto_id: string): ()
    if at == nil then
        return
    end
    for _, nearby in linear_neighbors(at, proto_id) do
        sync_linear_one(nearby, proto_id)
    end
end

-- Keep a linear bench row joined to same-facing neighbors on init, turn, and despawn.
function seats.attach_linear_join(behavior: Definition, proto_id: string): ()
    behavior:handle("entity.initialize.done", { kind = "react" }, function(ev: EntityInitializeDonePayload): ()
        refresh_linear_around(ev.entity.tile, proto_id)
    end)
    behavior:handle("structure.changed", { kind = "react" }, function(ev: StructureChangedPayload): ()
        refresh_linear_around(ev.structure.tile, proto_id)
    end)
    behavior:handle("entity.despawn.done", { kind = "react" }, function(ev: EntityDespawnDonePayload): ()
        refresh_linear_around(ev.at, proto_id)
    end)
end

return seats
