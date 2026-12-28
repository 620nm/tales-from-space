-- Cross-body equipment strip and dress panel (`sim.body.worn_view` +
-- world-bound `DocumentBinding::Script` on channel `"strip"`).
--
-- tg: `/datum/element/strippable` (`code/datums/elements/strippable.dm:36-63`,
-- `:242`, `:355-390`) and base item defaults (`code/game/objects/items.dm:164-166`).
local strip = {}

-- Default cross-body strip and equip delays in seconds (tg `strip_delay` and
-- `equip_delay_other`, `code/game/objects/items.dm:164-166`).
local DEFAULT_STRIP_SECS = 4.0
local DEFAULT_EQUIP_OTHER_SECS = 4.0

-- Per-prototype cross-body strip delays in seconds (`_spacesuits.dm:22,106`).
local STRIP_SECS: { [string]: number } = {
    eva_suit = 8.0,
    hea_suit = 8.0,
    hea_helmet = 5.0,
}

-- Per-prototype cross-body equip delays in seconds (defaults to 4.0s).
local EQUIP_OTHER_SECS: { [string]: number } = {}

-- Equipment slot labels in `content/part_tree.luau` declaration order.
local SLOT_LABELS: { [string]: string } = {
    id = "ID",
    uniform = "Uniform",
    suit = "Suit",
    eyewear = "Eyes",
    belt = "Belt",
    back = "Back",
    mask = "Mask",
    headwear = "Head",
}

-- Wearable item prototype -> equipment slot id (matches `slot = ...` in `content/items/`).
local WEARABLE_SLOTS: { [string]: string } = {
    id_assistant = "id",
    id_captain = "id",
    id_engineering = "id",
    id_medical = "id",
    id_research_director = "id",
    id_scientist = "id",
    id_security = "id",
    uniform_gray = "uniform",
    uniform_eng = "uniform",
    uniform_med = "uniform",
    uniform_sec = "uniform",
    uniform_cap = "uniform",
    uniform_chemist = "uniform",
    uniform_research_director = "uniform",
    uniform_scientist = "uniform",
    eva_suit = "suit",
    hea_suit = "suit",
    labcoat_research_director = "suit",
    labcoat_scientist = "suit",
    hea_helmet = "headwear",
    health_hud = "eyewear",
    toolbelt = "belt",
    chemistry_bag = "belt",
    surgical_kit = "belt",
    backpack = "back",
    chemistry_backpack = "back",
    oxygen_tank = "back",
    breath_mask = "mask",
}

local HAND_SEATS = { "left_grasper", "right_grasper" }
local CHANNEL = "strip"
local ACTIONS: { [string]: number } = {
    strip = 32,
    dress = 32,
}

type ViewerEntry = {
    viewer: Handle,
    wearer: Handle,
}

type ActiveAttempt = {
    serial: number,
    wearer: Handle,
    slot: string,
    item_name: string,
    dress: boolean,
    expires_tick: number,
}

type PendingTransfer = {
    request: RequestId,
    actor: Handle,
    wearer: Handle,
    slot: string,
    item: Handle,
    item_name: string,
    dress: boolean,
}

local next_serial = 0
-- Tracked viewers per wearer key (`wearer_key -> { viewer_key -> ViewerEntry }`).
local open_viewers: { [string]: { [string]: ViewerEntry } } = {}
local active_attempts: { [string]: ActiveAttempt } = {}
local pending_transfers: { PendingTransfer } = {}

local function actor_ready(actor: Handle): boolean
    if actor.alive ~= true then
        return false
    end
    local body = sim.body.read(actor)
    if body == nil or body.plan == "observer" or body.plan == "room_observer" then
        return false
    end
    if not body.controllable or not body.animate then
        return false
    end
    for _, id in body.thresholds do
        if id == "dead" or id == "undone" or id == "crit" or id == "unconscious" then
            return false
        end
    end
    return true
end

local function is_colliding_body(entity: Handle): boolean
    if entity.alive ~= true then
        return false
    end
    local body = sim.body.read(entity)
    if body == nil then
        return false
    end
    return body.plan ~= "observer" and body.plan ~= "room_observer"
