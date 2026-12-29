-- Station AI Mind unlock tree (`lunatic/tfs:research.ai`), hidden authority-only
-- verification tree (`lunatic/tfs:research.ai_hidden`), AI research currency
-- (`lunatic/tfs:research.pts.ai`), server rack presence/deposit callbacks, and
-- addressed `research.rack` bay share tampering helpers.
-- Ruling A3: structural scaffolding only; zero runtime AI gameplay perks.
local hosts = require("@lib/station_ai/hosts")
local palette = require("@lib/colors/palette")
local server_rack = require("@lib/research/server_rack")
local server_state = require("@lib/research/server_state")
local telemetry = require("@lib/station_ai/telemetry")
local tuning = require("@lib/research/tuning")

local ai_tree = {}

type ChangeCallback = () -> ()

ai_tree.TREE_ID = tuning.AI_TREE_ID
ai_tree.HIDDEN_TREE_ID = tuning.AI_HIDDEN_TREE_ID
ai_tree.CURRENCY_ID = tuning.AI_CURRENCY_ID
ai_tree.CURRENCY_LABEL_KEY = tuning.AI_CURRENCY_LABEL_KEY
ai_tree.CURRENCY_HEX = palette.department_hex("ai")
ai_tree.OWNER_PERSPECTIVE = tuning.AI_OWNER_PERSPECTIVE
ai_tree.RD_INSPECTOR_PERSPECTIVE = tuning.AI_RD_INSPECTOR_PERSPECTIVE
ai_tree.HIDDEN_PERSPECTIVE = tuning.AI_HIDDEN_PERSPECTIVE
ai_tree.RACK_SERVICE = tuning.RACK_SERVICE
ai_tree.STAFF_DEPOSIT_ACTION = tuning.STAFF_AI_DEPOSIT_ACTION
ai_tree.STAFF_HIDDEN_UNLOCK_ACTION = tuning.STAFF_AI_HIDDEN_UNLOCK_ACTION
ai_tree.STAFF_RACK_SHARE_ACTION = tuning.STAFF_AI_RACK_SHARE_ACTION

local AI_NODE_SET: { [string]: boolean } = {}
for _, node in tuning.AI_NODES do
    AI_NODE_SET[node.id] = true
end
table.freeze(AI_NODE_SET)

local defined = false
-- Deterministic insertion-ordered live `station_ai` body list (never keyed by Handle).
local live_ai_bodies: { Handle } = {}
local change_callbacks: { ChangeCallback } = {}
local before_mutate_callbacks: { ChangeCallback } = {}

local function is_station_ai_entity(entity: Handle?): boolean
    if entity == nil or not entity.alive then
        return false
    end
    local body = sim.body.read(entity)
    return body ~= nil and body.plan == "station_ai"
end

local function is_network_box_entity(entity: Handle?): boolean
    return entity ~= nil
        and entity.alive
        and hosts.is_network_box(entity.base or entity.prototype)
end

local function is_online_link(state: LinkState?): boolean
    if state == nil or state.suspended or state.state ~= "online" then
        return false
    end
    if state.role == "endpoint" and state.parent == nil then
        return false
    end
    return true
end

local function is_positive_whole(value: unknown): boolean
    if type(value) ~= "number" then
        return false
    end
    local num = value :: number
    return num == num and num >= 1 and num < math.huge and num % 1 == 0
end

local function notify_change(): ()
    for _, cb in change_callbacks do
        cb()
    end
end

local function notify_before_mutate(): ()
    for _, cb in before_mutate_callbacks do
        cb()
    end
end

local function prune_dead_ai(): boolean
    local removed = false
    local write_idx = 1
    for read_idx = 1, #live_ai_bodies do
        local entry = live_ai_bodies[read_idx]
        if entry.alive then
            if write_idx ~= read_idx then
                live_ai_bodies[write_idx] = entry
            end
            write_idx += 1
        else
            removed = true
        end
    end
    for idx = write_idx, #live_ai_bodies do
        live_ai_bodies[idx] = nil
    end
    return removed
