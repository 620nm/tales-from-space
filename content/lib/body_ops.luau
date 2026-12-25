-- Shared body operations callable from staff actions and world events.
--
-- A player verb passes `opts.operator` so `tfs_staff.gib` is checked through
-- `sim.access.account`; a `staff.action` handler has already passed the
-- dispatcher's grant check (`content/access/tfs_staff.luau`).
local bloodshed = require("@lib/bloodshed")
local death_view = require("@lib/rounds/death_view")

local body_ops = {}

export type GibOptions = {
    -- Written on every transfer the gib makes.
    cause: string,
    -- A player to check for `tfs_staff.gib`; nil when the world did it.
    operator: Player?,
    -- Where everything lands; the body's own site when nil.
    site: TileAddress?,
    -- Spill the body's blood on the site. A body without blood spills none.
    -- Never from a `staff.action` handler: the mark arms a timer, which
    -- faults that frame.
    blood: boolean?,
    -- A sound id played at the site; silent when nil.
    sound: string?,
    -- Leave only the body's own parts, organs and gear. Set it in an event no
    -- body caused: there the engine refuses to mint an item
    -- (its docs/luau-api/gaps.md).
    parts_only: boolean?,
    -- The message that tells the person inside what killed them.
    epitaph: string?,
}

export type GibOutcome = {
    ok: boolean,
    refused: string?,
}

-- What a gib mints beyond the organs and parts seated in the body, which
-- leave via `sim.entity.transfer`. A plan with no row leaves the default.
local DEFAULT_REMAINS = { "remains" }
local REMAINS_BY_PLAN: { [string]: { string } } = {
    android = { "machine_remains" },
    -- The mob of that plan answers by its own id.
    android_shell = { "machine_remains" },
    -- An observer has no flesh to leave.
    observer = {},
    room_observer = {},
}

-- NOT PORTED: 50 u, half a liter at 1 u = 0.025 mol, enough to read as a pool
-- without flooding the tiles around it (a human holds 560 u).
local SPILL_MOLES = 50 * 0.025

function body_ops.can_gib(operator: Player): boolean
    return sim.access.account(operator, "tfs_staff"):has("gib")
end

-- Strip held and worn gear, sever every seated organ then part onto the body's
-- site, mint the plan's remains, unseat any Mind, and remove the body in one
-- effect batch.
function body_ops.gib(body: Handle, opts: GibOptions): GibOutcome
    if opts.operator ~= nil and not body_ops.can_gib(opts.operator) then
        return { ok = false, refused = "lunatic/tfs:staff.not_authorized" }
    end
    if not body.alive then
        return { ok = false, refused = "lunatic/tfs:staff.not_a_body" }
    end
    local snap = sim.body.read(body)
    if snap == nil then
        return { ok = false, refused = "lunatic/tfs:staff.not_a_body" }
    end
    local site = opts.site or body.site
    if site == nil then
        return { ok = false, refused = "lunatic/tfs:staff.no_site" }
    end
    local cause = opts.cause

    -- Drop direct held and worn items first; nested storage rides with its carrier.
    local rows = sim.inventory(body, { nested = false })
    for i = 1, #rows do
        local row = rows[i]
        if row.location.kind == "hand" or row.location.kind == "worn" then
            sim.entity.transfer({ entity = row.item, to = site, reason = cause })
        end
    end

    -- Sever organs before parts: a part refuses to leave while a socket it
    -- hosts still holds an organ (`attachment.rs::check_attachment_leave`).
    local sockets = sim.sockets(body)
    if sockets ~= nil then
        local socket_ids: { string } = {}
        for id in sockets do
            socket_ids[#socket_ids + 1] = id
        end
        table.sort(socket_ids)
        for _, id in socket_ids do
            local seated = sockets[id].seated
            if seated ~= false then
                sim.entity.transfer({ entity = seated, to = site, reason = cause })
            end
        end
    end

    local parts = sim.parts(body)
    if parts ~= nil then
        local zones: { string } = {}
        for zone in parts do
            zones[#zones + 1] = zone
        end
        table.sort(zones)
        for _, zone in zones do
            for _, item in sim.seat.contents(body, zone) do
                sim.entity.transfer({ entity = item, to = site, reason = cause })
            end
        end
    end

    if not opts.parts_only then
        for _, proto in REMAINS_BY_PLAN[snap.plan] or DEFAULT_REMAINS do
            sim.entity.spawn({ definition = proto, at = site })
        end
    end

    local blood_left = snap.fluid
    if opts.blood and blood_left ~= nil and blood_left > 0 then
        bloodshed.spill(body, site, if blood_left < SPILL_MOLES then blood_left else SPILL_MOLES)
    end
    if opts.sound ~= nil then
        sim.sound.play({ sound = opts.sound, at = site })
    end

    local mind = body.mind
    if mind ~= nil then
        death_view.leave(mind, site, opts.epitaph)
        sim.control.unseat({ body = body })
    end
    sim.entity.despawn({ entity = body, contents = "release" })
    return { ok = true }
end

return body_ops
