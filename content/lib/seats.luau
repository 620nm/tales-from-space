-- Seats that hold whoever is buckled into them: who sits where, what the seat
-- draws for it, and what the hold refuses. A buckled body takes no step and
-- cannot be towed off; whatever moves it anyway (a throw, a blast, staff) ends
-- the hold, because a hold counts only while both share a tile.
-- tg code/game/objects/structures/beds_chairs/chair.dm:228-284 and
-- code/game/objects/buckling.dm.
local seats = {}

-- On the body: the seat it is buckled into. The one record of the hold.
seats.FIELD = "lunatic/tfs:buckled_into"
seats.EMPTY = "empty"
seats.OCCUPIED = "occupied"

type SeatLayer = string | { sprite: string, visual_layer: string }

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

local function same_tile(left: TileAddress?, right: TileAddress?): boolean
    return left ~= nil
        and right ~= nil
        and left.instance == right.instance
        and left.x == right.x
        and left.y == right.y
        and left.z == right.z
end

-- The seat `body`'s record names, while it stands.
local function recorded(body: Handle): Handle?
    local ref = sim.field.get(body, seats.FIELD) :: EntityRef?
    if ref == nil then
        return nil
    end
    return sim.resolve(ref)
end

-- The seat holding `body` where it is now, or nil for a free body.
function seats.holding(body: Handle): Handle?
    local seat = recorded(body)
    if seat == nil or not seat.alive or not same_tile(seat.tile, body.tile) then
        return nil
    end
    return seat
end

-- Who is buckled into `seat`, or nil. At most the bodies of one tile are read.
function seats.occupant(seat: Handle): Handle?
    local at = seat.tile
    if at == nil then
        return nil
    end
    for _, body in sim.query.range(at, 0, { kind = "body" }) do
        if seats.holding(body) == seat then
            return body
        end
    end
    return nil
end

local function tell(recipient: Handle, key: string, args: { [string]: Quantity | boolean | number | string }): ()
    if recipient.alive then
        sim.message.send({ recipient = recipient, message = sim.msg(key, args) })
    end
end

-- Buckle `body`, which stands on `seat`'s tile, in (chair.dm:250-262).
function seats.buckle(actor: Handle, body: Handle, seat: Handle): ()
    sim.field.set({ entity = body, key = seats.FIELD, value = seat })
    local facts: BodyFacts = { resting = false }
    local facing = seat.facing
    if facing ~= nil then
        facts.facing = facing
    end
    sim.body.set_facts({ entity = body, facts = facts })
    if body.pulled_by ~= nil then
        sim.pull.release({ target = body })
    end
    sim.appearance.set_state({ entity = seat, state = seats.OCCUPIED })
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
    local body = seats.occupant(seat)
    sim.appearance.set_state({ entity = seat, state = seats.EMPTY })
    local at = seat.tile
    if at ~= nil then
        sim.sound.play({ sound = "seat_unbuckle", at = at })
    end
    if body == nil then
        return
    end
    sim.field.clear({ entity = body, key = seats.FIELD })
    if actor == body then
        tell(actor, "lunatic/tfs:lib.seats.released_self", {})
        return
    end
    tell(actor, "lunatic/tfs:lib.seats.released", { body = body.name or "" })
    tell(body, "lunatic/tfs:lib.seats.released_target", { who = actor.name or "" })
end

-- `move.cross` veto of a body plan: a buckled body does not walk. The pack's
-- `entity.pull` veto (bodies/human.luau) keeps it from being towed.
function seats.on_cross_veto(ev: MoveCrossPayload): { canceled: boolean }
    return { canceled = seats.holding(ev.mover) ~= nil }
end

-- End the hold on a body something carried off its seat. A body plan asks this
-- on each life pass.
function seats.tidy(body: Handle): ()
    if not sim.field.has(body, seats.FIELD) or seats.holding(body) ~= nil then
        return
    end
    local seat = recorded(body)
    sim.field.clear({ entity = body, key = seats.FIELD })
    if seat ~= nil and seat.alive and seats.occupant(seat) == nil then
        sim.appearance.set_state({ entity = seat, state = seats.EMPTY })
    end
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
    local body = seats.occupant(seat)
    if body ~= nil and body.facing ~= facing then
        sim.body.set_facts({ entity = body, facts = { facing = facing } })
    end
end

return seats
