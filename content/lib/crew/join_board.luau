-- Pack crew join screen: participant document `crew` opened in every phase,
-- with R8 refusal order, 0.5 s per-Player cooldown, and C6 count-diff updates.
local crew_record = require("@lib/crew/crew_record")
local map_markers = require("@lib/map_markers")
local roles = require("@lib/crew/roles")
local ui_label = require("@lib/ui_label")

local join_board = {}

join_board.CHANNEL = "crew"
join_board.ACTION = "join"
local ROLE_CLAIMED_KIND = "lunatic/tfs:role_claimed"

local COOLDOWN_SECONDS = 0.5
local JOIN_INPUT_MAX = 64
-- `sim.body.spawn` refusals about the arrival tile; any other refusal
-- (round cap, unseatable Mind, kit) reports the generic `spawn_refused`.
local PLACE_REFUSALS: { [string]: boolean } = {
    unstandable = true,
    not_a_container = true,
    container_open = true,
    full = true,
    reserved = true,
}

type MindRoleEntry = { mind: Mind, role: string }
type CrewRoleRow = { id: string, label: ui_label.PackLabel, taken: number, cap: number? }

local active = false
local round_playing = false
local participants: { [string]: boolean } = {}
local notes: { [string]: string? } = {}
local replies: { [string]: number } = {}
local cooldown_drops: { [string]: boolean } = {}
local last_action_tick: { [string]: number } = {}
local last_counts: { [string]: number }? = nil
local last_available: { [string]: boolean }? = nil
local cohort_claims: { [string]: string } = {}
local mind_roles: { MindRoleEntry } = {}
local mind_pending: { MindRoleEntry } = {}

-- At most one negative result per bounded census position. Mind userdata
-- can be rewrapped, so compare the value at this row on every reuse.
local unassigned: { [number]: Mind }? = nil

local function role_index(entries: { MindRoleEntry }, mind: Mind): number?
    for index, candidate in entries do
        if candidate.mind == mind then
            return index
        end
    end
    return nil
end

local function find_mind_role(entries: { MindRoleEntry }, mind: Mind): string?
    local index = role_index(entries, mind)
    return if index ~= nil then entries[index].role else nil
end

