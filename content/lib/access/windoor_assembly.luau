-- The windoor frame ladder: a loose frame bolts onto an edge as a face
-- frame, is wired, takes a door circuit and is pried into a working leaf.
-- Every timed step claims the body it works on, so of two contenders only
-- the last to start applies. tg code/game/objects/structures/windoor_assembly.dm.
local airlock_electronics = require("@lib/access/airlock_electronics")
local assembly = require("@lib/assembly")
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
-- What a queued replace or consume answers to: who asked, and what to do.
type Ticket = {
    actor: Handle,
    done: string,
    frame: Handle?,
    claim: string?,
    expect: string?,
    become: string?,
    config: airlock_electronics.ElectronicsConfig?,
}

windoor_assembly.LOOSE = "windoor_assembly"
windoor_assembly.ANCHORED = "windoor_assembly_anchored"
windoor_assembly.FACINGS = { "south", "west", "north", "east" }
-- Which way a built leaf slides; `windoor_hand` is the sides grant.
windoor_assembly.SLIDE_HAND = "lunatic/tfs:windoor_slide_hand"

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

-- Queued answers by ticket number; a lost entry only drops a message.
local tickets: { [number]: Ticket } = {}
local next_ticket = 0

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

local function claimed(subject: Handle, claim: string): boolean
    return sim.field.get(subject, CLAIM) == claim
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

-- The south picture per state, for a loose frame no one has turned yet:
-- a build aims nothing, so it wears these until it faces somewhere.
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

-- One timed job on `subject`: it claims the body at the start, and applies
-- `finish(claim)` only if the claim is still its own, the tool still in
-- hand and `still` still true when the wait ends.
function windoor_assembly.work(
    actor: Handle,
    subject: Handle,
    tool: Handle,
    still: () -> boolean,
    finish: (string) -> ()
): ()
    local claim = tostring(actor) .. "@" .. tostring(sim.tick())
    if sim.field.set({ entity = subject, key = CLAIM, value = claim }) ~= nil then
        return
    end
    sim.spawn_task(actor, function()
        local waited = sim.do_after(actor, windoor_assembly.WORK_SECONDS, { stationary = true })
        if waited ~= "ok" then
            send(actor, "lunatic/tfs:lib.windoor_assembly.stopped")
            return
        end
        if not actor.alive or not subject.alive or sim.custody.holder(tool) ~= actor then
            return
        end
        if not claimed(subject, claim) or not still() then
            send(actor, "lunatic/tfs:lib.windoor_assembly.blocked")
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
    -- A frame stood from the build window is aimed nowhere; it faces south.
    local facing = subject.facing or windoor_assembly.FACINGS[1]
    local command: StructureReplaceCommand = {
        remove = { subject },
        spawn = { definition = definition, at = at, state = state, facing = facing, props = props },
    }
    return if sim.structure.can_replace(command).ok then command else nil
end
local exchange = windoor_assembly.exchange

-- Queues `command`; `token` rides to `structure.replace.done` with a ticket
-- saying whom to tell. False when the call refused at once.
function windoor_assembly.replace(
    command: StructureReplaceCommand,
    actor: Handle,
    done: string,
    token: { [string]: boolean | number | string }
): boolean
    local ticket = issue({ actor = actor, done = done })
    token.ticket = ticket
    command.token = token
    if sim.structure.replace(command) ~= nil then
        tickets[ticket] = nil
        return false
    end
    return true
end

-- The ticket a completion answers, once.
function windoor_assembly.answer(token: any): (Handle?, string?)
    local ticket = take(token)
    if ticket == nil then
        return nil, nil
    end
    return ticket.actor, ticket.done
end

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
        if command == nil or not windoor_assembly.replace(command, actor, done, { kind = "rebolt" }) then
            send(actor, "lunatic/tfs:lib.windoor_assembly.edge_taken")
            return
        end
        sim.sound.play({ sound = "ratchet", at = command.spawn.at })
    end)
    return true
end

-- Right-click with a wrench flips which way a loose leaf will slide (:255-268).
local function flip(ev: InteractionUsePayload): UseResult
    local frame = ev.subject
    local flipped = FLIPPED[frame.state or ""]
    if flipped == nil or sim.appearance.set_state({ entity = frame, state = flipped }) ~= nil then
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
        local ticket = issue({
            actor = actor,
            done = "lunatic/tfs:lib.windoor_assembly.install_done",
            frame = frame,
            claim = claim,
            expect = wired,
            become = staged(frame_state, "ready"),
            config = airlock_electronics.read(board),
        })
        board:consume({ ticket = ticket }, "refuse")
    end)
    return true
