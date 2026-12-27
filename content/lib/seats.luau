-- Seats that hold whoever is buckled into them: what the seat draws for its
-- sitter, and buckling them in and out. The hold is the engine's link
-- (`sim.body.fasten`, engine docs/sim/fastened-bodies.md): a buckled body takes
-- no step, rides no belt and cannot be towed off, and whatever moves it anyway
-- (a throw, a blast, staff) ends the hold.
-- tg code/game/objects/structures/beds_chairs/chair.dm:228-284 and
-- code/game/objects/buckling.dm.
local seats = {}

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

return seats
