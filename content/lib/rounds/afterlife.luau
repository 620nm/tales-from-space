-- What somebody whose body is gone sees and may do. A corpse still has the
-- engine's own respawn card and the `ghost` panel; a crushed, gibbed or deleted
-- body leaves nothing to hang them on. The `afterlife` document says what
-- happened and offers the ways on that the mode allows: a new life and a look
-- round. The card is drawn by `ui/lobby/afterlife.ts`.
local death_view = require("@lib/rounds/death_view")
local map_markers = require("@lib/map_markers")
local observe = require("@lib/observation/observe")
local ui_label = require("@lib/ui_label")

local afterlife = {}

local CHANNEL = "afterlife"
local KEYS = "lunatic/tfs:afterlife."

-- How a mode gives a new life: its own body and kit at once, or the job board.
export type NewLife = { plan: string, kit: string?, role: string } | "board"

-- `leaving` waits for the answer of a spawn that was asked for.
type Phase = "alive" | "dead" | "board" | "leaving" | "observing"
type Life = {
    mind: Mind,
    phase: Phase,
    -- Where the body was last seen, or where it was destroyed.
    at: TileAddress?,
    epitaph: string?,
    note: string?,
    -- The observer has been refused where the body was, and is tried at a
    -- spawn point.
    moved: boolean,
}

local new_life: NewLife = "board"
-- A round that has ended retires its Minds; nobody is looked for after that.
local round_ended = false
-- By player key. Lost with a round, as the round's bodies are.
local lives: { [string]: Life } = {}

local function show(player: Player, life: Life, opening: boolean): ()
    local actions: { [string]: number } = {}
    if life.phase == "dead" or life.phase == "observing" then
        actions.respawn = 0
    end
    if life.phase ~= "observing" and life.phase ~= "leaving" and observe.may_look_on(player) then
        actions.observe = 0
    end
    local view: any = {
        kind = "afterlife",
        phase = life.phase,
        title = ui_label.pack(KEYS .. "title"),
        cause = ui_label.pack(life.epitaph or KEYS .. "gone"),
        labels = {
            respawn = ui_label.pack(KEYS .. (if new_life == "board" then "board" else "respawn")),
            observe = ui_label.pack(KEYS .. "observe"),
        },
    }
    if life.note then
        view.note = ui_label.pack(KEYS .. life.note)
    end
    if opening then
        ui.open_participant({
            participant = player,
            channel = CHANNEL,
            title = sim.msg(KEYS .. "title", {}),
            view = view,
            actions = actions,
        })
    else
        ui.update_participant({ participant = player, channel = CHANNEL, view = view, actions = actions })
    end
end

local function die(player: Player, life: Life, at: TileAddress?, epitaph: string?): ()
    life.phase = "dead"
    life.at = at or life.at
    life.epitaph = epitaph
    life.note = nil
    life.moved = false
    observe.body_lost(player, life.mind)
    show(player, life, true)
end

local function live_again(player: Player, life: Life): ()
    life.phase = "alive"
    ui.close_participant({ participant = player, channel = CHANNEL })
    observe.body_found(player)
end

local function life_of(mind: Mind, player: Player?): Life?
    player = player or mind.player
    local life = if player then lives[player.key] else nil
    return if life and life.mind == mind then life else nil
end

-- Whether `mind` lost its body and has not taken another.
function afterlife.looks_on(mind: Mind): boolean
    local life = life_of(mind)
    return life ~= nil and life.phase ~= "alive"
end

-- Somebody dies here with nothing left of the body.
local function on_destroyed(mind: Mind, at: TileAddress, epitaph: string?): ()
    local player = mind.player
    if player then
        local fresh: Life = { mind = mind, phase = "alive", moved = false }
        local life = life_of(mind) or fresh
        lives[player.key] = life
        die(player, life, at, epitaph)
    end
end

local function last_seen(mind: Mind): TileAddress?
    local life = life_of(mind)
    return if life then life.at else nil
end

-- Once a second: who has a body and where it is, and who has lost one in a way
-- that nobody announced.
local function on_second(): ()
    if round_ended then
        return
    end
    for _, mind in sim.query.minds({ current = true }) do
        local player = mind.player
        if not player then
            continue
        end
        local body = player.body
        local life = life_of(mind, player)
        if not body then
            if life and (life.phase == "alive" or life.phase == "observing") then
                -- Free Build's connection-scoped body is absent while its player is offline.
                if new_life ~= "board" and player.mind ~= mind then
                    continue
                end
                if life.phase == "alive" then
                    die(player, life, nil, nil)
                else
                    life.phase = "dead"
                    show(player, life, false)
                end
            end
        elseif not life then
            lives[player.key] = { mind = mind, phase = "alive", at = body.tile, moved = false }
        elseif life.phase == "alive" then
            life.at = body.tile or life.at
        elseif life.phase ~= "observing" and life.phase ~= "leaving" then
            live_again(player, life)
        end
    end
