-- The windoor frame ladder: a loose frame bolts onto an edge as a face
-- frame, is wired, takes a door circuit and is pried into a working leaf.
-- Every timed step claims the body it works on, so of two contenders only
-- the last to start applies. tg code/game/objects/structures/windoor_assembly.dm.
local airlock_electronics = require("@lib/access/airlock_electronics")
local assembly = require("@lib/assembly")
local hold = require("@lib/access/windoor_hold")
local rules = require("@lib/action_rules")
local turning = require("@lib/turning")
local ui_label = require("@lib/ui_label")
local welding = require("@lib/welding")

local windoor_assembly = {}

export type Hand = "left" | "right"
export type Stage = "bare" | "wired" | "ready"
export type FrameState = { secure: boolean, hand: Hand, stage: Stage }
export type UseResult = boolean | { replaced: boolean }
export type Transition = {
    at: string,
    secs: number,
    start: string,
    done: string,
    hint: { [string]: any },
    with: { [string]: number }?,
    tool: string?,
    to: string?,
    gone: boolean?,
    yields: { [string]: number }?,
    sound: string?,
}
-- The handles a queued replace or consume cannot carry in its token: whom to
-- tell, and the frame a board was meant for. Everything the world needs
-- rides the token itself, so a lost ticket only drops a message.
export type Ticket = { actor: Handle, frame: Handle? }
export type Token = { [string]: boolean | number | string }

windoor_assembly.LOOSE = "windoor_assembly"
windoor_assembly.ANCHORED = "windoor_assembly_anchored"
windoor_assembly.FACINGS = { "south", "west", "north", "east" }
-- Foreground edges draw over same-tile standing mobs; north stays behind them.
windoor_assembly.FACING_VISUAL_LAYERS = table.freeze({
    south = "above_mob",
    east = "above_mob",
    west = "above_mob",
})

-- Every timed step is tg's four seconds (windoor_assembly.dm:117 plasteel,
-- 137 cable, 168 circuit, 199 torch, 226 bolt, 249 unbolt, 282 cutters,
-- 309 screwdriver, 331 crowbar; windowdoor.dm:414 extraction).
windoor_assembly.WORK_SECONDS = 4.0
-- The torch drops five rglass, and four rods from a secure frame
-- (windoor_assembly.dm:203-209); two plasteel secure it (:111,122).
local RGLASS = 5
local SECURE_RODS = 4
local PLASTEEL = 2
local CABLE = 1

local CLAIM = "lunatic/tfs:windoor_work_claim"
local BASES = { "left", "right", "secure_left", "secure_right" }
local SECURE_OF: { [string]: string } = { left = "secure_left", right = "secure_right" }
local FLIPPED: { [string]: string } =
    { left = "right", right = "left", secure_left = "secure_right", secure_right = "secure_left" }

local BLOCKED = "lunatic/tfs:lib.windoor_assembly.blocked"
windoor_assembly.BLOCKED = BLOCKED

-- Queued answers by ticket number; a lost entry only drops a message.
local tickets: { [number]: Ticket } = {}
local next_ticket = 0
-- Makes two claims one actor stakes in one tick differ.
local claims_staked = 0

function windoor_assembly.send(actor: Handle, key: string): ()
    if actor.alive then
        sim.message.send({ recipient = actor, message = sim.msg(key, {}) })
    end
end
local send = windoor_assembly.send

local function issue(ticket: Ticket): number
    next_ticket += 1
    tickets[next_ticket] = ticket
    return next_ticket
end

local function take(token: any): Ticket?
    if type(token) ~= "table" or type(token.ticket) ~= "number" then
        return nil
    end
    local ticket = tickets[token.ticket]
    tickets[token.ticket] = nil
    return ticket
end