local function set_mind_role(entries: { MindRoleEntry }, mind: Mind, role: string?): ()
    local index = role_index(entries, mind)
    if index ~= nil then
        if role == nil then
            table.remove(entries, index)
        else
            entries[index].role = role
        end
    elseif role ~= nil then
        if entries == mind_roles then
            unassigned = nil
        end
        entries[#entries + 1] = { mind = mind, role = role }
    end
end

function join_board.role_of(mind: Mind): string?
    return find_mind_role(mind_roles, mind)
end

function join_board.set_role(mind: Mind, role_id: string?): ()
    set_mind_role(mind_roles, mind, role_id)
    crew_record.record_role(mind, role_id)
end

local function is_playing(): boolean
    return round_playing
end

local function is_core(body: Handle?): boolean
    local read = if body ~= nil then sim.body.read(body) else nil
    return read ~= nil and read.plan == roles.by_id.ai.body
end

local function mind_has_body(mind: Mind, player: Player?, role: string): boolean
    local body = if player ~= nil then player.body else nil
    -- Observing reserves the core. A Free Build respawn replaces it with a builder.
    if role == "ai" then
        return is_core(body) or is_core(mind.prior)
    end
    return body ~= nil or mind.prior ~= nil
end

function join_board.reset_cohort_claims(): ()
    table.clear(cohort_claims)
end

function join_board.stage_cohort_claim(player_key: string, role_id: string): ()
    cohort_claims[player_key] = role_id
end

local function current_counts(
    existing_minds: { Mind }?,
    settled: { string }?,
    exclude: Mind?
): { [string]: number }
    local counts: { [string]: number } = {}
    for _, spec in roles.list do
        counts[spec.id] = 0
    end
    if settled ~= nil then
        for _, id in settled do
            if counts[id] ~= nil then
                counts[id] += 1
            end
        end
        return counts
    end
    if #mind_roles == 0 and #mind_pending == 0 then
        return counts
    end
    local minds = existing_minds or sim.query.minds({ current = true })
    if #mind_pending == 0 then
        for _, mind in minds do
            if mind ~= exclude then
                local id = find_mind_role(mind_roles, mind)
                if id ~= nil and counts[id] ~= nil and mind_has_body(mind, mind.player, id) then
                    counts[id] += 1
                end
            end
        end
        return counts
    end
    local counted: { [string]: boolean } = {}
    local players: { [number]: Player? } = {}
    for idx, mind in minds do
        if mind == exclude then
            continue
        end
        local player = mind.player
        players[idx] = player
        local id = find_mind_role(mind_pending, mind)
        if id ~= nil and counts[id] ~= nil then
            counts[id] += 1
            if player ~= nil then
                counted[player.key] = true
            end
        end
    end
    for idx, mind in minds do
        if mind == exclude then
            continue
        end
        local player = players[idx]
        if player == nil or not counted[player.key] then
            local id = find_mind_role(mind_roles, mind)
            if id ~= nil and counts[id] ~= nil and mind_has_body(mind, player, id) then
                counts[id] += 1
            end
        end
    end
    return counts
end

-- A playtester changing maps may keep their own slot. Other pending
-- and occupied claims still count against the role cap.
function join_board.role_full_for(role_id: string, mind: Mind?): boolean
    local spec = roles.by_id[role_id]
    if spec == nil or spec.cap == nil then
        return false
    end
    local counts = current_counts(nil, nil, mind)
    return counts[role_id] >= spec.cap
end

local function same_by_role<T>(left: { [string]: T }?, right: { [string]: T }): boolean
    if left == nil then
        return false
    end
    for _, spec in roles.list do
        if left[spec.id] ~= right[spec.id] then
            return false
        end
    end
    return true
end

local function counts_are_zero(counts: { [string]: number }): boolean
    for _, spec in roles.list do
        if counts[spec.id] ~= 0 then
            return false
        end
    end
    return true
end

local function build_role_rows(
    counts: { [string]: number },
    available: { [string]: boolean }
): { CrewRoleRow }
    local role_rows: { CrewRoleRow } = {}
    for _, spec in roles.list do
        if not available[spec.id] then
            continue
        end
        role_rows[#role_rows + 1] = {
            id = spec.id,
            label = ui_label.pack(spec.label),
            taken = counts[spec.id] or 0,
            cap = spec.cap,
        }
    end
    return role_rows
end

local function build_view(
    player: Player,
    key: string,
    role_rows: { CrewRoleRow }
): JsonObjectInput
    local note = notes[key]
    return {
        kind = "crew",
        title = ui_label.pack("lunatic/tfs:ui.crew.title"),
        hint = ui_label.pack("lunatic/tfs:ui.crew.hint"),
        fallback = roles.fallback,
        playing = is_playing(),
        generated_name = player.draft == nil,
        reply = replies[key] or 0,
        roles = role_rows,
        note = if note ~= nil then ui_label.pack("lunatic/tfs:ui.crew." .. note) else nil,
    }
end

local function send_screen(
    player: Player,
    key: string,
    opening: boolean,
    role_rows: { CrewRoleRow }
): ()
    -- Declared in every state so a press is never undeclared (R9).
    if opening then
        ui.open_participant({
            participant = player,
            channel = join_board.CHANNEL,
            title = sim.msg("lunatic/tfs:ui.crew.title", {}),
            view = build_view(player, key, role_rows),
            actions = { [join_board.ACTION] = JOIN_INPUT_MAX },
        })
    else
        ui.update_participant({
            participant = player,
            channel = join_board.CHANNEL,
            view = build_view(player, key, role_rows),
            actions = { [join_board.ACTION] = JOIN_INPUT_MAX },
        })
    end
end

-- An interrupted scan has only the query's return reserve. Leave any
-- private note queued and force a new snapshot on the next clock.
local function defer_refresh(): ()
    last_counts = nil
    last_available = nil
end

local function private_screen(
    player: Player,
    key: string,
    counts: { [string]: number },
    opening: boolean,
    available: { [string]: boolean }?
): boolean
    local offered = available or map_markers.available_roles(sim.join_instance())
    if not offered then
        defer_refresh()
        if opening then
            -- Later updates need an open participant document.
            send_screen(player, key, true, {})
        end
        return false
    end
    -- A private reply can see a change between two public snapshots.
    if not same_by_role(last_available, offered) then
        last_available = nil
    end
    send_screen(player, key, opening, build_role_rows(counts, offered))
    return true
end

local function push_all(
    counts: { [string]: number },
    existing_minds: { Mind }?,
    available: { [string]: boolean }?
): boolean
    local minds = existing_minds or sim.query.minds({ current = true })
    local role_rows: { CrewRoleRow }? = nil
    for _, mind in minds do
        local player = mind.player
        if player == nil then
            continue
        end
        local key = player.key
        if participants[key] then
            local rows: { CrewRoleRow }
            if role_rows then
                rows = role_rows
            else
                local offered = available or map_markers.available_roles(sim.join_instance())
                if not offered then
                    defer_refresh()
                    return false
                end
                last_available = offered
                rows = build_role_rows(counts, offered)
                role_rows = rows
            end
            send_screen(player, key, false, rows)
        end
    end
    last_counts = counts
    return true
end

-- Only a connected participant without a body can see the board. Share
-- one marker scan across everyone waiting, even when no claims remain.
local function refresh_openings(counts: { [string]: number }, existing_minds: { Mind }?): boolean
    if next(participants) == nil then
        return true
    end
    local minds = existing_minds or sim.query.minds({ current = true })
    for _, mind in minds do
        local player = mind.player
        if player and player.body == nil and player.mind == mind and participants[player.key] then
            local available = map_markers.available_roles(sim.join_instance())
            if not available then
                return false
            end
            if not same_by_role(last_available, available) then
                return push_all(counts, minds, available)
            end
            return true
        end
    end
    return true
end

local function refresh_if_changed_with(
    minds: { Mind }?,
    settled: { string }?,
    known_counts: { [string]: number }?
): boolean
    if not active then
        return true
    end
    local counts: { [string]: number }
    if known_counts ~= nil then
        counts = known_counts
    else
        local ok, current = pcall(current_counts, minds, settled, nil)
        if not ok then
            return false
        end
        counts = current
    end
    if not same_by_role(last_counts, counts) then
        return push_all(counts, minds)
    elseif minds and (settled == nil or #settled < #minds) then
        return refresh_openings(counts, minds)
    end
    return true
end

function join_board.refresh_if_changed(): ()
    refresh_if_changed_with(nil, nil, nil)
end

local function note_reply(key: string, status: string): ()
    replies[key] = (replies[key] or 0) + 1
    notes[key] = status
end

local function reply_player(
    player: Player,
    status: string,
    counts: { [string]: number }?,
    available: { [string]: boolean }?
): ()
    local key = player.key
    note_reply(key, status)
    local snapshot = counts or last_counts or current_counts()
    private_screen(player, key, snapshot, false, available)
end

local function on_participant_join(ev: ParticipantJoinDonePayload): ()
    local player = ev.participant
    local key = player.key
    participants[key] = true
    local counts = last_counts or current_counts()
    last_counts = counts
    private_screen(player, key, counts, true, nil)
end

local function on_round_bootstrap(): ()
    round_playing = false
    last_counts = nil
    last_available = nil
    table.clear(participants)
    table.clear(notes)
    table.clear(replies)
    table.clear(cooldown_drops)
    table.clear(last_action_tick)
    table.clear(cohort_claims)
    table.clear(mind_roles)
    unassigned = nil
    table.clear(mind_pending)
end

local function on_round_start(): ()
    round_playing = true
    table.clear(last_action_tick)
    local minds = sim.query.minds({ current = true })
    local counts = current_counts(minds)
    if next(cohort_claims) ~= nil then
        local append_distinct_cohort_roles = #mind_roles == 0 and #mind_pending == 0
        for _, mind in minds do
            local player = mind.player
            if player == nil then
                continue
            end
            local role_id = cohort_claims[player.key]
            if role_id ~= nil and mind_has_body(mind, player, role_id) then
                if append_distinct_cohort_roles then
                    unassigned = nil
                    mind_roles[#mind_roles + 1] = { mind = mind, role = role_id }
                else
                    set_mind_role(mind_roles, mind, role_id)
                end
                crew_record.record_role(mind, role_id)
                sim.ledger.record({
                    kind = ROLE_CLAIMED_KIND,
                    fields = { mind = mind, job = role_id },
                })
                if counts[role_id] ~= nil then
                    counts[role_id] += 1
                end
            end
        end
        table.clear(cohort_claims)
    end
    push_all(counts, minds)
end

function join_board.on_round_end(): ()
    round_playing = false
    table.clear(cohort_claims)
    table.clear(mind_roles)
    unassigned = nil
    table.clear(mind_pending)
end

-- Pure R8 steps 1-5 refusal check ahead of world and Mind roster queries.
function join_board.join_refusal(player: Player, playing: boolean, value: unknown): string?
    if player.body ~= nil then
        return "already_playing"
    end
    if not playing then
        return "not_yet"
    end
    local role_id = if type(value) == "string" then value else ""
    if roles.by_id[role_id] == nil then
        return "unknown"
    end
    local mind = player.mind
    if mind == nil then
        return "disconnected"
    end
    if mind.prior ~= nil then
        return "already_playing"
    end
    if find_mind_role(mind_pending, mind) ~= nil then
        return "joining"
    end
    return nil
end

local function on_action(ev: UiActionPayload): ()
    if ev.channel ~= join_board.CHANNEL or ev.action ~= join_board.ACTION then
        return
    end
    local player = ev.participant
    local key = player.key
    participants[key] = true

    -- R8: per-Player 0.5 s cooldown ahead of every reply path; silent drop, surfaced at most once/s.
    local now_tick = sim.tick()
    local cooldown_ticks = math.max(1, math.ceil(COOLDOWN_SECONDS * sim.tick_hz()))
    local until_tick = last_action_tick[key]
    if until_tick ~= nil and now_tick < until_tick then
        cooldown_drops[key] = true
        return
    end
    last_action_tick[key] = now_tick + cooldown_ticks

    local refusal = join_board.join_refusal(player, is_playing(), ev.value)
    if refusal ~= nil then
        if refusal ~= "disconnected" then
            reply_player(player, refusal, nil)
        end
        return
    end
    local role_id = if type(ev.value) == "string" then ev.value else ""
    local spec = roles.by_id[role_id]
    local mind = player.mind
    if spec == nil or mind == nil then
        return
    end
    -- R8 step 6: native var-filtered role cap check.
    local counts: { [string]: number }? = nil
    if spec.cap ~= nil then
        counts = current_counts()
        if (counts[role_id] or 0) >= spec.cap then
            reply_player(player, "full", counts)
            return
        end
    end
    -- A stale or forged choice must still qualify on this map before
    -- an arrivals deck can offer a place.
    local tile, available = map_markers.late_player_spawn(role_id, "crew")
    if not available then
        note_reply(key, "no_spawn_point")
        defer_refresh()
        return
    end
    if tile == nil then
        reply_player(player, "no_spawn_point", counts or current_counts(), available)
        return
    end
    local draft = player.draft
    local chosen_name = if draft ~= nil and #draft.name > 0 then draft.name else nil
    set_mind_role(mind_roles, mind, nil)
    set_mind_role(mind_pending, mind, role_id)
    sim.body.spawn({
        plan = spec.body,
        kit = role_id,
        at = tile,
        seat = mind,
        name = chosen_name,
    })
end

local function on_body_spawned(ev: EntitySpawnDonePayload): ()
    local seat = ev.seat
    if seat == nil then
        return
    end
    local role_id = find_mind_role(mind_pending, seat)
    if role_id == nil then
        return
    end
    set_mind_role(mind_pending, seat, nil)
    local player = seat.player
    local body = ev.entity
    if ev.result ~= "done" or body == nil then
        local reason = ev.reason
        local status = if reason ~= nil and PLACE_REFUSALS[reason]
            then "no_spawn_point"
            else "spawn_refused"
        if player ~= nil then
            pcall(reply_player, player, status, nil, nil)
        end
        return
    end
    set_mind_role(mind_roles, seat, role_id)
    crew_record.record_role(seat, role_id)
    crew_record.record_body(body, nil)
    sim.ledger.record({
        kind = ROLE_CLAIMED_KIND,
        fields = { mind = seat, job = role_id },
    })
    local spec = roles.by_id[role_id]
    if spec ~= nil then
        sim.ledger.record({
            kind = "lunatic/tfs:joined_job",
            fields = { body = body, mind = seat, job = spec.id },
        })
    end
    if player ~= nil then
        local key = player.key
        notes[key] = nil
        private_screen(player, key, current_counts(), false, nil)
    end
end

function join_board.install_body(behavior: Definition): ()
    behavior:handle("entity.spawn.done", { kind = "react" }, on_body_spawned)
end

-- Return holders in census order. Nil tells the mode to stop this clock
-- handler when the round is inactive or the board survey was interrupted.
function join_board.on_second(_ev: ClockSecondPayload, tracked_role: string): { Mind }?
    if not is_playing() then
        return nil
    end
    -- A refused last claim can leave the published snapshot nonzero.
    local published = last_counts
    if #mind_roles == 0
        and #mind_pending == 0
        and next(cohort_claims) == nil
        and next(cooldown_drops) == nil
        and published ~= nil and counts_are_zero(published)
    then
        return if refresh_openings(published, nil) then {} else nil
    end
    local minds = sim.query.minds({ current = true })
    local holders: { Mind } = {}
    -- Without pending claims, pruning already identifies every occupied role.
    -- Otherwise count pending claims first, including same-player suppression.
    local settled: { string }? = if #mind_pending == 0 then {} else nil
    local next_index = 1
    for row, mind in minds do
        -- Cohort rows usually follow query order. A reconnect can change that.
        local index = next_index
        local entry = mind_roles[index]
        if entry == nil or entry.mind ~= mind then
            local misses = unassigned
            if misses ~= nil and misses[row] == mind then
                continue
            end
            local found = role_index(mind_roles, mind)
            if found == nil then
                if misses == nil then
                    unassigned = { [row] = mind }
                else
                    misses[row] = mind
                end
                continue
            end
            index = found
        end
        next_index = index + 1
        local role_id = mind_roles[index].role
        if settled ~= nil or find_mind_role(mind_pending, mind) == nil then
            if not mind_has_body(mind, mind.player, role_id) then
                table.remove(mind_roles, index)
                if role_id == "ai" then
                    crew_record.record_role(mind, nil)
                end
                next_index = index
                continue
            end
            if settled ~= nil then
                settled[#settled + 1] = role_id
            end
        end
        if role_id == tracked_role then
            holders[#holders + 1] = mind
        end
    end
    local counts: { [string]: number }? = nil
    if next(cooldown_drops) ~= nil then
        -- Count players once. Retain census order and stop at the final notice.
        local remaining = 0
        for _ in cooldown_drops do
            remaining += 1
        end
        for _, mind in minds do
            local player = mind.player
            if player == nil then
                continue
            end
            local key = player.key
            if cooldown_drops[key] then
                cooldown_drops[key] = nil
                if participants[key] then
                    notes[key] = "cooldown"
                    counts = counts or current_counts(minds, settled)
                    local ok, sent = pcall(private_screen, player, key, assert(counts), false, nil)
                    if not ok or not sent then
                        return nil
                    end
                end
                remaining -= 1
                if remaining == 0 then
                    break
                end
            end
        end
        table.clear(cooldown_drops)
    end
    return if refresh_if_changed_with(minds, settled, counts) then holders else nil
end

function join_board.install_roles(behavior: Definition): ()
    behavior:handle("round.bootstrap", { kind = "react" }, on_round_bootstrap)
    behavior:handle("round.start", { kind = "react" }, on_round_start)
end

function join_board.install(behavior: Definition): ()
    active = true
    join_board.install_roles(behavior)
    behavior:handle("participant.join.done", { kind = "react" }, on_participant_join)
    behavior:handle("ui.action", { kind = "react" }, on_action)
end

return join_board
