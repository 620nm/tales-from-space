local media_drive = require("@lib/media_drive")
local printing = require("@lib/printing")
local service = require("@lib/service")
local writing = require("@lib/writing")

-- Fax policy is a pack handler over the shared print queue (lib/printing.luau)
-- and the addressed link services. A received sheet is printed by the
-- recipient's own queue, spending its own paper and toner; a sent sheet is
-- scanned in the sender's queue while its text travels as `fax.print` chunks.
-- This file keeps no document body in vars.
-- tg code/modules/paperwork/fax.dm:222-237, :294-351, :406-428.
local content = { id = "fax" }
local NAME_FIELD = "lunatic/tfs:fax_name"
local ADVERTISED_FIELD = "lunatic/tfs:fax_advertised"
local FAX_FIELDS = { NAME_FIELD, ADVERTISED_FIELD }
local FAX_SERVICES = { service.print, service.send }
local BUSY = "lunatic/tfs:fax_busy"
local REPLY_TIMEOUT_TIMER = "lunatic/tfs:fax_reply_timeout"
type ViewerState = { page: number, target: string?, confirming: boolean? }
type Pending = {
    actor: Handle?,
    token: LinkReplyToken?,
    success: string,
    correlation: unknown,
    expires: number,
    exchange: string?,
    reply_seq: number?,
}
type DirectoryRow = { id: string, address: string, name: string, online: boolean }
local viewer_state: { [string]: ViewerState } = {}
local viewers: { [string]: { [string]: Handle } } = {}
local viewer_machines: { [string]: Handle } = {}
local machines: { [string]: Handle } = {}
local next_reply_seq = 0
-- One job owns each endpoint. This map retains only the private reply/actor
-- context needed when the job settles; the queue retains nothing of the
-- source, and the slot lock holds the sheet itself.
local pending: { [string]: Pending } = {}

