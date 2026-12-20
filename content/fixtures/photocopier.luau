local media_drive = require("@lib/media_drive")
local printing = require("@lib/printing")
local writing = require("@lib/writing")

-- The copier's player actions are jobs on the shared print queue
-- (lib/printing.luau). This fixture only translates the pack's button
-- vocabulary into it.
-- tg code/modules/paperwork/photocopier.dm:281-379, :386-464, :548-619.
local content = { id = "photocopier" }
local COUNT_FIELD = "lunatic/tfs:photocopier_count"
local COLOR_FIELD = "lunatic/tfs:photocopier_color"
local FAILED_FIELD = "lunatic/tfs:photocopier_failed"
local REASON_FIELD = "lunatic/tfs:photocopier_reason"
local BUSY = "lunatic/tfs:photocopier_busy"
local VIEW_FIELDS = { COUNT_FIELD, COLOR_FIELD, FAILED_FIELD, REASON_FIELD }
local COPY_FIELDS = { COUNT_FIELD, COLOR_FIELD }
local ACTIONS = {
    set_count = 8,
    set_color = 8,
    copy = 16,
    eject = 8,
}

if sim ~= nil then
    sim.define("entity_field", COUNT_FIELD, { schema = "int", replicate = "server" })
    sim.define("entity_field", COLOR_FIELD, {
        schema = { kind = "enum", values = { "bw", "color" } },
        replicate = "server",
    })
    sim.define("entity_field", FAILED_FIELD, { schema = "bool", replicate = "server" })
    sim.define("entity_field", REASON_FIELD, { schema = "str", replicate = "server" })
    sim.define("entity_field", BUSY, { schema = "float", replicate = "server" })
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
    local function preview(machine: Handle)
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
    local function view(machine: Handle)
        local fields = sim.field.read(machine, VIEW_FIELDS)
        local paper, toner = resources_stock(machine)
        return {
            kind = "copier",
            name = machine.name,
            powered = sim.is_powered(machine),
            original = preview(machine),
            count = fields[COUNT_FIELD] or 1,
            mode = fields[COLOR_FIELD] or "bw",
            busy = printing.busy(machine, BUSY),
            paper = paper,
            toner = toner,
            failed = fields[FAILED_FIELD] == true,
            reason = fields[REASON_FIELD],
        }
    end
    local function open(machine: Handle, viewer: Handle)
        ui.open({
            viewer = viewer,
            owner = machine,
            channel = "copier",
            view = view(machine),
            actions = ACTIONS,
            presentation_key = "writing/copier",
        })
    end
    local function update(machine: Handle, viewer: Handle)
        ui.update({
            viewer = viewer,
            owner = machine,
            channel = "copier",
            view = view(machine),
            actions = ACTIONS,
        })
    end
    local function update_all(machine: Handle)
        ui.update_all({
            owner = machine,
            channel = "copier",
            view = view(machine),
            actions = ACTIONS,
        })
    end
    -- A job that ends before its last page (power lost, stock gone, a raise
    -- in the task) leaves its reason on the panel.
    local function stopped(machine: Handle, reason: string)
        sim.field.set({ entity = machine, key = FAILED_FIELD, value = true })
        sim.field.set({ entity = machine, key = REASON_FIELD, value = reason })
        update_all(machine)
    end
    local behavior = sim.define("behavior", "lunatic/tfs:photocopier", { prototype = content.id })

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
            update(ev.subject, ev.actor)
            return true
        end
        if held ~= nil and (held.base or held.prototype) == "paper_bin" then
            sim.resources.transfer({ from = held, to = ev.subject, resource = printing.paper })
            update(ev.subject, ev.actor)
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
        if ev.action == "set_count" then
            local count = tonumber(ev.value)
            if count and count % 1 == 0 and count >= 1 and count <= printing.max_copies then
                sim.field.set({ entity = machine, key = COUNT_FIELD, value = count })
            end
            update(machine, ev.actor)
            return true
        end
        if ev.action == "set_color" then
            local mode = ev.value
            if mode == "bw" or mode == "color" then
                sim.field.set({ entity = machine, key = COLOR_FIELD, value = mode })
            end
            update(machine, ev.actor)
            return true
        end
        if ev.action == "copy" then
            local source = sim.seat.contents(machine, "drive")[1]
            if source == nil then
                sim.field.set({ entity = machine, key = FAILED_FIELD, value = true })
                sim.field.set({ entity = machine, key = REASON_FIELD, value = "no_source" })
                update(machine, ev.actor)
                return true
            end
            local snapshot = sim.documents.read(source, 0)
            if snapshot == nil then
                sim.field.set({ entity = machine, key = FAILED_FIELD, value = true })
                sim.field.set({ entity = machine, key = REASON_FIELD, value = "unreadable_source" })
                update(machine, ev.actor)
                return true
            end
            local copy_fields = sim.field.read(machine, COPY_FIELDS)
            local count = copy_fields[COUNT_FIELD] or 1
            if
                type(count) ~= "number"
                or count % 1 ~= 0
                or count < 1
                or count > printing.max_copies
            then
                return true
            end
            sim.field.clear({ entity = machine, key = FAILED_FIELD })
            sim.field.clear({ entity = machine, key = REASON_FIELD })
            local document_source: DocumentFileSource =
                { store = source, uid = 0, expected_revision = snapshot.revision }
            local color: DocumentColor = if copy_fields[COLOR_FIELD] == "color"
                then "preserve"
                else "monochrome"
            local refusal = printing.start(machine, {
                busy_key = BUSY,
                source = document_source,
                stem = "paper1",
                color = color,
                pages = count,
                seconds = printing.copy_seconds,
                seat = "drive",
                stopped = stopped,
            })
            if refusal ~= nil then
                sim.field.set({ entity = machine, key = FAILED_FIELD, value = true })
                sim.field.set({ entity = machine, key = REASON_FIELD, value = refusal })
            end
            update(machine, ev.actor)
            return true
        end
        if ev.action == "eject" then
            printing.recover(machine, BUSY, "drive")
            if not printing.busy(machine, BUSY) then
                media_drive.eject(machine, "drive", ev.actor, machine.tile)
            end
            update(machine, ev.actor)
            return true
        end
        return { replaced = false }
    end)

    -- Every page answers with its own completion. Refreshing from that fact
    -- keeps the panel honest through a late failure on any page of a batch.
    behavior:handle("documents.materialize.done", { kind = "react" }, function(ev)
        if ev.result == "done" then
            sim.field.clear({ entity = ev.self, key = FAILED_FIELD })
            sim.field.clear({ entity = ev.self, key = REASON_FIELD })
        else
            sim.field.set({ entity = ev.self, key = FAILED_FIELD, value = true })
            sim.field.set({
                entity = ev.self,
                key = REASON_FIELD,
                value = ev.reason or "operation_failed",
            })
        end
        update_all(ev.self)
    end)

    -- Drive and stock commands commit after the interaction handler returns.
    -- These global edges refresh every open panel from committed native state,
    -- including native Files panel ejects via `entity.location.changed`.
    local function refresh_machine(machine: Handle?)
        if machine == nil or not machine.alive or machine.prototype ~= content.id then
            return
        end
        update_all(machine)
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
end

return content