local function any_state(suffix: string): rules.Selector
    local clauses: { rules.Selector } = {}
    for _, base in BASES do
        clauses[#clauses + 1] = rules.fact("target.state", base .. suffix)
    end
    return { any = clauses }
end

local function claimed(subject: Handle, claim: any): boolean
    return type(claim) == "string" and sim.field.get(subject, CLAIM) == claim
end

-- Writes a fresh claim on `subject`, so every step claimed before it no
-- longer applies; nil when the write is refused.
function windoor_assembly.stake(actor: Handle, subject: Handle): string?
    claims_staked += 1
    local claim = tostring(actor) .. "@" .. tostring(sim.tick()) .. "#" .. tostring(claims_staked)
    if sim.field.set({ entity = subject, key = CLAIM, value = claim }) ~= nil then
        return nil
    end
    return claim
end

-- The frame a state word names, or nil for a word no frame wears.
function windoor_assembly.parse(state: string?): FrameState?
    if state == nil then
        return nil
    end
    local secure = string.sub(state, 1, 7) == "secure_"
    local rest = if secure then string.sub(state, 8) else state
    local hand: Hand
    if string.sub(rest, 1, 4) == "left" then
        hand = "left"
    elseif string.sub(rest, 1, 5) == "right" then
        hand = "right"
    else
        return nil
    end
    local tail = string.sub(rest, #hand + 1)
    local stage: Stage
    if tail == "" then
        stage = "bare"
    elseif tail == "_wired" then
        stage = "wired"
    elseif tail == "_ready" then
        stage = "ready"
    else
        return nil
    end
    return { secure = secure, hand = hand, stage = stage }
end

function windoor_assembly.state_of(frame: FrameState): string
    local base = if frame.secure then "secure_" .. frame.hand else frame.hand
    if frame.stage == "bare" then
        return base
    end
    return base .. "_" .. frame.stage
end

local function staged(frame: FrameState, stage: Stage): string
    return windoor_assembly.state_of({ secure = frame.secure, hand = frame.hand, stage = stage })
end

-- Every state of the bolted frame: bare, wired and holding a circuit.
function windoor_assembly.anchored_states(): { string }
    local states = {}
    for _, suffix in { "", "_wired", "_ready" } do
        for _, base in BASES do
            states[#states + 1] = base .. suffix
        end
    end
    return states
end

function windoor_assembly.loose_states(): { string }
    return table.clone(BASES)
end

-- tg draws the bare and wired frame per hand, grade and dir
-- (windoor_assembly.dm:65-67; assets/sprites/14-windoor.ron).
function windoor_assembly.facing_sprites(states: { string }): { [string]: { [string]: string } }
    local rows: { [string]: { [string]: string } } = {}
    for _, state in states do
        local frame = assert(windoor_assembly.parse(state))
        local stem = "windoor_frame_" .. (if frame.secure then "secure_" else "") .. frame.hand
        if frame.stage ~= "bare" then
            stem ..= "_wired"
        end
        rows[state] = { north = stem .. "_n", south = stem .. "_s", east = stem .. "_e", west = stem .. "_w" }
    end
    return rows
end

-- The south picture per state, worn by a loose frame wearing no facing; a
-- built frame always faces its builder (lib/material_build.luau).
function windoor_assembly.resting_sprites(states: { string }): { [string]: string }
    local rows: { [string]: string } = {}
    for state, four in windoor_assembly.facing_sprites(states) do
        rows[state] = four.south
    end
    return rows
end

local function reinforce(at: string): Transition
    return {
        at = at,
        with = { plasteel = PLASTEEL },
        secs = windoor_assembly.WORK_SECONDS,
        to = SECURE_OF[at],
        hint = assembly.next(ui_label.pack("lunatic/tfs:ui.affordance.reinforce_windoor")),
        start = "lunatic/tfs:lib.windoor_assembly.reinforce_start",
        done = "lunatic/tfs:lib.windoor_assembly.reinforce_done",
    }
end

-- Plasteel secures a frame either side of the bolts (:105-125).
function windoor_assembly.loose_transitions(): { Transition }
    return { reinforce("left"), reinforce("right") }
end

-- Plasteel, cable in and out, and the torch on a bare bolted frame
-- (:105-150, 188-211, 272-291).
function windoor_assembly.anchored_transitions(): { Transition }
    local rows = { reinforce("left"), reinforce("right") }
    for _, base in BASES do
        rows[#rows + 1] = {
            at = base,
            with = { cable_coil = CABLE },
            secs = windoor_assembly.WORK_SECONDS,
            to = base .. "_wired",
            hint = assembly.next(ui_label.pack("lunatic/tfs:ui.affordance.wire_frame")),
            start = "lunatic/tfs:lib.windoor_assembly.wire_start",
            done = "lunatic/tfs:lib.windoor_assembly.wire_done",
        }
        rows[#rows + 1] = {
            sound = "wirecutter",
            at = base .. "_wired",
            tool = "cutters",
            secs = windoor_assembly.WORK_SECONDS,
            yields = { cable_coil = CABLE },
            to = base,
            hint = assembly.back(),
            start = "lunatic/tfs:lib.windoor_assembly.cut_start",
            done = "lunatic/tfs:lib.windoor_assembly.cut_done",
        }
        local secure = assert(windoor_assembly.parse(base)).secure
        rows[#rows + 1] = {
            sound = "weld",
            at = base,
            tool = "welder",
            secs = windoor_assembly.WORK_SECONDS,
            yields = if secure then { rglass = RGLASS, rod = SECURE_RODS } else { rglass = RGLASS },
            gone = true,
            hint = welding.lit(assembly.back(ui_label.pack("lunatic/tfs:ui.affordance.dismantle_frame"))),
            start = "lunatic/tfs:lib.windoor_assembly.weld_start",
            done = "lunatic/tfs:lib.windoor_assembly.weld_done",
        }
    end
    return rows
end

function windoor_assembly.loose_actions(): { rules.Action }
    return {
        {
            id = "anchor",
            gesture = "primary",
            route = "receiver",
            label = "lunatic/tfs:ui.affordance.anchor",
            held = rules.fact("held.proto", "wrench"),
            uses_held = true,
            target = true,
        },
    }
end

function windoor_assembly.loose_labels(): { [string]: { label: string } }
    local labels = turning.labels()
    labels.secondary = { label = "lunatic/tfs:ui.affordance.flip_windoor" }
    return labels
end

function windoor_assembly.anchored_actions(): { rules.Action }
    local wired, ready = any_state("_wired"), any_state("_ready")
    return {
        {
            id = "unanchor",
            gesture = "primary",
            route = "receiver",
            label = "lunatic/tfs:ui.affordance.unanchor",
            held = rules.fact("held.proto", "wrench"),
            uses_held = true,
            target = any_state(""),
        },
        {
            id = "install_electronics",
            gesture = "primary",
            route = "receiver",
            label = "lunatic/tfs:ui.affordance.install_electronics",
            held = rules.fact("held.proto", airlock_electronics.PROTOTYPE),
            uses_held = true,
            target = wired,
        },
        {
            id = "remove_electronics",
            gesture = "primary",
            route = "receiver",
            label = "lunatic/tfs:ui.affordance.remove_electronics",
            held = rules.fact("held.proto", "screwdriver"),
            uses_held = true,
            target = ready,
        },
        {
            id = "finish_windoor",
            gesture = "primary",
            route = "receiver",
            label = "lunatic/tfs:ui.affordance.finish_windoor",
            held = rules.fact("held.proto", "crowbar"),
            uses_held = true,
            target = { any = { wired, ready } },
            refuse = {
                { when = wired, label = ui_label.pack("lunatic/tfs:lib.windoor_assembly.missing_electronics") },
            },
        },
    }
end

-- One timed job on `subject`: it claims the body at the start and pins it
-- for the wait, and applies `finish(claim)` only if the claim is still its
-- own, the tool still in hand and `still` still true when the wait ends.
function windoor_assembly.work(
    actor: Handle,
    subject: Handle,
    tool: Handle,
    still: () -> boolean,
    finish: (string) -> ()
): ()
    local staked = windoor_assembly.stake(actor, subject)
    if staked == nil then
        send(actor, BLOCKED)
        return
    end
    local claim: string = staked
    sim.spawn_task(actor, function()
        -- The pin ends the wait when the body is removed, replaced or moved;
        -- the claim still guards the apply.
        local waited = sim.do_after(
            actor,
            windoor_assembly.WORK_SECONDS,
            { stationary = true, subject = subject, subject_stationary = true }
        )
        if waited ~= "ok" then
            send(actor, "lunatic/tfs:lib.windoor_assembly.stopped")
            return
        end
        if not actor.alive then
            return
        end
        if not subject.alive or not tool.alive or sim.custody.holder(tool) ~= actor then
            send(actor, BLOCKED)
            return
        end
        if not claimed(subject, claim) or not still() then
            send(actor, BLOCKED)
            return
        end
        finish(claim)
    end)
end
local work = windoor_assembly.work

-- A replace of `subject` in place, or nil when it would be refused now.
function windoor_assembly.exchange(
    subject: Handle,
    definition: string,
    state: string,
    props: { [string]: boolean | number | string }?
): StructureReplaceCommand?
    local at = subject.tile
    if at == nil then
        return nil
    end
    -- A frame wearing no facing reads as its canonical south.
    local facing = subject.facing or windoor_assembly.FACINGS[1]
    local command: StructureReplaceCommand = {
        remove = { subject },
        spawn = { definition = definition, at = at, state = state, facing = facing, props = props },
    }
    return if sim.structure.can_replace(command).ok then command else nil
end
local exchange = windoor_assembly.exchange

-- Queues `command`; `token` (its `kind`, its `done` message key and every
-- value the completion applies) rides to `structure.replace.done` with a
-- ticket saying whom to tell. False when the call refused at once.
function windoor_assembly.replace(command: StructureReplaceCommand, actor: Handle, token: Token): boolean
    local ticket = issue({ actor = actor })
    token.ticket = ticket
    command.token = token
    if sim.structure.replace(command) ~= nil then
        tickets[ticket] = nil
        return false
    end
    return true
end

-- The ticket a completion answers, once; nil when it is gone.
windoor_assembly.answer = take

-- Tells the ticket's actor `key`, or `blocked` when `key` is not a word.
function windoor_assembly.reply(ticket: Ticket?, key: any): ()
    if ticket ~= nil then
        send(ticket.actor, if type(key) == "string" then key else BLOCKED)
    end
end
local reply = windoor_assembly.reply

-- A wrench moves a frame between loose and bolted by swapping the body
-- (:213-226 bolt, :240-249 unbolt).
local function rebolt(ev: InteractionUsePayload, wrench: Handle, to: string, start: string, done: string): UseResult
    local frame, actor = ev.subject, ev.actor
    local state = frame.state
    if state == nil or exchange(frame, to, state, nil) == nil then
        send(actor, "lunatic/tfs:lib.windoor_assembly.edge_taken")
        return true
    end
    send(actor, start)
    sim.sound.play({ sound = "ratchet", at = ev.at })
    work(actor, frame, wrench, function()
        return frame.state == state
    end, function()
        local command = exchange(frame, to, state, nil)
        if command == nil or not windoor_assembly.replace(command, actor, { kind = "rebolt", done = done }) then
            send(actor, "lunatic/tfs:lib.windoor_assembly.edge_taken")
            return
        end
        sim.sound.play({ sound = "ratchet", at = command.spawn.at })
    end)
    return true
end

-- Right-click with a wrench flips which way a loose leaf will slide
-- (:255-268). The flip stakes a fresh claim, so a bolt begun on the old
-- hand no longer applies.
local function flip(ev: InteractionUsePayload): UseResult
    local frame = ev.subject
    local flipped = FLIPPED[frame.state or ""]
    if flipped == nil then
        return true
    end
    if
        windoor_assembly.stake(ev.actor, frame) == nil
        or sim.appearance.set_state({ entity = frame, state = flipped }) ~= nil
    then
        send(ev.actor, BLOCKED)
        return true
    end
    local right = assert(windoor_assembly.parse(flipped)).hand == "right"
    send(ev.actor, if right
        then "lunatic/tfs:lib.windoor_assembly.slides_right"
        else "lunatic/tfs:lib.windoor_assembly.slides_left")
    return true
end

function windoor_assembly.loose_use(ev: InteractionUsePayload): UseResult
    if turning.is_turn(ev) then
        return turning.turn(ev)
    end
    local tool = ev.implement
    if tool == nil or tool.prototype ~= "wrench" then
        return { replaced = false }
    end
    if ev.gesture == "secondary" then
        return flip(ev)
    elseif ev.gesture == "primary" then
        return rebolt(
            ev,
            tool,
            windoor_assembly.ANCHORED,
            "lunatic/tfs:lib.windoor_assembly.secure_start",
            "lunatic/tfs:lib.windoor_assembly.secure_done"
        )
    end
    return { replaced = false }
end

-- The circuit goes in whole (:152-178). The frame advances only once the
-- board is spent: `item.consume.done` on the board calls `installed`.
local function install(ev: InteractionUsePayload, board: Handle, frame_state: FrameState): UseResult
    local frame, actor = ev.subject, ev.actor
    local wired = windoor_assembly.state_of(frame_state)
    send(actor, "lunatic/tfs:lib.windoor_assembly.install_start")
    sim.sound.play({ sound = "smash", at = ev.at })
    work(actor, frame, board, function()
        return frame.state == wired
    end, function(claim: string)
        local config = airlock_electronics.read(board)
        local token: Token = {
            kind = "install",
            done = "lunatic/tfs:lib.windoor_assembly.install_done",
            access = config.access,
            name = config.name,
            free = config.free,
            claim = claim,
            expect = wired,
            become = staged(frame_state, "ready"),
        }
        token.ticket = issue({ actor = actor, frame = frame })
        board:consume(token, "refuse")
    end)
    return true
end

-- Readies `frame` with `config` if it is still the frame the claim staked;
-- false leaves it as it stood, with no circuit fields.
local function ready_frame(frame: Handle, token: any, config: airlock_electronics.ElectronicsConfig): boolean
    if not frame.alive or frame.state ~= token.expect or not claimed(frame, token.claim) then
        return false
    end
    local become = token.become
    if
        type(become) ~= "string"
        or not airlock_electronics.write(frame, config)
        or sim.appearance.set_state({ entity = frame, state = become }) ~= nil
    then
        airlock_electronics.forget(frame)
        return false
    end
    sim.field.clear({ entity = frame, key = CLAIM })
    return true
end

-- `item.consume.done` on a board: a spent board readies the frame it was
-- meant for; with that frame moved on, gone or forgotten, the circuit the
-- token carries comes back onto the deck.
function windoor_assembly.installed(ev: ItemConsumeDonePayload): ()
    local token = ev.token
    if type(token) ~= "table" or token.kind ~= "install" then
        return
    end
    local ticket = take(token)
    local config = airlock_electronics.carried(token)
    if ev.result ~= "done" or config == nil then
        reply(ticket, BLOCKED)
        return
    end
    local frame = if ticket then ticket.frame else nil
    if frame ~= nil and ready_frame(frame, token, config) then
        reply(ticket, token.done)
        return
    end
    local at = (if frame ~= nil and frame.alive then frame.tile else nil) or ev.at
    if at ~= nil then
        airlock_electronics.mint(at, config)
    end
    reply(ticket, BLOCKED)
end

-- A screwdriver takes the circuit back out onto the deck (:295-314). A
-- refused mint puts the frame back as it stood, circuit and all.
local function uninstall(ev: InteractionUsePayload, screwdriver: Handle, frame_state: FrameState): UseResult
    local frame, actor = ev.subject, ev.actor
    local ready = windoor_assembly.state_of(frame_state)
    send(actor, "lunatic/tfs:lib.windoor_assembly.uninstall_start")
    sim.sound.play({ sound = "smash", at = ev.at })
    work(actor, frame, screwdriver, function()
        return frame.state == ready
    end, function()
        local at = frame.tile
        if at == nil or sim.appearance.set_state({ entity = frame, state = staged(frame_state, "wired") }) ~= nil then
            send(actor, BLOCKED)
            return
        end
        if not airlock_electronics.mint(at, airlock_electronics.read(frame)) then
            sim.appearance.set_state({ entity = frame, state = ready })
            send(actor, BLOCKED)
            return
        end
        airlock_electronics.forget(frame)
        sim.field.clear({ entity = frame, key = CLAIM })
        send(actor, "lunatic/tfs:lib.airlock_electronics.removed")
    end)
    return true
end

-- Every knob the finished leaf needs beyond its entry's defaults: it
-- stands open, as finish_door's leaf starts before its close() (:355-398),
-- and frees only the circuit's sides on its axis (:385-394).
local function finished_props(
    frame: Handle,
    frame_state: FrameState,
    config: airlock_electronics.ElectronicsConfig
): { [string]: boolean | number | string }
    local props: { [string]: boolean | number | string } = { paint = frame_state.hand, open = true }
    if config.access ~= "" then
        props.access = config.access
    end
    if config.name ~= "" then
        props.name = config.name
    end
    local facing = frame.facing or windoor_assembly.FACINGS[1]
    for _, dir in airlock_electronics.SIDES do
        if airlock_electronics.has_side(airlock_electronics.on_axis(config.free, facing), dir) then
            props["free_" .. dir] = true
        end
    end
    return props
end

-- A crowbar pries the leaf into a frame holding a circuit (:318-336).
local function finish(ev: InteractionUsePayload, crowbar: Handle, frame_state: FrameState): UseResult
    local frame, actor = ev.subject, ev.actor
    local ready = windoor_assembly.state_of(frame_state)
    local definition = if frame_state.secure then "windoor_secure" else "windoor"
    if exchange(frame, definition, "idle", finished_props(frame, frame_state, airlock_electronics.read(frame))) == nil then
        send(actor, BLOCKED)
        return true
    end
    send(actor, "lunatic/tfs:lib.windoor_assembly.finish_start")
    sim.sound.play({ sound = "crowbar", at = ev.at })
    work(actor, frame, crowbar, function()
        return frame.state == ready
    end, function()
        local config = airlock_electronics.read(frame)
        local command = exchange(frame, definition, "idle", finished_props(frame, frame_state, config))
        local token: Token = {
            kind = "finish",
            done = "lunatic/tfs:lib.windoor_assembly.finish_done",
            name = config.name,
            free = config.free,
        }
        if command == nil or not windoor_assembly.replace(command, actor, token) then
            send(actor, BLOCKED)
        end
    end)
    return true
end

function windoor_assembly.anchored_use(ev: InteractionUsePayload): UseResult
    local tool = ev.implement
    local frame_state = windoor_assembly.parse(ev.subject.state)
    if tool == nil or frame_state == nil or ev.gesture ~= "primary" then
        return { replaced = false }
    end
    local proto, stage = tool.prototype, frame_state.stage
    if proto == "wrench" and stage == "bare" then
        return rebolt(
            ev,
            tool,
            windoor_assembly.LOOSE,
            "lunatic/tfs:lib.windoor_assembly.unsecure_start",
            "lunatic/tfs:lib.windoor_assembly.unsecure_done"
        )
    elseif proto == airlock_electronics.PROTOTYPE and stage == "wired" then
        return install(ev, tool, frame_state)
    elseif proto == "screwdriver" and stage == "ready" then
        return uninstall(ev, tool, frame_state)
    elseif proto == "crowbar" and stage == "ready" then
        return finish(ev, tool, frame_state)
    elseif proto == "crowbar" and stage == "wired" then
        send(ev.actor, "lunatic/tfs:lib.windoor_assembly.missing_electronics")
        return true
    end
    return { replaced = false }
end

-- A new leaf keeps its board's name and full free-side list for a later
-- extraction (its hand is its paint). The leaf already stands, so a refused
-- write only leaves the default: the name unset, the board's sides lost.
local function remember(leaf: Handle, token: any): ()
    local name, free = token.name, airlock_electronics.free_of(token.free)
    if type(name) == "string" and name ~= "" then
        sim.field.set({ entity = leaf, key = airlock_electronics.NAME, value = name })
    end
    if free ~= "" then
        sim.field.set({ entity = leaf, key = airlock_electronics.FREE, value = free })
    end
end

-- `structure.replace.done` on either frame: a bolt, an unbolt or a new
-- leaf, which then slides shut (:397-398). The token's values apply first;
-- the ticket only says whom to tell.
function windoor_assembly.replaced(ev: StructureReplaceDonePayload): ()
    local token = ev.token
    if type(token) ~= "table" or (token.kind ~= "rebolt" and token.kind ~= "finish") then
        return
    end
    local entity = ev.entity
    local landed = false
    if ev.result == "done" and entity ~= nil then
        if token.kind == "finish" then
            remember(entity, token)
            hold.close_now(entity)
        end
        landed = true
    end
    reply(take(token), if landed then token.done else BLOCKED)
end

local EXAMINE: { [string]: string } = {
    loose = "lunatic/tfs:lib.windoor_assembly.examine_loose",
    bare = "lunatic/tfs:lib.windoor_assembly.examine_bare",
    wired = "lunatic/tfs:lib.windoor_assembly.examine_wired",
    ready = "lunatic/tfs:lib.windoor_assembly.examine_ready",
}

-- `examine.lines` on either frame: the next step and the way back
-- (:338-353). The loose frame names only its wrench; tg's welder line
-- there is false, its torch needs a bolted frame (:190-191).
function windoor_assembly.examine_lines(ev: ExamineLinesPayload): { lines: { ExamineLineRow } }
    local lines = table.clone(ev.lines)
    local frame = ev.subject
    if frame == nil then
        return { lines = lines }
    end
    local step: string? = "loose"
    if frame.prototype == windoor_assembly.ANCHORED then
        local parsed = windoor_assembly.parse(frame.state)
        step = if parsed then parsed.stage else nil
    end
    local key = if step then EXAMINE[step] else nil
    if key ~= nil then
        lines[#lines + 1] = { key = "windoor_frame_step", message = sim.msg(key, {}) }
    end
    return { lines = lines }
end

function windoor_assembly.register(): ()
    sim.define("entity_field", CLAIM, { schema = { kind = "str", max_bytes = 64 }, replicate = "server" })
end

return windoor_assembly