end

-- `item.consume.done` on a board: a spent board readies the frame it was
-- meant for; if that frame moved on meanwhile the circuit comes back.
function windoor_assembly.installed(ev: ItemConsumeDonePayload): ()
    local ticket = take(ev.token)
    if ticket == nil then
        return
    end
    local frame, config, actor = ticket.frame, ticket.config, ticket.actor
    if ev.result ~= "done" or frame == nil or config == nil then
        send(actor, "lunatic/tfs:lib.windoor_assembly.blocked")
        return
    end
    local fits = frame.alive
        and frame.state == ticket.expect
        and claimed(frame, ticket.claim or "")
        and sim.appearance.set_state({ entity = frame, state = ticket.become or "" }) == nil
    if not fits then
        local at = frame.tile or ev.at
        if at ~= nil then
            airlock_electronics.mint(at, config)
        end
        send(actor, "lunatic/tfs:lib.windoor_assembly.blocked")
        return
    end
    airlock_electronics.write(frame, config)
    sim.field.clear({ entity = frame, key = CLAIM })
    send(actor, ticket.done)
end

-- A screwdriver takes the circuit back out onto the deck (:295-314).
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
            return
        end
        airlock_electronics.mint(at, airlock_electronics.read(frame))
        airlock_electronics.forget(frame)
        sim.field.clear({ entity = frame, key = CLAIM })
        send(actor, "lunatic/tfs:lib.airlock_electronics.removed")
    end)
    return true
end

-- Every knob the finished leaf needs beyond its entry's defaults; it
-- stands shut, as finish_door's leaf ends (:355-408).
local function finished_props(
    frame_state: FrameState,
    config: airlock_electronics.ElectronicsConfig
): { [string]: boolean | number | string }
    local props: { [string]: boolean | number | string } = { paint = frame_state.hand, open = false }
    if config.access ~= "" then
        props.access = config.access
    end
    if config.name ~= "" then
        props.name = config.name
    end
    return props
end

-- A crowbar pries the leaf into a frame holding a circuit (:318-336).
local function finish(ev: InteractionUsePayload, crowbar: Handle, frame_state: FrameState): UseResult
    local frame, actor = ev.subject, ev.actor
    local ready = windoor_assembly.state_of(frame_state)
    local definition = if frame_state.secure then "windoor_secure" else "windoor"
    if exchange(frame, definition, "idle", finished_props(frame_state, airlock_electronics.read(frame))) == nil then
        send(actor, "lunatic/tfs:lib.windoor_assembly.blocked")
        return true
    end
    send(actor, "lunatic/tfs:lib.windoor_assembly.finish_start")
    sim.sound.play({ sound = "crowbar", at = ev.at })
    work(actor, frame, crowbar, function()
        return frame.state == ready
    end, function()
        local config = airlock_electronics.read(frame)
        local command = exchange(frame, definition, "idle", finished_props(frame_state, config))
        local token = { kind = "finish", hand = frame_state.hand, name = config.name }
        if command == nil or not windoor_assembly.replace(command, actor, "lunatic/tfs:lib.windoor_assembly.finish_done", token) then
            send(actor, "lunatic/tfs:lib.windoor_assembly.blocked")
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

-- `structure.replace.done` on either frame: a bolt, an unbolt or a new
-- leaf, which remembers its hand and name for a later extraction.
function windoor_assembly.replaced(ev: StructureReplaceDonePayload): ()
    local token = ev.token
    local actor, done = windoor_assembly.answer(token)
    if actor == nil or done == nil then
        return
    end
    local entity = ev.entity
    if ev.result ~= "done" or entity == nil then
        send(actor, "lunatic/tfs:lib.windoor_assembly.blocked")
        return
    end
    if token.kind == "finish" then
        if token.hand == "left" or token.hand == "right" then
            sim.field.set({ entity = entity, key = windoor_assembly.SLIDE_HAND, value = token.hand })
        end
        if type(token.name) == "string" and token.name ~= "" then
            sim.field.set({ entity = entity, key = airlock_electronics.NAME, value = token.name })
        end
    end
    send(actor, done)
end

function windoor_assembly.register(): ()
    sim.define("entity_field", CLAIM, { schema = { kind = "str", max_bytes = 64 }, replicate = "server" })
    sim.define("entity_field", windoor_assembly.SLIDE_HAND, {
        schema = { kind = "str", max_bytes = 8 },
        replicate = "server",
    })
end

return windoor_assembly