end

local function refuse(player: Player, life: Life, note: string): ()
    life.phase = if player.body then "observing" else "dead"
    life.note = note
    show(player, life, false)
end

local function respawn(player: Player, life: Life): ()
    if new_life == "board" then
        -- The board takes nobody who has a body, an observer's included.
        if player.body then
            death_view.look_from(life.mind, player.body.tile or life.at)
            sim.control.unseat({ body = player.body })
        end
        life.phase = "board"
        show(player, life, false)
        return
    end
    local at = map_markers.respawn_place(new_life.role)
    if not at then
        refuse(player, life, "no_place")
        return
    end
    life.phase = "leaving"
    show(player, life, false)
    sim.body.spawn({ plan = new_life.plan, kit = new_life.kit, at = at, seat = life.mind })
end

local function look_on(player: Player, life: Life, at: TileAddress?): ()
    if not at then
        refuse(player, life, "no_place")
        return
    end
    life.phase = "leaving"
    show(player, life, false)
    sim.body.spawn({ plan = observe.PLAN, at = at, seat = life.mind })
end

local function on_action(ev: UiActionPayload): ()
    if ev.channel ~= CHANNEL then
        return
    end
    local player = ev.participant
    local mind = player.mind
    local life = if mind then life_of(mind) else nil
    if not life or life.phase == "alive" or life.phase == "leaving" then
        return
    end
    life.note = nil
    if ev.action == "respawn" then
        respawn(player, life)
    elseif ev.action == "observe" and not player.body and observe.may_look_on(player) then
        life.moved = false
        look_on(player, life, life.at or map_markers.respawn_place("crew"))
    end
end

-- The answer to a new body asked for above. Other spawns are not ours.
function afterlife.on_body(ev: EntitySpawnDonePayload): ()
    local life = if ev.seat then life_of(ev.seat) else nil
    local player = if life then life.mind.player else nil
    if not life or not player or life.phase ~= "leaving" then
        return
    elseif ev.result == "done" then
        -- An observer left behind is no character to come back to. Kept, it would
        -- count its rider as dead once it is swept away.
        sim.control.release_prior({ mind = life.mind })
        live_again(player, life)
    else
        refuse(player, life, "no_place")
    end
end

-- The answer to an observer asked for above. A body may be destroyed where none
-- can stand, in open space or inside a wall: then it starts at a spawn point.
function afterlife.on_observer(ev: EntitySpawnDonePayload): ()
    local life = if ev.seat then life_of(ev.seat) else nil
    local player = if life then life.mind.player else nil
    if not life or not player or life.phase ~= "leaving" then
        return
    elseif ev.result == "done" and ev.entity then
        observe.look_on(player, ev.entity)
        life.phase = "observing"
        show(player, life, false)
    elseif life.moved then
        refuse(player, life, "no_place")
    else
        life.moved = true
        look_on(player, life, map_markers.respawn_place("crew"))
    end
end

local function on_join(ev: ParticipantJoinDonePayload): ()
    local player = ev.participant
    local mind = player.mind
    local life = if mind then life_of(mind) else nil
    if life and life.phase ~= "alive" then
        local body = player.body
        if life.phase ~= "leaving" and body then
            local read = sim.body.read(body)
            if read and read.animate and read.plan ~= observe.PLAN then
                live_again(player, life)
                return
            end
        end
        show(player, life, true)
    end
end

function afterlife.install(behavior: Definition, way: NewLife): ()
    death_view.listen(on_destroyed, last_seen)
    -- Every mode is loaded, and only the one that plays gets these.
    local function begin(): ()
        new_life = way
        round_ended = false
        table.clear(lives)
    end
    behavior:handle("round.bootstrap", { kind = "react" }, begin)
    behavior:handle("round.start", { kind = "react" }, begin)
    behavior:handle("round.end", { kind = "react" }, function(): ()
        round_ended = true
    end)
    behavior:handle("clock.second", { kind = "react" }, on_second)
    behavior:handle("participant.join.done", { kind = "react" }, on_join)
    behavior:handle("ui.action", { kind = "react" }, on_action)
end

return afterlife