end

local function track_ai_body(entity: Handle): ()
    prune_dead_ai()
    for _, existing in live_ai_bodies do
        if existing == entity then
            return
        end
    end
    live_ai_bodies[#live_ai_bodies + 1] = entity
end

local function refuse_tamper(actor: Handle?): ()
    if actor ~= nil and actor.alive then
        sim.message.send({
            recipient = actor,
            message = sim.msg(tuning.AI_TAMPER_REFUSED_KEY, {}),
        })
    end
end

-- Frozen department/currency hex map sourced from `content/lib/colors/palette.luau`.
function ai_tree.palette_hexes(): { [string]: string }
    return palette.department_hexes()
end

-- Attach both normal and hidden AI unlock trees to `mind` idempotently.
function ai_tree.ensure_attached_mind(mind: Mind): boolean
    if not mind.animate then
        return false
    end
    local vis_refusal = sim.unlocks.attach({
        carrier = mind,
        tree = tuning.AI_TREE_ID,
    })
    local hid_refusal = sim.unlocks.attach({
        carrier = mind,
        tree = tuning.AI_HIDDEN_TREE_ID,
    })
    return vis_refusal == nil and hid_refusal == nil
end

-- Attach both AI unlock trees to `body`'s live Mind idempotently.
function ai_tree.ensure_attached(body: Handle): boolean
    if not body.alive then
        return false
    end
    local mind = body.mind
    if mind == nil then
        return false
    end
    return ai_tree.ensure_attached_mind(mind)
end

-- Return the owner-locked `UiUnlockFeed` for a live `station_ai` body.
function ai_tree.feed_for_owner(actor: Handle): UiUnlockFeed?
    local live_body, mind = hosts.is_live_station_ai(actor)
    if live_body == nil or mind == nil then
        return nil
    end
    ai_tree.ensure_attached_mind(mind)
    return {
        carrier = mind,
        tree = tuning.AI_TREE_ID,
        perspective = tuning.AI_OWNER_PERSPECTIVE,
    }
end

-- Return the RD inspector `UiUnlockFeed` for a live AI Mind (zero balances/costs/affordable).
function ai_tree.feed_for_inspector(ai_mind: Mind): UiUnlockFeed?
    if not ai_mind.animate then
        return nil
    end
    ai_tree.ensure_attached_mind(ai_mind)
    return {
        carrier = ai_mind,
        tree = tuning.AI_TREE_ID,
        perspective = tuning.AI_RD_INSPECTOR_PERSPECTIVE,
    }
end

-- Unlock one node on the AI's own Mind tree using `research.pts.ai`.
function ai_tree.try_unlock(actor: Handle, node_id: string): (boolean, string?)
    local live_body, mind = hosts.is_live_station_ai(actor)
    if live_body == nil or mind == nil then
        return false, tuning.REFUSAL_KEYS.unauthorized
    end
    if
        type(node_id) ~= "string"
        or #node_id < 1
        or #node_id > tuning.MAX_NODE_ID_BYTES
        or AI_NODE_SET[node_id] ~= true
    then
        return false, tuning.REFUSAL_KEYS.unknown_node
    end
    ai_tree.ensure_attached_mind(mind)
    notify_before_mutate()
    local refusal = sim.unlocks.unlock({
        carrier = mind,
        tree = tuning.AI_TREE_ID,
        node = node_id,
        perspective = tuning.AI_OWNER_PERSPECTIVE,
    })
    if refusal ~= nil then
        return false, tuning.REFUSAL_KEYS[refusal] or tuning.REFUSAL_KEYS.unreachable
    end
    notify_change()
    return true, nil
end

-- Deposit whole AI research points onto `ai_mind`'s `lunatic/tfs:research.pts.ai` balance.
function ai_tree.deposit_points(ai_mind: Mind, amount: number): string?
    if not ai_mind.animate then
        return "not_attached"
    end
    if not is_positive_whole(amount) then
        return "invalid_amount"
    end
    ai_tree.ensure_attached_mind(ai_mind)
    notify_before_mutate()
    local refusal = sim.unlocks.deposit({
        carrier = ai_mind,
        currency = tuning.AI_CURRENCY_ID,
        amount = amount,
    })
    if refusal == nil then
        notify_change()
    end
    return refusal
end

-- Find a live online station AI on `subject`'s connected `sim.query.link_tree`
-- network, picking deterministically by lowest hosting hub MAC.
function ai_tree.find_ai_on_network(subject: Handle): (Handle?, Mind?, string?)
    if not subject.alive then
        return nil, nil, nil
    end
    local own = sim.link_state(subject)
    if not is_online_link(own) then
        return nil, nil, nil
    end
    local best_body: Handle? = nil
    local best_mind: Mind? = nil
    local best_mac: string? = nil
    for _, node in sim.query.link_tree(subject) do
        local link = hosts.is_online_hub(node)
        if link ~= nil then
            local ai_body, ai_mind = hosts.hosted_ai(node)
            if ai_body ~= nil and ai_mind ~= nil then
                if best_mac == nil or link.mac < best_mac then
                    best_body = ai_body
                    best_mind = ai_mind
                    best_mac = link.mac
                end
            end
        end
    end
    return best_body, best_mind, best_mac
end

-- Send an addressed `research.rack` bay share change from `actor`'s online hub.
function ai_tree.set_bay_share(
    actor: Handle,
    rack_mac: string,
    bay: number,
    pct: number
): boolean
    local uplink, uplink_link = hosts.host_of(actor)
    if uplink == nil or uplink_link == nil then
        refuse_tamper(actor)
        return false
    end
    if
        type(rack_mac) ~= "string"
        or #rack_mac < 1
        or #rack_mac > tuning.MAX_MAC_BYTES
        or bay % 1 ~= 0
        or bay < 1
        or bay > server_rack.BAY_COUNT
        or pct ~= pct
        or pct < server_state.MIN_AI_SHARE_PCT
        or pct > server_state.MAX_AI_SHARE_PCT
    then
        refuse_tamper(actor)
        return false
    end
    local target_rack: Handle? = nil
    for _, node in sim.query.link_tree(uplink) do
        if node.alive and (node.base or node.prototype) == tuning.RACK_PROTOTYPE then
            local state = sim.link_state(node)
            if state ~= nil and state.mac == rack_mac and not state.suspended and state.state == "online" then
                target_rack = node
                break
            end
        end
    end
    if target_rack == nil then
        refuse_tamper(actor)
        return false
    end
    local chosen_rack = target_rack
    local expected_mac = uplink_link.mac
    local queued = telemetry.operate_rack(uplink, chosen_rack, bay, pct, actor, function(): Handle?
        local live_box, live_link = hosts.host_of(actor)
        if live_box ~= uplink or live_link == nil or live_link.mac ~= expected_mac then
            return nil
        end
        for _, member in sim.query.link_tree(uplink) do
            if member == chosen_rack then
                return actor
            end
        end
        return nil
    end)
    if not queued then
        refuse_tamper(actor)
    end
    return queued
end

-- Parse a Station AI focus operation `rack.share.<bay>.<pct>` and dispatch over `research.rack`.
function ai_tree.operate_rack(actor: Handle, rack_mac: string, op: string): boolean
    local bay_str, pct_str = string.match(op, "^rack%.share%.(%d+)%.(%d+)$")
    if bay_str == nil or pct_str == nil then
        return false
    end
    local bay = tonumber(bay_str)
    local pct = tonumber(pct_str)
    if bay == nil or pct == nil then
        return false
    end
    return ai_tree.set_bay_share(actor, rack_mac, bay, pct)
end

-- Register a listener notified when an AI body joins, changes threshold, unlocks, or despawns.
function ai_tree.on_change(cb: ChangeCallback): ()
    for _, existing in change_callbacks do
        if existing == cb then
            return
        end
    end
    change_callbacks[#change_callbacks + 1] = cb
end

-- Register a listener invoked right before `sim.unlocks.*` mutates an AI Mind.
function ai_tree.on_before_mutate(cb: ChangeCallback): ()
    for _, existing in before_mutate_callbacks do
        if existing == cb then
            return
        end
    end
    before_mutate_callbacks[#before_mutate_callbacks + 1] = cb
end

function ai_tree.reset(): ()
    table.clear(live_ai_bodies)
end

local function rack_has_ai(rack: Handle, _target_core: Handle?): boolean
    local ai_body, ai_mind = ai_tree.find_ai_on_network(rack)
    return ai_body ~= nil and ai_mind ~= nil
end

local function deposit_from_rack(
    rack: Handle,
    _target_core: Handle,
    _currency_id: string,
    amount: number
): ()
    local _ai_body, ai_mind = ai_tree.find_ai_on_network(rack)
    if ai_mind ~= nil and amount >= 1 then
        ai_tree.deposit_points(ai_mind, amount)
    end
end

local function on_ai_player_join(ev: PlayerJoinDonePayload): ()
    if ev.result ~= "done" or ev.body == nil or not is_station_ai_entity(ev.body) then
        return
    end
    track_ai_body(ev.body)
    ai_tree.ensure_attached(ev.body)
    notify_change()
end

local function on_ai_spawn_done(ev: EntitySpawnDonePayload): ()
    if ev.result ~= "done" then
        return
    end
    local entity = ev.entity
    if entity ~= nil and is_station_ai_entity(entity) then
        track_ai_body(entity)
        local mind = entity.mind or ev.seat
        if mind ~= nil then
            ai_tree.ensure_attached_mind(mind)
        end
        notify_change()
    elseif #live_ai_bodies > 0 and is_network_box_entity(entity) then
        notify_change()
    end
end

local function on_ai_initialize(ev: EntityInitializeDonePayload): ()
    if is_station_ai_entity(ev.entity) then
        track_ai_body(ev.entity)
        ai_tree.ensure_attached(ev.entity)
        notify_change()
    elseif #live_ai_bodies > 0 and is_network_box_entity(ev.entity) then
        notify_change()
    end
end

local function on_ai_despawn(ev: EntityDespawnDonePayload): ()
    if ev.result ~= "done" then
        return
    end
    if prune_dead_ai() then
        notify_change()
    end
end

local function on_ai_threshold(ev: BodyThresholdDonePayload): ()
    if is_station_ai_entity(ev.body) then
        notify_change()
    end
end

local function on_ai_transfer_done(ev: EntityTransferDonePayload): ()
    if #live_ai_bodies == 0 or ev.result ~= "done" then
        return
    end
    if
        is_station_ai_entity(ev.entity)
        or is_network_box_entity(ev.entity)
        or is_network_box_entity(ev.holder)
        or is_network_box_entity(ev.from_holder)
    then
        notify_change()
    end
end

local function on_ai_location_changed(ev: EntityLocationChangedPayload): ()
    if #live_ai_bodies == 0 then
        return
    end
    local entity = ev.entity
    if
        is_station_ai_entity(entity)
        or is_network_box_entity(entity)
        or is_network_box_entity(ev.from_holder)
        or (entity.alive and (entity.base or entity.prototype) == "network_card")
    then
        notify_change()
    end
end

local function on_ai_structure_changed(ev: StructureChangedPayload): ()
    if #live_ai_bodies == 0 then
        return
    end
    if is_network_box_entity(ev.structure) then
        notify_change()
    end
end

local function handle_staff_ai_deposit(ev: StaffActionPayload): boolean | { refused: string }
    local target = ev.target
    local live_body, mind = hosts.is_live_station_ai(target)
    if live_body == nil or mind == nil then
        return { refused = tuning.REFUSAL_KEYS.unreachable }
    end
    if type(ev.args) ~= "table" then
        return false
    end
    local amount = (ev.args :: { [string]: unknown }).amount
    if not is_positive_whole(amount) then
        return false
    end
    local refusal = ai_tree.deposit_points(mind, amount :: number)
    if refusal ~= nil then
        return { refused = tuning.REFUSAL_KEYS[refusal] or tuning.REFUSAL_KEYS.unreachable }
    end
    return true
end

local function handle_staff_hidden_unlock(ev: StaffActionPayload): boolean | { refused: string }
    local target = ev.target
    local live_body, mind = hosts.is_live_station_ai(target)
    if live_body == nil or mind == nil then
        return { refused = tuning.REFUSAL_KEYS.unreachable }
    end
    ai_tree.ensure_attached_mind(mind)
    local refusal = sim.unlocks.unlock({
        carrier = mind,
        tree = tuning.AI_HIDDEN_TREE_ID,
        node = "hidden_probe",
        perspective = tuning.AI_HIDDEN_PERSPECTIVE,
    })
    if refusal ~= nil then
        return { refused = tuning.REFUSAL_KEYS[refusal] or tuning.REFUSAL_KEYS.unreachable }
    end
    -- Deliberately do NOT call notify_change(): hidden unlocks must emit zero RD frames.
    return true
end

local function handle_staff_rack_share(ev: StaffActionPayload): boolean | { refused: string }
    local target = ev.target
    if target == nil or not target.alive or type(ev.args) ~= "table" then
        return { refused = tuning.AI_TAMPER_REFUSED_KEY }
    end
    local args = ev.args :: { [string]: unknown }
    local rack_ref = args.rack
    local bay = args.bay
    local pct = args.pct
    local raw = args.raw
    if rack_ref == nil or type(bay) ~= "number" or type(pct) ~= "number" then
        return { refused = tuning.AI_TAMPER_REFUSED_KEY }
    end
    local rack = sim.resolve(rack_ref :: EntityRef)
    if rack == nil or not rack.alive then
        return { refused = tuning.AI_TAMPER_REFUSED_KEY }
    end
    local rack_link = sim.link_state(rack)
    if rack_link == nil or rack_link.mac == "" then
        return { refused = tuning.AI_TAMPER_REFUSED_KEY }
    end
    if raw == 1 then
        -- Raw probe sends directly from the AI's uplink (or target box) without order auth
        -- so specs can prove `server_rack.on_delivery` refuses cross-network / unauthorized sends.
        local uplink = hosts.host_of(target)
        local sender = uplink or target
        if not sender.alive or sim.link_state(sender) == nil then
            return { refused = tuning.AI_TAMPER_REFUSED_KEY }
        end
        sim.link.send({
            subject = sender,
            to = rack_link.mac,
            service = tuning.RACK_SERVICE,
            payload = { op = "set_ai_share", bay = bay, pct = pct },
            request = true,
            token = "staff_probe.research.rack",
        })
        return true
    end
    if ai_tree.set_bay_share(target, rack_link.mac, bay, pct) then
        return true
    end
    return { refused = tuning.AI_TAMPER_REFUSED_KEY }
end

-- Declare AI currency, visible & hidden Mind unlock trees, rack callbacks, and handlers.
function ai_tree.define(): ()
    if defined then
        return
    end
    defined = true
    sim.define("currency", tuning.AI_CURRENCY_ID, {
        label_key = tuning.AI_CURRENCY_LABEL_KEY,
        max_balance = tuning.MAX_BALANCE,
    })
    sim.define("unlock_tree", tuning.AI_TREE_ID, {
        version = tuning.AI_TREE_VERSION,
        carrier_kind = "mind",
        default_perspective = tuning.AI_OWNER_PERSPECTIVE,
        perspectives = {
            {
                id = tuning.AI_OWNER_PERSPECTIVE,
                owner_only = true,
                secret = false,
                default_visibility = "full",
                visible_currencies = { tuning.AI_CURRENCY_ID },
                show_affordable = true,
            },
            {
                id = tuning.AI_RD_INSPECTOR_PERSPECTIVE,
                owner_only = false,
                secret = false,
                default_visibility = "full",
                visible_currencies = {},
                show_affordable = false,
            },
        },
        nodes = tuning.AI_NODES,
    })
    sim.define("unlock_tree", tuning.AI_HIDDEN_TREE_ID, {
        version = tuning.AI_TREE_VERSION,
        carrier_kind = "mind",
        default_perspective = tuning.AI_HIDDEN_PERSPECTIVE,
        perspectives = {
            {
                id = tuning.AI_HIDDEN_PERSPECTIVE,
                owner_only = true,
                secret = true,
                default_visibility = "full",
                visible_currencies = { tuning.AI_CURRENCY_ID },
                show_affordable = true,
            },
        },
        nodes = tuning.AI_HIDDEN_NODES,
    })

    server_rack.set_ai_presence_fn(rack_has_ai)
    server_rack.set_ai_deposit_fn(deposit_from_rack)

    sim.handle("player.join.done", { kind = "react" }, on_ai_player_join)
    sim.handle("entity.spawn.done", { kind = "react" }, on_ai_spawn_done)
    sim.handle("entity.initialize.done", { kind = "react" }, on_ai_initialize)
    sim.handle("entity.despawn.done", { kind = "react" }, on_ai_despawn)
    sim.handle("body.threshold.done", { kind = "react" }, on_ai_threshold)
    sim.handle("entity.transfer.done", { kind = "react" }, on_ai_transfer_done)
    sim.handle("entity.location.changed", { kind = "react" }, on_ai_location_changed)
    sim.handle("structure.changed", { kind = "react" }, on_ai_structure_changed)

    local deposit_action = sim.define("staff_action", tuning.STAFF_AI_DEPOSIT_ACTION, {
        requires = tuning.STAFF_DEPOSIT_REQUIRES,
        label_key = tuning.AI_CURRENCY_LABEL_KEY,
        description_key = tuning.AI_TREE_NAME_KEY,
        group = "research",
        confirm = false,
        target = "entity",
        args = {
            amount = { type = "number", optional = false },
        },
    })
    deposit_action:handle("staff.action", { kind = "replace" }, handle_staff_ai_deposit)

    local hidden_action = sim.define("staff_action", tuning.STAFF_AI_HIDDEN_UNLOCK_ACTION, {
        requires = tuning.STAFF_DEPOSIT_REQUIRES,
        label_key = tuning.AI_TREE_NAME_KEY,
        description_key = tuning.AI_CURRENCY_LABEL_KEY,
        group = "research",
        confirm = false,
        target = "entity",
    })
    hidden_action:handle("staff.action", { kind = "replace" }, handle_staff_hidden_unlock)

    local rack_action = sim.define("staff_action", tuning.STAFF_AI_RACK_SHARE_ACTION, {
        requires = tuning.STAFF_DEPOSIT_REQUIRES,
        label_key = "lunatic/tfs:research.rack.ai_share",
        description_key = tuning.AI_TREE_NAME_KEY,
        group = "research",
        confirm = false,
        target = "entity",
        args = {
            rack = { type = "entity", optional = false },
            bay = { type = "number", optional = false },
            pct = { type = "number", optional = false },
            raw = { type = "number", optional = true },
        },
    })
    rack_action:handle("staff.action", { kind = "replace" }, handle_staff_rack_share)
end

return table.freeze(ai_tree)