local function body(payload: unknown): string?
    if type(payload) ~= "table" or type(payload.chunks) ~= "table" then
        return nil
    end
    local parts: { string } = {}
    local total = 0
    for _, chunk in payload.chunks :: { unknown } do
        if type(chunk) ~= "string" or #chunk > service.max_chunk then
            return nil
        end
        total += #chunk
        if total > service.max_payload then
            return nil
        end
        parts[#parts + 1] = chunk
    end
    return table.concat(parts)
end

local function reply(ev: LinkServiceDeliveryPayload, payload: unknown)
    if ev.reply ~= nil then
        sim.link.reply({ subject = ev.self, correlation = ev.reply, payload = payload })
    end
end

local function reply_token(subject: Handle, correlation: LinkReplyToken?, payload: unknown)
    if correlation ~= nil then
        sim.link.reply({ subject = subject, correlation = correlation, payload = payload })
    end
end

if sim ~= nil then
    sim.define("entity_field", NAME_FIELD, { schema = "str", replicate = "server" })
    sim.define("entity_field", ADVERTISED_FIELD, { schema = "bool", replicate = "server" })
    sim.define("entity_field", BUSY, { schema = "float", replicate = "server" })
    local reply_timeout_timer =
        sim.define("timer", REPLY_TIMEOUT_TIMER, { scope = "entity", payload_schema = "seq:int" })
    local function advertise(machine: Handle)
        local fields = sim.field.read(machine, FAX_FIELDS)
        local advertised = fields[ADVERTISED_FIELD]
        if advertised == nil then
            advertised = true
            sim.field.set({ entity = machine, key = ADVERTISED_FIELD, value = true })
        end
        local name = fields[NAME_FIELD]
        if name == nil then
            name = machine.name
            sim.field.set({ entity = machine, key = NAME_FIELD, value = name })
        end
        if advertised == false or sim.link_state(machine) == nil then
            return
        end
        for _, id in FAX_SERVICES do
            sim.link.advertise({ subject = machine, service = id, name = name })
        end
    end
    local function resources_stock(machine: Handle): (number, number)
        local paper, toner = 0, 0
        for _, row in sim.resources.read(machine) do
            if row.id == "paper" then
                paper = row.current
            elseif row.id == "toner" then
                toner = row.current
            end
        end
        return paper, toner
    end
    -- A request is unsettled from acceptance until its verdict, a little
    -- past the job itself; its `expires` tick frees an endpoint whose settling
    -- task the host killed.
    local function occupied(machine: Handle): boolean
        if printing.busy(machine, BUSY) then
            return true
        end
        local request = pending[tostring(machine)]
        return request ~= nil and sim.tick() <= request.expires
    end

    local function request_expiry(): number
        return sim.tick()
            + sim.ticks(
                printing.fax_seconds + service.max_reply_seconds + printing.stale_grace_seconds
            )
    end

    local function loaded(machine: Handle)
        local source = sim.seat.contents(machine, "drive")[1]
        if source == nil then
            return {}
        end
        local document = sim.documents.read(source, 0)
        if document == nil then
            return {}
        end
        return writing.fragments(document)
    end
    local function directory(
        machine: Handle,
        page_index: number,
        state: LinkState?
    ): ({ DirectoryRow }, ServiceDirectoryPage)
        local rows: { DirectoryRow } = {}
        local names: { [string]: number } = {}
        local page = sim.query.link_directory(machine, service.send, (page_index or 0) * 32)
        if page.rows ~= nil then
            for _, row in page.rows do
                if state ~= nil and row.mac == state.mac then
                    continue
                end
                local name = row.name or row.mac
                names[name] = (names[name] or 0) + 1
                rows[#rows + 1] = { id = row.mac, address = row.mac, name = name, online = true }
            end
        end
        for _, row in rows do
            if names[row.name] > 1 then
                row.name = row.name .. " [" .. row.address .. "]"
            end
        end
        return rows, page
    end
    local function reachable(
        machine: Handle,
        target: string,
        state: LinkState?,
        shown_page: number,
        shown: ServiceDirectoryPage
    ): boolean
        if state == nil or state.mac == target then
            return false
        end
        local cursor = 0
        repeat
            local page = if cursor == shown_page * 32
                then shown
                else sim.query.link_directory(machine, service.send, cursor)
            for _, row in page.rows do
                if row.mac == target then
                    return true
                end
            end
            if page.next == nil then
                return false
            end
            cursor = page.next
        until cursor >= 32 * 32
        return false
    end
    -- Target and confirmation are session-local UI state. They are keyed by
    -- the viewer supplied by the native UI envelope, never by a remote fax
    -- entity or by a document body.
    local function viewer_key(machine: Handle, viewer: Handle)
        return tostring(machine) .. ":" .. tostring(viewer)
    end
    local function state_for(machine: Handle, viewer: Handle): ViewerState
        local key = viewer_key(machine, viewer)
        viewer_state[key] = viewer_state[key] or { page = 0 }
        return viewer_state[key]
    end
    local function remember_viewer(machine: Handle, viewer: Handle?)
        if viewer == nil then
            return
        end
        local key = tostring(machine)
        viewer_machines[key] = machine
        viewers[key] = viewers[key] or {}
        viewers[key][tostring(viewer)] = viewer
    end
    local function view(machine: Handle, viewer: Handle?)
        local selected: ViewerState = if viewer then state_for(machine, viewer) else { page = 0 }
        local state = sim.link_state(machine)
        local directory_rows, shown = directory(machine, selected.page or 0, state)
        if #directory_rows == 0 and selected.page > 0 then
            selected.page = 0
            directory_rows, shown = directory(machine, 0, state)
        end
        if selected.target ~= nil and not reachable(machine, selected.target, state, selected.page, shown) then
            selected.target = nil
            selected.confirming = false
        end
        local fields = sim.field.read(machine, FAX_FIELDS)
        local paper, toner = resources_stock(machine)
        return {
            kind = "fax",
            name = fields[NAME_FIELD] or machine.name,
            powered = sim.is_powered(machine),
            address = state and state.mac,
            device_link = state and state.parent,
            advertised = fields[ADVERTISED_FIELD] == true,
            loadedpaper = loaded(machine),
            paper = paper,
            toner = toner,
            busy = occupied(machine),
            directory = directory_rows,
            directory_more = shown.next ~= nil,
            directory_page = selected.page or 0,
            target = selected.target,
            confirming = selected.confirming == true,
        }
    end
    local function open(machine: Handle, viewer: Handle)
        local refused = ui.open({
            viewer = viewer,
            owner = machine,
            channel = "fax",
            view = view(machine, viewer),
            actions = {
                advertise = 8,
                name = 64,
                target = 64,
                page = 8,
                confirm = 64,
                cancel = 8,
                send = 64,
                eject = 8,
            },
            presentation_key = "writing/fax",
        })
        if refused == nil then
            remember_viewer(machine, viewer)
        end
    end
    local function update(machine: Handle, viewer: Handle): UiTargetRefusal?
        return ui.update({
            viewer = viewer,
            owner = machine,
            channel = "fax",
            view = view(machine, viewer),
            actions = {
                advertise = 8,
                name = 64,
                target = 64,
                page = 8,
                confirm = 64,
                cancel = 8,
                send = 64,
                eject = 8,
            },
        })
    end
    local function refresh(machine: Handle): ()
        local rows = viewers[tostring(machine)]
        if rows == nil then
            return
        end
        for key, viewer in rows do
            local ok, refused = pcall(update, machine, viewer)
            if not ok or refused ~= nil then
                rows[key] = nil
            end
        end
    end

    -- Answers whoever asked for the job: the link reply token and, for a
    -- panel send, the pressing player's message.
    local function settle(machine: Handle, succeeded: boolean)
        local key = tostring(machine)
        local request = pending[key]
        if request == nil then
            return
        end
        pending[key] = nil
        if machine.alive then
            sim.timer.cancel({ scope = machine, id = REPLY_TIMEOUT_TIMER })
        end
        local message = if succeeded then request.success else service.failed
        reply_token(machine, request.token, { kind = message, correlation = request.correlation })
        if request.actor ~= nil then
            local text = message == service.printed and "lunatic/tfs:items.fax.printed"
                or message == service.sent and "lunatic/tfs:items.fax.sent"
                or "lunatic/tfs:items.fax.failed"
            sim.message.send({ recipient = request.actor, message = sim.msg(text, {}) })
        end
    end

    -- A job that ends before its last page or scan fails its request.
    local function stopped(machine: Handle, _reason: string)
        settle(machine, false)
        refresh(machine)
    end

    -- The sheet has left, but the send's verdict is the recipient's page
    -- result. It arrives as a reply a hop after the scan; a bounded wait fails
    -- the send when none does, so a lost reply cannot leave the request open.
    local function scanned(machine: Handle)
        local request = pending[tostring(machine)]
        if request ~= nil and machine.alive then
            next_reply_seq += 1
            request.reply_seq = next_reply_seq
            sim.timer.schedule({
                id = REPLY_TIMEOUT_TIMER,
                scope = machine,
                delay_seconds = service.max_reply_seconds,
                payload = { seq = next_reply_seq },
            })
        end
        refresh(machine)
    end

    reply_timeout_timer:handle("timer.fire", { kind = "react" }, function(ev: TimerFirePayload)
        if ev.timer ~= REPLY_TIMEOUT_TIMER then
            return
        end
        local machine = ev.scope_entity
        local payload = ev.payload
        local seq = if type(payload) == "table" then (payload :: { seq: unknown }).seq else nil
        if machine == nil or not machine.alive or type(seq) ~= "number" then
            return
        end
        local request = pending[tostring(machine)]
        if request ~= nil and request.reply_seq == seq then
            settle(machine, false)
            refresh(machine)
        end
    end)

    local function start_local_print(ev: LinkServiceDeliveryPayload, text: string)
        if occupied(ev.self) then
            return false
        end
        local refusal = printing.start(ev.self, {
            busy_key = BUSY,
            source = { chunks = service.chunks(text) },
            stem = "fax",
            color = "monochrome",
            pages = 1,
            seconds = printing.fax_seconds,
            began_tick = service.began(ev.payload),
            stopped = stopped,
        })
        if refusal == nil then
            refresh(ev.self)
        end
        return refusal == nil
    end

    -- The loaded sheet is held for the scan and its text streams to the
    -- destination's `fax.print` service; the recipient's own queue prints it.
    -- Returns why nothing started, or nil.
    local function start_loaded_send(
        machine: Handle,
        destination: string,
        actor: Handle?,
        token: LinkReplyToken?,
        correlation: unknown
    ): string?
        if occupied(machine) then
            return "busy"
        end
        local source = sim.seat.contents(machine, "drive")[1]
        if source == nil then
            return "no_sheet"
        end
        local document = sim.documents.read(source, 0)
        if document == nil then
            return "unreadable"
        end
        if #document.body > service.max_payload then
            return "too_long"
        end
        local refusal = printing.scan(machine, {
            busy_key = BUSY,
            seconds = printing.fax_seconds,
            seat = "drive",
            finished = scanned,
            stopped = stopped,
        })
        if refusal ~= nil then
            return refusal
        end
        local machine_key = tostring(machine)
        local exchange = sim.tick() .. ":" .. machine_key
        pending[machine_key] = {
            actor = actor,
            token = token,
            success = service.sent,
            correlation = correlation,
            exchange = exchange,
            expires = request_expiry(),
        }
        sim.link.send({
            subject = machine,
            to = destination,
            service = service.print,
            payload = {
                chunks = service.chunks(document.body),
                correlation = exchange,
                began = service.stamp(),
            },
            request = true,
        })
        return nil
    end

    local function receive(ev: LinkServiceDeliveryPayload)
        local payload: unknown = ev.payload
        local correlation: unknown = nil
        local destination: unknown = nil
        if type(payload) == "table" then
            local fields = payload :: { [unknown]: unknown }
            correlation = fields.correlation
            destination = fields.to
        end
        if ev.service == service.print then
            local text = body(payload)
            if text == nil or not start_local_print(ev, text) then
                reply(ev, { kind = service.failed, correlation = correlation })
                return
            end
            pending[tostring(ev.self)] = {
                token = ev.reply,
                success = service.printed,
                correlation = correlation,
                expires = request_expiry(),
            }
            return
        end
        -- A controller may ask a named fax to originate a loaded sheet. The
        -- destination is data; native link routing validates it.
        if
            type(destination) ~= "string"
            or start_loaded_send(ev.self, destination, nil, ev.reply, correlation) ~= nil
        then
            reply(ev, { kind = service.failed, correlation = correlation })
        end
    end

    local behavior = sim.define("behavior", "lunatic/tfs:fax", { prototype = content.id })

    behavior:handle("entity.initialize.done", { kind = "react" }, function(ev)
        machines[tostring(ev.entity)] = ev.entity
        advertise(ev.entity)
    end)

    -- Directory changes are a topology-wide hint. Reproject only remembered
    -- open viewers; the table contains no retained document data or handles
    -- supplied by a guest.
    local function refresh_all_faxes()
        for key, rows in viewers do
            local machine = viewer_machines[key]
            if machine ~= nil then
                for viewer_key, viewer in rows do
                    local ok, refused = pcall(update, machine, viewer)
                    if not ok or refused ~= nil then
                        rows[viewer_key] = nil
                    end
                end
            end
        end
    end
    sim.handle("link.directory.changed", { kind = "react" }, function()
        for key, machine in machines do
            if not machine.alive then
                machines[key] = nil
                viewers[key] = nil
                viewer_machines[key] = nil
            else
                advertise(machine)
            end
        end
        refresh_all_faxes()
    end)

    -- Each page's completion is the authoritative receive result. It
    -- distinguishes a refused page from a printed one while the private reply
    -- token stays in this endpoint's own request table.
    behavior:handle("documents.materialize.done", { kind = "react" }, function(ev)
        settle(ev.self, ev.result == "done")
        refresh(ev.self)
    end)

    -- The recipient's page result is the send's verdict: printed succeeds,
    -- failed fails, and either settles the request at once. A send the link
    -- refused never reaches a recipient and fails the same way.
    behavior:handle("link.service.reply", { kind = "react" }, function(ev)
        local request = pending[tostring(ev.self)]
        local payload: unknown = ev.payload
        if request == nil or type(payload) ~= "table" then
            return
        end
        local fields = payload :: { [unknown]: unknown }
        if
            fields.correlation == request.exchange
            and (fields.kind == service.printed or fields.kind == service.failed)
        then
            settle(ev.self, fields.kind == service.printed)
            refresh(ev.self)
        end
    end)
    sim.handle("link.service.send.done", { kind = "react" }, function(ev)
        if
            ev.self ~= nil
            and ev.self.prototype == content.id
            and ev.service == service.print
            and ev.result ~= "done"
        then
            settle(ev.self, false)
            refresh(ev.self)
        end
    end)

    -- Native transfer and resource commands commit after their initiating action.
    -- Refreshing from those edges keeps loaded paper and stock truthful for
    -- every viewer, including a refill or native Files panel eject by another player.
    local function refresh_machine(machine: Handle?)
        if machine == nil or not machine.alive or machine.prototype ~= content.id then
            return
        end
        refresh(machine)
    end
    sim.handle("entity.transfer.done", { kind = "react" }, function(ev)
        if ev.result ~= "done" then
            return
        end
        if ev.seat == "drive" then
            refresh_machine(ev.holder)
        end
        if ev.from_seat == "drive" then
            refresh_machine(ev.from_holder)
        end
    end)
    sim.handle("entity.location.changed", { kind = "react" }, function(ev)
        if ev.from_seat == "drive" then
            refresh_machine(ev.from_holder)
        end
    end)
    sim.handle("resources.transfer.done", { kind = "react" }, function(ev)
        refresh_machine(ev.from)
        refresh_machine(ev.to)
    end)

    behavior:handle("interaction.use", { kind = "replace", route = "interact" }, function(ev)
        local target = ev.claim and ev.claim.entity
        local held = ev.implement
        if
            held == nil
            and (
                target == nil
                or target == ev.subject
                or (target ~= nil and target.prototype == content.id)
            )
        then
            open(ev.subject, ev.actor)
            return true
        end
        if held ~= nil and held.prototype == "toner_cartridge" then
            sim.resources.transfer({ from = held, to = ev.subject, resource = printing.toner })
            return true
        end
        if held ~= nil and (held.base or held.prototype) == "paper_bin" then
            sim.resources.transfer({ from = held, to = ev.subject, resource = printing.paper })
            return true
        end
        -- An original into the drive, refused while a job holds it locked.
        if media_drive.insert(ev, printing.busy(ev.subject, BUSY)) then
            return true
        end
        return { replaced = false }
    end)

    behavior:handle("interaction.act", { kind = "replace", route = "act" }, function(ev)
        local machine = ev.subject
        if ev.action == "name" then
            local name = type(ev.value) == "string" and ev.value:match("^%s*(.-)%s*$")
            if name and #name > 0 and #name <= 64 and not name:find("%c") then
                sim.field.set({ entity = machine, key = NAME_FIELD, value = name })
                advertise(machine)
            end
            update(machine, ev.actor)
            return true
        end
        if ev.action == "advertise" then
            if ev.value == "on" then
                sim.field.set({ entity = machine, key = ADVERTISED_FIELD, value = true })
                advertise(machine)
            elseif ev.value == "off" then
                sim.link.advertise({ subject = machine, service = nil })
                sim.field.set({ entity = machine, key = ADVERTISED_FIELD, value = false })
            end
            update(machine, ev.actor)
            return true
        end
        if ev.action == "target" then
            local selected = state_for(machine, ev.actor)
            if type(ev.value) == "string" then
                selected.target = ev.value
            end
            selected.confirming = false
            update(machine, ev.actor)
            return true
        end
        if ev.action == "page" then
            local page = tonumber(ev.value)
            if page and page % 1 == 0 and page >= 0 and page <= 31 then
                state_for(machine, ev.actor).page = page
            end
            update(machine, ev.actor)
            return true
        end
        if ev.action == "confirm" then
            local selected = state_for(machine, ev.actor)
            if type(ev.value) == "string" and #ev.value > 0 then
                selected.target = ev.value
            end
            selected.confirming = selected.target ~= nil
            update(machine, ev.actor)
            return true
        end
        if ev.action == "cancel" then
            state_for(machine, ev.actor).confirming = false
            update(machine, ev.actor)
            return true
        end
        if ev.action == "eject" then
            printing.recover(machine, BUSY, "drive")
            if occupied(machine) then
                return true
            end
            media_drive.eject(machine, "drive", ev.actor, machine.tile)
            update(machine, ev.actor)
            return true
        end
        if ev.action ~= "send" then
            return { replaced = false }
        end
        local source = sim.seat.contents(machine, "drive")[1]
        local selected = state_for(machine, ev.actor)
        local destination = selected.target
        if
            not selected.confirming
            or type(ev.value) ~= "string"
            or ev.value ~= destination
            or source == nil
            or type(destination) ~= "string"
            or occupied(machine)
        then
            return true
        end
        local correlation = sim.tick() .. ":" .. tostring(machine)
        local refusal = start_loaded_send(machine, destination, ev.actor, nil, correlation)
        if refusal ~= nil then
            if refusal == "too_long" then
                sim.message.send({
                    recipient = ev.actor,
                    message = sim.msg("lunatic/tfs:items.fax.too_long", {}),
                })
            end
            return true
        end
        selected.confirming = false
        selected.target = nil
        update(machine, ev.actor)
        return true
    end)

    -- Addressed traffic re-enters after the link batch. Native delivery keeps
    -- `ev.reply` opaque; only this endpoint may spend it in a reply.
    behavior:handle("link.service.delivery", { kind = "react" }, function(ev)
        if ev.service == service.print or ev.service == service.send then
            receive(ev)
        end
    end)
end

return content
