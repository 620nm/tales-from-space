-- Shared body operations callable from staff actions and gameplay verbs.
--
-- A player verb passes `opts.operator` so `tfs_staff.gib` is checked through
-- `sim.access.account`; a `staff.action` handler has already passed the
-- dispatcher's grant check (`content/access/tfs_staff.luau`).
local body_ops = {}

export type GibOptions = {
    operator: Player?,
    reason: string?,
}

export type GibOutcome = {
    ok: boolean,
    refused: string?,
}

-- Extra items minted onto the body's site beyond its own seated organs and
-- parts (the 7 limbs and 9 organs already live in body seats and leave via
-- `sim.entity.transfer`).
body_ops.EXTRA_REMAINS_BY_PLAN = {
    human = { "staff_remains" },
} :: { [string]: { string } }

function body_ops.can_gib(operator: Player): boolean
    return sim.access.account(operator, "tfs_staff"):has("gib")
end

-- Strip held and worn gear, sever every seated organ then part onto the body's
-- world site, mint plan-specific extra remains, unseat any Mind, and remove
-- the body in one effect batch.
function body_ops.gib(body: Handle, opts: GibOptions?): GibOutcome
    if opts ~= nil and opts.operator ~= nil and not body_ops.can_gib(opts.operator) then
        return { ok = false, refused = "lunatic/tfs:staff.not_authorized" }
    end
    if not body.alive then
        return { ok = false, refused = "lunatic/tfs:staff.not_a_body" }
    end
    local snap = sim.body.read(body)
    if snap == nil then
        return { ok = false, refused = "lunatic/tfs:staff.not_a_body" }
    end
    local site = body.site
    if site == nil then
        return { ok = false, refused = "lunatic/tfs:staff.no_site" }
    end
    local drop_reason = if opts ~= nil and opts.reason ~= nil then opts.reason else "gib"

    -- Drop direct held and worn items first; nested storage rides with its carrier.
    for _, row in ipairs(sim.inventory(body, { nested = false })) do
        if row.location.kind == "hand" or row.location.kind == "worn" then
            sim.entity.transfer({ entity = row.item, to = site, reason = drop_reason })
        end
    end

    -- Sever organs before parts: a part refuses to leave while a socket it
    -- hosts still holds an organ (`attachment.rs::check_attachment_leave`).
    local sockets = sim.sockets(body)
    if sockets ~= nil then
        local socket_ids: { string } = {}
        for id in pairs(sockets) do
            table.insert(socket_ids, id)
        end
        table.sort(socket_ids)
        for _, id in ipairs(socket_ids) do
            local seated = sockets[id].seated
            if seated ~= false then
                sim.entity.transfer({ entity = seated, to = site, reason = drop_reason })
            end
        end
    end

    local parts = sim.parts(body)
    if parts ~= nil then
        local zones: { string } = {}
        for zone in pairs(parts) do
            table.insert(zones, zone)
        end
        table.sort(zones)
        for _, zone in ipairs(zones) do
            for _, item in ipairs(sim.seat.contents(body, zone)) do
                sim.entity.transfer({ entity = item, to = site, reason = drop_reason })
            end
        end
    end

    local extra = body_ops.EXTRA_REMAINS_BY_PLAN[snap.plan]
    if extra ~= nil then
        for _, proto in ipairs(extra) do
            sim.entity.spawn({ definition = proto, at = site })
        end
    end

    if body.mind ~= nil then
        sim.control.unseat({ body = body })
    end
    sim.entity.despawn({ entity = body, contents = "release" })
    return { ok = true }
end

return body_ops