end

-- Actor's own active-hand item (never called on `wearer`).
local function active_hand_item(actor: Handle): Handle?
    if actor.alive ~= true then
        return nil
    end
    local listing: any = sim.inventory(actor, { nested = false })
    if listing == nil then
        return nil
    end
    local seat = HAND_SEATS[(tonumber(listing.active_hand) or 0) + 1]
    if seat == nil then
        return nil
    end
    return sim.seat.contents(actor, seat)[1]
end

local function find_worn_row(rows: { WornSlotView }, slot: string): WornSlotView?
    for _, row in rows do
        if row.slot == slot then
            return row
        end
    end
    return nil
end

local function live_attempt(actor: Handle): ActiveAttempt?
    local key = tostring(actor)
    local entry = active_attempts[key]
    if entry == nil then
        return nil
    end
    if entry.expires_tick <= sim.tick() then
        active_attempts[key] = nil
        return nil
    end
    return entry
end

local function build_view(
    wearer: Handle,
    viewer: Handle,
    held: Handle? | false
): (JsonObjectInput?, Handle? | false)
    local rows = sim.body.worn_view(wearer, viewer)
    if rows == nil then
        return nil, held
    end
    local attempt = live_attempt(viewer)
    local busy = attempt ~= nil
    -- Nil means unread. False means the viewer already showed an empty hand.
    local resolved_held: Handle? = if held == nil then active_hand_item(viewer)
        elseif held == false then nil
        else held
    local held_proto = if resolved_held ~= nil then resolved_held.prototype else nil
    local held_slot = if type(held_proto) == "string" then WEARABLE_SLOTS[held_proto] else nil
    local slots: { { [string]: any } } = {}
    for _, row in rows do
        local label = SLOT_LABELS[row.slot] or row.slot
        local entry: { [string]: any }
        if row.covered then
            -- Concealed slots omit item and occupancy completely.
            entry = {
                slot = row.slot,
                label = label,
                state = "covered",
            }
        elseif attempt ~= nil and attempt.wearer == wearer and attempt.slot == row.slot then
            entry = {
                slot = row.slot,
                label = label,
                state = if attempt.dress then "dressing" else "removing",
                item = attempt.item_name,
            }
        elseif row.item ~= nil then
            entry = {
                slot = row.slot,
                label = label,
                state = "worn",
                item = row.item.name or "",
                enabled = not busy,
            }
        elseif resolved_held ~= nil and held_slot == row.slot then
            entry = {
                slot = row.slot,
                label = label,
                state = "dress",
                item = resolved_held.name or "",
                enabled = not busy,
            }
        else
            entry = {
                slot = row.slot,
                label = label,
                state = "empty",
            }
        end
        slots[#slots + 1] = entry
    end
    return {
        kind = "strip",
        wearer = wearer.name or "",
        busy = busy,
        slots = slots,
    }, resolved_held or false
end

local function drop_viewer(wearer_key: string, viewer_key: string): ()
    local bucket = open_viewers[wearer_key]
    if bucket == nil then
        return
    end
    bucket[viewer_key] = nil
    if next(bucket) == nil then
        open_viewers[wearer_key] = nil
    end
end

-- Per-viewer refresh using `sim.body.worn_view(wearer, viewer)` — never
-- `ui.update_all`, because viewers may have distinct lenses and held items.
local function refresh_viewer(
    viewer: Handle,
    wearer: Handle,
    held: Handle? | false
): Handle? | false
    local wearer_key = tostring(wearer)
    local viewer_key = tostring(viewer)
    if
        viewer.alive ~= true
        or wearer.alive ~= true
        or not sim.entity.in_reach(viewer, wearer, viewer)
    then
        drop_viewer(wearer_key, viewer_key)
        return held
    end
    -- A resolved hand also proves readiness earlier in this synchronous refresh.
    if held == nil and not actor_ready(viewer) then
        return held
    end
    local view: JsonObjectInput?
    view, held = build_view(wearer, viewer, held)
    if view == nil then
        drop_viewer(wearer_key, viewer_key)
        return held
    end
    local refused = ui.update({
        viewer = viewer,
        owner = wearer,
        channel = CHANNEL,
        view = view,
        actions = ACTIONS,
    })
    if refused ~= nil then
        drop_viewer(wearer_key, viewer_key)
    end
    return held
end

local function refresh_wearer_viewers(wearer: Handle): ()
    local bucket = open_viewers[tostring(wearer)]
    if bucket == nil then
        return
    end
    local snapshot: { ViewerEntry } = {}
    for _, entry in bucket do
        snapshot[#snapshot + 1] = entry
    end
    for _, entry in snapshot do
        refresh_viewer(entry.viewer, entry.wearer)
    end
end

local function refresh_for_viewer(viewer: Handle): ()
    local viewer_key = tostring(viewer)
    -- A refresh may remove entries. Only multiple matches need a snapshot.
    local first: ViewerEntry? = nil
    local rest: { ViewerEntry }? = nil
    for _, bucket in open_viewers do
        local entry = bucket[viewer_key]
        if entry ~= nil then
            if first == nil then
                first = entry
            elseif rest == nil then
                rest = { entry }
            else
                rest[#rest + 1] = entry
            end
        end
    end
    if first == nil then
        return
    end
    local held = refresh_viewer(first.viewer, first.wearer)
    if rest ~= nil then
        for _, entry in rest do
            held = refresh_viewer(entry.viewer, entry.wearer, held)
        end
    end
end

function strip.reset(): ()
    next_serial = 0
    table.clear(open_viewers)
    table.clear(active_attempts)
    table.clear(pending_transfers)
end

function strip.open(viewer: Handle, wearer: Handle): boolean
    if viewer == wearer or not actor_ready(viewer) or not is_colliding_body(wearer) then
        return false
    end
    if not sim.entity.in_reach(viewer, wearer, viewer) then
        return false
    end
    local view = build_view(wearer, viewer)
    if view == nil then
        return false
    end
    local refused = ui.open({
        viewer = viewer,
        owner = wearer,
        channel = CHANNEL,
        presentation_key = "strip",
        view = view,
        actions = ACTIONS,
    })
    if refused ~= nil then
        return false
    end
    local wearer_key = tostring(wearer)
    local bucket = open_viewers[wearer_key]
    if bucket == nil then
        bucket = {}
        open_viewers[wearer_key] = bucket
    end
    bucket[tostring(viewer)] = { viewer = viewer, wearer = wearer }
    return true
end

function strip.on_act(ev: InteractionActPayload): { replaced: boolean }
    if ev.channel ~= CHANNEL then
        return { replaced = false }
    end
    local actor = ev.actor
    local wearer = ev.subject
    local slot = ev.value
    if
        actor == wearer
        or type(slot) ~= "string"
        or SLOT_LABELS[slot] == nil
        or (ev.action ~= "strip" and ev.action ~= "dress")
        or not actor_ready(actor)
        or not is_colliding_body(wearer)
        or live_attempt(actor) ~= nil
        or not sim.entity.in_reach(actor, wearer, actor)
    then
        return { replaced = true }
    end

    local rows = sim.body.worn_view(wearer, actor)
    if rows == nil then
        return { replaced = true }
    end
    local current = find_worn_row(rows, slot)
    if current == nil or current.covered then
        return { replaced = true }
    end

    local actor_key = tostring(actor)
    local slot_word = string.lower(SLOT_LABELS[slot])
    local wearer_name = wearer.name or "someone"
    local actor_name = actor.name or "someone"

    if ev.action == "strip" then
        local expected = current.item
        if expected == nil then
            return { replaced = true }
        end
        local item_name = expected.name or "item"
        local expected_proto = expected.prototype
        local secs = if type(expected_proto) == "string"
            then STRIP_SECS[expected_proto] or DEFAULT_STRIP_SECS
            else DEFAULT_STRIP_SECS
        next_serial += 1
        local serial = next_serial
        active_attempts[actor_key] = {
            serial = serial,
            wearer = wearer,
            slot = slot,
            item_name = item_name,
            dress = false,
            expires_tick = sim.tick() + sim.ticks(secs) + sim.tick_hz(),
        }
        local spawned = pcall(function()
            sim.spawn_task(actor, function()
                local outcome = sim.do_after(actor, secs, { subject = wearer })
                local active = active_attempts[actor_key]
                if active ~= nil and active.serial == serial then
                    active_attempts[actor_key] = nil
                end
                if outcome ~= "ok" then
                    refresh_viewer(actor, wearer)
                    return
                end
                if
                    not actor_ready(actor)
                    or not is_colliding_body(wearer)
                    or not sim.entity.in_reach(actor, wearer, actor)
                then
                    refresh_viewer(actor, wearer)
                    return
                end
                local fresh = sim.body.worn_view(wearer, actor)
                if fresh == nil then
                    refresh_viewer(actor, wearer)
                    return
                end
                local now = find_worn_row(fresh, slot)
                if now == nil or now.covered or now.item ~= expected then
                    refresh_viewer(actor, wearer)
                    return
                end
                local drop_tile = wearer.tile
                if drop_tile == nil then
                    refresh_viewer(actor, wearer)
                    return
                end
                local request: RequestId? = nil
                local issued = pcall(function()
                    request = sim.entity.transfer({
                        entity = expected,
                        to = drop_tile,
                        reason = "strip",
                    })
                end)
                if not issued or request == nil then
                    refresh_viewer(actor, wearer)
                    return
                end
                pending_transfers[#pending_transfers + 1] = {
                    request = request,
                    actor = actor,
                    wearer = wearer,
                    slot = slot,
                    item = expected,
                    item_name = item_name,
                    dress = false,
                }
            end)
        end)
        if not spawned then
            local active = active_attempts[actor_key]
            if active ~= nil and active.serial == serial then
                active_attempts[actor_key] = nil
            end
            return { replaced = true }
        end
        refresh_viewer(actor, wearer)
        sim.message.send({
            recipient = actor,
            message = sim.msg("lunatic/tfs:lib.strip.start", {
                who = wearer_name,
                slot = slot_word,
            }),
        })
        sim.message.send({
            recipient = wearer,
            message = sim.msg("lunatic/tfs:lib.strip.start_target", {
                who = actor_name,
                item = item_name,
            }),
        })
        return { replaced = true }
    end

    -- dress
    if current.item ~= nil then
        return { replaced = true }
    end
    local held = active_hand_item(actor)
    local held_proto = if held ~= nil then held.prototype else nil
    if held == nil or type(held_proto) ~= "string" or WEARABLE_SLOTS[held_proto] ~= slot then
        return { replaced = true }
    end
    local item_name = held.name or "item"
    local secs = EQUIP_OTHER_SECS[held_proto] or DEFAULT_EQUIP_OTHER_SECS
    next_serial += 1
    local serial = next_serial
    active_attempts[actor_key] = {
        serial = serial,
        wearer = wearer,
        slot = slot,
        item_name = item_name,
        dress = true,
        expires_tick = sim.tick() + sim.ticks(secs) + sim.tick_hz(),
    }
    local spawned = pcall(function()
        sim.spawn_task(actor, function()
            local outcome = sim.do_after(actor, secs, { subject = wearer })
            local active = active_attempts[actor_key]
            if active ~= nil and active.serial == serial then
                active_attempts[actor_key] = nil
            end
            if outcome ~= "ok" then
                refresh_viewer(actor, wearer)
                return
            end
            if
                not actor_ready(actor)
                or not is_colliding_body(wearer)
                or not sim.entity.in_reach(actor, wearer, actor)
            then
                refresh_viewer(actor, wearer)
                return
            end
            local fresh = sim.body.worn_view(wearer, actor)
            if fresh == nil then
                refresh_viewer(actor, wearer)
                return
            end
            local now = find_worn_row(fresh, slot)
            if now == nil or now.covered or now.item ~= nil then
                refresh_viewer(actor, wearer)
                return
            end
            if active_hand_item(actor) ~= held then
                refresh_viewer(actor, wearer)
                return
            end
            local request: RequestId? = nil
            local issued = pcall(function()
                request = sim.entity.transfer({
                    entity = held,
                    to = { holder = wearer, seat = slot },
                    reason = "dress",
                })
            end)
            if not issued or request == nil then
                refresh_viewer(actor, wearer)
                return
            end
            pending_transfers[#pending_transfers + 1] = {
                request = request,
                actor = actor,
                wearer = wearer,
                slot = slot,
                item = held,
                item_name = item_name,
                dress = true,
            }
        end)
    end)
    if not spawned then
        local active = active_attempts[actor_key]
        if active ~= nil and active.serial == serial then
            active_attempts[actor_key] = nil
        end
        return { replaced = true }
    end
    refresh_viewer(actor, wearer)
    sim.message.send({
        recipient = actor,
        message = sim.msg("lunatic/tfs:lib.strip.dress_start", {
            item = item_name,
            who = wearer_name,
        }),
    })
    sim.message.send({
        recipient = wearer,
        message = sim.msg("lunatic/tfs:lib.strip.dress_start_target", {
            who = actor_name,
            item = item_name,
            slot = slot_word,
        }),
    })
    return { replaced = true }
end

function strip.on_transfer_done(ev: EntityTransferDonePayload): ()
    local matched: PendingTransfer? = nil
    for index = #pending_transfers, 1, -1 do
        local entry = pending_transfers[index]
        if entry.request == ev.request then
            matched = entry
            table.remove(pending_transfers, index)
            break
        end
    end
    if matched == nil then
        return
    end
    refresh_wearer_viewers(matched.wearer)
    if ev.result ~= "done" then
        return
    end
    local actor = matched.actor
    local wearer = matched.wearer
    local slot_word = string.lower(SLOT_LABELS[matched.slot] or matched.slot)
    local actor_name = if actor.alive == true then actor.name or "someone" else "someone"
    local wearer_name = if wearer.alive == true then wearer.name or "someone" else "someone"
    if matched.dress then
        if ev.holder ~= wearer or ev.seat ~= matched.slot then
            return
        end
        sim.ledger.record({
            kind = "lunatic/tfs:dressed",
            fields = {
                actor = actor,
                target = wearer,
                slot = matched.slot,
                item = matched.item,
            },
        })
        if actor.alive == true then
            sim.message.send({
                recipient = actor,
                message = sim.msg("lunatic/tfs:lib.strip.dress_done", {
                    item = matched.item_name,
                    who = wearer_name,
                }),
            })
        end
        if wearer.alive == true then
            sim.message.send({
                recipient = wearer,
                message = sim.msg("lunatic/tfs:lib.strip.dress_done_target", {
                    who = actor_name,
                    item = matched.item_name,
                    slot = slot_word,
                }),
            })
        end
    else
        if ev.from_holder ~= wearer or ev.from_seat ~= matched.slot then
            return
        end
        sim.ledger.record({
            kind = "lunatic/tfs:stripped",
            fields = {
                actor = actor,
                target = wearer,
                slot = matched.slot,
                item = matched.item,
            },
        })
        if actor.alive == true then
            sim.message.send({
                recipient = actor,
                message = sim.msg("lunatic/tfs:lib.strip.done", {
                    who = wearer_name,
                    item = matched.item_name,
                }),
            })
        end
        if wearer.alive == true then
            sim.message.send({
                recipient = wearer,
                message = sim.msg("lunatic/tfs:lib.strip.done_target", {
                    who = actor_name,
                    item = matched.item_name,
                }),
            })
        end
    end
end

function strip.on_location_changed(ev: EntityLocationChangedPayload): ()
    if next(open_viewers) == nil then
        return
    end
    local from_holder = ev.from_holder
    if from_holder ~= nil then
        refresh_wearer_viewers(from_holder)
        refresh_for_viewer(from_holder)
    end
    local new_holder = sim.custody.holder(ev.entity)
    if new_holder ~= nil and new_holder ~= from_holder then
        refresh_wearer_viewers(new_holder)
        refresh_for_viewer(new_holder)
    end
end

return strip
